"use client";

import { Check, Copy } from "lucide-react";
import { useEffect, useState } from "react";
import { copyTextToClipboard } from "@/lib/utils";

/** Copies `text`, and says so only once the clipboard has it. */
export function CopyButton({
  text,
  label,
  name,
  className,
}: {
  text: string;
  label: string;
  /** Said after the label by a screen reader, where several buttons on a page share one label. */
  name?: string;
  className?: string;
}) {
  const [result, setResult] = useState<"copied" | "failed" | null>(null);
  useEffect(() => {
    if (!result) return;
    const timer = setTimeout(() => setResult(null), result === "copied" ? 2000 : 5000);
    return () => clearTimeout(timer);
  }, [result]);

  const outcome = result === "copied" ? "Copied" : result === "failed" ? "Your browser blocked the copy" : "";

  return (
    <>
      <button
        type="button"
        className={className}
        aria-label={name ? `${label}: ${name}` : label}
        onClick={async () => setResult((await copyTextToClipboard(text)) ? "copied" : "failed")}
      >
        {result === "copied" ? <Check className="size-4" aria-hidden="true" /> : <Copy className="size-4" aria-hidden="true" />}
        <span>{outcome || label}</span>
      </button>
      {/* Outside the button: inside, it isn't announced and takes the button's name away. */}
      <span role="status" className="sr-only">
        {outcome}
      </span>
    </>
  );
}
