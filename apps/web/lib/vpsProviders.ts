/**
 * VPS provider data for the comparison table in the wizard.
 *
 * Plan names, specs, and prices were re-verified against the providers'
 * order pages on 2026-12-28 (see PRICING_LAST_UPDATED) and should be reviewed
 * periodically. Provider data is separated from UI so it's easy to update
 * without touching component code; guide prose derives from this table via
 * describePlan() and VPS_TOP_PICK so the wizard cannot drift from it.
 *
 * Pricing notes:
 * - priceUSD is what a US customer pays month to month, because that is how the
 *   guide tells people to start. Both providers advertise a lower price that
 *   needs a long term.
 * - Contabo sets its own USD prices, so converting its EUR prices is wrong. Its
 *   order form preselects 24 months, all due at checkout, and only a server in
 *   the EU comes without a monthly location fee.
 * - OVH's month-to-month prices are only in its order catalog:
 *   https://api.us.ovhcloud.com/1.0/order/catalog/public/vps?ovhSubsidiary=US
 *   Its lineup tops out at VPS-4 (24 GB), below the ACFS RAM recommendation,
 *   and is flagged as such.
 *
 * @see bd-w8fx, bd-jspqj
 */

export interface VPSPlan {
  /** Plan name as shown by the provider */
  name: string;
  /** RAM in GB */
  ramGB: number;
  /** Number of virtual CPUs */
  vCPU: number;
  /** Storage in GB */
  storageGB: number;
  /** Price in USD when paying month to month, rounded to whole dollars */
  priceUSD: number;
  /** The exact prices, and what the advertised lower one requires */
  priceNote?: string;
  /** Term in months that the advertised lower price needs */
  commitmentMonths?: number;
  /** Monthly price in USD with that term, rounded to whole dollars */
  commitmentPriceUSD?: number;
  /** Caveat shown next to the plan, e.g. when it is below the ACFS RAM recommendation */
  note?: string;
}

export type VPSRegionStatus = "supported" | "borderline";

export interface VPSRegionOption {
  id: string;
  label: string;
  status: VPSRegionStatus;
  aliases: string[];
  note: string;
}

export interface VPSProviderReadiness {
  recommendedUbuntu: string;
  preferredUbuntuVersions: string[];
  minimumUbuntu: string;
  cautionBelowUbuntu: string;
}

export interface VPSProvider {
  id: string;
  name: string;
  /** One-line description */
  tagline: string;
  /** URL to VPS product page */
  url: string;
  /** Recommended plan tier for 64GB or best available */
  recommended: VPSPlan;
  /** Budget plan tier for 48GB or best available */
  budget: VPSPlan;
  /** Typical activation time */
  activationTime: string;
  /** Key differentiator */
  bestFor: string;
  /** Data center regions available */
  regions: string;
  /** Structured region guidance for purchase-time validation */
  regionOptions: VPSRegionOption[];
  /** Structured OS image guidance for purchase-time validation */
  readiness: VPSProviderReadiness;
  /** Whether this provider is our top recommendation */
  isTopPick?: boolean;
  /** Additional notes */
  note?: string;
}

export type WorkloadId = "light" | "standard" | "heavy";
export type PlanStatus = "pass" | "warn" | "fail";

/** Fresh-image recommendation, not a promise that a provider stocks the image. */
export const ACFS_RECOMMENDED_UBUNTU = "26.04";
export const VPS_UBUNTU_IMAGE_OPTIONS = [ACFS_RECOMMENDED_UBUNTU, "24.04", "22.04"] as const;

/**
 * Minimum RAM the ACFS guide recommends for a multi-agent host. Plans below
 * this are still listed (they may be the largest a provider sells) but are
 * flagged wherever plans are rendered.
 */
export const ACFS_RECOMMENDED_MIN_RAM_GB = 48;

export interface WorkloadProfile {
  id: WorkloadId;
  label: string;
  summary: string;
  ramPerAgentGB: number;
  cpuPerAgent: number;
}

export interface RequiredSpecs {
  ramGB: number;
  vCPU: number;
  storageGB: number;
}

export interface EvaluatedProviderPlan {
  providerName: string;
  plan: VPSPlan;
  recommendedAgents: number;
  safeAgents: number;
  status: PlanStatus;
}

export type VPSReadinessStatus = "supported" | "borderline" | "unsupported" | "unknown";

export type VPSReadinessCheckId = "provider" | "plan" | "os" | "region" | "capacity" | "cost";

/** Stable IDs for the cost guardrails, for logs, packets and tests. */
export type VPSCostWarning = "cost_unknown" | "commitment_term" | "oversized";

export interface VPSReadinessCheck {
  id: VPSReadinessCheckId;
  label: string;
  status: VPSReadinessStatus;
  message: string;
  /** Cost check only: which guardrails fired. */
  warnings?: VPSCostWarning[];
}

export interface VPSReadinessInput {
  providerId: string;
  planName: string;
  ubuntuVersion: string;
  region: string;
  targetAgents: number;
  workloadId: WorkloadId;
}

export interface VPSReadinessResult {
  status: VPSReadinessStatus;
  summary: string;
  provider: VPSProvider | null;
  plan: VPSPlan | null;
  checks: VPSReadinessCheck[];
}

export const VPS_WORKLOAD_PROFILES: WorkloadProfile[] = [
  {
    id: "light",
    label: "Light",
    summary: "reviews, docs, small edits",
    ramPerAgentGB: 2,
    cpuPerAgent: 0.5,
  },
  {
    id: "standard",
    label: "Standard",
    summary: "mixed coding and tests",
    ramPerAgentGB: 3,
    cpuPerAgent: 1,
  },
  {
    id: "heavy",
    label: "Heavy",
    summary: "Rust builds, browsers, large repos",
    ramPerAgentGB: 4,
    cpuPerAgent: 2,
  },
];

const RAM_TIERS = [32, 48, 64, 96, 128, 192, 256, 384];
const CPU_TIERS = [8, 12, 16, 24, 32, 48, 64, 96, 128, 160];
const STORAGE_TIERS = [250, 400, 640, 800, 1000];
const READINESS_SUMMARIES: Record<VPSReadinessStatus, string> = {
  supported: "Ready for the selected target.",
  borderline: "Workable, but verify the warning before purchase.",
  unsupported: "Do not choose this combination for ACFS.",
  unknown: "Not in the ACFS provider table; compare the specs manually.",
};

/** What Contabo adds for a server in the US, from the cheapest US location to the dearest. */
export const CONTABO_US_FEE =
  "Contabo charges $11 to $16 a month more for a 64 GB server in the US, and $7 to $11 more for 48 GB.";

export const VPS_PROVIDERS: VPSProvider[] = [
  {
    id: "contabo",
    name: "Contabo",
    tagline: "Best specs-to-price ratio",
    url: "https://contabo.com/en-us/vps/",
    recommended: {
      name: "Cloud VPS 16",
      ramGB: 64,
      vCPU: 16,
      storageGB: 500,
      priceUSD: 48,
      priceNote: "$48.00 month to month. The advertised $38.40 means paying for 24 months at checkout: $921.60",
      commitmentMonths: 24,
      commitmentPriceUSD: 38,
    },
    budget: {
      name: "Cloud VPS 12",
      ramGB: 48,
      vCPU: 12,
      storageGB: 400,
      priceUSD: 32,
      priceNote: "$32.40 month to month. The advertised $25.92 means paying for 24 months at checkout: $622.08",
      commitmentMonths: 24,
      commitmentPriceUSD: 26,
    },
    activationTime: "Minutes (up to ~1 hr)",
    bestFor: "Best value overall",
    regions: "US, EU, Asia, AU",
    regionOptions: [
      {
        id: "us",
        label: "US",
        status: "supported",
        aliases: ["us", "usa", "united states", "us-east", "us-west"],
        note: `Good default for users in North America. ${CONTABO_US_FEE}`,
      },
      {
        id: "eu",
        label: "EU",
        status: "supported",
        aliases: ["eu", "europe", "germany"],
        note: "Good default for users in Europe.",
      },
      {
        id: "asia",
        label: "Asia",
        status: "borderline",
        aliases: ["asia", "singapore"],
        note: "Use this only if it is close to you or your users. Contabo's fee for this location is higher than for the US.",
      },
      {
        id: "au",
        label: "AU",
        status: "borderline",
        aliases: ["au", "australia"],
        note: "Use this only if it is close to you or your users. Contabo's fee for this location is higher than for the US.",
      },
    ],
    readiness: {
      recommendedUbuntu: ACFS_RECOMMENDED_UBUNTU,
      preferredUbuntuVersions: [ACFS_RECOMMENDED_UBUNTU],
      minimumUbuntu: "22.04",
      cautionBelowUbuntu: ACFS_RECOMMENDED_UBUNTU,
    },
    isTopPick: true,
    note: `Prices are for paying month to month, with a server in the EU. ${CONTABO_US_FEE} Asia and Australia cost more still. Storage is listed as SSD.`,
  },
  {
    id: "ovh",
    name: "OVH",
    tagline: "Polished interface, fast activation",
    url: "https://us.ovhcloud.com/vps/",
    recommended: {
      name: "VPS-4",
      ramGB: 24,
      vCPU: 8,
      storageGB: 200,
      priceUSD: 28,
      priceNote: "$27.50 month to month. The advertised $23.37 needs a term of 12 months",
      commitmentMonths: 12,
      commitmentPriceUSD: 23,
      note: "Largest OVH VPS; 24 GB is below the 48 GB ACFS recommendation",
    },
    budget: {
      name: "VPS-3",
      ramGB: 12,
      vCPU: 6,
      storageGB: 100,
      priceUSD: 15,
      priceNote: "$14.50 month to month. The advertised $12.32 needs a term of 12 months",
      commitmentMonths: 12,
      commitmentPriceUSD: 12,
      note: "12 GB is far below the 48 GB ACFS recommendation; only for trying ACFS with 1-2 agents",
    },
    activationTime: "Minutes",
    bestFor: "Small hosts only (max 24 GB)",
    regions: "US, EU, CA, Asia",
    regionOptions: [
      {
        id: "us-east",
        label: "US East",
        status: "supported",
        aliases: ["us-east", "us east", "virginia", "vint hill", "us"],
        note: "Good default for users in eastern or central North America.",
      },
      {
        id: "us-west",
        label: "US West",
        status: "supported",
        aliases: ["us-west", "us west", "hillsboro"],
        note: "Good default for users in western North America.",
      },
      {
        id: "ca",
        label: "Canada",
        status: "supported",
        aliases: ["ca", "canada"],
        note: "Good default for users in Canada.",
      },
      {
        id: "eu",
        label: "EU",
        status: "supported",
        aliases: ["eu", "europe", "france", "germany"],
        note: "Good default for users in Europe.",
      },
      {
        id: "asia",
        label: "Asia",
        status: "borderline",
        aliases: ["asia", "singapore", "apac"],
        note: "Use this only if it is close to you or your users.",
      },
    ],
    readiness: {
      recommendedUbuntu: ACFS_RECOMMENDED_UBUNTU,
      preferredUbuntuVersions: [ACFS_RECOMMENDED_UBUNTU],
      minimumUbuntu: "22.04",
      cautionBelowUbuntu: ACFS_RECOMMENDED_UBUNTU,
    },
    note: "OVH's VPS range now tops out at VPS-4 (24 GB), below the 48 GB ACFS target. Choose OVH only for a small swarm; pick Contabo for 48-64 GB.",
  },
];

/** Date the plan names, specs, and pricing were last verified against the provider sites */
export const PRICING_LAST_UPDATED = "2026-12";

/** The provider the guide steers beginners to (first isTopPick, else the first entry). */
export const VPS_TOP_PICK: VPSProvider =
  VPS_PROVIDERS.find((provider) => provider.isTopPick) ?? VPS_PROVIDERS[0];

/** True when a plan has less RAM than the ACFS guide recommends. */
export function isBelowRamRecommendation(plan: VPSPlan): boolean {
  return plan.ramGB < ACFS_RECOMMENDED_MIN_RAM_GB;
}

/** Short label for guide prose, e.g. "Cloud VPS 16 (64GB RAM, 16 vCPU): ~$48/month". */
export function describePlan(plan: VPSPlan): string {
  return `${plan.name} (${plan.ramGB}GB RAM, ${plan.vCPU} vCPU): ~$${plan.priceUSD}/month`;
}

function roundUpToTier(value: number, tiers: number[]): number {
  return tiers.find((tier) => tier >= value) ?? tiers[tiers.length - 1];
}

function normalizeText(value: string): string {
  return value.trim().toLowerCase();
}

function parseUbuntuVersion(value: string): string | null {
  // Accept provider labels and point releases, but never a version embedded in
  // an unrelated distribution name or arbitrary text (e.g. "Debian 26.04").
  const match = value.trim().match(/^(?:Ubuntu\s+)?(\d{2}\.(?:04|10))(?:\.\d+)?(?:\s+LTS)?$/i);
  if (!match) return null;
  return match[1];
}

/**
 * Evaluate the image independently of provider coverage. Keep this allowlist
 * explicit: a larger version number is not evidence of release or support.
 * Ubuntu 25.10 reached EOL on 2026-07-09; its supported destination is 26.04.
 * https://lists.ubuntu.com/archives/ubuntu-security-announce/2026-July/010877.html
 */
export function validateUbuntuImage(value: string): VPSReadinessCheck {
  const version = parseUbuntuVersion(value);
  const base = { id: "os", label: "Ubuntu image" } as const;
  if (version === ACFS_RECOMMENDED_UBUNTU) {
    return {
      ...base,
      status: "supported",
      message: `Ubuntu ${version} LTS is the recommended fresh image. Confirm it is available in the provider's selected region.`,
    };
  }
  if (version === "22.04" || version === "24.04") {
    return {
      ...base,
      status: "borderline",
      message: `Ubuntu ${version} LTS is supported. The wizard's install command upgrades it in place to Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS (${version === "22.04" ? "22.04 → 24.04 → 26.04" : "24.04 → 26.04"}; roughly 30–60 minutes and a reboot per hop). A fresh Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS image skips that wait.`,
    };
  }
  if (version && version < ACFS_RECOMMENDED_UBUNTU) {
    return {
      ...base,
      status: "unsupported",
      message: `Ubuntu ${version} is not a supported ACFS provisioning image. It is end-of-life or below the supported baseline; choose Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS instead.`,
    };
  }
  return {
    ...base,
    status: "unknown",
    message: `This image is not a reviewed Ubuntu release. Choose Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS, not Debian, an unverified future release, or an ambiguous image label.`,
  };
}

function combineStatuses(checks: VPSReadinessCheck[]): VPSReadinessStatus {
  if (checks.some((check) => check.status === "unsupported")) return "unsupported";
  if (checks.some((check) => check.status === "unknown")) return "unknown";
  if (checks.some((check) => check.status === "borderline")) return "borderline";
  return "supported";
}

function readinessSummary(status: VPSReadinessStatus): string {
  return READINESS_SUMMARIES[status];
}

export function getWorkloadProfile(workloadId: WorkloadId): WorkloadProfile {
  return (
    VPS_WORKLOAD_PROFILES.find((profile) => profile.id === workloadId) ?? VPS_WORKLOAD_PROFILES[1]
  );
}

export function calculateRequiredSpecs(
  agentCount: number,
  workload: WorkloadProfile,
  comfortable: boolean,
): RequiredSpecs {
  const targetSafeAgents = comfortable ? Math.ceil(agentCount / 0.7) : agentCount;
  const rawRamGB = (targetSafeAgents * workload.ramPerAgentGB + 4) / 0.9;
  const rawVcpu = targetSafeAgents * workload.cpuPerAgent;
  const rawStorageGB = 10 + targetSafeAgents * 2;

  return {
    ramGB: roundUpToTier(rawRamGB, RAM_TIERS),
    vCPU: roundUpToTier(rawVcpu, CPU_TIERS),
    storageGB: roundUpToTier(rawStorageGB, STORAGE_TIERS),
  };
}

export function evaluatePlan(
  plan: VPSPlan,
  workload: WorkloadProfile,
  agentCount: number,
): Pick<EvaluatedProviderPlan, "recommendedAgents" | "safeAgents" | "status"> {
  const usableRamGB = Math.max(0, plan.ramGB - Math.max(4, plan.ramGB * 0.1));
  const usableStorageGB = Math.max(0, plan.storageGB - 10);
  const memoryLimitedAgents = Math.floor(usableRamGB / workload.ramPerAgentGB);
  const cpuLimitedAgents = Math.floor(plan.vCPU / workload.cpuPerAgent);
  const diskLimitedAgents = Math.floor(usableStorageGB / 2);
  const safeAgents = Math.min(memoryLimitedAgents, cpuLimitedAgents, diskLimitedAgents);
  const recommendedAgents = safeAgents > 0 ? Math.max(1, Math.floor(safeAgents * 0.7)) : 0;
  const status =
    agentCount <= recommendedAgents ? "pass" : agentCount <= safeAgents ? "warn" : "fail";

  return { recommendedAgents, safeAgents, status };
}

export function evaluateProviderPlans(
  workload: WorkloadProfile,
  agentCount: number,
): EvaluatedProviderPlan[] {
  return VPS_PROVIDERS.flatMap((provider) =>
    (["budget", "recommended"] as const).map((tier) => {
      const plan = provider[tier];
      return {
        providerName: provider.name,
        plan,
        ...evaluatePlan(plan, workload, agentCount),
      };
    }),
  ).sort((a, b) => a.plan.priceUSD - b.plan.priceUSD);
}

export function getProviderPlan(provider: VPSProvider, planName: string): VPSPlan | null {
  const normalizedPlan = normalizeText(planName);
  if (normalizedPlan === "recommended") return provider.recommended;
  if (normalizedPlan === "budget") return provider.budget;

  return (
    ([provider.recommended, provider.budget] as const).find(
      (plan) => normalizeText(plan.name) === normalizedPlan,
    ) ?? null
  );
}

/**
 * Billing guardrails for the selected plan. A commitment term or a cheaper plan
 * that is still enough is information, not a readiness failure, so those stay
 * "supported"; only a cost the table cannot state is "unknown". A cheaper plan
 * is only suggested when it also meets the ACFS RAM recommendation.
 */
export function evaluatePlanCost(
  provider: VPSProvider | null,
  plan: VPSPlan | null,
  workload: WorkloadProfile,
  targetAgents: number,
): VPSReadinessCheck {
  const base = { id: "cost", label: "Monthly cost" } as const;
  if (!provider || !plan) {
    return {
      ...base,
      status: "unknown",
      warnings: ["cost_unknown"],
      message:
        "This plan's cost is not in the ACFS table. Before paying, confirm the monthly price, the billing term (low prices often require a 12-24 month commitment), setup fees, and traffic limits.",
    };
  }

  const warnings: VPSCostWarning[] = [];
  let message = `About $${plan.priceUSD}/month, paid month to month.`;
  if (plan.commitmentMonths) {
    warnings.push("commitment_term");
    message += ` The advertised price of about $${plan.commitmentPriceUSD} needs a ${plan.commitmentMonths}-month term, so check the term and the amount due at checkout.`;
  }

  const cheaper = [provider.budget, provider.recommended].find(
    (candidate) =>
      candidate.priceUSD < plan.priceUSD &&
      !isBelowRamRecommendation(candidate) &&
      evaluatePlan(candidate, workload, targetAgents).status === "pass",
  );
  if (cheaper) {
    warnings.push("oversized");
    message += ` For ${targetAgents} ${workload.label.toLowerCase()} agent${
      targetAgents === 1 ? "" : "s"
    }, ${cheaper.name} (about $${cheaper.priceUSD}/month) is enough.`;
  }

  return { ...base, status: "supported", warnings, message };
}

export function validateVPSReadiness(input: VPSReadinessInput): VPSReadinessResult {
  const provider =
    VPS_PROVIDERS.find((entry) => normalizeText(entry.id) === normalizeText(input.providerId)) ??
    null;
  const workload = getWorkloadProfile(input.workloadId);
  const requestedAgents = Number.isFinite(input.targetAgents) ? input.targetAgents : 10;
  const targetAgents = Math.max(1, Math.floor(requestedAgents));
  const checks: VPSReadinessCheck[] = [];

  if (!provider) {
    checks.push({
      id: "provider",
      label: "Provider",
      status: "unknown",
      message:
        "This provider is not in the ACFS table. Use the calculator specs and verify Ubuntu support, SSH access, and region manually.",
    });
    checks.push({
      id: "plan",
      label: "Plan",
      status: "unknown",
      message:
        "Plan capacity is unknown. Compare RAM, vCPU, and NVMe storage against the recommended host size before purchase.",
    });
    checks.push(evaluatePlanCost(null, null, workload, targetAgents));
    checks.push(validateUbuntuImage(input.ubuntuVersion));
    checks.push({
      id: "region",
      label: "Region",
      status: "unknown",
      message: "Choose the closest region with normal VPS availability.",
    });

    const status = combineStatuses(checks);
    return {
      status,
      summary: readinessSummary(status),
      provider,
      plan: null,
      checks,
    };
  }

  checks.push({
    id: "provider",
    label: "Provider",
    status: "supported",
    message: `${provider.name} is in the ACFS guidance table.`,
  });

  const plan = getProviderPlan(provider, input.planName);
  if (!plan) {
    checks.push({
      id: "plan",
      label: "Plan",
      status: "unknown",
      message: `${provider.name} ${input.planName || "plan"} is not in the ACFS table. Compare its RAM, vCPU, and NVMe storage manually.`,
    });
  } else {
    const capacity = evaluatePlan(plan, workload, targetAgents);
    const capacityStatus: VPSReadinessStatus =
      capacity.status === "pass"
        ? "supported"
        : capacity.status === "warn"
          ? "borderline"
          : "unsupported";
    const belowRecommendation = isBelowRamRecommendation(plan);
    checks.push({
      id: "plan",
      label: "Plan",
      status: belowRecommendation ? "borderline" : "supported",
      message: `${provider.name} ${plan.name} has ${plan.ramGB}GB RAM, ${plan.vCPU} vCPU, and ${plan.storageGB}GB storage.${
        belowRecommendation
          ? ` That is below the ${ACFS_RECOMMENDED_MIN_RAM_GB}GB ACFS recommendation.`
          : ""
      }`,
    });
    checks.push({
      id: "capacity",
      label: "Capacity",
      status: capacityStatus,
      message:
        capacity.status === "pass"
          ? `Comfortable for about ${capacity.recommendedAgents} ${workload.label.toLowerCase()} agents.`
          : capacity.status === "warn"
            ? `Borderline: safe ceiling is about ${capacity.safeAgents} ${workload.label.toLowerCase()} agents, with little headroom.`
            : `Undersized: safe ceiling is about ${capacity.safeAgents} ${workload.label.toLowerCase()} agents.`,
    });
  }
  checks.push(evaluatePlanCost(provider, plan, workload, targetAgents));

  checks.push(validateUbuntuImage(input.ubuntuVersion));

  const normalizedRegion = normalizeText(input.region);
  const region = provider.regionOptions.find(
    (option) =>
      normalizeText(option.id) === normalizedRegion ||
      option.aliases.some((alias) => normalizeText(alias) === normalizedRegion),
  );
  if (!region) {
    checks.push({
      id: "region",
      label: "Region",
      status: "borderline",
      message:
        "This region is not in the ACFS table. Prefer a nearby US, Canada, or EU region when available.",
    });
  } else {
    checks.push({
      id: "region",
      label: "Region",
      status: region.status,
      message: `${region.label}: ${region.note}`,
    });
  }

  const status = combineStatuses(checks);
  return {
    status,
    summary: readinessSummary(status),
    provider,
    plan,
    checks,
  };
}
