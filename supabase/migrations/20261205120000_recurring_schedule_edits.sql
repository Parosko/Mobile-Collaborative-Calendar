ALTER TABLE public.schedule_changes
  ADD COLUMN IF NOT EXISTS new_title text,
  ADD COLUMN IF NOT EXISTS new_description text,
  ADD COLUMN IF NOT EXISTS is_private boolean NOT NULL DEFAULT false;

DO $migration$
DECLARE
  v_type regtype;
BEGIN
  SELECT a.atttypid::regtype
  INTO v_type
  FROM pg_attribute AS a
  WHERE a.attrelid = 'public.schedule_changes'::regclass
    AND a.attname = 'change_type'
    AND NOT a.attisdropped;

  IF v_type IS NOT NULL AND EXISTS (
    SELECT 1
    FROM pg_type AS t
    WHERE t.oid = v_type
      AND t.typtype = 'e'
  ) THEN
    EXECUTE format(
      'ALTER TYPE %s ADD VALUE IF NOT EXISTS %L',
      v_type,
      'rescheduled'
    );
  END IF;
END;
$migration$;

CREATE UNIQUE INDEX IF NOT EXISTS schedule_changes_schedule_original_uidx
  ON public.schedule_changes (schedule_id, original_date);

CREATE TABLE IF NOT EXISTS public.schedule_revisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  schedule_id uuid NOT NULL REFERENCES public.schedules(id) ON DELETE CASCADE,
  effective_from date NOT NULL,
  title text NOT NULL,
  description text,
  location text,
  days_of_week smallint[] NOT NULL DEFAULT '{}'::smallint[],
  day_times jsonb NOT NULL DEFAULT '[]'::jsonb,
  is_recurring boolean NOT NULL DEFAULT true,
  start_time time without time zone NOT NULL,
  end_time time without time zone NOT NULL,
  ends_on date,
  is_private boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  version bigint NOT NULL DEFAULT 1,
  CONSTRAINT schedule_revisions_schedule_effective_uidx
    UNIQUE (schedule_id, effective_from)
);

ALTER TABLE public.schedule_revisions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS schedule_revisions_select_group_members
  ON public.schedule_revisions;
CREATE POLICY schedule_revisions_select_group_members
ON public.schedule_revisions
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
      AND (
        NOT schedule_revisions.is_private
        OR schedule_revisions.created_by = (SELECT auth.uid())
      )
  )
);

DROP POLICY IF EXISTS schedule_revisions_insert_group_members
  ON public.schedule_revisions;
CREATE POLICY schedule_revisions_insert_group_members
ON public.schedule_revisions
FOR INSERT
TO authenticated
WITH CHECK (
  created_by = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
      AND (
        NOT schedule_revisions.is_private
        OR schedule_revisions.created_by = (SELECT auth.uid())
      )
  )
);

DROP POLICY IF EXISTS schedule_revisions_update_group_members
  ON public.schedule_revisions;
CREATE POLICY schedule_revisions_update_group_members
ON public.schedule_revisions
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
      AND (
        NOT schedule_revisions.is_private
        OR schedule_revisions.created_by = (SELECT auth.uid())
      )
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
      AND (
        NOT schedule_revisions.is_private
        OR schedule_revisions.created_by = (SELECT auth.uid())
      )
  )
);

DROP POLICY IF EXISTS schedule_revisions_restrict_group_access
  ON public.schedule_revisions;
CREATE POLICY schedule_revisions_restrict_group_access
ON public.schedule_revisions
AS RESTRICTIVE
FOR ALL
TO public
USING (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
      AND (
        NOT schedule_revisions.is_private
        OR schedule_revisions.created_by = (SELECT auth.uid())
      )
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
      AND (
        NOT schedule_revisions.is_private
        OR schedule_revisions.created_by = (SELECT auth.uid())
      )
  )
);

REVOKE ALL ON public.schedule_revisions FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.schedule_revisions TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.schedule_changes TO authenticated;

DROP POLICY IF EXISTS schedule_changes_private_change_guard
  ON public.schedule_changes;
CREATE POLICY schedule_changes_private_change_guard
ON public.schedule_changes
AS RESTRICTIVE
FOR ALL
TO public
USING (NOT is_private OR created_by = (SELECT auth.uid()))
WITH CHECK (NOT is_private OR created_by = (SELECT auth.uid()));

DROP POLICY IF EXISTS schedule_changes_insert_group_members
  ON public.schedule_changes;
CREATE POLICY schedule_changes_insert_group_members
ON public.schedule_changes
FOR INSERT
TO authenticated
WITH CHECK (
  created_by = (SELECT auth.uid())
  AND EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
  )
);

DROP POLICY IF EXISTS schedule_changes_update_group_members
  ON public.schedule_changes;
CREATE POLICY schedule_changes_update_group_members
ON public.schedule_changes
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM public.schedules AS s
    WHERE s.id = schedule_id
      AND public.is_group_member(s.group_id)
      AND (NOT s.is_private OR s.created_by = (SELECT auth.uid()))
  )
);

CREATE OR REPLACE FUNCTION public.capture_schedule_revision_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_group_id uuid;
  v_schedule_private boolean;
  v_actor_id uuid := auth.uid();
  v_actor_name text;
  v_before_data jsonb;
  v_after_data jsonb;
  v_title text;
BEGIN
  SELECT s.group_id, s.is_private
  INTO v_group_id, v_schedule_private
  FROM public.schedules AS s
  WHERE s.id = NEW.schedule_id;

  IF v_group_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT NULLIF(btrim(p.display_name), '')
  INTO v_actor_name
  FROM public.profiles AS p
  WHERE p.id = v_actor_id;
  v_actor_name := COALESCE(v_actor_name, 'Anggota');

  v_after_data := jsonb_build_object(
    'title', NEW.title,
    'description', NEW.description,
    'location', NEW.location,
    'days_of_week', NEW.days_of_week,
    'day_times', NEW.day_times,
    'is_recurring', NEW.is_recurring,
    'start_time', NEW.start_time,
    'end_time', NEW.end_time,
    'starts_on', NEW.effective_from,
    'ends_on', NEW.ends_on,
    'is_private', v_schedule_private OR NEW.is_private,
    'created_by', NEW.created_by
  );
  IF TG_OP = 'UPDATE' THEN
    v_before_data := jsonb_build_object(
      'title', OLD.title,
      'description', OLD.description,
      'location', OLD.location,
      'days_of_week', OLD.days_of_week,
      'day_times', OLD.day_times,
      'is_recurring', OLD.is_recurring,
      'start_time', OLD.start_time,
      'end_time', OLD.end_time,
      'starts_on', OLD.effective_from,
      'ends_on', OLD.ends_on,
      'is_private', v_schedule_private OR OLD.is_private,
      'created_by', OLD.created_by
    );
    IF v_before_data IS NOT DISTINCT FROM v_after_data THEN
      RETURN NEW;
    END IF;
  END IF;

  v_title := COALESCE(NEW.title, 'Tanpa judul');
  INSERT INTO public.group_activity_logs (
    group_id, actor_id, actor_name, entity_type, entity_id, action,
    item_title, before_data, after_data
  )
  VALUES (
    v_group_id, v_actor_id, v_actor_name, 'schedule', NEW.schedule_id,
    'UPDATE', v_title, v_before_data, v_after_data
  );
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.capture_schedule_revision_activity()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS schedule_revisions_capture_group_activity
  ON public.schedule_revisions;
CREATE TRIGGER schedule_revisions_capture_group_activity
AFTER INSERT OR UPDATE ON public.schedule_revisions
FOR EACH ROW EXECUTE FUNCTION public.capture_schedule_revision_activity();

CREATE OR REPLACE FUNCTION public.capture_schedule_change_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_group_id uuid;
  v_private boolean;
  v_schedule_title text;
  v_schedule_description text;
  v_schedule_location text;
  v_schedule_start_time time without time zone;
  v_schedule_end_time time without time zone;
  v_actor_id uuid := auth.uid();
  v_actor_name text;
  v_before_data jsonb;
  v_after_data jsonb;
BEGIN
  SELECT s.group_id, s.is_private, s.title, s.description, s.location,
         s.start_time, s.end_time
  INTO v_group_id, v_private, v_schedule_title, v_schedule_description,
       v_schedule_location, v_schedule_start_time, v_schedule_end_time
  FROM public.schedules AS s
  WHERE s.id = NEW.schedule_id;

  IF v_group_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT NULLIF(btrim(p.display_name), '')
  INTO v_actor_name
  FROM public.profiles AS p
  WHERE p.id = v_actor_id;
  v_actor_name := COALESCE(v_actor_name, 'Anggota');

  v_after_data := jsonb_build_object(
    'title', COALESCE(NEW.new_title, v_schedule_title),
    'description', COALESCE(NEW.new_description, v_schedule_description),
    'location', COALESCE(NEW.new_location, v_schedule_location),
    'new_date', NEW.new_date,
    'start_time', COALESCE(NEW.new_start_time, v_schedule_start_time),
    'end_time', COALESCE(NEW.new_end_time, v_schedule_end_time),
    'starts_on', NEW.original_date,
    'is_private', v_private OR NEW.is_private,
    'created_by', NEW.created_by
  );
  IF TG_OP = 'UPDATE' THEN
    v_before_data := jsonb_build_object(
      'title', COALESCE(OLD.new_title, v_schedule_title),
      'description', COALESCE(OLD.new_description, v_schedule_description),
      'location', COALESCE(OLD.new_location, v_schedule_location),
      'new_date', OLD.new_date,
      'start_time', COALESCE(OLD.new_start_time, v_schedule_start_time),
      'end_time', COALESCE(OLD.new_end_time, v_schedule_end_time),
      'starts_on', OLD.original_date,
      'is_private', v_private OR OLD.is_private,
      'created_by', OLD.created_by
    );
    IF v_before_data IS NOT DISTINCT FROM v_after_data THEN
      RETURN NEW;
    END IF;
  END IF;

  INSERT INTO public.group_activity_logs (
    group_id, actor_id, actor_name, entity_type, entity_id, action,
    item_title, before_data, after_data
  )
  VALUES (
    v_group_id, v_actor_id, v_actor_name, 'schedule', NEW.schedule_id,
    'UPDATE', COALESCE(NEW.new_title, v_schedule_title),
    v_before_data, v_after_data
  );
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.capture_schedule_change_activity()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS schedule_changes_capture_group_activity
  ON public.schedule_changes;
CREATE TRIGGER schedule_changes_capture_group_activity
AFTER INSERT OR UPDATE ON public.schedule_changes
FOR EACH ROW EXECUTE FUNCTION public.capture_schedule_change_activity();
