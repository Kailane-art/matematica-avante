-- Exclude accounts pending deletion from public teacher and ranking lists.
-- Bound friend-challenge ranking search input to the same 50-character limit
-- used by the weekly student ranking.

DO $migration$
DECLARE
    v_oid oid;
    v_definition text;
    v_marker text;
    v_replacement text;
    v_occurrences integer;
BEGIN
    v_oid := to_regprocedure('public.get_public_teacher_profiles()');
    IF v_oid IS NULL THEN RAISE EXCEPTION 'Função get_public_teacher_profiles() não encontrada.'; END IF;
    v_definition := pg_get_functiondef(v_oid);
    v_marker := 'and p.tipo_usuario = ''professor''';
    v_replacement := v_marker || E'\n    and not exists (\n      select 1\n      from public.account_restrictions ar\n      where ar.user_id = p.id\n        and ar.restriction_type = ''pending_deletion''\n    )';
    v_occurrences := (length(v_definition) - length(replace(v_definition, v_marker, ''))) / length(v_marker);
    IF v_occurrences <> 1 THEN RAISE EXCEPTION 'Ponto de inserção inesperado em get_public_teacher_profiles(): %', v_occurrences; END IF;
    EXECUTE replace(v_definition, v_marker, v_replacement);

    v_oid := to_regprocedure('public.get_weekly_student_ranking(text)');
    IF v_oid IS NULL THEN RAISE EXCEPTION 'Função get_weekly_student_ranking(text) não encontrada.'; END IF;
    v_definition := pg_get_functiondef(v_oid);
    v_marker := 'WHERE p.tipo_usuario=''aluno''';
    v_replacement := v_marker || E'\n              AND NOT EXISTS (\n                  SELECT 1 FROM public.account_restrictions ar\n                  WHERE ar.user_id=p.id AND ar.restriction_type=''pending_deletion''\n              )';
    v_occurrences := (length(v_definition) - length(replace(v_definition, v_marker, ''))) / length(v_marker);
    IF v_occurrences <> 2 THEN RAISE EXCEPTION 'Esperadas duas consultas de alunos para proteger no ranking semanal, encontradas: %', v_occurrences; END IF;
    v_definition := replace(v_definition, v_marker, v_replacement);
    EXECUTE v_definition;

    v_oid := to_regprocedure('public.get_weekly_friend_challenge_ranking(text)');
    IF v_oid IS NULL THEN RAISE EXCEPTION 'Função get_weekly_friend_challenge_ranking(text) não encontrada.'; END IF;
    v_definition := pg_get_functiondef(v_oid);
    v_marker := 'WHERE p.tipo_usuario IN (''aluno'',''professor'')';
    v_replacement := v_marker || E'\n          AND NOT EXISTS (\n              SELECT 1 FROM public.account_restrictions ar\n              WHERE ar.user_id=p.id AND ar.restriction_type=''pending_deletion''\n          )';
    v_occurrences := (length(v_definition) - length(replace(v_definition, v_marker, ''))) / length(v_marker);
    IF v_occurrences <> 3 THEN RAISE EXCEPTION 'Esperadas três consultas de ranking para proteger, encontradas: %', v_occurrences; END IF;
    v_definition := replace(v_definition, v_marker, v_replacement);

    v_marker := '    v_start_local := (now() AT TIME ZONE ''America/Sao_Paulo'')::date';
    v_replacement := '    IF p_search IS NOT NULL AND length(trim(p_search)) > 50 THEN
        RAISE EXCEPTION ''A pesquisa excede o limite permitido.'' USING ERRCODE = ''22023'';
    END IF;

' || v_marker;
    v_occurrences := (length(v_definition) - length(replace(v_definition, v_marker, ''))) / length(v_marker);
    IF v_occurrences <> 1 THEN RAISE EXCEPTION 'Ponto de validação da busca no ranking de desafios inesperado: %', v_occurrences; END IF;
    v_definition := replace(v_definition, v_marker, v_replacement);
    EXECUTE v_definition;
END;
$migration$;
