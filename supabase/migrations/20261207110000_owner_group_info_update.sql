DROP POLICY IF EXISTS groups_update_owner
  ON public.groups;

CREATE POLICY groups_update_owner
ON public.groups
FOR UPDATE
TO authenticated
USING (public.is_group_owner(id))
WITH CHECK (public.is_group_owner(id));
