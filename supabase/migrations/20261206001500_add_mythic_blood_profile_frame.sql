-- Moldura Mítica Aura Sanguínea. O critério replica a sequência de derrotas de The Fallen.
alter table private.user_profile_frame_unlocks drop constraint if exists user_profile_frame_unlocks_frame_id_check;
alter table private.user_profile_frame_unlocks add constraint user_profile_frame_unlocks_frame_id_check
check (frame_id = any (array['bronze','silver','gold','crystal','darkness','blood','celestial']));
alter table private.user_profile_frame_preferences drop constraint if exists user_profile_frame_preferences_frame_id_check;
alter table private.user_profile_frame_preferences add constraint user_profile_frame_preferences_frame_id_check
check (frame_id = any (array['bronze','silver','gold','crystal','darkness','blood','celestial']));

create or replace function private.ma_unlock_profile_frame(p_user_id uuid,p_frame_id text)
returns boolean language plpgsql security definer set search_path to ''
as $function$
declare v_inserted integer;
begin
 if p_user_id is null or p_frame_id not in ('bronze','silver','gold','crystal','darkness','blood','celestial') then return false; end if;
 insert into private.user_profile_frame_unlocks(user_id,frame_id) values(p_user_id,p_frame_id)
 on conflict(user_id,frame_id) do nothing;
 get diagnostics v_inserted=row_count;
 return v_inserted>0;
end;
$function$;
revoke all on function private.ma_unlock_profile_frame(uuid,text) from public,anon,authenticated;

create or replace function private.ma_get_my_profile_frame_unlocks()
returns text[] language plpgsql stable security definer set search_path to ''
as $function$
declare v_user_id uuid:=auth.uid(); v_frames text[];
begin
 if v_user_id is null then raise exception 'authentication_required' using errcode='28000'; end if;
 if not private.ma_check_current_account_access() then raise exception 'Conta sem permissão de acesso.' using errcode='42501'; end if;
 select coalesce(array_agg(frame_id order by case frame_id
  when 'bronze' then 1 when 'silver' then 2 when 'gold' then 3 when 'crystal' then 4
  when 'darkness' then 5 when 'blood' then 6 when 'celestial' then 7 else 99 end),array[]::text[])
 into v_frames from private.user_profile_frame_unlocks where user_id=v_user_id;
 return v_frames;
end;
$function$;
revoke all on function private.ma_get_my_profile_frame_unlocks() from public,anon,authenticated;
grant execute on function private.ma_get_my_profile_frame_unlocks() to authenticated;

create or replace function private.ma_set_my_profile_frame(p_frame_id text)
returns text language plpgsql security definer set search_path to ''
as $function$
declare v_user_id uuid:=auth.uid(); v_frame_id text:=nullif(btrim(p_frame_id),'');
begin
 if v_user_id is null then raise exception 'authentication_required' using errcode='28000'; end if;
 if not private.ma_check_current_account_access() then raise exception 'Conta sem permissão de acesso.' using errcode='42501'; end if;
 if v_frame_id is null then delete from private.user_profile_frame_preferences where user_id=v_user_id; return null; end if;
 if v_frame_id not in ('bronze','silver','gold','crystal','darkness','blood','celestial') then raise exception 'Moldura inválida.' using errcode='22023'; end if;
 if not exists(select 1 from private.user_profile_frame_unlocks where user_id=v_user_id and frame_id=v_frame_id) then
  raise exception 'Você ainda não desbloqueou esta moldura.' using errcode='42501';
 end if;
 insert into private.user_profile_frame_preferences(user_id,frame_id,updated_at) values(v_user_id,v_frame_id,now())
 on conflict(user_id) do update set frame_id=excluded.frame_id,updated_at=now();
 return v_frame_id;
end;
$function$;
revoke all on function private.ma_set_my_profile_frame(text) from public,anon,authenticated;
grant execute on function private.ma_set_my_profile_frame(text) to authenticated;

-- Mesma classificação, ordenação e regra de sequência da função que concede The Fallen.
create or replace function private.ma_sync_blood_profile_frame(p_user_id uuid)
returns boolean language plpgsql security definer set search_path to ''
as $function$
declare v_result record; v_streak_type text:=null; v_streak integer:=0;
begin
 if p_user_id is null then return false; end if;
 for v_result in
  select case when c.winner_id=p_user_id then 'win' when c.winner_id is null then 'draw' else 'loss' end as outcome
  from private.friend_challenges c
  where c.status='completed' and p_user_id in (c.challenger_id,c.opponent_id)
  order by c.completed_at desc nulls last,c.created_at desc,c.id desc
 loop
  if v_streak_type is null then v_streak_type:=v_result.outcome; end if;
  if v_result.outcome<>v_streak_type then exit; end if;
  v_streak:=v_streak+1;
 end loop;
 if v_streak_type='loss' and v_streak>=50 then return private.ma_unlock_profile_frame(p_user_id,'blood'); end if;
 return false;
end;
$function$;
revoke all on function private.ma_sync_blood_profile_frame(uuid) from public,anon,authenticated;

create or replace function private.ma_sync_blood_profile_frame_trigger()
returns trigger language plpgsql security definer set search_path to ''
as $function$
begin
 if new.status='completed' then
  perform private.ma_sync_blood_profile_frame(new.challenger_id);
  perform private.ma_sync_blood_profile_frame(new.opponent_id);
 end if;
 return new;
end;
$function$;
revoke all on function private.ma_sync_blood_profile_frame_trigger() from public,anon,authenticated;
drop trigger if exists ma_sync_blood_profile_frame on private.friend_challenges;
create trigger ma_sync_blood_profile_frame after insert or update of status on private.friend_challenges
for each row when (new.status='completed') execute function private.ma_sync_blood_profile_frame_trigger();

-- O título The Fallen é concedido pelo verificador oficial com o mesmo requisito.
insert into private.user_profile_frame_unlocks(user_id,frame_id)
select user_id,'blood' from public.user_achievements where achievement_key='the_fallen'
on conflict(user_id,frame_id) do nothing;

create or replace function public.ma_admin_get_user_profile_frames(p_actor_id uuid,p_target_user_id uuid)
returns text[] language plpgsql security definer set search_path to ''
as $function$
declare v_actor_type text; v_frames text[];
begin
 if p_actor_id is null or p_target_user_id is null then raise exception 'Parâmetros inválidos.'; end if;
 select tipo_usuario into v_actor_type from public.profiles where id=p_actor_id;
 if v_actor_type is distinct from 'dev' then raise exception 'Somente contas DEV podem consultar molduras administrativas.' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles where id=p_target_user_id) then raise exception 'Usuário de destino não encontrado.'; end if;
 select coalesce(array_agg(frame_id order by case frame_id
  when 'bronze' then 1 when 'silver' then 2 when 'gold' then 3 when 'crystal' then 4
  when 'darkness' then 5 when 'blood' then 6 when 'celestial' then 7 else 99 end),array[]::text[])
 into v_frames from private.user_profile_frame_unlocks where user_id=p_target_user_id;
 return v_frames;
end;
$function$;
revoke all on function public.ma_admin_get_user_profile_frames(uuid,uuid) from public,anon,authenticated;
grant execute on function public.ma_admin_get_user_profile_frames(uuid,uuid) to service_role;

create or replace function public.ma_admin_set_user_profile_frame(p_actor_id uuid,p_target_user_id uuid,p_frame_id text,p_grant boolean)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare v_actor_type text; v_username text; v_changed boolean:=false; v_frame_name text;
begin
 if p_actor_id is null or p_target_user_id is null or p_grant is null
  or p_frame_id not in ('bronze','silver','gold','crystal','darkness','blood','celestial') then raise exception 'Parâmetros de moldura inválidos.'; end if;
 select tipo_usuario into v_actor_type from public.profiles where id=p_actor_id;
 if v_actor_type is distinct from 'dev' then raise exception 'Somente contas DEV podem administrar molduras.' using errcode='42501'; end if;
 select username into v_username from public.profiles where id=p_target_user_id;
 if not found then raise exception 'Usuário de destino não encontrado.'; end if;
 if p_target_user_id='356e82f3-2ad0-4932-bc2c-e328bc7066d2'::uuid and p_actor_id<>'356e82f3-2ad0-4932-bc2c-e328bc7066d2'::uuid then
  raise exception 'Somente a DEV principal pode administrar molduras da conta principal.' using errcode='42501';
 end if;
 v_frame_name:=case p_frame_id when 'bronze' then 'Bronze' when 'silver' then 'Prata' when 'gold' then 'Ouro'
  when 'crystal' then 'Cristalina Docente' when 'darkness' then 'Aura das Trevas'
  when 'blood' then 'Aura Sanguínea' when 'celestial' then 'Aura Celestial' end;
 if p_grant then
  insert into private.user_profile_frame_unlocks(user_id,frame_id) values(p_target_user_id,p_frame_id) on conflict(user_id,frame_id) do nothing;
  v_changed:=found;
 else
  delete from private.user_profile_frame_unlocks where user_id=p_target_user_id and frame_id=p_frame_id;
  v_changed:=found;
  delete from private.user_profile_frame_preferences where user_id=p_target_user_id and frame_id=p_frame_id;
 end if;
 if v_changed then
  insert into public.admin_progress_audit(actor_id,target_user_id,action,achievement_key,previous_value,new_value)
  values(p_actor_id,p_target_user_id,case when p_grant then 'frame_granted' else 'frame_revoked' end,'frame:'||p_frame_id,
   jsonb_build_object('unlocked',not p_grant),jsonb_build_object('unlocked',p_grant,'frame_name',v_frame_name));
 end if;
 return jsonb_build_object('success',true,'changed',v_changed,'username',v_username,'frame_id',p_frame_id,'frame_name',v_frame_name,'granted',p_grant);
end;
$function$;
revoke all on function public.ma_admin_set_user_profile_frame(uuid,uuid,text,boolean) from public,anon,authenticated;
grant execute on function public.ma_admin_set_user_profile_frame(uuid,uuid,text,boolean) to service_role;
