CREATE TABLE public.group_activity_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  actor_name text NOT NULL,
  entity_type text NOT NULL CHECK (entity_type IN ('schedule', 'task')),
  entity_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
  item_title text NOT NULL,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX group_activity_logs_group_created_idx
  ON public.group_activity_logs (group_id, created_at DESC, id DESC);

ALTER TABLE public.group_activity_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS group_activity_logs_select_members
  ON public.group_activity_logs;
CREATE POLICY group_activity_logs_select_members
ON public.group_activity_logs
FOR SELECT
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS group_activity_logs_restrict_select_members
  ON public.group_activity_logs;
CREATE POLICY group_activity_logs_restrict_select_members
ON public.group_activity_logs
AS RESTRICTIVE
FOR SELECT
TO public
USING (public.is_group_member(group_id));

REVOKE ALL ON public.group_activity_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.group_activity_logs TO authenticated;

CREATE OR REPLACE FUNCTION public.capture_group_activity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_before_data jsonb;
  v_after_data jsonb;
  v_group_id uuid;
  v_entity_id uuid;
  v_actor_id uuid := auth.uid();
  v_actor_name text;
  v_item_title text;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_before_data := to_jsonb(OLD);
    v_group_id := OLD.group_id;
    v_entity_id := OLD.id;
  ELSE
    v_after_data := to_jsonb(NEW);
    v_group_id := NEW.group_id;
    v_entity_id := NEW.id;
    IF TG_OP = 'UPDATE' THEN
      v_before_data := to_jsonb(OLD);
      IF v_before_data IS NOT DISTINCT FROM v_after_data THEN
        RETURN NEW;
      END IF;
    END IF;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.groups AS g
    WHERE g.id = v_group_id
  ) THEN
    IF TG_OP = 'DELETE' THEN
      RETURN OLD;
    END IF;
    RETURN NEW;
  END IF;

  SELECT NULLIF(btrim(p.display_name), '')
  INTO v_actor_name
  FROM public.profiles AS p
  WHERE p.id = v_actor_id;

  v_actor_name := COALESCE(v_actor_name, 'Anggota');
  v_item_title := COALESCE(
    v_after_data ->> 'title',
    v_before_data ->> 'title',
    'Tanpa judul'
  );

  INSERT INTO public.group_activity_logs (
    group_id,
    actor_id,
    actor_name,
    entity_type,
    entity_id,
    action,
    item_title,
    before_data,
    after_data
  )
  VALUES (
    v_group_id,
    v_actor_id,
    v_actor_name,
    CASE TG_TABLE_NAME
      WHEN 'schedules' THEN 'schedule'
      ELSE 'task'
    END,
    v_entity_id,
    TG_OP,
    v_item_title,
    v_before_data,
    v_after_data
  );

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.capture_group_activity()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS schedules_capture_group_activity
  ON public.schedules;
CREATE TRIGGER schedules_capture_group_activity
AFTER INSERT OR UPDATE OR DELETE ON public.schedules
FOR EACH ROW EXECUTE FUNCTION public.capture_group_activity();

DROP TRIGGER IF EXISTS tasks_capture_group_activity
  ON public.tasks;
CREATE TRIGGER tasks_capture_group_activity
AFTER INSERT OR UPDATE OR DELETE ON public.tasks
FOR EACH ROW EXECUTE FUNCTION public.capture_group_activity();
