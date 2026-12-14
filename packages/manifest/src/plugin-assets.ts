/** Verified package assets confined to private, content-versioned plugin directories. */
import { createHash, randomUUID } from "node:crypto";
import {
  closeSync, constants, fchmodSync, fstatSync, fsyncSync, linkSync, lstatSync,
  mkdirSync, openSync, readSync, unlinkSync, writeFileSync,
  type Stats,
} from "node:fs";
import { isAbsolute, resolve } from "node:path";
import type { VerifiedPluginAsset } from "./plugin-archive.js";
import {
  isPluginCopyAsset, isPluginFilePlacement, isPluginReleaseArtifact,
  type PluginFilePlacement, type PluginInstallPlan,
} from "./plugin-plan.js";

export class PluginAssetError extends Error {
  constructor(public readonly code: string, message: string) {
    super(message);
    this.name = "PluginAssetError";
  }
}
function refuse(code: string, message: string): never {
  throw new PluginAssetError(code, message);
}
const hash = (bytes: Uint8Array): string => createHash("sha256").update(bytes).digest("hex");
const DIRECTORY_FLAGS = constants.O_RDONLY | constants.O_DIRECTORY | constants.O_NOFOLLOW;
const MAX_STAGED_BYTES = 32 * 1024 * 1024;
type AssetStatus = "missing" | "matching" | "conflict";

/** Durable evidence of the one private staging inode this action created. */
export interface PluginAssetPublication {
  basename: string;
  dev: string;
  ino: string;
}
export function isPluginAssetPublication(value: unknown): value is PluginAssetPublication {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const entry = value as PluginAssetPublication;
  return Object.keys(entry).sort().join(",") === "basename,dev,ino" &&
    typeof entry.basename === "string" &&
    /^\.asset-[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\.tmp$/.test(entry.basename) &&
    typeof entry.dev === "string" && /^(?:0|[1-9][0-9]{0,19})$/.test(entry.dev) &&
    typeof entry.ino === "string" && /^[1-9][0-9]{0,19}$/.test(entry.ino);
}

function errno(error: unknown): string | undefined {
  return (error as NodeJS.ErrnoException)?.code;
}
function childPath(fd: number, name: string): string {
  // The only followed symlink is this kernel-owned descriptor reference. Every
  // child is one validated component, opened separately with O_NOFOLLOW.
  return `/proc/self/fd/${fd}/${name}`;
}
function assertDirectory(fd: number, ownership: "ancestor" | "owned" | "private"): void {
  const stat = fstatSync(fd);
  if (!stat.isDirectory() || (ownership !== "ancestor" && (
    stat.uid !== process.getuid?.() || (stat.mode & 0o7000) !== 0 ||
    (stat.mode & (ownership === "private" ? 0o077 : 0o022)) !== 0
  ))) refuse("plugin_asset_unsafe", "Asset directories must be real, user-owned and have safe permissions");
}

/** A directory descriptor anchors every operation even if a path is replaced. */
function withAssetParent<T>(
  home: string,
  plan: PluginInstallPlan,
  asset: PluginFilePlacement,
  create: boolean,
  visit: (fd: number, name: string) => T,
): T | null {
  if (!isAbsolute(home) || resolve(home) !== home || /[\x00-\x1f\x7f:]/.test(home) ||
    !/^[a-z][a-z0-9_.-]{0,127}$/.test(plan.package.packageId) ||
    !/^[a-f0-9]{64}$/.test(plan.package.pluginSha256) || !isPluginFilePlacement(asset)) {
    refuse("plugin_asset_unsafe", "Asset placement requires canonical home, package and target paths");
  }
  const homeParts = home.split("/").filter(Boolean);
  const targetParts = asset.targetPath.split("/");
  const parts = [...homeParts, ".acfs", "plugins", plan.package.packageId,
    plan.package.pluginSha256, ...targetParts.slice(0, -1)];
  let fd = openSync("/", DIRECTORY_FLAGS);
  try {
    for (let index = 0; index < parts.length; index++) {
      const name = parts[index]!;
      if (create && index >= homeParts.length) {
        try {
          mkdirSync(childPath(fd, name), { mode: 0o700 });
          fsyncSync(fd);
        } catch (error) {
          if (errno(error) !== "EEXIST") throw error;
        }
      }
      let next: number;
      try {
        next = openSync(childPath(fd, name), DIRECTORY_FLAGS);
      } catch (error) {
        if (!create && errno(error) === "ENOENT") return null;
        throw error;
      }
      closeSync(fd);
      fd = next;
      const ownership = index < homeParts.length - 1 ? "ancestor"
        : index <= homeParts.length ? "owned" : "private";
      assertDirectory(fd, ownership);
    }
    return visit(fd, targetParts.at(-1)!);
  } catch (error) {
    if (error instanceof PluginAssetError) throw error;
    return refuse("plugin_asset_unsafe", "Asset path could not be accessed without unsafe filesystem traversal");
  } finally {
    closeSync(fd);
  }
}

function targetStatus(fd: number, name: string, asset: PluginFilePlacement, expectedLinks = 1): AssetStatus {
  const path = childPath(fd, name);
  let targetFd: number;
  try {
    const stat = lstatSync(path);
    if (!stat.isFile() || stat.nlink !== expectedLinks || stat.uid !== process.getuid?.())
      refuse("plugin_asset_unsafe", "Asset destination has an unsafe type, owner or link count");
    targetFd = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  } catch (error) {
    if (errno(error) === "ENOENT") return "missing";
    if (error instanceof PluginAssetError) throw error;
    return refuse("plugin_asset_unsafe", "Asset destination cannot be safely inspected");
  }
  try {
    const before = fstatSync(targetFd);
    if (!before.isFile() || before.nlink !== expectedLinks || before.uid !== process.getuid?.())
      refuse("plugin_asset_unsafe", "Asset destination changed its type, owner or link count");
    if (before.size !== asset.sizeBytes || (before.mode & 0o7777) !== Number.parseInt(asset.mode, 8))
      return "conflict";
    const bytes = Buffer.alloc(Math.min(asset.sizeBytes + 1, 64 * 1024));
    const contentHash = createHash("sha256");
    let offset = 0;
    while (offset <= asset.sizeBytes) {
      const count = readSync(targetFd, bytes, 0, Math.min(bytes.length, asset.sizeBytes + 1 - offset), null);
      if (count === 0) break;
      contentHash.update(bytes.subarray(0, count));
      offset += count;
    }
    const after = fstatSync(targetFd);
    const named = lstatSync(path);
    if (!after.isFile() || !named.isFile() || after.nlink !== expectedLinks || named.nlink !== expectedLinks ||
      after.uid !== process.getuid?.() || named.uid !== process.getuid?.())
      refuse("plugin_asset_unsafe", "Asset destination changed its type, owner or links while reading");
    if (offset !== asset.sizeBytes || after.size !== before.size ||
      named.size !== before.size || (after.mode & 0o7777) !== Number.parseInt(asset.mode, 8) ||
      (named.mode & 0o7777) !== Number.parseInt(asset.mode, 8) ||
      after.mtimeMs !== before.mtimeMs || after.ctimeMs !== before.ctimeMs ||
      named.dev !== before.dev || named.ino !== before.ino ||
      contentHash.digest("hex") !== asset.sha256) return "conflict";
    return "matching";
  } finally {
    closeSync(targetFd);
  }
}

/** Used by health and resume: neither missing files nor drift are successes. */
export function verifyPluginAsset(home: string, plan: PluginInstallPlan, asset: PluginFilePlacement): boolean {
  try {
    return withAssetParent(home, plan, asset, false, (fd, name) => targetStatus(fd, name, asset)) === "matching";
  } catch {
    return false;
  }
}

/** Own accepted archive bytes and preflight every archive/artifact destination before acquisition. */
export function stagePluginAssets(
  home: string,
  plan: PluginInstallPlan,
  assets: Readonly<Record<string, VerifiedPluginAsset>> | undefined,
): Map<string, Buffer> {
  const staged = new Map<string, Buffer>();
  const paths = new Set<string>();
  let total = 0;
  let totalFiles = 0;
  for (const action of plan.actions) {
    const file = action.asset ?? action.artifact;
    if (!file) continue;
    if (action.installer || (action.asset && action.artifact) ||
      (action.asset ? !isPluginCopyAsset(action.asset) : !isPluginReleaseArtifact(action.artifact)))
      refuse("plugin_asset_unsafe", "File action has invalid or conflicting placement metadata");
    totalFiles += file.sizeBytes;
    if (totalFiles > 128 * 1024 * 1024)
      refuse("plugin_asset_unsafe", "Selected plugin files exceed the combined staging budget");
    if (paths.has(file.targetPath)) refuse("plugin_asset_conflict", "Selected files have duplicate destinations");
    paths.add(file.targetPath);
    if (!action.asset) continue;
    const asset = action.asset;
    const snapshot = assets && Object.hasOwn(assets, asset.sourcePath) ? assets[asset.sourcePath] : undefined;
    if (!snapshot || !Buffer.isBuffer(snapshot.bytes) || snapshot.sha256 !== asset.sha256 ||
      snapshot.sizeBytes !== asset.sizeBytes || snapshot.bytes.length !== asset.sizeBytes)
      refuse("plugin_asset_hash_mismatch", "Asset bytes are missing or differ from the reviewed archive member");
    const bytes = Buffer.from(snapshot.bytes);
    if (hash(bytes) !== asset.sha256)
      refuse("plugin_asset_hash_mismatch", "Asset bytes differ from the reviewed archive member digest");
    total += bytes.length;
    if (total > MAX_STAGED_BYTES) refuse("plugin_asset_hash_mismatch", "Selected assets exceed the staging budget");
    staged.set(action.id, bytes);
  }
  for (const path of paths) {
    const parts = path.split("/");
    for (let length = 1; length < parts.length; length++) {
      if (paths.has(parts.slice(0, length).join("/")))
        refuse("plugin_asset_conflict", "Selected asset destinations overlap a required directory");
    }
  }
  for (const action of plan.actions) {
    const asset = action.asset ?? action.artifact;
    if (!asset) continue;
    const status = withAssetParent(home, plan, asset, false,
      (fd, name) => targetStatus(fd, name, asset));
    if (status === "conflict") refuse("plugin_asset_conflict", "Existing asset content or mode conflicts with the reviewed target");
  }
  return staged;
}

/** Publish one complete staged file without ever replacing a preexisting target. */
export function publishPluginAsset(
  home: string, plan: PluginInstallPlan, asset: PluginFilePlacement, bytes: Buffer,
  recordPublication: (publication: PluginAssetPublication) => void,
): void {
  if (bytes.length !== asset.sizeBytes || hash(bytes) !== asset.sha256)
    refuse("plugin_asset_hash_mismatch", "Staged asset no longer matches its reviewed bytes");
  withAssetParent(home, plan, asset, true, (fd, name) => {
    const status = targetStatus(fd, name, asset);
    if (status === "matching") return;
    if (status === "conflict") refuse("plugin_asset_conflict", "Existing asset content or mode was preserved");
    const basename = `.asset-${randomUUID()}.tmp`;
    const temporary = childPath(fd, basename);
    const target = childPath(fd, name);
    const output = openSync(temporary,
      constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL | constants.O_NOFOLLOW, 0o600);
    const identity = fstatSync(output);
    try {
      writeFileSync(output, bytes);
      fchmodSync(output, Number.parseInt(asset.mode, 8));
      fsyncSync(output);
      const staged = lstatSync(temporary);
      if (staged.dev !== identity.dev || staged.ino !== identity.ino || staged.nlink !== 1)
        refuse("plugin_asset_unsafe", "Private asset staging file changed before publication");
      fsyncSync(fd);
      const exactIdentity = fstatSync(output, { bigint: true });
      recordPublication({ basename, dev: exactIdentity.dev.toString(), ino: exactIdentity.ino.toString() });
      try {
        linkSync(temporary, target);
      } catch (error) {
        if (errno(error) !== "EEXIST") throw error;
        if (targetStatus(fd, name, asset) !== "matching")
          refuse("plugin_asset_conflict", "A conflicting destination appeared before asset publication");
      }
    } finally {
      closeSync(output);
      // Remove only the exact private staging name created by this operation.
      // A replaced path belongs to somebody else and must be preserved.
      try {
        const staged = lstatSync(temporary);
        if (staged.dev === identity.dev && staged.ino === identity.ino) unlinkSync(temporary);
      } catch (error) {
        if (errno(error) !== "ENOENT") throw error;
      }
      fsyncSync(fd);
    }
    if (targetStatus(fd, name, asset) !== "matching")
      refuse("plugin_asset_conflict", "Published asset failed its intrinsic content and mode verification");
  });
}

/** Reconcile only the exact inode journaled before publication, never arbitrary links. */
export function recoverPluginAssetPublication(
  home: string, plan: PluginInstallPlan, asset: PluginFilePlacement, publication: PluginAssetPublication,
  assertActive: () => void = () => {},
): void {
  assertActive();
  if (!isPluginAssetPublication(publication))
    refuse("plugin_asset_unsafe", "Asset publication evidence is malformed");
  withAssetParent(home, plan, asset, false, (fd, name) => {
    const temporary = childPath(fd, publication.basename);
    const target = childPath(fd, name);
    const identify = (path: string): Stats | null => {
      try { return lstatSync(path); }
      catch (error) { if (errno(error) === "ENOENT") return null; throw error; }
    };
    const matches = (path: string): boolean => {
      const stat = lstatSync(path, { bigint: true });
      return stat.dev.toString() === publication.dev && stat.ino.toString() === publication.ino;
    };
    const staged = identify(temporary);
    if (!staged) {
      const status = targetStatus(fd, name, asset);
      if (status === "conflict") refuse("plugin_asset_conflict", "Recovered asset destination differs from reviewed bytes or mode");
      return;
    }
    const destination = identify(target);
    const expectedLinks = destination ? 2 : 1;
    if (!matches(temporary) || (destination && !matches(target)) ||
      targetStatus(fd, publication.basename, asset, expectedLinks) !== "matching" ||
      (destination && targetStatus(fd, name, asset, expectedLinks) !== "matching")) {
      refuse("plugin_asset_unsafe", "Publication recovery requires the exact recorded staging and destination inode pair");
    }
    // Recheck identity and metadata immediately before removing the recorded
    // staging name. The final target and all unrelated filesystem entries stay.
    const current = lstatSync(temporary);
    const currentTarget = identify(target);
    if (!matches(temporary) || !current.isFile() || current.nlink !== expectedLinks ||
      current.uid !== process.getuid?.() || current.size !== asset.sizeBytes ||
      (current.mode & 0o7777) !== Number.parseInt(asset.mode, 8) ||
      (destination ? !currentTarget || !matches(target) || !currentTarget.isFile() ||
        currentTarget.nlink !== 2 || currentTarget.uid !== process.getuid?.() ||
        currentTarget.size !== asset.sizeBytes ||
        (currentTarget.mode & 0o7777) !== Number.parseInt(asset.mode, 8) : currentTarget !== null)) {
      refuse("plugin_asset_unsafe", "Publication evidence changed during recovery; staging was preserved");
    }
    // The content checks above can cross a review deadline. Reauthorize the
    // mutation after those reads while retaining the exact publication evidence.
    assertActive();
    unlinkSync(temporary);
    fsyncSync(fd);
    if (destination && targetStatus(fd, name, asset) !== "matching")
      refuse("plugin_asset_conflict", "Recovered asset failed its intrinsic verification");
  });
}
