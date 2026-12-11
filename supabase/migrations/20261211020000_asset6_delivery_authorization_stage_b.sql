-- Asset 6 Stage B: database authorization for the isolated delivery tables.
-- Legacy shared-table policies/functions are not changed.
-- Client scope is the exact projects.client_id relationship, never org-only.
-- All helper functions derive the actor from auth.uid(); no caller-supplied actor ID.

BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('public.project_delivery_state') IS NULL
     OR to_regclass('public.project_milestones') IS NULL
     OR to_regclass('public.project_tasks') IS NULL
     OR to_regclass('public.project_input_requests') IS NULL
     OR to_regclass('public.project_files') IS NULL
     OR to_regclass('public.project_file_versions') IS NULL
     OR to_regclass('public.project_review_requests') IS NULL
     OR to_regclass('public.project_approval_decisions') IS NULL
     OR to_regclass('public.project_billing_links') IS NULL
     OR to_regclass('public.project_internal_notes') IS NULL
     OR to_regclass('public.delivery_audit_events') IS NULL THEN
    RAISE EXCEPTION 'Asset 6 Stage B requires all Stage A delivery tables';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_enum e
    JOIN pg_type t ON t.oid=e.enumtypid
    JOIN pg_namespace n ON n.oid=t.typnamespace
    WHERE n.nspname='public' AND t.typname='org_role'
      AND e.enumlabel='client_billing'
  ) THEN
    RAISE EXCEPTION 'Asset 6 Stage B requires public.org_role.client_billing';
  END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION public.delivery_is_ch_staff()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT auth.uid() IS NOT NULL
     AND public.is_ch_internal_staff(auth.uid());
$$;

CREATE OR REPLACE FUNCTION public.delivery_is_client_member(p_project_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.projects p
    JOIN public.clients cl ON cl.id = p.client_id
    JOIN public.client_memberships cm ON cm.client_id = p.client_id
    JOIN public.organization_memberships om
      ON om.organization_id = coalesce(p.organization_id, cl.organization_id)
     AND om.user_id = cm.user_id
     AND om.role IN ('owner'::public.org_role,'client_admin'::public.org_role)
    WHERE p.id = p_project_id
      AND cm.user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION public.delivery_has_project_assignment(p_project_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.project_assignments pa
    JOIN public.profiles pr ON pr.id = pa.user_id
    WHERE pa.project_id = p_project_id
      AND pr.id = auth.uid()
      AND pa.can_view
      AND pa.role IN (
        'contractor'::public.org_role,
        'client_contributor'::public.org_role,
        'team_member'::public.org_role
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.delivery_is_client_actor(p_project_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT public.delivery_is_client_member(p_project_id)
      OR EXISTS (
        SELECT 1
        FROM public.project_assignments pa
        JOIN public.profiles pr ON pr.id = pa.user_id
        WHERE pa.project_id = p_project_id
          AND pr.id = auth.uid()
          AND pa.can_view
          AND pa.role = 'client_contributor'::public.org_role
      );
$$;

CREATE OR REPLACE FUNCTION public.delivery_can_read_project(p_project_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT public.delivery_is_ch_staff()
      OR public.delivery_is_client_member(p_project_id)
      OR public.delivery_has_project_assignment(p_project_id);
$$;

CREATE OR REPLACE FUNCTION public.delivery_can_read_billing(p_project_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT public.delivery_is_ch_staff()
    OR EXISTS (
      SELECT 1
      FROM public.projects p
      JOIN public.clients cl ON cl.id = p.client_id
      JOIN public.organization_memberships om
        ON om.organization_id = coalesce(p.organization_id, cl.organization_id)
       AND om.user_id = auth.uid()
      WHERE p.id = p_project_id
        AND om.role IN (
          'owner'::public.org_role,
          'client_admin'::public.org_role,
          'client_billing'::public.org_role
        )
    );
$$;

CREATE OR REPLACE FUNCTION public.delivery_can_read_file(p_file_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.project_files f
    WHERE f.id = p_file_id
      AND public.delivery_can_read_project(f.project_id)
      AND (
        f.visibility = 'client_review'::public.delivery_visibility
        OR public.delivery_is_ch_staff()
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.delivery_can_read_file_version(p_version_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.project_file_versions v
    JOIN public.project_files f ON f.id = v.project_file_id
    WHERE v.id = p_version_id
      AND public.delivery_can_read_file(f.id)
  );
$$;

ALTER FUNCTION public.delivery_is_ch_staff() OWNER TO postgres;
ALTER FUNCTION public.delivery_is_client_member(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_has_project_assignment(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_is_client_actor(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_can_read_project(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_can_read_billing(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_can_read_file(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_can_read_file_version(uuid) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.delivery_is_ch_staff() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_is_client_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_has_project_assignment(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_is_client_actor(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_can_read_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_can_read_billing(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_can_read_file(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_can_read_file_version(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.delivery_is_ch_staff() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_is_client_member(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_has_project_assignment(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_is_client_actor(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_can_read_project(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_can_read_billing(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_can_read_file(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_can_read_file_version(uuid) TO authenticated, service_role;

-- Read-only grants for browser clients. Staff mutations are exposed through
-- policies only after the actor passes the CH staff predicate.
GRANT SELECT, INSERT, UPDATE, DELETE ON
  public.project_delivery_state,
  public.project_milestones,
  public.project_tasks,
  public.project_input_requests,
  public.project_files,
  public.project_file_versions,
  public.project_review_requests,
  public.project_approval_decisions,
  public.project_billing_links,
  public.project_internal_notes,
  public.delivery_audit_events
TO authenticated;

DO $policies$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'project_delivery_state','project_milestones','project_tasks',
    'project_input_requests','project_files','project_file_versions',
    'project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO authenticated USING (public.delivery_is_ch_staff()) WITH CHECK (public.delivery_is_ch_staff())', t || '_ch_staff_all', t);
  END LOOP;
END
$policies$;

CREATE POLICY project_delivery_state_scoped_read
ON public.project_delivery_state FOR SELECT TO authenticated
USING (public.delivery_can_read_project(project_id));

CREATE POLICY project_milestones_scoped_read
ON public.project_milestones FOR SELECT TO authenticated
USING (
  public.delivery_can_read_project(project_id)
  AND (visibility = 'client_review'::public.delivery_visibility OR public.delivery_is_ch_staff())
);

CREATE POLICY project_tasks_scoped_read
ON public.project_tasks FOR SELECT TO authenticated
USING (
  public.delivery_can_read_project(project_id)
  AND (visibility = 'client_review'::public.delivery_visibility OR public.delivery_is_ch_staff())
);

CREATE POLICY project_input_requests_scoped_read
ON public.project_input_requests FOR SELECT TO authenticated
USING (public.delivery_can_read_project(project_id));

CREATE POLICY project_files_scoped_read
ON public.project_files FOR SELECT TO authenticated
USING (
  public.delivery_can_read_project(project_id)
  AND (visibility = 'client_review'::public.delivery_visibility OR public.delivery_is_ch_staff())
);

CREATE POLICY project_file_versions_scoped_read
ON public.project_file_versions FOR SELECT TO authenticated
USING (public.delivery_can_read_file(project_file_id));

CREATE POLICY project_review_requests_scoped_read
ON public.project_review_requests FOR SELECT TO authenticated
USING (
  public.delivery_can_read_project(project_id)
  AND public.delivery_can_read_file_version(file_version_id)
);

CREATE POLICY project_approval_decisions_scoped_read
ON public.project_approval_decisions FOR SELECT TO authenticated
USING (
  public.delivery_can_read_file_version(file_version_id)
  AND EXISTS (
    SELECT 1 FROM public.project_review_requests rr
    WHERE rr.id = review_request_id
      AND rr.file_version_id = project_approval_decisions.file_version_id
  )
);

CREATE POLICY project_billing_links_scoped_read
ON public.project_billing_links FOR SELECT TO authenticated
USING (public.delivery_can_read_billing(project_id));

CREATE POLICY project_internal_notes_staff_read
ON public.project_internal_notes FOR SELECT TO authenticated
USING (public.delivery_is_ch_staff());

CREATE POLICY delivery_audit_events_staff_read
ON public.delivery_audit_events FOR SELECT TO authenticated
USING (public.delivery_is_ch_staff());

-- Client response is a narrow operation: callers cannot change request status,
-- requester, project, or timestamps arbitrarily.
CREATE OR REPLACE FUNCTION public.delivery_submit_input_response(
  p_request_id uuid,
  p_response_text text
)
RETURNS public.project_input_requests
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_request public.project_input_requests;
BEGIN
  IF auth.uid() IS NULL OR length(trim(coalesce(p_response_text,''))) = 0
     OR length(p_response_text) > 10000 THEN
    RAISE EXCEPTION 'A signed-in user and a response between 1 and 10000 characters are required';
  END IF;

  SELECT * INTO v_request
  FROM public.project_input_requests
  WHERE id = p_request_id
  FOR UPDATE;

  IF NOT FOUND OR NOT public.delivery_is_client_actor(v_request.project_id) THEN
    RAISE EXCEPTION 'Input request not found or access denied';
  END IF;

  IF v_request.status NOT IN ('requested','changes_requested') THEN
    RAISE EXCEPTION 'This input request is not accepting a response';
  END IF;

  UPDATE public.project_input_requests
  SET response_text = p_response_text,
      status = 'submitted',
      submitted_by = auth.uid(),
      submitted_at = now(),
      updated_at = now()
  WHERE id = p_request_id
  RETURNING * INTO v_request;

  RETURN v_request;
END;
$$;

-- A decision is bound to the exact reviewed file version. This is a review
-- record, not an electronic signature, contract acceptance, or e-signature.
CREATE OR REPLACE FUNCTION public.delivery_record_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS public.project_approval_decisions
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_review public.project_review_requests;
  v_decision public.project_approval_decisions;
BEGIN
  IF auth.uid() IS NULL
     OR p_decision NOT IN ('approved'::public.delivery_approval_status,'changes_requested'::public.delivery_approval_status)
     OR p_disclaimer_acknowledged IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'A signed-in client, valid decision, and review-record acknowledgement are required';
  END IF;

  SELECT * INTO v_review
  FROM public.project_review_requests
  WHERE id = p_review_request_id
  FOR UPDATE;

  IF NOT FOUND
     OR NOT public.delivery_is_client_actor(v_review.project_id)
     OR NOT public.delivery_can_read_file_version(v_review.file_version_id) THEN
    RAISE EXCEPTION 'Review request not found or access denied';
  END IF;

  IF v_review.status <> 'pending' THEN
    RAISE EXCEPTION 'This review request is no longer pending';
  END IF;

  INSERT INTO public.project_approval_decisions (
    review_request_id, file_version_id, decided_by, decision,
    comments, disclaimer_acknowledged
  ) VALUES (
    v_review.id, v_review.file_version_id, auth.uid(), p_decision,
    p_comments, true
  )
  RETURNING * INTO v_decision;

  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = v_review.id;

  RETURN v_decision;
END;
$$;

ALTER FUNCTION public.delivery_submit_input_response(uuid,text) OWNER TO postgres;
ALTER FUNCTION public.delivery_record_approval(uuid,public.delivery_approval_status,text,boolean) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.delivery_submit_input_response(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_record_approval(uuid,public.delivery_approval_status,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_submit_input_response(uuid,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_record_approval(uuid,public.delivery_approval_status,text,boolean) TO authenticated, service_role;

-- The legacy projects_scoped_read policy is intentionally left untouched.
-- The application uses this SECURITY DEFINER listing RPC instead of selecting
-- public.projects directly, so the legacy organization-wide OR policy cannot
-- broaden Asset 6's project list.
CREATE OR REPLACE FUNCTION public.delivery_list_accessible_projects(
  p_organization_ids uuid[] DEFAULT NULL
)
RETURNS TABLE(
  id uuid,
  client_id uuid,
  organization_id uuid,
  name text,
  objective text,
  scope_summary text,
  exclusions text,
  status public.project_status,
  delivery_status public.delivery_project_status,
  start_date date,
  target_completion_date date,
  handoff_notes text
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT
    p.id,
    p.client_id,
    coalesce(p.organization_id, cl.organization_id) AS organization_id,
    coalesce(p.name, p.title) AS name,
    p.objective,
    p.scope_summary,
    p.exclusions,
    p.status,
    coalesce(ds.status, 'onboarding'::public.delivery_project_status) AS delivery_status,
    p.start_date,
    p.target_completion_date,
    p.handoff_notes
  FROM public.projects p
  LEFT JOIN public.clients cl ON cl.id = p.client_id
  LEFT JOIN public.project_delivery_state ds ON ds.project_id = p.id
  WHERE (p_organization_ids IS NULL OR coalesce(p.organization_id, cl.organization_id) = ANY(p_organization_ids))
    AND (
      public.delivery_is_ch_staff()
      OR EXISTS (
        SELECT 1
        FROM public.client_memberships cm
        JOIN public.organization_memberships om
          ON om.organization_id = coalesce(p.organization_id, cl.organization_id)
         AND om.user_id = cm.user_id
         AND om.role IN ('owner'::public.org_role,'client_admin'::public.org_role)
        WHERE cm.client_id = p.client_id
          AND cm.user_id = auth.uid()
      )
      OR EXISTS (
        SELECT 1
        FROM public.project_assignments pa
        JOIN public.profiles pr ON pr.id = pa.user_id
        WHERE pa.project_id = p.id
          AND pr.id = auth.uid()
          AND pa.can_view
          AND pa.role IN (
            'contractor'::public.org_role,
            'client_contributor'::public.org_role,
            'team_member'::public.org_role
          )
      )
    )
  ORDER BY p.updated_at DESC;
$$;

ALTER FUNCTION public.delivery_list_accessible_projects(uuid[]) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_list_accessible_projects(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_accessible_projects(uuid[]) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.delivery_list_client_records(p_organization_id uuid)
RETURNS TABLE(id uuid, name text, company text, organization_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT c.id, c.name, c.company, c.organization_id
  FROM public.clients c
  WHERE c.organization_id = p_organization_id
    AND public.delivery_is_ch_staff()
  ORDER BY c.name;
$$;

CREATE OR REPLACE FUNCTION public.delivery_add_client_record(
  p_organization_id uuid,
  p_name text,
  p_company text,
  p_email text,
  p_phone text
)
RETURNS public.clients
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_client public.clients;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may create client records';
  END IF;
  IF length(trim(coalesce(p_name,''))) NOT BETWEEN 2 AND 180
     OR lower(trim(coalesce(p_email,''))) !~* '^[^@\s]+@[^@\s]+\.[^@\s]+
RETURNS public.project_tasks
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_task public.project_tasks;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;

  SELECT * INTO v_task
  FROM public.project_tasks
  WHERE id=p_task_id
  FOR UPDATE;

  IF NOT FOUND
     OR NOT v_task.is_client_action
     OR v_task.visibility <> 'client_review'::public.delivery_visibility
     OR NOT public.delivery_is_client_actor(v_task.project_id) THEN
    RAISE EXCEPTION 'Client action not found or access denied';
  END IF;

  IF v_task.status = 'done' THEN RETURN v_task; END IF;

  UPDATE public.project_tasks
  SET status='done', completed_at=now(), completed_by=auth.uid()
  WHERE id=p_task_id
  RETURNING * INTO v_task;

  RETURN v_task;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_ensure_project_state(p_project_id uuid)
RETURNS public.project_delivery_state
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_state public.project_delivery_state;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may initialize delivery state';
  END IF;

  INSERT INTO public.project_delivery_state(project_id,created_by)
  VALUES (p_project_id,auth.uid())
  ON CONFLICT (project_id) DO NOTHING;

  SELECT * INTO v_state
  FROM public.project_delivery_state
  WHERE project_id=p_project_id;

  RETURN v_state;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_log_audit_event()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_row jsonb;
  v_project_id uuid;
  v_target_id uuid;
  v_organization_id uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_row := to_jsonb(OLD);
  ELSE
    v_row := to_jsonb(NEW);
  END IF;

  v_target_id := nullif(v_row->>'id','')::uuid;
  v_project_id := nullif(v_row->>'project_id','')::uuid;

  IF v_project_id IS NULL AND TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id
    FROM public.project_file_versions
    WHERE id = nullif(v_row->>'file_version_id','')::uuid;
  END IF;

  IF v_project_id IS NOT NULL THEN
    SELECT coalesce(p.organization_id,cl.organization_id)
    INTO v_organization_id
    FROM public.projects p
    JOIN public.clients cl ON cl.id=p.client_id
    WHERE p.id=v_project_id;
  END IF;

  INSERT INTO public.delivery_audit_events (
    actor_id, organization_id, project_id, action, target_table, target_id, metadata
  ) VALUES (
    auth.uid(), v_organization_id, v_project_id, lower(TG_OP), TG_TABLE_NAME, v_target_id,
    jsonb_strip_nulls(jsonb_build_object(
      'status',v_row->>'status',
      'visibility',v_row->>'visibility',
      'version_number',v_row->>'version_number',
      'decision',v_row->>'decision',
      'label',v_row->>'label'
    ))
  );

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

ALTER FUNCTION public.delivery_log_audit_event() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_log_audit_event() FROM PUBLIC, anon, authenticated;

DO $audit_triggers$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'project_delivery_state','project_milestones','project_tasks',
    'project_input_requests','project_files','project_file_versions',
    'project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes'
  ] LOOP
    EXECUTE format(
      'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.delivery_log_audit_event()',
      t || '_audit_event', t
    );
  END LOOP;
END
$audit_triggers$;

CREATE OR REPLACE FUNCTION public.delivery_list_billing_links()
RETURNS SETOF public.project_billing_links
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT b.*
  FROM public.project_billing_links b
  WHERE public.delivery_can_read_billing(b.project_id)
    AND b.status IN ('active','paid')
    AND b.url IS NOT NULL
  ORDER BY b.created_at DESC;
$$;

ALTER FUNCTION public.delivery_list_client_records(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_add_client_record(uuid,text,text,text,text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_list_client_records(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_add_client_record(uuid,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_client_records(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_add_client_record(uuid,text,text,text,text) TO authenticated, service_role;

ALTER FUNCTION public.delivery_complete_client_task(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_ensure_project_state(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_ensure_project_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_complete_client_task(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_ensure_project_state(uuid) TO authenticated, service_role;

ALTER FUNCTION public.delivery_list_billing_links() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_list_billing_links() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_billing_links() TO authenticated, service_role;

COMMIT;
 THEN
    RAISE EXCEPTION 'A client name and valid email address are required';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.organizations WHERE id=p_organization_id) THEN
    RAISE EXCEPTION 'Organization not found';
  END IF;

  INSERT INTO public.clients(name,company,email,phone,organization_id)
  VALUES (
    trim(p_name),
    nullif(trim(coalesce(p_company,'')),''),
    lower(trim(p_email)),
    nullif(trim(coalesce(p_phone,'')),''),
    p_organization_id
  )
  RETURNING * INTO v_client;

  INSERT INTO public.delivery_audit_events(
    actor_id,organization_id,action,target_table,target_id,metadata
  ) VALUES (
    auth.uid(),p_organization_id,'insert','clients',v_client.id,
    jsonb_build_object('name',v_client.name,'company',v_client.company)
  );

  RETURN v_client;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_complete_client_task(p_task_id uuid)
RETURNS public.project_tasks
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_task public.project_tasks;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;

  SELECT * INTO v_task
  FROM public.project_tasks
  WHERE id=p_task_id
  FOR UPDATE;

  IF NOT FOUND
     OR NOT v_task.is_client_action
     OR v_task.visibility <> 'client_review'::public.delivery_visibility
     OR NOT public.delivery_is_client_actor(v_task.project_id) THEN
    RAISE EXCEPTION 'Client action not found or access denied';
  END IF;

  IF v_task.status = 'done' THEN RETURN v_task; END IF;

  UPDATE public.project_tasks
  SET status='done', completed_at=now(), completed_by=auth.uid()
  WHERE id=p_task_id
  RETURNING * INTO v_task;

  RETURN v_task;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_ensure_project_state(p_project_id uuid)
RETURNS public.project_delivery_state
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_state public.project_delivery_state;
BEGIN
  IF auth.uid() IS NULL OR NOT public.delivery_is_ch_staff() THEN
    RAISE EXCEPTION 'Only CH staff may initialize delivery state';
  END IF;

  INSERT INTO public.project_delivery_state(project_id,created_by)
  VALUES (p_project_id,auth.uid())
  ON CONFLICT (project_id) DO NOTHING;

  SELECT * INTO v_state
  FROM public.project_delivery_state
  WHERE project_id=p_project_id;

  RETURN v_state;
END;
$$;

CREATE OR REPLACE FUNCTION public.delivery_log_audit_event()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_row jsonb;
  v_project_id uuid;
  v_target_id uuid;
  v_organization_id uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_row := to_jsonb(OLD);
  ELSE
    v_row := to_jsonb(NEW);
  END IF;

  v_target_id := nullif(v_row->>'id','')::uuid;
  v_project_id := nullif(v_row->>'project_id','')::uuid;

  IF v_project_id IS NULL AND TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id
    FROM public.project_file_versions
    WHERE id = nullif(v_row->>'file_version_id','')::uuid;
  END IF;

  IF v_project_id IS NOT NULL THEN
    SELECT coalesce(p.organization_id,cl.organization_id)
    INTO v_organization_id
    FROM public.projects p
    JOIN public.clients cl ON cl.id=p.client_id
    WHERE p.id=v_project_id;
  END IF;

  INSERT INTO public.delivery_audit_events (
    actor_id, organization_id, project_id, action, target_table, target_id, metadata
  ) VALUES (
    auth.uid(), v_organization_id, v_project_id, lower(TG_OP), TG_TABLE_NAME, v_target_id,
    jsonb_strip_nulls(jsonb_build_object(
      'status',v_row->>'status',
      'visibility',v_row->>'visibility',
      'version_number',v_row->>'version_number',
      'decision',v_row->>'decision',
      'label',v_row->>'label'
    ))
  );

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;

ALTER FUNCTION public.delivery_log_audit_event() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_log_audit_event() FROM PUBLIC, anon, authenticated;

DO $audit_triggers$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'project_delivery_state','project_milestones','project_tasks',
    'project_input_requests','project_files','project_file_versions',
    'project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes'
  ] LOOP
    EXECUTE format(
      'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.delivery_log_audit_event()',
      t || '_audit_event', t
    );
  END LOOP;
END
$audit_triggers$;

CREATE OR REPLACE FUNCTION public.delivery_list_billing_links()
RETURNS SETOF public.project_billing_links
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT b.*
  FROM public.project_billing_links b
  WHERE public.delivery_can_read_billing(b.project_id)
    AND b.status IN ('active','paid')
    AND b.url IS NOT NULL
  ORDER BY b.created_at DESC;
$$;

ALTER FUNCTION public.delivery_complete_client_task(uuid) OWNER TO postgres;
ALTER FUNCTION public.delivery_ensure_project_state(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_ensure_project_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_complete_client_task(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.delivery_ensure_project_state(uuid) TO authenticated, service_role;

ALTER FUNCTION public.delivery_list_billing_links() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.delivery_list_billing_links() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_list_billing_links() TO authenticated, service_role;

COMMIT;
