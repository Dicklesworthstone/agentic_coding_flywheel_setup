"use client";

import { AlertTriangle, Check, ChevronDown, ExternalLink } from "lucide-react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { AlertCard, DetailsSection } from "@/components/alert-card";
import { Jargon } from "@/components/jargon";
import {
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { TrackedLink } from "@/components/tracked-link";
import { Button } from "@/components/ui/button";
import { Code, INLINE_LINK } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader } from "@/components/wizard/step-header";
import { VPSComparison } from "@/components/wizard/VPSComparison";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import {
  EXISTING_VPS,
  getCreateVPSChecklist,
  setCreateVPSChecklist,
  useVPSReadinessSelection,
  type VPSReadinessSelection,
} from "@/lib/userPreferences";
import { cn, withCurrentSearch } from "@/lib/utils";
import {
  ACFS_RECOMMENDED_MIN_RAM_GB,
  ACFS_RECOMMENDED_UBUNTU,
  calculateRequiredSpecs,
  describePlan,
  evaluateProviderPlans,
  isBelowRamRecommendation,
  type PlanStatus,
  VPS_PROVIDERS,
  VPS_TOP_PICK,
  VPS_UBUNTU_IMAGE_OPTIONS,
  VPS_WORKLOAD_PROFILES,
  type VPSPlan,
  type VPSReadinessStatus,
  validateVPSReadiness,
} from "@/lib/vpsProviders";
import {
  getCompletedSteps,
  markStepComplete,
  setCompletedSteps,
  useWizardForwardNav,
} from "@/lib/wizardSteps";

interface ProviderInfo {
  id: string;
  name: string;
  tagline: string;
  url: string;
  pros: string[];
  recommended?: string;
}

interface ProviderProse {
  tagline: string;
  leadPros: string[];
  trailingPros: string[];
  recommendedReason: string;
}

// Hand-written selling points per provider. Plan names, specs, and prices come
// from VPS_PROVIDERS so this page cannot drift from the data table.
const PROVIDER_PROSE: Partial<Record<string, ProviderProse>> = {
  contabo: {
    tagline: "Best value for high specs",
    leadPros: ["Best specs-to-price ratio on the market"],
    trailingPros: [
      "Listed in EUR (24-month introductory rate); the USD figures here are approximate conversions",
      "Month-to-month terms are available; longer terms are cheaper",
    ],
    recommendedReason: "our top pick for serious multi-agent work",
  },
  ovh: {
    tagline: "Polished panel, fast activation, but small plans only",
    leadPros: ["Great EU and US data centers with anti-DDoS included"],
    trailingPros: [
      'Listed prices are OVH\'s "from" price with a 12-month term; month-to-month costs more',
    ],
    recommendedReason: `the largest VPS OVH sells, below the ${ACFS_RECOMMENDED_MIN_RAM_GB}GB ACFS target; fine for a small swarm, otherwise pick Contabo`,
  },
};

function planLine(plan: VPSPlan): string {
  return plan.note ? `${describePlan(plan)}. ${plan.note}` : describePlan(plan);
}

const PROVIDERS: ProviderInfo[] = VPS_PROVIDERS.map((provider) => {
  const prose = PROVIDER_PROSE[provider.id];
  return {
    id: provider.id,
    name: provider.name,
    tagline: prose?.tagline ?? provider.tagline,
    url: provider.url,
    pros: [
      ...(prose?.leadPros ?? []),
      planLine(provider.recommended),
      planLine(provider.budget),
      ...(prose?.trailingPros ?? []),
    ],
    recommended: `${describePlan(provider.recommended)}: ${prose?.recommendedReason ?? "best available plan"}`,
  };
});

const CONTABO = VPS_PROVIDERS.find((provider) => provider.id === "contabo") ?? VPS_TOP_PICK;
const OVH = VPS_PROVIDERS.find((provider) => provider.id === "ovh") ?? VPS_TOP_PICK;
const VPS_MONTHLY_USD = VPS_TOP_PICK.recommended.priceUSD;
const VPS_BUDGET_MONTHLY_USD = VPS_TOP_PICK.budget.priceUSD;
const VPS_UPGRADE_DELTA_USD = VPS_MONTHLY_USD - VPS_BUDGET_MONTHLY_USD;

type ScreenshotSpec = {
  file: string;
  alt: string;
  caption: string;
};

// Screenshots ship with the site (research_screenshots/ is gitignored, so
// raw.githubusercontent.com URLs 404, issue #363).
const SCREENSHOT_BASE = "/screenshots";

function screenshotUrl(file: string): string {
  return `${SCREENSHOT_BASE}/${file}`;
}

function ScreenshotFigure({ file, alt, caption }: ScreenshotSpec) {
  const src = screenshotUrl(file);
  return (
    <figure className="mt-4 space-y-2">
      <a
        href={src}
        target="_blank"
        rel="noopener noreferrer"
        className="block overflow-hidden rounded-lg border border-border transition-colors hover:border-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
      >
        <Image
          src={src}
          alt={alt}
          width={1440}
          height={1000}
          unoptimized
          loading="lazy"
          sizes="(min-width: 1024px) 640px, 100vw"
          className="h-auto w-full"
        />
      </a>
      <figcaption className="text-sm text-muted-foreground">
        {caption} <span className="sr-only">(opens full size in a new tab)</span>
      </figcaption>
    </figure>
  );
}

interface ProviderRowProps {
  provider: ProviderInfo;
  isExpanded: boolean;
  onToggle: () => void;
}

function ProviderRow({ provider, isExpanded, onToggle }: ProviderRowProps) {
  return (
    <div>
      <h3>
        <button
          type="button"
          onClick={onToggle}
          aria-expanded={isExpanded}
          className="group flex w-full items-center justify-between gap-4 rounded-sm py-4 text-left focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
        >
          <span className="min-w-0">
            <span className="block font-mono text-base font-bold tracking-tight text-foreground group-hover:text-primary">
              {provider.name}
            </span>
            <span className="mt-0.5 block text-sm font-normal text-muted-foreground">
              {provider.tagline}
            </span>
          </span>
          <ChevronDown
            className={cn(
              "size-4 shrink-0 text-muted-foreground transition-transform duration-200",
              isExpanded && "rotate-180",
            )}
            aria-hidden="true"
          />
        </button>
      </h3>

      {isExpanded && (
        <div className="max-w-[68ch] space-y-4 pb-6 text-sm leading-relaxed">
          <ul className="list-disc space-y-1.5 pl-5 text-muted-foreground">
            {provider.pros.map((pro) => (
              <li key={pro}>{pro}</li>
            ))}
          </ul>

          {provider.recommended && (
            <p className="text-muted-foreground">
              <strong className="text-foreground">Recommended plan:</strong> {provider.recommended}
            </p>
          )}

          <Button asChild variant="outline" disableMotion>
            <TrackedLink href={provider.url} trackingId={`vps-provider-${provider.id}`}>
              Go to {provider.name}
              <ExternalLink className="size-4" aria-hidden="true" />
              <span className="sr-only"> (opens in new tab)</span>
            </TrackedLink>
          </Button>
        </div>
      )}
    </div>
  );
}

const SPEC_CHECKLIST = [
  { label: "OS", value: `Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS (fresh image recommended)` },
  { label: "CPU", value: "12-16 vCPU" },
  { label: "RAM", value: "64GB recommended (48GB workable, 32GB minimum)" },
  { label: "Storage", value: "250GB+ NVMe SSD" },
  {
    label: "Price",
    value: `~$${VPS_MONTHLY_USD}/month for 64GB (approximate; see the comparison table)`,
  },
];

const AGENT_COUNT_PRESETS = [5, 10, 15, 25, 50];
const DEFAULT_VPS_READINESS_SELECTION: VPSReadinessSelection = {
  providerId: VPS_PROVIDERS[0].id,
  planName: VPS_PROVIDERS[0].recommended.name,
  ubuntuVersion: ACFS_RECOMMENDED_UBUNTU,
  region: VPS_PROVIDERS[0].regionOptions[0].id,
  targetAgents: 10,
  workloadId: "standard",
};
const COMFORTABLE_STATUSES = new Set<PlanStatus>(["pass"]);
const PLAN_STATUS_COPY: Record<PlanStatus, { label: string; className: string }> = {
  pass: { label: "Comfortable", className: "text-green" },
  warn: { label: "Tight", className: "text-amber" },
  fail: { label: "Undersized", className: "text-destructive" },
};

const READINESS_STATUS_COPY: Record<VPSReadinessStatus, { label: string; className: string }> = {
  supported: { label: "Supported", className: "text-green" },
  borderline: { label: "Borderline", className: "text-amber" },
  unsupported: { label: "Unsupported", className: "text-destructive" },
  unknown: { label: "Unknown", className: "text-muted-foreground" },
};

function statusCopy(status: PlanStatus): { label: string; className: string } {
  return PLAN_STATUS_COPY[status];
}

function isComfortableStatus(status: PlanStatus | undefined): boolean {
  return status !== undefined && COMFORTABLE_STATUSES.has(status);
}

function readinessCopy(status: VPSReadinessStatus): { label: string; className: string } {
  return READINESS_STATUS_COPY[status];
}

const SMALL_HEADING = "font-mono text-base font-bold tracking-tight text-foreground";
const CHOICE_FOCUS =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background";

/** Label above a native select. The select keeps its own aria-label. */
function SelectField({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label className="block min-w-0 space-y-1.5 text-sm">
      <span className="block font-medium text-foreground">{label}</span>
      {children}
    </label>
  );
}

const SELECT_CLASS =
  "h-11 w-full min-w-0 rounded-lg border border-border bg-background px-3 text-base text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:text-sm";

function CapacityPlanner() {
  const [savedVPSReadinessSelection, setVPSReadinessSelection, vpsReadinessSelectionLoaded] =
    useVPSReadinessSelection("purchase");
  const plannerSelection = savedVPSReadinessSelection ?? DEFAULT_VPS_READINESS_SELECTION;
  const hasLocalPlannerInteraction = useRef(false);
  const hasHydratedPlannerSelection = useRef(false);
  const {
    providerId: readinessProviderId,
    planName: readinessPlanName,
    ubuntuVersion,
    region: readinessRegion,
    targetAgents: agentCount,
    workloadId,
  } = plannerSelection;
  const workload =
    VPS_WORKLOAD_PROFILES.find((profile) => profile.id === workloadId) ?? VPS_WORKLOAD_PROFILES[1];
  const minimumSpecs = calculateRequiredSpecs(agentCount, workload, false);
  const recommendedSpecs = calculateRequiredSpecs(agentCount, workload, true);
  const evaluatedPlans = evaluateProviderPlans(workload, agentCount);
  const comfortablePlan = evaluatedPlans.find((entry) => entry.status === "pass");
  const safePlan = evaluatedPlans.find((entry) => entry.status === "warn");
  const bestListedPlan = comfortablePlan ?? safePlan;
  const readinessProvider = VPS_PROVIDERS.find((provider) => provider.id === readinessProviderId);
  const readinessPlans = readinessProvider
    ? [readinessProvider.recommended, readinessProvider.budget]
    : [];
  const readinessRegions = readinessProvider?.regionOptions ?? [];
  const readiness = validateVPSReadiness({
    providerId: readinessProviderId,
    planName: readinessPlanName,
    ubuntuVersion,
    region: readinessRegion,
    targetAgents: agentCount,
    workloadId,
  });
  const readinessStatusCopy = readinessCopy(readiness.status);

  useEffect(() => {
    if (!vpsReadinessSelectionLoaded) return;
    if (!hasHydratedPlannerSelection.current) {
      hasHydratedPlannerSelection.current = true;
      if (hasLocalPlannerInteraction.current) return;
      const hydratedSelection = savedVPSReadinessSelection ?? DEFAULT_VPS_READINESS_SELECTION;
      // Persist canonical labels without replacing unknown or unsafe host facts
      // with recommendations. Existing hosts still need an explicit OS upgrade.
      void setVPSReadinessSelection(hydratedSelection);
      return;
    }
  }, [savedVPSReadinessSelection, setVPSReadinessSelection, vpsReadinessSelectionLoaded]);

  const updatePlannerSelection = (selection: VPSReadinessSelection) => {
    hasLocalPlannerInteraction.current = true;
    void setVPSReadinessSelection(selection);
  };

  const handleReadinessProviderChange = (providerId: string) => {
    const provider = VPS_PROVIDERS.find((entry) => entry.id === providerId);
    updatePlannerSelection({
      ...plannerSelection,
      providerId,
      planName: provider?.recommended.name ?? "custom plan",
      region: provider?.regionOptions[0]?.id ?? "not-listed",
    });
  };

  return (
    <section data-testid="vps-plan-calculator" className="space-y-8">
      <div>
        <h2 className={STEP_HEADING}>Plan calculator</h2>
        <p className="mt-2 max-w-[62ch] text-muted-foreground">
          Optional. Use it if you want to size the server for a certain number of agents. It uses
          the same conservative model as <Code>acfs capacity</Code>: reserve host headroom, then
          size RAM, CPU, and disk per active agent.
        </p>
      </div>

      <div className="grid gap-8 lg:grid-cols-2">
        <div className="min-w-0 space-y-6">
          <div>
            <div className="flex items-baseline justify-between gap-3">
              <label htmlFor="agent-count" className="text-sm font-medium text-foreground">
                Target agent count
              </label>
              <span className="font-mono text-xl font-bold text-foreground">{agentCount}</span>
            </div>
            <input
              id="agent-count"
              type="range"
              min={5}
              max={50}
              step={5}
              value={agentCount}
              onChange={(event) =>
                updatePlannerSelection({
                  ...plannerSelection,
                  targetAgents: Number(event.target.value),
                })
              }
              className="h-11 w-full cursor-pointer accent-primary"
              aria-label="Target agent count"
            />
            <div className="grid grid-cols-5 gap-2" role="group" aria-label="Agent count presets">
              {AGENT_COUNT_PRESETS.map((count) => (
                <button
                  key={count}
                  type="button"
                  aria-pressed={agentCount === count}
                  onClick={() =>
                    updatePlannerSelection({
                      ...plannerSelection,
                      targetAgents: count,
                    })
                  }
                  className={cn(
                    "min-h-11 rounded-lg border font-mono text-sm font-medium transition-colors",
                    CHOICE_FOCUS,
                    agentCount === count
                      ? "border-primary bg-primary/5 text-primary"
                      : "border-border text-muted-foreground hover:border-muted-foreground hover:text-foreground",
                  )}
                >
                  {count}
                </button>
              ))}
            </div>
          </div>

          <div>
            <p className="text-sm font-medium text-foreground">Workload intensity</p>
            <div className="mt-2 grid gap-2" role="group" aria-label="Workload intensity">
              {VPS_WORKLOAD_PROFILES.map((profile) => (
                <button
                  key={profile.id}
                  type="button"
                  aria-pressed={workloadId === profile.id}
                  onClick={() =>
                    updatePlannerSelection({
                      ...plannerSelection,
                      workloadId: profile.id,
                    })
                  }
                  className={cn(
                    "rounded-lg border px-4 py-3 text-left transition-colors",
                    CHOICE_FOCUS,
                    workloadId === profile.id
                      ? "border-primary/50 bg-primary/5"
                      : "border-border hover:border-muted-foreground",
                  )}
                >
                  <span className="flex items-baseline justify-between gap-3">
                    <span
                      className={cn(
                        "font-medium",
                        workloadId === profile.id ? "text-primary" : "text-foreground",
                      )}
                    >
                      {profile.label}
                    </span>
                    <span className="font-mono text-xs text-muted-foreground">
                      {profile.ramPerAgentGB}GB / {profile.cpuPerAgent} vCPU
                    </span>
                  </span>
                  <span className="mt-0.5 block text-sm text-muted-foreground">
                    {profile.summary}
                  </span>
                </button>
              ))}
            </div>
          </div>
        </div>

        <div data-testid="vps-calculator-summary" className="min-w-0">
          <dl>
            <dt className="text-sm font-medium text-foreground">Recommended host</dt>
            <dd className="mt-1">
              <p className="font-mono text-2xl font-bold tracking-[-0.03em] text-foreground">
                {recommendedSpecs.ramGB} GB RAM / {recommendedSpecs.vCPU} vCPU
              </p>
              <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
                With {recommendedSpecs.storageGB} GB NVMe. Keeps the target inside the 70% comfort
                band used by the capacity model.
              </p>
            </dd>
            <dt className="mt-5 text-sm font-medium text-foreground">Minimum host</dt>
            <dd className="mt-1">
              <p className="font-mono text-base font-bold text-foreground">
                {minimumSpecs.ramGB} GB RAM / {minimumSpecs.vCPU} vCPU
              </p>
              <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
                Enough to try {agentCount} {workload.label.toLowerCase()} agents with little spare
                room.
              </p>
            </dd>
          </dl>

          <div className="mt-6 flex gap-3 border-t border-border pt-5" aria-live="polite">
            {isComfortableStatus(bestListedPlan?.status) ? (
              <Check className="mt-0.5 size-5 shrink-0 text-green" aria-hidden="true" />
            ) : (
              <AlertTriangle
                className={cn(
                  "mt-0.5 size-5 shrink-0",
                  bestListedPlan ? statusCopy(bestListedPlan.status).className : "text-destructive",
                )}
                aria-hidden="true"
              />
            )}
            <div className="min-w-0">
              <p className="font-semibold text-foreground">
                {bestListedPlan
                  ? `${bestListedPlan.providerName} ${bestListedPlan.plan.name} is the closest listed fit`
                  : "The listed 48/64 GB VPS plans are undersized for this target"}
              </p>
              <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
                {bestListedPlan
                  ? `It supports about ${bestListedPlan.recommendedAgents} comfortable / ${bestListedPlan.safeAgents} safe ${workload.label.toLowerCase()} agents at roughly $${bestListedPlan.plan.priceUSD}/month.`
                  : "Split the swarm across multiple hosts or choose a larger VPS/dedicated server before launching this many agents."}
              </p>
            </div>
          </div>
        </div>
      </div>

      <DetailsSection summary="How each listed plan holds up">
        <p className="text-sm text-muted-foreground">
          Agent numbers are comfortable / safe for the workload you picked.
        </p>
        <ul className="mt-2 divide-y divide-border">
          {evaluatedPlans.map((entry) => {
            const copy = statusCopy(entry.status);
            return (
              <li
                key={`${entry.providerName}-${entry.plan.name}`}
                className="flex items-baseline justify-between gap-4 py-3 text-sm"
              >
                <div className="min-w-0">
                  <p className="font-medium text-foreground">
                    {entry.providerName} {entry.plan.name}
                  </p>
                  <p className="mt-0.5 text-muted-foreground">
                    {entry.plan.ramGB} GB RAM, {entry.plan.vCPU} vCPU, ${entry.plan.priceUSD}/mo
                    approx.
                    {isBelowRamRecommendation(entry.plan) && (
                      <span className="text-amber">
                        {" "}
                        Below the {ACFS_RECOMMENDED_MIN_RAM_GB} GB recommendation.
                      </span>
                    )}
                  </p>
                </div>
                <div className="shrink-0 text-right">
                  <p className={cn("font-medium", copy.className)}>{copy.label}</p>
                  <p className="mt-0.5 font-mono text-muted-foreground">
                    {entry.recommendedAgents}/{entry.safeAgents}
                    <span className="sr-only"> agents, comfortable and safe</span>
                  </p>
                </div>
              </li>
            );
          })}
        </ul>
      </DetailsSection>

      <div data-testid="provider-readiness-check" className="space-y-5">
        <div>
          <h3 className={SMALL_HEADING}>Provider readiness check</h3>
          <p className="mt-1 max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
            Checks the plan, Ubuntu image, region, and target agent count before you pay. It is
            advice, not a purchase.
          </p>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          <SelectField label="Provider">
            <select
              aria-label="Provider"
              value={readinessProviderId}
              onChange={(event) => handleReadinessProviderChange(event.target.value)}
              className={SELECT_CLASS}
            >
              {VPS_PROVIDERS.map((provider) => (
                <option key={provider.id} value={provider.id}>
                  {provider.name}
                </option>
              ))}
              <option value="other">Other provider</option>
            </select>
          </SelectField>

          <SelectField label="Plan">
            <select
              aria-label="Plan"
              value={readinessPlanName}
              onChange={(event) =>
                updatePlannerSelection({
                  ...plannerSelection,
                  planName: event.target.value,
                })
              }
              className={SELECT_CLASS}
            >
              {readinessPlans.map((plan) => (
                <option key={plan.name} value={plan.name}>
                  {plan.name}
                </option>
              ))}
              <option value="custom plan">Plan not listed (verify specs)</option>
            </select>
          </SelectField>

          <SelectField label="Ubuntu image">
            <select
              aria-label="Ubuntu image"
              value={ubuntuVersion}
              onChange={(event) =>
                updatePlannerSelection({
                  ...plannerSelection,
                  ubuntuVersion: event.target.value,
                })
              }
              className={SELECT_CLASS}
            >
              {!VPS_UBUNTU_IMAGE_OPTIONS.some((version) => version === ubuntuVersion) &&
                ubuntuVersion !== "unknown" && (
                  <option value={ubuntuVersion} disabled>
                    Ubuntu {ubuntuVersion}, unsupported saved image
                  </option>
                )}
              {VPS_UBUNTU_IMAGE_OPTIONS.map((version) => (
                <option key={version} value={version}>
                  Ubuntu {version} LTS
                  {version === ACFS_RECOMMENDED_UBUNTU
                    ? " (recommended)"
                    : " (upgrade review required)"}
                </option>
              ))}
              <option value="unknown">Image unknown (verify before installing)</option>
            </select>
          </SelectField>

          <SelectField label="Region">
            <select
              aria-label="Region"
              value={readinessRegion}
              onChange={(event) =>
                updatePlannerSelection({
                  ...plannerSelection,
                  region: event.target.value,
                })
              }
              className={SELECT_CLASS}
            >
              {readinessRegions.map((region) => (
                <option key={region.id} value={region.id}>
                  {region.label}
                </option>
              ))}
              <option value="not-listed">Not listed (verify region)</option>
            </select>
          </SelectField>
        </div>

        <div>
          <div className="border-t border-border pt-4">
            <p className="font-semibold text-foreground">
              <span className={readinessStatusCopy.className}>{readinessStatusCopy.label}.</span>{" "}
              {readiness.summary}
            </p>
            <p className="mt-1 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
              Verify these choices in the provider console before checkout. Changing a selection here
              does not upgrade an existing server. Unsupported images and unresolved OS checks
              withhold executable installer commands from provisioning packets.
            </p>
          </div>

          <dl className="mt-4 divide-y divide-border border-y border-border text-sm">
            {readiness.checks.map((check) => {
              const copy = readinessCopy(check.status);
              return (
                <div
                  key={check.id}
                  className="grid grid-cols-[minmax(0,1fr)_auto] gap-x-4 gap-y-0.5 py-3 sm:grid-cols-[9rem_minmax(0,1fr)_auto]"
                >
                  <dt className="font-medium text-foreground">{check.label}</dt>
                  <dd className="leading-relaxed text-muted-foreground max-sm:order-last max-sm:col-span-2">
                    {check.message}
                  </dd>
                  <dd className={cn("text-right font-medium", copy.className)}>{copy.label}</dd>
                </div>
              );
            })}
          </dl>
        </div>
      </div>
    </section>
  );
}

export default function RentVPSPage() {
  const router = useRouter();
  const [expandedProvider, setExpandedProvider] = useState<string | null>(null);
  const [isNavigating, setIsNavigating] = useState(false);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "rent_vps",
    stepNumber: 4,
    stepTitle: "Rent a VPS",
  });

  const handleToggleProvider = useCallback((providerId: string) => {
    setExpandedProvider((prev) => (prev === providerId ? null : providerId));
  }, []);

  const continueWithServer = useCallback(
    (existing: boolean) => {
      if (existing !== getCreateVPSChecklist().includes(EXISTING_VPS)) {
        setCreateVPSChecklist(existing ? [EXISTING_VPS] : []);
        setCompletedSteps(getCompletedSteps().filter((step) => step < 5));
      }
      markComplete({ expanded_provider: expandedProvider });
      markStepComplete(4);
      setIsNavigating(true);
      router.push(withCurrentSearch("/wizard/create-vps"));
    },
    [router, markComplete, expandedProvider],
  );
  const handleContinue = useCallback(() => continueWithServer(false), [continueWithServer]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating,
    loading: isNavigating,
    label: "I rented a VPS",
  });

  return (
    <div className="space-y-12">
      <div className="space-y-5">
        <StepHeader
          step={4}
          time="about 10 minutes"
          lead={
            <>
              A <Jargon term="vps">VPS</Jargon> is a server you rent by the month. Your{" "}
              <Jargon term="ai-agents">coding agents</Jargon> will live on it and keep working when
              your laptop is closed.
            </>
          }
        >
          Rent a VPS
        </StepHeader>

        <Button
          type="button"
          variant="outline"
          disabled={isNavigating}
          onClick={() => continueWithServer(true)}
          disableMotion
        >
          Use a VPS I already have
        </Button>
      </div>

      <VPSComparison />

      {/* Spec checklist */}
      <section>
        <h2 className={STEP_HEADING}>What to choose</h2>
        <dl className="mt-4 divide-y divide-border border-y border-border text-sm">
          {SPEC_CHECKLIST.map((spec) => (
            <div key={spec.label} className="grid grid-cols-[5.5rem_minmax(0,1fr)] gap-4 py-3">
              <dt className="font-medium text-muted-foreground">{spec.label}</dt>
              <dd className="text-foreground">{spec.value}</dd>
            </div>
          ))}
        </dl>
        <p className="mt-4 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
          Using a different provider? Any provider with an <Jargon term="ubuntu">Ubuntu</Jargon>{" "}
          <Jargon term="vps">VPS</Jargon>, <Jargon term="ssh">SSH</Jargon> access, and a first-login
          root password or root console works. Choose password authentication when it is offered;
          ACFS sets up your SSH key after the first install.
        </p>
      </section>

      {/* Credit card and verification warning */}
      <AlertCard variant="warning" title="Before you sign up">
        <ul className="space-y-2">
          <li>
            <strong>Credit card required.</strong> Both providers require a valid credit card for
            signup. Prepaid cards may not work.
          </li>
          <li>
            <strong>Email verification.</strong> If you don&apos;t see the verification email, check
            your spam folder.
          </li>
          <li>
            <strong>Identity checks.</strong> Some providers (especially Contabo) may ask new
            accounts for more identification. This usually takes a few minutes but can occasionally
            take up to 24 hours.
          </li>
        </ul>
      </AlertCard>

      {/* Providers */}
      <section id="recommended-providers" className="scroll-mt-24">
        <h2 className={STEP_HEADING}>Recommended providers</h2>
        <div className="mt-4 divide-y divide-border border-y border-border">
          {PROVIDERS.map((provider) => (
            <ProviderRow
              key={provider.id}
              provider={provider}
              isExpanded={expandedProvider === provider.id}
              onToggle={() => handleToggleProvider(provider.id)}
            />
          ))}
        </div>

        <p className="mt-5 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
          <strong className="text-foreground">No affiliate deals.</strong> I&apos;m Jeffrey Emanuel,
          and I have zero financial relationship with Contabo, OVH, or any cloud provider: no
          affiliate links, no kickbacks, no sponsored content. I recommend these because I use them
          myself. They offer machines with 48GB+ RAM at a fraction of what AWS, GCP, or Azure
          charge. On those big providers, equivalent specs would cost 3-5× more.
        </p>
      </section>

      <CapacityPlanner />

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-10">
          <GuideExplain term="a VPS (virtual private server)">
            <p>
              A server in a data center that runs 24/7, even when your laptop is closed. You get
              root access and full control.
            </p>
            <p className="mt-3">
              <strong>Why do you need one?</strong> AI coding assistants work best on a server
              that&apos;s always on. Running them on your laptop would drain your battery and slow
              everything down. With a VPS, they can work even when you&apos;re asleep.
            </p>
          </GuideExplain>

          <GuideSection title="Which provider should I choose?">
            <ul className="list-disc space-y-3 pl-5">
              <li>
                <strong>Contabo</strong> is the top recommendation, with the best specs for the
                price. {describePlan(CONTABO.recommended)} is the top pick;{" "}
                {describePlan(CONTABO.budget)} for a budget. The interface is basic but functional.
                It usually activates within minutes (occasionally up to ~1 hour).
              </li>
              <li>
                <strong>OVH</strong> has a polished interface and fast activation, but its VPS range
                now tops out at {describePlan(OVH.recommended)}, below the{" "}
                {ACFS_RECOMMENDED_MIN_RAM_GB}GB ACFS target. Fine for a small swarm of ~4-6 standard
                agents; otherwise pick Contabo.
              </li>
            </ul>
            <p className="mt-4">
              <strong>About pricing:</strong> USD prices on this page are approximate. Contabo lists
              EUR prices (its 24-month introductory rate, incl. VAT) and OVH shows a
              &quot;from&quot; price that assumes a 12-month term, so month-to-month billing costs
              more. Starting monthly is still the better choice, because you can cancel anytime. US
              datacenters may add a location fee; the checkout page shows the final price.
            </p>
          </GuideSection>

          <GuideSection title="Signing up, step by step (Contabo)">
            <div className="space-y-6">
              <GuideStep number={1} title="Go to Contabo's website">
                Use the Visit link in the comparison above, or go to{" "}
                <TrackedLink
                  href="https://contabo.com/en-us/vps/"
                  trackingId="contabo-guide-link"
                  className={INLINE_LINK}
                >
                  contabo.com/en-us/vps
                  <span className="sr-only"> (opens in new tab)</span>
                </TrackedLink>
                .
                <ScreenshotFigure
                  file="contabo_us_01_main.png"
                  alt="Contabo VPS page showing plan tiles and pricing"
                  caption="Contabo VPS page (US). You’ll pick a plan from here."
                />
              </GuideStep>

              <GuideStep number={2} title="Choose a plan with enough resources">
                Look for a plan with <strong>12+ vCPU</strong> and <strong>48GB+ RAM</strong> (32GB
                absolute minimum). Fast SSD storage is standard on the recommended plans. Click
                &quot;Configure&quot; or &quot;Order&quot;.
                <ScreenshotFigure
                  file="contabo_us_02_plans.png"
                  alt="Contabo plans list highlighting Cloud VPS options (older screenshot; plan names may differ)"
                  caption={`Plans list. Pick ${CONTABO.recommended.name} (${CONTABO.recommended.ramGB}GB) or ${CONTABO.budget.name} (${CONTABO.budget.ramGB}GB). Older screenshot; plan names may differ.`}
                />
              </GuideStep>

              <GuideStep number={3} title="Configure your VPS">
                <ul className="list-disc space-y-1 pl-5">
                  <li>
                    <strong>Region:</strong> choose the closest to you (US or EU)
                  </li>
                  <li>
                    <strong>Storage:</strong> keep the default NVMe option
                  </li>
                  <li>
                    <strong>Image:</strong> select Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS
                  </li>
                </ul>
                <p className="mt-3">
                  Confirm this image is available in your selected region. Ubuntu 22.04 or 24.04
                  also works: the wizard&apos;s install command opts into an in-place upgrade to{" "}
                  {ACFS_RECOMMENDED_UBUNTU} (
                  <Code>--target-ubuntu={ACFS_RECOMMENDED_UBUNTU}</Code>), which adds 30–60 minutes
                  and a reboot per hop.
                </p>
                <ScreenshotFigure
                  file="contabo_us_03_order_page.png"
                  alt="Contabo order/configure page with region and image selections"
                  caption="Configure page. Choose the region and Ubuntu image, then continue to checkout."
                />
              </GuideStep>

              <GuideStep number={4} title="Create an account">
                Click &quot;Sign up&quot; or &quot;Register&quot;. You&apos;ll need:
                <ul className="mt-2 list-disc space-y-1 pl-5">
                  <li>An email address</li>
                  <li>A strong password</li>
                  <li>Your name and address</li>
                </ul>
              </GuideStep>

              <GuideStep number={5} title="Add a payment method">
                Contabo accepts credit cards and PayPal. You&apos;ll be charged for the first month
                upfront. Monthly billing is fine to start; you can switch to annual billing later
                for a small discount.
              </GuideStep>

              <GuideStep number={6} title="Complete the order">
                Review your order and complete checkout. Contabo activates servers quickly, usually
                within minutes (occasionally up to ~1 hour).
              </GuideStep>
            </div>
          </GuideSection>

          <GuideSection title="Signing up, step by step (OVH)">
            <div className="space-y-6">
              <GuideStep number={1} title="Go to OVH's VPS page">
                Use the Visit link in the comparison above, or go to{" "}
                <TrackedLink
                  href="https://us.ovhcloud.com/vps/"
                  trackingId="ovh-guide-link"
                  className={INLINE_LINK}
                >
                  us.ovhcloud.com/vps
                  <span className="sr-only"> (opens in new tab)</span>
                </TrackedLink>
                .
                <ScreenshotFigure
                  file="ovh_us_01_main.png"
                  alt="OVH VPS page showing plan tiers and call-to-action buttons"
                  caption="OVH VPS page (US). Pick a VPS tier to start ordering."
                />
              </GuideStep>

              <GuideStep
                number={2}
                title={`Choose ${OVH.recommended.name} (${OVH.recommended.ramGB}GB, the largest OVH sells)`}
              >
                OVH&apos;s current VPS range tops out below the {ACFS_RECOMMENDED_MIN_RAM_GB}GB ACFS
                target:
                <ul className="mt-2 list-disc space-y-1 pl-5">
                  <li>
                    <strong>{OVH.recommended.name}:</strong> {OVH.recommended.ramGB}GB RAM,{" "}
                    {OVH.recommended.vCPU} vCore (~${OVH.recommended.priceUSD}/month). Enough for a
                    small swarm of ~4-6 standard agents.
                  </li>
                  <li>
                    <strong>{OVH.budget.name}:</strong> {OVH.budget.ramGB}GB RAM (~$
                    {OVH.budget.priceUSD}/month). Only for trying ACFS with 1-2 agents.
                  </li>
                </ul>
                <p className="mt-3">
                  If you want the 48-64GB host this guide recommends, use Contabo instead. Otherwise
                  click &quot;Order&quot; to continue.
                </p>
                <ScreenshotFigure
                  file="ovh_us_02_plans.png"
                  alt="OVH plans list (older screenshot; the current lineup is VPS-1 to VPS-4)"
                  caption={`Plans list. Select ${OVH.recommended.name}, then click Order. Older screenshot; the current lineup ends at ${OVH.recommended.name}.`}
                />
              </GuideStep>

              <GuideStep number={3} title="Configure your order">
                During configuration, look for:
                <ul className="mt-2 list-disc space-y-1 pl-5">
                  <li>
                    <strong>Image/OS:</strong> Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS
                  </li>
                  <li>
                    <strong>Region:</strong> closest to you (US-East/US-West/EU)
                  </li>
                  <li>
                    <strong>Authentication:</strong> password (skip SSH keys for now)
                  </li>
                </ul>
                <ScreenshotFigure
                  file="ovh_us_03_order.png"
                  alt="OVH order/configuration flow showing OS and region selections"
                  caption="Order flow. Pick Ubuntu and a region, then continue to checkout."
                />
                <p className="mt-3">
                  Confirm this image is available before paying. Ubuntu 22.04 or 24.04 also works
                  (the wizard&apos;s install command upgrades it in place to{" "}
                  {ACFS_RECOMMENDED_UBUNTU}, adding 30–60 minutes and a reboot per hop); an
                  arbitrary newer version is not automatically a reviewed ACFS image.
                </p>
              </GuideStep>

              <GuideStep number={4} title="Create an account and pay">
                OVH will prompt you to create an account and add a payment method. Once the order
                completes, activation is usually instant.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideSection title="What the specs mean">
            <ul className="list-disc space-y-3 pl-5">
              <li>
                <strong>vCPU (12+):</strong> the &quot;brain&quot; of the computer. More is faster.
                12 vCPU is comfortable for multi-agent work, 16 is great.
              </li>
              <li>
                <strong>RAM (48–64 GB):</strong> short-term memory. This is what lets you run
                several AI agents at once. 32GB is the absolute minimum; 48GB+ is recommended.
              </li>
              <li>
                <strong>Storage (250GB+ NVMe):</strong> long-term storage for files, databases, and
                AI model caches. NVMe is fast. 250GB is a good starting point.
              </li>
              <li>
                <strong>Ubuntu:</strong> the operating system on the server. It&apos;s like Windows
                or macOS, but for servers. It&apos;s free and widely used.
              </li>
            </ul>
          </GuideSection>

          <GuideSection title="Why 64GB RAM?">
            <p>
              Each AI coding agent (like Claude Code) uses about 2GB of RAM when running. You want
              enough room for 10-16 standard agents on one host, plus your development tools and
              databases.
            </p>
            <ul className="mt-3 list-disc space-y-2 pl-5">
              <li>
                <strong>32GB RAM:</strong> absolute minimum. Can run 5-8 agents. Not recommended.
              </li>
              <li>
                <strong>48GB RAM:</strong> workable but tight. Runs 10+ agents. (~$
                {VPS_BUDGET_MONTHLY_USD}/month)
              </li>
              <li>
                <strong>64GB RAM:</strong> get this one. Runs 10-16 standard agents, or around 20
                light agents, with headroom. (~${VPS_MONTHLY_USD}/month)
              </li>
            </ul>
            <p className="mt-3">
              You&apos;re spending $400+/month on AI subscriptions, so don&apos;t hold them back to
              save the ~${VPS_UPGRADE_DELTA_USD}/month between 48GB and 64GB. The headroom matters
              when you&apos;re running 15+ agents plus databases, build tools, and language servers.
            </p>
          </GuideSection>

          <GuideSection title="How fast a VPS really is">
            <p>
              A VPS isn&apos;t a machine of your own. It&apos;s a slice of a larger physical server
              shared with other customers.
            </p>
            <ul className="mt-3 list-disc space-y-3 pl-5">
              <li>
                <strong>Shared resources:</strong> your &quot;16 vCPU&quot; VPS shares the physical
                CPU with other tenants. When neighbors run heavy workloads, your performance dips.
                This is normal and expected.
              </li>
              <li>
                <strong>Overselling is common:</strong> providers bet that not everyone uses their
                full allocation at the same time. This is how they offer low prices, and why
                performance can be inconsistent.
              </li>
              <li>
                <strong>Dedicated servers exist:</strong> bare-metal servers give guaranteed,
                consistent performance, but they cost 3-10× more. For most people a VPS is the right
                tradeoff.
              </li>
            </ul>
            <p className="mt-3">
              This is another reason to get 64GB: spare room keeps your agents running smoothly when
              the underlying hardware is busy.
            </p>
          </GuideSection>

          <GuideSection title="What the whole setup costs">
            <p>Besides the VPS, you&apos;ll need subscriptions to AI services.</p>
            <dl className="mt-4 divide-y divide-border border-y border-border">
              <div className="py-4">
                <dt className="font-semibold text-foreground">Claude Max ($200/month)</dt>
                <dd className="mt-1">
                  High Claude Code usage limits, and it includes Claude Fable 5.2, the lead planner
                  that writes your plan and runs the project, for up to half of each weekly limit.
                  Everything depends on an extremely detailed, granular plan, which you then convert
                  into trackable tasks using <Jargon term="beads">Beads</Jargon>. For serious
                  multi-agent workflows, consider 2 accounts ($400/month) for more parallel
                  capacity.
                </dd>
              </div>
              <div className="py-4">
                <dt className="font-semibold text-foreground">ChatGPT Pro (from $100/month)</dt>
                <dd className="mt-1">
                  Includes GPT-6 Pro, the &quot;GPT Pro&quot; option in ChatGPT, which writes a
                  competing first draft of the plan and runs the review rounds that refine it. It
                  also runs Codex with GPT-6.2 Sol, a strong implementation agent, and GPT-6.2
                  Astra, which audits the plan. A second model family catches mistakes one model
                  misses. Pro comes in several usage tiers starting at $100/month; the full-setup
                  total below budgets the $200 tier.
                </dd>
              </div>
              <div className="py-4">
                <dt className="font-semibold text-foreground">
                  Full setup: ~${VPS_MONTHLY_USD + 600}/month
                </dt>
                <dd className="mt-1">
                  VPS (~${VPS_MONTHLY_USD}) + Claude Max x2 ($400) + ChatGPT Pro ($200).
                </dd>
              </div>
              <div className="py-4">
                <dt className="font-semibold text-foreground">
                  Realistic minimum: ~${VPS_MONTHLY_USD + 300}/month
                </dt>
                <dd className="mt-1">
                  VPS (~${VPS_MONTHLY_USD}/month for 64GB) + Claude Max ($200/month) + ChatGPT Pro
                  (from $100/month). The $20/month Claude Pro tier does <em>not</em> have enough
                  capacity for agentic workflows; you&apos;ll hit rate limits almost immediately.
                  Claude Max is required: it runs the lead planner (Claude Fable 5.2) that creates
                  the detailed plan documents this approach depends on, and the agents that execute
                  them. ChatGPT Pro adds GPT Pro for the competing draft and the plan-review rounds,
                  and Codex for plan audits and implementation.
                </dd>
              </div>
            </dl>
            <p className="mt-4">
              For comparison, a junior developer in the US costs $100k+/year (~$8,300+/month). The
              full setup is less than 10% of that, and the realistic minimum is about 4–5%.
            </p>
          </GuideSection>

          <GuideSection title="Backups">
            <p>
              Both providers offer VPS snapshots (~$2-5/month) for quick restore points. But for
              code, <Jargon term="github">GitHub</Jargon> is your real backup:
            </p>
            <ul className="mt-3 list-disc space-y-2 pl-5">
              <li>
                <strong>Push to GitHub regularly.</strong> If your VPS dies, your code is safe. The
                installer adds the <Code>gh</Code> CLI for easy GitHub access.
              </li>
              <li>
                <strong>Open-source projects are free.</strong> Public repos, unlimited Actions, and
                GitHub Pages cost nothing.
              </li>
              <li>
                <strong>Private projects:</strong> the free tier works for individuals. Teams or
                heavy CI/CD may need GitHub Pro ($4/month) or Team ($4/user/month) for more Actions
                minutes.
              </li>
            </ul>
          </GuideSection>

          <GuideTip>
            In short: get Contabo <strong>{CONTABO.recommended.name}</strong> (
            {CONTABO.recommended.ramGB}GB RAM, {CONTABO.recommended.vCPU} vCPU, ~$
            {CONTABO.recommended.priceUSD}/month approx.). Contabo can take up to an hour to
            provision (usually minutes); OVH is faster but its plans top out at{" "}
            {OVH.recommended.ramGB}GB.
          </GuideTip>

          <GuideCaution>
            Write down your provider login email and password somewhere secure. You&apos;ll need them
            to manage your VPS later.
          </GuideCaution>
        </div>
      </SimplerGuide>

      {/* Continue */}
      <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <p className="text-sm text-muted-foreground">
          Account created? Next, you&apos;ll create and launch the server itself.
        </p>
        <Button
          ref={forwardCtaRef}
          data-wizard-primary-cta
          onClick={handleContinue}
          disabled={isNavigating}
          size="lg"
          className="w-full shrink-0 sm:w-auto"
          disableMotion
        >
          {isNavigating ? "Loading…" : "I rented a VPS"}
        </Button>
      </div>
    </div>
  );
}
