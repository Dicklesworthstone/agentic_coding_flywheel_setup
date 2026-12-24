"use client";

import { Check, Copy } from "lucide-react";
import { useEffect, useState } from "react";
import { cn, copyTextToClipboard } from "@/lib/utils";
import styles from "./home.module.css";

const INSTALL_COMMAND = "curl -fsSL https://agent-flywheel.com/install | bash";

export function InstallCommand({
  className,
  label = "Install command",
}: {
  className?: string;
  /** Region name; must differ when the command appears twice on a page. */
  label?: string;
}) {
  const [result, setResult] = useState<"copied" | "failed" | null>(null);
  useEffect(() => {
    if (!result) return;
    const timer = setTimeout(() => setResult(null), result === "copied" ? 2000 : 5000);
    return () => clearTimeout(timer);
  }, [result]);

  const copy = async () => {
    setResult((await copyTextToClipboard(INSTALL_COMMAND)) ? "copied" : "failed");
  };

  return (
    <div className={cn(styles.command, className)}>
      {/* Focusable because it scrolls sideways on phones. */}
      <code
        role="region"
        aria-label={label}
        tabIndex={0}
        className="min-w-0 flex-1 overflow-x-auto whitespace-nowrap rounded font-mono text-sm text-white/90 [scrollbar-width:none] focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-cyan-300"
      >
        <span aria-hidden="true" className="select-none text-emerald-400">
          ${" "}
        </span>
        {INSTALL_COMMAND}
      </code>
      <button
        type="button"
        onClick={copy}
        aria-label="Copy install command"
        className="flex h-11 shrink-0 items-center gap-2 rounded-xl bg-white/10 px-3.5 text-sm font-semibold text-white transition hover:bg-white/20 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-cyan-300"
      >
        {result === "copied" ? <Check className="size-4 text-emerald-400" /> : <Copy className="size-4" />}
        <span className="max-sm:sr-only">{result === "copied" ? "Copied" : "Copy"}</span>
      </button>
      <span role="status" className={result === "failed" ? styles.copyFailed : "sr-only"}>
        {result === "copied" && "Copied to clipboard"}
        {result === "failed" && "Your browser blocked the copy. Select the command and copy it by hand."}
      </span>
    </div>
  );
}
