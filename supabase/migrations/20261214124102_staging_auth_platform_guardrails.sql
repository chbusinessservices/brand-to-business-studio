BEGIN;

REVOKE UPDATE ON TABLE public.organizations FROM authenticated;
GRANT UPDATE (name, slug) ON TABLE public.organizations TO authenticated;

CREATE OR REPLACE FUNCTION public.guard_organization_internal_flag()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
BEGIN
  IF NEW.is_ch_internal IS DISTINCT FROM OLD.is_ch_internal THEN
    IF v_actor IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = v_actor AND ur.role = 'admin'::public.app_role
    ) THEN
      RAISE EXCEPTION 'Only a platform administrator may change internal organization status'
        USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.delivery_audit_events (
      actor_id, organization_id, action, target_table, target_id, metadata
    ) VALUES (
      v_actor, NEW.id, 'organization_internal_status_changed',
      'organizations', NEW.id,
      jsonb_build_object(
        'previous_is_ch_internal', OLD.is_ch_internal,
        'new_is_ch_internal', NEW.is_ch_internal
      )
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_organization_internal_flag ON public.organizations;
CREATE TRIGGER guard_organization_internal_flag
BEFORE UPDATE OF is_ch_internal ON public.organizations
FOR EACH ROW EXECUTE FUNCTION public.guard_organization_internal_flag();

REVOKE ALL ON FUNCTION public.guard_organization_internal_flag() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.set_organization_internal_status(
  p_organization_id uuid,
  p_is_ch_internal boolean,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.user_roles ur
    WHERE ur.user_id = v_actor AND ur.role = 'admin'::public.app_role
  ) THEN
    RAISE EXCEPTION 'Platform administrator access required' USING ERRCODE = '42501';
  END IF;

  IF p_reason IS NULL OR length(btrim(p_reason)) < 10 OR length(p_reason) > 1000 THEN
    RAISE EXCEPTION 'A reason between 10 and 1000 characters is required'
      USING ERRCODE = '22023';
  END IF;

  PERFORM set_config('app.organization_internal_status_reason', btrim(p_reason), true);
  UPDATE public.organizations
  SET is_ch_internal = p_is_ch_internal
  WHERE id = p_organization_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organization not found' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.set_organization_internal_status(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_organization_internal_status(uuid, boolean, text) TO authenticated;

DROP TRIGGER IF EXISTS on_auth_user_owner_role ON auth.users;
DROP FUNCTION IF EXISTS public.grant_owner_role_on_confirm();

INSERT INTO public.user_roles (user_id, role)
SELECT id, 'admin'::public.app_role
FROM auth.users
WHERE lower(email) = 'asset6-owner@example.test'
  AND email_confirmed_at IS NOT NULL
ON CONFLICT DO NOTHING;

INSERT INTO public.delivery_audit_events (
  actor_id, action, target_table, target_id, metadata
)
SELECT id, 'staging_platform_admin_bootstrapped', 'user_roles', id,
       jsonb_build_object('reason', 'Initial synthetic staging CH owner bootstrap')
FROM auth.users
WHERE lower(email) = 'asset6-owner@example.test'
  AND email_confirmed_at IS NOT NULL;

COMMIT;
