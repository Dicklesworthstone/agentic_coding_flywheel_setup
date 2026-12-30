import { ArrowDown, ArrowRight, ArrowUpRight } from "lucide-react";
import type { CSSProperties, ReactNode } from "react";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { InstallCommand } from "@/components/home/install-command";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { PageLink } from "@/components/page-link";
import { CopyButton } from "@/components/ui/copy-button";
import { manifestModules } from "@/lib/generated/manifest-modules";
import { manifestTools } from "@/lib/generated/manifest-tools";
import { cn, spectrumRgb } from "@/lib/utils";
import { Desktop } from "./desktop";
import styles from "./omarchy.module.css";

const ARCH_NOTES_URL = "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup#omarchy-arch-support";
const INSTALL_COMMAND = "curl -fsSL https://agent-flywheel.com/install | bash";

const outside = { target: "_blank", rel: "noopener noreferrer" } as const;

/* ----------------------------------------------------------------------- Data */

/** What install.sh does on Ubuntu, and what it does instead where ACFS_DISTRO_FAMILY is "arch". */
const SWAPS: { what: string; ubuntu: ReactNode; arch: ReactNode }[] = [
  {
    what: "Packages",
    ubuntu: (
      <>
        <code>apt</code> and a few extra repositories
      </>
    ),
    arch: (
      <>
        <code>pacman</code>, from Arch&apos;s own repositories
      </>
    ),
  },
  {
    what: "Their names",
    ubuntu: (
      <>
        <code>dnsutils</code>, <code>gh</code>, <code>fd-find</code>
      </>
    ),
    arch: (
      <>
        <code>bind</code>, <code>github-cli</code>, <code>fd</code>
      </>
    ),
  },
  {
    what: "Prompt",
    ubuntu: "Oh My Zsh and Powerlevel10k",
    arch: (
      <>
        Yours, with your own <code>starship.toml</code>
      </>
    ),
  },
  {
    what: ".zshrc",
    ubuntu: "Mine, with yours kept as a backup",
    arch: "Yours, plus one line from me and a few from the tools",
  },
  {
    what: "Account",
    ubuntu: (
      <>
        A user called <code>ubuntu</code>, in the <code>sudo</code> group
      </>
    ),
    arch: (
      <>
        The one you&apos;re logged in as, in <code>wheel</code>
      </>
    ),
  },
  {
    what: "PostgreSQL, if you ask for it",
    ubuntu: "From the PostgreSQL project's repository",
    arch: (
      <>
        Arch&apos;s own package, set up with <code>initdb</code>
      </>
    ),
  },
];

/** What `acfs doctor` prints on Omarchy, shortened. The skipped ones are the point. */
const REPORT: { label: string; skipped?: string; fix?: string }[] = [
  { label: "zsh installed" },
  { label: "Oh My Zsh", skipped: "not used on Arch-family; existing prompt preserved" },
  { label: "Powerlevel10k", skipped: "not used on Arch-family" },
  { label: "zsh-autosuggestions", skipped: "not used on Arch-family" },
  { label: "zsh-syntax-highlighting", skipped: "not used on Arch-family" },
  { label: "acfs.zshrc sourced" },
  { label: "bun, uv, cargo, go" },
  { label: "claude, codex, agy" },
  { label: "ntm, am, br, bv, cass, cm, dcg, ru, ubs" },
  { label: "Tailscale", fix: "sudo tailscale up" },
];
const skippedCount = REPORT.filter((check) => check.skipped).length;
const passedCount = REPORT.filter((check) => !check.skipped && !check.fix).length;

interface Tool {
  name: string;
  about: string;
  /** Comes from Arch's repositories. */
  pacman?: true;
}

// Every entry is a program ACFS puts on your PATH. Names match cliName in
// lib/generated/manifest-tools.ts, which also says where each one's project
// is and whether it's installed without being asked for.
const TIERS: { id: string; title: string; note: string; tools: Tool[] }[] = [
  {
    id: "ten",
    title: "Learn these ten first",
    note: "A working day goes through all of them, in about this order.",
    tools: [
      { name: "ntm", about: "Named Tmux Manager: spawn and monitor agent sessions" },
      { name: "am", about: "MCP Agent Mail: messages and file reservations between agents" },
      { name: "br", about: "beads_rust: local-first issue tracking for agents" },
      { name: "bv", about: "Beads Viewer: which task to do next, and why" },
      { name: "cass", about: "Coding Agent Session Search: every past agent session, searchable" },
      { name: "cm", about: "CASS Memory System: procedural memory for agents" },
      { name: "ubs", about: "Ultimate Bug Scanner: static checks before every commit" },
      { name: "dcg", about: "Destructive Command Guard: blocks rm -rf and git reset --hard in agents" },
      { name: "ru", about: "Repo Updater: syncs all your repos, and has agents commit" },
      { name: "rch", about: "Remote Compilation Helper: sends cargo builds to other machines" },
    ],
  },
  {
    id: "stack",
    title: "The rest of my tools",
    note: "Each one plugs into those ten.",
    tools: [
      { name: "slb", about: "Simultaneous Launch Button: two-person rule for dangerous commands" },
      { name: "caam", about: "Coding Agent Account Manager: switch agent accounts in under 100ms" },
      { name: "fsfs", about: "FrankenSearch: search code by word and by meaning" },
      { name: "ee", about: "Eidetic Engine: durable local memory for agents" },
      { name: "pt", about: "Process Triage: find and kill runaway processes" },
      { name: "ms", about: "Meta Skill: skill management with MCP integration" },
      { name: "casr", about: "Cross-Agent Session Resumer: resume a Claude session in Codex, or the other way round" },
      { name: "dsr", about: "Doodlestein Self-Releaser: local cross-platform release builds" },
      { name: "asb", about: "Agent Settings Backup: git-versioned agent configs" },
      // Post-Compact Reminder (stack.pcr) isn't here because it's a Claude Code
      // hook that runs by itself, not something you type.
      { name: "pfr", about: "Power Failure Resumer: restart agent sessions after a reboot" },
      { name: "sbh", about: "Storage Ballast Helper: keeps some disk in reserve for when it fills up" },
      // sysmoni (stack.srps) isn't here because the manifest limits it to Ubuntu:
      // its own installer needs apt.
      { name: "fmd", about: "Franken Markdown: one binary turns Markdown into HTML and PDF" },
      { name: "pi", about: "Pi Agent: single-binary coding agent with local model support" },
      { name: "giil", about: "Get Image from Internet Link: iCloud, Dropbox, Google Photos and Drive shares, in the terminal" },
      { name: "csctf", about: "Chat Shared Conversation to File: AI chat share links, saved as Markdown" },
      { name: "xf", about: "X Archive Search: fast search over X/Twitter data archives" },
      { name: "toon", about: "Token-Optimized Object Notation: the same data as JSON in fewer tokens" },
      { name: "rano", about: "Network Observer: shows what AI CLIs send and receive" },
      { name: "mdwb", about: "Markdown Web Browser: fetch pages as Markdown for agents" },
      { name: "s2p", about: "Source to Prompt TUI: pack a repo into one prompt" },
      { name: "apr", about: "Automated Plan Reviser Pro: many passes over the same plan" },
      { name: "jfp", about: "JeffreysPrompts CLI: my prompt library" },
      { name: "brenner", about: "Brenner Bot: hypothesis-driven research sessions" },
      { name: "aadc", about: "ASCII Art Diagram Corrector: straightens the ASCII diagrams AI draws" },
      { name: "caut", about: "Coding Agent Usage Tracker: usage and costs across providers" },
      { name: "rust_proxy", about: "Rust Proxy: route chosen domains through another proxy" },
    ],
  },
  {
    id: "others",
    title: "The ones I didn't write",
    note: "Agents, languages and terminal tools that everything else leans on.",
    tools: [
      { name: "claude", about: "Claude Code, from Anthropic" },
      { name: "codex", about: "Codex CLI, from OpenAI" },
      { name: "agy", about: "Antigravity CLI, from Google" },
      { name: "opencode", about: "OpenCode agent CLI" },
      { name: "omp", about: "oh-my-pi: a coding agent with the IDE wired in" },
      { name: "grok", about: "Grok CLI, from xAI" },
      { name: "bun", about: "JavaScript runtime and package manager" },
      { name: "uv", about: "Python package manager" },
      { name: "cargo", about: "Rust, through rustup" },
      { name: "go", about: "Go toolchain", pacman: true },
      { name: "gh", about: "GitHub CLI", pacman: true },
      { name: "tmux", about: "Terminal multiplexer", pacman: true },
      { name: "rg", about: "ripgrep, for searching files", pacman: true },
      { name: "fzf", about: "Fuzzy finder", pacman: true },
      { name: "atuin", about: "Shell history with search" },
      { name: "zoxide", about: "A cd that learns where you go" },
      { name: "gum", about: "Good-looking shell scripts", pacman: true },
    ],
  },
];

// The manifest has no project pages for what I didn't write.
const PROJECTS: Record<string, string> = {
  claude: "https://github.com/anthropics/claude-code",
  codex: "https://github.com/openai/codex",
  agy: "https://antigravity.google/cli",
  opencode: "https://opencode.ai/docs",
  omp: "https://omp.sh",
  grok: "https://x.ai/cli",
  bun: "https://github.com/oven-sh/bun",
  uv: "https://github.com/astral-sh/uv",
  cargo: "https://github.com/rust-lang/cargo",
  go: "https://github.com/golang/go",
  gh: "https://github.com/cli/cli",
  tmux: "https://github.com/tmux/tmux",
  rg: "https://github.com/BurntSushi/ripgrep",
  fzf: "https://github.com/junegunn/fzf",
  atuin: "https://github.com/atuinsh/atuin",
  zoxide: "https://github.com/ajeetdsouza/zoxide",
  gum: "https://github.com/charmbracelet/gum",
};

const optInModules = new Set(manifestModules.filter((module) => !module.enabledByDefault).map((module) => module.id));

function lookUp(name: string) {
  const known = manifestTools.find((tool) => tool.cliName === name || tool.cliAliases.includes(name));
  return {
    href: known?.href ?? PROJECTS[name],
    // Agents aren't in the tool list, but their modules go by the same names.
    isOptIn: optInModules.has(known?.moduleId ?? `agents.${name}`),
  };
}

const TOOLS = TIERS.flatMap((tier) => tier.tools);
const optInCount = TOOLS.filter((tool) => lookUp(tool.name).isOptIn).length;

/* ----------------------------------------------------------------------- Page */

function Code({ children }: { children: ReactNode }) {
  return <code className={home.code}>{children}</code>;
}

export default function OmarchyPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <section className={home.hero}>
          <div className={cn(home.gutter, styles.layout)}>
            <div className={styles.copy}>
              <h1 className={styles.headline}>
                <span>The flywheel,</span>{" "}
                <Spectrum>
                  native on <br />
                  Omarchy.
                </Spectrum>
              </h1>
              <p className={home.lede}>
                It&apos;s the same command as on Ubuntu. My installer sees that you&apos;re on Arch, gets
                its packages from <Code>pacman</Code>, and leaves your desktop and your prompt the way
                you set them up.
              </p>
              <InstallCommand className="mt-7" />
              <p className="mt-4 text-slate-300">Run it as yourself, not as root. It asks before it changes anything.</p>
              <a href="#what-changes" className={cn(home.link, "mt-4 inline-flex min-h-11 items-center gap-2")}>
                What changes on Arch
                <ArrowDown className="size-4" aria-hidden="true" />
              </a>
            </div>
            <Desktop />
          </div>
        </section>

        <section id="what-changes" className={home.section} aria-labelledby="changes-title">
          <h2 id="changes-title" className={`${home.title} max-w-[60rem]`}>
            Your desktop <Spectrum>stays yours.</Spectrum>
          </h2>
          <p className={home.lede}>
            A rented server is blank, so my installer sets up all of it. Omarchy is the computer you
            work on, and it goes a lot easier on that. Crossed out is what an Ubuntu server gets.
          </p>
          <dl className={styles.swaps}>
            {SWAPS.map((swap) => (
              <div key={swap.what} className={styles.swap}>
                <dt>{swap.what}</dt>
                <dd className={styles.ubuntu}>
                  <span className="sr-only">On Ubuntu: </span>
                  <span>{swap.ubuntu}</span>
                </dd>
                <dd className={styles.arch}>
                  <span className="sr-only">On Arch: </span>
                  {swap.arch}
                </dd>
              </div>
            ))}
          </dl>

          <div className={styles.changes}>
            <div>
              <h3>Two things do change. Zsh becomes your login shell.</h3>
              <p>
                Omarchy starts you in Bash. My aliases and completions are written for Zsh, so the
                installer switches you over, and your Starship prompt comes along. To go back, run{" "}
                <Code>chsh -s /usr/bin/bash</Code>.
              </p>
            </div>
            <div>
              <h3>And sudo stops asking for your password.</h3>
              <p>
                Agents can&apos;t type it for you. It&apos;s one file, <Code>/etc/sudoers.d/90-acfs</Code>, and
                once you delete that, sudo asks again. If you&apos;d rather keep the password on your own
                machine, install with this instead:
              </p>
              <div className={cn(home.command, "mt-5 max-w-[34rem]")}>
                {/* Wraps, where the others scroll: what's different is at the end. */}
                <code className="min-w-0 flex-1 py-2 font-mono text-sm leading-relaxed text-white/90">
                  {INSTALL_COMMAND} <span className="whitespace-nowrap">-s</span>{" "}
                  <span className="whitespace-nowrap">--</span>{" "}
                  <b className="whitespace-nowrap text-cyan-300">--mode safe</b>
                </code>
                <CopyButton
                  text={`${INSTALL_COMMAND} -s -- --mode safe`}
                  label="Copy"
                  name="install command that keeps the sudo password"
                  className="flex h-11 shrink-0 items-center gap-2 rounded-xl bg-white/10 px-3.5 text-sm font-semibold text-white transition hover:bg-white/20 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-cyan-300"
                />
              </div>
            </div>
          </div>
        </section>

        <section className={home.section} aria-labelledby="doctor-title">
          <div className={styles.doctor}>
            <div>
              <h2 id="doctor-title" className={home.title}>
                Skipped <Spectrum>isn&apos;t broken.</Spectrum>
              </h2>
              <p className={home.lede}>
                When it&apos;s done, run <Code>acfs doctor</Code>. It knows which parts of the Ubuntu setup
                have no place on Arch, and skips those checks instead of failing them. The one warning
                goes away once you log in to Tailscale.
              </p>
              <p className="mt-6">
                <a href={ARCH_NOTES_URL} {...outside} className={cn(home.link, "inline-flex min-h-11 items-center gap-1.5")}>
                  Arch notes in the README
                  <ArrowUpRight className="size-4" aria-hidden="true" />
                </a>
              </p>
            </div>
            <div className={styles.report}>
              {/* Focusable because it scrolls sideways if the text is enlarged. */}
              <div role="region" aria-label="What acfs doctor prints" tabIndex={0}>
                <p>
                  <span aria-hidden="true" className="select-none text-emerald-400">
                    ❯{" "}
                  </span>
                  acfs doctor
                </p>
                <ul className="mt-2">
                  {REPORT.map(({ label, skipped, fix }) => (
                    <li key={label} data-skip={skipped && ""} data-warn={fix && ""}>
                      <b>{skipped ? "○ SKIP" : fix ? "⚠ WARN" : "✓ PASS"}</b>
                      <span>{label}</span>
                      {skipped && <small>Note: {skipped}</small>}
                      {fix && <small>Fix: Run: {fix}</small>}
                    </li>
                  ))}
                </ul>
                <p className="mt-3">
                  Summary: {passedCount} passed, 1 warning, 0 failed, {skippedCount} skipped
                </p>
              </div>
              <p>Shortened. Yours has a line for every tool.</p>
            </div>
          </div>
          <ul className={cn(story.facts, "mt-16! text-slate-300 sm:mt-24!")}>
            <li>
              <b>It asks first</b>
              Nothing gets installed until you say yes. Then it starts with a full{" "}
              <Code>pacman -Syu</Code>, because updating only part of an Arch system can break it.
            </li>
            <li>
              <b>It picks up again</b>
              Closed the lid halfway? Run the same command. Finished phases are saved in{" "}
              <Code>~/.acfs/state.json</Code>, and it goes on from there.
            </li>
            <li>
              <b>It compiles almost nothing</b>
              The tools come as finished programs. Only when there&apos;s none for your machine does one
              get built there, and then your fans may spin up for a while.
            </li>
          </ul>
        </section>

        <section className={home.section} aria-labelledby="tools-title">
          <h2 id="tools-title" className={`${home.title} max-w-[60rem]`}>
            {TOOLS.length} commands, <Spectrum>ready to type.</Spectrum>
          </h2>
          <p className={home.lede}>
            Open a new terminal when it&apos;s done, and they&apos;re all on your PATH, except for the{" "}
            {optInCount} marked opt-in. You add those later by name, as in <Code>--only agents.grok</Code>.
          </p>
          {TIERS.map((tier) => (
            <div key={tier.id} className={styles.tier}>
              <h3>{tier.title}</h3>
              <p>{tier.note}</p>
              <ul className={cn(styles.tools, tier.id === "ten" && styles.ten)}>
                {tier.tools.map((tool, i) => {
                  const { href, isOptIn } = lookUp(tool.name);
                  return (
                    <li key={tool.name} style={{ "--l": `rgb(${spectrumRgb(i / (tier.tools.length - 1))})` } as CSSProperties}>
                      <a href={href} {...outside}>
                        <b>
                          {tool.name}
                          {isOptIn && <small>opt-in</small>}
                          {tool.pacman && <small>from pacman</small>}
                        </b>
                        <span>{tool.about}</span>
                      </a>
                    </li>
                  );
                })}
              </ul>
            </div>
          ))}
          <div className="mt-14 grid gap-3 md:grid-cols-2">
            <PageLink href="/flywheel" className={cn(home.aside, "max-w-none")}>
              <span>
                <b>How do they fit together?</b> Spin the wheel to see what each one hands to the next.
              </span>
              <ArrowRight className="size-5 shrink-0" aria-hidden="true" />
            </PageLink>
            <PageLink href="/tldr" className={cn(home.aside, "max-w-none")}>
              <span>
                <b>What is each one for?</b> The TL;DR has the longer version, with a search box.
              </span>
              <ArrowRight className="size-5 shrink-0" aria-hidden="true" />
            </PageLink>
          </div>
        </section>

        <section className={story.finale} aria-labelledby="finale-title">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="finale-title" className={`${home.title} max-w-[56rem]`}>
            <span className={styles.keys}>
              <kbd>Super</kbd> + <kbd>Return</kbd>,
            </span>{" "}
            <Spectrum>then paste this.</Spectrum>
          </h2>
          <div className="mt-10 grid w-full max-w-[37.5rem] justify-items-center gap-4">
            <InstallCommand label="Install command (repeated)" />
            <p className="mt-2 text-slate-300">
              New to working like this?{" "}
              <PageLink href="/learn" className={home.link}>
                Start with the lessons
              </PageLink>
            </p>
            <p className="text-slate-300">
              Want your agents working while the laptop sleeps?{" "}
              <PageLink href="/wizard/os-selection" className={home.link}>
                Rent a server
              </PageLink>
            </p>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
