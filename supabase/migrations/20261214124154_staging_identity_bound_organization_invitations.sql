CREATE TABLE IF NOT EXISTS public.organization_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  email text NOT NULL,
  role public.org_role NOT NULL CHECK (role <> 'owner'::public.org_role),
  token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  accepted_at timestamptz,
  accepted_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  revoked_at timestamptz,
  CONSTRAINT organization_invitations_acceptance_pair
    CHECK ((accepted_at IS NULL AND accepted_by IS NULL) OR (accepted_at IS NOT NULL AND accepted_by IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS organization_invitations_pending_lookup
  ON public.organization_invitations (organization_id, lower(email))
  WHERE accepted_at IS NULL AND revoked_at IS NULL;

ALTER TABLE public.organization_invitations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.organization_invitations FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.create_organization_invitation(
  p_organization_id uuid,
  p_email text,
  p_role public.org_role
)
RETURNS TABLE (invitation_id uuid, invitation_token text, expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_email text := lower(btrim(p_email));
  v_is_internal boolean;
  v_org_role text;
  v_token text;
  v_id uuid;
  v_expires timestamptz := now() + interval '7 days';
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF v_email IS NULL OR length(v_email) < 5 OR length(v_email) > 320
     OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN
    RAISE EXCEPTION 'A valid invitation email is required' USING ERRCODE = '22023';
  END IF;

  IF p_role IS NULL OR p_role = 'owner'::public.org_role THEN
    RAISE EXCEPTION 'This role cannot be assigned through an invitation' USING ERRCODE = '42501';
  END IF;

  v_is_internal := coalesce(public.is_ch_internal_staff(v_actor), false);
  v_org_role := public.current_org_role(p_organization_id);

  IF NOT v_is_internal AND v_org_role IS DISTINCT FROM 'owner' THEN
    RAISE EXCEPTION 'Organization owner or CH staff access required' USING ERRCODE = '42501';
  END IF;

  IF NOT v_is_internal AND p_role NOT IN (
    'client_admin'::public.org_role,
    'client_contributor'::public.org_role,
    'client_billing'::public.org_role
  ) THEN
    RAISE EXCEPTION 'Organization owners may invite only client roles' USING ERRCODE = '42501';
  END IF;

  IF p_role IN ('team_member'::public.org_role, 'contractor'::public.org_role) AND NOT v_is_internal THEN
    RAISE EXCEPTION 'Only CH staff may invite internal team members or contractors' USING ERRCODE = '42501';
  END IF;

  UPDATE public.organization_invitations
  SET revoked_at = now()
  WHERE organization_id = p_organization_id
    AND lower(email) = v_email
    AND accepted_at IS NULL
    AND revoked_at IS NULL;

  v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');

  INSERT INTO public.organization_invitations (
    organization_id, email, role, token_hash, created_by, expires_at
  ) VALUES (
    p_organization_id, v_email, p_role,
    encode(sha256(convert_to(v_token, 'UTF8')), 'hex'),
    v_actor, v_expires
  )
  RETURNING id INTO v_id;

  RETURN QUERY SELECT v_id, v_token, v_expires;
END;
$$;

CREATE OR REPLACE FUNCTION public.accept_organization_invitation(p_token text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_email text;
  v_confirmed_at timestamptz;
  v_invitation public.organization_invitations%ROWTYPE;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_token IS NULL OR p_token !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Invitation token is invalid' USING ERRCODE = '22023';
  END IF;

  SELECT lower(email), email_confirmed_at
  INTO v_email, v_confirmed_at
  FROM auth.users
  WHERE id = v_actor;

  IF v_email IS NULL OR v_confirmed_at IS NULL THEN
    RAISE EXCEPTION 'A confirmed email identity is required' USING ERRCODE = '42501';
  END IF;

  SELECT *
  INTO v_invitation
  FROM public.organization_invitations
  WHERE token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
  FOR UPDATE;

  IF NOT FOUND
     OR v_invitation.accepted_at IS NOT NULL
     OR v_invitation.revoked_at IS NOT NULL
     OR v_invitation.expires_at <= now()
     OR v_invitation.email <> v_email THEN
    RAISE EXCEPTION 'Invitation is invalid, expired, already used, or belongs to another email'
      USING ERRCODE = '42501';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_invitation.organization_id
      AND user_id = v_actor
  ) THEN
    RAISE EXCEPTION 'This account is already a member of the organization'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.organization_memberships (
    organization_id, user_id, role, invited_by
  ) VALUES (
    v_invitation.organization_id, v_actor, v_invitation.role, v_invitation.created_by
  );

  UPDATE public.organization_invitations
  SET accepted_at = now(), accepted_by = v_actor
  WHERE id = v_invitation.id;

  RETURN jsonb_build_object(
    'organization_id', v_invitation.organization_id,
    'role', v_invitation.role,
    'invitation_id', v_invitation.id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_organization_invitation(uuid, text, public.org_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.accept_organization_invitation(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_organization_invitation(uuid, text, public.org_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_organization_invitation(text) TO authenticated;

REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_role) FROM PUBLIC, anon, authenticated;
