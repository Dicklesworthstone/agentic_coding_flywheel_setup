"use client";

/**
 * Practice terminal for the first SSH login (bd-hjbld). Scripted by
 * lib/sshRehearsal.ts: nothing connects anywhere, and the practice password
 * is never kept.
 */

import { ChevronDown, ClipboardPaste, CornerDownLeft, Monitor, RotateCcw, Server, SquareTerminal } from "lucide-react";
import { useEffect, useId, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import styles from "@/components/wizard/wizard.module.css";
import {
  isSshRehearsalSecret,
  sshRehearsalCommand,
  sshRehearsalPrompt,
  startSshRehearsal,
  stepSshRehearsal,
} from "@/lib/sshRehearsal";
import css from "./ssh-rehearsal.module.css";

export function SshRehearsal({ target, host }: { target: string; host: string }) {
  const [open, setOpen] = useState(false);
  const [state, setState] = useState(() => startSshRehearsal(target, host));
  const [input, setInput] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);
  const logRef = useRef<HTMLDivElement>(null);
  const panelId = useId();
  const inputId = useId();
  const hintId = useId();

  // The parent keys this component by target, so a changed IP starts fresh.
  useEffect(() => {
    const log = logRef.current;
    if (log) log.scrollTop = log.scrollHeight;
  }, [state.lines.length]);

  const secret = isSshRehearsalSecret(state);
  const prompt = sshRehearsalPrompt(state);
  const onVps = state.stage === "remote";

  const submit = () => {
    setState((current) => stepSshRehearsal(current, input));
    setInput("");
    inputRef.current?.focus();
  };

  const restart = () => {
    setState(startSshRehearsal(target, host));
    setInput("");
    inputRef.current?.focus();
  };

  return (
    <div className="space-y-4">
      <button
        type="button"
        className={`${styles.choice} w-full`}
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        onClick={() => setOpen((value) => !value)}
      >
        <span className={styles.choiceIcon}>
          <SquareTerminal aria-hidden="true" />
        </span>
        <span>
          <strong>{open ? "Hide the practice terminal" : "Practice this login first"}</strong>
          <small>
            {open
              ? "It connects to nothing, so you can't break anything."
              : "If you like. It's a pretend terminal that asks what the real one will ask."}
          </small>
        </span>
        <ChevronDown aria-hidden="true" className={open ? "rotate-180" : undefined} />
      </button>

      {open && (
        <div id={panelId} className={css.terminal} data-on={onVps ? "vps" : "local"}>
          <div className={css.bar}>
            <i />
            <i />
            <i />
            <p>
              {onVps ? <Server aria-hidden="true" /> : <Monitor aria-hidden="true" />}
              {onVps ? "On the VPS" : "On your computer"}
            </p>
          </div>

          <div
            ref={logRef}
            role="log"
            aria-live="polite"
            aria-label="Practice terminal output"
            tabIndex={0}
            className={css.log}
          >
            {state.lines.map((line, index) => (
              <p key={index} data-kind={line.kind}>
                {line.text}
              </p>
            ))}
          </div>

          <form
            onSubmit={(event) => {
              event.preventDefault();
              submit();
            }}
          >
            <div className={css.line}>
              <label htmlFor={inputId}>{prompt}</label>
              <input
                ref={inputRef}
                id={inputId}
                type={secret ? "password" : "text"}
                value={input}
                onChange={(event) => setInput(event.target.value)}
                autoComplete="off"
                autoCapitalize="none"
                autoCorrect="off"
                spellCheck={false}
                enterKeyHint="send"
                data-1p-ignore=""
                data-lpignore="true"
                aria-describedby={secret ? hintId : undefined}
              />
            </div>
            {secret && (
              <p id={hintId} className={css.hint}>
                Type anything here except your real password, and press Enter. Nothing appears as you type, not even
                dots. That&apos;s normal.
              </p>
            )}

            <div className={css.keys}>
              <Button type="submit">
                <CornerDownLeft aria-hidden="true" />
                Enter
              </Button>
              <Button type="button" variant="ghost" onClick={restart}>
                <RotateCcw aria-hidden="true" />
                Restart
              </Button>
              {state.stage === "local" && (
                <Button
                  type="button"
                  variant="secondary"
                  className="sm:ml-auto"
                  onClick={() => {
                    setInput(sshRehearsalCommand(state));
                    inputRef.current?.focus();
                  }}
                >
                  <ClipboardPaste aria-hidden="true" />
                  Paste the ssh command
                </Button>
              )}
            </div>
          </form>
        </div>
      )}
    </div>
  );
}
