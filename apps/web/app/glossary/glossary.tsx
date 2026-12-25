"use client";

import { ArrowDown, ArrowRight } from "lucide-react";
import { type CSSProperties, memo, type ReactNode, useMemo, useRef } from "react";
import home from "@/components/home/home.module.css";
import { PageLink as Link } from "@/components/page-link";
import { Catalog, CatalogEntry, findSentence, showEntry, useCatalogSearch, useEntryLinks } from "@/components/ui/catalog";
import { Rich } from "@/components/ui/rich-text";
import { useTour } from "@/lib/hooks/useTour";
import { type JargonTerm, jargonDictionary } from "@/lib/jargon";
import { cn, spectrumRgb } from "@/lib/utils";
import styles from "./glossary.module.css";
import { SplitFlap } from "./split-flap";

/* ----------------------------------------------------------------------- Data */

/** In the order I'd explain them, each group and each term leaning on the ones before it. */
const GROUPS: { id: string; title: string; note: string; keys: string[] }[] = [
  {
    id: "your-server",
    title: "Your server",
    note: "The computer you'll rent, and what's inside it.",
    keys: ["vps", "cloud-server", "data-center", "vcpu", "ram", "nvme", "linux", "ubuntu", "lts", "root-user", "ubuntu-user", "sudo", "chmod"],
  },
  {
    id: "getting-connected",
    title: "Getting connected",
    note: "How your laptop talks to that computer without anyone listening in.",
    keys: ["ssh", "ssh-key", "public-key", "private-key", "passphrase", "ed25519", "fingerprint", "ip-address", "hostname", "port", "curl"],
  },
  {
    id: "the-terminal",
    title: "The terminal",
    note: "Where you'll type things, and what makes it a nicer place to be.",
    keys: [
      "terminal", "cli", "bash", "zsh", "oh-my-zsh", "powerlevel10k", "tmux", "session", "script", "one-liner", "environment-variable",
      "unix-philosophy", "ripgrep", "fzf", "zoxide", "atuin", "lsd", "direnv",
    ],
  },
  {
    id: "working-with-ai",
    title: "Working with AI",
    note: "The models, the agents built on them, and the words people use about both.",
    keys: [
      "llm", "prompt", "token", "context-window", "extended-thinking", "agentic", "ai-agents", "autonomous", "parallel-agents", "mcp",
      "claude-code", "codex", "antigravity-cli", "gemini-cli",
    ],
  },
  {
    id: "the-flywheel",
    title: "The flywheel",
    note: "My own tools, and the idea that holds them together.",
    keys: ["flywheel", "ntm", "agent-mail", "beads", "ru", "commit-sweep", "parallel-sync", "dcg", "protection-pack", "srps", "stream-deck"],
  },
  {
    id: "writing-code",
    title: "Writing code",
    note: "What a project is made of, and the tools that build it.",
    keys: [
      "codebase", "repository", "git", "github", "clone", "lazygit", "open-source", "configuration", "json", "runtime", "dependency",
      "package-manager", "bun", "node", "python", "uv", "rust", "cargo", "go", "idempotent", "sha256",
    ],
  },
  {
    id: "putting-it-live",
    title: "Putting it live",
    note: "Getting what you've made in front of other people.",
    keys: [
      "deployment", "production", "environment", "ci-cd", "webhook", "api", "api-key", "rate-limits", "sso", "postgresql", "supabase",
      "wrangler", "vault",
    ],
  },
];

const LEARN_MORE: Record<string, { href: string; label: string }> = {
  ssh: { href: "/learn/ssh-basics", label: "Take the SSH lesson" },
  "ssh-key": { href: "/wizard/generate-ssh-key", label: "Make your SSH key" },
  vps: { href: "/wizard/rent-vps", label: "Rent a VPS" },
  tmux: { href: "/learn/tmux-basics", label: "Take the tmux lesson" },
  ntm: { href: "/learn/ntm-core", label: "Take the NTM lesson" },
  "agent-mail": { href: "/learn/flywheel-loop", label: "Take the flywheel lesson" },
  beads: { href: "/learn/flywheel-loop", label: "Take the flywheel lesson" },
  codex: { href: "/learn/agent-commands", label: "Take the agents lesson" },
  "claude-code": { href: "/learn/agent-commands", label: "Take the agents lesson" },
  "gemini-cli": { href: "/learn/agent-commands", label: "Take the agents lesson" },
};

interface Entry extends JargonTerm {
  id: string;
  /** Its place on the spectrum, as "r, g, b". */
  rgb: string;
}

const placed = new Set(GROUPS.flatMap((group) => group.keys));
const rest = Object.keys(jargonDictionary).filter((key) => !placed.has(key));
const COUNT = Object.keys(jargonDictionary).length;

let place = 0;
/** A term added to the dictionary later still shows up, at the end, until it's given a group. */
const SECTIONS = [...GROUPS, { id: "everything-else", title: "Everything else", note: "", keys: rest }]
  .map(({ keys, ...group }) => ({
    ...group,
    entries: keys
      .filter((key) => key in jargonDictionary)
      .map((key): Entry => ({ ...jargonDictionary[key], id: key, rgb: spectrumRgb(place++ / (COUNT - 1)) })),
  }))
  .filter((group) => group.entries.length > 0);

const ENTRIES = SECTIONS.flatMap((group) => group.entries);
const FIRST = ENTRIES.findIndex((entry) => entry.id === "ssh");

interface Match {
  /** 0 for its exact name, going up as the match gets weaker. */
  rank: number;
  /** The sentence that matched, when it's one the closed entry doesn't show. */
  because: string | null;
}

function match({ id, term, short, long, analogy = "", why = "" }: Entry, query: string): Match | null {
  const names = [term.toLowerCase(), id.replaceAll("-", " ")];
  if (names.includes(query)) return { rank: 0, because: null };
  if (names.some((name) => name.startsWith(query))) return { rank: 1, because: null };
  if (names.some((name) => name.includes(query))) return { rank: 2, because: null };
  if (short.toLowerCase().includes(query)) return { rank: 3, because: null };
  const because = findSentence([long, why, analogy], query);
  return because === null ? null : { rank: 4, because };
}

/* ---------------------------------------------------------------------- Board */

/** The split-flap board. It moves on by itself until you take over, by searching or asking for the next word. */
const Board = memo(function Board({ found }: { found: Entry | null }) {
  const stageRef = useRef<HTMLDivElement>(null);
  const { turn, goTo, hold } = useTour(stageRef, { every: 5500, paused: found !== null });
  // A stride rather than one after another, so each word comes from a different group.
  const entry = found ?? ENTRIES[(FIRST + turn * 37) % ENTRIES.length];

  const open = (event: React.MouseEvent) => {
    event.preventDefault();
    showEntry(entry.id);
  };

  return (
    <div ref={stageRef} className={styles.stage} style={{ "--c": `rgb(${entry.rgb})` } as CSSProperties} {...hold}>
      <a href={`#${entry.id}`} aria-hidden="true" tabIndex={-1} draggable={false} className={styles.board} onClick={open}>
        <SplitFlap term={entry.term} meaning={entry.short} rgb={entry.rgb} quick={found !== null} />
      </a>
      <div className={styles.caption}>
        <a href={`#${entry.id}`} onClick={open}>
          More about {entry.term}
          <ArrowDown aria-hidden="true" />
        </a>
        <button type="button" hidden={found !== null} onClick={() => goTo(turn + 1)}>
          Next word
        </button>
      </div>
    </div>
  );
});

/* ---------------------------------------------------------------------- Entry */

const Definition = memo(function Definition({
  entry,
  hidden,
  because,
}: {
  entry: Entry;
  hidden: boolean;
  because: string | null;
}) {
  const more = LEARN_MORE[entry.id];
  return (
    <CatalogEntry id={entry.id} colour={`rgb(${entry.rgb})`} title={entry.term} lead={<p>{entry.short}</p>} because={because} hidden={hidden}>
      <div className={styles.inside}>
        <p>
          <Rich>{entry.long}</Rich>
        </p>
        {entry.analogy && (
          <div className={styles.analogy}>
            <h4>Think of it like this</h4>
            <p>
              <Rich>{entry.analogy}</Rich>
            </p>
          </div>
        )}
        {entry.why && (
          <div>
            <h4>Why it matters</h4>
            <p>
              <Rich>{entry.why}</Rich>
            </p>
          </div>
        )}
        {(more || entry.related) && (
          <div className={styles.links}>
            {more && (
              <Link href={more.href} className={styles.more}>
                {more.label}
                <ArrowRight aria-hidden="true" />
              </Link>
            )}
            {entry.related
              ?.filter((key) => key in jargonDictionary)
              .map((key) => (
                <a
                  key={key}
                  href={`#${key}`}
                  onClick={(event) => {
                    event.preventDefault();
                    showEntry(key);
                  }}
                >
                  {jargonDictionary[key].term}
                </a>
              ))}
          </div>
        )}
      </div>
    </CatalogEntry>
  );
});

export function Glossary({ children }: { children: ReactNode }) {
  const search = useCatalogSearch();
  useEntryLinks(search.clear);

  const query = search.query.trim().toLowerCase();
  const matches = useMemo(
    () => new Map(ENTRIES.flatMap((entry) => {
      const found = query ? match(entry, query) : { rank: 0, because: null };
      return found ? [[entry.id, found] as const] : [];
    })),
    [query],
  );
  const best = useMemo(() => {
    if (!query || matches.size === 0) return null;
    const rank = (entry: Entry) => matches.get(entry.id)?.rank ?? Infinity;
    return ENTRIES.reduce((a, b) => (rank(b) < rank(a) ? b : a));
  }, [matches, query]);
  const groups = useMemo(
    () =>
      SECTIONS.map(({ id, title, note, entries }) => ({
        id,
        title,
        note,
        count: entries.length,
        hidden: !entries.some((entry) => matches.has(entry.id)),
        children: entries.map((entry) => (
          <Definition key={entry.id} entry={entry} hidden={!matches.has(entry.id)} because={matches.get(entry.id)?.because ?? null} />
        )),
      })),
    [matches],
  );

  return (
    <>
      <section className={styles.hero}>
        <div className={cn(home.gutter, styles.heroGrid)}>
          <div className={styles.copy}>{children}</div>
          <Board found={best} />
        </div>
      </section>

      <Catalog
        label="Search glossary terms"
        search={search}
        groupsLabel="Kinds of term"
        noun="terms"
        found={matches.size}
        total={ENTRIES.length}
        groups={groups}
        nothing={
          <>
            I haven&apos;t written up &ldquo;{search.query.trim()}&rdquo; yet. Try a shorter word, or one of
            the groups.
          </>
        }
      />
    </>
  );
}
