CREATE OR REPLACE FUNCTION public.is_group_member(p_group_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members AS gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = (SELECT auth.uid())
  );
$function$;

REVOKE ALL ON FUNCTION public.is_group_member(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_group_member(uuid) TO authenticated, anon;

ALTER TABLE public.groups ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS groups_insert_authenticated_creator ON public.groups;
DROP POLICY IF EXISTS groups_select_authenticated_creator ON public.groups;
DROP POLICY IF EXISTS groups_select_authenticated_members ON public.groups;
DROP POLICY IF EXISTS groups_select_membership_guard ON public.groups;

CREATE POLICY groups_select_authenticated_members
ON public.groups
AS PERMISSIVE
FOR SELECT
TO authenticated
USING (public.is_group_member(id));

CREATE POLICY groups_select_membership_guard
ON public.groups
AS RESTRICTIVE
FOR SELECT
TO public
USING (public.is_group_member(id));

CREATE OR REPLACE FUNCTION public.create_group_in_folder(
  p_folder_id uuid,
  p_name text,
  p_description text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_group public.groups%ROWTYPE;
  v_member public.group_members%ROWTYPE;
  v_folder_group public.folder_groups%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF NULLIF(btrim(p_name), '') IS NULL THEN
    RAISE EXCEPTION 'Group name cannot be empty'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.semester_folders AS sf
    WHERE sf.id = p_folder_id
      AND sf.user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Folder not found or not owned by current user'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.groups (name, description, created_by)
  VALUES (
    btrim(p_name),
    NULLIF(btrim(p_description), ''),
    v_user_id
  )
  RETURNING * INTO v_group;

  INSERT INTO public.group_members (group_id, user_id, role)
  VALUES (v_group.id, v_user_id, 'owner')
  RETURNING * INTO v_member;

  INSERT INTO public.folder_groups (folder_id, group_id)
  VALUES (p_folder_id, v_group.id)
  RETURNING * INTO v_folder_group;

  RETURN jsonb_build_object(
    'group', to_jsonb(v_group),
    'member', to_jsonb(v_member),
    'folder_group', to_jsonb(v_folder_group)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_group_in_folder(uuid, text, text)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_group_in_folder(uuid, text, text)
  TO authenticated;
