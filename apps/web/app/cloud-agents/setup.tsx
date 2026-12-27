"use client";

import {
  ArrowDown,
  ArrowRight,
  Check,
  ChevronDown,
  CircleCheck,
  CircleX,
  Copy,
  ExternalLink,
  Maximize2,
  Minimize2,
  Plus,
  RotateCcw,
  X,
  ZoomIn,
} from "lucide-react";
import dynamic from "next/dynamic";
import Image from "next/image";
import { type CSSProperties, Fragment, memo, type ReactNode, type RefObject, useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore } from "react";
import home from "@/components/home/home.module.css";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import {
  CLAUDE_CODE_WEB_LEFT_OUT,
  CLAUDE_CODE_WEB_OPTIONS,
  CLAUDE_CODE_WEB_SCRIPT_SOURCE_URL,
  CLAUDE_CODE_WEB_TOOLS,
  CLOUD_AGENTS,
  CLOUD_AGENT_RESEARCH_DATE,
  CLOUD_EXECUTABLES,
  cloudSubsetRecipe,
  type CloudAgent,
  type ClaudeCodeWebToolGroup,
} from "@/lib/claude-code-web";
import { CLOUD_AGENT_INSTRUCTIONS_PATH, CLOUD_WALKTHROUGHS, getCloudAgentSetupInstructions, type SetupScreenshot, type SetupStep } from "@/lib/cloud-agent-walkthroughs";
import { cn, copyTextToClipboard, safeGetItem, safeSetItem, spectrumRgb } from "@/lib/utils";
import styles from "./cloud-agents.module.css";
import { BASE, PUFFS, ROLL, TILT } from "./cloud-shape";

// A failed download leaves the drawing up, as it does for the home page's wheel.
const CloudCanvas = dynamic(() => import("./cloud-canvas").catch(() => ({ default: () => null })), { ssr: false });

const README_URL = "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup#cloud-agent-environments";
const DOWNLOAD_HOSTS = "raw.githubusercontent.com\ndownloads.agent-flywheel.com";
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const [researchYear, researchMonth, researchDay] = CLOUD_AGENT_RESEARCH_DATE.split("-").map(Number);
const RESEARCH_DATE_LABEL = `${MONTHS[researchMonth - 1]} ${researchDay}, ${researchYear}`;

const vars = (values: Record<`--${string}`, string>) => values as CSSProperties;
/** The nth of several colours, spread evenly over the spectrum. */
const hue = (index: number, count: number) => `rgb(${spectrumRgb(count > 1 ? index / (count - 1) : 0)})`;

const PROOF: Record<CloudAgent["evidence"], string> = {
  "Hosted test": "#19dfe8",
  "Documented workflow": "#6f9bff",
  "Needs investigation": "#ffb04a",
  "Linux template": "#b98aff",
};

const BEHAVIORS = [
  {
    title: "Everything is checked first",
    description:
      "Each bundle has to match a hash in my repository before it's unpacked. I verified the original checksums, and any signatures, when I published it. Nothing compiles, and no other installer runs in your session.",
  },
  {
    title: "It can't hang",
    description:
      "The tools install side by side. Each one gets 180 seconds to download, install and answer a version check, which fits inside your provider's setup time.",
  },
  {
    title: "You'll know if something failed",
    description:
      "In Claude, the session still opens without the tool that failed. The Codex and Linux scripts stop with an error instead. Either way, the summary and the log say which tool it was and why.",
  },
  {
    title: "Agent Mail, with nothing left running",
    description:
      "Claude gets an MCP server that starts when it's needed. The other agents get the am command, and their MCP settings aren't touched.",
  },
  {
    title: "Your agent knows what it has",
    description:
      "Setup writes a guide to the tools that work, their commands and anything that failed. Claude reads it by itself. The other agents need the instructions that come with their script.",
  },
];

const TOOL_GROUPS: { id: ClaudeCodeWebToolGroup; title: string; blurb: string; hex: string }[] = [
  { id: "Plan", title: "Plan the work", blurb: "Tasks that live in the repository, sorted by what they unblock.", hex: "#19dfe8" },
  { id: "Coordinate", title: "Work together", blurb: "Messages between agents, and a way to reserve files.", hex: "#4d7dff" },
  { id: "Check", title: "Check the code", blurb: "Bug scans and structural search, before a commit.", hex: "#a05cff" },
  { id: "Remember", title: "Remember", blurb: "Past sessions, and the lessons learned in them.", hex: "#ff57bd" },
  { id: "Skills", title: "Learn new skills", blurb: "Skills and prompts, from the terminal.", hex: "#ffb04a" },
];

const toolsIn = (group: ClaudeCodeWebToolGroup) => CLAUDE_CODE_WEB_TOOLS.filter((tool) => tool.group === group);
/** The lamps on the wheel in the cloud. Tools for the same job sit next to each other. */
const LAMPS = TOOL_GROUPS.flatMap((group) => toolsIn(group.id).map((tool) => ({ name: tool.id, hex: group.hex })));

/* ------------------------------------------------------------------ */
/* Copy                                                                */
/* ------------------------------------------------------------------ */

type CopyState = "idle" | "copying" | "copied" | "error";

function useBoundedCopy(text: string) {
  // Identity, rather than text equality, keeps A → B → A from reviving A's
  // old confirmation after its reset timer was cleared on the first change.
  const source = useMemo(() => ({ text }), [text]);
  const [feedback, setFeedback] = useState<{ source: typeof source; state: CopyState }>({ source, state: "idle" });
  const resetTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const operation = useRef<AbortController | null>(null);

  useEffect(() => {
    return () => {
      const abandoned = operation.current;
      operation.current = null;
      abandoned?.abort();
      if (resetTimer.current) clearTimeout(resetTimer.current);
    };
  }, [source]);

  const copy = useCallback(async () => {
    // Keep the button focusable while pending, but admit only one request.
    if (operation.current) return;
    if (resetTimer.current) clearTimeout(resetTimer.current);
    const controller = new AbortController();
    operation.current = controller;
    setFeedback({ source, state: "copying" });
    let onAbort: () => void = () => {};
    const abandoned = new Promise<boolean>((resolve) => {
      onAbort = () => resolve(false);
      controller.signal.addEventListener("abort", onAbort, { once: true });
    });
    // Some browsers leave clipboard permission requests pending indefinitely.
    const deadline = setTimeout(() => controller.abort(), 8000);
    let ok = false;
    try {
      ok = await Promise.race([
        copyTextToClipboard(source.text, { signal: controller.signal }),
        abandoned,
      ]);
    } catch {
      // The error state below keeps the text selectable.
    } finally {
      clearTimeout(deadline);
      controller.signal.removeEventListener("abort", onAbort);
    }
    if (operation.current !== controller) return;
    operation.current = null;
    setFeedback({ source, state: ok ? "copied" : "error" });
    if (ok) resetTimer.current = setTimeout(() => setFeedback({ source, state: "idle" }), 2000);
  }, [source]);

  return { state: feedback.source === source ? feedback.state : "idle", copy };
}

function CodePanel({ text, title, label, copyLabel }: { text: string; title: string; label: string; copyLabel: string }) {
  const { state, copy } = useBoundedCopy(text);
  return (
    <div className={styles.panel}>
      <div>
        <span>{title}</span>
        <button type="button" onClick={copy} aria-disabled={state === "copying"} aria-label={copyLabel} className={styles.copyButton}>
          {state === "copied" ? <Check className="size-4" aria-hidden="true" /> : <Copy className="size-4" aria-hidden="true" />}
          {state === "copied" ? "Copied" : state === "copying" ? "Copying…" : "Copy"}
        </button>
        <span role="status" className="sr-only">{state === "copied" ? `${title} copied to clipboard` : ""}</span>
      </div>
      <pre tabIndex={0} role="region" aria-label={label} className={styles.pre}>
        <code>{text}</code>
      </pre>
      {state === "error" && (
        <p role="alert" className={styles.alert}>
          Clipboard access failed. Select the text above and copy it by hand, or press Copy again.
        </p>
      )}
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* Choosing an agent, and handing the job over                         */
/* ------------------------------------------------------------------ */

function Evidence({ of }: { of: CloudAgent["evidence"] }) {
  return (
    <span className={styles.evidence} style={vars({ "--proof": PROOF[of] })}>
      <i aria-hidden="true" />
      {of}
    </span>
  );
}

function AgentPicker({ agentId, choose }: { agentId: string; choose: (id: string) => void }) {
  return (
    <fieldset id="choose-agent" className={styles.agents}>
      <legend className="sr-only">Choose your cloud agent</legend>
      {CLOUD_AGENTS.map((item, index) => (
        <label key={item.id} style={vars({ "--c": hue(index, CLOUD_AGENTS.length) })}>
          <input
            type="radio"
            name="cloud-agent"
            value={item.id}
            checked={item.id === agentId}
            onChange={() => choose(item.id)}
            className="sr-only"
          />
          <span className={styles.name}>{item.name}</span>
          <Evidence of={item.evidence} />
        </label>
      ))}
    </fieldset>
  );
}

function Handoff({ agent }: { agent: CloudAgent }) {
  const brief = useMemo(() => getCloudAgentSetupInstructions(agent.id), [agent.id]);
  const { state, copy } = useBoundedCopy(brief);
  const [preview, setPreview] = useState(false);
  return (
    <>
      <h3>Let a browser agent set it up</h3>
      <p>
        Copy one brief and paste it into ChatGPT with computer use on, or into any agent that can work
        your browser. It makes every click and fills in the scripts, and it asks you before it signs in
        or changes a policy.
      </p>
      {agent.id === "muse" && (
        <p>For Muse, the brief starts by checking what its machine can do. I haven&apos;t seen an install work there yet.</p>
      )}
      {/* Safari only focuses a clicked button that has a tabindex, and this one keeps focus while it copies. */}
      <button
        type="button"
        tabIndex={0}
        onClick={copy}
        aria-disabled={state === "copying"}
        aria-label={`Copy full instructions for ${agent.name}`}
        className={cn(home.cta, styles.cta)}
      >
        <span>
          {state === "copied" ? <Check className="size-5" aria-hidden="true" /> : <Copy className="size-5" aria-hidden="true" />}
          {state === "copied" ? "Full instructions copied" : state === "copying" ? "Copying…" : "Copy full instructions"}
        </span>
      </button>
      <span role="status" className="sr-only">{state === "copied" ? `${agent.name} full instructions copied to clipboard` : ""}</span>
      <div className={styles.extras}>
        <button
          type="button"
          aria-expanded={preview}
          aria-controls="handoff-preview"
          onClick={() => setPreview((open) => !open)}
          className={styles.quiet}
        >
          {preview ? "Hide brief" : "Preview brief"}
        </button>
        <a
          href={`${CLOUD_AGENT_INSTRUCTIONS_PATH}?agent=${encodeURIComponent(agent.id)}`}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={`Open Markdown: full instructions for ${agent.name} (new tab)`}
          className={styles.quiet}
        >
          Open Markdown
          <ExternalLink className="size-4" aria-hidden="true" />
        </a>
      </div>
      {state === "error" && (
        <p role="alert" className={styles.alert}>
          Clipboard access failed. Select the whole brief below and copy it by hand, open it as Markdown, or try again.
        </p>
      )}
      {(preview || state === "error") && (
        <pre
          id="handoff-preview"
          tabIndex={0}
          role="region"
          aria-label={`Full agent instructions for ${agent.name}`}
          className={cn(styles.pre, styles.brief)}
        >
          {brief}
        </pre>
      )}
    </>
  );
}

function WholeScript({ agent }: { agent: CloudAgent }) {
  if (!agent.script) {
    return (
      <div className={styles.whole}>
        <p>
          <b>I don&apos;t have a script for {agent.name} yet.</b> I haven&apos;t found a setup hook it
          supports, so its guide starts by checking what the machine can do before installing anything.
        </p>
      </div>
    );
  }
  const caption = agent.id === "claude"
    ? "This is all of it. The guide below shows which field it goes in."
    : agent.id === "codex"
      ? "This is the install script. Each new task also needs the short instructions in the guide below."
      : agent.id === "generic"
        ? "This is my Linux script. It goes wherever your provider runs setup commands."
        : `This is my general Linux script. The guide below shows where ${agent.name} runs it.`;
  return (
    <div className={styles.whole}>
      <p>
        <b>Know your way around already?</b> {caption}
      </p>
      <CodePanel text={agent.script} title={`${agent.name} · setup script`} label={`${agent.name} setup script preview`} copyLabel={`Copy ${agent.name} setup script`} />
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* Screenshots                                                         */
/* ------------------------------------------------------------------ */

function Highlights({ shot }: { shot: SetupScreenshot }) {
  return (shot.highlights ?? []).map((box, index) => (
    <span
      key={box.label}
      aria-hidden="true"
      className={styles.mark}
      style={{ left: `${box.x}%`, top: `${box.y}%`, width: `${box.w}%`, height: `${box.h}%` }}
    >
      <span data-left={box.x + box.w > 95 || undefined}>{index + 1}</span>
    </span>
  ));
}

function HighlightLegend({ shot }: { shot: SetupScreenshot }) {
  if (!shot.highlights?.length) return null;
  return (
    <ol aria-label="Highlighted controls" className={styles.legend}>
      {shot.highlights.map((box, index) => (
        <li key={box.label}>
          <span aria-hidden="true">{index + 1}</span>
          {box.label}
        </li>
      ))}
    </ol>
  );
}

/** Safari does not focus a clicked button, so the trigger is passed explicitly for focus return. */
type OpenShot = (shot: SetupScreenshot, opener: HTMLElement) => void;

function ShotFigure({ shot, sizes, onOpen }: { shot: SetupScreenshot; sizes: string; onOpen: OpenShot }) {
  const maxWidth = `min(100%, ${((36 * shot.width) / shot.height).toFixed(2)}rem)`;
  return (
    <figure className={styles.shot}>
      <div className={styles.frame} style={{ maxWidth }}>
        <Image src={shot.src} alt={shot.alt} width={shot.width} height={shot.height} sizes={sizes} />
        <Highlights shot={shot} />
        <button
          type="button"
          onClick={(event) => onOpen(shot, event.currentTarget)}
          aria-label={`Enlarge screenshot: ${shot.alt}`}
          className={styles.enlarge}
        >
          <span>
            <ZoomIn className="size-5" aria-hidden="true" />
            <span className="max-sm:hidden">Enlarge</span>
          </span>
        </button>
      </div>
      <figcaption style={{ maxWidth }}>
        <HighlightLegend shot={shot} />
        <p>{shot.caption}</p>
      </figcaption>
    </figure>
  );
}

function Lightbox({ shot, opener, onClose }: { shot: SetupScreenshot; opener: HTMLElement; onClose: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const closeButton = useRef<HTMLButtonElement>(null);
  const [actualSize, setActualSize] = useState(false);
  const ratio = shot.width / shot.height;

  useEffect(() => {
    const node = dialog.current;
    if (!node) return;
    const root = document.documentElement;
    const previousOverflow = root.style.overflow;
    root.style.overflow = "hidden";
    if (!node.open) node.showModal();
    closeButton.current?.focus();
    return () => {
      root.style.overflow = previousOverflow;
      if (node.open) node.close();
      if (opener.isConnected) opener.focus();
    };
  }, [opener]);

  return (
    <dialog
      ref={dialog}
      aria-label={`Screenshot: ${shot.alt}`}
      // `close` is queued as a task; a stale one from an effect cleanup must not
      // dismiss a dialog that has already been reopened.
      onClose={() => { if (!dialog.current?.open) onClose(); }}
      onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}
      className={styles.box}
    >
      <div onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}>
        <div className={styles.boxBar}>
          <p>{shot.caption}</p>
          <button type="button" onClick={() => setActualSize((value) => !value)}>
            {actualSize ? <Minimize2 className="size-5" aria-hidden="true" /> : <Maximize2 className="size-5" aria-hidden="true" />}
            <span className="max-sm:sr-only">{actualSize ? "Fit to screen" : "Actual size"}</span>
          </button>
          <a href={shot.src} target="_blank" rel="noopener noreferrer">
            <ExternalLink className="size-5" aria-hidden="true" />
            <span className="max-sm:sr-only">Original<span className="sr-only"> (new tab)</span></span>
          </a>
          <button ref={closeButton} type="button" onClick={onClose} aria-label="Close screenshot">
            <X className="size-6" aria-hidden="true" />
          </button>
        </div>
        <div className="min-h-0 flex-1 overflow-auto overscroll-contain">
          <div className="flex min-h-full p-4 sm:p-8" onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}>
            <div
              className="relative m-auto shrink-0 bg-[#f6f6f7]"
              style={actualSize
                ? { width: `${Math.round(shot.width / 2)}px`, aspectRatio: `${shot.width} / ${shot.height}` }
                : { width: `min(100%, calc((100dvh - 10rem) * ${ratio.toFixed(4)}))`, aspectRatio: `${shot.width} / ${shot.height}` }}
            >
              <Image src={shot.src} alt={shot.alt} fill unoptimized sizes="100vw" className="object-contain" />
              <Highlights shot={shot} />
            </div>
          </div>
        </div>
        <HighlightLegend shot={shot} />
      </div>
    </dialog>
  );
}

/* ------------------------------------------------------------------ */
/* Step progress (local, per provider)                                 */
/* ------------------------------------------------------------------ */

const PROGRESS_KEY = "acfs-cloud-agents-progress-v1";
const PROGRESS_EVENT = "acfs:cloud-agents-progress";
// Own writes stay authoritative for this visit even if readable storage refuses
// to save them. A relevant cross-tab event invalidates this local snapshot.
let progressMemory: { raw: string; stored: string | null } | undefined;
let progressSaveFailed = false;

function subscribeProgress(onChange: () => void) {
  const onStorage = (event: StorageEvent) => {
    if (event.key !== null && event.key !== PROGRESS_KEY) return;
    try {
      if (event.storageArea !== window.localStorage) return;
    } catch {
      return;
    }
    progressMemory = undefined;
    progressSaveFailed = false;
    onChange();
  };
  window.addEventListener("storage", onStorage);
  window.addEventListener(PROGRESS_EVENT, onChange);
  return () => {
    window.removeEventListener("storage", onStorage);
    window.removeEventListener(PROGRESS_EVENT, onChange);
  };
}

function readProgress(): string | null {
  try {
    const stored = localStorage.getItem(PROGRESS_KEY);
    if (progressMemory && stored === progressMemory.stored) return progressMemory.raw;
    // The guide may have been unmounted when another tab changed or cleared
    // storage. Reconcile on read too, so returning cannot revive stale steps.
    progressMemory = undefined;
    progressSaveFailed = false;
    return stored;
  } catch {
    return progressMemory?.raw ?? null;
  }
}

const readProgressSaveFailed = () => progressSaveFailed;

function parseProgress(raw: string | null): Record<string, string[]> {
  if (!raw) return {};
  try {
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return {};
    const result: Record<string, string[]> = {};
    for (const [key, value] of Object.entries(parsed)) {
      if (Array.isArray(value)) result[key] = value.filter((item): item is string => typeof item === "string");
    }
    return result;
  } catch {
    return {};
  }
}

function useStepProgress(agentId: string, steps: SetupStep[]) {
  const raw = useSyncExternalStore(subscribeProgress, readProgress, () => null);
  const saveFailed = useSyncExternalStore(subscribeProgress, readProgressSaveFailed, () => false);
  const all = useMemo(() => parseProgress(raw), [raw]);
  const done = useMemo(() => new Set((all[agentId] ?? []).filter((id) => steps.some((step) => step.id === id))), [all, agentId, steps]);

  const write = useCallback((next: Record<string, string[]>) => {
    const stored = safeGetItem(PROGRESS_KEY);
    const raw = JSON.stringify(next);
    progressSaveFailed = !safeSetItem(PROGRESS_KEY, raw);
    progressMemory = { raw, stored: progressSaveFailed ? stored : raw };
    window.dispatchEvent(new Event(PROGRESS_EVENT));
  }, []);

  const toggle = useCallback((stepId: string) => {
    const current = new Set(done);
    if (current.has(stepId)) current.delete(stepId);
    else current.add(stepId);
    write({ ...all, [agentId]: [...current] });
  }, [agentId, all, done, write]);

  const reset = useCallback(() => {
    const next = { ...all };
    delete next[agentId];
    write(next);
  }, [agentId, all, write]);

  return { done, toggle, reset, saveFailed };
}

/* ------------------------------------------------------------------ */
/* Guide                                                               */
/* ------------------------------------------------------------------ */

const stepAnchor = (agentId: string, stepId: string) => `${agentId}-step-${stepId}`;

function StepBody({ agent, step, onOpenShot, children }: { agent: CloudAgent; step: SetupStep; onOpenShot: OpenShot; children?: ReactNode }) {
  const shot = step.screenshot;
  const tall = shot ? shot.width <= shot.height : false;
  const figure = shot && (
    <ShotFigure
      shot={shot}
      sizes={tall ? "(min-width: 768px) 304px, 90vw" : "(min-width: 1024px) 900px, (min-width: 640px) 90vw, 100vw"}
      onOpen={onOpenShot}
    />
  );
  const paragraphs = step.paragraphs.map((paragraph) => <p key={paragraph}>{paragraph}</p>);
  const details = (
    <>
      {step.fields && (
        <dl className={styles.fields}>
          {step.fields.map((field) => (
            <div key={field.label}>
              <dt>{field.label}</dt>
              <dd>{field.value}</dd>
            </div>
          ))}
        </dl>
      )}
      {step.paste && (
        <CodePanel
          text={step.paste.text}
          title={step.paste.title}
          copyLabel={step.paste.label}
          label={step.paste.regionLabel ?? `${agent.name}: ${step.paste.title}`}
        />
      )}
      {step.note && <p className={styles.note}>{step.note}</p>}
      {children}
    </>
  );

  // A wide screenshot goes between its instructions and what to paste; a tall one goes beside them.
  if (shot && !tall) {
    return (
      <div className={styles.body}>
        <div className={styles.words}>{paragraphs}</div>
        {figure}
        <div className={styles.words}>{details}</div>
      </div>
    );
  }
  return (
    <div className={styles.body} data-tall={tall || undefined}>
      <div className={styles.words}>{paragraphs}{details}</div>
      {figure}
    </div>
  );
}

function GuideSection({ agent, choose, onOpenShot }: { agent: CloudAgent; choose: (id: string) => void; onOpenShot: OpenShot }) {
  const walkthrough = CLOUD_WALKTHROUGHS[agent.id];
  const steps = walkthrough.steps;
  const { done, toggle, reset, saveFailed } = useStepProgress(agent.id, steps);
  const [active, setActive] = useState(0);
  const [stepsOpen, setStepsOpen] = useState(false);
  const stepRefs = useRef<(HTMLLIElement | null)[]>([]);
  const dock = useRef<HTMLDivElement>(null);
  const dockToggle = useRef<HTMLButtonElement>(null);
  const activeIndex = Math.min(active, steps.length - 1);

  useEffect(() => {
    // The active step is the last one whose top has passed a reading line;
    // above the first step that is step 1, so the rail never shows stale state.
    let frame = 0;
    const update = () => {
      frame = 0;
      const line = window.innerHeight * 0.35;
      let index = 0;
      stepRefs.current.forEach((node, i) => {
        if (node && node.getBoundingClientRect().top <= line) index = i;
      });
      setActive(index);
    };
    const schedule = () => {
      if (!frame) frame = requestAnimationFrame(update);
    };
    schedule();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule);
    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
    };
  }, []);

  useEffect(() => {
    if (!stepsOpen) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      setStepsOpen(false);
      if (dock.current?.contains(document.activeElement)) {
        dockToggle.current?.focus({ preventScroll: true });
      }
    };
    const onPointer = (event: PointerEvent) => {
      if (dock.current && !dock.current.contains(event.target as Node)) setStepsOpen(false);
    };
    window.addEventListener("keydown", onKey);
    window.addEventListener("pointerdown", onPointer);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.removeEventListener("pointerdown", onPointer);
    };
  }, [stepsOpen]);

  const switcher = (id: string) => (
    <label className={styles.switch}>
      Switch cloud agent
      <span>
        <select id={id} value={agent.id} onChange={(event) => choose(event.target.value)}>
          {CLOUD_AGENTS.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
        </select>
        <ChevronDown className="size-5" aria-hidden="true" />
      </span>
    </label>
  );

  const stepList = (inMenu = false) => (
    <ol className={styles.list}>
      {steps.map((step, index) => {
        const isDone = done.has(step.id);
        return (
          <li key={step.id} style={vars({ "--c": hue(index, steps.length) })}>
            <a
              href={`#${stepAnchor(agent.id, step.id)}`}
              onClick={(event) => {
                if (!inMenu || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
                setStepsOpen(false);
                // Move focus out of the disappearing menu to the chosen
                // instruction, but only once the browser has followed the
                // link: Firefox lets go of the focus when it does.
                const focusStep = () => stepRefs.current[index]?.querySelector<HTMLHeadingElement>("h3")?.focus({ preventScroll: true });
                if (window.location.hash !== event.currentTarget.hash) {
                  window.addEventListener("hashchange", focusStep, { once: true });
                  return;
                }
                // The address already names this step, so nothing would tell us.
                event.preventDefault();
                stepRefs.current[index]?.scrollIntoView({ block: "start" });
                focusStep();
              }}
              aria-current={index === activeIndex ? "step" : undefined}
            >
              <span aria-hidden="true">{isDone ? <Check className="size-5" strokeWidth={3.5} /> : index + 1}</span>
              <span>{step.title}{isDone && <span className="sr-only"> (done)</span>}</span>
            </a>
          </li>
        );
      })}
    </ol>
  );

  const progressBar = (
    <div className={styles.bar} aria-hidden="true">
      {steps.map((step, index) => (
        <i key={step.id} data-on={done.has(step.id) ? "done" : index === activeIndex ? "now" : undefined} style={vars({ "--c": hue(index, steps.length) })} />
      ))}
    </div>
  );
  const saveNotice = saveFailed ? (
    <p role="status" className={styles.notice}>
      Checklist changes are kept for this visit only. Browser storage could not save them; reloading may lose them.
    </p>
  ) : null;

  return (
    <section id="guide" aria-labelledby="guide-heading" className={cn(home.section, styles.guide)}>
      <h2 id="guide-heading" tabIndex={-1} className={cn(home.title, "max-w-[60rem]")}>
        Set up <Spectrum>{agent.name}</Spectrum>
      </h2>
      <p className={home.lede}>{walkthrough.introduction}</p>
      <div className={styles.proof} style={vars({ "--proof": PROOF[agent.evidence] })}>
        <Evidence of={agent.evidence} />
        <p>{agent.caveat}</p>
        <p className="mt-3">
          {walkthrough.visualEvidence} I last checked this on {RESEARCH_DATE_LABEL}.
        </p>
      </div>

      <div ref={dock} className={styles.dock}>
        <div className={styles.dockRow}>
          <div>
            <p>
              Step {activeIndex + 1} of {steps.length}, {done.size} done
            </p>
            <p>{steps[activeIndex].title}</p>
          </div>
          <button
            ref={dockToggle}
            type="button"
            aria-expanded={stepsOpen}
            aria-controls="guide-step-menu"
            onClick={() => setStepsOpen((open) => !open)}
            className={styles.menuButton}
          >
            Steps
            <ChevronDown className="size-5" aria-hidden="true" />
          </button>
        </div>
        {progressBar}
        {saveNotice}
        {stepsOpen && (
          <div id="guide-step-menu" className={styles.menu}>
            <nav aria-label={`${agent.name} setup steps`}>{stepList(true)}</nav>
            {switcher("guide-agent-mobile")}
          </div>
        )}
      </div>

      <div className={styles.columns}>
        <div className={styles.rail}>
          <nav aria-label={`${agent.name} steps`}>{stepList()}</nav>
          <div className="grid gap-3">
            {progressBar}
            <div className="flex min-h-11 items-center justify-between text-[0.9375rem] text-[#b3bee0]">
              <span>
                {done.size} of {steps.length} done
              </span>
              {done.size > 0 && (
                <button type="button" onClick={reset} className={styles.quiet}>
                  <RotateCcw className="size-4" aria-hidden="true" />
                  Reset
                </button>
              )}
            </div>
            {saveNotice}
          </div>
          <div>{switcher("guide-agent-desktop")}</div>
        </div>

        <Walkthrough agent={agent} done={done} toggle={toggle} choose={choose} onOpenShot={onOpenShot} stepRefs={stepRefs} />
      </div>
    </section>
  );
}

/** The steps themselves. Which one is being read is the rail's business, so scrolling doesn't draw them again. */
const Walkthrough = memo(function Walkthrough({
  agent,
  done,
  toggle,
  choose,
  onOpenShot,
  stepRefs,
}: {
  agent: CloudAgent;
  done: ReadonlySet<string>;
  toggle: (stepId: string) => void;
  choose: (id: string) => void;
  onOpenShot: OpenShot;
  stepRefs: RefObject<(HTMLLIElement | null)[]>;
}) {
  const { steps } = CLOUD_WALKTHROUGHS[agent.id];
  return (
    <ol aria-label={`${agent.name} setup walkthrough`} className="min-w-0">
      {steps.map((step, index) => {
        const isDone = done.has(step.id);
        const next = steps[index + 1];
        return (
          <li
            key={step.id}
            id={stepAnchor(agent.id, step.id)}
            ref={(node) => { stepRefs.current[index] = node; }}
            className={styles.step}
            data-done={isDone || undefined}
            style={vars({ "--c": hue(index, steps.length), "--next": hue(Math.min(index + 1, steps.length - 1), steps.length) })}
          >
            <div className={styles.top}>
              <span aria-hidden="true" className={styles.number}>
                {isDone ? <Check className="size-6" strokeWidth={3.5} /> : index + 1}
              </span>
              <h3 tabIndex={-1}>{step.title}</h3>
            </div>
            <StepBody agent={agent} step={step} onOpenShot={onOpenShot}>
              {agent.id === "muse" && step.id === "template" && (
                <button type="button" onClick={() => choose("generic")} className={cn(styles.quiet, "justify-self-start")}>
                  Open Linux template
                  <ArrowRight className="size-4" aria-hidden="true" />
                </button>
              )}
            </StepBody>
            <div className={styles.foot}>
              <button
                type="button"
                aria-pressed={isDone}
                aria-label={`Mark as done: ${step.title}`}
                onClick={() => toggle(step.id)}
                className={styles.done}
              >
                <Check className="size-5" strokeWidth={3} aria-hidden="true" />
                {isDone ? "Done" : "Mark as done"}
              </button>
              {next && (
                <a href={`#${stepAnchor(agent.id, next.id)}`} className={styles.quiet}>
                  Next: {next.title}
                </a>
              )}
            </div>
          </li>
        );
      })}
    </ol>
  );
});

/* ------------------------------------------------------------------ */
/* What a run prints                                                   */
/* ------------------------------------------------------------------ */

type RunTone = "step" | "detail" | "ok" | "warn" | "prompt";
type RunLine = { tone: RunTone; parts: (string | { muted: string })[] };

const RUN_SECONDS: Record<string, number> = { claude: 12, codex: 6 };

function runLines(agentId: string, failed: boolean): RunLine[] {
  const mode = agentId === "claude" || agentId === "codex" ? agentId : "generic";
  const root = mode === "codex" ? "<repo>/.acfs-cloud" : "~";
  const guide = mode === "claude" ? "~/.claude/CLAUDE.md" : mode === "codex" ? `${root}/.codex/AGENTS.md` : "~/.acfs/cloud/AGENTS.md";
  const logs = `${root}/.acfs/cloud/logs/`;
  const ids = CLAUDE_CODE_WEB_TOOLS.map((tool) => tool.id);
  const seconds = RUN_SECONDS[agentId];
  const lines: RunLine[] = [
    { tone: "step", parts: [`[acfs-cloud] ACFS cloud setup: ${ids.join(" ")}`] },
    { tone: "detail", parts: ["    ACFS ref: main, whole tool job timeout: 180s"] },
    { tone: "detail", parts: [`    Installing ${ids[0]} … Installing ${ids[ids.length - 1]}`, { muted: `  # ${ids.length} parallel jobs` }] },
  ];
  if (mode === "claude") lines.push({ tone: "detail", parts: ["    Registered Agent Mail as the stdio MCP server 'mcp-agent-mail'"] });
  lines.push({ tone: "step", parts: ["[acfs-cloud] Summary (", seconds ? `${seconds}` : { muted: "n" }, "s)"] });
  for (const id of ids) {
    const label = `    ${id.padEnd(5)} `;
    // Illustrate a blocked tool when both public download paths are unavailable.
    if (failed && id === "jsm") lines.push({ tone: "warn", parts: [`${label}mirror and public release blocked/unavailable; use Full or Custom allowing the public download hosts; see ${logs}jsm.log; no source build attempted`] });
    else lines.push({ tone: "ok", parts: [label, { muted: "‹version›" }, " (verified prebuilt)"] });
  }
  lines.push({ tone: "detail", parts: [`    Guide for ${mode}: ${guide}; logs: ${logs}`] });
  if (failed) lines.push({ tone: "prompt", parts: ["$ echo $?", { muted: "   # the session still starts" }] }, { tone: "prompt", parts: ["0"] });
  return lines;
}

function RunPreview({ agent }: { agent: CloudAgent }) {
  const [failed, setFailed] = useState(false);
  const [phase, setPhase] = useState<"static" | "armed" | "play">("static");
  const [replay, setReplay] = useState(0);
  const panel = useRef<HTMLDivElement>(null);
  const lines = useMemo(() => runLines(agent.id, failed), [agent.id, failed]);

  useEffect(() => {
    const node = panel.current;
    if (!node || typeof IntersectionObserver === "undefined") return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    let first = true;
    const observer = new IntersectionObserver(([entry]) => {
      if (first) {
        first = false;
        // Already on screen: leave it static rather than blanking visible text.
        if (!entry.isIntersecting) setPhase("armed");
        else observer.disconnect();
        return;
      }
      if (entry.isIntersecting) {
        setPhase("play");
        observer.disconnect();
      }
    }, { rootMargin: "0px 0px -15% 0px" });
    observer.observe(node);
    return () => observer.disconnect();
  }, []);

  const pick = (value: boolean) => {
    setFailed(value);
    setReplay((count) => count + 1);
    if (!window.matchMedia("(prefers-reduced-motion: reduce)").matches) setPhase("play");
  };

  return (
    <div ref={panel} className="min-w-0">
      <div role="group" aria-label="Example run" className={styles.runs}>
        {[{ value: false, label: "Healthy run" }, { value: true, label: "One tool failed" }].map((option) => (
          <button key={option.label} type="button" aria-pressed={failed === option.value} onClick={() => pick(option.value)}>
            {option.label}
          </button>
        ))}
      </div>
      <div className={styles.output}>
        <pre key={`${agent.id}-${replay}`} tabIndex={0} role="region" aria-label={`Example setup output for ${agent.name}`}>
          {lines.map((line, index) => (
            <span
              key={index}
              data-tone={line.tone}
              className={phase === "armed" ? "opacity-0" : undefined}
              style={phase === "play" ? { animation: `slide-in-left 0.32s cubic-bezier(0.2, 0.7, 0.2, 1) ${index * 45}ms both` } : undefined}
            >
              {line.parts.map((part, partIndex) => (
                <Fragment key={partIndex}>{typeof part === "string" ? part : <i>{part.muted}</i>}</Fragment>
              ))}
            </span>
          ))}
        </pre>
      </div>
      <p className={styles.under}>
        What setup prints in {agent.name}, shortened. The times are from my own runs, and the versions change.
      </p>
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* The rest                                                            */
/* ------------------------------------------------------------------ */

function Fold({ title, summary, children }: { title: string; summary: string; children: ReactNode }) {
  return (
    <details className={styles.fold}>
      <summary>
        <span>
          <span>{title}</span>
          <span>{summary}</span>
        </span>
        <Plus className="size-7" strokeWidth={2.5} aria-hidden="true" />
      </summary>
      <div>{children}</div>
    </details>
  );
}

const NETWORK_LEVELS = [
  {
    name: "Full",
    hex: "#19dfe8",
    verdict: "Works",
    detail: "This is what my Claude run used. Everything comes from my public mirror.",
  },
  {
    name: "Custom",
    hex: "#6f9bff",
    verdict: "Should work",
    detail: "Allow the two hosts, and keep the provider's package-manager defaults so your own installs still work. That list passed in ChatGPT. I haven't confirmed it in Claude's Custom setting yet.",
  },
  {
    name: "Trusted",
    hex: "#b98aff",
    verdict: "Tested",
    detail: "A cold Claude run installed all eleven executables in 53 seconds, from checked GitHub downloads instead of the mirror. I've since repackaged the bug scanner for this setting and haven't rerun it. Your organization's policy can still block downloads, so read the summary.",
  },
  {
    name: "None",
    hex: "#ff7acb",
    verdict: "Nothing installs",
    detail: "Claude's script still exits 0, so the session opens with no tools and no log. The Codex and Linux scripts fail instead, so you'll notice.",
    fails: true,
  },
];

/* ------------------------------------------------------------------ */
/* Page                                                                */
/* ------------------------------------------------------------------ */

/** The cloud drawn flat: up on first paint, and there for good without WebGL. */
function CloudDrawing() {
  const lean = Math.cos(TILT) * 5;
  const heaps = PUFFS.map(([x, y, , radius]) => <circle key={`${x},${y}`} cx={x} cy={-y} r={radius} />);
  return (
    <svg viewBox="-6.7 -4.9 13.4 9.8" fill="none">
      <defs>
        <linearGradient id="cloud-rim" gradientUnits="userSpaceOnUse" x1="-5" x2="5" y1="0" y2="0">
          {["#19dfe8", "#4d7dff", "#a05cff", "#ff57bd"].map((color, i) => <stop key={color} offset={i / 3} stopColor={color} />)}
        </linearGradient>
        <linearGradient id="cloud-sky" gradientUnits="userSpaceOnUse" x1="0" x2="0" y1="-4" y2="1">
          <stop stopColor="#4568c8" />
          <stop offset="1" stopColor="#4568c8" stopOpacity="0" />
        </linearGradient>
        <clipPath id="cloud-base">
          <rect x="-7" y="-5" width="14" height={5 - BASE} />
        </clipPath>
        <filter id="cloud-soft" filterUnits="userSpaceOnUse" x="-8" y="-6" width="16" height="12">
          <feGaussianBlur stdDeviation="0.28" />
        </filter>
      </defs>
      <g transform={`rotate(${(-ROLL * 180) / Math.PI})`} stroke="url(#cloud-rim)">
        <ellipse rx="5" ry={lean} strokeWidth="0.07" />
      </g>
      <g filter="url(#cloud-soft)">
        <g clipPath="url(#cloud-base)" opacity="0.8">
          <g fill="url(#cloud-rim)">{heaps}</g>
          <g fill="url(#cloud-sky)">{heaps}</g>
        </g>
      </g>
      <g transform={`rotate(${(-ROLL * 180) / Math.PI})`}>
        <path d={`M-5 0A5 ${lean} 0 0 0 5 0`} stroke="url(#cloud-rim)" strokeWidth="0.5" opacity="0.5" filter="url(#cloud-soft)" />
        <path d={`M-5 0A5 ${lean} 0 0 0 5 0`} stroke="#e6ecff" strokeWidth="0.07" />
      </g>
    </svg>
  );
}

function CloudHero() {
  const copy = useRef<HTMLDivElement>(null);
  const [cloud, setCloud] = useState<WheelState>("off");
  return (
    <section aria-labelledby="hero-heading" className={home.hero}>
      <div aria-hidden="true" className={cn(styles.poster, cloud !== "off" && styles.posterGone)}>
        <CloudDrawing />
      </div>
      <ErrorBoundary fallback={<></>}>
        <CloudCanvas
          className={cn("absolute inset-0 transition-opacity duration-1000", cloud === "off" ? "opacity-0" : "opacity-100")}
          tools={LAMPS}
          avoid={copy}
          onState={setCloud}
        />
      </ErrorBoundary>
      <div aria-hidden="true" className={home.heroShade} />
      <div className={cn(home.gutter, "relative z-10 mx-auto flex min-h-[inherit] w-full max-w-[88rem] flex-col justify-end pb-12 lg:justify-center lg:pb-0")}>
        <div ref={copy} className={cn(home.heroCopy, "w-full max-w-[38rem] lg:pt-16")}>
          <h1 id="hero-heading" className={styles.headline}>
            <span>Give your</span> <span>cloud agent</span> <Spectrum>a flywheel.</Spectrum>
          </h1>
          <p className={cn(home.lede, styles.short)}>
            One script puts {CLAUDE_CODE_WEB_TOOLS.length} tools on the machine your agent works in. There&apos;s
            nothing to compile and no secret to paste, and in Claude it took me {RUN_SECONDS.claude} seconds.
          </p>
          <a href="#choose" className={cn(home.cta, "mt-8")}>
            <span>
              Choose Your Agent
              <ArrowDown className="size-5" aria-hidden="true" />
            </span>
          </a>
        </div>
      </div>
    </section>
  );
}

export function Setup() {
  const [agentId, setAgentId] = useState("claude");
  const pendingGuideChoice = useRef<string | null>(null);
  const [lightbox, setLightbox] = useState<{ shot: SetupScreenshot; opener: HTMLElement } | null>(null);
  const openShot = useCallback<OpenShot>((shot, opener) => setLightbox({ shot, opener }), []);
  const agentIndex = Math.max(CLOUD_AGENTS.findIndex((item) => item.id === agentId), 0);
  const agent = CLOUD_AGENTS[agentIndex];
  const { steps } = CLOUD_WALKTHROUGHS[agent.id];
  const screenshotCount = steps.filter((step) => step.screenshot).length;

  useEffect(() => {
    const readHash = () => {
      const fragment = window.location.hash.slice(1);
      const id = fragment.split("-step-")[0].replace("codex-cloud", "codex");
      if (!CLOUD_AGENTS.some((item) => item.id === id)) return;
      pendingGuideChoice.current = null;
      setAgentId(id);
      // A bare provider link (README's #claude, legacy #codex-cloud) lands on its
      // guide, unless the reader has followed a step link before the frame runs.
      if (!fragment.includes("-step-")) {
        requestAnimationFrame(() => {
          if (window.location.hash.slice(1) === fragment) document.getElementById("guide")?.scrollIntoView({ block: "start" });
        });
      }
    };
    readHash();
    window.addEventListener("hashchange", readHash);
    return () => window.removeEventListener("hashchange", readHash);
  }, []);

  useEffect(() => {
    if (pendingGuideChoice.current === agentId) {
      pendingGuideChoice.current = null;
      // The guide's select was replaced with its provider's walkthrough. Give
      // keyboard users a real destination and start the new instructions here.
      document.getElementById("guide-heading")?.focus({ preventScroll: true });
      document.getElementById("guide")?.scrollIntoView({ block: "start" });
      return;
    }
    const fragment = window.location.hash.slice(1);
    // A direct step link may arrive before that provider's walkthrough mounts.
    if (fragment.startsWith(`${agentId}-step-`)) document.getElementById(fragment)?.scrollIntoView({ block: "start" });
  }, [agentId]);

  const choose = useCallback((id: string, fromGuide = false) => {
    pendingGuideChoice.current = fromGuide ? id : null;
    setAgentId(id);
    window.history.replaceState(null, "", `#${id}`);
  }, []);

  return (
    <>
      <CloudHero />

      <section id="choose" className={home.section} aria-labelledby="choose-heading">
        <h2 id="choose-heading" className={cn(home.title, "max-w-[60rem]")}>
          Which agent <Spectrum>do you use?</Spectrum>
        </h2>
        <p className={home.lede}>
          Each one keeps its setup in a different place, so I wrote a guide for each. “Hosted test” means
          I&apos;ve run it on the provider&apos;s own machines. The others I haven&apos;t yet.
        </p>
        <div className={styles.choose}>
          <AgentPicker agentId={agentId} choose={choose} />
          <div className="min-w-0" style={vars({ "--c": hue(agentIndex, CLOUD_AGENTS.length) })}>
            <div className={styles.handoff}>
              <Handoff key={agent.id} agent={agent} />
            </div>
            <div className={styles.own}>
              <h3>{agent.id === "muse" ? "Or check it yourself" : "Or do it yourself"}</h3>
              <p>
                {steps.length} steps{screenshotCount ? `, ${screenshotCount} of them with a real screenshot` : ""}, and a
                copy button on everything you paste.
              </p>
              <a href={`#${stepAnchor(agent.id, steps[0].id)}`} className={cn(story.pill, "mt-5")}>
                Start with step 1
                <ArrowDown className="ml-2 size-4" aria-hidden="true" />
              </a>
            </div>
          </div>
        </div>
        <WholeScript agent={agent} />
      </section>

      <GuideSection key={agent.id} agent={agent} choose={(id) => choose(id, true)} onOpenShot={openShot} />

      <section className={home.section} aria-labelledby="how-heading">
        <h2 id="how-heading" className={cn(home.title, "max-w-[62rem]")}>
          It&apos;s quick, and <Spectrum>it says what broke.</Spectrum>
        </h2>
        <div className={styles.how}>
          <ul>
            {BEHAVIORS.map((behavior, index) => (
              <li key={behavior.title} style={vars({ "--c": hue(index, BEHAVIORS.length) })}>
                <h3>{behavior.title}</h3>
                <p>{behavior.description}</p>
              </li>
            ))}
          </ul>
          <RunPreview agent={agent} />
        </div>
      </section>

      <section className={home.section} aria-labelledby="tools-heading">
        <h2 id="tools-heading" className={cn(home.title, "max-w-[60rem]")}>
          What&apos;s <Spectrum>in the box</Spectrum>
        </h2>
        <p className={home.lede}>
          {CLAUDE_CODE_WEB_TOOLS.length} tools, which make {CLOUD_EXECUTABLES.length} commands because Agent
          Mail comes with two. They go in <code className={home.code}>.local/bin</code> under your data root.
          Set <code className={home.code}>ACFS_CLOUD_TOOLS</code> to install fewer.
        </p>
        <ul className={styles.groups}>
          {TOOL_GROUPS.map((group) => (
            <li key={group.id} style={vars({ "--c": group.hex })}>
              <div>
                <h3>{group.title}</h3>
                <p>{group.blurb}</p>
              </div>
              <ul className={styles.tools}>
                {toolsIn(group.id).map((tool) => (
                  <li key={tool.id}>
                    <h4>
                      {tool.name}
                      {[tool.command, ...(tool.alsoInstalls ?? [])].map((command) => <code key={command}>{command}</code>)}
                    </h4>
                    <p>{tool.role}</p>
                  </li>
                ))}
              </ul>
            </li>
          ))}
        </ul>
      </section>

      <section className={home.section} aria-labelledby="network-heading">
        <h2 id="network-heading" className={cn(home.title, "max-w-[60rem]")}>
          It downloads from <Spectrum>two places</Spectrum>
        </h2>
        <p className={home.lede}>
          Both are public, so there&apos;s nothing to sign in to. Give the environment full internet access,
          or allow just these two. A download that&apos;s blocked is reported, never swapped for a build from source.
        </p>
        <div className={styles.network}>
          <div className="min-w-0">
            <CodePanel text={DOWNLOAD_HOSTS} title="Allowed domains" label="Public download hosts" copyLabel="Copy download hosts" />
            <p className={styles.under}>
              The four levels here are Claude&apos;s. Other providers have settings like them.
            </p>
          </div>
          <ul className={styles.levels}>
            {NETWORK_LEVELS.map((level) => (
              <li key={level.name} style={vars({ "--c": level.hex })}>
                <h3>{level.name}</h3>
                <div className="min-w-0">
                  <b>
                    {level.fails ? <CircleX className="size-5" aria-hidden="true" /> : <CircleCheck className="size-5" aria-hidden="true" />}
                    {level.verdict}
                  </b>
                  <p>{level.detail}</p>
                </div>
              </li>
            ))}
          </ul>
        </div>
      </section>

      <section className={home.section} aria-labelledby="reference-heading">
        <h2 id="reference-heading" className={cn(home.title, "max-w-[60rem]")}>
          What it skips, and <Spectrum>what you can change</Spectrum>
        </h2>
        <p className={home.lede}>
          You can also{" "}
          <a href={CLAUDE_CODE_WEB_SCRIPT_SOURCE_URL} target="_blank" rel="noopener noreferrer" className={home.link}>
            read the whole script
          </a>{" "}
          or{" "}
          <a href={README_URL} target="_blank" rel="noopener noreferrer" className={home.link}>
            its part of the README
          </a>
          .
        </p>
        <div className="mt-12">
          <Fold title="What this bundle leaves out" summary="Setting up a machine, and the tools that need one you keep.">
            <dl className={styles.pairs}>
              {CLAUDE_CODE_WEB_LEFT_OUT.map((item) => (
                <div key={item.name}>
                  <dt>{item.name}</dt>
                  <dd>{item.reason}</dd>
                </div>
              ))}
            </dl>
          </Fold>
          <Fold title="Options and environment variables" summary="Pick the tools, where they go, how long they get, or an exact version.">
            <p className="mb-5 max-w-[44rem] leading-relaxed text-[#c6d0ec]">
              Set them on the bash side of the pipe, where the script can see them. Here&apos;s your {agent.name} script
              with five tools, including ast-grep, which UBS needs:
            </p>
            <CodePanel text={cloudSubsetRecipe(agent.id)} title={`${agent.name} · fewer tools`} label={`Subset install example for ${agent.name}`} copyLabel={`Copy subset install example for ${agent.name}`} />
            <dl className={cn(styles.pairs, "mt-8")}>
              {CLAUDE_CODE_WEB_OPTIONS.map((option) => (
                <div key={option.name}>
                  <dt>{option.name}</dt>
                  <dd>{option.effect}</dd>
                  <dd className={styles.default}>
                    {option.defaultValue ? <>Default: <code>{option.defaultValue}</code></> : "Not set by default"}
                  </dd>
                </div>
              ))}
            </dl>
          </Fold>
        </div>
      </section>

      {lightbox && <Lightbox key={lightbox.shot.src} shot={lightbox.shot} opener={lightbox.opener} onClose={() => setLightbox(null)} />}
    </>
  );
}
