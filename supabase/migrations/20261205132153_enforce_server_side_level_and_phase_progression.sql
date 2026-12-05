-- Server-side enforcement for progressive level and phase access.
-- Mirrors the frontend rule: level N (2/3) requires the matching profile level
-- (500 XP per level) OR all 10 phases of the previous level completed.
-- Also enforces sequential phase access in the answer and completion RPCs.

CREATE OR REPLACE FUNCTION private.ma_user_can_access_level(
    p_user_id uuid,
    p_level_number integer
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
    SELECT CASE
        WHEN p_user_id IS NULL OR p_level_number IS NULL
             OR p_level_number NOT BETWEEN 1 AND 5
            THEN FALSE
        WHEN p_level_number = 1
            THEN TRUE
        WHEN p_level_number IN (2, 3)
            THEN
                COALESCE(
                    (SELECT up.total_xp
                     FROM public.user_progress up
                     WHERE up.user_id = p_user_id),
                    0
                ) >= ((p_level_number - 1) * 500)
                OR (
                    SELECT COUNT(DISTINCT ulp.phase_number)
                    FROM public.user_level_progress ulp
                    WHERE ulp.user_id = p_user_id
                      AND ulp.level_number = p_level_number - 1
                      AND ulp.phase_number BETWEEN 1 AND 10
                      AND ulp.completed IS TRUE
                ) = 10
        ELSE TRUE
    END;
$function$;

CREATE OR REPLACE FUNCTION private.ma_user_can_access_level_phase(
    p_user_id uuid,
    p_level_number integer,
    p_phase_number integer
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
    SELECT
        p_phase_number BETWEEN 1 AND 10
        AND private.ma_user_can_access_level(p_user_id, p_level_number)
        AND (
            p_phase_number = 1
            OR EXISTS (
                SELECT 1
                FROM public.user_level_progress previous_phase
                WHERE previous_phase.user_id = p_user_id
                  AND previous_phase.level_number = p_level_number
                  AND previous_phase.phase_number = p_phase_number - 1
                  AND previous_phase.completed IS TRUE
            )
        );
$function$;

REVOKE ALL ON FUNCTION private.ma_user_can_access_level(uuid, integer)
    FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.ma_user_can_access_level_phase(uuid, integer, integer)
    FROM PUBLIC, anon, authenticated, service_role;

DO $migration$
DECLARE
    v_oid oid;
    v_definition text;
    v_updated_definition text;
    v_occurrences integer;
    v_item record;
BEGIN
    FOR v_item IN
        SELECT *
        FROM (VALUES
            (
                'public.submit_level_answer(integer,integer,integer,text)',
                'IF p_level_number IN (4, 5) AND NOT private.ma_user_has_active_premium(v_user_id) THEN',
                'IF NOT private.ma_user_can_access_level_phase(v_user_id, p_level_number, p_phase_number) THEN
    RAISE EXCEPTION ''Nível ou fase bloqueados para esta conta.'' USING ERRCODE = ''42501'';
END IF;

'
            ),
            (
                'public.complete_level_phase(integer,integer)',
                'IF p_level_number IN (4, 5) AND NOT private.ma_user_has_active_premium(v_user_id) THEN',
                'IF NOT private.ma_user_can_access_level_phase(v_user_id, p_level_number, p_phase_number) THEN
    RAISE EXCEPTION ''Nível ou fase bloqueados para esta conta.'' USING ERRCODE = ''42501'';
END IF;

'
            ),
            (
                'public.start_level_phase_review(integer,integer)',
                'IF p_level_number IN (4, 5) AND NOT private.ma_user_has_active_premium(v_user_id) THEN',
                'IF NOT private.ma_user_can_access_level_phase(v_user_id, p_level_number, p_phase_number) THEN
    RAISE EXCEPTION ''Nível ou fase bloqueados para esta conta.'' USING ERRCODE = ''42501'';
END IF;

'
            ),
            (
                'public.submit_level_phase_review_answer(uuid,integer,text)',
                'IF v_session.level_number IN (4, 5) AND NOT private.ma_user_has_active_premium(v_user_id) THEN',
                'IF NOT private.ma_user_can_access_level_phase(v_user_id, v_session.level_number, v_session.phase_number) THEN
        RAISE EXCEPTION ''Nível ou fase bloqueados para esta conta.'' USING ERRCODE = ''42501'';
    END IF;

    '
            ),
            (
                'public.complete_level_phase_review(uuid)',
                'IF v_session.level_number IN (4, 5) AND NOT private.ma_user_has_active_premium(v_user_id) THEN',
                'IF NOT private.ma_user_can_access_level_phase(v_user_id, v_session.level_number, v_session.phase_number) THEN
        RAISE EXCEPTION ''Nível ou fase bloqueados para esta conta.'' USING ERRCODE = ''42501'';
    END IF;

    '
            )
        ) AS changes(signature, marker, guard_sql)
    LOOP
        v_oid := to_regprocedure(v_item.signature);
        IF v_oid IS NULL THEN
            RAISE EXCEPTION 'Função obrigatória não encontrada: %', v_item.signature;
        END IF;

        v_definition := pg_get_functiondef(v_oid);
        v_occurrences :=
            (length(v_definition) - length(replace(v_definition, v_item.marker, '')))
            / length(v_item.marker);

        IF v_occurrences <> 1 THEN
            RAISE EXCEPTION
                'Esperado exatamente um ponto de inserção em %, encontrados: %',
                v_item.signature, v_occurrences;
        END IF;

        v_updated_definition := replace(
            v_definition,
            v_item.marker,
            v_item.guard_sql || v_item.marker
        );

        EXECUTE v_updated_definition;
    END LOOP;
END;
$migration$;

COMMENT ON FUNCTION private.ma_user_can_access_level(uuid, integer)
    IS 'Valida no backend os requisitos de XP ou conclusão das 10 fases para acessar níveis progressivos.';
COMMENT ON FUNCTION private.ma_user_can_access_level_phase(uuid, integer, integer)
    IS 'Valida acesso ao nível e exige conclusão da fase anterior para responder, concluir ou revisar uma fase.';
