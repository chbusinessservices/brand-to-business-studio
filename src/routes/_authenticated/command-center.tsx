import { useEffect, useMemo, useState, type FormEvent } from "react";
import { createFileRoute } from "@tanstack/react-router";
import {
  Activity, ArrowLeft, ArrowUpRight, Bot, Check, CheckCircle2, ChevronDown,
  CircleDot, Clock3, Code2, Command, Database, Eye, LayoutDashboard,
  Megaphone, MoreHorizontal, Plus, Radar, ShieldCheck, Sparkles, Target,
  Users, Workflow, X,
} from "lucide-react";
import { loadRouteAccess } from "@/lib/auth/route-access";
import { AccessDenied } from "@/components/site/AccessDenied";
import { Logo } from "@/components/site/Logo";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from "@/components/ui/select";

export const Route = createFileRoute("/_authenticated/command-center")({
  beforeLoad: async ({ context }) => ({
    eligibility: await loadRouteAccess(context.queryClient),
  }),
  head: () => ({
    meta: [
      { title: "CH AI Command Center — CH Business Services" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: function CommandCenterRoute() {
    const { eligibility } = Route.useRouteContext();
    return eligibility.workspace ? <CommandCenter /> : <AccessDenied />;
  },
});

type TaskStatus = "queued" | "in_progress" | "approval" | "completed" | "blocked";
type DepartmentId = "development" | "marketing" | "sales" | "customer-success" | "strategy" | "operations";
type CommandTask = {
  id: string;
  title: string;
  department: DepartmentId;
  status: TaskStatus;
  createdAt: string;
  source: "starter" | "founder";
};

const STORAGE_KEY = "ch-command-center:mvp:v1";

const departments = [
  { id: "development", name: "Development", role: "Websites, apps & integrations", icon: Code2, accent: "bg-sky-100 text-sky-800", model: "Codex / Claude Code" },
  { id: "marketing", name: "Marketing", role: "Content, campaigns & brand", icon: Megaphone, accent: "bg-violet-100 text-violet-800", model: "ChatGPT / Claude" },
  { id: "sales", name: "Sales", role: "Prospecting, pitches & pipeline", icon: Target, accent: "bg-amber-100 text-amber-900", model: "ChatGPT / research" },
  { id: "customer-success", name: "Customer Success", role: "Onboarding, support & retention", icon: Users, accent: "bg-emerald-100 text-emerald-800", model: "ChatGPT" },
  { id: "strategy", name: "Strategy & Growth", role: "Research, offers & expansion", icon: Radar, accent: "bg-orange-100 text-orange-800", model: "ChatGPT / Claude" },
  { id: "operations", name: "Operations", role: "Projects, systems & reporting", icon: Workflow, accent: "bg-slate-200 text-slate-800", model: "Central orchestrator" },
] as const;

const starterTasks: CommandTask[] = [
  { id: "starter-1", title: "Review CH Command Center MVP scope", department: "operations", status: "in_progress", createdAt: "2026-12-27T00:00:00.000Z", source: "starter" },
  { id: "starter-2", title: "Prepare the first weekly CH content plan", department: "marketing", status: "queued", createdAt: "2026-12-27T00:00:00.000Z", source: "starter" },
  { id: "starter-3", title: "Map the next qualified prospect workflow", department: "sales", status: "queued", createdAt: "2026-12-27T00:00:00.000Z", source: "starter" },
];

const statusLabels: Record<TaskStatus, string> = {
  queued: "Queued",
  in_progress: "In progress",
  approval: "Needs approval",
  completed: "Completed",
  blocked: "Blocked",
};

function CommandCenter() {
  const { user } = Route.useRouteContext();
  const [view, setView] = useState<"dashboard" | "office">("dashboard");
  const [tasks, setTasks] = useState<CommandTask[]>(starterTasks);
  const [ready, setReady] = useState(false);
  const [showNewTask, setShowNewTask] = useState(false);
  const [newTitle, setNewTitle] = useState("");
  const [newDepartment, setNewDepartment] = useState<DepartmentId>("operations");
  const [newStatus, setNewStatus] = useState<TaskStatus>("queued");

  useEffect(() => {
    try {
      const stored = window.localStorage.getItem(STORAGE_KEY);
      if (stored) {
        const parsed = JSON.parse(stored) as CommandTask[];
        if (Array.isArray(parsed)) setTasks(parsed);
      }
    } catch {
      // Keep the in-memory starter queue if local storage is unavailable.
    }
    setReady(true);
  }, []);

  useEffect(() => {
    if (!ready) return;
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(tasks));
    } catch {
      // The command center remains usable for this session without local storage.
    }
  }, [ready, tasks]);

  const counts = useMemo(() => ({
    total: tasks.length,
    active: tasks.filter((task) => task.status === "in_progress").length,
    approvals: tasks.filter((task) => task.status === "approval").length,
    completed: tasks.filter((task) => task.status === "completed").length,
  }), [tasks]);

  function addTask(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const title = newTitle.trim();
    if (!title) return;
    setTasks((current) => [{
      id: crypto.randomUUID(),
      title,
      department: newDepartment,
      status: newStatus,
      createdAt: new Date().toISOString(),
      source: "founder",
    }, ...current]);
    setNewTitle("");
    setNewStatus("queued");
    setShowNewTask(false);
  }

  function updateTask(id: string, status: TaskStatus) {
    setTasks((current) => current.map((task) => task.id === id ? { ...task, status } : task));
  }

  function removeTask(id: string) {
    setTasks((current) => current.filter((task) => task.id !== id));
  }

  return (
    <div className="min-h-screen bg-[#f4f2ed] text-[#202321]">
      <header className="sticky top-0 z-30 border-b border-black/10 bg-[#fbfaf7]/95 backdrop-blur">
        <div className="mx-auto flex h-[68px] max-w-[1440px] items-center justify-between gap-4 px-4 sm:px-7">
          <div className="flex items-center gap-4">
            <a href="/workspace" aria-label="Back to CH workspace" className="flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground">
              <ArrowLeft className="h-4 w-4" /> <span className="hidden sm:inline">Workspace</span>
            </a>
            <span className="h-7 w-px bg-black/10" />
            <Logo variant="onLight" height={28} />
            <span className="hidden border-l border-black/10 pl-4 text-[11px] font-medium uppercase tracking-[.18em] text-muted-foreground md:block">AI Command Center</span>
          </div>
          <div className="flex items-center gap-3">
            <span className="hidden items-center gap-2 rounded-full border border-emerald-800/15 bg-emerald-50 px-3 py-1.5 text-xs font-medium text-emerald-900 sm:inline-flex">
              <span className="h-1.5 w-1.5 rounded-full bg-emerald-600" /> Internal workspace
            </span>
            <span className="hidden max-w-36 truncate text-xs text-muted-foreground md:block">{user.email}</span>
            <a href="/dashboard" className="text-xs underline underline-offset-4">Inquiry pipeline</a>
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-[1440px] space-y-7 px-4 py-7 sm:px-7 sm:py-10">
        <section className="flex flex-col justify-between gap-5 lg:flex-row lg:items-end">
          <div>
            <p className="mb-3 flex items-center gap-2 text-[11px] font-semibold uppercase tracking-[.2em] text-[#77786f]">
              <Command className="h-3.5 w-3.5" /> Strategy. Implementation. Growth.
            </p>
            <h1 className="font-display text-4xl font-medium tracking-tight sm:text-5xl">CH AI Command Center</h1>
            <p className="mt-3 max-w-2xl text-sm leading-6 text-[#666a64]">
              Your virtual operating team for building, marketing, selling and delivering CH services.
              Coordinate work from one secure founder workspace.
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <div className="inline-flex rounded-lg border border-black/10 bg-white p-1">
              <button onClick={() => setView("dashboard")} className={`inline-flex items-center gap-2 rounded-md px-3 py-2 text-xs font-medium transition ${view === "dashboard" ? "bg-[#202b27] text-white" : "text-[#656a64] hover:bg-black/5"}`}>
                <LayoutDashboard className="h-3.5 w-3.5" /> Dashboard
              </button>
              <button onClick={() => setView("office")} className={`inline-flex items-center gap-2 rounded-md px-3 py-2 text-xs font-medium transition ${view === "office" ? "bg-[#202b27] text-white" : "text-[#656a64] hover:bg-black/5"}`}>
                <Eye className="h-3.5 w-3.5" /> 3D office
              </button>
            </div>
            <Button onClick={() => setShowNewTask((value) => !value)} className="h-10 gap-2 bg-[#202b27] px-4 text-white hover:bg-[#34443d]">
              <Plus className="h-4 w-4" /> New task
            </Button>
          </div>
        </section>

        <section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <Metric icon={Bot} label="Departments" value="06" note="One coordinated team" />
          <Metric icon={Activity} label="Active tasks" value={String(counts.active).padStart(2, "0")} note={`${counts.total} tasks in the local queue`} />
          <Metric icon={ShieldCheck} label="Founder approvals" value={String(counts.approvals).padStart(2, "0")} note="External actions stay gated" />
          <Metric icon={CheckCircle2} label="Completed" value={String(counts.completed).padStart(2, "0")} note="Tracked in this browser" />
        </section>

        {showNewTask && (
          <section className="rounded-xl border border-black/10 bg-white p-5 shadow-sm">
            <div className="mb-4 flex items-center justify-between">
              <div><h2 className="text-base font-semibold">Create internal task</h2><p className="mt-1 text-xs text-muted-foreground">Add work to the founder-managed queue. No agent or external service is contacted.</p></div>
              <button onClick={() => setShowNewTask(false)} aria-label="Close task form" className="rounded-md p-2 hover:bg-black/5"><X className="h-4 w-4" /></button>
            </div>
            <form onSubmit={addTask} className="grid gap-4 md:grid-cols-[minmax(0,2fr)_1fr_1fr_auto] md:items-end">
              <div className="space-y-2"><Label htmlFor="task-title">Task</Label><Input id="task-title" value={newTitle} onChange={(event) => setNewTitle(event.target.value)} placeholder="e.g. Prepare a CONNECT proposal for a qualified lead" required maxLength={180} /></div>
              <div className="space-y-2"><Label>Department</Label><Select value={newDepartment} onValueChange={(value) => setNewDepartment(value as DepartmentId)}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent>{departments.map((department) => <SelectItem key={department.id} value={department.id}>{department.name}</SelectItem>)}</SelectContent></Select></div>
              <div className="space-y-2"><Label>Initial status</Label><Select value={newStatus} onValueChange={(value) => setNewStatus(value as TaskStatus)}><SelectTrigger><SelectValue /></SelectTrigger><SelectContent><SelectItem value="queued">Queued</SelectItem><SelectItem value="in_progress">In progress</SelectItem><SelectItem value="approval">Needs approval</SelectItem><SelectItem value="blocked">Blocked</SelectItem></SelectContent></Select></div>
              <Button type="submit" className="h-10 bg-[#202b27] text-white hover:bg-[#34443d]">Add task</Button>
            </form>
          </section>
        )}

        {view === "dashboard" ? (
          <div className="grid gap-6 xl:grid-cols-[minmax(0,1.55fr)_minmax(330px,.85fr)]">
            <section className="space-y-4">
              <div className="flex items-end justify-between"><div><p className="text-[10px] font-semibold uppercase tracking-[.2em] text-[#85877e]">01 / Departments</p><h2 className="mt-1 text-xl font-semibold">Your virtual leadership team</h2></div><span className="text-xs text-muted-foreground">6 departments</span></div>
              <div className="grid gap-3 md:grid-cols-2">
                {departments.map((department, index) => {
                  const Icon = department.icon;
                  const departmentTasks = tasks.filter((task) => task.department === department.id);
                  return (
                    <article key={department.id} className="rounded-xl border border-black/10 bg-white p-4 shadow-[0_2px_12px_rgba(20,30,24,.035)]">
                      <div className="flex items-start justify-between gap-3">
                        <span className={`inline-flex h-10 w-10 items-center justify-center rounded-lg ${department.accent}`}><Icon className="h-5 w-5" /></span>
                        <span className="rounded-full bg-[#f4f3ef] px-2.5 py-1 text-[10px] font-medium uppercase tracking-wide text-[#72766f]">Agent {String(index + 1).padStart(2, "0")}</span>
                      </div>
                      <h3 className="mt-4 font-semibold">{department.name}</h3>
                      <p className="mt-1 text-xs text-muted-foreground">{department.role}</p>
                      <div className="mt-4 flex items-center justify-between border-t border-black/5 pt-3">
                        <span className="text-[11px] text-muted-foreground">{department.model}</span>
                        <span className="text-[11px] font-medium">{departmentTasks.length} tasks</span>
                      </div>
                    </article>
                  );
                })}
              </div>
            </section>

            <aside className="space-y-5">
              <section className="rounded-xl border border-black/10 bg-white p-5">
                <div className="flex items-center justify-between"><div><p className="text-[10px] font-semibold uppercase tracking-[.2em] text-[#85877e]">02 / Approval gate</p><h2 className="mt-1 text-lg font-semibold">Founder decisions</h2></div><ShieldCheck className="h-5 w-5 text-[#68796e]" /></div>
                {tasks.filter((task) => task.status === "approval").length === 0 ? (
                  <div className="mt-5 rounded-lg border border-dashed border-black/15 bg-[#faf9f6] p-5 text-center"><CheckCircle2 className="mx-auto h-6 w-6 text-emerald-700" /><p className="mt-2 text-sm font-medium">Approval queue is clear</p><p className="mt-1 text-xs text-muted-foreground">Tasks marked “Needs approval” will appear here.</p></div>
                ) : (
                  <div className="mt-4 space-y-3">{tasks.filter((task) => task.status === "approval").map((task) => <div key={task.id} className="rounded-lg border border-amber-900/15 bg-amber-50/60 p-3"><p className="text-sm font-medium">{task.title}</p><p className="mt-1 text-xs text-muted-foreground">{departments.find((d) => d.id === task.department)?.name}</p><div className="mt-3 flex gap-2"><Button size="sm" onClick={() => updateTask(task.id, "queued")} className="h-8 bg-[#26372f] text-white hover:bg-[#3b5146]"><Check className="mr-1 h-3.5 w-3.5" /> Approve</Button><Button size="sm" variant="outline" onClick={() => updateTask(task.id, "blocked")} className="h-8">Decline</Button></div></div>)}</div>
                )}
              </section>
              <section className="rounded-xl bg-[#202b27] p-5 text-white">
                <div className="flex items-center gap-2 text-[#d7cba8]"><Sparkles className="h-4 w-4" /><p className="text-[10px] font-semibold uppercase tracking-[.2em]">Operating principle</p></div>
                <h2 className="mt-3 text-xl font-medium leading-snug">Autonomous inside. Accountable outside.</h2>
                <p className="mt-2 text-sm leading-6 text-white/65">Agents may research, plan and prepare internal work. You approve prospect contact, client messages, production deployments, purchases and financial commitments.</p>
                <div className="mt-4 flex items-center gap-2 border-t border-white/10 pt-4 text-xs text-white/70"><ShieldCheck className="h-4 w-4 text-[#d7cba8]" /> Founder approval required for external actions</div>
              </section>
            </aside>

            <section className="xl:col-span-2">
              <div className="mb-4 flex items-end justify-between"><div><p className="text-[10px] font-semibold uppercase tracking-[.2em] text-[#85877e]">03 / Work queue</p><h2 className="mt-1 text-xl font-semibold">Team tasks</h2></div><span className="text-xs text-muted-foreground">Saved locally on this device</span></div>
              <TaskQueue tasks={tasks} onStatus={updateTask} onRemove={removeTask} />
            </section>
          </div>
        ) : (
          <OfficeView tasks={tasks} onStatus={updateTask} />
        )}

        <footer className="flex flex-col gap-2 border-t border-black/10 pt-5 text-[11px] text-[#85877e] sm:flex-row sm:items-center sm:justify-between">
          <span>CH BUSINESS SERVICES · INTERNAL SYSTEM · MVP</span>
          <span className="flex items-center gap-2"><Database className="h-3.5 w-3.5" /> Local prototype storage · no external model connected</span>
        </footer>
      </main>
    </div>
  );
}

function Metric({ icon: Icon, label, value, note }: { icon: typeof Bot; label: string; value: string; note: string }) {
  return <div className="rounded-xl border border-black/10 bg-white p-4"><div className="flex items-center justify-between"><span className="text-xs text-muted-foreground">{label}</span><Icon className="h-4 w-4 text-[#7a837b]" /></div><div className="mt-3 text-3xl font-semibold tracking-tight">{value}</div><p className="mt-1 text-[11px] text-muted-foreground">{note}</p></div>;
}

function TaskQueue({ tasks, onStatus, onRemove }: { tasks: CommandTask[]; onStatus: (id: string, status: TaskStatus) => void; onRemove: (id: string) => void }) {
  if (!tasks.length) return <div className="rounded-xl border border-dashed border-black/15 bg-white p-10 text-center text-sm text-muted-foreground">No tasks yet. Create your first internal task to get started.</div>;
  return <div className="overflow-hidden rounded-xl border border-black/10 bg-white">
    <div className="hidden grid-cols-[minmax(0,1.6fr)_1fr_150px_40px] gap-3 border-b border-black/5 bg-[#faf9f6] px-4 py-3 text-[10px] font-semibold uppercase tracking-[.15em] text-[#85877e] sm:grid"><span>Task</span><span>Department</span><span>Status</span><span /></div>
    {tasks.map((task) => <div key={task.id} className="grid gap-2 border-b border-black/5 px-4 py-4 last:border-0 sm:grid-cols-[minmax(0,1.6fr)_1fr_150px_40px] sm:items-center sm:gap-3">
      <div><p className="text-sm font-medium">{task.title}</p><p className="mt-1 text-[10px] text-muted-foreground">{task.source === "starter" ? "Starter item" : "Founder-created"} · {new Date(task.createdAt).toLocaleDateString()}</p></div>
      <span className="text-xs text-muted-foreground">{departments.find((d) => d.id === task.department)?.name}</span>
      <Select value={task.status} onValueChange={(value) => onStatus(task.id, value as TaskStatus)}><SelectTrigger className="h-8 text-xs"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="queued">Queued</SelectItem><SelectItem value="in_progress">In progress</SelectItem><SelectItem value="approval">Needs approval</SelectItem><SelectItem value="completed">Completed</SelectItem><SelectItem value="blocked">Blocked</SelectItem></SelectContent></Select>
      <button onClick={() => onRemove(task.id)} aria-label={`Remove ${task.title}`} className="flex h-8 w-8 items-center justify-center rounded-md text-muted-foreground hover:bg-red-50 hover:text-red-700"><X className="h-4 w-4" /></button>
    </div>)}
  </div>;
}

function OfficeView({ tasks, onStatus }: { tasks: CommandTask[]; onStatus: (id: string, status: TaskStatus) => void }) {
  return <section className="overflow-hidden rounded-2xl border border-[#263b32]/20 bg-[#1d2b25] p-5 text-white sm:p-8">
    <div className="flex flex-col justify-between gap-3 sm:flex-row sm:items-end"><div><p className="text-[10px] font-semibold uppercase tracking-[.22em] text-[#d7cba8]">Virtual headquarters / floor 01</p><h2 className="mt-2 text-2xl font-medium sm:text-3xl">The CH office</h2><p className="mt-2 max-w-xl text-sm text-white/60">A spatial command view of the six departments. This is a visual MVP; live agent runtimes will be connected in a later phase.</p></div><span className="inline-flex w-fit items-center gap-2 rounded-full border border-white/15 px-3 py-1.5 text-[11px] text-white/70"><span className="h-1.5 w-1.5 rounded-full bg-[#d7cba8]" /> 6 work areas</span></div>
    <div className="relative mt-8 overflow-hidden rounded-xl border border-white/10 bg-[#24382f] p-4 sm:p-8" style={{ perspective: "1200px" }}>
      <div className="pointer-events-none absolute inset-0 opacity-20" style={{ backgroundImage: "linear-gradient(rgba(220,220,200,.22) 1px, transparent 1px), linear-gradient(90deg, rgba(220,220,200,.22) 1px, transparent 1px)", backgroundSize: "42px 42px" }} />
      <div className="relative mx-auto grid max-w-5xl grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3" style={{ transform: "rotateX(3deg) rotateY(-2deg)", transformStyle: "preserve-3d" }}>
        {departments.map((department, index) => {
          const Icon = department.icon;
          const departmentTasks = tasks.filter((task) => task.department === department.id);
          const active = departmentTasks.find((task) => task.status === "in_progress") ?? departmentTasks.find((task) => task.status === "queued");
          return <article key={department.id} className="group relative min-h-[178px] rounded-xl border border-white/15 bg-[#31483d] p-4 shadow-[0_14px_28px_rgba(0,0,0,.24)] transition duration-200 hover:-translate-y-1 hover:bg-[#3a5548]" style={{ transform: `translateZ(${index % 2 ? 8 : 0}px)` }}>
            <div className="flex items-start justify-between"><span className="flex h-10 w-10 items-center justify-center rounded-lg bg-white/10 text-[#e2d6b5]"><Icon className="h-5 w-5" /></span><span className="font-mono text-[10px] text-white/40">ROOM 0{index + 1}</span></div>
            <h3 className="mt-4 font-medium">{department.name}</h3><p className="mt-1 text-[11px] text-white/55">{department.role}</p>
            <div className="mt-4 flex items-center justify-between border-t border-white/10 pt-3"><span className="text-[10px] text-white/55">{departmentTasks.length} assigned</span><span className="flex items-center gap-1.5 text-[10px] text-[#d7cba8]"><CircleDot className="h-3 w-3" /> {active ? "Work queued" : "Standby"}</span></div>
          </article>;
        })}
      </div>
      <div className="relative mx-auto mt-5 flex max-w-5xl items-center justify-between rounded-lg border border-dashed border-white/20 bg-black/10 px-4 py-3 text-[10px] text-white/50"><span className="flex items-center gap-2"><Command className="h-3.5 w-3.5" /> FOUNDER / CEO OFFICE</span><span>STRATEGY · APPROVALS · DIRECTION</span></div>
    </div>
    <div className="mt-6 grid gap-3 lg:grid-cols-2">
      <div className="rounded-xl border border-white/10 bg-white/5 p-4"><p className="text-[10px] font-semibold uppercase tracking-[.18em] text-[#d7cba8]">Work in the building</p><div className="mt-3 space-y-2">{tasks.slice(0, 4).map((task) => <div key={task.id} className="flex items-center justify-between gap-3 rounded-lg bg-black/10 px-3 py-2"><div className="min-w-0"><p className="truncate text-xs">{task.title}</p><p className="mt-1 text-[10px] text-white/45">{departments.find((d) => d.id === task.department)?.name}</p></div><span className="shrink-0 text-[10px] text-[#d7cba8]">{statusLabels[task.status]}</span></div>)}</div></div>
      <div className="rounded-xl border border-white/10 bg-white/5 p-4"><p className="text-[10px] font-semibold uppercase tracking-[.18em] text-[#d7cba8]">Founder controls</p><p className="mt-3 text-sm leading-6 text-white/70">Internal planning and task organization can happen here. Prospect outreach, client communication, deployments and spending remain approval-gated.</p><div className="mt-4 flex flex-wrap gap-2"><span className="rounded-full bg-white/10 px-3 py-1.5 text-[10px]">No paid API usage</span><span className="rounded-full bg-white/10 px-3 py-1.5 text-[10px]">No external actions</span><span className="rounded-full bg-white/10 px-3 py-1.5 text-[10px]">Founder controlled</span></div></div>
    </div>
  </section>;
}
