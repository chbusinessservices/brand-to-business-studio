-- Asset 6 Stage C: private delivery storage and recoverable file-version lifecycle.
-- Bucket creation is guarded: a pre-existing bucket must already be private and
-- match the expected size/MIME contract or this migration aborts.
-- Legacy client-vault policies are not changed.

BEGIN;

DO $bucket_preflight$
DECLARE
  b storage.buckets%ROWTYPE;
  v_mimes text[] := ARRAY[
    'application/pdf','image/png','image/jpeg','image/webp','text/plain','text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ];
BEGIN
  SELECT * INTO b FROM storage.buckets WHERE id='ch-client-delivery';

  IF NOT FOUND THEN
    INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    VALUES ('ch-client-delivery','ch-client-delivery',false,26214400,v_mimes);
  ELSE
    IF b.public IS DISTINCT FROM false
       OR b.file_size_limit IS DISTINCT FROM 26214400
       OR b.allowed_mime_types IS DISTINCT FROM v_mimes THEN
      RAISE EXCEPTION 'Asset 6 storage preflight failed: existing ch-client-delivery bucket is not private or does not match the approved size/MIME contract';
    END IF;
  END IF;
END
$bucket_preflight$;

-- Names are unique to Asset 6; existing client-vault policies remain untouched.
CREATE POLICY asset6_delivery_objects_read
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'ch-client-delivery'
  AND CASE
    WHEN name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    THEN public.delivery_can_read_file(split_part(name,'/',2)::uuid)
    ELSE false
  END
);
CREATE POLICY asset6_delivery_objects_staff_insert
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'ch-client-delivery'
  AND public.delivery_is_ch_staff()
  AND name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
);

CREATE POLICY asset6_delivery_objects_staff_delete
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'ch-client-delivery' AND public.delivery_is_ch_staff());

CREATE OR REPLACE FUNCTION public.delivery_create_file_version(
  p_project_file_id uuid,
  p_original_filename text,
  p_mime_type text,
  p_size_bytes bigint
)
RETURNS public.project_file_versions
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_file public.project_files;
  v_version public.project_file_versions;
  v_number integer;
  v_id uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may stage a delivery file version';
  END IF;
  IF length(coalesce(p_original_filename,'')) NOT BETWEEN 1 AND 255
     OR p_mime_type NOT IN (
       'application/pdf','image/png','image/jpeg','image/webp','text/plain','text/csv',
       'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
       'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
       'application/vnd.openxmlformats-officedocument.presentationml.presentation'
     )
     OR p_size_bytes NOT BETWEEN 1 AND 26214400 THEN
    RAISE EXCEPTION 'File name, MIME type, or size is not allowed';
  END IF;

  SELECT * INTO v_file FROM public.project_files
  WHERE id=p_project_file_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery file not found'; END IF;

  SELECT coalesce(max(version_number),0)+1 INTO v_number
  FROM public.project_file_versions WHERE project_file_id=p_project_file_id;

  INSERT INTO public.project_file_versions (
    id, project_file_id, project_id, version_number, storage_path, original_filename,
    mime_type, size_bytes, uploaded_by
  ) VALUES (
    v_id, p_project_file_id, v_file.project_id, v_number,
    (v_file.project_id::text || '/' || p_project_file_id::text || '/' || v_id::text),
    p_original_filename, p_mime_type, p_size_bytes, auth.uid()
  ) RETURNING * INTO v_version;

  RETURN v_version;
END;
$$;

CREATE OR REPLACE FUNCTION public.finalize_delivery_file_version(
  p_project_file_id uuid,
  p_version_number integer
)
RETURNS public.project_files
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_file public.project_files;
  v_version public.project_file_versions;
  v_storage_size bigint;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may finalize a delivery file version';
  END IF;

  SELECT * INTO v_file FROM public.project_files
  WHERE id=p_project_file_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery file not found'; END IF;

  SELECT * INTO v_version FROM public.project_file_versions
  WHERE project_file_id=p_project_file_id
    AND version_number=p_version_number
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery file version not found'; END IF;

  SELECT nullif(o.metadata->>'size','')::bigint INTO v_storage_size
  FROM storage.objects o
  WHERE o.bucket_id='ch-client-delivery'
    AND o.name=v_version.storage_path;

  IF NOT FOUND OR v_storage_size IS DISTINCT FROM v_version.size_bytes THEN
    RAISE EXCEPTION 'Uploaded object is missing or its stored size does not match the registered version';
  END IF;

  UPDATE public.project_files
  SET current_version_number=p_version_number, updated_at=now()
  WHERE id=p_project_file_id
  RETURNING * INTO v_file;

  UPDATE public.project_review_requests
  SET status='superseded', updated_at=now()
  WHERE project_id=v_file.project_id
    AND file_version_id IN (
      SELECT oldv.id
      FROM public.project_file_versions oldv
      WHERE oldv.project_file_id=p_project_file_id
        AND oldv.version_number < p_version_number
    )
    AND status='pending';

  RETURN v_file;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_discard_file_version(p_version_id uuid)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_version public.project_file_versions;
  v_file public.project_files;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may discard an incomplete delivery file version';
  END IF;

  SELECT * INTO v_version FROM public.project_file_versions
  WHERE id=p_version_id FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;

  SELECT * INTO v_file FROM public.project_files
  WHERE id=v_version.project_file_id FOR UPDATE;

  IF v_file.current_version_number >= v_version.version_number
     OR EXISTS (SELECT 1 FROM public.project_review_requests WHERE file_version_id=v_version.id)
     OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='ch-client-delivery' AND name=v_version.storage_path) THEN
    RAISE EXCEPTION 'Version is already finalized, reviewed, or has a stored object; use the explicit storage cleanup process';
  END IF;

  DELETE FROM public.project_file_versions WHERE id=p_version_id;
  RETURN true;
END;
$$;

ALTER FUNCTION public.delivery_create_file_version(uuid,text,text,bigint) OWNER TO postgres;
ALTER FUNCTION public.finalize_delivery_file_version(uuid,integer) OWNER TO postgres;
ALTER FUNCTION public.delivery_discard_file_version(uuid) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.delivery_create_file_version(uuid,text,text,bigint) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.finalize_delivery_file_version(uuid,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_discard_file_version(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.delivery_create_file_version(uuid,text,text,bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.finalize_delivery_file_version(uuid,integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_discard_file_version(uuid) TO authenticated, service_role;

COMMIT;

    THEN public.delivery_can_read_file(split_part(name,'/',2)::uuid)
    ELSE false
  END
);

CREATE POLICY asset6_delivery_objects_staff_insert
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'ch-client-delivery'
  AND public.delivery_is_ch_staff()
  AND name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
);

CREATE POLICY asset6_delivery_objects_staff_delete
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'ch-client-delivery' AND public.delivery_is_ch_staff());

CREATE OR REPLACE FUNCTION public.delivery_create_file_version(
  p_project_file_id uuid,
  p_original_filename text,
  p_mime_type text,
  p_size_bytes bigint
)
RETURNS public.project_file_versions
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_file public.project_files;
  v_version public.project_file_versions;
  v_number integer;
  v_id uuid := gen_random_uuid();
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may stage a delivery file version';
  END IF;
  IF length(coalesce(p_original_filename,'')) NOT BETWEEN 1 AND 255
     OR p_mime_type NOT IN (
       'application/pdf','image/png','image/jpeg','image/webp','text/plain','text/csv',
       'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
       'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
       'application/vnd.openxmlformats-officedocument.presentationml.presentation'
     )
     OR p_size_bytes NOT BETWEEN 1 AND 26214400 THEN
    RAISE EXCEPTION 'File name, MIME type, or size is not allowed';
  END IF;

  SELECT * INTO v_file FROM public.project_files
  WHERE id=p_project_file_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery file not found'; END IF;

  SELECT coalesce(max(version_number),0)+1 INTO v_number
  FROM public.project_file_versions WHERE project_file_id=p_project_file_id;

  INSERT INTO public.project_file_versions (
    id, project_file_id, version_number, storage_path, original_filename,
    mime_type, size_bytes, uploaded_by
  ) VALUES (
    v_id, p_project_file_id, v_number,
    (v_file.project_id::text || '/' || p_project_file_id::text || '/' || v_id::text),
    p_original_filename, p_mime_type, p_size_bytes, auth.uid()
  ) RETURNING * INTO v_version;

  RETURN v_version;
END;
$$;

CREATE OR REPLACE FUNCTION public.finalize_delivery_file_version(
  p_project_file_id uuid,
  p_version_number integer
)
RETURNS public.project_files
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_file public.project_files;
  v_version public.project_file_versions;
  v_storage_size bigint;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may finalize a delivery file version';
  END IF;

  SELECT * INTO v_file FROM public.project_files
  WHERE id=p_project_file_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery file not found'; END IF;

  SELECT * INTO v_version FROM public.project_file_versions
  WHERE project_file_id=p_project_file_id
    AND version_number=p_version_number
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery file version not found'; END IF;

  SELECT nullif(o.metadata->>'size','')::bigint INTO v_storage_size
  FROM storage.objects o
  WHERE o.bucket_id='ch-client-delivery'
    AND o.name=v_version.storage_path;

  IF NOT FOUND OR v_storage_size IS DISTINCT FROM v_version.size_bytes THEN
    RAISE EXCEPTION 'Uploaded object is missing or its stored size does not match the registered version';
  END IF;

  UPDATE public.project_files
  SET current_version_number=p_version_number, updated_at=now()
  WHERE id=p_project_file_id
  RETURNING * INTO v_file;

  UPDATE public.project_review_requests
  SET status='superseded', updated_at=now()
  WHERE project_id=v_file.project_id
    AND file_version_id IN (
      SELECT oldv.id
      FROM public.project_file_versions oldv
      WHERE oldv.project_file_id=p_project_file_id
        AND oldv.version_number < p_version_number
    )
    AND status='pending';

  RETURN v_file;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_discard_file_version(p_version_id uuid)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_version public.project_file_versions;
  v_file public.project_files;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may discard an incomplete delivery file version';
  END IF;

  SELECT * INTO v_version FROM public.project_file_versions
  WHERE id=p_version_id FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;

  SELECT * INTO v_file FROM public.project_files
  WHERE id=v_version.project_file_id FOR UPDATE;

  IF v_file.current_version_number >= v_version.version_number
     OR EXISTS (SELECT 1 FROM public.project_review_requests WHERE file_version_id=v_version.id)
     OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='ch-client-delivery' AND name=v_version.storage_path) THEN
    RAISE EXCEPTION 'Version is already finalized, reviewed, or has a stored object; use the explicit storage cleanup process';
  END IF;

  DELETE FROM public.project_file_versions WHERE id=p_version_id;
  RETURN true;
END;
$$;

ALTER FUNCTION public.delivery_create_file_version(uuid,text,text,bigint) OWNER TO postgres;
ALTER FUNCTION public.finalize_delivery_file_version(uuid,integer) OWNER TO postgres;
ALTER FUNCTION public.delivery_discard_file_version(uuid) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.delivery_create_file_version(uuid,text,text,bigint) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.finalize_delivery_file_version(uuid,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_discard_file_version(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.delivery_create_file_version(uuid,text,text,bigint) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.finalize_delivery_file_version(uuid,integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_discard_file_version(uuid) TO authenticated, service_role;

COMMIT;
