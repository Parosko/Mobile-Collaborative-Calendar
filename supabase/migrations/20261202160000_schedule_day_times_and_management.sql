ALTER TABLE public.schedules
  ADD COLUMN IF NOT EXISTS day_times jsonb NOT NULL DEFAULT '[]'::jsonb;

UPDATE public.schedules AS s
SET day_times = COALESCE(
  (
    SELECT jsonb_agg(
      jsonb_build_object(
        'day_of_week', day.day_of_week,
        'start_time', to_char(s.start_time, 'HH24:MI'),
        'end_time', to_char(s.end_time, 'HH24:MI')
      )
      ORDER BY day.day_of_week
    )
    FROM unnest(s.days_of_week) AS day(day_of_week)
  ),
  '[]'::jsonb
)
WHERE s.day_times = '[]'::jsonb;

ALTER TABLE public.schedule_changes
  DROP CONSTRAINT IF EXISTS schedule_changes_schedule_id_fkey,
  ADD CONSTRAINT schedule_changes_schedule_id_fkey
    FOREIGN KEY (schedule_id)
    REFERENCES public.schedules(id)
    ON DELETE CASCADE;

DROP POLICY IF EXISTS schedules_update_group_members
  ON public.schedules;
CREATE POLICY schedules_update_group_members
ON public.schedules
FOR UPDATE
TO authenticated
USING (public.is_group_member(group_id))
WITH CHECK (public.is_group_member(group_id));

DROP POLICY IF EXISTS schedules_restrict_update_to_group_members
  ON public.schedules;
CREATE POLICY schedules_restrict_update_to_group_members
ON public.schedules
AS RESTRICTIVE
FOR UPDATE
TO public
USING (public.is_group_member(group_id))
WITH CHECK (public.is_group_member(group_id));

DROP POLICY IF EXISTS schedules_delete_group_members
  ON public.schedules;
CREATE POLICY schedules_delete_group_members
ON public.schedules
FOR DELETE
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS schedules_restrict_delete_to_group_members
  ON public.schedules;
CREATE POLICY schedules_restrict_delete_to_group_members
ON public.schedules
AS RESTRICTIVE
FOR DELETE
TO public
USING (public.is_group_member(group_id));
