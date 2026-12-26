"use client";

import dynamic from "next/dynamic";
import { type ReactNode, useCallback, useRef, useState } from "react";
import home from "@/components/home/home.module.css";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { COMPLETE_GUIDE_OUTLINE } from "@/lib/guide-outlines";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn, spectrumRgb } from "@/lib/utils";
import { jumpToGuideTarget } from "./guide-components";
import guide from "./guide.module.css";

const EngineCanvas = dynamic(() => import("./engine-canvas").catch(() => ({ default: () => null })), { ssr: false });

/** The complete guide's cover: the whole engine, taken apart. */
export function Engine({ children }: { children: ReactNode }) {
  const frame = useRef<HTMLDivElement>(null);
  const [state, setState] = useState<WheelState>("off");
  const reducedMotion = useReducedMotion();
  const open = useCallback(
    (id: string) => {
      // Its part may still be on the way, see GuideArticle.
      if (!jumpToGuideTarget(id, !reducedMotion)) window.location.hash = id;
    },
    [reducedMotion],
  );

  return (
    <div className={guide.hero}>
      {/* Its own boundary: if WebGL fails, the still picture stays. */}
      <ErrorBoundary fallback={<></>}>
        <EngineCanvas
          parts={COMPLETE_GUIDE_OUTLINE}
          frame={frame}
          onPick={open}
          onState={setState}
          className={cn(guide.scene, state === "off" && guide.sceneOff, state === "spinning" && guide.canGrab)}
        />
      </ErrorBoundary>
      <div className={cn(home.gutter, guide.cover)}>
        <div ref={frame} className={guide.frame}>
          <svg viewBox="-100 -100 200 200" aria-hidden="true" className={cn(guide.poster, state !== "off" && guide.posterGone)}>
            <g fill="none" strokeWidth="5">
              {COMPLETE_GUIDE_OUTLINE.map((part, i) => {
                const at = i - (COMPLETE_GUIDE_OUTLINE.length - 1) / 2;
                return (
                  <ellipse
                    key={part.id}
                    rx="11"
                    ry={26 + ((i * 7) % 11)}
                    transform={`translate(${at * 13.5} ${at * -8}) rotate(-30)`}
                    stroke={`rgb(${spectrumRgb(i / (COMPLETE_GUIDE_OUTLINE.length - 1))})`}
                  />
                );
              })}
            </g>
          </svg>
        </div>
        <div className={guide.copy}>{children}</div>
      </div>
      <div aria-hidden="true" className={guide.heroFoot} />
    </div>
  );
}
