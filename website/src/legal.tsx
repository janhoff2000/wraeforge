import type { ReactNode } from "react";
import { VStack } from "@/components/ui/layout";
import { Text } from "@/components/ui/text";

type Section = { title: string; body: ReactNode[] };
type Version = { lang: "en" | "de"; title: string; intro: string; sections: Section[] };

const email = <a href="mailto:me@jandavidhoffmann.com">me@jandavidhoffmann.com</a>;
const phone = <a href="tel:+4917636398056">+49 176 36398056</a>;
const authority = <a href="https://www.ldi.nrw.de">ldi.nrw.de</a>;

const address = (country: string) =>
  "Jan David Hoffmann\nBahnhofstraße 47\n48143 Münster\n" + country;

const impressum: Version[] = [
  {
    lang: "de",
    title: "Impressum",
    intro: "Angaben gemäß § 5 DDG",
    sections: [
      { title: "Anbieter", body: [address("Deutschland")] },
      { title: "Kontakt", body: [<>E-Mail: {email}</>, <>Telefon: {phone}</>] },
      {
        title: "Verantwortlich für den Inhalt nach § 18 Abs. 2 MStV",
        body: [address("Deutschland")],
      },
      {
        title: "Verbraucherstreitbeilegung",
        body: [
          "Ich bin nicht bereit oder verpflichtet, an Streitbeilegungsverfahren vor einer Verbraucherschlichtungsstelle teilzunehmen.",
        ],
      },
    ],
  },
  {
    lang: "en",
    title: "Legal notice",
    intro:
      "Information under § 5 of the German Digital Services Act (DDG). The German version is the one that counts.",
    sections: [
      { title: "Provider", body: [address("Germany")] },
      { title: "Contact", body: [<>Email: {email}</>, <>Phone: {phone}</>] },
      { title: "Responsible for content under § 18(2) MStV", body: [address("Germany")] },
      {
        title: "Consumer dispute resolution",
        body: [
          "I am neither willing nor obliged to take part in dispute resolution proceedings before a consumer arbitration board.",
        ],
      },
    ],
  },
];

const privacy: Version[] = [
  {
    lang: "en",
    title: "Privacy policy",
    intro:
      "Last updated December 2026. This policy covers the Wraeforge website. The German version below is the one that counts.",
    sections: [
      {
        title: "In short",
        body: [
          "This site sets no cookies of its own and builds no visitor profiles. Personal data is only processed when the site is delivered to you, when you download Wraeforge, when you open the tip panel and when you contact me.",
        ],
      },
      { title: "Who is responsible", body: [address("Germany"), <>Email: {email}</>] },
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
  },
  {
    lang: "de",
    title: "Datenschutzerklärung",
    intro: "Stand: Dezember 2026. Diese Erklärung gilt für die Website von Wraeforge.",
    sections: [
      {
        title: "Kurz gesagt",
        body: [
          "Diese Seite setzt selbst keine Cookies und erstellt keine Besucherprofile. Personenbezogene Daten fallen nur an, wenn die Seite ausgeliefert wird, wenn Sie Wraeforge herunterladen, wenn Sie das Trinkgeld-Fenster öffnen und wenn Sie mich kontaktieren.",
        ],
      },
      { title: "Verantwortlich", body: [address("Deutschland"), <>E-Mail: {email}</>] },
      {
        title: "Hosting",
        body: [
          "Die Seite wird über Cloudflare ausgeliefert (Cloudflare, Inc., 101 Townsend St., San Francisco, CA 94107, USA). Beim Aufruf verarbeitet Cloudflare technisch notwendige Verbindungsdaten, etwa Ihre IP-Adresse, Datum und Uhrzeit, die aufgerufene Adresse sowie Angaben zu Browser und Betriebssystem. Das dient dazu, die Seite auszuliefern und vor Angriffen zu schützen.",
          "Rechtsgrundlage ist mein berechtigtes Interesse an einer sicheren und erreichbaren Website (Art. 6 Abs. 1 lit. f DSGVO). Cloudflare verarbeitet die Daten in meinem Auftrag (Art. 28 DSGVO) und kann sie auch in den USA verarbeiten. Cloudflare ist nach dem EU-US Data Privacy Framework zertifiziert, für das ein Angemessenheitsbeschluss der EU-Kommission besteht (Art. 45 DSGVO).",
        ],
      },
      {
        title: "Downloads",
        body: [
          "Der Download-Button leitet Ihren Browser zu GitHub (GitHub, Inc., USA) weiter, wo die Installationsdatei liegt. GitHub erhält dabei Ihre IP-Adresse und Angaben zu Ihrem Browser. Es gelten die Datenschutzhinweise von GitHub.",
          "Ich zähle, wie oft die Installationsdatei angefordert wird. Dafür sendet der Server der Website bei jeder Anforderung den Dateinamen und den Zeitpunkt an PostHog, wo sie in der EU gespeichert werden. Ihre IP-Adresse, Browserdaten oder eine Kennung werden nicht übermittelt. Ich kann die Zählung daher keiner Person zuordnen.",
        ],
      },
      {
        title: "Trinkgeld über Ko-fi",
        body: [
          "Das Trinkgeld-Fenster stammt von Ko-fi (Ko-fi Labs Limited, Vereinigtes Königreich). Es wird erst geladen, wenn Sie auf „Leave a tip via Ko-fi“ klicken. Ko-fi erhält dann Ihre IP-Adresse und Angaben zu Ihrem Browser und kann Cookies setzen. Rechtsgrundlage ist Ihre Einwilligung, die Sie mit dem Klick erteilen (Art. 6 Abs. 1 lit. a DSGVO, § 25 Abs. 1 TDDDG). Sie können sie für die Zukunft widerrufen, indem Sie die Seite neu laden und das Fenster nicht mehr öffnen. Für das Vereinigte Königreich besteht ein Angemessenheitsbeschluss der EU-Kommission (Art. 45 DSGVO).",
          "Wenn Sie ein Trinkgeld geben, verarbeiten Ko-fi und der Zahlungsdienstleister Stripe Ihre Zahlungsdaten nach ihren eigenen Datenschutzhinweisen. Ich erhalte den Betrag, den Zeitpunkt und Ihre Eingaben, etwa Name, E-Mail-Adresse und Nachricht, aber nicht Ihre vollständige Kartennummer. Ich nutze diese Daten, um das Trinkgeld abzuwickeln (Art. 6 Abs. 1 lit. b DSGVO), und bewahre sie so lange auf, wie es das Steuerrecht verlangt (Art. 6 Abs. 1 lit. c DSGVO).",
        ],
      },
      {
        title: "Kontakt per E-Mail oder Telefon",
        body: [
          "Wenn Sie mir schreiben oder mich anrufen, verarbeite ich Ihre Angaben, um Ihnen zu antworten. Rechtsgrundlage ist mein berechtigtes Interesse, Anfragen zu beantworten (Art. 6 Abs. 1 lit. f DSGVO). E-Mails speichert mein E-Mail-Anbieter in meinem Auftrag. Ich lösche Ihre Nachrichten, sobald ich sie nicht mehr brauche, es sei denn, gesetzliche Aufbewahrungspflichten stehen dem entgegen.",
        ],
      },
      {
        title: "Links zu anderen Seiten",
        body: [
          "Links zu anderen Seiten übertragen erst dann Daten an diese Anbieter, wenn Sie sie anklicken. Ab dann gelten deren Datenschutzhinweise.",
        ],
      },
      {
        title: "Ihre Rechte",
        body: [
          "Sie haben das Recht auf Auskunft (Art. 15 DSGVO), Berichtigung (Art. 16), Löschung (Art. 17), Einschränkung der Verarbeitung (Art. 18) und Datenübertragbarkeit (Art. 20). Verarbeitungen, die auf berechtigten Interessen beruhen, können Sie jederzeit widersprechen (Art. 21). Eine E-Mail an mich genügt.",
          <>
            Außerdem können Sie sich bei einer Datenschutz-Aufsichtsbehörde beschweren (Art. 77
            DSGVO), etwa bei der für mich zuständigen: Landesbeauftragte für Datenschutz und
            Informationsfreiheit Nordrhein-Westfalen, {authority}.
          </>,
          "Sie müssen mir keine Daten geben, um diese Seite zu nutzen. Eine automatisierte Entscheidungsfindung oder Profilbildung findet nicht statt.",
        ],
      },
    ],
  },
];

export const legalPages = [
  {
    path: "/impressum/",
    title: "Impressum",
    description: "Legal notice and contact details for the Wraeforge website.",
    versions: impressum,
  },
  {
    path: "/privacy/",
    title: "Privacy policy",
    description: "What data the Wraeforge website processes, why, and what rights you have.",
    versions: privacy,
  },
];

export type Legal = (typeof legalPages)[number];

export function LegalPage({ page }: { page: Legal }) {
  return (
    <VStack as="article" className="wrap walkthrough legal" gap="2xl" align="start">
      <a href="/" className="back-link">
        ← Back to Wraeforge
      </a>
      {page.versions.map((version, i) => (
        <VStack as="section" gap="xl" key={version.lang} lang={version.lang}>
          <VStack gap="sm">
            <Text as={i ? "h2" : "h1"}>{version.title}</Text>
            <Text>{version.intro}</Text>
          </VStack>
          {version.sections.map((section) => (
            <VStack gap="sm" key={section.title}>
              <Text as={i ? "h3" : "h2"} variant="title3">
                {section.title}
              </Text>
              {section.body.map((paragraph, n) => (
                <Text key={n}>{paragraph}</Text>
              ))}
            </VStack>
          ))}
        </VStack>
      ))}
    </VStack>
  );
}
