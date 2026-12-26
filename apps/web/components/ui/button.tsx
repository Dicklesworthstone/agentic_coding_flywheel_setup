"use client";

import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";
import type { HTMLMotionProps } from "framer-motion";
import { Loader2 } from "lucide-react";
import * as React from "react";
import { AnimatePresence, motion as m, springs } from "@/components/motion";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";

/**
 * Button variants with Apple HIG compliant sizing:
 * - default: 44px (minimum touch target)
 * - sm: 36px (for compact contexts)
 * - lg: 52px (comfortable touch)
 * - xl: 56px (hero CTAs)
 */
const buttonVariants = cva(
  "relative inline-flex items-center justify-center gap-2 overflow-hidden whitespace-nowrap rounded-xl text-base font-semibold transition disabled:pointer-events-none disabled:opacity-45 [&_svg]:pointer-events-none [&_svg:not([class*='size-'])]:size-4 shrink-0 [&_svg]:shrink-0 focus-visible:outline-2 focus-visible:outline-offset-3 focus-visible:outline-white",
  {
    variants: {
      variant: {
        // White, with the page's own colour round it, like the buttons on the home page.
        default:
          "bg-linear-to-b from-white to-[#dfe6ff] font-bold text-[#0a0d24] shadow-[0_0_0_2px_var(--primary),0_10px_44px_-8px_rgba(var(--primary-rgb),0.85)] hover:shadow-[0_0_0_3px_var(--primary),0_14px_60px_-4px_var(--primary)]",
        destructive: "bg-destructive font-bold text-[#0a0d24] shadow-[0_10px_44px_-10px_var(--destructive)] hover:brightness-110",
        outline: "border border-white/25 bg-white/5 text-white hover:border-white/50 hover:bg-white/12",
        secondary: "bg-white/12 text-white hover:bg-white/20",
        ghost: "text-[#c6d0ec] hover:bg-white/10 hover:text-white",
        link: "text-white underline decoration-primary decoration-2 underline-offset-4",
      },
      size: {
        default: "h-11 px-5",
        sm: "h-9 px-4 text-[0.9375rem] rounded-lg",
        lg: "h-13 px-7 text-[1.0625rem] rounded-2xl",
        xl: "h-14 px-8 text-lg rounded-2xl",
        icon: "size-11 rounded-xl",
        "icon-sm": "size-9 rounded-lg",
        "icon-lg": "size-12 rounded-xl",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  },
);

type ButtonVariantProps = VariantProps<typeof buttonVariants>;

type LoadingSpinnerProps = {
  className?: string;
  reducedMotion: boolean;
};

function LoadingSpinner({ className, reducedMotion }: LoadingSpinnerProps) {
  if (reducedMotion) {
    return <Loader2 className={cn("h-4 w-4", className)} aria-hidden="true" />;
  }

  return (
    <m.span
      className={cn("inline-flex", className)}
      animate={{ rotate: 360 }}
      transition={{ duration: 1, repeat: Infinity, ease: "linear" }}
      aria-hidden="true"
    >
      <Loader2 className="h-4 w-4" />
    </m.span>
  );
}

interface ButtonProps extends Omit<HTMLMotionProps<"button">, "children">, ButtonVariantProps {
  asChild?: boolean;
  children?: React.ReactNode;
  /** Disable motion animations (for server components or reduced motion) */
  disableMotion?: boolean;
  /** Show loading spinner and disable button */
  loading?: boolean;
  /** Optional text to show alongside spinner when loading (if omitted, only spinner shown) */
  loadingText?: string;
  /** Optional loading progress (0-100) for determinate loading states */
  loadingProgress?: number;
}

/**
 * Button component with spring animations and HIG-compliant touch targets.
 *
 * Features:
 * - 44px minimum height (default) for reliable touch targets
 * - Spring-based hover and tap animations
 * - Multiple variants: default, destructive, outline, secondary, ghost, link
 * - Multiple sizes: sm (36px), default (44px), lg (52px), xl (56px)
 * - Icon-only variants with square proportions
 */
const Button = React.forwardRef<HTMLButtonElement, ButtonProps>(
  (
    {
      className,
      variant = "default",
      size = "default",
      asChild = false,
      disableMotion = false,
      loading = false,
      loadingText,
      loadingProgress,
      children,
      disabled,
      ...props
    },
    ref,
  ) => {
    const isDisabled = disabled || loading;
    const prefersReducedMotion = useReducedMotion();
    const shouldDisableMotion = disableMotion || prefersReducedMotion;

    const clampedProgress =
      typeof loadingProgress === "number" ? Math.max(0, Math.min(100, loadingProgress)) : undefined;
    const showShimmer = loading && !shouldDisableMotion && variant !== "link";
    const showProgress = loading && typeof clampedProgress === "number";

    const content = (
      <span className="relative z-10 inline-flex items-center justify-center gap-2">
        <m.span
          className="inline-flex items-center gap-2"
          aria-hidden={loading}
          // Without this, every button on a page asks the browser for its styles as it mounts.
          initial={false}
          animate={{ opacity: loading ? 0 : 1, scale: loading ? 0.98 : 1 }}
          transition={shouldDisableMotion ? { duration: 0 } : { duration: 0.15 }}
        >
          {children}
        </m.span>
        <AnimatePresence>
          {loading && (
            <m.span
              key="loading"
              className="absolute inset-0 inline-flex items-center justify-center gap-2"
              initial={shouldDisableMotion ? {} : { opacity: 0, scale: 0.96 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={shouldDisableMotion ? {} : { opacity: 0, scale: 0.96 }}
              transition={shouldDisableMotion ? { duration: 0 } : { duration: 0.15 }}
            >
              <LoadingSpinner reducedMotion={shouldDisableMotion} />
              {loadingText && <span>{loadingText}</span>}
            </m.span>
          )}
        </AnimatePresence>
      </span>
    );

    // For asChild, use Slot without motion
    if (asChild) {
      return (
        <Slot
          ref={ref as React.Ref<HTMLElement>}
          className={cn(buttonVariants({ variant, size, className }))}
          {...(props as React.ComponentPropsWithoutRef<typeof Slot>)}
        >
          {children}
        </Slot>
      );
    }

    // For link variant or when motion should be disabled, render without animations
    // This respects both the explicit disableMotion prop and user's reduced motion preference
    if (variant === "link" || shouldDisableMotion) {
      return (
        <button
          type="button"
          ref={ref}
          disabled={isDisabled}
          aria-busy={loading}
          className={cn(buttonVariants({ variant, size, className }))}
          {...(props as React.ComponentPropsWithoutRef<"button">)}
        >
          {showShimmer && (
            <span className="pointer-events-none absolute inset-0 z-0">
              <span className="absolute inset-0 animate-shimmer-sweep bg-gradient-to-r from-transparent via-white/15 to-transparent" />
            </span>
          )}
          {showProgress && (
            <span className="pointer-events-none absolute inset-x-0 bottom-0 z-10 h-1 overflow-hidden rounded-b-xl bg-current/15">
              <m.span
                className="block h-full bg-current/50"
                initial={{ width: 0 }}
                animate={{ width: `${clampedProgress}%` }}
                transition={shouldDisableMotion ? { duration: 0 } : { duration: 0.3 }}
              />
            </span>
          )}
          {content}
        </button>
      );
    }

    // Motion-enhanced button with spring animations
    // Using m.button (not motion.button) for LazyMotion compatibility
    return (
      <m.button
        type="button"
        ref={ref}
        disabled={isDisabled}
        aria-busy={loading}
        className={cn(buttonVariants({ variant, size, className }))}
        whileHover={isDisabled ? {} : { scale: 1.02 }}
        whileTap={isDisabled ? {} : { scale: 0.98 }}
        transition={springs.snappy}
        {...props}
      >
        {showShimmer && (
          <span className="pointer-events-none absolute inset-0 z-0">
            <span className="absolute inset-0 animate-shimmer-sweep bg-gradient-to-r from-transparent via-white/15 to-transparent" />
          </span>
        )}
        {showProgress && (
          <span className="pointer-events-none absolute inset-x-0 bottom-0 z-10 h-1 overflow-hidden rounded-b-xl bg-current/15">
            <m.span
              className="block h-full bg-current/50"
              initial={{ width: 0 }}
              animate={{ width: `${clampedProgress}%` }}
              transition={shouldDisableMotion ? { duration: 0 } : { duration: 0.3 }}
            />
          </span>
        )}
        {content}
      </m.button>
    );
  },
);

Button.displayName = "Button";

export { Button, buttonVariants };
