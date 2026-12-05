CREATE OR REPLACE FUNCTION public.ma_is_account_self_deletion_active(p_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_jwt_role text;
BEGIN
  v_jwt_role := COALESCE(
    NULLIF(pg_catalog.current_setting('request.jwt.claim.role', true), ''),
    NULLIF(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'
  );

  IF v_jwt_role IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Acesso não autorizado.'
      USING ERRCODE = '42501';
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM private.account_self_deletions d
    WHERE d.user_id = p_user_id
      AND d.status = 'confirmed'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.ma_is_account_self_deletion_active(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ma_is_account_self_deletion_active(uuid) TO service_role;
