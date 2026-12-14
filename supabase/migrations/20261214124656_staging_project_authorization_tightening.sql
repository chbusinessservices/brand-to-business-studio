ALTER TABLE public.organization_invitations
  DROP CONSTRAINT IF EXISTS organization_invitations_role_check;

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
  v_is_platform_admin boolean;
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
  v_is_internal := coalesce(public.is_ch_internal_staff(v_actor), false);
  v_is_platform_admin := EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id=v_actor AND ur.role='admin'::public.app_role);
  v_org_role := public.current_org_role(p_organization_id);
  IF NOT v_is_internal AND NOT v_is_platform_admin AND v_org_role IS DISTINCT FROM 'owner' THEN
    RAISE EXCEPTION 'Organization owner or CH staff access required' USING ERRCODE = '42501';
  END IF;
  IF p_role IS NULL THEN RAISE EXCEPTION 'Invitation role is required' USING ERRCODE = '22023'; END IF;
  IF p_role='owner'::public.org_role AND NOT v_is_platform_admin THEN
    RAISE EXCEPTION 'Only a platform administrator may invite an organization owner' USING ERRCODE = '42501';
  END IF;
  IF p_role IN ('team_member'::public.org_role,'contractor'::public.org_role) AND NOT (v_is_internal OR v_is_platform_admin) THEN
    RAISE EXCEPTION 'Only CH staff or a platform administrator may invite internal team members or contractors' USING ERRCODE = '42501';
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

CREATE OR REPLACE FUNCTION public.can_manage_project(p_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
  SELECT public.is_ch_internal_staff(auth.uid())
$function$;

CREATE OR REPLACE FUNCTION public.is_project_client(p_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
  SELECT NOT public.is_ch_internal_staff(auth.uid())
    AND EXISTS (
      SELECT 1 FROM public.projects p
      JOIN public.organizations o ON o.id=p.organization_id
      JOIN public.organization_memberships m ON m.organization_id=o.id
      WHERE p.id=p_project_id AND o.is_ch_internal=false AND m.user_id=auth.uid()
        AND m.role IN ('owner'::public.org_role,'contractor'::public.org_role,'client_admin'::public.org_role,'client_contributor'::public.org_role,'client_billing'::public.org_role)
    )
$function$;

REVOKE ALL ON FUNCTION public.create_organization_invitation(uuid,text,public.org_role) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_organization_invitation(uuid,text,public.org_role) TO authenticated;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
