
-- Trigger-only routines are not public RPC endpoints.
-- Their triggers continue to invoke them; direct EXECUTE is unnecessary.
REVOKE ALL ON FUNCTION public.controlar_username() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.proteger_tipo_usuario() FROM PUBLIC, anon, authenticated;
