-- Recupera provas históricas de conquistas anteriores à implantação das molduras.
-- O título "unbroken" já representa 50 vitórias consecutivas nos desafios.
insert into private.user_profile_frame_unlocks (user_id, frame_id)
select user_id, 'darkness'
from public.user_achievements
where achievement_key = 'unbroken'
on conflict (user_id, frame_id) do nothing;

-- Planos e contratos preservados comprovam que a conta já atuou como professor.
insert into private.user_profile_frame_unlocks (user_id, frame_id)
select historic.teacher_id, 'crystal'
from (
    select teacher_id from public.teacher_plans
    union
    select teacher_id from public.teacher_contracts
) historic
where historic.teacher_id is not null
on conflict (user_id, frame_id) do nothing;
