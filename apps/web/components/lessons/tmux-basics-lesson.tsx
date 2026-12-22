"use client";

import { Bot, Columns, Copy, Keyboard, LayoutGrid, Monitor, Play } from "lucide-react";
import { type CSSProperties, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { cn, handleHorizontalScrollKeyDown } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  Divider,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function TmuxBasicsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Never lose work when SSH drops.</GoalBanner>

      {/* What Is tmux */}
      <Section title="What Is tmux?" icon={<LayoutGrid className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>tmux</Highlight> is a <strong>terminal multiplexer</strong>. It lets you:
        </Paragraph>
        <BulletList
          items={[
            "Keep sessions running after you disconnect",
            "Split your terminal into panes",
            "Have multiple windows in one connection",
          ]}
        />
      </Section>

      <Divider />

      {/* Interactive Pane Simulator */}
      <Section title="Try Splitting Panes" icon={<Monitor className="h-5 w-5" />} delay={0.12}>
        <Paragraph>
          Click a pane to select it, then use the buttons to split it, open windows, or detach. This
          simulates what <Highlight>Ctrl+a</Highlight> shortcuts do in a real tmux session.
        </Paragraph>
        <InteractiveTmuxSimulator />
      </Section>

      <Divider />

      {/* Essential Commands */}
      <Section title="Essential Commands" icon={<Play className="h-5 w-5" />} delay={0.15}>
        <div className="space-y-8">
          <CommandSection
            title="Start a New Session"
            code="tmux new -s myproject"
            description='This creates a session named "myproject".'
          />

          <CommandSection
            title="Detach (Leave Session Running)"
            keyCombo={["Ctrl+a", "d"]}
            description="Your session continues running in the background."
          />

          <CommandSection
            title="List Sessions"
            code="tmux ls"
            description="See all running sessions."
          />

          <CommandSection
            title="Reattach to a Session"
            code={`tmux attach -t myproject
# Or just:
tmux a`}
            description="Attaches to the most recent session."
          />
        </div>
      </Section>

      <Divider />

      {/* The Prefix Key */}
      <Section title="The Prefix Key" icon={<Keyboard className="h-5 w-5" />} delay={0.2}>
        <TipBox variant="info">
          In ACFS, the prefix key is <InlineCode>Ctrl+a</InlineCode> (not the default{" "}
          <InlineCode>Ctrl+b</InlineCode>). All tmux commands start with the prefix.
        </TipBox>
      </Section>

      <Divider />

      {/* Splitting Panes */}
      <Section title="Splitting Panes" icon={<Columns className="h-5 w-5" />} delay={0.25}>
        <ShortcutList
          shortcuts={[
            { keys: ["Ctrl+a", "|"], action: "Split vertically" },
            { keys: ["Ctrl+a", "-"], action: "Split horizontally" },
            { keys: ["Ctrl+a", "h/j/k/l"], action: "Move between panes" },
            { keys: ["Ctrl+a", "x"], action: "Close current pane" },
          ]}
        />
      </Section>

      <Divider />

      {/* Windows */}
      <Section title="Windows (Tabs)" icon={<LayoutGrid className="h-5 w-5" />} delay={0.3}>
        <ShortcutList
          shortcuts={[
            { keys: ["Ctrl+a", "c"], action: "New window" },
            { keys: ["Ctrl+a", "n"], action: "Next window" },
            { keys: ["Ctrl+a", "p"], action: "Previous window" },
            { keys: ["Ctrl+a", "0-9"], action: "Go to window number" },
          ]}
        />
      </Section>

      <Divider />

      {/* Copy Mode */}
      <Section title="Copy Mode (Scrolling)" icon={<Copy className="h-5 w-5" />} delay={0.35}>
        <ShortcutList
          shortcuts={[
            { keys: ["Ctrl+a", "["], action: "Enter copy mode" },
            { keys: ["j/k"], action: "Scroll (or use the arrow keys)" },
            { keys: ["q"], action: "Exit copy mode" },
            { keys: ["v"], action: "Start selection" },
            { keys: ["y"], action: "Copy selection" },
          ]}
        />
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now" icon={<Play className="h-5 w-5" />} delay={0.4}>
        <CodeBlock
          code={`# Create a session
$ tmux new -s practice

# Split the screen
# Press Ctrl+a, then |

# Move to the new pane
# Press Ctrl+a, then l

# Run something
$ ls -la

# Detach
# Press Ctrl+a, then d

# Verify it's still running
$ tmux ls

# Reattach
$ tmux attach -t practice`}
          showLineNumbers
        />
      </Section>

      <Divider />

      {/* Why This Matters */}
      <Section title="Why This Matters for Agents" icon={<Bot className="h-5 w-5" />} delay={0.45}>
        <Paragraph>
          Your coding agents (Claude, Codex, Antigravity) run in tmux panes. If SSH drops, they keep
          running. When you reconnect and reattach, they&apos;re still there.
        </Paragraph>
      </Section>
    </div>
  );
}

// =============================================================================
// COMMAND SECTION - Display a command with description
// =============================================================================
function CommandSection({
  title,
  code,
  keyCombo,
  description,
}: {
  title: string;
  code?: string;
  keyCombo?: string[];
  description: string;
}) {
  return (
    <div className="space-y-3">
      <div>
        <h3 className="font-semibold text-foreground">{title}</h3>
        <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">
          {description}
        </p>
      </div>
      {code && <CodeBlock code={code} />}
      {keyCombo && <Keys keys={keyCombo} />}
    </div>
  );
}

// =============================================================================
// SHORTCUT LIST - Keys and what they do, as ruled rows
// =============================================================================
interface ShortcutItem {
  keys: string[];
  action: string;
}

function ShortcutList({ shortcuts }: { shortcuts: ShortcutItem[] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {shortcuts.map((shortcut) => (
        <div
          key={shortcut.action}
          className="grid grid-cols-[11.5rem_minmax(0,1fr)] items-center gap-x-4 py-2.5 sm:grid-cols-[14rem_minmax(0,1fr)]"
        >
          <dt>
            <Keys keys={shortcut.keys} />
          </dt>
          <dd className="text-[0.9375rem] leading-snug text-secondary-foreground">
            {shortcut.action}
          </dd>
        </div>
      ))}
    </dl>
  );
}

/** Keys pressed one after the other: the prefix, then the command key. */
function Keys({ keys }: { keys: string[] }) {
  return (
    <span className="flex items-center gap-2 text-sm text-muted-foreground">
      {keys.map((key, i) => (
        <span key={key} className="flex items-center gap-2">
          {i > 0 && "then"}
          <kbd className="whitespace-nowrap rounded-sm border border-border bg-muted px-2 py-0.5 font-mono text-[0.8125rem] text-foreground">
            {key}
          </kbd>
        </span>
      ))}
    </span>
  );
}

// =============================================================================
// INTERACTIVE TMUX SIMULATOR
// =============================================================================

/** Simulated terminal output for each pane */
const PANE_OUTPUTS: string[][] = [
  [
    "$ npm run dev",
    "  VITE v5.4.1 ready in 312 ms",
    "",
    "  > Local:   http://localhost:5173/",
    "  > Network: http://192.168.1.42:5173/",
    "",
    "  watching for file changes...",
  ],
  [
    "$ git log --oneline -5",
    "a3f82d1 feat: add dashboard layout",
    "c91e4b7 fix: resolve auth token refresh",
    "e8d2a03 refactor: extract API client",
    "7b14f6c docs: update README setup steps",
    "1a9c8e2 chore: bump dependencies",
    "$ _",
  ],
  [
    "$ htop",
    "  PID USER      PRI  NI  VIRT   RES  CPU% MEM%",
    "  142 ubuntu     20   0  512M   48M  2.1  1.2",
    "  891 node       20   0 1024M  186M 12.4  4.7",
    " 1203 postgres   20   0  256M   92M  0.8  2.3",
    " 1547 claude     20   0  768M  224M 45.2  5.6",
    "  Tasks: 64, Thr: 182; Running: 3",
  ],
  [
    "$ tail -f /var/log/app.log",
    "[INFO]  2026-03-12 10:42:01 Request GET /api/v1/users",
    "[INFO]  2026-03-12 10:42:02 Response 200 in 14ms",
    "[WARN]  2026-03-12 10:42:05 Rate limit approaching",
    "[INFO]  2026-03-12 10:42:08 Request POST /api/v1/deploy",
    "[INFO]  2026-03-12 10:42:09 Deploy pipeline started",
    "[INFO]  2026-03-12 10:42:12 Build step 1/4 complete",
  ],
];

const WINDOW_NAMES = ["editor", "git", "monitor"];

/** Simulated clock for status bar */
function useSimulatedClock() {
  const [time, setTime] = useState("10:42");
  useEffect(() => {
    const tick = () => {
      const d = new Date();
      setTime(
        `${d.getHours().toString().padStart(2, "0")}:${d.getMinutes().toString().padStart(2, "0")}`,
      );
    };
    const interval = setInterval(tick, 10000);
    // Set initial time via timeout to avoid synchronous setState in effect
    const t = setTimeout(tick, 0);
    return () => {
      clearInterval(interval);
      clearTimeout(t);
    };
  }, []);
  return time;
}

interface SimPane {
  id: string;
  outputIndex: number;
}

type SplitDirection = "horizontal" | "vertical";

interface SimWindow {
  id: string;
  name: string;
  panes: SimPane[];
  /** Pane layout: list of split directions applied */
  splits: SplitDirection[];
  activePaneId: string;
}

let simPaneCounter = 0;
function makePane(outputIndex: number): SimPane {
  simPaneCounter += 1;
  return { id: `sp-${simPaneCounter}`, outputIndex };
}

const MAX_SIM_PANES = 4;
const MAX_SIM_WINDOWS = 4;

function InteractiveTmuxSimulator() {
  const time = useSimulatedClock();

  const [windows, setWindows] = useState<SimWindow[]>(() => {
    simPaneCounter = 0;
    const p = makePane(0);
    return [{ id: "w-1", name: "editor", panes: [p], splits: [], activePaneId: p.id }];
  });
  const [activeWindowId, setActiveWindowId] = useState("w-1");
  const [isAttached, setIsAttached] = useState(true);
  const windowCounterRef = useRef(1);

  const activeWindow = windows.find((w) => w.id === activeWindowId) ?? windows[0];
  const totalPanesInWindow = activeWindow.panes.length;
  const paneLimitReached = totalPanesInWindow >= MAX_SIM_PANES;

  const handleSplit = useCallback(
    (direction: SplitDirection) => {
      if (totalPanesInWindow >= MAX_SIM_PANES) return;
      const newPane = makePane(totalPanesInWindow);
      setWindows((prev) =>
        prev.map((w) =>
          w.id === activeWindowId
            ? {
                ...w,
                panes: [...w.panes, newPane],
                splits: [...w.splits, direction],
                activePaneId: newPane.id,
              }
            : w,
        ),
      );
    },
    [activeWindowId, totalPanesInWindow],
  );

  const handleNewWindow = useCallback(() => {
    if (windows.length >= MAX_SIM_WINDOWS) return;
    windowCounterRef.current += 1;
    const p = makePane(windows.length % PANE_OUTPUTS.length);
    const newWin: SimWindow = {
      id: `w-${windowCounterRef.current}`,
      name: WINDOW_NAMES[windows.length % WINDOW_NAMES.length],
      panes: [p],
      splits: [],
      activePaneId: p.id,
    };
    setWindows((prev) => [...prev, newWin]);
    setActiveWindowId(newWin.id);
  }, [windows.length]);

  const handleSwitchWindow = useCallback(() => {
    if (windows.length <= 1) return;
    const currentIdx = windows.findIndex((w) => w.id === activeWindowId);
    const nextIdx = (currentIdx + 1) % windows.length;
    setActiveWindowId(windows[nextIdx].id);
  }, [windows, activeWindowId]);

  const handleSelectPane = useCallback(
    (paneId: string) => {
      setWindows((prev) =>
        prev.map((w) => (w.id === activeWindowId ? { ...w, activePaneId: paneId } : w)),
      );
    },
    [activeWindowId],
  );

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Status bar on top and windows numbered from 1, as in acfs/tmux/tmux.conf.
          Detaching leaves tmux, so the bar goes with it. */}
      <div className="flex min-h-11 items-stretch border-b border-border font-mono text-[0.8125rem]">
        {isAttached ? (
          <>
            <span className="flex shrink-0 items-center border-r border-border px-3 font-bold text-primary sm:px-4">
              myproject
            </span>
            <div className="flex min-w-0 flex-1 overflow-x-auto">
              {windows.map((w, i) => (
                <button
                  key={w.id}
                  type="button"
                  aria-pressed={w.id === activeWindow.id}
                  onClick={() => setActiveWindowId(w.id)}
                  className={cn(
                    "shrink-0 px-3 transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                    w.id === activeWindow.id
                      ? "bg-background font-bold text-foreground"
                      : "text-muted-foreground hover:text-foreground",
                  )}
                >
                  {i + 1}:{w.name}
                </button>
              ))}
            </div>
            <span className="flex shrink-0 items-center gap-3 px-3 text-muted-foreground sm:px-4">
              <span className="max-sm:hidden">ubuntu@vps</span>
              <span className="tabular-nums">{time}</span>
            </span>
          </>
        ) : (
          <span className="flex items-center px-4 text-muted-foreground">ubuntu@vps</span>
        )}
      </div>

      {/* One height attached or detached, so the buttons below stay put. */}
      <div className="h-64 bg-background sm:h-80">
        {isAttached ? (
          <SimPaneGrid
            panes={activeWindow.panes}
            splits={activeWindow.splits}
            activePaneId={activeWindow.activePaneId}
            onSelectPane={handleSelectPane}
          />
        ) : (
          <div className="space-y-4 p-4 font-mono text-[0.8125rem] leading-relaxed">
            <div className="text-muted-foreground">
              <p>[detached (from session myproject)]</p>
              <Prompt />
            </div>
            <p className="max-w-[55ch] font-sans text-[0.9375rem] text-secondary-foreground">
              The session is still running on the server. Press Reattach to get back to it with
              everything preserved.
            </p>
          </div>
        )}
      </div>

      <div
        role="group"
        aria-label="tmux commands"
        className="grid grid-cols-2 gap-px border-t border-border bg-border sm:grid-cols-3"
      >
        <SimButton
          onClick={() => handleSplit("horizontal")}
          disabled={!isAttached || paneLimitReached}
          label="Split Horizontal"
          shortcut="Ctrl+a -"
        />
        <SimButton
          onClick={() => handleSplit("vertical")}
          disabled={!isAttached || paneLimitReached}
          label="Split Vertical"
          shortcut="Ctrl+a |"
        />
        <SimButton
          onClick={handleNewWindow}
          disabled={!isAttached || windows.length >= MAX_SIM_WINDOWS}
          label="New Window"
          shortcut="Ctrl+a c"
        />
        <SimButton
          onClick={handleSwitchWindow}
          disabled={!isAttached || windows.length <= 1}
          label="Switch Window"
          shortcut="Ctrl+a n"
        />
        <SimButton
          onClick={() => setIsAttached(false)}
          disabled={!isAttached}
          label="Detach"
          shortcut="Ctrl+a d"
        />
        <SimButton
          onClick={() => setIsAttached(true)}
          disabled={isAttached}
          label="Reattach"
          shortcut="tmux a"
        />
      </div>

      {isAttached && paneLimitReached && (
        <p className="border-t border-border px-4 py-3 text-sm text-muted-foreground">
          This simulation stops at {MAX_SIM_PANES} panes per window. Open a new window for more.
        </p>
      )}
    </div>
  );
}

// =============================================================================
// PANE GRID - Renders panes in a split layout
// =============================================================================

function SimPaneGrid({
  panes,
  splits,
  activePaneId,
  onSelectPane,
}: {
  panes: SimPane[];
  splits: SplitDirection[];
  activePaneId: string;
  onSelectPane: (id: string) => void;
}) {
  // Build a simple layout: first pane takes one side, then splits apply sequentially
  // For a clean visual we use CSS grid
  const gridStyle = useMemo((): CSSProperties => {
    const two = "minmax(0, 1fr) minmax(0, 1fr)";
    const one = "minmax(0, 1fr)";
    if (panes.length === 1) {
      return { gridTemplateColumns: one, gridTemplateRows: one };
    }
    if (panes.length === 2) {
      return splits[0] === "vertical"
        ? { gridTemplateColumns: two, gridTemplateRows: one }
        : { gridTemplateColumns: one, gridTemplateRows: two };
    }
    // 3 panes (the first one spans, see below) and 4 panes: 2x2 grid
    return { gridTemplateColumns: two, gridTemplateRows: two };
  }, [panes.length, splits]);

  // With 3 panes, the first keeps its full side of the first split
  const getSpanStyle = (index: number): CSSProperties | undefined => {
    if (panes.length !== 3 || index !== 0) return undefined;
    return splits[0] === "vertical" ? { gridRow: "1 / -1" } : { gridColumn: "1 / -1" };
  };

  return (
    <div className="grid h-full w-full gap-px bg-border" style={gridStyle}>
      {panes.map((pane, i) => {
        const isActive = pane.id === activePaneId;
        return (
          <div
            key={pane.id}
            role="group"
            aria-label={`Pane ${i + 1}${isActive ? ", selected" : ""}`}
            tabIndex={0}
            style={getSpanStyle(i)}
            onClick={() => onSelectPane(pane.id)}
            onFocus={() => onSelectPane(pane.id)}
            onKeyDown={handleHorizontalScrollKeyDown}
            className={cn(
              "min-h-0 min-w-0 cursor-pointer overflow-auto bg-background p-2 font-mono text-xs leading-relaxed text-muted-foreground sm:p-3",
              "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              isActive && panes.length > 1 && "ring-1 ring-inset ring-primary",
            )}
          >
            {PANE_OUTPUTS[pane.outputIndex % PANE_OUTPUTS.length].map((line, j) => (
              <p key={j} className="min-h-[1lh] whitespace-pre">
                {line.startsWith("$") ? <Prompt command={line.slice(2)} /> : line}
              </p>
            ))}
            {isActive && <Prompt />}
          </div>
        );
      })}
    </div>
  );
}

/** A shell prompt, with a cursor when it is waiting for a command. */
function Prompt({ command }: { command?: string }) {
  return (
    <span className="whitespace-pre text-muted-foreground">
      <span className="text-green">ubuntu@vps</span>:<span className="text-primary">~</span>
      {"$ "}
      {command === undefined ? (
        <span aria-hidden="true" className="inline-block h-[1.1em] w-[0.5em] bg-foreground align-text-bottom" />
      ) : (
        <span className="text-foreground">{command}</span>
      )}
    </span>
  );
}

// =============================================================================
// SIM BUTTON - Control button for the simulator
// =============================================================================

function SimButton({
  onClick,
  disabled,
  label,
  shortcut,
}: {
  onClick: () => void;
  disabled: boolean;
  label: string;
  shortcut: string;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className="flex min-h-12 flex-col justify-center bg-card px-3 py-2 sm:flex-row sm:items-center sm:justify-between sm:gap-x-3 text-left text-sm text-foreground transition-colors enabled:hover:bg-muted enabled:hover:text-primary disabled:cursor-not-allowed disabled:text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-4"
    >
      <span className={disabled ? "" : "font-semibold"}>{label}</span>
      <kbd className="font-mono text-xs text-muted-foreground">{shortcut}</kbd>
    </button>
  );
}
