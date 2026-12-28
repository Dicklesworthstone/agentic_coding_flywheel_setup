"use client";

import { useQueryClient } from "@tanstack/react-query";
import {
  AlertTriangle,
  ArrowRight,
  ArrowUpRight,
  Check,
  ChevronDown,
  CircleHelp,
  type LucideIcon,
  X,
} from "lucide-react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { type CSSProperties, type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { AlertCard } from "@/components/alert-card";
import home from "@/components/home/home.module.css";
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
import { StepPage } from "@/components/wizard/step-heading";
import { RentVPSHeading } from "@/components/wizard/step-headings";
import { VPSComparison } from "@/components/wizard/VPSComparison";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { ssh, vps } from "@/lib/page-terms/wizard";
import { beads, github, ubuntu } from "@/lib/page-terms/wizard-setup";
import {
  EXISTING_VPS,
  getCreateVPSChecklist,
  setCreateVPSChecklist,
  userPreferencesKeys,
  useVPSReadinessSelection,
  type VPSReadinessSelection,
} from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import {
  ACFS_RECOMMENDED_MIN_RAM_GB,
  ACFS_RECOMMENDED_UBUNTU,
  CONTABO_US_FEE,
  calculateRequiredSpecs,
  evaluateProviderPlans,
  VPS_PROVIDERS,
  VPS_TOP_PICK,
  VPS_UBUNTU_IMAGE_OPTIONS,
  VPS_WORKLOAD_PROFILES,
  type VPSProvider,
  type VPSReadinessStatus,
  validateVPSReadiness,
} from "@/lib/vpsProviders";
import { getCompletedSteps, markStepComplete, setCompletedSteps } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";
import rent from "./rent-vps.module.css";

const CONTABO = VPS_PROVIDERS.find((provider) => provider.id === "contabo") ?? VPS_TOP_PICK;
const OVH = VPS_PROVIDERS.find((provider) => provider.id === "ovh") ?? VPS_TOP_PICK;
const VPS_MONTHLY_USD = VPS_TOP_PICK.recommended.priceUSD;
const VPS_BUDGET_MONTHLY_USD = VPS_TOP_PICK.budget.priceUSD;
const VPS_UPGRADE_DELTA_USD = VPS_MONTHLY_USD - VPS_BUDGET_MONTHLY_USD;

// What I say about each provider myself. Plan names, specs, prices, regions and
// start-up times come from VPS_PROVIDERS, so this page can't drift from the data.
const PROVIDER_PROSE: Partial<Record<string, { tagline: string; strength: string; panel: string }>> = {
  contabo: {
    tagline: "My pick. The most server for your money.",
    strength: "The best specs for the price on the market. Longer terms are cheaper, but you can pay month to month.",
    panel: "Basic, but it works.",
  },
  ovh: {
    tagline: `Nicer to use, but only for a few agents: its plans stop at ${OVH.recommended.ramGB} GB.`,
    strength: "Great data centers in the EU and the US, with anti-DDoS protection included.",
    panel: "Polished.",
  },
};

const MIN_AGENTS = 5;
const MAX_AGENTS = 50;
const AGENT_COUNT_PRESETS = [MIN_AGENTS, 10, 15, 25, MAX_AGENTS];
const DEFAULT_VPS_READINESS_SELECTION: VPSReadinessSelection = {
  providerId: VPS_PROVIDERS[0].id,
  planName: VPS_PROVIDERS[0].recommended.name,
  ubuntuVersion: ACFS_RECOMMENDED_UBUNTU,
  region: VPS_PROVIDERS[0].regionOptions[0].id,
  targetAgents: 10,
  workloadId: "standard",
};

const READINESS_STATUS_COPY: Record<VPSReadinessStatus, { label: string; icon: LucideIcon }> = {
  supported: { label: "Supported", icon: Check },
  borderline: { label: "Borderline", icon: AlertTriangle },
  unsupported: { label: "Unsupported", icon: X },
  unknown: { label: "Unknown", icon: CircleHelp },
};

interface OrderSelectProps {
  label: string;
  value: string;
  onChange: (value: string) => void;
  children: ReactNode;
}

function OrderSelect({ label, value, onChange, children }: OrderSelectProps) {
  return (
    <label>
      <span>{label}</span>
      <div>
        <select aria-label={label} value={value} onChange={(event) => onChange(event.target.value)}>
          {children}
        </select>
        <ChevronDown aria-hidden="true" />
      </div>
    </label>
  );
}

/** How many agents, which plan has room for them, and whether the whole order works. */
function CapacityPlanner() {
  const queryClient = useQueryClient();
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
  const workloadName = workload.label.toLowerCase();
  const minimumSpecs = calculateRequiredSpecs(agentCount, workload, false);
  const recommendedSpecs = calculateRequiredSpecs(agentCount, workload, true);
  const evaluatedPlans = evaluateProviderPlans(workload, agentCount);
  const comfortablePlan = evaluatedPlans.find((entry) => entry.status === "pass");
  const safePlan = evaluatedPlans.find((entry) => entry.status === "warn");
  const bestListedPlan = comfortablePlan ?? safePlan;
  const FitIcon = comfortablePlan ? Check : AlertTriangle;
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
  const ReadinessIcon = READINESS_STATUS_COPY[readiness.status].icon;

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

  // Starts from the latest choices, not this render's copy: the query re-renders
  // on a later task, so a second choice that arrives first would drop the first.
  const updatePlannerSelection = (changes: Partial<VPSReadinessSelection>) => {
    hasLocalPlannerInteraction.current = true;
    const latest = queryClient.getQueryData<VPSReadinessSelection | null>(
      userPreferencesKeys.vpsReadinessSelection,
    );
    void setVPSReadinessSelection({ ...(latest ?? DEFAULT_VPS_READINESS_SELECTION), ...changes });
  };

  const handleReadinessProviderChange = (providerId: string) => {
    const provider = VPS_PROVIDERS.find((entry) => entry.id === providerId);
    updatePlannerSelection({
      providerId,
      planName: provider?.recommended.name ?? "custom plan",
      region: provider?.regionOptions[0]?.id ?? "not-listed",
    });
  };

  return (
    <>
      <section className={styles.section} data-testid="vps-plan-calculator">
        <h2>
          <b>1</b>Decide how many agents
        </h2>
        <p>
          Every agent that&apos;s working needs its own memory and CPU, so this decides how big your server
          has to be.
        </p>

        <div className={rent.controls}>
          <div>
            <div className={rent.count}>
              <label htmlFor="agent-count">Target agent count</label>
              {/* Off: a screen reader already says the slider's value. */}
              <output htmlFor="agent-count" aria-live="off">
                {agentCount}
              </output>
            </div>
            <input
              id="agent-count"
              type="range"
              min={MIN_AGENTS}
              max={MAX_AGENTS}
              step={5}
              value={agentCount}
              onChange={(event) => updatePlannerSelection({ targetAgents: Number(event.target.value) })}
              className={rent.slider}
              style={{ "--share": (agentCount - MIN_AGENTS) / (MAX_AGENTS - MIN_AGENTS) } as CSSProperties}
            />
            <div className={rent.presets} role="group" aria-label="Agent count presets">
              {AGENT_COUNT_PRESETS.map((count) => (
                <button
                  key={count}
                  type="button"
                  aria-pressed={agentCount === count}
                  onClick={() => updatePlannerSelection({ targetAgents: count })}
                >
                  {count}
                </button>
              ))}
            </div>
          </div>

          <div>
            <p className={rent.question}>What will they work on?</p>
            <div
              className={`${styles.choices} ${rent.workloads} sm:grid-cols-3`}
              role="group"
              aria-label="Workload intensity"
            >
              {VPS_WORKLOAD_PROFILES.map((profile) => (
                <button
                  key={profile.id}
                  type="button"
                  aria-pressed={workloadId === profile.id}
                  onClick={() => updatePlannerSelection({ workloadId: profile.id })}
                  className={styles.choice}
                >
                  <span>
                    <strong>{profile.label}</strong>
                    <small>{profile.summary}</small>
                    <small>
                      {profile.ramPerAgentGB} GB, {profile.cpuPerAgent} vCPU each
                    </small>
                  </span>
                </button>
              ))}
            </div>
          </div>
        </div>
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Pick a plan
        </h2>

        <div className={rent.summary} data-testid="vps-calculator-summary">
          <div className={rent.fit} data-status={bestListedPlan?.status ?? "fail"} aria-live="polite">
            <FitIcon aria-hidden="true" />
            <p>
              <strong>
                {bestListedPlan
                  ? `${bestListedPlan.providerName} ${bestListedPlan.plan.name} is the closest listed fit`
                  : "The listed 48/64 GB VPS plans are undersized for this target"}
              </strong>
              {bestListedPlan
                ? `It has room for about ${bestListedPlan.recommendedAgents} ${workloadName} agents, ${bestListedPlan.safeAgents} at most, and costs roughly $${bestListedPlan.plan.priceUSD} a month.`
                : "Split your agents across several servers, or rent a larger VPS or a dedicated server before you start this many."}
            </p>
          </div>

          <dl className={styles.facts}>
            <div>
              <dt>Recommended host</dt>
              <dd>
                <strong>
                  {recommendedSpecs.ramGB} GB RAM / {recommendedSpecs.vCPU} vCPU
                </strong>
                , {recommendedSpecs.storageGB} GB NVMe. Your {agentCount} agents then take up at most 70% of
                what it can hold.
              </dd>
            </div>
            <div>
              <dt>Minimum host</dt>
              <dd>
                <strong>
                  {minimumSpecs.ramGB} GB RAM / {minimumSpecs.vCPU} vCPU
                </strong>
                . Enough to try {agentCount} {workloadName} agents, with little to spare.
              </dd>
            </div>
          </dl>
        </div>

        <VPSComparison workload={workload} agentCount={agentCount} best={bestListedPlan?.plan} />

        <p>
          These are careful numbers, worked out the way <code>acfs capacity</code> does it on your server:
          first keep some of the machine free, then count RAM, CPU and disk for each agent.
        </p>
      </section>

      <section className={styles.section} data-testid="provider-readiness-check">
        <h2>
          <b>3</b>Check your order
        </h2>
        <p>
          Before you pay, set these to what you&apos;re about to order. This only checks it. It doesn&apos;t
          buy anything, and it doesn&apos;t change a server you already have.
        </p>

        <div className={rent.form}>
          <OrderSelect
            label="Provider"
            value={readinessProviderId}
            onChange={handleReadinessProviderChange}
          >
            {VPS_PROVIDERS.map((provider) => (
              <option key={provider.id} value={provider.id}>
                {provider.name}
              </option>
            ))}
            <option value="other">Other provider</option>
          </OrderSelect>

          <OrderSelect
            label="Plan"
            value={readinessPlanName}
            onChange={(planName) => updatePlannerSelection({ planName })}
          >
            {readinessPlans.map((plan) => (
              <option key={plan.name} value={plan.name}>
                {plan.name}
              </option>
            ))}
            <option value="custom plan">Not listed (compare the specs)</option>
          </OrderSelect>

          <OrderSelect
            label="Ubuntu image"
            value={ubuntuVersion}
            onChange={(version) => updatePlannerSelection({ ubuntuVersion: version })}
          >
            {!VPS_UBUNTU_IMAGE_OPTIONS.some((version) => version === ubuntuVersion) &&
              ubuntuVersion !== "unknown" && (
                <option value={ubuntuVersion} disabled>
                  {ubuntuVersion} (unsupported saved image)
                </option>
              )}
            {VPS_UBUNTU_IMAGE_OPTIONS.map((version) => (
              <option key={version} value={version}>
                {version} LTS{" "}
                {version === ACFS_RECOMMENDED_UBUNTU ? "(recommended)" : "(can be upgraded)"}
              </option>
            ))}
            <option value="unknown">Image unknown (check before installing)</option>
          </OrderSelect>

          <OrderSelect
            label="Region"
            value={readinessRegion}
            onChange={(region) => updatePlannerSelection({ region })}
          >
            {readinessRegions.map((region) => (
              <option key={region.id} value={region.id}>
                {region.label}
              </option>
            ))}
            <option value="not-listed">Not listed (check the region)</option>
          </OrderSelect>
        </div>

        <div className={rent.result} data-status={readiness.status} aria-live="polite">
          <span aria-hidden="true">
            <ReadinessIcon />
          </span>
          <p>
            <strong>{readiness.summary}</strong>
            {agentCount} {workloadName} agents on this server
          </p>
        </div>

        <ul className={rent.checks}>
          {readiness.checks.map((check) => {
            const { label, icon: Icon } = READINESS_STATUS_COPY[check.status];
            return (
              <li key={check.id} data-status={check.status}>
                <Icon aria-hidden="true" />
                <b>
                  {/* The green check mark says it already. */}
                  {check.label} <span className={check.status === "supported" ? "sr-only" : undefined}>{label}</span>
                </b>
                <p>{check.message}</p>
              </li>
            );
          })}
        </ul>

        <p>
          The provider packet you can download when you install also uses these choices. With an unsupported
          or unknown Ubuntu image, it leaves out the install command.
        </p>
      </section>
    </>
  );
}

interface ProviderCardProps {
  provider: VPSProvider;
  isExpanded: boolean;
  onToggle: () => void;
}

function ProviderCard({ provider, isExpanded, onToggle }: ProviderCardProps) {
  const prose = PROVIDER_PROSE[provider.id];
  return (
    <div className={rent.provider} data-pick={provider.isTopPick || undefined}>
      <h3>
        <button type="button" onClick={onToggle} aria-expanded={isExpanded}>
          <span>
            <strong>{provider.name}</strong>
            <small>{prose?.tagline ?? provider.tagline}</small>
          </span>
          <ChevronDown aria-hidden="true" />
        </button>
      </h3>
      <Button asChild size="lg" variant={provider.isTopPick ? "default" : "outline"}>
        <TrackedLink href={provider.url} trackingId={`vps-provider-${provider.id}`}>
          Go to {provider.name}
          <ArrowUpRight className="size-5" aria-hidden="true" />
          <span className="sr-only"> (opens in new tab)</span>
        </TrackedLink>
      </Button>

      {isExpanded && (
        <dl className={styles.facts}>
          <div>
            <dt>What&apos;s good</dt>
            <dd>{prose?.strength ?? provider.bestFor}</dd>
          </div>
          <div>
            <dt>Your server is ready in</dt>
            <dd>{provider.activationTime}</dd>
          </div>
          <div>
            <dt>Data centers</dt>
            <dd>{provider.regions}</dd>
          </div>
          {prose && (
            <div>
              <dt>Control panel</dt>
              <dd>{prose.panel}</dd>
            </div>
          )}
          {provider.note && (
            <div>
              <dt>Keep in mind</dt>
              <dd>{provider.note}</dd>
            </div>
          )}
        </dl>
      )}
    </div>
  );
}

/**
 * A provider's page as it looks. The screenshots ship with the site
 * (research_screenshots/ is gitignored, so raw.githubusercontent.com URLs 404,
 * issue #363).
 */
function ScreenshotFigure({ file, alt, caption }: { file: string; alt: string; caption: string }) {
  const src = `/screenshots/${file}`;
  return (
    <figure className={rent.shot}>
      <a href={src} target="_blank" rel="noopener noreferrer">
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
      <figcaption>
        {caption} <span className="sr-only">(opens full size in a new tab)</span>
      </figcaption>
    </figure>
  );
}

function RentVPSGuide() {
  return (
    <SimplerGuide>
      <GuideExplain term="a VPS (Virtual Private Server)">
        <p>
          Your own server in a data center. It runs day and night, even when your laptop is closed, and
          you&apos;re in full control of it.
        </p>
        <p className="mt-3">
          You could run coding agents on your laptop, but they&apos;d drain the battery and slow everything
          else down. On a VPS they keep working while you&apos;re asleep.
        </p>
      </GuideExplain>

      <GuideTip>
        Don&apos;t overthink it. Get{" "}
        <strong>
          {CONTABO.name}&apos;s {CONTABO.recommended.name}
        </strong>
        , with {CONTABO.recommended.ramGB} GB of RAM and {CONTABO.recommended.vCPU} vCPU for ~$
        {CONTABO.recommended.priceUSD} a month. If you&apos;d rather spend less, {CONTABO.budget.name} has{" "}
        {CONTABO.budget.ramGB} GB for ~${CONTABO.budget.priceUSD}. A server in the US costs a little more.
      </GuideTip>

      <GuideSection title="Why 64 GB of RAM?">
        <p>
          An agent such as Claude Code uses about 2 GB of RAM while it works, and your development tools and
          databases need room too.
        </p>
        <dl className={`${styles.facts} mt-4`}>
          <div>
            <dt>32 GB</dt>
            <dd>The absolute minimum, for 5 to 8 agents. I don&apos;t recommend it.</dd>
          </div>
          <div>
            <dt>48 GB, ~${VPS_BUDGET_MONTHLY_USD} a month</dt>
            <dd>Works, but it&apos;s tight. For about 10 agents.</dd>
          </div>
          <div>
            <dt>64 GB, ~${VPS_MONTHLY_USD} a month</dt>
            <dd>Just get this. Room for 10 to 16 standard agents, or around 20 light ones.</dd>
          </div>
        </dl>
        <p className="mt-4">
          Next to the $300 to $600 a month that the AI subscriptions cost, ~${VPS_UPGRADE_DELTA_USD} more
          for 64 GB is noise. You&apos;ll be glad of it when 15 agents share the server with databases,
          build tools and language servers.
        </p>
      </GuideSection>

      <GuideSection title="What the specs mean">
        <dl className={styles.facts}>
          <div>
            <dt>vCPU</dt>
            <dd>
              The server&apos;s brain. More of them get more done at once. 12 are comfortable for several
              agents, and 16 are great.
            </dd>
          </div>
          <div>
            <dt>RAM</dt>
            <dd>Its short-term memory. This is what limits how many agents you can run.</dd>
          </div>
          <div>
            <dt>Storage</dt>
            <dd>
              Where your files, databases and AI model caches are kept. NVMe is the fast kind. 250 GB is a
              good start.
            </dd>
          </div>
          <div>
            <dt>Ubuntu</dt>
            <dd>
              The operating system, like Windows or macOS, but for servers. It&apos;s free, and very many
              people use it.
            </dd>
          </div>
        </dl>
      </GuideSection>

      <GuideSection title="How fast is a VPS really?">
        <p>
          It&apos;s a slice of a bigger machine that you share with other customers. When they&apos;re busy,
          your &quot;16 vCPU&quot; get slower for a while. Providers also sell more than the machine has,
          because not everybody uses all of theirs at the same time. That&apos;s why a VPS is so cheap, and
          why it isn&apos;t always equally fast.
        </p>
        <p className="mt-3">
          It&apos;s one more reason to take 64 GB: with room to spare, your agents keep running well when the
          neighbors are noisy. A dedicated server is all yours, but it costs 3 to 10 times as much. For most
          people, a VPS is the better deal.
        </p>
      </GuideSection>

      <GuideSection title="What it all costs together">
        <p>The server is the small part. You&apos;ll also need two AI subscriptions:</p>
        <dl className={`${styles.facts} mt-4`}>
          <div>
            <dt>Claude Max, $200 a month</dt>
            <dd>
              Gives you high limits in Claude Code, and Claude Fable 5.2 for up to half of each weekly limit.
              Fable is the lead planner: it writes your plan and runs the project. Everything here depends on
              an extremely detailed plan, which you then turn into tasks with{" "}
              <Jargon term={beads}>Beads</Jargon>. If you want many agents at once, consider two accounts
              ($400).
            </dd>
          </div>
          <div>
            <dt>ChatGPT Pro, from $100 a month</dt>
            <dd>
              Gives you GPT-6 Pro, called &quot;GPT Pro&quot; in ChatGPT. It writes a competing first draft of
              the plan and reviews the plan in rounds. You also get Codex with GPT-6.2 Sol, which is strong at
              writing the code, and GPT-6.2 Astra, which audits the plan. A second family of models catches
              mistakes that the first one misses.
            </dd>
          </div>
          <div>
            <dt>The least that works</dt>
            <dd>
              VPS (~${VPS_MONTHLY_USD}) + Claude Max ($200) + ChatGPT Pro ($100) ={" "}
              <strong>~${VPS_MONTHLY_USD + 300} a month</strong>
            </dd>
          </div>
          <div>
            <dt>The full setup</dt>
            <dd>
              VPS (~${VPS_MONTHLY_USD}) + two Claude Max accounts ($400) + the $200 tier of ChatGPT Pro ={" "}
              <strong>~${VPS_MONTHLY_USD + 600} a month</strong>
            </dd>
          </div>
        </dl>
        <p className="mt-4">
          The $20 Claude Pro plan is not enough. You&apos;d hit its limits almost immediately.
        </p>
        <p className="mt-3">
          It sounds like a lot, but a junior developer in the US costs over $100,000 a year, or about $8,300 a
          month. Even the full setup is less than 10% of that, for agents that work day and night.
        </p>
      </GuideSection>

      <GuideSection title="Sign up at Contabo, click by click">
        <div className="space-y-6">
          <GuideStep number={1} title="Open Contabo's VPS page">
            Click &quot;Go to Contabo&quot; above, or go to{" "}
            <TrackedLink
              href="https://contabo.com/en-us/vps/"
              trackingId="contabo-guide-link"
              className={home.link}
            >
              contabo.com/en-us/vps
              <span className="sr-only"> (opens in new tab)</span>
            </TrackedLink>
            .
          </GuideStep>

          <GuideStep number={2} title="Choose a plan">
            Take <strong>{CONTABO.recommended.name}</strong> ({CONTABO.recommended.ramGB} GB) or{" "}
            <strong>{CONTABO.budget.name}</strong> ({CONTABO.budget.ramGB} GB). If the names have changed, look
            for at least 12 vCPU and {ACFS_RECOMMENDED_MIN_RAM_GB} GB of RAM. Then click
            &quot;Get Started&quot; under the plan.
            <ScreenshotFigure
              file="contabo_us_01_main.png"
              alt="Contabo's VPS page with its plans side by side, each with its price, vCPU, RAM and storage"
              caption={`Contabo's plans. The big prices are for ${CONTABO.recommended.commitmentMonths} months paid at once, and the crossed-out ones are month to month.`}
            />
          </GuideStep>

          <GuideStep number={3} title="Set up the server">
            <ul className="list-disc space-y-1.5 pl-5">
              <li>
                <strong>Term length:</strong> 1 month. Contabo selects {CONTABO.recommended.commitmentMonths}{" "}
                months for you, and then all of them are due at checkout.
              </li>
              <li>
                <strong>Region:</strong> the one closest to you, US or EU. {CONTABO_US_FEE}
              </li>
              <li>
                <strong>Storage:</strong> keep what&apos;s selected
              </li>
              <li>
                <strong>Image:</strong> Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS
              </li>
            </ul>
            <p className="mt-3">
              Can&apos;t get Ubuntu {ACFS_RECOMMENDED_UBUNTU} in your region? 22.04 and 24.04 work too. The
              install command upgrades them for you (<code>--target-ubuntu={ACFS_RECOMMENDED_UBUNTU}</code>).
              Each upgrade takes 30 to 60 minutes and a reboot, and 22.04 needs two.
            </p>
            <ScreenshotFigure
              file="contabo_us_04_order_form.png"
              alt="Contabo's order form: 1 Month is selected as the term length, and the summary at the bottom shows the amount due today"
              caption={`The order form with 1 month selected. "Due Today" at the bottom is then the price of one month.`}
            />
          </GuideStep>

          <GuideStep number={4} title="Create your account">
            Click &quot;Sign up&quot; or &quot;Register&quot;. They ask for your email address, a password (make
            it a strong one), and your name and address.
          </GuideStep>

          <GuideStep number={5} title="Pay">
            Contabo takes credit cards and PayPal. Before you pay, look at &quot;Due Today&quot;: it should show
            one month, about ${CONTABO.recommended.priceUSD} for {CONTABO.recommended.name}, plus the location
            fee outside the EU. If it shows hundreds of dollars, go back and set the term to 1 month.
          </GuideStep>

          <GuideStep number={6} title="Finish the order">
            Look everything over once more and check out. Your server is usually ready within minutes, and
            sometimes it takes up to an hour.
          </GuideStep>
        </div>
      </GuideSection>

      <GuideSection title="Sign up at OVH, click by click">
        <div className="space-y-6">
          <GuideStep number={1} title="Open OVH's VPS page">
            Click &quot;Go to OVH&quot; above, or go to{" "}
            <TrackedLink
              href="https://us.ovhcloud.com/vps/"
              trackingId="ovh-guide-link"
              className={home.link}
            >
              us.ovhcloud.com/vps
              <span className="sr-only"> (opens in new tab)</span>
            </TrackedLink>
            .
            <ScreenshotFigure
              file="ovh_us_01_main.png"
              alt="The top of OVH's VPS page, with the first plans at the lower edge"
              caption="OVH's VPS page for the US. The plans are a little further down."
            />
          </GuideStep>

          <GuideStep number={2} title={`Choose ${OVH.recommended.name}`}>
            It&apos;s the largest one, with {OVH.recommended.ramGB} GB of RAM and {OVH.recommended.vCPU} vCore.
            That&apos;s enough for about 4 to 6 standard agents. {OVH.budget.name} has {OVH.budget.ramGB} GB,
            which is only enough to try this with 1 or 2. Then click &quot;Configure&quot;.
            <p className="mt-3">
              If the next page shows your plan in gray, it&apos;s sold out. Take Contabo then: the smaller OVH
              plans don&apos;t have enough RAM.
            </p>
            <ScreenshotFigure
              file="ovh_us_02_plans.png"
              alt="OVH's plans, VPS-1 to VPS-4, each with its price, vCores, RAM and storage"
              caption={`OVH's plans. These prices need a term of ${OVH.recommended.commitmentMonths} months.`}
            />
          </GuideStep>

          <GuideStep number={3} title="Set up the server">
            <ul className="list-disc space-y-1.5 pl-5">
              <li>
                <strong>Image or OS:</strong> Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS. As with Contabo, 22.04 and
                24.04 work too. Don&apos;t take any other version, not even a newer one.
              </li>
              <li>
                <strong>Region:</strong> the one closest to you (US-East, US-West or EU)
              </li>
              <li>
                <strong>Authentication:</strong> password. Skip the SSH keys for now.
              </li>
            </ul>
            <ScreenshotFigure
              file="ovh_us_03_order.png"
              alt="OVH's order page, titled Configure your Virtual Private Server. Every plan except VPS-2 is gray"
              caption="OVH's order page on December 28, 2026. The gray plans were sold out in the US that day."
            />
          </GuideStep>

          <GuideStep number={4} title="Create your account and pay">
            OVH asks for both while you order. When the order is done, your server is usually ready right away.
          </GuideStep>
        </div>
      </GuideSection>

      <GuideSection title="What about backups?">
        <p>
          Both providers sell snapshots of the whole server, for about $2 to $5 a month. They&apos;re good for
          going back quickly. But for your code, <Jargon term={github}>GitHub</Jargon> is the real backup. Push
          to it often, and your code is safe even if the server dies. I install its <code>gh</code> command
          for you.
        </p>
        <p className="mt-3">
          Public projects are free there, with unlimited Actions and GitHub Pages. For private ones, the free
          plan is fine if you work alone. Teams, or projects with a lot of CI/CD, may need GitHub Pro ($4 a
          month) or Team ($4 a month per person) for more Actions minutes.
        </p>
      </GuideSection>

      <GuideCaution>
        Keep the email address and password of your provider account somewhere safe. You&apos;ll need them to
        manage the server later.
      </GuideCaution>
    </SimplerGuide>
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

  const continueWithServer = useCallback((existing: boolean) => {
    if (existing !== getCreateVPSChecklist().includes(EXISTING_VPS)) {
      setCreateVPSChecklist(existing ? [EXISTING_VPS] : []);
      setCompletedSteps(getCompletedSteps().filter((step) => step < 5));
    }
    markComplete({ expanded_provider: expandedProvider });
    markStepComplete(4);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/create-vps"));
  }, [router, markComplete, expandedProvider]);
  const handleContinue = useCallback(() => continueWithServer(false), [continueWithServer]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating,
    loading: isNavigating,
    label: "I rented a VPS",
  });

  return (
    <StepPage heading={<RentVPSHeading />}>
      <div className={rent.already}>
        <p>Have a server with Ubuntu already? Then skip all this.</p>
        <Button
          type="button"
          variant="outline"
          disabled={isNavigating}
          onClick={() => continueWithServer(true)}
        >
          Use a VPS I already have
        </Button>
      </div>

      <CapacityPlanner />

      <section id="recommended-providers" className={`${styles.section} scroll-mt-24`}>
        <h2>
          <b>4</b>Sign up and order
        </h2>
        <div className="space-y-3">
          {VPS_PROVIDERS.map((provider) => (
            <ProviderCard
              key={provider.id}
              provider={provider}
              isExpanded={expandedProvider === provider.id}
              onToggle={() => handleToggleProvider(provider.id)}
            />
          ))}
        </div>
        <AlertCard variant="warning" title="Before you sign up">
          <p>
            Have a credit card ready. Prepaid cards may not work. You&apos;ll also have to confirm your email
            address, so look in your spam folder if nothing arrives.
          </p>
          <p className="mt-2">
            Some providers, Contabo above all, may want to check who you are when your account is new. That
            usually takes a few minutes, but it can take up to 24 hours.
          </p>
        </AlertCard>
        <p>
          <strong>Nobody pays me for this.</strong> I&apos;m Jeffrey Emanuel, and I have zero financial
          relationship with Contabo, OVH or any other cloud provider: no affiliate links, no kickbacks, no
          sponsored content. I recommend these two because I use them myself. At AWS, GCP or Azure, a machine
          with {ACFS_RECOMMENDED_MIN_RAM_GB} GB of RAM or more would cost you 3 to 5 times as much.
        </p>
      </section>

      <section className={styles.section}>
        <h2>Renting somewhere else?</h2>
        <p>
          Any provider works if you get a <Jargon term={vps}>VPS</Jargon> with{" "}
          <Jargon term={ubuntu}>Ubuntu</Jargon>, <Jargon term={ssh}>SSH</Jargon> access, and a root password or
          root console for the first login. If you can choose how to log in, choose the password. The installer
          sets up your SSH key afterward. Look for this:
        </p>
        <dl className={styles.facts}>
          <div>
            <dt>Operating system</dt>
            <dd>Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS, freshly installed</dd>
          </div>
          <div>
            <dt>CPU</dt>
            <dd>12 to 16 vCPU</dd>
          </div>
          <div>
            <dt>RAM</dt>
            <dd>64 GB. 48 GB works, and 32 GB is the minimum.</dd>
          </div>
          <div>
            <dt>Storage</dt>
            <dd>250 GB or more, on an NVMe SSD</dd>
          </div>
          <div>
            <dt>Price</dt>
            <dd>About ${VPS_MONTHLY_USD} a month for 64 GB</dd>
          </div>
        </dl>
      </section>

      <RentVPSGuide />

      <p className={styles.text}>Do you have your account? Next, you create and start the server itself.</p>

      <Button
        ref={forwardCtaRef}
        data-wizard-primary-cta
        onClick={handleContinue}
        disabled={isNavigating}
        size="xl"
        className="max-sm:w-full"
        disableMotion
      >
        {isNavigating ? "Loading..." : "I rented a VPS"}
        <ArrowRight className="size-5" />
      </Button>
    </StepPage>
  );
}
