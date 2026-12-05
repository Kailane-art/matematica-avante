-- Sistema inicial de molduras de perfil.
-- Bronze e Prata (Comum), Ouro (Rara). Todas ficam temporariamente disponíveis;
-- as regras definitivas de desbloqueio serão adicionadas em migration futura.

create table private.user_profile_frame_preferences (
    user_id uuid primary key references auth.users(id) on delete cascade,
    frame_id text not null check (frame_id in ('bronze', 'silver', 'gold')),
    updated_at timestamptz not null default now()
);

alter table private.user_profile_frame_preferences enable row level security;
revoke all on table private.user_profile_frame_preferences from public, anon, authenticated;

create or replace function private.ma_get_my_profile_frame()
returns text
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
    v_user_id uuid := auth.uid();
    v_frame_id text;
begin
    if v_user_id is null then
        raise exception 'authentication_required' using errcode = '28000';
    end if;

    if not private.ma_check_current_account_access() then
        raise exception 'Conta sem permissão de acesso.' using errcode = '42501';
    end if;

    select frame_id into v_frame_id
      from private.user_profile_frame_preferences
     where user_id = v_user_id;

    return v_frame_id;
end;
$function$;

create or replace function private.ma_set_my_profile_frame(p_frame_id text)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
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
        delete from private.user_profile_frame_preferences where user_id = v_user_id;
        return null;
    end if;

    if v_frame_id not in ('bronze', 'silver', 'gold') then
        raise exception 'Moldura inválida.' using errcode = '22023';
    end if;

    insert into private.user_profile_frame_preferences (user_id, frame_id, updated_at)
    values (v_user_id, v_frame_id, now())
    on conflict (user_id)
    do update set frame_id = excluded.frame_id, updated_at = now();

    return v_frame_id;
end;
$function$;

create or replace function private.ma_get_public_profile_frame(p_username text)
returns text
language sql
stable
security definer
set search_path to ''
as $function$
    select f.frame_id
      from public.profiles p
      join private.user_profile_frame_preferences f on f.user_id = p.id
     where auth.uid() is not null
       and lower(p.username) = lower(trim(p_username))
       and (
            not exists (
                select 1 from public.account_restrictions ar
                 where ar.user_id = p.id
                   and ar.restriction_type = 'pending_deletion'
            )
            or exists (
                select 1 from public.profiles viewer
                 where viewer.id = auth.uid()
                   and viewer.tipo_usuario = 'dev'
            )
       )
       and (select private.ma_check_current_account_access())
     limit 1;
$function$;

revoke all on function private.ma_get_my_profile_frame() from public, anon, authenticated;
revoke all on function private.ma_set_my_profile_frame(text) from public, anon, authenticated;
revoke all on function private.ma_get_public_profile_frame(text) from public, anon, authenticated;
grant execute on function private.ma_get_my_profile_frame() to authenticated;
grant execute on function private.ma_set_my_profile_frame(text) to authenticated;
grant execute on function private.ma_get_public_profile_frame(text) to authenticated;

create or replace function public.ma_get_my_profile_frame()
returns text
language sql
stable
set search_path to ''
as $function$
    select private.ma_get_my_profile_frame();
$function$;

create or replace function public.ma_set_my_profile_frame(p_frame_id text)
returns text
language sql
set search_path to ''
as $function$
    select private.ma_set_my_profile_frame(p_frame_id);
$function$;

create or replace function public.get_public_profile_frame(p_username text)
returns text
language sql
stable
set search_path to ''
as $function$
    select private.ma_get_public_profile_frame(p_username);
$function$;

revoke all on function public.ma_get_my_profile_frame() from public, anon;
revoke all on function public.ma_set_my_profile_frame(text) from public, anon;
revoke all on function public.get_public_profile_frame(text) from public, anon;
grant execute on function public.ma_get_my_profile_frame() to authenticated;
grant execute on function public.ma_set_my_profile_frame(text) to authenticated;
grant execute on function public.get_public_profile_frame(text) to authenticated;
