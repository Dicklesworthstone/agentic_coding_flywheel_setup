"use client";

import { type CSSProperties, type KeyboardEvent, type ReactNode, useRef, useState } from "react";
import { cn } from "@/lib/utils";

/**
 * The landing page's product scene: the tmux session you end up working in.
 * The layout is the real one (acfs/tmux/tmux.conf puts the status bar on top
 * and numbers windows from 1), so the status bar doubles as the tab list. The
 * phase names are the installer's own (install.sh log_step calls) and the
 * bead rows use `br list`'s format. The project, beads and messages are made
 * up, and the caption says so.
 */

type WindowId = "swarm" | "install" | "tasks" | "mail";

const line = (index: number) => ({ "--line": index }) as CSSProperties;

const PHASES = [
  ["Normalizing user account", "ubuntu user, SSH keys, sudo"],
  ["Setting up filesystem", "/data/projects"],
  ["Setting up shell", "zsh, oh-my-zsh, powerlevel10k"],
  ["Installing CLI tools", "ripgrep, fzf, lazygit"],
  ["Installing language runtimes", "bun, uv, rust, go"],
  ["Installing coding agents", "claude, codex, agy"],
  ["Installing cloud & database tools", "postgres, wrangler, vercel"],
  ["Installing Agent Flywheel stack", "ntm, agent mail, br, bv, ubs"],
  ["Finalizing installation", "tmux.conf, agent guide"],
] as const;

function InstallWindow() {
  return (
    <div className="p-4 sm:p-6">
      <p className="session-line break-words" style={line(0)}>
        <span className="text-green">$ </span>
        curl -fsSL https://agent-flywheel.com/install | bash
      </p>
      <ol className="mt-3 space-y-1.5 sm:mt-4 sm:space-y-2">
        {PHASES.map(([phase, detail], i) => (
          <li
            key={phase}
            className="session-line grid grid-cols-[3.25rem_minmax(0,1fr)] sm:grid-cols-[3.75rem_minmax(0,1fr)_minmax(0,1fr)]"
            style={line(i + 1)}
          >
            <span className="text-primary">[{i + 1}/9]</span>
            <span>{phase}...</span>
            <span className="text-muted-foreground max-sm:hidden">{detail}</span>
          </li>
        ))}
      </ol>
      <p className="session-line mt-3 text-green sm:mt-4" style={line(11)}>
        ✔ Ready. Run &apos;onboard&apos; for the tutorial.
      </p>
    </div>
  );
}

interface AgentPane {
  tag: string;
  agent: string;
  bead: string;
  tone: string;
  lines: readonly string[];
  now: string;
}

const PANES: readonly AgentPane[] = [
  {
    tag: "cc",
    agent: "Claude Code",
    bead: "bd-14",
    tone: "text-amber",
    lines: ["Reserved src/auth/**", "Read 6 files", "Edited src/auth/session.ts"],
    now: "Running the session tests",
  },
  {
    tag: "cod",
    agent: "Codex",
    bead: "bd-17",
    tone: "text-green",
    lines: ["Reserved src/api/**", "Edited src/api/notes.ts", "Edited src/api/schema.ts"],
    now: "Adding pagination to GET /notes",
  },
  {
    tag: "agy",
    agent: "Antigravity",
    bead: "bd-19",
    tone: "text-primary",
    lines: ["Reserved src/ui/list/**", "Read the plan, section 4", "Edited NoteList.tsx"],
    now: "Checking the empty state",
  },
  {
    tag: "cc",
    agent: "Claude Code",
    bead: "bd-12",
    tone: "text-amber",
    lines: ["Reviewing bd-12 with fresh eyes", "ubs: 0 critical, 1 warning", "Fixed an unclosed handle"],
    now: "Closing bd-12, then br ready",
  },
];

function SwarmWindow() {
  return (
    <div className="grid h-full divide-y divide-border sm:grid-cols-2 sm:divide-y-0">
      {PANES.map((pane, p) => (
        <div
          key={pane.bead}
          className={cn(
            "min-w-0 px-4 py-3 sm:p-5",
            p % 2 === 1 && "sm:border-l sm:border-border",
            p > 1 && "sm:border-t sm:border-border",
          )}
        >
          <p className="flex items-baseline justify-between gap-3">
            <span>
              <span className={cn("font-bold", pane.tone)}>{pane.tag}</span>
              <span className="text-muted-foreground"> {pane.agent}</span>
            </span>
            <span className="text-muted-foreground">{pane.bead}</span>
          </p>
          {/* A phone is one pane wide, so it shows the lead agent in full and
              the rest zoomed out to what they are doing now. */}
          <ul className={cn("mt-2 space-y-1.5 sm:mt-3", p > 0 && "max-sm:hidden")}>
            {pane.lines.map((text, i) => (
              <li
                key={text}
                className="session-line truncate text-muted-foreground"
                style={line(p * 2 + i)}
              >
                <span className="text-green">✔ </span>
                {text}
              </li>
            ))}
          </ul>
          <p className="session-line mt-1.5 truncate" style={line(p * 2 + 3)}>
            <span className={pane.tone}>› </span>
            {pane.now}
          </p>
        </div>
      ))}
    </div>
  );
}

const BEADS = [
  { id: "bd-12", state: "✓", tone: "text-green", kind: "task", title: "Create the notes schema and migrations" },
  { id: "bd-14", state: "◐", tone: "text-amber", kind: "feature", title: "Sign in and stay signed in" },
  { id: "bd-17", state: "◐", tone: "text-amber", kind: "feature", title: "Notes API with pagination" },
  { id: "bd-19", state: "◐", tone: "text-amber", kind: "feature", title: "Note list with an empty state" },
  { id: "bd-21", state: "○", tone: "text-muted-foreground", kind: "feature", title: "Search across notes", waits: "bd-17" },
  { id: "bd-22", state: "○", tone: "text-muted-foreground", kind: "task", title: "End-to-end test of the first session", waits: "bd-14, bd-19" },
] as const;

function TasksWindow() {
  return (
    <div className="p-4 sm:p-6">
      <p className="session-line" style={line(0)}>
        <span className="text-green">$ </span>br list
      </p>
      <ul className="mt-3 space-y-2.5 sm:mt-4 sm:space-y-2">
        {BEADS.map((bead, i) => (
          <li
            key={bead.id}
            className="session-line grid grid-cols-[1.25rem_3.75rem_minmax(0,1fr)] sm:grid-cols-[1.5rem_4.25rem_6rem_minmax(0,1fr)_auto]"
            style={line(i + 1)}
          >
            <span className={bead.tone}>{bead.state}</span>
            <span className="text-primary">{bead.id}</span>
            <span className="text-muted-foreground max-sm:hidden">[{bead.kind}]</span>
            <span className={cn("min-w-0", bead.state === "✓" && "text-muted-foreground line-through")}>
              {bead.title}
              {"waits" in bead && (
                <span className="block text-muted-foreground sm:hidden">waits for {bead.waits}</span>
              )}
            </span>
            {"waits" in bead && (
              <span className="pl-4 text-muted-foreground max-sm:hidden">waits for {bead.waits}</span>
            )}
          </li>
        ))}
      </ul>
      <p className="session-line mt-4 text-muted-foreground" style={line(8)}>
        ✓ done&ensp;◐ an agent has it&ensp;○ waiting its turn
      </p>
    </div>
  );
}

const MESSAGES = [
  {
    from: "BlueLake",
    to: "GreenCastle",
    subject: "[bd-17] Response shape for GET /notes",
    body: "Returning { items, nextCursor }. The list can render from that now.",
  },
  {
    from: "GreenCastle",
    to: "BlueLake",
    subject: "Re: [bd-17] Response shape for GET /notes",
    body: "Good. I am in src/ui/list only and will not touch src/api.",
  },
  {
    from: "RedStone",
    to: "BlueLake",
    subject: "[bd-12] Review finding",
    body: "The migration left a handle open on failure. Fixed, with a test.",
  },
] as const;

function MailWindow() {
  return (
    <ol className="divide-y divide-border">
      {MESSAGES.map((message, i) => (
        <li key={message.body} className="session-line px-4 py-3.5 sm:px-6 sm:py-4" style={line(i * 2)}>
          <p className="text-muted-foreground">
            <span className="font-bold text-primary">{message.from}</span> → {message.to}
          </p>
          <p className="mt-1 break-words font-bold">{message.subject}</p>
          <p className="mt-1 break-words text-muted-foreground">{message.body}</p>
        </li>
      ))}
    </ol>
  );
}

const WINDOWS: readonly {
  id: WindowId;
  name: string;
  /** What a newcomer is looking at, in plain words. */
  caption: string;
  body: ReactNode;
}[] = [
  {
    id: "install",
    name: "install",
    caption: "One command sets up the server in nine phases. If one fails, run it again and it resumes there.",
    body: <InstallWindow />,
  },
  {
    id: "swarm",
    name: "swarm",
    caption: "Several agents work on the same project at once, each on its own task and its own files.",
    body: <SwarmWindow />,
  },
  {
    id: "tasks",
    name: "tasks",
    caption: "Your plan becomes a list of small tasks, called beads, that know which ones have to come first.",
    body: <TasksWindow />,
  },
  {
    id: "mail",
    name: "mail",
    caption: "Agents reserve files and message each other, so they do not overwrite one another's work.",
    body: <MailWindow />,
  },
];

export function SessionScene({ className }: { className?: string }) {
  const [active, setActive] = useState<WindowId>("swarm");
  const tabs = useRef<(HTMLButtonElement | null)[]>([]);
  const current = WINDOWS.find((entry) => entry.id === active) ?? WINDOWS[0];

  // Standard tab-list keys: arrows wrap, Home and End jump.
  const onKeyDown = (event: KeyboardEvent<HTMLButtonElement>, index: number) => {
    const last = WINDOWS.length - 1;
    const next = {
      ArrowRight: index === last ? 0 : index + 1,
      ArrowLeft: index === 0 ? last : index - 1,
      Home: 0,
      End: last,
    }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    setActive(WINDOWS[next].id);
    tabs.current[next]?.focus();
  };

  return (
    <figure className={className}>
      <div className="dark session-frame overflow-hidden font-mono text-[0.8125rem] leading-relaxed sm:text-sm">
        <div className="flex items-stretch border-b border-border bg-card">
          <span className="hidden items-center border-r border-border px-4 font-bold text-primary sm:flex">
            notes
          </span>
          <div role="tablist" aria-label="Session windows" className="flex min-w-0 flex-1">
            {WINDOWS.map((entry, i) => {
              const selected = entry.id === active;
              return (
                <button
                  key={entry.id}
                  ref={(node) => {
                    tabs.current[i] = node;
                  }}
                  type="button"
                  role="tab"
                  id={`session-tab-${entry.id}`}
                  aria-selected={selected}
                  aria-controls="session-panel"
                  tabIndex={selected ? 0 : -1}
                  onClick={() => setActive(entry.id)}
                  onKeyDown={(event) => onKeyDown(event, i)}
                  className={cn(
                    "relative min-h-12 flex-1 px-1 text-center transition-colors sm:flex-none sm:px-5",
                    "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                    selected
                      ? "bg-[oklch(0.1_0.012_260)] font-bold text-foreground after:absolute after:inset-x-0 after:top-0 after:h-0.5 after:bg-primary"
                      : "text-muted-foreground hover:text-foreground",
                  )}
                >
                  <span aria-hidden="true" className="max-sm:hidden">
                    {i + 1}:
                  </span>
                  {entry.name}
                </button>
              );
            })}
          </div>
          <span className="hidden items-center px-4 text-muted-foreground md:flex">ubuntu@vps</span>
        </div>
        {/* One height for every window, so switching never moves the page. */}
        <div
          key={active}
          role="tabpanel"
          id="session-panel"
          aria-labelledby={`session-tab-${active}`}
          tabIndex={0}
          className="h-[23.5rem] overflow-y-auto focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:h-[24.5rem]"
        >
          {current.body}
        </div>
      </div>
      <figcaption className="mt-4 text-[0.9375rem] leading-relaxed text-muted-foreground max-sm:min-h-[3lh]">
        <span aria-live="polite" className="text-foreground">
          {current.caption}
        </span>{" "}
        Example project.
      </figcaption>
    </figure>
  );
}
