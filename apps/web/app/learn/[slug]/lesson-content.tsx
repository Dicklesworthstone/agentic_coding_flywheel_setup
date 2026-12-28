"use client";

import { ArrowLeft, ArrowRight, Check, ChevronLeft, ChevronRight, Lock } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  type CSSProperties,
  memo,
  type ReactNode,
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import home from "@/components/home/home.module.css";
import { Brand } from "@/components/home/home-header";
import {
  CompletionToast,
  FinalCelebrationModal,
  getCompletionMessage,
  useConfetti,
} from "@/components/learn/confetti-celebration";
import { renderLessonComponent } from "@/components/lessons";
import styles from "@/components/lessons/lesson.module.css";
import { PageLink } from "@/components/page-link";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { Slab } from "@/components/ui/slab";
import { useCameInHtml } from "@/lib/hooks/useCameInHtml";
import { useLessonAnalytics } from "@/lib/hooks/useLessonAnalytics";
import { lessonFirstScreenScript, useLessonTakesOver } from "@/lib/lessonFirstScreen";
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
import { getLessonRgb, LESSON_CHAPTERS, LESSON_MINUTES } from "@/lib/lessons";
import { cn, isInteractiveKeyboardTarget, primaryColour } from "@/lib/utils";
import { useCompletedSteps } from "@/lib/wizardProgress";
import { TOTAL_STEPS as TOTAL_WIZARD_STEPS, WIZARD_STEP_LIST } from "@/lib/wizardStepList";

interface Props {
  lesson: Lesson;
}

/** The lessons in each chapter, and the colour the chapter starts in. */
const CHAPTERS = LESSON_CHAPTERS.map((chapter, index) => ({
  title: chapter.title,
  lessons: LESSONS.slice(chapter.first, LESSON_CHAPTERS[index + 1]?.first),
  rgb: getLessonRgb(chapter.first),
}));

const LONGEST = Math.max(...LESSON_MINUTES);

const rowColour = (lesson: Lesson) => ({ "--row": getLessonRgb(lesson.id) }) as CSSProperties;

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

/** How far down the lesson you are. Drawn without React state, so scrolling never re-renders the lesson. */
function ReadingBar() {
  const bar = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const update = () => {
      const room = document.documentElement.scrollHeight - window.innerHeight;
      const at = room > 0 ? Math.min(1, Math.max(0, window.scrollY / room)) : 0;
      if (bar.current) bar.current.style.transform = `scaleX(${at})`;
    };
    window.addEventListener("scroll", update, { passive: true });
    window.addEventListener("resize", update);
    update();
    return () => {
      window.removeEventListener("scroll", update);
      window.removeEventListener("resize", update);
    };
  }, []);

  return <div ref={bar} aria-hidden="true" className={styles.reading} />;
}

function Numeral({ lesson }: { lesson: Lesson }) {
  return (
    <Slab rgb={getLessonRgb(lesson.id)} className={styles.numeral}>
      {String(lesson.id + 1)}
    </Slab>
  );
}

const LessonStrip = memo(function LessonStrip({
  lesson,
  completedLessons,
}: {
  lesson: Lesson;
  completedLessons: number[];
}) {
  return (
    <div aria-hidden="true" className={styles.strip}>
      {LESSONS.map((item) => (
        <i
          key={item.id}
          data-done={completedLessons.includes(item.id) || undefined}
          data-now={item.id === lesson.id || undefined}
          style={{ ...rowColour(item), "--tall": LESSON_MINUTES[item.id] / LONGEST } as CSSProperties}
        />
      ))}
    </div>
  );
});

const LessonSidebar = memo(function LessonSidebar({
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
    <aside data-testid="lesson-sidebar" className={cn(styles.side, "hidden xl:flex")}>
      <div className={styles.sideTop}>
        <Brand />
        <Link href="/learn" className={styles.tally}>
          <strong>
            <ArrowLeft aria-hidden="true" /> All lessons
          </strong>
          <small>
            {completedLessons.length} of {LESSONS.length} done
          </small>
          <span aria-hidden="true" className={styles.dashes}>
            {CHAPTERS.map(({ title, lessons, rgb }) => {
              const done = lessons.filter((lesson) => completedLessons.includes(lesson.id)).length;
              return (
                <i
                  key={title}
                  style={{ flex: lessons.length, "--row": rgb, "--done": done / lessons.length } as CSSProperties}
                />
              );
            })}
          </span>
        </Link>
      </div>

      <nav ref={navRef} aria-label="Lessons" className={styles.list}>
        {CHAPTERS.map(({ title, lessons }, index) => [
          <p key={title} id={`chapter-${index}`}>
            {title}
          </p>,
          <ul key={`${title}-lessons`} aria-labelledby={`chapter-${index}`}>
            {lessons.map((lesson) => {
              const status = getLessonStatus(lesson.id, completedLessons);
              const isCurrent = lesson.id === currentLessonId;
              const isAccessible = status !== "locked";

              return (
                <li key={lesson.id} ref={isCurrent ? currentLessonRef : undefined}>
                  <Link
                    href={isAccessible ? `/learn/${lesson.slug}` : "#"}
                    prefetch={isCurrent ? false : null}
                    aria-disabled={!isAccessible}
                    aria-current={isCurrent ? "page" : undefined}
                    tabIndex={isAccessible ? 0 : -1}
                    data-status={status}
                    className={styles.row}
                    style={rowColour(lesson)}
                    onClick={(event) => {
                      if (!isAccessible) {
                        event.preventDefault();
                      }
                    }}
                  >
                    <b>{lesson.id + 1}</b>
                    <span>{lesson.title}</span>
                    {status === "completed" && <Check strokeWidth={3} role="img" aria-label="done" />}
                  </Link>
                </li>
              );
            })}
          </ul>,
        ])}
      </nav>
    </aside>
  );
});

/** Everything inside takes the lesson's own colour as the site's primary one. */
function LessonPage({ lesson, children }: { lesson: Lesson; children: ReactNode }) {
  return (
    <div className={cn(home.page, styles.page)} style={primaryColour(getLessonRgb(lesson.id))}>
      <div aria-hidden="true" className={styles.air} />
      {children}
    </div>
  );
}

export function LessonContent({ lesson }: Props) {
  const router = useRouter();
  const { completedLessons, hasLoaded, markComplete } = useCompletedLessons();
  const [completedSteps] = useCompletedSteps();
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
  // In the HTML, until your progress is read.
  const isFirstScreen = useCameInHtml() && !hasLoaded;
  useLessonTakesOver(isWizardComplete, hasLoaded);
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

  // The lesson itself doesn't depend on progress, so it doesn't render again when that changes.
  const lessonContent = useMemo(() => renderLessonComponent(lesson.slug), [lesson.slug]);

  const wizardStepSlugByLesson: Record<string, string> = {
    welcome: "launch-onboarding",
    "ssh-basics": "ssh-connect",
    "agent-commands": "accounts",
  };
  const wizardStepSlug = wizardStepSlugByLesson[lesson.slug] ?? "os-selection";
  const wizardStep = WIZARD_STEP_LIST.find((step) => step.slug === wizardStepSlug);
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
    const open = nextAvailableLesson ?? lesson;
    return (
      <LessonPage lesson={lesson}>
        <main id="main-content" tabIndex={-1} className={styles.locked}>
          <Numeral lesson={lesson} />
          <p className={styles.meta}>
            <span>
              <Lock aria-hidden="true" /> Lesson Locked
            </span>
          </p>
          <h1 className={styles.title}>{lesson.title}</h1>
          <p className={styles.lede}>
            Lessons open one at a time. Finish {open.title} and the one after it opens.
          </p>
          <div className={styles.lockedActions}>
            <Link href={`/learn/${open.slug}`} className={home.cta}>
              <span>
                Go to lesson {open.id + 1} <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <Link href="/learn" className={home.link}>
              All lessons
            </Link>
          </div>
        </main>
      </LessonPage>
    );
  }

  const chapter = CHAPTERS.find(({ lessons }) => lessons.some(({ id }) => id === lesson.id));
  // Where "Mark Complete" will take you: the first lesson still unfinished after this one.
  const afterThis = getNextUncompletedLesson([...completedLessons, lesson.id]);
  const cannotAct = !hasLoaded || isMarkingComplete || (isCompleted && !completionNextLesson);

  return (
    <LessonPage lesson={lesson}>
      {isFirstScreen && (
        <script dangerouslySetInnerHTML={{ __html: lessonFirstScreenScript(lesson.id) }} />
      )}
      <ReadingBar />
      <CompletionToast message={toastMessage} isVisible={showToast} />
      <FinalCelebrationModal
        isOpen={showFinalCelebration}
        onClose={() => setShowFinalCelebration(false)}
        onGoToDashboard={() => {
          setShowFinalCelebration(false);
          router.push("/learn");
        }}
      />

      {/* The sidebar is position: fixed on xl screens, so reserve its width
          here to keep the article clear. */}
      <div className="xl:pl-80">
        <LessonSidebar completedLessons={completedLessons} currentLessonId={lesson.id} />

        {/* id="main-content" is the target of the layout's skip link. */}
        <main id="main-content" tabIndex={-1}>
          <div className={styles.topBar}>
            <Link href="/learn">
              <ArrowLeft aria-hidden="true" /> All lessons
            </Link>
            <p>
              <b>{lesson.id + 1}</b> of {LESSONS.length}
            </p>
          </div>

          <div className={styles.body}>
            <div className={styles.column}>
              <header>
                <Numeral lesson={lesson} />
                <p className={styles.meta}>
                  <b>Lesson {lesson.id + 1}</b>
                  {chapter && <span>{chapter.title}</span>}
                  <span>{lesson.duration}</span>
                  {(isCompleted || isFirstScreen) && (
                    <span className={isFirstScreen ? styles.doneAtFirst : undefined}>
                      <Check strokeWidth={3} aria-hidden="true" /> Done
                    </span>
                  )}
                </p>
                {/* No subtitle: every lesson opens with its goal. */}
                <h1 className={styles.title}>{lesson.title}</h1>
                <LessonStrip lesson={lesson} completedLessons={completedLessons} />
              </header>

              {!isWizardComplete && (
                <PageLink href={`/wizard/${wizardStepSlug}`} className={cn(home.aside, styles.prompt)}>
                  <span>
                    <b>No server yet?</b> These lessons run on one. The wizard sets it up; this one
                    goes with “{wizardStepTitle}”.
                  </span>
                  <ArrowRight className="size-5 shrink-0" aria-hidden="true" />
                </PageLink>
              )}

              <article className={styles.article} data-lesson-article>
                <ErrorBoundary backLink="/learn" backLinkLabel="Learning Hub">
                  {lessonContent ?? <p>Lesson content not found for: {lesson.slug}</p>}
                </ErrorBoundary>
              </article>

              <section aria-labelledby="lesson-end" className={styles.finish}>
                <h2 id="lesson-end">
                  {isCompleted ? `Lesson ${lesson.id + 1}, done.` : "That's the lesson."}
                </h2>
                <p>
                  {isCompleted
                    ? completionNextLesson
                      ? `Next up: ${completionNextLesson.title}.`
                      : `You've finished all ${LESSONS.length} lessons.`
                    : afterThis
                      ? `Mark it complete and go on to ${afterThis.title}.`
                      : "Mark it complete and the whole ring is lit."}
                </p>
                {saveError && (
                  <p role="alert" className={styles.error}>
                    {saveError}
                  </p>
                )}
                <button
                  type="button"
                  onClick={() => {
                    void handleMarkComplete();
                  }}
                  disabled={cannotAct}
                  className={home.cta}
                >
                  <span>
                    {isCompleted ? (completionNextLesson ? "Next Lesson" : "All Complete") : isMarkingComplete ? "Saving..." : "Mark Complete"}
                    {isCompleted && completionNextLesson ? (
                      <ArrowRight className="size-5" aria-hidden="true" />
                    ) : (
                      <Check className="size-5" strokeWidth={3} aria-hidden="true" />
                    )}
                  </span>
                </button>
                <p className={styles.keys}>
                  <kbd>c</kbd> marks it complete. <kbd>←</kbd> and <kbd>→</kbd> move between open
                  lessons.
                </p>
              </section>

              {(accessiblePrevLesson || accessibleNextLesson) && (
                <nav aria-label="Previous and next" className={styles.around}>
                  {accessiblePrevLesson ? (
                    <Link href={`/learn/${accessiblePrevLesson.slug}`} style={rowColour(accessiblePrevLesson)}>
                      <small>Previous</small>
                      <strong>{accessiblePrevLesson.title}</strong>
                    </Link>
                  ) : (
                    <span />
                  )}
                  {accessibleNextLesson && (
                    <Link href={`/learn/${accessibleNextLesson.slug}`} style={rowColour(accessibleNextLesson)}>
                      <small>Next</small>
                      <strong>{accessibleNextLesson.title}</strong>
                    </Link>
                  )}
                </nav>
              )}
            </div>
          </div>
        </main>
      </div>

      {/* On phones and tablets (a landmark: it sits outside <main>). */}
      <nav aria-label="Lesson navigation" className={styles.dock}>
        {accessiblePrevLesson ? (
          <Link href={`/learn/${accessiblePrevLesson.slug}`} aria-label="Previous lesson">
            <ChevronLeft aria-hidden="true" />
          </Link>
        ) : (
          <button type="button" disabled aria-label="Previous lesson">
            <ChevronLeft aria-hidden="true" />
          </button>
        )}
        <button
          type="button"
          onClick={() => {
            void handleMarkComplete();
          }}
          disabled={cannotAct}
          className={styles.finishButton}
        >
          {isCompleted ? (completionNextLesson ? "Next" : "Done") : isMarkingComplete ? "Saving..." : "Complete"}
          {isCompleted && completionNextLesson ? (
            <ArrowRight aria-hidden="true" />
          ) : (
            <Check strokeWidth={3} aria-hidden="true" />
          )}
        </button>
        {accessibleNextLesson ? (
          <Link href={`/learn/${accessibleNextLesson.slug}`} aria-label="Next lesson">
            <ChevronRight aria-hidden="true" />
          </Link>
        ) : (
          <button type="button" disabled aria-label="Next lesson">
            <ChevronRight aria-hidden="true" />
          </button>
        )}
      </nav>
    </LessonPage>
  );
}
