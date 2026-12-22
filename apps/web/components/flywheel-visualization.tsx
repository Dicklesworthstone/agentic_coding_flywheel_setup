"use client";

import { ChevronsUpDown, ExternalLink, X } from "lucide-react";
import { type RefObject, useCallback, useEffect, useRef, useState } from "react";
import { CopyLine } from "@/components/site/copy-line";
import { BottomSheet } from "@/components/ui/bottom-sheet";
import {
  type FlywheelTool,
  flywheelDescription,
  flywheelToolCount,
  flywheelTools,
  flywheelTotalStarsLabel,
  getAllConnections,
} from "@/lib/flywheel";
import { cn } from "@/lib/utils";

// =============================================================================
// DATA: the core tools sit on the inner ring, everything else around them
// =============================================================================

const CORE_TOOL_IDS = new Set([
  "ntm", // Named Tmux Manager - orchestration hub
  "mail", // Agent Mail - coordination hub
  "bv", // Beads Viewer - task management hub
  "cass", // Session Search - memory hub
  "cm", // Memory System
  "ubs", // Bug Scanner
  "slb", // Safety Layer
  "dcg", // Destructive Guard
]);

const CORE_TOOLS = flywheelTools.filter((tool) => CORE_TOOL_IDS.has(tool.id));
const SUPPORTING_TOOLS = flywheelTools.filter((tool) => !CORE_TOOL_IDS.has(tool.id));
const TOOL_BY_ID = new Map(flywheelTools.map((tool) => [tool.id, tool]));
const CONNECTIONS = getAllConnections();

/** The tool with the most to show, so the map explains itself on arrival. */
const FIRST_TOOL_ID = "ntm";

interface Connection {
  tool: FlywheelTool;
  how: string;
}

function outgoing(tool: FlywheelTool): Connection[] {
  return tool.connectsTo.flatMap((id) => {
    const other = TOOL_BY_ID.get(id);
    return other ? [{ tool: other, how: tool.connectionDescriptions[id] ?? other.tagline }] : [];
  });
}

function incoming(tool: FlywheelTool): Connection[] {
  return flywheelTools
    .filter((other) => other.connectsTo.includes(tool.id))
    .map((other) => ({
      tool: other,
      how: other.connectionDescriptions[tool.id] ?? other.tagline,
    }));
}

function areConnected(a: string, b: string): boolean {
  return Boolean(
    TOOL_BY_ID.get(a)?.connectsTo.includes(b) || TOOL_BY_ID.get(b)?.connectsTo.includes(a),
  );
}

// =============================================================================
// LAYOUT: positions are percentages of the map, so it needs no measuring
// =============================================================================

// Math.cos/Math.sin can differ in the last bit between JS engines (server
// render vs browser), which makes every derived coordinate, and any ordering
// based on one, mismatch on hydration. Round so both sides agree.
const round = (value: number) => Math.round(value * 1000) / 1000;
const TURN = 2 * Math.PI;

interface Point {
  x: number;
  y: number;
}

/** A point on an ellipse around the middle. `turn` runs 0..1, clockwise from the top. */
function pointAt(turn: number, radiusX: number, radiusY: number): Point {
  const angle = turn * TURN - Math.PI / 2;
  return {
    x: round(50 + Math.cos(angle) * radiusX),
    y: round(50 + Math.sin(angle) * radiusY),
  };
}

const turnDistance = (a: number, b: number) => {
  const gap = Math.abs(a - b) % 1;
  return Math.min(gap, 1 - gap);
};

/** The average direction of several turns, or the first one when they cancel out. */
function averageTurn(turns: number[]): number {
  const x = round(turns.reduce((sum, turn) => sum + Math.cos(turn * TURN), 0));
  const y = round(turns.reduce((sum, turn) => sum + Math.sin(turn * TURN), 0));
  if (Math.hypot(x, y) < 0.05) return turns[0];
  return round((Math.atan2(y, x) / TURN + 1) % 1);
}

/** Seat each supporting tool near the tools it connects to, so lines stay short. */
function placeTools(): Record<string, Point> {
  const turns = new Map(CORE_TOOLS.map((tool, i) => [tool.id, i / CORE_TOOLS.length]));
  const points: Record<string, Point> = {};
  for (const tool of CORE_TOOLS) points[tool.id] = pointAt(turns.get(tool.id) ?? 0, 24, 25);

  // Two passes: the second reaches tools whose only neighbours are supporting ones.
  for (let pass = 0; pass < 2; pass++) {
    const known = new Map(turns);
    for (const tool of SUPPORTING_TOOLS) {
      if (turns.has(tool.id)) continue;
      const near = [...known].filter(([id]) => areConnected(tool.id, id)).map(([, turn]) => turn);
      if (near.length > 0) turns.set(tool.id, averageTurn(near));
    }
  }

  const wanted = (tool: FlywheelTool) => turns.get(tool.id) ?? 0;
  const ordered = [...SUPPORTING_TOOLS].sort((a, b) => wanted(a) - wanted(b));
  const seats = ordered.length;
  let offset = 0;
  let shortest = Number.POSITIVE_INFINITY;
  for (let candidate = 0; candidate < seats; candidate++) {
    const total = round(
      ordered.reduce(
        (sum, tool, i) => sum + turnDistance(wanted(tool), ((i + candidate) % seats) / seats),
        0,
      ),
    );
    if (total < shortest) {
      shortest = total;
      offset = candidate;
    }
  }
  ordered.forEach((tool, i) => {
    points[tool.id] = pointAt(((i + offset) % seats) / seats, 45, 45.5);
  });
  return points;
}

const POSITIONS = placeTools();

/** A gentle curve that bends towards the middle of the map. */
function curve(from: Point, to: Point): string {
  const bend = (a: number, b: number) => round((a + b) / 2 + (50 - (a + b) / 2) * 0.35);
  return `M${from.x} ${from.y}Q${bend(from.x, to.x)} ${bend(from.y, to.y)} ${to.x} ${to.y}`;
}

// =============================================================================
// THE MAP (wide screens)
// =============================================================================

interface ToolMapProps {
  selectedId: string | null;
  hoveredId: string | null;
  onSelect: (id: string) => void;
  onHover: (id: string | null) => void;
}

function ToolMap({ selectedId, hoveredId, onSelect, onHover }: ToolMapProps) {
  const focusId = selectedId ?? hoveredId;

  return (
    <div
      role="group"
      aria-label="Tool map. Choose a tool to see what it connects to."
      className="relative h-[37.5rem]"
    >
      <svg
        aria-hidden="true"
        viewBox="0 0 100 100"
        preserveAspectRatio="none"
        className="absolute inset-0 size-full fill-none"
      >
        {CONNECTIONS.map(({ from, to }) => {
          const selected = selectedId !== null && (from === selectedId || to === selectedId);
          const hovered = hoveredId !== null && (from === hoveredId || to === hoveredId);
          return (
            <path
              key={`${from}-${to}`}
              d={curve(POSITIONS[from], POSITIONS[to])}
              vectorEffect="non-scaling-stroke"
              strokeWidth={selected ? 1.5 : 1}
              className={cn(
                "transition-[stroke,opacity] duration-200",
                selected
                  ? "stroke-primary"
                  : hovered
                    ? "stroke-foreground opacity-60"
                    : cn("stroke-muted-foreground", focusId ? "opacity-15" : "opacity-40"),
              )}
            />
          );
        })}
      </svg>

      {[...CORE_TOOLS, ...SUPPORTING_TOOLS].map((tool) => {
        const core = CORE_TOOL_IDS.has(tool.id);
        const selected = tool.id === selectedId;
        const connected = focusId !== null && areConnected(tool.id, focusId);
        const position = POSITIONS[tool.id];
        return (
          <button
            key={tool.id}
            type="button"
            onClick={() => onSelect(tool.id)}
            onMouseEnter={() => onHover(tool.id)}
            onMouseLeave={() => onHover(null)}
            onFocus={() => onHover(tool.id)}
            onBlur={() => onHover(null)}
            // Named by its visible short name, with the full name and tagline
            // added for screen readers (no aria-label override: WCAG 2.5.3).
            aria-pressed={selected}
            style={{ left: `${position.x}%`, top: `${position.y}%` }}
            className={cn(
              "absolute -translate-x-1/2 -translate-y-1/2 whitespace-nowrap rounded-md border font-mono transition-colors duration-200",
              // The label is small; the target around it is not.
              "after:absolute after:-inset-x-0.5 after:-inset-y-1.5",
              "hover:z-10 hover:border-foreground hover:text-foreground",
              "focus-visible:z-10 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background",
              core ? "h-9 px-3 text-sm font-bold" : "h-8 px-2 text-xs",
              selected
                ? "border-primary bg-primary text-primary-foreground hover:border-primary hover:text-primary-foreground"
                : connected
                  ? "border-primary bg-background text-foreground"
                  : focusId
                    ? "border-border bg-background text-muted-foreground"
                    : "border-muted-foreground/50 bg-background text-foreground",
            )}
          >
            <span>{tool.shortName}</span>
            <span className="sr-only">
              : {tool.name}, {tool.tagline}
            </span>
          </button>
        );
      })}
    </div>
  );
}

// =============================================================================
// THE PICKER (phones and tablets): the core tools as keys, the rest in a sheet
// =============================================================================

function ToolPicker({
  selectedId,
  onSelect,
}: {
  selectedId: string | null;
  onSelect: (id: string) => void;
}) {
  const [listOpen, setListOpen] = useState(false);
  const closeList = useCallback(() => setListOpen(false), []);
  const selected = selectedId ? TOOL_BY_ID.get(selectedId) : undefined;
  const selectedElsewhere = selected && !CORE_TOOL_IDS.has(selected.id) ? selected : undefined;

  return (
    <div>
      <div
        role="group"
        aria-label="Core tools"
        className="grid grid-cols-4 gap-px overflow-hidden rounded-t-lg border border-border bg-border sm:grid-cols-8"
      >
        {CORE_TOOLS.map((tool) => {
          const current = tool.id === selectedId;
          return (
            <button
              key={tool.id}
              type="button"
              aria-pressed={current}
              onClick={() => onSelect(tool.id)}
              className={cn(
                "min-h-12 font-mono text-sm font-bold transition-colors",
                "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                current
                  ? "bg-primary text-primary-foreground"
                  : selectedId && areConnected(tool.id, selectedId)
                    ? "bg-background text-primary"
                    : "bg-background text-muted-foreground",
              )}
            >
              <span>{tool.shortName}</span>
              <span className="sr-only">
                : {tool.name}, {tool.tagline}
              </span>
            </button>
          );
        })}
      </div>
      <button
        type="button"
        aria-haspopup="dialog"
        aria-expanded={listOpen}
        onClick={() => setListOpen(true)}
        className={cn(
          "flex min-h-12 w-full items-center justify-between gap-3 rounded-b-lg border border-t-0 border-border px-4 text-[0.9375rem] font-medium",
          "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
        )}
      >
        <span>All {flywheelToolCount} tools</span>
        <span className="flex items-center gap-2 text-muted-foreground">
          {selectedElsewhere && (
            <span className="font-mono text-sm font-bold text-primary">
              {selectedElsewhere.shortName}
            </span>
          )}
          <ChevronsUpDown className="size-4" aria-hidden="true" />
        </span>
      </button>

      <BottomSheet open={listOpen} onClose={closeList} title="All tools">
        <div className="pb-4">
          {[
            { title: "Core tools", tools: CORE_TOOLS },
            { title: "Supporting tools", tools: SUPPORTING_TOOLS },
          ].map((group) => (
            <section key={group.title} aria-label={group.title} className="mb-6">
              <h2 className="font-mono text-sm font-bold text-muted-foreground">{group.title}</h2>
              <ul className="mt-1 divide-y divide-border">
                {group.tools.map((tool) => (
                  <li key={tool.id}>
                    <button
                      type="button"
                      aria-pressed={tool.id === selectedId}
                      onClick={() => {
                        onSelect(tool.id);
                        closeList();
                      }}
                      className={cn(
                        "grid min-h-12 w-full grid-cols-[4.75rem_minmax(0,1fr)] items-center gap-x-3 text-left",
                        "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                        tool.id === selectedId && "text-primary",
                      )}
                    >
                      <span className="font-mono text-sm font-bold">{tool.shortName}</span>
                      <span className="text-[0.9375rem] leading-snug">{tool.name}</span>
                    </button>
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </div>
      </BottomSheet>
    </div>
  );
}

// =============================================================================
// DETAILS: one panel, beside the map on wide screens and under the picker on small ones
// =============================================================================

const inlineLink =
  "inline-flex min-h-11 items-center gap-1.5 font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring lg:min-h-8";

/** Text with command-line flags in it. A line may break around a flag, not inside its dashes. */
export function WithFlags({ text }: { text: string }) {
  return text.split(/(--[\w=-]+)/).map((part, i) =>
    i % 2 === 1 ? (
      <span key={i} className="whitespace-nowrap">
        {part}
      </span>
    ) : (
      part
    ),
  );
}

/** How many connections a small screen lists before asking. */
const SHORT_LIST = 5;

function ConnectionList({
  title,
  connections,
  onSelect,
}: {
  title: string;
  connections: Connection[];
  onSelect: (id: string) => void;
}) {
  const [showAll, setShowAll] = useState(false);
  if (connections.length === 0) return null;
  // One leftover row is not worth a button of its own.
  const clipped = !showAll && connections.length > SHORT_LIST + 1;

  return (
    <section aria-label={title} className="min-w-0">
      <h3 className="flex items-baseline justify-between border-b border-border pb-2 font-mono text-sm font-bold">
        {title}
        <span className="font-normal text-muted-foreground">{connections.length}</span>
      </h3>
      <ul className="divide-y divide-border">
        {connections.map(({ tool, how }, i) => (
          <li key={tool.id} className={cn(clipped && i >= SHORT_LIST && "max-lg:hidden")}>
            <button
              type="button"
              onClick={() => onSelect(tool.id)}
              className="group grid min-h-11 w-full grid-cols-[4.5rem_minmax(0,1fr)] gap-x-3 rounded-sm py-3 text-left focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
            >
              <span className="font-mono text-sm font-bold leading-snug text-primary underline-offset-4 group-hover:underline">
                {tool.shortName}
              </span>
              <span className="text-sm leading-snug text-muted-foreground transition-colors group-hover:text-foreground">
                <WithFlags text={how} />
              </span>
            </button>
          </li>
        ))}
      </ul>
      {clipped && (
        <button
          type="button"
          onClick={() => setShowAll(true)}
          className="min-h-11 rounded-sm text-sm font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring lg:hidden"
        >
          Show all {connections.length}
        </button>
      )}
    </section>
  );
}

function ToolDetails({
  tool,
  headingRef,
  onSelect,
  onClose,
}: {
  tool: FlywheelTool;
  headingRef: RefObject<HTMLHeadingElement | null>;
  onSelect: (id: string) => void;
  onClose: () => void;
}) {
  const onGitHub = tool.href.startsWith("https://github.com/");

  return (
    <div>
      <div className="flex items-start justify-between gap-3">
        <h2
          ref={headingRef}
          tabIndex={-1}
          className="scroll-mt-24 rounded-sm font-mono text-xl font-bold leading-tight tracking-tight"
        >
          {tool.name}
        </h2>
        <button
          type="button"
          onClick={onClose}
          aria-label="Close"
          className="-mr-2 -mt-2 flex size-11 shrink-0 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring max-lg:hidden"
        >
          <X className="size-4" aria-hidden="true" />
        </button>
      </div>
      <p className="mt-1.5 leading-snug">{tool.tagline}</p>
      <p className="mt-3 text-sm leading-relaxed text-muted-foreground">{tool.description}</p>

      <p className="mt-2 flex flex-wrap items-center gap-x-5 text-sm">
        <a href={tool.href} target="_blank" rel="noopener noreferrer" className={inlineLink}>
          {onGitHub ? "View on GitHub" : "Visit the site"}
          <ExternalLink className="size-3.5" aria-hidden="true" />
        </a>
        {tool.demoUrl && (
          <a href={tool.demoUrl} target="_blank" rel="noopener noreferrer" className={inlineLink}>
            Try the demo
            <ExternalLink className="size-3.5" aria-hidden="true" />
          </a>
        )}
        <span className="text-muted-foreground">
          {tool.language}
          {tool.stars ? `, ${tool.stars.toLocaleString("en-US")} stars` : ""}
        </span>
      </p>

      {tool.installCommand && (
        <CopyLine command={tool.installCommand} label="Install command" className="mt-3" />
      )}

      <div className="mt-7 grid gap-x-10 gap-y-7 md:max-lg:grid-cols-2">
        <ConnectionList
          title={`${tool.shortName} connects to`}
          connections={outgoing(tool)}
          onSelect={onSelect}
        />
        <ConnectionList
          title={`Connects to ${tool.shortName}`}
          connections={incoming(tool)}
          onSelect={onSelect}
        />
      </div>

      <section aria-label="Key features" className="mt-7 max-md:hidden">
        <h3 className="border-b border-border pb-2 font-mono text-sm font-bold">Key features</h3>
        <ul className="divide-y divide-border">
          {tool.features.slice(0, 4).map((feature) => (
            <li key={feature} className="py-2.5 text-sm leading-snug text-muted-foreground">
              {feature}
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}

const STARTING_POINTS: Connection[] = CORE_TOOLS.map((tool) => ({ tool, how: tool.tagline }));

function NothingSelected({
  headingRef,
  onSelect,
}: {
  headingRef: RefObject<HTMLHeadingElement | null>;
  onSelect: (id: string) => void;
}) {
  return (
    <div>
      <h2
        ref={headingRef}
        tabIndex={-1}
        className="scroll-mt-24 rounded-sm font-mono text-xl font-bold leading-tight tracking-tight"
      >
        Pick a tool
      </h2>
      <p className="mb-7 mt-3 text-sm leading-relaxed text-muted-foreground">
        {flywheelDescription.keyInsight}
      </p>
      <ConnectionList title="Core tools" connections={STARTING_POINTS} onSelect={onSelect} />
    </div>
  );
}

// =============================================================================
// EXPLORER: one selection, shared by the map, the picker and the panel
// =============================================================================

export default function FlywheelVisualization() {
  const [selectedId, setSelectedId] = useState<string | null>(FIRST_TOOL_ID);
  const [hoveredId, setHoveredId] = useState<string | null>(null);
  const headingRef = useRef<HTMLHeadingElement>(null);
  const followSelection = useRef(false);

  // With a tool selected, hovering previews lines on the map and leaves the
  // panel alone, so crossing the map to reach the panel does not change it.
  const shown = TOOL_BY_ID.get(selectedId ?? hoveredId ?? "");
  const selected = selectedId ? TOOL_BY_ID.get(selectedId) : undefined;

  const toggle = useCallback((id: string) => {
    setSelectedId((previous) => (previous === id ? null : id));
  }, []);

  // Following a connection, or closing the panel, removes the control that was
  // pressed, so the reader (and keyboard focus) moves to the panel's new heading.
  const follow = useCallback((id: string | null) => {
    followSelection.current = true;
    setSelectedId(id);
  }, []);
  const clear = useCallback(() => follow(null), [follow]);

  useEffect(() => {
    if (!followSelection.current) return;
    followSelection.current = false;
    const heading = headingRef.current;
    heading?.focus({ preventScroll: true });
    heading?.scrollIntoView({ block: "nearest" });
  }, [selectedId]);

  return (
    <div>
      <div className="lg:grid lg:grid-cols-[minmax(0,1fr)_23rem] lg:overflow-hidden lg:rounded-xl lg:border lg:border-border">
        <div className="max-lg:hidden">
          <ToolMap
            selectedId={selectedId}
            hoveredId={hoveredId}
            onSelect={toggle}
            onHover={setHoveredId}
          />
        </div>
        <div className="lg:hidden">
          <ToolPicker selectedId={selectedId} onSelect={setSelectedId} />
        </div>

        {/* The map sets the height; a tool with many connections scrolls in here. */}
        <div className="relative max-lg:mt-7 lg:border-l lg:border-border lg:bg-card">
          <div
            key={shown?.id ?? "none"}
            className="lg:absolute lg:inset-0 lg:overflow-y-auto lg:overscroll-contain lg:p-6"
          >
            {shown ? (
              <ToolDetails
                tool={shown}
                headingRef={headingRef}
                onSelect={follow}
                onClose={clear}
              />
            ) : (
              <NothingSelected headingRef={headingRef} onSelect={follow} />
            )}
          </div>
        </div>
      </div>

      <p role="status" className="sr-only">
        {selected
          ? `${selected.name} selected, ${outgoing(selected).length} connections out and ${incoming(selected).length} in`
          : "No tool selected"}
      </p>

      {/* No "Active" status dot here: nothing on this page probes anything, so a
          live indicator would be an asserted claim. These counts come from
          lib/flywheel. */}
      <p className="mt-4 text-sm leading-relaxed text-muted-foreground max-lg:mt-7">
        {flywheelToolCount} tools, {CONNECTIONS.length} connections, {flywheelTotalStarsLabel}{" "}
        GitHub stars.
        <span className="max-lg:hidden"> The core of the stack is on the inner ring.</span>
      </p>
    </div>
  );
}
