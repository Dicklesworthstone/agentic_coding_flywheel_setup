"use client";

import * as CheckboxPrimitive from "@radix-ui/react-checkbox";
import { m } from "framer-motion";
import type * as React from "react";

import { cn } from "@/lib/utils";

/**
 * Animated checkmark SVG with draw effect.
 * Animates on mount when the checkbox becomes checked.
 */
function AnimatedCheck({ className }: { className?: string }) {
  return (
    <m.svg
      viewBox="0 0 12 12"
      className={cn("size-4.5", className)}
      fill="none"
      stroke="currentColor"
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round"
      initial={{ opacity: 0, scale: 0.8 }}
      animate={{ opacity: 1, scale: 1 }}
      transition={{ duration: 0.15, ease: "easeOut" }}
    >
      <m.path
        d="M2.5 6.5L5 9L9.5 3.5"
        initial={{ pathLength: 0 }}
        animate={{ pathLength: 1 }}
        transition={{
          duration: 0.2,
          ease: "easeOut",
          delay: 0.05,
        }}
      />
    </m.svg>
  );
}

function Checkbox({ className, ...props }: React.ComponentProps<typeof CheckboxPrimitive.Root>) {
  return (
    <CheckboxPrimitive.Root
      data-slot="checkbox"
      className={cn(
        "peer grid size-6 shrink-0 place-content-center rounded-[0.45rem] border-2 border-white/45 bg-white/5 transition duration-150 hover:border-white data-[state=checked]:border-green data-[state=checked]:bg-green data-[state=checked]:text-[#05060f] data-[state=checked]:shadow-[0_0_22px_-2px_var(--green)] aria-invalid:border-destructive focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white disabled:cursor-not-allowed disabled:opacity-50",
        className,
      )}
      {...props}
    >
      <CheckboxPrimitive.Indicator
        data-slot="checkbox-indicator"
        className="grid place-content-center text-current"
      >
        <AnimatedCheck />
      </CheckboxPrimitive.Indicator>
    </CheckboxPrimitive.Root>
  );
}

export { Checkbox };
