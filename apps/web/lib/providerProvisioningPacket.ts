import { buildInstallCommand } from "./commandBuilder";
import { manifestSelectionProfiles } from "./generated/manifest-modules";
import { containsIPAddress, normalizeGitRef, normalizeSSHUsername } from "./inputValidation";
import { type ModuleSelectionInput, resolveModuleSelection } from "./moduleSelection";
import type { InstallMode } from "./userPreferences";
import type {
  EvaluatedProviderPlan,
  PlanStatus,
  RequiredSpecs,
  VPSPlan,
  VPSReadinessCheck,
  VPSReadinessInput,
  VPSReadinessStatus,
  WorkloadId,
} from "./vpsProviders";
import {
  ACFS_RECOMMENDED_UBUNTU,
  calculateRequiredSpecs,
  evaluatePlan,
  getWorkloadProfile,
  PRICING_LAST_UPDATED,
  VPS_PROVIDERS,
  validateUbuntuImage,
  validateVPSReadiness,
} from "./vpsProviders";

export const PROVIDER_PROVISIONING_PACKET_SCHEMA = "acfs.provider-provisioning-packet.v1";
export const PROVIDER_PROVISIONING_PACKET_SCHEMA_VERSION = 1;

// Preserve the v1 command field without offering a root installer for a packet
// that cannot pass image/capacity checks. This refuses safely even when copied
// out of the packet and executed without a consumer checking its stage first.
const PROVISIONING_NOT_READY_COMMAND =
  "printf '%s\\n' 'ACFS install blocked: resolve the provisioning packet readiness checks first.' >&2; false";

export type ProviderProvisioningPacketStage =
  | "draft"
  | "ready_for_manual_provider_checkout"
  | "ready_for_api_provisioning"
  | "provider_server_created"
  | "installer_ready"
  | "verified"
  | "blocked";

export type ProviderProvisioningPacketActor =
  | "acfs-web-wizard"
  | "acfs-installer"
  | "provider-adapter"
  | "operator";

export interface ProviderProvisioningPacketPrivacy {
  supportBundleSafe: true;
  rawProviderCredentialsIncluded: false;
  rawTargetHostIncluded: false;
  rawPrivateKeyIncluded: false;
  rawPrivateKeyPathIncluded: false;
  rawCloudInitIncludedInSupportBundle: false;
  exactInstallCommandIncluded: true;
  targetUsernameMayAppear: true;
  publicSshKeyMaterialMayAppear: true;
  redactedFieldPaths: string[];
  forbiddenFieldNames: string[];
}

export interface ProviderProvisioningPacketProvenance {
  generatedBy: ProviderProvisioningPacketActor;
  generatedAt: string;
  sourceRef: string;
  wizardStep: "rent-vps" | "run-installer" | "provider-adapter";
  readinessSource: "validateVPSReadiness";
  capacitySource: "calculateRequiredSpecs/evaluatePlan";
  pricingLastUpdated: string;
}

export interface ProviderProvisioningPacketProvider {
  id: string;
  name: string;
  productUrl: string;
  automationLevel: "manual" | "cloud_init_only" | "api_supported";
  manualCheckoutRequired: boolean;
  manualStepsRemaining: string[];
}

export interface ProviderProvisioningPacketRegion {
  id: string;
  label: string;
  readinessStatus: Extract<VPSReadinessStatus, "supported" | "borderline" | "unknown">;
  providerSpecificCode?: string;
}

export interface ProviderProvisioningPacketSize {
  planName: string;
  ramGB: number;
  vCPU: number;
  storageGB: number;
  priceUSD?: number;
  sourcePlan: VPSPlan | null;
}

export interface ProviderProvisioningPacketOsImage {
  distribution: "ubuntu";
  version: string;
  minimumVersion: string;
  preferredVersions: string[];
  readinessStatus: VPSReadinessStatus;
  providerImageId?: string;
}

export interface ProviderProvisioningPacketAccess {
  username: string;
  rootLoginExpected: boolean;
  sshPublicKeyLabel: string;
  sshPublicKeyFingerprint?: string;
  sshPublicKeyMaterial?: string;
  sshPrivateKeyIncluded: false;
  sshPrivateKeyPathIncluded: false;
}

export interface ProviderProvisioningPacketCloudInit {
  mode: "none" | "manual_paste" | "provider_user_data" | "api_user_data";
  userDataIncluded: boolean;
  userDataSha256?: string;
  templateRef?: string;
  redactedPreview?: string;
  notes: string[];
}

export interface ProviderProvisioningPacketInstall {
  mode: InstallMode;
  sourceRef: string;
  command: string;
  commandRunLocation: "vps-root-shell" | "cloud-init" | "provider-api";
  moduleSelection?: ModuleSelectionInput;
}

export interface ProviderProvisioningPacketVerificationCommand {
  id: string;
  label: string;
  command: string;
  runLocation: "local" | "vps";
  expectedStatus: "pass" | "warn" | "fail";
  supportBundleSafe: boolean;
}

export interface ProviderProvisioningPacketExpectedArtifact {
  id: string;
  pathPattern: string;
  producedBy: "provider" | "installer" | "operator";
  supportBundleSafe: boolean;
  redactionRequired: boolean;
}

export interface ProviderProvisioningPacketCompatibility {
  workloadId: WorkloadId;
  targetAgents: number;
  requiredSpecs: RequiredSpecs;
  selectedPlanStatus: PlanStatus | "unknown";
  selectedPlanSafeAgents: number | null;
  selectedPlanRecommendedAgents: number | null;
  readinessStatus: VPSReadinessStatus;
  readinessChecks: VPSReadinessCheck[];
}

export interface ProviderProvisioningPacket {
  schema: typeof PROVIDER_PROVISIONING_PACKET_SCHEMA;
  schemaVersion: typeof PROVIDER_PROVISIONING_PACKET_SCHEMA_VERSION;
  stage: ProviderProvisioningPacketStage;
  privacy: ProviderProvisioningPacketPrivacy;
  provenance: ProviderProvisioningPacketProvenance;
  provider: ProviderProvisioningPacketProvider;
  region: ProviderProvisioningPacketRegion;
  size: ProviderProvisioningPacketSize;
  osImage: ProviderProvisioningPacketOsImage;
  access: ProviderProvisioningPacketAccess;
  cloudInit: ProviderProvisioningPacketCloudInit;
  install: ProviderProvisioningPacketInstall;
  compatibility: ProviderProvisioningPacketCompatibility;
  verificationCommands: ProviderProvisioningPacketVerificationCommand[];
  expectedArtifacts: ProviderProvisioningPacketExpectedArtifact[];
}

export interface ProviderProvisioningPacketInput extends VPSReadinessInput {
  installMode: InstallMode;
  sourceRef: string | null;
  username: string;
  moduleSelection?: ModuleSelectionInput;
  targetHost?: string;
  sshPublicKeyLabel?: string;
  sshPublicKeyFingerprint?: string;
  sshPublicKeyMaterial?: string;
  generatedAt?: string;
}

interface ProviderPacketPreset {
  id: string;
  name: string;
  productUrl: string;
  automationLevel: ProviderProvisioningPacketProvider["automationLevel"];
  cloudInitMode: ProviderProvisioningPacketCloudInit["mode"];
  cloudInitTemplateRef?: string;
}

export const PROVIDER_PACKET_REQUIRED_FIELD_PATHS = [
  "schema",
  "schemaVersion",
  "stage",
  "privacy.redactedFieldPaths",
  "privacy.forbiddenFieldNames",
  "provenance.generatedBy",
  "provenance.generatedAt",
  "provenance.sourceRef",
  "provider.id",
  "provider.name",
  "provider.automationLevel",
  "provider.manualStepsRemaining",
  "region.id",
  "region.readinessStatus",
  "size.planName",
  "size.ramGB",
  "size.vCPU",
  "size.storageGB",
  "osImage.distribution",
  "osImage.version",
  "access.username",
  "access.sshPublicKeyLabel",
  "access.sshPrivateKeyIncluded",
  "access.sshPrivateKeyPathIncluded",
  "cloudInit.mode",
  "cloudInit.userDataIncluded",
  "install.mode",
  "install.sourceRef",
  "install.command",
  "compatibility.workloadId",
  "compatibility.targetAgents",
  "compatibility.requiredSpecs",
  "compatibility.readinessStatus",
  "verificationCommands",
  "expectedArtifacts",
] as const;

export const PROVIDER_PACKET_FORBIDDEN_FIELD_NAMES = [
  "api_key",
  "apiToken",
  "authorization",
  "credential",
  "dashboardCookie",
  "home",
  "hostname",
  "ip",
  "password",
  "privateKey",
  "private_key",
  "provider_api_key",
  "secret",
  "sshKeyPath",
  "sshPrivateKey",
  "token",
] as const;

export const PROVIDER_PACKET_REDACTED_FIELD_PATHS = [
  "targetHost.address",
  "provider.accountId",
  "provider.orderId",
  "provider.projectId",
  "provider.dashboardSession",
  "access.sshPrivateKey",
  "access.sshPrivateKeyPath",
  "access.providerToken",
  "cloudInit.rawUserData",
  "cloudInit.rawRenderedTemplate",
  "install.environment",
  "provenance.operatorLocalPath",
] as const;

export const PROVIDER_PACKET_SUPPORT_BUNDLE_SAFE_PATHS = [
  "schema",
  "schemaVersion",
  "stage",
  "provenance.generatedBy",
  "provenance.sourceRef",
  "provenance.readinessSource",
  "provenance.capacitySource",
  "provider.id",
  "provider.name",
  "provider.automationLevel",
  "region.id",
  "region.readinessStatus",
  "size.planName",
  "size.ramGB",
  "size.vCPU",
  "size.storageGB",
  "osImage.distribution",
  "osImage.version",
  "access.username",
  "access.sshPublicKeyLabel",
  "access.sshPublicKeyFingerprint",
  "cloudInit.mode",
  "cloudInit.userDataSha256",
  "install.mode",
  "install.sourceRef",
  "compatibility.workloadId",
  "compatibility.targetAgents",
  "compatibility.selectedPlanStatus",
  "compatibility.readinessStatus",
  "verificationCommands[].id",
  "expectedArtifacts[].id",
  "expectedArtifacts[].pathPattern",
] as const;

export const PROVIDER_PACKET_EXPECTED_ARTIFACTS = [
  {
    id: "provider-order-confirmation",
    pathPattern: "provider-console://orders/<redacted-order-id>",
    producedBy: "provider",
    supportBundleSafe: false,
    redactionRequired: true,
  },
  {
    id: "installer-log",
    pathPattern: "~/.acfs/logs/install-*.log",
    producedBy: "installer",
    supportBundleSafe: true,
    redactionRequired: true,
  },
  {
    id: "support-report",
    pathPattern: "~/.acfs/support/<run>/diagnostics/support-report.md",
    producedBy: "installer",
    supportBundleSafe: true,
    redactionRequired: true,
  },
  {
    id: "support-manifest",
    pathPattern: "~/.acfs/support/<run>/diagnostics/manifest.json",
    producedBy: "installer",
    supportBundleSafe: true,
    redactionRequired: true,
  },
] as const satisfies readonly ProviderProvisioningPacketExpectedArtifact[];

export const PROVIDER_PACKET_BASE_VERIFICATION_COMMANDS = [
  {
    id: "ssh-root",
    label: "Root SSH reaches the new VPS",
    command: "ssh root@YOUR_VPS_IP",
    runLocation: "local",
    expectedStatus: "pass",
    supportBundleSafe: false,
  },
  {
    id: "installer",
    label: "ACFS installer exits successfully",
    command: "ACFS_INSTALL_COMMAND_FROM_PACKET",
    runLocation: "vps",
    expectedStatus: "pass",
    supportBundleSafe: true,
  },
  {
    id: "doctor",
    label: "ACFS doctor passes or reports only documented warnings",
    command: "acfs doctor",
    runLocation: "vps",
    expectedStatus: "pass",
    supportBundleSafe: true,
  },
  {
    id: "support-bundle",
    label: "Redacted support bundle can be produced",
    command: "acfs support-bundle",
    runLocation: "vps",
    expectedStatus: "pass",
    supportBundleSafe: true,
  },
] as const satisfies readonly ProviderProvisioningPacketVerificationCommand[];

const CLOUD_INIT_MANUAL_STEP = "Paste the ACFS cloud-init template when using cloud-init mode.";
const HETZNER_CLOUD_INIT_TEMPLATE = "scripts/providers/hetzner-cloud-init.yml";

export const PROVIDER_PACKET_MANUAL_STEPS_BY_PROVIDER: Record<string, string[]> = {
  contabo: [
    "Log in to the provider console and choose the ACFS-recommended VPS product.",
    "Select the desired region and Ubuntu image from the provider UI.",
    "Use the provider password flow, keep root as the initial login user, and save the temporary VPS root password.",
    "Complete checkout and payment manually.",
    "Copy the assigned host address into the wizard; do not store it in a support-safe packet projection.",
  ],
  ovh: [
    "Log in to the provider console and choose the ACFS-recommended VPS product.",
    "Select the desired region and Ubuntu image from the provider UI.",
    "Choose password authentication if asked, skip the provider SSH key section for now, and save the temporary password for the ubuntu user from the delivery email.",
    "Complete checkout and payment manually.",
    "Copy the assigned host address into the wizard; do not store it in a support-safe packet projection.",
  ],
  hetzner: [
    "Create or choose a Hetzner Cloud project manually.",
    "Select an Ubuntu image and a server type that meets the packet capacity warning.",
    "Attach the public SSH key in the provider console.",
    CLOUD_INIT_MANUAL_STEP,
    "Complete checkout and payment manually.",
    "Copy the assigned host address into the wizard; do not store it in a support-safe packet projection.",
  ],
  other: [
    `Verify the provider offers SSH access, Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS, and enough RAM, CPU, and NVMe storage.`,
    "Complete account, checkout, and payment steps manually.",
    "Record the assigned host address outside the support-safe packet projection.",
  ],
};

export function manualStepsForProvider(
  providerId: string,
  cloudInitMode?: ProviderProvisioningPacketCloudInit["mode"],
): string[] {
  const steps =
    PROVIDER_PACKET_MANUAL_STEPS_BY_PROVIDER[providerId] ??
    PROVIDER_PACKET_MANUAL_STEPS_BY_PROVIDER.other;
  return steps.map((step) =>
    step === CLOUD_INIT_MANUAL_STEP && cloudInitMode === "none"
      ? "Leave cloud-init user data blank. After resolving readiness checks and connecting through SSH, run this packet's exact installer command manually."
      : step,
  );
}

const PROVIDER_PACKET_PRESETS: Record<string, ProviderPacketPreset> = {
  hetzner: {
    id: "hetzner",
    name: "Hetzner",
    productUrl: "https://www.hetzner.com/cloud/",
    automationLevel: "cloud_init_only",
    cloudInitMode: "manual_paste",
    cloudInitTemplateRef: HETZNER_CLOUD_INIT_TEMPLATE,
  },
};

function collapsePacketText(value: string): string {
  return value
    .replace(/[\u0000-\u001f\u007f]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function hasSensitivePacketMarker(value: string): boolean {
  if (/-----begin [a-z ]*private key-----/i.test(value)) return true;
  if (/^[a-z][a-z0-9+.-]*:\/\/[^/\s:@]+:[^@\s]+@/i.test(value)) return true;
  if (/\bbearer\s+\S+/i.test(value)) return true;
  if (/\b(?:sk|pk)_(?:live|test)_[A-Za-z0-9_=-]+\b/i.test(value)) return true;
  if (
    /\b(?:github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9_-]{20,})\b/.test(
      value,
    )
  ) {
    return true;
  }
  if (
    /\b(?:AIza[0-9A-Za-z_-]{20,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|sbp_[0-9A-Za-z_-]{16,}|shpat_[0-9A-Za-z_-]{16,}|rk_(?:live|test)_[0-9A-Za-z_-]{16,})\b/.test(
      value,
    )
  ) {
    return true;
  }
  if (
    /(?:token|api[_-]?key|secret|password|private[_-]?key|cookie|session|credential|client[_-]?secret|webhook[_-]?secret|vault[_-]?token)/i.test(
      value,
    )
  ) {
    return true;
  }
  if (containsIPAddress(value)) return true;
  return false;
}

function safePacketGeneratedAt(value: string | null | undefined): string {
  const candidate = value?.trim() ?? "";
  if (candidate) {
    const parsed = new Date(candidate);
    if (!Number.isNaN(parsed.getTime()) && parsed.toISOString() === candidate) {
      return candidate;
    }
  }
  return new Date().toISOString();
}

function looksSensitivePacketText(value: string): boolean {
  if (hasSensitivePacketMarker(value)) return true;
  const compact = value.replace(/[^A-Za-z0-9]/g, "");
  return compact.length >= 40 && /[A-Za-z]/.test(compact) && /[0-9]/.test(compact);
}

function safePacketText(
  value: string | null | undefined,
  fallback: string,
  maxLength = 80,
): string {
  const collapsed = collapsePacketText(value ?? "");
  if (!collapsed || looksSensitivePacketText(collapsed)) return fallback;
  return collapsed.slice(0, maxLength);
}

function safePacketSlug(value: string | null | undefined, fallback: string): string {
  const slug = safePacketText(value, fallback, 80)
    .toLowerCase()
    .replace(/[^a-z0-9._-]+/g, "-")
    .replace(/^[._-]+|[._-]+$/g, "")
    .slice(0, 64);
  return slug || fallback;
}

function safePacketUbuntuVersion(value: string | null | undefined): string {
  const collapsed = collapsePacketText(value ?? "");
  if (!collapsed || looksSensitivePacketText(collapsed)) return "unknown";
  // Validate the whole label before normalizing. Redaction and missing input
  // must not manufacture a supported image or strip "Debian" off its label.
  if (validateUbuntuImage(collapsed).status === "unknown") return "unknown";
  return collapsed.match(/\d{2}\.(?:04|10)/)?.[0] ?? "unknown";
}

function safeSshPublicKeyFingerprint(value: string | null | undefined): string | undefined {
  const collapsed = collapsePacketText(value ?? "");
  if (!collapsed || collapsed.length > 140) return undefined;
  if (hasSensitivePacketMarker(collapsed)) return undefined;
  if (/^SHA256:[A-Za-z0-9+/=]{20,80}$/.test(collapsed)) return collapsed;
  if (/^MD5:(?:[A-Fa-f0-9]{2}:){15}[A-Fa-f0-9]{2}$/.test(collapsed)) return collapsed;
  return undefined;
}

function safeSshPublicKeyMaterial(value: string | null | undefined): string | undefined {
  const collapsed = collapsePacketText(value ?? "");
  if (!collapsed || collapsed.length > 8192) return undefined;
  if (hasSensitivePacketMarker(collapsed)) return undefined;

  const match = collapsed.match(
    /^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(?:256|384|521)|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)\s+([A-Za-z0-9+/]+={0,3})(?:\s+(.+))?$/,
  );
  if (!match) return undefined;

  const comment = match[3] ?? "";
  if (comment && looksSensitivePacketText(comment)) return undefined;
  return collapsed;
}

function safePacketModuleSelection(
  value: ModuleSelectionInput | undefined,
): ModuleSelectionInput | undefined {
  if (value === undefined) return undefined;
  // Missing or invalid selectors cannot be sanitized away: dropping --only or
  // --skip can turn the reviewed subset into a full root-context installation.
  // Keep errors generic so malformed selector values cannot leak credentials.
  const invalidSelection = "Cannot create a provisioning packet with an invalid module selection.";
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new Error(invalidSelection);
  }
  const prototype = Object.getPrototypeOf(value);
  if (prototype !== Object.prototype && prototype !== null) throw new Error(invalidSelection);

  // Project only recognized fields for support safety, preserving their values
  // for the canonical validator. Reading descriptors never invokes accessors
  // on untrusted selectors or extra private metadata.
  const fields = Object.getOwnPropertyDescriptors(value);
  const projected: Record<string, unknown> = {};
  for (const key of [
    "profile", "onlyModules", "onlyPhases", "skipModules", "skipTags", "skipCategories", "noDeps",
  ] as const) {
    const field = fields[key];
    if (!field) continue;
    if (!field.enumerable || !("value" in field)) throw new Error(invalidSelection);
    projected[key] = field.value;
  }
  if (!resolveModuleSelection(projected as ModuleSelectionInput).ok) {
    throw new Error(invalidSelection);
  }
  // Detach the reviewed selectors from caller-owned arrays so later edits
  // cannot make the packet's scope disagree with its already-built command.
  const moduleSelection = Object.fromEntries(
    Object.entries(projected)
      .filter(([, entry]) => entry !== undefined)
      .map(([key, entry]) => [key, Array.isArray(entry) ? [...entry] : entry]),
  ) as ModuleSelectionInput;
  return Object.keys(moduleSelection).length ? moduleSelection : undefined;
}

function readinessCheckStatus(
  checks: VPSReadinessCheck[],
  id: VPSReadinessCheck["id"],
): VPSReadinessStatus {
  return checks.find((check) => check.id === id)?.status ?? "unknown";
}

function providerPresetFor(providerId: string): ProviderPacketPreset {
  const normalizedProviderId = safePacketSlug(providerId, "other");
  const provider = VPS_PROVIDERS.find((entry) => entry.id === normalizedProviderId);
  if (provider) {
    return {
      id: provider.id,
      name: provider.name,
      productUrl: provider.url,
      automationLevel: "manual",
      cloudInitMode: "none",
    };
  }

  return (
    PROVIDER_PACKET_PRESETS[normalizedProviderId] ?? {
      id: normalizedProviderId || "other",
      name:
        normalizedProviderId === "other" || !normalizedProviderId
          ? "Other provider"
          : safePacketText(providerId, "Other provider"),
      productUrl: "",
      automationLevel: "manual",
      cloudInitMode: "none",
    }
  );
}

function stageForPacket(
  readinessStatus: VPSReadinessStatus,
  automationLevel: ProviderProvisioningPacketProvider["automationLevel"],
  osReadiness: VPSReadinessStatus,
): ProviderProvisioningPacketStage {
  if (readinessStatus === "unsupported") return "blocked";
  if (readinessStatus === "unknown" || osReadiness !== "supported") return "draft";
  if (automationLevel === "api_supported") return "ready_for_api_provisioning";
  return "ready_for_manual_provider_checkout";
}

function evaluatedSelectedPlan(
  plan: VPSPlan | null,
  workloadId: WorkloadId,
  targetAgents: number,
): Pick<EvaluatedProviderPlan, "recommendedAgents" | "safeAgents" | "status"> | null {
  if (!plan) return null;
  return evaluatePlan(plan, getWorkloadProfile(workloadId), targetAgents);
}

function buildVerificationCommands(
  installCommand: string,
  installAllowed: boolean,
  hasDoctor: boolean,
): ProviderProvisioningPacketVerificationCommand[] {
  return PROVIDER_PACKET_BASE_VERIFICATION_COMMANDS
    .filter((command) => hasDoctor || (command.id !== "doctor" && command.id !== "support-bundle"))
    .map((command) => ({
      ...command,
      command: command.id === "installer" ? installCommand : command.command,
      expectedStatus: command.id === "installer" && !installAllowed ? "fail" : command.expectedStatus,
    }));
}

function buildCloudInit(
  preset: ProviderPacketPreset,
  installAllowed: boolean,
  installation: Pick<ProviderProvisioningPacketInput,
    "installMode" | "sourceRef" | "username" | "ubuntuVersion" | "moduleSelection">,
): ProviderProvisioningPacketCloudInit {
  if (!installAllowed) {
    return {
      mode: "none",
      userDataIncluded: false,
      notes: [
        "Resolve the provisioning packet readiness checks before submitting cloud-init user-data or running ACFS.",
      ],
    };
  }
  const userDataIncluded = preset.cloudInitMode !== "none";
  if (userDataIncluded) {
    const selection = installation.moduleSelection;
    const profile = manifestSelectionProfiles.find((entry) => entry.id === selection?.profile);
    // The supplied template is a fixed, reviewed recipe, not rendered from the
    // packet. Only no-selector/default profiles preserve its full-install
    // behavior; expanding --only to the same IDs would still change which
    // optional module failures are fatal. Keep this contract with the template.
    const templateCompatible =
      preset.cloudInitTemplateRef === HETZNER_CLOUD_INIT_TEMPLATE &&
      installation.installMode === "vibe" &&
      installation.sourceRef === "main" &&
      installation.username === "ubuntu" &&
      installation.ubuntuVersion === "26.04" &&
      (!profile || (
        profile.onlyModules.length === 0 && profile.onlyPhases.length === 0 &&
        (!profile.mode || profile.mode === "vibe")
      )) &&
      !selection?.noDeps &&
      !selection?.onlyModules?.length &&
      !selection?.onlyPhases?.length &&
      !selection?.skipModules?.length &&
      !selection?.skipTags?.length &&
      !selection?.skipCategories?.length;
    if (!templateCompatible) {
      return {
        mode: "none",
        userDataIncluded: false,
        notes: [
          "The supplied cloud-init template installs the full default stack as ubuntu in vibe mode from main on a fresh Ubuntu 26.04 image. It cannot apply this packet's custom choices.",
          "Leave provider user data blank and run the exact installer command manually from the VPS root SSH session to preserve this packet's choices.",
        ],
      };
    }
  }
  return {
    mode: preset.cloudInitMode,
    userDataIncluded,
    templateRef: preset.cloudInitTemplateRef,
    redactedPreview: userDataIncluded
      ? "ACFS cloud-init user-data available as a template reference; raw rendered user-data is excluded from support-safe packets."
      : undefined,
    notes: userDataIncluded
      ? ["Paste or submit only after reviewing the generated user-data in the provider console."]
      : ["Run the exact installer command manually from the VPS root SSH session."],
  };
}

export function buildProviderProvisioningPacket(
  input: ProviderProvisioningPacketInput,
): ProviderProvisioningPacket {
  const rawProviderId = safePacketText(input.providerId, "other");
  const providerId = safePacketSlug(rawProviderId, "other");
  const planName = safePacketText(input.planName, "custom plan");
  const ubuntuVersion = safePacketUbuntuVersion(input.ubuntuVersion);
  const regionId = safePacketSlug(input.region, "not-listed");
  const regionLabel = safePacketText(input.region, "Not listed");
  const sshPublicKeyLabel = safePacketText(input.sshPublicKeyLabel, "acfs_ed25519.pub", 120);
  const sshPublicKeyFingerprint = safeSshPublicKeyFingerprint(input.sshPublicKeyFingerprint);
  const sshPublicKeyMaterial = safeSshPublicKeyMaterial(input.sshPublicKeyMaterial);
  const preset = providerPresetFor(rawProviderId || providerId);
  const requestedAgents = Number.isFinite(input.targetAgents) ? input.targetAgents : 10;
  const targetAgents = Math.max(1, Math.floor(requestedAgents));
  const targetUsername = normalizeSSHUsername(input.username) ?? "ubuntu";
  const readiness = validateVPSReadiness({
    providerId,
    planName,
    ubuntuVersion,
    region: regionId,
    targetAgents,
    workloadId: input.workloadId,
  });
  const workload = getWorkloadProfile(input.workloadId);
  const requiredSpecs = calculateRequiredSpecs(targetAgents, workload, true);
  const selectedPlan = evaluatedSelectedPlan(readiness.plan, input.workloadId, targetAgents);
  const sourceRef = normalizeGitRef(input.sourceRef) ?? "main";
  const moduleSelection = safePacketModuleSelection(input.moduleSelection);
  // The public acfs CLI, including support-bundle, is supplied by acfs.doctor.
  // Derive availability from the validated plan, including explicit skips and
  // guided setup prerequisites, without broadening the requested installation.
  const hasDoctor = resolveModuleSelection(moduleSelection).included.some(
    (entry) => entry.id === "acfs.doctor",
  );
  const regionReadiness = readinessCheckStatus(readiness.checks, "region");
  const osReadiness = readinessCheckStatus(readiness.checks, "os");
  const installAllowed = readiness.status !== "unsupported" && osReadiness === "supported";
  const installCommand = installAllowed
    ? buildInstallCommand(
        input.installMode,
        sourceRef === "main" ? null : sourceRef,
        targetUsername,
        moduleSelection,
      )
    : PROVISIONING_NOT_READY_COMMAND;
  const cloudInit = buildCloudInit(preset, installAllowed, {
    installMode: input.installMode,
    sourceRef,
    username: targetUsername,
    ubuntuVersion,
    moduleSelection,
  });

  return {
    schema: PROVIDER_PROVISIONING_PACKET_SCHEMA,
    schemaVersion: PROVIDER_PROVISIONING_PACKET_SCHEMA_VERSION,
    stage: stageForPacket(readiness.status, preset.automationLevel, osReadiness),
    privacy: {
      supportBundleSafe: true,
      rawProviderCredentialsIncluded: false,
      rawTargetHostIncluded: false,
      rawPrivateKeyIncluded: false,
      rawPrivateKeyPathIncluded: false,
      rawCloudInitIncludedInSupportBundle: false,
      exactInstallCommandIncluded: true,
      targetUsernameMayAppear: true,
      publicSshKeyMaterialMayAppear: true,
      redactedFieldPaths: [...PROVIDER_PACKET_REDACTED_FIELD_PATHS],
      forbiddenFieldNames: [...PROVIDER_PACKET_FORBIDDEN_FIELD_NAMES],
    },
    provenance: {
      generatedBy: "acfs-web-wizard",
      generatedAt: safePacketGeneratedAt(input.generatedAt),
      sourceRef,
      wizardStep: "run-installer",
      readinessSource: "validateVPSReadiness",
      capacitySource: "calculateRequiredSpecs/evaluatePlan",
      pricingLastUpdated: PRICING_LAST_UPDATED,
    },
    provider: {
      id: preset.id,
      name: preset.name,
      productUrl: preset.productUrl,
      automationLevel: preset.automationLevel,
      manualCheckoutRequired: true,
      manualStepsRemaining: manualStepsForProvider(preset.id, cloudInit.mode),
    },
    region: {
      id: regionId,
      label: regionLabel,
      readinessStatus: regionReadiness === "unsupported" ? "unknown" : regionReadiness,
      providerSpecificCode: regionId === "not-listed" ? undefined : regionId,
    },
    size: {
      planName,
      ramGB: readiness.plan?.ramGB ?? requiredSpecs.ramGB,
      vCPU: readiness.plan?.vCPU ?? requiredSpecs.vCPU,
      storageGB: readiness.plan?.storageGB ?? requiredSpecs.storageGB,
      priceUSD: readiness.plan?.priceUSD,
      sourcePlan: readiness.plan,
    },
    osImage: {
      distribution: "ubuntu",
      version: ubuntuVersion,
      minimumVersion: readiness.provider?.readiness.minimumUbuntu ?? "22.04",
      preferredVersions: readiness.provider?.readiness.preferredUbuntuVersions ?? [
        ACFS_RECOMMENDED_UBUNTU,
      ],
      readinessStatus: osReadiness,
    },
    access: {
      username: targetUsername,
      rootLoginExpected: true,
      sshPublicKeyLabel,
      sshPublicKeyFingerprint,
      sshPublicKeyMaterial,
      sshPrivateKeyIncluded: false,
      sshPrivateKeyPathIncluded: false,
    },
    cloudInit,
    install: {
      mode: input.installMode,
      sourceRef,
      command: installCommand,
      commandRunLocation: cloudInit.mode === "none" ? "vps-root-shell" : "cloud-init",
      moduleSelection,
    },
    compatibility: {
      workloadId: input.workloadId,
      targetAgents,
      requiredSpecs,
      selectedPlanStatus: selectedPlan?.status ?? "unknown",
      selectedPlanSafeAgents: selectedPlan?.safeAgents ?? null,
      selectedPlanRecommendedAgents: selectedPlan?.recommendedAgents ?? null,
      readinessStatus: readiness.status,
      readinessChecks: readiness.checks,
    },
    verificationCommands: buildVerificationCommands(installCommand, installAllowed, hasDoctor),
    expectedArtifacts: PROVIDER_PACKET_EXPECTED_ARTIFACTS.filter(
      (artifact) => hasDoctor || (artifact.id !== "support-report" && artifact.id !== "support-manifest"),
    ),
  };
}

export function serializeProviderProvisioningPacketJson(
  packet: ProviderProvisioningPacket,
): string {
  return `${JSON.stringify(packet, null, 2)}\n`;
}
