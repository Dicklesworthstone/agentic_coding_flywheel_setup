import { ExternalLink } from "lucide-react";
import {
  type ManifestAgent,
  type ManifestAgentStatus,
  manifestAgents,
} from "@/lib/generated/manifest-web-index";
import { cn } from "@/lib/utils";

/**
 * "Compatible Agents" roster (#392).
 *
 * Rows come straight from the generated manifest data, so this list, the
 * README block, and what `install.sh` actually installs cannot drift apart.
 * Adding an agent module with `agent:` metadata to acfs.manifest.yaml is the
 * only edit needed to make it appear here.
 */

/** `glass` sits directly on the page, between rules; `surface` is a bordered box for the wizard. */
export type AgentRosterVariant = "glass" | "surface";

const STATUS_LABEL: Record<ManifestAgentStatus, string> = {
  default: "Installed by default",
  optional: "Optional",
  legacy: "Retired upstream, off by default",
};

export interface AgentRosterProps {
  variant?: AgentRosterVariant;
  /** Override the rows; defaults to every agent module in the manifest. */
  agents?: ManifestAgent[];
  className?: string;
}

function Fact({ term, children }: { term: string; children: string }) {
  return (
    <div className="grid grid-cols-[4.5rem_minmax(0,1fr)] gap-x-3">
      <dt className="text-muted-foreground">{term}</dt>
      <dd className="min-w-0 font-mono text-[0.8125rem] leading-6 text-foreground [overflow-wrap:anywhere]">
        {children}
      </dd>
    </div>
  );
}

export function AgentRoster({
  variant = "surface",
  agents = manifestAgents,
  className,
}: AgentRosterProps) {
  const boxed = variant === "surface";
  // Derive the flag examples from the roster so they cannot name a module that
  // the manifest no longer ships.
  const onlyExample = agents.find((agent) => agent.status !== "default") ?? agents[0];
  const skipExample = agents.find((agent) => agent.status === "default") ?? agents[0];

  return (
    <div
      className={cn(
        // Sized by its own width, not the window's: the wizard column is
        // narrower than the reference page.
        "@container text-sm leading-6",
        boxed
          ? "overflow-hidden rounded-xl border border-border bg-card"
          : "border-y border-border",
        className,
      )}
    >
      <ul aria-label="Compatible agents" className="divide-y divide-border">
        {agents.map((agent) => (
          <li
            key={agent.moduleId}
            className={cn(
              "grid gap-x-10 gap-y-3 py-4 @2xl:grid-cols-[minmax(0,1fr)_minmax(0,20rem)]",
              boxed && "px-4 sm:px-5",
            )}
          >
            <div className="min-w-0">
              <p className="flex flex-wrap items-baseline gap-x-2.5">
                <span className="text-base font-semibold text-foreground">{agent.displayName}</span>
                {agent.vendor && <span className="text-muted-foreground">{agent.vendor}</span>}
              </p>
              <p className="max-w-prose text-muted-foreground">{agent.summary}</p>
              <p className="flex flex-wrap items-center gap-x-4">
                <span
                  className={cn(
                    agent.status === "default" && "text-green",
                    agent.status === "optional" && "text-foreground",
                    agent.status === "legacy" && "text-amber",
                  )}
                >
                  {STATUS_LABEL[agent.status]}
                </span>
                <a
                  href={agent.docsUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex min-h-11 items-center gap-1.5 font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring @2xl:min-h-8"
                >
                  Docs
                  <ExternalLink className="size-3.5" aria-hidden="true" />
                  <span className="sr-only">for {agent.displayName} (opens in a new tab)</span>
                </a>
              </p>
            </div>
            <dl>
              {/* A CLI can also be listed among its own aliases */}
              <Fact term="Command">{[...new Set([agent.cli, ...agent.aliases])].join(", ")}</Fact>
              <Fact term="Sign in">{agent.auth}</Fact>
              <Fact term="Module">{agent.moduleId}</Fact>
            </dl>
          </li>
        ))}
      </ul>
      {onlyExample && skipExample && (
        <p
          className={cn(
            "border-t border-border py-4 text-muted-foreground",
            boxed && "px-4 sm:px-5",
          )}
        >
          Turn any agent on or off at install time with its module id:{" "}
          <code className="font-mono text-[0.8125rem] text-foreground">
            --only {onlyExample.moduleId}
          </code>{" "}
          installs one plus its dependencies,{" "}
          <code className="font-mono text-[0.8125rem] text-foreground">
            --skip {skipExample.moduleId}
          </code>{" "}
          leaves one out.
        </p>
      )}
    </div>
  );
}
