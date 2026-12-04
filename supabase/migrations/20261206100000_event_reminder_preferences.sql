ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS schedule_reminders_enabled boolean
    NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS task_reminders_enabled boolean
    NOT NULL DEFAULT false;
