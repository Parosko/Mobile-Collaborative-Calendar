CREATE OR REPLACE FUNCTION public.join_group_with_invite_code(
  p_code text,
  p_folder_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_invite public.group_invites%ROWTYPE;
  v_group public.groups%ROWTYPE;
  v_member public.group_members%ROWTYPE;
  v_folder_group public.folder_groups%ROWTYPE;
  v_inserted boolean := false;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF NULLIF(upper(btrim(p_code)), '') IS NULL THEN
    RAISE EXCEPTION 'Invite code cannot be empty'
      USING ERRCODE = '22023';
  END IF;

  PERFORM 1
  FROM public.semester_folders AS sf
  WHERE sf.id = p_folder_id
    AND sf.user_id = v_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Folder is unavailable for this account'
      USING ERRCODE = '42501';
  END IF;

  SELECT gi.*
  INTO v_invite
  FROM public.group_invites AS gi
  JOIN public.groups AS g ON g.id = gi.group_id
  WHERE gi.code = upper(btrim(p_code))
    AND gi.revoked_at IS NULL
    AND gi.expires_at > now()
    AND (gi.max_uses IS NULL OR gi.uses_count < gi.max_uses)
    AND g.deleted_at IS NULL
  FOR UPDATE OF gi;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invite code is invalid, expired, or exhausted'
      USING ERRCODE = 'P0002';
  END IF;

  SELECT g.*
  INTO v_group
  FROM public.groups AS g
  WHERE g.id = v_invite.group_id
    AND g.deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Group is unavailable'
      USING ERRCODE = 'P0002';
  END IF;

  SELECT gm.*
  INTO v_member
  FROM public.group_members AS gm
  WHERE gm.group_id = v_group.id
    AND gm.user_id = v_user_id
  ORDER BY gm.joined_at
  LIMIT 1;

  IF NOT FOUND THEN
    INSERT INTO public.group_members (group_id, user_id, role)
    VALUES (v_group.id, v_user_id, 'member')
    RETURNING * INTO v_member;
    v_inserted := true;
  END IF;

  IF v_inserted THEN
    UPDATE public.group_invites
    SET uses_count = uses_count + 1
    WHERE id = v_invite.id;
  END IF;

  SELECT fg.*
  INTO v_folder_group
  FROM public.folder_groups AS fg
  WHERE fg.folder_id = p_folder_id
    AND fg.group_id = v_group.id
  LIMIT 1;

  IF NOT FOUND THEN
    INSERT INTO public.folder_groups (folder_id, group_id)
    VALUES (p_folder_id, v_group.id)
    RETURNING * INTO v_folder_group;
  END IF;

  RETURN jsonb_build_object(
    'group', to_jsonb(v_group),
    'member', to_jsonb(v_member),
    'folder_group', to_jsonb(v_folder_group)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.join_group_with_invite_code(text, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.join_group_with_invite_code(text, uuid)
  TO authenticated;
