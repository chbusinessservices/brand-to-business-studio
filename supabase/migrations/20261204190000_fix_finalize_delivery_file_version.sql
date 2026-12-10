-- Asset 6: align finalization with the existing BEFORE INSERT version trigger.
-- The upload flow is: upload object at next version path, insert version metadata
-- (advance_project_file_version moves current_version_number), then finalize.
-- At finalization the registered version must therefore equal the current version.
CREATE OR REPLACE FUNCTION public.finalize_delivery_file_version(
  p_project_file_id uuid,
  p_version_number integer
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, storage, pg_temp
AS $$
DECLARE
  v_project_id uuid;
  v_organization_id uuid;
  v_current_version integer;
  v_role text;
  v_storage_path text;
  v_mime_type text;
  v_size_bytes bigint;
  v_object_mime text;
  v_object_size bigint;
  v_object_size_text text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  SELECT f.project_id, p.organization_id, f.current_version_number
    INTO v_project_id, v_organization_id, v_current_version
  FROM public.project_files f
  JOIN public.projects p ON p.id = f.project_id
  WHERE f.id = p_project_file_id
  FOR UPDATE OF f;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'file not found';
  END IF;

  v_role := public.current_org_role(v_organization_id);
  IF NOT public.can_access_project(v_project_id)
     OR NOT (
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
     ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  -- advance_project_file_version already updated this value during metadata insert.
  IF p_version_number <> v_current_version THEN
    RAISE EXCEPTION 'version metadata is not the current registered version';
  END IF;

  SELECT fv.storage_path, fv.mime_type, fv.size_bytes
    INTO v_storage_path, v_mime_type, v_size_bytes
  FROM public.project_file_versions fv
  WHERE fv.project_file_id = p_project_file_id
    AND fv.version_number = p_version_number
    AND fv.uploaded_by = auth.uid();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'version metadata not found';
  END IF;

  SELECT
    COALESCE(o.metadata->>'mimetype', ''),
    COALESCE(o.metadata->>'size', '0')
    INTO v_object_mime, v_object_size_text
  FROM storage.objects o
  WHERE o.bucket_id = 'ch-client-delivery'
    AND o.name = v_storage_path;

  IF NOT FOUND OR v_object_mime <> v_mime_type
     OR v_object_size_text !~ '^[0-9]+$' THEN
    RAISE EXCEPTION 'uploaded object metadata does not match the registered version';
  END IF;

  v_object_size := v_object_size_text::bigint;
  IF v_object_size <> v_size_bytes OR v_object_size < 1 OR v_object_size > 26214400 THEN
    RAISE EXCEPTION 'uploaded object size does not match the registered version';
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.finalize_delivery_file_version(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.finalize_delivery_file_version(uuid, integer) TO authenticated;
