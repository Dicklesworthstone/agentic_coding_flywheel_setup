"use client";

import confetti from "canvas-confetti";
import { Check } from "lucide-react";
import { useCallback, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";

/**
 * Fire a small confetti burst. It happens once per lesson, 65 times in the
 * course, so it stays modest; the full show is kept for the last one.
 */
function fireConfetti() {
  const count = 70;
  const defaults = {
    origin: { y: 0.7 },
    zIndex: 9999,
  };

  function fire(particleRatio: number, opts: confetti.Options) {
    confetti({
      ...defaults,
      ...opts,
      particleCount: Math.floor(count * particleRatio),
    });
  }

  // Staggered burst for more visual impact
  fire(0.25, {
    spread: 26,
    startVelocity: 55,
  });
  fire(0.2, {
    spread: 60,
  });
  fire(0.35, {
    spread: 100,
    decay: 0.91,
    scalar: 0.8,
  });
  fire(0.1, {
    spread: 120,
    startVelocity: 25,
    decay: 0.92,
    scalar: 1.2,
  });
  fire(0.1, {
    spread: 120,
    startVelocity: 45,
  });
}

/**
 * Fire an extra celebratory confetti for completing all lessons
 */
function fireFinalConfetti() {
  const duration = 3000;
  const animationEnd = Date.now() + duration;
  const defaults = { startVelocity: 30, spread: 360, ticks: 60, zIndex: 9999 };

  function randomInRange(min: number, max: number) {
    return Math.random() * (max - min) + min;
  }

  const interval = setInterval(() => {
    const timeLeft = animationEnd - Date.now();

    if (timeLeft <= 0) {
      clearInterval(interval);
      return;
    }

    const particleCount = 50 * (timeLeft / duration);

    // Fire from both sides
    confetti({
      ...defaults,
      particleCount,
      origin: { x: randomInRange(0.1, 0.3), y: Math.random() - 0.2 },
    });
    confetti({
      ...defaults,
      particleCount,
      origin: { x: randomInRange(0.7, 0.9), y: Math.random() - 0.2 },
    });
  }, 250);
}

/**
 * Hook to trigger confetti celebration
 */
export function useConfetti() {
  const prefersReducedMotion = useReducedMotion();

  const celebrate = useCallback(
    (isFinalLesson = false) => {
      if (prefersReducedMotion) {
        // Skip animation but still provide feedback (handled by caller)
        return;
      }

      if (isFinalLesson) {
        fireFinalConfetti();
      } else {
        fireConfetti();
      }
    },
    [prefersReducedMotion],
  );

  return { celebrate, prefersReducedMotion };
}

/**
 * What just happened, and what happens next: the page moves on by itself.
 */
export function getCompletionMessage(isFinalLesson = false): string {
  return isFinalLesson ? "That was the last lesson" : "Lesson complete. Opening the next one";
}

interface FinalCelebrationModalProps {
  isOpen: boolean;
  onClose: () => void;
  onGoToDashboard: () => void;
}

/**
 * Special celebration modal for completing all lessons
 */
export function FinalCelebrationModal({
  isOpen,
  onClose,
  onGoToDashboard,
}: FinalCelebrationModalProps) {
  const prefersReducedMotion = useReducedMotion();

  useEffect(() => {
    if (isOpen) {
      // Escape key closes modal
      const handleEscape = (e: KeyboardEvent) => {
        if (e.key === "Escape") onClose();
      };
      window.addEventListener("keydown", handleEscape);
      return () => window.removeEventListener("keydown", handleEscape);
    }
  }, [isOpen, onClose]);

  if (!isOpen) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-background/85 px-4"
      onClick={onClose}
      role="dialog"
      aria-modal="true"
      aria-labelledby="celebration-title"
    >
      <div
        className={`w-full max-w-md rounded-xl border border-border bg-card p-6 sm:p-8 ${
          prefersReducedMotion ? "" : "animate-in fade-in duration-200"
        }`}
        onClick={(e) => e.stopPropagation()}
      >
        <h2
          id="celebration-title"
          className="font-mono text-2xl font-bold tracking-[-0.04em] text-foreground"
        >
          Congratulations!
        </h2>

        <p className="mt-3 text-lg text-foreground">You&apos;ve completed all lessons!</p>

        <p className="mt-2 leading-relaxed text-muted-foreground">
          The best next step is a small project of your own on the server. The lessons stay here
          whenever you want to look something up.
        </p>

        <div className="mt-7 flex flex-col gap-3 sm:flex-row">
          {/* The dialog mounts when it opens, so this moves focus into it. */}
          <Button onClick={onGoToDashboard} autoFocus>
            Back to Learning Hub
          </Button>
          <Button variant="outline" onClick={onClose}>
            Stay Here
          </Button>
        </div>
      </div>
    </div>
  );
}

interface CompletionToastProps {
  message: string;
  isVisible: boolean;
}

/**
 * Brief toast notification for lesson completion
 */
export function CompletionToast({ message, isVisible }: CompletionToastProps) {
  const prefersReducedMotion = useReducedMotion();

  if (!isVisible) return null;

  return (
    <div
      className={`fixed inset-x-4 top-16 z-50 mx-auto flex w-fit items-center gap-2.5 rounded-lg border border-border bg-card px-4 py-3 text-sm ${
        prefersReducedMotion ? "" : "animate-in fade-in slide-in-from-top-2 duration-200"
      }`}
      role="status"
      aria-live="polite"
    >
      <Check className="size-4 shrink-0 text-green" aria-hidden="true" />
      <span className="font-medium text-foreground">{message}</span>
    </div>
  );
}
