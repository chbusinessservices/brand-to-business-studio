import { useState, type ReactNode } from "react";
import { createFileRoute } from "@tanstack/react-router";
import {
  Activity,
  ArrowLeft,
  BadgeCheck,
  CalendarDays,
  ChartNoAxesCombined,
  ClipboardCheck,
  FileText,
  LockKeyhole,
  Megaphone,
  Package,
  Repeat2,
  ShieldCheck,
  ShoppingBag,
  Store,
  Users,
} from "lucide-react";
import { loadRouteAccess } from "@/lib/auth/route-access";
import { AccessDenied } from "@/components/site/AccessDenied";
import { Logo } from "@/components/site/Logo";

export const Route = createFileRoute("/_authenticated/organic-beauty")({
  beforeLoad: async ({ context }) => ({
    eligibility: await loadRouteAccess(context.queryClient),
  }),
  head: () => ({
    meta: [
      { title: "Organic Beauty Commercial Command Center — CH Business Services" },
      { name: "robots", content: "noindex, nofollow" },
    ],
  }),
  component: function OrganicBeautyRoute() {
    const { eligibility } = Route.useRouteContext();
    return eligibility.workspace ? <OrganicBeautyCommandCenter /> : <AccessDenied />;
  },
});

const docsBase =
  "https://github.com/chbusinessservices/brand-to-business-studio/blob/feat/organic-beauty-commercial-command-center/docs/organic-beauty/";

const modules = [
  ["01", "10% product-sales agreement", "Draft for review", "Proposed commission terms, attribution, protected accounts and payment mechanics.", FileText, "01-10-percent-product-sales-agreement.md"],
  ["02", "Client onboarding", "Prepared", "Business, product, inventory, Shopify, salon, channel and approval checklist.", ClipboardCheck, "02-client-onboarding.md"],
  ["03", "Inventory profitability", "Inputs pending", "SKU gross margin, contribution, break-even, reorder and commission formulas.", Package, "03-inventory-profitability-model.md"],
  ["04", "Shopify audit", "Access blocked", "Storefront, PDP, checkout, SEO, accessibility, analytics and operations audit register.", ShoppingBag, "04-shopify-audit.md"],
  ["05", "Three sales offers", "Concepts prepared", "Everyday Hair Ritual, salon + home-care experience, and replenishment.", BadgeCheck, "05-three-sales-offers.md"],
  ["06", "30-day organic calendar", "Draft for approval", "Education, product, founder-story and salon-interest content plan.", CalendarDays, "06-30-day-organic-marketing-calendar.md"],
  ["07", "Salon waitlist", "Specification only", "Minimum-data fields, separate consent, confirmation and launch workflow.", Users, "07-salon-waitlist.md"],
  ["08", "Amazon + TikTok readiness", "Evidence pending", "Seller, product, compliance, listing, fulfillment and channel economics.", Store, "08-amazon-tiktok-readiness.md"],
  ["09", "Wholesale pipeline", "No outreach", "Account segments, qualification, stages, CRM fields and guardrails.", Activity, "09-wholesale-pipeline.md"],
  ["10", "Recurring revenue", "Strategy prepared", "Replenishment reminders first; subscriptions/memberships after validation.", Repeat2, "10-recurring-revenue-strategy.md"],
  ["11", "Commission reporting", "Template prepared", "Collected-net-sales basis, attribution, monthly close and correction controls.", ChartNoAxesCombined, "11-commission-reporting.md"],
  ["12", "Commercial KPI dashboard", "Definitions prepared", "Commerce, margin, organic demand, salon, wholesale and repeat metrics.", ChartNoAxesCombined, "12-commercial-kpi-dashboard.md"],
  ["13", "US channel expansion strategy", "Roadmap prepared", "DTC + wholesale channel ranking, economics, onboarding checklists and 90-day plan.", Megaphone, "13-sales-channel-expansion-strategy.md"],
] as const;

const money = (value: number) =>
  new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" }).format(value);

function OrganicBeautyCommandCenter() {
  const [price, setPrice] = useState(0);
  const [discount, setDiscount] = useState(0);
  const [unitCost, setUnitCost] = useState(0);
  const [fulfillment, setFulfillment] = useState(0);
  const [refundRate, setRefundRate] = useState(0);
  const [channelFee, setChannelFee] = useState(0);

  const netBase = Math.max(0, price - discount) * (1 - Math.min(100, Math.max(0, refundRate)) / 100);
  const commission = netBase * 0.1;
  const fees = netBase * (Math.max(0, channelFee) / 100);
  const contribution = netBase - unitCost - fulfillment - fees - commission;
  const contributionMargin = netBase > 0 ? (contribution / netBase) * 100 : 0;

  function loadExample() {
    setPrice(24.99);
    setDiscount(0);
    setUnitCost(7.5);
    setFulfillment(3);
    setRefundRate(2);
    setChannelFee(3);
  }

  return (
    <div className="min-h-screen bg-[#f4f2ed] text-[#202321]">
      <header className="sticky top-0 z-30 border-b border-black/10 bg-[#fbfaf7]/95 backdrop-blur">
        <div className="mx-auto flex h-[68px] max-w-[1440px] items-center justify-between gap-4 px-4 sm:px-7">
          <div className="flex items-center gap-4">
            <a href="/workspace" className="flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground">
              <ArrowLeft className="h-4 w-4" /> <span className="hidden sm:inline">Workspace</span>
            </a>
            <span className="h-7 w-px bg-black/10" />
            <Logo variant="onLight" height={28} />
            <span className="hidden border-l border-black/10 pl-4 text-[11px] font-medium uppercase tracking-[.18em] text-muted-foreground md:block">
              Commercial Command Center
            </span>
          </div>
          <div className="flex items-center gap-3">
            <span className="inline-flex items-center gap-2 rounded-full border border-emerald-800/15 bg-emerald-50 px-3 py-1.5 text-xs font-medium text-emerald-900">
              <span className="h-1.5 w-1.5 rounded-full bg-emerald-600" /> Internal only
            </span>
            <a href="/command-center" className="hidden text-xs underline underline-offset-4 sm:inline">CH AI Command Center</a>
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-[1440px] space-y-8 px-4 py-7 sm:px-7 sm:py-10">
        <section className="flex flex-col justify-between gap-5 lg:flex-row lg:items-end">
          <div>
            <p className="mb-3 text-[11px] font-semibold uppercase tracking-[.2em] text-[#77786f]">BUILD · CONNECT · GROW</p>
            <h1 className="font-display text-4xl font-medium tracking-tight sm:text-5xl">Organic Beauty</h1>
            <p className="mt-3 max-w-3xl text-sm leading-6 text-[#666a64]">
              Commercial operating workspace for product revenue, Shopify, organic demand, salon launch,
              marketplaces, wholesale and recurring customer value.
            </p>
          </div>
          <a href="https://organicbeautico.com" target="_blank" rel="noreferrer" className="inline-flex h-10 items-center justify-center rounded-lg border border-black/15 bg-white px-4 text-sm font-medium hover:bg-black/5">
            Visit client website
          </a>
        </section>

        <section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <Metric label="Operational deliverables" value="13" note="Prepared in the working branch" />
          <Metric label="Proposed product commission" value="10%" note="Draft only — not signed" />
          <Metric label="Sales model" value="DTC + B2B" note="US territory · low-cost approach" />
          <Metric label="Incremental spend" value="$0" note="No paid tools or campaigns added" />
        </section>

        <section className="grid gap-4 xl:grid-cols-[1.4fr_1fr]">
          <div className="rounded-2xl border border-black/10 bg-white p-5 shadow-sm sm:p-6">
            <div className="flex items-center gap-2 text-sm font-semibold"><ShieldCheck className="h-4 w-4 text-emerald-800" /> Operating guardrails</div>
            <p className="mt-3 text-sm leading-6 text-[#626760]">
              Internal preparation only. No client tenant duplication, synthetic user creation, production data changes,
              Shopify edits, marketplace submissions, external outreach, signing, publishing or spending.
            </p>
            <div className="mt-4 flex flex-wrap gap-2">
              <Tag>Existing client identity preserved</Tag>
              <Tag>Staging isolation unresolved</Tag>
              <Tag>Founder approval required</Tag>
            </div>
          </div>
          <div className="rounded-2xl border border-amber-900/15 bg-[#fffaf0] p-5 shadow-sm sm:p-6">
            <div className="flex items-center gap-2 text-sm font-semibold text-amber-950"><LockKeyhole className="h-4 w-4" /> Staging data gate</div>
            <p className="mt-3 text-sm leading-6 text-amber-950/75">
              Organic Beauty Co. exists in production, but is absent from the active Asset 6 staging database.
              Client-specific persistence and portal testing remain disabled until an approved staging mapping exists.
            </p>
          </div>
        </section>

        <section>
          <div className="mb-4 flex items-end justify-between gap-4">
            <div>
              <p className="text-[11px] font-semibold uppercase tracking-[.18em] text-[#77786f]">Workstreams</p>
              <h2 className="mt-1 text-2xl font-medium">13 operational deliverables</h2>
            </div>
            <span className="hidden text-xs text-[#77786f] sm:inline">Open each working document</span>
          </div>
          <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
            {modules.map(([number, title, status, description, Icon, file]) => (
              <a key={number} href={docsBase + file} target="_blank" rel="noreferrer" className="group rounded-xl border border-black/10 bg-white p-5 shadow-sm transition hover:-translate-y-0.5 hover:border-black/25 hover:shadow-md">
                <div className="flex items-start justify-between gap-3">
                  <div className="flex h-10 w-10 items-center justify-center rounded-lg bg-[#edf0eb] text-[#33423a]"><Icon className="h-5 w-5" /></div>
                  <span className="text-[11px] font-semibold uppercase tracking-[.12em] text-[#888b83]">{number}</span>
                </div>
                <h3 className="mt-4 text-base font-semibold">{title}</h3>
                <p className="mt-2 min-h-12 text-sm leading-5 text-[#6b7069]">{description}</p>
                <div className="mt-4 flex items-center justify-between border-t border-black/5 pt-3">
                  <span className="text-xs font-medium text-[#555d55]">{status}</span>
                  <span className="text-xs font-semibold text-[#33423a] group-hover:underline">Open document ↗</span>
                </div>
              </a>
            ))}
          </div>
        </section>

        <section className="rounded-2xl border border-black/10 bg-white p-5 shadow-sm sm:p-6">
          <div className="flex flex-col justify-between gap-3 sm:flex-row sm:items-end">
            <div>
              <p className="text-[11px] font-semibold uppercase tracking-[.18em] text-[#77786f]">Interactive planning tool</p>
              <h2 className="mt-1 text-2xl font-medium">SKU contribution calculator</h2>
              <p className="mt-2 max-w-3xl text-sm leading-6 text-[#6b7069]">
                Estimate contribution after product cost, fulfillment, channel fees and proposed 10% commission.
                This is a planning model, not an actual inventory or sales report.
              </p>
            </div>
            <button onClick={loadExample} className="h-9 rounded-lg border border-black/15 px-3 text-xs font-semibold hover:bg-black/5">Load synthetic example</button>
          </div>
          <div className="mt-5 grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            <NumberField label="Selling price ($)" value={price} onChange={setPrice} />
            <NumberField label="Approved discount ($)" value={discount} onChange={setDiscount} />
            <NumberField label="Landed unit cost ($)" value={unitCost} onChange={setUnitCost} />
            <NumberField label="Packaging + fulfillment ($)" value={fulfillment} onChange={setFulfillment} />
            <NumberField label="Refund reserve (%)" value={refundRate} onChange={setRefundRate} />
            <NumberField label="Channel / payment fee (%)" value={channelFee} onChange={setChannelFee} />
          </div>
          <div className="mt-5 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <Result label="Estimated collected base" value={money(netBase)} />
            <Result label="Proposed CH commission" value={money(commission)} />
            <Result label="Estimated contribution" value={money(contribution)} />
            <Result label="Contribution margin" value={`${contributionMargin.toFixed(1)}%`} />
          </div>
          <p className="mt-3 text-xs leading-5 text-[#77786f]">
            Actual commission reporting must use cash actually collected and documented deductions. A refund reserve is
            for planning only. Taxes and separately stated freight are not included. Example inputs are synthetic.
          </p>
        </section>

        <section className="grid gap-4 lg:grid-cols-3">
          <Gate title="Client and contract" body="Confirm legal entity, approver, product facts, account attribution and signed commission terms." />
          <Gate title="Store and channels" body="Obtain authorized read-only Shopify and marketplace access; verify compliance, stock, fulfillment and unit economics." />
          <Gate title="Launch and communications" body="Approve pricing, claims, consent, content, waitlist and outreach individually before external action." />
        </section>

        <footer className="border-t border-black/10 pt-5 text-xs leading-5 text-[#77786f]">
          CH Business Services · Strategy. Implementation. Growth. · Internal preparation workspace · No external action performed.
        </footer>
      </main>
    </div>
  );
}

function Metric({ label, value, note }: { label: string; value: string; note: string }) {
  return <div className="rounded-xl border border-black/10 bg-white p-5 shadow-sm"><p className="text-xs text-[#77786f]">{label}</p><p className="mt-2 text-3xl font-semibold tracking-tight">{value}</p><p className="mt-2 text-xs text-[#77786f]">{note}</p></div>;
}

function Tag({ children }: { children: ReactNode }) {
  return <span className="rounded-full border border-black/10 bg-[#f7f7f3] px-3 py-1 text-[11px] font-medium text-[#586158]">{children}</span>;
}

function NumberField({ label, value, onChange }: { label: string; value: number; onChange: (value: number) => void }) {
  return (
    <label className="space-y-1.5 text-xs font-medium text-[#555d55]">
      {label}
      <input type="number" min="0" step="0.01" value={value}
        onChange={(event) => onChange(Math.max(0, Number(event.target.value) || 0))}
        className="h-10 w-full rounded-lg border border-black/15 bg-[#fcfcfa] px-3 text-sm text-[#202321] outline-none focus:border-[#53665a]" />
    </label>
  );
}

function Result({ label, value }: { label: string; value: string }) {
  return <div className="rounded-xl bg-[#f3f5f1] p-4"><p className="text-xs text-[#6b7069]">{label}</p><p className="mt-2 text-xl font-semibold text-[#28352d]">{value}</p></div>;
}

function Gate({ title, body }: { title: string; body: string }) {
  return <div className="rounded-xl border border-black/10 bg-white p-5"><div className="flex items-center gap-2 text-sm font-semibold"><ShieldCheck className="h-4 w-4 text-[#53665a]" /> {title}</div><p className="mt-2 text-sm leading-6 text-[#6b7069]">{body}</p></div>;
}
