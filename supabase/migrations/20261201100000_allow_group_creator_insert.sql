CREATE POLICY groups_insert_authenticated_creator
ON public.groups
FOR INSERT
TO authenticated
WITH CHECK (created_by = (SELECT auth.uid()));

CREATE POLICY groups_select_authenticated_creator
ON public.groups
FOR SELECT
TO authenticated
USING (created_by = (SELECT auth.uid()));
