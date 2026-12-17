/** Linux target-user execution of an already reviewed, freshly rebuilt plan. */

import { spawn, spawnSync } from "node:child_process";
import { createHash, randomUUID } from "node:crypto";
import {
  closeSync,
  constants,
  fchmodSync,
  fstatSync,
  fsyncSync,
  lstatSync,
  mkdirSync,
  openSync,
  readFileSync,
  readSync,
  renameSync,
  writeFileSync,
} from "node:fs";
import { get } from "node:https";
import { userInfo } from "node:os";
import { dirname, isAbsolute, join, resolve, sep } from "node:path";
import type { VerifiedPluginAsset } from "./plugin-archive.js";
import {
  isPluginAssetPublication, PluginAssetError, publishPluginAsset, recoverPluginAssetPublication,
  stagePluginAssets, verifyPluginAsset, type PluginAssetPublication,
} from "./plugin-assets.js";
import {
  isPluginReleaseArtifact,
  pluginReviewValidityBounds,
  type PluginArtifactAction,
  type PluginInstallAction,
  type PluginInstallPlan,
  type PluginPlanTarget,
} from "./plugin-plan.js";

export class PluginInstallError extends Error {
  constructor(
    public readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = "PluginInstallError";
  }
}
function refuse(code: string, message: string): never {
  throw new PluginInstallError(code, message);
}
const hash = (bytes: Uint8Array): string => createHash("sha256").update(bytes).digest("hex");
const MAX_INSTALLER_BYTES = 8 * 1024 * 1024;
const MAX_STAGED_BYTES = 32 * 1024 * 1024;
const MAX_ARTIFACT_BYTES = 64 * 1024 * 1024;
const MAX_COMBINED_BYTES = 128 * 1024 * 1024;
export interface PluginRuntimeOptions {
  /** Library/test seam only; the CLI always uses the operating system account home. */
  home?: string;
  timeoutSeconds?: number;
  signal?: AbortSignal;
  /** Exact verified archive snapshots. Runtime owns and rehashes every selected payload. */
  assets?: Readonly<Record<string, VerifiedPluginAsset>>;
  /** Trusted transport seam. Every returned byte buffer is independently hash-checked here. */
  download?: (action: PluginInstallAction, signal: AbortSignal) => Promise<Buffer>;
  /** Separate trusted seam for raw files; exact length and digest are rechecked after acquisition. */
  downloadArtifact?: (action: PluginArtifactAction, signal: AbortSignal) => Promise<Buffer>;
}
interface ActionState {
  status: "pending" | "running" | "complete" | "failed";
  exitCode: number | null;
  /** Written and fsynced before linking the complete private staging file. */
  assetPublication?: PluginAssetPublication;
}
export interface PluginInstallReceipt {
  schema: "acfs.plugin-install-receipt.v1";
  planSha256: string;
  packageSha256: string;
  status: "pending" | "running" | "complete" | "failed";
  updatedAt: string;
  actions: Record<string, ActionState>;
  /** Only this protocol can prove live orphan installers still exclude a retry. */
  executionProtocol?: "inherited-lock-v1";
  /** Digest of the preserved interrupted receipt, not an installer success. */
  recoveredFrom?: string;
}

type ReviewBounds = ReturnType<typeof pluginReviewValidityBounds>;
function assertReviewActive(bounds: ReviewBounds): void {
  if (!bounds) return;
  const now = Date.now();
  if (!Number.isFinite(now))
    refuse("plugin_review_clock_invalid", "The current time cannot validate the plugin review");
  if (now < bounds.reviewedAt)
    refuse("plugin_review_not_yet_valid", "The plugin review is not yet valid");
  if (now >= bounds.expiresAt)
    refuse("plugin_review_expired", "The plugin review has expired; obtain a fresh review");
}

interface ReviewExecution {
  signal: AbortSignal;
  assertActive: () => void;
  abort: (reason: unknown) => void;
  dispose: () => void;
}

/** Keep approval live through downloads, subprocesses, and result publication. */
function reviewExecution(bounds: ReviewBounds, parent?: AbortSignal): ReviewExecution {
  const controller = new AbortController();
  const cancel = (): void => controller.abort(parent?.reason);
  parent?.addEventListener("abort", cancel, { once: true });
  if (parent?.aborted) cancel();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const assertActive = (): void => {
    if (!controller.signal.aborted) {
      try {
        assertReviewActive(bounds);
      } catch (error) {
        controller.abort(error);
      }
    }
    controller.signal.throwIfAborted();
  };
  const recheck = (): void => {
    try {
      assertActive();
    } catch {
      return;
    }
    if (bounds) {
      // Re-arm short, bounded timers: reviews can outlive Node's timer maximum,
      // and a wall-clock jump must also stop an already running subprocess.
      timer = setTimeout(recheck, Math.max(1, Math.min(1000, bounds.expiresAt - Date.now())));
    }
  };
  recheck();
  return {
    signal: controller.signal,
    assertActive,
    abort: (reason) => controller.abort(reason),
    dispose: () => {
      if (timer) clearTimeout(timer);
      parent?.removeEventListener("abort", cancel);
    },
  };
}

async function reviewedDownload<Action extends PluginInstallAction>(
  action: Action,
  download: (action: Action, signal: AbortSignal) => Promise<Buffer>,
  execution: ReviewExecution,
): Promise<Buffer> {
  execution.assertActive();
  const { signal } = execution;
  try {
    const bytes = await new Promise<Buffer>((accept, reject) => {
      const cancel = (): void => reject(signal.reason);
      signal.addEventListener("abort", cancel, { once: true });
      Promise.resolve().then(() => {
        execution.assertActive();
        return download(action, signal);
      }).then(
        (value) => { signal.removeEventListener("abort", cancel); accept(value); },
        (error: unknown) => { signal.removeEventListener("abort", cancel); reject(error); },
      );
    });
    execution.assertActive();
    return bytes;
  } catch (error) {
    // Transports may wrap an AbortError. Preserve the review's actual refusal.
    execution.assertActive();
    throw error;
  }
}

/** Parse OS-owned release metadata as data, never as shell code. */
export function parsePluginHostRelease(text: string): { os: string; version: string } {
  const values = new Map<string, string>();
  for (const line of text.split("\n")) {
    const match = /^(ID|VERSION_ID)=(?:"([a-z0-9_.-]+)"|'([a-z0-9_.-]+)'|([a-z0-9_.-]+))$/.exec(
      line,
    );
    if (!match) continue;
    if (values.has(match[1]!))
      refuse("plugin_host_unsupported", "Duplicate operating-system identity fields");
    values.set(match[1]!, match[2] ?? match[3] ?? match[4]!);
  }
  if (!values.has("ID") || !values.has("VERSION_ID"))
    refuse("plugin_host_unsupported", "Operating-system identity is unavailable");
  return { os: values.get("ID")!, version: values.get("VERSION_ID")! };
}
export function detectPluginInstallTarget(): PluginPlanTarget {
  if (process.platform !== "linux")
    refuse("plugin_host_unsupported", "Plugin execution currently requires Linux");
  const arch = process.arch === "x64" ? "x86_64" : process.arch === "arm64" ? "aarch64" : "";
  const report = process.report.getReport() as { header?: { glibcVersionRuntime?: string } };
  if (!arch || !report.header?.glibcVersionRuntime)
    refuse("plugin_host_unsupported", "Plugin execution requires a supported glibc architecture");
  let text: string;
  try {
    text = readFileSync("/etc/os-release", "utf8");
  } catch {
    return refuse("plugin_host_unsupported", "Operating-system identity could not be read");
  }
  return { ...parsePluginHostRelease(text), arch, libc: "glibc" };
}
function checkTarget(expected: PluginPlanTarget): void {
  const actual = detectPluginInstallTarget();
  if (
    actual.os !== expected.os ||
    actual.version !== expected.version ||
    actual.arch !== expected.arch ||
    actual.libc !== expected.libc
  ) {
    refuse("plugin_target_unsupported", "Execution host does not match the reviewed target tuple");
  }
  if (
    typeof process.getuid !== "function" ||
    process.getuid() === 0 ||
    typeof process.geteuid !== "function" ||
    process.geteuid() !== process.getuid()
  ) {
    refuse(
      "plugin_root_execution_refused",
      "Run plugin installs directly as the target user, never through sudo",
    );
  }
}
function environment(home: string): NodeJS.ProcessEnv {
  return {
    HOME: home,
    USER: userInfo().username,
    LOGNAME: userInfo().username,
    PATH: `${home}/.local/bin:${home}/.bun/bin:${home}/.cargo/bin:${home}/go/bin:/usr/local/bin:/usr/bin:/bin`,
    LANG: "C.UTF-8",
    LC_ALL: "C.UTF-8",
    TMPDIR: "/tmp",
    SHELL: "/bin/bash",
  };
}
function assertDirectory(path: string, privateDirectory: boolean): void {
  const stat = lstatSync(path);
  if (
    !stat.isDirectory() ||
    stat.isSymbolicLink() ||
    stat.uid !== process.getuid!() ||
    (stat.mode & (privateDirectory ? 0o077 : 0o022)) !== 0
  ) {
    refuse(
      "plugin_state_unsafe",
      "Plugin state requires real, user-owned directories without unsafe permissions",
    );
  }
}
function stateDirectory(home: string, create?: true): string;
function stateDirectory(home: string, create: false): string | null;
function stateDirectory(home: string, create = true): string | null {
  if (!isAbsolute(home) || resolve(home) !== home || /[\x00-\x1f\x7f:]/.test(home)) {
    refuse("plugin_state_unsafe", "Target-user home must be a canonical absolute path");
  }
  // Reject symlinked ancestors before the first mkdir, including a symlinked home.
  let current: string = sep;
  for (const part of home.split(sep).filter(Boolean)) {
    current = join(current, part);
    const stat = lstatSync(current);
    if (!stat.isDirectory() || stat.isSymbolicLink())
      refuse("plugin_state_unsafe", "Target-user home has an unsafe path component");
  }
  assertDirectory(home, false);
  for (const part of [".acfs", "plugin-installs"]) {
    current = join(current, part);
    if (create) {
      try {
        mkdirSync(current, { mode: 0o700 });
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
      }
    }
    try {
      assertDirectory(current, part === "plugin-installs");
    } catch (error) {
      if (!create && (error as NodeJS.ErrnoException).code === "ENOENT") return null;
      throw error;
    }
  }
  return current;
}
function safeFile(path: string, flags: number): number {
  const fd = openSync(path, flags | constants.O_NOFOLLOW | constants.O_NONBLOCK, 0o600);
  const stat = fstatSync(fd);
  if (
    !stat.isFile() ||
    stat.nlink !== 1 ||
    stat.uid !== process.getuid!() ||
    (stat.mode & 0o077) !== 0
  ) {
    closeSync(fd);
    refuse(
      "plugin_state_unsafe",
      "Plugin state file has an unsafe type, owner, links, or permissions",
    );
  }
  return fd;
}
function writeReceipt(directory: string, receipt: PluginInstallReceipt): void {
  assertDirectory(dirname(directory), false);
  assertDirectory(directory, true);
  const target = join(directory, `${receipt.planSha256}.json`);
  try {
    const fd = safeFile(target, constants.O_RDONLY);
    closeSync(fd);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
  }
  receipt.updatedAt = new Date().toISOString();
  const temp = join(directory, `.receipt-${randomUUID()}.tmp`);
  const fd = safeFile(temp, constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL);
  try {
    writeFileSync(fd, JSON.stringify(receipt) + "\n");
    fchmodSync(fd, 0o600);
    fsyncSync(fd);
  } finally {
    closeSync(fd);
  }
  renameSync(temp, target);
  const directoryFd = openSync(
    directory,
    constants.O_RDONLY | constants.O_DIRECTORY | constants.O_NOFOLLOW,
  );
  try {
    fsyncSync(directoryFd);
  } finally {
    closeSync(directoryFd);
  }
}
interface ReceiptSnapshot {
  receipt: PluginInstallReceipt;
  bytes: Buffer;
  receiptSha256: string;
}

/** A fixed-size snapshot cannot grow without bound between stat and read. */
function readStateBytes(fd: number): Buffer {
  const before = fstatSync(fd);
  if (before.size < 1 || before.size > 1024 * 1024)
    refuse("plugin_state_invalid", "Plugin receipt exceeds its size budget or is empty");
  const bytes = Buffer.alloc(before.size + 1);
  let offset = 0;
  while (offset < bytes.length) {
    const count = readSync(fd, bytes, offset, bytes.length - offset, null);
    if (count === 0) break;
    offset += count;
  }
  const after = fstatSync(fd);
  if (
    offset !== before.size ||
    before.size !== after.size ||
    after.nlink !== 1 ||
    before.mtimeMs !== after.mtimeMs ||
    before.ctimeMs !== after.ctimeMs
  ) {
    refuse("plugin_state_changed", "Plugin receipt changed during inspection");
  }
  return bytes.subarray(0, offset);
}

function readReceiptSnapshot(directory: string, plan: PluginInstallPlan): ReceiptSnapshot | null {
  let fd: number;
  try {
    fd = safeFile(join(directory, `${plan.planSha256}.json`), constants.O_RDONLY);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    return null;
  }
  let data: PluginInstallReceipt;
  let bytes: Buffer;
  try {
    bytes = readStateBytes(fd);
    data = JSON.parse(bytes.toString("utf8")) as PluginInstallReceipt;
    // Receipts are machine-written compact JSON. Round-tripping rejects duplicate
    // keys, invalid UTF-8 and ambiguous encodings without returning raw contents.
    const canonical = JSON.stringify(data);
    if (!bytes.equals(Buffer.from(canonical)) && !bytes.equals(Buffer.from(canonical + "\n"))) {
      refuse("plugin_state_invalid", "Plugin receipt is not canonical UTF-8 JSON");
    }
  } catch {
    return refuse(
      "plugin_state_invalid",
      "Plugin receipt is malformed; existing state was preserved",
    );
  } finally {
    closeSync(fd);
  }
  const statuses = new Set(["pending", "running", "complete", "failed"]);
  if (
    !data ||
    data.schema !== "acfs.plugin-install-receipt.v1" ||
    data.planSha256 !== plan.planSha256 ||
    Object.keys(data).some(
      (key) =>
        ![
          "schema",
          "planSha256",
          "packageSha256",
          "status",
          "updatedAt",
          "actions",
          "executionProtocol",
          "recoveredFrom",
        ].includes(key),
    ) ||
    typeof data.updatedAt !== "string" ||
    !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(data.updatedAt) ||
    !Number.isFinite(Date.parse(data.updatedAt)) ||
    new Date(data.updatedAt).toISOString() !== data.updatedAt ||
    (data.executionProtocol !== undefined && data.executionProtocol !== "inherited-lock-v1") ||
    (data.recoveredFrom !== undefined && !/^[a-f0-9]{64}$/.test(data.recoveredFrom)) ||
    data.packageSha256 !== plan.package.pluginSha256 ||
    !statuses.has(data.status) ||
    !data.actions ||
    Array.isArray(data.actions) ||
    typeof data.actions !== "object" ||
    Object.keys(data.actions).sort().join(",") !==
      plan.actions
        .map((action) => action.id)
        .sort()
        .join(",") ||
    Object.entries(data.actions).some(
      ([id, action]) =>
        !action ||
        !statuses.has(action.status) ||
        Object.keys(action).sort().join(",") !==
          (action.assetPublication === undefined ? "exitCode,status" : "assetPublication,exitCode,status") ||
        (action.assetPublication !== undefined &&
          (action.status !== "running" || !plan.actions.some((entry) => entry.id === id && (entry.asset || entry.artifact)) ||
            !isPluginAssetPublication(action.assetPublication))) ||
        (action.exitCode !== null &&
          (!Number.isInteger(action.exitCode) || action.exitCode < 0 || action.exitCode > 255)) ||
        (action.status === "complete" && action.exitCode !== 0),
    )
  ) {
    return refuse(
      "plugin_state_invalid",
      "Plugin receipt does not match the reviewed execution plan",
    );
  }
  return { receipt: data, bytes, receiptSha256: hash(bytes) };
}

function readReceipt(directory: string, plan: PluginInstallPlan): PluginInstallReceipt {
  const data =
    readReceiptSnapshot(directory, plan)?.receipt ??
    ({
      schema: "acfs.plugin-install-receipt.v1",
      planSha256: plan.planSha256,
      packageSha256: plan.package.pluginSha256,
      status: "pending",
      updatedAt: new Date().toISOString(),
      actions: Object.fromEntries(
        plan.actions.map((action) => [action.id, { status: "pending", exitCode: null }]),
      ),
    } satisfies PluginInstallReceipt);
  if (Object.values(data.actions).some((action) => action.status === "running")) {
    refuse(
      "plugin_install_interrupted",
      "An interrupted installer has uncertain effects; inspect its receipt and processes before retrying",
    );
  }
  return data;
}

interface ExecutionLease {
  fd: number;
  assertHeld: () => void;
  release: () => void;
}

/**
 * flock locks the shared open-file description, not a pathname or helper PID.
 * Keep our descriptor open and pass it to ALL execution children. Never unlock
 * explicitly: surviving descendants must exclude new work after parent death.
 */
function acquireLock(directory: string, env: NodeJS.ProcessEnv, create = true): ExecutionLease {
  const path = join(directory, "install.lock");
  const fd = safeFile(path, create ? constants.O_RDWR | constants.O_CREAT : constants.O_RDONLY);
  let released = false;
  const release = (): void => {
    if (!released) {
      released = true;
      closeSync(fd);
    }
  };
  const assertHeld = (): void => {
    if (released) refuse("plugin_lock_failed", "Plugin execution lease is closed");
    assertDirectory(dirname(directory), false);
    assertDirectory(directory, true);
    const opened = fstatSync(fd);
    const current = lstatSync(path);
    if (
      !current.isFile() ||
      current.isSymbolicLink() ||
      current.dev !== opened.dev ||
      current.ino !== opened.ino ||
      current.nlink !== 1 ||
      current.uid !== process.getuid!() ||
      (current.mode & 0o077) !== 0
    ) {
      refuse(
        "plugin_lock_failed",
        "Plugin execution lock changed; existing receipts were preserved",
      );
    }
  };
  try {
    const result = spawnSync(
      "/usr/bin/flock",
      ["--exclusive", "--nonblock", "--conflict-exit-code", "73", "3"],
      { env, stdio: ["ignore", "ignore", "ignore", fd], timeout: 5000 },
    );
    if (result.error || result.status !== 0) {
      refuse(
        result.status === 73 ? "plugin_install_busy" : "plugin_lock_failed",
        "Another install owns the lock, or system locking is unavailable",
      );
    }
    assertHeld();
    return { fd, assertHeld, release };
  } catch (error) {
    release();
    throw error;
  }
}

function validateRuntimePlan(plan: PluginInstallPlan): void {
  const { planSha256, ...payload } = plan;
  if (
    !/^[a-f0-9]{64}$/.test(planSha256) ||
    hash(Buffer.from(JSON.stringify(payload))) !== planSha256
  ) {
    refuse("plugin_plan_changed", "Execution plan changed after validation");
  }
  pluginReviewValidityBounds(plan.trust);
}

export interface PluginInstallInspection {
  schema: "acfs.plugin-install-status.v1";
  planSha256: string;
  status: "not_started" | "busy" | "interrupted" | "incomplete" | "pending" | "failed" | "complete";
  receiptSha256: string | null;
  receipt: PluginInstallReceipt | null;
  recoveryEligible: boolean;
  /** Status never runs commands or claims installed binaries were checked. */
  healthChecked: false;
}

/** No mkdir, receipt writes, downloads or health commands, even for a first run. */
export async function inspectPluginInstallPlan(
  plan: PluginInstallPlan,
  options: Pick<PluginRuntimeOptions, "home" | "signal"> = {},
): Promise<PluginInstallInspection> {
  checkTarget(plan.target);
  validateRuntimePlan(plan);
  options.signal?.throwIfAborted();
  const result: PluginInstallInspection = {
    schema: "acfs.plugin-install-status.v1",
    planSha256: plan.planSha256,
    status: "not_started",
    receiptSha256: null,
    receipt: null,
    recoveryEligible: false,
    healthChecked: false,
  };
  const home = options.home ?? userInfo().homedir;
  const directory = stateDirectory(home, false);
  if (!directory) return result;
  let lock: ExecutionLease;
  try {
    lock = acquireLock(directory, environment(home), false);
  } catch (error) {
    if (error instanceof PluginInstallError && error.code === "plugin_install_busy")
      return { ...result, status: "busy" };
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    if (readReceiptSnapshot(directory, plan))
      refuse("plugin_state_unsafe", "Existing plugin receipt has no execution lock");
    return result;
  }
  try {
    const snapshot = readReceiptSnapshot(directory, plan);
    lock.assertHeld();
    if (!snapshot) return result;
    const interrupted = Object.values(snapshot.receipt.actions).some(
      (action) => action.status === "running",
    );
    return {
      ...result,
      receipt: snapshot.receipt,
      receiptSha256: snapshot.receiptSha256,
      status: interrupted
        ? "interrupted"
        : snapshot.receipt.status === "running"
          ? "incomplete"
          : snapshot.receipt.status,
      recoveryEligible: interrupted && snapshot.receipt.executionProtocol === "inherited-lock-v1",
    };
  } finally {
    lock.release();
  }
}

export interface PluginInstallRecovery {
  schema: "acfs.plugin-install-recovery.v1";
  planSha256: string;
  previousReceiptSha256: string;
  preservedReceipt: string;
  retryModuleIds: string[];
  receipt: PluginInstallReceipt;
}

/** Explicit recovery makes interrupted actions retryable, NEVER successful. */
export async function recoverPluginInstallPlan(
  plan: PluginInstallPlan,
  expectedReceiptSha256: string,
  options: Pick<PluginRuntimeOptions, "home" | "signal"> = {},
): Promise<PluginInstallRecovery> {
  checkTarget(plan.target);
  validateRuntimePlan(plan);
  options.signal?.throwIfAborted();
  const review = pluginReviewValidityBounds(plan.trust);
  assertReviewActive(review);
  if (!/^[a-f0-9]{64}$/.test(expectedReceiptSha256))
    refuse("plugin_receipt_changed", "An exact inspected receipt digest is required");
  const home = options.home ?? userInfo().homedir;
  const directory = stateDirectory(home, false);
  if (!directory)
    return refuse("plugin_recovery_not_needed", "No interrupted receipt exists for this plan");
  const lock = acquireLock(directory, environment(home), false);
  const execution = reviewExecution(review, options.signal);
  const assertCurrent = (): void => {
    execution.assertActive();
    lock.assertHeld();
  };
  try {
    assertCurrent();
    const snapshot = readReceiptSnapshot(directory, plan);
    if (!snapshot || snapshot.receiptSha256 !== expectedReceiptSha256) {
      refuse(
        "plugin_receipt_changed",
        "Receipt changed since inspection; inspect again before recovery",
      );
    }
    const retryModuleIds = plan.actions
      .filter((action) => snapshot.receipt.actions[action.id]!.status === "running")
      .map((action) => action.id);
    if (!retryModuleIds.length)
      refuse("plugin_recovery_not_needed", "This receipt has no interrupted actions");
    if (snapshot.receipt.executionProtocol !== "inherited-lock-v1") {
      refuse(
        "plugin_recovery_unsupported",
        "Legacy interrupted receipts require manual process inspection; inherited locking cannot be assumed",
      );
    }
    const preservedReceipt = `${plan.planSha256}.interrupted-${snapshot.receiptSha256}.json`;
    const backupPath = join(directory, preservedReceipt);
    assertCurrent();
    let fd: number;
    try {
      fd = safeFile(backupPath, constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL);
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
      // A crash after backup but before state replacement is safely repeatable.
      const existing = safeFile(backupPath, constants.O_RDONLY);
      try {
        if (!readStateBytes(existing).equals(snapshot.bytes))
          refuse(
            "plugin_state_invalid",
            "Preserved recovery evidence differs from the inspected receipt",
          );
      } finally {
        closeSync(existing);
      }
      fd = -1;
    }
    if (fd !== -1) {
      try {
        writeFileSync(fd, snapshot.bytes);
        fsyncSync(fd);
      } finally {
        closeSync(fd);
      }
    }
    // Persist the evidence directory entry BEFORE replacing the active receipt.
    const directoryFd = openSync(
      directory,
      constants.O_RDONLY | constants.O_DIRECTORY | constants.O_NOFOLLOW,
    );
    try {
      fsyncSync(directoryFd);
    } finally {
      closeSync(directoryFd);
    }
    if (readReceiptSnapshot(directory, plan)?.receiptSha256 !== snapshot.receiptSha256) {
      refuse(
        "plugin_receipt_changed",
        "Receipt changed during recovery; original evidence was retained",
      );
    }
    const receipt = snapshot.receipt;
    for (const id of retryModuleIds) {
      const publication = receipt.actions[id]!.assetPublication;
      if (!publication) continue;
      const action = plan.actions.find((entry) => entry.id === id)!;
      assertCurrent();
      recoverPluginAssetPublication(home, plan, (action.asset ?? action.artifact)!, publication, assertCurrent);
      assertCurrent();
    }
    if (readReceiptSnapshot(directory, plan)?.receiptSha256 !== snapshot.receiptSha256)
      refuse("plugin_receipt_changed", "Receipt changed during asset recovery; original evidence was retained");
    for (const id of retryModuleIds) receipt.actions[id] = { status: "failed", exitCode: null };
    receipt.status = "failed";
    receipt.recoveredFrom = snapshot.receiptSha256;
    assertCurrent();
    writeReceipt(directory, receipt);
    assertCurrent();
    return {
      schema: "acfs.plugin-install-recovery.v1",
      planSha256: plan.planSha256,
      previousReceiptSha256: snapshot.receiptSha256,
      preservedReceipt,
      retryModuleIds,
      receipt,
    };
  } catch (error) {
    if (error instanceof PluginAssetError) {
      // The asset traversal wrapper can wrap a callback refusal. Restore the
      // exact review or lease failure before reporting an asset-specific error.
      assertCurrent();
      refuse(error.code, error.message);
    }
    throw error;
  } finally {
    execution.dispose();
    lock.release();
  }
}

/** Strict TLS, bounded redirects, a total deadline, and bounded response bytes. */
async function downloadPluginPayload(
  input: { url: string; sha256: string; maxBytes: number; sizeBytes?: number; hashMismatchCode: string },
  signal: AbortSignal,
): Promise<Buffer> {
  signal.throwIfAborted();
  const deadline = Date.now() + 60_000;
  const visit = async (address: string, redirects: number): Promise<Buffer> => {
    const url = new URL(address);
    if (url.protocol !== "https:" || url.username || url.password || url.hash || redirects > 5 ||
      /[\x00-\x20\x7f\\#]/.test(address) || /^https:\/\/[^/?#]*@/i.test(address)) {
      return refuse("plugin_download_refused", "Payload redirect or URL violates HTTPS policy");
    }
    const remaining = deadline - Date.now();
    if (remaining <= 0)
      return refuse("plugin_download_failed", "Payload download exceeded its deadline");
    return new Promise((accept, reject) => {
      const fail = (code = "plugin_download_failed"): void =>
        reject(
          new PluginInstallError(
            code,
            "Payload download failed or exceeded its reviewed bounds",
          ),
        );
      const request = get(
        url,
        {
          agent: false,
          rejectUnauthorized: true,
          signal,
          headers: {
            "User-Agent": "agentic_coding_flywheel_setup-agent (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)",
            "Accept-Encoding": "identity",
          },
        },
        (response) => {
          if ([301, 302, 303, 307, 308].includes(response.statusCode ?? 0)) {
            const location = response.headers.location;
            response.destroy();
            if (!location) {
              fail();
              return;
            }
            try {
              if (/[\x00-\x20\x7f\\#]/.test(location) || /^(?:[A-Za-z][A-Za-z0-9+.-]*:)?\/\/[^/?#]*@/.test(location))
                refuse("plugin_download_refused", "Payload redirect contains unsafe URL syntax");
              visit(new URL(location, url).href, redirects + 1).then(accept, reject);
            } catch (error) {
              reject(error);
            }
            return;
          }
          if (
            response.statusCode !== 200 ||
            (response.headers["content-encoding"] &&
              response.headers["content-encoding"] !== "identity")
          ) {
            response.destroy();
            fail();
            return;
          }
          const declaredLength = response.headers["content-length"];
          if (declaredLength !== undefined &&
            (!/^(?:0|[1-9][0-9]*)$/.test(declaredLength) ||
              Number(declaredLength) > input.maxBytes ||
              (input.sizeBytes !== undefined && Number(declaredLength) !== input.sizeBytes))) {
            fail(input.sizeBytes === undefined ? "plugin_download_failed" : "plugin_artifact_size_mismatch");
            response.destroy();
            return;
          }
          const exactBytes = input.sizeBytes === undefined ? undefined : Buffer.alloc(input.sizeBytes);
          const chunks: Buffer[] = [];
          let size = 0;
          response.on("data", (chunk: Buffer) => {
            const offset = size;
            size += chunk.length;
            if (size > input.maxBytes || (exactBytes && size > exactBytes.length)) {
              fail(exactBytes ? "plugin_artifact_size_mismatch" : "plugin_download_failed");
              response.destroy();
            } else if (exactBytes) chunk.copy(exactBytes, offset);
            else chunks.push(chunk);
          });
          response.once("end", () => {
            if (!response.complete || size === 0) {
              fail();
              return;
            }
            if (exactBytes && size !== exactBytes.length) {
              fail("plugin_artifact_size_mismatch");
              return;
            }
            const bytes = exactBytes ?? Buffer.concat(chunks);
            if (hash(bytes) !== input.sha256) {
              reject(
                new PluginInstallError(
                  input.hashMismatchCode,
                  "Downloaded payload does not match its reviewed digest",
                ),
              );
            } else accept(bytes);
          });
          response.once("error", () => fail());
          response.once("aborted", () => fail());
        },
      );
      const timer = setTimeout(() => request.destroy(new Error("deadline")), remaining);
      request.once("close", () => clearTimeout(timer));
      request.once("error", () => fail());
    });
  };
  return visit(input.url, 0);
}

export async function downloadPluginInstaller(action: PluginInstallAction, signal: AbortSignal): Promise<Buffer> {
  const installer = action.installer;
  if (!installer) refuse("plugin_download_refused", "File actions cannot enter installer transport");
  return downloadPluginPayload({ url: installer.url, sha256: installer.sha256, maxBytes: MAX_INSTALLER_BYTES,
    hashMismatchCode: "plugin_installer_hash_mismatch" }, signal);
}

export async function downloadPluginArtifact(action: PluginInstallAction, signal: AbortSignal): Promise<Buffer> {
  const artifact = action.artifact;
  if (!artifact || action.asset || action.installer || !isPluginReleaseArtifact(artifact))
    refuse("plugin_download_refused", "Artifact transport requires one reviewed raw HTTPS file");
  return downloadPluginPayload({ url: artifact.url, sha256: artifact.sha256, sizeBytes: artifact.sizeBytes,
    maxBytes: MAX_ARTIFACT_BYTES, hashMismatchCode: "plugin_artifact_hash_mismatch" }, signal);
}

/** Execute script bytes over stdin so another installer cannot swap a staged path. */
async function command(
  executable: string,
  args: string[],
  home: string,
  seconds: number,
  execution: ReviewExecution,
  lease: ExecutionLease,
  input?: Buffer,
): Promise<number> {
  execution.assertActive();
  const { signal } = execution;
  lease.assertHeld();
  return new Promise((accept, reject) => {
    // no-new-privs prevents setuid/file-capability elevation through execve.
    // A new session bounds group cleanup to this command, never the caller.
    const child = spawn(
      "/usr/bin/timeout",
      [
        "--signal=TERM",
        "--kill-after=2s",
        `${seconds}s`,
        "/usr/bin/setpriv",
        "--no-new-privs",
        executable,
        ...args,
      ],
      {
        cwd: home,
        env: environment(home),
        detached: true,
        stdio: ["pipe", "ignore", "ignore", lease.fd],
      },
    );
    const groupSignal = (value: NodeJS.Signals | 0): boolean => {
      if (!child.pid) return false;
      try {
        process.kill(-child.pid, value);
        return true;
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code === "ESRCH") return false;
        throw new PluginInstallError(
          "plugin_cleanup_failed",
          "Could not stop the installer process group",
        );
      }
    };
    let timedOut = false;
    let escalation: ReturnType<typeof setTimeout> | undefined;
    const cancel = (): void => {
      try {
        groupSignal("SIGTERM");
      } catch (error) {
        reject(error);
      }
      escalation ??= setTimeout(() => {
        try {
          groupSignal("SIGKILL");
        } catch (error) {
          reject(error);
        }
      }, 2000);
    };
    // Backstop /usr/bin/timeout with a direct process-group deadline so hosts
    // using uutils timeout (which can fail to SIGKILL TERM-resistant descendants)
    // still enforce bounded execution.
    const deadlineTimer = setTimeout(() => {
      timedOut = true;
      cancel();
    }, seconds * 1000);
    signal.addEventListener("abort", cancel, { once: true });
    if (signal.aborted) cancel();
    child.once("error", () => {
      signal.removeEventListener("abort", cancel);
      clearTimeout(deadlineTimer);
      if (escalation) clearTimeout(escalation);
      reject(
        new PluginInstallError(
          "plugin_execution_failed",
          "Required system execution tools are unavailable",
        ),
      );
    });
    child.once("close", async (code) => {
      signal.removeEventListener("abort", cancel);
      clearTimeout(deadlineTimer);
      if (escalation) clearTimeout(escalation);
      try {
        const lingering = groupSignal(0);
        if (lingering) {
          groupSignal("SIGTERM");
          await new Promise<void>((done) => setTimeout(done, 2000));
          groupSignal("SIGKILL");
        }
        // An entrypoint that abandons children is not a successful installer.
        accept(signal.aborted ? 130 : timedOut ? 124 : code === 0 && lingering ? 125 : (code ?? 1));
      } catch (error) {
        reject(error);
      }
    });
    child.stdin!.on("error", () => {
      /* Early exit may close stdin; exit status is authoritative. */
    });
    child.stdin!.end(input);
  });
}
/** Match the generated verifier: a later success cannot hide a required failure. */
function runPrerequisiteCheck(
  check: string,
  home: string,
  execution: ReviewExecution,
  lease: ExecutionLease,
): Promise<number> {
  return command(
    "/bin/bash",
    ["--noprofile", "--norc", "-p", "-eu", "-o", "pipefail", "-c", check],
    home,
    30,
    execution,
    lease,
  );
}

async function verify(
  action: PluginInstallAction,
  plan: PluginInstallPlan,
  home: string,
  execution: ReviewExecution,
  lease: ExecutionLease,
): Promise<boolean> {
  execution.assertActive();
  lease.assertHeld();
  const file = action.asset ?? action.artifact;
  if (file) {
    const passed = verifyPluginAsset(home, plan, file);
    execution.assertActive();
    lease.assertHeld();
    if (!passed) return false;
  }
  for (const executable of action.verify) {
    const code = await command(
        "/bin/bash",
        ["-p", "-c", 'command -v -- "$1" >/dev/null 2>&1', "acfs-plugin-check", executable],
        home,
        15,
        execution,
        lease,
      );
    execution.assertActive();
    if (code !== 0) return false;
  }
  execution.assertActive();
  return true;
}

export interface PluginInstallHealth {
  schema: "acfs.plugin-install-health.v1";
  planSha256: string;
  receiptSha256: string | null;
  receiptStatus: PluginInstallInspection["status"];
  status: "not_started" | "busy" | "interrupted" | "incomplete" | "healthy" | "unhealthy";
  healthChecked: boolean;
  prerequisites: Array<{ id: string; passed: boolean }>;
  actions: Array<{ id: string; recordedStatus: ActionState["status"]; passed: boolean }>;
}

/**
 * Opt-in live verification, not installation or recovery. Commands come only
 * from the freshly reviewed plan, never the receipt. Hold the inherited lease
 * throughout checks so installation cannot race a healthy result. No directory,
 * lock file or receipt is created, and no installer is fetched or executed.
 */
export async function checkPluginInstallPlan(
  plan: PluginInstallPlan,
  options: Pick<PluginRuntimeOptions, "home" | "signal" | "timeoutSeconds"> = {},
): Promise<PluginInstallHealth> {
  checkTarget(plan.target);
  validateRuntimePlan(plan);
  options.signal?.throwIfAborted();
  const review = pluginReviewValidityBounds(plan.trust);
  assertReviewActive(review);
  const seconds = options.timeoutSeconds ?? 120;
  if (!Number.isInteger(seconds) || seconds < 1 || seconds > 600)
    refuse("plugin_timeout_invalid", "Health-check deadline must be between 1 and 600 seconds");
  const result: PluginInstallHealth = {
    schema: "acfs.plugin-install-health.v1",
    planSha256: plan.planSha256,
    receiptSha256: null,
    receiptStatus: "not_started",
    status: "not_started",
    healthChecked: false,
    prerequisites: [],
    actions: [],
  };
  const home = options.home ?? userInfo().homedir;
  const directory = stateDirectory(home, false);
  if (!directory) return result;
  let lock: ExecutionLease;
  try {
    lock = acquireLock(directory, environment(home), false);
  } catch (error) {
    if (error instanceof PluginInstallError && error.code === "plugin_install_busy")
      return { ...result, receiptStatus: "busy", status: "busy" };
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    if (readReceiptSnapshot(directory, plan))
      refuse("plugin_state_unsafe", "Existing plugin receipt has no execution lock");
    return result;
  }
  const execution = reviewExecution(review, options.signal);
  // Bound the entire sweep, not just each command in a potentially large graph.
  const timer = setTimeout(
    () => execution.abort(
      new PluginInstallError(
        "plugin_health_timeout",
        "Plugin health verification exceeded its total deadline",
      ),
    ),
    seconds * 1000,
  );
  try {
    execution.assertActive();
    const snapshot = readReceiptSnapshot(directory, plan);
    lock.assertHeld();
    if (!snapshot) return result;
    result.receiptSha256 = snapshot.receiptSha256;
    const interrupted = Object.values(snapshot.receipt.actions).some(
      (action) => action.status === "running",
    );
    result.receiptStatus = interrupted
      ? "interrupted"
      : snapshot.receipt.status === "running"
        ? "incomplete"
        : snapshot.receipt.status;
    if (interrupted) return { ...result, status: "interrupted" };

    for (const prerequisite of plan.prerequisites) {
      let passed = true;
      for (const check of prerequisite.verify) {
        const code = await runPrerequisiteCheck(check, home, execution, lock);
        execution.assertActive();
        if (code !== 0) {
          passed = false;
          break;
        }
      }
      result.prerequisites.push({ id: prerequisite.id, passed });
    }
    for (const action of plan.actions) {
      const passed = await verify(action, plan, home, execution, lock);
      execution.assertActive();
      result.actions.push({
        id: action.id,
        recordedStatus: snapshot.receipt.actions[action.id]!.status,
        passed,
      });
    }
    execution.assertActive();
    lock.assertHeld();
    if (readReceiptSnapshot(directory, plan)?.receiptSha256 !== snapshot.receiptSha256)
      refuse("plugin_receipt_changed", "Plugin receipt changed during health verification");
    execution.assertActive();
    result.healthChecked = true;
    // Mere binary existence must never promote incomplete or failed work into
    // an installation success. Likewise, a saved success is not a health check.
    const complete =
      snapshot.receipt.status === "complete" &&
      result.actions.every((action) => action.recordedStatus === "complete");
    result.status = !complete
      ? "incomplete"
      : result.prerequisites.every((check) => check.passed) &&
          result.actions.every((check) => check.passed)
        ? "healthy"
        : "unhealthy";
    return result;
  } finally {
    clearTimeout(timer);
    execution.dispose();
    lock.release();
  }
}

/** Never accepts a plan file: production callers rebuild this from trusted inputs. */
export async function executePluginInstallPlan(
  plan: PluginInstallPlan,
  options: PluginRuntimeOptions = {},
): Promise<PluginInstallReceipt> {
  checkTarget(plan.target);
  validateRuntimePlan(plan);
  options.signal?.throwIfAborted();
  const review = pluginReviewValidityBounds(plan.trust);
  assertReviewActive(review);
  const seconds = options.timeoutSeconds ?? 900;
  if (!Number.isInteger(seconds) || seconds < 1 || seconds > 3600)
    refuse("plugin_timeout_invalid", "Installer timeout must be between 1 and 3600 seconds");
  const home = options.home ?? userInfo().homedir;
  const directory = stateDirectory(home);
  const lock = acquireLock(directory, environment(home));
  const execution = reviewExecution(review, options.signal);
  const assertCurrent = (): void => {
    execution.assertActive();
    lock.assertHeld();
  };
  try {
    assertCurrent();
    const state = readReceipt(directory, plan);
    // Own and validate every selected archive payload and destination, including
    // completed actions, before downloads, prerequisite commands or publication.
    const assets = stagePluginAssets(home, plan, options.assets);
    assertCurrent();
    const save = (): void => {
      assertCurrent();
      writeReceipt(directory, state);
      assertCurrent();
    };
    execution.assertActive();
    for (const prerequisite of plan.prerequisites) {
      for (const check of prerequisite.verify) {
        const code = await runPrerequisiteCheck(check, home, execution, lock);
        execution.assertActive();
        if (code !== 0) {
          refuse(
            "plugin_prerequisite_missing",
            `First-party prerequisite failed verification: ${prerequisite.id}`,
          );
        }
      }
    }
    const pending: PluginInstallAction[] = [];
    for (const action of plan.actions) {
      if (
        state.actions[action.id]!.status !== "complete" ||
        !(await verify(action, plan, home, execution, lock))
      ) {
        state.actions[action.id] = { status: "pending", exitCode: null };
        pending.push(action);
      }
    }
    const scripts = new Map<string, Buffer>();
    const stagingLimit = plan.actions.some((action) => action.artifact) ? MAX_COMBINED_BYTES : MAX_STAGED_BYTES;
    let totalBytes = [...assets.values()].reduce((total, bytes) => total + bytes.length, 0);
    let scriptBytes = 0;
    for (const action of pending) {
      if (action.asset) continue;
      execution.assertActive();
      if (action.artifact) {
        if (totalBytes + action.artifact.sizeBytes > stagingLimit)
          refuse("plugin_download_refused", "Selected payloads exceed the combined staging budget");
        const acquired = await reviewedDownload(action, options.downloadArtifact ?? downloadPluginArtifact, execution);
        if (!Buffer.isBuffer(acquired) || acquired.length !== action.artifact.sizeBytes || acquired.length > MAX_ARTIFACT_BYTES)
          refuse("plugin_artifact_size_mismatch", "Artifact bytes do not match the reviewed exact length");
        const bytes = Buffer.from(acquired);
        if (hash(bytes) !== action.artifact.sha256)
          refuse("plugin_artifact_hash_mismatch", "Artifact bytes do not match the reviewed digest");
        totalBytes += bytes.length;
        assets.set(action.id, bytes);
        continue;
      }
      const bytes = await reviewedDownload(action, options.download ?? downloadPluginInstaller, execution);
      if (
        bytes.length < 1 ||
        bytes.length > MAX_INSTALLER_BYTES ||
        hash(bytes) !== action.installer.sha256
      ) {
        refuse(
          "plugin_installer_hash_mismatch",
          "Installer bytes do not match the reviewed canonical digest",
        );
      }
      totalBytes += bytes.length;
      scriptBytes += bytes.length;
      if (scriptBytes > MAX_STAGED_BYTES || totalBytes > stagingLimit)
        refuse("plugin_download_refused", "Selected payloads exceed the total staging budget");
      scripts.set(action.id, Buffer.from(bytes));
    }
    // No action runs until all entrypoints, archive assets and raw artifacts are verified.
    state.executionProtocol = "inherited-lock-v1";
    state.status = "running";
    save();
    for (const action of pending) {
      state.actions[action.id] = { status: "running", exitCode: null };
      save();
      let code = 1;
      let assetPublication: PluginAssetPublication | undefined;
      try {
        if (!action.installer) {
          assertCurrent();
          publishPluginAsset(home, plan, (action.asset ?? action.artifact)!, assets.get(action.id)!, (publication) => {
            assertCurrent();
            assetPublication = publication;
            state.actions[action.id] = { status: "running", exitCode: null, assetPublication: publication };
            save();
          });
          code = 0;
        } else {
          code = await command(
            action.installer.runner === "bash" ? "/bin/bash" : "/bin/sh",
            ["-p", "-s", "--", ...action.installer.args],
            home,
            seconds,
            execution,
            lock,
            scripts.get(action.id),
          );
        }
        assertCurrent();
        const passed = code === 0 && (await verify(action, plan, home, execution, lock));
        assertCurrent();
        if (!passed)
          refuse("plugin_install_failed", `Plugin action or verification failed: ${action.id}`);
        state.actions[action.id] = { status: "complete", exitCode: 0 };
        save();
      } catch (error) {
        let failure = error;
        try {
          // Asset traversal can wrap a refusal from the publication callback.
          // Recheck authority before preserving evidence, then report its cause.
          execution.assertActive();
        } catch (authorityError) {
          failure = authorityError;
        }
        // Once journaled, keep the exact inode evidence even if expiry follows
        // linking or the completion write. Recovery must reconcile that action.
        state.actions[action.id] = assetPublication
          ? { status: "running", exitCode: null, assetPublication }
          : { status: "failed", exitCode: execution.signal.aborted ? 130 : code || 1 };
        state.status = "failed";
        // Cancellation waits for process-group cleanup, then preserves failure
        // evidence even after expiry. A lost lease still forbids any write.
        lock.assertHeld();
        writeReceipt(directory, state);
        // Preserve the installation API's caller-cancellation failure after
        // cleanup. Review expiry has its own reason and must stay specific.
        if (
          options.signal?.aborted &&
          execution.signal.reason === options.signal.reason &&
          failure === execution.signal.reason
        ) {
          refuse("plugin_install_failed", `Plugin action or verification failed: ${action.id}`);
        }
        throw failure;
      } finally {
        assets.delete(action.id);
        scripts.delete(action.id);
      }
    }
    try {
      for (const action of plan.actions) {
        if (!(await verify(action, plan, home, execution, lock))) {
          state.actions[action.id] = { status: "failed", exitCode: 1 };
          refuse("plugin_verification_failed", `Final plugin verification failed: ${action.id}`);
        }
      }
      state.status = "complete";
      save();
      return state;
    } catch (error) {
      state.status = "failed";
      lock.assertHeld();
      writeReceipt(directory, state);
      throw error;
    }
  } catch (error) {
    if (error instanceof PluginAssetError) {
      assertCurrent();
      refuse(error.code, error.message);
    }
    throw error;
  } finally {
    execution.dispose();
    lock.release();
  }
}
