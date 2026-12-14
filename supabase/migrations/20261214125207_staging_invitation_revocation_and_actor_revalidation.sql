CREATE OR REPLACE FUNCTION public.accept_organization_invitation(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid:=auth.uid(); v_email text; v_confirmed_at timestamptz;
  v_invitation public.organization_invitations%ROWTYPE;
  v_inviter_admin boolean; v_inviter_internal boolean; v_inviter_org_owner boolean;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_token IS NULL OR p_token !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'Invitation token is invalid' USING ERRCODE='22023'; END IF;
  SELECT lower(email),email_confirmed_at INTO v_email,v_confirmed_at FROM auth.users WHERE id=v_actor;
  IF v_email IS NULL OR v_confirmed_at IS NULL THEN RAISE EXCEPTION 'A confirmed email identity is required' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_invitation FROM public.organization_invitations
  WHERE token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex') FOR UPDATE;
  IF NOT FOUND OR v_invitation.accepted_at IS NOT NULL OR v_invitation.revoked_at IS NOT NULL
    OR v_invitation.expires_at<=now() OR v_invitation.email<>v_email THEN
    RAISE EXCEPTION 'Invitation is invalid, expired, already used, or belongs to another email' USING ERRCODE='42501';
  END IF;
  SELECT EXISTS(SELECT 1 FROM public.user_roles ur WHERE ur.user_id=v_invitation.created_by AND ur.role='admin'::public.app_role) INTO v_inviter_admin;
  SELECT EXISTS(
    SELECT 1 FROM public.organization_memberships m JOIN public.organizations o ON o.id=m.organization_id
    WHERE m.user_id=v_invitation.created_by AND o.is_ch_internal=true AND m.role IN ('owner'::public.org_role,'team_member'::public.org_role)
  ) INTO v_inviter_internal;
  SELECT EXISTS(
    SELECT 1 FROM public.organization_memberships m
    WHERE m.user_id=v_invitation.created_by AND m.organization_id=v_invitation.organization_id AND m.role='owner'::public.org_role
  ) INTO v_inviter_org_owner;
  IF v_invitation.role='owner'::public.org_role AND NOT v_inviter_admin THEN
    RAISE EXCEPTION 'The platform administrator who issued this owner invitation is no longer authorized' USING ERRCODE='42501';
  ELSIF v_invitation.role IN ('team_member'::public.org_role,'contractor'::public.org_role) AND NOT (v_inviter_admin OR v_inviter_internal) THEN
    RAISE EXCEPTION 'The invitation issuer is no longer authorized' USING ERRCODE='42501';
  ELSIF v_invitation.role IN ('client_admin'::public.org_role,'client_contributor'::public.org_role,'client_billing'::public.org_role)
    AND NOT (v_inviter_admin OR v_inviter_internal OR v_inviter_org_owner) THEN
    RAISE EXCEPTION 'The invitation issuer is no longer authorized' USING ERRCODE='42501';
  END IF;
  IF EXISTS(SELECT 1 FROM public.organization_memberships WHERE organization_id=v_invitation.organization_id AND user_id=v_actor) THEN
    RAISE EXCEPTION 'This account is already a member of the organization' USING ERRCODE='23505';
  END IF;
  INSERT INTO public.organization_memberships(organization_id,user_id,role,invited_by)
  VALUES(v_invitation.organization_id,v_actor,v_invitation.role,v_invitation.created_by);
  UPDATE public.organization_invitations SET accepted_at=now(),accepted_by=v_actor WHERE id=v_invitation.id;
  INSERT INTO public.delivery_audit_events(actor_id,organization_id,action,target_table,target_id,metadata)
  VALUES(v_actor,v_invitation.organization_id,'organization_invitation_accepted','organization_invitations',v_invitation.id,jsonb_build_object('role',v_invitation.role));
  RETURN jsonb_build_object('organization_id',v_invitation.organization_id,'role',v_invitation.role,'invitation_id',v_invitation.id);
END;
$$;

CREATE OR REPLACE FUNCTION public.revoke_organization_invitation(p_invitation_id uuid,p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid:=auth.uid(); v_invitation public.organization_invitations%ROWTYPE;
  v_admin boolean; v_internal boolean; v_org_owner boolean;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  IF p_reason IS NULL OR length(btrim(p_reason))<10 OR length(p_reason)>1000 THEN
    RAISE EXCEPTION 'A reason between 10 and 1000 characters is required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_invitation FROM public.organization_invitations WHERE id=p_invitation_id FOR UPDATE;
  IF NOT FOUND OR v_invitation.accepted_at IS NOT NULL OR v_invitation.revoked_at IS NOT NULL THEN
    RAISE EXCEPTION 'Pending invitation not found' USING ERRCODE='P0002';
  END IF;
  SELECT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=v_actor AND role='admin'::public.app_role) INTO v_admin;
  SELECT EXISTS(
    SELECT 1 FROM public.organization_memberships m JOIN public.organizations o ON o.id=m.organization_id
    WHERE m.user_id=v_actor AND o.is_ch_internal=true AND m.role IN ('owner'::public.org_role,'team_member'::public.org_role)
  ) INTO v_internal;
  SELECT EXISTS(
    SELECT 1 FROM public.organization_memberships
    WHERE user_id=v_actor AND organization_id=v_invitation.organization_id AND role='owner'::public.org_role
  ) INTO v_org_owner;
  IF NOT (v_admin OR v_internal OR v_org_owner) THEN RAISE EXCEPTION 'Invitation management access required' USING ERRCODE='42501'; END IF;
  UPDATE public.organization_invitations SET revoked_at=now() WHERE id=p_invitation_id;
  INSERT INTO public.delivery_audit_events(actor_id,organization_id,action,target_table,target_id,metadata)
  VALUES(v_actor,v_invitation.organization_id,'organization_invitation_revoked','organization_invitations',p_invitation_id,jsonb_build_object('reason',btrim(p_reason)));
END;
$$;

REVOKE ALL ON FUNCTION public.accept_organization_invitation(text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.revoke_organization_invitation(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.accept_organization_invitation(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_organization_invitation(uuid,text) TO authenticated;
