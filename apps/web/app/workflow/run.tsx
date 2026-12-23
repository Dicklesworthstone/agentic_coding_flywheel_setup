"use client";

import dynamic from "next/dynamic";
import { type CSSProperties, type ReactNode, useRef, useState } from "react";
import home from "@/components/home/home.module.css";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { cn, spectrumRgb } from "@/lib/utils";
import { AGENTS, CUT, PLANS, place, STAGES, type Track } from "./run-path";
import styles from "./workflow.module.css";

// A failed download leaves the drawing up, as it does for the home page's wheel.
const RunCanvas = dynamic(() => import("./run-canvas").catch(() => ({ default: () => null })), { ssr: false });

export interface Stage {
  /** The section it's a link to. */
  id: string;
  name: string;
  about: string;
  hex: string;
}

/** One track as an SVG path, in a box a hundred wide for each stage and four hundred high. */
function trace(track: Track, lane: number, from: number, to: number, upright: boolean): string {
  const steps = Math.round((to - from) * 14);
  return Array.from({ length: steps + 1 }, (_, i) => {
    const u = from + ((to - from) * i) / steps;
    const along = (u * 100).toFixed(0);
    const across = place(track, lane, u)[0] * 100;
    return `${i ? "L" : "M"}${upright ? `${(200 + across).toFixed(0)} ${along}` : `${along} ${(200 - across).toFixed(0)}`}`;
  }).join("");
}

/** The tracks drawn flat: up on first paint, and there for good without WebGL. */
function Drawing({ upright }: { upright: boolean }) {
  return (
    <svg
      viewBox={upright ? `0 0 400 ${STAGES * 100}` : `0 0 ${STAGES * 100} 400`}
      preserveAspectRatio="none"
      data-upright={upright || undefined}
      fill="none"
      strokeWidth="2"
    >
      {Array.from({ length: PLANS }, (_, lane) => (
        <path key={lane} d={trace("plan", lane, 0, CUT, upright)} stroke={`rgb(${spectrumRgb((lane * 0.8) / PLANS)})`} vectorEffect="non-scaling-stroke" />
      ))}
      {Array.from({ length: AGENTS }, (_, lane) => (
        <path key={lane} d={trace("agent", lane, CUT, STAGES, upright)} stroke={`rgb(${spectrumRgb(lane / (AGENTS - 1))})`} vectorEffect="non-scaling-stroke" />
      ))}
    </svg>
  );
}

/** The top of /workflow: the whole job as a marble run, with each stage a link to its section. */
export function Run({ stages, children }: { stages: Stage[]; children: ReactNode }) {
  const band = useRef<HTMLDivElement>(null);
  const lit = useRef<number | null>(null);
  const [state, setState] = useState<WheelState>("off");

  return (
    <section className={styles.hero}>
      {/* The links below work without the run, so a driver error only costs the picture. */}
      <ErrorBoundary fallback={<></>}>
        <RunCanvas
          className={cn("absolute inset-0 transition-opacity duration-700", state === "off" && "opacity-0")}
          band={band}
          lit={lit}
          onState={setState}
        />
      </ErrorBoundary>
      <div className={`${home.gutter} ${styles.copy}`}>{children}</div>
      <div className={`${home.gutter} ${styles.track}`}>
        <div ref={band} aria-hidden="true" className={styles.band} data-gone={state !== "off" || undefined}>
          <Drawing upright={false} />
          <Drawing upright />
        </div>
        <nav aria-label="The five stages">
          <ol className={styles.stages}>
            {stages.map((stage, i) => (
              <li key={stage.id} style={{ "--c": stage.hex } as CSSProperties}>
                <a
                  href={`#${stage.id}`}
                  onPointerEnter={() => {
                    lit.current = i;
                  }}
                  onPointerLeave={() => {
                    lit.current = null;
                  }}
                  onFocus={() => {
                    lit.current = i;
                  }}
                  onBlur={() => {
                    lit.current = null;
                  }}
                >
                  <strong>{stage.name}</strong>
                  <span>{stage.about}</span>
                </a>
              </li>
            ))}
          </ol>
        </nav>
      </div>
    </section>
  );
}
