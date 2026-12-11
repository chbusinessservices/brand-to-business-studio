-- Asset 6 Stage D: email invitation lifecycle and identity-bound acceptance.
-- Email delivery is handled by the delivery-invite Edge Function using Auth
-- generated action links and a configured Resend sender. No client-supplied
-- user UUID is accepted as proof of identity.

BEGIN;

CREATE TABLE public.delivery_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  client_id uuid REFERENCES public.clients(id) ON DELETE CASCADE,
  project_id uuid REFERENCES public.projects(id) ON DELETE CASCADE,
  email text NOT NULL CHECK (email = lower(trim(email)) AND email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  role public.org_role NOT NULL CHECK (role IN (
    'team_member'::public.org_role,
    'contractor'::public.org_role,
    'client_admin'::public.org_role,
    'client_contributor'::public.org_role,
    'client_billing'::public.org_role
  )),
  token_hash text NOT NULL UNIQUE,
  invited_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  expires_at timestamptz NOT NULL,
  accepted_at timestamptz,
  accepted_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (role = 'team_member'::public.org_role AND client_id IS NULL AND project_id IS NULL)
    OR (role = 'client_admin'::public.org_role AND client_id IS NOT NULL AND project_id IS NULL)
    OR (role = 'client_billing'::public.org_role AND client_id IS NOT NULL AND project_id IS NULL)
    OR (role IN ('contractor'::public.org_role,'client_contributor'::public.org_role)
        AND client_id IS NOT NULL AND project_id IS NOT NULL)
  )
);

CREATE UNIQUE INDEX delivery_invitations_one_pending_email_role
ON public.delivery_invitations (organization_id, email, role)
WHERE accepted_at IS NULL AND revoked_at IS NULL;

CREATE INDEX delivery_invitations_expiry_idx
ON public.delivery_invitations (expires_at)
WHERE accepted_at IS NULL AND revoked_at IS NULL;

ALTER TABLE public.delivery_invitations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.delivery_invitations FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.delivery_invitations TO service_role;

CREATE OR REPLACE FUNCTION public.delivery_create_invitation(
  p_organization_id uuid,
  p_client_id uuid,
  p_project_id uuid,
  p_email text,
  p_role public.org_role,
  p_expires_in_days integer DEFAULT 7
)
RETURNS TABLE(invitation_id uuid, invited_email text, invitation_token text)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_email text := lower(trim(coalesce(p_email,'')));
  v_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  v_org public.organizations;
  v_client public.clients;
  v_project public.projects;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may issue delivery invitations';
  END IF;
  INSERT INTO public.profiles (id,email)
  SELECT id,lower(email) FROM auth.users WHERE id=auth.uid()
  ON CONFLICT (id) DO NOTHING;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id=auth.uid()) THEN
    RAISE EXCEPTION 'A CH profile is required to issue project-scoped invitations';
  END IF;
  IF v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'
     OR p_expires_in_days NOT BETWEEN 1 AND 30 THEN
    RAISE EXCEPTION 'A valid email and expiry between 1 and 30 days are required';
  END IF;

  SELECT * INTO v_org FROM public.organizations WHERE id=p_organization_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Organization not found'; END IF;

  IF p_role = 'team_member'::public.org_role AND NOT v_org.is_ch_internal THEN
    RAISE EXCEPTION 'Team-member invitations are restricted to the CH internal organization';
  END IF;

  IF p_role IN ('client_admin'::public.org_role,'client_billing'::public.org_role,
                'client_contributor'::public.org_role,'contractor'::public.org_role) THEN
    SELECT * INTO v_client FROM public.clients
    WHERE id=p_client_id AND organization_id=p_organization_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Client must belong to the selected organization'; END IF;
  END IF;

  IF p_role IN ('contractor'::public.org_role,'client_contributor'::public.org_role) THEN
    SELECT * INTO v_project FROM public.projects
    WHERE id=p_project_id AND client_id=p_client_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Project must belong to the selected client'; END IF;
  END IF;

  INSERT INTO public.delivery_invitations (
    organization_id, client_id, project_id, email, role,
    token_hash, invited_by, expires_at
  ) VALUES (
    p_organization_id, p_client_id, p_project_id, v_email, p_role,
    md5(v_token),
    auth.uid(), now() + make_interval(days => p_expires_in_days)
  )
  RETURNING id INTO v_id;

  RETURN QUERY SELECT v_id, v_email, v_token;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_accept_invitation(p_token text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth, extensions
AS $$
DECLARE
  v_inv public.delivery_invitations;
  v_email text;
  v_existing_role public.org_role;
BEGIN
  IF auth.uid() IS NULL OR length(coalesce(p_token,'')) <> 64 THEN
    RAISE EXCEPTION 'A signed-in user and valid invitation token are required';
  END IF;

  SELECT lower(email) INTO v_email FROM auth.users WHERE id=auth.uid();
  IF v_email IS NULL THEN RAISE EXCEPTION 'Authenticated email address is unavailable'; END IF;

  SELECT * INTO v_inv
  FROM public.delivery_invitations
  WHERE token_hash=md5(p_token)
  FOR UPDATE;

  IF NOT FOUND OR v_inv.revoked_at IS NOT NULL
     OR v_inv.expires_at <= now() OR v_inv.email <> v_email THEN
    RAISE EXCEPTION 'Invitation is invalid, expired, revoked, or belongs to another email';
  END IF;

  -- Safe retry: an invitation already accepted by this exact authenticated
  -- identity is idempotent, including React StrictMode / browser retry behavior.
  IF v_inv.accepted_at IS NOT NULL THEN
    IF v_inv.accepted_by = auth.uid() THEN
      RETURN v_inv.id;
    END IF;
    RAISE EXCEPTION 'Invitation has already been accepted by another account';
  END IF;

  INSERT INTO public.profiles (id,email)
  SELECT id,lower(email) FROM auth.users WHERE id=auth.uid()
  ON CONFLICT (id) DO NOTHING;

  SELECT role INTO v_existing_role
  FROM public.organization_memberships
  WHERE organization_id=v_inv.organization_id AND user_id=auth.uid();

  IF FOUND AND v_existing_role IS DISTINCT FROM v_inv.role THEN
    RAISE EXCEPTION 'This account already has a different organization role. Ask CH to review the existing membership before accepting.';
  END IF;

  INSERT INTO public.organization_memberships (organization_id,user_id,role)
  VALUES (v_inv.organization_id,auth.uid(),v_inv.role)
  ON CONFLICT (organization_id,user_id) DO NOTHING;

  IF v_inv.role = 'client_admin'::public.org_role THEN
    INSERT INTO public.client_memberships (client_id,user_id)
    VALUES (v_inv.client_id,auth.uid())
    ON CONFLICT (client_id,user_id) DO NOTHING;
  ELSIF v_inv.role IN ('contractor'::public.org_role,'client_contributor'::public.org_role) THEN
    INSERT INTO public.project_assignments (
      project_id,user_id,can_view,can_edit_tasks,can_manage_files,
      can_view_internal_notes,assigned_by,role
    ) VALUES (
      v_inv.project_id,auth.uid(),true,
      v_inv.role = 'client_contributor'::public.org_role,
      false,false,v_inv.invited_by,v_inv.role
    )
    ON CONFLICT (project_id,user_id) DO NOTHING;
  END IF;

  UPDATE public.delivery_invitations
  SET accepted_at=now(), accepted_by=auth.uid()
  WHERE id=v_inv.id;

  RETURN v_inv.id;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_revoke_invitation(p_invitation_id uuid)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may revoke delivery invitations';
  END IF;
  UPDATE public.delivery_invitations
  SET revoked_at=now()
  WHERE id=p_invitation_id AND accepted_at IS NULL AND revoked_at IS NULL;
  RETURN FOUND;
END;
$$;

ALTER FUNCTION public.delivery_create_invitation(uuid,uuid,uuid,text,public.org_role,integer) OWNER TO postgres;
ALTER FUNCTION public.delivery_accept_invitation(text) OWNER TO postgres;
ALTER FUNCTION public.delivery_revoke_invitation(uuid) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.delivery_create_invitation(uuid,uuid,uuid,text,public.org_role,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_accept_invitation(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_revoke_invitation(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.delivery_create_invitation(uuid,uuid,uuid,text,public.org_role,integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_accept_invitation(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_revoke_invitation(uuid) TO authenticated, service_role;

COMMIT;
