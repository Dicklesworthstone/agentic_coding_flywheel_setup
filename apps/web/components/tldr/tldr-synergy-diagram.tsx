"use client";

import { Fragment, useMemo, useState } from "react";
import type { TldrFlywheelTool } from "@/lib/tldr-content";
import { cn } from "@/lib/utils";

type SynergyTool = Pick<
  TldrFlywheelTool,
  "id" | "name" | "shortName" | "category" | "synergies"
>;

interface TldrSynergyDiagramProps {
  tools: readonly SynergyTool[];
  className?: string;
  /**
   * Say beside the ring what each connection is, and start on the tool with
   * the most of them. The names link to `#id`, so only the catalog, which has
   * those anchors, should ask for it.
   */
  showConnections?: boolean;
}

// The ring is an SVG that scales with its column. The names are HTML placed in
// percentages on top of it, so they stay the same readable size at any scale.
const VIEW = 400;
const CENTER = VIEW / 2;
const LINE_RADIUS = 122;
const LABEL_RADIUS_PERCENT = 40;

interface Connection {
  key: string;
  from: string;
  to: string;
}

function pointAt(index: number, total: number, radius: number, center: number) {
  const angle = -Math.PI / 2 + (index / total) * 2 * Math.PI;
  // Rounded: the last digits of cos/sin differ between the server's engine and
  // the browser's, which React reports as a hydration mismatch.
  const round = (value: number) => Math.round(value * 100) / 100;
  return {
    x: round(center + Math.cos(angle) * radius),
    y: round(center + Math.sin(angle) * radius),
  };
}

export function TldrSynergyDiagram({
  tools,
  className,
  showConnections = false,
}: TldrSynergyDiagramProps) {
  const core = useMemo(() => tools.filter((tool) => tool.category === "core"), [tools]);

  const connections = useMemo(() => {
    const coreIds = new Set(core.map((tool) => tool.id));
    const seen = new Map<string, Connection>();
    for (const tool of core) {
      for (const { toolId } of tool.synergies) {
        // Two tools that each mention the other are one line.
        const key = [tool.id, toolId].sort().join("-");
        if (coreIds.has(toolId) && !seen.has(key)) seen.set(key, { key, from: tool.id, to: toolId });
      }
    }
    return [...seen.values()];
  }, [core]);

  const partnersOf = (id: string) =>
    connections.flatMap(({ from, to }) => (from === id ? [to] : to === id ? [from] : []));

  const [selected, setSelected] = useState<string | null>(() => {
    if (!showConnections) return null;
    const degree = (id: string) =>
      connections.filter(({ from, to }) => from === id || to === id).length;
    return core.reduce<string | null>(
      (best, { id }) => (best === null || degree(id) > degree(best) ? id : best),
      null,
    );
  });
  // Pointing at a tool, or reaching it by keyboard, previews it without
  // changing which one is chosen.
  const [preview, setPreview] = useState<string | null>(null);
  const active = preview ?? selected;

  const activeTool = core.find((tool) => tool.id === active);
  const partnerIds = active ? partnersOf(active) : [];
  const partners = core.filter((tool) => partnerIds.includes(tool.id));
  const described = (activeTool?.synergies ?? []).flatMap(({ toolId, description }) => {
    const partner = core.find((tool) => tool.id === toolId);
    return partner ? [{ partner, description }] : [];
  });
  const undescribed = partners.filter(
    (tool) => !described.some(({ partner }) => partner.id === tool.id),
  );
  const isActive = ({ from, to }: Connection) => from === active || to === active;

  const nodeIndex = new Map(core.map((tool, index) => [tool.id, index]));
  const line = (connection: Connection) => {
    const from = pointAt(nodeIndex.get(connection.from) ?? 0, core.length, LINE_RADIUS, CENTER);
    const to = pointAt(nodeIndex.get(connection.to) ?? 0, core.length, LINE_RADIUS, CENTER);
    return { x1: from.x, y1: from.y, x2: to.x, y2: to.y };
  };

  return (
    <div
      className={cn(
        showConnections &&
          "grid gap-x-14 gap-y-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,30rem)] lg:items-center",
        className,
      )}
    >
      <div
        role="region"
        aria-label="Tool synergy diagram (scrolls sideways when needed)"
        className={cn("relative mx-auto aspect-square w-full max-w-[30rem]", showConnections && "lg:order-2")}
      >
        <svg
          viewBox={`0 0 ${VIEW} ${VIEW}`}
          className="absolute inset-0 size-full"
          role="img"
          aria-label={`${core.length} core tools in a ring, with a line between every two that work together`}
        >
          <g className="stroke-border" strokeWidth={1}>
            {connections.map((connection) => (
              <line key={connection.key} {...line(connection)} vectorEffect="non-scaling-stroke" />
            ))}
          </g>
          {/* Drawn again on top, so a chosen tool's lines are never crossed out by the rest. */}
          <g className="stroke-primary" strokeWidth={1.5}>
            {connections.filter(isActive).map((connection) => (
              <line key={connection.key} {...line(connection)} vectorEffect="non-scaling-stroke" />
            ))}
          </g>
          {core.map((tool, index) => {
            const { x, y } = pointAt(index, core.length, LINE_RADIUS, CENTER);
            const lit = tool.id === active || partnerIds.includes(tool.id);
            return (
              <circle
                key={tool.id}
                cx={x}
                cy={y}
                r={tool.id === active ? 6 : 4}
                className={lit ? "fill-primary" : "fill-muted-foreground"}
              />
            );
          })}
          <text
            x={CENTER}
            y={CENTER}
            textAnchor="middle"
            dominantBaseline="central"
            fontSize={18}
            strokeWidth={12}
            strokeLinejoin="round"
            paintOrder="stroke"
            className="fill-foreground stroke-background font-mono font-bold"
          >
            Flywheel
          </text>
        </svg>

        {core.map((tool, index) => {
          const { x, y } = pointAt(index, core.length, LABEL_RADIUS_PERCENT, 50);
          return (
            <button
              key={tool.id}
              type="button"
              aria-pressed={selected === tool.id}
              aria-label={`Show connections for ${tool.shortName}`}
              onClick={() =>
                setSelected((current) =>
                  // The catalog always explains one tool; elsewhere a second tap clears.
                  current === tool.id && !showConnections ? null : tool.id,
                )
              }
              // Touch fires no useful "leave", so only a mouse previews.
              onPointerEnter={(event) => event.pointerType === "mouse" && setPreview(tool.id)}
              onPointerLeave={() => setPreview(null)}
              onFocus={(event) =>
                event.currentTarget.matches(":focus-visible") && setPreview(tool.id)
              }
              onBlur={() => setPreview(null)}
              style={{ left: `${x}%`, top: `${y}%` }}
              className={cn(
                "absolute inline-flex min-h-11 min-w-11 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-md font-mono text-[0.8125rem] transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:text-sm",
                tool.id === active
                  ? "font-bold text-primary"
                  : partnerIds.includes(tool.id)
                    ? "font-bold text-foreground"
                    : "text-muted-foreground hover:text-foreground",
              )}
            >
              {tool.shortName}
            </button>
          );
        })}
      </div>

      {showConnections && activeTool ? (
        <div className="min-w-0 lg:min-h-[25rem]">
          <h3 className="font-mono text-base font-bold">
            {activeTool.name}{" "}
            <span className="font-normal text-muted-foreground">
              {partners.length} {partners.length === 1 ? "connection" : "connections"}
            </span>
          </h3>
          <dl className="mt-3 divide-y divide-border border-y border-border">
            {described.map(({ partner, description }) => (
              <div
                key={partner.id}
                className="grid grid-cols-[4.5rem_minmax(0,1fr)] gap-x-4 py-2.5 leading-relaxed"
              >
                <dt className="font-mono text-sm leading-6">
                  <ToolLink tool={partner} />
                </dt>
                <dd className="text-[0.9375rem] text-muted-foreground">{description}</dd>
              </div>
            ))}
          </dl>
          {undescribed.length > 0 && (
            <p className="mt-3 text-sm leading-relaxed text-muted-foreground">
              Also connects to{" "}
              {undescribed.map((tool, index) => (
                <Fragment key={tool.id}>
                  {index > 0 && ", "}
                  <span className="font-mono">
                    <ToolLink tool={tool} />
                  </span>
                </Fragment>
              ))}
              .
            </p>
          )}
        </div>
      ) : (
        <p className="mx-auto mt-2 min-h-12 max-w-md text-center text-sm leading-relaxed text-muted-foreground">
          {activeTool ? (
            <>
              <span className="font-medium text-foreground">{activeTool.name}</span> works with{" "}
              {partners.map((tool) => tool.shortName).join(", ")}
            </>
          ) : (
            "Tap or hover a tool to see its connections"
          )}
        </p>
      )}
    </div>
  );
}

function ToolLink({ tool }: { tool: SynergyTool }) {
  return (
    <a
      href={`#${tool.id}`}
      className="rounded-sm font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
    >
      {tool.shortName}
    </a>
  );
}

export default TldrSynergyDiagram;
