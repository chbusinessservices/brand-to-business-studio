# CH public service catalog deployment

Release is additive to the existing production website. All offers, pricing, and payment terms derive from src/lib/catalog.ts. No retail product feed or account, schema, secrets, provider, domain, or private staging changes.

Generated assets: public/service-catalog (36 HTML pages, static JSON catalog and Schema.org Service data, stylesheet), public/llms.txt, public/sitemap-services.xml. The existing /services route links to this directory. robots.txt keeps all original rules and adds exclusions for private operational paths and the service sitemap; crawler directives are not authentication. Existing wildcard allows OAI-SearchBot on catalog pages. No new GPTBot training-only group.

To regenerate: run node --experimental-strip-types scripts/generate-service-catalog.mjs --catalog src/lib/catalog.ts --out /path/to/empty/output --approve-public. Compare, then replace only the generated catalog files. Use --approve-public only for authorized production output. Verification: python scripts/verify-service-catalog.py /path/to/output /path/to/approved-CH-services-catalog.csv. Keep user-approved pricing in sync before building. Never use this as a merchant feed.

Six packages have proposal-dependent deliverables; detail pages link to contact and Backup Check and instruct customers to reference the stable service ID. Monthly plan details preserve capacity and inclusion descriptions and defer exclusions to written agreement; existing /services exclusions remain unchanged. No automatic service-ID persistence is claimed on the older public production stack.

Before merging, require successful Netlify deploy preview and browser checks of static assets, links, existing site and contact route. Do not submit preview inquiries against production DB. After production deploy, verify published URLs, current crawler rules and contact/backup check navigation, preserving authentication and live data. Previous production deploy ID recorded before merge: 6b2335570f2be811affc5ca9. Roll back via prior deploy if a released catalog breaks existing site behavior.
