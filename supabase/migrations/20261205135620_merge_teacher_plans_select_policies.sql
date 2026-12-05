
DROP POLICY "Professores visualizam os próprios planos" ON public.teacher_plans;
DROP POLICY "Usuários autenticados visualizam planos ativos de professores" ON public.teacher_plans;

CREATE POLICY "Usuários autenticados visualizam planos ativos ou próprios planos"
ON public.teacher_plans
FOR SELECT
TO authenticated
USING (
  is_active = true
  OR (
    teacher_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
        AND p.tipo_usuario = 'professor'
    )
  )
);
