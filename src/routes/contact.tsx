import { createFileRoute } from "@tanstack/react-router";
import { PageShell, pageHead } from "@/components/site/PageShell";
import { Contact } from "@/components/site/Sections";
import { DIRECT_CONTACT, SITE } from "@/lib/site";

export const Route = createFileRoute("/contact")({
  head: () =>
    pageHead(
      "/contact/",
      "Request a Clarity Call",
      SITE.intakeFormsEnabled
        ? "Send a short inquiry to CH Business Services to arrange a free 15-minute clarity call, or email or call directly."
        : DIRECT_CONTACT.intro,
    ),
  component: () => (
    <PageShell>
      <Contact heading="h1" />
    </PageShell>
  ),
});
