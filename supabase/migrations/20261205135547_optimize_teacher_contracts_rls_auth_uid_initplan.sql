
ALTER POLICY "Alunos e professores visualizam suas contratações"
ON public.teacher_contracts
USING (
  (SELECT auth.uid()) = student_id
  OR (SELECT auth.uid()) = teacher_id
);
