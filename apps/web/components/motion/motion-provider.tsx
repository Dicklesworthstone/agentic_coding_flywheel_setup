"use client";

import { domAnimation, LazyMotion, MotionConfig } from "framer-motion";
import { useEffect } from "react";
import { springs } from "./index";
import { restOffscreen, restOffscreenLoops } from "./rest-offscreen";
import { showSelectedSpectrum } from "./selected-spectrum";

interface MotionProviderProps {
  children: React.ReactNode;
}

const features = { ...domAnimation, restOffscreen };

/**
 * MotionProvider wraps the app with optimized Framer Motion configuration.
 *
 * Features:
 * - LazyMotion with domAnimation for smaller bundle (~13KB gzipped vs ~25KB full)
 * - MotionConfig sets default transition for consistent feel across app
 * - Strict mode catches missing features at build time
 * - Endless animations of every kind rest while they're out of sight
 *
 * Usage: Wrap your app's root layout with this provider:
 * <MotionProvider>{children}</MotionProvider>
 */
export function MotionProvider({ children }: MotionProviderProps) {
  useEffect(restOffscreenLoops, []);
  useEffect(showSelectedSpectrum, []);
  useEffect(() => {
    // From here on entrances run; the root layout's inline script stands down.
    document.documentElement.dataset.started = "true";
  }, []);

  return (
    <LazyMotion features={features} strict>
      <MotionConfig transition={springs.smooth} reducedMotion="user">
        {children}
      </MotionConfig>
    </LazyMotion>
  );
}
