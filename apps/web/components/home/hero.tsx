"use client";

import { ArrowRight } from "lucide-react";
import dynamic from "next/dynamic";
import { useRef, useState } from "react";
import { Jargon } from "@/components/jargon";
import { PageLink as Link } from "@/components/page-link";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { antigravityCli, claudeCode, cloudServer, codex, openSource } from "@/lib/page-terms/hero";
import { cn } from "@/lib/utils";
import styles from "./home.module.css";
import { InstallCommand } from "./install-command";
import { Spectrum } from "./spectrum";
import type { WheelState } from "./wheel-stage";

// A failed download leaves the poster up. Safari also fails it for a visitor
// who moves on before it has finished, so it isn't worth an error.
const FlywheelCanvas = dynamic(() => import("./flywheel-canvas").catch(() => ({ default: () => null })), { ssr: false });

export function Hero({ toolCount }: { toolCount: string }) {
  const copyRef = useRef<HTMLDivElement>(null);
  const rpmRef = useRef<HTMLSpanElement>(null);
  const [wheel, setWheel] = useState<WheelState>("off");
  const spinning = wheel === "spinning";

  return (
    <section className={styles.hero}>
      {/* Drawn in CSS, so the wheel's shape and light are there on first paint
          and stay if WebGL never arrives. */}
      <div aria-hidden="true" className={cn(styles.poster, wheel !== "off" && styles.posterGone)}>
        <span />
      </div>
      {/* The page works without the wheel, so a driver error leaves the poster
          up instead of taking the page down. */}
      <ErrorBoundary fallback={<></>}>
        <FlywheelCanvas
          className={cn(
            "absolute inset-0 transition-opacity duration-1000",
            wheel === "off" ? "opacity-0" : "opacity-100",
            spinning && "cursor-grab data-[grabbing]:cursor-grabbing",
          )}
          avoid={copyRef}
          readout={rpmRef}
          onState={setWheel}
        />
      </ErrorBoundary>
      <div aria-hidden="true" className={styles.heroShade} />

      <div className={cn(styles.gutter, "pointer-events-none relative z-10 mx-auto flex min-h-[inherit] w-full max-w-[88rem] flex-col justify-end pb-10 lg:justify-center lg:pb-0")}>
        <div ref={copyRef} className={cn(styles.heroCopy, "w-full max-w-[46rem] lg:pt-16 [&_a]:pointer-events-auto [&_button]:pointer-events-auto [&_code]:pointer-events-auto [&_p]:pointer-events-auto")}>
          <h1 className={styles.headline}>
            <Spectrum>AI Agents</Spectrum>
            <span className="block">Coding For You</span>
          </h1>
          <p className="mt-5 max-w-[34rem] text-[1.0625rem] leading-relaxed text-slate-300 sm:mt-7 sm:text-xl sm:leading-relaxed">
            One command turns a blank <Jargon term={cloudServer}>cloud server</Jargon> into a crew
            that never sleeps:{" "}
            <span className="whitespace-nowrap">
              <Jargon term={claudeCode}>Claude Code</Jargon>,
            </span>{" "}
            <Jargon term={codex}>Codex</Jargon> and{" "}
            <span className="whitespace-nowrap">
              <Jargon term={antigravityCli}>Antigravity</Jargon>,
            </span>{" "}
            wired together with {toolCount} tools. Free and{" "}
            <Jargon term={openSource}>open source</Jargon>.
          </p>
          <div className="mt-7 flex flex-col gap-3 sm:mt-9 sm:flex-row sm:items-center">
            <Link href="/wizard/os-selection" className={styles.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <p className="text-sm leading-relaxed text-slate-300 max-sm:order-last sm:ml-3 sm:max-w-[15rem]">
              About 30 minutes, start to finish. No terminal experience needed.
            </p>
          </div>
          <InstallCommand className="mt-3 sm:mt-5 sm:max-w-[37.5rem]" />
        </div>
      </div>

      <p aria-hidden="true" className={cn(styles.rpm, "transition-opacity duration-1000", !spinning && "opacity-0")}>
        <span ref={rpmRef} className="tabular-nums text-white">
          1.4
        </span>{" "}
        rpm<span className="max-lg:hidden">. Grab it and give it a spin.</span>
      </p>
    </section>
  );
}
