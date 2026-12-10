import { createFileRoute } from "@tanstack/react-router";
import { Header } from "@/components/site/Header";
import { Footer } from "@/components/site/Footer";
import { AssistantWidget } from "@/components/site/AssistantWidget";
import {
  About,
  Contact,
  Faq,
  Hero,
  HowItWorks,
  Method,
  Problems,
  Services,
  Statement,
} from "@/components/site/Sections";
import { SITE } from "@/lib/site";

const TITLE = "CH Business Services — We build the business behind the brand.";
const DESCRIPTION =
  "Business strategy, digital implementation, and business development for entrepreneurs and established businesses. BUILD. CONNECT. GROW.";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: TITLE },
      { name: "description", content: DESCRIPTION },
      { property: "og:title", content: TITLE },
      { property: "og:description", content: DESCRIPTION },
      { property: "og:type", content: "website" },
      { property: "og:site_name", content: SITE.name },
      { name: "twitter:card", content: "summary_large_image" },
      { name: "twitter:title", content: TITLE },
      { name: "twitter:description", content: DESCRIPTION },
    ],
  }),
  component: IndexComponent,
});

function IndexComponent() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <a
        href="#main"
        className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 focus:bg-foreground focus:px-4 focus:py-2 focus:text-background"
      >
        Skip to main content
      </a>
      <Header />
      <main id="main">
        <Hero />
        <Statement />
        <Problems />
        <Services />
        <section className="border-b bg-muted">
          <div className="mx-auto grid max-w-7xl gap-6 px-5 py-14 md:grid-cols-12 md:px-10 md:py-20">
            <div className="md:col-span-7">
              <p className="eyebrow text-muted-foreground">Start with clarity</p>
              <h2 className="display mt-4 text-3xl md:text-4xl">
                Find the gaps behind your business.
              </h2>
              <p className="mt-4 max-w-2xl leading-relaxed text-muted-foreground">
                The free Business Backup Check reviews ten areas of your business foundation and
                helps identify where BUILD, CONNECT, or GROW support may be useful.
              </p>
            </div>
            <div className="flex items-center md:col-span-4 md:col-start-9">
              <a
                href="/business-backup-check"
                className="inline-flex items-center border bg-background px-5 py-3 text-sm font-medium hover:bg-muted"
              >
                Take the Business Backup Check →
              </a>
            </div>
          </div>
        </section>
        <Method />
        <HowItWorks />
        <About />
        <Faq />
        <Contact />
      </main>
      <Footer />
      <AssistantWidget />
    </div>
  );
}
