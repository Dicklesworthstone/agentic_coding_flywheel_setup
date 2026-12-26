"use client";

import dynamic from "next/dynamic";
import { type CSSProperties, type ReactNode, useRef, useState } from "react";
import guide from "@/components/complete-guide/guide.module.css";
import home from "@/components/home/home.module.css";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { cn } from "@/lib/utils";

const GyroscopeCanvas = dynamic(() => import("./gyroscope-canvas").catch(() => ({ default: () => null })), { ssr: false });

export interface GyroRing {
  name: string;
  hex: string;
  /** What it does for the wheel it holds. */
  does: string;
  /** The heading in the guide that explains it. */
  href: string;
}

/** From the outside in. */
const RINGS: readonly GyroRing[] = [
  { name: "Agent Mail", hex: "#19dfe8", does: "keeps your agents out of each other’s way", href: "#three-tools-agent-mail-solves-coordination" },
  { name: "br", hex: "#ffb04a", does: "holds the work, cut into tasks", href: "#three-tools-br-solves-task-structure" },
  { name: "bv", hex: "#a05cff", does: "points at what to do next", href: "#three-tools-bv-solves-routing" },
];

/** The core guide's cover: the flywheel, held steady by three rings. */
export function Gyroscope({ children }: { children: ReactNode }) {
  const frame = useRef<HTMLDivElement>(null);
  const lit = useRef<number | null>(null);
  const [state, setState] = useState<WheelState>("off");
  const point = (ring: number | null) => () => {
    lit.current = ring;
  };

  return (
    <div className={guide.hero}>
      {/* Its own boundary: if WebGL fails, the still picture stays. */}
      <ErrorBoundary fallback={<></>}>
        <GyroscopeCanvas
          rings={RINGS}
          frame={frame}
          lit={lit}
          onState={setState}
          className={cn(guide.scene, state === "off" && guide.sceneOff, state === "spinning" && guide.canGrab)}
        />
      </ErrorBoundary>
      <div className={cn(home.gutter, guide.cover)}>
        <div ref={frame} className={guide.frame}>
          <svg viewBox="-100 -100 200 200" aria-hidden="true" className={cn(guide.poster, state !== "off" && guide.posterGone)}>
            <g fill="none" strokeWidth="6">
              <ellipse rx="86" ry="60" transform="rotate(-24)" stroke="#19dfe8" />
              <ellipse rx="42" ry="74" transform="rotate(-14)" stroke="#ffb04a" />
              <ellipse rx="60" ry="22" transform="rotate(-14)" stroke="#a05cff" />
            </g>
          </svg>
        </div>
        <div className={guide.copy}>{children}</div>
        <ul role="list" className={guide.legend}>
          {RINGS.map((ring, i) => (
            <li key={ring.name}>
              <a
                href={ring.href}
                style={{ "--c": ring.hex } as CSSProperties}
                onPointerEnter={point(i)}
                onPointerLeave={point(null)}
                onFocus={point(i)}
                onBlur={point(null)}
              >
                <b>{ring.name}</b> <span>{ring.does}</span>
              </a>
            </li>
          ))}
        </ul>
      </div>
      <div aria-hidden="true" className={guide.heroFoot} />
    </div>
  );
}
