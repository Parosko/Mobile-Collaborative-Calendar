ALTER TABLE public.schedules
  ADD COLUMN IF NOT EXISTS days_of_week smallint[] NOT NULL
    DEFAULT '{}'::smallint[],
  ADD COLUMN IF NOT EXISTS is_recurring boolean NOT NULL DEFAULT true;

UPDATE public.schedules
SET days_of_week = ARRAY[day_of_week]
WHERE cardinality(days_of_week) = 0;

ALTER TABLE public.schedules
  DROP CONSTRAINT IF EXISTS schedules_days_of_week_values,
  ADD CONSTRAINT schedules_days_of_week_values
    CHECK (days_of_week <@ ARRAY[0, 1, 2, 3, 4, 5, 6]::smallint[]);
