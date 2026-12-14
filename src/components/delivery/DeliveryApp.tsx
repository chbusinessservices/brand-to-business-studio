import { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { format } from "date-fns";
import {
  Activity,
  ArrowUpRight,
  CheckCircle2,
  Circle,
  ClipboardList,
  FileCheck2,
  FileText,
  FolderKanban,
  Plus,
  Send,
  ShieldCheck,
  UploadCloud,
  Users,
  Wallet,
} from "lucide-react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";

type Client = {
  id: string;
  name: string;
  email: string;
  company: string | null;
  phone: string | null;
};
type DeliveryUser = { id: string; email?: string };
type Role =
  "owner" | "team_member" | "contractor" | "client_admin" | "client_contributor" | "client_billing";
type Project = {
  id: string;
  organization_id: string;
  name: string;
  objective: string | null;
  scope_summary: string | null;
  exclusions: string | null;
  status: string;
  start_date: string | null;
  target_date: string | null;
  handoff_notes: string | null;
};
const db = supabase as any;
const bucket = "ch-client-delivery";
const allowedMime = new Set([
  "application/pdf",
  "image/png",
  "image/jpeg",
  "image/webp",
  "text/plain",
  "text/csv",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "application/vnd.openxmlformats-officedocument.presentationml.presentation",
]);

const statusLabel: Record<string, string> = {
  onboarding: "Onboarding",
  in_progress: "In progress",
  awaiting_client: "Awaiting you",
  in_review: "In review",
  completed: "Completed",
  on_hold: "On hold",
  archived: "Archived",
};
const taskLabel: Record<string, string> = {
  todo: "To do",
  in_progress: "In progress",
  blocked: "Blocked",
  done: "Done",
};

export function DeliveryApp({ user, mode }: { user: DeliveryUser; mode: "internal" | "client" }) {
  const qc = useQueryClient();
  const [activeProject, setActiveProject] = useState("");
  const [showNewOrg, setShowNewOrg] = useState(false);
  const [showNewProject, setShowNewProject] = useState(false);
  const [showNewClientRecord, setShowNewClientRecord] = useState(false);
  const [orgName, setOrgName] = useState("");
  const [clientRecordName, setClientRecordName] = useState("");
  const [clientRecordEmail, setClientRecordEmail] = useState("");
  const [clientRecordCompany, setClientRecordCompany] = useState("");
  const [clientRecordPhone, setClientRecordPhone] = useState("");
  const [projectName, setProjectName] = useState("");
  const [objective, setObjective] = useState("");
  const [scope, setScope] = useState("");
  const [exclusions, setExclusions] = useState("");
  const [taskTitle, setTaskTitle] = useState("");
  const [taskClientAction, setTaskClientAction] = useState(false);
  const [milestoneTitle, setMilestoneTitle] = useState("");
  const [inputTitle, setInputTitle] = useState("");
  const [inputResponse, setInputResponse] = useState<Record<string, string>>({});
  const [note, setNote] = useState("");
  const [billingLabel, setBillingLabel] = useState("");
  const [billingUrl, setBillingUrl] = useState("");
  const [reviewComments, setReviewComments] = useState<Record<string, string>>({});
  const [approvalAcknowledged, setApprovalAcknowledged] = useState<Record<string, boolean>>({});
  const [uploadTitle, setUploadTitle] = useState("");
  const [uploadVisibility, setUploadVisibility] = useState<"client_review" | "owner_prep">(
    "client_review",
  );
  const [memberEmail, setMemberEmail] = useState("");
  const [invitationLink, setInvitationLink] = useState("");
  const [memberRole, setMemberRole] = useState<Role>("client_admin");
  const [assignmentUserId, setAssignmentUserId] = useState("");
  const [activeOrgId, setActiveOrgId] = useState("");

  const memberships = useQuery({
    queryKey: ["delivery-memberships", user.id],
    queryFn: async () => {
      const { data, error } = await db
        .from("organization_memberships")
        .select("organization_id, role")
        .eq("user_id", user.id);
      if (error) throw error;
      return (data ?? []) as { organization_id: string; role: Role }[];
    },
  });
  const chStaff = useQuery({
    queryKey: ["delivery-ch-staff", user.id],
    enabled: !memberships.isPending && !memberships.isError,
    queryFn: async () => {
      const { data, error } = await db.rpc("is_ch_internal_staff", { uid: user.id });
      if (error) throw error;
      return data === true;
    },
  });
  const isChStaff = chStaff.data === true;
  const role = memberships.data?.some(
    (m) => m.role === "owner" || m.role === "team_member" || m.role === "contractor",
  )
    ? memberships.data.find(
        (m) => m.role === "owner" || m.role === "team_member" || m.role === "contractor",
      )!.role
    : memberships.data?.[0]?.role;
  const ownerOrganizationId = memberships.data?.find((m) => m.role === "owner")?.organization_id;
  const isInternal = isChStaff;
  const canManage = isChStaff;
  const orgIds = useMemo(
    () => (memberships.data ?? []).map((m) => m.organization_id),
    [memberships.data],
  );
  const adminAccess = useQuery({
    queryKey: ["delivery-admin-access", user.id],
    queryFn: async () => {
      const { data, error } = await db.rpc("is_ch_internal_staff", { uid: user.id });
      if (error) throw error;
      return data === true;
    },
  });
  const platformAdminAccess = useQuery({
    queryKey: ["delivery-platform-admin", user.id],
    queryFn: async () => {
      const { data, error } = await db
        .from("user_roles")
        .select("role")
        .eq("user_id", user.id)
        .eq("role", "admin")
        .maybeSingle();
      if (error) throw error;
      return data?.role === "admin";
    },
  });
  const isPlatformAdmin = platformAdminAccess.data === true;
  const billingOnly = useQuery({
    queryKey: ["delivery-billing-only", user.id],
    enabled: role === "client_billing",
    queryFn: async () => {
      const { data, error } = await db.rpc("delivery_get_client_billing_links");
      if (error) throw error;
      return data ?? [];
    },
  });

  const organizations = useQuery({
    queryKey: ["delivery-organizations", orgIds, isChStaff],
    enabled: isChStaff || orgIds.length > 0,
    queryFn: async () => {
      let query = db.from("organizations").select("id, name").order("name");
      if (!isChStaff) query = query.in("id", orgIds);
      const { data, error } = await query;
      if (error) throw error;
      return (data ?? []) as { id: string; name: string }[];
    },
  });
  const accessibleOrgIds = useMemo(
    () => (isChStaff ? (organizations.data ?? []).map((org) => org.id) : orgIds),
    [isChStaff, organizations.data, orgIds],
  );
  const projects = useQuery({
    queryKey: ["delivery-projects", accessibleOrgIds],
    enabled: accessibleOrgIds.length > 0,
    queryFn: async () => {
      const { data, error } = await db
        .from("projects")
        .select("*")
        .in("organization_id", accessibleOrgIds)
        .order("updated_at", { ascending: false });
      if (error) throw error;
      return (data ?? []) as Project[];
    },
  });
  const selectedOrg = activeOrgId || organizations.data?.[0]?.id || orgIds[0] || "";
  const clients = useQuery({
    queryKey: ["delivery-clients", selectedOrg],
    enabled: isInternal && showNewProject && Boolean(selectedOrg),
    queryFn: async () => {
      const { data, error } = await db.rpc("delivery_list_organization_clients", {
        p_organization_id: selectedOrg,
      });
      if (error) throw error;
      return (data ?? []) as Client[];
    },
  });
  const visibleProjects = (projects.data ?? []).filter(
    (p) => !selectedOrg || p.organization_id === selectedOrg,
  );
  const selected =
    visibleProjects.find((p) => p.id === activeProject) ?? visibleProjects[0] ?? null;
  const projectId = selected?.id ?? "";
  const assignmentCandidates = useQuery({
    queryKey: ["delivery-assignment-candidates", selected?.organization_id],
    enabled: Boolean(projectId) && canManage,
    queryFn: async () => {
      if (!selected?.organization_id) return [];
      const { data: orgMembers, error: memberError } = await db
        .from("organization_memberships")
        .select("user_id, role")
        .eq("organization_id", selected.organization_id)
        .in("role", ["owner", "team_member", "contractor", "client_admin", "client_contributor"]);
      if (memberError) throw memberError;
      const memberIds = [...new Set((orgMembers ?? []).map((member: any) => member.user_id))];
      if (!memberIds.length) return [];
      const { data: profiles, error: profileError } = await db
        .from("profiles")
        .select("id, email")
        .in("id", memberIds);
      if (profileError) throw profileError;
      return (profiles ?? []).map((profile: any) => ({
        ...profile,
        role: orgMembers.find((member: any) => member.user_id === profile.id)?.role,
      }));
    },
  });

  const detail = useQuery({
    queryKey: ["delivery-project-detail", projectId, role],
    enabled: Boolean(projectId),
    queryFn: async () => {
      const [
        milestones,
        tasks,
        inputs,
        files,
        versions,
        reviews,
        notes,
        billing,
        audit,
        assignments,
      ] = await Promise.all([
        db.from("project_milestones").select("*").eq("project_id", projectId).order("position"),
        db.from("project_tasks").select("*").eq("project_id", projectId).order("created_at"),
        db
          .from("project_input_requests")
          .select("*")
          .eq("project_id", projectId)
          .order("created_at", { ascending: false }),
        db
          .from("project_files")
          .select("*")
          .eq("project_id", projectId)
          .order("created_at", { ascending: false }),
        db.from("project_file_versions").select("*").order("version_number", { ascending: false }),
        db
          .from("project_review_requests")
          .select("*")
          .eq("project_id", projectId)
          .order("created_at", { ascending: false }),
        isChStaff
          ? db
              .from("project_internal_notes")
              .select("*")
              .eq("project_id", projectId)
              .order("created_at", { ascending: false })
          : Promise.resolve({ data: [], error: null }),
        role === "client_billing"
          ? db.rpc("delivery_get_client_billing_links")
          : db
              .from("project_billing_links")
              .select("*")
              .eq("project_id", projectId)
              .eq("status", "active"),
        isChStaff
          ? db
              .from("delivery_audit_events")
              .select("*")
              .eq("project_id", projectId)
              .order("created_at", { ascending: false })
              .limit(30)
          : Promise.resolve({ data: [], error: null }),
        db.from("project_assignments").select("*").eq("project_id", projectId),
      ]);
      for (const result of [
        milestones,
        tasks,
        inputs,
        files,
        versions,
        reviews,
        notes,
        billing,
        audit,
        assignments,
      ])
        if (result.error) throw result.error;
      return {
        milestones: milestones.data ?? [],
        tasks: tasks.data ?? [],
        inputs: inputs.data ?? [],
        files: files.data ?? [],
        versions: versions.data ?? [],
        reviews: reviews.data ?? [],
        notes: notes.data ?? [],
        billing: (billing.data ?? []).filter(
          (b: any) => !b.project_id || b.project_id === projectId,
        ),
        audit: audit.data ?? [],
        assignments: assignments.data ?? [],
      };
    },
  });

  const refresh = () => {
    void qc.invalidateQueries({ queryKey: ["delivery-projects"] });
    void qc.invalidateQueries({ queryKey: ["delivery-project-detail"] });
    void qc.invalidateQueries({ queryKey: ["delivery-memberships"] });
    void qc.invalidateQueries({ queryKey: ["delivery-organizations"] });
    void qc.invalidateQueries({ queryKey: ["delivery-clients"] });
  };
  const mutation = useMutation({
    mutationFn: async (run: () => Promise<any>) => {
      const result = await run();
      if (result?.error) throw result.error;
      return result?.data;
    },
    onSuccess: () => {
      refresh();
    },
    onError: (error: Error) => toast.error(error.message || "That action could not be completed."),
  });

  const createOrganization = () =>
    mutation
      .mutateAsync(() =>
        db.rpc("create_client_organization", { p_name: orgName.trim(), p_slug: null }),
      )
      .then((organizationId) => {
        if (typeof organizationId === "string") setActiveOrgId(organizationId);
        setOrgName("");
        setShowNewOrg(false);
        toast.success("Client organization created.");
      })
      .catch(() => undefined);
  const createClientRecord = () => {
    const name = clientRecordName.trim();
    const email = clientRecordEmail.trim();
    if (!selectedOrg || name.length < 2 || !email) return;
    mutation
      .mutateAsync(() =>
        db.rpc("delivery_create_client_record", {
          p_organization_id: selectedOrg,
          p_name: name,
          p_email: email,
          p_company: clientRecordCompany.trim() || null,
          p_phone: clientRecordPhone.trim() || null,
        }),
      )
      .then((clientId) => {
        setClientRecordName("");
        setClientRecordEmail("");
        setClientRecordCompany("");
        setClientRecordPhone("");
        setShowNewClientRecord(false);
        if (typeof clientId === "string") setSelectedClientId(clientId);
        void qc.invalidateQueries({ queryKey: ["delivery-clients", selectedOrg] });
        toast.success("Client record created.");
      })
      .catch(() => undefined);
  };
  const createProject = () => {
    const trimmedName = projectName.trim();
    if (!selectedOrg || trimmedName.length < 2) return;
    mutation
      .mutateAsync(() =>
        db
          .from("projects")
          .insert({
            organization_id: selectedOrg,
            name: trimmedName,
            objective: objective.trim() || null,
            scope_summary: scope.trim() || null,
            exclusions: exclusions.trim() || null,
            created_by: user.id,
          })
          .select()
          .single(),
      )
      .then(() => {
        setProjectName("");
        setObjective("");
        setScope("");
        setExclusions("");
        setShowNewProject(false);
        toast.success("Project created.");
      })
      .catch(() => undefined);
  };

  if (memberships.isPending || chStaff.isPending)
    return (
      <div className="space-y-3">
        <Skeleton className="h-10 w-64" />
        <Skeleton className="h-48 w-full" />
      </div>
    );
  if (memberships.isError)
    return (
      <div role="alert" className="border bg-background p-6 text-sm">
        We couldn't load your delivery access. Refresh or contact CH.
      </div>
    );
  if (!role && !isChStaff)
    return (
      <div className="mx-auto max-w-xl border bg-background p-8">
        <ShieldCheck className="h-7 w-7" />
        <h1 className="display mt-5 text-3xl">Your delivery access is not set up yet.</h1>
        <p className="mt-3 text-sm leading-relaxed text-muted-foreground">
          Your account is signed in, but it is not yet a member of a CH client organization. Ask CH
          to add your account to the appropriate workspace.
        </p>
      </div>
    );
  if (mode === "internal" && !isInternal)
    return (
      <div className="border bg-background p-8">
        <h1 className="display text-3xl">Client portal</h1>
        <p className="mt-3 text-sm text-muted-foreground">
          This account has client access, not internal workspace access.
        </p>
        <a className="mt-4 inline-block underline" href="/portal">
          Open your client portal
        </a>
      </div>
    );
  if (mode === "client" && isInternal)
    return (
      <div className="border bg-background p-8">
        <h1 className="display text-3xl">Internal workspace account</h1>
        <p className="mt-3 text-sm text-muted-foreground">
          This account has internal access. Use the internal workspace to manage delivery.
        </p>
        <a className="mt-4 inline-block underline" href="/workspace">
          Open CH Internal Workspace
        </a>
      </div>
    );

  if (role === "client_billing" && mode === "client")
    return (
      <div className="space-y-5">
        <div>
          <p className="eyebrow text-muted-foreground">Client portal · billing access</p>
          <h1 className="display mt-2 text-4xl">Billing links</h1>
          <p className="mt-3 text-sm text-muted-foreground">
            This account is limited to payment links shared by CH.
          </p>
        </div>
        <section className="border bg-background p-5">
          {billingOnly.isPending ? (
            <Skeleton className="h-20 w-full" />
          ) : billingOnly.data?.length ? (
            billingOnly.data.map((item: any) => (
              <div
                key={item.id}
                className="flex items-center justify-between gap-3 border-t py-4 first:border-t-0"
              >
                <span className="text-sm font-medium">{item.label}</span>
                <a
                  href={item.url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex items-center gap-1 text-sm underline"
                >
                  Open payment link <ArrowUpRight className="h-3 w-3" />
                </a>
              </div>
            ))
          ) : (
            <p className="text-sm text-muted-foreground">
              There are no active billing links for this account.
            </p>
          )}
        </section>
      </div>
    );

  if (selected && detail.isPending)
    return (
      <div className="space-y-3">
        <Skeleton className="h-12 w-72" />
        <Skeleton className="h-48 w-full" />
        <Skeleton className="h-40 w-full" />
      </div>
    );
  if (selected && detail.isError)
    return (
      <div role="alert" className="border bg-background p-6 text-sm">
        We could not load this project. Check your project access and refresh the page.
      </div>
    );

  const data = detail.data;
  const fileVersion = (fileId: string) =>
    data?.versions.filter((v: any) => v.project_file_id === fileId) ?? [];
  const openReview = (versionId: string) =>
    data?.reviews.find((r: any) => r.file_version_id === versionId && r.status === "pending");
  const registerAndUploadVersion = async (fileRecord: any, file: File) => {
    if (!allowedMime.has(file.type) || file.size < 1 || file.size > 25 * 1024 * 1024) {
      throw new Error("Choose an allowed document under 25 MB.");
    }
    const { data: registration, error: registrationError } = await db.rpc(
      "delivery_register_file_version",
      {
        p_project_file_id: fileRecord.id,
        p_original_filename: file.name,
        p_mime_type: file.type,
        p_size_bytes: file.size,
      },
    );
    if (registrationError) throw registrationError;
    const version = Array.isArray(registration) ? registration[0] : registration;
    if (!version?.id || !version?.storage_path) {
      throw new Error("The server did not return a registered file version.");
    }

    const { error: uploadError } = await supabase.storage
      .from(bucket)
      .upload(version.storage_path, file, { contentType: file.type, upsert: false });
    if (uploadError) {
      // A retry may follow a lost response after Storage accepted the first upload.
      // Reuse the same registered version and accept only byte-for-byte identical content.
      const { data: existing, error: downloadError } = await supabase.storage
        .from(bucket)
        .download(version.storage_path);
      if (downloadError || !existing) throw uploadError;
      const [existingBytes, incomingBytes] = await Promise.all([
        existing.arrayBuffer(),
        file.arrayBuffer(),
      ]);
      if (existingBytes.byteLength !== incomingBytes.byteLength) throw uploadError;
      const left = new Uint8Array(existingBytes);
      const right = new Uint8Array(incomingBytes);
      for (let index = 0; index < left.length; index += 1) {
        if (left[index] !== right[index]) throw uploadError;
      }
    }

    const { error: finalizeError } = await db.rpc("delivery_finalize_file_version_upload", {
      p_project_file_version_id: version.id,
    });
    if (finalizeError) throw finalizeError;
    return version;
  };

  const uploadNextVersion = async (fileRecord: any, file: File) => {
    try {
      await registerAndUploadVersion(fileRecord, file);
      toast.success("New file version uploaded. Any new review must reference this version.");
      refresh();
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Version upload failed. Retry the same file.",
      );
    }
  };

  return (
    <div className="space-y-7">
      <div className="flex flex-col justify-between gap-4 sm:flex-row sm:items-end">
        <div>
          <p className="eyebrow text-muted-foreground">
            {mode === "internal" ? "CH · Delivery operations" : "Your project space"}
          </p>
          <h1 className="display mt-2 text-4xl md:text-5xl">
            {mode === "internal" ? "Client delivery" : "Project overview"}
          </h1>
          <p className="mt-3 max-w-2xl text-sm leading-relaxed text-muted-foreground">
            {mode === "internal"
              ? "One workspace for client relationships, delivery milestones, tasks, files, approvals and handover."
              : "A clear view of what is happening, what CH needs from you, and what is ready for your review."}
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          {isChStaff && (
            <Button variant="outline" onClick={() => setShowNewOrg((v) => !v)}>
              <Users className="mr-2 h-4 w-4" /> New organization
            </Button>
          )}
          {isInternal && canManage && selectedOrg && (
            <Button onClick={() => setShowNewProject((v) => !v)}>
              <Plus className="mr-2 h-4 w-4" /> New project
            </Button>
          )}
        </div>
      </div>

      {showNewOrg && (
        <section className="border bg-background p-5">
          <h2 className="font-medium">Create client organization</h2>
          <div className="mt-3 flex flex-col gap-3 sm:flex-row">
            <Input
              value={orgName}
              onChange={(e) => setOrgName(e.target.value)}
              placeholder="Client or business name"
            />
            <Button
              disabled={orgName.trim().length < 2 || mutation.isPending}
              onClick={createOrganization}
            >
              Create organization
            </Button>
          </div>
          <p className="mt-2 text-xs text-muted-foreground">
            The signed-in CH owner is added as the organization owner. Add client accounts after
            their users have signed in at least once.
          </p>
        </section>
      )}
      {showNewProject && (
        <section className="border bg-background p-5">
          <h2 className="font-medium">Start a project</h2>
          <div className="mt-4 grid gap-3 md:grid-cols-2">
            <div className="space-y-1">
              <Label>Project name</Label>
              <Input
                value={projectName}
                onChange={(e) => setProjectName(e.target.value)}
                placeholder="e.g. Website and inquiry system"
              />
            </div>
            <div className="space-y-1">
              <Label>Client record</Label>
              <Select
                value={selectedClientId}
                onValueChange={setSelectedClientId}
                disabled={clients.isPending || !clients.data?.length}
              >
                <SelectTrigger>
                  <SelectValue
                    placeholder={
                      clients.isPending ? "Loading client records..." : "Select a client"
                    }
                  />
                </SelectTrigger>
                <SelectContent>
                  {(clients.data ?? []).map((client) => (
                    <SelectItem key={client.id} value={client.id}>
                      {client.company ? `${client.name} — ${client.company}` : client.name}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
              {clients.isError ? (
                <p role="alert" className="text-sm text-destructive">
                  We couldn't load client records for this organization.
                </p>
              ) : !clients.isPending && !clients.data?.length ? (
                <p className="text-sm text-muted-foreground">
                  No client record is associated with this organization yet.
                </p>
              ) : null}
              <Button size="sm" variant="outline" onClick={() => setShowNewClientRecord((v) => !v)}>
                <Plus className="mr-2 h-4 w-4" /> Add client record
              </Button>
              {showNewClientRecord && (
                <div className="mt-3 space-y-3 rounded-md border p-3">
                  <div className="space-y-1">
                    <Label>Client name</Label>
                    <Input
                      value={clientRecordName}
                      onChange={(e) => setClientRecordName(e.target.value)}
                      placeholder="Full name or contact name"
                    />
                  </div>
                  <div className="space-y-1">
                    <Label>Email</Label>
                    <Input
                      inputMode="email"
                      value={clientRecordEmail}
                      onChange={(e) => setClientRecordEmail(e.target.value)}
                      placeholder="client@example.com"
                    />
                  </div>
                  <div className="grid gap-3 sm:grid-cols-2">
                    <div className="space-y-1">
                      <Label>Company (optional)</Label>
                      <Input
                        value={clientRecordCompany}
                        onChange={(e) => setClientRecordCompany(e.target.value)}
                        placeholder="Company name"
                      />
                    </div>
                    <div className="space-y-1">
                      <Label>Phone (optional)</Label>
                      <Input
                        value={clientRecordPhone}
                        onChange={(e) => setClientRecordPhone(e.target.value)}
                        placeholder="Phone number"
                      />
                    </div>
                  </div>
                  <div className="flex flex-wrap gap-2">
                    <Button
                      size="sm"
                      disabled={
                        clientRecordName.trim().length < 2 ||
                        !clientRecordEmail.trim() ||
                        mutation.isPending
                      }
                      onClick={createClientRecord}
                    >
                      Create client record
                    </Button>
                    <Button size="sm" variant="ghost" onClick={() => setShowNewClientRecord(false)}>
                      Cancel
                    </Button>
                  </div>
                </div>
              )}
            </div>
            <div className="space-y-1">
              <Label>Objective</Label>
              <Input
                value={objective}
                onChange={(e) => setObjective(e.target.value)}
                placeholder="What outcome should this create?"
              />
            </div>
            <div className="space-y-1 md:col-span-2">
              <Label>Included scope</Label>
              <Textarea
                value={scope}
                onChange={(e) => setScope(e.target.value)}
                placeholder="What CH will deliver"
              />
            </div>
            <div className="space-y-1 md:col-span-2">
              <Label>Exclusions and boundaries</Label>
              <Textarea
                value={exclusions}
                onChange={(e) => setExclusions(e.target.value)}
                placeholder="What is not included"
              />
            </div>
          </div>
          <Button
            className="mt-4"
            disabled={projectName.trim().length < 2 || mutation.isPending}
            onClick={createProject}
          >
            Create project
          </Button>
        </section>
      )}

      <div className="grid gap-6 lg:grid-cols-[280px_1fr]">
        <aside className="space-y-3">
          {mode === "internal" && (
            <div className="border bg-background p-4">
              <p className="eyebrow text-muted-foreground">Client organizations</p>
              {organizations.data?.length ? (
                organizations.data.map((org) => (
                  <p key={org.id} className="mt-2 text-sm font-medium">
                    {org.name}
                  </p>
                ))
              ) : (
                <p className="mt-3 text-sm text-muted-foreground">
                  Create your first client organization.
                </p>
              )}
            </div>
          )}
          <div className="border bg-background p-4">
            {isInternal && organizations.data && organizations.data.length > 1 && (
              <div className="mb-4 space-y-1">
                <Label>Selected client</Label>
                <Select
                  value={selectedOrg}
                  onValueChange={(value) => {
                    setActiveOrgId(value);
                    setActiveProject("");
                  }}
                >
                  <SelectTrigger>
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {organizations.data.map((org) => (
                      <SelectItem key={org.id} value={org.id}>
                        {org.name}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>
            )}
            <div className="flex items-center justify-between">
              <p className="eyebrow text-muted-foreground">Projects</p>
              <Badge variant="secondary">{projects.data?.length ?? 0}</Badge>
            </div>
            {projects.isPending ? (
              <Skeleton className="mt-4 h-20 w-full" />
            ) : visibleProjects.length ? (
              <div className="mt-3 space-y-1">
                {visibleProjects.map((project) => (
                  <button
                    key={project.id}
                    onClick={() => setActiveProject(project.id)}
                    className={
                      "w-full border-l-2 px-3 py-3 text-left transition-colors " +
                      (selected?.id === project.id
                        ? "border-foreground bg-muted"
                        : "border-transparent hover:bg-muted/60")
                    }
                  >
                    <span className="block text-sm font-medium">{project.name}</span>
                    <span className="mt-1 block text-xs text-muted-foreground">
                      {statusLabel[project.status] ?? project.status}
                    </span>
                  </button>
                ))}
              </div>
            ) : (
              <p className="mt-3 text-sm text-muted-foreground">
                No projects have been shared with this account yet.
              </p>
            )}
          </div>
        </aside>

        <main className="min-w-0 space-y-5">
          {!selected ? (
            <div className="border bg-background p-8">
              <FolderKanban className="h-7 w-7 text-muted-foreground" />
              <h2 className="display mt-4 text-2xl">Your delivery workspace starts here.</h2>
              <p className="mt-2 text-sm text-muted-foreground">
                {isInternal
                  ? "Create a client organization, then start its first project."
                  : "When CH assigns a project to your account, its progress and actions will appear here."}
              </p>
            </div>
          ) : (
            <>
              <section className="border bg-background p-5 md:p-7">
                <div className="flex flex-wrap items-start justify-between gap-3">
                  <div>
                    <p className="eyebrow text-muted-foreground">
                      {organizations.data?.find((o) => o.id === selected.organization_id)?.name ??
                        "Client project"}
                    </p>
                    <h2 className="display mt-2 text-3xl">{selected.name}</h2>
                  </div>
                  <Badge variant="outline">{statusLabel[selected.status] ?? selected.status}</Badge>
                </div>
                {selected.objective && (
                  <p className="mt-4 max-w-3xl leading-relaxed">{selected.objective}</p>
                )}
                <div className="mt-5 grid gap-4 border-t pt-4 sm:grid-cols-2">
                  <div>
                    <p className="eyebrow text-muted-foreground">Included scope</p>
                    <p className="mt-2 whitespace-pre-wrap text-sm leading-relaxed">
                      {selected.scope_summary || "Scope details will be confirmed with CH."}
                    </p>
                  </div>
                  <div>
                    <p className="eyebrow text-muted-foreground">Exclusions</p>
                    <p className="mt-2 whitespace-pre-wrap text-sm leading-relaxed">
                      {selected.exclusions || "No exclusions have been listed."}
                    </p>
                  </div>
                </div>
                {!isInternal && selected.handoff_notes && (
                  <div className="mt-5 border-t pt-4">
                    <p className="eyebrow text-muted-foreground">Handover</p>
                    <p className="mt-2 whitespace-pre-wrap text-sm leading-relaxed">
                      {selected.handoff_notes}
                    </p>
                  </div>
                )}
                {isInternal && canManage && (
                  <div className="mt-5 flex flex-wrap gap-2">
                    <Select
                      value={selected.status}
                      onValueChange={(value) =>
                        mutation.mutate(() =>
                          db.from("projects").update({ status: value }).eq("id", projectId),
                        )
                      }
                    >
                      <SelectTrigger className="w-48">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        {Object.entries(statusLabel).map(([value, label]) => (
                          <SelectItem key={value} value={value}>
                            {label}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                    <Input
                      className="max-w-xs"
                      placeholder="Handover summary"
                      defaultValue={selected.handoff_notes ?? ""}
                      onBlur={(e) => {
                        if (e.target.value !== (selected.handoff_notes ?? ""))
                          mutation.mutate(() =>
                            db
                              .from("projects")
                              .update({ handoff_notes: e.target.value })
                              .eq("id", projectId),
                          );
                      }}
                    />
                  </div>
                )}
              </section>

              {data?.milestones && (
                <section className="border bg-background p-5">
                  <div className="flex items-center justify-between">
                    <h3 className="flex items-center gap-2 font-medium">
                      <Activity className="h-4 w-4" /> Milestones
                    </h3>
                    <span className="text-xs text-muted-foreground">
                      {data.milestones.filter((m: any) => m.status === "done").length}/
                      {data.milestones.length} complete
                    </span>
                  </div>
                  {data.milestones.length ? (
                    <div className="mt-4 space-y-3">
                      {data.milestones.map((m: any) => (
                        <div key={m.id} className="flex items-start gap-3 border-t pt-3">
                          <CheckCircle2
                            className={
                              "mt-0.5 h-4 w-4 " +
                              (m.status === "done" ? "text-foreground" : "text-muted-foreground")
                            }
                          />
                          <div className="min-w-0 flex-1">
                            <p className="text-sm font-medium">{m.title}</p>
                            {m.description && (
                              <p className="mt-1 text-xs text-muted-foreground">{m.description}</p>
                            )}
                          </div>
                          {isInternal && canManage ? (
                            <Select
                              value={m.status}
                              onValueChange={(value) =>
                                mutation.mutate(() =>
                                  db
                                    .from("project_milestones")
                                    .update({
                                      status: value,
                                      completed_at:
                                        value === "done" ? new Date().toISOString() : null,
                                    })
                                    .eq("id", m.id),
                                )
                              }
                            >
                              <SelectTrigger className="w-36">
                                <SelectValue />
                              </SelectTrigger>
                              <SelectContent>
                                {Object.entries(taskLabel).map(([value, label]) => (
                                  <SelectItem key={value} value={value}>
                                    {label}
                                  </SelectItem>
                                ))}
                              </SelectContent>
                            </Select>
                          ) : (
                            <Badge variant="outline">{taskLabel[m.status] ?? m.status}</Badge>
                          )}
                        </div>
                      ))}
                    </div>
                  ) : (
                    <p className="mt-3 text-sm text-muted-foreground">
                      Milestones will appear here as the project is planned.
                    </p>
                  )}
                  {isInternal && canManage && (
                    <form
                      className="mt-4 flex gap-2 border-t pt-4"
                      onSubmit={(e) => {
                        e.preventDefault();
                        if (!milestoneTitle.trim()) return;
                        mutation.mutate(() =>
                          db.from("project_milestones").insert({
                            project_id: projectId,
                            title: milestoneTitle.trim(),
                            created_by: user.id,
                            position: data.milestones.length,
                          }),
                        );
                        setMilestoneTitle("");
                      }}
                    >
                      <Input
                        value={milestoneTitle}
                        onChange={(e) => setMilestoneTitle(e.target.value)}
                        placeholder="Add a milestone"
                      />
                      <Button size="sm" type="submit">
                        <Plus className="mr-1 h-4 w-4" /> Add
                      </Button>
                    </form>
                  )}
                </section>
              )}

              <section className="border bg-background p-5">
                <div className="flex items-center justify-between">
                  <h3 className="flex items-center gap-2 font-medium">
                    <ClipboardList className="h-4 w-4" /> Tasks and client actions
                  </h3>
                  <Badge variant="secondary">{data?.tasks.length ?? 0}</Badge>
                </div>
                {data?.tasks.length ? (
                  <div className="mt-4 space-y-2">
                    {data.tasks.map((task: any) => (
                      <div key={task.id} className="flex items-start gap-3 border-t py-3">
                        <Circle
                          className={
                            "mt-0.5 h-4 w-4 " +
                            (task.status === "done" ? "fill-current" : "text-muted-foreground")
                          }
                        />
                        <div className="min-w-0 flex-1">
                          <p className="text-sm font-medium">{task.title}</p>
                          {task.description && (
                            <p className="mt-1 text-xs text-muted-foreground">{task.description}</p>
                          )}
                        </div>
                        {isInternal && canManage ? (
                          <Select
                            value={task.status}
                            onValueChange={(value) =>
                              mutation.mutate(() =>
                                db
                                  .from("project_tasks")
                                  .update({
                                    status: value,
                                    completed_at:
                                      value === "done" ? new Date().toISOString() : null,
                                  })
                                  .eq("id", task.id),
                              )
                            }
                          >
                            <SelectTrigger className="w-36">
                              <SelectValue />
                            </SelectTrigger>
                            <SelectContent>
                              {Object.entries(taskLabel).map(([value, label]) => (
                                <SelectItem key={value} value={value}>
                                  {label}
                                </SelectItem>
                              ))}
                            </SelectContent>
                          </Select>
                        ) : (
                          <Badge variant="outline">{taskLabel[task.status] ?? task.status}</Badge>
                        )}
                        {task.is_client_action && !isInternal && task.status !== "done" && (
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() =>
                              mutation.mutate(() =>
                                db.rpc("delivery_complete_client_task", { p_task_id: task.id }),
                              )
                            }
                          >
                            Mark done
                          </Button>
                        )}
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="mt-3 text-sm text-muted-foreground">No tasks have been added.</p>
                )}
                {isInternal && canManage && (
                  <form
                    className="mt-4 flex flex-col gap-2 border-t pt-4 sm:flex-row"
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!taskTitle.trim()) return;
                      mutation.mutate(() =>
                        db.from("project_tasks").insert({
                          project_id: projectId,
                          title: taskTitle.trim(),
                          created_by: user.id,
                          visibility: taskClientAction ? "client_review" : "owner_prep",
                          is_client_action: taskClientAction,
                        }),
                      );
                      setTaskTitle("");
                      setTaskClientAction(false);
                    }}
                  >
                    <Input
                      value={taskTitle}
                      onChange={(e) => setTaskTitle(e.target.value)}
                      placeholder="Add a delivery task"
                    />
                    <label className="flex items-center gap-2 text-xs text-muted-foreground">
                      <input
                        type="checkbox"
                        checked={taskClientAction}
                        onChange={(e) => setTaskClientAction(e.target.checked)}
                      />{" "}
                      Client action (visible in portal)
                    </label>
                    <Button type="submit" size="sm">
                      <Plus className="mr-1 h-4 w-4" /> Add task
                    </Button>
                  </form>
                )}
              </section>

              <section className="border bg-background p-5">
                <h3 className="flex items-center gap-2 font-medium">
                  <Send className="h-4 w-4" /> Information requests
                </h3>
                {data?.inputs.length ? (
                  <div className="mt-4 space-y-4">
                    {data.inputs.map((item: any) => (
                      <div key={item.id} className="border-t pt-3">
                        <div className="flex flex-wrap justify-between gap-2">
                          <p className="text-sm font-medium">
                            {item.title}
                            {item.required && (
                              <span className="ml-2 text-xs text-muted-foreground">Required</span>
                            )}
                          </p>
                          <Badge variant="outline">{item.status}</Badge>
                        </div>
                        {item.instructions && (
                          <p className="mt-1 text-sm text-muted-foreground">{item.instructions}</p>
                        )}
                        {!isInternal &&
                          (item.status === "requested" || item.status === "changes_requested") && (
                            <div className="mt-3 space-y-2">
                              <Textarea
                                value={inputResponse[item.id] ?? ""}
                                onChange={(e) =>
                                  setInputResponse((v) => ({ ...v, [item.id]: e.target.value }))
                                }
                                placeholder="Your response"
                              />
                              <Button
                                size="sm"
                                disabled={!inputResponse[item.id]?.trim()}
                                onClick={() =>
                                  mutation.mutate(() =>
                                    db.rpc("delivery_submit_client_input", {
                                      p_request_id: item.id,
                                      p_response_text: (inputResponse[item.id] ?? "").trim(),
                                    }),
                                  )
                                }
                              >
                                Submit information
                              </Button>
                            </div>
                          )}
                        {isInternal && item.response_text && (
                          <div className="mt-2 rounded bg-muted p-3">
                            <p className="whitespace-pre-wrap text-sm">{item.response_text}</p>
                            {item.status === "submitted" && canManage && (
                              <div className="mt-3 flex gap-2">
                                <Button
                                  size="sm"
                                  onClick={() =>
                                    mutation.mutate(() =>
                                      db
                                        .from("project_input_requests")
                                        .update({ status: "accepted" })
                                        .eq("id", item.id),
                                    )
                                  }
                                >
                                  Accept response
                                </Button>
                                <Button
                                  size="sm"
                                  variant="outline"
                                  onClick={() =>
                                    mutation.mutate(() =>
                                      db
                                        .from("project_input_requests")
                                        .update({ status: "changes_requested" })
                                        .eq("id", item.id),
                                    )
                                  }
                                >
                                  Request changes
                                </Button>
                              </div>
                            )}
                          </div>
                        )}
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="mt-3 text-sm text-muted-foreground">
                    No information requests are outstanding.
                  </p>
                )}
                {isInternal && canManage && (
                  <form
                    className="mt-4 flex gap-2 border-t pt-4"
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!inputTitle.trim()) return;
                      mutation.mutate(() =>
                        db.from("project_input_requests").insert({
                          project_id: projectId,
                          title: inputTitle.trim(),
                          requested_by: user.id,
                        }),
                      );
                      setInputTitle("");
                    }}
                  >
                    <Input
                      value={inputTitle}
                      onChange={(e) => setInputTitle(e.target.value)}
                      placeholder="Request information from client"
                    />
                    <Button size="sm" type="submit">
                      Request
                    </Button>
                  </form>
                )}
              </section>

              {isInternal && canManage && (
                <section className="border bg-background p-5">
                  <h3 className="flex items-center gap-2 font-medium">
                    <Users className="h-4 w-4" /> Client access and team assignments
                  </h3>
                  <p className="mt-2 text-xs text-muted-foreground">
                    Add accounts that have already signed in to this app. Use the account's Supabase
                    user ID; database policies enforce their permissions.
                  </p>
                  {(role === "owner" || isChStaff || isPlatformAdmin) && (
                    <form
                      className="mt-4 grid gap-2 sm:grid-cols-[1fr_190px_auto]"
                      onSubmit={async (e) => {
                        e.preventDefault();
                        if (!memberEmail.trim()) return;
                        try {
                          const issued = await mutation.mutateAsync(() =>
                            db.rpc("create_organization_invitation", {
                              p_organization_id: selected.organization_id,
                              p_email: memberEmail.trim(),
                              p_role: memberRole,
                            }),
                          );
                          const invitation = Array.isArray(issued) ? issued[0] : issued;
                          if (!invitation?.invitation_token)
                            throw new Error("Invitation link could not be created.");
                          setInvitationLink(
                            `${window.location.origin}/invite/accept#token=${invitation.invitation_token}`,
                          );
                          setMemberEmail("");
                          toast.success(
                            "Invitation link created. Copy it and send it to the invited person.",
                          );
                        } catch {
                          // The shared mutation handler displays the server error.
                        }
                      }}
                    >
                      <Input
                        type="email"
                        value={memberEmail}
                        onChange={(e) => setMemberEmail(e.target.value)}
                        placeholder="Email address to invite"
                        required
                      />
                      <Select value={memberRole} onValueChange={(v) => setMemberRole(v as Role)}>
                        <SelectTrigger>
                          <SelectValue />
                        </SelectTrigger>
                        <SelectContent>
                          {(isPlatformAdmin
                            ? [
                                "owner",
                                "team_member",
                                "contractor",
                                "client_admin",
                                "client_contributor",
                                "client_billing",
                              ]
                            : isChStaff
                              ? [
                                  "team_member",
                                  "contractor",
                                  "client_admin",
                                  "client_contributor",
                                  "client_billing",
                                ]
                              : ["client_admin", "client_contributor", "client_billing"]
                          ).map((r) => (
                            <SelectItem key={r} value={r}>
                              {r.replaceAll("_", " ")}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      <Button type="submit">Create invitation</Button>
                    </form>
                  )}
                  {invitationLink && (
                    <div className="mt-3 flex flex-wrap gap-2">
                      <Input readOnly value={invitationLink} aria-label="Invitation link" />
                      <Button
                        type="button"
                        variant="outline"
                        onClick={async () => {
                          try {
                            await navigator.clipboard.writeText(invitationLink);
                            toast.success("Invitation link copied.");
                          } catch {
                            toast.error(
                              "Copy failed. Select and copy the invitation link manually.",
                            );
                          }
                        }}
                      >
                        Copy link
                      </Button>
                    </div>
                  )}
                  <div className="mt-4 space-y-2 border-t pt-4">
                    {(data?.assignments ?? []).map((assignment: any) => (
                      <div
                        key={assignment.id}
                        className="flex items-center justify-between gap-3 text-xs"
                      >
                        <span className="truncate">Assigned user · {assignment.user_id}</span>
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() =>
                            mutation.mutate(() =>
                              db.from("project_assignments").delete().eq("id", assignment.id),
                            )
                          }
                        >
                          Remove
                        </Button>
                      </div>
                    ))}
                  </div>
                  <form
                    className="mt-4 grid gap-2 border-t pt-4 sm:grid-cols-[1fr_auto]"
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!assignmentUserId.trim()) return;
                      mutation.mutate(() =>
                        db.from("project_assignments").insert({
                          project_id: projectId,
                          user_id: assignmentUserId.trim(),
                          assigned_by: user.id,
                        }),
                      );
                      setAssignmentUserId("");
                    }}
                  >
                    <Select value={assignmentUserId} onValueChange={setAssignmentUserId}>
                      <SelectTrigger>
                        <SelectValue placeholder="Select an organization member" />
                      </SelectTrigger>
                      <SelectContent>
                        {(assignmentCandidates.data ?? []).map((candidate: any) => (
                          <SelectItem key={candidate.id} value={candidate.id}>
                            {candidate.email} · {String(candidate.role).replaceAll("_", " ")}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                    <Button type="submit" variant="outline">
                      Assign to project
                    </Button>
                  </form>
                </section>
              )}

              <section className="border bg-background p-5">
                <h3 className="flex items-center gap-2 font-medium">
                  <FileText className="h-4 w-4" /> Documents and deliverables
                </h3>
                {data?.files.length ? (
                  <div className="mt-4 space-y-4">
                    {data.files.map((file: any) => (
                      <div key={file.id} className="border-t pt-3">
                        <div className="flex flex-wrap items-center justify-between gap-2">
                          <div>
                            <p className="text-sm font-medium">{file.title}</p>
                            <p className="text-xs text-muted-foreground">
                              Version {file.current_version_number} ·{" "}
                              {file.visibility === "client_review"
                                ? "Shared with client"
                                : "Internal preparation"}
                            </p>
                          </div>
                        </div>
                        {fileVersion(file.id).map((version: any) => {
                          const review = openReview(version.id);
                          return (
                            <div
                              key={version.id}
                              className="mt-2 flex flex-wrap items-center gap-2 rounded bg-muted/60 p-3 text-xs"
                            >
                              <span className="min-w-0 flex-1">
                                {version.original_filename} · v{version.version_number}
                              </span>
                              {data.reviews.find((r: any) => r.file_version_id === version.id) && (
                                <Badge variant="outline">
                                  {
                                    data.reviews.find((r: any) => r.file_version_id === version.id)
                                      .status
                                  }
                                </Badge>
                              )}
                              {isInternal &&
                                !data.reviews.some(
                                  (r: any) => r.file_version_id === version.id,
                                ) && <Badge variant="outline">Not sent for review</Badge>}
                              <Button
                                size="sm"
                                variant="outline"
                                disabled={!version.uploaded_at}
                                onClick={async () => {
                                  if (!version.uploaded_at) return;
                                  const { data: signed, error } = await supabase.storage
                                    .from(bucket)
                                    .createSignedUrl(version.storage_path, 60);
                                  if (error) toast.error(error.message);
                                  else if (signed?.signedUrl)
                                    window.open(signed.signedUrl, "_blank", "noopener,noreferrer");
                                }}
                              >
                                {version.uploaded_at ? "Open file" : "Upload pending"}
                              </Button>
                              {isInternal &&
                                (canManage ||
                                  (role === "contractor" && file.visibility === "client_review")) &&
                                version.version_number === file.current_version_number && (
                                  <Input
                                    type="file"
                                    className="max-w-xs"
                                    accept=".pdf,.png,.jpg,.jpeg,.webp,.txt,.csv,.docx,.xlsx,.pptx"
                                    onChange={(e) => {
                                      const nextFile = e.target.files?.[0];
                                      if (nextFile) void uploadNextVersion(file, nextFile);
                                      e.target.value = "";
                                    }}
                                  />
                                )}
                              {review && !isInternal && (
                                <div className="w-full space-y-2 border-t pt-2">
                                  <p className="font-medium">
                                    CH requested approval for version {version.version_number}
                                  </p>
                                  <Textarea
                                    value={reviewComments[review.id] ?? ""}
                                    onChange={(e) =>
                                      setReviewComments((v) => ({
                                        ...v,
                                        [review.id]: e.target.value,
                                      }))
                                    }
                                    placeholder="Optional comments"
                                  />
                                  <label className="flex items-start gap-2">
                                    <input
                                      type="checkbox"
                                      checked={Boolean(approvalAcknowledged[review.id])}
                                      onChange={(e) =>
                                        setApprovalAcknowledged((v) => ({
                                          ...v,
                                          [review.id]: e.target.checked,
                                        }))
                                      }
                                    />
                                    <span>
                                      I understand this approval records my review of this specific
                                      version; it is not an electronic signature or legal
                                      acceptance.
                                    </span>
                                  </label>
                                  <div className="flex gap-2">
                                    <Button
                                      size="sm"
                                      disabled={!approvalAcknowledged[review.id]}
                                      onClick={() =>
                                        mutation.mutate(() =>
                                          db.rpc("delivery_record_client_approval", {
                                            p_review_request_id: review.id,
                                            p_decision: "approved",
                                            p_comments: reviewComments[review.id] || null,
                                            p_disclaimer_acknowledged: true,
                                          }),
                                        )
                                      }
                                    >
                                      Approve version
                                    </Button>
                                    <Button
                                      size="sm"
                                      variant="outline"
                                      disabled={!approvalAcknowledged[review.id]}
                                      onClick={() =>
                                        mutation.mutate(() =>
                                          db.rpc("delivery_record_client_approval", {
                                            p_review_request_id: review.id,
                                            p_decision: "changes_requested",
                                            p_comments: reviewComments[review.id] || null,
                                            p_disclaimer_acknowledged: true,
                                          }),
                                        )
                                      }
                                    >
                                      Request changes
                                    </Button>
                                  </div>
                                </div>
                              )}
                            </div>
                          );
                        })}
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="mt-3 text-sm text-muted-foreground">
                    No documents have been shared.
                  </p>
                )}
                {isInternal && canManage && (
                  <div className="mt-4 border-t pt-4">
                    <p className="text-xs text-muted-foreground">
                      Send the latest client-facing version for formal review. The client will
                      approve or request changes against that exact version.
                    </p>
                    <div className="mt-2 space-y-2">
                      {(data?.files ?? [])
                        .filter(
                          (file: any) =>
                            file.visibility === "client_review" && file.current_version_number > 0,
                        )
                        .map((file: any) => {
                          const latest = fileVersion(file.id)[0];
                          const alreadyRequested =
                            latest &&
                            (data?.reviews ?? []).some((r: any) => r.file_version_id === latest.id);
                          return (
                            <div
                              key={file.id}
                              className="flex flex-wrap items-center justify-between gap-2"
                            >
                              <span className="text-sm">
                                {file.title} · v{file.current_version_number}
                              </span>
                              <Button
                                size="sm"
                                variant="outline"
                                disabled={!latest || Boolean(alreadyRequested)}
                                onClick={() =>
                                  mutation.mutate(() =>
                                    db.rpc("delivery_create_review_request", {
                                      p_project_id: projectId,
                                      p_file_version_id: latest.id,
                                      p_request_message:
                                        "Please review this version and approve or request changes.",
                                    }),
                                  )
                                }
                              >
                                {alreadyRequested ? "Review requested" : "Request approval"}
                              </Button>
                            </div>
                          );
                        })}
                    </div>
                  </div>
                )}
                {isInternal && canManage && (
                  <div className="mt-4 border-t pt-4">
                    <form
                      className="grid gap-2 sm:grid-cols-[1fr_180px_auto]"
                      onSubmit={async (e) => {
                        e.preventDefault();
                        const form = e.currentTarget;
                        const fileInput = form.elements.namedItem(
                          "delivery-file",
                        ) as HTMLInputElement;
                        const file = fileInput.files?.[0];
                        if (!file || !uploadTitle.trim()) return;
                        if (!allowedMime.has(file.type) || file.size > 25 * 1024 * 1024) {
                          toast.error("Choose an allowed document under 25 MB.");
                          return;
                        }
                        try {
                          const { data: created, error } = await db
                            .from("project_files")
                            .insert({
                              project_id: projectId,
                              title: uploadTitle.trim(),
                              visibility: uploadVisibility,
                              created_by: user.id,
                            })
                            .select()
                            .single();
                          if (error) throw error;
                          await registerAndUploadVersion(created, file);
                          setUploadTitle("");
                          form.reset();
                          toast.success("Document uploaded.");
                          refresh();
                        } catch (error) {
                          toast.error(
                            error instanceof Error
                              ? error.message
                              : "Upload failed. Check the delivery storage migration and permissions.",
                          );
                        }
                      }}
                    >
                      <Input
                        value={uploadTitle}
                        onChange={(e) => setUploadTitle(e.target.value)}
                        placeholder="Document title"
                      />
                      <Select
                        value={uploadVisibility}
                        onValueChange={(v) =>
                          setUploadVisibility(v as "client_review" | "owner_prep")
                        }
                      >
                        <SelectTrigger>
                          <SelectValue />
                        </SelectTrigger>
                        <SelectContent>
                          <SelectItem value="client_review">Client-facing</SelectItem>
                          <SelectItem value="owner_prep">Internal only</SelectItem>
                        </SelectContent>
                      </Select>
                      <Input
                        name="delivery-file"
                        type="file"
                        accept=".pdf,.png,.jpg,.jpeg,.webp,.txt,.csv,.docx,.xlsx,.pptx"
                        className="sm:col-span-3"
                      />
                      <Button type="submit" className="sm:col-span-3">
                        <UploadCloud className="mr-2 h-4 w-4" /> Upload document
                      </Button>
                    </form>
                  </div>
                )}
              </section>

              {isChStaff && (
                <section className="border bg-background p-5">
                  <h3 className="font-medium">Internal notes</h3>
                  {data?.notes.map((item: any) => (
                    <div key={item.id} className="mt-3 border-t pt-3">
                      <p className="whitespace-pre-wrap text-sm">{item.body}</p>
                      <p className="mt-1 text-xs text-muted-foreground">
                        {format(new Date(item.created_at), "MMM d, yyyy · h:mm a")}
                      </p>
                    </div>
                  ))}
                  <form
                    className="mt-4 flex gap-2 border-t pt-4"
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!note.trim()) return;
                      mutation.mutate(() =>
                        db
                          .from("project_internal_notes")
                          .insert({ project_id: projectId, author_id: user.id, body: note.trim() }),
                      );
                      setNote("");
                    }}
                  >
                    <Textarea
                      value={note}
                      onChange={(e) => setNote(e.target.value)}
                      placeholder="Internal delivery note — never visible to clients"
                    />
                    <Button type="submit" size="sm">
                      Add note
                    </Button>
                  </form>
                </section>
              )}

              <section className="border bg-background p-5">
                <h3 className="flex items-center gap-2 font-medium">
                  <Wallet className="h-4 w-4" /> Billing
                </h3>
                {data?.billing.length ? (
                  <div className="mt-3 space-y-2">
                    {data.billing.map((item: any) => (
                      <div
                        key={item.id}
                        className="flex items-center justify-between gap-3 border-t py-3"
                      >
                        <span className="text-sm">{item.label}</span>
                        <a
                          href={item.url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="inline-flex items-center gap-1 text-sm underline"
                        >
                          Open payment link <ArrowUpRight className="h-3 w-3" />
                        </a>
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="mt-2 text-sm text-muted-foreground">
                    No active billing links are available.
                  </p>
                )}
                {isInternal && canManage && (
                  <form
                    className="mt-4 grid gap-2 border-t pt-4 sm:grid-cols-[1fr_1fr_auto]"
                    onSubmit={(e) => {
                      e.preventDefault();
                      if (!billingLabel.trim() || !billingUrl.startsWith("https://")) return;
                      mutation.mutate(() =>
                        db.from("project_billing_links").insert({
                          project_id: projectId,
                          label: billingLabel.trim(),
                          url: billingUrl.trim(),
                          created_by: user.id,
                        }),
                      );
                      setBillingLabel("");
                      setBillingUrl("");
                    }}
                  >
                    <Input
                      value={billingLabel}
                      onChange={(e) => setBillingLabel(e.target.value)}
                      placeholder="Invoice or payment label"
                    />
                    <Input
                      value={billingUrl}
                      onChange={(e) => setBillingUrl(e.target.value)}
                      placeholder="https://…"
                    />
                    <Button type="submit">Add link</Button>
                  </form>
                )}
              </section>

              {isChStaff && (
                <section className="border bg-background p-5">
                  <h3 className="flex items-center gap-2 font-medium">
                    <FileCheck2 className="h-4 w-4" /> Delivery activity
                  </h3>
                  {data?.audit.length ? (
                    <div className="mt-3 space-y-2">
                      {data.audit.map((event: any) => (
                        <div
                          key={event.id}
                          className="flex justify-between gap-3 border-t pt-2 text-xs"
                        >
                          <span>{event.action}</span>
                          <span className="shrink-0 text-muted-foreground">
                            {format(new Date(event.created_at), "MMM d · h:mm a")}
                          </span>
                        </div>
                      ))}
                    </div>
                  ) : (
                    <p className="mt-2 text-sm text-muted-foreground">
                      Recorded changes will appear here after the delivery database migration is
                      applied.
                    </p>
                  )}
                </section>
              )}
            </>
          )}
        </main>
      </div>

      {!isChStaff && role === "owner" && ownerOrganizationId && (
        <section className="rounded-xl border p-4">
          <div className="mb-3">
            <h2 className="font-semibold">Manage organization access</h2>
            <p className="text-sm text-muted-foreground">
              Invite people to this organization. Owners can invite client administrators,
              contributors, and billing users; platform privileges remain restricted.
            </p>
          </div>
          <form
            className="grid gap-2 sm:grid-cols-[1fr_190px_auto]"
            onSubmit={async (e) => {
              e.preventDefault();
              if (!memberEmail.trim()) return;
              try {
                const issued = await mutation.mutateAsync(() =>
                  db.rpc("create_organization_invitation", {
                    p_organization_id: ownerOrganizationId,
                    p_email: memberEmail.trim(),
                    p_role: memberRole,
                  }),
                );
                const invitation = Array.isArray(issued) ? issued[0] : issued;
                if (!invitation?.invitation_token)
                  throw new Error("Invitation link could not be created.");
                setInvitationLink(
                  `${window.location.origin}/invite/accept#token=${invitation.invitation_token}`,
                );
                setMemberEmail("");
                toast.success(
                  "Invitation link created. Copy it and send it to the invited person.",
                );
              } catch {
                // The shared mutation handler displays the server error.
              }
            }}
          >
            <Input
              type="email"
              value={memberEmail}
              onChange={(e) => setMemberEmail(e.target.value)}
              placeholder="Email address to invite"
              required
            />
            <Select value={memberRole} onValueChange={(v) => setMemberRole(v as Role)}>
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {["client_admin", "client_contributor", "client_billing"].map((r) => (
                  <SelectItem key={r} value={r}>
                    {r.replaceAll("_", " ")}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            <Button type="submit">Create invitation</Button>
          </form>
          {invitationLink && (
            <div className="mt-3 flex flex-wrap gap-2">
              <Input readOnly value={invitationLink} aria-label="Invitation link" />
              <Button
                type="button"
                variant="outline"
                onClick={async () => {
                  try {
                    await navigator.clipboard.writeText(invitationLink);
                    toast.success("Invitation link copied.");
                  } catch {
                    toast.error("Copy failed. Select and copy the invitation link manually.");
                  }
                }}
              >
                Copy link
              </Button>
            </div>
          )}
        </section>
      )}
    </div>
  );
}
