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

  return (
    <button
      type="button"
      className={className}
      onClick={async () => setResult((await copyTextToClipboard(text)) ? "copied" : "failed")}
    >
      {result === "copied" ? <Check className="size-4" aria-hidden="true" /> : <Copy className="size-4" aria-hidden="true" />}
      <span role="status">{result === "copied" ? "Copied" : result === "failed" ? "Your browser blocked the copy" : label}</span>
      {name && <span className="sr-only"> {name}</span>}
    </button>
  );
}
