"use client";

import * as CheckboxPrimitive from "@radix-ui/react-checkbox";
import type * as React from "react";
import { motion as m } from "@/components/motion";
import { cn } from "@/lib/utils";

/**
 * Animated checkmark SVG with draw effect.
 * Animates on mount when the checkbox becomes checked.
 */
function AnimatedCheck({ className }: { className?: string }) {
  return (
    <m.svg
      viewBox="0 0 12 12"
      className={cn("size-4", className)}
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
        // The empty box is outlined in the muted text colour, not the hairline
        // colour: a control's edge has to reach 3:1 (WCAG 1.4.11).
        "peer size-5 shrink-0 rounded-[4px] border border-muted-foreground bg-background transition-colors duration-150 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background disabled:cursor-not-allowed disabled:opacity-50 aria-invalid:border-destructive data-[state=checked]:border-primary data-[state=checked]:bg-primary data-[state=checked]:text-primary-foreground",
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
