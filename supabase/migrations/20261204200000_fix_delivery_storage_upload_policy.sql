-- Asset 6: align the private Storage upload policy with the version-registration trigger.
-- project_file_versions BEFORE INSERT advances project_files.current_version_number first.
-- Therefore, the upload policy must validate the already-registered current version,
-- not current_version_number + 1 (which made every legitimate upload fail).

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_version integer;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 3) !~ '^[0-9]+$' THEN
    RETURN false;
  END IF;

  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  v_version := split_part(p_path, '/', 3)::integer;

  SELECT public.current_org_role(p.organization_id)
    INTO v_role
  FROM public.projects p
  WHERE p.id = v_project_id;

  RETURN public.can_access_project(v_project_id)
    AND (
      public.can_manage_project(v_project_id)
      OR (
        v_role = 'contractor'
        AND EXISTS (
          SELECT 1 FROM public.project_assignments pa
          WHERE pa.project_id = v_project_id
            AND pa.user_id = auth.uid()
            AND pa.role = 'contractor'::public.org_role
        )
      )
    )
    AND EXISTS (
      SELECT 1
      FROM public.project_files f
      JOIN public.project_file_versions fv
        ON fv.project_file_id = f.id
      WHERE f.id = v_file_id
        AND f.project_id = v_project_id
        AND f.current_version_number = v_version
        AND fv.version_number = v_version
        AND fv.storage_path = p_path
        AND fv.uploaded_by = auth.uid()
    );
END;
$$;

REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

-- A private delivery object is immutable after insert. This restrictive policy
-- blocks accidental or future permissive UPDATE policies from enabling overwrite.
CREATE POLICY ch_delivery_prevent_object_update ON storage.objects
  AS RESTRICTIVE
  FOR UPDATE TO authenticated
  USING (bucket_id <> 'ch-client-delivery')
  WITH CHECK (bucket_id <> 'ch-client-delivery');
