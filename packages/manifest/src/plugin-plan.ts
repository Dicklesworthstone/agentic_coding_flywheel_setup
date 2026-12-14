/** Deterministic, explicit selection for reviewed target-user plugin installs. */
import { createHash } from "node:crypto";
import type { CopyAssetRecipe, ReleaseArtifactRecipe } from "./types.js";

export interface PluginPlanTarget {
  os: string;
  version: string;
  arch: string;
  libc: string;
}
export interface PluginPlanProvenance {
  packageId: string;
  version: string;
  sourceCommit: string;
  pluginSha256: string;
}
/** A declared member of the exact reviewed archive, never a loose host file. */
export type PluginCopyAsset = CopyAssetRecipe;
export type PluginReleaseArtifact = ReleaseArtifactRecipe;
/** Files from archives and HTTPS share one owned placement and verification policy. */
export type PluginFilePlacement = Pick<CopyAssetRecipe, "assetId" | "targetPath" | "mode" | "sha256" | "sizeBytes">;
/** Structural subset of the canonical Module; callers must validate it first. */
export interface PlannablePluginModule {
  id: string;
  phase?: number;
  run_as: string;
  enabled_by_default: boolean;
  dependencies?: string[];
  install: string[];
  verify: string[];
  plugin?: PluginPlanProvenance;
  verified_installer?: {
    tool: string;
    url?: string;
    runner: string;
    args?: string[];
    env?: string[];
    fallback_url?: string;
  };
  copy_asset?: PluginCopyAsset;
  release_artifact?: PluginReleaseArtifact;
}
export interface PluginPlanPrerequisite {
  id: string;
  phase?: number;
  dependencies?: string[];
  verify: string[];
}
export interface PluginInstallerAction {
  id: string;
  installer: { tool: string; url: string; sha256: string; runner: "bash" | "sh"; args: string[] };
  asset?: never;
  artifact?: never;
  verify: string[];
}
export interface PluginAssetAction {
  id: string;
  installer?: never;
  asset: PluginCopyAsset;
  artifact?: never;
  verify: string[];
}
export interface PluginArtifactAction {
  id: string;
  installer?: never;
  asset?: never;
  artifact: PluginReleaseArtifact;
  verify: string[];
}
export type PluginInstallAction = PluginInstallerAction | PluginAssetAction | PluginArtifactAction;
export interface PluginInstallPlan {
  schema: "acfs.plugin-install-plan.v1";
  package: PluginPlanProvenance;
  target: PluginPlanTarget;
  trust: {
    manifestSha256: string;
    checksumsSha256: string;
    /** Required by the production reviewed loader; optional for synthetic in-process plans. */
    reviewSha256?: string;
    /** The validity interval from that exact external review, bound into the plan hash. */
    reviewValidity?: { reviewedAt: string; expiresAt: string };
  };
  requested: string[];
  skipped: string[];
  dependencyIds: string[];
  prerequisites: Array<{ id: string; verify: string[] }>;
  actions: PluginInstallAction[];
  planSha256: string;
}
export interface PluginPlanInput {
  modules: readonly PlannablePluginModule[];
  firstPartyModules: readonly PluginPlanPrerequisite[];
  installers: Record<string, { url: string; sha256: string }>;
  target: PluginPlanTarget;
  trust: PluginInstallPlan["trust"];
  only: readonly string[];
  skip?: readonly string[];
}
export class PluginPlanError extends Error {
  readonly code = "plugin_install_plan_invalid";
  constructor(message: string) {
    super(message);
    this.name = "PluginPlanError";
  }
}
const ID = /^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*$/;
const HEX = /^[a-f0-9]{64}$/i;
const LIMIT = 1024;
/** Portable archive paths have no alternate spelling or directory traversal. */
export function isPluginAssetPath(value: unknown): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= 1024 &&
    value.split("/").every((part) => part.length > 0 && part.length <= 255 &&
      /^[A-Za-z0-9_][A-Za-z0-9._-]*$/.test(part));
}
export function isPluginFilePlacement(value: unknown): value is PluginFilePlacement {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const asset = value as PluginFilePlacement;
  return typeof asset.assetId === "string" && /^[A-Za-z0-9_][A-Za-z0-9._-]{0,63}$/.test(asset.assetId) &&
    isPluginAssetPath(asset.targetPath) && ["0644", "0755"].includes(asset.mode) &&
    typeof asset.sha256 === "string" && HEX.test(asset.sha256) &&
    Number.isSafeInteger(asset.sizeBytes) && asset.sizeBytes >= 0 && asset.sizeBytes <= 64 * 1024 * 1024;
}
export function isPluginCopyAsset(value: unknown): value is PluginCopyAsset {
  if (!isPluginFilePlacement(value)) return false;
  const asset = value as PluginCopyAsset;
  return isPluginAssetPath(asset.sourcePath) && asset.sourcePath.length <= 255 &&
    asset.sourcePath.startsWith("assets/") && asset.sizeBytes <= 8 * 1024 * 1024;
}
export function isPluginReleaseArtifact(value: unknown): value is PluginReleaseArtifact {
  if (!isPluginFilePlacement(value)) return false;
  const artifact = value as PluginReleaseArtifact;
  if (artifact.format !== "raw" || artifact.sizeBytes < 1 || typeof artifact.url !== "string" ||
    artifact.url.length > 4096 || !artifact.url.startsWith("https://") ||
    /[\x00-\x20\x7f\\#]/.test(artifact.url) || /^https:\/\/[^/?#]*@/.test(artifact.url)) return false;
  try {
    const url = new URL(artifact.url);
    return url.protocol === "https:" && !url.username && !url.password && !url.hash;
  } catch {
    return false;
  }
}
function refuse(message: string): never {
  throw new PluginPlanError(message);
}

/** Shared interval contract for execution and cached entrypoints; no clock or I/O effects. */
export function pluginReviewValidityBounds(
  trust: PluginInstallPlan["trust"],
): { reviewedAt: number; expiresAt: number } | undefined {
  const validity = trust.reviewValidity;
  if (trust.reviewSha256 === undefined && validity === undefined) return undefined;
  if (
    typeof trust.reviewSha256 !== "string" || !HEX.test(trust.reviewSha256) ||
    !validity || typeof validity !== "object" || Array.isArray(validity) ||
    Object.keys(validity).sort().join(",") !== "expiresAt,reviewedAt"
  ) {
    return refuse("An external review digest requires its exact validity interval");
  }
  const timestamp = (value: unknown): number => {
    if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value))
      return refuse("Review validity must use canonical UTC timestamps");
    const milliseconds = Date.parse(value);
    if (!Number.isFinite(milliseconds)) return refuse("Review validity timestamp is invalid");
    const canonical = new Date(milliseconds).toISOString();
    if (value !== canonical && value !== canonical.replace(".000Z", "Z"))
      return refuse("Review validity timestamp is invalid");
    return milliseconds;
  };
  const reviewedAt = timestamp(validity.reviewedAt);
  const expiresAt = timestamp(validity.expiresAt);
  if (expiresAt <= reviewedAt) return refuse("Review expiry must be later than its approval time");
  return { reviewedAt, expiresAt };
}

function compare(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}
function selections(value: readonly string[], label: string): string[] {
  if (
    !Array.isArray(value) ||
    value.length > LIMIT ||
    value.some((id) => typeof id !== "string" || !ID.test(id))
  ) {
    return refuse(`${label} must be a bounded array of exact module IDs`);
  }
  if (new Set(value).size !== value.length) return refuse(`${label} contains duplicate module IDs`);
  return [...value].sort(compare);
}
function frozen<T>(value: T): T {
  if (value && typeof value === "object") {
    for (const child of Object.values(value)) frozen(child);
    Object.freeze(value);
  }
  return value;
}

/** Plans are data, not authority. The CLI reloads archive/review/trust on every run. */
export function buildPluginInstallPlan(input: PluginPlanInput): PluginInstallPlan {
  const requested = selections(input.only, "--only");
  const skipped = selections(input.skip ?? [], "--skip");
  if (requested.length === 0) refuse("Select at least one plugin module explicitly with --only");
  if (!input.modules.length || input.modules.length + input.firstPartyModules.length > LIMIT) {
    refuse("Plugin graph is empty or exceeds its module budget");
  }
  if (!HEX.test(input.trust.manifestSha256) || !HEX.test(input.trust.checksumsSha256)) {
    refuse("Canonical manifest and checksum digests are required");
  }
  const reviewSha256 = input.trust.reviewSha256;
  if (
    reviewSha256 !== undefined &&
    (typeof reviewSha256 !== "string" || !HEX.test(reviewSha256))
  ) {
    refuse("External review digest must be a SHA-256 when supplied");
  }
  const reviewValidity = pluginReviewValidityBounds(input.trust);
  if (
    Object.keys(input.target).sort().join(",") !== "arch,libc,os,version" ||
    Object.values(input.target).some(
      (part) => typeof part !== "string" || !/^[a-z0-9][a-z0-9_.-]{0,63}$/.test(part),
    )
  ) {
    refuse("An explicit complete target tuple is required");
  }
  const plugins = new Map(input.modules.map((module) => [module.id, module]));
  const firstParty = new Map(input.firstPartyModules.map((module) => [module.id, module]));
  if (
    plugins.size !== input.modules.length ||
    firstParty.size !== input.firstPartyModules.length ||
    [...plugins.keys()].some((id) => firstParty.has(id))
  )
    refuse("Duplicate module IDs in the merged graph");
  for (const module of [...input.firstPartyModules, ...input.modules]) {
    if (
      !ID.test(module.id) ||
      !Number.isInteger(module.phase ?? 1) ||
      (module.phase ?? 1) < 1 ||
      (module.phase ?? 1) > 10
    )
      refuse("Invalid module identity or phase");
    selections(module.dependencies ?? [], "Dependencies");
  }
  for (const id of [...requested, ...skipped]) {
    if (!plugins.has(id)) refuse("Selections must name modules in this reviewed plugin package");
  }
  const excluded = new Set(skipped);
  const visiting = new Set<string>();
  const visited = new Set<string>();
  const ordered: string[] = [];
  const phase = (id: string): number => (plugins.get(id) ?? firstParty.get(id))?.phase ?? 1;
  const order = (a: string, b: string): number => phase(a) - phase(b) || compare(a, b);
  const visit = (id: string): void => {
    if (excluded.has(id)) refuse("A requested module or required dependency is explicitly skipped");
    if (visiting.has(id)) refuse("Dependency cycle in the selected plugin graph");
    if (visited.has(id)) return;
    const module = plugins.get(id) ?? firstParty.get(id);
    if (!module) return refuse("A selected module has an unknown dependency");
    visiting.add(id);
    for (const dependency of [...(module.dependencies ?? [])].sort(order)) {
      if (firstParty.has(id) && plugins.has(dependency))
        refuse("First-party prerequisites cannot depend on plugin modules");
      if (phase(dependency) > phase(id))
        refuse("A dependency executes in a later phase than its dependent");
      visit(dependency);
    }
    visiting.delete(id);
    visited.add(id);
    ordered.push(id);
  };
  [...requested].sort(order).forEach(visit);

  // DFS preserves dependency order, but separate roots can discover an earlier
  // phase only after a later-phase branch has already been appended. Apply a
  // stable phase sort to the complete closure: validated edges never point to
  // a later phase, and equal-phase dependencies keep their topological order.
  ordered.sort((a, b) => phase(a) - phase(b));

  const provenance = input.modules[0]!.plugin;
  if (
    !provenance ||
    !/^[a-z][a-z0-9_.-]{0,127}$/.test(provenance.packageId) ||
    !HEX.test(provenance.pluginSha256) ||
    !/^[a-f0-9]{40}$/i.test(provenance.sourceCommit) ||
    !provenance.version ||
    /[\x00-\x1f\x7f]/.test(provenance.version)
  ) {
    return refuse("Reviewed package provenance is missing or malformed");
  }
  const slug = provenance.packageId.replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");
  const actions: PluginInstallAction[] = [];
  const prerequisites: PluginInstallPlan["prerequisites"] = [];
  for (const id of ordered) {
    const module = plugins.get(id);
    if (!module) {
      const dependency = firstParty.get(id)!;
      if (
        !Array.isArray(dependency.verify) ||
        !dependency.verify.length ||
        dependency.verify.some(
          (check) => typeof check !== "string" || !check.trim() || check.includes("\0"),
        )
      ) {
        refuse("First-party prerequisite has no usable verification checks");
      }
      prerequisites.push({ id, verify: [...dependency.verify] });
      continue;
    }
    if (
      !id.startsWith(`plugin.${slug}.`) ||
      !module.plugin ||
      module.plugin.packageId !== provenance.packageId ||
      module.plugin.version !== provenance.version ||
      module.plugin.sourceCommit.toLowerCase() !== provenance.sourceCommit.toLowerCase() ||
      module.plugin.pluginSha256.toLowerCase() !== provenance.pluginSha256.toLowerCase()
    ) {
      refuse("All plugin modules must belong to one reviewed package snapshot");
    }
    if (
      module.run_as !== "target_user" ||
      module.enabled_by_default ||
      module.install.length !== 0
    ) {
      refuse("Only explicitly selected target-user plugin actions are executable");
    }
    if (!Array.isArray(module.verify) || (!module.verify.length && !module.copy_asset && !module.release_artifact))
      refuse("Plugin module has no verification checks");
    const verify = module.verify.map((check) => {
      const match = /^command -v -- ([A-Za-z0-9][A-Za-z0-9._+-]*) >\/dev\/null 2>&1$/.exec(check);
      if (!match)
        return refuse("Plugin verification must be a canonical executable-existence check");
      return match[1]!;
    });
    if (module.copy_asset) {
      if (module.verified_installer || module.release_artifact || !isPluginCopyAsset(module.copy_asset))
        refuse("Copy assets require one canonical declared archive member and safe placement metadata");
      const asset = module.copy_asset;
      actions.push({ id, asset: {
        assetId: asset.assetId,
        sourcePath: asset.sourcePath,
        targetPath: asset.targetPath,
        mode: asset.mode,
        sha256: asset.sha256.toLowerCase(),
        sizeBytes: asset.sizeBytes,
      }, verify });
      continue;
    }
    if (module.release_artifact) {
      if (module.verified_installer || !isPluginReleaseArtifact(module.release_artifact))
        refuse("Release artifacts require one exact HTTPS raw file and safe placement metadata");
      const artifact = module.release_artifact;
      actions.push({ id, artifact: {
        assetId: artifact.assetId,
        url: artifact.url,
        targetPath: artifact.targetPath,
        mode: artifact.mode,
        sha256: artifact.sha256.toLowerCase(),
        sizeBytes: artifact.sizeBytes,
        format: "raw",
      }, verify });
      continue;
    }
    const installer = module.verified_installer;
    const trusted =
      installer && Object.hasOwn(input.installers, installer.tool)
        ? input.installers[installer.tool]
        : undefined;
    if (
      !installer ||
      !/^[a-z][a-z0-9_]*$/.test(installer.tool) ||
      !trusted ||
      !HEX.test(trusted.sha256) ||
      trusted.url !== installer.url ||
      !["bash", "sh"].includes(installer.runner) ||
      (installer.env?.length ?? 0) !== 0 ||
      installer.fallback_url !== undefined
    )
      refuse("Installer is not bound to canonical checksums and an allowed runner");
    let url: URL;
    try {
      url = new URL(trusted.url);
    } catch {
      return refuse("Installer URL is invalid");
    }
    if (url.protocol !== "https:" || url.username || url.password || url.hash)
      refuse("Installer URL must be credential-free HTTPS");
    const args = installer.args ?? [];
    if (
      !Array.isArray(args) ||
      args.length > 128 ||
      args.some(
        (arg) =>
          typeof arg !== "string" ||
          arg === "--" ||
          arg.length > 4096 ||
          /[\x00-\x1f\x7f]/.test(arg),
      )
    )
      refuse("Installer arguments are invalid");
    actions.push({
      id,
      installer: {
        tool: installer.tool,
        url: trusted.url,
        sha256: trusted.sha256.toLowerCase(),
        runner: installer.runner as "bash" | "sh",
        args: [...args],
      },
      verify,
    });
  }
  const filePaths = actions.flatMap((action) => {
    const file = action.asset ?? action.artifact;
    return file ? [file.targetPath] : [];
  });
  if (actions.reduce((total, action) => total + (action.asset?.sizeBytes ?? 0), 0) > 32 * 1024 * 1024)
    refuse("Selected copy assets exceed the total staging budget");
  if (actions.reduce((total, action) => total + ((action.asset ?? action.artifact)?.sizeBytes ?? 0), 0) > 128 * 1024 * 1024)
    refuse("Selected plugin files exceed the combined staging budget");
  const destinations = new Set(filePaths);
  if (destinations.size !== filePaths.length)
    refuse("Selected plugin files have duplicate target paths");
  for (const path of destinations) {
    const parts = path.split("/");
    for (let length = 1; length < parts.length; length++) {
      if (destinations.has(parts.slice(0, length).join("/")))
        refuse("Selected plugin files overlap a required target directory");
    }
  }
  const payload = {
    schema: "acfs.plugin-install-plan.v1" as const,
    package: {
      packageId: provenance.packageId,
      version: provenance.version,
      sourceCommit: provenance.sourceCommit.toLowerCase(),
      pluginSha256: provenance.pluginSha256.toLowerCase(),
    },
    target: {
      os: input.target.os,
      version: input.target.version,
      arch: input.target.arch,
      libc: input.target.libc,
    },
    trust: {
      manifestSha256: input.trust.manifestSha256.toLowerCase(),
      checksumsSha256: input.trust.checksumsSha256.toLowerCase(),
      ...(reviewSha256 !== undefined ? { reviewSha256: reviewSha256.toLowerCase() } : {}),
      ...(reviewValidity ? {
        reviewValidity: {
          reviewedAt: new Date(reviewValidity.reviewedAt).toISOString(),
          expiresAt: new Date(reviewValidity.expiresAt).toISOString(),
        },
      } : {}),
    },
    requested,
    skipped,
    dependencyIds: ordered.filter((id) => !requested.includes(id)),
    prerequisites,
    actions,
  };
  const planSha256 = createHash("sha256").update(JSON.stringify(payload)).digest("hex");
  return frozen({ ...payload, planSha256 });
}
