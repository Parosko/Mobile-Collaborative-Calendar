CREATE OR REPLACE FUNCTION public.get_group_members_with_profiles(
  p_group_id uuid
)
RETURNS TABLE (
  id uuid,
  group_id uuid,
  user_id uuid,
  role text,
  joined_at timestamptz,
  display_name text
)
LANGUAGE plpgsql
STABLE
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
    FROM public.group_members AS viewer
    WHERE viewer.group_id = p_group_id
      AND viewer.user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Current user is not a group member'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    gm.id,
    gm.group_id,
    gm.user_id,
    gm.role::text,
    gm.joined_at,
    COALESCE(
      NULLIF(btrim(p.display_name), ''),
      NULLIF(btrim(u.raw_user_meta_data ->> 'display_name'), ''),
      'Anggota'
    )
  FROM public.group_members AS gm
  LEFT JOIN public.profiles AS p ON p.id = gm.user_id
  LEFT JOIN auth.users AS u ON u.id = gm.user_id
  WHERE gm.group_id = p_group_id
  ORDER BY gm.joined_at;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_group_members_with_profiles(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_group_members_with_profiles(uuid)
  TO authenticated;
