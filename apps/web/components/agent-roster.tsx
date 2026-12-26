import { ExternalLink } from "lucide-react";
import type { ReactNode } from "react";
import {
  type ManifestAgent,
  type ManifestAgentStatus,
  manifestAgents,
} from "@/lib/generated/manifest-web-index";
import { cn } from "@/lib/utils";

/**
 * "Compatible Agents" roster (#392).
 *
 * Rows come straight from the generated manifest data, so this table, the
 * README block, and what `install.sh` actually installs cannot drift apart.
 * Adding an agent module with `agent:` metadata to acfs.manifest.yaml is the
 * only edit needed to make it appear here.
 */

const STATUS_LABEL: Record<ManifestAgentStatus, string> = {
  default: "Default",
  optional: "Optional",
  legacy: "Legacy",
};

const STATUS_HINT: Record<ManifestAgentStatus, ReactNode> = {
  default: (
    <>
      Installed unless you pass <span className="whitespace-nowrap">--skip</span>
    </>
  ),
  optional: (
    <>
      Install it with <span className="whitespace-nowrap">--only</span>
    </>
  ),
  legacy: "Retired upstream; off by default",
};

const STATUS_BADGE: Record<ManifestAgentStatus, string> = {
  default: "border-green/40 bg-green/10 text-green",
  optional: "border-primary/40 bg-primary/10 text-primary",
  legacy: "border-amber/40 bg-amber/10 text-amber",
};

const styles = {
  head: "border-white/12 text-[#b3bee0]",
  cell: "py-5 pr-6",
  small: "text-sm leading-normal text-[#b3bee0]",
  code: "bg-white/[0.08] text-sm text-white",
};

function Code({ children, className }: { children: string; className: string }) {
  return (
    <code className={cn("whitespace-nowrap rounded px-1.5 py-0.5 font-mono", className)}>
      {children}
    </code>
  );
}

export interface AgentRosterProps {
  /** Override the rows; defaults to every agent module in the manifest. */
  agents?: ManifestAgent[];
  className?: string;
}

export function AgentRoster({ agents = manifestAgents, className }: AgentRosterProps) {
  // Derive the flag examples from the roster so they cannot name a module that
  // the manifest no longer ships.
  const onlyExample = agents.find((agent) => agent.status !== "default") ?? agents[0];
  const skipExample = agents.find((agent) => agent.status === "default") ?? agents[0];

  return (
    <div className={cn("overflow-hidden border-y border-white/12", className)}>
      {/* Wide table: scrolls inside its own box so the page never scrolls
          sideways. A scrollable region needs a name and keyboard focus, or a
          keyboard-only visitor cannot reach the right-hand columns. */}
      <div
        role="region"
        aria-label="Compatible agents"
        tabIndex={0}
        className="overflow-x-auto focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-primary/60"
      >
        <table className="w-full min-w-[46rem] border-collapse text-left text-sm">
          <caption className="sr-only">
            Coding agents ACFS can install, with the CLI, install status, module id, and sign-in
            command for each.
          </caption>
          <thead>
            <tr className={cn("border-b text-xs uppercase tracking-wide", styles.head)}>
              {["Agent", "CLI", "Install", "Module", "Sign in", "Docs"].map((column) => (
                <th key={column} scope="col" className={cn("font-medium", styles.cell)}>
                  {column}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {agents.map((agent) => (
              <tr key={agent.moduleId} className="border-b border-white/12 last:border-b-0">
                <th scope="row" className={cn("max-w-[18rem] font-normal align-top", styles.cell)}>
                  <span className="text-lg font-semibold text-white">{agent.displayName}</span>
                  {agent.vendor && (
                    <span className={cn("ml-2", styles.small)}>{agent.vendor}</span>
                  )}
                  <p className={cn("mt-1", styles.small)}>{agent.summary}</p>
                </th>
                <td className={cn("align-top", styles.cell)}>
                  <Code className={styles.code}>{agent.cli}</Code>
                  {agent.aliases.length > 0 && (
                    <p className={cn("mt-1", styles.small)}>
                      alias{agent.aliases.length > 1 ? "es" : ""}: {agent.aliases.join(", ")}
                    </p>
                  )}
                </td>
                <td className={cn("align-top", styles.cell)}>
                  <span
                    className={cn(
                      "inline-block whitespace-nowrap rounded-full border px-2 py-0.5 text-xs font-medium",
                      STATUS_BADGE[agent.status],
                    )}
                  >
                    {STATUS_LABEL[agent.status]}
                  </span>
                  <p className={cn("mt-1", styles.small)}>{STATUS_HINT[agent.status]}</p>
                </td>
                <td className={cn("align-top", styles.cell)}>
                  <Code className={styles.code}>{agent.moduleId}</Code>
                </td>
                <td className={cn("align-top", styles.cell)}>
                  <Code className={styles.code}>{agent.auth}</Code>
                </td>
                <td className={cn("align-top", styles.cell)}>
                  <a
                    href={agent.docsUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex min-h-11 items-center gap-1 text-base font-semibold text-white underline-offset-4 hover:underline"
                  >
                    Docs
                    <ExternalLink className="h-3 w-3" aria-hidden="true" />
                    <span className="sr-only">for {agent.displayName} (opens in a new tab)</span>
                  </a>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {onlyExample && skipExample && (
        <p className={cn("border-t", styles.cell, styles.head, styles.small)}>
          Turn any agent on or off at install time with its module id:{" "}
          <Code className={styles.code}>{`--only ${onlyExample.moduleId}`}</Code> installs one plus
          its dependencies, <Code className={styles.code}>{`--skip ${skipExample.moduleId}`}</Code>{" "}
          leaves one out.
        </p>
      )}
    </div>
  );
}
