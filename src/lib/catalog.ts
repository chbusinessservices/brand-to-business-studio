export type CatalogItem = { name: string; startingPrice: string; description: string };
export type CatalogPackage = { name: string; startingPrice: string; division: string };

export const SERVICE_CATALOG: Record<"BUILD" | "CONNECT" | "GROW", CatalogItem[]> = {
  BUILD: [
    { name: "Business Foundation Assessment", startingPrice: "$250", description: "Clarify the business model, audience, offer, priorities, and immediate foundation gaps." },
    { name: "Brand Strategy", startingPrice: "$500", description: "Positioning, audience, value proposition, messaging, and brand direction." },
    { name: "Brand Identity Development", startingPrice: "$750", description: "A coherent visual identity direction and agreed core brand assets." },
    { name: "Company Profile & Presentation", startingPrice: "$350", description: "A professional company profile or presentation for customers and partners." },
    { name: "Website Design & Development", startingPrice: "$1,500", description: "A purpose-built website with clear messaging, responsive layouts, and an inquiry path." },
    { name: "Business Documentation", startingPrice: "$350", description: "Organized business documents, templates, and operating materials." },
    { name: "E-commerce Development", startingPrice: "$2,000", description: "An online storefront scoped to the catalog, customer journey, and required integrations." },
  ],
  CONNECT: [
    { name: "Local SEO Setup", startingPrice: "$500", description: "Foundational local search setup and business profile optimization." },
    { name: "CRM Setup", startingPrice: "$750", description: "A practical contact and lead-management workspace with defined stages." },
    { name: "Lead Conversion System", startingPrice: "$1,250", description: "A structured inquiry-to-customer process with follow-up steps and ownership." },
    { name: "Email Automation", startingPrice: "$500", description: "Scoped email workflows for timely, consistent customer communication." },
    { name: "AI Workflow Automation", startingPrice: "$1,000", description: "Practical automation of agreed repetitive workflows, with human review where needed." },
    { name: "Social Media Strategy", startingPrice: "$500", description: "Channel priorities, content pillars, messaging, and an actionable publishing direction." },
    { name: "SEO Management", startingPrice: "$500/month", description: "Ongoing search optimization and agreed monthly activity." },
  ],
  GROW: [
    { name: "Business Growth Roadmap", startingPrice: "$750", description: "A prioritized plan connecting business goals, opportunities, and execution steps." },
    { name: "Operations Audit", startingPrice: "$1,000", description: "A review of workflows, responsibilities, bottlenecks, and operational improvements." },
    { name: "Standard Operating Procedures", startingPrice: "$500", description: "Clear, repeatable procedures for agreed recurring business activities." },
    { name: "Market Expansion Research", startingPrice: "$1,500", description: "Research into target markets, customer segments, competitors, and entry considerations." },
    { name: "Vendor & Specialist Coordination", startingPrice: "$750", description: "Coordination of agreed third-party work, responsibilities, and handoffs." },
    { name: "Business Development Support", startingPrice: "$1,000/month", description: "Ongoing business development support under a defined monthly scope." },
    { name: "Growth Advisory", startingPrice: "$1,000/month", description: "Ongoing strategic guidance and progress reviews under an agreed scope." },
    { name: "Corporate Housing & Hospitality", startingPrice: "Custom proposal", description: "Specialized sourcing, partnership, and business-development engagements." },
  ],
};

export const CATALOG_PACKAGES: CatalogPackage[] = [
  { division: "BUILD", name: "Business Foundation", startingPrice: "$650" },
  { division: "BUILD", name: "Professional Presence", startingPrice: "$1,450" },
  { division: "BUILD", name: "Digital Launch", startingPrice: "$1,850" },
  { division: "CONNECT", name: "Digital Visibility", startingPrice: "$850" },
  { division: "CONNECT", name: "Lead Management", startingPrice: "$1,100" },
  { division: "CONNECT", name: "Customer Acquisition", startingPrice: "$1,750" },
];

export const MONTHLY_PLANS = [
  { name: "CH Essential", startingPrice: "$499/month", note: "Ongoing support plan; exact deliverables and monthly capacity are set in the written proposal." },
  { name: "CH Growth", startingPrice: "$999/month", note: "Expanded ongoing support plan; exact deliverables and monthly capacity are set in the written proposal." },
  { name: "CH Business Partner", startingPrice: "$1,999/month", note: "Strategic ongoing partnership; exact deliverables and monthly capacity are set in the written proposal." },
] as const;

export const PAYMENT_TERMS = [
  "Projects under $1,000: 100% due before work begins.",
  "Projects from $1,000 to $3,000: 60% upfront and 40% before final handover.",
  "Projects above $3,000: 50% upfront, 30% at the agreed milestone, and 20% at completion.",
  "Monthly plans are paid in advance.",
] as const;
