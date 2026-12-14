CREATE OR REPLACE FUNCTION public.delivery_get_client_billing_links()
RETURNS TABLE(id uuid,label text,url text,status text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$ SELECT * FROM public.get_client_billing_links() $$;

CREATE OR REPLACE FUNCTION public.delivery_complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $$ SELECT public.complete_client_task(p_task_id) $$;

CREATE OR REPLACE FUNCTION public.delivery_submit_client_input(p_request_id uuid,p_response_text text)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $$ SELECT public.submit_client_input(p_request_id,p_response_text) $$;

CREATE OR REPLACE FUNCTION public.delivery_record_client_approval(
  p_review_request_id uuid,p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE sql SECURITY INVOKER SET search_path = ''
AS $$ SELECT public.record_client_approval(p_review_request_id,p_decision,p_comments,p_disclaimer_acknowledged) $$;

CREATE OR REPLACE FUNCTION public.delivery_register_file_version(
  p_project_file_id uuid,p_original_filename text,p_mime_type text,p_size_bytes bigint
)
RETURNS TABLE(id uuid,storage_path text,version_number integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid:=auth.uid(); v_project_id uuid; v_organization_id uuid;
  v_visibility public.delivery_visibility; v_current_version integer;
  v_role text; v_is_internal boolean; v_safe_filename text; v_version integer;
  v_path text; v_id uuid;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_original_filename IS NULL OR length(p_original_filename) NOT BETWEEN 1 AND 255
    OR p_mime_type IS NULL OR p_size_bytes IS NULL OR p_size_bytes NOT BETWEEN 1 AND 26214400
    OR p_mime_type NOT IN (
      'application/pdf','image/png','image/jpeg','image/webp','text/plain','text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    ) THEN
    RAISE EXCEPTION 'File metadata is invalid or outside the permitted limits' USING ERRCODE='22023';
  END IF;
  SELECT f.project_id,p.organization_id,f.visibility,f.current_version_number
  INTO v_project_id,v_organization_id,v_visibility,v_current_version
  FROM public.project_files f JOIN public.projects p ON p.id=f.project_id
  WHERE f.id=p_project_file_id FOR UPDATE OF f;
  IF NOT FOUND THEN RAISE EXCEPTION 'File record not found' USING ERRCODE='P0002'; END IF;
  IF NOT public.can_access_project(v_project_id) THEN RAISE EXCEPTION 'Project access required' USING ERRCODE='42501'; END IF;
  v_is_internal:=public.is_ch_internal_staff(v_actor);
  v_role:=public.current_org_role(v_organization_id);
  IF NOT v_is_internal AND NOT (
    v_role='contractor' AND v_visibility='client_review'::public.delivery_visibility
    AND EXISTS(SELECT 1 FROM public.project_assignments pa WHERE pa.project_id=v_project_id AND pa.user_id=v_actor AND pa.role='contractor'::public.org_role)
  ) THEN RAISE EXCEPTION 'File upload access denied' USING ERRCODE='42501'; END IF;
  v_safe_filename:=regexp_replace(btrim(p_original_filename),'[^A-Za-z0-9._-]+','_','g');
  v_safe_filename:=regexp_replace(v_safe_filename,'\.{2,}','.','g');
  v_safe_filename:=regexp_replace(v_safe_filename,'^\.+','');
  IF v_safe_filename='' THEN v_safe_filename:='file'; END IF;
  v_version:=v_current_version+1;
  v_path:=v_project_id::text||'/'||p_project_file_id::text||'/'||v_version::text||'/'||v_safe_filename;
  INSERT INTO public.project_file_versions(project_file_id,version_number,storage_path,original_filename,mime_type,size_bytes,uploaded_by)
  VALUES(p_project_file_id,v_version,v_path,p_original_filename,p_mime_type,p_size_bytes,v_actor)
  RETURNING project_file_versions.id INTO v_id;
  RETURN QUERY SELECT v_id,v_path,v_version;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_finalize_file_version_upload(p_project_file_version_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE v_file_id uuid; v_version integer;
BEGIN
  SELECT project_file_id,version_number INTO v_file_id,v_version
  FROM public.project_file_versions WHERE id=p_project_file_version_id AND uploaded_by=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'Uploaded version not found for this user' USING ERRCODE='42501'; END IF;
  RETURN public.finalize_delivery_file_version(v_file_id,v_version);
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_create_review_request(
  p_project_id uuid,p_file_version_id uuid,p_request_message text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_actor uuid:=auth.uid(); v_request_id uuid;
BEGIN
  IF v_actor IS NULL OR NOT public.can_access_project(p_project_id) OR NOT public.can_manage_project(p_project_id) THEN
    RAISE EXCEPTION 'CH internal project management access required' USING ERRCODE='42501';
  END IF;
  IF length(coalesce(p_request_message,''))>3000 THEN RAISE EXCEPTION 'Review message is too long' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.project_file_versions fv JOIN public.project_files f ON f.id=fv.project_file_id
    WHERE fv.id=p_file_version_id AND f.project_id=p_project_id
      AND f.visibility='client_review'::public.delivery_visibility
      AND fv.version_number=f.current_version_number
  ) THEN RAISE EXCEPTION 'Only the current client-facing file version can be sent for review' USING ERRCODE='22023'; END IF;
  INSERT INTO public.project_review_requests(project_id,file_version_id,status,request_message,requested_by)
  VALUES(p_project_id,p_file_version_id,'pending'::public.delivery_approval_status,nullif(btrim(coalesce(p_request_message,'')),''),v_actor)
  RETURNING id INTO v_request_id;
  RETURN v_request_id;
END;
$$;

REVOKE ALL ON FUNCTION public.delivery_get_client_billing_links() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_complete_client_task(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_submit_client_input(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_record_client_approval(uuid,public.delivery_approval_status,text,boolean) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_register_file_version(uuid,text,text,bigint) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_finalize_file_version_upload(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_create_review_request(uuid,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.delivery_get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_submit_client_input(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_record_client_approval(uuid,public.delivery_approval_status,text,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_register_file_version(uuid,text,text,bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_finalize_file_version_upload(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_create_review_request(uuid,uuid,text) TO authenticated;
