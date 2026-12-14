CREATE OR REPLACE FUNCTION public.delivery_list_organization_clients(p_organization_id uuid)
RETURNS TABLE(id uuid,name text,email text,company text,phone text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'CH internal staff access required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.organizations o WHERE o.id=p_organization_id AND o.is_ch_internal=false) THEN
    RAISE EXCEPTION 'Client organization not found' USING ERRCODE='P0002';
  END IF;
  RETURN QUERY SELECT c.id,c.name,c.email,c.company,c.phone
  FROM public.clients c WHERE c.organization_id=p_organization_id ORDER BY c.name;
END;
$$;
REVOKE ALL ON FUNCTION public.delivery_list_organization_clients(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_organization_clients(uuid) TO authenticated;
