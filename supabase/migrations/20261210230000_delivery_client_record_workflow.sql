-- Additive client-record support for the Asset 6 delivery workspace.
-- The client directory is accessed only through the scoped RPCs below.

CREATE TABLE IF NOT EXISTS public.clients (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(btrim(name)) BETWEEN 2 AND 160),
  email text NOT NULL CHECK (length(btrim(email)) BETWEEN 3 AND 320 AND position('@' IN email) > 1),
  company text,
  phone text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS clients_org_email_unique ON public.clients(organization_id, lower(email));
CREATE INDEX IF NOT EXISTS clients_org_name_idx ON public.clients(organization_id, name);
ALTER TABLE public.clients ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.clients FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.delivery_list_organization_clients(p_organization_id uuid)
RETURNS TABLE (id uuid, name text, email text, company text, phone text)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'not authorized' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.organizations o
    JOIN public.organization_memberships om ON om.organization_id=o.id
    WHERE o.id=p_organization_id AND o.is_ch_internal=false
      AND om.user_id=auth.uid() AND om.role IN ('owner'::public.org_role,'team_member'::public.org_role)
  ) THEN
    RAISE EXCEPTION 'not authorized for this client organization' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY SELECT c.id,c.name,c.email,c.company,c.phone
  FROM public.clients c WHERE c.organization_id=p_organization_id ORDER BY c.name;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_create_client_record(
  p_organization_id uuid,p_name text,p_email text,p_company text DEFAULT NULL,p_phone text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE v_client_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'not authorized' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.organizations o
    JOIN public.organization_memberships om ON om.organization_id=o.id
    WHERE o.id=p_organization_id AND o.is_ch_internal=false
      AND om.user_id=auth.uid() AND om.role IN ('owner'::public.org_role,'team_member'::public.org_role)
  ) THEN
    RAISE EXCEPTION 'not authorized for this client organization' USING ERRCODE = '42501';
  END IF;
  IF length(btrim(coalesce(p_name,''))) NOT BETWEEN 2 AND 160 THEN
    RAISE EXCEPTION 'client name must be between 2 and 160 characters' USING ERRCODE = '22023';
  END IF;
  IF length(btrim(coalesce(p_email,''))) NOT BETWEEN 3 AND 320 OR position('@' IN btrim(p_email)) < 2 THEN
    RAISE EXCEPTION 'a valid client email is required' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.clients(organization_id,name,email,company,phone,created_by)
  VALUES(p_organization_id,btrim(p_name),lower(btrim(p_email)),nullif(btrim(coalesce(p_company,'')),''),nullif(btrim(coalesce(p_phone,'')),''),auth.uid())
  RETURNING id INTO v_client_id;
  INSERT INTO public.delivery_audit_events(actor_id,organization_id,action,target_table,target_id,metadata)
  VALUES(auth.uid(),p_organization_id,'client_record.created','clients',v_client_id,jsonb_build_object('name',btrim(p_name)));
  RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.delivery_list_organization_clients(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_create_client_record(uuid,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_organization_clients(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_create_client_record(uuid,text,text,text,text) TO authenticated;

NOTIFY pgrst, 'reload schema';
