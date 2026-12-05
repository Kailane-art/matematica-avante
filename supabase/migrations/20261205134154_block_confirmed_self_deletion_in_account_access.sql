-- Block confirmed self-deletion accounts at the central RLS access guard.
-- Also expose a service_role-only lookup for the account-admin Edge Function.

CREATE OR REPLACE FUNCTION private.ma_check_current_account_access()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT COALESCE(
    (SELECT auth.uid()) IS NOT NULL
    AND NOT EXISTS (
      SELECT 1
      FROM public.account_restrictions ar
      WHERE ar.user_id = (SELECT auth.uid())
        AND (
          ar.restriction_type = 'pending_deletion'
          OR (
            ar.restriction_type = 'temporary_suspension'
            AND ar.expires_at > pg_catalog.now()
          )
        )
    )
    AND NOT EXISTS (
      SELECT 1
      FROM private.account_self_deletions d
      WHERE d.user_id = (SELECT auth.uid())
        AND d.status = 'confirmed'
        AND d.deletion_expires_at > pg_catalog.now()
    ),
    false
  );
$function$;

CREATE OR REPLACE FUNCTION public.ma_is_account_self_deletion_active(p_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF pg_catalog.current_setting('request.jwt.claim.role', true) IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Acesso não autorizado.'
      USING ERRCODE = '42501';
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM private.account_self_deletions d
    WHERE d.user_id = p_user_id
      AND d.status = 'confirmed'
      AND d.deletion_expires_at > pg_catalog.now()
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.ma_is_account_self_deletion_active(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ma_is_account_self_deletion_active(uuid) TO service_role;
