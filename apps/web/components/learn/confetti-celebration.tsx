"use client";

import confetti from "canvas-confetti";
import { ArrowRight, Check } from "lucide-react";
import { useCallback, useEffect, useRef } from "react";
import home from "@/components/home/home.module.css";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";

const COMPLETION_MESSAGES = [
  "Done. On to the next one.",
  "That's another one lit.",
  "Nice. One more down.",
  "Good. Keep going.",
] as const;

const COLOURS = ["#19dfe8", "#6f9bff", "#a05cff", "#ff57bd", "#ffb04a"];

/**
 * Fire a confetti burst from the center of the screen
 */
function fireConfetti() {
  const count = 200;
  const defaults = {
    origin: { y: 0.7 },
    zIndex: 9999,
    colors: COLOURS,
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
  const defaults = {
    startVelocity: 30,
    spread: 360,
    ticks: 60,
    zIndex: 9999,
    colors: COLOURS,
  };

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

/** What to say when a lesson is finished. */
export function getCompletionMessage(isFinalLesson = false): string {
  if (isFinalLesson) return "That's all of them.";
  return COMPLETION_MESSAGES[Math.floor(Math.random() * COMPLETION_MESSAGES.length)];
}

interface FinalCelebrationModalProps {
  isOpen: boolean;
  onClose: () => void;
  onGoToDashboard: () => void;
}

/** Shown once every lesson is finished. A native dialog: it holds focus, and Escape closes it. */
export function FinalCelebrationModal({
  isOpen,
  onClose,
  onGoToDashboard,
}: FinalCelebrationModalProps) {
  const dialog = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    if (isOpen) dialog.current?.showModal();
  }, [isOpen]);

  if (!isOpen) return null;

  return (
    <dialog
      ref={dialog}
      onClose={onClose}
      onClick={(event) => {
        // The backdrop belongs to the dialog element itself.
        if (event.target === event.currentTarget) event.currentTarget.close();
      }}
      aria-labelledby="celebration-title"
      className="m-auto w-[min(30rem,calc(100vw-2rem))] rounded-3xl border border-white/15 bg-[#0b0d1f] text-center text-foreground shadow-[0_0_120px_-20px_rgb(160_92_255/0.8)] backdrop:bg-[#05060f]/80 motion-safe:animate-in motion-safe:fade-in motion-safe:zoom-in-95 motion-safe:duration-300"
    >
      <div className="p-7 sm:p-10">
        <h2 id="celebration-title" className={home.title}>
          <span className="text-[0.72em]">Congratulations!</span>
        </h2>
        <p className="mt-4 text-lg text-white">You&apos;ve completed all lessons!</p>
        <p className="mt-2 text-[#c6d0ec]">
          The whole ring is lit. Now pick something you want built, and run the loop on it.
        </p>
        <div className="mt-8 flex flex-col items-center gap-3">
          <button type="button" onClick={onGoToDashboard} className={home.cta}>
            <span>
              See the ring <ArrowRight className="size-5" aria-hidden="true" />
            </span>
          </button>
          <button
            type="button"
            onClick={() => dialog.current?.close()}
            className="min-h-11 rounded-xl px-5 font-semibold text-[#c6d0ec] transition-colors hover:text-white focus-visible:outline-2 focus-visible:outline-white"
          >
            Stay Here
          </button>
        </div>
      </div>
    </dialog>
  );
}

interface CompletionToastProps {
  message: string;
  isVisible: boolean;
}

/** Brief notice that a lesson was marked complete */
export function CompletionToast({ message, isVisible }: CompletionToastProps) {
  if (!isVisible) return null;

  return (
    <div
      className="fixed left-1/2 top-20 z-50 -translate-x-1/2 rounded-2xl border border-white/15 bg-[#0b0d1f]/95 px-5 py-3 shadow-[0_0_60px_-10px_rgba(var(--primary-rgb),0.8)] motion-safe:animate-in motion-safe:fade-in motion-safe:slide-in-from-top-4 motion-safe:duration-300"
      role="status"
      aria-live="polite"
    >
      <div className="flex items-center gap-2.5 whitespace-nowrap font-semibold text-white">
        <Check className="size-5 text-primary" strokeWidth={3} aria-hidden="true" />
        {message}
      </div>
    </div>
  );
}
