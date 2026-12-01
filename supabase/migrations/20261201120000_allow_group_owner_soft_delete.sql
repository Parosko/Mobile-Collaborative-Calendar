CREATE OR REPLACE FUNCTION public.soft_delete_group(p_group_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.group_members AS gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = v_user_id
      AND gm.role = 'owner'
  ) THEN
    RAISE EXCEPTION 'Group not found or current user is not an owner'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.groups
  SET deleted_at = COALESCE(deleted_at, now()),
      updated_at = now()
  WHERE id = p_group_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.soft_delete_group(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.soft_delete_group(uuid) TO authenticated;
