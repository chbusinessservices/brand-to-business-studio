import { createFileRoute } from "@tanstack/react-router";
import { ArrowRight } from "lucide-react";
import { Header } from "@/components/site/Header";
import { Footer } from "@/components/site/Footer";
import { pageHead } from "@/components/site/PageShell";
import { CATALOG_PACKAGES, MONTHLY_PLANS, PAYMENT_TERMS, SERVICE_CATALOG } from "@/lib/catalog";

export const Route = createFileRoute("/services/")({
  head: () =>
    pageHead(
      "/services",
      "Services & Pricing",
      "Explore CH Business Services BUILD, CONNECT, and GROW services, starting prices, packages, and monthly plans.",
    ),
  component: ServicesIndexPage,
});

const divisions = [
  {
    key: "BUILD",
    title: "Build the foundation",
    intro:
      "Clarify the business, strengthen the brand, and create the core digital and business assets.",
  },
  {
    key: "CONNECT",
    title: "Connect with customers",
    intro:
      "Improve visibility, capture inquiries, organize follow-up, and create more consistent customer journeys.",
  },
  {
    key: "GROW",
    title: "Grow with structure",
    intro: "Improve operations, develop opportunities, and support deliberate business growth.",
  },
] as const;

function ServicesIndexPage() {
  return (
    <>
      <Header />
      <main className="mx-auto max-w-7xl px-5 py-14 md:px-10 md:py-20">
        <header className="max-w-3xl">
          <p className="eyebrow text-muted-foreground">Official service catalog</p>
          <h1 className="display mt-4 text-[clamp(2.5rem,6vw,5rem)]">Build. Connect. Grow.</h1>
          <p className="mt-6 text-lg leading-relaxed text-muted-foreground">
            Practical business strategy, digital implementation, and business development—organized
            around the work your business needs next.
          </p>
          <p className="mt-4 text-sm text-muted-foreground">
            Starting prices are shown in USD. Final pricing depends on scope, complexity, timelines,
            and agreed responsibilities.
          </p>
          <p className="mt-5 text-sm"><a href="/service-catalog/" className="underline underline-offset-4">Browse individual service details <span aria-hidden="true">→</span></a></p>
        </header>

        <div className="mt-14 space-y-16">
          {divisions.map((division) => (
            <section key={division.key} className="border-t pt-8">
              <div className="grid gap-4 md:grid-cols-12">
                <div className="md:col-span-4">
                  <p className="eyebrow text-muted-foreground">{division.key}</p>
                  <h2 className="display mt-3 text-3xl">{division.title}</h2>
                </div>
                <p className="max-w-2xl leading-relaxed text-muted-foreground md:col-span-6 md:col-start-7">
                  {division.intro}
                </p>
              </div>
              <ul className="mt-8 grid gap-3 md:grid-cols-2">
                {SERVICE_CATALOG[division.key].map((item) => (
                  <li
                    key={item.name}
                    className="flex flex-col justify-between gap-5 border p-5 md:p-6"
                  >
                    <div>
                      <h3 className="text-lg font-medium">{item.name}</h3>
                      <p className="mt-2 text-sm leading-relaxed text-muted-foreground">
                        {item.description}
                      </p>
                    </div>
                    <p className="border-t pt-4 text-sm">
                      Starting at <strong className="font-semibold">{item.startingPrice}</strong>
                    </p>
                  </li>
                ))}
              </ul>
              {CATALOG_PACKAGES.filter((item) => item.division === division.key).length > 0 && (
                <div className="mt-6">
                  <h3 className="text-sm font-semibold tracking-wide">PACKAGES</h3>
                  <ul className="mt-3 grid gap-3 sm:grid-cols-3">
                    {CATALOG_PACKAGES.filter((item) => item.division === division.key).map(
                      (item) => (
                        <li key={item.name} className="border bg-muted/30 p-4">
                          <p className="font-medium">{item.name}</p>
                          <p className="mt-2 text-sm text-muted-foreground">
                            Starting at {item.startingPrice}
                          </p>
                        </li>
                      ),
                    )}
                  </ul>
                </div>
              )}
            </section>
          ))}
        </div>

        <section className="mt-20 border-y py-10">
          <p className="eyebrow text-muted-foreground">Ongoing partnership</p>
          <h2 className="display mt-3 text-3xl">Monthly plans</h2>
          <p className="mt-3 max-w-2xl leading-relaxed text-muted-foreground">
            Choose a defined level of ongoing support. Each plan has a defined monthly capacity and
            agreed priorities, documented in the written proposal.
          </p>
          <ul className="mt-8 grid gap-4 md:grid-cols-3">
            {MONTHLY_PLANS.map((plan) => (
              <li key={plan.name} className="border p-6">
                <h3 className="text-xl font-medium">{plan.name}</h3>
                <p className="mt-4 text-2xl font-semibold">{plan.startingPrice}</p>
                <p className="mt-1 text-xs font-medium text-muted-foreground">{plan.capacity}</p>
                <ul className="mt-5 space-y-2 text-sm leading-relaxed">
                  {plan.includes.map((item) => (
                    <li key={item}>• {item}</li>
                  ))}
                </ul>
                <div className="mt-5 border-t pt-4">
                  <p className="text-xs font-semibold tracking-wide text-muted-foreground">
                    NOT INCLUDED
                  </p>
                  <ul className="mt-2 space-y-1 text-xs leading-relaxed text-muted-foreground">
                    {plan.excludes.map((item) => (
                      <li key={item}>• {item}</li>
                    ))}
                  </ul>
                </div>
              </li>
            ))}
          </ul>
        </section>

        <section className="mt-16 grid gap-8 md:grid-cols-12">
          <div className="md:col-span-5">
            <p className="eyebrow text-muted-foreground">Payment policy</p>
            <h2 className="display mt-3 text-3xl">Clear terms before work begins.</h2>
          </div>
          <ul className="space-y-4 md:col-span-6 md:col-start-7">
            {PAYMENT_TERMS.map((term) => (
              <li key={term} className="border-b pb-4 text-sm leading-relaxed">
                {term}
              </li>
            ))}
          </ul>
        </section>

        <section className="mt-16 border bg-muted/40 p-7 md:p-10">
          <h2 className="display text-3xl">Not sure where to start?</h2>
          <p className="mt-3 max-w-2xl leading-relaxed text-muted-foreground">
            Complete the free Business Backup Check or request a clarity call. CH will recommend a
            sensible next step based on your situation—not a predetermined package.
          </p>
          <div className="mt-6 flex flex-wrap gap-3">
            <a
              href="/business-backup-check"
              className="inline-flex items-center gap-2 border px-5 py-3 text-sm font-medium hover:bg-background"
            >
              Take the Business Backup Check <ArrowRight className="h-4 w-4" />
            </a>
            <a
              href="/contact"
              className="inline-flex items-center gap-2 bg-primary px-5 py-3 text-sm font-medium text-primary-foreground hover:bg-primary/90"
            >
              Request a clarity call <ArrowRight className="h-4 w-4" />
            </a>
          </div>
        </section>
      </main>
      <Footer />
    </>
  );
}

