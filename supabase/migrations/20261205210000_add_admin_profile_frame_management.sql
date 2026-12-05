-- Administração de molduras pelo módulo XP, níveis, troféus e títulos.
alter table public.admin_progress_audit
  drop constraint if exists admin_progress_audit_action_check;

alter table public.admin_progress_audit
  add constraint admin_progress_audit_action_check
  check (action = any (array[
    'xp_added','xp_removed',
    'achievement_granted','achievement_revoked',
    'trophy_added','trophy_removed',
    'frame_granted','frame_revoked'
  ]));

create or replace function public.ma_admin_get_user_profile_frames(
  p_actor_id uuid,
  p_target_user_id uuid
)
returns text[]
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor_type text;
  v_frames text[];
begin
  if p_actor_id is null or p_target_user_id is null then
    raise exception 'Parâmetros inválidos.';
  end if;

  select tipo_usuario into v_actor_type
  from public.profiles where id = p_actor_id;
  if v_actor_type is distinct from 'dev' then
    raise exception 'Somente contas DEV podem consultar molduras administrativas.' using errcode='42501';
  end if;

  if not exists (select 1 from public.profiles where id=p_target_user_id) then
    raise exception 'Usuário de destino não encontrado.';
  end if;

  select coalesce(array_agg(frame_id order by
    case frame_id
      when 'bronze' then 1 when 'silver' then 2 when 'gold' then 3
      when 'crystal' then 4 when 'darkness' then 5 else 99
    end
  ), array[]::text[])
  into v_frames
  from private.user_profile_frame_unlocks
  where user_id=p_target_user_id;

  return v_frames;
end;
$function$;

revoke all on function public.ma_admin_get_user_profile_frames(uuid,uuid) from public, anon, authenticated;
grant execute on function public.ma_admin_get_user_profile_frames(uuid,uuid) to service_role;

create or replace function public.ma_admin_set_user_profile_frame(
  p_actor_id uuid,
  p_target_user_id uuid,
  p_frame_id text,
  p_grant boolean
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor_type text;
  v_username text;
  v_changed boolean := false;
  v_frame_name text;
begin
  if p_actor_id is null or p_target_user_id is null or p_grant is null
     or p_frame_id not in ('bronze','silver','gold','crystal','darkness') then
    raise exception 'Parâmetros de moldura inválidos.';
  end if;

  select tipo_usuario into v_actor_type
  from public.profiles where id=p_actor_id;
  if v_actor_type is distinct from 'dev' then
    raise exception 'Somente contas DEV podem administrar molduras.' using errcode='42501';
  end if;

  select username into v_username
  from public.profiles where id=p_target_user_id;
  if not found then
    raise exception 'Usuário de destino não encontrado.';
  end if;

  if p_target_user_id='356e82f3-2ad0-4932-bc2c-e328bc7066d2'::uuid
     and p_actor_id<>'356e82f3-2ad0-4932-bc2c-e328bc7066d2'::uuid then
    raise exception 'Somente a DEV principal pode administrar molduras da conta principal.' using errcode='42501';
  end if;

  v_frame_name := case p_frame_id
    when 'bronze' then 'Bronze'
    when 'silver' then 'Prata'
    when 'gold' then 'Ouro'
    when 'crystal' then 'Cristalina Docente'
    when 'darkness' then 'Aura das Trevas'
  end;

  if p_grant then
    insert into private.user_profile_frame_unlocks(user_id,frame_id)
    values(p_target_user_id,p_frame_id)
    on conflict(user_id,frame_id) do nothing;
    v_changed := found;
  else
    delete from private.user_profile_frame_unlocks
    where user_id=p_target_user_id and frame_id=p_frame_id;
    v_changed := found;

    delete from private.user_profile_frame_preferences
    where user_id=p_target_user_id and frame_id=p_frame_id;
  end if;

  if v_changed then
    insert into public.admin_progress_audit(
      actor_id,target_user_id,action,achievement_key,previous_value,new_value
    )
    values(
      p_actor_id,p_target_user_id,
      case when p_grant then 'frame_granted' else 'frame_revoked' end,
      'frame:'||p_frame_id,
      jsonb_build_object('unlocked',not p_grant),
      jsonb_build_object('unlocked',p_grant,'frame_name',v_frame_name)
    );
  end if;

  return jsonb_build_object(
    'success',true,'changed',v_changed,'username',v_username,
    'frame_id',p_frame_id,'frame_name',v_frame_name,'granted',p_grant
  );
end;
$function$;

revoke all on function public.ma_admin_set_user_profile_frame(uuid,uuid,text,boolean) from public, anon, authenticated;
grant execute on function public.ma_admin_set_user_profile_frame(uuid,uuid,text,boolean) to service_role;
