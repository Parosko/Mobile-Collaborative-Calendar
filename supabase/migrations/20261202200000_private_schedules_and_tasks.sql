ALTER TABLE public.schedules
  ADD COLUMN IF NOT EXISTS is_private boolean NOT NULL DEFAULT false;

ALTER TABLE public.tasks
  ADD COLUMN IF NOT EXISTS is_private boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.prevent_group_item_creator_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $function$
BEGIN
  IF NEW.created_by IS DISTINCT FROM OLD.created_by THEN
    RAISE EXCEPTION 'Item creator cannot be changed'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.prevent_group_item_creator_change()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS schedules_prevent_creator_change
  ON public.schedules;
CREATE TRIGGER schedules_prevent_creator_change
BEFORE UPDATE OF created_by ON public.schedules
FOR EACH ROW EXECUTE FUNCTION public.prevent_group_item_creator_change();

DROP TRIGGER IF EXISTS tasks_prevent_creator_change
  ON public.tasks;
CREATE TRIGGER tasks_prevent_creator_change
BEFORE UPDATE OF created_by ON public.tasks
FOR EACH ROW EXECUTE FUNCTION public.prevent_group_item_creator_change();

DROP POLICY IF EXISTS schedules_private_access_guard
  ON public.schedules;
CREATE POLICY schedules_private_access_guard
ON public.schedules
AS RESTRICTIVE
FOR ALL
TO public
USING (
  public.is_group_member(group_id)
  AND (NOT is_private OR created_by = (SELECT auth.uid()))
)
WITH CHECK (
  public.is_group_member(group_id)
  AND (NOT is_private OR created_by = (SELECT auth.uid()))
);

ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tasks_select_group_members
  ON public.tasks;
CREATE POLICY tasks_select_group_members
ON public.tasks
FOR SELECT
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS tasks_insert_group_members
  ON public.tasks;
CREATE POLICY tasks_insert_group_members
ON public.tasks
FOR INSERT
TO authenticated
WITH CHECK (
  public.is_group_member(group_id)
  AND created_by = (SELECT auth.uid())
);

DROP POLICY IF EXISTS tasks_update_group_members
  ON public.tasks;
CREATE POLICY tasks_update_group_members
ON public.tasks
FOR UPDATE
TO authenticated
USING (public.is_group_member(group_id))
WITH CHECK (public.is_group_member(group_id));

DROP POLICY IF EXISTS tasks_delete_group_members
  ON public.tasks;
CREATE POLICY tasks_delete_group_members
ON public.tasks
FOR DELETE
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS tasks_private_access_guard
  ON public.tasks;
CREATE POLICY tasks_private_access_guard
ON public.tasks
AS RESTRICTIVE
FOR ALL
TO public
USING (
  public.is_group_member(group_id)
  AND (NOT is_private OR created_by = (SELECT auth.uid()))
)
WITH CHECK (
  public.is_group_member(group_id)
  AND (NOT is_private OR created_by = (SELECT auth.uid()))
);

DROP POLICY IF EXISTS group_activity_logs_restrict_select_members
  ON public.group_activity_logs;
CREATE POLICY group_activity_logs_restrict_select_members
ON public.group_activity_logs
AS RESTRICTIVE
FOR SELECT
TO public
USING (
  public.is_group_member(group_id)
  AND (
    NOT (
      COALESCE((after_data ->> 'is_private')::boolean, false)
      OR COALESCE((before_data ->> 'is_private')::boolean, false)
    )
    OR COALESCE(
      after_data ->> 'created_by',
      before_data ->> 'created_by'
    ) = (SELECT auth.uid())::text
  )
);
