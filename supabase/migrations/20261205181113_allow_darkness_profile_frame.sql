-- Allow the Mythic Darkness frame in the server-side setter.
CREATE OR REPLACE FUNCTION private.ma_set_my_profile_frame(p_frame_id text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
    v_user_id uuid := auth.uid();
    v_frame_id text := nullif(lower(trim(coalesce(p_frame_id, ''))), '');
begin
    if v_user_id is null then
        raise exception 'authentication_required' using errcode = '28000';
    end if;

    if not private.ma_check_current_account_access() then
        raise exception 'Conta sem permissão de acesso.' using errcode = '42501';
    end if;

    if v_frame_id is null then
        delete from private.user_profile_frame_preferences
         where user_id = v_user_id;
        return null;
    end if;

    if v_frame_id not in ('bronze', 'silver', 'gold', 'darkness') then
        raise exception 'Moldura inválida.' using errcode = '22023';
    end if;

    -- Todas as molduras cadastradas nesta etapa permanecem disponíveis.
    -- Regras de desbloqueio serão implementadas separadamente.
    insert into private.user_profile_frame_preferences (user_id, frame_id, updated_at)
    values (v_user_id, v_frame_id, now())
    on conflict (user_id)
    do update set frame_id = excluded.frame_id, updated_at = now();

    return v_frame_id;
end;
$function$;
