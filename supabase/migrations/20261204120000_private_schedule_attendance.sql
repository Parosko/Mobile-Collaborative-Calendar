ALTER TABLE public.course_settings
  ADD COLUMN IF NOT EXISTS schedule_id uuid,
  ADD COLUMN IF NOT EXISTS attendance_enabled boolean NOT NULL DEFAULT false;

ALTER TABLE public.course_settings
  DROP CONSTRAINT IF EXISTS course_settings_schedule_id_fkey;
ALTER TABLE public.course_settings
  ADD CONSTRAINT course_settings_schedule_id_fkey
  FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_course_settings_user_schedule
  ON public.course_settings (user_id, schedule_id);

CREATE UNIQUE INDEX IF NOT EXISTS idx_attendance_setting_date
  ON public.attendance (course_setting_id, class_date);

DO $migration$
DECLARE
  status_type text;
  status_kind "char";
  status_value text;
BEGIN
  SELECT format('%I.%I', ns.nspname, typ.typname), typ.typtype
  INTO status_type, status_kind
  FROM pg_attribute attr
  JOIN pg_class tbl ON tbl.oid = attr.attrelid
  JOIN pg_namespace tbl_ns ON tbl_ns.oid = tbl.relnamespace
  JOIN pg_type typ ON typ.oid = attr.atttypid
  JOIN pg_namespace ns ON ns.oid = typ.typnamespace
  WHERE tbl_ns.nspname = 'public'
    AND tbl.relname = 'attendance'
    AND attr.attname = 'status'
    AND NOT attr.attisdropped;

  IF status_kind = 'e' THEN
    FOREACH status_value IN ARRAY ARRAY['present', 'permission', 'sick', 'absent']
    LOOP
      EXECUTE format(
        'ALTER TYPE %s ADD VALUE IF NOT EXISTS %L',
        status_type,
        status_value
      );
    END LOOP;
  END IF;
END;
$migration$;

ALTER TABLE public.course_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS course_settings_select_own
  ON public.course_settings;
CREATE POLICY course_settings_select_own
ON public.course_settings
FOR SELECT
TO authenticated
USING (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS course_settings_insert_own
  ON public.course_settings;
CREATE POLICY course_settings_insert_own
ON public.course_settings
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND (
    schedule_id IS NULL
    OR EXISTS (
      SELECT 1
      FROM public.schedules
      WHERE schedules.id = course_settings.schedule_id
        AND public.is_group_member(schedules.group_id)
    )
  )
);

DROP POLICY IF EXISTS course_settings_update_own
  ON public.course_settings;
CREATE POLICY course_settings_update_own
ON public.course_settings
FOR UPDATE
TO authenticated
USING (user_id = (SELECT auth.uid()))
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND (
    schedule_id IS NULL
    OR EXISTS (
      SELECT 1
      FROM public.schedules
      WHERE schedules.id = course_settings.schedule_id
        AND public.is_group_member(schedules.group_id)
    )
  )
);

DROP POLICY IF EXISTS course_settings_delete_own
  ON public.course_settings;
CREATE POLICY course_settings_delete_own
ON public.course_settings
FOR DELETE
TO authenticated
USING (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS course_settings_private_access_guard
  ON public.course_settings;
CREATE POLICY course_settings_private_access_guard
ON public.course_settings
AS RESTRICTIVE
FOR ALL
TO public
USING (user_id = (SELECT auth.uid()))
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND (
    schedule_id IS NULL
    OR EXISTS (
      SELECT 1
      FROM public.schedules
      WHERE schedules.id = course_settings.schedule_id
        AND public.is_group_member(schedules.group_id)
    )
  )
);

DROP POLICY IF EXISTS attendance_select_own
  ON public.attendance;
CREATE POLICY attendance_select_own
ON public.attendance
FOR SELECT
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
);

DROP POLICY IF EXISTS attendance_insert_own
  ON public.attendance;
CREATE POLICY attendance_insert_own
ON public.attendance
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
);

DROP POLICY IF EXISTS attendance_update_own
  ON public.attendance;
CREATE POLICY attendance_update_own
ON public.attendance
FOR UPDATE
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
);

DROP POLICY IF EXISTS attendance_delete_own
  ON public.attendance;
CREATE POLICY attendance_delete_own
ON public.attendance
FOR DELETE
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
);

DROP POLICY IF EXISTS attendance_private_access_guard
  ON public.attendance;
CREATE POLICY attendance_private_access_guard
ON public.attendance
AS RESTRICTIVE
FOR ALL
TO public
USING (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.course_settings
    WHERE course_settings.id = attendance.course_setting_id
      AND course_settings.user_id = (SELECT auth.uid())
  )
);
