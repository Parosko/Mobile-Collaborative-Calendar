-- WARNING: This schema is for context only and is not meant to be run.
-- Table order and constraints may not be valid for execution.

CREATE TABLE public.profiles (
  id uuid NOT NULL,
  display_name text NOT NULL DEFAULT ''::text,
  avatar_url text,
  schedule_reminders_enabled boolean NOT NULL DEFAULT false,
  task_reminders_enabled boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT profiles_pkey PRIMARY KEY (id),
  CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id)
);
CREATE TABLE public.semester_folders (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  name text NOT NULL,
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT semester_folders_pkey PRIMARY KEY (id),
  CONSTRAINT semester_folders_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id)
);
CREATE TABLE public.groups (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  name text NOT NULL,
  description text,
  created_by uuid NOT NULL,
  deleted_at timestamp with time zone,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT groups_pkey PRIMARY KEY (id),
  CONSTRAINT groups_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id)
);
CREATE TABLE public.group_members (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  user_id uuid NOT NULL,
  role USER-DEFINED NOT NULL DEFAULT 'member'::group_role,
  joined_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT group_members_pkey PRIMARY KEY (id),
  CONSTRAINT group_members_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id),
  CONSTRAINT group_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id)
);
CREATE TABLE public.folder_groups (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  folder_id uuid NOT NULL,
  group_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT folder_groups_pkey PRIMARY KEY (id),
  CONSTRAINT folder_groups_folder_id_fkey FOREIGN KEY (folder_id) REFERENCES public.semester_folders(id),
  CONSTRAINT folder_groups_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id)
);
CREATE TABLE public.group_invites (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  code text NOT NULL UNIQUE,
  created_by uuid NOT NULL,
  expires_at timestamp with time zone NOT NULL DEFAULT (now() + '7 days'::interval),
  max_uses integer CHECK (max_uses IS NULL OR max_uses > 0),
  uses_count integer NOT NULL DEFAULT 0 CHECK (uses_count >= 0),
  revoked_at timestamp with time zone,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT group_invites_pkey PRIMARY KEY (id),
  CONSTRAINT group_invites_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id),
  CONSTRAINT group_invites_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id)
);
CREATE TABLE public.schedules (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  title text NOT NULL,
  description text,
  location text,
  day_of_week smallint NOT NULL CHECK (day_of_week >= 0 AND day_of_week <= 6),
  days_of_week smallint[] NOT NULL DEFAULT '{}'::smallint[],
  day_times jsonb NOT NULL DEFAULT '[]'::jsonb,
  is_recurring boolean NOT NULL DEFAULT true,
  start_time time without time zone NOT NULL,
  end_time time without time zone NOT NULL,
  starts_on date NOT NULL,
  ends_on date,
  is_private boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  version bigint NOT NULL DEFAULT 1,
  CONSTRAINT schedules_pkey PRIMARY KEY (id),
  CONSTRAINT schedules_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id),
  CONSTRAINT schedules_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id)
);
CREATE TABLE public.schedule_changes (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  schedule_id uuid NOT NULL,
  original_date date NOT NULL,
  change_type USER-DEFINED NOT NULL,
  new_date date,
  new_start_time time without time zone,
  new_end_time time without time zone,
  new_location text,
  new_title text,
  new_description text,
  is_private boolean NOT NULL DEFAULT false,
  note text,
  created_by uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  version bigint NOT NULL DEFAULT 1,
  CONSTRAINT schedule_changes_pkey PRIMARY KEY (id),
  CONSTRAINT schedule_changes_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE,
  CONSTRAINT schedule_changes_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id)
);
CREATE UNIQUE INDEX schedule_changes_schedule_original_uidx
  ON public.schedule_changes (schedule_id, original_date);
CREATE TABLE public.schedule_revisions (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  schedule_id uuid NOT NULL,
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
  created_by uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  version bigint NOT NULL DEFAULT 1,
  CONSTRAINT schedule_revisions_pkey PRIMARY KEY (id),
  CONSTRAINT schedule_revisions_schedule_id_fkey
    FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE,
  CONSTRAINT schedule_revisions_created_by_fkey
    FOREIGN KEY (created_by) REFERENCES auth.users(id),
  CONSTRAINT schedule_revisions_schedule_effective_uidx
    UNIQUE (schedule_id, effective_from)
);
CREATE TABLE public.tasks (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  title text NOT NULL,
  description text,
  assigned_at timestamp with time zone NOT NULL DEFAULT now(),
  deadline timestamp with time zone,
  is_private boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  version bigint NOT NULL DEFAULT 1,
  CONSTRAINT tasks_pkey PRIMARY KEY (id),
  CONSTRAINT tasks_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id),
  CONSTRAINT tasks_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id)
);
CREATE TABLE public.group_activity_logs (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  actor_id uuid,
  actor_name text NOT NULL,
  entity_type text NOT NULL,
  entity_id uuid NOT NULL,
  action text NOT NULL,
  item_title text NOT NULL,
  before_data jsonb,
  after_data jsonb,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT group_activity_logs_pkey PRIMARY KEY (id),
  CONSTRAINT group_activity_logs_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id) ON DELETE CASCADE,
  CONSTRAINT group_activity_logs_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT group_activity_logs_entity_type_check CHECK (entity_type = ANY (ARRAY['schedule'::text, 'task'::text])),
  CONSTRAINT group_activity_logs_action_check CHECK (action = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text]))
);
CREATE INDEX group_activity_logs_group_created_idx
  ON public.group_activity_logs (group_id, created_at DESC, id DESC);
CREATE TABLE public.group_activity_reads (
  user_id uuid NOT NULL,
  group_id uuid NOT NULL,
  last_read_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT group_activity_reads_pkey PRIMARY KEY (user_id, group_id),
  CONSTRAINT group_activity_reads_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT group_activity_reads_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.groups(id) ON DELETE CASCADE
);
CREATE TABLE public.task_progress (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  task_id uuid NOT NULL,
  user_id uuid NOT NULL,
  status USER-DEFINED NOT NULL DEFAULT 'not_started'::task_status,
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT task_progress_pkey PRIMARY KEY (id),
  CONSTRAINT task_progress_task_id_fkey FOREIGN KEY (task_id) REFERENCES public.tasks(id) ON DELETE CASCADE,
  CONSTRAINT task_progress_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id)
);
CREATE UNIQUE INDEX idx_task_progress_task_user
  ON public.task_progress (task_id, user_id);
CREATE TABLE public.course_settings (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  schedule_id uuid,
  course_name text NOT NULL,
  max_absences integer NOT NULL DEFAULT 3 CHECK (max_absences >= 0),
  count_permission_as_absence boolean NOT NULL DEFAULT false,
  count_sick_as_absence boolean NOT NULL DEFAULT false,
  attendance_enabled boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT course_settings_pkey PRIMARY KEY (id),
  CONSTRAINT course_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id),
  CONSTRAINT course_settings_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX idx_course_settings_user_schedule
  ON public.course_settings (user_id, schedule_id);
CREATE TABLE public.attendance (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  course_setting_id uuid NOT NULL,
  user_id uuid NOT NULL,
  class_date date NOT NULL,
  status USER-DEFINED NOT NULL,
  note text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT attendance_pkey PRIMARY KEY (id),
  CONSTRAINT attendance_course_setting_id_fkey FOREIGN KEY (course_setting_id) REFERENCES public.course_settings(id),
  CONSTRAINT attendance_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id)
);
CREATE UNIQUE INDEX idx_attendance_setting_date
  ON public.attendance (course_setting_id, class_date);
CREATE TABLE public.attendance_reminder_reads (
  user_id uuid NOT NULL,
  schedule_id uuid NOT NULL,
  class_date date NOT NULL,
  read_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT attendance_reminder_reads_pkey PRIMARY KEY (user_id, schedule_id, class_date),
  CONSTRAINT attendance_reminder_reads_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT attendance_reminder_reads_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id) ON DELETE CASCADE
);
CREATE TABLE public.reminders (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  task_id uuid,
  schedule_id uuid,
  minutes_before integer NOT NULL DEFAULT 30 CHECK (minutes_before >= 0),
  is_enabled boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT reminders_pkey PRIMARY KEY (id),
  CONSTRAINT reminders_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id),
  CONSTRAINT reminders_task_id_fkey FOREIGN KEY (task_id) REFERENCES public.tasks(id) ON DELETE CASCADE,
  CONSTRAINT reminders_schedule_id_fkey FOREIGN KEY (schedule_id) REFERENCES public.schedules(id)
);