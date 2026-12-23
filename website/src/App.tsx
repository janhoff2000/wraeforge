import { Flight, PassivePath } from "@/components/Flight";
import { useRef, useState } from "react";
import {
  ArrowUpRight,
  ChevronLeft,
  ChevronRight,
  ArrowRight,
  Download,
  Maximize2,
  Plus,
  X,
  Network,
  House,
  SlidersHorizontal,
  GitCompareArrows,
  Regex,
  Tag,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import { HStack, VStack } from "@/components/ui/layout";
import { Text } from "@/components/ui/text";

import { characterImport, guides, kofi, repo, siteName, type Guide } from "./guides";
import { LegalPage, type Legal } from "./legal";
const download = "/download";
const screens = [
  {
    label: "Passive tree",
    icon: Network,
    src: "/tree.webp",
    alt: "A level 61 Duelist’s allocated passive path and character stats",
    title: "Preview your next passive",
    copy: "Hover over a node to see how your stats would change. You can undo allocations and plan separate paths for each weapon set.",
    question: "Where should I spend my next three passive points?",
  },
  {
    label: "Overview",
    icon: House,
    src: "/home.webp",
    alt: "Level 61 Duelist overview with equipment, skills and key passives",
    title: "Skills, gear and defences",
    copy: "Save a variant of your build, swap an item and compare the new stats with your original setup.",
    question: "How can I raise my cold resistance without losing damage?",
  },
  {
    label: "Drops",
    icon: GitCompareArrows,
    src: "/compare-drop.webp",
    alt: "Storm Band compared with the equipped ring and a Lightning Resistance warning",
    title: "Which ring should you replace?",
    copy: "Copy a drop in PoE2 and open Compare drop in Items. Try both ring slots to see what you gain and which resistances you’d lose.",
    guide: "/poe2-compare-drops/",
    link: "Compare a drop with your gear",
  },
  {
    label: "Regex",
    icon: Regex,
    src: "/vendor-regex.webp",
    alt: "A vendor search requiring movement speed and maximum Life",
    title: "Spot boots with movement speed and Life",
    copy: "Choose the stats you want, then paste the search into a shop or your stash. Save favorites for gear, waystones, tablets and relics.",
    guide: "/poe2-regex/",
    link: "Build a vendor or stash search",
  },
  {
    label: "Trade",
    icon: Tag,
    src: "/price-check.webp",
    alt: "Price check with adjustable Life and resistance ranges for an Iron Ring",
    title: "See what similar drops are listed for",
    copy: "Paste an item into Trade, pick your league and open the search on PoE2 Trade. Comparable starts with the same base and rolls within 15% of yours.",
    guide: "/poe2-price-check/",
    link: "Price check a drop",
  },
  {
    label: "Optimize",
    icon: SlidersHorizontal,
    src: "/optimize.webp",
    alt: "Support gem search settings for Parry in Optimize",
    title: "Compare upgrades before applying them",
    copy: "Choose a stat to improve. Wraeforge ranks passive paths and support gems so you can see what each plan changes.",
    question: "Which support gems would increase my average hit?",
  },
] as const;
const questions = [
  [
    "What can I optimize in Wraeforge for PoE2?",
    "Wraeforge compares passive paths and support gems for your character. Pick a stat such as average hit, lock the gems you want to keep and review the ranked changes before applying a plan.",
  ],
  [
    "How do I know which stats to look for on gear?",
    "Open Items, select a slot and choose Stats to look for. Wraeforge ranks prefixes and suffixes using your level, skill and current gear. For an empty slot, it suggests a sample base. Select the stats you want and copy a regex to highlight matching items in PoE2.",
  ],
  [
    "Can I use an AI assistant to plan my PoE2 build?",
    "Yes. Open AI assistants in Wraeforge and connect a compatible client to the included MCP server. Ask it to compare upgrades for your saved character. The Path of Building engine calculates the stats. You can also use the planner without an AI assistant.",
  ],
  [
    "How do I import my PoE2 character?",
    <>
      Wraeforge can’t import characters directly from your account because access to the Path of
      Exile 2 API is currently limited. We recommend downloading{" "}
      <a
        className="underline"
        href="https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/latest"
      >
        Path of Building for PoE2
      </a>{" "}
      first. {characterImport}
    </>,
  ],
  [
    "Can I use my Path of Building builds?",
    "Yes. Open a PoB save, paste a build code or import a link. Wraeforge saves your edits separately so your original PoB file stays intact.",
  ],
  [
    "Do I need to install Path of Building?",
    "Only if you want to follow the character import steps above. Wraeforge includes the Path of Building Community engine, so you can open existing builds and calculate stats without installing Path of Building separately.",
  ],
  [
    "How do I install Wraeforge?",
    "Select Download for Windows, then open the downloaded setup file and follow the instructions. You’ll need 64-bit Windows. Wraeforge checks for updates automatically.",
  ],
  [
    "Is Wraeforge free?",
    "Yes. Wraeforge is free and open source under the MIT license. You can inspect the code, report issues and contribute on GitHub.",
  ],
] as const;

const foldDuration = 320;

function Question({ question, answer }: { question: string; answer: React.ReactNode }) {
  const panel = useRef<HTMLDetailsElement>(null);
  const content = useRef<HTMLElement>(null);
  const transition = useRef<Animation | null>(null);

  function toggle(event: React.MouseEvent<HTMLElement>) {
    const details = panel.current;
    const body = content.current;
    if (
      !details ||
      !body ||
      !body.animate ||
      matchMedia("(prefers-reduced-motion: reduce)").matches
    )
      return;

    event.preventDefault();
    if (transition.current) {
      transition.current.playbackRate *= -1;
      transition.current.play();
      details.toggleAttribute("data-closing", transition.current.playbackRate < 0);
      return;
    }

    // Keep the native disclosure open until the last frame of the collapse.
    const closing = details.open;
    details.open = true;
    details.toggleAttribute("data-closing", closing);
    const animation = body.animate(
      [
        { height: "0px", opacity: 0 },
        { height: body.scrollHeight + "px", opacity: 1 },
      ],
      { duration: foldDuration, easing: "ease-in-out", fill: "both" },
    );
    transition.current = animation;
    if (closing) {
      animation.currentTime = foldDuration;
      animation.playbackRate = -1;
    }
    animation.onfinish = () => {
      details.open = animation.playbackRate > 0;
      details.removeAttribute("data-closing");
      animation.cancel();
      transition.current = null;
    };
  }
  return (
    <details ref={panel}>
      <summary onClick={toggle}>
        {question}
        <Plus size={19} />
      </summary>
      <VStack ref={content} className="answer">
        <Text>{answer}</Text>
      </VStack>
    </details>
  );
}

function Brand() {
  return (
    <a className="brand" href="/">
      <img alt="" src="/wraeforge.svg" width="32" height="32" />
      Wraeforge
    </a>
  );
}

function Tour() {
  const [active, setActive] = useState<(typeof screens)[number]>(screens[0]);
  const viewer = useRef<HTMLDialogElement>(null);
  const screenshot = useRef<HTMLImageElement>(null);
  function openViewer() {
    const dialog = viewer.current;
    if (!dialog) return;
    dialog.showModal();
    screenshot.current?.focus({ preventScroll: true });
    dialog.scrollTo(0, 0);
  }
  function move(direction: 1 | -1) {
    setActive(
      (current) =>
        screens[(screens.indexOf(current) + direction + screens.length) % screens.length] ??
        screens[0],
    );
    viewer.current?.scrollTo(0, 0);
  }
  return (
    <VStack as="section" id="features" className="tour wrap" aria-label="Planner features">
      <HStack className="controls" justify="between">
        <HStack gap="xs" wrap role="group" aria-label="Choose a screen">
          {screens.map((screen) => (
            <button
              type="button"
              className="tab"
              key={screen.label}
              aria-pressed={screen === active}
              onClick={() => setActive(screen)}
            >
              <screen.icon size={16} />
              {screen.label}
            </button>
          ))}
        </HStack>
        <button
          type="button"
          className="expand"
          aria-label="Expand screenshot"
          onClick={openViewer}
        >
          <Maximize2 size={17} />
        </button>
      </HStack>
      <button
        type="button"
        className="capture"
        onClick={openViewer}
        aria-label={"Enlarge " + active.label}
      >
        <img
          src={active.src}
          alt={active.alt}
          width="1920"
          height={"guide" in active ? 1080 : 1004}
        />
        {active === screens[0] && <PassivePath />}
      </button>
      <VStack gap="sm" className="caption" aria-live="polite">
        <Text as="h2">{active.title}</Text>
        <Text>{active.copy}</Text>
        {"guide" in active ? (
          <a href={active.guide} className="back-link">
            {active.link} →
          </a>
        ) : (
          <Text>
            Connect your go-to AI assistant through the included MCP server and ask about your
            build. Try “{active.question}”
          </Text>
        )}
      </VStack>
      <dialog
        ref={viewer}
        aria-label={active.label}
        onKeyDown={(event) => {
          if (event.altKey || event.ctrlKey || event.metaKey) return;
          if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
          event.preventDefault();
          move(event.key === "ArrowLeft" ? -1 : 1);
        }}
        onClick={(e) => {
          if (e.target === viewer.current) viewer.current.close();
        }}
      >
        <img ref={screenshot} tabIndex={-1} src={active.src} alt={active.alt} aria-live="polite" />
        <button type="button" aria-label="Close screenshot" onClick={() => viewer.current?.close()}>
          <X />
        </button>
        <button
          type="button"
          className="previous"
          aria-label="Previous screenshot"
          onClick={() => move(-1)}
        >
          <ChevronLeft />
        </button>
        <button type="button" className="next" aria-label="Next screenshot" onClick={() => move(1)}>
          <ChevronRight />
        </button>
      </dialog>
    </VStack>
  );
}

function GuidePage({ guide }: { guide: Guide }) {
  return (
    <VStack as="article" className="wrap walkthrough" gap="xl" align="start">
      <a href="/#guides" className="back-link">
        ← All Wraeforge guides
      </a>
      <Text as="h1">{guide.title}</Text>
      <Text className="lead">{guide.description}</Text>
      <Button asChild size="lg" className="primary">
        <a href={download}>
          <Download />
          Download for Windows
        </a>
      </Button>
      <a href={guide.image} aria-label="View full screenshot">
        <img src={guide.image} alt={guide.alt} />
      </a>
      {guide.steps.map(([title, body], i) => (
        <VStack as="section" gap="sm" key={title}>
          <Text as="h2" variant="title2">
            {i + 1}. {title}
          </Text>
          <Text>{body}</Text>
        </VStack>
      ))}
    </VStack>
  );
}

function GuideLinks({ current }: { current: Guide | undefined }) {
  return (
    <VStack as="section" className="wrap guides" id="guides" gap="lg">
      <Text as="h2">{current ? "More guides" : "Wraeforge guides"}</Text>
      {!current && (
        <Text>
          Import a PoB build to see which prefixes and suffixes suit your character. Compare a drop
          with your gear, highlight useful items in shops or check asking prices on PoE2 Trade.
        </Text>
      )}
      <VStack>
        {guides
          .filter((item) => item !== current)
          .map((item) => (
            <a key={item.path} href={item.path}>
              {item.title}
              <ArrowRight size={18} />
            </a>
          ))}
      </VStack>
    </VStack>
  );
}

function Support() {
  const [open, setOpen] = useState(false);
  return (
    <VStack as="section" className="wrap guides support" id="support" gap="lg" align="start">
      <Text as="h2">Support Wraeforge</Text>
      <Text>
        Wraeforge is free, and every feature stays available whether you tip or not. If it helped
        with your build, you can support its development.
      </Text>
      {open ? (
        <iframe
          title="Tip on Ko-fi"
          src={kofi + "/?hidefeed=true&widget=true&embed=true&preview=true"}
        />
      ) : (
        <Button size="lg" className="primary" onClick={() => setOpen(true)}>
          Leave a tip via Ko-fi
        </Button>
      )}
    </VStack>
  );
}

export function App({ guide, legal }: { guide?: Guide | undefined; legal?: Legal | undefined }) {
  return (
    <VStack id="top">
      <HStack as="header" className="wrap mast" justify="between">
        <Brand />
        <HStack as="nav" gap="xl" aria-label="Main">
          <a href="/#features">Features</a>
          <a href="/#faq">FAQ</a>
          <a href={repo}>
            GitHub <ArrowUpRight size={14} />
          </a>
          <Button asChild variant="outline" className="small-download">
            <a href={download}>
              <Download />
              Download
            </a>
          </Button>
        </HStack>
      </HStack>
      <VStack as="main">
        {legal ? (
          <LegalPage page={legal} />
        ) : guide ? (
          <GuidePage guide={guide} />
        ) : (
          <>
            <Flight>
              <VStack className="wrap intro" align="start">
                <Text as="h1">{siteName}</Text>
                <Text className="lead">
                  Plan your Path of Exile 2 build, compare drops and find upgrades with the Path of
                  Building engine.
                </Text>
                <HStack gap="lg" className="actions" wrap>
                  <Button asChild size="lg" className="primary">
                    <a href={download}>
                      <svg aria-hidden="true" viewBox="0 0 16 16" fill="currentColor">
                        <path d="M0 0h7.5v7.5H0zm8.5 0H16v7.5H8.5zM0 8.5h7.5V16H0zm8.5 0H16V16H8.5z" />
                      </svg>
                      Download for Windows
                    </a>
                  </Button>
                  <a className="source" href={repo}>
                    View on GitHub <ArrowUpRight size={16} />
                  </a>
                </HStack>
                <Text className="meta">Free and open source · Windows x64</Text>
              </VStack>
            </Flight>
            <Tour />
          </>
        )}
        {!legal && <GuideLinks current={guide} />}
        {!guide && !legal && (
          <VStack as="section" className="wrap faq" id="faq">
            <Text as="h2">Frequently asked questions</Text>
            <VStack>
              {questions.map(([question, answer]) => (
                <Question key={question} question={question} answer={answer} />
              ))}
            </VStack>
          </VStack>
        )}
        {!guide && !legal && <Support />}
      </VStack>
      <HStack as="footer" className="wrap foot" justify="between" wrap gap="lg">
        <VStack gap="md">
          <Brand />
          <Text>
            Independent community project. Unaffiliated with Grinding Gear Games or the Path of
            Building Community.
          </Text>
        </VStack>
        <HStack gap="lg" wrap>
          <a href="/#support">Support</a>
          <a href={repo + "/releases"}>Releases</a>
          <a href={repo + "/issues"}>Issues</a>
          <a href={repo + "/blob/dev/CONTRIBUTING.md"}>
            Contribute <ArrowRight size={15} />
          </a>
          <a href="/impressum/">Legal notice (Impressum)</a>
          <a href="/privacy/">Privacy</a>
        </HStack>
      </HStack>
    </VStack>
  );
}
