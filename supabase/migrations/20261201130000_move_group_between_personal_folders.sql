CREATE OR REPLACE FUNCTION public.move_group_between_folders(
  p_group_id uuid,
  p_source_folder_id uuid,
  p_target_folder_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_target_link public.folder_groups%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF p_source_folder_id = p_target_folder_id THEN
    RAISE EXCEPTION 'Source and target folders must be different'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.semester_folders AS sf
    WHERE sf.id = p_source_folder_id
      AND sf.user_id = v_user_id
  ) OR NOT EXISTS (
    SELECT 1
    FROM public.semester_folders AS sf
    WHERE sf.id = p_target_folder_id
      AND sf.user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Source or target folder is not owned by current user'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.group_members AS gm
    JOIN public.groups AS g ON g.id = gm.group_id
    WHERE gm.group_id = p_group_id
      AND gm.user_id = v_user_id
      AND g.deleted_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Group not found or current user is not a member'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.folder_groups AS fg
    WHERE fg.folder_id = p_source_folder_id
      AND fg.group_id = p_group_id
  ) THEN
    RAISE EXCEPTION 'Group is not linked to the source folder'
      USING ERRCODE = 'P0002';
  END IF;

  PERFORM 1
  FROM public.semester_folders AS sf
  WHERE sf.id = p_target_folder_id
    AND sf.user_id = v_user_id
  FOR UPDATE;

  SELECT fg.*
  INTO v_target_link
  FROM public.folder_groups AS fg
  WHERE fg.folder_id = p_target_folder_id
    AND fg.group_id = p_group_id;

  IF NOT FOUND THEN
    INSERT INTO public.folder_groups (folder_id, group_id)
    VALUES (p_target_folder_id, p_group_id)
    RETURNING * INTO v_target_link;
  END IF;

  DELETE FROM public.folder_groups
  WHERE folder_id = p_source_folder_id
    AND group_id = p_group_id;

  RETURN to_jsonb(v_target_link);
END;
$function$;

REVOKE ALL ON FUNCTION public.move_group_between_folders(uuid, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.move_group_between_folders(uuid, uuid, uuid)
  TO authenticated;
