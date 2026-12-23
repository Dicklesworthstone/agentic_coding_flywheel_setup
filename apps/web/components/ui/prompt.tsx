"use client";

import { useId, useState } from "react";
import { CopyButton } from "./copy-button";
import styles from "./prompt.module.css";

/** Anything longer than this starts out folded, at about five lines on a desktop. */
const LONG = 420;

/** Something to say to an agent, in its own words, with a button that copies all of it. */
export function Prompt({
  text,
  name,
  whole = false,
}: {
  text: string;
  /** What it's called, so a screen reader can tell one Copy button from the next. */
  name: string;
  /** Never fold it. */
  whole?: boolean;
}) {
  const id = useId();
  const folds = !whole && text.length > LONG;
  const [open, setOpen] = useState(!folds);

  return (
    <div className={styles.prompt}>
      <blockquote id={id} data-folded={!open || undefined}>
        {text}
      </blockquote>
      <div className={styles.actions}>
        <CopyButton text={text} label="Copy prompt" name={name} />
        {folds && (
          <button type="button" aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>
            {open ? "Show less" : "Read it all"}
          </button>
        )}
      </div>
    </div>
  );
}
