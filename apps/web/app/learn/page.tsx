"use client";

import { ArrowRight, Check, Lock } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  type CSSProperties,
  memo,
  type RefObject,
  useCallback,
  useDeferredValue,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import { DoctorReportPanel } from "@/components/doctor-report-panel";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import styles from "@/components/learn/learn.module.css";
import { LessonRing } from "@/components/learn/lesson-ring";
import { PageLink } from "@/components/page-link";
// components/wizard-installation.tsx renders it around this page.
import "@/components/wizard-installation-provider";
import { getLessonFunnelData, initLessonFunnel, sendEvent } from "@/lib/analytics";
import { useCameInHtml } from "@/lib/hooks/useCameInHtml";
import { type LearningGoal, recommendLearningPath, STEPS_ONCE_BEGUN } from "@/lib/learningPath";
import { ALL_DONE, LEARN_FIRST_SCREEN_SCRIPT, START_LABELS, useLearnTakesOver } from "@/lib/lessonFirstScreen";
import {
  getCompletedLessons,
  getCompletionPercentage,
  getLessonStatus,
  getNextUncompletedLesson,
  type LessonStatus,
  LESSONS,
  TOTAL_LESSONS,
  useCompletedLessons,
} from "@/lib/lessonProgress";
import { getLessonBySlug, getLessonRgb, isReferenceLesson, LESSON_CHAPTERS, LESSON_MINUTES, type Lesson } from "@/lib/lessons";
import { useModuleSelection } from "@/lib/userPreferences";
import { isInteractiveKeyboardTarget, withCurrentSearch } from "@/lib/utils";
import { useWizardInstallation } from "@/lib/wizardInstallation";

const vars = (values: Record<`--${string}`, string>) => values as CSSProperties;
const colour = (lesson: Lesson) => vars({ "--c": `rgb(${getLessonRgb(lesson.id)})` });

const HOURS = Math.round(LESSON_MINUTES.reduce((sum, minutes) => sum + minutes, 0) / 60);

const CHAPTERS = LESSON_CHAPTERS.map((chapter, i) => ({
  ...chapter,
  lessons: LESSONS.slice(chapter.first, LESSON_CHAPTERS[i + 1]?.first),
}));

const STEP_COLOURS = ["#19dfe8", "#b98aff", "#ffb04a"];

/** Worth having open in another tab. The lessons among these never lock. */
const REFERENCE = [
  { href: "/learn/project-bootstrap", title: "Create Your First Project", about: "A guided start: tests, then the first job for an agent.", hex: "#19dfe8" },
  { href: "/learn/agent-commands", title: "Agent Commands", about: "How to start Claude, Codex and Antigravity.", hex: "#6f9bff" },
  { href: "/learn/ntm-palette", title: "NTM Commands", about: "Starting, watching and messaging a room of agents.", hex: "#b98aff" },
  { href: "/learn/commands", title: "Command Reference", about: "Every command worth remembering, with search.", hex: "#ff7acb" },
  { href: "/glossary", title: "Glossary", about: "What the jargon means, in plain English.", hex: "#ff9a86" },
  { href: "/troubleshooting", title: "Troubleshooting", about: "Fixes for SSH, the installer, a full disk and stuck agents.", hex: "#ffb04a" },
];

const STEPS_TO_COME = {
  first: recommendLearningPath({ completedLessons: [] }).recommendations,
  begun: STEPS_ONCE_BEGUN,
};

/** Can't be seen or read out: only the room for your next steps until your progress is read, so nothing below them moves. */
function StepsToCome({ begun }: { begun?: boolean }) {
  return (
    <ol className={`${styles.steps} ${begun ? styles.begun : styles.first}`} aria-hidden="true">
      {STEPS_TO_COME[begun ? "begun" : "first"].map(({ id, title, reason }) => (
        <li key={id}>
          <a>
            <b>0</b>
            <span>
              <strong>{title}</strong>
              {reason}
            </span>
            <ArrowRight className="size-6" />
          </a>
        </li>
      ))}
    </ol>
  );
}

/** The same for the button that takes you to your next lesson. LEARN_FIRST_SCREEN_SCRIPT knows what it will say. */
function StartToCome() {
  return (
    <div className={styles.startToCome} aria-hidden="true">
      <span className={home.cta}>
        <span>
          <i /> <ArrowRight className="size-5" />
        </span>
      </span>
      <p>
        <b />0 min
      </p>
    </div>
  );
}

export default function LearnDashboard() {
  const { completedLessons, hasLoaded } = useCompletedLessons();
  const nextLesson = hasLoaded ? getNextUncompletedLesson(completedLessons) : undefined;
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
  const isFirstScreen = useCameInHtml() && !learningPath;
  useLearnTakesOver(!isFirstScreen);

  useEffect(() => {
    if (hasTrackedPageView.current) return;
    hasTrackedPageView.current = true;

    const completed = getCompletedLessons();
    if (!getLessonFunnelData()) {
      initLessonFunnel(TOTAL_LESSONS);
    }
    sendEvent("learning_hub_visit", {
      completed_lessons: completed.length,
      total_lessons: TOTAL_LESSONS,
      completion_percentage: getCompletionPercentage(completed),
      next_lesson: getNextUncompletedLesson(completed)?.slug || "all_complete",
    });
  }, []);

  // j and k, or the arrow keys, walk the lessons you can open.
  const [selected, setSelected] = useState(-1);
  const open = useMemo(
    () => (hasLoaded ? LESSONS.filter((lesson) => getLessonStatus(lesson.id, completedLessons) !== "locked") : []),
    [completedLessons, hasLoaded],
  );
  const selectedSlug = open[selected]?.slug;

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey) return;
      if (open.length === 0 || isInteractiveKeyboardTarget(event.target)) return;

      switch (event.key) {
        case "j":
        case "ArrowDown":
          event.preventDefault();
          setSelected((at) => Math.min(at + 1, open.length - 1));
          break;
        case "k":
        case "ArrowUp":
          event.preventDefault();
          setSelected((at) => Math.max(at - 1, 0));
          break;
        case "Enter":
          if (selectedSlug) router.push(`/learn/${selectedSlug}`);
          break;
        case "Escape":
          setSelected(-1);
          break;
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open, router, selectedSlug]);

  // The keys move the selection instead of the page, so the page has to follow it.
  useEffect(() => {
    if (!selectedSlug) return;
    document.getElementById(`lesson-${selectedSlug}`)?.scrollIntoView({
      block: "nearest",
      behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth",
    });
  }, [selectedSlug]);

  const startRef = useRef<HTMLDivElement>(null);
  const endRef = useRef<HTMLElement>(null);

  const finished = hasLoaded && !nextLesson;
  const begin = nextLesson && `${completedLessons.length ? START_LABELS.next : START_LABELS.first} ${nextLesson.id + 1}`;

  return (
    <div className={home.page}>
      {isFirstScreen && <script dangerouslySetInnerHTML={{ __html: LEARN_FIRST_SCREEN_SCRIPT }} />}
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <section className={styles.hero}>
          <div className={`${home.gutter} ${styles.heroGrid}`}>
            <div>
              <h1 className={styles.heading}>
                <span>{TOTAL_LESSONS} lessons.</span> <Spectrum>One at a time.</Spectrum>
              </h1>
              <p className={home.lede}>
                Each one takes {Math.min(...LESSON_MINUTES)} to {Math.max(...LESSON_MINUTES)} minutes, about {HOURS} hours
                for the lot. Finish one and the next opens. Your progress is kept in this browser, so there&apos;s
                nothing to sign up for.
              </p>
              <div ref={startRef} className={styles.start}>
                {!hasLoaded && <StartToCome />}
                {nextLesson && (
                  <>
                    <Link href={`/learn/${nextLesson.slug}`} className={home.cta}>
                      <span>
                        {begin} <ArrowRight className="size-5" aria-hidden="true" />
                      </span>
                    </Link>
                    <p>
                      <b>{nextLesson.title}</b>
                      {nextLesson.duration}
                    </p>
                  </>
                )}
                {finished && (
                  <>
                    <PageLink href="/complete-guide" className={home.cta}>
                      <span>
                        {START_LABELS.guide} <ArrowRight className="size-5" aria-hidden="true" />
                      </span>
                    </PageLink>
                    <p>
                      <b>You&apos;ve done all {TOTAL_LESSONS}.</b>
                      {ALL_DONE}
                    </p>
                  </>
                )}
              </div>
            </div>
            <LessonRing completed={completedLessons} next={nextLesson?.id} />
          </div>
        </section>

        <section className={`${home.section} ${styles.next}`} aria-labelledby="learning-next-actions">
          <div>
            <h2 id="learning-next-actions" className={home.title}>
              What to do <Spectrum>next.</Spectrum>
            </h2>
            <p className={home.lede}>
              I pick these from your progress in this browser and the tools you chose in the wizard. I can&apos;t
              tell from here whether they&apos;re installed.
            </p>
            {installation?.status === "active" && installation.installation && (
              <p className={styles.rule}>
                Using reviewed team profile: {installation.installation.displayName}.
              </p>
            )}
            <label className={styles.goal}>
              What are you working on?
              <select value={learningGoal} onChange={(event) => setLearningGoal(event.target.value as LearningGoal)}>
                <option value="learn">Learn the environment</option>
                <option value="recover">Fix an installation problem</option>
                <option value="swarm">Coordinate multiple agents</option>
              </select>
            </label>
          </div>
          <div>
            {installationNeedsReview ? (
              <div role="status" className="space-y-3 text-[1.0625rem] leading-relaxed text-[#c6d0ec]">
                <p>
                  {installation.status === "unavailable"
                    ? "Your installation context is unavailable because this browser cannot read its session storage."
                    : "Your reviewed installation needs review again before personalized recommendations or doctor reports are available."}
                </p>
                <p>You can keep reading the lessons below.</p>
                <PageLink href={withCurrentSearch("/wizard/run-installer")} className={`${home.link} inline-flex min-h-11 items-center`}>
                  Review installation choices in the setup wizard
                </PageLink>
              </div>
            ) : !learningPath ? (
              <div className={styles.waiting}>
                <p role="status" className="text-[#c6d0ec]">Loading your progress...</p>
                <StepsToCome />
                <StepsToCome begun />
              </div>
            ) : (
              <ol className={styles.steps} data-testid="learning-recommendations" data-persona={learningPath.persona}
                data-signals={learningPath.signalIds.join(",")} data-fallback={learningPath.fallbackReason ?? "none"}>
                {learningPath.recommendations.map((recommendation, i) => (
                  <li key={recommendation.id} style={vars({ "--c": STEP_COLOURS[i] })}>
                    <PageLink href={recommendation.href} data-recommendation-id={recommendation.id}>
                      <b aria-hidden="true">{i + 1}</b>
                      <span>
                        <strong>{recommendation.title}</strong>
                        {recommendation.reason}
                      </span>
                      <ArrowRight className="size-6" aria-hidden="true" />
                    </PageLink>
                  </li>
                ))}
              </ol>
            )}
            <div className="mt-6">
              <DoctorReportPanel onFindingsChange={receiveDoctorFindings} showUnavailableContext={false} />
            </div>
          </div>
        </section>

        <section className={home.section} aria-labelledby="all-lessons">
          <h2 id="all-lessons" className={`${home.title} max-w-[60rem]`}>
            All {TOTAL_LESSONS}, <Spectrum>in order.</Spectrum>
          </h2>
          <p className={styles.rule}>
            {nextLesson ? (
              <span id="unlock-hint">Finish {nextLesson.title} to open the one after it.</span>
            ) : (
              "Finish each lesson to open the one after it."
            )}{" "}
            <span className={styles.keys}>
              <kbd>j</kbd> and <kbd>k</kbd> move through the open ones, and <kbd>Enter</kbd> reads one.
            </span>
          </p>
          <Chapters completed={hasLoaded ? completedLessons : undefined} selectedSlug={selectedSlug} />
        </section>

        <section className={home.section} aria-labelledby="reference">
          <h2 id="reference" className={`${home.title} max-w-[60rem]`}>
            Keep these <Spectrum>within reach.</Spectrum>
          </h2>
          <div className={styles.reference}>
            {REFERENCE.map((item) => {
              const slug = item.href.startsWith("/learn/") ? item.href.slice("/learn/".length) : undefined;
              const lesson = slug ? getLessonBySlug(slug) : undefined;
              return (
                <Link key={item.href} href={item.href} style={vars({ "--c": item.hex })}>
                  <strong>
                    {item.title} <ArrowRight className="size-5" aria-hidden="true" />
                  </strong>
                  <span>
                    {item.about}
                    {lesson && ` Lesson ${lesson.id + 1}.`}
                  </span>
                </Link>
              );
            })}
          </div>
        </section>

        <section ref={endRef} className={story.finale}>
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 className={home.title}>No server yet?</h2>
          <p className={`${home.lede} mb-9`}>
            The wizard rents one with you, signs you in and installs everything these lessons use.
          </p>
          <PageLink href="/wizard/os-selection" className={home.cta}>
            <span>
              Start the Wizard <ArrowRight className="size-5" aria-hidden="true" />
            </span>
          </PageLink>
        </section>
      </main>
      <Footer />
      {nextLesson && <Dock lesson={nextLesson} start={startRef} end={endRef} />}
    </div>
  );
}

/**
 * The whole list takes a slow phone a third of a second to draw again. When your progress is
 * read, the top of the page has it first, and React draws these in parts after that.
 */
function Chapters({ completed, selectedSlug }: { completed: number[] | undefined; selectedSlug: string | undefined }) {
  const known = useDeferredValue(completed);
  return CHAPTERS.map((chapter) => {
    const isDone = (lesson: Lesson) => known?.includes(lesson.id) ?? false;
    return (
      <section key={chapter.title} className={styles.chapter} aria-label={chapter.title}>
        <header>
          <h3>{chapter.title}</h3>
          <p>{chapter.about}</p>
          <div className={styles.pips} aria-hidden="true">
            {chapter.lessons.map((lesson) => (
              <i key={lesson.id} style={colour(lesson)} data-done={isDone(lesson) || undefined} />
            ))}
          </div>
          <p>
            {chapter.lessons.filter(isDone).length} of {chapter.lessons.length} done
          </p>
        </header>
        <ol className={styles.lessons}>
          {chapter.lessons.map((lesson) => (
            <LessonRow
              key={lesson.id}
              lesson={lesson}
              status={known && getLessonStatus(lesson.id, known)}
              isSelected={lesson.slug === selectedSlug}
            />
          ))}
        </ol>
      </section>
    );
  });
}

interface LessonRowProps {
  lesson: Lesson;
  /** Undefined until your progress is read. */
  status: LessonStatus | undefined;
  isSelected: boolean;
}

/** `memo`, so a press of j or k draws two rows again and not all of them. */
const LessonRow = memo(function LessonRow({ lesson, status, isSelected }: LessonRowProps) {
  const locked = status === "locked";
  return (
    <li>
      <PageLink
        id={`lesson-${lesson.slug}`}
        href={`/learn/${lesson.slug}`}
        className={styles.lesson}
        style={colour(lesson)}
        data-status={status ?? (isReferenceLesson(lesson.id) ? "reference" : undefined)}
        data-selected={isSelected || undefined}
        // Scrolling past dozens of them fetches nothing: nobody can follow a locked
        // one, and few people go back to one they've done.
        ahead={!status || locked ? "never" : status === "completed" ? "at-rest" : "in-view"}
        // Locked lessons stay in the tab order, so a keyboard or
        // screen-reader user can find them and hear why.
        aria-disabled={locked || undefined}
        aria-describedby={locked ? "unlock-hint" : undefined}
        onClick={(event) => {
          if (locked) event.preventDefault();
        }}
      >
        <b>{lesson.id + 1}</b>
        <span>
          <strong>{lesson.title}</strong>
          <em>{lesson.description}</em>
        </span>
        <small>
          {status === "current" ? "Up next" : lesson.duration}
          {status === "completed" && <Check role="img" aria-label="Done" strokeWidth={3} />}
          {locked && <Lock role="img" aria-label="Locked" />}
        </small>
      </PageLink>
    </li>
  );
});

/**
 * On a phone the button follows you down the page once the first one is gone,
 * and leaves again at the end so it doesn't sit on the footer. Coming and going
 * is its own state, or the whole page would draw again in the middle of a scroll.
 */
function Dock({ lesson, start, end }: { lesson: Lesson; start: RefObject<Element | null>; end: RefObject<Element | null> }) {
  const [away, setAway] = useState(true);
  useEffect(() => {
    const inView = new Set<Element>();
    const observer = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) inView.add(entry.target);
        else inView.delete(entry.target);
      }
      setAway(inView.size > 0);
    });
    for (const part of [start.current, end.current]) {
      if (part) observer.observe(part);
    }
    return () => observer.disconnect();
  }, [start, end]);

  return (
    <div className={styles.dock} data-away={away}>
      <p>{lesson.title}</p>
      <Link href={`/learn/${lesson.slug}`}>
        Continue <ArrowRight className="size-5" aria-hidden="true" />
      </Link>
    </div>
  );
}
