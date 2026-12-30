#!/usr/bin/env bun
/**
 * ACFS Manifest-to-Installer Generator
 * Generates bash installer scripts and doctor checks from acfs.manifest.yaml
 *
 * Usage:
 *   bun run packages/manifest/src/generate.ts [--dry-run] [--verbose]
 *   bun run generate (from packages/manifest)
 */

import { createHash, randomUUID } from "node:crypto";
import {
  closeSync,
  constants,
  existsSync,
  fchmodSync,
  fstatSync,
  fsyncSync,
  lstatSync,
  mkdirSync,
  openSync,
  readdirSync,
  readFileSync,
  renameSync,
  unlinkSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parse as parseYaml } from "yaml";
import { parseManifestString, validateManifestData } from "./parser.js";
import { formatPluginDiagnostics, mergeValidatedPlugins } from "./plugin.js";
import { parsePluginTarget, type PluginArchiveTarget, type PluginReviewRecord } from "./plugin-review.js";
import { assertReviewedPluginInputsUnchanged, loadReviewedPluginPackage } from "./plugin-verify.js";
import {
  type Manifest,
  MODULE_CATEGORIES,
  type Module,
  type ModuleCategory,
  type RunAs,
} from "./types.js";
import {
  resolveModuleCategory,
  sortModulesByInstallOrder,
  toGeneratedFunctionName,
} from "./utils.js";
import {
  formatValidationErrors,
  type InstallerChecksumEntry,
  validateManifest as validateManifestAdvanced,
  validateVerifiedInstallerChecksums,
} from "./validate.js";

// ============================================================
// Configuration
// ============================================================

const SCRIPT_FILE = fileURLToPath(import.meta.url);
const PROJECT_ROOT = resolve(dirname(SCRIPT_FILE), "../../..");
const MANIFEST_PATH = join(PROJECT_ROOT, "acfs.manifest.yaml");
const OUTPUT_DIR = join(PROJECT_ROOT, "scripts/generated");
const WEB_OUTPUT_DIR = join(PROJECT_ROOT, "apps/web/lib/generated");
const CHECKSUMS_PATH = join(PROJECT_ROOT, "checksums.yaml");
const VERSION_PATH = join(PROJECT_ROOT, "VERSION");
const README_PATH = join(PROJECT_ROOT, "README.md");
const GROK_HELPERS_PATH = join(PROJECT_ROOT, "scripts/lib/security.sh");
let grokHelperSnapshot: Buffer | undefined;
const AGENT_MAIL_HELPERS_PATH = join(PROJECT_ROOT, "scripts/lib/acfs-services.sh");
let agentMailHelperSnapshot: Buffer | undefined;
const APT_MODULE_HELPERS_PATH = join(PROJECT_ROOT, "scripts/lib/apt_modules.sh");
let aptModuleHelperSnapshot: Buffer | undefined;

/** Trust inputs returned by loadReviewedPluginPackage, never loose plugin JSON. */
export interface ReviewedPluginGenerationContext {
  review: PluginReviewRecord;
  reviewSha256: string;
  packageSha256: string;
  installers: Readonly<Record<string, InstallerChecksumEntry>>;
}

// install.sh contains category calls in this order within each phase.
// Users remains authored-only; plugin admission checks that separately below.
// The contract test compares this map with the actual orchestration calls.
export const GENERATED_PHASE_CATEGORY_ORDER: Readonly<Record<number, readonly ModuleCategory[]>> = Object.freeze({
  1: Object.freeze(["base"] as const),
  2: Object.freeze(["users"] as const),
  3: Object.freeze(["filesystem"] as const),
  4: Object.freeze(["shell"] as const),
  5: Object.freeze(["cli", "network", "tools"] as const),
  6: Object.freeze(["lang", "tools"] as const),
  7: Object.freeze(["agents"] as const),
  8: Object.freeze(["db", "tools", "cloud"] as const),
  9: Object.freeze(["tools", "stack"] as const),
  10: Object.freeze(["acfs"] as const),
});

/** A valid package graph must also be executable by the normal phase dispatcher. */
export function assertReviewedPluginDispatch(manifest: Manifest): void {
  assertNoCopyAssetGeneration(manifest.modules);
  const plugins = manifest.modules.filter((module) => module.plugin);
  if (plugins.length === 0) return;
  const byId = new Map(manifest.modules.map((module) => [module.id, module]));
  for (const module of plugins) {
    const phase = getModulePhase(module);
    const category = resolveModuleCategory(module);
    // The users call site is dormant: install_helpers.sh always routes that
    // category through authored user normalization, even with an opt-in flag.
    if (category === "users") {
      throw new Error(`Plugin module ${module.id}: category users has no generated plugin dispatch because user normalization is authored-only`);
    }
    const categories = GENERATED_PHASE_CATEGORY_ORDER[phase] ?? [];
    const rank = categories.indexOf(category);
    if (rank < 0) {
      throw new Error(`Plugin module ${module.id}: no generated installer dispatch for category ${category} in phase ${phase}`);
    }
    if (category === "filesystem") {
      // setup_filesystem enters generated dispatch only when the core module
      // is selected. Require that existing selection gate in the declared
      // dependency closure instead of adding installation scope implicitly.
      const pendingDependencies = [...selectionDependencies(module)];
      const seenDependencies = new Set<string>();
      let hasFilesystemPrerequisite = false;
      while (pendingDependencies.length > 0) {
        const dependencyId = pendingDependencies.pop()!;
        if (dependencyId === "base.filesystem") {
          hasFilesystemPrerequisite = true;
          break;
        }
        if (seenDependencies.has(dependencyId)) continue;
        seenDependencies.add(dependencyId);
        const dependency = byId.get(dependencyId);
        if (dependency) pendingDependencies.push(...selectionDependencies(dependency));
      }
      if (!hasFilesystemPrerequisite) {
        throw new Error(`Plugin module ${module.id}: filesystem dispatch requires base.filesystem in its dependency closure`);
      }
    }
    // Include the target-user account dependency added by selection metadata,
    // even when the package does not explicitly repeat it in dependencies.
    for (const dependencyId of selectionDependencies(module)) {
      const dependency = byId.get(dependencyId);
      // Canonical graph validation owns dependency existence. Partial renderer
      // inputs can omit core modules, so only compare routes available here.
      if (!dependency) continue;
      const dependencyPhase = getModulePhase(dependency);
      if (dependencyPhase > phase) {
        throw new Error(`Plugin module ${module.id}: dependency ${dependencyId} runs in later phase ${dependencyPhase}`);
      }
      if (dependencyPhase !== phase) continue;
      const dependencyCategory = resolveModuleCategory(dependency);
      const dependencyRank = categories.indexOf(dependencyCategory);
      if (dependencyRank < 0 || dependencyRank > rank) {
        throw new Error(`Plugin module ${module.id}: dependency ${dependencyId} is incompatible with category dispatch order in phase ${phase}`);
      }
    }
  }
}

function assertNoCopyAssetGeneration(modules: readonly Module[]): void {
  if (modules.some((module) => module.copy_asset !== undefined)) {
    throw new Error("copy_asset is supported by plugin:install; generated asset execution is not implemented");
  }
  if (modules.some((module) => module.release_artifact !== undefined)) {
    throw new Error("release_artifact is supported by plugin:install; generated file execution is not implemented");
  }
}

function assertSupportedPluginGenerationTarget(target: PluginArchiveTarget): void {
  parsePluginTarget(`${target.os}/${target.version}/${target.arch}/${target.libc}`);
  if (target.libc !== "glibc" || !["x86_64", "aarch64"].includes(target.arch)) {
    throw new Error("Reviewed plugin generation supports Linux/glibc targets with x86_64 or aarch64 architecture");
  }
}

function requireReviewedPluginContext(
  module: Module,
  context: ReviewedPluginGenerationContext | undefined,
): ReviewedPluginGenerationContext {
  assertNoCopyAssetGeneration([module]);
  const provenance = module.plugin;
  if (!provenance || !context ||
      !/^[a-f0-9]{64}$/.test(context.reviewSha256) ||
      !/^[a-f0-9]{64}$/.test(context.packageSha256) ||
      context.packageSha256 !== provenance.pluginSha256 ||
      context.packageSha256 !== context.review.packageSha256 ||
      context.review.packageId !== provenance.packageId ||
      context.review.version !== provenance.version ||
      context.review.sourceCommit !== provenance.sourceCommit.toLowerCase() ||
      !context.review.approvedCapabilities.includes("verified_installer") ||
      !module.verified_installer || module.run_as !== "target_user" ||
      module.enabled_by_default !== false || module.install.length !== 0) {
    throw new Error("Plugin execution generation requires a matching reviewed package context");
  }
  assertSupportedPluginGenerationTarget(context.review.target);
  const reviewedAt = Date.parse(context.review.reviewedAt);
  const expiresAt = Date.parse(context.review.expiresAt);
  if (!Number.isFinite(reviewedAt) || !Number.isFinite(expiresAt) || expiresAt <= reviewedAt) {
    throw new Error("Plugin generation requires a valid review interval");
  }
  const installer = context.installers[module.verified_installer.tool];
  if (!installer?.url || !installer.sha256 || !/^[a-f0-9]{64}$/i.test(installer.sha256) ||
      installer.url !== module.verified_installer.url) {
    throw new Error("Plugin generation requires the exact validated installer URL and checksum");
  }
  return context;
}

/** Run before even an already-installed shortcut; inherited host hints are not evidence. */
function generateReviewedPluginGuard(module: Module, context?: ReviewedPluginGenerationContext): string[] {
  if (!module.plugin) return [];
  const { review, reviewSha256, packageSha256 } = requireReviewedPluginContext(module, context);
  const target = review.target;
  const reviewedAt = Date.parse(review.reviewedAt);
  const expiresAt = Date.parse(review.expiresAt);
  return [
    `    # Reviewed package SHA-256: ${packageSha256}`,
    `    # Review SHA-256: ${reviewSha256}`,
    `    # Reviewed target: ${target.os}/${target.version}/${target.arch}/${target.libc}`,
    `    # Review interval: ${new Date(reviewedAt).toISOString()} <= now < ${new Date(expiresAt).toISOString()}`,
    '    local plugin_uname="" plugin_getconf="" plugin_date=""',
    '    local plugin_kernel="" plugin_arch="" plugin_libc="" plugin_now=""',
    '    local plugin_os="" plugin_version="" plugin_key="" plugin_value="" plugin_quote=""',
    '    local plugin_os_seen=false plugin_version_seen=false plugin_host_valid=true',
    '    if ! plugin_uname="$(acfs_generated_system_binary_path uname)" ||',
    '       ! plugin_getconf="$(acfs_generated_system_binary_path getconf)" ||',
    '       ! plugin_date="$(acfs_generated_system_binary_path date)" ||',
    '       ! plugin_kernel="$("$plugin_uname" -s)" ||',
    '       ! plugin_arch="$("$plugin_uname" -m)" ||',
    '       ! plugin_libc="$(LC_ALL=C "$plugin_getconf" GNU_LIBC_VERSION)" ||',
    '       ! plugin_now="$("$plugin_date" +%s%3N)"; then',
    '        plugin_host_valid=false',
    '    fi',
    '    if [[ -f /etc/os-release && -r /etc/os-release ]]; then',
    '        while IFS="=" read -r plugin_key plugin_value || [[ -n "$plugin_key" ]]; do',
    '            case "$plugin_key" in ID|VERSION_ID) ;; *) continue ;; esac',
    '            plugin_quote="${plugin_value:0:1}"',
    String.raw`            if [[ "$plugin_quote" == '"' || "$plugin_quote" == "'" ]]; then`,
    '                if [[ ${#plugin_value} -lt 2 || "${plugin_value: -1}" != "$plugin_quote" ]]; then',
    '                    plugin_host_valid=false',
    '                    break',
    '                fi',
    '                plugin_value="${plugin_value:1:${#plugin_value}-2}"',
    '            fi',
    '            if [[ ! "$plugin_value" =~ ^[a-z0-9][a-z0-9_.-]{0,63}$ ]]; then',
    '                plugin_host_valid=false',
    '                break',
    '            fi',
    '            if [[ "$plugin_key" == ID ]]; then',
    '                [[ "$plugin_os_seen" == false ]] || plugin_host_valid=false',
    '                plugin_os_seen=true',
    '                plugin_os="$plugin_value"',
    '            else',
    '                [[ "$plugin_version_seen" == false ]] || plugin_host_valid=false',
    '                plugin_version_seen=true',
    '                plugin_version="$plugin_value"',
    '            fi',
    '        done < /etc/os-release',
    '    else',
    '        plugin_host_valid=false',
    '    fi',
    `    if [[ "$plugin_host_valid" != true || "$plugin_kernel" != Linux || "$plugin_os" != ${shellQuote(target.os)} || "$plugin_version" != ${shellQuote(target.version)} || "$plugin_arch" != ${shellQuote(target.arch)} || "$plugin_libc" != 'glibc '* ]]; then`,
    '        ACFS_LAST_MODULE_FAILURE_REASON="plugin target mismatch"',
    `        log_error "${escapeBash(module.id)}: actual host does not match the reviewed plugin target"`,
    '        return 1',
    '    fi',
    '    if [[ ! "$plugin_now" =~ ^[0-9]{1,16}$ ]]; then',
    '        ACFS_LAST_MODULE_FAILURE_REASON="plugin review time unavailable"',
    `        log_error "${escapeBash(module.id)}: cannot verify the plugin review validity interval"`,
    '        return 1',
    '    fi',
    `    if (( 10#$plugin_now < ${reviewedAt} || 10#$plugin_now >= ${expiresAt} )); then`,
    '        ACFS_LAST_MODULE_FAILURE_REASON="plugin review expired or not yet valid"',
    `        log_error "${escapeBash(module.id)}: plugin review is expired or not yet valid"`,
    '        return 1',
    '    fi',
  ];
}

/** Verification runs in isolated child shells, including doctor and resume. */
function reviewedPluginVerificationLines(
  module: Module,
  commandLines: string[],
  context?: ReviewedPluginGenerationContext,
): string[] {
  if (!module.plugin) return commandLines;
  return [
    "(",
    ...generatedSystemBinaryPreludeLines(),
    'log_error() { printf "%s\\n" "$*" >&2; }',
    "acfs_reviewed_plugin_verify() {",
    ...generateReviewedPluginGuard(module, context),
    ...indentLines(commandLines, 4),
    "}",
    "acfs_reviewed_plugin_verify",
    ")",
  ];
}

export function findUnexpectedGeneratedPaths(
  expectedPaths: Iterable<string>,
  actualPaths: Iterable<string>,
): string[] {
  const expected = new Set(Array.from(expectedPaths, (path) => resolve(path)));
  return Array.from(actualPaths, (path) => resolve(path))
    .filter((path) => !expected.has(path))
    .sort();
}

/**
 * Decide whether an existing generated file's permission bits count as drift.
 *
 * Git only records whether a file is executable (100755 vs 100644), so a
 * checkout writes every generated file with the checking-out user's umask:
 * umask 002 yields 0664/0775, umask 077 yields 0600/0700. Neither is drift a
 * regeneration would fix (the generator's own fchmod pins the exact mode, so
 * the next `git checkout` of that file re-introduces the "difference"). An
 * exact comparison therefore reported drift forever on any host whose umask
 * is not 022 — the ts1 checksum monitor failed closed for weeks on exactly
 * this (#391), which is how stale installer pins reached users (#402).
 *
 * Drift is what git would see: a differing owner-executable bit. Group/other
 * bits are the checkout's umask, not the manifest's content.
 */
export function generatedFileModeMatches(actualMode: number, expectedMode: number): boolean {
  const OWNER_EXEC = 0o100;
  return (actualMode & OWNER_EXEC) === (expectedMode & OWNER_EXEC);
}

function inspectRegularFileNoFollow(
  path: string,
  label: string,
): { content: Buffer; mode: number } {
  let fd: number | undefined;
  try {
    fd = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    const stat = fstatSync(fd);
    if (!stat.isFile() || stat.nlink !== 1) {
      throw new Error(`${label} is not a single-link regular file: ${path}`);
    }
    return { content: readFileSync(fd), mode: stat.mode & 0o777 };
  } catch (error) {
    if (error instanceof Error && error.message.startsWith(`${label} is not`)) {
      throw error;
    }
    throw new Error(`${label} could not be opened safely: ${path}`, { cause: error });
  } finally {
    if (fd !== undefined) closeSync(fd);
  }
}

function readRegularFileNoFollow(path: string, label: string): Buffer {
  return inspectRegularFileNoFollow(path, label).content;
}

function assertSafeGeneratedDirectory(directory: string): void {
  const rel = relative(PROJECT_ROOT, directory);
  if (
    rel === "" ||
    rel === ".." ||
    rel.startsWith(`..${process.platform === "win32" ? "\\" : "/"}`)
  ) {
    throw new Error(`Generated output directory escapes the project root: ${directory}`);
  }

  let current = PROJECT_ROOT;
  for (const segment of rel.split(/[\\/]+/)) {
    current = join(current, segment);
    const stat = lstatSync(current, { throwIfNoEntry: false });
    if (stat === undefined) return;
    if (stat.isSymbolicLink() || !stat.isDirectory()) {
      throw new Error(`Generated output parent is not a real directory: ${current}`);
    }
  }
}

function assertSafeGeneratedTarget(path: string): void {
  // existsSync follows links and misses dangling symlinks. Inspect the named
  // entry itself so a broken link is preserved just like a live one.
  const stat = lstatSync(path, { throwIfNoEntry: false });
  if (stat !== undefined && (!stat.isFile() || stat.nlink !== 1)) {
    throw new Error(`Refusing unsafe generated output target: ${path}`);
  }
}

function writeGeneratedFileNoFollow(path: string, content: string, mode: number): void {
  assertSafeGeneratedTarget(path);

  // Write to a sibling temp file and rename it over the target so a crash
  // mid-write (or a concurrent reader — install.sh sources these files) can
  // never observe a truncated generated file. O_EXCL on the temp path keeps
  // the no-symlink-target guarantees: we never open the destination at all.
  // A random suffix prevents a stale file from a killed process or recycled PID
  // from blocking future runs. O_EXCL still makes a collision fail closed, and
  // we never delete a pathname that this invocation did not create.
  const tmpPath = `${path}.tmp-${process.pid}-${randomUUID()}`;
  let fd: number | undefined;
  let renamed = false;
  try {
    fd = openSync(
      tmpPath,
      constants.O_WRONLY | constants.O_NOFOLLOW | constants.O_CREAT | constants.O_EXCL,
      mode,
    );
    writeFileSync(fd, content);
    fchmodSync(fd, mode); // umask may have masked bits at open()
    fsyncSync(fd);
    closeSync(fd);
    fd = undefined;
    renameSync(tmpPath, path);
    renamed = true;
  } finally {
    if (fd !== undefined) closeSync(fd);
    if (!renamed) {
      try {
        unlinkSync(tmpPath);
      } catch {
        // best-effort cleanup; a leftover unique temp file is inert
      }
    }
  }
}

const HEADER = `#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
# ============================================================
# AUTO-GENERATED FROM acfs.manifest.yaml - DO NOT EDIT
# Regenerate: bun run generate (from packages/manifest)
# ============================================================

set -euo pipefail

# Generated scripts can execute root-context manifest commands. Establish the
# same OS-owned command-search invariant as install.sh before even resolving
# this script's directory.
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

# Resolve the script itself before deriving any trusted sibling path. Bash
# preserves the lexical symlink invocation in BASH_SOURCE, so dirname alone
# would let an attacker-selected sibling lib directory become the trust root.
if [[ ! -x /usr/bin/readlink ]] \
    || ! ACFS_GENERATED_SCRIPT_PATH="$(/usr/bin/readlink -f -- "\${BASH_SOURCE[0]}" 2>/dev/null)" \
    || [[ -z "$ACFS_GENERATED_SCRIPT_PATH" ]] \
    || [[ ! -f "$ACFS_GENERATED_SCRIPT_PATH" ]]; then
    printf '[ERROR] Unable to canonicalize generated installer path\n' >&2
    return 1 2>/dev/null || exit 1
fi
ACFS_GENERATED_SCRIPT_DIR="\${ACFS_GENERATED_SCRIPT_PATH%/*}"
[[ -n "$ACFS_GENERATED_SCRIPT_DIR" ]] || ACFS_GENERATED_SCRIPT_DIR="/"

# Ensure logging functions available
if [[ -f "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh" ]]; then
    source "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh"
else
    # Fallback logging functions if logging.sh not found
    # Progress/status output should go to stderr so stdout stays clean for piping.
    log_step() { echo "[*] $*" >&2; }
    log_section() { echo "" >&2; echo "=== $* ===" >&2; }
    log_success() { echo "[OK] $*" >&2; }
    log_error() { echo "[ERROR] $*" >&2; }
    log_warn() { echo "[WARN] $*" >&2; }
    log_info() { echo "    $*" >&2; }
fi

# Source install helpers (run_as_*_shell, selection helpers)
if [[ -f "$ACFS_GENERATED_SCRIPT_DIR/../lib/install_helpers.sh" ]]; then
    # This marker is process-minted control state, never caller configuration.
    # Discard any inherited value before deciding whether this script owns the
    # helper security boundary or is being sourced by install.sh.
    unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE
    if [[ "\${BASH_SOURCE[0]}" == "$0" ]]; then
        ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE=1
    fi
    source "$ACFS_GENERATED_SCRIPT_DIR/../lib/install_helpers.sh"
    unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE
fi

acfs_generated_system_binary_path() {
    local name="\${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
    if [[ "$name" == timeout ]]; then
        # Ubuntu 26.04's uutils timeout cannot KILL TERM-resistant descendants.
        local version=""
        if [[ -x /usr/bin/gnutimeout ]]; then
            builtin printf '%s\\n' /usr/bin/gnutimeout
        elif [[ -x /usr/bin/timeout ]] && version="$(LC_ALL=C /usr/bin/timeout --version 2>/dev/null)" \\
            && [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
            builtin printf '%s\\n' /usr/bin/timeout
        else
            return 1
        fi
        return 0
    fi
    case "$name" in
        .|..)
            return 1
            ;;
        *[!A-Za-z0-9._+-]*)
            return 1
            ;;
    esac

    for candidate in \\
        "/usr/bin/$name" \\
        "/bin/$name" \\
        "/usr/sbin/$name" \\
        "/sbin/$name"
    do
        [[ -x "$candidate" ]] || continue
        printf '%s\\n' "$candidate"
        return 0
    done

    return 1
}

acfs_generated_resolve_current_user() {
    local current_user=""
    local id_bin=""
    local whoami_bin=""

    id_bin="$(acfs_generated_system_binary_path id 2>/dev/null || true)"
    if [[ -n "$id_bin" ]]; then
        current_user="$("$id_bin" -un 2>/dev/null || true)"
    fi

    if [[ -z "$current_user" ]]; then
        whoami_bin="$(acfs_generated_system_binary_path whoami 2>/dev/null || true)"
        if [[ -n "$whoami_bin" ]]; then
            current_user="$("$whoami_bin" 2>/dev/null || true)"
        fi
    fi

    [[ -n "$current_user" ]] || return 1
    printf '%s\\n' "$current_user"
}

acfs_generated_getent_passwd_entry() {
    local user="\${1-}"
    local getent_bin=""
    local passwd_entry=""
    local passwd_line=""
    local printed_any=false

    getent_bin="$(acfs_generated_system_binary_path getent 2>/dev/null || true)"
    if [[ -z "$user" ]]; then
        if [[ -n "$getent_bin" ]]; then
            while IFS= read -r passwd_line; do
                printf '%s\\n' "$passwd_line"
                printed_any=true
            done < <("$getent_bin" passwd 2>/dev/null || true)
            if [[ "$printed_any" == true ]]; then
                return 0
            fi
        fi

        [[ -r /etc/passwd ]] || return 1
        while IFS= read -r passwd_line; do
            printf '%s\\n' "$passwd_line"
        done < /etc/passwd
        return 0
    fi

    if [[ -n "$getent_bin" ]]; then
        passwd_entry="$("$getent_bin" passwd "$user" 2>/dev/null || true)"
    fi

    if [[ -z "$passwd_entry" ]] && [[ -r /etc/passwd ]]; then
        while IFS= read -r passwd_line; do
            [[ "\${passwd_line%%:*}" == "$user" ]] || continue
            passwd_entry="$passwd_line"
            break
        done < /etc/passwd
    fi

    [[ -n "$passwd_entry" ]] || return 1
    printf '%s\\n' "$passwd_entry"
}

acfs_generated_passwd_home_from_entry() {
    local passwd_entry="\${1:-}"
    local passwd_home=""

    [[ -n "$passwd_entry" ]] || return 1
    IFS=: read -r _ _ _ _ _ passwd_home _ <<< "$passwd_entry"
    if [[ -n "$passwd_home" ]] && [[ "$passwd_home" == /* ]] && [[ "$passwd_home" != "/" ]]; then
        printf '%s\\n' "\${passwd_home%/}"
        return 0
    fi

    return 1
}

acfs_generated_target_user_exists() {
    local user="\${1:-}"
    local id_bin=""

    [[ -n "$user" ]] || return 1
    id_bin="$(acfs_generated_system_binary_path id 2>/dev/null || true)"
    [[ -n "$id_bin" ]] || return 1
    "$id_bin" "$user" >/dev/null 2>&1
}

acfs_generated_default_home_for_new_user() {
    local user="\${1:-}"

    [[ -n "$user" ]] || return 1
    [[ "$user" =~ ^[a-z_][a-z0-9._-]*$ ]] || return 1

    if [[ "$user" == "root" ]]; then
        printf '/root\\n'
        return 0
    fi

    printf '/home/%s\\n' "$user"
}

# When running a generated installer directly (not sourced by install.sh),
# set sane defaults and derive ACFS paths from the script location so
# contract validation passes and local assets are discoverable.
if [[ "\${BASH_SOURCE[0]}" == "$0" ]]; then
    # Match install.sh defaults
    if [[ -z "\${TARGET_USER:-}" ]]; then
        if [[ $EUID -eq 0 ]] && [[ -z "\${SUDO_USER:-}" ]]; then
            _ACFS_DETECTED_USER="ubuntu"
        else
            _ACFS_DETECTED_USER="\${SUDO_USER:-}"
            if [[ -z "$_ACFS_DETECTED_USER" ]]; then
                _ACFS_DETECTED_USER="$(acfs_generated_resolve_current_user 2>/dev/null || true)"
            fi
            if [[ -z "$_ACFS_DETECTED_USER" ]]; then
                log_error "Unable to resolve the current user for TARGET_USER"
                exit 1
            fi
        fi
        TARGET_USER="$_ACFS_DETECTED_USER"
    fi
    unset _ACFS_DETECTED_USER

    if declare -f _acfs_validate_target_user >/dev/null 2>&1; then
        _acfs_validate_target_user "\${TARGET_USER}" "TARGET_USER" || exit 1
    elif [[ -z "\${TARGET_USER:-}" ]] || [[ ! "\${TARGET_USER}" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
        log_error "Invalid TARGET_USER '\${TARGET_USER:-<empty>}' (expected: lowercase user name like 'ubuntu')"
        exit 1
    fi

    MODE="\${MODE:-vibe}"

    _ACFS_EXPLICIT_TARGET_HOME="\${TARGET_HOME:-}"
    if [[ -n "$_ACFS_EXPLICIT_TARGET_HOME" ]]; then
        _ACFS_EXPLICIT_TARGET_HOME="\${_ACFS_EXPLICIT_TARGET_HOME%/}"
    fi
    _ACFS_RESOLVED_TARGET_HOME=""
    if declare -f _acfs_resolve_target_home >/dev/null 2>&1; then
        _ACFS_RESOLVED_TARGET_HOME="$(_acfs_resolve_target_home "\${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"
    else
        if [[ "\${TARGET_USER}" == "root" ]]; then
            _ACFS_RESOLVED_TARGET_HOME="/root"
        else
            _acfs_passwd_entry="$(acfs_generated_getent_passwd_entry "\${TARGET_USER}" 2>/dev/null || true)"
            if [[ -n "$_acfs_passwd_entry" ]]; then
                _ACFS_RESOLVED_TARGET_HOME="$(acfs_generated_passwd_home_from_entry "$_acfs_passwd_entry" 2>/dev/null || true)"
            else
                _acfs_current_user="$(acfs_generated_resolve_current_user 2>/dev/null || true)"
                _acfs_current_home="\${HOME:-}"
                if [[ -n "$_acfs_current_home" ]]; then
                    _acfs_current_home="\${_acfs_current_home%/}"
                fi
                if [[ "\${_acfs_current_user:-}" == "\${TARGET_USER}" ]] && [[ -n "$_acfs_current_home" ]] && [[ "$_acfs_current_home" == /* ]] && [[ "$_acfs_current_home" != "/" ]] && { [[ -z "$_ACFS_EXPLICIT_TARGET_HOME" ]] || [[ "$_acfs_current_home" == "$_ACFS_EXPLICIT_TARGET_HOME" ]]; }; then
                    _ACFS_RESOLVED_TARGET_HOME="$_acfs_current_home"
                fi
                unset _acfs_current_user _acfs_current_home
            fi
            unset _acfs_passwd_entry
        fi
    fi
    if [[ -z "$_ACFS_RESOLVED_TARGET_HOME" ]] && [[ $EUID -eq 0 ]] && ! acfs_generated_target_user_exists "\${TARGET_USER}"; then
        if [[ -n "$_ACFS_EXPLICIT_TARGET_HOME" ]] && [[ "$_ACFS_EXPLICIT_TARGET_HOME" == /* ]] && [[ "$_ACFS_EXPLICIT_TARGET_HOME" != "/" ]]; then
            _ACFS_RESOLVED_TARGET_HOME="$_ACFS_EXPLICIT_TARGET_HOME"
        else
            _ACFS_RESOLVED_TARGET_HOME="$(acfs_generated_default_home_for_new_user "\${TARGET_USER}" 2>/dev/null || true)"
        fi
    fi
    if [[ -n "$_ACFS_RESOLVED_TARGET_HOME" ]]; then
        TARGET_HOME="\${_ACFS_RESOLVED_TARGET_HOME%/}"
    fi
    unset _ACFS_EXPLICIT_TARGET_HOME _ACFS_RESOLVED_TARGET_HOME

    if [[ -z "\${TARGET_HOME:-}" ]] || [[ "\${TARGET_HOME}" == "/" ]] || [[ "\${TARGET_HOME}" != /* ]]; then
        log_error "Invalid TARGET_HOME for '\${TARGET_USER}': \${TARGET_HOME:-<empty>} (must be an absolute path and cannot be '/')"
        exit 1
    fi

    # Internal path/checksum authority is process-minted in direct mode. Never
    # accept caller-provided ACFS_* path overrides or CHECKSUMS_FILE here.
    unset ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR
    unset ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML CHECKSUMS_FILE
    unset ACFS_MANIFEST_INDEX_LOADED ACFS_GENERATED_SELECTION_READY
    if ! ACFS_BOOTSTRAP_DIR="$(/usr/bin/readlink -f -- "$ACFS_GENERATED_SCRIPT_DIR/../.." 2>/dev/null)" \
        || [[ -z "$ACFS_BOOTSTRAP_DIR" ]] \
        || [[ "$ACFS_BOOTSTRAP_DIR" == "/" ]] \
        || [[ ! -d "$ACFS_BOOTSTRAP_DIR" ]]; then
        log_error "Unable to derive generated installer repository root"
        exit 1
    fi

    ACFS_BIN_DIR="\${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}"
    if [[ -z "\${ACFS_BIN_DIR:-}" ]] || [[ "\${ACFS_BIN_DIR}" == "/" ]] || [[ "\${ACFS_BIN_DIR}" != /* ]]; then
        log_error "ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: \${ACFS_BIN_DIR:-<empty>})"
        exit 1
    fi
    ACFS_LIB_DIR="$ACFS_BOOTSTRAP_DIR/scripts/lib"
    ACFS_GENERATED_DIR="$ACFS_BOOTSTRAP_DIR/scripts/generated"
    ACFS_ASSETS_DIR="$ACFS_BOOTSTRAP_DIR/acfs"
    ACFS_CHECKSUMS_YAML="$ACFS_BOOTSTRAP_DIR/checksums.yaml"
    ACFS_MANIFEST_YAML="$ACFS_BOOTSTRAP_DIR/acfs.manifest.yaml"

    export TARGET_USER TARGET_HOME MODE ACFS_BIN_DIR
    export ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR ACFS_CHECKSUMS_YAML ACFS_MANIFEST_YAML

fi

acfs_generated_ensure_selection() {
    if [[ "\${ACFS_MANIFEST_INDEX_LOADED:-false}" != "true" ]]; then
        local manifest_index="\${ACFS_GENERATED_DIR:-$ACFS_GENERATED_SCRIPT_DIR}/manifest_index.sh"
        if [[ ! -f "$manifest_index" ]]; then
            log_error "Manifest index not found: $manifest_index"
            return 1
        fi
        source "$manifest_index"
        ACFS_MANIFEST_INDEX_LOADED=true
        export ACFS_MANIFEST_INDEX_LOADED
    fi

    if [[ "\${ACFS_GENERATED_SELECTION_READY:-false}" != "true" ]]; then
        if ! declare -f acfs_resolve_selection >/dev/null 2>&1; then
            log_error "Install selection helper not loaded"
            return 1
        fi
        acfs_resolve_selection || return 1
        ACFS_GENERATED_SELECTION_READY=true
        export ACFS_GENERATED_SELECTION_READY
    fi

    return 0
}

acfs_generated_should_run_module() {
    local module_id="\${1:-}"
    [[ -n "$module_id" ]] || return 1
    acfs_generated_ensure_selection || return 1
    should_run_module "$module_id"
}

# Source contract validation
if [[ -f "$ACFS_GENERATED_SCRIPT_DIR/../lib/contract.sh" ]]; then
    source "$ACFS_GENERATED_SCRIPT_DIR/../lib/contract.sh"
fi

# Optional security verification for upstream installer scripts.
# Scripts that need it should call: acfs_security_init
ACFS_SECURITY_READY=false
acfs_security_init() {
    if [[ "\${ACFS_SECURITY_READY}" = "true" ]]; then
        return 0
    fi

    local security_lib="$ACFS_GENERATED_SCRIPT_DIR/../lib/security.sh"
    if [[ ! -f "$security_lib" ]]; then
        log_error "Security library not found: $security_lib"
        return 1
    fi

    # Use ACFS_CHECKSUMS_YAML if set by install.sh bootstrap (overrides security.sh default)
    if [[ -n "\${ACFS_CHECKSUMS_YAML:-}" ]]; then
        export CHECKSUMS_FILE="\${ACFS_CHECKSUMS_YAML}"
    fi

    # shellcheck source=../lib/security.sh
    # shellcheck disable=SC1091  # runtime relative source
    source "$security_lib"
    load_checksums || { log_error "Failed to load checksums.yaml"; return 1; }
    ACFS_SECURITY_READY=true
    return 0
}
`;

function sourceOnlyHeader(message: string): string {
  return HEADER.replace(
    "#!/bin/bash -p\n# shellcheck disable=SC1090,SC1091\n",
    `#!/bin/bash -p
# shellcheck disable=SC1090,SC1091
if [[ "\${BASH_SOURCE[0]}" == "$0" ]]; then
    builtin printf '%s\\n' '${message}' >&2
    exit 2
fi
`,
  );
}

const MANIFEST_INDEX_HEADER = `#!/usr/bin/env bash
# shellcheck disable=SC2034
# ============================================================
# AUTO-GENERATED FROM acfs.manifest.yaml - DO NOT EDIT
# Regenerate: bun run generate (from packages/manifest)
# ============================================================
# Data-only manifest index. Safe to source.
`;

const INTERNAL_CHECKSUMS_HEADER = `#!/usr/bin/env bash
# shellcheck disable=SC2034
# ============================================================
# AUTO-GENERATED internal script checksums - DO NOT EDIT
# Regenerate: bun run generate (from packages/manifest)
# ============================================================
# SHA256 checksums for checksum-controlled runtime files (bd-3tpl).
# Parsed as inert data by install.sh and used by check-manifest-drift.sh.
`;

/**
 * Critical internal scripts that should be checksummed.
 * Paths are relative to PROJECT_ROOT.
 */
const INTERNAL_SCRIPTS_TO_CHECKSUM = [
  "install.sh",
  "checksums.yaml",
  "scripts/preflight.sh",
  "scripts/lib/security.sh",
  "scripts/lib/apt_modules.sh",
  "scripts/lib/holds.sh",
  "scripts/lib/github_api.sh",
  "scripts/lib/contract.sh",
  "scripts/lib/update.sh",
  "scripts/lib/doctor.sh",
  "scripts/lib/acfs-services.sh",
  "scripts/lib/doctor_fix.sh",
  "scripts/lib/offline_artifact_pack.sh",
  "scripts/lib/provisioning_packet.sh",
  "scripts/lib/autofix.sh",
  "scripts/lib/autofix_existing.sh",
  "scripts/lib/ubuntu_upgrade.sh",
  "scripts/lib/upgrade_resume.sh",
  "scripts/lib/install_helpers.sh",
  "scripts/lib/logging.sh",
  "scripts/lib/output.sh",
  "scripts/lib/gum_ui.sh",
  "scripts/lib/progress.sh",
  "scripts/lib/state.sh",
  "scripts/lib/report.sh",
  "scripts/lib/error_tracking.sh",
  "scripts/lib/session.sh",
  "scripts/lib/errors.sh",
  "scripts/lib/user.sh",
  "scripts/lib/tools.sh",
  "scripts/lib/tailscale.sh",
  "scripts/lib/webhook.sh",
  "scripts/lib/notify.sh",
  "scripts/lib/stack.sh",
  "scripts/lib/export-config.sh",
  "scripts/acfs-global",
  "scripts/acfs-update",
  "scripts/lib/nightly_update.sh",
  "scripts/templates/acfs-upgrade-resume.service",
  "scripts/templates/acfs-nightly-update.service",
  "scripts/templates/acfs-nightly-update.timer",
  "packages/onboard/onboard.sh",
  "VERSION",
  "acfs.manifest.yaml",
  "acfs/AGENTS.md",
  "acfs/onboard/docs/ntm/command_palette.md",
  "acfs/tmux/tmux.conf",
  "acfs/zsh/acfs.zshrc",
  "acfs/zsh/p10k.zsh",
  "scripts/completions/_acfs",
  "scripts/completions/acfs.bash",
  "scripts/generate-root-agents-md.sh",
  "scripts/lib/agy_e2e_harness.sh",
  "scripts/lib/agy_locked.py",
  "scripts/lib/agy_model_guard.sh",
  "scripts/lib/capacity.sh",
  "scripts/lib/changelog.sh",
  "scripts/lib/cheatsheet.sh",
  "scripts/lib/continue.sh",
  "scripts/lib/credential_preflight.sh",
  "scripts/lib/dashboard.sh",
  "scripts/lib/info.sh",
  "scripts/lib/landing_plane.sh",
  "scripts/lib/module_selector.sh",
  "scripts/lib/newproj.sh",
  "scripts/lib/newproj_agents.sh",
  "scripts/lib/newproj_detect.sh",
  "scripts/lib/newproj_errors.sh",
  "scripts/lib/newproj_logging.sh",
  "scripts/lib/newproj_screens.sh",
  "scripts/lib/newproj_screens/screen_agents_preview.sh",
  "scripts/lib/newproj_screens/screen_confirmation.sh",
  "scripts/lib/newproj_screens/screen_directory.sh",
  "scripts/lib/newproj_screens/screen_features.sh",
  "scripts/lib/newproj_screens/screen_progress.sh",
  "scripts/lib/newproj_screens/screen_project_name.sh",
  "scripts/lib/newproj_screens/screen_success.sh",
  "scripts/lib/newproj_screens/screen_tech_stack.sh",
  "scripts/lib/newproj_screens/screen_welcome.sh",
  "scripts/lib/newproj_tui.sh",
  "scripts/lib/ntm_policy.py",
  "scripts/lib/notifications.sh",
  "scripts/lib/policy_lint.sh",
  "scripts/lib/provenance.sh",
  "scripts/lib/rescue.sh",
  "scripts/lib/status.sh",
  "scripts/lib/support.sh",
  "scripts/lib/swarm_assign.sh",
  "scripts/lib/swarm_calibration.sh",
  "scripts/lib/swarm_convergence.sh",
  "scripts/lib/swarm_doctor.sh",
  "scripts/lib/swarm_fleet_probe.sh",
  "scripts/lib/swarm_inventory.sh",
  "scripts/lib/swarm_launch.sh",
  "scripts/lib/swarm_launch_recovery.py",
  "scripts/lib/swarm_packet.sh",
  "scripts/lib/swarm_plan.sh",
  "scripts/lib/swarm_simulation.sh",
  "scripts/lib/swarm_status.sh",
  "scripts/services-setup.sh",
  "scripts/agent-readiness-audit.sh",
  "packages/manifest/src/agent-readiness-audit.ts",
  "packages/manifest/src/agent-profile-rehearsal.ts",
  "packages/manifest/src/binary-architecture.ts",
  "scripts/generated/manifest_index.sh",
  "scripts/generated/doctor_checks.sh",
  "scripts/generated/install_all.sh",
  ...MODULE_CATEGORIES.map((category) => `scripts/generated/install_${category}.sh`),
] as const;

// ============================================================
// Security Constants
// ============================================================

/**
 * Allowlist of valid runners for verified_installer.
 * SECURITY: Only allow known-safe shell interpreters.
 * Must match schema.ts VerifiedInstallerRunnerSchema.
 */
const ALLOWED_RUNNERS = new Set(["bash", "sh"]);

// ============================================================
// Helpers
// ============================================================

/**
 * Shell-safe quoting using single quotes.
 * Single quotes prevent all shell expansion except for the single quote character itself.
 * To include a single quote: close the quote, add escaped quote, reopen quote.
 *
 * SECURITY: This is the only safe way to quote arbitrary strings for shell execution.
 *
 * @example
 * shellQuote("hello world") → "'hello world'"
 * shellQuote("it's") → "'it'\\''s'" (which produces: it's)
 * shellQuote("$HOME") → "'$HOME'" (no expansion)
 * shellQuote("$(rm -rf /)") → "'$(rm -rf /)'" (no command execution)
 */
function shellQuote(str: string): string {
  // Replace each single quote with: '\'' (close quote, escaped quote, reopen quote)
  const escaped = str.replace(/'/g, "'\\''");
  return `'${escaped}'`;
}

/**
 * Quote verified-installer args.
 *
 * Most args are treated as literal words (single-quoted) to prevent injection.
 * However, we allow specific runtime variables to be expanded:
 * - TARGET_HOME
 * - TARGET_USER
 * - TARGET_USER with Ubuntu default fallback
 * - ACFS_BIN_DIR with the target-home .local/bin fallback
 * - $$ for per-process temp directories
 *
 * SECURITY:
 * - We do NOT use a blacklist (e.g. banning `$(`).
 * - We use a strict tokenizer: allowed variables are wrapped in double quotes `"..."`,
 *   and EVERYTHING else is wrapped in single quotes `'...'`.
 * - This ensures that input like `$(rm -rf /)` is treated as a literal string `'$(rm -rf /)'`.
 */
function shellQuoteVerifiedInstallerArg(str: string): string {
  if (str === "") return "''";

  // Regex to capture allowed variables.
  // Order matters: match longest tokens first (${VAR} before $VAR).
  // capturing group () is included in split output.
  const variablePattern =
    /(\$\{ACFS_BIN_DIR:-\$TARGET_HOME\/\.local\/bin\}|\$\{TARGET_USER:-ubuntu\}|\$\{TARGET_HOME\}|\$TARGET_HOME|\$\{TARGET_USER\}|\$TARGET_USER|\$\$)/g;

  const parts = str.split(variablePattern);

  return parts
    .map((part) => {
      // If it's one of our allowed variables, wrap in double quotes to allow expansion
      if (
        part === "${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}" ||
        part === "${TARGET_USER:-ubuntu}" ||
        part === "${TARGET_HOME}" ||
        part === "$TARGET_HOME" ||
        part === "${TARGET_USER}" ||
        part === "$TARGET_USER" ||
        part === "$$"
      ) {
        return `"${part}"`;
      }
      // Otherwise, strict single quoting
      // Optimization: skip empty parts (result of split) to avoid empty '' strings
      if (part === "") return "";
      return shellQuote(part);
    })
    .join("");
}

/**
 * Build the command that executes a fully staged verified installer file.
 *
 * SECURITY: Uses shellQuote() to prevent command injection via args.
 * Runner must be in ALLOWED_RUNNERS (enforced by schema, validated here too).
 */
function buildVerifiedInstallerFileCommand(module: Module): string {
  const vi = module.verified_installer;
  if (!vi) return "";

  if (module.run_as !== "target_user") {
    throw new Error(
      `SECURITY: verified installer for module "${module.id}" must use the clean target-user runner.`,
    );
  }

  // SECURITY: Validate runner is in allowlist (belt-and-suspenders with schema)
  if (!ALLOWED_RUNNERS.has(vi.runner)) {
    throw new Error(
      `SECURITY: Invalid runner "${vi.runner}" for module "${module.id}". ` +
        `Only ${Array.from(ALLOWED_RUNNERS).join(", ")} allowed.`,
    );
  }

  const parts: string[] = ["run_as_target_runner"];
  if (vi.tool === "uv") {
    // uv otherwise skips verification of its downloaded archive if the clean
    // target environment has no usable sha256sum. The runner enforces this
    // immediately before execution without consuming the installer stream.
    parts.push(shellQuote("--acfs-require-sha256sum"));
  }
  const envVars = vi.env ?? [];
  const args = vi.args ?? [];
  const tmpdirEnvValue = verifiedInstallerTmpdirEnvValue(module);

  if (envVars.length > 0) {
    parts.push(shellQuote("env"));
    for (const envVar of envVars) {
      if (tmpdirEnvValue && envVar.startsWith("TMPDIR=")) {
        parts.push('"TMPDIR=$verified_installer_tmpdir"');
      } else {
        parts.push(shellQuoteVerifiedInstallerArg(envVar));
      }
    }
  }
  parts.push(shellQuote(vi.runner));

  // A leading `--` is a manifest-only separator and is never passed to the
  // interpreter. Any later separator would imply runner options and is unsafe.
  const scriptArgs = normalizeVerifiedInstallerScriptArgs(module.id, args);

  // The file is created by acfs_security_mktemp, populated only after
  // verification succeeds, and made read-only before this command runs.
  // Executing it by pathname prevents a late producer/read failure from
  // feeding and executing only a prefix of the verified script.
  parts.push('"$verified_installer_file"');

  if (scriptArgs.length > 0) {
    for (const arg of scriptArgs) {
      parts.push(module.plugin ? shellQuote(arg) : shellQuoteVerifiedInstallerArg(arg));
    }
  }
  if (!module.plugin && vi.tool === "aadc") {
    // security.sh owns the reviewed release/architecture/checksum mapping.
    // Pass the complete argv so upstream never takes its source fallback.
    parts.push('"${aadc_release_args[@]}"');
  }

  // Its output goes into a file, so nobody could see a question that it asks,
  // and with a terminal here it would wait for the answer forever.
  parts.push("< /dev/null");

  return parts.join(" ");
}

export function normalizeVerifiedInstallerScriptArgs(
  moduleId: string,
  args: readonly string[],
): string[] {
  const separatorIndex = args.indexOf("--");
  if (separatorIndex > 0) {
    throw new Error(
      `SECURITY: verified installer for module "${moduleId}" contains runner options before --.`,
    );
  }
  return separatorIndex === 0 ? args.slice(1) : [...args];
}

function verifiedInstallerTmpdirEnvValue(module: Module): string | null {
  if (module.run_as !== "target_user") return null;

  const envVars = module.verified_installer?.env ?? [];
  const tmpdirEnv = envVars.find((envVar) => envVar.startsWith("TMPDIR="));
  if (!tmpdirEnv) return null;

  const value = tmpdirEnv.slice("TMPDIR=".length);
  return value.length > 0 ? value : null;
}

/**
 * Execution context of a module's verify commands: verify_run_as when the
 * manifest sets it, otherwise run_as (#461). The installer's post-install
 * verify and the generated doctor checks both use it, so a verify command
 * always means the same thing.
 */
function verifyRunAs(module: Module): RunAs {
  return module.verify_run_as ?? module.run_as;
}

/**
 * Map module.run_as to the appropriate shell helper function name
 */
function getRunAsShellHelper(runAs: string): string {
  switch (runAs) {
    case "target_user":
      return "run_as_target_shell";
    case "root":
      return "run_as_root_shell";
    case "current":
    default:
      return "run_as_current_shell";
  }
}

/**
 * Generate a heredoc delimiter from module ID (sanitized, collision-resistant)
 */
function toHeredocDelimiter(moduleId: string): string {
  // Convert module.id to SCREAMING_SNAKE_CASE and prefix with INSTALL_
  return "INSTALL_" + moduleId.replace(/\./g, "_").toUpperCase();
}

/**
 * Convert module ID to a check ID for doctor
 * Currently a passthrough - kept for future extensibility
 */
function toCheckId(moduleId: string): string {
  return moduleId;
}

/**
 * Escape special characters for use inside double-quoted bash strings.
 * Handles: backslash, double-quote, dollar sign, backtick
 */
function escapeBash(str: string): string {
  return str
    .replace(/\\/g, "\\\\") // Backslash first (order matters)
    .replace(/"/g, '\\"') // Double quotes
    .replace(/\$/g, "\\$") // Dollar sign (prevents variable expansion)
    .replace(/`/g, "\\`") // Backticks (prevents command substitution)
    .replace(/\n/g, " ") // Newlines break double-quoted strings in generated scripts
    .replace(/\r/g, ""); // Strip carriage returns
}

/**
 * Encode a doctor-check command into a single-line, tab-safe representation.
 *
 * Why:
 * - We store checks as tab-delimited records in a bash array.
 * - `read` consumes a single line, so raw newlines in commands break parsing.
 *
 * Encoding rules (decoded via `printf '%b'` at runtime):
 * - Backslash -> \\ (preserves literal backslashes, prevents accidental escape decoding)
 * - Tab -> \t  (keeps records parseable)
 * - Newline -> \n (restores multi-line scripts when running the check)
 */
function encodeDoctorCommand(cmd: string): string {
  return cmd.replace(/\\/g, "\\\\").replace(/\t/g, "\\t").replace(/\r?\n/g, "\\n");
}

const OPTIONAL_VERIFY_TRUE_SUFFIX = /\s*\|\|\s*true\s*(?:#.*)?$/;

export function isOptionalVerifyCommand(command: string): boolean {
  return OPTIONAL_VERIFY_TRUE_SUFFIX.test(command);
}

export function stripOptionalVerifySuffix(command: string): string {
  return command.replace(OPTIONAL_VERIFY_TRUE_SUFFIX, "").trim();
}

/**
 * Sanitize a string for use in a bash comment.
 * Replaces newlines and other control characters with spaces to prevent
 * breaking the generated script structure.
 */
function sanitizeForBashComment(str: string): string {
  return str.replace(/[\u0000-\u001f\u007f]+/gu, " ").trim();
}

function indentLines(lines: string[], spaces: number): string[] {
  const pad = " ".repeat(spaces);
  return lines.map((line) => (line.length === 0 ? line : `${pad}${line}`));
}

function moduleFailureLines(module: Module, reason: string): string[] {
  const escapedReason = escapeBash(reason);

  if (module.optional) {
    return [
      `log_warn "${module.id}: ${escapedReason}"`,
      "# Optional-module failures are warnings on a default install, but a",
      "# module the user explicitly named with --only had exactly one job:",
      "# propagate the failure instead of reporting phase success (#373).",
      "if declare -f acfs_module_explicitly_selected >/dev/null 2>&1 \\",
      `    && acfs_module_explicitly_selected "${module.id}"; then`,
      `  log_error "${module.id}: explicitly requested via --only; treating optional-module failure as fatal"`,
      "  return 1",
      "fi",
      "if type -t record_skipped_tool >/dev/null 2>&1; then",
      `  record_skipped_tool "${module.id}" "${escapedReason}"`,
      "elif type -t state_tool_skip >/dev/null 2>&1; then",
      `  state_tool_skip "${module.id}"`,
      "fi",
      "return 0",
    ];
  }

  return [`log_error "${module.id}: ${escapedReason}"`, "return 1"];
}

function generatedHelperPreludeLines(): string[] {
  const startMarker = "acfs_generated_system_binary_path() {";
  const endMarker = "\n# When running a generated installer directly";
  const start = HEADER.indexOf(startMarker);
  const end = HEADER.indexOf(endMarker, start);

  if (start < 0 || end < 0) {
    throw new Error("Generated helper prelude markers not found in header");
  }

  return HEADER.slice(start, end).trimEnd().split("\n");
}

function generatedSystemBinaryPreludeLines(): string[] {
  const startMarker = "acfs_generated_system_binary_path() {";
  const endMarker = "\n\nacfs_generated_resolve_current_user() {";
  const start = HEADER.indexOf(startMarker);
  const end = HEADER.indexOf(endMarker, start);

  if (start < 0 || end < 0) {
    throw new Error("Generated system-binary helper prelude markers not found in header");
  }

  return HEADER.slice(start, end).trimEnd().split("\n");
}

function commandLinesNeedGeneratedHelpers(commandLines: string[]): boolean {
  return commandLines.some((line) => line.includes("acfs_generated_"));
}

function commandLinesNeedPrimaryBinHelpers(commandLines: string[]): boolean {
  return commandLines.some(
    (line) =>
      line.includes("acfs_child_") ||
      line.includes("acfs_link_primary_bin_command") ||
      line.includes("acfs_install_executable_into_primary_bin"),
  );
}

function grokHelperPreludeLines(): string[] {
  grokHelperSnapshot ??= readRegularFileNoFollow(GROK_HELPERS_PATH, "Grok command helpers");
  const source = grokHelperSnapshot.toString("utf-8");
  const startMarker = "# BEGIN ACFS GROK COMMAND HELPERS\n";
  const endMarker = "\n# END ACFS GROK COMMAND HELPERS";
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  if (start < 0 || end < 0) {
    throw new Error("Grok command helper markers not found in security.sh");
  }
  return source.slice(start + startMarker.length, end).split("\n");
}

function agentMailHelperPreludeLines(): string[] {
  agentMailHelperSnapshot ??= readRegularFileNoFollow(AGENT_MAIL_HELPERS_PATH, "Agent Mail readiness helpers");
  const source = agentMailHelperSnapshot.toString("utf-8");
  const startMarker = "# BEGIN ACFS AGENT MAIL READINESS HELPERS\n";
  const endMarker = "\n# END ACFS AGENT MAIL READINESS HELPERS";
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  if (start < 0 || end < 0) {
    throw new Error("Agent Mail readiness helper markers not found in acfs-services.sh");
  }
  return source.slice(start + startMarker.length, end).split("\n");
}

function aptModuleHelperPreludeLines(): string[] {
  aptModuleHelperSnapshot ??= readRegularFileNoFollow(APT_MODULE_HELPERS_PATH, "APT module helpers");
  return aptModuleHelperSnapshot.toString("utf-8").trimEnd().split("\n");
}

function primaryBinHelperPreludeLines(): string[] {
  return [
    "acfs_child_log_error() {",
    "    if declare -f log_error >/dev/null 2>&1; then",
    '        log_error "$@"',
    "    else",
    '        echo "[ERROR] $*" >&2',
    "    fi",
    "}",
    "",
    "acfs_child_primary_bin_dir() {",
    '    local primary_bin_dir="${ACFS_BIN_DIR:-}"',
    '    local fallback_home="${HOME:-}"',
    "",
    '    if [[ -z "$primary_bin_dir" ]]; then',
    '        if [[ -z "$fallback_home" ]] || [[ "$fallback_home" == "/" ]] || [[ "$fallback_home" != /* ]]; then',
    '            acfs_child_log_error "ACFS_BIN_DIR is unset and HOME is not a usable absolute path"',
    "            return 1",
    "        fi",
    '        primary_bin_dir="$fallback_home/.local/bin"',
    "    fi",
    "",
    '    if [[ -z "$primary_bin_dir" ]] || [[ "$primary_bin_dir" == "/" ]] || [[ "$primary_bin_dir" != /* ]]; then',
    "        acfs_child_log_error \"ACFS_BIN_DIR must be an absolute path and cannot be '/' (got: ${primary_bin_dir:-<empty>})\"",
    "        return 1",
    "    fi",
    "",
    "    printf '%s\\n' \"$primary_bin_dir\"",
    "}",
    "",
    "acfs_child_primary_bin_requires_root() {",
    '    local primary_bin_dir="$1"',
    '    local target_home="${TARGET_HOME:-${HOME:-}}"',
    "",
    '    [[ -n "$target_home" && "$target_home" == /* && "$target_home" != "/" ]] || return 0',
    '    case "$primary_bin_dir" in',
    '        "$target_home"|"$target_home"/*) return 1 ;;',
    "        *) return 0 ;;",
    "    esac",
    "}",
    "",
    "acfs_child_run_root_bin_command() {",
    '    if [[ -z "${1:-}" || "${1:-}" != /* ]]; then',
    '        acfs_child_log_error "Root primary bin command must be an absolute trusted path (got: ${1:-<empty>})"',
    "        return 1",
    "    fi",
    "",
    "    if [[ $EUID -eq 0 ]]; then",
    '        "$@"',
    "        return $?",
    "    fi",
    "",
    '    local sudo_bin=""',
    '    sudo_bin="$(acfs_generated_system_binary_path sudo 2>/dev/null || true)"',
    '    if [[ -n "$sudo_bin" ]]; then',
    '        "$sudo_bin" -n "$@"',
    "        return $?",
    "    fi",
    "",
    '    acfs_child_log_error "Primary bin dir requires root, but sudo is unavailable: ${ACFS_BIN_DIR:-<unset>}"',
    "    return 1",
    "}",
    "",
    "acfs_child_primary_bin_tool_path() {",
    '    local name="${1:-}"',
    '    local tool_path=""',
    "",
    '    tool_path="$(acfs_generated_system_binary_path "$name" 2>/dev/null || true)"',
    '    if [[ -z "$tool_path" ]]; then',
    '        acfs_child_log_error "Unable to locate trusted $name for primary bin operation"',
    "        return 1",
    "    fi",
    "",
    "    printf '%s\\n' \"$tool_path\"",
    "}",
    "",
    "acfs_child_ensure_primary_bin_dir() {",
    '    local primary_bin_dir="$1"',
    '    local mkdir_bin=""',
    "",
    '    mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1',
    "",
    '    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then',
    '        acfs_child_run_root_bin_command "$mkdir_bin" -p "$primary_bin_dir"',
    "        return $?",
    "    fi",
    "",
    '    "$mkdir_bin" -p "$primary_bin_dir"',
    "}",
    "",
    "acfs_link_primary_bin_command() {",
    '    local source_path="$1"',
    '    local command_name="$2"',
    '    local primary_bin_dir=""',
    '    local dest_path=""',
    '    local ln_bin=""',
    "",
    '    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1',
    '    dest_path="$primary_bin_dir/$command_name"',
    '    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1',
    '    ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1',
    "",
    '    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then',
    '        acfs_child_run_root_bin_command "$ln_bin" -sf "$source_path" "$dest_path"',
    "        return $?",
    "    fi",
    "",
    '    "$ln_bin" -sf "$source_path" "$dest_path"',
    "}",
    "",
    "acfs_install_executable_into_primary_bin() {",
    '    local src_path="$1"',
    '    local command_name="$2"',
    '    local primary_bin_dir=""',
    '    local dest_path=""',
    '    local install_bin=""',
    "",
    '    primary_bin_dir="$(acfs_child_primary_bin_dir)" || return 1',
    '    dest_path="$primary_bin_dir/$command_name"',
    '    acfs_child_ensure_primary_bin_dir "$primary_bin_dir" || return 1',
    '    install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1',
    "",
    '    if acfs_child_primary_bin_requires_root "$primary_bin_dir"; then',
    '        acfs_child_run_root_bin_command "$install_bin" -m 0755 "$src_path" "$dest_path"',
    "        return $?",
    "    fi",
    "",
    '    "$install_bin" -m 0755 "$src_path" "$dest_path"',
    "}",
  ];
}

function commandLinesWithChildHelperPreludes(commandLines: string[]): string[] {
  const preludeLines: string[] = [];
  const needsGeneratedHelpers = commandLinesNeedGeneratedHelpers(commandLines);
  const needsPrimaryBinHelpers = commandLinesNeedPrimaryBinHelpers(commandLines);

  if (needsGeneratedHelpers) {
    preludeLines.push(
      "# Generated helper functions used by this child shell.",
      ...generatedHelperPreludeLines(),
      "",
    );
  } else if (needsPrimaryBinHelpers) {
    preludeLines.push(
      "# Generated helper functions used by this child shell.",
      ...generatedSystemBinaryPreludeLines(),
      "",
    );
  }

  if (needsPrimaryBinHelpers) {
    preludeLines.push(
      "# Primary-bin helper functions used by this child shell.",
      ...primaryBinHelperPreludeLines(),
      "",
    );
  }

  if (commandLines.some((line) => line.includes("acfs_grok_"))) {
    preludeLines.push(
      "# Shared Grok command ownership checks from security.sh.",
      ...grokHelperPreludeLines(),
      "",
    );
  }

  if (commandLines.some((line) => line.includes("acfs_agent_mail_health_probe"))) {
    preludeLines.push(
      "# Shared Agent Mail readiness deadline from acfs-services.sh.",
      ...agentMailHelperPreludeLines(),
      "",
    );
  }

  if (commandLines.some((line) => line.includes("acfs_apt_module_"))) {
    preludeLines.push(
      "# Shared package installation and repair recipes from apt_modules.sh.",
      ...aptModuleHelperPreludeLines(),
      "",
    );
  }

  if (preludeLines.length === 0) {
    return commandLines;
  }

  return [...preludeLines, ...commandLines];
}

function wrapCommandBlock(
  module: Module,
  summary: string,
  commandLines: string[],
  failureReason: string,
): string[] {
  const lines: string[] = [];
  const escapedSummary = escapeBash(summary);

  lines.push('    if [[ "${DRY_RUN:-false}" = "true" ]]; then');
  lines.push(`        log_info "dry-run: ${escapedSummary}"`);
  lines.push("    else");
  lines.push("        if ! {");
  lines.push(...indentLines(commandLines, 12));
  lines.push("        }; then");
  lines.push(...indentLines(moduleFailureLines(module, failureReason), 12));
  lines.push("        fi");
  lines.push("    fi");

  return lines;
}

/**
 * Wrap install commands in a run_as_*_shell heredoc
 * Uses single-quoted delimiter to prevent outer shell expansion
 */
function wrapInstallHeredoc(
  module: Module,
  summary: string,
  commandLines: string[],
  failureReason: string,
  runAs: RunAs = module.run_as,
): string[] {
  const lines: string[] = [];
  const escapedSummary = escapeBash(summary);
  const shellHelper = getRunAsShellHelper(runAs);
  const delimiter = toHeredocDelimiter(module.id);

  lines.push('    if [[ "${DRY_RUN:-false}" = "true" ]]; then');
  lines.push(`        log_info "dry-run: ${escapedSummary} (${runAs})"`);
  lines.push("    else");
  lines.push(`        if ! ${shellHelper} <<'${delimiter}'`);
  // Commands inside heredoc (no extra indentation - heredoc is literal)
  for (const cmd of commandLinesWithChildHelperPreludes(commandLines)) {
    lines.push(cmd);
  }
  lines.push(delimiter);
  lines.push("        then");
  lines.push(...indentLines(moduleFailureLines(module, failureReason), 12));
  lines.push("        fi");
  lines.push("    fi");

  return lines;
}

function wrapVerifyHeredoc(
  module: Module,
  summary: string,
  commandLines: string[],
  isOptional: boolean,
): string[] {
  const lines: string[] = [];
  const escapedSummary = escapeBash(summary);
  const runAs = verifyRunAs(module);
  const label = isOptional ? "verify (optional)" : "verify";
  const delimiter = toHeredocDelimiter(module.id);

  lines.push('    if [[ "${DRY_RUN:-false}" = "true" ]]; then');
  lines.push(`        log_info "dry-run: ${label}: ${escapedSummary} (${runAs})"`);
  lines.push("    else");
  lines.push(`        if ! acfs_run_verification_heredoc ${runAs} <<'${delimiter}'`);
  // Reviewed verification carries its own minimal trusted guard helpers.
  for (const cmd of module.plugin ? commandLines : commandLinesWithChildHelperPreludes(commandLines)) {
    lines.push(cmd);
  }
  lines.push(delimiter);
  lines.push("        then");
  if (isOptional) {
    lines.push(`            log_warn "Optional verify failed: ${module.id}"`);
  } else {
    lines.push(...indentLines(moduleFailureLines(module, `verify failed: ${summary}`), 12));
  }
  lines.push("        fi");
  lines.push("    fi");

  return lines;
}

function generatePreInstallCheck(module: Module): string[] {
  const check = module.pre_install_check;
  if (!check) {
    return [];
  }

  const lines: string[] = [];
  const shellHelper = getRunAsShellHelper(check.run_as);
  const delimiter = toHeredocDelimiter(`${module.id}_PRE_INSTALL_CHECK`);
  const blockLines = check.command.includes("\n")
    ? check.command
        .replace(/^\|?\n?/, "")
        .trim()
        .split("\n")
    : [check.command.trim()];
  const summary = summarizeShellBlock(blockLines, "pre-install check");
  const escapedSummary = escapeBash(summary);

  lines.push('    if [[ "${DRY_RUN:-false}" = "true" ]]; then');
  lines.push(`        log_info "dry-run: pre-install check: ${escapedSummary} (${check.run_as})"`);
  lines.push("    else");
  lines.push(`        if ! ${shellHelper} <<'${delimiter}'`);
  for (const line of commandLinesWithChildHelperPreludes(blockLines)) {
    lines.push(line);
  }
  lines.push(delimiter);
  lines.push("        then");
  lines.push(...indentLines(moduleFailureLines(module, check.skip_message), 12));
  lines.push("        fi");
  lines.push("    fi");

  return lines;
}

/**
 * Skip a module declared for other distro families (#385, #477).
 *
 * install.sh's legacy paths and doctor already honor `families`, but a
 * selection-filtered run (--only/--skip) dispatches every category to these
 * generated functions, so the declaration must hold here too. An unset
 * ACFS_DISTRO_FAMILY means ubuntu, as in acfs_module_supports_family.
 */
function generateFamilyGuard(module: Module): string[] {
  const families = module.families;
  if (!families || families.length === 0) {
    return [];
  }

  const supported = families.join(" ");
  return [
    '    case "${ACFS_DISTRO_FAMILY:-ubuntu}" in',
    `        ${families.join("|")}) ;;`,
    "        *)",
    `            log_info "Skipping ${module.id} (not supported on the \${ACFS_DISTRO_FAMILY:-ubuntu} distro family; supported: ${supported})"`,
    "            return 0",
    "            ;;",
    "    esac",
  ];
}

function getModulePhase(module: Module): number {
  return module.phase ?? 1;
}

function joinList(values?: string[]): string {
  if (!values || values.length === 0) {
    return "";
  }
  return values.join(",");
}

function selectionDependencies(module: Module): string[] {
  const dependencies = [...(module.dependencies ?? [])];
  // A module whose install OR verify runs as the target user needs the target
  // account normalized first, even in a targeted --only install (#461).
  if (
    (module.run_as === "target_user" || verifyRunAs(module) === "target_user") &&
    module.id !== "users.ubuntu" &&
    !dependencies.includes("users.ubuntu")
  ) {
    dependencies.push("users.ubuntu");
  }
  return dependencies;
}

function computeContentSha256(content: string | Buffer): string {
  return createHash("sha256").update(content).digest("hex");
}

function assertInputSnapshotUnchanged(path: string, snapshot: Buffer, label: string): void {
  const current = readRegularFileNoFollow(path, label);
  if (!current.equals(snapshot)) {
    throw new Error(`${label} changed during generation; refusing incoherent output`);
  }
}

function readProjectVersion(): { value: string; snapshot: Buffer } {
  const snapshot = readRegularFileNoFollow(VERSION_PATH, "VERSION");
  const value = snapshot.toString("utf-8").trim();
  if (!value) {
    throw new Error("VERSION must contain a non-empty version");
  }
  return { value, snapshot };
}

function sortModulesByPhaseAndDependency(manifest: Manifest): Module[] {
  const modulesById = new Map(manifest.modules.map((module) => [module.id, module]));
  const modulesByPhase = new Map<number, Module[]>();

  for (const module of manifest.modules) {
    const phase = getModulePhase(module);
    const group = modulesByPhase.get(phase);
    if (group) {
      group.push(module);
    } else {
      modulesByPhase.set(phase, [module]);
    }
  }

  const phases = Array.from(modulesByPhase.keys()).sort((a, b) => a - b);
  const ordered: Module[] = [];

  for (const phase of phases) {
    const phaseModules = modulesByPhase.get(phase) ?? [];
    const phaseIds = new Set(phaseModules.map((module) => module.id));
    const visited = new Set<string>();
    const visiting = new Set<string>();

    function visit(moduleId: string): void {
      if (visited.has(moduleId)) return;
      if (visiting.has(moduleId)) {
        throw new Error(`Dependency cycle detected in phase: ${moduleId}`);
      }

      visiting.add(moduleId);

      const module = modulesById.get(moduleId);
      if (module?.dependencies) {
        for (const depId of module.dependencies) {
          if (phaseIds.has(depId)) {
            visit(depId);
          }
        }
      }

      visiting.delete(moduleId);
      if (module) {
        visited.add(moduleId);
        ordered.push(module);
      }
    }

    for (const module of phaseModules) {
      visit(module.id);
    }
  }

  return ordered;
}

function generateVerifiedInstallerSnippet(module: Module, context?: ReviewedPluginGenerationContext): string[] {
  const vi = module.verified_installer!;
  if (module.run_as !== "target_user") {
    throw new Error(
      `SECURITY: verified installer for module "${module.id}" must use the clean target-user runner.`,
    );
  }
  const tool = vi.tool;
  const pluginInstaller = module.plugin
    ? requireReviewedPluginContext(module, context).installers[tool]
    : undefined;
  // Bind the verifier's actual arguments as well as checking the runtime
  // registry. A reviewed recipe cannot silently adopt refreshed pins.
  const verifyCommand = pluginInstaller
    ? `ACFS_CHECKSUMS_REMOTE_REFRESHED=true verify_checksum ${shellQuote(pluginInstaller.url!)} ${shellQuote(pluginInstaller.sha256!.toLowerCase())} "$tool"`
    : 'verify_checksum "$url" "$expected_sha256" "$tool"';
  const isFirstPartyAadc = !module.plugin && tool === "aadc";
  const tmpdirEnvValue = verifiedInstallerTmpdirEnvValue(module);
  const hasTmpdirEnv = Boolean(tmpdirEnvValue);

  // The runner consumes a fully verified
  // staging file, never a producer pipeline.
  const execCmd = buildVerifiedInstallerFileCommand(module);

  const lines: string[] = [
    "# Try security-verified install (no unverified fallback; fail closed)",
    "local install_success=false",
    'local verified_installer_file=""',
    'local verified_installer_chmod_bin=""',
    ...(isFirstPartyAadc ? ['local -a aadc_release_args=()'] : []),
    ...(hasTmpdirEnv ? ["local verified_installer_env_ready=true"] : []),
    "",
  ];

  if (tmpdirEnvValue) {
    lines.push(
      `local verified_installer_tmpdir_template=${shellQuoteVerifiedInstallerArg(tmpdirEnvValue)}`,
      'local verified_installer_tmpdir_parent="${verified_installer_tmpdir_template%/*}"',
      'local verified_installer_tmpdir_prefix="${verified_installer_tmpdir_template%XXXXXX}"',
      'local verified_installer_tmpdir=""',
      'local verified_installer_tmpdir_suffix=""',
      "local verified_installer_tmpdir_owned=false",
      'if [[ "$verified_installer_tmpdir_template" != *XXXXXX* ]]; then',
      `    log_error "${escapeBash(module.id)}: installer TMPDIR template must contain XXXXXX: $verified_installer_tmpdir_template"`,
      "    verified_installer_env_ready=false",
      'elif [[ "$verified_installer_tmpdir_parent" != "$TARGET_HOME/.cache/acfs/installer-tmp" ]]; then',
      `    log_error "${escapeBash(module.id)}: installer TMPDIR parent escaped the approved target-home path"`,
      "    verified_installer_env_ready=false",
      "elif ! acfs_security_init; then",
      `    log_error "${escapeBash(module.id)}: acfs_security_init failed - check security.sh and checksums.yaml"`,
      "    verified_installer_env_ready=false",
      `elif ! verified_installer_tmpdir="$(acfs_prepare_installer_tmpdir "$TARGET_HOME" ${shellQuote(tool)} run_as_target)"; then`,
      `    log_error "${escapeBash(module.id)}: failed to prepare private installer TMPDIR"`,
      "    verified_installer_env_ready=false",
      'elif [[ -z "$verified_installer_tmpdir" ]]; then',
      `    log_error "${escapeBash(module.id)}: installer TMPDIR creation returned an empty path"`,
      "    verified_installer_env_ready=false",
      "else",
      '    verified_installer_tmpdir_suffix="${verified_installer_tmpdir#"$verified_installer_tmpdir_prefix"}"',
      '    if [[ "$verified_installer_tmpdir" != "$verified_installer_tmpdir_prefix"* || -z "$verified_installer_tmpdir_suffix" || "$verified_installer_tmpdir_suffix" == *[!A-Za-z0-9]* || ! -d "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir_parent" ]]; then',
      `        log_error "${escapeBash(module.id)}: installer TMPDIR escaped its trusted template: $verified_installer_tmpdir"`,
      "        verified_installer_env_ready=false",
      "    else",
      "        verified_installer_tmpdir_owned=true",
      "    fi",
      "fi",
      "",
    );
  }

  const securityInitCondition = hasTmpdirEnv
    ? 'if [[ "$verified_installer_env_ready" = "true" ]]; then'
    : "if acfs_security_init; then";
  const securityInitFailureLines = hasTmpdirEnv
    ? [
        `    log_error "${escapeBash(module.id)}: verified installer environment setup failed"`,
        '    ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
      ]
    : [
        `    log_error "${escapeBash(module.id)}: acfs_security_init failed - check security.sh and checksums.yaml"`,
        '    ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
      ];

  const verifiedInstallAttemptLines: string[] = [
    "    # Cleared per attempt so a stale reason from an earlier module can",
    "    # never be misattributed to this one.",
    '    ACFS_LAST_MODULE_FAILURE_REASON=""',
    securityInitCondition,
    '    local known_installers_decl=""',
    "    # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)",
    '    known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"',
    '    if [[ "$known_installers_decl" == declare\\ -A* ]]; then',
    `        local tool="${tool}"`,
    '        local url=""',
    '        local expected_sha256=""',
    "",
    "        # Safe access with explicit empty default",
    '        url="${KNOWN_INSTALLERS[$tool]:-}"',
    '        if ! expected_sha256="$(get_checksum "$tool")"; then',
    `            log_error "${escapeBash(module.id)}: get_checksum failed for tool '$tool'"`,
    '            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    '            expected_sha256=""',
    "        fi",
    "",
    '        if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then',
    ...(pluginInstaller ? [
      `            if [[ "$url" != ${shellQuote(pluginInstaller.url!)} || "\${expected_sha256,,}" != ${shellQuote(pluginInstaller.sha256!.toLowerCase())} ]]; then`,
      `                log_error "${escapeBash(module.id)}: installer URL or checksum differs from the reviewed generation input"`,
      '                ACFS_LAST_MODULE_FAILURE_REASON="plugin installer pin mismatch"',
      '            elif ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then',
    ] : [
      '            if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then',
    ]),
    `                log_error "${escapeBash(module.id)}: failed to create verified installer staging file"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
    '                verified_installer_file=""',
    `            elif ! ${verifyCommand} > "$verified_installer_file"; then`,
    `                log_error "${escapeBash(module.id)}: installer verification failed"`,
    '                : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"',
    '            elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then',
    `                log_error "${escapeBash(module.id)}: trusted chmod not found for verified installer staging"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    '            elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then',
    `                log_error "${escapeBash(module.id)}: failed to make verified installer staging file read-only"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
    ...(isFirstPartyAadc ? [
      "            elif ! acfs_aadc_release_args aadc_release_args; then",
      `                log_error "${escapeBash(module.id)}: no reviewed AADC release artifact for this platform; source compilation was not started"`,
      '                ACFS_LAST_MODULE_FAILURE_REASON="unsupported platform"',
    ] : []),
    `            elif ${execCmd}; then`,
    "                install_success=true",
    "            else",
    `                log_error "${escapeBash(module.id)}: verified installer execution failed"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="installer execution"',
    "            fi",
    "        else",
    '            if [[ -z "$url" ]]; then',
    `                log_error "${escapeBash(module.id)}: KNOWN_INSTALLERS[$tool] not found"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    "            fi",
    '            if [[ -z "$expected_sha256" ]]; then',
    `                log_error "${escapeBash(module.id)}: checksum for '$tool' not found"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    "            fi",
    "        fi",
    "    else",
    `        log_error "${escapeBash(module.id)}: KNOWN_INSTALLERS array not available"`,
    '        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    "    fi",
    "else",
    ...securityInitFailureLines,
    "fi",
    'if [[ -n "$verified_installer_file" ]]; then',
    '    _acfs_remove_temp_files "$verified_installer_file"',
    '    verified_installer_file=""',
    "fi",
  ];

  const normalizedScriptArgs = normalizeVerifiedInstallerScriptArgs(module.id, vi.args ?? []);
  const fsfsInstallerArgs =
    normalizedScriptArgs.length > 0
      ? normalizedScriptArgs.map((a) => shellQuoteVerifiedInstallerArg(a)).join(" ")
      : "";
  const fsfsExecCmd = `run_as_target_runner ${shellQuote(vi.runner)} "$verified_installer_file" "\${fsfs_installer_args[@]}" < /dev/null`;
  const fsfsVerifiedInstallAttemptLines: string[] = [
    "# Cleared per attempt so a stale reason from an earlier module can",
    "# never be misattributed to this one.",
    'ACFS_LAST_MODULE_FAILURE_REASON=""',
    "if acfs_security_init; then",
    '    local known_installers_decl=""',
    "    # Check if KNOWN_INSTALLERS is available as an associative array (declare -A)",
    '    known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"',
    '    if [[ "$known_installers_decl" == declare\\ -A* ]]; then',
    `        local tool="${tool}"`,
    '        local url=""',
    '        local expected_sha256=""',
    "",
    "        # Safe access with explicit empty default",
    '        url="${KNOWN_INSTALLERS[$tool]:-}"',
    '        if ! expected_sha256="$(get_checksum "$tool")"; then',
    `            log_error "${escapeBash(module.id)}: get_checksum failed for tool '$tool'"`,
    '            ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    '            expected_sha256=""',
    "        fi",
    "",
    '        if [[ -n "$url" ]] && [[ -n "$expected_sha256" ]]; then',
    `            local -a fsfs_installer_args=(${fsfsInstallerArgs})`,
    '            local fsfs_arch=""',
    '            local fsfs_target=""',
    '            local fsfs_version=""',
    '            local fsfs_version_bare=""',
    '            local fsfs_artifact_url=""',
    '            local fsfs_checksum=""',
    '            local fsfs_candidate=""',
    "            local -a fsfs_candidates=()",
    "            local fsfs_can_run=true",
    "",
    '            if [[ "$(uname -s 2>/dev/null)" == "Linux" ]]; then',
    '                fsfs_arch="$(uname -m 2>/dev/null || true)"',
    '                case "$fsfs_arch" in',
    '                    x86_64|amd64) fsfs_target="x86_64-unknown-linux-musl" ;;',
    '                    aarch64|arm64) fsfs_target="aarch64-unknown-linux-musl" ;;',
    '                    *) fsfs_target="" ;;',
    "                esac",
    "",
    '                if [[ -z "$fsfs_target" ]]; then',
    "                    fsfs_can_run=false",
    `                    log_warn "${escapeBash(module.id)}: FrankenSearch Linux binary artifact unavailable for this architecture; skipping source-build fallback"`,
    "                else",
    '                    if [[ -n "${ACFS_FSFS_VERSION:-}" ]]; then',
    '                        fsfs_candidates+=("$ACFS_FSFS_VERSION")',
    "                    else",
    "                        while IFS= read -r fsfs_candidate; do",
    '                            [[ -n "$fsfs_candidate" ]] || continue',
    '                            case " ${fsfs_candidates[*]} " in',
    '                                *" $fsfs_candidate "*) ;;',
    '                                *) fsfs_candidates+=("$fsfs_candidate") ;;',
    "                            esac",
    '                        done < <(acfs_curl --connect-timeout 30 --max-time 60 -H "Accept: application/vnd.github.v3+json" "https://api.github.com/repos/Dicklesworthstone/frankensearch/releases?per_page=10" 2>/dev/null | sed -n \'s/.*"tag_name"[[:space:]]*:[[:space:]]*"\\([^"]*\\)".*/\\1/p\' || true)',
    "",
    "                        fsfs_candidate=\"$(acfs_curl --connect-timeout 30 --max-time 60 -o /dev/null -w '%{url_effective}' \"https://github.com/Dicklesworthstone/frankensearch/releases/latest\" 2>/dev/null | sed -E 's|.*/tag/||' || true)\"",
    '                        if [[ "$fsfs_candidate" =~ ^v[0-9][A-Za-z0-9._-]*$ ]]; then',
    '                            case " ${fsfs_candidates[*]} " in',
    '                                *" $fsfs_candidate "*) ;;',
    '                                *) fsfs_candidates+=("$fsfs_candidate") ;;',
    "                            esac",
    "                        fi",
    "                    fi",
    "",
    "                    if [[ ${#fsfs_candidates[@]} -eq 0 ]]; then",
    "                        fsfs_can_run=false",
    `                        log_warn "${escapeBash(module.id)}: unable to resolve FrankenSearch release; skipping source-build fallback"`,
    "                    else",
    '                        for fsfs_version in "${fsfs_candidates[@]}"; do',
    '                            [[ "$fsfs_version" =~ ^v[0-9][A-Za-z0-9._-]*$ ]] || continue',
    '                            fsfs_version_bare="${fsfs_version#v}"',
    '                            fsfs_artifact_url="https://github.com/Dicklesworthstone/frankensearch/releases/download/${fsfs_version}/fsfs-lite-${fsfs_version_bare}-${fsfs_target}.tar.xz"',
    '                            fsfs_checksum="$(acfs_curl --connect-timeout 30 --max-time 60 "${fsfs_artifact_url}.sha256" 2>/dev/null | awk \'NR == 1 { print $1 }\' || true)"',
    '                            if [[ "$fsfs_checksum" =~ ^[0-9A-Fa-f]{64}$ ]]; then',
    "                                # The artifact override does not select the installer's model profile.",
    "                                # Lite binaries need --lite to skip semantic model provisioning.",
    "                                fsfs_installer_args+=(",
    "                                    --lite",
    '                                    --version "$fsfs_version"',
    '                                    --artifact-url "$fsfs_artifact_url"',
    '                                    --checksum "${fsfs_checksum,,}"',
    "                                )",
    `                                log_info "${escapeBash(module.id)}: using FrankenSearch Linux lite artifact $fsfs_artifact_url"`,
    `                                log_info "${escapeBash(module.id)}: keyword-only search (--lite); semantic model downloads and loader checks are skipped"`,
    "                                break",
    "                            fi",
    `                            log_warn "${escapeBash(module.id)}: FrankenSearch lite artifact checksum unavailable for $fsfs_version"`,
    "                        done",
    '                        if [[ ! "$fsfs_checksum" =~ ^[0-9A-Fa-f]{64}$ ]]; then',
    "                            fsfs_can_run=false",
    `                            log_warn "${escapeBash(module.id)}: unable to resolve a FrankenSearch lite artifact with a checksum; skipping source-build fallback"`,
    "                        fi",
    "                    fi",
    "                fi",
    "            fi",
    "",
    '            if [[ "$fsfs_can_run" == "true" ]]; then',
    '                if ! verified_installer_file="$(acfs_security_mktemp "/tmp/acfs-verified-installer.XXXXXX" 2>/dev/null)" || [[ -z "$verified_installer_file" ]]; then',
    `                    log_error "${escapeBash(module.id)}: failed to create verified installer staging file"`,
    '                    ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
    '                    verified_installer_file=""',
    '                elif ! verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"; then',
    `                    log_error "${escapeBash(module.id)}: installer verification failed"`,
    '                    : "${ACFS_LAST_MODULE_FAILURE_REASON:=checksum}"',
    '                elif ! verified_installer_chmod_bin="$(acfs_generated_system_binary_path chmod 2>/dev/null)"; then',
    `                    log_error "${escapeBash(module.id)}: trusted chmod not found for verified installer staging"`,
    '                    ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    '                elif ! "$verified_installer_chmod_bin" 0444 "$verified_installer_file"; then',
    `                    log_error "${escapeBash(module.id)}: failed to make verified installer staging file read-only"`,
    '                    ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
    `                elif ${fsfsExecCmd}; then`,
    "                    install_success=true",
    "                else",
    `                    log_error "${escapeBash(module.id)}: verified installer execution failed"`,
    '                    ACFS_LAST_MODULE_FAILURE_REASON="installer execution"',
    "                fi",
    "            fi",
    "        else",
    '            if [[ -z "$url" ]]; then',
    `                log_error "${escapeBash(module.id)}: KNOWN_INSTALLERS[$tool] not found"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    "            fi",
    '            if [[ -z "$expected_sha256" ]]; then',
    `                log_error "${escapeBash(module.id)}: checksum for '$tool' not found"`,
    '                ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    "            fi",
    "        fi",
    "    else",
    `        log_error "${escapeBash(module.id)}: KNOWN_INSTALLERS array not available"`,
    '        ACFS_LAST_MODULE_FAILURE_REASON="missing dependency"',
    "    fi",
    "else",
    `    log_error "${escapeBash(module.id)}: acfs_security_init failed - check security.sh and checksums.yaml"`,
    '    ACFS_LAST_MODULE_FAILURE_REASON="environment setup"',
    "fi",
    'if [[ -n "$verified_installer_file" ]]; then',
    '    _acfs_remove_temp_files "$verified_installer_file"',
    '    verified_installer_file=""',
    "fi",
  ];

  // meta_skill needs no architecture special case: its pinned installer only
  // downloads a release archive and verifies it against SHA256SUMS.txt, so a
  // release without an aarch64 Linux artifact fails closed (no source build).
  if (!module.plugin && tool === "fsfs") {
    lines.push(...fsfsVerifiedInstallAttemptLines);
  } else {
    lines.push(...verifiedInstallAttemptLines);
  }

  if (tmpdirEnvValue) {
    lines.push(
      "",
      "# Remove this run's TMPDIR on every outcome. Only the exact directory the",
      "# private staging helper returned and the template check accepted qualifies.",
      "# It is re-checked and removed as the target user; a cleanup problem only",
      "# warns and never changes the install result or its failure reason.",
      'if [[ "$verified_installer_tmpdir_owned" = "true" ]]; then',
      '    local verified_installer_rm_bin=""',
      '    if [[ "$verified_installer_tmpdir" != "$verified_installer_tmpdir_prefix"* || -z "$verified_installer_tmpdir_suffix" || "$verified_installer_tmpdir_suffix" == *[!A-Za-z0-9]* || "$verified_installer_tmpdir" != "$verified_installer_tmpdir_parent/"* || "$verified_installer_tmpdir_parent" != "$TARGET_HOME/.cache/acfs/installer-tmp" || -L "$TARGET_HOME" || -L "$TARGET_HOME/.cache" || -L "$TARGET_HOME/.cache/acfs" || -L "$verified_installer_tmpdir_parent" || -L "$verified_installer_tmpdir" ]]; then',
      `        log_warn "${escapeBash(module.id)}: leaving installer TMPDIR that no longer matches its trusted template: $verified_installer_tmpdir"`,
      '    elif ! verified_installer_rm_bin="$(acfs_generated_system_binary_path rm 2>/dev/null)"; then',
      `        log_warn "${escapeBash(module.id)}: trusted rm not found; leaving installer TMPDIR: $verified_installer_tmpdir"`,
      '    elif ! run_as_target "$verified_installer_rm_bin" -rf --one-file-system -- "$verified_installer_tmpdir"; then',
      `        log_warn "${escapeBash(module.id)}: failed to remove installer TMPDIR: $verified_installer_tmpdir"`,
      "    fi",
      "    verified_installer_tmpdir_owned=false",
      "fi",
    );
  }

  lines.push("", "# Verified install is required - no fallback");
  lines.push('if [[ "$install_success" = "true" ]]; then');
  lines.push("    true");
  lines.push("else");
  lines.push(`    log_error "Verified install failed for ${escapeBash(module.id)}"`);
  lines.push("    false");
  lines.push("fi");

  return lines;
}

type NonCommandInstallEntryLabel = "TODO" | "NOTE";

function isEntirelyWrappedInMatchingQuotes(value: string): boolean {
  if (value.length < 2) return false;

  const quote = value[0];
  if (quote !== '"' && quote !== "'") return false;
  if (!value.endsWith(quote)) return false;

  for (let i = 1; i < value.length - 1; i++) {
    if (value[i] === quote && value[i - 1] !== "\\") {
      return false;
    }
  }
  return true;
}

function unwrapOptionalQuotes(value: string): string {
  if (isEntirelyWrappedInMatchingQuotes(value)) {
    return value.slice(1, -1).trim();
  }
  return value;
}

function looksLikeDescriptionSentence(value: string): boolean {
  // Keep this conservative: false positives would skip real install commands.
  // Prefer common imperative verbs used in descriptions.
  const prefixes = [
    "Install ",
    "Ensure ",
    "Configure ",
    "Set up ",
    "Setup ",
    "Create ",
    "Write ",
    "Copy ",
    "Add ",
    "Remove ",
    "Link ",
    "Enable ",
    "Disable ",
    "Restart ",
    "Start ",
    "Stop ",
    "Open ",
    "Select ",
    "Choose ",
    "Run ",
  ];

  return prefixes.some((p) => value.startsWith(p));
}

function classifyNonCommandInstallEntry(
  raw: string,
): { label: NonCommandInstallEntryLabel; text: string } | null {
  // Multi-line install entries are handled separately via heredocs.
  if (raw.includes("\n")) return null;

  const trimmed = raw.trim();
  if (!trimmed) return null;

  const directiveMatch = /^(TODO|NOTE):\s*(.*)$/i.exec(trimmed);
  if (directiveMatch) {
    const label = directiveMatch[1].toUpperCase() as NonCommandInstallEntryLabel;
    const text = directiveMatch[2].trim();
    return { label, text: text || trimmed };
  }

  const unquoted = unwrapOptionalQuotes(trimmed);
  if (looksLikeDescriptionSentence(unquoted)) {
    return { label: "TODO", text: unquoted };
  }

  return null;
}

type ShellQuoteState = {
  double: boolean;
  single: boolean;
};

function updateShellQuoteState(line: string, initialState: ShellQuoteState): ShellQuoteState {
  let double = initialState.double;
  let single = initialState.single;

  for (let index = 0; index < line.length; index += 1) {
    const char = line[index];

    if (!single && !double && char === "#" && (index === 0 || /\s/.test(line[index - 1]))) {
      break;
    }

    if (single) {
      if (char === "'") single = false;
      continue;
    }

    if (double) {
      if (char === '"' && line[index - 1] !== "\\") double = false;
      continue;
    }

    if (char === "'") {
      single = true;
    } else if (char === '"') {
      double = true;
    }
  }

  return { double, single };
}

function summarizeShellBlock(blockLines: string[], fallback: string): string {
  for (const line of blockLines) {
    const match = line.trim().match(/^#\s*acfs-summary:\s*(.+)$/);
    const summary = match?.[1]?.trim();
    if (summary) return summary;
  }

  const topLevel: string[] = [];
  let skippingFunction = false;
  let skippingFunctionQuoteState: ShellQuoteState = { double: false, single: false };

  for (const line of blockLines) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;

    if (skippingFunction) {
      skippingFunctionQuoteState = updateShellQuoteState(line, skippingFunctionQuoteState);
      if (
        !skippingFunctionQuoteState.double &&
        !skippingFunctionQuoteState.single &&
        trimmed === "}"
      ) {
        skippingFunction = false;
      }
      continue;
    }

    if (/^(?:function\s+)?[A-Za-z_][A-Za-z0-9_]*(?:\s*\(\))?\s*\{$/.test(trimmed)) {
      skippingFunction = true;
      skippingFunctionQuoteState = { double: false, single: false };
      continue;
    }

    topLevel.push(trimmed);
  }

  if (topLevel.length === 0) return fallback;

  const commandLike = topLevel.find(
    (line) => !/^(?:local\s+)?[A-Za-z_][A-Za-z0-9_]*=(?!=)/.test(line),
  );

  return commandLike ?? topLevel[0] ?? fallback;
}

/**
 * Generate the install commands for a module
 * Uses run_as_*_shell heredocs for proper user context execution
 */
function generateInstallCommands(module: Module, context?: ReviewedPluginGenerationContext): string[] {
  const lines: string[] = [];

  lines.push(...generatePreInstallCheck(module));

  for (const cmd of module.root_install ?? []) {
    lines.push(
      ...wrapInstallHeredoc(module, `install: ${cmd}`, [cmd], "system packages failed", "root"),
    );
  }

  // If module has verified_installer, generate that first (before any install commands)
  // Note: verified_installer runs in current context since it needs access to security.sh
  // The verified bytes are staged completely before the runner opens the file.
  if (module.verified_installer) {
    const snippet = generateVerifiedInstallerSnippet(module, context);
    const summary = `verified installer: ${module.id}`;
    lines.push(...wrapCommandBlock(module, summary, snippet, "verified installer failed"));
  }

  // Process remaining install commands via heredocs
  for (const cmd of module.install) {
    const nonCommand = classifyNonCommandInstallEntry(cmd);
    if (nonCommand) {
      lines.push(`    # ${cmd}`);
      lines.push(`    log_info "${nonCommand.label}: ${escapeBash(nonCommand.text)}"`);
    } else if (cmd.includes("\n") || cmd.startsWith("|")) {
      // Multi-line command (from YAML literal block)
      const cleanCmd = cmd.replace(/^\|?\n?/, "").trim();
      const blockLines = cleanCmd.split("\n");
      const summary = summarizeShellBlock(blockLines, "install command");
      lines.push(
        ...wrapInstallHeredoc(
          module,
          `install: ${summary}`,
          blockLines,
          `install command failed: ${summary}`,
        ),
      );
    } else {
      const summary = cmd.trim();
      lines.push(
        ...wrapInstallHeredoc(
          module,
          `install: ${summary}`,
          [summary],
          `install command failed: ${summary}`,
        ),
      );
    }
  }

  return lines;
}

/**
 * Generate verify commands for a module
 */
function generateVerifyCommands(module: Module, context?: ReviewedPluginGenerationContext): string[] {
  const lines: string[] = [];

  for (const cmd of module.verify) {
    // Skip commands with || true at the end for required checks
    // Regex matches: optional whitespace, ||, optional whitespace, true, optional whitespace, optional comment, end of string
    const isOptional = isOptionalVerifyCommand(cmd);
    const cleanCmd = stripOptionalVerifySuffix(cmd);

    const blockLines =
      cleanCmd.includes("\n") || cleanCmd.startsWith("|")
        ? cleanCmd
            .replace(/^\|?\n?/, "")
            .trim()
            .split("\n")
        : [cleanCmd];
    const summary = summarizeShellBlock(blockLines, "verify command");

    lines.push(...wrapVerifyHeredoc(
      module, summary, reviewedPluginVerificationLines(module, blockLines, context), isOptional,
    ));
  }

  return lines;
}

function generatePostInstallMessage(module: Module): string[] {
  const message = module.post_install_message?.trimEnd();
  if (!message) {
    return [];
  }

  const lines: string[] = ["    # Post-install message"];
  for (const line of message.split("\n")) {
    lines.push(`    log_info "${escapeBash(line)}"`);
  }

  return lines;
}

// ============================================================
// Generators
// ============================================================

export const WEB_SELECTION_PROFILES = [
  {
    id: "full",
    label: "Full",
    onlyModules: [] as string[],
    onlyPhases: [] as string[],
  },
  {
    id: "safe",
    label: "Safe",
    mode: "safe",
    onlyModules: [] as string[],
    onlyPhases: [] as string[],
  },
  {
    id: "vibe",
    label: "Vibe",
    mode: "vibe",
    onlyModules: [] as string[],
    onlyPhases: [] as string[],
  },
  {
    id: "minimal",
    label: "Minimal",
    onlyModules: [
      "shell.omz",
      "cli.modern",
      "lang.bun",
      "lang.uv",
      "agents.claude",
      "agents.codex",
      "agents.antigravity",
      "stack.ntm",
      "stack.mcp_agent_mail",
      "stack.ultimate_bug_scanner",
      "stack.beads_rust",
      "stack.beads_viewer",
      "stack.cass",
      "stack.cm",
      "stack.dcg",
      "stack.ru",
      "stack.rch",
      "acfs.workspace",
      "acfs.onboard",
      "acfs.update",
      "acfs.doctor",
    ],
    onlyPhases: [] as string[],
  },
  {
    id: "agents-only",
    label: "Agents only",
    onlyModules: [] as string[],
    onlyPhases: ["agents"],
  },
  {
    id: "cloud-only",
    label: "Cloud only",
    onlyModules: ["cloud.wrangler", "cloud.supabase", "cloud.vercel"],
    onlyPhases: [] as string[],
  },
  {
    id: "stack-only",
    label: "Stack only",
    onlyModules: [] as string[],
    onlyPhases: ["stack"],
  },
] as const;

/**
 * Generate manifest index script (data-only, deterministic)
 */
export function generateManifestIndex(
  manifest: Manifest,
  manifestSha256: string,
  context?: ReviewedPluginGenerationContext,
): string {
  assertReviewedPluginDispatch(manifest);
  const orderedModules = sortModulesByPhaseAndDependency(manifest);
  const lines: string[] = [MANIFEST_INDEX_HEADER];

  lines.push(`ACFS_MANIFEST_SHA256="${manifestSha256}"`);
  lines.push("");

  lines.push("ACFS_MODULES_IN_ORDER=(");
  for (const module of orderedModules) {
    lines.push(`  "${module.id}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("ACFS_CATEGORIES_IN_ORDER=(");
  for (const category of MODULE_CATEGORIES) {
    lines.push(`  "${category}"`);
  }
  lines.push(")");
  lines.push("");

  // Passive status checks only inspect executable paths. Never expose a shell
  // expression to that reader. Some core modules use compound install checks
  // for which a command name alone cannot describe the whole installation.
  const coreCommands: Record<string, string[]> = {
    "base.system": ["git"],
    "lang.bun": ["bun"],
    "lang.uv": ["uv"],
    "lang.rust": ["cargo"],
    "tools.atuin": ["atuin"],
  };
  lines.push("ACFS_STATUS_COMMANDS=(");
  for (const module of orderedModules) {
    const cli = module.agent?.cli ?? module.web?.cli_name;
    const check = module.installed_check?.command ?? "";
    const simpleChecks = check.split(" && ").map((part) => /^command -v ([a-zA-Z0-9][a-zA-Z0-9._+-]*)$/.exec(part)?.[1]);
    const commands = cli ? [cli] : coreCommands[module.id] ??
      (simpleChecks.every((cmd): cmd is string => !!cmd) ? simpleChecks : []);
    if (!commands.every((cmd) => /^[a-zA-Z0-9][a-zA-Z0-9._+-]*$/.test(cmd))) {
      throw new Error(`Invalid executable name for passive status in ${module.id}`);
    }
    lines.push(`  "${module.id}|${module.families?.join(" ") || "all"}|${commands.join(" ")}"`);
  }
  lines.push(")");
  lines.push("");

  // Note: Associative array keys must NOT use double quotes inside [] with set -u
  // Using ["key"] causes bash to try variable expansion on $key, failing with "unbound variable"
  // Correct: [key]="value" or ['key']="value"
  lines.push("declare -gA ACFS_MODULE_PHASE=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${getModulePhase(module)}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_DEPS=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${escapeBash(joinList(selectionDependencies(module)))}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_FUNC=(");
  for (const module of orderedModules) {
    if (module.generated !== false) {
      lines.push(`  ['${module.id}']="${toGeneratedFunctionName(module.id)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_GENERATED=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${module.generated === false ? "0" : "1"}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_CATEGORY=(");
  for (const module of orderedModules) {
    const category = resolveModuleCategory(module);
    lines.push(`  ['${module.id}']="${escapeBash(category)}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_TAGS=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${escapeBash(joinList(module.tags))}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_DEFAULT=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${module.enabled_by_default ? "1" : "0"}"`);
  }
  lines.push(")");
  lines.push("");

  // Module descriptions for progress display (bd-21kh)
  lines.push("declare -gA ACFS_MODULE_DESC=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${escapeBash(module.description || module.id)}"`);
  }
  lines.push(")");
  lines.push("");

  // Installed check commands for skip-if-present logic (bd-1eop)
  lines.push("declare -gA ACFS_MODULE_INSTALLED_CHECK=(");
  for (const module of orderedModules) {
    if (module.installed_check?.command) {
      // This is executable source, not display metadata: flattening newlines
      // changes comments, loops, functions and heredocs. A literal shell word
      // preserves every byte without executing substitutions while sourcing.
      const check = commandLinesWithChildHelperPreludes(
        module.installed_check.command.split("\n"),
      ).join("\n");
      lines.push(`  ['${module.id}']=${shellQuote(check)}`);
    }
  }
  lines.push(")");
  lines.push("");

  // Installed check run_as context (bd-1eop)
  lines.push("declare -gA ACFS_MODULE_INSTALLED_CHECK_RUN_AS=(");
  for (const module of orderedModules) {
    if (module.installed_check?.run_as) {
      lines.push(`  ['${module.id}']="${escapeBash(module.installed_check.run_as)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  // Live verification for resume and installation completion (#474). Keep
  // checks separate, in the same context as generated install verification.
  // Explicitly tolerated `|| true` checks cannot block phase completion.
  lines.push("declare -gA ACFS_MODULE_VERIFY_COUNT=(");
  for (const module of orderedModules) {
    const requiredChecks = module.verify.filter((command) => !isOptionalVerifyCommand(command));
    lines.push(`  ['${module.id}']="${requiredChecks.length}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("# Verification commands are serialized shell source; quoted tildes expand when");
  lines.push("# the command is interpreted in its child shell, not while loading this index.");
  lines.push("# shellcheck disable=SC2088");
  lines.push("declare -gA ACFS_MODULE_VERIFY_COMMAND=(");
  for (const module of orderedModules) {
    const requiredChecks = module.verify.filter((command) => !isOptionalVerifyCommand(command));
    for (const [index, command] of requiredChecks.entries()) {
      const commandLines = command.replace(/^\|?\n?/, "").trim().split("\n");
      const check = (module.plugin
        ? reviewedPluginVerificationLines(module, commandLines, context)
        : commandLinesWithChildHelperPreludes(commandLines)).join("\n");
      lines.push(`  ['${module.id}.${index}']=${shellQuote(check)}`);
    }
  }
  lines.push(")");
  lines.push("");

  // The verify context, not the install context: acfs_verify_module_commands
  // must run these checks as the generated install verification does (#461).
  lines.push("declare -gA ACFS_MODULE_VERIFY_RUN_AS=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${escapeBash(verifyRunAs(module))}"`);
  }
  lines.push(")");
  lines.push("");

  // Plugin provenance metadata (bd-vv8x5)
  lines.push("declare -gA ACFS_MODULE_PLUGIN_PACKAGE=(");
  for (const module of orderedModules) {
    if (module.plugin) {
      lines.push(`  ['${module.id}']="${escapeBash(module.plugin.packageId)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_PLUGIN_VERSION=(");
  for (const module of orderedModules) {
    if (module.plugin) {
      lines.push(`  ['${module.id}']="${escapeBash(module.plugin.version)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_PLUGIN_SHA256=(");
  for (const module of orderedModules) {
    if (module.plugin) {
      lines.push(`  ['${module.id}']="${escapeBash(module.plugin.pluginSha256)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_MODULE_OPTIONAL=(");
  for (const module of orderedModules) {
    lines.push(`  ['${module.id}']="${module.optional === true ? "1" : "0"}"`);
  }
  lines.push(")");
  lines.push("");

  // #389: the legacy (non-generated) stack phase in install.sh addresses
  // modules by their checksums.yaml tool key (pfr, ubs, ...). This reverse
  // map lets it record optional-module skips under the manifest id the
  // generated dispatch and `acfs doctor` use, so one module has one name in
  // the install summary regardless of which phase implementation ran.
  lines.push("# checksums.yaml tool key of every module installed through a verified");
  lines.push("# upstream installer (#389). Modules without one have no entry.");
  lines.push("declare -gA ACFS_MODULE_VERIFIED_INSTALLER_TOOL=(");
  for (const module of orderedModules) {
    if (module.verified_installer?.tool) {
      lines.push(`  ['${module.id}']="${escapeBash(module.verified_installer.tool)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  // #385: only modules that narrow themselves appear here. An absent key means
  // "applies to every family", so consumers treat a missing entry as allowed
  // and no entry has to be written for the overwhelming majority of modules.
  lines.push("# Space-separated distro families a module applies to (#385).");
  lines.push("# A module with no entry here applies to every family.");
  lines.push("declare -gA ACFS_MODULE_FAMILIES=(");
  for (const module of orderedModules) {
    if (module.families && module.families.length > 0) {
      lines.push(`  ['${module.id}']="${escapeBash(module.families.join(" "))}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("ACFS_PROFILES_IN_ORDER=(");
  for (const profile of WEB_SELECTION_PROFILES) {
    lines.push(`  "${profile.id}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_PROFILE_LABEL=(");
  for (const profile of WEB_SELECTION_PROFILES) {
    lines.push(`  ['${profile.id}']="${escapeBash(profile.label)}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_PROFILE_MODE=(");
  for (const profile of WEB_SELECTION_PROFILES) {
    if ("mode" in profile && profile.mode) {
      lines.push(`  ['${profile.id}']="${escapeBash(profile.mode)}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_PROFILE_ONLY_MODULES=(");
  for (const profile of WEB_SELECTION_PROFILES) {
    if (profile.onlyModules.length > 0) {
      lines.push(`  ['${profile.id}']="${escapeBash(profile.onlyModules.join(","))}"`);
    }
  }
  lines.push(")");
  lines.push("");

  lines.push("declare -gA ACFS_PROFILE_ONLY_PHASES=(");
  for (const profile of WEB_SELECTION_PROFILES) {
    if (profile.onlyPhases.length > 0) {
      lines.push(`  ['${profile.id}']="${escapeBash(profile.onlyPhases.join(","))}"`);
    }
  }
  lines.push(")");
  lines.push("");

  // Mark that the index is fully loaded (used by acfs_resolve_selection)
  lines.push("ACFS_MANIFEST_INDEX_LOADED=true");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate internal script checksums file (bd-3tpl).
 * Computes SHA256 for critical internal scripts and emits a bash associative array.
 */
export function generateInternalChecksums(
  generatedFiles: ReadonlyMap<string, { content: string; mode: number }>,
  boundStaticSnapshots: ReadonlyMap<string, Buffer>,
): { content: string; staticSnapshots: ReadonlyMap<string, Buffer> } {
  const lines: string[] = [INTERNAL_CHECKSUMS_HEADER];
  const staticSnapshots = new Map<string, Buffer>();

  lines.push("ACFS_INTERNAL_CHECKSUMS_SCHEMA=1");
  lines.push("");
  lines.push("declare -gA ACFS_INTERNAL_CHECKSUMS=(");
  for (const relPath of INTERNAL_SCRIPTS_TO_CHECKSUM) {
    const absPath = join(PROJECT_ROOT, relPath);
    const pendingGeneratedFile = generatedFiles.get(absPath);
    let content: Buffer;
    if (pendingGeneratedFile) {
      content = Buffer.from(pendingGeneratedFile.content, "utf-8");
    } else {
      if (relPath.startsWith("scripts/generated/")) {
        throw new Error(`Generated checksum input was not produced in this run: ${relPath}`);
      }
      content =
        boundStaticSnapshots.get(absPath) ??
        readRegularFileNoFollow(absPath, `Internal checksum input ${relPath}`);
      staticSnapshots.set(absPath, content);
    }
    const hash = createHash("sha256").update(content).digest("hex");
    lines.push(`  [${relPath}]="${hash}"`);
  }
  lines.push(")");
  lines.push("");

  lines.push(`ACFS_INTERNAL_CHECKSUMS_COUNT=${INTERNAL_SCRIPTS_TO_CHECKSUM.length}`);
  lines.push("");

  return { content: lines.join("\n"), staticSnapshots };
}

/**
 * Generate a category install script
 */
export function generateCategoryScript(
  manifest: Manifest,
  category: ModuleCategory,
  context?: ReviewedPluginGenerationContext,
): string {
  assertReviewedPluginDispatch(manifest);
  // Sort the complete dependency graph before filtering. Category-local
  // sorting silently discards cross-category edges such as agents -> lang.
  const sortedModules = sortModulesByPhaseAndDependency(manifest).filter(
    (module) => resolveModuleCategory(module) === category,
  );
  const generatedModules = sortedModules.filter((module) => module.generated !== false);
  const orchestrationModules = sortedModules.filter((module) => module.generated === false);

  const lines: string[] = [
    sourceOnlyHeader(
      `ERROR: install_${category}.sh is a source-only library; run install.sh --only <module-id>`,
    ),
  ];
  lines.push(`# Category: ${category}`);
  lines.push(`# Generated modules: ${generatedModules.length}`);
  lines.push("");

  // Generate individual install functions
  for (const module of generatedModules) {
    const funcName = toGeneratedFunctionName(module.id);
    const pluginComment = module.plugin
      ? ` [plugin: ${sanitizeForBashComment(module.plugin.packageId)}@${sanitizeForBashComment(module.plugin.version)}]`
      : "";
    lines.push(`# ${sanitizeForBashComment(module.description)}${pluginComment}`);
    lines.push(`${funcName}() {`);
    lines.push(`    local module_id="${module.id}"`);
    lines.push('    acfs_require_contract "module:${module_id}" || return 1');
    lines.push("    acfs_generated_ensure_selection || return 1");
    lines.push('    if ! should_run_module "${module_id}"; then');
    lines.push(`        log_info "Skipping ${module.id} (not selected)"`);
    lines.push("        return 0");
    lines.push("    fi");
    lines.push(...generateReviewedPluginGuard(module, context));
    lines.push(...generateFamilyGuard(module));
    lines.push(`    log_step "Installing ${module.id}"`);
    lines.push("");

    // Install commands
    lines.push(...generateInstallCommands(module, context));
    lines.push("");

    // Verify commands
    lines.push("    # Verify");
    lines.push(...generateVerifyCommands(module, context));
    if (module.post_install_message) {
      lines.push("");
      lines.push(...generatePostInstallMessage(module));
    }
    lines.push("");
    lines.push(`    log_success "${module.id} installed"`);
    lines.push("}");
    lines.push("");
  }

  if (orchestrationModules.length > 0) {
    lines.push(
      `# Orchestrator-owned modules omitted from this library: ${orchestrationModules.map((module) => module.id).join(", ")}`,
    );
    lines.push("");
  }

  lines.push("# Category scripts are source-only libraries.");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate doctor checks script
 */
export function generateDoctorChecks(manifest: Manifest, context?: ReviewedPluginGenerationContext): string {
  assertNoCopyAssetGeneration(manifest.modules);
  const lines: string[] = [HEADER];
  lines.push("# Doctor checks generated from manifest");
  lines.push("# Format: ID<TAB>DESCRIPTION<TAB>CHECK_COMMAND<TAB>REQUIRED/OPTIONAL<TAB>RUN_AS");
  lines.push("# Using tab delimiter to avoid conflicts with | in shell commands");
  lines.push("# Commands are encoded (\\n, \\t, \\\\) and decoded via printf before execution");
  lines.push("");

  // Export check array
  lines.push("declare -a MANIFEST_CHECKS=(");

  const sortedModules = sortModulesByInstallOrder(manifest);

  for (const module of sortedModules) {
    const checkId = toCheckId(module.id);

    for (let i = 0; i < module.verify.length; i++) {
      const verify = module.verify[i];
      // Module is optional if: the module itself is marked optional OR the command ends with || true
      const isOptional = module.optional || isOptionalVerifyCommand(verify);
      const cleanCmd = stripOptionalVerifySuffix(verify);
      const suffix = module.verify.length > 1 ? `.${i + 1}` : "";
      const description = escapeBash(module.description);
      const check = module.plugin
        ? reviewedPluginVerificationLines(module, cleanCmd.split("\n"), context).join("\n")
        : cleanCmd.includes("acfs_grok_") || cleanCmd.includes("acfs_agent_mail_health_probe")
          ? commandLinesWithChildHelperPreludes(cleanCmd.split("\n")).join("\n")
          : cleanCmd;
      const encodedCmd = encodeDoctorCommand(check);

      // Use tab delimiter (\t) instead of pipe to avoid conflicts with || in commands.
      // RUN_AS is the verify context, the same one the installer verifies in (#461).
      lines.push(
        `    "${checkId}${suffix}\t${description}\t${escapeBash(encodedCmd)}\t${isOptional ? "optional" : "required"}\t${verifyRunAs(module)}"`,
      );
    }
  }

  lines.push(")");
  lines.push("");

  // #385: doctor does not source manifest_index.sh, so the family gate is
  // emitted here too. Both arrays are generated from the same manifest key, so
  // the declaration still lives in exactly one authored place.
  lines.push("# Space-separated distro families a module applies to (#385).");
  lines.push("# A module with no entry here applies to every family.");
  lines.push("declare -gA ACFS_MODULE_FAMILIES=(");
  for (const module of sortedModules) {
    if (module.families && module.families.length > 0) {
      lines.push(`  ['${module.id}']="${escapeBash(module.families.join(" "))}"`);
    }
  }
  lines.push(")");
  lines.push("");
  lines.push("# Use the installer's bounded verification and identity/path handling.");
  lines.push("# A copied generated file without its runtime must fail closed, not run");
  lines.push("# a second unbounded implementation. The subshell preserves caller state.");
  lines.push("run_manifest_check_command() (");
  lines.push('    local run_as="${1:-}" cmd="${2:-}" timeout_seconds="${3-120}"');
  lines.push('    case "$run_as" in root|target_user|current) ;; *) return 2 ;; esac');
  lines.push('    [[ -n "$cmd" ]] || return 2');
  lines.push("    if ! builtin declare -F acfs_run_verification_shell >/dev/null; then");
  lines.push('        log_error "Generated verification requires scripts/lib/install_helpers.sh"');
  lines.push("        return 127");
  lines.push("    fi");
  lines.push("");
  lines.push("    # Keep ambient startup hooks, loader controls, and exported functions out");
  lines.push("    # of launched helper processes and the bounded child. Shell data remains");
  lines.push("    # available to identity helpers; the authored context is re-exported.");
  lines.push('    local names="" name=""');
  lines.push('    names="$(builtin compgen -e || builtin true)"');
  lines.push('    while IFS= builtin read -r name; do');
  lines.push('        [[ -n "$name" ]] || continue');
  lines.push('        builtin export -n "${name?}" 2>/dev/null || return 1');
  lines.push('    done <<< "$names"');
  lines.push('    names="$(builtin compgen -A function || builtin true)"');
  lines.push('    while IFS= builtin read -r name; do');
  lines.push('        [[ -n "$name" ]] || continue');
  lines.push('        builtin export -n -f "${name?}" 2>/dev/null || return 1');
  lines.push('    done <<< "$names"');
  lines.push('    export HOME="${HOME:-}" PATH="/usr/sbin:/usr/bin:/sbin:/bin"');
  lines.push('    export LANG=C.UTF-8 TERM="${TERM:-dumb}"');
  lines.push('    export TARGET_USER="${TARGET_USER:-ubuntu}" TARGET_HOME="${TARGET_HOME:-}"');
  lines.push('    _acfs_validate_target_user "$TARGET_USER" "TARGET_USER" || return 1');
  lines.push('    export MODE="${MODE:-${ACFS_MODE:-vibe}}" ACFS_DISTRO_FAMILY="${ACFS_DISTRO_FAMILY:-ubuntu}"');
  lines.push('    export ACFS_BIN_DIR="${ACFS_BIN_DIR:-}"');
  lines.push('    if [[ "$run_as" == target_user && -n "$ACFS_BIN_DIR" ]]; then');
  lines.push('        acfs_validate_primary_bin_dir || return 1');
  lines.push("    fi");
  lines.push('    export ACFS_LIB_DIR="${ACFS_LIB_DIR:-$ACFS_GENERATED_SCRIPT_DIR/../lib}"');
  lines.push('    export UV_NO_CONFIG=1');
  lines.push("");
  lines.push("    # Shared launchers resolve identity and protect their own executable path.");
  lines.push("    # The probe retains Doctor's installed-tool search order, including the");
  lines.push("    # target's gcloud SDK, without inheriting arbitrary caller PATH entries.");
  lines.push('    local probe_path=\'export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"\'');
  lines.push('    if [[ "$run_as" == target_user || ( "$run_as" == current && "$EUID" -ne 0 ) ]]; then');
  lines.push('        probe_path=\'export PATH="${ACFS_BIN_DIR:-$HOME/.local/bin}:$HOME/.local/bin:$HOME/.acfs/bin:$HOME/.bun/bin:$HOME/.cargo/bin:$HOME/.atuin/bin:$HOME/go/bin:$HOME/google-cloud-sdk/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"\'');
  lines.push("    fi");
  lines.push("    # Set read-only probe policy in child source so sudo cannot discard it.");
  lines.push('    cmd=\'export RUSTUP_AUTO_INSTALL=0 UV_NO_CONFIG=1; \'"$probe_path"$\'\\n\'"$cmd"');
  lines.push("");
  lines.push('    if [[ "$cmd" == *"acfs_generated_"* ]]; then');
  lines.push('        local helper_prelude=""');
  lines.push(
    '        helper_prelude="$(builtin declare -f acfs_generated_system_binary_path acfs_generated_resolve_current_user acfs_generated_getent_passwd_entry acfs_generated_passwd_home_from_entry 2>/dev/null || true)"',
  );
  lines.push('        if [[ -z "$helper_prelude" ]]; then');
  lines.push(
    '            log_error "Generated helper functions are unavailable for manifest check command"',
  );
  lines.push("            return 1");
  lines.push("        fi");
  lines.push('        cmd="${helper_prelude}"$\'\\n\'"${cmd}"');
  lines.push("    fi");
  lines.push("");
  lines.push('    acfs_run_verification_shell "$run_as" "$cmd" "$timeout_seconds" </dev/null');
  lines.push(")");
  lines.push("");

  // Add helper function
  lines.push("# Run all manifest checks");
  lines.push("run_manifest_checks() {");
  lines.push("    local passed=0");
  lines.push("    local failed=0");
  lines.push("    local skipped=0");
  lines.push("");
  lines.push('    for check in "${MANIFEST_CHECKS[@]}"; do');
  lines.push("        # Use tab as delimiter (safe - won't appear in commands)");
  lines.push("        IFS=$'\\t' read -r id desc cmd optional run_as <<< \"$check\"");
  lines.push('        cmd="$(printf \'%b\' "$cmd")"');
  lines.push('        run_as="${run_as:-current}"');
  lines.push("        ");
  // Run checks in the proper execution context while keeping the script non-interactive.
  // Use ${ACFS_*-default} to respect NO_COLOR (empty preserves empty). Related: bd-39ye
  lines.push('        if run_manifest_check_command "$run_as" "$cmd" &>/dev/null; then');
  lines.push('            echo -e "${ACFS_GREEN-\\033[0;32m}[ok]${ACFS_NC-\\033[0m} $id - $desc"');
  lines.push("            ((passed += 1))");
  lines.push('        elif [[ "$optional" = "optional" ]]; then');
  lines.push(
    '            echo -e "${ACFS_YELLOW-\\033[0;33m}[skip]${ACFS_NC-\\033[0m} $id - $desc"',
  );
  lines.push("            ((skipped += 1))");
  lines.push("        else");
  lines.push('            echo -e "${ACFS_RED-\\033[0;31m}[fail]${ACFS_NC-\\033[0m} $id - $desc"');
  lines.push("            ((failed += 1))");
  lines.push("        fi");
  lines.push("    done");
  lines.push("");
  lines.push('    echo ""');
  lines.push('    echo "Passed: $passed, Failed: $failed, Skipped: $skipped"');
  lines.push("    [[ $failed -eq 0 ]]");
  lines.push("}");
  lines.push("");

  // Add main execution
  lines.push("# Run if executed directly");
  lines.push('if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then');
  lines.push("    run_manifest_checks");
  lines.push("fi");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate top-level installer script
 */
export function generateTopLevelInstaller(manifest: Manifest): string {
  assertNoCopyAssetGeneration(manifest.modules);
  // Emit the complete canonical category surface, including zero-handler
  // orchestration-owned categories such as users.
  const categories: ModuleCategory[] = [...MODULE_CATEGORIES];
  const lines: string[] = [
    sourceOnlyHeader("ERROR: install_all.sh is a source-only generated harness; run install.sh"),
  ];
  lines.push("# Top-level installer - sources all category scripts");
  lines.push("");

  // Source all category scripts
  for (const category of categories) {
    lines.push(`source "$ACFS_GENERATED_SCRIPT_DIR/install_${category}.sh"`);
  }
  lines.push("");

  // Main install function
  lines.push("# Install all modules in global dependency order");
  lines.push("acfs_generated_install_all() {");
  lines.push('    log_section "ACFS Full Installation"');
  lines.push("");

  // Use global sort to ensure dependencies are met across categories
  const allOrderedModules = sortModulesByPhaseAndDependency(manifest);
  const orderedModules = allOrderedModules.filter((module) => module.generated !== false);
  const orchestrationModules = allOrderedModules.filter((module) => module.generated === false);
  let currentCategory: string | null = null;

  if (orchestrationModules.length > 0) {
    lines.push(
      `    log_info "Orchestrator-owned modules are not run by acfs_generated_install_all: ${orchestrationModules.map((module) => module.id).join(", ")}"`,
    );
    lines.push("");
  }

  for (const module of orderedModules) {
    const category = resolveModuleCategory(module);
    if (category !== currentCategory) {
      lines.push(`    log_section "Category: ${category}"`);
      currentCategory = category;
    }

    const funcName = toGeneratedFunctionName(module.id);
    lines.push(`    ${funcName}`);
  }

  lines.push("");
  lines.push('    log_success "All generated modules installed!"');
  lines.push("}");
  lines.push("");

  // acfs_generated_install_all omits orchestration-owned modules and does not reproduce the
  // production dispatcher's installed-check/failure semantics. Its prologue
  // rejects direct execution before any adjacent helper can be sourced.
  lines.push("# Source-only generated harness.");
  lines.push("");

  return lines.join("\n");
}

// ============================================================
// Web Data Generators
// ============================================================

const TS_HEADER = `// ============================================================
// AUTO-GENERATED FROM acfs.manifest.yaml - DO NOT EDIT DIRECTLY
// To regenerate: bun run --cwd packages/manifest generate
// ============================================================
`;

/**
 * Escape a string for use inside a TypeScript string literal (double-quoted).
 */
function escapeTs(str: string): string {
  return str
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/\n/g, "\\n")
    .replace(/\r/g, "\\r")
    .replace(/\t/g, "\\t");
}

/**
 * Format a string array as a TypeScript literal, one item per line.
 */
function formatTsArray(items: string[], indent: number): string {
  if (items.length === 0) return "[]";
  const pad = " ".repeat(indent);
  const inner = items.map((item) => `${pad}  "${escapeTs(item)}",`).join("\n");
  return `[\n${inner}\n${pad}]`;
}

/**
 * Get all web-visible modules, sorted by ID for deterministic output.
 */
function getWebVisibleModules(manifest: Manifest): Module[] {
  return manifest.modules
    .filter((m) => m.web && m.web.visible !== false)
    .sort((a, b) => a.id.localeCompare(b.id));
}

/**
 * Generate manifest-modules.ts — full module metadata for web-side planning.
 */
export function generateWebModules(
  manifest: Manifest,
  acfsVersion: string,
  manifestSha256: string,
  checksumsYamlSha256: string,
): string {
  const modules = sortModulesByPhaseAndDependency(manifest);
  const lines: string[] = [TS_HEADER];

  lines.push("export interface ManifestPluginProvenance {");
  lines.push("  packageId: string;");
  lines.push("  version: string;");
  lines.push("  pluginSha256: string;");
  lines.push("  sourceRef: string;");
  lines.push("  sourceCommit: string;");
  lines.push("}");
  lines.push("");

  lines.push("export interface ManifestModuleMetadata {");
  lines.push("  id: string;");
  lines.push("  description: string;");
  lines.push("  category: string;");
  lines.push("  phase: number;");
  lines.push("  dependencies: string[];");
  lines.push("  tags: string[];");
  lines.push("  enabledByDefault: boolean;");
  lines.push("  optional: boolean;");
  lines.push("  plugin?: ManifestPluginProvenance;");
  lines.push("}");
  lines.push("");

  const profileIds = WEB_SELECTION_PROFILES.map((profile) => `"${profile.id}"`).join(" | ");
  lines.push(`export type ManifestSelectionProfileId = ${profileIds};`);
  lines.push("");
  lines.push("export interface ManifestSelectionProfile {");
  lines.push("  id: ManifestSelectionProfileId;");
  lines.push("  label: string;");
  lines.push('  mode?: "safe" | "vibe";');
  lines.push("  onlyModules: string[];");
  lines.push("  onlyPhases: string[];");
  lines.push("}");
  lines.push("");

  lines.push("export interface ManifestProvenanceMetadata {");
  lines.push("  acfsVersion: string;");
  lines.push("  manifestSha256: string;");
  lines.push("  checksumsYamlSha256: string;");
  lines.push("}");
  lines.push("");

  lines.push("export const manifestProvenance = {");
  lines.push(`  acfsVersion: "${escapeTs(acfsVersion)}",`);
  lines.push(`  manifestSha256: "${manifestSha256}",`);
  lines.push(`  checksumsYamlSha256: "${checksumsYamlSha256}",`);
  lines.push("} as const satisfies ManifestProvenanceMetadata;");
  lines.push("");

  lines.push("export const manifestModules: ManifestModuleMetadata[] = [");
  for (const module of modules) {
    lines.push("  {");
    lines.push(`    id: "${escapeTs(module.id)}",`);
    lines.push(`    description: "${escapeTs(module.description)}",`);
    lines.push(`    category: "${escapeTs(resolveModuleCategory(module))}",`);
    lines.push(`    phase: ${getModulePhase(module)},`);
    lines.push(`    dependencies: ${formatTsArray(selectionDependencies(module), 4)},`);
    lines.push(`    tags: ${formatTsArray(module.tags ?? [], 4)},`);
    lines.push(`    enabledByDefault: ${module.enabled_by_default ? "true" : "false"},`);
    lines.push(`    optional: ${module.optional ? "true" : "false"},`);
    if (module.plugin) {
      lines.push("    plugin: {");
      lines.push(`      packageId: "${escapeTs(module.plugin.packageId)}",`);
      lines.push(`      version: "${escapeTs(module.plugin.version)}",`);
      lines.push(`      pluginSha256: "${escapeTs(module.plugin.pluginSha256)}",`);
      lines.push(`      sourceRef: "${escapeTs(module.plugin.sourceRef)}",`);
      lines.push(`      sourceCommit: "${escapeTs(module.plugin.sourceCommit)}",`);
      lines.push("    },");
    }
    lines.push("  },");
  }
  lines.push("];");
  lines.push("");

  lines.push("export const manifestSelectionProfiles: ManifestSelectionProfile[] = [");
  for (const profile of WEB_SELECTION_PROFILES) {
    lines.push("  {");
    lines.push(`    id: "${escapeTs(profile.id)}",`);
    lines.push(`    label: "${escapeTs(profile.label)}",`);
    if ("mode" in profile) {
      lines.push(`    mode: "${profile.mode}",`);
    }
    lines.push(`    onlyModules: ${formatTsArray([...profile.onlyModules], 4)},`);
    lines.push(`    onlyPhases: ${formatTsArray([...profile.onlyPhases], 4)},`);
    lines.push("  },");
  }
  lines.push("];");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate manifest-tools.ts — web tool data from manifest web metadata.
 * Pure data file, no React imports, tree-shakable.
 */
export function generateWebTools(manifest: Manifest): string {
  const modules = getWebVisibleModules(manifest);
  const lines: string[] = [TS_HEADER];

  lines.push("import type { ManifestPluginProvenance } from './manifest-modules';");
  lines.push("");

  // Type definition
  lines.push("export interface ManifestWebTool {");
  lines.push("  id: string;");
  lines.push("  moduleId: string;");
  lines.push("  displayName: string;");
  lines.push("  shortName: string;");
  lines.push("  tagline: string;");
  lines.push("  shortDesc: string;");
  lines.push("  icon: string;");
  lines.push("  color: string;");
  lines.push("  categoryLabel?: string;");
  lines.push("  href?: string;");
  lines.push("  features: string[];");
  lines.push("  techStack: string[];");
  lines.push("  useCases: string[];");
  lines.push("  language?: string;");
  lines.push("  stars?: number;");
  lines.push("  cliName?: string;");
  lines.push("  cliAliases: string[];");
  lines.push("  commandExample?: string;");
  lines.push("  lessonSlug?: string;");
  lines.push("  tldrSnippet?: string;");
  lines.push("  plugin?: ManifestPluginProvenance;");
  lines.push("}");
  lines.push("");

  lines.push("export const manifestTools: ManifestWebTool[] = [");

  for (const module of modules) {
    const web = module.web!;
    lines.push("  {");
    lines.push(`    id: "${escapeTs(module.id.replace(/\./g, "-"))}",`);
    lines.push(`    moduleId: "${escapeTs(module.id)}",`);
    lines.push(`    displayName: "${escapeTs(web.display_name ?? module.description)}",`);
    lines.push(
      `    shortName: "${escapeTs(web.short_name ?? module.id.split(".").pop() ?? module.id)}",`,
    );
    lines.push(`    tagline: "${escapeTs(web.tagline ?? module.description)}",`);
    lines.push(`    shortDesc: "${escapeTs(web.short_desc ?? module.description)}",`);
    lines.push(`    icon: "${escapeTs(web.icon ?? "box")}",`);
    lines.push(`    color: "${escapeTs(web.color ?? "#6B7280")}",`);
    if (web.category_label) {
      lines.push(`    categoryLabel: "${escapeTs(web.category_label)}",`);
    }
    if (web.href) {
      lines.push(`    href: "${escapeTs(web.href)}",`);
    }
    lines.push(`    features: ${formatTsArray(web.features ?? [], 4)},`);
    lines.push(`    techStack: ${formatTsArray(web.tech_stack ?? [], 4)},`);
    lines.push(`    useCases: ${formatTsArray(web.use_cases ?? [], 4)},`);
    if (web.language) {
      lines.push(`    language: "${escapeTs(web.language)}",`);
    }
    if (web.stars !== undefined) {
      lines.push(`    stars: ${web.stars},`);
    }
    if (web.cli_name) {
      lines.push(`    cliName: "${escapeTs(web.cli_name)}",`);
    }
    lines.push(`    cliAliases: ${formatTsArray(web.cli_aliases ?? [], 4)},`);
    if (web.command_example) {
      lines.push(`    commandExample: "${escapeTs(web.command_example)}",`);
    }
    if (web.lesson_slug) {
      lines.push(`    lessonSlug: "${escapeTs(web.lesson_slug)}",`);
    }
    if (web.tldr_snippet) {
      lines.push(`    tldrSnippet: "${escapeTs(web.tldr_snippet)}",`);
    }
    if (module.plugin) {
      lines.push("    plugin: {");
      lines.push(`      packageId: "${escapeTs(module.plugin.packageId)}",`);
      lines.push(`      version: "${escapeTs(module.plugin.version)}",`);
      lines.push(`      pluginSha256: "${escapeTs(module.plugin.pluginSha256)}",`);
      lines.push(`      sourceRef: "${escapeTs(module.plugin.sourceRef)}",`);
      lines.push(`      sourceCommit: "${escapeTs(module.plugin.sourceCommit)}",`);
      lines.push("    },");
    }
    lines.push("  },");
  }

  lines.push("];");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate manifest-commands.ts — CLI command references from manifest web metadata.
 */
export function generateWebCommands(manifest: Manifest): string {
  const modules = manifest.modules
    .filter((m) => m.web && m.web.visible !== false && m.web.cli_name)
    .sort((a, b) => a.id.localeCompare(b.id));

  const lines: string[] = [TS_HEADER];

  lines.push("export interface ManifestCommand {");
  lines.push("  moduleId: string;");
  lines.push("  displayName: string;");
  lines.push("  moduleCategory: string;");
  lines.push("  cliName: string;");
  lines.push("  cliAliases: string[];");
  lines.push("  description: string;");
  lines.push("  commandExample?: string;");
  lines.push("  docsUrl?: string;");
  lines.push("}");
  lines.push("");

  lines.push("export const manifestCommands: ManifestCommand[] = [");

  for (const module of modules) {
    const web = module.web!;
    const moduleCategory = resolveModuleCategory(module);
    lines.push("  {");
    lines.push(`    moduleId: "${escapeTs(module.id)}",`);
    lines.push(`    displayName: "${escapeTs(web.display_name ?? module.description)}",`);
    lines.push(`    moduleCategory: "${escapeTs(moduleCategory)}",`);
    lines.push(`    cliName: "${escapeTs(web.cli_name!)}",`);
    lines.push(`    cliAliases: ${formatTsArray(web.cli_aliases ?? [], 4)},`);
    lines.push(`    description: "${escapeTs(web.short_desc ?? module.description)}",`);
    if (web.command_example) {
      lines.push(`    commandExample: "${escapeTs(web.command_example)}",`);
    }
    if (web.href ?? module.docs_url) {
      lines.push(`    docsUrl: "${escapeTs(web.href ?? module.docs_url ?? "")}",`);
    }
    lines.push("  },");
  }

  lines.push("];");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate manifest-tldr.ts — TL;DR card data from manifest web metadata.
 * Focused subset for the TL;DR summary page.
 */
export function generateWebTldr(manifest: Manifest): string {
  const modules = getWebVisibleModules(manifest);
  const lines: string[] = [TS_HEADER];

  // Type definition
  lines.push("export interface ManifestTldrTool {");
  lines.push("  id: string;");
  lines.push("  moduleId: string;");
  lines.push("  displayName: string;");
  lines.push("  shortName: string;");
  lines.push("  tagline: string;");
  lines.push("  tldrSnippet: string;");
  lines.push("  icon: string;");
  lines.push("  color: string;");
  lines.push("  href?: string;");
  lines.push("  features: string[];");
  lines.push("  techStack: string[];");
  lines.push("  useCases: string[];");
  lines.push("  language?: string;");
  lines.push("  stars?: number;");
  lines.push("}");
  lines.push("");

  lines.push("export const manifestTldrTools: ManifestTldrTool[] = [");

  for (const module of modules) {
    const web = module.web!;
    // Only include modules that have a tldr_snippet or tagline (enough content for a TL;DR card)
    const snippet = web.tldr_snippet ?? web.tagline ?? "";
    if (!snippet && !web.tagline) continue;

    lines.push("  {");
    lines.push(`    id: "${escapeTs(module.id.replace(/\./g, "-"))}",`);
    lines.push(`    moduleId: "${escapeTs(module.id)}",`);
    lines.push(`    displayName: "${escapeTs(web.display_name ?? module.description)}",`);
    lines.push(
      `    shortName: "${escapeTs(web.short_name ?? module.id.split(".").pop() ?? module.id)}",`,
    );
    lines.push(`    tagline: "${escapeTs(web.tagline ?? module.description)}",`);
    lines.push(
      `    tldrSnippet: "${escapeTs(web.tldr_snippet ?? web.short_desc ?? module.description)}",`,
    );
    lines.push(`    icon: "${escapeTs(web.icon ?? "box")}",`);
    lines.push(`    color: "${escapeTs(web.color ?? "#6B7280")}",`);
    if (web.href) {
      lines.push(`    href: "${escapeTs(web.href)}",`);
    }
    lines.push(`    features: ${formatTsArray(web.features ?? [], 4)},`);
    lines.push(`    techStack: ${formatTsArray(web.tech_stack ?? [], 4)},`);
    lines.push(`    useCases: ${formatTsArray(web.use_cases ?? [], 4)},`);
    if (web.language) {
      lines.push(`    language: "${escapeTs(web.language)}",`);
    }
    if (web.stars !== undefined) {
      lines.push(`    stars: ${web.stars},`);
    }
    lines.push("  },");
  }

  lines.push("];");
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate manifest-lessons-index.ts — mapping from module IDs to lesson slugs.
 * Used to link module detail pages to onboarding lessons.
 */
export function generateWebLessonsIndex(manifest: Manifest): string {
  const modules = manifest.modules
    .filter((m) => m.web && m.web.visible !== false && m.web.lesson_slug)
    .sort((a, b) => a.id.localeCompare(b.id));

  const lines: string[] = [TS_HEADER];

  // Type definition
  lines.push("export interface ManifestLessonLink {");
  lines.push("  moduleId: string;");
  lines.push("  lessonSlug: string;");
  lines.push("  displayName: string;");
  lines.push("}");
  lines.push("");

  lines.push("export const manifestLessonLinks: ManifestLessonLink[] = [");

  for (const module of modules) {
    const web = module.web!;
    lines.push("  {");
    lines.push(`    moduleId: "${escapeTs(module.id)}",`);
    lines.push(`    lessonSlug: "${escapeTs(web.lesson_slug!)}",`);
    lines.push(`    displayName: "${escapeTs(web.display_name ?? module.description)}",`);
    lines.push("  },");
  }

  lines.push("];");
  lines.push("");

  // Convenience lookup map
  lines.push("/** Lookup lesson slug by module ID */");
  lines.push("export const lessonSlugByModuleId: Record<string, string> = {");
  for (const module of modules) {
    const web = module.web!;
    lines.push(`  "${escapeTs(module.id)}": "${escapeTs(web.lesson_slug!)}",`);
  }
  lines.push("};");
  lines.push("");

  return lines.join("\n");
}

// ============================================================
// Compatible-agent roster (#392)
// ============================================================

/**
 * Install status of an agent module, derived from the installer-facing flags
 * rather than declared in `agent:` metadata, so the roster can never claim an
 * agent is a default when `--only`/profile selection would not install it.
 */
export type AgentRosterStatus = "default" | "optional" | "legacy";

export interface AgentRosterEntry {
  moduleId: string;
  displayName: string;
  vendor?: string;
  cli: string;
  aliases: string[];
  auth: string;
  docsUrl: string;
  summary: string;
  status: AgentRosterStatus;
}

const AGENT_ROSTER_STATUS_ORDER: Record<AgentRosterStatus, number> = {
  default: 0,
  optional: 1,
  legacy: 2,
};

const AGENT_ROSTER_STATUS_LABEL: Record<AgentRosterStatus, string> = {
  default: "Default",
  optional: "Optional",
  legacy: "Legacy",
};

export const README_AGENT_ROSTER_BEGIN =
  "<!-- BEGIN GENERATED: compatible-agents (source: acfs.manifest.yaml) -->";
export const README_AGENT_ROSTER_END = "<!-- END GENERATED: compatible-agents -->";

export const README_AGENT_SUMMARY_BEGIN =
  "<!-- BEGIN GENERATED: compatible-agents-summary (source: acfs.manifest.yaml) -->";
export const README_AGENT_SUMMARY_END = "<!-- END GENERATED: compatible-agents-summary -->";

function agentRosterStatus(module: Module): AgentRosterStatus {
  if (module.tags?.includes("legacy")) return "legacy";
  if (module.enabled_by_default === true && module.optional !== true) return "default";
  return "optional";
}

/**
 * Build the roster rows from the manifest. Ordering is (status, module id) so
 * regeneration is stable no matter where an agent sits in the YAML file.
 */
export function buildAgentRoster(manifest: Manifest): AgentRosterEntry[] {
  return manifest.modules
    .filter((module) => module.agent !== undefined)
    .map((module) => {
      const agent = module.agent!;
      return {
        moduleId: module.id,
        displayName: agent.display_name,
        ...(agent.vendor === undefined ? {} : { vendor: agent.vendor }),
        cli: agent.cli,
        aliases: agent.aliases ?? [],
        auth: agent.auth,
        docsUrl: agent.docs_url,
        summary: agent.summary ?? module.description,
        status: agentRosterStatus(module),
      } satisfies AgentRosterEntry;
    })
    .sort((a, b) => {
      const byStatus = AGENT_ROSTER_STATUS_ORDER[a.status] - AGENT_ROSTER_STATUS_ORDER[b.status];
      return byStatus !== 0 ? byStatus : a.moduleId.localeCompare(b.moduleId);
    });
}

/**
 * Escape a value for a single Markdown table cell. The schema already rejects
 * newlines and raw pipes in the free-text fields; this stays as a second line
 * of defence for values (module ids, descriptions used as a summary fallback)
 * that the agent schema does not constrain.
 */
function escapeMarkdownCell(value: string): string {
  return value.replace(/\\/g, "\\\\").replace(/\|/g, "\\|").replace(/\r?\n/g, " ");
}

function markdownCode(value: string): string {
  return `\`${escapeMarkdownCell(value)}\``;
}

/**
 * Render the "Compatible Agents" roster that lives inside the README generated
 * region. The returned text does NOT include the region markers.
 */
export function generateAgentRosterMarkdown(manifest: Manifest): string {
  const roster = buildAgentRoster(manifest);
  const defaults = roster.filter((entry) => entry.status === "default").length;
  const lines: string[] = [];

  lines.push("<!-- Regenerate with: bun run --cwd packages/manifest generate -->");
  lines.push("");
  lines.push(
    `ACFS ships ${roster.length} coding-agent modules; ${defaults} of them install by default.`,
  );
  lines.push("");
  lines.push("| Agent | CLI | ACFS aliases | Install | Module | Sign in | Docs |");
  lines.push("|-------|-----|--------------|---------|--------|---------|------|");

  for (const entry of roster) {
    const name = entry.vendor
      ? `**${escapeMarkdownCell(entry.displayName)}** (${escapeMarkdownCell(entry.vendor)})`
      : `**${escapeMarkdownCell(entry.displayName)}**`;
    const aliases = entry.aliases.length > 0 ? entry.aliases.map(markdownCode).join(", ") : "—";
    lines.push(
      `| ${name} | ${markdownCode(entry.cli)} | ${aliases} | ${AGENT_ROSTER_STATUS_LABEL[entry.status]} | ${markdownCode(entry.moduleId)} | ${markdownCode(entry.auth)} | [docs](${entry.docsUrl}) |`,
    );
  }

  lines.push("");
  lines.push(
    "Turn any of them on or off at install time with the **Module** column above: `--only <module>` installs that agent plus its dependencies, `--skip <module>` leaves it out — for example `--only agents.grok` or `--skip agents.codex`. `--list-modules` prints every module id and `--print-plan` shows what a given selection would run.",
  );
  lines.push("");
  lines.push("**What each one is for:**");
  lines.push("");

  for (const entry of roster) {
    lines.push(
      `- **${escapeMarkdownCell(entry.displayName)}** — ${escapeMarkdownCell(entry.summary)}`,
    );
  }

  return lines.join("\n");
}

/**
 * Render the one-line TL;DR bullet. It used to be hand-written prose that
 * enumerated six of the seven agent modules (#392), so it is generated from the
 * same roster as the table.
 */
export function generateAgentRosterSummaryMarkdown(manifest: Manifest): string {
  const roster = buildAgentRoster(manifest);
  const names = (status: AgentRosterStatus): string[] =>
    roster
      .filter((entry) => entry.status === status)
      .map((entry) => escapeMarkdownCell(entry.displayName));

  const groups: string[] = [];
  const defaults = names("default");
  const optional = names("optional");
  const legacy = names("legacy");
  if (defaults.length > 0) {
    groups.push(`${defaults.length} installed by default (${defaults.join(", ")})`);
  }
  if (optional.length > 0) {
    groups.push(`${optional.length} optional (${optional.join(", ")})`);
  }
  if (legacy.length > 0) {
    groups.push(`${legacy.length} legacy, off by default (${legacy.join(", ")})`);
  }

  const detail = groups.length > 0 ? ` — ${groups.join("; ")}` : "";
  // A paragraph, not a list item: an HTML comment inside a Markdown list
  // splits the list into separate <ul> blocks on GitHub.
  const count = `${roster.length} module${roster.length === 1 ? "" : "s"}`;
  return `**Coding agents:** ${count}${detail}. Full roster in [Compatible AI Coding Agents](#compatible-ai-coding-agents).`;
}

/**
 * Replace the README generated region with freshly rendered roster content.
 * Throws when the markers are missing or malformed so drift is loud instead of
 * silently appending a second table.
 */
function replaceMarkedRegion(
  text: string,
  beginMarker: string,
  endMarker: string,
  label: string,
  body: string,
): string {
  const begin = text.indexOf(beginMarker);
  const end = text.indexOf(endMarker);

  if (begin === -1 || end === -1) {
    throw new Error(
      `README.md is missing the ${label} generated region markers (${beginMarker} ... ${endMarker})`,
    );
  }
  if (end < begin) {
    throw new Error(`README.md ${label} region markers are out of order`);
  }
  if (text.indexOf(beginMarker, begin + 1) !== -1) {
    throw new Error(`README.md has more than one ${label} BEGIN marker`);
  }
  if (text.indexOf(endMarker, end + 1) !== -1) {
    throw new Error(`README.md has more than one ${label} END marker`);
  }

  return `${text.slice(0, begin + beginMarker.length)}\n${body}\n${text.slice(end)}`;
}

/**
 * Extract the body of a marked region, or null when the markers are missing or
 * malformed. Used by the drift contract to compare without re-rendering.
 */
export function readMarkedRegion(
  text: string,
  beginMarker: string,
  endMarker: string,
): string | null {
  const begin = text.indexOf(beginMarker);
  const end = text.indexOf(endMarker);
  if (begin === -1 || end === -1 || end < begin) return null;
  if (text.indexOf(beginMarker, begin + 1) !== -1) return null;
  if (text.indexOf(endMarker, end + 1) !== -1) return null;
  return text.slice(begin + beginMarker.length, end);
}

export function renderReadmeAgentRoster(readme: string, manifest: Manifest): string {
  const withSummary = replaceMarkedRegion(
    readme,
    README_AGENT_SUMMARY_BEGIN,
    README_AGENT_SUMMARY_END,
    "compatible-agents-summary",
    generateAgentRosterSummaryMarkdown(manifest),
  );
  return replaceMarkedRegion(
    withSummary,
    README_AGENT_ROSTER_BEGIN,
    README_AGENT_ROSTER_END,
    "compatible-agents",
    generateAgentRosterMarkdown(manifest),
  );
}

/**
 * Generate manifest-agents.ts — the roster as data for apps/web.
 */
export function generateWebAgents(manifest: Manifest): string {
  const roster = buildAgentRoster(manifest);
  const lines: string[] = [TS_HEADER];

  lines.push('export type ManifestAgentStatus = "default" | "optional" | "legacy";');
  lines.push("");
  lines.push("export interface ManifestAgent {");
  lines.push("  moduleId: string;");
  lines.push("  displayName: string;");
  lines.push("  vendor?: string;");
  lines.push("  cli: string;");
  lines.push("  aliases: string[];");
  lines.push("  auth: string;");
  lines.push("  docsUrl: string;");
  lines.push("  summary: string;");
  lines.push("  status: ManifestAgentStatus;");
  lines.push("}");
  lines.push("");

  lines.push("export const manifestAgents: ManifestAgent[] = [");
  for (const entry of roster) {
    lines.push("  {");
    lines.push(`    moduleId: "${escapeTs(entry.moduleId)}",`);
    lines.push(`    displayName: "${escapeTs(entry.displayName)}",`);
    if (entry.vendor) {
      lines.push(`    vendor: "${escapeTs(entry.vendor)}",`);
    }
    lines.push(`    cli: "${escapeTs(entry.cli)}",`);
    lines.push(`    aliases: ${formatTsArray(entry.aliases, 4)},`);
    lines.push(`    auth: "${escapeTs(entry.auth)}",`);
    lines.push(`    docsUrl: "${escapeTs(entry.docsUrl)}",`);
    lines.push(`    summary: "${escapeTs(entry.summary)}",`);
    lines.push(`    status: "${entry.status}",`);
    lines.push("  },");
  }
  lines.push("];");
  lines.push("");

  lines.push("/** Agents installed unless explicitly skipped. */");
  lines.push(
    'export const defaultManifestAgents: ManifestAgent[] = manifestAgents.filter((agent) => agent.status === "default");',
  );
  lines.push("");

  return lines.join("\n");
}

/**
 * Generate manifest-web-index.ts — barrel re-export for all web generated data.
 */
export function generateWebIndex(): string {
  const lines: string[] = [TS_HEADER];

  lines.push(
    "export { manifestModules, manifestSelectionProfiles, manifestProvenance } from './manifest-modules';",
  );
  lines.push(
    "export type { ManifestModuleMetadata, ManifestSelectionProfile, ManifestSelectionProfileId, ManifestProvenanceMetadata, ManifestPluginProvenance } from './manifest-modules';",
  );
  lines.push("");
  lines.push("export { manifestTools } from './manifest-tools';");
  lines.push("export type { ManifestWebTool } from './manifest-tools';");
  lines.push("");
  lines.push("export { manifestTldrTools } from './manifest-tldr';");
  lines.push("export type { ManifestTldrTool } from './manifest-tldr';");
  lines.push("");
  lines.push("export { manifestCommands } from './manifest-commands';");
  lines.push("export type { ManifestCommand } from './manifest-commands';");
  lines.push("");
  lines.push(
    "export { manifestLessonLinks, lessonSlugByModuleId } from './manifest-lessons-index';",
  );
  lines.push("export type { ManifestLessonLink } from './manifest-lessons-index';");
  lines.push("");
  lines.push("export { manifestAgents, defaultManifestAgents } from './manifest-agents';");
  lines.push("export type { ManifestAgent, ManifestAgentStatus } from './manifest-agents';");
  lines.push("");

  return lines.join("\n");
}

// ============================================================
// Main
// ============================================================

const PLUGIN_PACKAGE_SUFFIXES = [".json"] as const;
const GENERATOR_CONTROL_OPTIONS = new Set([
  "--dry-run",
  "--verbose",
  "--validate",
  "--diff",
  "--help",
  "-h",
]);

function pluginOptionValue(args: readonly string[], index: number, option: string): string {
  const value = args[index + 1];
  if (!value || value.startsWith("--")) {
    throw new Error(`${option} requires a value`);
  }
  return value;
}

function appendPluginDirectory(
  paths: string[],
  rawDirectory: string,
  option: string,
  cwd: string,
): void {
  if (!rawDirectory.trim()) {
    throw new Error(`${option} requires a plugin package directory`);
  }

  const directory = resolve(cwd, rawDirectory);
  let directoryStat: ReturnType<typeof lstatSync>;
  try {
    directoryStat = lstatSync(directory);
  } catch {
    throw new Error(`${option} is not a readable plugin package directory: ${directory}`);
  }
  if (directoryStat.isSymbolicLink() || !directoryStat.isDirectory()) {
    throw new Error(`${option} must name a real plugin package directory: ${directory}`);
  }

  const entries = readdirSync(directory)
    .filter((entry) => PLUGIN_PACKAGE_SUFFIXES.some((suffix) => entry.endsWith(suffix)))
    .sort();
  if (entries.length === 0) {
    throw new Error(`${option} contains no JSON plugin packages: ${directory}`);
  }
  paths.push(...entries.map((entry) => join(directory, entry)));
}

export function collectPluginInputPaths(
  args: readonly string[],
  environment: Readonly<Record<string, string | undefined>> = process.env,
  cwd = process.cwd(),
): string[] {
  const paths: string[] = [];

  for (let index = 0; index < args.length; index++) {
    const argument = args[index];
    if (argument === "--plugin" || argument === "--plugins") {
      paths.push(resolve(cwd, pluginOptionValue(args, index, argument)));
      index++;
    } else if (argument.startsWith("--plugin=") || argument.startsWith("--plugins=")) {
      const value = argument.slice(argument.indexOf("=") + 1);
      if (!value.trim()) {
        throw new Error(
          `${argument.slice(0, argument.indexOf("="))} requires a plugin package path`,
        );
      }
      paths.push(resolve(cwd, value));
    } else if (argument === "--plugins-dir" || argument === "--plugin-dir") {
      appendPluginDirectory(paths, pluginOptionValue(args, index, argument), argument, cwd);
      index++;
    } else if (argument.startsWith("--plugins-dir=") || argument.startsWith("--plugin-dir=")) {
      const option = argument.slice(0, argument.indexOf("="));
      appendPluginDirectory(paths, argument.slice(argument.indexOf("=") + 1), option, cwd);
    } else if (GENERATOR_CONTROL_OPTIONS.has(argument)) {
    } else if (argument.startsWith("-")) {
      throw new Error(`Unknown generator option: ${argument}`);
    } else {
      throw new Error(`Unexpected positional argument: ${argument}`);
    }
  }

  const environmentPaths = environment.ACFS_PLUGIN_PATHS;
  if (environmentPaths !== undefined) {
    const configuredPaths = environmentPaths
      .split(/[:;,]/)
      .map((path) => path.trim())
      .filter(Boolean);
    if (configuredPaths.length === 0) {
      throw new Error("ACFS_PLUGIN_PATHS must name at least one plugin package");
    }
    paths.push(...configuredPaths.map((path) => resolve(cwd, path)));
  }

  const environmentDirectory = environment.ACFS_PLUGINS_DIR;
  if (environmentDirectory !== undefined) {
    appendPluginDirectory(paths, environmentDirectory, "ACFS_PLUGINS_DIR", cwd);
  }

  return paths;
}

export const PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE =
  "Raw plugin activation is disabled: use --plugin-archive, --plugin-review and " +
  "--plugin-target to bind an archive digest, an independent maintainer review record, and an explicit target.";

/**
 * Keep the validator and generator seams available to unit tests without
 * presenting an unbound plugin file as trusted installation input.
 */
export function enforcePluginActivationBoundary(pluginPaths: readonly string[]): void {
  if (pluginPaths.length > 0) {
    throw new Error(PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE);
  }
}

/**
 * Refuse plugin activation from raw process inputs before resolving paths or
 * reading any repository input. A disabled trust surface must not turn a
 * missing directory, ambient variable, or untrusted path into filesystem I/O.
 */
export function enforceRawPluginActivationBoundary(
  args: readonly string[],
  environment: Readonly<Record<string, string | undefined>> = process.env,
): void {
  const hasPluginOption = args.some(
    (argument) =>
      argument === "--plugin" ||
      argument === "--plugins" ||
      argument === "--plugin-dir" ||
      argument === "--plugins-dir" ||
      argument.startsWith("--plugin=") ||
      argument.startsWith("--plugins=") ||
      argument.startsWith("--plugin-dir=") ||
      argument.startsWith("--plugins-dir="),
  );
  const hasAmbientPluginInput =
    environment.ACFS_PLUGIN_PATHS !== undefined || environment.ACFS_PLUGINS_DIR !== undefined;

  if (hasPluginOption || hasAmbientPluginInput) {
    throw new Error(PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE);
  }
}

export interface ReviewedPluginGenerationInput {
  archive: string;
  review: string;
  target: PluginArchiveTarget;
}

/** Only this explicit triple can activate one reviewed package; no path discovery. */
export function collectReviewedPluginInput(
  args: readonly string[],
  environment: Readonly<Record<string, string | undefined>> = process.env,
  cwd = process.cwd(),
): ReviewedPluginGenerationInput | undefined {
  enforceRawPluginActivationBoundary(args, environment);
  const options = new Set(["--plugin-archive", "--plugin-review", "--plugin-target"]);
  const values = new Map<string, string>();
  const controls: string[] = [];
  for (let index = 0; index < args.length; index++) {
    const argument = args[index]!;
    const separator = argument.indexOf("=");
    const option = separator < 0 ? argument : argument.slice(0, separator);
    if (!options.has(option)) {
      controls.push(argument);
      continue;
    }
    if (values.has(option)) throw new Error(`Duplicate generator option: ${option}`);
    const value = separator < 0 ? args[++index] : argument.slice(separator + 1);
    if (!value?.trim() || value.startsWith("--")) throw new Error(`${option} requires a value`);
    values.set(option, value);
  }
  // Reuse the ordinary option validator with an empty environment. Raw input
  // was already refused above, before even resolving a package directory.
  enforcePluginActivationBoundary(collectPluginInputPaths(controls, {}, cwd));
  if (values.size === 0) return undefined;
  if (values.size !== options.size) {
    throw new Error("Reviewed plugin generation requires --plugin-archive, --plugin-review and --plugin-target together");
  }
  const target = parsePluginTarget(values.get("--plugin-target")!);
  assertSupportedPluginGenerationTarget(target);
  return {
    archive: resolve(cwd, values.get("--plugin-archive")!),
    review: resolve(cwd, values.get("--plugin-review")!),
    target,
  };
}

/**
 * Show help message
 */
function showHelp(): void {
  console.log(`ACFS Manifest-to-Installer Generator

Usage: bun run generate [options]

Options:
  --dry-run      Show what would be generated without writing files
  --verbose      Show more details (with --dry-run: show content previews)
  --validate     Validate manifest and checksums coverage, exit with status
  --diff         Show diff between current and generated files
  --help         Show this help message

Reviewed plugin options (all three required; one package per invocation):
  --plugin-archive PATH    Immutable plugin .tar.gz package
  --plugin-review PATH     Independently selected maintainer review JSON
  --plugin-target TUPLE    Exact os/version/arch/libc target

Examples:
  bun run generate                 # Generate all files
  bun run generate --dry-run       # Preview generation
  bun run generate --validate      # Check for issues (CI friendly)
  bun run generate --diff          # Show what would change

Reviewed packages support target-user verified_installer recipes on Linux/glibc
with x86_64 or aarch64 architecture. Generated recipes recheck the actual host,
review validity and exact installer pin before installation. Raw plugin JSON,
plugin directories and ambient discovery remain disabled. Reviewed copy_asset
and raw release_artifact recipes use plugin:install; generated file execution
is not implemented. The manual_step executor is not implemented.
`);
}

async function main(): Promise<void> {
  const args = process.argv.slice(2);
  const dryRun = args.includes("--dry-run");
  const verbose = args.includes("--verbose");
  const validateOnly = args.includes("--validate");
  const diffMode = args.includes("--diff");
  const help = args.includes("--help") || args.includes("-h");

  if (help) {
    showHelp();
    process.exit(0);
  }

  // Reject unreviewed and incomplete input before any repository reads.
  let pluginInput: ReviewedPluginGenerationInput | undefined;
  try {
    pluginInput = collectReviewedPluginInput(args);
  } catch (error) {
    console.error(`Plugin input error: ${error instanceof Error ? error.message : String(error)}`);
    process.exit(2);
  }

  console.log("ACFS Manifest-to-Installer Generator");
  console.log("=====================================");
  console.log("");

  // Bind each authoritative input to one immutable in-process snapshot. Parsing
  // and provenance hashes must describe the same bytes even if another agent
  // edits the shared worktree while generation is running.
  console.log(`Reading manifest from: ${MANIFEST_PATH}`);
  const manifestBytes = readRegularFileNoFollow(MANIFEST_PATH, "Manifest");
  const result = parseManifestString(manifestBytes.toString("utf-8"));

  if (!result.success || !result.data) {
    console.error("Failed to parse manifest:", result.error);
    process.exit(1);
  }

  const manifest = result.data;
  console.log(`Parsed ${manifest.modules.length} modules`);

  // Preflight: validate dependency graph + generator invariants.
  // - Basic validation returns user-facing warnings (e.g., install steps that are descriptions).
  // - Advanced validation catches generator-breaking issues (e.g., function-name collisions).
  const basicValidation = validateManifestData(manifest);
  if (!basicValidation.valid) {
    console.error("");
    console.error(`Manifest validation failed with ${basicValidation.errors.length} error(s):`);
    for (const err of basicValidation.errors) {
      console.error(`- ${err.path}: ${err.message}`);
    }
    console.error("");
    process.exit(1);
  }

  const advancedValidation = validateManifestAdvanced(manifest);
  if (!advancedValidation.valid) {
    console.error("");
    console.error(formatValidationErrors(advancedValidation));
    console.error("");
    process.exit(1);
  }

  if (basicValidation.warnings.length > 0) {
    console.error("");
    console.error(`Manifest validation warnings (${basicValidation.warnings.length}):`);
    for (const warn of basicValidation.warnings) {
      console.error(`- ${warn.path}: ${warn.message}`);
    }
    console.error("");
  }

  const categories: ModuleCategory[] = [...MODULE_CATEGORIES];
  console.log(`Categories: ${categories.join(", ")}`);
  console.log("");

  const manifestSha256 = computeContentSha256(manifestBytes);

  // Validate checksum coverage for known upstream installers (fail closed).
  if (!existsSync(CHECKSUMS_PATH)) {
    console.error(`Missing required file: ${CHECKSUMS_PATH}`);
    console.error(
      "Refusing to generate scripts that require checksum verification without checksums.yaml.",
    );
    process.exit(1);
  }

  const checksumsBytes = readRegularFileNoFollow(CHECKSUMS_PATH, "Verified installer checksums");
  let installers: Record<string, InstallerChecksumEntry> = {};
  try {
    const checksums = parseYaml(checksumsBytes.toString("utf-8")) as {
      installers?: Record<string, InstallerChecksumEntry>;
    };
    installers = checksums.installers ?? {};
    const checksumValidationErrors = validateVerifiedInstallerChecksums(manifest, installers);

    if (checksumValidationErrors.length > 0) {
      console.error("Verified installer checksum validation failed:");
      for (const err of checksumValidationErrors) {
        console.error(`- [${err.code}] ${err.message}`);
      }
      console.error(
        "Update checksums.yaml (./scripts/lib/security.sh --update-checksums > /tmp/acfs-checksums.candidate.yaml, review the diff, then copy it over) or reconcile the manifest URLs before regenerating.",
      );
      process.exit(1);
    }
  } catch (err) {
    console.error(
      `Failed to parse checksums.yaml: ${err instanceof Error ? err.message : String(err)}`,
    );
    process.exit(1);
  }

  let effectiveManifest = manifest;
  let pluginContext: ReviewedPluginGenerationContext | undefined;
  let assertPluginInputsUnchanged = (): void => {};
  if (pluginInput) {
    const plugin = await loadReviewedPluginPackage(pluginInput.archive, pluginInput.review, {
      firstPartyManifest: manifest,
      installers,
      target: pluginInput.target,
    });
    if (!plugin.valid) {
      console.error(formatPluginDiagnostics(plugin));
      process.exit(2);
    }
    const { archive, review } = pluginInput;
    assertPluginInputsUnchanged = () => assertReviewedPluginInputsUnchanged(archive, review, plugin);
    assertPluginInputsUnchanged();
    pluginContext = {
      review: plugin.review,
      reviewSha256: plugin.reviewSha256,
      packageSha256: plugin.packageSha256,
      installers,
    };
    for (const module of plugin.manifestModules) requireReviewedPluginContext(module, pluginContext);
    effectiveManifest = mergeValidatedPlugins(manifest, [plugin]);
    assertReviewedPluginDispatch(effectiveManifest);
    console.log(`Reviewed plugin: ${plugin.review.packageId}@${plugin.review.version}`);
    console.log(`Package SHA-256: ${plugin.packageSha256}`);
    console.log(`Review SHA-256: ${plugin.reviewSha256}`);
  }

  // --validate mode: validation already passed, print success and exit
  if (validateOnly) {
    assertPluginInputsUnchanged();
    console.log("✓ Manifest schema valid");
    console.log("✓ Manifest dependency graph valid");
    console.log("✓ Checksums.yaml coverage complete");
    console.log("");
    console.log("Validation passed.");
    process.exit(0);
  }

  const projectVersion = readProjectVersion();
  // Bind the helper bytes embedded in child shells to the same snapshot used
  // for the internal checksum ledger. A concurrent edit must fail generation.
  grokHelperSnapshot = readRegularFileNoFollow(GROK_HELPERS_PATH, "Grok command helpers");
  agentMailHelperSnapshot = readRegularFileNoFollow(AGENT_MAIL_HELPERS_PATH, "Agent Mail readiness helpers");
  aptModuleHelperSnapshot = readRegularFileNoFollow(APT_MODULE_HELPERS_PATH, "APT module helpers");
  const boundStaticSnapshots = new Map<string, Buffer>([
    [MANIFEST_PATH, manifestBytes],
    [CHECKSUMS_PATH, checksumsBytes],
    [GROK_HELPERS_PATH, grokHelperSnapshot],
    [AGENT_MAIL_HELPERS_PATH, agentMailHelperSnapshot],
    [APT_MODULE_HELPERS_PATH, aptModuleHelperSnapshot],
  ]);

  // Build map of all files we would generate
  const filesToGenerate: Map<string, { content: string; mode: number }> = new Map();

  // Category scripts
  for (const category of categories) {
    const filename = `install_${category}.sh`;
    const filepath = join(OUTPUT_DIR, filename);
    const content = generateCategoryScript(effectiveManifest, category, pluginContext);
    filesToGenerate.set(filepath, { content, mode: 0o755 });
  }

  // Doctor checks
  {
    const filepath = join(OUTPUT_DIR, "doctor_checks.sh");
    const content = generateDoctorChecks(effectiveManifest, pluginContext);
    filesToGenerate.set(filepath, { content, mode: 0o755 });
  }

  // Top-level installer
  {
    const filepath = join(OUTPUT_DIR, "install_all.sh");
    const content = generateTopLevelInstaller(effectiveManifest);
    filesToGenerate.set(filepath, { content, mode: 0o755 });
  }

  // Manifest index
  {
    const filepath = join(OUTPUT_DIR, "manifest_index.sh");
    const content = generateManifestIndex(effectiveManifest, manifestSha256, pluginContext);
    filesToGenerate.set(filepath, { content, mode: 0o644 });
  }

  // Internal script checksums (bd-3tpl)
  let internalChecksumSnapshots: ReadonlyMap<string, Buffer> = new Map();
  {
    const filepath = join(OUTPUT_DIR, "internal_checksums.sh");
    const generated = generateInternalChecksums(filesToGenerate, boundStaticSnapshots);
    internalChecksumSnapshots = generated.staticSnapshots;
    filesToGenerate.set(filepath, { content: generated.content, mode: 0o644 });
  }

  // Web data: TypeScript modules for apps/web
  {
    const modulesPath = join(WEB_OUTPUT_DIR, "manifest-modules.ts");
    filesToGenerate.set(modulesPath, {
      content: generateWebModules(
        effectiveManifest,
        projectVersion.value,
        manifestSha256,
        computeContentSha256(checksumsBytes),
      ),
      mode: 0o644,
    });

    const toolsPath = join(WEB_OUTPUT_DIR, "manifest-tools.ts");
    filesToGenerate.set(toolsPath, { content: generateWebTools(effectiveManifest), mode: 0o644 });

    const commandsPath = join(WEB_OUTPUT_DIR, "manifest-commands.ts");
    filesToGenerate.set(commandsPath, {
      content: generateWebCommands(effectiveManifest),
      mode: 0o644,
    });

    const tldrPath = join(WEB_OUTPUT_DIR, "manifest-tldr.ts");
    filesToGenerate.set(tldrPath, { content: generateWebTldr(effectiveManifest), mode: 0o644 });

    const lessonsPath = join(WEB_OUTPUT_DIR, "manifest-lessons-index.ts");
    filesToGenerate.set(lessonsPath, {
      content: generateWebLessonsIndex(effectiveManifest),
      mode: 0o644,
    });

    const agentsPath = join(WEB_OUTPUT_DIR, "manifest-agents.ts");
    filesToGenerate.set(agentsPath, { content: generateWebAgents(effectiveManifest), mode: 0o644 });

    const indexPath = join(WEB_OUTPUT_DIR, "manifest-web-index.ts");
    filesToGenerate.set(indexPath, { content: generateWebIndex(), mode: 0o644 });
  }

  // Files that are hand-written except for one marked region. They cannot join
  // `filesToGenerate` (that map owns whole files and drives stale detection and
  // the internal checksum store), so they are rendered and compared separately.
  const regionsToPatch = new Map<
    string,
    {
      label: string;
      snapshot: Buffer;
      existing: string;
      content: string | null;
      error: string | null;
      mode: number;
    }
  >();
  {
    const readme = inspectRegularFileNoFollow(README_PATH, "README");
    const existing = readme.content.toString("utf-8");
    // A broken marker pair must be reported by --diff (the release gate), not
    // crash it, so the render failure is carried instead of thrown here.
    let content: string | null = null;
    let error: string | null = null;
    try {
      content = renderReadmeAgentRoster(existing, effectiveManifest);
    } catch (err) {
      error = err instanceof Error ? err.message : String(err);
    }
    regionsToPatch.set(README_PATH, {
      label: "README",
      snapshot: readme.content,
      existing,
      content,
      error,
      mode: readme.mode,
    });
  }

  const allInputSnapshots = new Map<string, Buffer>(internalChecksumSnapshots);
  allInputSnapshots.set(MANIFEST_PATH, manifestBytes);
  allInputSnapshots.set(CHECKSUMS_PATH, checksumsBytes);
  allInputSnapshots.set(VERSION_PATH, projectVersion.snapshot);
  const assertAllInputSnapshotsUnchanged = (): void => {
    for (const [path, snapshot] of allInputSnapshots) {
      const label =
        path === MANIFEST_PATH
          ? "Manifest"
          : path === CHECKSUMS_PATH
            ? "Verified installer checksums"
            : path === VERSION_PATH
              ? "VERSION"
              : `Internal checksum input ${relative(PROJECT_ROOT, path)}`;
      assertInputSnapshotUnchanged(path, snapshot, label);
    }
    assertPluginInputsUnchanged();
  };
  assertAllInputSnapshotsUnchanged();

  for (const directory of [OUTPUT_DIR, WEB_OUTPUT_DIR]) {
    assertSafeGeneratedDirectory(directory);
  }
  const actualPaths = [OUTPUT_DIR, WEB_OUTPUT_DIR].flatMap((directory) =>
    existsSync(directory) ? readdirSync(directory).map((name) => join(directory, name)) : [],
  );
  const stalePaths = findUnexpectedGeneratedPaths(filesToGenerate.keys(), actualPaths);

  // --diff mode: compare against existing files
  if (diffMode) {
    let hasDiff = false;
    console.log("Comparing generated content against existing files...");
    console.log("");

    for (const [filepath, { content, mode }] of filesToGenerate) {
      const filename = filepath.startsWith(WEB_OUTPUT_DIR)
        ? "web/" + filepath.replace(WEB_OUTPUT_DIR + "/", "")
        : filepath.replace(OUTPUT_DIR + "/", "");
      if (lstatSync(filepath, { throwIfNoEntry: false }) !== undefined) {
        let existing: string | undefined;
        let actualMode: number | undefined;
        try {
          const inspected = inspectRegularFileNoFollow(filepath, `Generated output ${filename}`);
          existing = inspected.content.toString("utf-8");
          actualMode = inspected.mode;
        } catch (error) {
          hasDiff = true;
          // Keep the machine-consumed path token exact.  The drift checker
          // parses `[DIFF] <path>` lines; appending a diagnosis here would turn
          // the annotation into a fictitious filename.
          console.log(`[DIFF] ${filename}`);
          console.log("       Unsafe output type or link topology");
          if (verbose)
            console.log(`       ${error instanceof Error ? error.message : String(error)}`);
          continue;
        }
        const modeDrifted =
          process.platform !== "win32" &&
          (actualMode === undefined || !generatedFileModeMatches(actualMode, mode));
        if (existing !== content || modeDrifted) {
          hasDiff = true;
          console.log(`[DIFF] ${filename}`);
          if (verbose) {
            // Show a simple line count diff
            const existingLines = existing.split("\n").length;
            const newLines = content.split("\n").length;
            console.log(`       Existing: ${existingLines} lines, Generated: ${newLines} lines`);
            if (modeDrifted) {
              console.log(
                `       Mode: ${actualMode?.toString(8) ?? "unknown"} (expected executable bit of ${mode.toString(8)})`,
              );
            }
          }
        } else {
          console.log(`[OK]   ${filename}`);
        }
      } else {
        hasDiff = true;
        console.log(`[NEW]  ${filename}`);
      }
    }

    for (const [filepath, region] of regionsToPatch) {
      const filename = relative(PROJECT_ROOT, filepath);
      if (region.error === null && region.existing === region.content) {
        console.log(`[OK]   ${filename}`);
        continue;
      }
      hasDiff = true;
      console.log(`[DIFF] ${filename}`);
      console.log(`       ${region.error ?? "Generated region is stale"}`);
    }

    for (const stalePath of stalePaths) {
      hasDiff = true;
      console.log(`[STALE] ${relative(PROJECT_ROOT, stalePath)}`);
    }

    assertAllInputSnapshotsUnchanged();
    console.log("");
    if (hasDiff) {
      console.log("Generated files would change. Run without --diff to update.");
      process.exit(1);
    } else {
      console.log("All generated files are up to date.");
      process.exit(0);
    }
  }

  // --dry-run mode: just show what would be generated
  if (dryRun) {
    for (const [filepath, { content }] of filesToGenerate) {
      const filename = filepath.startsWith(WEB_OUTPUT_DIR)
        ? "web/" + filepath.replace(WEB_OUTPUT_DIR + "/", "")
        : filepath.replace(OUTPUT_DIR + "/", "");
      console.log(`[DRY-RUN] Would generate: ${filename}`);
      if (verbose) {
        console.log("---");
        console.log(content.slice(0, 500) + "...");
        console.log("---");
      }
    }
    for (const [filepath, region] of regionsToPatch) {
      const filename = relative(PROJECT_ROOT, filepath);
      if (region.error !== null) {
        console.log(`[DRY-RUN] Cannot update generated region in ${filename}: ${region.error}`);
      } else if (region.existing === region.content) {
        console.log(`[DRY-RUN] Generated region already current: ${filename}`);
      } else {
        console.log(`[DRY-RUN] Would update generated region in: ${filename}`);
      }
    }
    assertAllInputSnapshotsUnchanged();
    console.log("");
    console.log("Dry run complete. No files written.");
    process.exit(0);
  }

  if (stalePaths.length > 0) {
    throw new Error(
      `Refusing generation while stale artifacts require explicit removal approval: ${stalePaths
        .map((path) => relative(PROJECT_ROOT, path))
        .join(", ")}`,
    );
  }

  // Reject known-invalid publication sets before creating directories or
  // replacing any output. The per-write checks remain necessary because this
  // preflight does not make publication a transaction against concurrent edits.
  for (const filepath of filesToGenerate.keys()) {
    assertSafeGeneratedTarget(filepath);
  }
  for (const [filepath, region] of regionsToPatch) {
    if (region.error !== null || region.content === null) {
      throw new Error(
        `Cannot update the generated region in ${relative(PROJECT_ROOT, filepath)}: ${region.error ?? "render produced no content"}`,
      );
    }
    assertInputSnapshotUnchanged(filepath, region.snapshot, region.label);
  }
  assertAllInputSnapshotsUnchanged();

  // Normal generation mode: write all files
  assertSafeGeneratedDirectory(OUTPUT_DIR);
  assertSafeGeneratedDirectory(WEB_OUTPUT_DIR);
  mkdirSync(OUTPUT_DIR, { recursive: true });
  mkdirSync(WEB_OUTPUT_DIR, { recursive: true });
  assertSafeGeneratedDirectory(OUTPUT_DIR);
  assertSafeGeneratedDirectory(WEB_OUTPUT_DIR);

  const generatedFiles: string[] = [];
  for (const [filepath, { content, mode }] of filesToGenerate) {
    writeGeneratedFileNoFollow(filepath, content, mode);
    const filename = filepath.startsWith(WEB_OUTPUT_DIR)
      ? "web/" + filepath.replace(WEB_OUTPUT_DIR + "/", "")
      : filepath.replace(OUTPUT_DIR + "/", "");
    console.log(`Generated: ${filename}`);
    generatedFiles.push(filepath);
  }
  assertAllInputSnapshotsUnchanged();

  let patchedRegions = 0;
  for (const [filepath, region] of regionsToPatch) {
    const filename = relative(PROJECT_ROOT, filepath);
    if (region.error !== null || region.content === null) {
      throw new Error(
        `Cannot update the generated region in ${filename}: ${region.error ?? "render produced no content"}`,
      );
    }
    if (region.existing === region.content) {
      console.log(`Unchanged: ${filename} (generated region already current)`);
      continue;
    }
    // Re-read before clobbering: another agent may have edited the prose
    // outside the region while this run was rendering.
    assertInputSnapshotUnchanged(filepath, region.snapshot, region.label);
    writeGeneratedFileNoFollow(filepath, region.content, region.mode);
    console.log(`Updated generated region: ${filename}`);
    patchedRegions += 1;
  }

  console.log("");
  console.log(
    `Generated ${generatedFiles.length} files (${OUTPUT_DIR} + ${WEB_OUTPUT_DIR})` +
      (patchedRegions > 0 ? ` and patched ${patchedRegions} generated region(s)` : ""),
  );
}

function isDirectInvocation(): boolean {
  const scriptArg = process.argv[1];
  if (!scriptArg) return false;
  return import.meta.url === pathToFileURL(resolve(scriptArg)).href;
}

if (isDirectInvocation()) {
  main().catch((err) => {
    console.error("Generator failed:", err);
    process.exit(1);
  });
}
