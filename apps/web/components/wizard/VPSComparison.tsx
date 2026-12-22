"use client";

/**
 * VPSComparison: side-by-side provider comparison for the wizard.
 *
 * Shows key specs (RAM, vCPU, storage, price) for recommended and budget
 * plans across providers. A table where eight columns fit, compact ruled rows
 * where they do not. Plans below the ACFS RAM recommendation (a provider's
 * largest plan may be) get a visible "Below N GB target" flag, and approximate
 * prices carry the note explaining how they were derived.
 *
 * @see bd-w8fx, bd-jspqj
 */

import { AlertTriangle, ExternalLink } from "lucide-react";
import { useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import { TrackedLink } from "@/components/tracked-link";
import { INLINE_LINK } from "@/components/wizard/inline";
import { STEP_HEADING } from "@/components/wizard/step-header";
import { cn } from "@/lib/utils";
import {
  ACFS_RECOMMENDED_MIN_RAM_GB,
  isBelowRamRecommendation,
  PRICING_LAST_UPDATED,
  VPS_PROVIDERS,
  type VPSPlan,
  type VPSProvider,
} from "@/lib/vpsProviders";

type PlanTier = "recommended" | "budget";

const TIERS: { id: PlanTier; label: string }[] = [
  { id: "recommended", label: "64 GB" },
  { id: "budget", label: "48 GB" },
];

function formatPrice(plan: VPSPlan): string {
  return `${plan.priceNote ? "~" : ""}$${plan.priceUSD}/mo`;
}

function BelowTarget() {
  return (
    <span className="inline-flex items-center gap-1.5 whitespace-nowrap text-xs font-medium text-amber">
      <AlertTriangle className="size-3.5" aria-hidden="true" />
      Below {ACFS_RECOMMENDED_MIN_RAM_GB} GB target
    </span>
  );
}

function ProviderName({ provider }: { provider: VPSProvider }) {
  return (
    <>
      <span className="font-mono text-base font-bold tracking-tight text-foreground">
        {provider.name}
      </span>
      {provider.isTopPick && (
        <span className="whitespace-nowrap text-xs font-medium text-primary">Top pick</span>
      )}
    </>
  );
}

/** One provider on a narrow screen: name and price first, then the specs. */
function ProviderRow({ provider, tier }: { provider: VPSProvider; tier: PlanTier }) {
  const plan = provider[tier];
  return (
    <li className="py-4">
      <div className="flex items-baseline justify-between gap-3">
        <p className="flex items-baseline gap-2">
          <ProviderName provider={provider} />
        </p>
        <p className="font-mono text-base font-bold text-foreground">{formatPrice(plan)}</p>
      </div>
      <p className="mt-1 text-sm text-foreground">
        {plan.name}: {plan.ramGB} GB RAM, {plan.vCPU} vCPU, {plan.storageGB} GB storage
      </p>
      <div className="mt-1 flex items-center justify-between gap-3">
        <div className="min-w-0 text-sm text-muted-foreground">
          <p>{provider.bestFor}</p>
          <p>Ready in: {provider.activationTime}</p>
          {isBelowRamRecommendation(plan) && <BelowTarget />}
        </div>
        <TrackedLink
          href={provider.url}
          trackingId={`vps-compare-${provider.id}`}
          className={cn(INLINE_LINK, "inline-flex min-h-11 shrink-0 items-center gap-1.5 text-sm")}
        >
          Visit site
          <ExternalLink className="size-3.5" aria-hidden="true" />
          <span className="sr-only">
            {" "}
            of {provider.name} (opens in new tab)
          </span>
        </TrackedLink>
      </div>
    </li>
  );
}

export function VPSComparison() {
  const [tier, setTier] = useState<PlanTier>("recommended");

  return (
    <section className="@container">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3">
        <h2 className={STEP_HEADING}>Quick comparison</h2>
        <div className="flex rounded-lg border border-border" role="group" aria-label="Plan size">
          {TIERS.map(({ id, label }, i) => (
            <button
              key={id}
              type="button"
              onClick={() => setTier(id)}
              aria-pressed={tier === id}
              className={cn(
                "min-h-11 px-4 text-sm font-medium transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                i === 0 ? "rounded-l-[calc(var(--radius)-1px)]" : "rounded-r-[calc(var(--radius)-1px)] border-l border-border",
                tier === id
                  ? "bg-muted text-foreground"
                  : "text-muted-foreground hover:text-foreground",
              )}
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      {/* The table needs about 42rem. The sidebar takes a different share of
          the window at each breakpoint, so this follows the column's own width. */}
      <table className="mt-5 hidden w-full border-collapse text-left text-sm @2xl:table">
        <thead>
          <tr className="border-b border-border font-mono">
            <th scope="col" className="px-4 pb-3 font-bold">
              Provider
            </th>
            <th scope="col" className="px-3 pb-3 font-bold">
              Plan
            </th>
            <th scope="col" className="px-3 pb-3 text-right font-bold">
              RAM
            </th>
            <th scope="col" className="px-3 pb-3 text-right font-bold">
              vCPU
            </th>
            <th scope="col" className="px-3 pb-3 text-right font-bold">
              Storage
            </th>
            <th scope="col" className="px-3 pb-3 text-right font-bold">
              Price
            </th>
            <th scope="col" className="px-3 pb-3 font-bold">
              Ready in
            </th>
            <td />
          </tr>
        </thead>
        <tbody className="divide-y divide-border border-b border-border">
          {VPS_PROVIDERS.map((provider) => {
            const plan = provider[tier];
            return (
              <tr
                key={provider.id}
                className={cn("align-top", provider.isTopPick && "bg-card")}
              >
                <th scope="row" className="px-4 py-4 font-normal">
                  <span className="flex items-baseline gap-2">
                    <ProviderName provider={provider} />
                  </span>
                  <span className="mt-1 block text-muted-foreground">{provider.bestFor}</span>
                </th>
                <td className="px-3 py-4 text-foreground">
                  {/* Plan and price caveats live in the notes under the table;
                      repeating them in the cells squeezed the columns off the
                      page at 1280px. */}
                  <span className="block leading-6">{plan.name}</span>
                  {isBelowRamRecommendation(plan) && <BelowTarget />}
                </td>
                <td className="whitespace-nowrap px-3 py-4 text-right font-mono leading-6 text-foreground">
                  {plan.ramGB} GB
                </td>
                <td className="px-3 py-4 text-right font-mono leading-6 text-foreground">
                  {plan.vCPU}
                </td>
                <td className="whitespace-nowrap px-3 py-4 text-right font-mono leading-6 text-foreground">
                  {plan.storageGB} GB
                </td>
                <td className="whitespace-nowrap px-3 py-4 text-right font-mono font-bold leading-6 text-foreground">
                  {formatPrice(plan)}
                </td>
                <td className="px-3 py-4 leading-6 text-muted-foreground">
                  {provider.activationTime}
                </td>
                <td className="px-3 py-4 text-right leading-6">
                  <TrackedLink
                    href={provider.url}
                    trackingId={`vps-table-${provider.id}`}
                    className={cn(INLINE_LINK, "inline-flex items-center gap-1.5")}
                  >
                    Visit
                    <ExternalLink className="size-3.5" aria-hidden="true" />
                    <span className="sr-only">
                      {" "}
                      {provider.name} (opens in new tab)
                    </span>
                  </TrackedLink>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>

      <ul className="mt-4 divide-y divide-border border-y border-border @2xl:hidden">
        {VPS_PROVIDERS.map((provider) => (
          <ProviderRow key={provider.id} provider={provider} tier={tier} />
        ))}
      </ul>

      <p className="mt-4 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
        Prices are approximate list prices, last verified {PRICING_LAST_UPDATED}: Contabo lists EUR
        (24-month introductory rate) converted to USD; OVH shows a &quot;from&quot; price that
        assumes a 12-month term. Month-to-month billing costs more.
      </p>

      <DetailsSection summary="Notes on these plans and prices" className="mt-4">
        <dl className="space-y-4 text-sm leading-relaxed">
          {VPS_PROVIDERS.map((provider) => {
            const plan = provider[tier];
            return (
              <div key={provider.id}>
                <dt className="font-semibold text-foreground">
                  {provider.name} {plan.name}
                </dt>
                <dd className="mt-1 space-y-1 text-muted-foreground">
                  {plan.note && <p>{plan.note}.</p>}
                  {plan.priceNote && <p>Price: {plan.priceNote}.</p>}
                  {provider.note && <p>{provider.note}</p>}
                </dd>
              </div>
            );
          })}
        </dl>
      </DetailsSection>
    </section>
  );
}
