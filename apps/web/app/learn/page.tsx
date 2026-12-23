"use client";

import {
  Book,
  BookOpen,
  Check,
  ChevronRight,
  Clock,
  GraduationCap,
  Home,
  List,
  Lock,
  Play,
  Sparkles,
  Terminal,
  Wrench,
  Zap,
} from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { motion } from "@/components/motion";
import { Button } from "@/components/ui/button";
import { DoctorReportPanel } from "@/components/doctor-report-panel";
import { getLessonFunnelData, initLessonFunnel, sendEvent } from "@/lib/analytics";
import { springs } from "@/lib/design-tokens";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import {
  getCompletedLessons,
  getCompletionPercentage,
  getLessonStatus,
  getNextUncompletedLesson,
  LESSONS,
  type LessonStatus,
  TOTAL_LESSONS,
  useCompletedLessons,
} from "@/lib/lessonProgress";
import { isInteractiveKeyboardTarget, withCurrentSearch } from "@/lib/utils";
import { recommendLearningPath, type LearningGoal } from "@/lib/learningPath";
import { useModuleSelection } from "@/lib/userPreferences";
import { useWizardInstallation } from "@/lib/wizardInstallation";

type QuickReferenceItem = {
  href: string;
  lessonSlug?: string;
  icon: typeof Terminal;
  title: string;
  desc: string;
  gradient: string;
};

const QUICK_REFERENCE_ITEMS: QuickReferenceItem[] = [
  {
    href: "/learn/project-bootstrap",
    lessonSlug: "project-bootstrap",
    icon: Sparkles,
    title: "Create Your First Project",
    desc: "Guided starter, tests, and first agent task",
    gradient: "from-emerald-500/10 to-teal-500/5",
  },
  {
    href: "/learn/agent-commands",
    lessonSlug: "agent-commands",
    icon: Terminal,
    title: "Agent Commands",
    desc: "Claude, Codex, Antigravity shortcuts",
    gradient: "from-violet-500/10 to-violet-500/5",
  },
  {
    href: "/learn/ntm-palette",
    lessonSlug: "ntm-palette",
    icon: BookOpen,
    title: "NTM Commands",
    desc: "Session management reference",
    gradient: "from-blue-500/10 to-blue-500/5",
  },
  {
    href: "/learn/commands",
    icon: List,
    title: "Command Reference",
    desc: "Searchable list of key commands",
    gradient: "from-emerald-500/10 to-emerald-500/5",
  },
  {
    href: "/glossary",
    icon: Book,
    title: "Glossary",
    desc: "Definitions for all jargon terms",
    gradient: "from-amber-500/10 to-amber-500/5",
  },
  {
    href: "/troubleshooting",
    icon: Wrench,
    title: "Troubleshooting",
    desc: "Fixes for SSH, installer, disk and agent problems",
    gradient: "from-rose-500/10 to-rose-500/5",
  },
];

function LessonCard({
  lesson,
  status,
  index,
  isSelected,
  prefersReducedMotion,
  lockHint,
}: {
  lesson: (typeof LESSONS)[0];
  status: LessonStatus;
  index: number;
  isSelected?: boolean;
  prefersReducedMotion?: boolean;
  /** Why the card is locked (e.g. "Complete Welcome first"); shown and announced. */
  lockHint?: string;
}) {
  const isAccessible = status !== "locked";
  const lockHintId = `lesson-${lesson.slug}-lock-hint`;
  const cardRef = useRef<HTMLDivElement>(null);

  // The arrow keys and j/k move the selection instead of the page, so the page
  // has to follow the selected card.
  useEffect(() => {
    if (!isSelected) return;
    cardRef.current?.scrollIntoView({
      block: "nearest",
      behavior: prefersReducedMotion ? "auto" : "smooth",
    });
  }, [isSelected, prefersReducedMotion]);

  const cardContent = (
    <motion.div
      ref={cardRef}
      initial={prefersReducedMotion ? false : { opacity: 0, y: 20 }}
      animate={{ opacity: 1, y: 0 }}
      transition={
        prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: index * 0.04 }
      }
      whileHover={isAccessible && !prefersReducedMotion ? { y: -6, scale: 1.02 } : undefined}
      whileTap={isAccessible && !prefersReducedMotion ? { scale: 0.98 } : undefined}
      className="h-full scroll-my-6"
    >
      <div
        className={`group relative h-full overflow-hidden rounded-2xl border p-5 transition duration-500 ${
          status === "completed"
            ? "border-[oklch(0.72_0.19_145/0.4)] bg-[oklch(0.72_0.19_145/0.08)]"
            : status === "current"
              ? "border-primary/50 bg-primary/10"
              : status === "reference"
                ? "border-white/[0.08] bg-white/[0.02]"
                : "border-white/[0.06] bg-white/[0.02]"
        } ${isAccessible ? "cursor-pointer hover:border-primary/60 hover:bg-white/[0.06]" : "cursor-not-allowed"} ${
          isSelected ? "ring-2 ring-primary ring-offset-2 ring-offset-black" : ""
        } backdrop-blur-xl`}
      >
        {/* Ambient glow on hover */}
        {isAccessible && (
          <div className="pointer-events-none absolute inset-0 bg-gradient-to-br from-primary/10 via-transparent to-emerald-500/5 opacity-0 transition-opacity duration-500 group-hover:opacity-100 group-focus-within:opacity-100" />
        )}

        {/* Top gradient line */}
        {status === "current" && (
          <div className="absolute inset-x-0 top-0 h-px bg-gradient-to-r from-transparent via-primary to-transparent" />
        )}

        {/* Status indicator */}
        <div className="absolute right-4 top-4">
          {status === "completed" ? (
            <motion.div
              className="flex h-7 w-7 items-center justify-center rounded-full bg-[oklch(0.72_0.19_145)] shadow-lg shadow-[oklch(0.72_0.19_145/0.4)]"
              initial={{ scale: 0 }}
              animate={{ scale: 1 }}
              transition={springs.bouncy}
            >
              <Check className="h-4 w-4 text-white" />
            </motion.div>
          ) : status === "current" ? (
            <div
              className={`flex h-7 w-7 items-center justify-center rounded-full bg-primary shadow-lg shadow-primary/40 ${
                prefersReducedMotion ? "" : "animate-badge-pulse"
              }`}
            >
              <Play className="h-3.5 w-3.5 text-primary-foreground" />
            </div>
          ) : status === "reference" ? (
            <div className="flex h-7 w-7 items-center justify-center rounded-full bg-white/[0.06] backdrop-blur">
              <BookOpen className="h-3.5 w-3.5 text-muted-foreground/70" />
            </div>
          ) : (
            <div className="flex h-7 w-7 items-center justify-center rounded-full bg-white/[0.06] backdrop-blur">
              <Lock className="h-3.5 w-3.5 text-muted-foreground/60" />
            </div>
          )}
        </div>

        {/* Lesson number with glow */}
        <div
          className={`mb-4 flex h-10 w-10 items-center justify-center rounded-xl font-mono text-sm font-bold transition duration-300 ${
            status === "completed"
              ? "bg-[oklch(0.72_0.19_145/0.2)] text-[oklch(0.72_0.19_145)]"
              : status === "current"
                ? "bg-primary/20 text-primary shadow-lg shadow-primary/20"
                : "bg-white/[0.04] text-muted-foreground"
          } group-hover:bg-primary/20 group-hover:text-primary`}
        >
          {lesson.id + 1}
        </div>

        {/* Title */}
        <h3
          className={`mb-2 text-lg font-semibold transition-colors ${status === "locked" ? "text-muted-foreground" : "text-foreground group-hover:text-primary"}`}
        >
          {lesson.title}
        </h3>

        {/* Description */}
        <p className="mb-4 text-sm leading-relaxed text-muted-foreground">
          {lesson.description}
        </p>

        {/* Duration with icon */}
        <div className="flex items-center gap-1.5 text-xs text-muted-foreground">
          <Clock className="h-3.5 w-3.5" />
          <span>{lesson.duration}</span>
        </div>

        {/* Lock reason: visible to everyone, referenced via aria-describedby */}
        {!isAccessible && lockHint && (
          <p
            id={lockHintId}
            className="mt-2 flex items-center gap-1.5 text-xs text-muted-foreground"
          >
            <Lock className="h-3 w-3 shrink-0" aria-hidden="true" />
            <span>{lockHint}</span>
          </p>
        )}

        {/* Hover arrow */}
        {isAccessible && (
          <ChevronRight className="absolute bottom-4 right-4 h-5 w-5 text-primary/40 opacity-0 transition duration-300 group-hover:translate-x-1 group-hover:text-primary group-hover:opacity-100 group-focus-within:translate-x-1 group-focus-within:text-primary group-focus-within:opacity-100" />
        )}
      </div>
    </motion.div>
  );

  if (isAccessible) {
    return (
      <Link href={`/learn/${lesson.slug}`} className="block h-full">
        {cardContent}
      </Link>
    );
  }

  // Locked: still in the tab order so keyboard and screen-reader users can
  // discover the lesson and hear why it is unavailable (mirrors the sidebar's
  // aria-disabled pattern and the Quick Reference lockHint pattern below).
  return (
    <Link
      href={`/learn/${lesson.slug}`}
      aria-disabled="true"
      aria-describedby={lockHint ? lockHintId : undefined}
      onClick={(event) => {
        event.preventDefault();
      }}
      className="block h-full rounded-2xl focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-primary/70 focus-visible:ring-offset-2 focus-visible:ring-offset-black"
    >
      {cardContent}
    </Link>
  );
}

export default function LearnDashboard() {
  const { completedLessons, hasLoaded } = useCompletedLessons();
  const completionPercentage = hasLoaded ? getCompletionPercentage(completedLessons) : 0;
  const nextLesson = hasLoaded ? getNextUncompletedLesson(completedLessons) : undefined;
  const router = useRouter();
  const prefersReducedMotion = useReducedMotion();
  const hasTrackedPageView = useRef(false);
  const [selection, selectionLoaded] = useModuleSelection();
  const installation = useWizardInstallation();
  const installationNeedsReview = installation?.status === "review_required" ||
    installation?.status === "unavailable";
  const [learningGoal, setLearningGoal] = useState<LearningGoal>("learn");
  const [doctorNeedsAttention, setDoctorNeedsAttention] = useState<boolean | null>(null);
  const receiveDoctorFindings = useCallback((value: boolean | null) => setDoctorNeedsAttention(value), []);
  const hasSelection = installation?.status === "active" ||
    selection.profile !== "full" || completedLessons.length > 0;
  const learningPath = hasLoaded && selectionLoaded ? recommendLearningPath({ completedLessons,
    selection: hasSelection ? selection : undefined, goal: learningGoal, doctorNeedsAttention: doctorNeedsAttention === true }) : null;

  // Track learning hub page view
  useEffect(() => {
    if (hasTrackedPageView.current) return;
    hasTrackedPageView.current = true;

    const hydratedCompletedLessons = getCompletedLessons();
    const hydratedCompletionPercentage = getCompletionPercentage(hydratedCompletedLessons);
    const hydratedNextLesson = getNextUncompletedLesson(hydratedCompletedLessons);

    // Initialize lesson funnel if not already started
    if (!getLessonFunnelData()) {
      initLessonFunnel(TOTAL_LESSONS);
    }

    // Track learning hub visit with context
    sendEvent("learning_hub_visit", {
      completed_lessons: hydratedCompletedLessons.length,
      total_lessons: TOTAL_LESSONS,
      completion_percentage: hydratedCompletionPercentage,
      next_lesson: hydratedNextLesson?.slug || "all_complete",
    });
  }, []);

  // Keyboard navigation state
  const [selectedIndex, setSelectedIndex] = useState(-1);
  const accessibleLessons = useMemo(() => {
    if (!hasLoaded) {
      return [];
    }
    return LESSONS.filter((lesson) => {
      const status = getLessonStatus(lesson.id, completedLessons);
      return status !== "locked";
    });
  }, [completedLessons, hasLoaded]);
  const effectiveSelectedIndex =
    selectedIndex >= 0 && selectedIndex < accessibleLessons.length ? selectedIndex : -1;

  // Keyboard navigation handler
  const handleKeyDown = useCallback(
    (e: KeyboardEvent) => {
      if (!hasLoaded) {
        return;
      }
      if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey) {
        return;
      }
      if (isInteractiveKeyboardTarget(e.target)) {
        return;
      }

      switch (e.key) {
        case "j":
        case "ArrowDown":
          e.preventDefault();
          setSelectedIndex((prev) => (prev < accessibleLessons.length - 1 ? prev + 1 : prev));
          break;
        case "k":
        case "ArrowUp":
          e.preventDefault();
          setSelectedIndex((prev) => (prev > 0 ? prev - 1 : 0));
          break;
        case "Enter":
          if (effectiveSelectedIndex >= 0) {
            const lesson = accessibleLessons[effectiveSelectedIndex];
            router.push(`/learn/${lesson.slug}`);
          }
          break;
        case "Escape":
          setSelectedIndex(-1);
          break;
      }
    },
    [accessibleLessons, effectiveSelectedIndex, hasLoaded, router],
  );

  useEffect(() => {
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [handleKeyDown]);

  return (
    <main id="main-content" tabIndex={-1} className="text-aa-floor relative min-h-screen bg-black">
      {/* Ambient background effects */}
      <div className="pointer-events-none fixed inset-0">
        {/* Primary glow - top left */}
        <div className="absolute -left-32 -top-32 h-[600px] w-[600px] rounded-full bg-primary/8 blur-[150px]" />
        {/* Secondary glow - bottom right */}
        <div className="absolute -bottom-32 -right-32 h-[500px] w-[500px] rounded-full bg-emerald-500/6 blur-[120px]" />
        {/* Accent glow - center */}
        <div className="absolute left-1/2 top-1/3 h-[400px] w-[400px] -translate-x-1/2 rounded-full bg-violet-500/4 blur-[100px]" />
      </div>

      <div className="relative mx-auto max-w-6xl px-4 py-6 sm:px-6 md:px-8 lg:px-12 lg:py-10">
        {/* Header navigation */}
        <motion.header
          className="mb-8 flex items-center justify-between lg:mb-12"
          initial={prefersReducedMotion ? false : { opacity: 0, y: -10 }}
          animate={{ opacity: 1, y: 0 }}
          transition={prefersReducedMotion ? { duration: 0 } : springs.smooth}
        >
          <Link
            href="/"
            aria-label="Home"
            className="group flex items-center gap-2 text-muted-foreground transition-colors hover:text-foreground"
          >
            <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-white/[0.04] backdrop-blur transition-colors group-hover:bg-white/[0.08]">
              <Home className="h-4 w-4" />
            </div>
            <span className="hidden text-sm sm:block">Home</span>
          </Link>

          <div className="flex items-center gap-3 sm:gap-4">
            <span className="hidden text-xs text-muted-foreground lg:block">
              <kbd className="rounded border border-white/10 bg-white/[0.04] px-1.5 py-0.5 font-mono text-xs">
                j
              </kbd>
              /
              <kbd className="rounded border border-white/10 bg-white/[0.04] px-1.5 py-0.5 font-mono text-xs">
                k
              </kbd>{" "}
              to navigate
            </span>
            <Link
              href="/wizard/os-selection"
              className="group flex items-center gap-2 rounded-lg bg-white/[0.04] px-3 py-2 text-muted-foreground backdrop-blur transition hover:bg-white/[0.08] hover:text-foreground"
            >
              <Terminal className="h-4 w-4" />
              <span className="text-sm">Setup Wizard</span>
            </Link>
          </div>
        </motion.header>

        {/* Hero section */}
        <motion.section
          className="mb-10 text-center lg:mb-14"
          initial={prefersReducedMotion ? false : { opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.1 }}
        >
          {/* Icon with glow */}
          <motion.div
            className="mb-5 inline-flex"
            initial={prefersReducedMotion ? false : { scale: 0.8, opacity: 0 }}
            animate={{ scale: 1, opacity: 1 }}
            transition={prefersReducedMotion ? { duration: 0 } : { ...springs.bouncy, delay: 0.2 }}
          >
            <div className="relative">
              <div className="absolute inset-0 rounded-2xl bg-primary/30 blur-xl" />
              <div className="relative flex h-16 w-16 items-center justify-center rounded-2xl border border-primary/20 bg-primary/10 backdrop-blur-xl lg:h-20 lg:w-20">
                <GraduationCap className="h-8 w-8 text-primary lg:h-10 lg:w-10" />
              </div>
              <Sparkles
                className={`absolute -right-1 -top-1 h-5 w-5 text-primary ${prefersReducedMotion ? "" : "animate-pulse"}`}
              />
            </div>
          </motion.div>

          <h1 className="mb-4 bg-gradient-to-b from-white via-white to-white/60 bg-clip-text font-mono text-3xl font-bold tracking-tight text-transparent sm:text-4xl lg:text-5xl">
            Learning Hub
          </h1>
          <p className="mx-auto max-w-2xl text-base text-muted-foreground sm:text-lg">
            Master your agentic coding environment with hands-on lessons.
            <span className="hidden sm:inline">
              {" "}
              Start from the basics and progress to advanced workflows.
            </span>
          </p>
        </motion.section>

        <section aria-labelledby="learning-next-actions" className="mb-10 border-y border-white/15 py-6 lg:mb-14">
          <div className="flex flex-col justify-between gap-4 sm:flex-row sm:items-center">
            <div>
              <h2 id="learning-next-actions" className="text-xl font-semibold">Your next useful steps</h2>
              <p className="mt-2 max-w-2xl text-sm text-muted-foreground">
                Based on this browser&apos;s progress and selected stack. A selection does not verify installation.
              </p>
              {installation?.status === "active" && installation.installation && (
                <p className="mt-2 text-sm text-muted-foreground">
                  Using reviewed team profile: {installation.installation.displayName}.
                </p>
              )}
            </div>
            <label className="flex shrink-0 flex-col gap-2 text-sm font-medium">
              What are you working on?
              <select value={learningGoal} onChange={(event) => setLearningGoal(event.target.value as LearningGoal)}
                className="min-h-11 rounded-lg border border-border bg-background px-3 py-2 text-foreground">
                <option value="learn">Learn the environment</option>
                <option value="recover">Fix an installation problem</option>
                <option value="swarm">Coordinate multiple agents</option>
              </select>
            </label>
          </div>
          {installationNeedsReview ? (
            <div role="status" className="mt-5 space-y-2 text-sm">
              <p>
                {installation.status === "unavailable"
                  ? "Your installation context is unavailable because this browser cannot read its session storage."
                  : "Your reviewed installation needs review again before personalized recommendations or doctor reports are available."}
              </p>
              <p>You can keep reading the lessons below.</p>
              <Link href={withCurrentSearch("/wizard/run-installer")} className="inline-flex min-h-11 items-center underline">
                Review installation choices in the setup wizard
              </Link>
            </div>
          ) : !learningPath ? <p role="status" className="mt-5 text-sm">Loading your local learning context...</p> : (
            <ol className="mt-5 grid gap-3 md:grid-cols-3" data-testid="learning-recommendations" data-persona={learningPath.persona}
              data-signals={learningPath.signalIds.join(",")} data-fallback={learningPath.fallbackReason ?? "none"}>
              {learningPath.recommendations.map((recommendation, index) => (
                <li key={recommendation.id} className="min-w-0">
                  <Link href={recommendation.href} data-recommendation-id={recommendation.id}
                    className="group flex h-full min-h-11 flex-col gap-3 rounded-xl border border-white/15 bg-white/[0.03] p-4 focus-visible:outline-hidden transition-colors hover:border-primary/60 hover:bg-primary/5 focus-visible:ring-2 focus-visible:ring-primary">
                    <span className="flex items-center justify-between gap-3 font-semibold">
                      <span><span className="mr-2 font-mono text-sm text-primary">{index + 1}.</span>{recommendation.title}</span>
                      <ChevronRight aria-hidden="true" className="h-4 w-4 shrink-0 text-muted-foreground" />
                    </span>
                    <span className="text-sm leading-relaxed text-muted-foreground">{recommendation.reason}</span>
                  </Link>
                </li>
              ))}
            </ol>
          )}
          <div className="mt-5"><DoctorReportPanel onFindingsChange={receiveDoctorFindings} showUnavailableContext={false} /></div>
        </section>

        {/* Progress card - glassmorphic */}
        <motion.section
          initial={prefersReducedMotion ? false : { opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.2 }}
        >
          <div className="group relative mb-10 overflow-hidden rounded-2xl border border-primary/20 bg-primary/5 p-5 backdrop-blur-xl transition duration-500 hover:border-primary/30 sm:p-6 lg:mb-14 lg:p-8">
            {/* Inner glow */}
            <div className="pointer-events-none absolute inset-0 bg-gradient-to-br from-primary/10 via-transparent to-emerald-500/5" />

            {/* Top shimmer line */}
            <div className="absolute inset-x-0 top-0 h-px bg-gradient-to-r from-transparent via-primary/50 to-transparent" />

            <div className="relative flex flex-col gap-6 lg:flex-row lg:items-center lg:justify-between">
              <div className="flex-1">
                <div className="mb-2 flex items-center gap-2">
                  <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-primary/20">
                    <BookOpen className="h-4 w-4 text-primary" />
                  </div>
                  <h2 className="text-lg font-semibold">Your Progress</h2>
                </div>
                <p className="text-sm text-muted-foreground sm:text-base">
                  {!hasLoaded
                    ? "Loading your saved progress..."
                    : completedLessons.length === TOTAL_LESSONS
                      ? "🎉 Congratulations! You've mastered all lessons."
                      : nextLesson
                        ? `Up next: ${nextLesson.title}`
                        : "Begin your learning journey"}
                </p>
              </div>

              <div className="flex items-center gap-5 lg:gap-6">
                {/* Circular progress with glow */}
                <motion.div
                  className="relative h-18 w-18 sm:h-20 sm:w-20"
                  initial={prefersReducedMotion ? false : { scale: 0.8, opacity: 0 }}
                  animate={{ scale: 1, opacity: 1 }}
                  transition={
                    prefersReducedMotion ? { duration: 0 } : { ...springs.bouncy, delay: 0.3 }
                  }
                >
                  {/* Glow behind progress ring */}
                  <div className="absolute inset-0 rounded-full bg-primary/20 blur-lg" />
                  <svg className="relative h-full w-full -rotate-90" viewBox="0 0 36 36">
                    <path
                      d="M18 2.0845 a 15.9155 15.9155 0 0 1 0 31.831 a 15.9155 15.9155 0 0 1 0 -31.831"
                      fill="none"
                      className="stroke-white/[0.08]"
                      strokeWidth="2.5"
                    />
                    <motion.path
                      d="M18 2.0845 a 15.9155 15.9155 0 0 1 0 31.831 a 15.9155 15.9155 0 0 1 0 -31.831"
                      fill="none"
                      className="stroke-primary"
                      strokeWidth="2.5"
                      strokeLinecap="round"
                      initial={
                        prefersReducedMotion
                          ? { strokeDasharray: `${completionPercentage}, 100` }
                          : { strokeDasharray: "0, 100" }
                      }
                      animate={{ strokeDasharray: `${completionPercentage}, 100` }}
                      transition={
                        prefersReducedMotion
                          ? { duration: 0 }
                          : { duration: 1, delay: 0.5, ease: "easeOut" }
                      }
                      style={{ filter: "drop-shadow(0 0 6px oklch(0.7 0.2 280 / 0.5))" }}
                    />
                  </svg>
                  <div className="absolute inset-0 flex items-center justify-center">
                    <span className="font-mono text-base font-bold text-primary sm:text-lg">
                      {hasLoaded ? `${completionPercentage}%` : "..."}
                    </span>
                  </div>
                </motion.div>

                {/* Stats */}
                <div>
                  <motion.div
                    className="font-mono text-3xl font-bold text-primary sm:text-4xl"
                    initial={prefersReducedMotion ? false : { opacity: 0, x: -10 }}
                    animate={{ opacity: 1, x: 0 }}
                    transition={
                      prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.4 }
                    }
                    style={{ textShadow: "0 0 30px oklch(0.7 0.2 280 / 0.3)" }}
                  >
                    {hasLoaded ? `${completedLessons.length}/${TOTAL_LESSONS}` : "--"}
                  </motion.div>
                  <div className="text-sm text-muted-foreground">lessons complete</div>
                </div>
              </div>
            </div>

            {/* Progress bar with shimmer */}
            <div className="relative mt-5 lg:mt-6">
              <div className="h-2 overflow-hidden rounded-full bg-white/[0.06]">
                <motion.div
                  className="relative h-full bg-gradient-to-r from-primary via-primary to-emerald-400"
                  initial={
                    prefersReducedMotion ? { width: `${completionPercentage}%` } : { width: 0 }
                  }
                  animate={{ width: `${completionPercentage}%` }}
                  transition={
                    prefersReducedMotion
                      ? { duration: 0 }
                      : { duration: 0.8, delay: 0.5, ease: "easeOut" }
                  }
                  style={{ boxShadow: "0 0 20px oklch(0.7 0.2 280 / 0.5)" }}
                >
                  {/* Shimmer effect */}
                  <div className="absolute inset-0 bg-gradient-to-r from-transparent via-white/25 to-transparent -translate-x-full animate-[shimmer_2s_infinite]" />
                </motion.div>
              </div>
            </div>

            {/* Continue button */}
            {hasLoaded && nextLesson && (
              <motion.div
                // On phones the fixed bottom bar below carries the same
                // Continue link, so don't show two CTAs on one screen.
                className="mt-5 hidden sm:block lg:mt-6"
                initial={prefersReducedMotion ? false : { opacity: 0, y: 10 }}
                animate={{ opacity: 1, y: 0 }}
                transition={
                  prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.6 }
                }
              >
                <Button asChild size="lg" className="group w-full gap-2 sm:w-auto">
                  <Link href={`/learn/${nextLesson.slug}`}>
                    <Zap className="h-4 w-4" />
                    Continue Learning
                    <ChevronRight className="h-4 w-4 transition-transform group-hover:translate-x-0.5" />
                  </Link>
                </Button>
              </motion.div>
            )}
          </div>
        </motion.section>

        {/* Lessons grid */}
        <motion.section
          className="mb-10 lg:mb-14"
          initial={prefersReducedMotion ? false : { opacity: 0 }}
          animate={{ opacity: 1 }}
          transition={prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.3 }}
        >
          <h2 className="mb-5 text-xl font-semibold lg:mb-6 lg:text-2xl">All Lessons</h2>
          {hasLoaded ? (
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 lg:gap-5">
              {LESSONS.map((lesson, index) => {
                const status = getLessonStatus(lesson.id, completedLessons);
                const accessibleIndex = accessibleLessons.findIndex((l) => l.id === lesson.id);
                return (
                  <LessonCard
                    key={lesson.id}
                    lesson={lesson}
                    status={status}
                    index={index}
                    // Locked lessons have accessibleIndex -1, which used to
                    // match the "nothing selected" sentinel and ring every
                    // locked card.
                    isSelected={accessibleIndex >= 0 && accessibleIndex === effectiveSelectedIndex}
                    prefersReducedMotion={prefersReducedMotion}
                    lockHint={
                      status === "locked"
                        ? nextLesson
                          ? `Complete ${nextLesson.title} first`
                          : "Complete the earlier lessons first"
                        : undefined
                    }
                  />
                );
              })}
            </div>
          ) : (
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 lg:gap-5">
              {LESSONS.slice(0, 8).map((lesson) => (
                <div
                  key={lesson.id}
                  className="overflow-hidden rounded-2xl border border-white/[0.06] bg-white/[0.02] p-5 backdrop-blur-xl"
                >
                  <div className="mb-4 h-10 w-10 animate-pulse rounded-xl bg-white/[0.06]" />
                  <div className="mb-3 h-5 w-3/4 animate-pulse rounded bg-white/[0.06]" />
                  <div className="mb-2 h-4 w-full animate-pulse rounded bg-white/[0.04]" />
                  <div className="mb-6 h-4 w-5/6 animate-pulse rounded bg-white/[0.04]" />
                  <div className="h-3 w-16 animate-pulse rounded bg-white/[0.04]" />
                </div>
              ))}
            </div>
          )}
        </motion.section>

        {/* Quick reference links - glassmorphic */}
        <motion.section
          initial={prefersReducedMotion ? false : { opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.5 }}
        >
          <div className="relative overflow-hidden rounded-2xl border border-white/[0.08] bg-white/[0.02] p-5 backdrop-blur-xl sm:p-6 lg:p-8">
            {/* Subtle gradient */}
            <div className="pointer-events-none absolute inset-0 bg-gradient-to-br from-white/[0.03] via-transparent to-transparent" />

            <h2 className="relative mb-5 text-lg font-semibold lg:mb-6 lg:text-xl">
              Quick Reference
            </h2>
            <div className="relative grid gap-3 sm:grid-cols-2 sm:gap-4">
              {QUICK_REFERENCE_ITEMS.map((item, index) => {
                const lesson = item.lessonSlug
                  ? LESSONS.find((candidate) => candidate.slug === item.lessonSlug)
                  : undefined;
                const isLockedReference =
                  !!lesson &&
                  (!hasLoaded || getLessonStatus(lesson.id, completedLessons) === "locked");
                const lockHint = !hasLoaded
                  ? "Loading saved progress..."
                  : nextLesson
                    ? `Complete ${nextLesson.title} first`
                    : "Complete the earlier lessons first";

                const cardContent = (
                  <>
                    <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-white/[0.06] transition-colors group-hover:bg-white/[0.1]">
                      <item.icon className="h-5 w-5 text-muted-foreground transition-colors group-hover:text-foreground" />
                    </div>
                    <div className="min-w-0">
                      <div className="font-medium transition-colors group-hover:text-primary">
                        {item.title}
                      </div>
                      <div
                        id={isLockedReference ? `${item.lessonSlug}-lock-hint` : undefined}
                        className="truncate text-sm text-muted-foreground"
                      >
                        {isLockedReference ? lockHint : item.desc}
                      </div>
                    </div>
                    {!isLockedReference && (
                      <ChevronRight className="ml-auto h-4 w-4 shrink-0 text-muted-foreground/40 opacity-0 transition group-hover:translate-x-0.5 group-hover:opacity-100 group-focus-within:translate-x-0.5 group-focus-within:opacity-100" />
                    )}
                  </>
                );

                return (
                  <motion.div
                    key={item.href}
                    initial={prefersReducedMotion ? false : { opacity: 0, y: 10 }}
                    animate={{ opacity: 1, y: 0 }}
                    transition={
                      prefersReducedMotion
                        ? { duration: 0 }
                        : { ...springs.smooth, delay: 0.6 + index * 0.05 }
                    }
                    whileHover={prefersReducedMotion ? undefined : { y: -3, scale: 1.01 }}
                  >
                    <Link
                      href={item.href}
                      aria-describedby={
                        isLockedReference ? `${item.lessonSlug}-lock-hint` : undefined
                      }
                      className={`group flex items-center gap-4 rounded-xl border border-white/[0.06] bg-gradient-to-br ${item.gradient} p-4 backdrop-blur transition duration-300 hover:border-white/[0.12] hover:bg-white/[0.04] ${
                        isLockedReference ? "opacity-60 hover:opacity-80" : ""
                      }`}
                    >
                      {cardContent}
                    </Link>
                  </motion.div>
                );
              })}
            </div>
          </div>
        </motion.section>

        {/* Footer */}
        <motion.footer
          className="mt-10 pb-28 text-center text-sm text-muted-foreground sm:pb-0 lg:mt-14"
          initial={prefersReducedMotion ? false : { opacity: 0 }}
          animate={{ opacity: 1 }}
          transition={prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.8 }}
        >
          <p>
            Need to set up your VPS first?{" "}
            <Link
              href="/wizard/os-selection"
              className="inline-flex min-h-6 items-center text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:text-primary/80 hover:decoration-primary"
            >
              Start the setup wizard →
            </Link>
          </p>
        </motion.footer>
      </div>

      {/* Mobile fixed bottom bar - glassmorphic */}
      {hasLoaded && nextLesson && (
        <motion.div
          className="fixed inset-x-0 bottom-0 z-50 border-t border-white/[0.08] bg-black/80 p-4 pb-safe backdrop-blur-xl sm:hidden"
          initial={prefersReducedMotion ? false : { y: 100 }}
          animate={{ y: 0 }}
          transition={prefersReducedMotion ? { duration: 0 } : { ...springs.smooth, delay: 0.5 }}
        >
          {/* Top glow line */}
          <div className="absolute inset-x-0 top-0 h-px bg-gradient-to-r from-transparent via-primary/30 to-transparent" />

          <div className="flex items-center justify-between gap-3">
            <div className="min-w-0 flex-1">
              <p className="truncate text-xs text-muted-foreground/60">Up next</p>
              <p className="truncate text-sm font-medium">{nextLesson.title}</p>
            </div>
            <Button asChild size="lg" className="shrink-0 gap-1.5">
              <Link href={`/learn/${nextLesson.slug}`}>
                Continue
                <ChevronRight className="h-4 w-4" />
              </Link>
            </Button>
          </div>
        </motion.div>
      )}
    </main>
  );
}
