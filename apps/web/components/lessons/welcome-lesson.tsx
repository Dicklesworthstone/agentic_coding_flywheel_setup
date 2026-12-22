"use client";

import { BookOpen, Bot, ChevronRight, Code2, Layers, Terminal, Wrench, Zap } from "lucide-react";
import { useCallback, useState } from "react";
import { cn } from "@/lib/utils";
import {
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  StepList,
  TipBox,
} from "./lesson-components";

export function WelcomeLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Understand what you have and what you&apos;re about to learn.</GoalBanner>

      {/* What You Now Have Section */}
      <Section title="What You Now Have" icon={<Zap className="h-5 w-5" />} delay={0.1}>
        <Paragraph highlight>
          Your VPS is now an <Highlight>agentic engineering workstation</Highlight>. This is what is
          installed on it:
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Terminal className="h-5 w-5" />}
            title="Terminal"
            description="zsh, Oh My Zsh, and Powerlevel10k, already configured"
          />
          <FeatureCard
            icon={<Wrench className="h-5 w-5" />}
            title="Modern CLI Tools"
            description="lsd, bat, ripgrep, fzf, and zoxide"
          />
          <FeatureCard
            icon={<Code2 className="h-5 w-5" />}
            title="Language Runtimes"
            description="JavaScript (Bun), Python (uv), Rust, and Go"
          />
          <FeatureCard
            icon={<Bot className="h-5 w-5" />}
            title="Three Coding Agents"
            description="Claude Code (cc), Codex CLI (cod), and Antigravity CLI (agy)"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* The Mental Model Section */}
      <Section title="The Mental Model" icon={<Layers className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          Your laptop is just the <Highlight>remote control</Highlight>. The real work happens on
          the VPS, and it keeps going in tmux when your SSH connection drops.
        </Paragraph>

        <InteractiveArchitecture />
      </Section>

      <Divider />

      {/* What This Tutorial Will Teach You */}
      <Section title="What You'll Learn" icon={<BookOpen className="h-5 w-5" />} delay={0.3}>
        <StepList
          steps={[
            {
              title: "Linux basics",
              description: "Navigating the filesystem with confidence",
            },
            {
              title: "SSH fundamentals",
              description: "Staying connected to your VPS",
            },
            {
              title: "tmux essentials",
              description: "Persistent sessions that survive disconnects",
            },
            {
              title: "Agent commands",
              description: "Talking to Claude, Codex, and Antigravity",
            },
            {
              title: "NTM",
              description: "Orchestrating multiple agents at once",
            },
            {
              title: "The flywheel workflow",
              description: "Putting it all together",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Tip */}
      <TipBox variant="tip">
        If you ever break something, you can delete this VPS and re-run ACFS.
      </TipBox>
    </div>
  );
}

// =============================================================================
// INTERACTIVE ARCHITECTURE - Layered ACFS system explorer
// =============================================================================

interface ArchLayer {
  id: string;
  label: string;
  components: ArchComponent[];
}

interface ArchComponent {
  id: string;
  name: string;
  shortName: string;
  description: string;
  commands: string[];
  dependencies: string[];
  status: "active" | "ready" | "standby";
}

const archLayers: ArchLayer[] = [
  {
    id: "infrastructure",
    label: "VPS Infrastructure",
    components: [
      {
        id: "ubuntu",
        name: "Ubuntu LTS (26.04, 24.04 or 22.04)",
        shortName: "Ubuntu",
        description:
          "The base operating system running on your VPS. Ubuntu LTS provides a stable, well-supported foundation with long-term security updates.",
        commands: ["lsb_release -a", "uname -r", "uptime"],
        dependencies: [],
        status: "active",
      },
      {
        id: "ssh",
        name: "SSH Server (OpenSSH)",
        shortName: "SSH",
        description:
          "Secure Shell daemon that accepts encrypted connections from your laptop. All traffic between your machine and the VPS flows through this encrypted tunnel.",
        commands: ["ssh user@vps", "ssh-keygen", "ssh-copy-id"],
        dependencies: ["ubuntu"],
        status: "active",
      },
      {
        id: "firewall",
        name: "UFW Firewall",
        shortName: "UFW",
        description:
          "Ubuntu's built-in firewall. ACFS does not enable or configure it; if you turn it on, allow SSH (22) first so you don't lock yourself out.",
        commands: ["sudo ufw status", "sudo ufw allow 22"],
        dependencies: ["ubuntu"],
        status: "standby",
      },
    ],
  },
  {
    id: "shell",
    label: "Shell & Terminal",
    components: [
      {
        id: "zsh",
        name: "Zsh + Oh My Zsh",
        shortName: "Zsh",
        description:
          "Z Shell with the Oh My Zsh framework and Powerlevel10k theme. Gives you autocomplete, syntax highlighting, and a themed prompt.",
        commands: ['getent passwd "$USER" | cut -d: -f7', "omz update"],
        dependencies: ["ubuntu"],
        status: "active",
      },
      {
        id: "tmux",
        name: "tmux Sessions",
        shortName: "tmux",
        description:
          "Terminal multiplexer that keeps sessions alive when SSH disconnects. Your agents keep running no matter what happens to your connection.",
        commands: ["tmux new -s work", "tmux attach", "tmux ls"],
        dependencies: ["zsh"],
        status: "active",
      },
      {
        id: "acfs-shell",
        name: "ACFS Shell Extensions",
        shortName: "acfs.zshrc",
        description:
          "Custom shell aliases and functions loaded by ACFS. Provides shortcuts like cc, cod, agy and all the acfs subcommands.",
        commands: ["source ~/.acfs/zsh/acfs.zshrc", "acfs help"],
        dependencies: ["zsh"],
        status: "active",
      },
    ],
  },
  {
    id: "devtools",
    label: "Dev Tools",
    components: [
      {
        id: "cli-tools",
        name: "Modern CLI (lsd, bat, rg, fzf)",
        shortName: "CLI Tools",
        description:
          "Faster, more readable replacements for the defaults: lsd for ls, bat for cat, ripgrep for grep, and fzf for fuzzy finding.",
        commands: ["lsd -la", "bat file.ts", "rg 'pattern'", "fzf"],
        dependencies: ["zsh"],
        status: "active",
      },
      {
        id: "runtimes",
        name: "Language Runtimes",
        shortName: "Runtimes",
        description: "Bun (JavaScript/TypeScript), Python via uv, Rust via rustup, and Go.",
        commands: ["bun --version", "uv python list", "rustc --version", "go version"],
        dependencies: ["ubuntu"],
        status: "active",
      },
      {
        id: "git",
        name: "Git + GitHub CLI",
        shortName: "Git+gh",
        description:
          "Version control with Git and the GitHub CLI (gh) for PRs, issues, and repo management directly from the terminal.",
        commands: ["git status", "gh pr create", "gh repo clone"],
        dependencies: ["ubuntu"],
        status: "active",
      },
    ],
  },
  {
    id: "agents",
    label: "Coding Agents",
    components: [
      {
        id: "claude",
        name: "Claude Code (Anthropic)",
        shortName: "cc",
        description:
          "Anthropic's agentic coding tool. The most capable agent for complex refactoring, architecture decisions, and multi-file changes.",
        commands: ["cc", "cc 'fix the login bug'", "cc --resume"],
        dependencies: ["tmux", "runtimes", "git"],
        status: "active",
      },
      {
        id: "codex",
        name: "Codex CLI (OpenAI)",
        shortName: "cod",
        description:
          "OpenAI's command-line coding agent, running GPT-6.3 Astra. Great for quick edits and code generation.",
        commands: ["cod", "cod 'add unit tests'"],
        dependencies: ["tmux", "runtimes", "git"],
        status: "ready",
      },
      {
        id: "antigravity",
        name: "Antigravity CLI (Google)",
        shortName: "agy",
        description:
          "Google's coding assistant, pinned to Gemini 4 Neon (XHigh). Excellent for research-heavy tasks, fresh-eyes review, and large codebases. (Successor to the retired Gemini CLI / gmi.)",
        commands: ["agy", "agy -p 'explain this codebase'"],
        dependencies: ["tmux", "runtimes", "git"],
        status: "ready",
      },
    ],
  },
  {
    id: "coordination",
    label: "Coordination Stack",
    components: [
      {
        id: "ntm",
        name: "NTM (Named Tmux Manager)",
        shortName: "ntm",
        description:
          "The orchestrator. Launches multiple agents in parallel tmux panes so you can run Claude, Codex, and Antigravity simultaneously on different tasks.",
        commands: [
          "ntm spawn myproject --cc=2 --cod=2",
          "ntm status myproject",
          "ntm kill myproject",
        ],
        dependencies: ["tmux", "claude", "codex", "antigravity"],
        status: "active",
      },
      {
        id: "beads",
        name: "Beads (Task Tracking)",
        shortName: "beads",
        description:
          "Lightweight task and issue tracker that lives in your repo as a JSONL file. Agents can read and update beads to coordinate work.",
        commands: ["br list", "br create 'task'"],
        dependencies: ["git"],
        status: "active",
      },
      {
        id: "agents-md",
        name: "AGENTS.md Protocol",
        shortName: "AGENTS.md",
        description:
          "A markdown file in your repo that tells every agent about the project, its coding conventions, and how to behave.",
        commands: ["cat AGENTS.md", "acfs newproj myproject"],
        dependencies: ["git"],
        status: "active",
      },
    ],
  },
  {
    id: "safety",
    label: "Safety Layer",
    components: [
      {
        id: "doctor",
        name: "acfs doctor",
        shortName: "doctor",
        description:
          "Diagnostic tool that checks your entire stack for problems: SSH keys, API keys, tool versions, tmux health, and more. Your first stop when something feels off.",
        commands: ["acfs doctor", "acfs doctor --fix"],
        dependencies: ["acfs-shell"],
        status: "active",
      },
      {
        id: "git-safety",
        name: "Git Safety Net",
        shortName: "Git Safety",
        description:
          "Automatic branch protection and commit hygiene. Agents work on branches, never directly on main. Easy to roll back any change.",
        commands: ["git log --oneline", "git diff", "git stash"],
        dependencies: ["git"],
        status: "active",
      },
      {
        id: "vps-reset",
        name: "VPS Reset Escape Hatch",
        shortName: "Reset",
        description:
          "If everything goes wrong, you can wipe the VPS and re-run the installer. Your code lives in Git, so what you have pushed is safe.",
        commands: ["install.sh", "acfs doctor"],
        dependencies: ["ubuntu"],
        status: "standby",
      },
    ],
  },
];

const allComponents = archLayers.flatMap((layer) => layer.components);

const STATUS = {
  active: { label: "Active", meaning: "running and healthy", dot: "bg-green" },
  ready: { label: "Ready", meaning: "installed, needs auth", dot: "bg-amber" },
  standby: { label: "Standby", meaning: "available if needed", dot: "bg-muted-foreground" },
} as const;

const terminalCommands = [
  { prompt: "~", cmd: "acfs status", output: "All systems nominal" },
  { prompt: "~", cmd: "ntm spawn myproject --cc=3", output: "Spawning 3 agent panes..." },
  { prompt: "~", cmd: "acfs doctor", output: "14/14 checks passed" },
  { prompt: "~", cmd: "cc 'fix the auth bug'", output: "Claude Code starting..." },
  { prompt: "~/proj", cmd: "br list", output: "3 open, 2 done" },
  { prompt: "~", cmd: "tmux ls", output: "work: 4 panes (attached)" },
];

const DETAIL_ID = "architecture-detail";

function InteractiveArchitecture() {
  const [selectedComponent, setSelectedComponent] = useState<string | null>(null);

  const handleComponentClick = useCallback((compId: string) => {
    setSelectedComponent((prev) => (prev === compId ? null : compId));
  }, []);

  const selected = allComponents.find((c) => c.id === selectedComponent) ?? null;

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 border-b border-border px-4 py-3">
        <h3 className="font-mono text-sm font-bold text-foreground">ACFS Architecture Explorer</h3>
        <p className="text-sm text-muted-foreground">Select a component for its details</p>
      </div>

      <div className="divide-y divide-border">
        {archLayers.map((layer) => (
          <div key={layer.id}>
            <div className="grid sm:grid-cols-[11.5rem_minmax(0,1fr)]">
              <p className="px-4 pt-3 text-sm font-semibold text-foreground sm:flex sm:items-center sm:py-0">
                {layer.label}
              </p>
              {/* The last column is wider on a phone: "acfs.zshrc" cannot wrap. */}
              <div className="grid grid-cols-[1fr_1fr_1.25fr] divide-x divide-border/50 sm:grid-cols-3 sm:border-l sm:border-border">
                {layer.components.map((comp) => {
                  const isSelected = comp.id === selectedComponent;
                  // What the selected component needs, and what needs it.
                  const isRelated =
                    selected !== null &&
                    (selected.dependencies.includes(comp.id) ||
                      comp.dependencies.includes(selected.id));

                  return (
                    <button
                      key={comp.id}
                      type="button"
                      aria-expanded={isSelected}
                      aria-controls={isSelected ? DETAIL_ID : undefined}
                      onClick={() => handleComponentClick(comp.id)}
                      className={cn(
                        "flex min-h-12 min-w-0 items-center gap-1.5 px-2 text-left font-mono text-xs transition-colors sm:gap-2 sm:px-3 sm:text-[0.8125rem]",
                        "first:max-sm:pl-4 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                        isSelected
                          ? "bg-muted font-bold text-primary"
                          : isRelated
                            ? "bg-muted text-foreground"
                            : "text-secondary-foreground hover:bg-muted hover:text-foreground",
                      )}
                    >
                      <span
                        aria-hidden="true"
                        className={cn("size-1.5 shrink-0 rounded-full", STATUS[comp.status].dot)}
                      />
                      <span className="min-w-0">{comp.shortName}</span>
                      <span className="sr-only">, {STATUS[comp.status].label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Opens under the row that was used, so a phone never has to
                scroll past the other layers to read it. */}
            {selected && layer.components.includes(selected) && (
              <ComponentDetail component={selected} onSelect={handleComponentClick} />
            )}
          </div>
        ))}
      </div>

      <dl className="flex flex-col gap-x-6 gap-y-1 border-t border-border px-4 py-3 text-sm sm:flex-row sm:flex-wrap">
        {Object.values(STATUS).map((status) => (
          <div key={status.label} className="flex items-center gap-2">
            <dt className="flex items-center gap-2 font-semibold text-foreground">
              <span aria-hidden="true" className={cn("size-1.5 rounded-full", status.dot)} />
              {status.label}
            </dt>
            <dd className="text-muted-foreground">{status.meaning}</dd>
          </div>
        ))}
      </dl>

      {/* What a few of the commands print */}
      <ul className="grid gap-x-8 gap-y-3 border-t border-border bg-background px-4 py-4 font-mono text-[0.8125rem] leading-relaxed sm:grid-cols-2">
        {terminalCommands.map(({ prompt, cmd, output }) => (
          <li key={cmd} className="min-w-0 [overflow-wrap:anywhere]">
            <p className="text-foreground">
              <span className="text-green">{prompt}</span>
              <span className="text-muted-foreground"> $ </span>
              {cmd}
            </p>
            <p className="text-muted-foreground">{output}</p>
          </li>
        ))}
      </ul>

      {/* How you reach it */}
      <div className="space-y-1.5 border-t border-border px-4 py-3 text-sm">
        <FlowLine
          steps={["Your laptop", "SSH tunnel", "tmux", "Agents"]}
          note="End-to-end encrypted"
        />
        <FlowLine steps={["NTM", "All agents"]} />
      </div>
    </div>
  );
}

function ComponentDetail({
  component,
  onSelect,
}: {
  component: ArchComponent;
  onSelect: (id: string) => void;
}) {
  const status = STATUS[component.status];

  return (
    <div
      id={DETAIL_ID}
      className="grid gap-x-8 gap-y-4 border-t border-border bg-background px-4 py-4 sm:grid-cols-2"
    >
      <div className="min-w-0">
        <h4 className="font-semibold leading-snug text-foreground">{component.name}</h4>
        <p className="mt-0.5 flex items-center gap-2 text-sm text-muted-foreground">
          <span aria-hidden="true" className={cn("size-1.5 rounded-full", status.dot)} />
          {status.label}: {status.meaning}
        </p>
        <p className="mt-2 text-sm leading-relaxed text-secondary-foreground">
          {component.description}
        </p>
      </div>

      <div className="min-w-0 space-y-4">
        <div>
          <h5 className="text-sm font-semibold text-foreground">Commands</h5>
          <ul className="mt-1 space-y-1 font-mono text-[0.8125rem] leading-relaxed text-foreground">
            {component.commands.map((cmd) => (
              <li key={cmd} className="[overflow-wrap:anywhere]">
                <span className="text-green">$ </span>
                {cmd}
              </li>
            ))}
          </ul>
        </div>

        {component.dependencies.length > 0 && (
          <div>
            <h5 className="text-sm font-semibold text-foreground">Depends on</h5>
            <div className="-ml-2 flex flex-wrap">
              {component.dependencies.map((depId) => (
                <button
                  key={depId}
                  type="button"
                  onClick={() => onSelect(depId)}
                  className="min-h-11 rounded-sm px-2 font-mono text-[0.8125rem] text-primary underline decoration-primary/40 underline-offset-4 hover:decoration-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:min-h-8"
                >
                  {allComponents.find((c) => c.id === depId)?.shortName ?? depId}
                </button>
              ))}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}

function FlowLine({ steps, note }: { steps: string[]; note?: string }) {
  return (
    <p className="flex flex-wrap items-center gap-x-1 gap-y-0.5 text-secondary-foreground">
      {steps.map((step, i) => (
        <span key={step} className="flex items-center gap-1 whitespace-nowrap">
          {i > 0 && (
            <ChevronRight className="size-3.5 shrink-0 text-muted-foreground" aria-hidden="true" />
          )}
          {step}
        </span>
      ))}
      {note && (
        <span className="text-muted-foreground max-sm:basis-full sm:ml-auto">{note}</span>
      )}
    </p>
  );
}
