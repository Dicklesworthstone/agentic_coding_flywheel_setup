"use client";

import { ArrowRight, Check, ChevronRight, Lock } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { DoctorReportPanel } from "@/components/doctor-report-panel";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { Button } from "@/components/ui/button";
import { getLessonFunnelData, initLessonFunnel, sendEvent } from "@/lib/analytics";
import { type LearningGoal, recommendLearningPath } from "@/lib/learningPath";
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
import { useModuleSelection } from "@/lib/userPreferences";
import { cn, isInteractiveKeyboardTarget, withCurrentSearch } from "@/lib/utils";
import { useWizardInstallation } from "@/lib/wizardInstallation";

type Lesson = (typeof LESSONS)[0];

// The parts of the course, each named by the lesson it starts with. The order
// is the lessons' own (lib/lessons.ts); only these names live here.
const PARTS = [
  { startsWith: "welcome", title: "Terminal basics" },
  { startsWith: "agent-commands", title: "Running agents" },
  { startsWith: "ubs", title: "The core tools" },
  { startsWith: "prompt-engineering", title: "Prompting and case studies" },
  { startsWith: "ru", title: "One tool at a time" },
  { startsWith: "swarm-coordination", title: "Working with a swarm" },
  { startsWith: "ast-grep", title: "Your code and your server" },
  { startsWith: "ee", title: "Newer tools" },
] as const;

const SYLLABUS = PARTS.map((part, i) => {
  const start = LESSONS.findIndex((lesson) => lesson.slug === part.startsWith);
  const nextPart = PARTS[i + 1];
  const end = nextPart
    ? LESSONS.findIndex((lesson) => lesson.slug === nextPart.startsWith)
    : LESSONS.length;
  const lessons = LESSONS.slice(start, end);
  return {
    title: part.title,
    lessons,
    minutes: lessons.reduce((sum, lesson) => sum + Number.parseInt(lesson.duration, 10), 0),
  };
});

type QuickReferenceItem = {
  href: string;
  lessonSlug?: string;
  title: string;
  desc: string;
};

const QUICK_REFERENCE_ITEMS: QuickReferenceItem[] = [
  {
    href: "/learn/project-bootstrap",
    lessonSlug: "project-bootstrap",
    title: "Create Your First Project",
    desc: "Guided starter, tests, and first agent task",
  },
  {
    href: "/learn/agent-commands",
    lessonSlug: "agent-commands",
    title: "Agent Commands",
    desc: "Claude, Codex, Antigravity shortcuts",
  },
  {
    href: "/learn/ntm-palette",
    lessonSlug: "ntm-palette",
    title: "NTM Commands",
    desc: "Session management reference",
  },
  {
    href: "/learn/commands",
    title: "Command Reference",
    desc: "Searchable list of key commands",
  },
  {
    href: "/glossary",
    title: "Glossary",
    desc: "Definitions for all jargon terms",
  },
  {
    href: "/troubleshooting",
    title: "Troubleshooting",
    desc: "Fixes for SSH, installer, disk and agent problems",
  },
];

const focusRing =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring";

const sectionHeading = "font-mono text-2xl font-bold leading-tight tracking-[-0.04em]";

const lessonRowId = (slug: string) => `lesson-row-${slug}`;

function LessonRow({
  lesson,
  status,
  isSelected,
  lockHint,
}: {
  lesson: Lesson;
  /** Undefined until saved progress has loaded. */
  status?: LessonStatus;
  isSelected?: boolean;
  /** Why the lesson is locked (e.g. "Finish Welcome first"). */
  lockHint?: string;
}) {
  const [showLockHint, setShowLockHint] = useState(false);
  const isLocked = status === "locked";
  const lockHintId = `lesson-${lesson.slug}-lock-hint`;

  return (
    <li>
      {/* A locked lesson stays in the tab order, so keyboard and screen-reader
          users can discover it and hear why it is unavailable (mirrors the
          sidebar's aria-disabled pattern). Choosing it shows the same reason. */}
      <Link
        id={lessonRowId(lesson.slug)}
        href={`/learn/${lesson.slug}`}
        aria-disabled={isLocked ? "true" : undefined}
        aria-describedby={isLocked && lockHint ? lockHintId : undefined}
        onClick={
          isLocked
            ? (event) => {
                event.preventDefault();
                setShowLockHint(true);
              }
            : undefined
        }
        className={cn(
          "-mx-2 grid min-h-12 scroll-mb-24 scroll-mt-20 grid-cols-[1.75rem_minmax(0,1fr)_auto_2.25rem] items-center gap-x-3 rounded-md px-2 py-2.5 transition-colors sm:min-h-11 sm:grid-cols-[1.75rem_minmax(0,14rem)_minmax(0,1fr)_3.5rem_2.25rem] sm:gap-x-4",
          focusRing,
          isLocked ? "cursor-not-allowed text-muted-foreground" : "hover:bg-muted",
          isSelected && "ring-2 ring-inset ring-primary",
        )}
      >
        <span className="font-mono text-sm tabular-nums text-muted-foreground">
          {lesson.id + 1}
        </span>
        <span className={cn("leading-snug", !isLocked && "font-medium text-foreground")}>
          {lesson.title}
        </span>
        <span className="text-sm leading-snug text-muted-foreground max-sm:hidden">
          {lesson.description}
        </span>
        <span className="whitespace-nowrap text-right text-sm tabular-nums text-muted-foreground">
          {lesson.duration}
        </span>
        <span className="flex justify-end text-sm">
          {status === "completed" && (
            <>
              <Check className="size-4 text-green" aria-hidden="true" />
              <span className="sr-only">Done</span>
            </>
          )}
          {status === "current" && <span className="font-semibold text-primary">Next</span>}
          {status === "reference" && <span className="text-muted-foreground">Open</span>}
          {isLocked && (
            <>
              <Lock className="size-3.5 text-muted-foreground" aria-hidden="true" />
              <span className="sr-only">Locked</span>
            </>
          )}
        </span>
        {isLocked && lockHint && (
          <span
            id={lockHintId}
            className={cn(
              showLockHint ? "col-start-2 -col-end-1 row-start-2 text-sm text-amber" : "sr-only",
            )}
          >
            {lockHint}
          </span>
        )}
      </Link>
    </li>
  );
}

export default function LearnDashboard() {
  const { completedLessons, hasLoaded } = useCompletedLessons();
  const completionPercentage = hasLoaded ? getCompletionPercentage(completedLessons) : 0;
  const nextLesson = hasLoaded ? getNextUncompletedLesson(completedLessons) : undefined;
  const continueLabel = completedLessons.length > 0 ? "Continue" : "Start";
  const router = useRouter();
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
  const lockHint = nextLesson
    ? `Finish ${nextLesson.title} first`
    : "Finish the earlier lessons first";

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
  // Undefined when nothing is selected, so it can never match a locked lesson.
  const selectedSlug = accessibleLessons[effectiveSelectedIndex]?.slug;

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

  // The syllabus is taller than the window, so bring the selected row to it.
  useEffect(() => {
    if (!selectedSlug) return;
    document.getElementById(lessonRowId(selectedSlug))?.scrollIntoView({ block: "nearest" });
  }, [selectedSlug]);

  return (
    <>
      <SiteHeader themeable />

      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 sm:px-8">
          <PageIntro
            title="Learning Hub"
            aside={
              <div>
                <p className="text-muted-foreground">
                  {hasLoaded ? (
                    <>
                      <span className="mr-1 font-mono text-3xl font-bold tracking-[-0.04em] text-foreground">
                        {completedLessons.length}
                      </span>{" "}
                      of {TOTAL_LESSONS} lessons done
                    </>
                  ) : (
                    <span className="inline-flex h-10 items-center">
                      Loading your saved progress...
                    </span>
                  )}
                </p>
                <div
                  role="progressbar"
                  aria-label="Lessons done"
                  aria-valuemin={0}
                  aria-valuemax={100}
                  aria-valuenow={completionPercentage}
                  className="mt-3 h-1 bg-muted"
                >
                  <div
                    className="h-full bg-primary transition-[width] duration-300 motion-reduce:transition-none"
                    style={{ width: `${completionPercentage}%` }}
                  />
                </div>
                {/* On phones the fixed bottom bar below carries the same link,
                    so don't show two of them on one screen. */}
                {hasLoaded && !nextLesson ? (
                  <p className="mt-5">You have finished every lesson.</p>
                ) : (
                  <div className="mt-5 h-12 max-sm:hidden">
                    {nextLesson && (
                      <Button asChild size="lg" className="w-full justify-between">
                        <Link href={`/learn/${nextLesson.slug}`}>
                          <span className="min-w-0 truncate">
                            {continueLabel}: {nextLesson.title}
                          </span>
                          <ArrowRight className="size-4" aria-hidden="true" />
                        </Link>
                      </Button>
                    )}
                  </div>
                )}
              </div>
            }
          >
            <p>
              {TOTAL_LESSONS} short lessons, from Linux basics to running several agents at once. No
              server yet?{" "}
              <Link
                href="/wizard/os-selection"
                className="font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              >
                Start with the setup wizard
              </Link>
              .
            </p>
          </PageIntro>

          <section
            aria-labelledby="learning-next-actions"
            className="grid gap-x-12 gap-y-6 border-t border-border py-10 sm:py-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]"
          >
            <div>
              <h2 id="learning-next-actions" className={sectionHeading}>
                Your next useful steps
              </h2>
              <p className="mt-3 text-sm leading-relaxed text-muted-foreground">
                Based on this browser&apos;s progress and selected stack. A selection does not verify installation.
              </p>
              {installation?.status === "active" && installation.installation && (
                <p className="mt-2 text-sm text-muted-foreground">
                  Using reviewed team profile: {installation.installation.displayName}.
                </p>
              )}
              <label className="mt-5 flex flex-col gap-2 text-sm font-medium">
                What are you working on?
                <select
                  value={learningGoal}
                  onChange={(event) => setLearningGoal(event.target.value as LearningGoal)}
                  className={cn(
                    "min-h-11 w-full rounded-lg border border-border bg-card px-3 py-2 text-base text-foreground sm:max-w-xs",
                    focusRing,
                  )}
                >
                  <option value="learn">Learn the environment</option>
                  <option value="recover">Fix an installation problem</option>
                  <option value="swarm">Coordinate multiple agents</option>
                </select>
              </label>
            </div>

            <div className="min-w-0">
              {installationNeedsReview ? (
                <div role="status" className="space-y-2 text-sm leading-relaxed">
                  <p>
                    {installation.status === "unavailable"
                      ? "Your installation context is unavailable because this browser cannot read its session storage."
                      : "Your reviewed installation needs review again before personalized recommendations or doctor reports are available."}
                  </p>
                  <p>You can keep reading the lessons below.</p>
                  <Link
                    href={withCurrentSearch("/wizard/run-installer")}
                    className="inline-flex min-h-11 items-center text-primary underline decoration-primary/40 underline-offset-4 hover:decoration-primary"
                  >
                    Review installation choices in the setup wizard
                  </Link>
                </div>
              ) : !learningPath ? (
                <p role="status" className="text-sm text-muted-foreground">
                  Loading your local learning context...
                </p>
              ) : (
                <ol
                  className="divide-y divide-border border-y border-border"
                  data-testid="learning-recommendations"
                  data-persona={learningPath.persona}
                  data-signals={learningPath.signalIds.join(",")}
                  data-fallback={learningPath.fallbackReason ?? "none"}
                >
                  {learningPath.recommendations.map((recommendation, index) => (
                    <li key={recommendation.id}>
                      <Link
                        href={recommendation.href}
                        data-recommendation-id={recommendation.id}
                        className={cn(
                          "-mx-2 grid min-h-11 grid-cols-[1.75rem_minmax(0,1fr)_1rem] items-center gap-x-3 rounded-md px-2 py-3.5 transition-colors hover:bg-muted",
                          focusRing,
                        )}
                      >
                        <span className="self-start font-mono text-sm leading-6 text-primary">
                          {index + 1}
                        </span>
                        <span>
                          <span className="block font-semibold leading-6">
                            {recommendation.title}
                          </span>
                          <span className="mt-0.5 block text-sm leading-relaxed text-muted-foreground">
                            {recommendation.reason}
                          </span>
                        </span>
                        <ChevronRight
                          aria-hidden="true"
                          className="size-4 text-muted-foreground"
                        />
                      </Link>
                    </li>
                  ))}
                </ol>
              )}
              <div className="mt-5 empty:hidden">
                <DoctorReportPanel onFindingsChange={receiveDoctorFindings} showUnavailableContext={false} />
              </div>
            </div>
          </section>

          <section aria-labelledby="all-lessons" className="border-t border-border pt-10 sm:pt-12">
            <div className="flex items-end justify-between gap-8">
              <div>
                <h2 id="all-lessons" className={sectionHeading}>
                  All Lessons
                </h2>
                <p className="mt-3 max-w-xl text-sm leading-relaxed text-muted-foreground">
                  They open one at a time, in order. Rows marked Open are reference lessons you can
                  read at any time.
                </p>
              </div>
              <p className="shrink-0 text-sm text-muted-foreground max-lg:hidden">
                <kbd className="font-mono text-foreground">j</kbd> and{" "}
                <kbd className="font-mono text-foreground">k</kbd> to move,{" "}
                <kbd className="font-mono text-foreground">Enter</kbd> to open
              </p>
            </div>

            <div className="mt-8">
              {SYLLABUS.map((part) => {
                const done = part.lessons.filter((lesson) =>
                  completedLessons.includes(lesson.id),
                ).length;
                return (
                  <div
                    key={part.title}
                    className="grid gap-x-12 border-t border-border pb-8 lg:grid-cols-[13rem_minmax(0,1fr)] lg:pb-10"
                  >
                    <div className="pb-1 pt-4 max-lg:flex max-lg:items-baseline max-lg:justify-between max-lg:gap-4 lg:sticky lg:top-16 lg:self-start lg:pt-3">
                      <h3 className="font-mono text-base font-bold leading-6 tracking-tight">
                        {part.title}
                      </h3>
                      <p className="shrink-0 text-sm leading-6 text-muted-foreground">
                        {hasLoaded && done > 0
                          ? `${done} of ${part.lessons.length} done`
                          : `${part.lessons.length} lessons, ${part.minutes} min`}
                      </p>
                    </div>
                    <ol start={part.lessons[0].id + 1} className="divide-y divide-border">
                      {part.lessons.map((lesson) => (
                        <LessonRow
                          key={lesson.id}
                          lesson={lesson}
                          status={
                            hasLoaded ? getLessonStatus(lesson.id, completedLessons) : undefined
                          }
                          isSelected={lesson.slug === selectedSlug}
                          lockHint={lockHint}
                        />
                      ))}
                    </ol>
                  </div>
                );
              })}
            </div>
          </section>

          <section
            aria-labelledby="quick-reference"
            className="grid gap-x-12 gap-y-5 border-t border-border pb-16 pt-10 sm:pb-20 sm:pt-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]"
          >
            <div>
              <h2 id="quick-reference" className={sectionHeading}>
                Quick Reference
              </h2>
              <p className="mt-3 text-sm leading-relaxed text-muted-foreground">
                Pages to keep open while you work.
              </p>
            </div>
            <ul className="grid gap-x-10 border-border max-sm:border-b sm:grid-cols-2">
              {QUICK_REFERENCE_ITEMS.map((item) => {
                const lesson = item.lessonSlug
                  ? LESSONS.find((candidate) => candidate.slug === item.lessonSlug)
                  : undefined;
                const isLockedReference =
                  !!lesson &&
                  hasLoaded &&
                  getLessonStatus(lesson.id, completedLessons) === "locked";

                return (
                  <li key={item.href} className="border-t border-border">
                    <Link
                      href={item.href}
                      aria-describedby={
                        isLockedReference ? `${item.lessonSlug}-lock-hint` : undefined
                      }
                      className={cn(
                        "-mx-2 block rounded-md px-2 py-3 transition-colors hover:bg-muted",
                        focusRing,
                      )}
                    >
                      <span
                        className={cn(
                          "block font-semibold leading-6",
                          isLockedReference && "text-muted-foreground",
                        )}
                      >
                        {item.title}
                      </span>
                      <span
                        id={isLockedReference ? `${item.lessonSlug}-lock-hint` : undefined}
                        className="block text-sm leading-relaxed text-muted-foreground"
                      >
                        {isLockedReference ? lockHint : item.desc}
                      </span>
                    </Link>
                  </li>
                );
              })}
            </ul>
          </section>
        </div>
      </main>

      <SiteFooter />

      {/* On phones the next lesson stays under the thumb. The spacer keeps the
          end of the footer clear of the bar. */}
      {nextLesson && (
        <>
          <div aria-hidden="true" className="h-20 bg-background sm:hidden" />
          <div className="fixed inset-x-0 bottom-0 z-20 border-t border-border bg-background px-5 pb-safe pt-3 sm:hidden">
            <div className="flex items-center justify-between gap-4">
              <div className="min-w-0 flex-1">
                <p className="text-xs text-muted-foreground">Up next</p>
                <p className="truncate text-sm font-medium">{nextLesson.title}</p>
              </div>
              <Button asChild size="lg" className="shrink-0">
                <Link href={`/learn/${nextLesson.slug}`}>
                  {continueLabel}
                  <ArrowRight className="size-4" aria-hidden="true" />
                </Link>
              </Button>
            </div>
          </div>
        </>
      )}
    </>
  );
}
