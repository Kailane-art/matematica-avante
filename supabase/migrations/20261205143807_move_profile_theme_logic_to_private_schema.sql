CREATE OR REPLACE FUNCTION private.ma_get_my_profile_theme()
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    v_color text;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'authentication_required' USING ERRCODE = '28000';
    END IF;
    IF NOT private.ma_check_current_account_access() THEN
        RAISE EXCEPTION 'Conta sem permissão de acesso.' USING ERRCODE = '42501';
    END IF;
    IF NOT private.ma_user_has_active_premium(v_user_id) THEN
        RETURN 'blue';
    END IF;
    SELECT accent_color INTO v_color
    FROM private.user_profile_themes
    WHERE user_id = v_user_id;
    RETURN COALESCE(v_color, 'blue');
END;
$function$;

CREATE OR REPLACE FUNCTION private.ma_set_my_profile_theme(p_accent_color text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    v_color text := lower(trim(COALESCE(p_accent_color, '')));
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'authentication_required' USING ERRCODE = '28000';
    END IF;
    IF NOT private.ma_check_current_account_access() THEN
        RAISE EXCEPTION 'Conta sem permissão de acesso.' USING ERRCODE = '42501';
    END IF;
    IF v_color NOT IN ('blue', 'red', 'green', 'yellow', 'orange', 'graphite') THEN
        RAISE EXCEPTION 'Cor de perfil inválida.' USING ERRCODE = '22023';
    END IF;
    IF NOT private.ma_user_has_active_premium(v_user_id) THEN
        RAISE EXCEPTION 'A personalização de perfil exige acesso Premium.' USING ERRCODE = '42501';
    END IF;
    INSERT INTO private.user_profile_themes (user_id, accent_color, updated_at)
    VALUES (v_user_id, v_color, now())
    ON CONFLICT (user_id)
    DO UPDATE SET accent_color = EXCLUDED.accent_color, updated_at = now();
    RETURN v_color;
END;
$function$;

CREATE OR REPLACE FUNCTION private.ma_get_public_profile_theme(p_username text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT CASE
        WHEN private.ma_user_has_active_premium(p.id)
            THEN COALESCE(t.accent_color, 'blue')
        ELSE 'blue'
    END
    FROM public.profiles p
    LEFT JOIN private.user_profile_themes t ON t.user_id = p.id
    WHERE auth.uid() IS NOT NULL
      AND lower(p.username) = lower(trim(p_username))
      AND (
          NOT EXISTS (
              SELECT 1
              FROM public.account_restrictions ar
              WHERE ar.user_id = p.id
                AND ar.restriction_type = 'pending_deletion'
          )
          OR EXISTS (
              SELECT 1
              FROM public.profiles viewer
              WHERE viewer.id = auth.uid()
                AND viewer.tipo_usuario = 'dev'
          )
      )
      AND (SELECT private.ma_check_current_account_access())
    LIMIT 1;
$function$;

GRANT USAGE ON SCHEMA private TO authenticated;
REVOKE ALL ON FUNCTION private.ma_get_my_profile_theme() FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION private.ma_set_my_profile_theme(text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION private.ma_get_public_profile_theme(text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION private.ma_get_my_profile_theme() TO authenticated;
GRANT EXECUTE ON FUNCTION private.ma_set_my_profile_theme(text) TO authenticated;
GRANT EXECUTE ON FUNCTION private.ma_get_public_profile_theme(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.ma_get_my_profile_theme()
RETURNS text LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.ma_get_my_profile_theme(); $function$;

CREATE OR REPLACE FUNCTION public.ma_set_my_profile_theme(p_accent_color text)
RETURNS text LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.ma_set_my_profile_theme(p_accent_color); $function$;

CREATE OR REPLACE FUNCTION public.get_public_profile_theme(p_username text)
RETURNS text LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $function$ SELECT private.ma_get_public_profile_theme(p_username); $function$;

REVOKE ALL ON FUNCTION public.ma_get_my_profile_theme() FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.ma_set_my_profile_theme(text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.get_public_profile_theme(text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.ma_get_my_profile_theme() TO authenticated;
GRANT EXECUTE ON FUNCTION public.ma_set_my_profile_theme(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_public_profile_theme(text) TO authenticated;
