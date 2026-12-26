"use client";

import { AlertTriangle, ChevronDown, Download, Lightbulb } from "lucide-react";
import { type ReactNode, useCallback, useState } from "react";
import { AnimatePresence, motion, springs } from "@/components/motion";
import { Button } from "@/components/ui/button";
import styles from "@/components/wizard/wizard.module.css";
import { cn } from "@/lib/utils";

interface SimplerGuideProps {
  children: ReactNode;
  className?: string;
}

/** "Make it simpler for me": the same step again, for somebody who has never done anything like it. */
export function SimplerGuide({ children, className }: SimplerGuideProps) {
  const [isOpen, setIsOpen] = useState(false);

  const toggle = useCallback(() => setIsOpen((prev) => !prev), []);

  return (
    <div className={cn(styles.guide, className)}>
      <button type="button" onClick={toggle} aria-expanded={isOpen}>
        <span aria-hidden="true">?</span>
        <span>
          <strong>Make it simpler for me</strong>
          <small>{isOpen ? "Click to collapse" : "New to this? Here's every click, one at a time."}</small>
        </span>
        <ChevronDown aria-hidden="true" />
      </button>

      <AnimatePresence initial={false}>
        {isOpen && (
          <motion.div
            className="overflow-hidden"
            initial={{ height: 0, opacity: 0 }}
            animate={{ height: "auto", opacity: 1 }}
            exit={{ height: 0, opacity: 0 }}
            transition={springs.smooth}
          >
            <div className={cn(styles.guideBody, "space-y-9")}>{children}</div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

/** A part of the guide with a title. */
export function GuideSection({ title, children, className }: { title: string; children: ReactNode; className?: string }) {
  return (
    <div className={cn(styles.guideSection, className)}>
      <h3>{title}</h3>
      <div>{children}</div>
    </div>
  );
}

/** A numbered step within the guide. */
export function GuideStep({
  number,
  title,
  children,
  className,
}: {
  number: number;
  title: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={cn(styles.guideStep, className)}>
      <b>{number}</b>
      <div className="min-w-0">
        <p>{title}</p>
        <div>{children}</div>
      </div>
    </div>
  );
}

/** What a word means. */
export function GuideExplain({ term, children, className }: { term: string; children: ReactNode; className?: string }) {
  return (
    <div className={cn(styles.explain, className)}>
      <p>What is &quot;{term}&quot;?</p>
      <div>{children}</div>
    </div>
  );
}

/**
 * Direct download button that immediately starts a download.
 * Used when we know the user's OS and can provide the correct installer.
 */
export function DirectDownloadButton({
  href,
  filename,
  label,
  sublabel,
  className,
}: {
  href: string;
  filename: string;
  label: string;
  sublabel?: string;
  className?: string;
}) {
  const handleClick = useCallback(() => {
    // Create a temporary link and trigger download
    const link = document.createElement("a");
    link.href = href;
    link.download = filename;
    link.target = "_blank";
    link.rel = "noopener noreferrer";
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  }, [href, filename]);

  return (
    <Button size="lg" className={cn("h-auto flex-1 py-3.5", className)} onClick={handleClick}>
      <Download className="size-5" aria-hidden="true" />
      <span className="text-left">
        {label}
        {sublabel && <span className="block text-sm font-medium opacity-75">{sublabel}</span>}
      </span>
    </Button>
  );
}

/** Something that goes wrong easily. */
export function GuideCaution({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <div className={cn(styles.note, className)} data-kind="warning">
      <AlertTriangle aria-hidden="true" />
      <div>
        <p className={styles.noteTitle}>Careful</p>
        <div>{children}</div>
      </div>
    </div>
  );
}

/** Something good to know. */
export function GuideTip({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <div className={cn(styles.note, className)} data-kind="success">
      <Lightbulb aria-hidden="true" />
      <div>
        <p className={styles.noteTitle}>Tip</p>
        <div>{children}</div>
      </div>
    </div>
  );
}
