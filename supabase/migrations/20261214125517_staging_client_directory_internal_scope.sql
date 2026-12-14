CREATE OR REPLACE FUNCTION public.delivery_list_organization_clients(p_organization_id uuid)
RETURNS TABLE(id uuid,name text,email text,company text,phone text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'CH internal staff access required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.organizations WHERE id=p_organization_id AND is_ch_internal=false) THEN
    RAISE EXCEPTION 'Client organization not found' USING ERRCODE='P0002';
  END IF;
  RETURN QUERY SELECT c.id,c.name,c.email,c.company,c.phone
  FROM public.clients c WHERE c.organization_id=p_organization_id ORDER BY c.name;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_create_client_record(
  p_organization_id uuid,p_name text,p_email text,p_company text DEFAULT NULL,p_phone text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp
AS $$
DECLARE v_client_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'CH internal staff access required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.organizations WHERE id=p_organization_id AND is_ch_internal=false) THEN
    RAISE EXCEPTION 'Client organization not found' USING ERRCODE='P0002';
  END IF;
  IF length(btrim(coalesce(p_name,''))) NOT BETWEEN 2 AND 160 THEN
    RAISE EXCEPTION 'client name must be between 2 and 160 characters' USING ERRCODE='22023';
  END IF;
  IF length(btrim(coalesce(p_email,''))) NOT BETWEEN 3 AND 320 OR position('@' IN btrim(p_email))<2 THEN
    RAISE EXCEPTION 'a valid client email is required' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.clients(organization_id,name,email,company,phone,created_by)
  VALUES(p_organization_id,btrim(p_name),lower(btrim(p_email)),nullif(btrim(coalesce(p_company,'')),''),nullif(btrim(coalesce(p_phone,'')),''),auth.uid())
  RETURNING id INTO v_client_id;
  INSERT INTO public.delivery_audit_events(actor_id,organization_id,action,target_table,target_id,metadata)
  VALUES(auth.uid(),p_organization_id,'client_record.created','clients',v_client_id,jsonb_build_object('name',btrim(p_name)));
  RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.delivery_list_organization_clients(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.delivery_create_client_record(uuid,text,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_organization_clients(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_create_client_record(uuid,text,text,text,text) TO authenticated;
