-- Desbloqueio permanente e seguro das molduras de perfil.
-- As concessões são feitas no banco, sem depender do navegador do usuário.

create table private.user_profile_frame_unlocks (
    user_id uuid not null references auth.users(id) on delete cascade,
    frame_id text not null check (frame_id in ('bronze', 'silver', 'gold', 'crystal', 'darkness')),
    unlocked_at timestamptz not null default now(),
    primary key (user_id, frame_id)
);

alter table private.user_profile_frame_unlocks enable row level security;
revoke all on table private.user_profile_frame_unlocks from public, anon, authenticated;

create or replace function private.ma_unlock_profile_frame(p_user_id uuid, p_frame_id text)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_inserted integer;
begin
    if p_user_id is null
       or p_frame_id not in ('bronze', 'silver', 'gold', 'crystal', 'darkness') then
        return false;
    end if;

    insert into private.user_profile_frame_unlocks (user_id, frame_id)
    values (p_user_id, p_frame_id)
    on conflict (user_id, frame_id) do nothing;

    get diagnostics v_inserted = row_count;
    return v_inserted > 0;
end;
$function$;

revoke all on function private.ma_unlock_profile_frame(uuid, text) from public, anon, authenticated;

create or replace function private.ma_sync_level_profile_frames()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_user_id uuid := new.user_id;
begin
    if new.completed is distinct from true then
        return new;
    end if;

    if new.level_number = 1 and (
        select count(distinct phase_number)
        from public.user_level_progress
        where user_id = v_user_id and level_number = 1 and completed = true
    ) >= 5 then
        perform private.ma_unlock_profile_frame(v_user_id, 'bronze');
    end if;

    if new.level_number = 2 and (
        select count(distinct phase_number)
        from public.user_level_progress
        where user_id = v_user_id and level_number = 2 and completed = true
    ) >= 10 then
        perform private.ma_unlock_profile_frame(v_user_id, 'silver');
    end if;

    if new.level_number = 3 and (
        select count(distinct phase_number)
        from public.user_level_progress
        where user_id = v_user_id and level_number = 3 and completed = true
    ) >= 10 then
        perform private.ma_unlock_profile_frame(v_user_id, 'gold');
    end if;

    return new;
end;
$function$;

revoke all on function private.ma_sync_level_profile_frames() from public, anon, authenticated;

create trigger ma_sync_level_profile_frames
after insert or update of completed on public.user_level_progress
for each row
when (new.completed = true)
execute function private.ma_sync_level_profile_frames();

create or replace function private.ma_sync_teacher_profile_frame()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
    if new.tipo_usuario = 'professor'
       or coalesce(new.status_professor, 'nao_solicitado') = 'aprovado' then
        perform private.ma_unlock_profile_frame(new.id, 'crystal');
    end if;
    return new;
end;
$function$;

revoke all on function private.ma_sync_teacher_profile_frame() from public, anon, authenticated;

create trigger ma_sync_teacher_profile_frame
after insert or update of tipo_usuario, status_professor on public.profiles
for each row
execute function private.ma_sync_teacher_profile_frame();

create or replace function private.ma_sync_darkness_profile_frame(p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
    v_winner_id uuid;
    v_streak integer := 0;
begin
    if p_user_id is null then
        return false;
    end if;

    for v_winner_id in
        select winner_id
        from private.friend_challenges
        where status = 'completed'
          and (challenger_id = p_user_id or opponent_id = p_user_id)
        order by completed_at desc nulls last, created_at desc
    loop
        if v_winner_id is distinct from p_user_id then
            exit;
        end if;

        v_streak := v_streak + 1;
        if v_streak >= 50 then
            return private.ma_unlock_profile_frame(p_user_id, 'darkness');
        end if;
    end loop;

    return false;
end;
$function$;

revoke all on function private.ma_sync_darkness_profile_frame(uuid) from public, anon, authenticated;

create or replace function private.ma_sync_darkness_profile_frame_trigger()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
    if new.status = 'completed' then
        perform private.ma_sync_darkness_profile_frame(new.challenger_id);
        perform private.ma_sync_darkness_profile_frame(new.opponent_id);
    end if;
    return new;
end;
$function$;

revoke all on function private.ma_sync_darkness_profile_frame_trigger() from public, anon, authenticated;

create trigger ma_sync_darkness_profile_frame
after insert or update of status, winner_id on private.friend_challenges
for each row
when (new.status = 'completed')
execute function private.ma_sync_darkness_profile_frame_trigger();

-- Concede retroativamente as molduras cujos requisitos já foram cumpridos.
insert into private.user_profile_frame_unlocks (user_id, frame_id)
select user_id, 'bronze'
from public.user_level_progress
where level_number = 1 and completed = true
group by user_id
having count(distinct phase_number) >= 5
on conflict do nothing;

insert into private.user_profile_frame_unlocks (user_id, frame_id)
select user_id, 'silver'
from public.user_level_progress
where level_number = 2 and completed = true
group by user_id
having count(distinct phase_number) >= 10
on conflict do nothing;

insert into private.user_profile_frame_unlocks (user_id, frame_id)
select user_id, 'gold'
from public.user_level_progress
where level_number = 3 and completed = true
group by user_id
having count(distinct phase_number) >= 10
on conflict do nothing;

insert into private.user_profile_frame_unlocks (user_id, frame_id)
select id, 'crystal'
from public.profiles
where tipo_usuario = 'professor'
   or status_professor = 'aprovado'
on conflict do nothing;

do $block$
declare
    v_user record;
begin
    for v_user in
        select challenger_id as user_id from private.friend_challenges where status = 'completed'
        union
        select opponent_id as user_id from private.friend_challenges where status = 'completed'
    loop
        perform private.ma_sync_darkness_profile_frame(v_user.user_id);
    end loop;
end;
$block$;

-- Remove seleções antigas que não correspondem a uma conquista real.
delete from private.user_profile_frame_preferences pref
where not exists (
    select 1
    from private.user_profile_frame_unlocks unlocked
    where unlocked.user_id = pref.user_id
      and unlocked.frame_id = pref.frame_id
);

create or replace function private.ma_get_my_profile_frame_unlocks()
returns text[]
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
    v_user_id uuid := auth.uid();
    v_frames text[];
begin
    if v_user_id is null then
        raise exception 'authentication_required' using errcode = '28000';
    end if;

    if not private.ma_check_current_account_access() then
        raise exception 'Conta sem permissão de acesso.' using errcode = '42501';
    end if;

    select coalesce(array_agg(frame_id order by
        case frame_id
            when 'bronze' then 1
            when 'silver' then 2
            when 'gold' then 3
            when 'crystal' then 4
            when 'darkness' then 5
        end
    ), array[]::text[])
    into v_frames
    from private.user_profile_frame_unlocks
    where user_id = v_user_id;

    return v_frames;
end;
$function$;

revoke all on function private.ma_get_my_profile_frame_unlocks() from public, anon, authenticated;
grant execute on function private.ma_get_my_profile_frame_unlocks() to authenticated;

create or replace function public.ma_get_my_profile_frame_unlocks()
returns text[]
language sql
stable
set search_path to ''
as $function$
    select private.ma_get_my_profile_frame_unlocks();
$function$;

revoke all on function public.ma_get_my_profile_frame_unlocks() from public, anon;
grant execute on function public.ma_get_my_profile_frame_unlocks() to authenticated;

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
        delete from private.user_profile_frame_preferences
         where user_id = v_user_id;
        return null;
    end if;

    if v_frame_id not in ('bronze', 'silver', 'gold', 'darkness', 'crystal') then
        raise exception 'Moldura inválida.' using errcode = '22023';
    end if;

    if not exists (
        select 1
        from private.user_profile_frame_unlocks
        where user_id = v_user_id and frame_id = v_frame_id
    ) then
        raise exception 'Você ainda não desbloqueou esta moldura.' using errcode = '42501';
    end if;

    insert into private.user_profile_frame_preferences (user_id, frame_id, updated_at)
    values (v_user_id, v_frame_id, now())
    on conflict (user_id)
    do update set frame_id = excluded.frame_id, updated_at = now();

    return v_frame_id;
end;
$function$;

revoke all on function private.ma_set_my_profile_frame(text) from public, anon, authenticated;
grant execute on function private.ma_set_my_profile_frame(text) to authenticated;
