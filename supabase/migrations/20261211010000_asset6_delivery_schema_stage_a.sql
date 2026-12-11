-- Asset 6 Stage A: isolated delivery schema foundation.
-- This migration deliberately does NOT alter legacy shared tables, policies,
-- functions, triggers, assignments, or Storage. New tables are deny-by-default
-- until the separately reviewed Stage B authorization migration is applied.
-- Client approvals are version-specific review records, not e-signatures.

BEGIN;

DO $preflight$
DECLARE
  v_projects regclass := to_regclass('public.projects');
  v_clients regclass := to_regclass('public.clients');
  v_organizations regclass := to_regclass('public.organizations');
  v_client_memberships regclass := to_regclass('public.client_memberships');
  v_projects_client_id smallint;
  v_client_fk boolean;
  v_project_org_fk boolean;
  v_client_org_fk boolean;
  v_membership_client_fk boolean;
  v_membership_user_fk boolean;
  v_table text;
  v_type_name text;
  v_labels text[];
BEGIN
  IF v_projects IS NULL OR v_clients IS NULL OR v_organizations IS NULL
     OR v_client_memberships IS NULL OR to_regclass('public.profiles') IS NULL
     OR to_regclass('auth.users') IS NULL THEN
    RAISE EXCEPTION 'Asset 6 preflight failed: a required legacy project/client/organization/membership/profile/auth table is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_projects AND attname = 'id' AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_projects AND attname = 'client_id' AND attnotnull AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_projects AND attname = 'organization_id' AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_clients AND attname = 'id' AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_clients AND attname = 'organization_id' AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_client_memberships AND attname = 'client_id' AND attnotnull AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = v_client_memberships AND attname = 'user_id' AND attnotnull AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid = 'public.profiles'::regclass AND attname = 'id' AND NOT attisdropped
  ) THEN
    RAISE EXCEPTION 'Asset 6 preflight failed: legacy project/client/membership/profile columns do not match the reviewed contract';
  END IF;

  SELECT attnum INTO v_projects_client_id
  FROM pg_attribute
  WHERE attrelid = v_projects AND attname = 'client_id' AND NOT attisdropped;

  SELECT EXISTS (
    SELECT 1
    FROM pg_constraint c
    WHERE c.conrelid = v_projects
      AND c.contype = 'f'
      AND c.confrelid = v_clients
      AND v_projects_client_id = ANY(c.conkey)
  ) INTO v_client_fk;

  IF NOT v_client_fk THEN
    RAISE EXCEPTION 'Asset 6 preflight failed: projects.client_id must reference clients(id)';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid = v_projects AND c.contype = 'f' AND c.confrelid = v_organizations
  ) INTO v_project_org_fk;
  SELECT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid = v_clients AND c.contype = 'f' AND c.confrelid = v_organizations
  ) INTO v_client_org_fk;
  SELECT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid = v_client_memberships AND c.contype = 'f' AND c.confrelid = v_clients
  ) INTO v_membership_client_fk;
  SELECT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid = v_client_memberships AND c.contype = 'f'
      AND c.confrelid = 'auth.users'::regclass
  ) INTO v_membership_user_fk;

  IF NOT v_project_org_fk OR NOT v_client_org_fk
     OR NOT v_membership_client_fk OR NOT v_membership_user_fk THEN
    RAISE EXCEPTION 'Asset 6 preflight failed: organization/client membership foreign-key contracts do not match the reviewed schema';
  END IF;

  FOREACH v_table IN ARRAY ARRAY[
    'project_delivery_state',
    'project_milestones',
    'project_tasks',
    'project_input_requests',
    'project_files',
    'project_file_versions',
    'project_review_requests',
    'project_approval_decisions',
    'project_billing_links',
    'project_internal_notes',
    'delivery_audit_events'
  ] LOOP
    IF to_regclass('public.' || v_table) IS NOT NULL THEN
      RAISE EXCEPTION 'Asset 6 preflight failed: public.% already exists; inspect its definition before continuing', v_table;
    END IF;
  END LOOP;

  -- Existing delivery enum names are accepted only when their labels and order
  -- exactly match this migration. A conflicting type stops the transaction.
  FOREACH v_type_name IN ARRAY ARRAY[
    'delivery_project_status',
    'delivery_visibility',
    'delivery_task_status',
    'delivery_input_status',
    'delivery_approval_status'
  ] LOOP
    IF EXISTS (
      SELECT 1 FROM pg_type t
      JOIN pg_namespace n ON n.oid = t.typnamespace
      WHERE n.nspname = 'public' AND t.typname = v_type_name
    ) THEN
      SELECT array_agg(e.enumlabel ORDER BY e.enumsortorder)
      INTO v_labels
      FROM pg_type t
      JOIN pg_namespace n ON n.oid = t.typnamespace
      JOIN pg_enum e ON e.enumtypid = t.oid
      WHERE n.nspname = 'public' AND t.typname = v_type_name;

      IF (v_type_name = 'delivery_project_status'
          AND v_labels IS DISTINCT FROM ARRAY['onboarding','in_progress','awaiting_client','in_review','completed','on_hold','archived'])
        OR (v_type_name = 'delivery_visibility'
          AND v_labels IS DISTINCT FROM ARRAY['client_review','owner_prep'])
        OR (v_type_name = 'delivery_task_status'
          AND v_labels IS DISTINCT FROM ARRAY['todo','in_progress','blocked','done'])
        OR (v_type_name = 'delivery_input_status'
          AND v_labels IS DISTINCT FROM ARRAY['requested','submitted','accepted','changes_requested','closed'])
        OR (v_type_name = 'delivery_approval_status'
          AND v_labels IS DISTINCT FROM ARRAY['pending','approved','changes_requested','superseded']) THEN
        RAISE EXCEPTION 'Asset 6 preflight failed: public.% exists with unexpected enum labels', v_type_name;
      END IF;
    END IF;
  END LOOP;
END
$preflight$;

DO $types$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='delivery_project_status') THEN
    CREATE TYPE public.delivery_project_status AS ENUM ('onboarding','in_progress','awaiting_client','in_review','completed','on_hold','archived');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='delivery_visibility') THEN
    CREATE TYPE public.delivery_visibility AS ENUM ('client_review','owner_prep');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='delivery_task_status') THEN
    CREATE TYPE public.delivery_task_status AS ENUM ('todo','in_progress','blocked','done');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='delivery_input_status') THEN
    CREATE TYPE public.delivery_input_status AS ENUM ('requested','submitted','accepted','changes_requested','closed');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname='public' AND t.typname='delivery_approval_status') THEN
    CREATE TYPE public.delivery_approval_status AS ENUM ('pending','approved','changes_requested','superseded');
  END IF;
END
$types$;

-- One delivery lifecycle record per existing CH project. The legacy project
-- status and canonical date/handoff fields remain untouched.
CREATE TABLE public.project_delivery_state (
  project_id uuid PRIMARY KEY REFERENCES public.projects(id) ON DELETE CASCADE,
  status public.delivery_project_status NOT NULL DEFAULT 'onboarding',
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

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
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, project_id)
);

CREATE TABLE public.project_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  milestone_id uuid,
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
  CHECK (NOT is_client_action OR visibility = 'client_review'),
  CONSTRAINT project_tasks_milestone_same_project_fk
    FOREIGN KEY (milestone_id, project_id)
    REFERENCES public.project_milestones(id, project_id)
    ON DELETE RESTRICT
);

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

CREATE TABLE public.project_files (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 180),
  description text,
  visibility public.delivery_visibility NOT NULL DEFAULT 'owner_prep',
  current_version_number integer NOT NULL DEFAULT 0 CHECK (current_version_number >= 0),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, project_id)
);

CREATE TABLE public.project_file_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_file_id uuid NOT NULL,
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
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
  UNIQUE (project_file_id, version_number),
  UNIQUE (id, project_id),
  CONSTRAINT project_file_versions_file_same_project_fk
    FOREIGN KEY (project_file_id, project_id)
    REFERENCES public.project_files(id, project_id)
    ON DELETE CASCADE
);

CREATE TABLE public.project_review_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  file_version_id uuid NOT NULL UNIQUE REFERENCES public.project_file_versions(id) ON DELETE CASCADE,
  status public.delivery_approval_status NOT NULL DEFAULT 'pending',
  request_message text,
  requested_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  due_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT project_review_requests_id_version_unique UNIQUE (id, file_version_id),
  CONSTRAINT project_review_requests_version_same_project_fk
    FOREIGN KEY (file_version_id, project_id)
    REFERENCES public.project_file_versions(id, project_id)
    ON DELETE CASCADE
);

CREATE TABLE public.project_approval_decisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  review_request_id uuid NOT NULL UNIQUE REFERENCES public.project_review_requests(id) ON DELETE RESTRICT,
  file_version_id uuid NOT NULL REFERENCES public.project_file_versions(id) ON DELETE RESTRICT,
  decided_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  decision public.delivery_approval_status NOT NULL CHECK (decision IN ('approved','changes_requested')),
  comments text,
  disclaimer_acknowledged boolean NOT NULL CHECK (disclaimer_acknowledged = true),
  decided_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT project_approval_decisions_review_version_fk
    FOREIGN KEY (review_request_id, file_version_id)
    REFERENCES public.project_review_requests(id, file_version_id)
    ON DELETE RESTRICT
);

CREATE TABLE public.project_billing_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  label text NOT NULL CHECK (length(trim(label)) BETWEEN 1 AND 120),
  url text NOT NULL CHECK (url ~ '^https://'),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','paid','void','expired')),
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.project_internal_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects(id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 10000),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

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

CREATE INDEX project_milestones_project_idx ON public.project_milestones(project_id, position);
CREATE INDEX project_tasks_project_idx ON public.project_tasks(project_id, status);
CREATE INDEX project_tasks_assignee_idx ON public.project_tasks(assigned_to, status);
CREATE INDEX project_input_requests_project_idx ON public.project_input_requests(project_id, status);
CREATE INDEX project_files_project_idx ON public.project_files(project_id, visibility);
CREATE INDEX project_file_versions_file_idx ON public.project_file_versions(project_file_id, version_number DESC);
CREATE INDEX project_review_requests_project_idx ON public.project_review_requests(project_id, status);
CREATE INDEX project_approval_decisions_version_idx ON public.project_approval_decisions(file_version_id);
CREATE INDEX project_billing_links_project_idx ON public.project_billing_links(project_id, status);
CREATE INDEX project_internal_notes_project_idx ON public.project_internal_notes(project_id, created_at DESC);
CREATE INDEX delivery_audit_events_project_idx ON public.delivery_audit_events(project_id, created_at DESC);

-- RLS is enabled now, but no client-facing policies or authenticated grants are
-- installed in Stage A. This is intentional deny-by-default behavior.
ALTER TABLE public.project_delivery_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_input_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_files ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_file_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_review_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_approval_decisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_billing_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_internal_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_audit_events ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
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
FROM PUBLIC, anon, authenticated;

GRANT ALL ON TABLE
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
TO service_role;

COMMENT ON TABLE public.project_delivery_state IS
  'Asset 6 delivery lifecycle state for an existing legacy project; does not replace public.projects.status.';
COMMENT ON TABLE public.project_internal_notes IS
  'CH-internal delivery notes. Client access is denied until the reviewed Stage B RLS contract is installed.';
COMMENT ON TABLE public.project_approval_decisions IS
  'Version-specific client review decisions; not electronic signatures or legal acceptance.';

COMMIT;
