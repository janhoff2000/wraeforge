import type { ReactNode } from "react";
import { VStack } from "@/components/ui/layout";
import { Text } from "@/components/ui/text";

type Section = { title: string; body: ReactNode[] };
type Content = { intro: string; sections: Section[] };

const email = <a href="mailto:me@jandavidhoffmann.com">me@jandavidhoffmann.com</a>;
const phone = <a href="tel:+4917636398056">+49 176 36398056</a>;
const authority = <a href="https://www.ldi.nrw.de">ldi.nrw.de</a>;

const address = "Jan David Hoffmann\nBahnhofstraße 47\n48143 Münster\nGermany";

const impressum: Content = {
  intro: "Information under § 5 of the German Digital Services Act (DDG).",
  sections: [
    { title: "Provider", body: [address] },
    { title: "Contact", body: [<>Email: {email}</>, <>Phone: {phone}</>] },
    { title: "Responsible for content under § 18(2) MStV", body: [address] },
    {
      title: "Consumer dispute resolution",
      body: [
        "I am neither willing nor obliged to take part in dispute resolution proceedings before a consumer arbitration board.",
      ],
    },
  ],
};

const privacy: Content = {
  intro: "Last updated December 2026. This policy covers the Wraeforge website.",
  sections: [
    {
      title: "In short",
      body: [
        "This site sets no cookies of its own and builds no visitor profiles. Personal data is only processed when the site is delivered to you, when you download Wraeforge, when you open the tip panel and when you contact me.",
      ],
    },
    { title: "Who is responsible", body: [address, <>Email: {email}</>] },
    {
      title: "Hosting",
      body: [
        "The site is delivered by Cloudflare (Cloudflare, Inc., 101 Townsend St., San Francisco, CA 94107, USA). When you open it, Cloudflare processes the connection data needed to do so, such as your IP address, date and time, the requested address and details about your browser and operating system. This is used to deliver the site and protect it from attacks.",
        "The legal basis is my legitimate interest in a secure, reachable website (Art. 6(1)(f) GDPR). Cloudflare processes the data on my behalf (Art. 28 GDPR) and may do so in the USA. Cloudflare is certified under the EU-US Data Privacy Framework, which the European Commission has found adequate (Art. 45 GDPR).",
      ],
    },
    {
      title: "Downloads",
      body: [
        "The download button sends your browser to GitHub (GitHub, Inc., USA), which hosts the installer. GitHub then receives your IP address and browser details, and its own privacy policy applies.",
        "I count how often the installer is requested. For each request, the website’s server sends the installer’s file name and the time to PostHog, which stores them in the EU. Your IP address, browser details or an identifier for you are not sent, so I can’t link the count to a person.",
      ],
    },
    {
      title: "Tips through Ko-fi",
      body: [
        "The tip panel comes from Ko-fi (Ko-fi Labs Limited, United Kingdom). It loads only when you click “Leave a tip via Ko-fi”. Ko-fi then receives your IP address and browser details and may set cookies. The legal basis is your consent, which you give with that click (Art. 6(1)(a) GDPR, § 25(1) TDDDG). You can withdraw it for the future by reloading the page and not opening the panel again. The European Commission has found data protection in the United Kingdom adequate (Art. 45 GDPR).",
        "If you tip, Ko-fi and the payment provider Stripe process your payment details under their own privacy policies. I receive the amount, the time and what you enter, such as your name, email address and message, but not your full card number. I use this to process the tip (Art. 6(1)(b) GDPR) and keep it for as long as tax law requires (Art. 6(1)(c) GDPR).",
      ],
    },
    {
      title: "Contact by email or phone",
      body: [
        "If you write to me or call me, I use what you send me to reply. The legal basis is my legitimate interest in answering (Art. 6(1)(f) GDPR). My email provider stores emails on my behalf. I delete your messages once I no longer need them, unless the law requires me to keep them.",
      ],
    },
    {
      title: "Links to other sites",
      body: [
        "Links to other sites only send data to those providers once you click them. From then on, their privacy policies apply.",
      ],
    },
    {
      title: "Your rights",
      body: [
        "You have the right to access (Art. 15 GDPR), rectification (Art. 16), erasure (Art. 17), restriction of processing (Art. 18) and data portability (Art. 20). You can object at any time to processing based on legitimate interests (Art. 21). An email to me is enough.",
        <>
          You can also complain to a data protection authority (Art. 77 GDPR), for example the one
          responsible for me: Landesbeauftragte für Datenschutz und Informationsfreiheit
          Nordrhein-Westfalen, {authority}.
        </>,
        "You don’t have to give me any data to use this site. There is no automated decision-making or profiling.",
      ],
    },
  ],
};

export const legalPages = [
  {
    path: "/impressum/",
    title: "Legal notice (Impressum)",
    description: "Legal notice and contact details for the Wraeforge website.",
    ...impressum,
  },
  {
    path: "/privacy/",
    title: "Privacy policy",
    description: "What data the Wraeforge website processes, why, and what rights you have.",
    ...privacy,
  },
];

export type Legal = (typeof legalPages)[number];

export function LegalPage({ page }: { page: Legal }) {
  return (
    <VStack as="article" className="wrap walkthrough legal" gap="2xl" align="start">
      <a href="/" className="back-link">
        ← Back to Wraeforge
      </a>
      <VStack gap="sm">
        <Text as="h1">{page.title}</Text>
        <Text>{page.intro}</Text>
      </VStack>
      {page.sections.map((section) => (
        <VStack gap="sm" key={section.title}>
          <Text as="h2" variant="title3">
            {section.title}
          </Text>
          {section.body.map((paragraph, n) => (
            <Text key={n}>{paragraph}</Text>
          ))}
        </VStack>
      ))}
    </VStack>
  );
}
