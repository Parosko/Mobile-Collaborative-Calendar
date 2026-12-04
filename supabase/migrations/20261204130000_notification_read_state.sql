CREATE TABLE public.group_activity_reads (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  last_read_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT group_activity_reads_pkey PRIMARY KEY (user_id, group_id)
);

ALTER TABLE public.group_activity_reads ENABLE ROW LEVEL SECURITY;

CREATE POLICY group_activity_reads_select_own
ON public.group_activity_reads
FOR SELECT
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND public.is_group_member(group_id)
);

CREATE POLICY group_activity_reads_insert_own
ON public.group_activity_reads
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND public.is_group_member(group_id)
);

CREATE POLICY group_activity_reads_update_own
ON public.group_activity_reads
FOR UPDATE
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND public.is_group_member(group_id)
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND public.is_group_member(group_id)
);

REVOKE ALL ON public.group_activity_reads FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.group_activity_reads TO authenticated;

INSERT INTO public.group_activity_reads (user_id, group_id, last_read_at)
SELECT user_id, group_id, now()
FROM public.group_members
ON CONFLICT (user_id, group_id) DO NOTHING;

CREATE TABLE public.attendance_reminder_reads (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  schedule_id uuid NOT NULL REFERENCES public.schedules(id) ON DELETE CASCADE,
  class_date date NOT NULL,
  read_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT attendance_reminder_reads_pkey
    PRIMARY KEY (user_id, schedule_id, class_date)
);

ALTER TABLE public.attendance_reminder_reads ENABLE ROW LEVEL SECURITY;

CREATE POLICY attendance_reminder_reads_select_own
ON public.attendance_reminder_reads
FOR SELECT
TO authenticated
USING (user_id = (SELECT auth.uid()));

CREATE POLICY attendance_reminder_reads_insert_own
ON public.attendance_reminder_reads
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.user_id = (SELECT auth.uid())
      AND course_settings.schedule_id = attendance_reminder_reads.schedule_id
      AND course_settings.attendance_enabled
  )
);

CREATE POLICY attendance_reminder_reads_update_own
ON public.attendance_reminder_reads
FOR UPDATE
TO authenticated
USING (user_id = (SELECT auth.uid()))
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.user_id = (SELECT auth.uid())
      AND course_settings.schedule_id = attendance_reminder_reads.schedule_id
      AND course_settings.attendance_enabled
  )
);

REVOKE ALL ON public.attendance_reminder_reads FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE
  ON public.attendance_reminder_reads
  TO authenticated;

CREATE OR REPLACE FUNCTION public.get_unread_group_activity_group_ids(
  p_group_ids uuid[]
)
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT DISTINCT activity.group_id
  FROM public.group_activity_logs AS activity
  JOIN public.group_members AS membership
    ON membership.group_id = activity.group_id
   AND membership.user_id = (SELECT auth.uid())
  LEFT JOIN public.group_activity_reads AS read_state
    ON read_state.group_id = activity.group_id
   AND read_state.user_id = (SELECT auth.uid())
  WHERE activity.group_id = ANY(COALESCE(p_group_ids, ARRAY[]::uuid[]))
    AND activity.created_at > COALESCE(
      read_state.last_read_at,
      membership.joined_at
    )
    AND activity.actor_id IS DISTINCT FROM (SELECT auth.uid());
$function$;

REVOKE ALL ON FUNCTION public.get_unread_group_activity_group_ids(uuid[])
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE
  ON FUNCTION public.get_unread_group_activity_group_ids(uuid[])
  TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_group_activity_read(p_group_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO public.group_activity_reads (user_id, group_id, last_read_at)
  VALUES ((SELECT auth.uid()), p_group_id, now())
  ON CONFLICT (user_id, group_id)
  DO UPDATE SET last_read_at = EXCLUDED.last_read_at;
END;
$function$;

REVOKE ALL ON FUNCTION public.mark_group_activity_read(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mark_group_activity_read(uuid)
  TO authenticated;
