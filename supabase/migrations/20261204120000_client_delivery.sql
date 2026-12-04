-- Asset 6: Client delivery foundation
-- Multi-tenant organizations, project delivery, private files, versioned approvals.
-- All access defaults to deny. Client approvals are records of review, not e-signatures.

CREATE TYPE public.org_member_role AS ENUM (
  'owner',
  'team_member',
  'contractor',
  'client_admin',
  'client_contributor',
  'client_billing'
);
CREATE TYPE public.delivery_project_status AS ENUM (
  'onboarding', 'in_progress', 'awaiting_client', 'in_review', 'completed', 'on_hold', 'archived'
);
CREATE TYPE public.delivery_visibility AS ENUM ('client_review', 'owner_prep');
CREATE TYPE public.delivery_task_status AS ENUM ('todo', 'in_progress', 'blocked', 'done');
CREATE TYPE public.delivery_input_status AS ENUM ('requested', 'submitted', 'accepted', 'changes_requested', 'closed');
CREATE TYPE public.delivery_approval_status AS ENUM ('pending', 'approved', 'changes_requested', 'superseded');

CREATE TABLE public.organizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 160),
  slug text UNIQUE,
  is_ch_internal boolean NOT NULL DEFAULT false,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.organization_memberships (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role public.org_member_role NOT NULL,
  invited_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, user_id)
);
CREATE INDEX organization_memberships_user_idx ON public.organization_memberships(user_id, organization_id);

CREATE TABLE public.projects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.organizations(id) ON DELETE RESTRICT,
  name text NOT NULL CHECK (length(trim(name)) BETWEEN 2 AND 180),
  objective text,
  scope_summary text,
  exclusions text,
  status public.delivery_project_status NOT NULL DEFAULT 'onboarding',
  primary_contact_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  start_date date,
  target_date date,
  handoff_summary text,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX projects_org_status_idx ON public.projects(organization_id, status, created_at DESC);

CREATE TABLE public.project_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  assigned_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (project_id, user_id)
);
CREATE INDEX project_assignments_user_idx ON public.project_assignments(user_id, project_id);

CREATE TABLE public.project_milestones (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 180),
  description text,
  position integer NOT NULL DEFAULT 0,
  visibility public.delivery_visibility NOT NULL DEFAULT 'client_review',
  status public.delivery_task_status NOT NULL DEFAULT 'todo',
  due_at timestamptz,
  completed_at timestamptz,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_milestones_project_idx ON public.project_milestones(project_id, position);

CREATE TABLE public.project_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  milestone_id uuid REFERENCES public.project_milestones(id) ON DELETE SET NULL,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 180),
  description text,
  status public.delivery_task_status NOT NULL DEFAULT 'todo',
  visibility public.delivery_visibility NOT NULL DEFAULT 'owner_prep',
  is_client_action boolean NOT NULL DEFAULT false,
  assigned_to uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  due_at timestamptz,
  completed_at timestamptz,
  completed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT is_client_action OR visibility = 'client_review')
);
CREATE INDEX project_tasks_project_idx ON public.project_tasks(project_id, status);
CREATE INDEX project_tasks_assignee_idx ON public.project_tasks(assigned_to, status);

CREATE TABLE public.project_input_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 2 AND 180),
  instructions text,
  required boolean NOT NULL DEFAULT false,
  due_at timestamptz,
  status public.delivery_input_status NOT NULL DEFAULT 'requested',
  response_text text,
  requested_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  submitted_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  submitted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_input_requests_project_idx ON public.project_input_requests(project_id, status);

CREATE TABLE public.project_files (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 180),
  description text,
  visibility public.delivery_visibility NOT NULL DEFAULT 'owner_prep',
  current_version_number integer NOT NULL DEFAULT 0 CHECK (current_version_number >= 0),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_files_project_idx ON public.project_files(project_id, visibility);

CREATE TABLE public.project_file_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_file_id uuid NOT NULL REFERENCES public.project_files(id) ON DELETE CASCADE,
  version_number integer NOT NULL CHECK (version_number > 0),
  storage_path text NOT NULL UNIQUE,
  original_filename text NOT NULL CHECK (length(original_filename) BETWEEN 1 AND 255),
  mime_type text NOT NULL CHECK (mime_type IN (
    'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  )),
  size_bytes bigint NOT NULL CHECK (size_bytes > 0 AND size_bytes <= 26214400),
  checksum_sha256 text,
  uploaded_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (project_file_id, version_number)
);
CREATE INDEX project_file_versions_file_idx ON public.project_file_versions(project_file_id, version_number DESC);

CREATE TABLE public.project_review_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  file_version_id uuid NOT NULL UNIQUE REFERENCES public.project_file_versions(id) ON DELETE CASCADE,
  status public.delivery_approval_status NOT NULL DEFAULT 'pending',
  request_message text,
  requested_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  due_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_review_requests_project_idx ON public.project_review_requests(project_id, status);

CREATE TABLE public.project_approval_decisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  review_request_id uuid NOT NULL UNIQUE REFERENCES public.project_review_requests(id) ON DELETE RESTRICT,
  file_version_id uuid NOT NULL REFERENCES public.project_file_versions(id) ON DELETE RESTRICT,
  decided_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  decision public.delivery_approval_status NOT NULL CHECK (decision IN ('approved', 'changes_requested')),
  comments text,
  disclaimer_acknowledged boolean NOT NULL CHECK (disclaimer_acknowledged = true),
  decided_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_approval_decisions_version_idx ON public.project_approval_decisions(file_version_id);

CREATE TABLE public.project_billing_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  label text NOT NULL CHECK (length(trim(label)) BETWEEN 1 AND 120),
  url text NOT NULL CHECK (url ~ '^https://'),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paid', 'void', 'expired')),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_billing_links_project_idx ON public.project_billing_links(project_id, status);

CREATE TABLE public.project_internal_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 10000),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX project_internal_notes_project_idx ON public.project_internal_notes(project_id, created_at DESC);

CREATE TABLE public.delivery_audit_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  organization_id uuid REFERENCES public.organizations(id) ON DELETE SET NULL,
  project_id uuid REFERENCES public.projects(id) ON DELETE SET NULL,
  action text NOT NULL,
  target_table text NOT NULL,
  target_id uuid,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX delivery_audit_events_project_idx ON public.delivery_audit_events(project_id, created_at DESC);

-- Security-definer helpers avoid recursive membership-policy evaluation.
CREATE OR REPLACE FUNCTION public.current_org_role(p_organization_id uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT m.role::text
  FROM public.organization_memberships m
  WHERE m.organization_id = p_organization_id AND m.user_id = auth.uid()
  LIMIT 1
$$;

CREATE OR REPLACE FUNCTION public.is_org_member(p_organization_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.organization_memberships m
    WHERE m.organization_id = p_organization_id AND m.user_id = auth.uid()
  )
$$;

CREATE OR REPLACE FUNCTION public.can_manage_org(p_organization_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT public.has_role(auth.uid(), 'admin'::public.app_role)
    OR public.current_org_role(p_organization_id) = 'owner'
$$;

CREATE OR REPLACE FUNCTION public.can_access_project(p_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.projects p
    JOIN public.organization_memberships m ON m.organization_id = p.organization_id
    WHERE p.id = p_project_id
      AND m.user_id = auth.uid()
      AND (
        m.role IN ('owner'::public.org_member_role, 'team_member'::public.org_member_role, 'client_admin'::public.org_member_role)
        OR (
          m.role IN ('contractor'::public.org_member_role, 'client_contributor'::public.org_member_role)
          AND EXISTS (
            SELECT 1 FROM public.project_assignments pa
            WHERE pa.project_id = p.id AND pa.user_id = auth.uid()
          )
        )
      )
  )
$$;

CREATE OR REPLACE FUNCTION public.can_manage_project(p_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.projects p
    JOIN public.organization_memberships m ON m.organization_id = p.organization_id
    WHERE p.id = p_project_id AND m.user_id = auth.uid()
      AND m.role IN ('owner'::public.org_member_role, 'team_member'::public.org_member_role)
  )
$$;

CREATE OR REPLACE FUNCTION public.is_project_client(p_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.projects p
    JOIN public.organization_memberships m ON m.organization_id = p.organization_id
    WHERE p.id = p_project_id AND m.user_id = auth.uid()
      AND m.role IN ('client_admin'::public.org_member_role, 'client_contributor'::public.org_member_role)
  )
$$;

CREATE OR REPLACE FUNCTION public.can_read_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_version integer;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_version integer;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer; v_project_id uuid; v_expected_path text;
BEGIN
  SELECT current_version_number, project_id INTO v_current, v_project_id
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  v_expected_path := v_project_id::text || '/' || NEW.project_file_id::text || '/' || NEW.version_number::text || '/';
  IF left(NEW.storage_path, length(v_expected_path)) <> v_expected_path THEN
    RAISE EXCEPTION 'storage path must match project, file, and version';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN
    v_project_id := v_target_id;
    v_org_id := COALESCE(NULLIF(v_new->>'organization_id','')::uuid, NULLIF(v_old->>'organization_id','')::uuid);
  END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 3) !~ '^[0-9]+
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;
 THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  v_version := split_part(p_path, '/', 3)::integer;
  RETURN EXISTS (
    SELECT 1 FROM public.project_files f
    JOIN public.project_file_versions fv ON fv.project_file_id = f.id
    WHERE f.id = v_file_id AND f.project_id = v_project_id
      AND fv.version_number = v_version AND fv.storage_path = p_path
      AND public.can_access_project(f.project_id)
      AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 3) !~ '^[0-9]+
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;
 THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  v_version := split_part(p_path, '/', 3)::integer;
  RETURN EXISTS (
    SELECT 1 FROM public.project_files f
    JOIN public.project_file_versions fv ON fv.project_file_id = f.id
    WHERE f.id = v_file_id AND f.project_id = v_project_id
      AND fv.version_number = v_version AND fv.storage_path = p_path
      AND public.can_access_project(f.project_id)
      AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 3) !~ '^[0-9]+
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 3) !~ '^[0-9]+
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;
 THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  v_version := split_part(p_path, '/', 3)::integer;
  RETURN EXISTS (
    SELECT 1 FROM public.project_files f
    JOIN public.project_file_versions fv ON fv.project_file_id = f.id
    WHERE f.id = v_file_id AND f.project_id = v_project_id
      AND fv.version_number = v_version AND fv.storage_path = p_path
      AND public.can_access_project(f.project_id)
      AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;
 THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  v_version := split_part(p_path, '/', 3)::integer;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND f.current_version_number + 1 = v_version
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;

     OR split_part(p_path, '/', 3) !~ '^[0-9]+
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;
 THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  v_version := split_part(p_path, '/', 3)::integer;
  RETURN EXISTS (
    SELECT 1 FROM public.project_files f
    JOIN public.project_file_versions fv ON fv.project_file_id = f.id
    WHERE f.id = v_file_id AND f.project_id = v_project_id
      AND fv.version_number = v_version AND fv.storage_path = p_path
      AND public.can_access_project(f.project_id)
      AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.can_upload_delivery_storage_path(p_path text)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_project_id uuid;
  v_file_id uuid;
  v_role text;
BEGIN
  IF split_part(p_path, '/', 1) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     OR split_part(p_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  v_project_id := split_part(p_path, '/', 1)::uuid;
  v_file_id := split_part(p_path, '/', 2)::uuid;
  SELECT public.current_org_role(p.organization_id) INTO v_role
  FROM public.projects p WHERE p.id = v_project_id;
  RETURN v_role IN ('owner', 'team_member', 'contractor')
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = v_file_id AND f.project_id = v_project_id
        AND public.can_access_project(f.project_id)
    );
END;
$$;

-- Creating organizations and memberships is controlled by trusted owner actions.
CREATE OR REPLACE FUNCTION public.create_client_organization(p_name text, p_slug text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.has_role(auth.uid(), 'admin'::public.app_role) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organizations(name, slug, created_by)
  VALUES (trim(p_name), NULLIF(trim(p_slug), ''), auth.uid())
  RETURNING id INTO v_org_id;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (v_org_id, auth.uid(), 'owner', auth.uid());
  RETURN v_org_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.add_organization_member(
  p_organization_id uuid, p_user_id uuid, p_role public.org_member_role
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_role text; v_id uuid;
BEGIN
  v_role := public.current_org_role(p_organization_id);
  IF NOT (
    public.has_role(auth.uid(), 'admin'::public.app_role)
    OR v_role = 'owner'
    OR (v_role = 'client_admin' AND p_role IN ('client_contributor'::public.org_member_role, 'client_billing'::public.org_member_role))
  ) THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  INSERT INTO public.organization_memberships(organization_id, user_id, role, invited_by)
  VALUES (p_organization_id, p_user_id, p_role, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Assignment trigger prevents assigning people who are not members of the same organization.
CREATE OR REPLACE FUNCTION public.validate_project_assignment_member()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_org_id uuid;
BEGIN
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = NEW.project_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.organization_memberships
    WHERE organization_id = v_org_id AND user_id = NEW.user_id
  ) THEN
    RAISE EXCEPTION 'assignee must belong to the project organization';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_assignment_member_check
  BEFORE INSERT OR UPDATE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.validate_project_assignment_member();

-- A new file version supersedes any still-pending review of older versions.
CREATE OR REPLACE FUNCTION public.advance_project_file_version()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_current integer;
BEGIN
  SELECT current_version_number INTO v_current
  FROM public.project_files WHERE id = NEW.project_file_id FOR UPDATE;
  IF NOT FOUND OR NEW.version_number <> v_current + 1 THEN
    RAISE EXCEPTION 'file versions must be uploaded sequentially';
  END IF;
  UPDATE public.project_review_requests
  SET status = 'superseded', updated_at = now()
  WHERE file_version_id IN (
    SELECT id FROM public.project_file_versions
    WHERE project_file_id = NEW.project_file_id
  ) AND status = 'pending';
  UPDATE public.project_files
  SET current_version_number = NEW.version_number, updated_at = now()
  WHERE id = NEW.project_file_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER project_file_version_advance
  BEFORE INSERT ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.advance_project_file_version();

-- Client actions use narrow RPCs rather than broad table UPDATE privileges.
CREATE OR REPLACE FUNCTION public.submit_client_input(p_request_id uuid, p_response_text text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_input_requests
  WHERE id = p_request_id AND status IN ('requested', 'changes_requested');
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'input request unavailable';
  END IF;
  UPDATE public.project_input_requests
  SET response_text = trim(p_response_text), status = 'submitted',
      submitted_by = auth.uid(), submitted_at = now(), updated_at = now()
  WHERE id = p_request_id;
  RETURN p_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_client_task(p_task_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid;
BEGIN
  SELECT project_id INTO v_project_id
  FROM public.project_tasks
  WHERE id = p_task_id AND is_client_action = true AND visibility = 'client_review'
    AND status <> 'done';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id) THEN
    RAISE EXCEPTION 'task unavailable';
  END IF;
  UPDATE public.project_tasks
  SET status = 'done', completed_at = now(), completed_by = auth.uid()
  WHERE id = p_task_id;
  RETURN p_task_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_client_approval(
  p_review_request_id uuid,
  p_decision public.delivery_approval_status,
  p_comments text DEFAULT NULL,
  p_disclaimer_acknowledged boolean DEFAULT false
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_project_id uuid; v_version_id uuid; v_file_id uuid; v_current_version integer; v_requested_version integer; v_decision_id uuid;
BEGIN
  IF p_decision NOT IN ('approved', 'changes_requested') OR p_disclaimer_acknowledged IS NOT TRUE THEN
    RAISE EXCEPTION 'valid review decision and disclaimer acknowledgement required';
  END IF;
  SELECT rr.project_id, rr.file_version_id, fv.project_file_id, pf.current_version_number, fv.version_number
  INTO v_project_id, v_version_id, v_file_id, v_current_version, v_requested_version
  FROM public.project_review_requests rr
  JOIN public.project_file_versions fv ON fv.id = rr.file_version_id
  JOIN public.project_files pf ON pf.id = fv.project_file_id
  WHERE rr.id = p_review_request_id AND rr.status = 'pending'
    AND pf.visibility = 'client_review';
  IF NOT FOUND OR NOT public.is_project_client(v_project_id) OR NOT public.can_access_project(v_project_id)
     OR v_current_version <> v_requested_version THEN
    RAISE EXCEPTION 'review request unavailable or file version is no longer current';
  END IF;
  INSERT INTO public.project_approval_decisions(
    review_request_id, file_version_id, decided_by, decision, comments, disclaimer_acknowledged
  ) VALUES (
    p_review_request_id, v_version_id, auth.uid(), p_decision, NULLIF(trim(p_comments), ''), true
  ) RETURNING id INTO v_decision_id;
  UPDATE public.project_review_requests
  SET status = p_decision, updated_at = now()
  WHERE id = p_review_request_id;
  RETURN v_decision_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.get_client_billing_links()
RETURNS TABLE(project_id uuid, project_name text, label text, url text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.name, b.label, b.url, b.status
  FROM public.organization_memberships m
  JOIN public.projects p ON p.organization_id = m.organization_id
  JOIN public.project_billing_links b ON b.project_id = p.id
  WHERE m.user_id = auth.uid()
    AND m.role IN ('owner'::public.org_member_role, 'client_admin'::public.org_member_role, 'client_billing'::public.org_member_role)
    AND b.status = 'active'
$$;

-- Updated-at maintenance.
CREATE OR REPLACE FUNCTION public.set_delivery_updated_at()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;
CREATE TRIGGER projects_updated_at BEFORE UPDATE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER input_requests_updated_at BEFORE UPDATE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER project_files_updated_at BEFORE UPDATE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER review_requests_updated_at BEFORE UPDATE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();
CREATE TRIGGER internal_notes_updated_at BEFORE UPDATE ON public.project_internal_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_delivery_updated_at();

-- Append-only audit trail for material delivery changes.
CREATE OR REPLACE FUNCTION public.audit_delivery_change()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_new jsonb; v_old jsonb; v_project_id uuid; v_org_id uuid; v_target_id uuid; v_action text;
BEGIN
  v_new := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ELSE '{}'::jsonb END;
  v_old := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
  v_target_id := COALESCE(NULLIF(v_new->>'id','')::uuid, NULLIF(v_old->>'id','')::uuid);
  v_project_id := COALESCE(NULLIF(v_new->>'project_id','')::uuid, NULLIF(v_old->>'project_id','')::uuid);
  IF TG_TABLE_NAME = 'projects' THEN v_project_id := v_target_id; END IF;
  IF TG_TABLE_NAME = 'project_file_versions' THEN
    SELECT project_id INTO v_project_id FROM public.project_files
    WHERE id = COALESCE(NULLIF(v_new->>'project_file_id','')::uuid, NULLIF(v_old->>'project_file_id','')::uuid);
  ELSIF TG_TABLE_NAME = 'project_approval_decisions' THEN
    SELECT project_id INTO v_project_id FROM public.project_review_requests
    WHERE id = COALESCE(NULLIF(v_new->>'review_request_id','')::uuid, NULLIF(v_old->>'review_request_id','')::uuid);
  END IF;
  SELECT organization_id INTO v_org_id FROM public.projects WHERE id = v_project_id;
  IF TG_TABLE_NAME = 'organizations' THEN v_org_id := v_target_id; END IF;
  v_action := lower(TG_TABLE_NAME) || '.' || lower(TG_OP);
  INSERT INTO public.delivery_audit_events(actor_id, organization_id, project_id, action, target_table, target_id)
  VALUES (auth.uid(), v_org_id, v_project_id, v_action, TG_TABLE_NAME, v_target_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE TRIGGER audit_projects AFTER INSERT OR UPDATE OR DELETE ON public.projects
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_assignments AFTER INSERT OR UPDATE OR DELETE ON public.project_assignments
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_milestones AFTER INSERT OR UPDATE OR DELETE ON public.project_milestones
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_tasks AFTER INSERT OR UPDATE OR DELETE ON public.project_tasks
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_inputs AFTER INSERT OR UPDATE OR DELETE ON public.project_input_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_files AFTER INSERT OR UPDATE OR DELETE ON public.project_files
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_file_versions AFTER INSERT OR UPDATE OR DELETE ON public.project_file_versions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_reviews AFTER INSERT OR UPDATE OR DELETE ON public.project_review_requests
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();
CREATE TRIGGER audit_approvals AFTER INSERT OR UPDATE OR DELETE ON public.project_approval_decisions
  FOR EACH ROW EXECUTE FUNCTION public.audit_delivery_change();

-- Enable RLS and grant only the minimum table operations needed by the client app.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'organizations','organization_memberships','projects','project_assignments',
    'project_milestones','project_tasks','project_input_requests','project_files',
    'project_file_versions','project_review_requests','project_approval_decisions',
    'project_billing_links','project_internal_notes','delivery_audit_events'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

GRANT SELECT ON public.organizations, public.organization_memberships, public.projects,
  public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions,
  public.project_billing_links, public.project_internal_notes, public.delivery_audit_events
TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.projects, public.project_assignments,
  public.project_milestones, public.project_tasks, public.project_input_requests,
  public.project_files, public.project_file_versions, public.project_review_requests,
  public.project_billing_links, public.project_internal_notes
TO authenticated;
GRANT ALL ON public.organizations, public.organization_memberships,
  public.projects, public.project_assignments, public.project_milestones, public.project_tasks,
  public.project_input_requests, public.project_files, public.project_file_versions,
  public.project_review_requests, public.project_approval_decisions, public.project_billing_links,
  public.project_internal_notes, public.delivery_audit_events TO service_role;

-- Organization and membership policies.
CREATE POLICY org_member_read ON public.organizations
  FOR SELECT TO authenticated USING (public.is_org_member(id));
CREATE POLICY org_owner_update ON public.organizations
  FOR UPDATE TO authenticated USING (public.can_manage_org(id))
  WITH CHECK (public.can_manage_org(id));
CREATE POLICY membership_read_self_or_owner ON public.organization_memberships
  FOR SELECT TO authenticated USING (
    user_id = auth.uid() OR public.can_manage_org(organization_id)
    OR public.current_org_role(organization_id) = 'client_admin'
  );
-- No direct membership writes: use create_client_organization/add_organization_member.

-- Projects and project assignments.
CREATE POLICY project_member_read ON public.projects
  FOR SELECT TO authenticated USING (public.can_access_project(id));
CREATE POLICY project_manager_insert ON public.projects
  FOR INSERT TO authenticated WITH CHECK (
    public.can_manage_org(organization_id) AND created_by = auth.uid()
  );
CREATE POLICY project_manager_update ON public.projects
  FOR UPDATE TO authenticated USING (public.can_manage_project(id))
  WITH CHECK (public.can_manage_project(id));
CREATE POLICY project_owner_delete ON public.projects
  FOR DELETE TO authenticated USING (
    public.current_org_role(organization_id) = 'owner'
  );

CREATE POLICY assignment_read_project ON public.project_assignments
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY assignment_insert_project ON public.project_assignments
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND assigned_by = auth.uid());
CREATE POLICY assignment_update_project ON public.project_assignments
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY assignment_delete_project ON public.project_assignments
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Milestones and tasks: client roles only see client-review material.
CREATE POLICY milestone_read_project ON public.project_milestones
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY milestone_insert_project ON public.project_milestones
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY milestone_update_project ON public.project_milestones
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY milestone_delete_project ON public.project_milestones
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY task_read_project ON public.project_tasks
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR (visibility = 'client_review' AND is_client_action))
  );
CREATE POLICY task_insert_project ON public.project_tasks
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY task_update_project ON public.project_tasks
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY task_delete_project ON public.project_tasks
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Clients can read and respond only through the narrow submit_client_input RPC.
CREATE POLICY input_request_read ON public.project_input_requests
  FOR SELECT TO authenticated USING (public.can_access_project(project_id));
CREATE POLICY input_request_insert ON public.project_input_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY input_request_update ON public.project_input_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY input_request_delete ON public.project_input_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY project_file_read ON public.project_files
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (NOT public.is_project_client(project_id) OR visibility = 'client_review')
  );
CREATE POLICY project_file_insert ON public.project_files
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY project_file_update ON public.project_files
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY project_file_delete ON public.project_files
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY file_version_read ON public.project_file_versions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_files f
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND (NOT public.is_project_client(f.project_id) OR f.visibility = 'client_review')
    )
  );
CREATE POLICY file_version_insert ON public.project_file_versions
  FOR INSERT TO authenticated WITH CHECK (
    uploaded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.project_files f
      JOIN public.projects p ON p.id = f.project_id
      WHERE f.id = project_file_id
        AND public.can_access_project(f.project_id)
        AND public.current_org_role(p.organization_id) IN ('owner', 'team_member', 'contractor')
    )
  );

CREATE POLICY review_request_read ON public.project_review_requests
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND (
      NOT public.is_project_client(project_id)
      OR EXISTS (
        SELECT 1 FROM public.project_file_versions fv
        JOIN public.project_files f ON f.id = fv.project_file_id
        WHERE fv.id = file_version_id AND f.visibility = 'client_review'
      )
    )
  );
CREATE POLICY review_request_insert ON public.project_review_requests
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND requested_by = auth.uid());
CREATE POLICY review_request_update ON public.project_review_requests
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY review_request_delete ON public.project_review_requests
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

CREATE POLICY approval_decision_read ON public.project_approval_decisions
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.project_review_requests rr
      JOIN public.project_files f ON f.project_id = rr.project_id
      JOIN public.project_file_versions fv ON fv.id = rr.file_version_id AND fv.project_file_id = f.id
      WHERE rr.id = review_request_id
        AND public.can_access_project(rr.project_id)
        AND (NOT public.is_project_client(rr.project_id) OR f.visibility = 'client_review')
    )
  );
-- Approval inserts are exclusively through record_client_approval; no UPDATE or DELETE grants.

CREATE POLICY billing_link_read ON public.project_billing_links
  FOR SELECT TO authenticated USING (
    public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'client_admin', 'client_billing')
  );
CREATE POLICY billing_link_insert ON public.project_billing_links
  FOR INSERT TO authenticated WITH CHECK (public.can_manage_project(project_id) AND created_by = auth.uid());
CREATE POLICY billing_link_update ON public.project_billing_links
  FOR UPDATE TO authenticated USING (public.can_manage_project(project_id))
  WITH CHECK (public.can_manage_project(project_id));
CREATE POLICY billing_link_delete ON public.project_billing_links
  FOR DELETE TO authenticated USING (public.can_manage_project(project_id));

-- Internal notes are never visible to client roles.
CREATE POLICY internal_notes_read ON public.project_internal_notes
  FOR SELECT TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );
CREATE POLICY internal_notes_manage ON public.project_internal_notes
  FOR ALL TO authenticated USING (
    public.can_access_project(project_id)
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  )
  WITH CHECK (
    public.can_access_project(project_id) AND author_id = auth.uid()
    AND public.current_org_role((SELECT organization_id FROM public.projects WHERE id = project_id))
      IN ('owner', 'team_member', 'contractor')
  );

CREATE POLICY audit_read_internal ON public.delivery_audit_events
  FOR SELECT TO authenticated USING (
    organization_id IS NOT NULL
    AND public.current_org_role(organization_id) IN ('owner', 'team_member')
  );

-- Private project file storage. Bucket limits are enforced by Supabase Storage and RLS.
INSERT INTO storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'ch-client-delivery',
  'ch-client-delivery',
  false,
  26214400,
  ARRAY[
    'application/pdf',
    'image/png',
    'image/jpeg',
    'image/webp',
    'text/plain',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  ]
)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY ch_delivery_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'ch-client-delivery' AND public.can_read_delivery_storage_path(name));
CREATE POLICY ch_delivery_private_insert ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'ch-client-delivery'
    AND public.can_upload_delivery_storage_path(name)
    AND COALESCE(metadata->>'mimetype', '') IN (
      'application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/plain', 'text/csv',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    )
    AND COALESCE(metadata->>'size', '0') ~ '^[0-9]+$'
    AND (metadata->>'size')::bigint BETWEEN 1 AND 26214400
  );


REVOKE ALL ON FUNCTION public.current_org_role(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_org_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_org(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_access_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_manage_project(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_project_client(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_read_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_upload_delivery_storage_path(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_client_organization(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_client_input(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.complete_client_task(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_client_billing_links() FROM PUBLIC, anon;

-- Explicit grants for narrowly-scoped client actions.
REVOKE INSERT, UPDATE, DELETE ON public.organization_memberships, public.project_approval_decisions,
  public.delivery_audit_events FROM authenticated;
GRANT EXECUTE ON FUNCTION public.create_client_organization(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_organization_member(uuid, uuid, public.org_member_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_client_input(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.complete_client_task(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_client_approval(uuid, public.delivery_approval_status, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_client_billing_links() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_org_role(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_org(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_access_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_project(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_project_client(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_read_delivery_storage_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_upload_delivery_storage_path(text) TO authenticated;
