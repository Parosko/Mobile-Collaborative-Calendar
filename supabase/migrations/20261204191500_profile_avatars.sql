INSERT INTO storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
VALUES (
  'avatars',
  'avatars',
  false,
  5242880,
  ARRAY['image/jpeg']
)
ON CONFLICT (id) DO UPDATE
SET
  public = false,
  file_size_limit = 5242880,
  allowed_mime_types = ARRAY['image/jpeg'];

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS profiles_select_own
  ON public.profiles;
CREATE POLICY profiles_select_own
ON public.profiles
FOR SELECT
TO authenticated
USING (id = (SELECT auth.uid()));

DROP POLICY IF EXISTS profiles_insert_own
  ON public.profiles;
CREATE POLICY profiles_insert_own
ON public.profiles
FOR INSERT
TO authenticated
WITH CHECK (id = (SELECT auth.uid()));

DROP POLICY IF EXISTS profiles_update_own
  ON public.profiles;
CREATE POLICY profiles_update_own
ON public.profiles
FOR UPDATE
TO authenticated
USING (id = (SELECT auth.uid()))
WITH CHECK (id = (SELECT auth.uid()));

DROP POLICY IF EXISTS avatars_select_self_or_group_members
  ON storage.objects;
CREATE POLICY avatars_select_self_or_group_members
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'avatars'
  AND (
    (storage.foldername(name))[1] = (SELECT auth.uid())::text
    OR EXISTS (
      SELECT 1
      FROM public.group_members AS viewer
      JOIN public.group_members AS owner
        ON owner.group_id = viewer.group_id
      WHERE viewer.user_id = (SELECT auth.uid())
        AND owner.user_id::text = (storage.foldername(name))[1]
    )
  )
);

DROP POLICY IF EXISTS avatars_insert_own
  ON storage.objects;
CREATE POLICY avatars_insert_own
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'avatars'
  AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
);

DROP POLICY IF EXISTS avatars_update_own
  ON storage.objects;
CREATE POLICY avatars_update_own
ON storage.objects
FOR UPDATE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
)
WITH CHECK (
  bucket_id = 'avatars'
  AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
);

DROP POLICY IF EXISTS avatars_delete_own
  ON storage.objects;
CREATE POLICY avatars_delete_own
ON storage.objects
FOR DELETE
TO authenticated
USING (
  bucket_id = 'avatars'
  AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
);

DROP FUNCTION IF EXISTS public.get_group_members_with_profiles(uuid);

CREATE FUNCTION public.get_group_members_with_profiles(
  p_group_id uuid
)
RETURNS TABLE (
  id uuid,
  group_id uuid,
  user_id uuid,
  role text,
  joined_at timestamptz,
  display_name text,
  avatar_url text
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
    ),
    p.avatar_url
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
