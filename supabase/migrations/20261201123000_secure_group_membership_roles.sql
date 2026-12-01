CREATE OR REPLACE FUNCTION public.is_group_owner(p_group_id uuid)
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
      AND gm.role = 'owner'
  );
$function$;

REVOKE ALL ON FUNCTION public.is_group_owner(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.is_group_owner(uuid) TO authenticated;

ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS group_members_select_by_membership
  ON public.group_members;
CREATE POLICY group_members_select_by_membership
ON public.group_members
FOR SELECT
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS group_members_restrict_select
  ON public.group_members;
CREATE POLICY group_members_restrict_select
ON public.group_members
AS RESTRICTIVE
FOR SELECT
TO authenticated
USING (public.is_group_member(group_id));

DROP POLICY IF EXISTS group_members_restrict_insert
  ON public.group_members;
CREATE POLICY group_members_restrict_insert
ON public.group_members
AS RESTRICTIVE
FOR INSERT
TO authenticated
WITH CHECK (false);

DROP POLICY IF EXISTS group_members_restrict_update
  ON public.group_members;
CREATE POLICY group_members_restrict_update
ON public.group_members
AS RESTRICTIVE
FOR UPDATE
TO authenticated
USING (false)
WITH CHECK (false);

DROP POLICY IF EXISTS group_members_delete_authorized
  ON public.group_members;
CREATE POLICY group_members_delete_authorized
ON public.group_members
FOR DELETE
TO authenticated
USING (
  (
    user_id = (SELECT auth.uid())
    AND role <> 'owner'
  )
  OR (
    public.is_group_owner(group_id)
    AND user_id <> (SELECT auth.uid())
    AND role <> 'owner'
  )
);

DROP POLICY IF EXISTS group_members_restrict_delete
  ON public.group_members;
CREATE POLICY group_members_restrict_delete
ON public.group_members
AS RESTRICTIVE
FOR DELETE
TO authenticated
USING (
  (
    user_id = (SELECT auth.uid())
    AND role <> 'owner'
  )
  OR (
    public.is_group_owner(group_id)
    AND user_id <> (SELECT auth.uid())
    AND role <> 'owner'
  )
);

CREATE OR REPLACE FUNCTION public.join_group_by_invite(
  p_group_id uuid,
  p_code text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_invite public.group_invites%ROWTYPE;
  v_member public.group_members%ROWTYPE;
  v_inserted boolean;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  SELECT gi.*
  INTO v_invite
  FROM public.group_invites AS gi
  JOIN public.groups AS g ON g.id = gi.group_id
  WHERE gi.group_id = p_group_id
    AND gi.code = upper(btrim(p_code))
    AND gi.revoked_at IS NULL
    AND gi.expires_at > now()
    AND (gi.max_uses IS NULL OR gi.uses_count < gi.max_uses)
    AND g.deleted_at IS NULL
  FOR UPDATE OF gi;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invite is invalid, expired, or exhausted'
      USING ERRCODE = '42501';
  END IF;

  SELECT gm.*
  INTO v_member
  FROM public.group_members AS gm
  WHERE gm.group_id = p_group_id
    AND gm.user_id = v_user_id;

  IF FOUND THEN
    RETURN to_jsonb(v_member);
  END IF;

  INSERT INTO public.group_members (group_id, user_id, role)
  VALUES (p_group_id, v_user_id, 'member')
  ON CONFLICT (group_id, user_id) DO NOTHING
  RETURNING * INTO v_member;

  v_inserted := FOUND;
  IF NOT v_inserted THEN
    SELECT gm.*
    INTO v_member
    FROM public.group_members AS gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = v_user_id;
  ELSE
    UPDATE public.group_invites
    SET uses_count = uses_count + 1
    WHERE id = v_invite.id;
  END IF;

  RETURN to_jsonb(v_member);
END;
$function$;

REVOKE ALL ON FUNCTION public.join_group_by_invite(uuid, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.join_group_by_invite(uuid, text)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.transfer_group_ownership(
  p_group_id uuid,
  p_new_owner_user_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_owner public.group_members%ROWTYPE;
  v_new_owner public.group_members%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF p_new_owner_user_id = v_user_id THEN
    RAISE EXCEPTION 'The current owner is already the owner'
      USING ERRCODE = '22023';
  END IF;

  SELECT gm.*
  INTO v_owner
  FROM public.group_members AS gm
  WHERE gm.group_id = p_group_id
    AND gm.user_id = v_user_id
    AND gm.role = 'owner'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Group not found or current user is not an owner'
      USING ERRCODE = '42501';
  END IF;

  SELECT gm.*
  INTO v_new_owner
  FROM public.group_members AS gm
  WHERE gm.group_id = p_group_id
    AND gm.user_id = p_new_owner_user_id
  FOR UPDATE;

  IF NOT FOUND OR v_new_owner.role = 'owner' THEN
    RAISE EXCEPTION 'The new owner must be a non-owner group member'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.group_members
  SET role = 'owner'
  WHERE id = v_new_owner.id;

  UPDATE public.group_members
  SET role = 'member'
  WHERE id = v_owner.id;
END;
$function$;

REVOKE ALL ON FUNCTION public.transfer_group_ownership(uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.transfer_group_ownership(uuid, uuid)
  TO authenticated;
