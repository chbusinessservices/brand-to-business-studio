// Public company identity approved by the owner and validated with Google Rich Results Test.
export const CH_ORGANIZATION = {
  "@context": "https://schema.org",
  "@type": "Organization",
  "@id": "https://chbusinessservices.pro/#organization",
  "name": "CH Business Services",
  "legalName": "CH Business Services LLC",
  "url": "https://chbusinessservices.pro/",
  "slogan": "We build the business behind the brand.",
  "description": "We help entrepreneurs and established businesses clarify their direction, strengthen their digital presence, connect with customers, and build the systems that support sustainable growth.",
  "email": "office@chbusinessservices.pro",
  "logo": "https://chbusinessservices.pro/ch-logo-dark.png",
  "founder": {
    "@type": "Person",
    "@id": "https://chbusinessservices.pro/#founder",
    "name": "Elias Chouchani"
  },
  "foundingDate": "2023",
  "sameAs": [
    "https://www.linkedin.com/company/ch-business-services-us/",
    "https://www.instagram.com/ch_businessservices/"
  ],
  "areaServed": [
    {
      "@type": "State",
      "name": "New Jersey"
    },
    {
      "@type": "State",
      "name": "New York"
    }
  ]
} as const;

export function OrganizationSchema() {
  return (
    <script
      type="application/ld+json"
      dangerouslySetInnerHTML={{ __html: JSON.stringify(CH_ORGANIZATION).replace(/</g, "\\u003c") }}
    />
  );
}
