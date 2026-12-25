import { ArrowRight } from "lucide-react";
import type { Metadata } from "next";
import { AgentRoster } from "@/components/agent-roster";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { PageLink as Link } from "@/components/page-link";
import { ALL_COMMANDS, type CommandCategory, type CommandRef } from "@/lib/commands";
import { defaultManifestAgents, manifestAgents } from "@/lib/generated/manifest-web-index";
import { tldrJobs } from "@/lib/tldr-content";
import { spectrumRgb } from "@/lib/utils";
import { type CommandEntry, type CommandGroup, CommandReference } from "./command-reference";

export const metadata: Metadata = {
  title: "Command Reference",
  description:
    "Every command the Agent Flywheel installs, with an example you can copy: coding agents, my own tools, search, Git, languages and cloud.",
  alternates: { canonical: "/learn/commands" },
};

/* ----------------------------------------------------------------------- Data */

const GROUPS: { category: CommandCategory; title: string; note: string }[] = [
  {
    category: "agents",
    title: "Start an agent",
    // Counted from the manifest, so this line can't outlive the roster it describes.
    note: `${defaultManifestAgents.length} agents are installed by default, and ${
      manifestAgents.length - defaultManifestAgents.length
    } more are there if you ask for them.`,
  },
  { category: "stack", title: "Run the flywheel", note: "The tools I wrote for working with a lot of agents at once." },
  { category: "search", title: "Find things", note: "In a file, in a folder, or anywhere you've been before." },
  { category: "git", title: "Git and GitHub", note: "Saving your work and sharing it." },
  { category: "system", title: "Get around the terminal", note: "Better versions of things you'll do all day." },
  { category: "languages", title: "Languages", note: "One command each for JavaScript, Python, Rust and Go." },
  { category: "cloud", title: "The cloud", note: "Deploying, databases and secrets." },
];

/** Worth listing here, though they aren't commands of their own in lib/commands.ts. */
const EXTRAS: CommandRef[] = [
  {
    name: "claude",
    fullName: "Claude Code, plain",
    description:
      "What `cc` runs. `cc` adds a larger Node memory limit and, in vibe mode, `--dangerously-skip-permissions`.",
    example: "claude --help",
    category: "agents",
    docsUrl: "/learn/tools/claude-code",
  },
  {
    name: "codex",
    fullName: "Codex CLI, plain",
    description:
      "What `cod` runs. `cod` adds `--search`, the pinned model and effort and, in vibe mode, `--dangerously-bypass-approvals-and-sandbox`.",
    example: "codex --help",
    category: "agents",
    docsUrl: "/learn/tools/codex-cli",
  },
  {
    name: "gemini",
    fullName: "Gemini CLI (legacy)",
    description: "Retired. Use `agy`, or the old `gmi` shortcut.",
    example: "gemini --help",
    category: "agents",
    docsUrl: "/learn/tools/gemini-cli",
  },
  {
    name: "dcg test",
    fullName: "Try a command on DCG",
    description: "Says whether it would be blocked, without running it.",
    example: "dcg test 'git reset --hard' --explain",
    category: "stack",
    docsUrl: "/learn/tools/dcg",
  },
  {
    name: "dcg packs",
    fullName: "DCG's protection packs",
    description: "Lists what it guards: Git, databases, Kubernetes, cloud and more.",
    example: "dcg packs --enabled",
    category: "stack",
    docsUrl: "/learn/tools/dcg",
  },
  {
    name: "dcg allow-once",
    fullName: "Let one command through DCG",
    description: "Takes the short code from the message that blocked it.",
    example: "dcg allow-once 123456",
    category: "stack",
    docsUrl: "/learn/tools/dcg",
  },
  {
    name: "gh",
    fullName: "GitHub CLI",
    description: "Creates repos, opens pull requests and reads issues on GitHub.",
    example: "gh auth status",
    category: "git",
  },
];

const sentences = new Map(tldrJobs.flatMap((job) => job.tools.map((tool) => [tool.cliName, tool.sentence])));

/** Generated descriptions repeat the name at the start ("giil - …") or the end ("… (giil)"). */
function tidy(description: string): string {
  const text = description.replace(/^[^-]{2,45} - /, "").replace(/ \([a-z0-9_]+\)$/, "");
  return text.charAt(0).toUpperCase() + text.slice(1).replace(/\.$/, "").concat(".");
}

const toId = (name: string) => name.toLowerCase().replace(/[^a-z0-9]+/g, "-");

/** What fits on a key: the name, or a short alias when the name is a long one. */
function toCap({ name, aliases = [] }: CommandRef): string | null {
  if (name.includes(" ")) return null;
  return name.length > 12 ? (aliases.find((alias) => alias.length < 12) ?? name) : name;
}

const ORDERED = GROUPS.map(({ category, title, note }) => {
  const extras = EXTRAS.filter((command) => command.category === category);
  const commands = ALL_COMMANDS.filter((command) => command.category === category);
  // "dcg test" goes right after "dcg"; the rest go last.
  const parent = (command: CommandRef) => commands.find(({ name }) => command.name.startsWith(`${name} `));
  return {
    id: toId(title),
    title,
    note,
    commands: [
      ...commands.flatMap((command) => [command, ...extras.filter((extra) => parent(extra) === command)]),
      ...extras.filter((extra) => !parent(extra)),
    ],
  };
});

const TOTAL = ORDERED.reduce((sum, group) => sum + group.commands.length, 0);

let place = 0;
const COMMAND_GROUPS: CommandGroup[] = ORDERED.map((group) => ({
  ...group,
  commands: group.commands.map(
    (command): CommandEntry => ({
      id: toId(command.name),
      name: command.name,
      cap: toCap(command),
      fullName: command.fullName,
      description: sentences.get(command.name) ?? tidy(command.description),
      example: command.example,
      aliases: command.aliases ?? [],
      docs: command.docsUrl ?? null,
      rgb: spectrumRgb(place++ / (TOTAL - 1)),
    }),
  ),
}));

/* ----------------------------------------------------------------------- Page */

export default function CommandReferencePage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <CommandReference groups={COMMAND_GROUPS}>
          <h1>
            <span>{TOTAL} commands</span> <Spectrum>worth knowing.</Spectrum>
          </h1>
          <p className={home.lede}>
            The installer sets these up for you, apart from a few optional extras. Press a key to
            jump to one, or search, then copy the example and change it to suit you.
          </p>
        </CommandReference>

        <section id="compatible-agents" className={home.section} aria-labelledby="agents-title">
          <h2 id="agents-title" className={`${home.title} max-w-[60rem]`}>
            Which agents <Spectrum>can I use?</Spectrum>
          </h2>
          <p className={home.lede}>
            Every coding agent the installer knows about, and how to turn each one on.
          </p>
          <AgentRoster variant="glass" className="mt-9" />
        </section>

        <section className={story.finale} aria-labelledby="get-started">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="get-started" className={`${home.title} max-w-[52rem]`}>
            Nothing to type them into? <Spectrum>Get a server.</Spectrum>
          </h2>
          <div className="mt-10 grid justify-items-center gap-7">
            <Link href="/wizard/os-selection" className={home.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <Link href="/learn" className={home.link}>
              Learn them one at a time
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
