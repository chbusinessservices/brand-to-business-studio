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
        'new_is_ch_internal', NEW.is_ch_internal,
        'reason', nullif(current_setting('app.organization_internal_status_reason', true), '')
      )
    );
  END IF;
  RETURN NEW;
END;
$$;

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

REVOKE ALL ON FUNCTION public.guard_organization_internal_flag() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.set_organization_internal_status(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_organization_internal_status(uuid, boolean, text) TO authenticated;
