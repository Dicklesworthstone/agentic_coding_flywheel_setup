"use client";

import { ArrowRight, Check, Copy, Search, SquareTerminal, X } from "lucide-react";
import { type CSSProperties, useEffect, useId, useMemo, useRef, useState } from "react";
import type { GuidePart } from "@/lib/guide-outlines";
import { COPY_SUCCESS_MESSAGE } from "@/lib/hooks/useCopyFeedback";
import { copyTextToClipboard, spectrumRgb } from "@/lib/utils";
import styles from "./guide.module.css";

const COPY_FAILED_IN_LIBRARY =
  "Copy failed. Open the prompt in the guide and select its text to copy it by hand.";

/** A prompt as rendered on the page (read from its PromptBlock). */
export interface LibraryPrompt {
  id: string;
  title: string;
  text: string;
  partId: string;
}

/** Window event that opens the library from anywhere on the page. */
export const OPEN_PROMPT_LIBRARY_EVENT = "guide:open-prompt-library";

/** Opens the library from server-rendered chrome such as the guide cover. */
export function PromptLibraryButton({ count }: { count: number }) {
  return (
    <button
      type="button"
      aria-haspopup="dialog"
      onClick={() => window.dispatchEvent(new Event(OPEN_PROMPT_LIBRARY_EVENT))}
      className={styles.library}
    >
      <SquareTerminal aria-hidden="true" />
      <span>
        <b>Prompt library</b>
        Just here for the prompts? All {count}, to search and copy.
      </span>
      <ArrowRight aria-hidden="true" />
    </button>
  );
}

/** Every PromptBlock in the article, in reading order. */
export function collectGuidePrompts(): LibraryPrompt[] {
  return Array.from(document.querySelectorAll<HTMLElement>("[data-guide-prompt]")).map((figure) => ({
    id: figure.id,
    title: figure.dataset.guidePrompt ?? "",
    text: figure.querySelector<HTMLElement>("[data-prompt-text]")?.textContent ?? "",
    partId: figure.closest<HTMLElement>("section[id]")?.id ?? "",
  }));
}

/**
 * A searchable list of every prompt in the guide. A native modal <dialog>
 * supplies the focus trap, Escape and inert background; it is a bottom sheet
 * on phones and a centred panel elsewhere.
 */
export function PromptLibrary({
  open,
  prompts,
  outline,
  onClose,
  onJump,
}: {
  open: boolean;
  prompts: LibraryPrompt[];
  outline: readonly GuidePart[];
  onClose: () => void;
  onJump: (id: string) => void;
}) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const searchRef = useRef<HTMLInputElement>(null);
  const titleId = useId();
  const [query, setQuery] = useState("");
  const [copy, setCopy] = useState<{ id: string; ok: boolean } | null>(null);
  const resetTimer = useRef<number | undefined>(undefined);

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    if (open && !dialog.open) {
      dialog.showModal();
      // A precise pointer means a keyboard is likely at hand; on touch screens
      // focusing the field would throw the keyboard over half the list.
      if (window.matchMedia("(pointer: fine)").matches) searchRef.current?.focus();
    } else if (!open && dialog.open) {
      dialog.close();
    }
  }, [open]);

  useEffect(() => () => window.clearTimeout(resetTimer.current), []);

  const groups = useMemo(() => {
    const needle = query.trim().toLowerCase();
    const matches = needle
      ? prompts.filter(
          (prompt) =>
            prompt.title.toLowerCase().includes(needle) || prompt.text.toLowerCase().includes(needle),
        )
      : prompts;
    return outline
      .map((part, i) => ({
        part,
        rgb: spectrumRgb(i / (outline.length - 1)),
        prompts: matches.filter((prompt) => prompt.partId === part.id),
      }))
      .filter((group) => group.prompts.length > 0);
  }, [outline, prompts, query]);
  const shown = groups.reduce((sum, group) => sum + group.prompts.length, 0);

  const copyPrompt = async (prompt: LibraryPrompt) => {
    const ok = await copyTextToClipboard(prompt.text);
    window.clearTimeout(resetTimer.current);
    setCopy({ id: prompt.id, ok });
    resetTimer.current = window.setTimeout(() => setCopy(null), ok ? 2000 : 8000);
  };

  return (
    <dialog
      ref={dialogRef}
      data-guide-dialog
      aria-labelledby={titleId}
      onClose={onClose}
      onClick={(event) => {
        // A click on the dialog element itself landed on the backdrop.
        if (event.target === event.currentTarget) event.currentTarget.close();
      }}
      className={styles.dialog}
    >
      <div className={styles.dialogPanel}>
        <header className={styles.dialogTop}>
          <div>
            <div>
              <h2 id={titleId}>Prompt library</h2>
              <p>All {prompts.length} prompts of this guide, in reading order. Copy one, or see it in its place.</p>
            </div>
            <button
              type="button"
              onClick={() => dialogRef.current?.close()}
              aria-label="Close prompt library"
              className={styles.close}
            >
              <X aria-hidden="true" />
            </button>
          </div>
          <label className={styles.search}>
            <Search aria-hidden="true" />
            <span className="sr-only">Search prompts</span>
            <input
              ref={searchRef}
              type="search"
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              placeholder="Search titles and prompt text"
              autoComplete="off"
              spellCheck={false}
            />
            {query && (
              <small>
                {shown} of {prompts.length}
              </small>
            )}
          </label>
        </header>

        <div className={styles.found}>
          {groups.map(({ part, rgb, prompts: partPrompts }) => (
            <div key={part.id} role="group" aria-label={part.title} style={{ "--row": rgb } as CSSProperties}>
              <p>
                <b aria-hidden={part.number ? undefined : true}>{part.number || "+"}</b>
                {part.label}
              </p>
              <ul role="list">
                {partPrompts.map((prompt) => (
                  <li key={prompt.id}>
                    <button type="button" onClick={() => onJump(prompt.id)}>
                      <strong>{prompt.title}</strong>
                      <span>{prompt.text}</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => void copyPrompt(prompt)}
                      aria-label={`Copy ${prompt.title}`}
                      data-failed={copy?.id === prompt.id && !copy.ok ? "" : undefined}
                    >
                      {copy?.id === prompt.id && copy.ok ? <Check aria-hidden="true" /> : <Copy aria-hidden="true" />}
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          ))}

          {shown === 0 && (
            <div className={styles.none}>
              <strong>Nothing matches “{query.trim()}”</strong>
              <p>Try a word from the prompt itself, like “beads” or “review”.</p>
              <button
                type="button"
                onClick={() => {
                  setQuery("");
                  searchRef.current?.focus();
                }}
              >
                Clear search
              </button>
            </div>
          )}
        </div>

        <p role="status" aria-live="polite" className={copy && !copy.ok ? styles.copyFailed : "sr-only"}>
          {copy ? (copy.ok ? COPY_SUCCESS_MESSAGE : COPY_FAILED_IN_LIBRARY) : ""}
        </p>
      </div>
    </dialog>
  );
}
