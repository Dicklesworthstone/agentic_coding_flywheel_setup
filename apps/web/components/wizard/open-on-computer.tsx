"use client";

import { Check, Copy, Share } from "lucide-react";
import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { Button } from "@/components/ui/button";
import { copyTextToClipboard } from "@/lib/utils";

const neverChanges = () => () => {};
const canShareNow = () => typeof navigator.share === "function";
const canShareOnServer = () => false;

/** The first step, without this visit's query string: `?os=` and anything else
    in the address describes the phone, not the computer that will open it. */
function cleanStepUrl(): string {
  return `${window.location.origin}/wizard/os-selection`;
}

type LinkState = "idle" | "copied" | "failed";

/**
 * For someone who found the wizard on a phone: the setup needs a terminal, so
 * say that and hand over the link. Shown by CSS only (touch pointer, narrow
 * screen), so the server and client markup are the same.
 */
export function OpenOnComputer() {
  const canShare = useSyncExternalStore(neverChanges, canShareNow, canShareOnServer);
  const [state, setState] = useState<LinkState>("idle");
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      if (timer.current) clearTimeout(timer.current);
    },
    [],
  );

  const copyLink = useCallback(async () => {
    const copied = await copyTextToClipboard(cleanStepUrl());
    if (timer.current) clearTimeout(timer.current);
    setState(copied ? "copied" : "failed");
    // A failure stays up: it shows the address to type in by hand.
    if (copied) timer.current = setTimeout(() => setState("idle"), 2500);
  }, []);

  const shareLink = useCallback(async () => {
    try {
      await navigator.share({ title: "Agent Flywheel setup", url: cleanStepUrl() });
    } catch (error) {
      // Closing the share sheet is a choice, not a failure.
      if (error instanceof DOMException && error.name === "AbortError") return;
      await copyLink();
    }
  }, [copyLink]);

  return (
    <section
      aria-labelledby="open-on-computer"
      className="hidden rounded-lg border border-border bg-card p-4 pointer-coarse:max-md:block"
    >
      <h2 id="open-on-computer" className="font-semibold text-foreground">
        The setup happens on a computer
      </h2>
      <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
        You can read ahead on this phone, but the commands need a Mac, Windows, or Linux machine.
        Send yourself the link and start there.
      </p>
      <div className="mt-3 flex gap-2">
        {canShare && (
          <Button
            type="button"
            variant="outline"
            onClick={shareLink}
            className="flex-1"
            disableMotion
          >
            <Share className="size-4" aria-hidden="true" />
            Send link
          </Button>
        )}
        <Button
          type="button"
          variant="outline"
          onClick={copyLink}
          className="flex-1"
          disableMotion
        >
          {state === "copied" ? (
            <Check className="size-4" aria-hidden="true" />
          ) : (
            <Copy className="size-4" aria-hidden="true" />
          )}
          {state === "copied" ? "Link copied" : "Copy link"}
        </Button>
      </div>
      <p role="status" className={state === "failed" ? "mt-3 text-sm text-foreground" : "sr-only"}>
        {state === "copied" && "Link copied."}
        {state === "failed" && `This browser blocked copying. The address is ${cleanStepUrl()}`}
      </p>
    </section>
  );
}
