import { ArrowRight, ArrowUp, ArrowUpRight } from "lucide-react";
import type { ComponentType, ReactNode } from "react";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import story from "@/components/home/story.module.css";
import { PageLink } from "@/components/page-link";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { GUIDE_ISSUES_URL, GUIDE_SOURCE_BASE, type GuidePart } from "@/lib/guide-outlines";
import { cn } from "@/lib/utils";
import { Skyline, StartReading } from "./guide-components";
import styles from "./guide.module.css";
import { PromptLibraryButton } from "./prompt-library";

// What the two long guides have in common around their text: the page itself,
// the cover, the skyline of parts, and the way out at the end.

export function GuidePage({ children }: { children: ReactNode }) {
  return (
    <ErrorBoundary>
      <div className={cn(home.page, styles.page)}>
        <HomeHeader />
        <main id="main-content" tabIndex={-1} className="text-aa-floor focus-visible:outline-hidden">
          {children}
        </main>
        <Footer />
      </div>
    </ErrorBoundary>
  );
}

interface GuideHeroProps {
  /** The cover's moving picture. It draws the whole cover, with the words in it. */
  picture: ComponentType<{ children: ReactNode }>;
  title: ReactNode;
  dek: ReactNode;
  /** One quiet line under the button, like a pointer to the other guide. */
  note: ReactNode;
  contents: readonly GuidePart[];
}

export function GuideHero({ picture: Picture, title, dek, note, contents }: GuideHeroProps) {
  return (
    <Picture>
      <h1 className={styles.headline}>{title}</h1>
      <p className={styles.dek}>{dek}</p>
      <div className={styles.actions}>
        <StartReading items={contents} />
      </div>
      <p className={styles.note}>{note}</p>
    </Picture>
  );
}

interface GuideContentsProps {
  title: ReactNode;
  children: ReactNode;
  contents: readonly GuidePart[];
  /** The page's PromptBlock count. */
  promptCount: number;
}

export function GuideContents({ title, children, contents, promptCount }: GuideContentsProps) {
  return (
    <nav aria-labelledby="guide-contents" className={cn(home.gutter, styles.contents)}>
      <h2 id="guide-contents" className={home.title}>
        {title}
      </h2>
      <p className={home.lede}>{children}</p>
      <Skyline items={contents} />
      <PromptLibraryButton count={promptCount} />
    </nav>
  );
}

interface GuideFinaleProps {
  title: ReactNode;
  children: ReactNode;
  primary: { href: string; label: string };
  /** When the guide was last checked, and where its text is. */
  reviewedOn: string;
  sourcePath: string;
}

export function GuideFinale({ title, children, primary, reviewedOn, sourcePath }: GuideFinaleProps) {
  return (
    <section aria-labelledby="guide-next-step" className={cn(story.finale, styles.finale)}>
      <h2 id="guide-next-step" className={home.title}>
        {title}
      </h2>
      <p className={home.lede}>{children}</p>
      <PageLink href={primary.href} className={cn(home.cta, "mt-9")}>
        <span>
          {primary.label}
          <ArrowRight className="size-5" aria-hidden="true" />
        </span>
      </PageLink>
      <div className={styles.colophon}>
        <span>Current as of {reviewedOn}</span>
        <a href={`${GUIDE_SOURCE_BASE}/${sourcePath}`}>
          View source
          <ArrowUpRight aria-hidden="true" />
        </a>
        <a href={GUIDE_ISSUES_URL}>
          Report an issue
          <ArrowUpRight aria-hidden="true" />
        </a>
        <a href="#main-content">
          Back to top
          <ArrowUp aria-hidden="true" />
        </a>
      </div>
      <div aria-hidden="true" className={story.horizon}>
        <i />
      </div>
    </section>
  );
}
