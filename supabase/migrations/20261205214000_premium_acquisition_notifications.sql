-- Registra notificações individuais para cada novo período de Premium.
-- O evento nasce junto com o entitlement e só pode ser consumido pelo próprio usuário.

CREATE TABLE private.user_premium_notifications (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    entitlement_id uuid NOT NULL UNIQUE
        REFERENCES private.user_premium_entitlements(id) ON DELETE CASCADE,
    event_type text NOT NULL CHECK (event_type IN ('acquisition', 'renewal')),
    plan_type text NOT NULL,
    starts_at timestamptz NOT NULL,
    expires_at timestamptz,
    duration_days integer CHECK (duration_days IS NULL OR duration_days > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    delivered_at timestamptz
);

ALTER TABLE private.user_premium_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.user_premium_notifications FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE private.user_premium_notifications TO service_role;

CREATE OR REPLACE FUNCTION private.ma_record_premium_notification()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_event_type text;
    v_duration_days integer;
BEGIN
    SELECT EXISTS (
        SELECT 1
        FROM private.user_premium_entitlements previous
        WHERE previous.user_id = NEW.user_id
          AND previous.id <> NEW.id
          AND previous.created_at < NEW.created_at
          AND previous.revoked_at IS NULL
          AND (previous.expires_at IS NULL OR previous.expires_at >= NEW.starts_at)
    ) INTO v_event_type;

    v_duration_days := CASE
        WHEN NEW.expires_at IS NULL THEN NULL
        ELSE GREATEST(1, CEIL(EXTRACT(EPOCH FROM (NEW.expires_at - NEW.starts_at)) / 86400.0)::integer)
    END;

    INSERT INTO private.user_premium_notifications (
        user_id,
        entitlement_id,
        event_type,
        plan_type,
        starts_at,
        expires_at,
        duration_days
    )
    VALUES (
        NEW.user_id,
        NEW.id,
        CASE WHEN v_event_type THEN 'renewal' ELSE 'acquisition' END,
        NEW.plan_type,
        NEW.starts_at,
        NEW.expires_at,
        v_duration_days
    )
    ON CONFLICT (entitlement_id) DO NOTHING;

    RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.ma_record_premium_notification() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER ma_record_premium_notification_after_insert
AFTER INSERT ON private.user_premium_entitlements
FOR EACH ROW
EXECUTE FUNCTION private.ma_record_premium_notification();

CREATE OR REPLACE FUNCTION public.ma_claim_my_premium_notification()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    v_result jsonb;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'authentication_required' USING ERRCODE = '28000';
    END IF;

    IF NOT private.ma_check_current_account_access() THEN
        RAISE EXCEPTION 'Conta sem permissão de acesso.' USING ERRCODE = '42501';
    END IF;

    WITH pending AS (
        SELECT notification.id
        FROM private.user_premium_notifications notification
        JOIN private.user_premium_entitlements entitlement
          ON entitlement.id = notification.entitlement_id
        WHERE notification.user_id = v_user_id
          AND notification.delivered_at IS NULL
          AND notification.starts_at <= now()
          AND entitlement.revoked_at IS NULL
          AND (entitlement.expires_at IS NULL OR entitlement.expires_at > now())
        ORDER BY notification.starts_at, notification.created_at
        FOR UPDATE OF notification SKIP LOCKED
        LIMIT 1
    ),
    claimed AS (
        UPDATE private.user_premium_notifications notification
        SET delivered_at = now()
        FROM pending
        JOIN private.user_premium_entitlements entitlement
          ON entitlement.id = (
              SELECT candidate.entitlement_id
              FROM private.user_premium_notifications candidate
              WHERE candidate.id = pending.id
          )
        WHERE notification.id = pending.id
        RETURNING
            notification.event_type,
            notification.plan_type,
            notification.starts_at,
            notification.expires_at,
            notification.duration_days
    )
    SELECT jsonb_build_object(
        'event_type', event_type,
        'plan_type', plan_type,
        'starts_at', starts_at,
        'expires_at', expires_at,
        'duration_days', duration_days,
        'permanent', expires_at IS NULL
    )
    INTO v_result
    FROM claimed;

    RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.ma_claim_my_premium_notification() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ma_claim_my_premium_notification() TO authenticated;
