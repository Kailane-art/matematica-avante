-- Serialize manual Premium grants and revocations per beneficiary.
-- Locking the beneficiary profile row makes concurrent grant/grant and
-- grant/revoke operations observe a consistent entitlement state.

DO $migration$
DECLARE
    v_oid oid;
    v_definition text;
    v_marker text;
    v_replacement text;
    v_occurrences integer;
    v_signature text;
BEGIN
    FOREACH v_signature IN ARRAY ARRAY[
        'public.ma_admin_premium_grant(uuid,integer,boolean,text)',
        'public.ma_admin_premium_revoke(uuid,text)'
    ]
    LOOP
        v_oid := to_regprocedure(v_signature);
        IF v_oid IS NULL THEN
            RAISE EXCEPTION 'Função administrativa Premium não encontrada: %', v_signature;
        END IF;

        v_definition := pg_get_functiondef(v_oid);
        v_marker := 'IF p_user_id IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=p_user_id AND lower(tipo_usuario) IN (''aluno'',''professor'')) THEN RAISE EXCEPTION ''Usuário beneficiado inválido.'' USING ERRCODE=''22023''; END IF;';
        v_replacement := v_marker || E'\n PERFORM 1 FROM public.profiles WHERE id=p_user_id FOR UPDATE;';

        v_occurrences :=
            (length(v_definition) - length(replace(v_definition, v_marker, '')))
            / length(v_marker);

        IF v_occurrences <> 1 THEN
            RAISE EXCEPTION 'Ponto de bloqueio por beneficiário inesperado em %: %',
                v_signature, v_occurrences;
        END IF;

        EXECUTE replace(v_definition, v_marker, v_replacement);
    END LOOP;
END;
$migration$;
