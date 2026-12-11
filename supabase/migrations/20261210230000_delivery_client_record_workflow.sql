-- Asset 6 follow-up: safely list and create client records for an organization.
-- This is additive and intentionally does not modify create_client_organization.

CREATE OR REPLACE FUNCTION public.delivery_list_organization_clients(
  p_organization_id uuid
)
RETURNS TABLE (
  id uuid,
  name text,
  company text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.organizations o
    JOIN public.organization_memberships om
      ON om.organization_id = o.id
    WHERE o.id = p_organization_id
      AND o.is_ch_internal = false
      AND om.user_id = auth.uid()
      AND om.role IN ('owner'::public.org_role, 'team_member'::public.org_role)
  ) THEN
    RAISE EXCEPTION 'not authorized for this client organization';
  END IF;

  RETURN QUERY
  SELECT c.id, c.name, c.company
  FROM public.clients c
  WHERE c.organization_id = p_organization_id
  ORDER BY c.name;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_create_client_record(
  p_organization_id uuid,
  p_name text,
  p_email text,
  p_company text DEFAULT NULL,
  p_phone text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_client_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_ch_internal_staff(auth.uid()) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.organizations o
    JOIN public.organization_memberships om
      ON om.organization_id = o.id
    WHERE o.id = p_organization_id
      AND o.is_ch_internal = false
      AND om.user_id = auth.uid()
      AND om.role IN ('owner'::public.org_role, 'team_member'::public.org_role)
  ) THEN
    RAISE EXCEPTION 'not authorized for this client organization';
  END IF;

  IF length(trim(COALESCE(p_name, ''))) NOT BETWEEN 2 AND 160 THEN
    RAISE EXCEPTION 'client name must be between 2 and 160 characters';
  END IF;

  IF length(trim(COALESCE(p_email, ''))) NOT BETWEEN 3 AND 320
     OR position('@' IN trim(p_email)) < 2 THEN
    RAISE EXCEPTION 'a valid client email is required';
  END IF;

  INSERT INTO public.clients (
    organization_id,
    name,
    email,
    company,
    phone
  )
  VALUES (
    p_organization_id,
    trim(p_name),
    lower(trim(p_email)),
    NULLIF(trim(COALESCE(p_company, '')), ''),
    NULLIF(trim(COALESCE(p_phone, '')), '')
  )
  RETURNING id INTO v_client_id;

  RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION public.delivery_list_organization_clients(uuid)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_create_client_record(uuid, text, text, text, text)
  FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.delivery_list_organization_clients(uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_create_client_record(uuid, text, text, text, text)
  TO authenticated;

NOTIFY pgrst, 'reload schema';
