ALTER TABLE public.task_progress
  DROP CONSTRAINT IF EXISTS task_progress_task_id_fkey;
ALTER TABLE public.task_progress
  ADD CONSTRAINT task_progress_task_id_fkey
  FOREIGN KEY (task_id) REFERENCES public.tasks(id) ON DELETE CASCADE;

ALTER TABLE public.reminders
  DROP CONSTRAINT IF EXISTS reminders_task_id_fkey;
ALTER TABLE public.reminders
  ADD CONSTRAINT reminders_task_id_fkey
  FOREIGN KEY (task_id) REFERENCES public.tasks(id) ON DELETE CASCADE;

CREATE UNIQUE INDEX IF NOT EXISTS idx_task_progress_task_user
  ON public.task_progress (task_id, user_id);

ALTER TABLE public.task_progress ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS task_progress_select_own
  ON public.task_progress;
CREATE POLICY task_progress_select_own
ON public.task_progress
FOR SELECT
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
);

DROP POLICY IF EXISTS task_progress_insert_own
  ON public.task_progress;
CREATE POLICY task_progress_insert_own
ON public.task_progress
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
);

DROP POLICY IF EXISTS task_progress_update_own
  ON public.task_progress;
CREATE POLICY task_progress_update_own
ON public.task_progress
FOR UPDATE
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
);

DROP POLICY IF EXISTS task_progress_delete_own
  ON public.task_progress;
CREATE POLICY task_progress_delete_own
ON public.task_progress
FOR DELETE
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
);

DROP POLICY IF EXISTS task_progress_private_access_guard
  ON public.task_progress;
CREATE POLICY task_progress_private_access_guard
ON public.task_progress
AS RESTRICTIVE
FOR ALL
TO public
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.tasks
    WHERE tasks.id = task_progress.task_id
      AND public.is_group_member(tasks.group_id)
  )
);
