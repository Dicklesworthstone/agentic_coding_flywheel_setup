"use client";

import { AlertTriangle, ArrowUpRight, Check, type LucideIcon, X } from "lucide-react";
import styles from "@/app/wizard/rent-vps/rent-vps.module.css";
import { TrackedLink } from "@/components/tracked-link";
import {
  ACFS_RECOMMENDED_MIN_RAM_GB,
  evaluatePlan,
  isBelowRamRecommendation,
  PRICING_LAST_UPDATED,
  type PlanStatus,
  VPS_PROVIDERS,
  type VPSPlan,
  type WorkloadProfile,
} from "@/lib/vpsProviders";

const PLAN_STATUS_COPY: Record<PlanStatus, { label: string; icon: LucideIcon }> = {
  pass: { label: "Comfortable", icon: Check },
  warn: { label: "Tight", icon: AlertTriangle },
  fail: { label: "Undersized", icon: X },
};

/** Largest first. The order stays put while the visitor changes the number of agents. */
const PLANS = VPS_PROVIDERS.flatMap((provider) => [
  { provider, plan: provider.recommended },
  { provider, plan: provider.budget },
]);

/** The month of the last check, e.g. "August 2026". */
const LAST_CHECKED = new Date(`${PRICING_LAST_UPDATED}-15T12:00:00Z`).toLocaleDateString("en-US", {
  month: "long",
  year: "numeric",
  timeZone: "UTC",
});

type AgentFit = "ok" | "tight" | "over";

/** One light for each agent. */
function Fleet({ agents }: { agents: AgentFit[] }) {
  return (
    <span className={styles.fleet} aria-hidden="true">
      {agents.map((fit, i) => (
        <i key={i} data-fit={fit} />
      ))}
    </span>
  );
}

interface VPSComparisonProps {
  workload: WorkloadProfile;
  agentCount: number;
  /** The plan that fits best, if one does. */
  best?: VPSPlan;
}

/**
 * Every listed plan with the visitor's agents on it: which of them have room,
 * which are a tight fit, and which don't fit any more. Approximate prices carry
 * the note on how they were derived, and plans below the RAM recommendation (a
 * provider's largest plan may be) say so.
 *
 * @see bd-w8fx, bd-jspqj
 */
export function VPSComparison({ workload, agentCount, best }: VPSComparisonProps) {
  return (
    <>
      <p className={styles.legend}>
        <span>Each light is one of your agents:</span>
        <span>
          <Fleet agents={["ok"]} /> has room
        </span>
        <span>
          <Fleet agents={["tight"]} /> is a tight fit
        </span>
        <span>
          <Fleet agents={["over"]} /> doesn&apos;t fit
        </span>
      </p>

      <ul className={styles.plans}>
        {PLANS.map(({ provider, plan }) => {
          const { recommendedAgents, safeAgents, status } = evaluatePlan(plan, workload, agentCount);
          const { label, icon: Icon } = PLAN_STATUS_COPY[status];
          const agents = Array.from({ length: agentCount }, (_, i): AgentFit =>
            i < recommendedAgents ? "ok" : i < safeAgents ? "tight" : "over",
          );
          return (
            <li key={plan.name} className={styles.plan} data-best={plan === best || undefined}>
              <div className={styles.name}>
                <TrackedLink href={provider.url} trackingId={`vps-compare-${provider.id}`}>
                  {provider.name}
                  <ArrowUpRight aria-hidden="true" />
                  <span className="sr-only"> (opens in new tab)</span>
                </TrackedLink>
                <h3>{plan.name}</h3>
                {plan === best && <em>Best fit for you</em>}
              </div>

              <p className={styles.price}>
                <b>
                  {plan.priceNote && "~"}${plan.priceUSD}
                </b>{" "}
                a month
              </p>

              <dl className={styles.specs}>
                <div>
                  <dt>RAM</dt>
                  <dd>{plan.ramGB} GB</dd>
                </div>
                <div>
                  <dt>vCPU</dt>
                  <dd>{plan.vCPU}</dd>
                </div>
                <div>
                  <dt>Storage</dt>
                  <dd>{plan.storageGB} GB</dd>
                </div>
              </dl>

              <Fleet agents={agents} />

              <p className={styles.room} data-status={status}>
                <Icon aria-hidden="true" />
                <span>
                  <strong>{label}.</strong> Room for {recommendedAgents}, {safeAgents} at most.
                </span>
              </p>

              <div className={styles.terms}>
                {isBelowRamRecommendation(plan) && (
                  <p data-warning="">
                    {plan.note ?? `Below the ${ACFS_RECOMMENDED_MIN_RAM_GB} GB ACFS recommendation`}.
                  </p>
                )}
                {plan.priceNote && <p>{plan.priceNote.replace(/^approx\.; /, "")}.</p>}
              </div>
            </li>
          );
        })}
      </ul>

      <p>
        I last checked these prices in {LAST_CHECKED}, and they&apos;re approximate. They assume you commit
        for the time shown. Paying month to month costs more, but it&apos;s how I&apos;d start, because you
        can cancel any time. A US data center may cost extra as well. What counts is the price at checkout.
      </p>
    </>
  );
}
