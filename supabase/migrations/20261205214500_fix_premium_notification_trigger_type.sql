-- Corrige o tipo booleano usado para identificar renovações Premium.
CREATE OR REPLACE FUNCTION private.ma_record_premium_notification()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_has_previous boolean;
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
    ) INTO v_has_previous;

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
        CASE WHEN v_has_previous THEN 'renewal' ELSE 'acquisition' END,
        NEW.plan_type,
        NEW.starts_at,
        NEW.expires_at,
        v_duration_days
    )
    ON CONFLICT (entitlement_id) DO NOTHING;

    RETURN NEW;
END;
$function$;
