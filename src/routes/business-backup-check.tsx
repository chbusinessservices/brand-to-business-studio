import { useMemo, useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { CheckCircle2, Loader2 } from "lucide-react";
import { PageIntro, PageShell, pageHead } from "@/components/site/PageShell";
import { submitBackupAssessment } from "@/lib/backup-assessment.functions";
import { DIRECT_CONTACT, SITE } from "@/lib/site";
import { cn } from "@/lib/utils";

export const Route = createFileRoute("/business-backup-check")({
  head: () =>
    pageHead(
      "/business-backup-check/",
      "Business Backup Check",
      "A practical 10-area self-assessment to identify where your business foundation may need attention.",
    ),
  component: BusinessBackupCheck,
});

const QUESTIONS = [
  {
    area: "Brand & Positioning",
    question:
      "Can the right customer quickly understand what you offer, who it is for, and why they should choose you?",
    recommendation: "Brand Strategy",
    division: "BUILD",
  },
  {
    area: "Website & Digital Presence",
    question:
      "Does your website clearly explain your offer and make the next step obvious on mobile and desktop?",
    recommendation: "Website Development",
    division: "BUILD",
  },
  {
    area: "Online Visibility",
    question:
      "Can potential customers find your business through relevant local or online searches?",
    recommendation: "Local SEO",
    division: "CONNECT",
  },
  {
    area: "Lead Capture",
    question: "Do you have a reliable way to capture, organize, and respond to new inquiries?",
    recommendation: "CRM Setup",
    division: "CONNECT",
  },
  {
    area: "Lead Follow-up",
    question: "Does every new inquiry receive a timely, consistent follow-up until it is resolved?",
    recommendation: "Lead Conversion System",
    division: "CONNECT",
  },
  {
    area: "Sales & Conversion",
    question:
      "Do you have a clear, repeatable process for qualifying prospects, presenting offers, and closing work?",
    recommendation: "Sales Process Assessment",
    division: "CONNECT",
  },
  {
    area: "Operations & Workflow",
    question:
      "Are recurring tasks, responsibilities, and handoffs documented well enough for work to continue consistently?",
    recommendation: "Operations Audit",
    division: "GROW",
  },
  {
    area: "Documentation & Organization",
    question:
      "Can you quickly find current business records, agreements, procedures, and customer information?",
    recommendation: "SOP Development",
    division: "GROW",
  },
  {
    area: "Technology & Automation",
    question: "Are your tools connected sensibly, with repetitive admin reduced where practical?",
    recommendation: "AI Workflow Automation",
    division: "CONNECT / GROW",
  },
  {
    area: "Customer Retention & Growth",
    question:
      "Do you have a deliberate process to retain customers, earn referrals, and identify growth opportunities?",
    recommendation: "Business Growth Roadmap",
    division: "GROW",
  },
] as const;
const SCALE = [
  { value: 1, label: "Not in place" },
  { value: 2, label: "Early stage" },
  { value: 3, label: "Partly in place" },
  { value: 4, label: "Mostly in place" },
  { value: 5, label: "Consistently in place" },
] as const;
type Lead = { name: string; email: string; businessName: string; website: string };

function scoreBand(score: number) {
  if (score <= 20)
    return {
      title: "Foundation needs attention",
      note: "Several core business foundations may need clearer structure and ownership.",
    };
  if (score <= 30)
    return {
      title: "Developing foundation",
      note: "Some useful systems are in place; a few important gaps may be creating friction.",
    };
  if (score <= 40)
    return {
      title: "Established foundation",
      note: "Your foundations appear to be taking shape. Focus on consistency and the weakest areas.",
    };
  return {
    title: "Strong business foundation",
    note: "Your responses suggest a strong foundation. Look for opportunities to improve resilience and scale.",
  };
}

function BusinessBackupCheck() {
  const [answers, setAnswers] = useState<Record<number, number>>({});
  const [lead, setLead] = useState<Lead>({ name: "", email: "", businessName: "", website: "" });
  const [consent, setConsent] = useState(false);
  const [company, setCompany] = useState("");
  const [startedAt] = useState(() => Date.now());
  const [submitting, setSubmitting] = useState(false);
  const [submitted, setSubmitted] = useState(false);
  const [error, setError] = useState("");
  const [showResults, setShowResults] = useState(false);
  const answered = Object.keys(answers).length;
  const complete = answered === QUESTIONS.length;
  const score = useMemo(
    () => Object.values(answers).reduce((sum, value) => sum + value, 0),
    [answers],
  );
  const band = scoreBand(score);
  const gaps = QUESTIONS.map((q, index) => ({ ...q, score: answers[index] ?? 0 })).filter(
    (q) => q.score > 0 && q.score <= 3,
  );

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!complete || !consent || submitting) return;
    setSubmitting(true);
    setError("");
    try {
      const result = await submitBackupAssessment({
        data: {
          ...lead,
          answers: QUESTIONS.map((q, index) => ({
            area: q.area,
            question: q.question,
            score: answers[index],
          })),
          score,
          consent: true,
          company,
          elapsedMs: Date.now() - startedAt,
        },
      });
      if (result.ok) setSubmitted(true);
      else setError(result.message);
    } catch {
      setError("We couldn't submit your assessment. Please check your details and try again.");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <PageShell>
      <PageIntro
        eyebrow="Free business self-assessment · 10 areas"
        title="How strong is the business behind your brand?"
        lead={
          SITE.intakeFormsEnabled
            ? "Rate ten areas honestly to receive a score, identify possible gaps, and optionally send your results to CH Business Services."
            : DIRECT_CONTACT.assessmentIntro
        }
      />
      <section className="border-b">
        <div className="mx-auto max-w-5xl px-5 py-8 md:px-10">
          <div className="flex justify-between gap-4 text-sm">
            <span className="font-medium">Your progress</span>
            <span className="tabular-nums text-muted-foreground">{answered} of 10 completed</span>
          </div>
          <div
            className="mt-3 h-2 bg-muted"
            role="progressbar"
            aria-valuemin={0}
            aria-valuemax={10}
            aria-valuenow={answered}
            aria-label="Assessment progress"
          >
            <div
              className="h-full bg-foreground transition-all"
              style={{ width: `${answered * 10}%` }}
            />
          </div>
        </div>
      </section>
      <section className="border-b">
        <ol className="mx-auto max-w-5xl px-5 py-4 md:px-10">
          {QUESTIONS.map((item, index) => (
            <li key={item.area} className="border-b py-8 last:border-b-0">
              <fieldset>
                <legend className="w-full">
                  <span className="eyebrow text-muted-foreground">
                    {String(index + 1).padStart(2, "0")} · {item.area}
                  </span>
                  <span className="mt-3 block text-lg font-medium leading-relaxed">
                    {item.question}
                  </span>
                </legend>
                <div className="mt-5 grid grid-cols-1 gap-2 sm:grid-cols-5">
                  {SCALE.map((choice) => (
                    <label
                      key={choice.value}
                      className={cn(
                        "flex cursor-pointer items-center gap-3 border p-3 text-sm transition-colors sm:flex-col sm:items-start has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-ring",
                        answers[index] === choice.value
                          ? "border-foreground bg-muted"
                          : "hover:border-foreground",
                      )}
                    >
                      <input
                        className="accent-foreground"
                        type="radio"
                        name={`question-${index}`}
                        value={choice.value}
                        checked={answers[index] === choice.value}
                        onChange={() =>
                          setAnswers((current) => ({ ...current, [index]: choice.value }))
                        }
                      />
                      <span className="font-medium tabular-nums">{choice.value}/5</span>
                      <span className="text-muted-foreground">{choice.label}</span>
                    </label>
                  ))}
                </div>
              </fieldset>
            </li>
          ))}
        </ol>
      </section>
      <section className="border-b bg-muted" aria-live="polite">
        <div className="mx-auto max-w-5xl px-5 py-12 md:px-10">
          <p className="eyebrow text-muted-foreground">Your results</p>
          {!complete ? (
            <>
              <h2 className="display mt-3 text-3xl">Your score will appear here</h2>
              <p className="mt-3 text-muted-foreground">
                Complete all 10 areas to see your result and recommended starting points.
              </p>
            </>
          ) : (
            <>
              <div className="mt-3 flex flex-col gap-2 sm:flex-row sm:items-end sm:justify-between">
                <div>
                  <h2 className="display text-4xl">
                    {score} <span className="text-2xl text-muted-foreground">/ 50</span>
                  </h2>
                  <p className="mt-2 text-xl font-medium">{band.title}</p>
                </div>
                <p className="max-w-xl text-sm leading-relaxed text-muted-foreground">
                  {band.note}
                </p>
              </div>
              <div className="mt-7 grid gap-2 sm:grid-cols-4">
                {[
                  ["10–20", "Foundation needs attention"],
                  ["21–30", "Developing foundation"],
                  ["31–40", "Established foundation"],
                  ["41–50", "Strong business foundation"],
                ].map(([range, label]) => (
                  <div
                    key={range}
                    className={cn(
                      "border p-3",
                      (range === "10–20" && score <= 20) ||
                        (range === "21–30" && score >= 21 && score <= 30) ||
                        (range === "31–40" && score >= 31 && score <= 40) ||
                        (range === "41–50" && score >= 41)
                        ? "border-foreground bg-background"
                        : "border-border/60 opacity-60",
                    )}
                  >
                    <p className="text-xs tabular-nums text-muted-foreground">{range}</p>
                    <p className="mt-1 text-sm font-medium">{label}</p>
                  </div>
                ))}
              </div>
              <h3 className="mt-10 text-lg font-medium">Areas to consider first</h3>
              {gaps.length ? (
                <ul className="mt-4 grid gap-3 sm:grid-cols-2">
                  {gaps.map((gap) => (
                    <li key={gap.area} className="border bg-background p-4">
                      <p className="eyebrow text-muted-foreground">
                        {gap.division} · {gap.score}/5
                      </p>
                      <p className="mt-2 font-medium">{gap.area}</p>
                      <p className="mt-1 text-sm text-muted-foreground">
                        Potential starting point: {gap.recommendation}
                      </p>
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="mt-3 text-muted-foreground">
                  No areas scored 3 or below. Consider reviewing your 4-rated areas for consistency.
                </p>
              )}
              <p className="mt-8 max-w-3xl text-xs leading-relaxed text-muted-foreground">
                This score is based only on your answers. It is a self-reflection tool, not a
                professional audit, independently verified assessment, or guarantee of business
                performance.
              </p>
              {SITE.intakeFormsEnabled ? (
                <button
                  type="button"
                  className="mt-7 border border-foreground px-5 py-3 text-sm font-medium hover:bg-background"
                  onClick={() => setShowResults(true)}
                >
                  Send my results to CH
                </button>
              ) : (
                <div className="mt-7">
                  <p className="max-w-xl text-sm leading-relaxed text-muted-foreground">
                    {DIRECT_CONTACT.assessmentFollowUp}
                  </p>
                  <a
                    href="/contact"
                    className="mt-3 inline-flex border border-foreground px-5 py-3 text-sm font-medium hover:bg-background"
                  >
                    Contact CH about my results
                  </a>
                </div>
              )}
            </>
          )}
        </div>
      </section>
      {SITE.intakeFormsEnabled && complete && showResults && (
        <section className="border-b">
          <div className="mx-auto max-w-3xl px-5 py-12 md:px-10">
            {submitted ? (
              <div className="border bg-muted p-6" role="status">
                <CheckCircle2 className="h-6 w-6" aria-hidden />
                <h2 className="mt-4 text-2xl font-medium">Your assessment has been received.</h2>
                <p className="mt-2 text-muted-foreground">
                  Thank you. CH Business Services can review your responses and follow up using the
                  contact details you provided.
                </p>
              </div>
            ) : (
              <>
                <h2 className="display text-3xl">Receive a follow-up from CH</h2>
                <p className="mt-3 text-muted-foreground">
                  Your score and answers will be included with your inquiry so the conversation can
                  start with the areas you identified.
                </p>
                <form className="mt-8 space-y-5" onSubmit={submit}>
                  <div className="grid gap-5 sm:grid-cols-2">
                    <label className="grid gap-2 text-sm font-medium">
                      Your name
                      <input
                        required
                        minLength={2}
                        maxLength={100}
                        autoComplete="name"
                        className="h-12 border bg-background px-3 font-normal"
                        value={lead.name}
                        onChange={(e) => setLead((v) => ({ ...v, name: e.target.value }))}
                      />
                    </label>
                    <label className="grid gap-2 text-sm font-medium">
                      Email address
                      <input
                        required
                        type="email"
                        maxLength={255}
                        autoComplete="email"
                        className="h-12 border bg-background px-3 font-normal"
                        value={lead.email}
                        onChange={(e) => setLead((v) => ({ ...v, email: e.target.value }))}
                      />
                    </label>
                  </div>
                  <label className="grid gap-2 text-sm font-medium">
                    Business name
                    <input
                      required
                      maxLength={150}
                      autoComplete="organization"
                      className="h-12 border bg-background px-3 font-normal"
                      value={lead.businessName}
                      onChange={(e) => setLead((v) => ({ ...v, businessName: e.target.value }))}
                    />
                  </label>
                  <label className="grid gap-2 text-sm font-medium">
                    Website <span className="font-normal text-muted-foreground">(optional)</span>
                    <input
                      maxLength={255}
                      autoComplete="url"
                      placeholder="yourbusiness.com"
                      className="h-12 border bg-background px-3 font-normal"
                      value={lead.website}
                      onChange={(e) => setLead((v) => ({ ...v, website: e.target.value }))}
                    />
                  </label>
                  <label className="flex items-start gap-3 text-sm leading-relaxed">
                    <input
                      type="checkbox"
                      required
                      checked={consent}
                      onChange={(e) => setConsent(e.target.checked)}
                      className="mt-1 accent-foreground"
                    />
                    <span>
                      I agree that CH Business Services may receive and use these details and my
                      assessment responses to review this request and contact me about it. See the{" "}
                      <a href="/privacy" className="underline">
                        Privacy Information
                      </a>
                      . This is not consent to unrelated marketing.
                    </span>
                  </label>
                  <label className="sr-only" aria-hidden="true">
                    Company
                    <input
                      tabIndex={-1}
                      autoComplete="off"
                      value={company}
                      onChange={(e) => setCompany(e.target.value)}
                    />
                  </label>
                  {error && (
                    <p role="alert" className="text-sm text-destructive">
                      {error}
                    </p>
                  )}
                  <button
                    type="submit"
                    disabled={!consent || submitting}
                    className="inline-flex h-12 items-center justify-center gap-2 bg-foreground px-6 text-sm font-medium text-background disabled:opacity-50"
                  >
                    {submitting && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
                    {submitting ? "Sending…" : "Submit assessment"}
                  </button>
                </form>
              </>
            )}
          </div>
        </section>
      )}
    </PageShell>
  );
}
