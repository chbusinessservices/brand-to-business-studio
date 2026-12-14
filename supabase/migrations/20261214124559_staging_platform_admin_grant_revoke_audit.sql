CREATE OR REPLACE FUNCTION public.create_organization_invitation(
  p_organization_id uuid, p_email text, p_role public.org_role
)
RETURNS TABLE (invitation_id uuid, invitation_token text, expires_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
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
  IF v_actor IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501'; END IF;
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
  IF NOT v_is_internal AND p_role NOT IN ('client_admin'::public.org_role,'client_contributor'::public.org_role,'client_billing'::public.org_role) THEN
    RAISE EXCEPTION 'Organization owners may invite only client roles' USING ERRCODE = '42501';
  END IF;
  IF p_role IN ('team_member'::public.org_role,'contractor'::public.org_role) AND NOT v_is_internal THEN
    RAISE EXCEPTION 'Only CH staff may invite internal team members or contractors' USING ERRCODE = '42501';
  END IF;
  UPDATE public.organization_invitations SET revoked_at=now()
  WHERE organization_id=p_organization_id AND lower(email)=v_email AND accepted_at IS NULL AND revoked_at IS NULL;
  v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  INSERT INTO public.organization_invitations(organization_id,email,role,token_hash,created_by,expires_at)
  VALUES(p_organization_id,v_email,p_role,encode(sha256(convert_to(v_token,'UTF8')),'hex'),v_actor,v_expires)
  RETURNING id INTO v_id;
  INSERT INTO public.delivery_audit_events(actor_id,organization_id,action,target_table,target_id,metadata)
  VALUES(v_actor,p_organization_id,'organization_invitation_created','organization_invitations',v_id,jsonb_build_object('role',p_role,'expires_at',v_expires));
  RETURN QUERY SELECT v_id,v_token,v_expires;
END;
$$;
CREATE OR REPLACE FUNCTION public.accept_organization_invitation(p_token text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid(); v_email text; v_confirmed_at timestamptz;
  v_invitation public.organization_invitations%ROWTYPE;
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
CREATE OR REPLACE FUNCTION public.grant_platform_admin(p_user_id uuid,p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_actor uuid:=auth.uid(); v_confirmed_at timestamptz; v_deleted_at timestamptz; v_banned_until timestamptz; v_rows integer;
BEGIN
  PERFORM pg_advisory_xact_lock(614,601);
  IF v_actor IS NULL OR NOT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=v_actor AND role='admin'::public.app_role) THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE='42501';
  END IF;
  IF p_user_id IS NULL OR p_reason IS NULL OR length(btrim(p_reason))<10 OR length(p_reason)>1000 THEN
    RAISE EXCEPTION 'A target user and reason between 10 and 1000 characters are required' USING ERRCODE='22023';
  END IF;
  SELECT email_confirmed_at,deleted_at,banned_until INTO v_confirmed_at,v_deleted_at,v_banned_until FROM auth.users WHERE id=p_user_id FOR UPDATE;
  IF NOT FOUND OR v_confirmed_at IS NULL OR v_deleted_at IS NOT NULL OR (v_banned_until IS NOT NULL AND v_banned_until>now()) THEN
    RAISE EXCEPTION 'Target user must be active with a confirmed email' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.user_roles(user_id,role) VALUES(p_user_id,'admin'::public.app_role) ON CONFLICT(user_id,role) DO NOTHING;
  GET DIAGNOSTICS v_rows=ROW_COUNT;
  IF v_rows=0 THEN RAISE EXCEPTION 'Target user is already a platform administrator' USING ERRCODE='23505'; END IF;
  INSERT INTO public.delivery_audit_events(actor_id,action,target_table,target_id,metadata)
  VALUES(v_actor,'platform_admin_granted','user_roles',p_user_id,jsonb_build_object('reason',btrim(p_reason)));
END;
$$;
CREATE OR REPLACE FUNCTION public.revoke_platform_admin(p_user_id uuid,p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_actor uuid:=auth.uid(); v_admin_count integer; v_rows integer;
BEGIN
  PERFORM pg_advisory_xact_lock(614,601);
  IF v_actor IS NULL OR NOT EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=v_actor AND role='admin'::public.app_role) THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE='42501';
  END IF;
  IF p_user_id IS NULL OR p_reason IS NULL OR length(btrim(p_reason))<10 OR length(p_reason)>1000 THEN
    RAISE EXCEPTION 'A target user and reason between 10 and 1000 characters are required' USING ERRCODE='22023';
  END IF;
  SELECT count(*) INTO v_admin_count FROM public.user_roles WHERE role='admin'::public.app_role;
  IF v_admin_count<=1 AND EXISTS(SELECT 1 FROM public.user_roles WHERE user_id=p_user_id AND role='admin'::public.app_role) THEN
    RAISE EXCEPTION 'Cannot revoke the final platform administrator' USING ERRCODE='42501';
  END IF;
  DELETE FROM public.user_roles WHERE user_id=p_user_id AND role='admin'::public.app_role;
  GET DIAGNOSTICS v_rows=ROW_COUNT;
  IF v_rows=0 THEN RAISE EXCEPTION 'Target user is not a platform administrator' USING ERRCODE='P0002'; END IF;
  INSERT INTO public.delivery_audit_events(actor_id,action,target_table,target_id,metadata)
  VALUES(v_actor,'platform_admin_revoked','user_roles',p_user_id,jsonb_build_object('reason',btrim(p_reason)));
END;
$$;
REVOKE ALL ON FUNCTION public.create_organization_invitation(uuid,text,public.org_role) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.accept_organization_invitation(text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.grant_platform_admin(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.revoke_platform_admin(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_organization_invitation(uuid,text,public.org_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_organization_invitation(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.grant_platform_admin(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_platform_admin(uuid,text) TO authenticated;
