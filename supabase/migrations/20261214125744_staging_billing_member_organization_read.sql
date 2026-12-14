CREATE OR REPLACE FUNCTION public.is_org_member(p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships m
    WHERE m.organization_id=p_organization_id AND m.user_id=auth.uid()
  )
$function$;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
