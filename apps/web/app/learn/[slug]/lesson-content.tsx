"use client";

import { ArrowLeft, ArrowRight, Check, ChevronLeft, ChevronRight, Lock } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  type CSSProperties,
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import {
  CompletionToast,
  FinalCelebrationModal,
  getCompletionMessage,
  useConfetti,
} from "@/components/learn/confetti-celebration";
import { renderLessonComponent } from "@/components/lessons";
import { Button } from "@/components/ui/button";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { useLessonAnalytics } from "@/lib/hooks/useLessonAnalytics";
import {
  getLessonStatus,
  getNextLesson,
  getNextUncompletedLesson,
  getPreviousLesson,
  isLessonAccessible,
  LESSONS,
  type Lesson,
  useCompletedLessons,
} from "@/lib/lessonProgress";
import { cn, isInteractiveKeyboardTarget } from "@/lib/utils";
import {
  getStepBySlug,
  TOTAL_STEPS as TOTAL_WIZARD_STEPS,
  useCompletedSteps,
} from "@/lib/wizardSteps";

interface Props {
  lesson: Lesson;
}

// Sidebar scroll persistence (#356). sessionStorage keeps the lesson list where
// the reader left it for the lifetime of the tab, without leaking into new tabs.
const SIDEBAR_SCROLL_KEY = "acfs-learning-hub-sidebar-scroll-top";

function readSidebarScrollTop(): number | null {
  try {
    const raw = window.sessionStorage.getItem(SIDEBAR_SCROLL_KEY);
    if (raw === null) return null;
    const value = Number(raw);
    return Number.isFinite(value) && value >= 0 ? value : null;
  } catch {
    // Storage can be blocked (private mode, hardened browsers). Persistence is
    // a convenience; never let it break the page.
    return null;
  }
}

function saveSidebarScrollTop(scrollTop: number): void {
  try {
    window.sessionStorage.setItem(SIDEBAR_SCROLL_KEY, String(Math.max(0, Math.round(scrollTop))));
  } catch {
    // Same rationale as readSidebarScrollTop: storage failures are non-fatal.
  }
}

const focusRing =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring";

// Reading progress hook
function useReadingProgress() {
  const [progress, setProgress] = useState(0);

  useEffect(() => {
    const updateProgress = () => {
      const scrollTop = window.scrollY;
      const docHeight = document.documentElement.scrollHeight - window.innerHeight;
      const scrollPercent = docHeight > 0 ? (scrollTop / docHeight) * 100 : 0;
      setProgress(Math.min(100, Math.max(0, scrollPercent)));
    };

    window.addEventListener("scroll", updateProgress, { passive: true });
    updateProgress();
    return () => window.removeEventListener("scroll", updateProgress);
  }, []);

  return progress;
}

/** Every lesson, with the one being read marked. Wide screens only. */
function LessonSidebar({
  completedLessons,
  currentLessonId,
}: {
  completedLessons: number[];
  currentLessonId: number;
}) {
  const navRef = useRef<HTMLElement | null>(null);
  const currentLessonRef = useRef<HTMLLIElement | null>(null);

  // Restore the lesson list's scroll position before paint, and persist it as
  // the reader scrolls, so switching lessons never loses their place (#356).
  useLayoutEffect(() => {
    const nav = navRef.current;
    if (!nav) return;

    const persist = () => saveSidebarScrollTop(nav.scrollTop);
    const savedScrollTop = readSidebarScrollTop();
    if (nav.scrollTop > 0) {
      // The reader already scrolled the server-rendered list before hydration
      // attached the listener below; keep their place instead of yanking it.
      persist();
    } else if (savedScrollTop !== null) {
      nav.scrollTop = savedScrollTop;
    } else {
      // First visit in this tab: reveal the current lesson instead of showing
      // the top of a 60+ entry list.
      const currentLesson = currentLessonRef.current;
      if (currentLesson) {
        const offsetWithinList =
          currentLesson.getBoundingClientRect().top -
          nav.getBoundingClientRect().top +
          nav.scrollTop;
        nav.scrollTop = Math.max(
          0,
          offsetWithinList - (nav.clientHeight - currentLesson.offsetHeight) / 2,
        );
      }
    }

    let pendingFrame: number | null = null;
    const schedulePersist = () => {
      if (pendingFrame !== null) return;
      pendingFrame = window.requestAnimationFrame(() => {
        pendingFrame = null;
        persist();
      });
    };

    nav.addEventListener("scroll", schedulePersist, { passive: true });
    window.addEventListener("pagehide", persist);

    return () => {
      nav.removeEventListener("scroll", schedulePersist);
      window.removeEventListener("pagehide", persist);
      if (pendingFrame !== null) {
        window.cancelAnimationFrame(pendingFrame);
      }
      // Client-side lesson navigation does not fire pagehide, so record the
      // position once more when this lesson goes away.
      persist();
    };
  }, [currentLessonId]);

  return (
    <aside
      data-testid="lesson-sidebar"
      className="fixed inset-y-0 left-0 z-30 hidden w-72 flex-col border-r border-border bg-background xl:flex"
    >
      <div className="border-b border-border px-5 pb-5 pt-4">
        <Link
          href="/learn"
          className={cn(
            "-mx-2 inline-flex min-h-11 items-center gap-2 rounded-md px-2 font-mono text-[0.9375rem] font-bold tracking-tight text-foreground transition-colors hover:text-primary",
            focusRing,
          )}
        >
          <ArrowLeft className="size-4" aria-hidden="true" />
          Learning Hub
        </Link>
        <p className="mt-2 text-sm text-muted-foreground">
          {completedLessons.length} of {LESSONS.length} lessons done
        </p>
        <div aria-hidden="true" className="mt-2.5 h-1 bg-muted">
          <div
            className="h-full bg-primary transition-[width] duration-300 motion-reduce:transition-none"
            style={{ width: `${(completedLessons.length / LESSONS.length) * 100}%` }}
          />
        </div>
      </div>

      <nav
        ref={navRef}
        aria-label="Lessons"
        className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-3 py-3 scrollbar-hide"
      >
        <ul>
          {LESSONS.map((lesson) => {
            const status = getLessonStatus(lesson.id, completedLessons);
            const isCompleted = status === "completed";
            const isCurrent = lesson.id === currentLessonId;
            const isAccessible = status !== "locked";

            return (
              <li key={lesson.id} ref={isCurrent ? currentLessonRef : undefined}>
                <Link
                  href={isAccessible ? `/learn/${lesson.slug}` : "#"}
                  aria-disabled={!isAccessible}
                  aria-current={isCurrent ? "page" : undefined}
                  tabIndex={isAccessible ? 0 : -1}
                  className={cn(
                    "grid min-h-10 grid-cols-[1.5rem_minmax(0,1fr)_1rem] items-center gap-2 rounded-md px-2 text-sm transition-colors",
                    focusRing,
                    isCurrent
                      ? "bg-muted font-semibold text-foreground"
                      : isAccessible
                        ? "text-secondary-foreground hover:bg-muted hover:text-foreground"
                        : "cursor-not-allowed text-muted-foreground",
                  )}
                  onClick={(event) => {
                    if (!isAccessible) {
                      event.preventDefault();
                    }
                  }}
                >
                  <span
                    className={cn(
                      "text-right font-mono text-xs tabular-nums",
                      isCurrent ? "font-bold text-primary" : "text-muted-foreground",
                    )}
                  >
                    {lesson.id + 1}
                  </span>
                  <span className="truncate">{lesson.title}</span>
                  {isCompleted && (
                    <span>
                      <Check className="size-4 text-green" aria-hidden="true" />
                      <span className="sr-only">Completed</span>
                    </span>
                  )}
                </Link>
              </li>
            );
          })}
        </ul>
      </nav>

      <div className="border-t border-border px-5 py-2">
        <Link
          href="/"
          className={cn(
            "-mx-2 inline-flex min-h-11 items-center rounded-md px-2 text-sm text-muted-foreground transition-colors hover:text-foreground",
            focusRing,
          )}
        >
          Back to Home
        </Link>
      </div>
    </aside>
  );
}

export function LessonContent({ lesson }: Props) {
  const router = useRouter();
  const { completedLessons, hasLoaded, markComplete } = useCompletedLessons();
  const [completedSteps] = useCompletedSteps();
  const readingProgress = useReadingProgress();
  const lessonStatus = hasLoaded ? getLessonStatus(lesson.id, completedLessons) : "current";
  const isLocked = hasLoaded && lessonStatus === "locked";
  const isCompleted = hasLoaded && completedLessons.includes(lesson.id);
  const prevLesson = getPreviousLesson(lesson.id);
  const nextLesson = getNextLesson(lesson.id);
  const accessiblePrevLesson =
    hasLoaded && prevLesson && isLessonAccessible(prevLesson.id, completedLessons)
      ? prevLesson
      : undefined;
  const accessibleNextLesson =
    hasLoaded && nextLesson && isLessonAccessible(nextLesson.id, completedLessons)
      ? nextLesson
      : undefined;
  const firstUnfinishedLesson = hasLoaded
    ? getNextUncompletedLesson(completedLessons)
    : undefined;
  // Completed references still need a path back to unfinished learning.
  // Keep curriculum arrows separate from this primary continuation action.
  const completionNextLesson = firstUnfinishedLesson
    ? (accessibleNextLesson ?? firstUnfinishedLesson)
    : undefined;
  const nextAvailableLesson = hasLoaded
    ? (firstUnfinishedLesson ?? LESSONS[LESSONS.length - 1])
    : undefined;
  const isWizardComplete = completedSteps.length === TOTAL_WIZARD_STEPS;
  const [showToast, setShowToast] = useState(false);
  const [toastMessage, setToastMessage] = useState("");
  const [showFinalCelebration, setShowFinalCelebration] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [isMarkingComplete, setIsMarkingComplete] = useState(false);
  const { celebrate } = useConfetti();

  // Analytics tracking for lesson funnel
  const { markComplete: markAnalyticsComplete } = useLessonAnalytics({ lesson });

  const timeoutsRef = useRef<NodeJS.Timeout[]>([]);

  useEffect(() => {
    const timeouts = timeoutsRef.current;
    return () => {
      timeouts.forEach(clearTimeout);
    };
  }, []);

  const lessonContent = renderLessonComponent(lesson.slug);

  const wizardStepSlugByLesson: Record<string, string> = {
    welcome: "launch-onboarding",
    "ssh-basics": "ssh-connect",
    "agent-commands": "accounts",
  };
  const wizardStepSlug = wizardStepSlugByLesson[lesson.slug] ?? "os-selection";
  const wizardStep = getStepBySlug(wizardStepSlug);
  const wizardStepTitle = wizardStep?.title ?? "Setup Wizard";

  const handleMarkComplete = useCallback(async () => {
    if (!hasLoaded || isLocked || isMarkingComplete) {
      return;
    }

    if (isCompleted) {
      if (completionNextLesson) {
        router.push(`/learn/${completionNextLesson.slug}`);
      }
      return;
    }

    setSaveError(null);
    setIsMarkingComplete(true);

    try {
      const persistedLessons = await markComplete(lesson.id);
      // References can be completed before earlier lessons. Use the persisted
      // progress returned by the mutation, not an inaccessible adjacent lesson
      // or a render snapshot that may lag another completion.
      const nextUncompleted = getNextUncompletedLesson(persistedLessons);
      const isFinalLesson = nextUncompleted === undefined;

      // Track in GA4 analytics only after persistence succeeds.
      markAnalyticsComplete({ is_final_lesson: isFinalLesson });

      celebrate(isFinalLesson);
      setToastMessage(getCompletionMessage(isFinalLesson));
      setShowToast(true);

      timeoutsRef.current.push(setTimeout(() => setShowToast(false), 2500));

      if (nextUncompleted) {
        timeoutsRef.current.push(
          setTimeout(() => {
            router.push(`/learn/${nextUncompleted.slug}`);
          }, 1500),
        );
      } else {
        timeoutsRef.current.push(setTimeout(() => setShowFinalCelebration(true), 500));
      }
    } catch (error) {
      console.error("Failed to save lesson progress", error);
      setSaveError(
        "Unable to save lesson progress. Check your browser storage settings and try again.",
      );
    } finally {
      setIsMarkingComplete(false);
    }
  }, [
    completionNextLesson,
    hasLoaded,
    isLocked,
    isMarkingComplete,
    lesson.id,
    markComplete,
    markAnalyticsComplete,
    router,
    celebrate,
    isCompleted,
  ]);

  // Keyboard shortcuts
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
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
        case "ArrowLeft":
        case "h":
          if (accessiblePrevLesson) router.push(`/learn/${accessiblePrevLesson.slug}`);
          break;
        case "ArrowRight":
        case "l":
          if (accessibleNextLesson) router.push(`/learn/${accessibleNextLesson.slug}`);
          break;
        case "c":
          if (!isLocked && !isCompleted) {
            void handleMarkComplete();
          }
          break;
      }
    };

    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [
    accessiblePrevLesson,
    accessibleNextLesson,
    hasLoaded,
    isCompleted,
    isLocked,
    handleMarkComplete,
    router,
  ]);

  if (isLocked) {
    return (
      <div className="dark min-h-screen bg-background text-foreground">
        <main
          id="main-content"
          tabIndex={-1}
          className="mx-auto flex min-h-screen max-w-2xl flex-col justify-center px-5 py-16 sm:px-8"
        >
          <p className="flex items-center gap-2 font-mono text-sm font-bold text-amber">
            <Lock className="size-4" aria-hidden="true" />
            Lesson Locked
          </p>
          <h1 className="mt-4 font-mono text-3xl font-bold leading-[1.15] tracking-[-0.045em]">
            {lesson.title}
          </h1>
          <p className="mt-4 text-lg leading-relaxed text-muted-foreground">
            Finish{" "}
            <span className="font-semibold text-foreground">
              {nextAvailableLesson?.title ?? "the current lesson"}
            </span>{" "}
            first. Lessons open one at a time, in order.
          </p>
          <div className="mt-8 flex flex-col gap-3 sm:flex-row">
            <Button asChild size="lg">
              <Link href={`/learn/${nextAvailableLesson?.slug ?? lesson.slug}`}>
                Go to Current Lesson
                <ArrowRight className="size-4" aria-hidden="true" />
              </Link>
            </Button>
            <Button asChild size="lg" variant="outline">
              <Link href="/learn">Back to Learning Hub</Link>
            </Button>
          </div>
        </main>
      </div>
    );
  }

  return (
    // The lesson bodies hardcode dark colours, so this page is a dark island
    // in both themes, whatever its layout does. Those colours were chosen for
    // contrast on pure black (the indigo labels in "The Flywheel Loop" fall
    // under 4.5:1 on the usual background), so black is the background here.
    <div
      className="dark min-h-screen overflow-x-clip bg-background text-foreground"
      style={{ "--background": "#000" } as CSSProperties}
    >
      {/* How far down the page the reader is */}
      <div
        aria-hidden="true"
        className="pointer-events-none fixed left-0 top-0 z-50 h-0.5 bg-primary"
        style={{ width: `${readingProgress}%` }}
      />

      {saveError && (
        // Fixed, because the button that failed may be the phone's bottom bar
        // while the end of the lesson is several screens away.
        <div
          role="alert"
          className="fixed inset-x-4 bottom-24 z-40 mx-auto flex max-w-lg items-start gap-3 rounded-lg border border-destructive bg-card py-2 pl-4 pr-2 text-sm leading-relaxed xl:bottom-8"
        >
          <p className="py-2">{saveError}</p>
          <Button
            variant="ghost"
            className="ml-auto px-3"
            onClick={() => setSaveError(null)}
            disableMotion
          >
            Dismiss
          </Button>
        </div>
      )}

      <CompletionToast message={toastMessage} isVisible={showToast} />
      <FinalCelebrationModal
        isOpen={showFinalCelebration}
        onClose={() => setShowFinalCelebration(false)}
        onGoToDashboard={() => {
          setShowFinalCelebration(false);
          router.push("/learn");
        }}
      />

      {/* The sidebar is position: fixed on xl screens (the page root's
          overflow-x-hidden broke position: sticky by making it a clipping
          ancestor), so reserve its width here to keep the article clear. */}
      <div className="xl:pl-72">
        <LessonSidebar completedLessons={completedLessons} currentLessonId={lesson.id} />

        {/* id="main-content" is the target of the layout's skip link.
            Lesson text uses semantic colors without an inherited alpha floor. */}
        <main id="main-content" tabIndex={-1} className="min-w-0">
          <div className="sticky top-0 z-20 border-b border-border bg-background xl:hidden">
            <div className="mx-auto flex h-13 max-w-[51rem] items-center justify-between px-5 sm:px-8">
              <Link
                href="/learn"
                className={cn(
                  "-ml-2 inline-flex min-h-11 items-center gap-2 rounded-md px-2 text-sm font-medium text-secondary-foreground transition-colors hover:text-foreground",
                  focusRing,
                )}
              >
                <ArrowLeft className="size-4" aria-hidden="true" />
                Learning Hub
              </Link>
              <p className="font-mono text-sm tabular-nums text-muted-foreground">
                <span className="sr-only">Lesson </span>
                <span className="font-bold text-foreground">{lesson.id + 1}</span> /{" "}
                {LESSONS.length}
              </p>
            </div>
          </div>

          <div className="mx-auto max-w-[51rem] px-5 pb-12 pt-8 sm:px-8 sm:pt-12 xl:pb-20 xl:pt-20">
            <header className="border-b border-border pb-8">
              <p className="flex flex-wrap items-center gap-x-4 gap-y-1 text-sm text-muted-foreground">
                <span className="max-xl:hidden">
                  Lesson {lesson.id + 1} of {LESSONS.length}
                </span>
                <span>{lesson.duration}</span>
                {isCompleted && (
                  <span className="inline-flex items-center gap-1.5 text-green">
                    <Check className="size-4" aria-hidden="true" />
                    Completed
                  </span>
                )}
              </p>
              <h1 className="mt-3 font-mono text-3xl font-bold leading-[1.15] tracking-[-0.045em]">
                {lesson.title}
              </h1>
              <p className="mt-3 max-w-2xl text-lg leading-relaxed text-muted-foreground">
                {lesson.description}
              </p>
              {!isWizardComplete && (
                <p className="mt-4 text-sm leading-relaxed text-muted-foreground">
                  Still setting up?{" "}
                  <Link
                    href={`/wizard/${wizardStepSlug}`}
                    className="font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring max-xl:inline-flex max-xl:min-h-11 max-xl:items-center"
                  >
                    Go to {wizardStepTitle}
                  </Link>
                </p>
              )}
            </header>

            {/* The interactive figures inside the lesson bodies carry blurred
                colour orbs and frosted panels. Both are pure decoration, and
                every orb is an absolutely positioned empty div, so they are
                switched off here once for all 65 lessons. shrink-0: on phones
                globals.css lets every flex child shrink to nothing, which made
                the labels in the figures' scrolling tab strips overlap. */}
            <article className="pt-8 sm:pt-10 max-md:[&_.flex.overflow-x-auto>*]:shrink-0 [&_.backdrop-blur-sm]:backdrop-blur-none [&_.backdrop-blur-xl]:backdrop-blur-none [&_.blur-2xl]:hidden [&_.blur-3xl]:hidden [&_.blur-xl]:hidden">
              <ErrorBoundary backLink="/learn" backLinkLabel="Learning Hub">
                {lessonContent ? (
                  lessonContent
                ) : (
                  <p className="text-muted-foreground">
                    Lesson content not found for: {lesson.slug}
                  </p>
                )}
              </ErrorBoundary>
            </article>

            <section
              aria-labelledby="lesson-end-heading"
              className="mt-14 flex flex-col gap-6 border-t border-border pt-8 sm:flex-row sm:items-center sm:justify-between"
            >
              <div>
                <h2
                  id="lesson-end-heading"
                  className="font-mono text-xl font-bold tracking-[-0.03em]"
                >
                  {isCompleted ? "Lesson complete" : "Finished this lesson?"}
                </h2>
                <p className="mt-1.5 text-muted-foreground">
                  {isCompleted
                    ? completionNextLesson
                      ? `Continue with ${completionNextLesson.title}.`
                      : "You've completed the entire curriculum!"
                    : "Mark it complete to save your place and open the next one."}
                </p>
              </div>
              <Button
                onClick={() => {
                  void handleMarkComplete();
                }}
                disabled={!hasLoaded || isMarkingComplete || (isCompleted && !completionNextLesson)}
                size="lg"
                className="max-sm:w-full"
              >
                {isCompleted ? (
                  completionNextLesson ? (
                    <>
                      Next Lesson
                      <ArrowRight className="size-4" aria-hidden="true" />
                    </>
                  ) : (
                    <>
                      All Complete
                      <Check className="size-4" aria-hidden="true" />
                    </>
                  )
                ) : (
                  <>
                    {isMarkingComplete ? "Saving..." : "Mark Complete"}
                    <Check className="size-4" aria-hidden="true" />
                  </>
                )}
              </Button>
            </section>

            {(accessiblePrevLesson || accessibleNextLesson) && (
              <nav
                aria-label="Previous and next lesson"
                className="mt-8 hidden grid-cols-2 border-y border-border lg:grid"
              >
                {accessiblePrevLesson ? (
                  <Link
                    href={`/learn/${accessiblePrevLesson.slug}`}
                    className={cn(
                      "group py-5 pr-6 transition-colors hover:text-primary",
                      focusRing,
                    )}
                  >
                    <span className="block text-sm text-muted-foreground">Previous</span>
                    <span className="mt-1 block font-semibold">{accessiblePrevLesson.title}</span>
                  </Link>
                ) : (
                  <span />
                )}
                {accessibleNextLesson && (
                  <Link
                    href={`/learn/${accessibleNextLesson.slug}`}
                    className={cn(
                      "group border-l border-border py-5 pl-6 text-right transition-colors hover:text-primary",
                      focusRing,
                    )}
                  >
                    <span className="block text-sm text-muted-foreground">Next</span>
                    <span className="mt-1 block font-semibold">{accessibleNextLesson.title}</span>
                  </Link>
                )}
              </nav>
            )}
          </div>

          {/* Clears the fixed bar below */}
          <div aria-hidden="true" className="h-20 xl:hidden" />
        </main>
      </div>

      {/* Bottom bar for phones and tablets (a landmark: it sits outside <main>) */}
      <nav
        aria-label="Lesson navigation"
        className="fixed inset-x-0 bottom-0 z-30 border-t border-border bg-background pb-safe pt-3 xl:hidden"
      >
        <div className="mx-auto flex max-w-[51rem] items-center gap-3 px-5 sm:px-8">
          <Button
            variant="outline"
            size="icon-lg"
            disabled={!accessiblePrevLesson}
            asChild={!!accessiblePrevLesson}
            aria-label="Previous lesson"
          >
            {accessiblePrevLesson ? (
              <Link href={`/learn/${accessiblePrevLesson.slug}`} aria-label="Previous lesson">
                <ChevronLeft className="size-5" />
              </Link>
            ) : (
              <ChevronLeft className="size-5" />
            )}
          </Button>

          <Button
            size="lg"
            className="min-w-0 flex-1"
            onClick={() => {
              void handleMarkComplete();
            }}
            disabled={!hasLoaded || isMarkingComplete || (isCompleted && !completionNextLesson)}
          >
            {isCompleted ? (
              completionNextLesson ? (
                <>
                  Next
                  <ArrowRight className="size-4" aria-hidden="true" />
                </>
              ) : (
                <>
                  Done
                  <Check className="size-4" aria-hidden="true" />
                </>
              )
            ) : (
              <>
                {isMarkingComplete ? "Saving..." : "Complete"}
                <Check className="size-4" aria-hidden="true" />
              </>
            )}
          </Button>

          <Button
            variant="outline"
            size="icon-lg"
            disabled={!accessibleNextLesson}
            asChild={!!accessibleNextLesson}
            aria-label="Next lesson"
          >
            {accessibleNextLesson ? (
              <Link href={`/learn/${accessibleNextLesson.slug}`} aria-label="Next lesson">
                <ChevronRight className="size-5" />
              </Link>
            ) : (
              <ChevronRight className="size-5" />
            )}
          </Button>
        </div>
      </nav>
    </div>
  );
}
