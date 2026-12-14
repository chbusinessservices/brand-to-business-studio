CREATE OR REPLACE FUNCTION public.delivery_get_client_billing_links()
RETURNS TABLE(id uuid,label text,url text,status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$ SELECT * FROM public.get_client_billing_links() $$;

CREATE OR REPLACE FUNCTION public.delivery_complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$ SELECT public.complete_client_task(p_task_id) $$;

CREATE OR REPLACE FUNCTION public.delivery_submit_client_input(p_request_id uuid,p_response_text text)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$ SELECT public.submit_client_input(p_request_id,p_response_text) $$;

CREATE OR REPLACE FUNCTION public.delivery_record_client_approval(
  p_review_request_id uuid,p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$ SELECT public.record_client_approval(p_review_request_id,p_decision,p_comments,p_disclaimer_acknowledged) $$;

CREATE OR REPLACE FUNCTION public.delivery_finalize_file_version_upload(p_project_file_version_id uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_file_id uuid; v_version integer;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  SELECT project_file_id,version_number INTO v_file_id,v_version
  FROM public.project_file_versions WHERE id=p_project_file_version_id AND uploaded_by=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'Uploaded version not found for this user' USING ERRCODE='42501'; END IF;
  RETURN public.finalize_delivery_file_version(v_file_id,v_version);
END;
$$;

REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid,text) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid,public.delivery_approval_status,text,boolean) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.finalize_delivery_file_version(uuid,integer) FROM PUBLIC,anon,authenticated;

REVOKE ALL ON FUNCTION public.delivery_get_client_billing_links() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_complete_client_task(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_submit_client_input(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_record_client_approval(uuid,public.delivery_approval_status,text,boolean) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_finalize_file_version_upload(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.delivery_get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_submit_client_input(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_record_client_approval(uuid,public.delivery_approval_status,text,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_finalize_file_version_upload(uuid) TO authenticated;
