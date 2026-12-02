ALTER TABLE public.schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedule_changes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS schedules_select_group_members
  ON public.schedules;
CREATE POLICY schedules_select_group_members
ON public.schedules
FOR SELECT
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS schedules_restrict_select_to_group_members
  ON public.schedules;
CREATE POLICY schedules_restrict_select_to_group_members
ON public.schedules
AS RESTRICTIVE
FOR SELECT
TO public
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS schedules_insert_group_members
  ON public.schedules;
CREATE POLICY schedules_insert_group_members
ON public.schedules
FOR INSERT
TO authenticated
WITH CHECK (
  public.is_group_member(group_id)
  AND created_by = (SELECT auth.uid())
);

DROP POLICY IF EXISTS schedules_restrict_insert_to_group_members
  ON public.schedules;
CREATE POLICY schedules_restrict_insert_to_group_members
ON public.schedules
AS RESTRICTIVE
FOR INSERT
TO public
WITH CHECK (
  public.is_group_member(group_id)
  AND created_by = (SELECT auth.uid())
);

DROP POLICY IF EXISTS schedule_changes_select_group_members
  ON public.schedule_changes;
CREATE POLICY schedule_changes_select_group_members
ON public.schedule_changes
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
  )
);

DROP POLICY IF EXISTS schedule_changes_restrict_select_to_group_members
  ON public.schedule_changes;
CREATE POLICY schedule_changes_restrict_select_to_group_members
ON public.schedule_changes
AS RESTRICTIVE
FOR SELECT
TO public
USING (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
  )
);
