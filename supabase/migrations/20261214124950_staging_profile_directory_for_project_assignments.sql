CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email text,
  display_name text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS profiles_email_idx ON public.profiles(lower(email));
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.profiles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.profiles TO authenticated;

CREATE POLICY profiles_read_self_or_shared_org
ON public.profiles FOR SELECT TO authenticated
USING (
  id = (SELECT auth.uid())
  OR (SELECT public.is_ch_internal_staff((SELECT auth.uid())))
  OR EXISTS (
    SELECT 1 FROM public.organization_memberships viewer
    JOIN public.organization_memberships subject ON subject.organization_id=viewer.organization_id
    WHERE viewer.user_id=(SELECT auth.uid()) AND subject.user_id=profiles.id
  )
);

CREATE OR REPLACE FUNCTION public.sync_profile_from_auth_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_display_name text;
BEGIN
  v_display_name := nullif(btrim(coalesce(NEW.raw_user_meta_data->>'full_name',NEW.raw_user_meta_data->>'name','')),'');
  INSERT INTO public.profiles(id,email,display_name)
  VALUES(NEW.id,lower(NEW.email),v_display_name)
  ON CONFLICT(id) DO UPDATE SET
    email=EXCLUDED.email,
    display_name=coalesce(EXCLUDED.display_name,public.profiles.display_name),
    updated_at=now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS sync_public_profile_from_auth_user ON auth.users;
CREATE TRIGGER sync_public_profile_from_auth_user
AFTER INSERT OR UPDATE OF email,raw_user_meta_data ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.sync_profile_from_auth_user();
REVOKE ALL ON FUNCTION public.sync_profile_from_auth_user() FROM PUBLIC, anon, authenticated;

INSERT INTO public.profiles(id,email,display_name)
SELECT id,lower(email),nullif(btrim(coalesce(raw_user_meta_data->>'full_name',raw_user_meta_data->>'name','')),'')
FROM auth.users
ON CONFLICT(id) DO UPDATE SET email=EXCLUDED.email,
display_name=coalesce(EXCLUDED.display_name,public.profiles.display_name),updated_at=now();
