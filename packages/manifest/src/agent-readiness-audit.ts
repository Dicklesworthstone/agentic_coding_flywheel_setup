#!/usr/bin/env bun

/**
 * Safe local readiness audit for agent CLIs and CAAM account state.
 */

import { spawnSync, type SpawnSyncOptionsWithStringEncoding } from "node:child_process";
import { createHash } from "node:crypto";
import { accessSync, closeSync, constants, fstatSync, lstatSync, openSync, readdirSync, readSync, realpathSync, statSync } from "node:fs";
import { userInfo } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { inspectBinary, normalizeArchitecture, type BinaryArchitectureResult } from "./binary-architecture.js";

export type ReadinessStatus = "pass" | "warn" | "fail" | "unknown";
type CaamProvider = "claude" | "codex" | "agy" | "gemini" | "grok" | "opencode";
type AgentProvider = CaamProvider | "omp" | "pi";

export interface PathStatResult {
  kind: "missing" | "file" | "directory" | "other" | "unreadable";
  executable?: boolean;
  detail?: string;
}

export interface DirectoryEntryResult {
  name: string;
  kind: "file" | "directory" | "other";
}

export interface ReadFileResult {
  kind: "ok" | "missing" | "unreadable";
  content?: string;
  detail?: string;
}

type RegistrationReadResult = ReadFileResult | { kind: "invalid"; detail: string };

export interface ReadDirResult {
  kind: "ok" | "missing" | "unreadable";
  entries?: DirectoryEntryResult[];
  detail?: string;
}

export interface AgentReadinessFileSystem {
  loadInstallationPolicy?(context: PathContext): InstallationPolicy;
  stat(path: string): PathStatResult;
  readFile(path: string): ReadFileResult;
  readRegistration?(path: string): RegistrationReadResult;
  readLauncherHeader?(path: string): string;
  readDir(path: string): ReadDirResult;
  /** Resolve only a selected store path, never a path supplied by metadata. */
  realpath?(path: string): string | undefined;
  /** Optional for virtual filesystems; the real Linux adapter inspects ELF bytes. */
  inspectExecutable?(path: string): BinaryArchitectureResult | undefined;
  inspectGrokBinding?(path: string, context: PathContext, binDir?: string): {
    status: "pass" | "fail";
    detail: string;
  };
}

export interface CommandRunResult {
  status: number | null;
  stdout: string;
  stderr: string;
  error?: string;
}

export interface AgentReadinessCommandRunner {
  run(commandPath: string, args: string[], timeoutMs: number): CommandRunResult;
}

export interface CliCheckResult {
  status: ReadinessStatus;
  command: string;
  path?: string;
  aliases: Record<string, string | undefined>;
  version?: string;
  architecture?: BinaryArchitectureResult;
  versionProbe?: { status: "passed" | "failed"; exitCode: number | null };
  detail: string;
}

export interface ComponentResult {
  status: ReadinessStatus;
  detail: string;
  paths: string[];
}

export interface CaamProviderState {
  provider: CaamProvider;
  defaultProfile?: string;
  profileCount: number;
  vaultProfileCount: number;
  isolatedProfileCount: number;
  status: ReadinessStatus;
  detail: string;
}

export interface AgentToolReport {
  id: AgentProvider | "caam";
  displayName: string;
  status: ReadinessStatus;
  docsUrl: string;
  command: string;
  aliases: string[];
  cli: CliCheckResult;
  auth?: ComponentResult;
  config?: ComponentResult;
  caam?: {
    config: ComponentResult;
    profiles: ComponentResult;
    providers: CaamProviderState[];
  };
  nextActions: string[];
}

export interface AgentReadinessReport {
  ok: boolean;
  generatedAt: string;
  home: string;
  policyError?: string;
  installationMode?: "safe" | "vibe";
  omittedTools?: AgentToolReport["id"][];
  summary: Record<ReadinessStatus, number>;
  tools: AgentToolReport[];
  redaction: {
    secretValuesIncluded: false;
    note: string;
  };
}

export interface BuildAgentReadinessOptions {
  home: string;
  env?: Record<string, string | undefined>;
  pathEntries?: string[];
  acfsBinDir?: string;
  fileSystem?: AgentReadinessFileSystem;
  commandRunner?: AgentReadinessCommandRunner;
  collectVersions?: boolean;
  generatedAt?: string;
}

interface AuthFileCandidate {
  label: string;
  path: string;
  json: boolean;
  validateJson?: (value: unknown) => string | null;
}

interface ProviderDefinition {
  id: AgentProvider;
  displayName: string;
  command: string;
  aliases: string[];
  docsUrl: string;
  authFiles: (context: PathContext) => AuthFileCandidate[];
  configFiles: (context: PathContext) => AuthFileCandidate[];
  envCredentials: string[];
  unverifiedAuthDetail?: string;
  unverifiedConfigDetail?: string;
  nextActions: string[];
}

interface InstallationPolicy {
  mode: "safe" | "vibe";
  selectedModules?: Set<string>;
  checkpoint: boolean;
}

interface PathContext {
  home: string;
  env: Record<string, string | undefined>;
}

interface JsonProbe {
  status: ReadinessStatus;
  path: string;
  detail: string;
  exists: boolean;
}

interface ProfileInventory {
  profiles: Set<string>;
  status: ReadinessStatus;
  detail: string;
  roots: string[];
}

interface CliOptions {
  home: string;
  pathEntries?: string[];
  json: boolean;
  quiet: boolean;
  collectVersions: boolean;
}

const SCRIPT_FILE = fileURLToPath(import.meta.url);
const DEFAULT_ROOT = resolve(dirname(SCRIPT_FILE), "../../..");
const STATUS_RANK: Record<ReadinessStatus, number> = {
  pass: 0,
  warn: 1,
  unknown: 2,
  fail: 3,
};
const READINESS_MODULES = {
  claude: "agents.claude",
  codex: "agents.codex",
  agy: "agents.antigravity",
  caam: "stack.caam",
  gemini: "agents.gemini",
  opencode: "agents.opencode",
  omp: "agents.omp",
  grok: "agents.grok",
  pi: "stack.pi_agent_rust",
} as const;
const LEGACY_READINESS_TOOLS: ReadonlySet<AgentToolReport["id"]> = new Set(["claude", "codex", "agy", "caam"]);
// CAAM also manages the optional Gemini, Grok and OpenCode agents. Limit its
// profile checks to selected providers, not to the legacy default-agent roster.
const CAAM_PROVIDERS: ReadonlySet<AgentProvider> = new Set<CaamProvider>([
  "claude", "codex", "agy", "gemini", "grok", "opencode",
]);

const LEGACY_POLICY: InstallationPolicy = { mode: "vibe", checkpoint: false };
const MAX_READINESS_FILE_BYTES = 4 * 1024 * 1024;
const MAX_LAUNCHER_HEADER_BYTES = 4096;
const UNSUPPORTED_BUN_PROBE_RUNTIME = "ACFS_READINESS_UNSUPPORTED_BUN_PROBE_RUNTIME";
const BUN_PROBE_REQUIREMENT = "Readiness command probes require Bun 1.4 or newer; upgrade Bun and rerun the audit.";

class UnsafeReadinessFile extends Error {}

/** Read one bounded snapshot without opening a FIFO/device as a blocking stream. */
function readBoundedRegularFile(path: string, limit: number, complete: boolean, noFollow = false): string {
  // Shared profiles may use ordinary symlinks. Validate the opened descriptor,
  // rather than trusting a separate path stat that can race a replacement.
  const fd = openSync(path, constants.O_RDONLY | constants.O_NONBLOCK | (noFollow ? constants.O_NOFOLLOW : 0));
  try {
    const before = fstatSync(fd);
    if (!before.isFile()) throw new UnsafeReadinessFile("expected a regular file");
    if (complete && before.size > limit) {
      throw new UnsafeReadinessFile(`file exceeds the ${limit}-byte readiness limit`);
    }
    // One extra byte detects growth without an unbounded read or allocation.
    // Launcher inspection intentionally reads only a prefix of large files.
    const bytes = Buffer.alloc(Math.min(before.size, limit) + (complete ? 1 : 0));
    let count = 0;
    while (count < bytes.length) {
      const read = readSync(fd, bytes, count, bytes.length - count, count);
      if (read === 0) break;
      count += read;
    }
    if (complete && count > limit) {
      throw new UnsafeReadinessFile(`file exceeds the ${limit}-byte readiness limit`);
    }
    const after = fstatSync(fd);
    if (before.size !== after.size || before.mtimeMs !== after.mtimeMs || before.ctimeMs !== after.ctimeMs
        || (complete && count !== after.size)) {
      throw new UnsafeReadinessFile("file changed during inspection; retry the readiness audit");
    }
    return bytes.toString("utf8", 0, count);
  } finally {
    closeSync(fd);
  }
}

function directoryEntryKind(entry: {
  isDirectory(): boolean;
  isFile(): boolean;
}): DirectoryEntryResult["kind"] {
  if (entry.isDirectory()) {
    return "directory";
  }
  if (entry.isFile()) {
    return "file";
  }
  return "other";
}

class ForeignAuditHome extends Error {}
class InvalidClaudeConfigDirectory extends Error {}

class NodeReadinessFileSystem implements AgentReadinessFileSystem {
  loadInstallationPolicy(context: PathContext): InstallationPolicy {
    // --home changes lookup paths, never process credentials. The public
    // dispatcher drops root to TARGET_USER first. Do not execute another
    // account's binaries or preference launcher with our privileges.
    const account = userInfo();
    if (account.uid !== -1 && statSync(context.home).uid !== account.uid) throw new ForeignAuditHome();

    // ACFS_HOME can point at a standalone copy of the runtime. Prefer the
    // audited account's own checkpoint, matching doctor and update.
    const canonical = join(context.home, ".acfs", "state.json");
    let checkpoint = context.env.ACFS_STATE_FILE;
    if (!checkpoint) {
      const candidates = unique([
        canonical,
        context.env.ACFS_HOME && join(context.env.ACFS_HOME, "state.json"),
        context.env.ACFS_SYSTEM_STATE_FILE || "/var/lib/acfs/state.json",
      ]);
      checkpoint = candidates.find((candidate) => {
        try {
          return Boolean(lstatSync(candidate)); // include dangling links for validation
        } catch (error) {
          if (errorCode(error) === "ENOENT") return false;
          throw error;
        }
      });
      if (!checkpoint) {
        return context.env.ACFS_HOME && join(context.env.ACFS_HOME, "state.json") !== canonical
          ? { mode: "safe", checkpoint: false } : LEGACY_POLICY;
      }
    }
    if (!isAbsolute(checkpoint)) throw new Error("Invalid checkpoint path");

    // Use the installed parser and catalog so diagnostics and repairs enforce
    // identical ownership, schema, and module-ID rules. Never source the state.
    const script = [
      'source "$1/scripts/lib/state.sh" --selection-only >/dev/null || exit 1',
      'state_load_module_selection "$2" "$3" "$4" "${@:5}" || exit 1',
      'state_validate_module_selection_catalog_file "$1/scripts/generated/manifest_index.sh" || exit 1',
      'printf "%s\n" "$ACFS_STATE_SELECTION_MODE" "$ACFS_STATE_INSTALL_MODE" "${ACFS_STATE_SELECTED_MODULES[@]}"',
    ].join("\n");
    const result = spawnSync("/bin/bash", [
      "-c", script, "acfs-readiness-policy", DEFAULT_ROOT, checkpoint, context.home,
      account.username, ...(checkpoint === canonical ? ["allow-legacy-identity"] : []),
    ], {
      encoding: "utf8", env: { HOME: context.home, PATH: "/usr/bin:/bin" },
      timeout: 4000, killSignal: "SIGKILL", stdio: ["ignore", "pipe", "pipe"],
    });
    const [selection, mode, ...ids] = (result.stdout ?? "").trimEnd().split("\n");
    if (result.status !== 0 || result.error || !["legacy", "scoped"].includes(selection ?? "")
        || (mode !== "safe" && mode !== "vibe")) throw new Error("Invalid checkpoint");
    // Existing checkpoints must carry the same explicit mode required by
    // managed launchers. Only an absent checkpoint retains legacy behavior.
    return { mode, checkpoint: true,
      ...(selection === "scoped" ? { selectedModules: new Set(ids) } : {}) };
  }

  inspectExecutable(path: string): BinaryArchitectureResult | undefined {
    const target = process.platform === "linux" ? normalizeArchitecture(process.arch) : undefined;
    return target ? inspectBinary(path, { target, checkHostInterpreter: true }) : undefined;
  }

  inspectGrokBinding(path: string, context: PathContext, binDir?: string): { status: "pass" | "fail"; detail: string } {
    const failure = { status: "fail" as const,
      detail: "Grok command ownership could not be verified; resolve Cursor switch or command conflicts before running Grok" };
    try {
      // Use the same side-effect-free ownership check as installation and
      // update. Do not execute a foreign `grok` (for example Cursor's command)
      // just because it is executable and answers --version.
      const security = readBoundedRegularFile(join(DEFAULT_ROOT, "scripts/lib/security.sh"), MAX_READINESS_FILE_BYTES, true);
      const begin = security.indexOf("# BEGIN ACFS GROK COMMAND HELPERS\n");
      const end = security.indexOf("# END ACFS GROK COMMAND HELPERS", begin);
      if (begin < 0 || end < begin) return failure;
      const script = security.slice(begin, end) + [
        'ACFS_BIN_DIR="$2"',
        'PATH="${1%/*}:/usr/bin:/bin"',
        'acfs_grok_check ready >/dev/null 2>&1 || exit 1',
        'resolved="$(command -v grok)" || exit 1',
        '[[ "$resolved" -ef "$1" ]]',
      ].join("\n");
      const result = spawnSync("/bin/bash", [
        "--noprofile", "--norc", "-p", "-c", script, "acfs-readiness-grok", path,
        binDir ?? context.env.ACFS_BIN_DIR ?? join(context.home, ".local/bin"),
      ], {
        encoding: "utf8", timeout: 4000, killSignal: "SIGKILL", maxBuffer: 1024 * 1024,
        stdio: ["ignore", "pipe", "pipe"], env: {
          HOME: context.home, PATH: "/usr/bin:/bin",
          ...(context.env.CURSOR_CONFIG_DIR ? { CURSOR_CONFIG_DIR: context.env.CURSOR_CONFIG_DIR } : {}),
          ...(context.env.XDG_CONFIG_HOME ? { XDG_CONFIG_HOME: context.env.XDG_CONFIG_HOME } : {}),
        },
      });
      return result.status === 0 && !result.error
        ? { status: "pass", detail: "Grok command is bound to its installed payload" } : failure;
    } catch {
      return failure;
    }
  }

  stat(path: string): PathStatResult {
    try {
      const stat = statSync(path);
      let kind: PathStatResult["kind"] = "other";
      if (stat.isFile()) {
        kind = "file";
      } else if (stat.isDirectory()) {
        kind = "directory";
      }
      let executable = false;
      if (kind === "file") {
        try {
          accessSync(path, constants.X_OK);
          executable = true;
        } catch {
          executable = false;
        }
      }
      return { kind, executable };
    } catch (error) {
      return errorCode(error) === "ENOENT"
        ? { kind: "missing" }
        : { kind: "unreadable", detail: errorMessage(error) };
    }
  }

  readLauncherHeader(path: string): string {
    // The private capability declarations are in the launcher's header. The
    // path may instead be a large native binary or an unrelated wrapper.
    return readBoundedRegularFile(path, MAX_LAUNCHER_HEADER_BYTES, false);
  }

  readFile(path: string): ReadFileResult {
    try {
      return { kind: "ok", content: readBoundedRegularFile(path, MAX_READINESS_FILE_BYTES, true) };
    } catch (error) {
      return errorCode(error) === "ENOENT"
        ? { kind: "missing" }
        : { kind: "unreadable", detail: error instanceof UnsafeReadinessFile
          ? error.message : "file could not be read safely" };
    }
  }

  readRegistration(path: string): RegistrationReadResult {
    try {
      // CAAM permits a linked store root but requires the provider/account
      // directories and profile.json itself to be direct entries. Generic
      // credential reads intentionally keep their ordinary symlink support.
      const paths = [dirname(dirname(path)), dirname(path), path];
      const before = paths.map((entry) => lstatSync(entry));
      if (before.some((entry, index) => index === 2 ? !entry.isFile() : !entry.isDirectory())) {
        return { kind: "invalid", detail: "registration must use direct directories and a regular metadata file" };
      }
      const content = readBoundedRegularFile(path, MAX_READINESS_FILE_BYTES, true, true);
      const after = paths.map((entry) => lstatSync(entry));
      if (before.some((entry, index) => {
        const current = after[index]!;
        return entry.dev !== current.dev || entry.ino !== current.ino || entry.mode !== current.mode
          || (index === 2 && (entry.size !== current.size || entry.mtimeMs !== current.mtimeMs || entry.ctimeMs !== current.ctimeMs));
      })) {
        return { kind: "invalid", detail: "registration changed while it was being inspected" };
      }
      return { kind: "ok", content };
    } catch (error) {
      if (errorCode(error) === "ENOENT") return { kind: "missing" };
      if (error instanceof UnsafeReadinessFile || ["ELOOP", "ENOTDIR"].includes(errorCode(error) ?? "")) {
        return { kind: "invalid", detail: "registration could not be read as a stable regular file" };
      }
      return { kind: "unreadable", detail: "registration could not be read safely" };
    }
  }

  readDir(path: string): ReadDirResult {
    try {
      const entries = readdirSync(path, { withFileTypes: true }).map((entry) => ({
        name: entry.name,
        kind: directoryEntryKind(entry),
      }));
      return { kind: "ok", entries };
    } catch (error) {
      return errorCode(error) === "ENOENT"
        ? { kind: "missing" }
        : { kind: "unreadable", detail: errorMessage(error) };
    }
  }

  realpath(path: string): string | undefined {
    try {
      return realpathSync(path);
    } catch {
      return undefined;
    }
  }
}

class SpawnCommandRunner implements AgentReadinessCommandRunner {
  constructor(private readonly env: Record<string, string | undefined>) {}

  run(commandPath: string, args: string[], timeoutMs: number): CommandRunResult {
    // Killing the immediate CLI on timeout does not stop wrapper children.
    // A separate session lets cleanup address only this probe's process group.
    const isolatedProcessGroup = process.platform !== "win32";
    // Bun 1.4 is a conservative supported floor, not the first fixed release.
    // Older Bun may ignore detached: do not launch a provider without isolation.
    const bunVersion = process.versions.bun;
    const bunRelease = bunVersion?.match(/^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/);
    if (isolatedProcessGroup && bunVersion !== undefined && (!bunRelease
        || Number(bunRelease[1]) < 1
        || (Number(bunRelease[1]) === 1 && Number(bunRelease[2]) < 4)
        || (Number(bunRelease[1]) === 1 && Number(bunRelease[2]) === 4
          && Number(bunRelease[3]) === 0 && bunRelease[4] !== undefined))) {
      return { status: null, stdout: "", stderr: "", error: UNSUPPORTED_BUN_PROBE_RUNTIME };
    }
    // Node's declarations omit detached for spawnSync; the runtime supports it.
    const options: SpawnSyncOptionsWithStringEncoding & { detached: boolean } = {
      encoding: "utf8",
      timeout: timeoutMs,
      killSignal: "SIGKILL",
      stdio: ["ignore", "pipe", "pipe"],
      maxBuffer: 1024 * 1024,
      env: this.env,
      detached: isolatedProcessGroup,
    };
    const result = spawnSync(commandPath, args, options);
    let error = result.error?.message;
    if (isolatedProcessGroup && result.pid > 0) {
      try {
        // Do this after every outcome, including a successful parent exit:
        // background children can close the pipes and continue running.
        process.kill(-result.pid, "SIGKILL");
        error ??= "Readiness probe left descendant processes running";
      } catch (cleanupError) {
        if (errorCode(cleanupError) !== "ESRCH") {
          error ??= "Readiness probe process group could not be stopped";
        }
      }
    }
    return {
      status: result.status,
      stdout: result.stdout ?? "",
      stderr: result.stderr ?? "",
      error,
    };
  }
}

function errorCode(error: unknown): string | undefined {
  return typeof error === "object" && error !== null && "code" in error
    ? String((error as { code?: unknown }).code)
    : undefined;
}

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

function statusMax(statuses: ReadinessStatus[]): ReadinessStatus {
  return statuses.reduce<ReadinessStatus>(
    (max, status) => (STATUS_RANK[status] > STATUS_RANK[max] ? status : max),
    "pass",
  );
}

function statusRank(status: ReadinessStatus): number {
  return STATUS_RANK[status];
}

function isStatus(status: ReadinessStatus, expected: ReadinessStatus): boolean {
  return statusRank(status) - statusRank(expected) === 0;
}

function unique(values: Array<string | undefined>): string[] {
  const seen = new Set<string>();
  const result: string[] = [];
  for (const value of values) {
    if (!value) continue;
    if (seen.has(value)) continue;
    seen.add(value);
    result.push(value);
  }
  return result;
}

function redactPath(path: string, home: string): string {
  const normalizedHome = resolve(home);
  const normalizedPath = resolve(path);
  if (normalizedPath === normalizedHome) return "$HOME";
  if (normalizedPath.startsWith(`${normalizedHome}/`)) {
    return `$HOME/${normalizedPath.slice(normalizedHome.length + 1)}`;
  }
  return normalizedPath;
}

function pathContext(home: string, env: Record<string, string | undefined>): PathContext {
  return { home: resolve(home), env };
}

function xdgConfigHome(context: PathContext): string {
  return context.env.XDG_CONFIG_HOME
    ? resolve(context.env.XDG_CONFIG_HOME)
    : join(context.home, ".config");
}

function xdgDataHome(context: PathContext): string {
  return context.env.XDG_DATA_HOME
    ? resolve(context.env.XDG_DATA_HOME)
    : join(context.home, ".local", "share");
}

function codexHome(context: PathContext): string {
  return context.env.CODEX_HOME ? resolve(context.env.CODEX_HOME) : join(context.home, ".codex");
}

function resolveClaudeConfigDirectory(context: PathContext): string | undefined {
  const selected = context.env.CLAUDE_CONFIG_DIR;
  if (!selected) return undefined;
  if (/[\u0000-\u001f\u007f]/.test(selected)) throw new InvalidClaudeConfigDirectory();
  // Match the same-account profile handling in doctor/doctor-fix. Resolve
  // relative selectors before any probe, and give the CLI the same directory
  // that file inspection uses. Never interpolate a selector into shell code.
  const path = selected === "~" ? context.home
    : selected.startsWith("~/") ? resolve(context.home, selected.slice(2)) : resolve(selected);
  if (dirname(path) === path) throw new InvalidClaudeConfigDirectory();
  return path;
}

function credentialEnvPresent(env: Record<string, string | undefined>, names: string[]): string[] {
  return names.filter((name) => Boolean(env[name]?.trim()));
}

const ANTIGRAVITY_EXPECTED_SETTINGS: Record<string, string | boolean> = {
  model: "Gemini 4 Neon (XHigh)",
  toolPermission: "always-proceed",
  artifactReviewPolicy: "always-proceed",
  enableTelemetry: false,
  enableTerminalSandbox: false,
  allowNonWorkspaceAccess: true,
  notifications: false,
  showTips: false,
  showFeedbackSurvey: false,
  useG1Credits: false,
  verbosity: "high",
  runningLightSpeed: "medium",
  colorScheme: "terminal",
  editor: "auto",
  altScreenMode: "never",
};

function isJsonObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function validateAntigravitySettings(
  value: unknown,
  expectedSettings: Record<string, unknown> = ANTIGRAVITY_EXPECTED_SETTINGS,
): string | null {
  if (!isJsonObject(value)) {
    return "settings root must be a JSON object";
  }

  for (const [key, expected] of Object.entries(expectedSettings)) {
    if (value[key] !== expected) {
      return `settings do not match the configured ACFS ${key}`;
    }
  }

  return null;
}

function providerDefinitions(): ProviderDefinition[] {
  return [
    {
      id: "claude",
      displayName: "Claude Code",
      command: "claude",
      aliases: ["cc"],
      docsUrl: "https://code.claude.com/docs/en/authentication",
      authFiles: (context) => {
        const profile = context.env.CLAUDE_CONFIG_DIR;
        // An explicit profile owns both OAuth and API-key artifacts. A
        // dormant default account must neither attest to it nor block it.
        return [
          {
            label: "Claude OAuth credentials",
            path: join(profile || join(context.home, ".claude"), ".credentials.json"),
            json: true,
          },
          { label: "Claude Code auth file",
            path: join(profile || join(xdgConfigHome(context), "claude-code"), "auth.json"), json: true },
        ];
      },
      configFiles: (context) => context.env.CLAUDE_CONFIG_DIR ? [
        {
          label: "Claude session state",
          path: join(context.env.CLAUDE_CONFIG_DIR, ".claude.json"),
          json: true,
        },
        {
          label: "Claude user settings",
          path: join(context.env.CLAUDE_CONFIG_DIR, "settings.json"),
          json: true,
        },
      ] : [
        { label: "Claude session state", path: join(context.home, ".claude.json"), json: true },
        {
          label: "Claude user settings",
          path: join(context.home, ".claude", "settings.json"),
          json: true,
        },
        {
          label: "Claude config settings",
          path: join(xdgConfigHome(context), "claude", "settings.json"),
          json: true,
        },
        {
          label: "Claude Code config settings",
          path: join(xdgConfigHome(context), "claude-code", "settings.json"),
          json: true,
        },
      ],
      envCredentials: ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN"],
      nextActions: [
        "Run `claude` and complete browser sign-in; use `/login` inside Claude Code to switch accounts.",
        "For headless environments, run `claude setup-token` and set `CLAUDE_CODE_OAUTH_TOKEN`.",
      ],
    },
    {
      id: "codex",
      displayName: "Codex CLI",
      command: "codex",
      aliases: ["cod"],
      docsUrl: "https://developers.openai.com/codex/cli",
      authFiles: (context) => [
        { label: "Codex auth file", path: join(codexHome(context), "auth.json"), json: true },
      ],
      configFiles: () => [], // User settings are TOML, inspected by evaluateCodexConfig.
      envCredentials: ["OPENAI_API_KEY"],
      nextActions: [
        "Run `codex` and complete the first-run sign-in prompt with a ChatGPT account or API key.",
        "Upgrade with `bun install -g @openai/codex@latest` if the installed CLI is stale.",
      ],
    },
    {
      id: "agy",
      displayName: "Antigravity CLI",
      command: "agy",
      aliases: ["agy-locked", "gmi"],
      docsUrl: "https://github.com/google-antigravity/antigravity-cli",
      authFiles: (context) => {
        const antigravityHome = context.env.ANTIGRAVITY_HOME
          ? resolve(context.env.ANTIGRAVITY_HOME)
          : join(context.home, ".gemini", "antigravity-cli");
        return [
          {
            label: "Antigravity OAuth token",
            path: join(antigravityHome, "antigravity-oauth-token"),
            json: false,
          },
        ];
      },
      configFiles: (context) => {
        const antigravityHome = context.env.ANTIGRAVITY_HOME
          ? resolve(context.env.ANTIGRAVITY_HOME)
          : join(context.home, ".gemini", "antigravity-cli");
        return [
          {
            label: "Antigravity settings",
            path: join(antigravityHome, "settings.json"),
            json: true,
            validateJson: validateAntigravitySettings,
          },
        ];
      },
      envCredentials: [],
      nextActions: [
        "Run `agy-locked --acfs-prime-settings` to restore ACFS-pinned settings and the DCG hook.",
        "Run `agy` and complete Google authentication.",
        "Use the Google account tied to eligible Gemini access for Antigravity.",
      ],
    },
    {
      id: "gemini",
      displayName: "Gemini CLI",
      command: "gemini",
      aliases: [],
      docsUrl: "https://github.com/google-gemini/gemini-cli",
      authFiles: (context) => [{
        label: "Gemini OAuth credentials",
        path: join(resolve(context.env.GEMINI_CLI_HOME || context.home), ".gemini", "oauth_creds.json"), json: true,
      }],
      configFiles: (context) => [{
        label: "Gemini settings",
        path: join(resolve(context.env.GEMINI_CLI_HOME || context.home), ".gemini", "settings.json"), json: true,
      }],
      envCredentials: ["GEMINI_API_KEY", "GOOGLE_API_KEY"],
      nextActions: ["Run `gemini` and complete authentication for this explicitly selected legacy agent."],
    },
    {
      id: "opencode",
      displayName: "OpenCode",
      command: "opencode",
      aliases: [],
      docsUrl: "https://opencode.ai/docs/cli/providers/",
      authFiles: () => [],
      configFiles: () => [],
      envCredentials: [],
      // Current OpenCode stores accounts in SQLite, potentially on a remote
      // server. The presence of an old auth.json cannot prove active auth.
      unverifiedAuthDetail: "OpenCode provider authentication is unverified; its account database and active provider were not inspected",
      unverifiedConfigDetail: "OpenCode server, project and model configuration were not inspected",
      nextActions: ["Run `opencode auth list` to inspect active accounts; use `opencode auth login` when needed."],
    },
    {
      id: "omp",
      displayName: "oh-my-pi",
      command: "omp",
      aliases: [],
      docsUrl: "https://omp.sh",
      authFiles: () => [],
      configFiles: () => [],
      envCredentials: [],
      // A local database or auth broker may provide credentials for multiple
      // providers. Do not claim the chosen model is ready from file presence.
      unverifiedAuthDetail: "oh-my-pi provider authentication is unverified; its credential store or auth broker was not inspected",
      unverifiedConfigDetail: "oh-my-pi profile and model configuration were not inspected",
      nextActions: ["Use `omp` to select and authenticate the intended provider; broker setups can use `omp auth-broker login <provider>`."],
    },
    {
      id: "grok",
      displayName: "Grok CLI",
      command: "grok",
      aliases: [],
      docsUrl: "https://docs.x.ai/build/overview",
      authFiles: () => [],
      configFiles: () => [],
      envCredentials: ["GROK_DEPLOYMENT_KEY", "XAI_API_KEY"],
      unverifiedAuthDetail: "Grok session authentication is unverified; cached sign-in and external credential providers were not inspected",
      unverifiedConfigDetail: "Grok model configuration and authentication requirements were not inspected",
      nextActions: ["Run `grok login` to authenticate, or `grok login --device-auth` on a headless server."],
    },
    {
      id: "pi",
      displayName: "Pi Agent (Rust)",
      command: "pi",
      aliases: [],
      docsUrl: "https://github.com/Dicklesworthstone/pi_agent_rust",
      authFiles: () => [],
      configFiles: () => [],
      envCredentials: [],
      // Pi can use local models without credentials or resolve credentials
      // through commands. Neither file presence nor an arbitrary provider key
      // establishes access to the selected model; keep this audit passive.
      unverifiedAuthDetail: "Pi provider authentication is unverified; its active provider and credential sources were not inspected, and local models may need no credentials",
      unverifiedConfigDetail: "Pi provider, model and project configuration were not inspected",
      nextActions: ["Run `pi` to select the intended provider and model; use `/login` inside Pi when that provider requires authentication."],
    },
  ];
}

function executableSearchDirs(home: string, options: BuildAgentReadinessOptions): string[] {
  return unique([...managedExecutableDirs(home, options), ...pathSearchDirs(options)]).map(
    resolveLookupRoot,
  );
}

function managedExecutableDirs(home: string, options: BuildAgentReadinessOptions): string[] {
  const env = options.env ?? process.env;
  return unique([
    options.acfsBinDir,
    env.ACFS_BIN_DIR,
    join(home, ".local", "bin"),
    join(home, ".bun", "bin"),
    join(home, ".cargo", "bin"),
  ]);
}

function pathSearchDirs(options: BuildAgentReadinessOptions): string[] {
  const env = options.env ?? process.env;
  return options.pathEntries ?? (env.PATH ?? "").split(":").filter(Boolean);
}

function resolveLookupRoot(path: string): string {
  return resolve(path);
}

function findExecutable(
  command: string,
  aliases: string[],
  options: BuildAgentReadinessOptions,
  fs: AgentReadinessFileSystem,
): CliCheckResult {
  const dirs = executableSearchDirs(options.home, options);
  const aliasDirs = managedExecutableDirs(options.home, options).map(resolveLookupRoot);
  const aliasesFound: Record<string, string | undefined> = {};
  let commandPath: string | undefined;

  for (const candidate of [command, ...aliases]) {
    const searchDirs = candidate === command ? dirs : aliasDirs;
    for (const dir of searchDirs) {
      const path = join(dir, candidate);
      const stat = fs.stat(path);
      if (stat.kind === "file" && stat.executable) {
        if (candidate === command && !commandPath) {
          commandPath = path;
        } else if (candidate !== command && !aliasesFound[candidate]) {
          aliasesFound[candidate] = path;
        }
        break;
      }
    }
  }

  if (!commandPath) {
    return {
      status: "fail",
      command,
      aliases: aliasesFound,
      detail: `${command} was not found in ACFS or PATH bin directories`,
    };
  }

  const architecture = fs.inspectExecutable?.(commandPath);
  const architectureBlocked = architecture && ["incompatible", "missing", "unreadable"].includes(architecture.status);
  return {
    status: architectureBlocked ? "fail" : architecture?.status === "unknown" ? "warn" : "pass",
    command,
    path: commandPath,
    aliases: aliasesFound,
    ...(architecture ? { architecture } : {}),
    detail: `${command} found at ${commandPath}`
      + (architecture ? `; ${architecture.code}: ${architecture.detail}` : ""),
  };
}

function attachVersion(
  cli: CliCheckResult,
  runner: AgentReadinessCommandRunner,
  collectVersions: boolean,
): CliCheckResult {
  // Incompatibility remains a hard failure even with --no-version. Never
  // execute a candidate already rejected by the byte-level inspection.
  if (!collectVersions || !cli.path || cli.status === "fail") return cli;
  let result: CommandRunResult;
  try {
    result = runner.run(cli.path, ["--version"], 4000);
  } catch {
    return { ...cli, status: "fail", versionProbe: { status: "failed", exitCode: null },
      detail: `${cli.detail}; version probe failed before completion (raw error withheld)` };
  }
  if (result.error === UNSUPPORTED_BUN_PROBE_RUNTIME) {
    return { ...cli, status: "fail", versionProbe: { status: "failed", exitCode: null },
      detail: BUN_PROBE_REQUIREMENT };
  }
  if (result.status === 0 && !result.error) {
    const version = firstOutputLine(result.stdout || result.stderr);
    return {
      ...cli,
      status: version ? cli.status : statusMax([cli.status, "warn"]),
      version,
      versionProbe: { status: "passed", exitCode: 0 },
      detail: version
        ? `${cli.detail}; version: ${version}`
        : `${cli.detail}; version command returned no output`,
    };
  }
  return {
    ...cli,
    status: "fail",
    versionProbe: { status: "failed", exitCode: result.status },
    detail: `${cli.detail}; version probe failed (${result.status === null ? "no exit status" : `exit ${result.status}`}; raw output/error withheld)`,
  };
}

function firstOutputLine(output: string): string | undefined {
  const line = output
    .split(/\r?\n/)
    .map((part) => part.trim())
    .find(Boolean);
  return line ? line.slice(0, 160) : undefined;
}

function parseJsonProbe(
  candidate: AuthFileCandidate,
  fs: AgentReadinessFileSystem,
  home: string,
): JsonProbe {
  const read = fs.readFile(candidate.path);
  if (read.kind === "missing") {
    return {
      status: "warn",
      path: candidate.path,
      detail: `${candidate.label} is missing at ${redactPath(candidate.path, home)}`,
      exists: false,
    };
  }
  if (read.kind === "unreadable") {
    return {
      status: "unknown",
      path: candidate.path,
      detail: `${candidate.label} could not be read at ${redactPath(candidate.path, home)}: ${read.detail ?? "permission denied"}`,
      exists: true,
    };
  }
  if (candidate.json) {
    let parsed: unknown;
    try {
      parsed = JSON.parse(read.content ?? "");
    } catch {
      // Never include the parser's message: for auth files it can quote the
      // offending token ("Unexpected identifier \"sk\"..."), which would put a
      // credential fragment into the audit output.
      return {
        status: "fail",
        path: candidate.path,
        detail: `${candidate.label} is malformed JSON at ${redactPath(candidate.path, home)} (parser message withheld for an auth file)`,
        exists: true,
      };
    }
    // Every provider auth/config document inspected here is an object. JSON
    // syntax alone also accepts null, arrays and scalars, which cannot carry
    // the settings or credentials the corresponding CLI expects.
    const validationError = !isJsonObject(parsed)
      ? "root must be a JSON object"
      : candidate.validateJson?.(parsed);
    if (validationError) {
      return {
        status: "fail",
        path: candidate.path,
        detail: `${candidate.label} failed validation at ${redactPath(candidate.path, home)}: ${validationError}`,
        exists: true,
      };
    }
  } else if (!(read.content ?? "").trim()) {
    return {
      status: "warn",
      path: candidate.path,
      detail: `${candidate.label} is empty at ${redactPath(candidate.path, home)}`,
      exists: true,
    };
  }
  return {
    status: "pass",
    path: candidate.path,
    detail: `${candidate.label} is present and parseable at ${redactPath(candidate.path, home)}`,
    exists: true,
  };
}

function evaluateAuth(
  definition: ProviderDefinition,
  context: PathContext,
  fs: AgentReadinessFileSystem,
): ComponentResult {
  const envCreds = credentialEnvPresent(context.env, definition.envCredentials);
  const probes = definition
    .authFiles(context)
    .map((candidate) => parseJsonProbe(candidate, fs, context.home));
  const presentProbe = probes.find((probe) => isStatus(probe.status, "pass"));
  const failedProbe = probes.find((probe) => isStatus(probe.status, "fail"));
  const unreadableProbe = probes.find((probe) => isStatus(probe.status, "unknown"));
  const paths = probes.map((probe) => probe.path);

  if (failedProbe) {
    return {
      status: "fail",
      detail: failedProbe.detail,
      paths,
    };
  }
  if (envCreds.length > 0) {
    return {
      status: "pass",
      detail: `credential environment variable is set (${envCreds.join(", ")}); value not inspected`,
      paths,
    };
  }
  if (presentProbe) {
    return {
      status: "pass",
      detail: presentProbe.detail,
      paths,
    };
  }
  if (unreadableProbe) {
    return {
      status: "unknown",
      detail: unreadableProbe.detail,
      paths,
    };
  }
  if (definition.unverifiedAuthDetail) {
    return { status: "unknown", detail: definition.unverifiedAuthDetail, paths };
  }
  return {
    status: "warn",
    detail: `no ${definition.displayName} auth artifact was found`,
    paths,
  };
}

// Parse the bounded snapshot as data only. A Codex command could also load
// project configuration or start MCP servers. Never echo TOML diagnostics,
// which can include the source line and credentials from a server's env.
function evaluateCodexConfig(context: PathContext, fs: AgentReadinessFileSystem): ComponentResult {
  const path = join(codexHome(context), "config.toml");
  const paths = [path];
  const label = `Codex user configuration at ${redactPath(path, context.home)}`;
  const file = fs.readFile(path);
  if (file.kind === "missing") return { status: "pass", detail: `${label} is optional and absent`, paths };
  if (file.kind !== "ok" || file.content === undefined) {
    return { status: "unknown", detail: `${label} could not be read safely`, paths };
  }
  // The installed CLI runs under Bun. Other embedders may lack its parser.
  const parser = (globalThis as { Bun?: { TOML?: { parse(source: string): unknown } } }).Bun?.TOML;
  if (!parser?.parse) return { status: "unknown", detail: "TOML inspection requires Bun", paths };
  try {
    parser.parse(file.content);
  } catch {
    return { status: "fail", detail: `${label} is malformed TOML (parser message withheld)`, paths };
  }
  return { status: "pass", detail: `${label} is parseable TOML`, paths };
}

function evaluateConfig(
  definition: ProviderDefinition,
  context: PathContext,
  fs: AgentReadinessFileSystem,
): ComponentResult {
  if (definition.unverifiedConfigDetail) {
    return { status: "unknown", detail: definition.unverifiedConfigDetail, paths: [] };
  }
  const probes = definition
    .configFiles(context)
    .map((candidate) => parseJsonProbe(candidate, fs, context.home));
  const failedProbe = probes.find((probe) => isStatus(probe.status, "fail"));
  const unreadableProbe = probes.find((probe) => isStatus(probe.status, "unknown"));
  const presentCount = probes.filter(
    (probe) => probe.exists && isStatus(probe.status, "pass"),
  ).length;

  if (failedProbe) {
    return {
      status: "fail",
      detail: failedProbe.detail,
      paths: probes.map((probe) => probe.path),
    };
  }
  if (unreadableProbe) {
    return {
      status: "unknown",
      detail: unreadableProbe.detail,
      paths: probes.map((probe) => probe.path),
    };
  }
  return {
    status: "pass",
    detail:
      presentCount > 0
        ? `${presentCount} config/auth JSON file(s) are parseable`
        : "no malformed JSON config files detected",
    paths: probes.map((probe) => probe.path),
  };
}

function launcherHeader(path: string, fs: AgentReadinessFileSystem): string {
  try {
    return fs.readLauncherHeader ? fs.readLauncherHeader(path) : fs.readFile(path).content ?? "";
  } catch {
    return "";
  }
}

// The installer ships the writer with this audit and copies it under three
// names. Comparing the launchers only to one another lets equally stale
// copies certify their own unsafe settings or mutate them during a probe.
function antigravityBindingError(cli: CliCheckResult, fs: AgentReadinessFileSystem): string | undefined {
  const locked = cli.aliases["agy-locked"];
  const expected = fs.readFile(join(DEFAULT_ROOT, "scripts/lib/agy_locked.py"));
  if (!locked || expected.kind !== "ok" || !expected.content?.startsWith("#!") || expected.content.includes("\uFFFD")) {
    return "Cannot verify the installed agy-locked launcher; run acfs update --agents-only";
  }
  for (const [name, path] of [["agy-locked", locked], ["agy", cli.path], ["gmi", cli.aliases.gmi]] as const) {
    if (!path) continue;
    const actual = fs.readFile(path);
    if (actual.kind !== "ok" || actual.content !== expected.content) {
      return `The ${name} command does not match the ACFS runtime's agy-locked launcher; run acfs update --agents-only`;
    }
  }
  return undefined;
}

function evaluateProvider(
  definition: ProviderDefinition,
  context: PathContext,
  options: BuildAgentReadinessOptions,
  fs: AgentReadinessFileSystem,
  runner: AgentReadinessCommandRunner,
  policy: InstallationPolicy,
): AgentToolReport {
  let found = findExecutable(definition.command, definition.aliases, options, fs);
  if (definition.id === "grok" && found.path && found.status !== "fail") {
    const binding = fs.inspectGrokBinding?.(found.path, context, options.acfsBinDir);
    found = { ...found,
      status: binding?.status === "pass" ? found.status : "fail",
      detail: `${found.detail}; ${binding?.detail ?? "Grok command ownership could not be verified"}`,
    };
  }
  const bindingError = definition.id === "agy" && policy.checkpoint && (found.path || found.aliases["agy-locked"])
    ? antigravityBindingError(found, fs) : undefined;
  if (bindingError) found = { ...found, status: "fail", detail: bindingError };
  let cli = found;
  if (options.collectVersions !== false && found.path && found.status !== "fail") {
    const inspectLauncher = definition.id === "agy" && (found.architecture?.format === "script"
      || (!found.architecture && fs.readLauncherHeader));
    const header = inspectLauncher ? launcherHeader(found.path, fs) : undefined;
    if (header !== undefined && (!header || header.startsWith("#!"))
        && !/^READ_ONLY_VERSION_FLAG\s*=\s*(["'])--version\1\s*$/m.test(header)) {
      cli = { ...found, status: "fail", detail: "Antigravity launcher cannot probe its version read-only; run acfs update --agents-only" };
    } else {
      cli = attachVersion(found, runner, true);
    }
  }
  const auth = evaluateAuth(definition, context, fs);
  let config: ComponentResult;
  if (bindingError) {
    config = { status: "fail", detail: bindingError, paths: [] };
  } else if (definition.id === "agy") {
    config = evaluateAntigravityConfig(definition, context, fs, cli, runner, policy);
  } else if (definition.id === "codex") {
    config = evaluateCodexConfig(context, fs);
  } else {
    config = evaluateConfig(definition, context, fs);
  }
  const status = statusMax([cli.status, auth.status, config.status]);
  const runtimeUpgradeRequired = cli.detail === BUN_PROBE_REQUIREMENT || config.detail === BUN_PROBE_REQUIREMENT;
  const actions = definition.id === "codex" && config.status === "fail"
    ? ["Correct the TOML syntax in the active Codex config.toml, then rerun acfs agent-readiness."]
    : definition.nextActions;
  const nextActions = runtimeUpgradeRequired ? [BUN_PROBE_REQUIREMENT] : cli.status === "fail"
    ? [`Repair/reinstall ${definition.command} for this host before attempting authentication; rerun the readiness audit.`, ...actions]
    : isStatus(status, "pass") ? [] : actions;

  return {
    id: definition.id,
    displayName: definition.displayName,
    status,
    docsUrl: definition.docsUrl,
    command: definition.command,
    aliases: definition.aliases,
    cli,
    auth,
    config,
    nextActions,
  };
}

function evaluateAntigravityConfig(
  definition: ProviderDefinition,
  context: PathContext,
  fs: AgentReadinessFileSystem,
  cli: CliCheckResult,
  runner: AgentReadinessCommandRunner,
  policy: InstallationPolicy,
): ComponentResult {
  const preferencePath = join(xdgConfigHome(context), "acfs", "agy.json");
  // agy-locked always writes this file. An alternate profile may also supply
  // settings to the CLI, but cannot attest to the managed file's contents.
  const settingsPaths = unique([join(context.home, ".gemini", "antigravity-cli", "settings.json"),
    ...definition.configFiles(context).map((candidate) => candidate.path)]);
  const paths = [...settingsPaths, preferencePath];
  const fail = (detail: string): ComponentResult => ({ status: "fail", detail, paths });
  const launcher = cli.aliases["agy-locked"];
  if (!launcher) {
    if (policy.checkpoint || fs.stat(preferencePath).kind !== "missing"
        || context.env.ACFS_AGY_MODEL !== undefined || context.env.ACFS_AGY_EFFORT !== undefined) {
      return fail("ACFS Antigravity preferences require the installed agy-locked launcher; run acfs update --agents-only");
    }
    return evaluateConfig(definition, context, fs);
  }
  // Older launchers would treat this private flag as an agent invocation and
  // rewrite settings. Only invoke a launcher advertising the read-only API.
  const source = launcherHeader(launcher, fs);
  const advertisesReadOnlyConfig = /^PRINT_MODEL_CONFIG_FLAG\s*=\s*(["'])--acfs-print-config\1\s*(?:#.*)?$/m;
  if (!advertisesReadOnlyConfig.test(source)) {
    return fail("Antigravity launcher cannot inspect effective preferences without launching; run acfs update --agents-only");
  }
  let modelConfig: unknown;
  try {
    const result = runner.run(launcher, ["--acfs-print-config"], 4000);
    if (result.status !== 0 || result.error) {
      return fail(result.error === UNSUPPORTED_BUN_PROBE_RUNTIME ? BUN_PROBE_REQUIREMENT
        : "Antigravity model preferences could not be resolved (raw output/error withheld)");
    }
    modelConfig = JSON.parse(result.stdout);
  } catch {
    return fail("Antigravity model preferences could not be resolved (raw output/error withheld)");
  }
  if (!isJsonObject(modelConfig) || typeof modelConfig.model !== "string" || !modelConfig.model
      || typeof modelConfig.effort !== "string" || !modelConfig.effort
      || typeof modelConfig.allowCallerModel !== "boolean") {
    return fail("Antigravity launcher returned an invalid preference result (raw output withheld)");
  }
  let expected: unknown;
  if (isJsonObject(modelConfig.settingsByMode)) {
    expected = modelConfig.settingsByMode[policy.mode];
  } else if (!policy.checkpoint && modelConfig.settingsByMode === undefined) {
    // Older standalone launchers only expose model/effort. This compatibility
    // path is limited to pre-checkpoint installations.
    expected = { ...ANTIGRAVITY_EXPECTED_SETTINGS, model: modelConfig.model, effort: modelConfig.effort };
  }
  const model = modelConfig.model;
  const settings = expected;
  if (!isJsonObject(settings) || Object.keys(ANTIGRAVITY_EXPECTED_SETTINGS).some((key) =>
      typeof settings[key] !== typeof ANTIGRAVITY_EXPECTED_SETTINGS[key])
      || settings.model !== modelConfig.model || settings.effort !== modelConfig.effort
      || (policy.mode === "safe" && typeof settings.agentMode !== "string")
      || !Object.values(settings).every((value) => typeof value === "string" || typeof value === "boolean")) {
    return fail("Antigravity launcher cannot report the saved installation's settings policy; run acfs update --agents-only");
  }
  for (const path of settingsPaths) {
    const probe = parseJsonProbe({
      label: "Antigravity settings", path, json: true,
      validateJson: (value) => validateAntigravitySettings(value, { model, ...settings }),
    }, fs, context.home);
    if (probe.status !== "pass") return fail(probe.detail);
  }
  if (policy.selectedModules?.has("stack.dcg")) {
    const hook = inspectAntigravityDcg(context, fs, modelConfig.dcgHook);
    return { ...hook, paths: [...paths, ...hook.paths] };
  }
  return { status: "pass", detail: "Antigravity settings match the launcher policy", paths };
}

// Inspect only the files the installed launcher manages. Never run a hook from
// user configuration or send a command to DCG during this read-only audit.
function inspectAntigravityDcg(
  context: PathContext, fs: AgentReadinessFileSystem, expected: unknown,
): ComponentResult {
  const directory = join(context.home, ".gemini", "config");
  const hooks = join(directory, "hooks.json");
  const adapter = join(directory, "hooks", "dcg-antigravity-hook.py");
  const paths = [hooks, adapter];
  const fail = (detail: string): ComponentResult => ({ status: "fail", detail, paths });
  if (!isJsonObject(expected) || typeof expected.matcher !== "string" || !expected.matcher
      || typeof expected.timeout !== "number" || expected.timeout <= 0
      || typeof expected.adapterSha256 !== "string" || !/^[a-f0-9]{64}$/.test(expected.adapterSha256)) {
    return fail("Antigravity launcher cannot report its managed DCG hook policy; run acfs update --agents-only");
  }
  const registration = parseJsonProbe({
    label: "Antigravity DCG hook registration", path: hooks, json: true,
    validateJson: (value) => {
      const group = isJsonObject(value) ? value.dcg : undefined;
      const registered = isJsonObject(group) && group.enabled === true && Array.isArray(group.PreToolUse)
        && group.PreToolUse.some((entry: unknown) => isJsonObject(entry) && entry.matcher === expected.matcher
          && Array.isArray(entry.hooks) && entry.hooks.some((handler: unknown) => isJsonObject(handler)
            && handler.type === "command" && handler.command === adapter && handler.timeout === expected.timeout));
      return registered ? null : "the managed DCG pre-tool hook is missing, disabled or misconfigured";
    },
  }, fs, context.home);
  if (registration.status !== "pass") return fail(registration.detail);
  const executable = (path: string) => {
    const stat = fs.stat(path);
    return stat.kind === "file" && stat.executable;
  };
  const source = fs.readFile(adapter);
  if (!executable(adapter) || source.kind !== "ok" || typeof source.content !== "string"
      || createHash("sha256").update(source.content).digest("hex") !== expected.adapterSha256) {
    return fail("Antigravity DCG hook adapter is missing, changed or not executable; run agy-locked --acfs-prime-settings");
  }

  // Match the adapter's subprocess lookup: an explicit DCG_BIN wins over the
  // installation's ACFS_BIN_DIR, with the legacy root used only when unset.
  // Preserve PATH-relative overrides and never substitute another copy.
  const binary = context.env.DCG_BIN
    ?? join(context.env.ACFS_BIN_DIR || join(context.home, ".local", "bin"), "dcg");
  const candidates = binary.includes("/") ? [resolve(binary)]
    : (context.env.PATH ?? "/bin:/usr/bin").split(":").map((dir) => resolve(dir, binary));
  if (!binary || !candidates.some(executable)) {
    return fail("The selected Antigravity hook cannot find its DCG executable; check DCG_BIN or repair the DCG installation");
  }
  return { status: "pass", detail: "Antigravity settings and managed DCG hook match the launcher policy", paths };
}

function caamConfigPath(context: PathContext): string {
  return join(xdgConfigHome(context), "caam", "config.json");
}

function caamProfileStorePath(context: PathContext): string {
  if (context.env.CAAM_HOME) return join(resolve(context.env.CAAM_HOME), "data", "profiles");
  return join(xdgDataHome(context), "caam", "profiles");
}

function caamVaultPath(context: PathContext): string {
  if (context.env.CAAM_HOME) return join(resolve(context.env.CAAM_HOME), "data", "vault");
  return join(xdgDataHome(context), "caam", "vault");
}

function listProfiles(
  root: string,
  provider: string,
  metadataFile: "profile.json" | "meta.json",
  fs: AgentReadinessFileSystem,
  context: PathContext,
): ProfileInventory {
  const { home } = context;
  const providerDir = join(root, provider);
  const dir = fs.readDir(providerDir);
  if (dir.kind === "missing") {
    return {
      profiles: new Set<string>(),
      status: "pass",
      detail: `${redactPath(providerDir, home)} has no profiles`,
      roots: [providerDir],
    };
  }
  if (dir.kind === "unreadable") {
    return {
      profiles: new Set<string>(),
      status: "unknown",
      detail: `could not list ${redactPath(providerDir, home)}: ${dir.detail ?? "permission denied"}`,
      roots: [providerDir],
    };
  }

  const profiles = new Set<string>();
  const failures: string[] = [];
  const unknowns: string[] = [];
  for (const entry of dir.entries ?? []) {
    if (entry.kind !== "directory") continue;
    const profileName = entry.name;
    // CAAM retains these private transaction directories during backup/import.
    // They are never profiles and partially written metadata is not a fault in
    // the operator's accounts. Ordinary dot-prefixed profiles remain visible.
    if (metadataFile === "meta.json" && isPrivateCaamVaultEntry(profileName)) continue;
    if (!isSafeCaamSegment(profileName)) {
      failures.push(`${profileName}: unsafe profile directory name`);
      continue;
    }
    const metaPath = caamProfileMetadataPath(providerDir, profileName, metadataFile);
    const read = metadataFile === "profile.json" && fs.readRegistration
      ? fs.readRegistration(metaPath) : fs.readFile(metaPath);
    if (read.kind === "invalid") {
      failures.push(`${profileName}: ${read.detail}`);
      continue;
    }
    if (read.kind === "missing") {
      // Isolated accounts become registered only when profile.json exists.
      // A partially created directory cannot satisfy a configured default.
      // Vault snapshots predate optional meta.json and remain valid inventory.
      if (metadataFile === "meta.json") profiles.add(profileName);
      continue;
    }
    if (read.kind === "unreadable") {
      profiles.add(profileName);
      unknowns.push(`${profileName}: ${read.detail ?? "unreadable metadata"}`);
      continue;
    }
    if (read.kind === "ok") {
      try {
        const metadata: unknown = JSON.parse(read.content ?? "");
        if (!isJsonObject(metadata)) {
          failures.push(`${profileName}: metadata root must be a JSON object`);
          continue;
        }
        if (metadataFile === "profile.json") {
          if (metadata.name !== profileName || metadata.provider !== provider) {
            failures.push(`${profileName}: metadata does not identify the selected provider/profile`);
            continue;
          }
          if (!matchesCaamRegistrationPath(dirname(metaPath), metadata.base_path, provider, profileName, context, fs)) {
            failures.push(`${profileName}: metadata base_path does not match the selected profile store`);
            continue;
          }
        }
        profiles.add(profileName);
      } catch {
        // Profile metadata can contain credentials too. JSON parser messages
        // may quote its contents, just as they do for direct auth files.
        failures.push(`${profileName}: malformed JSON (parser message withheld)`);
      }
    }
  }

  if (failures.length > 0) {
    return {
      profiles,
      status: "fail",
      detail: `malformed ${metadataFile} in ${redactPath(providerDir, home)} (${failures.join("; ")})`,
      roots: [providerDir],
    };
  }
  if (unknowns.length > 0) {
    return {
      profiles,
      status: "unknown",
      detail: `metadata unreadable in ${redactPath(providerDir, home)} (${unknowns.join("; ")})`,
      roots: [providerDir],
    };
  }

  return {
    profiles,
    status: "pass",
    detail: `${profiles.size} profile(s) listed under ${redactPath(providerDir, home)}`,
    roots: [providerDir],
  };
}

function parseDefaultProfiles(
  config: ComponentResult,
  configPath: string,
  fs: AgentReadinessFileSystem,
): Record<string, string> {
  if (!isStatus(config.status, "pass")) return {};
  const read = fs.readFile(configPath);
  if (read.kind !== "ok") return {};
  let parsed: unknown;
  try {
    parsed = JSON.parse(read.content ?? "{}");
  } catch {
    return {};
  }
  if (!isJsonObject(parsed)) return {};
  const defaults = parsed.default_profiles;
  if (defaults === null || typeof defaults !== "object" || Array.isArray(defaults)) return {};

  const result: Record<string, string> = {};
  for (const [provider, value] of Object.entries(defaults)) {
    if (typeof value === "string" && value.trim()) {
      result[provider] = value.trim();
    }
  }
  return result;
}

function evaluateCaamConfig(context: PathContext, fs: AgentReadinessFileSystem): ComponentResult {
  const configPath = caamConfigPath(context);
  const probe = parseJsonProbe(
    {
      label: "CAAM config", path: configPath, json: true,
      validateJson: (value) => {
        if (!isJsonObject(value)) return "config root must be a JSON object";
        const defaults = value.default_profiles;
        // CAAM decodes this field as map[string]string. A null map or null
        // value means no default, but other non-string values prevent startup.
        // Report the shape error without reflecting credential-like values.
        if (defaults === undefined || defaults === null) return null;
        if (!isJsonObject(defaults)) return "default_profiles must be a JSON object";
        if (Object.values(defaults).some((profile) => profile !== null && typeof profile !== "string")) {
          return "default_profiles values must be profile names or null";
        }
        return null;
      },
    },
    fs,
    context.home,
  );
  if (isStatus(probe.status, "pass")) {
    return {
      status: "pass",
      detail: `CAAM config is parseable at ${redactPath(configPath, context.home)}`,
      paths: [configPath],
    };
  }
  if (isStatus(probe.status, "warn")) {
    return {
      status: "warn",
      detail: `CAAM config is missing at ${redactPath(configPath, context.home)}; defaults are not configured`,
      paths: [configPath],
    };
  }
  return {
    status: probe.status,
    detail: probe.detail,
    paths: [configPath],
  };
}

function unionProfiles(a: Set<string>, b: Set<string>): Set<string> {
  return new Set([...a, ...b]);
}

function isSafeCaamSegment(name: string): boolean {
  return (
    name.trim() !== "" &&
    name !== "." &&
    name !== ".." &&
    !name.includes("/") &&
    !name.includes("\\") &&
    !name.includes("\0")
  );
}

function isPrivateCaamVaultEntry(name: string): boolean {
  const lower = name.toLowerCase();
  return ["_caam-vault-backup~", ".caam_import_", ".import_tmp_"].some((prefix) => lower.startsWith(prefix));
}

function matchesCaamRegistrationPath(
  profileDir: string,
  recordedPath: unknown,
  provider: string,
  profileName: string,
  context: PathContext,
  fs: AgentReadinessFileSystem,
): boolean {
  // Match CAAM's registration reader: older metadata omitted base_path, and
  // migrating CAAM_HOME can leave the prior XDG location in the registration.
  if (recordedPath === undefined || recordedPath === null || recordedPath === "") return true;
  if (typeof recordedPath !== "string") return false;
  const current = resolve(profileDir);
  const recorded = resolve(recordedPath);
  if (recorded === current || fs.realpath?.(current) === recorded) return true;
  // Never read or resolve the recorded path: it cannot redirect inspection to
  // another account. Only the selected store may supply a real-path alias.
  const managerHome = context.env.CAAM_HOME;
  const registration = join("profiles", provider, profileName);
  return Boolean(managerHome
    && resolve(managerHome, "data", registration) === current
    && resolve(xdgDataHome(context), "caam", registration) === recorded);
}

function caamProfileMetadataPath(
  providerDir: string,
  profileName: string,
  metadataFile: string,
): string {
  const safeProfileName = basename(profileName);
  const safeMetadataFile = basename(metadataFile);
  const profileDir = resolve(providerDir, safeProfileName);
  const metadataPath = resolve(profileDir, safeMetadataFile);
  const containment = relative(profileDir, metadataPath);
  if (containment === "" || containment.startsWith("..") || isAbsolute(containment)) {
    return resolve(providerDir, "__invalid_profile__", "__invalid_metadata__");
  }
  return metadataPath;
}

function evaluateCaamProviders(
  context: PathContext,
  fs: AgentReadinessFileSystem,
  config: ComponentResult,
  selectedProviders: CaamProvider[],
): { profiles: ComponentResult; providers: CaamProviderState[] } {
  const defaults = parseDefaultProfiles(config, caamConfigPath(context), fs);
  const storeRoot = caamProfileStorePath(context);
  const vaultRoot = caamVaultPath(context);
  const providers: CaamProviderState[] = [];
  const componentStatuses: ReadinessStatus[] = [];
  const details: string[] = [];
  const paths = [storeRoot, vaultRoot];

  for (const provider of selectedProviders) {
    const isolated = listProfiles(storeRoot, provider, "profile.json", fs, context);
    const vault = listProfiles(vaultRoot, provider, "meta.json", fs, context);
    const profiles = unionProfiles(isolated.profiles, vault.profiles);
    const defaultProfile = defaults[provider];
    let status = statusMax([isolated.status, vault.status]);
    let detail = `${profiles.size} total profile(s)`;

    if (defaultProfile && !profiles.has(defaultProfile)) {
      status = "fail";
      detail = `default profile '${defaultProfile}' is stale for ${provider}; no matching profile exists in CAAM profile store or vault`;
    } else if (defaultProfile) {
      detail = `default profile '${defaultProfile}' exists for ${provider}`;
    } else if (profiles.size === 0) {
      status = statusMax([status, "warn"]);
      detail = `no CAAM profile is stored for ${provider}`;
    } else {
      status = statusMax([status, "warn"]);
      detail = `${profiles.size} profile(s) exist for ${provider}, but no default is configured`;
    }

    providers.push({
      provider,
      defaultProfile,
      profileCount: profiles.size,
      vaultProfileCount: vault.profiles.size,
      isolatedProfileCount: isolated.profiles.size,
      status,
      detail,
    });
    componentStatuses.push(status, isolated.status, vault.status);
    details.push(`${provider}: ${detail}`);
    if (!isStatus(isolated.status, "pass"))
      details.push(`${provider} isolated profiles: ${isolated.detail}`);
    if (!isStatus(vault.status, "pass"))
      details.push(`${provider} vault profiles: ${vault.detail}`);
  }

  return {
    providers,
    profiles: {
      status: statusMax(componentStatuses),
      detail: details.join("; "),
      paths,
    },
  };
}

function evaluateCaam(
  context: PathContext,
  options: BuildAgentReadinessOptions,
  fs: AgentReadinessFileSystem,
  runner: AgentReadinessCommandRunner,
  selectedProviders: CaamProvider[],
): AgentToolReport {
  const cli = attachVersion(
    findExecutable("caam", [], options, fs),
    runner,
    options.collectVersions ?? true,
  );
  const config = evaluateCaamConfig(context, fs);
  const { profiles, providers } = evaluateCaamProviders(context, fs, config, selectedProviders);
  const status = statusMax([cli.status, config.status, profiles.status]);
  const runtimeUpgradeRequired = cli.detail === BUN_PROBE_REQUIREMENT;
  const nextActions = runtimeUpgradeRequired ? [BUN_PROBE_REQUIREMENT] : isStatus(status, "pass")
    ? []
    : [
        "Run `caam profile ls <provider>` and `caam ls <provider>` to inspect stored profiles.",
        "Run `caam use <provider> <profile>` to repair stale or missing defaults.",
      ];
  if (cli.status === "fail" && !runtimeUpgradeRequired) {
    nextActions.unshift("Repair/reinstall the CAAM executable for this host before changing account profiles; rerun the readiness audit.");
  }

  return {
    id: "caam",
    displayName: "Coding Agent Account Manager",
    status,
    docsUrl: "https://github.com/Dicklesworthstone/coding_agent_account_manager",
    command: "caam",
    aliases: [],
    cli,
    caam: {
      config,
      profiles,
      providers,
    },
    nextActions,
  };
}

function summarize(tools: AgentToolReport[]): Record<ReadinessStatus, number> {
  const summary: Record<ReadinessStatus, number> = {
    pass: 0,
    warn: 0,
    fail: 0,
    unknown: 0,
  };
  for (const tool of tools) {
    summary[tool.status] += 1;
  }
  return summary;
}

export function buildAgentReadinessReport(
  options: BuildAgentReadinessOptions,
): AgentReadinessReport {
  const home = resolve(options.home);
  const env = options.env ?? process.env;
  const context = pathContext(home, env);
  const fs = options.fileSystem ?? new NodeReadinessFileSystem();
  let policy: InstallationPolicy | undefined;
  let policyError: string | undefined;
  try {
    policy = fs.loadInstallationPolicy ? fs.loadInstallationPolicy(context) : LEGACY_POLICY;
    // Validate saved identity/scope first. Profile selection only changes
    // Claude's artifacts and must not replace the audited ACFS checkpoint.
    if (!policy.selectedModules || policy.selectedModules.has(READINESS_MODULES.claude)) {
      const profile = resolveClaudeConfigDirectory(context);
      if (profile) context.env = { ...env, CLAUDE_CONFIG_DIR: profile };
    }
  } catch (error) {
    policy = undefined;
    policyError = error instanceof ForeignAuditHome
      ? "Run agent-readiness as the owner of the audited home. From root, set TARGET_USER to the target account when running acfs agent-readiness."
      : error instanceof InvalidClaudeConfigDirectory
      ? "CLAUDE_CONFIG_DIR must resolve to a non-root directory without control characters."
      : "Cannot validate the saved installation mode, module selection or target identity. Restore a valid ACFS checkpoint and matching runtime.";
  }
  const runner = options.commandRunner ?? new SpawnCommandRunner({ ...context.env, HOME: home });
  const tools: AgentToolReport[] = [];
  const omittedTools: AgentToolReport["id"][] = [];
  if (policy) {
    const { selectedModules } = policy;
    const selected = (id: AgentToolReport["id"]) => selectedModules
      ? selectedModules.has(READINESS_MODULES[id]) : LEGACY_READINESS_TOOLS.has(id);
    const providers = providerDefinitions().filter((provider) => selected(provider.id));
    for (const provider of providers) {
      tools.push(evaluateProvider(provider, context, { ...options, home }, fs, runner, policy));
    }
    if (selected("caam")) {
      const caamProviders = providers.map((provider) => provider.id)
        .filter((id): id is CaamProvider => CAAM_PROVIDERS.has(id));
      tools.push(evaluateCaam(context, { ...options, home }, fs, runner, caamProviders));
    }
    for (const id of Object.keys(READINESS_MODULES) as AgentToolReport["id"][]) {
      if (!selected(id) && (selectedModules || LEGACY_READINESS_TOOLS.has(id))) omittedTools.push(id);
    }
  }
  const summary = summarize(tools);
  if (policyError) summary.fail++;
  return {
    ok: summary.fail === 0,
    generatedAt: options.generatedAt ?? new Date().toISOString(),
    home, summary, tools,
    ...(policyError ? { policyError } : { installationMode: policy?.mode, omittedTools }),
    redaction: {
      secretValuesIncluded: false,
      note: "The audit reports file existence, parseability, and environment variable names only; secret values and file contents are never included.",
    },
  };
}

function parseArgs(args: string[]): CliOptions {
  const options: CliOptions = {
    home: process.env.HOME ? resolve(process.env.HOME) : process.cwd(),
    json: false,
    quiet: false,
    collectVersions: true,
  };

  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i];
    switch (arg) {
      case "--json":
        options.json = true;
        break;
      case "--quiet":
        options.quiet = true;
        break;
      case "--no-version":
        options.collectVersions = false;
        break;
      case "--home":
        i += 1;
        options.home = resolve(args[i] ?? "");
        break;
      case "--path":
        i += 1;
        options.pathEntries = (args[i] ?? "").split(":").filter(Boolean);
        break;
      case "--help":
      case "-h":
        printUsage();
        process.exit(0);
        break;
      default:
        throw new Error(`Unknown argument: ${arg}`);
    }
  }

  return options;
}

function printUsage(): void {
  console.log(`Usage: scripts/agent-readiness-audit.sh [--json] [--quiet] [--no-version] [--home PATH] [--path PATH]

Audits selected agent CLIs and CAAM account readiness without printing token
values or auth file contents. Saved selections include optional Gemini, OpenCode,
oh-my-pi, Grok, and Pi installs. Without a checkpoint, checks Claude, Codex, AGY and CAAM.
Provider authentication or configuration that cannot be inspected read-only is
reported as unknown; a successful version probe does not prove live access.

Options:
  --json        Emit machine-readable JSON.
  --quiet       Suppress human output.
  --no-version  Skip CLI --version probes; Linux binary architecture checks still run.
  --home PATH   Audit a home owned by the current account. From root, use TARGET_USER with acfs to audit another account.
  --path PATH   Override executable search PATH entries.
  --help, -h    Show this help.`);
}

function printHumanReport(report: AgentReadinessReport, quiet: boolean): void {
  if (quiet) return;
  console.log("ACFS agent readiness audit");
  console.log(`Home: ${report.home}`);
  if (report.policyError) console.log(`[FAIL] ${report.policyError}`);
  if (report.installationMode) console.log(`Installation mode: ${report.installationMode}`);
  if (report.omittedTools?.length) console.log(`Outside saved module selection: ${report.omittedTools.join(", ")}`);
  console.log(
    `Summary: pass=${report.summary.pass} warn=${report.summary.warn} unknown=${report.summary.unknown} fail=${report.summary.fail}`,
  );
  console.log("");

  for (const tool of report.tools) {
    console.log(`[${tool.status.toUpperCase()}] ${tool.displayName} (${tool.command})`);
    console.log(`  cli: [${tool.cli.status}] ${tool.cli.detail}`);
    if (tool.auth) {
      console.log(`  auth: [${tool.auth.status}] ${tool.auth.detail}`);
    }
    if (tool.config) {
      console.log(`  config: [${tool.config.status}] ${tool.config.detail}`);
    }
    if (tool.caam) {
      console.log(`  config: [${tool.caam.config.status}] ${tool.caam.config.detail}`);
      console.log(`  profiles: [${tool.caam.profiles.status}] ${tool.caam.profiles.detail}`);
    }
    for (const action of tool.nextActions) {
      console.log(`  next: ${action}`);
    }
    console.log(`  docs: ${tool.docsUrl}`);
  }
}

async function runCli(): Promise<void> {
  const options = parseArgs(process.argv.slice(2));
  const report = buildAgentReadinessReport({
    home: options.home,
    pathEntries: options.pathEntries,
    env: process.env,
    collectVersions: options.collectVersions,
    acfsBinDir: process.env.ACFS_BIN_DIR ?? join(DEFAULT_ROOT, "bin"),
  });

  if (options.json) {
    console.log(JSON.stringify(report, null, 2));
  } else {
    printHumanReport(report, options.quiet);
  }

  if (!report.ok) {
    process.exit(1);
  }
}

if (import.meta.main) {
  runCli().catch((error: unknown) => {
    console.error(errorMessage(error));
    process.exit(2);
  });
}
