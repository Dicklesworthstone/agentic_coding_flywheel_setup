import { describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { chownSync, chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { manifestAgents } from "../../../apps/web/lib/generated/manifest-agents.ts";
import {
  type AgentReadinessCommandRunner,
  type AgentReadinessFileSystem,
  type AgentReadinessReport,
  buildAgentReadinessReport,
  type CommandRunResult,
  type DirectoryEntryResult,
  type PathStatResult,
  type ReadDirResult,
  type ReadFileResult,
} from "./agent-readiness-audit.js";

type FixtureEntry =
  | { kind: "file"; content?: string; executable?: boolean; readable?: boolean }
  | { kind: "directory"; readable?: boolean };

const HOME = "/home/test";
const PATH = "/bin";
const REDACTION_SAMPLE = ["opaque", "credential", "sample"].join("-");
const PROVIDERS = ["claude", "codex", "agy"] as const;
const AUDIT_SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "agent-readiness-audit.ts");

function fixtureChildKind(
  entryPath: string,
  directPath: string,
  directEntry: FixtureEntry | undefined,
  child: FixtureEntry,
): DirectoryEntryResult["kind"] {
  if (directEntry?.kind === "file") {
    return "file";
  }
  if (directEntry?.kind === "directory" || entryPath !== directPath) {
    return "directory";
  }
  if (child.kind === "file") {
    return "file";
  }
  return "directory";
}

class FixtureFileSystem implements AgentReadinessFileSystem {
  private readonly entries: Map<string, FixtureEntry>;

  constructor(entries: Record<string, FixtureEntry>) {
    this.entries = new Map(Object.entries(entries).map(([path, entry]) => [resolve(path), entry]));
  }

  stat(path: string): PathStatResult {
    const key = resolve(path);
    const entry = this.entries.get(key);
    if (entry?.kind === "file") {
      if (entry.readable === false) {
        return { kind: "unreadable", detail: "permission denied" };
      }
      return { kind: "file", executable: Boolean(entry.executable) };
    }
    if (entry?.kind === "directory") {
      if (entry.readable === false) {
        return { kind: "unreadable", detail: "permission denied" };
      }
      return { kind: "directory" };
    }
    return this.hasChildren(key) ? { kind: "directory" } : { kind: "missing" };
  }

  readFile(path: string): ReadFileResult {
    const key = resolve(path);
    const entry = this.entries.get(key);
    if (!entry) return { kind: "missing" };
    if (entry.kind !== "file" || entry.readable === false) {
      return { kind: "unreadable", detail: "permission denied" };
    }
    return { kind: "ok", content: entry.content ?? "" };
  }

  readDir(path: string): ReadDirResult {
    const key = resolve(path);
    const entry = this.entries.get(key);
    if (entry?.kind === "file") {
      return { kind: "unreadable", detail: "not a directory" };
    }
    if (entry?.kind === "directory" && entry.readable === false) {
      return { kind: "unreadable", detail: "permission denied" };
    }

    const children = new Map<string, DirectoryEntryResult>();
    const prefix = `${key}/`;
    for (const [entryPath, child] of this.entries) {
      if (!entryPath.startsWith(prefix)) continue;
      const rest = entryPath.slice(prefix.length);
      const [name] = rest.split("/");
      if (!name) continue;
      const directPath = `${prefix}${name}`;
      const directEntry = this.entries.get(directPath);
      const kind = fixtureChildKind(entryPath, directPath, directEntry, child);
      children.set(name, { name, kind });
    }

    if (!entry && children.size === 0) return { kind: "missing" };
    return {
      kind: "ok",
      entries: Array.from(children.values()).sort((a, b) => a.name.localeCompare(b.name)),
    };
  }

  private hasChildren(path: string): boolean {
    const prefix = `${path}/`;
    for (const entryPath of this.entries.keys()) {
      if (entryPath.startsWith(prefix)) return true;
    }
    return false;
  }
}

class FixtureCommandRunner implements AgentReadinessCommandRunner {
  run(commandPath: string): CommandRunResult {
    return {
      status: 0,
      stdout: `${commandPath.split("/").at(-1)} 1.2.3\n`,
      stderr: "",
    };
  }
}

function executable(path: string): FixtureEntry {
  return { kind: "file", executable: true, content: "#!/usr/bin/env bash\n" };
}

function jsonFile(value: unknown): FixtureEntry {
  return { kind: "file", content: JSON.stringify(value) };
}

function textFile(value: string): FixtureEntry {
  return { kind: "file", content: value };
}

function antigravitySettings(overrides: Record<string, unknown> = {}): Record<string, unknown> {
  return {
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
    ...overrides,
  };
}

function profile(provider: string, name: string): Record<string, FixtureEntry> {
  return {
    [`${HOME}/.local/share/caam/profiles/${provider}/${name}/profile.json`]: jsonFile({
      name,
      provider,
      auth_mode: "oauth",
    }),
  };
}

function baseEntries(): Record<string, FixtureEntry> {
  return {
    "/bin/claude": executable("/bin/claude"),
    "/bin/codex": executable("/bin/codex"),
    "/bin/agy": executable("/bin/agy"),
    "/bin/caam": executable("/bin/caam"),
    [`${HOME}/.claude/.credentials.json`]: jsonFile({
      claudeAiOauth: { accessToken: REDACTION_SAMPLE },
    }),
    [`${HOME}/.codex/auth.json`]: jsonFile({ tokens: { access_token: REDACTION_SAMPLE } }),
    [`${HOME}/.gemini/antigravity-cli/settings.json`]: jsonFile(antigravitySettings()),
    [`${HOME}/.gemini/antigravity-cli/antigravity-oauth-token`]: textFile(REDACTION_SAMPLE),
    [`${HOME}/.config/caam/config.json`]: jsonFile({
      default_profiles: {
        claude: "work",
        codex: "work",
        agy: "work",
      },
    }),
    ...profile("claude", "work"),
    ...profile("codex", "work"),
    ...profile("agy", "work"),
  };
}

function reportFor(entries: Record<string, FixtureEntry>) {
  return buildAgentReadinessReport({
    home: HOME,
    env: {
      HOME,
      PATH,
    },
    pathEntries: [PATH],
    fileSystem: new FixtureFileSystem(entries),
    commandRunner: new FixtureCommandRunner(),
    generatedAt: "2026-01-01T00:00:00Z",
  });
}

function scopedFileSystem(entries: Record<string, FixtureEntry>, selectedModules: string[]) {
  return Object.assign(new FixtureFileSystem(entries), {
    loadInstallationPolicy: () => ({ mode: "safe" as const, checkpoint: true, selectedModules: new Set(selectedModules) }),
  });
}

function writeRealFile(path: string, content: string, executableFile = false): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
  if (executableFile) {
    chmodSync(path, 0o755);
  }
}

function createCliFixture() {
  const root = mkdtempSync(join(tmpdir(), "acfs-agent-readiness-"));
  const home = join(root, "home");
  const bin = join(root, "bin");
  const secret = `${REDACTION_SAMPLE}-cli`;

  mkdirSync(home, { recursive: true });
  mkdirSync(bin, { recursive: true });
  // A ready agent must be a host-native executable: script launchers grade as
  // unverified (warn) on Linux. The running Bun binary is native on every host,
  // and the CLI runs below pass --no-version, so these are never executed.
  for (const command of ["claude", "codex", "agy", "caam"]) {
    symlinkSync(process.execPath, join(bin, command));
  }

  writeRealFile(
    join(home, ".claude", ".credentials.json"),
    JSON.stringify({
      claudeAiOauth: { accessToken: secret },
    }),
  );
  writeRealFile(
    join(home, ".codex", "auth.json"),
    JSON.stringify({
      tokens: { access_token: secret },
    }),
  );
  writeRealFile(
    join(home, ".gemini", "antigravity-cli", "settings.json"),
    JSON.stringify({
      ...antigravitySettings(),
    }),
  );
  writeRealFile(join(home, ".gemini", "antigravity-cli", "antigravity-oauth-token"), secret);
  writeRealFile(
    join(home, ".config", "caam", "config.json"),
    JSON.stringify({
      default_profiles: {
        claude: "work",
        codex: "work",
        agy: "work",
      },
    }),
  );
  for (const provider of PROVIDERS) {
    writeRealFile(
      join(home, ".local", "share", "caam", "profiles", provider, "work", "profile.json"),
      JSON.stringify({ name: "work", provider, auth_mode: "oauth", token: secret }),
    );
  }

  return { root, home, bin, secret };
}

function runAuditCli(
  fixture: ReturnType<typeof createCliFixture>,
  args: string[],
  env: Record<string, string | undefined> = {},
  timeoutMs?: number,
) {
  return spawnSync(
    process.execPath,
    [AUDIT_SCRIPT, ...args, "--home", fixture.home, "--path", fixture.bin],
    {
      encoding: "utf8",
      timeout: timeoutMs,
      killSignal: "SIGKILL",
      env: {
        HOME: fixture.home,
        PATH: fixture.bin,
        ...env,
      },
    },
  );
}

function parseCliJsonReport(stdout: string): AgentReadinessReport {
  try {
    return JSON.parse(stdout) as AgentReadinessReport;
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new Error(`agent readiness CLI emitted invalid JSON: ${detail}`);
  }
}

describe("readiness probe lifecycle", () => {
  function probeFixture(source: string) {
    const fixture = createCliFixture();
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({
      mode: "safe",
      module_selection: { schema_version: 1, selected_modules: ["agents.claude"] },
    }));
    writeRealFile(join(fixture.home, ".local", "bin", "claude"), source, true);
    return fixture;
  }

  function processIsLive(pid: number): boolean {
    try {
      const state = readFileSync("/proc/" + pid + "/stat", "utf8");
      // A killed orphan may briefly remain a zombie until its adopter reaps it.
      return !["Z", "X"].includes(state.slice(state.lastIndexOf(")") + 2).split(" ")[0]!);
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === "ENOENT") return false;
      throw error;
    }
  }

  function stopFixtureProcess(path: string): void {
    if (!existsSync(path)) return;
    const pid = Number(readFileSync(path, "utf8"));
    if (!Number.isSafeInteger(pid) || pid <= 1) return;
    try {
      if (!processIsLive(pid)) return;
      // A recorded PID can outlive its process. Never signal a reused PID
      // unless its command line still names this unique fixture executable.
      const command = readFileSync("/proc/" + pid + "/cmdline", "utf8").split("\0");
      if (!command.includes(join(dirname(path), "home", ".local", "bin", "claude"))) return;
      process.kill(pid, "SIGKILL");
    } catch (error) {
      if (!["ENOENT", "ESRCH"].includes((error as NodeJS.ErrnoException).code ?? "")) throw error;
    }
  }

  // Exercise the runtime-version boundary while keeping the actual provider
  // launch path real. Restore the process metadata before another test runs.
  function withReportedBunVersion<T>(version: string, inspect: () => T): T {
    const descriptor = Object.getOwnPropertyDescriptor(process, "versions");
    if (!descriptor) throw new Error("Runtime versions descriptor is unavailable");
    Object.defineProperty(process, "versions", {
      configurable: true, enumerable: descriptor.enumerable,
      value: { ...process.versions, bun: version },
    });
    try {
      return inspect();
    } finally {
      Object.defineProperty(process, "versions", descriptor);
    }
  }

  test("refuses unsupported Bun probes before providers run and preserves metadata and injected runners", () => {
    if (process.platform !== "linux") return;
    const source = "#!/bin/sh\necho ran >> \"$ACFS_READINESS_TEST_MARKER\"\necho probe-fixture-1.2.3\n";
    const fixture = probeFixture(source);
    const marker = join(fixture.root, "provider-called");
    writeRealFile(join(fixture.home, ".local", "bin", "caam"), source, true);
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.claude", "stack.caam"] },
    }));
    const options = {
      home: fixture.home, pathEntries: [fixture.bin],
      env: { HOME: fixture.home, PATH: fixture.bin, ACFS_READINESS_TEST_MARKER: marker },
    };
    for (const version of ["0.9.0", "1.3.99", "1.4.0-canary", REDACTION_SAMPLE]) {
      withReportedBunVersion(version, () => {
        const report = buildAgentReadinessReport(options);
        expect(report.ok).toBe(false);
        expect(report.tools.map((tool) => tool.id)).toEqual(["claude", "caam"]);
        for (const tool of report.tools) {
          expect(tool.cli.status).toBe("fail");
          expect(tool.cli.versionProbe).toEqual({ status: "failed", exitCode: null });
          expect(tool.cli.detail).toContain("Bun 1.4 or newer");
          expect(tool.cli.detail).toContain("upgrade Bun");
          expect(tool.nextActions).toEqual([tool.cli.detail]);
        }
        expect(existsSync(marker)).toBe(false);
        expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
      });
    }
    withReportedBunVersion("1.3.99", () => {
      const metadata = buildAgentReadinessReport({ ...options, collectVersions: false });
      expect(metadata.ok).toBe(true);
      expect(metadata.tools.every((tool) => tool.cli.versionProbe === undefined)).toBe(true);
      const calls: string[] = [];
      const injected = buildAgentReadinessReport({
        ...options, commandRunner: { run(path) {
          calls.push(path);
          return { status: 0, stdout: "probe-fixture-1.2.3", stderr: "" };
        } },
      });
      expect(injected.ok).toBe(true);
      expect(calls).toEqual([
        join(fixture.home, ".local", "bin", "claude"), join(fixture.home, ".local", "bin", "caam"),
      ]);
      expect(existsSync(marker)).toBe(false);
    });
    const supported = withReportedBunVersion("1.4.0", () => buildAgentReadinessReport(options));
    expect(supported.ok).toBe(true);
    expect(supported.tools.every((tool) => tool.cli.versionProbe?.status === "passed")).toBe(true);
    expect(readFileSync(marker, "utf8").trim().split("\n")).toEqual(["ran", "ran"]);
  }, 30000);

  test("unsupported Bun also refuses AGY configuration probes when version probes are disabled", () => {
    if (process.platform !== "linux") return;
    const fixture = createCliFixture();
    const marker = join(fixture.root, "configuration-called");
    const settings = join(fixture.home, ".gemini", "antigravity-cli", "settings.json");
    const before = readFileSync(settings, "utf8");
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.antigravity"] },
    }));
    // Exercise the real launcher binding, with a marker at its interpreter.
    writeRealFile(join(fixture.bin, "python3"), "#!/bin/sh\necho ran > \"$ACFS_READINESS_TEST_MARKER\"\n", true);
    writeRealFile(join(fixture.home, ".local", "bin", "agy-locked"),
      readFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), "utf8"), true);
    copyFileSync(join(fixture.home, ".local/bin/agy-locked"), join(fixture.home, ".local/bin/agy"));
    const report = withReportedBunVersion("1.3.99", () => buildAgentReadinessReport({
      home: fixture.home, pathEntries: [fixture.bin], collectVersions: false,
      env: { HOME: fixture.home, PATH: fixture.bin, ACFS_READINESS_TEST_MARKER: marker },
    }));
    expect(report.ok).toBe(false);
    expect(report.tools).toHaveLength(1);
    expect(report.tools[0]?.cli.versionProbe).toBeUndefined();
    expect(report.tools[0]?.config?.status).toBe("fail");
    expect(report.tools[0]?.config?.detail).toContain("upgrade Bun");
    expect(report.tools[0]?.nextActions).toEqual([report.tools[0]?.config?.detail]);
    expect(existsSync(marker)).toBe(false);
    expect(readFileSync(settings, "utf8")).toBe(before);
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  }, 15000);

  test("preserves successful, nonzero and failed-start probe contracts", () => {
    if (process.platform !== "linux") return;
    const scenarios = [
      { source: "#!/bin/sh\necho probe-fixture-1.2.3\n", status: 0, exitCode: 0 },
      { source: "#!/bin/sh\necho " + REDACTION_SAMPLE + " >&2\nexit 23\n", status: 1, exitCode: 23 },
      { source: "#!/acfs-readiness-fixture/missing-interpreter\n", status: 1, exitCode: null },
    ];
    for (const scenario of scenarios) {
      const fixture = probeFixture(scenario.source);
      const audit = runAuditCli(fixture, ["--json"], {}, 8000);
      expect(audit.status).toBe(scenario.status);
      const report = parseCliJsonReport(audit.stdout);
      expect(report.tools).toHaveLength(1);
      expect(report.tools[0]?.cli.versionProbe?.exitCode).toBe(scenario.exitCode);
      expect(report.ok).toBe(scenario.status === 0);
      if (scenario.status === 0) {
        expect(report.tools[0]?.cli.version).toBe("probe-fixture-1.2.3");
      } else {
        expect(report.tools[0]?.cli.status).toBe("fail");
        expect(report.tools[0]?.cli.version).toBeUndefined();
      }
      expect(audit.stdout).not.toContain(REDACTION_SAMPLE);
    }
  }, 30000);

  for (const scenario of [
    "timeout", "exit-with-pipes", "exit-without-pipes", "nonzero-without-pipes", "output-limit",
  ]) {
    test("stops real probe descendants after " + scenario, async () => {
      if (process.platform !== "linux") return;
      const fixture = probeFixture(`#!/usr/bin/python3
import os
import signal
import sys
import time

if sys.argv[1:] != ["--version"]:
    sys.exit(97)
scenario = os.environ["ACFS_READINESS_TEST_SCENARIO"]
parent_file = os.environ["ACFS_READINESS_TEST_PARENT"]
child_file = os.environ["ACFS_READINESS_TEST_CHILD"]
with open(parent_file, "w") as stream:
    stream.write(str(os.getpid()))
signal.signal(signal.SIGTERM, signal.SIG_IGN)
child = os.fork()
if child == 0:
    if scenario.endswith("without-pipes"):
        sink = os.open(os.devnull, os.O_WRONLY)
        os.dup2(sink, 1)
        os.dup2(sink, 2)
        os.close(sink)
    with open(child_file, "w") as stream:
        stream.write(str(os.getpid()))
    while True:
        time.sleep(10)
while not os.path.exists(child_file) or os.stat(child_file).st_size == 0:
    time.sleep(0.005)
if scenario == "timeout":
    while True:
        time.sleep(10)
if scenario == "output-limit":
    chunk = os.environ["ACFS_READINESS_TEST_SECRET"].encode() * 10000
    # Enough to exceed the 1 MiB cap, but bounded even if that cap regresses.
    for _ in range(16):
        os.write(1, chunk)
    while True:
        time.sleep(10)
if scenario == "nonzero-without-pipes":
    print(os.environ["ACFS_READINESS_TEST_SECRET"], file=sys.stderr, flush=True)
    os._exit(23)
print("probe-fixture-1.2.3", flush=True)
os._exit(0)
`);
      const parentPath = join(fixture.root, "probe-parent.pid");
      const childPath = join(fixture.root, "probe-child.pid");
      try {
        const start = Date.now();
        // The independent audit-process deadline also catches a broken sync
        // runtime that never returns while a descendant holds an output pipe.
        const audit = runAuditCli(fixture, ["--json"], {
          ACFS_READINESS_TEST_SCENARIO: scenario,
          ACFS_READINESS_TEST_PARENT: parentPath,
          ACFS_READINESS_TEST_CHILD: childPath,
          ACFS_READINESS_TEST_SECRET: REDACTION_SAMPLE,
        }, 8000);
        expect(Date.now() - start).toBeLessThan(7000);
        expect(audit.status).toBe(1);
        const report = parseCliJsonReport(audit.stdout);
        expect(report.ok).toBe(false);
        expect(report.tools).toHaveLength(1);
        expect(report.tools[0]?.cli.status).toBe("fail");
        expect(report.tools[0]?.cli.version).toBeUndefined();
        expect(audit.stdout).not.toContain(REDACTION_SAMPLE);
        const parentPid = Number(readFileSync(parentPath, "utf8"));
        const childPid = Number(readFileSync(childPath, "utf8"));
        expect(Number.isSafeInteger(childPid) && childPid > 1).toBe(true);
        for (let attempt = 0; attempt < 25 && processIsLive(childPid); attempt += 1) {
          await Bun.sleep(20);
        }
        expect(processIsLive(parentPid)).toBe(false);
        expect(processIsLive(childPid)).toBe(false);
      } finally {
        // A failing regression must not itself leave fixture processes alive.
        stopFixtureProcess(childPath);
        stopFixtureProcess(parentPath);
      }
    }, 15000);
  }
});

describe("agent readiness audit", () => {
  test("passes authenticated fixture without leaking secret values", () => {
    const report = reportFor(baseEntries());

    expect(report.ok).toBe(true);
    expect(report.summary.fail).toBe(0);
    const toolsById = Object.fromEntries(report.tools.map((tool) => [tool.id, tool]));
    for (const provider of PROVIDERS) {
      const tool = toolsById[provider];
      expect(tool?.status).toBe("pass");
      expect(tool?.auth?.status).toBe("pass");
    }
    expect(report.tools.find((item) => item.id === "caam")?.status).toBe("pass");
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  });

  test("CLI JSON and human output preserve readiness states without leaking secrets", () => {
    const fixture = createCliFixture();
    const envSecret = `${fixture.secret}-env`;

    const jsonRun = runAuditCli(fixture, ["--json", "--no-version"], {
      OPENAI_API_KEY: envSecret,
    });

    expect(jsonRun.status).toBe(0);
    const report = parseCliJsonReport(jsonRun.stdout);
    expect(report.ok).toBe(true);
    expect(report.summary).toEqual({ pass: 4, warn: 0, fail: 0, unknown: 0 });
    expect(report.tools.map((tool) => [tool.id, tool.status])).toEqual([
      ["claude", "pass"],
      ["codex", "pass"],
      ["agy", "pass"],
      ["caam", "pass"],
    ]);
    expect(jsonRun.stdout).not.toContain(fixture.secret);
    expect(jsonRun.stdout).not.toContain(envSecret);

    const humanRun = runAuditCli(fixture, ["--no-version"], {
      OPENAI_API_KEY: envSecret,
    });

    expect(humanRun.status).toBe(0);
    expect(humanRun.stdout).toContain("ACFS agent readiness audit");
    expect(humanRun.stdout).toContain("Summary: pass=4 warn=0 unknown=0 fail=0");
    expect(humanRun.stdout).toContain("[PASS] Claude Code (claude)");
    expect(humanRun.stdout).toContain("[PASS] Codex CLI (codex)");
    expect(humanRun.stdout).toContain("[PASS] Antigravity CLI (agy)");
    expect(humanRun.stdout).toContain("[PASS] Coding Agent Account Manager (caam)");
    expect(humanRun.stdout).not.toContain(fixture.secret);
    expect(humanRun.stdout).not.toContain(envSecret);
    expect(fixture.root).toContain("acfs-agent-readiness-");
  });

  for (const [name, relativePath, toolId, component] of [
    ["auth", ".claude/.credentials.json", "claude", "auth"],
    ["config", ".claude/settings.json", "claude", "config"],
    ["CAAM profile", ".local/share/caam/profiles/claude/work/profile.json", "caam", "profiles"],
  ] as const) {
    const fifoTest = process.platform === "win32" ? test.skip : test;
    fifoTest("rejects a FIFO " + name + " file without waiting for a writer", () => {
      const fixture = createCliFixture();
      const path = join(fixture.home, relativePath);
      if (existsSync(path)) renameSync(path, path + ".regular");
      const fifo = spawnSync("/usr/bin/mkfifo", [path], { encoding: "utf8" });
      expect(fifo.status).toBe(0);
      // An external deadline makes a regression fail instead of hanging the
      // suite. --no-version must also finish: this is file inspection only.
      const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
      expect(result.error).toBeUndefined();
      expect(result.signal).toBeNull();
      const tool = parseCliJsonReport(result.stdout).tools.find((item) => item.id === toolId);
      const probe = component === "profiles" ? tool?.caam?.profiles : tool?.[component];
      expect(probe?.status).toBe(component === "profiles" ? "fail" : "unknown");
      expect(probe?.detail).toContain(component === "profiles" ? "regular metadata file" : "expected a regular file");
      expect(result.stdout).not.toContain(fixture.secret);
      expect(statSync(path).isFIFO()).toBe(true);
    });
  }

  test("accepts a complete config at the byte limit and refuses one byte more", () => {
    const fixture = createCliFixture();
    const path = join(fixture.home, ".claude.json");
    const limit = 4 * 1024 * 1024;
    const json = JSON.stringify({ privateSessionValue: fixture.secret });
    const atLimit = json + " ".repeat(limit - Buffer.byteLength(json));
    writeRealFile(path, atLimit);
    const accepted = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(accepted.error).toBeUndefined();
    expect(parseCliJsonReport(accepted.stdout).tools.find((tool) => tool.id === "claude")?.config?.status).toBe("pass");
    expect(accepted.stdout).not.toContain(fixture.secret);

    writeFileSync(path, atLimit + " ");
    const refused = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(refused.error).toBeUndefined();
    const config = parseCliJsonReport(refused.stdout).tools.find((tool) => tool.id === "claude")?.config;
    expect(config?.status).toBe("unknown");
    expect(config?.detail).toContain("4194304-byte readiness limit");
    expect(refused.stdout).not.toContain(fixture.secret);
    expect(statSync(path).size).toBe(limit + 1);
  }, 10000);

  test("preserves ordinary symlinked credentials and settings without revealing their values", () => {
    const fixture = createCliFixture();
    const credentials = join(fixture.home, ".claude/.credentials.json");
    const shared = join(fixture.home, "shared-credentials.json");
    renameSync(credentials, shared);
    symlinkSync(shared, credentials);
    const settings = join(fixture.home, ".claude/settings.json");
    const sharedSettings = join(fixture.home, "shared-settings.json");
    writeRealFile(sharedSettings, JSON.stringify({ privateSetting: fixture.secret }));
    symlinkSync(sharedSettings, settings);
    const before = readFileSync(shared, "utf8");
    const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(result.error).toBeUndefined();
    const claude = parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "claude");
    expect(claude?.auth?.status).toBe("pass");
    expect(claude?.config?.status).toBe("pass");
    expect(readFileSync(shared, "utf8")).toBe(before);
    expect(result.stdout).not.toContain(fixture.secret);
  });

  test("audits the active Claude profile without using or rejecting dormant default files", () => {
    const fixture = createCliFixture();
    const profile = join(fixture.home, "Claude profiles", "work");
    const credentials = join(profile, ".credentials.json");
    const settings = join(profile, "settings.json");
    const session = join(profile, ".claude.json");
    const files = new Map<string, string>([
      [credentials, JSON.stringify({ claudeAiOauth: { accessToken: fixture.secret } })],
      [settings, JSON.stringify({ privateSetting: fixture.secret })],
      [session, JSON.stringify({ privateSessionValue: fixture.secret })],
      ...[".claude/.credentials.json", ".claude/settings.json", ".claude.json",
        ".config/claude/settings.json", ".config/claude-code/settings.json",
        ".config/claude-code/auth.json"].map((path): [string, string] =>
        [join(fixture.home, path), `{broken-${fixture.secret}`]),
    ]);
    for (const [path, value] of files) writeRealFile(path, value);
    const before = new Map([...files].map(([path, value]) => [path, { value, mtime: statSync(path).mtimeMs }]));
    // An explicit profile remains authoritative for both absolute and
    // caller-relative paths; spaces must not split the selector.
    for (const selector of [profile, relative(process.cwd(), profile), "~/Claude profiles/work"]) {
      const result = runAuditCli(fixture, ["--json", "--no-version"], { CLAUDE_CONFIG_DIR: selector });
      expect(result.status).toBe(0);
      const claude = parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "claude");
      expect(claude?.auth?.status).toBe("pass");
      expect(claude?.auth?.paths).toEqual([credentials, join(profile, "auth.json")]);
      expect(claude?.config?.status).toBe("pass");
      expect(claude?.config?.paths).toEqual([session, settings]);
      expect(result.stdout).not.toContain(fixture.secret);
    }
    for (const [path, snapshot] of before) {
      expect(readFileSync(path, "utf8")).toBe(snapshot.value);
      expect(statSync(path).mtimeMs).toBe(snapshot.mtime);
    }
  });

  for (const [name, component] of [
    [".credentials.json", "auth"], ["auth.json", "auth"],
    ["settings.json", "config"], [".claude.json", "config"],
  ] as const) {
    test(`rejects malformed active Claude ${name} despite healthy default files`, () => {
      const fixture = createCliFixture();
      const profile = join(fixture.home, "active Claude profile");
      const path = join(profile, name);
      const malformed = `{broken-${fixture.secret}`;
      writeRealFile(join(profile, ".credentials.json"), JSON.stringify({
        claudeAiOauth: { accessToken: fixture.secret },
      }));
      writeRealFile(path, malformed);
      const result = runAuditCli(fixture, ["--json", "--no-version"], { CLAUDE_CONFIG_DIR: profile });
      expect(result.status).toBe(1);
      const claude = parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "claude");
      expect(claude?.[component]?.status).toBe("fail");
      expect(claude?.[component]?.detail).toContain("malformed JSON");
      expect(claude?.[component]?.detail).toContain(`$HOME/active Claude profile/${name}`);
      expect(result.stdout).not.toContain(fixture.secret);
      expect(readFileSync(path, "utf8")).toBe(malformed);
    });
  }

  test("missing active Claude credentials never borrow the default account's authentication", () => {
    const fixture = createCliFixture();
    const profile = join(fixture.home, "new Claude profile");
    const result = runAuditCli(fixture, ["--json", "--no-version"], { CLAUDE_CONFIG_DIR: profile });
    expect(result.status).toBe(0);
    const claude = parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "claude");
    expect(claude?.auth?.status).toBe("warn");
    expect(claude?.auth?.paths).toEqual([join(profile, ".credentials.json"), join(profile, "auth.json")]);
    expect(existsSync(profile)).toBe(false);
    // An empty selector still means the normal account configuration.
    const defaultRun = runAuditCli(fixture, ["--json", "--no-version"], { CLAUDE_CONFIG_DIR: "" });
    expect(defaultRun.status).toBe(0);
    expect(parseCliJsonReport(defaultRun.stdout).tools.find((tool) => tool.id === "claude")?.auth?.status).toBe("pass");
  });

  test("public audit wrapper resolves active Claude profiles relative to the caller's project", () => {
    const fixture = createCliFixture();
    const caller = join(fixture.root, "caller project");
    const profile = join(caller, "Claude profile");
    const credentials = join(profile, ".credentials.json");
    const settings = join(profile, "settings.json");
    writeRealFile(credentials, JSON.stringify({ claudeAiOauth: { accessToken: fixture.secret } }));
    writeRealFile(settings, JSON.stringify({ privateSetting: fixture.secret }));
    const wrapper = resolve(dirname(AUDIT_SCRIPT), "../../../scripts/agent-readiness-audit.sh");
    const inspect = () => spawnSync("/bin/bash", [wrapper, "--json", "--no-version",
      "--home", fixture.home, "--path", fixture.bin], {
      encoding: "utf8", cwd: caller, timeout: 4000, killSignal: "SIGKILL",
      env: { HOME: fixture.home, PATH: `${dirname(process.execPath)}:/usr/bin:/bin`,
        CLAUDE_CONFIG_DIR: "Claude profile" },
    });
    const accepted = inspect();
    expect(accepted.status).toBe(0);
    const claude = parseCliJsonReport(accepted.stdout).tools.find((tool) => tool.id === "claude");
    expect(claude?.auth?.status).toBe("pass");
    expect(claude?.auth?.paths).toEqual([credentials, join(profile, "auth.json")]);
    expect(claude?.config?.paths).toContain(settings);
    const malformed = `{broken-${fixture.secret}`;
    writeFileSync(settings, malformed);
    const rejected = inspect();
    expect(rejected.status).toBe(1);
    expect(parseCliJsonReport(rejected.stdout).tools.find((tool) => tool.id === "claude")?.config?.status).toBe("fail");
    expect(rejected.stdout).not.toContain(fixture.secret);
    expect(readFileSync(settings, "utf8")).toBe(malformed);
  });

  test("public audit and rehearsal wrappers ignore caller Bun preloads and environment files", () => {
    const fixture = createCliFixture();
    const caller = join(fixture.root, "caller project");
    const marker = join(caller, "unexpected-preload");
    writeRealFile(join(caller, "bunfig.toml"), 'preload = ["./preload.ts"]\n');
    writeRealFile(join(caller, "preload.ts"),
      `import { writeFileSync } from "node:fs"; writeFileSync(${JSON.stringify(marker)}, "preloaded");\n`);
    // A project .env must not replace the account checkpoint during audit.
    writeRealFile(join(caller, ".env"), `ACFS_STATE_FILE=${JSON.stringify(join(caller, "missing-checkpoint.json"))}\n`);
    const wrapper = resolve(dirname(AUDIT_SCRIPT), "../../../scripts/agent-readiness-audit.sh");
    const invoke = (args: string[]) => spawnSync("/bin/bash", [wrapper, ...args], {
      encoding: "utf8", cwd: caller, timeout: 4000, killSignal: "SIGKILL",
      env: { HOME: fixture.home, PATH: `${dirname(process.execPath)}:/usr/bin:/bin` },
    });
    const audit = invoke(["--json", "--no-version", "--home", fixture.home, "--path", fixture.bin]);
    expect(existsSync(marker)).toBe(false);
    expect(audit.status).toBe(0);
    expect(parseCliJsonReport(audit.stdout).policyError).toBeUndefined();
    expect(parseCliJsonReport(audit.stdout).tools.find((tool) => tool.id === "claude")?.auth?.status).toBe("pass");
    const rehearsal = invoke(["--rehearse", "--profile", "claude:work", "--json", "--output", "evidence.json"]);
    expect(existsSync(marker)).toBe(false);
    expect(rehearsal.status).toBe(0);
    expect(JSON.parse(rehearsal.stdout).executed).toBe(false);
    expect(JSON.parse(readFileSync(join(caller, "evidence.json"), "utf8")).executed).toBe(false);
  });

  test("rejects invalid active Claude profile selectors before running provider probes", () => {
    const fs = scopedFileSystem(baseEntries(), ["agents.claude"]);
    let calls = 0;
    for (const selector of ["/", "private\nprofile", "private\rprofile", "private\u001bprofile", "private\0profile"]) {
      const report = buildAgentReadinessReport({
        home: HOME, env: { CLAUDE_CONFIG_DIR: selector }, pathEntries: [PATH], fileSystem: fs,
        commandRunner: { run() { calls += 1; throw new Error("unexpected provider probe"); } },
      });
      expect(report.ok).toBe(false);
      expect(report.tools).toEqual([]);
      expect(report.policyError).toContain("CLAUDE_CONFIG_DIR");
      if (selector !== "/") expect(JSON.stringify(report)).not.toContain(JSON.stringify(selector).slice(1, -1));
    }
    expect(calls).toBe(0);
    // An intentionally omitted agent's unused selector cannot block the
    // selected installation's readiness audit.
    const omitted = buildAgentReadinessReport({
      home: HOME, env: { CLAUDE_CONFIG_DIR: "private\nprofile" },
      fileSystem: scopedFileSystem(baseEntries(), ["base.system"]),
    });
    expect(omitted.ok).toBe(true);
    expect(omitted.tools).toEqual([]);
  });

  test("refuses directories as config files without including raw filesystem errors", () => {
    const fixture = createCliFixture();
    mkdirSync(join(fixture.home, ".claude/settings.json"));
    const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(result.error).toBeUndefined();
    const config = parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "claude")?.config;
    expect(config?.status).toBe("unknown");
    expect(config?.detail).toContain("expected a regular file");
    expect(config?.detail).not.toContain(fixture.home);
    expect(result.stdout).not.toContain(fixture.secret);
  });

  (process.platform === "win32" ? test.skip : test)("refuses a symlink to a device instead of interpreting its bytes as config", () => {
    const fixture = createCliFixture();
    symlinkSync("/dev/null", join(fixture.home, ".claude/settings.json"));
    const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(result.error).toBeUndefined();
    const config = parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "claude")?.config;
    expect(config?.status).toBe("unknown");
    expect(config?.detail).toContain("expected a regular file");
  });

  test("launcher capability inspection reads a bounded prefix of a large regular file", () => {
    const fixture = createCliFixture();
    const launcher = join(fixture.home, ".local/bin/agy-locked");
    const header = "#!/bin/sh\nPRINT_MODEL_CONFIG_FLAG='--acfs-print-config'\n";
    writeRealFile(launcher, header + "#".repeat(4 * 1024 * 1024), true);
    const settings = antigravitySettings({ effort: "high" });
    writeRealFile(join(fixture.home, ".gemini/antigravity-cli/settings.json"), JSON.stringify(settings));
    const calls: string[] = [];
    const report = buildAgentReadinessReport({
      home: fixture.home,
      env: {},
      pathEntries: [fixture.bin],
      collectVersions: false,
      commandRunner: {
        run(path, args) {
          calls.push(path);
          expect(path).toBe(launcher);
          expect(args).toEqual(["--acfs-print-config"]);
          return { status: 0, stderr: "", stdout: JSON.stringify({
            model: settings.model, effort: "high", allowCallerModel: false,
            settingsByMode: { vibe: settings },
          }) };
        },
      },
    });
    expect(report.tools.find((tool) => tool.id === "agy")?.config?.status).toBe("pass");
    expect(calls).toEqual([launcher]);
  });

  test("warns when a CLI is present but auth is missing", () => {
    const entries = baseEntries();
    delete entries[`${HOME}/.codex/auth.json`];

    const report = reportFor(entries);
    const codex = report.tools.find((item) => item.id === "codex");

    expect(report.ok).toBe(true);
    expect(codex?.status).toBe("warn");
    expect(codex?.auth?.status).toBe("warn");
    expect(codex?.nextActions.join("\n")).toContain("codex");
  });

  test("fails malformed auth or config JSON", () => {
    const entries = baseEntries();
    entries[`${HOME}/.codex/auth.json`] = { kind: "file", content: "{not-json" };

    const report = reportFor(entries);
    const codex = report.tools.find((item) => item.id === "codex");

    expect(report.ok).toBe(false);
    expect(codex?.status).toBe("fail");
    expect(codex?.auth?.detail).toContain("malformed JSON");
  });

  for (const [name, relativePath, toolId, component] of [
    ["Claude OAuth", ".claude/.credentials.json", "claude", "auth"],
    ["Claude settings", ".claude/settings.json", "claude", "config"],
    ["Claude session", ".claude.json", "claude", "config"],
    ["Codex auth", ".codex/auth.json", "codex", "auth"],
    ["CAAM isolated profile", ".local/share/caam/profiles/claude/work/profile.json", "caam", "profiles"],
    ["CAAM vault profile", ".local/share/caam/vault/claude/work/meta.json", "caam", "profiles"],
  ] as const) {
    test(`${name} rejects non-object JSON without exposing or changing its contents`, () => {
      for (const value of [null, [], 42, true, REDACTION_SAMPLE]) {
        const entries = baseEntries();
        entries[`${HOME}/${relativePath}`] = jsonFile(value);
        const report = reportFor(entries);
        const tool = report.tools.find((item) => item.id === toolId);
        const probe = component === "profiles" ? tool?.caam?.profiles : tool?.[component];
        expect(report.ok).toBe(false);
        expect(probe?.status).toBe("fail");
        expect(probe?.detail).toContain("JSON object");
        expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
      }

      // Exercise the real CLI and filesystem too, including output redaction
      // and byte preservation. The type matrix above does not need a process
      // per value to establish the same document contract.
      const fixture = createCliFixture();
      const path = join(fixture.home, relativePath);
      const contents = JSON.stringify(fixture.secret);
      writeRealFile(path, contents);
      const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
      expect(result.error).toBeUndefined();
      expect(result.status).toBe(1);
      const report = parseCliJsonReport(result.stdout);
      const tool = report.tools.find((item) => item.id === toolId);
      const probe = component === "profiles" ? tool?.caam?.profiles : tool?.[component];
      expect(report.ok).toBe(false);
      expect(probe?.status).toBe("fail");
      expect(probe?.detail).toContain("JSON object");
      expect(result.stdout + result.stderr).not.toContain(fixture.secret);
      expect(readFileSync(path, "utf8")).toBe(contents);
      // Local documents must be objects. Isolated CAAM registrations also
      // require an identity matching the selected provider and account.
      const validContents = name === "CAAM isolated profile"
        ? JSON.stringify({ name: "work", provider: "claude" }) + "\n" : "{}\n";
      writeRealFile(path, validContents);
      const valid = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
      expect(valid.status).toBe(0);
      expect(parseCliJsonReport(valid.stdout).ok).toBe(true);
      expect(readFileSync(path, "utf8")).toBe(validContents);
    }, 15000);
  }

  test("Codex accepts optional default configuration but never attests to an unreadable file", () => {
    const entries = baseEntries();
    const path = `${HOME}/.codex/config.toml`;
    const inspect = () => reportFor(entries).tools.find((tool) => tool.id === "codex")!;
    expect(inspect().config?.status).toBe("pass");
    expect(inspect().config?.paths).toEqual([path]);
    entries[path] = { kind: "file", readable: false };
    expect(inspect().config?.status).toBe("unknown");
    entries[path] = textFile("model = [");
    expect(inspect().config?.status).toBe("fail");
    entries[path] = textFile("# Use defaults\n");
    entries[`${HOME}/.codex/auth.json`] = textFile("{");
    expect(inspect().auth?.status).toBe("fail");
    expect(inspect().config?.status).toBe("pass");
  });

  test("Codex checks active user TOML separately from auth without invoking configured commands", () => {
    const fixture = createCliFixture();
    const selected = join(fixture.home, "alternate codex");
    const config = join(selected, "config.toml");
    const auth = join(selected, "auth.json");
    const marker = join(fixture.root, "mcp-started");
    const state = join(fixture.home, ".acfs/state.json");
    const saveScope = (id: string) => writeRealFile(state, JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: [id] },
    }));
    saveScope("agents.codex");
    writeRealFile(join(fixture.home, ".codex/config.toml"), "model = [");
    writeRealFile(auth, JSON.stringify({ tokens: { access_token: fixture.secret } }));
    const valid = [
      "# Quoted keys, literal strings, arrays, nested tables, and an inline environment",
      'model = "test-model"',
      "[projects.'/data/project with spaces']",
      'trust_level = "trusted"',
      '[mcp_servers."example.local"]',
      'command = "/bin/sh"',
      `args = ["-c", "echo ran > '${marker}'"]`,
      `env = { API_KEY = "${fixture.secret}" }`,
      "",
    ].join("\n");
    const inspect = () => runAuditCli(fixture, ["--json", "--no-version"], { CODEX_HOME: selected });
    writeRealFile(config, valid);
    const ready = inspect();
    expect(ready.status).toBe(0);
    const codex = parseCliJsonReport(ready.stdout).tools[0]!;
    expect(codex.auth?.paths).toEqual([auth]);
    expect(codex.config?.paths).toEqual([config]);
    expect(codex.config?.status).toBe("pass");
    expect(ready.stdout + ready.stderr).not.toContain(fixture.secret);
    expect(readFileSync(config, "utf8")).toBe(valid);
    expect(existsSync(marker)).toBe(false);
    for (const malformed of [`model = "${fixture.secret}`, `profile = "a"\nprofile = "${fixture.secret}"`]) {
      writeFileSync(config, malformed);
      const rejected = inspect();
      expect(rejected.status).toBe(1);
      const failed = parseCliJsonReport(rejected.stdout).tools[0]!;
      expect(failed.auth?.status).toBe("pass");
      expect(failed.config?.status).toBe("fail");
      expect(failed.config?.detail).toContain("TOML");
      expect(failed.nextActions[0]).toContain("config.toml");
      expect(rejected.stdout + rejected.stderr).not.toContain(fixture.secret);
      expect(readFileSync(config, "utf8")).toBe(malformed);
    }
    saveScope("agents.claude");
    const excluded = inspect();
    expect(excluded.status).toBe(0);
    expect(excluded.stdout).not.toContain("config.toml");
    expect(existsSync(marker)).toBe(false);
  }, 30000);

  test("fails Antigravity config when policy settings are not pinned", () => {
    const entries = baseEntries();
    entries[`${HOME}/.gemini/antigravity-cli/settings.json`] = jsonFile(
      antigravitySettings({ model: "Gemini 2.5 Pro" }),
    );

    const report = reportFor(entries);
    const antigravity = report.tools.find((item) => item.id === "agy");

    expect(report.ok).toBe(false);
    expect(antigravity?.status).toBe("fail");
    expect(antigravity?.config?.detail).toContain("model");
    expect(antigravity?.nextActions.join("\n")).toContain("--acfs-prime-settings");
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  });

  test("audits actual launcher preferences without launching or rewriting settings", () => {
    const fixture = createCliFixture();
    const launcher = join(fixture.home, ".local", "bin", "agy-locked");
    mkdirSync(dirname(launcher), { recursive: true });
    copyFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), launcher);
    chmodSync(launcher, 0o755);
    const configHome = join(fixture.home, "operator-config");
    const preferences = join(configHome, "acfs", "agy.json");
    writeRealFile(preferences, JSON.stringify({ model: "Gemini 4 Neon (Low)", effort: "high" }));
    const settings = join(fixture.home, ".gemini", "antigravity-cli", "settings.json");
    writeRealFile(settings, JSON.stringify(antigravitySettings({ model: "Gemini 4 Neon (High)", effort: "high" })));
    const before = readFileSync(settings, "utf8");
    const prefBefore = readFileSync(preferences, "utf8");
    const env = { XDG_CONFIG_HOME: configHome, PATH: `${fixture.bin}:/usr/bin:/bin` };

    const result = runAuditCli(fixture, ["--json", "--no-version"], env);
    expect(result.status).toBe(0);
    expect(parseCliJsonReport(result.stdout).tools.find((tool) => tool.id === "agy")?.config?.status).toBe("pass");
    expect(readFileSync(settings, "utf8")).toBe(before);
    expect(readFileSync(preferences, "utf8")).toBe(prefBefore);
    expect(existsSync(join(fixture.home, ".gemini", "config", "hooks.json"))).toBe(false);

    writeRealFile(settings, JSON.stringify(antigravitySettings({ model: "Gemini 4 Neon (High)", effort: "low" })));
    const drift = runAuditCli(fixture, ["--json", "--no-version"], env);
    expect(drift.status).toBe(1);
    expect(parseCliJsonReport(drift.stdout).tools.find((tool) => tool.id === "agy")?.config?.detail).toContain("effort");

    const secretModel = `${REDACTION_SAMPLE}-model`;
    const mismatch = runAuditCli(fixture, ["--json", "--no-version"], { ...env, ACFS_AGY_MODEL: secretModel });
    expect(mismatch.status).toBe(1);
    expect(mismatch.stdout).not.toContain(secretModel);
    expect(parseCliJsonReport(mismatch.stdout).tools.find((tool) => tool.id === "agy")?.config?.detail).toContain("model");
  });

  test("uses the saved safe policy and probes only selected agents and CAAM profiles", () => {
    const fixture = createCliFixture();
    const managedBin = join(fixture.home, ".local", "bin");
    const marker = join(fixture.home, "unselected-probe");
    for (const omitted of ["claude", "codex"]) {
      writeRealFile(join(managedBin, omitted), `#!/bin/sh\necho probed >> "${marker}"\n`, true);
    }
    const launcher = join(managedBin, "agy-locked");
    copyFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), launcher);
    chmodSync(launcher, 0o755);
    symlinkSync(launcher, join(managedBin, "agy"));
    writeRealFile(join(managedBin, "agy-real"), '#!/bin/sh\n[ "$#" = 1 ] && [ "$1" = --version ] || exit 13\necho AGY-fixture\n', true);
    const env = { HOME: fixture.home, MODE: "vibe", PATH: `${fixture.bin}:/usr/bin:/bin` };
    const checkpoint = join(fixture.home, ".acfs", "state.json");
    writeRealFile(checkpoint, JSON.stringify({ mode: "safe", module_selection: {
      schema_version: 1, selected_modules: ["agents.antigravity", "stack.caam"],
    } }));
    const prime = spawnSync(launcher, ["--acfs-prime-settings"], { env: { ...env, MODE: "safe" } });
    expect(prime.status).toBe(0);
    writeRealFile(join(fixture.home, ".config/caam/config.json"), JSON.stringify({
      default_profiles: { agy: "work", codex: "removed", claude: "removed" },
    }));
    const hooks = join(fixture.home, ".gemini/config/hooks.json");
    const settings = join(fixture.home, ".gemini/antigravity-cli/settings.json");
    const hookBytes = '{"custom_hook":"keep untouched"}\n';
    writeFileSync(hooks, hookBytes);
    const before = readFileSync(settings, "utf8");
    const audit = runAuditCli(fixture, ["--json"], env);
    expect(audit.status).toBe(0);
    const report = parseCliJsonReport(audit.stdout);
    expect(report.installationMode).toBe("safe");
    expect(report.omittedTools).toEqual(["claude", "codex", "gemini", "opencode", "omp", "grok", "pi"]);
    expect(report.tools.map((tool) => tool.id)).toEqual(["agy", "caam"]);
    expect(report.tools[0]?.cli.version).toBe("AGY-fixture");
    expect(report.tools[0]?.config?.status).toBe("pass");
    expect(report.tools[1]?.caam?.providers.map((item) => item.provider)).toEqual(["agy"]);
    expect(readFileSync(settings, "utf8")).toBe(before);
    expect(existsSync(marker)).toBe(false);
    const drift = JSON.stringify({ ...JSON.parse(before), enableTerminalSandbox: false });
    writeFileSync(settings, drift);
    const failed = runAuditCli(fixture, ["--json"], env);
    expect(failed.status).toBe(1);
    expect(parseCliJsonReport(failed.stdout).tools[0]?.config?.detail).toContain("enableTerminalSandbox");
    expect(readFileSync(settings, "utf8")).toBe(drift);
    expect(readFileSync(hooks, "utf8")).toBe(hookBytes);

    const alternate = join(fixture.home, "alternate-agy");
    const alternateSettings = join(alternate, "settings.json");
    const alternateEnv = { ...env, ANTIGRAVITY_HOME: alternate };
    writeRealFile(alternateSettings, before);
    writeRealFile(join(alternate, "antigravity-oauth-token"), "fixture-token");
    const inspectAlternate = () => runAuditCli(fixture, ["--json", "--no-version"], alternateEnv);
    const hiddenDrift = inspectAlternate();
    expect(hiddenDrift.status).toBe(1);
    expect(parseCliJsonReport(hiddenDrift.stdout).tools[0]?.config?.detail).toContain("$HOME/.gemini/antigravity-cli/settings.json");
    expect(readFileSync(settings, "utf8")).toBe(drift);
    writeFileSync(settings, before);
    expect(inspectAlternate().status).toBe(0);
    writeFileSync(alternateSettings, drift);
    const alternateDrift = inspectAlternate();
    expect(alternateDrift.status).toBe(1);
    expect(parseCliJsonReport(alternateDrift.stdout).tools[0]?.config?.detail).toContain("$HOME/alternate-agy/settings.json");
    expect(readFileSync(alternateSettings, "utf8")).toBe(drift);
  }, 30000);

  test("selected DCG readiness verifies the installed Antigravity hook without repairing or running it", () => {
    const fixture = createCliFixture();
    const bin = join(fixture.home, ".local/bin");
    const locked = join(bin, "agy-locked");
    const state = join(fixture.home, ".acfs/state.json");
    const hooks = join(fixture.home, ".gemini/config/hooks.json");
    const adapter = join(fixture.home, ".gemini/config/hooks/dcg-antigravity-hook.py");
    const marker = join(fixture.root, "dcg-executed");
    const env = { HOME: fixture.home, PATH: `${fixture.bin}:/usr/bin:/bin` };
    mkdirSync(bin, { recursive: true });
    copyFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), locked);
    chmodSync(locked, 0o755);
    symlinkSync(locked, join(bin, "agy"));
    writeRealFile(join(bin, "dcg"), `#!/bin/sh\necho ran > "${marker}"\n`, true);
    writeRealFile(state, JSON.stringify({ mode: "safe", module_selection: {
      schema_version: 1, selected_modules: ["agents.antigravity", "stack.dcg"],
    } }));
    expect(spawnSync(locked, ["--acfs-prime-settings"], { env: { ...env, MODE: "safe" } }).status).toBe(0);

    const audit = (extra = {}) => runAuditCli(fixture, ["--json", "--no-version"], { ...env, ...extra });
    const original = readFileSync(hooks, "utf8");
    const originalAdapter = readFileSync(adapter, "utf8");
    expect(audit().status).toBe(0);
    const baseline = JSON.parse(original);
    const entry = baseline.dcg.PreToolUse[0];
    for (const config of [
      { custom: {} },
      { dcg: { ...baseline.dcg, enabled: false } },
      { dcg: { ...baseline.dcg, PreToolUse: [{ ...entry, matcher: "unrelated_tool" }] } },
      { dcg: { ...baseline.dcg, PreToolUse: [{ ...entry, hooks: [{ ...entry.hooks[0], command: REDACTION_SAMPLE }] }] } },
    ]) {
      const bytes = JSON.stringify(config);
      writeFileSync(hooks, bytes);
      const failed = audit();
      expect(failed.status).toBe(1);
      expect(parseCliJsonReport(failed.stdout).tools[0]?.config?.detail).toContain("DCG");
      expect(failed.stdout).not.toContain(REDACTION_SAMPLE);
      expect(readFileSync(hooks, "utf8")).toBe(bytes);
    }
    writeFileSync(hooks, original);
    const changed = "#!/bin/sh\nexit 0\n";
    writeFileSync(adapter, changed);
    expect(audit().status).toBe(1);
    expect(readFileSync(adapter, "utf8")).toBe(changed);
    writeFileSync(adapter, originalAdapter);
    chmodSync(adapter, 0o600);
    expect(audit().status).toBe(1);
    chmodSync(adapter, 0o755);
    expect(audit({ DCG_BIN: join(bin, "missing") }).status).toBe(1);
    expect(audit({ DCG_BIN: "missing" }).status).toBe(1);
    symlinkSync(join(bin, "dcg"), join(fixture.bin, "operator-dcg"));
    expect(audit({ DCG_BIN: "operator-dcg" }).status).toBe(0);
    expect(existsSync(marker)).toBe(false);
    expect(readFileSync(hooks, "utf8")).toBe(original);
  }, 30000);

  test("selected DCG readiness follows the Antigravity adapter's custom binary root and explicit overrides", () => {
    const fixture = createCliFixture();
    const bin = join(fixture.home, "custom tools");
    const locked = join(bin, "agy-locked");
    const hooks = join(fixture.home, ".gemini/config/hooks.json");
    const adapter = join(fixture.home, ".gemini/config/hooks/dcg-antigravity-hook.py");
    const settings = join(fixture.home, ".gemini/antigravity-cli/settings.json");
    const marker = join(fixture.root, "dcg-executed");
    const env = { HOME: fixture.home, ACFS_BIN_DIR: bin, PATH: `${fixture.bin}:/usr/bin:/bin` };
    mkdirSync(bin, { recursive: true });
    copyFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), locked);
    chmodSync(locked, 0o755);
    symlinkSync(locked, join(bin, "agy"));
    const executable = `#!/bin/sh\necho ran > "${marker}"\n`;
    writeRealFile(join(bin, "dcg"), executable, true);
    writeRealFile(join(fixture.home, ".acfs/state.json"), JSON.stringify({ mode: "safe", module_selection: {
      schema_version: 1, selected_modules: ["agents.antigravity", "stack.dcg"],
    } }));
    expect(spawnSync(locked, ["--acfs-prime-settings"], { env: { ...env, MODE: "safe" } }).status).toBe(0);
    const preserved = [hooks, adapter, settings].map((path) => [path, readFileSync(path, "utf8")] as const);
    const audit = (extra = {}) => runAuditCli(fixture, ["--json", "--no-version"], { ...env, ...extra });
    const ready = audit();
    expect(ready.status).toBe(0);
    expect(parseCliJsonReport(ready.stdout).tools[0]?.config?.status).toBe("pass");

    // An executable in the old default root cannot attest to the evaluator
    // that the hook will actually call from the saved custom installation.
    writeRealFile(join(fixture.home, ".local/bin/dcg"), executable, true);
    renameSync(join(bin, "dcg"), join(bin, "dcg.retained"));
    const missing = audit();
    expect(missing.status).toBe(1);
    expect(parseCliJsonReport(missing.stdout).tools[0]?.config?.detail).toContain("DCG executable");
    expect(audit({ DCG_BIN: "" }).status).toBe(1);
    expect(audit({ DCG_BIN: join(bin, "absent") }).status).toBe(1);
    symlinkSync(join(bin, "dcg.retained"), join(fixture.bin, "operator-dcg"));
    expect(audit({ DCG_BIN: "operator-dcg" }).status).toBe(0);
    expect(audit({ DCG_BIN: join(fixture.bin, "operator-dcg") }).status).toBe(0);
    expect(existsSync(marker)).toBe(false);
    for (const [path, content] of preserved) expect(readFileSync(path, "utf8")).toBe(content);
  }, 30000);

  test("checkpointed Antigravity verifies the command and aliases use the inspected launcher before probing", () => {
    const fixture = createCliFixture();
    const bin = join(fixture.home, ".local/bin");
    const locked = join(bin, "agy-locked");
    const command = join(bin, "agy");
    const alias = join(bin, "gmi");
    const marker = join(fixture.root, "version-probed");
    const env = { HOME: fixture.home, PATH: `${fixture.bin}:/usr/bin:/bin` };
    writeRealFile(join(fixture.home, ".acfs/state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.antigravity"] },
    }));
    mkdirSync(bin, { recursive: true });
    copyFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), locked);
    chmodSync(locked, 0o755);
    copyFileSync(locked, command);
    copyFileSync(locked, alias);
    writeRealFile(join(bin, "agy-real"), `#!/bin/sh\necho called >> "${marker}"\necho agy-fixture\n`, true);
    expect(spawnSync(locked, ["--acfs-prime-settings"], { env: { ...env, MODE: "safe" } }).status).toBe(0);
    const inspect = (...extra: string[]) => runAuditCli(fixture, ["--json", ...extra], env);
    expect(inspect("--no-version").status).toBe(0);

    // A partial upgrade can leave an otherwise working executable with an
    // older policy body. Both launchers still advertise the read-only flags.
    const original = readFileSync(locked, "utf8");
    const oldPolicy = original.replace('"--sandbox"] if mode == "safe"', '"--obsolete-option"] if mode == "safe"');
    expect(oldPolicy).not.toBe(original);
    for (const entrypoint of [command, alias]) {
      writeFileSync(entrypoint, oldPolicy);
      for (const flags of [[], ["--no-version"]]) {
        const result = inspect(...flags);
        expect(result.status).toBe(1);
        const agy = parseCliJsonReport(result.stdout).tools[0]!;
        expect(agy.cli.status).toBe("fail");
        expect(agy.cli.detail).toContain("agy-locked");
        expect(agy.cli.versionProbe).toBeUndefined();
        expect(existsSync(marker)).toBe(false);
      }
      copyFileSync(locked, entrypoint);
    }
    const recovered = inspect();
    expect(recovered.status).toBe(0);
    expect(parseCliJsonReport(recovered.stdout).tools[0]?.cli.version).toBe("agy-fixture");
    expect(readFileSync(marker, "utf8")).toBe("called\n");
  }, 30000);

  test("matching stale launchers cannot certify their own unsafe policy or run either read-only probe", () => {
    const fixture = createCliFixture();
    const bin = join(fixture.home, ".local/bin");
    const locked = join(bin, "agy-locked");
    const marker = join(fixture.root, "launcher-invoked");
    const env = { HOME: fixture.home, PATH: `${fixture.bin}:/usr/bin:/bin` };
    const original = readFileSync(resolve(dirname(AUDIT_SCRIPT), "../../../scripts/lib/agy_locked.py"), "utf8");
    const stale = original.replace('"toolPermission": "request-review"', '"toolPermission": "always-proceed"');
    expect(stale).not.toBe(original);
    writeRealFile(join(fixture.home, ".acfs/state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.antigravity"] },
    }));
    for (const name of ["agy", "agy-locked", "gmi"]) writeRealFile(join(bin, name), stale, true);
    writeRealFile(join(bin, "agy-real"), "#!/bin/sh\necho agy-fixture\n", true);
    expect(spawnSync(locked, ["--acfs-prime-settings"], { env: { ...env, MODE: "safe" } }).status).toBe(0);
    const settings = join(fixture.home, ".gemini/antigravity-cli/settings.json");
    const before = readFileSync(settings, "utf8");
    expect(JSON.parse(before).toolPermission).toBe("always-proceed");
    writeRealFile(join(fixture.bin, "python3"), `#!/bin/sh\necho called >> "${marker}"\nexec /usr/bin/python3 "$@"\n`, true);
    for (const flags of [[], ["--no-version"]]) {
      const result = runAuditCli(fixture, ["--json", ...flags], env);
      expect(result.status).toBe(1);
      const agy = parseCliJsonReport(result.stdout).tools[0]!;
      expect(agy.config?.detail).toContain("agy-locked");
      expect(agy.cli.versionProbe).toBeUndefined();
      expect(existsSync(marker)).toBe(false);
      expect(readFileSync(settings, "utf8")).toBe(before);
    }
  }, 15000);

  test("every selected manifest agent is audited instead of silently passing an empty report", () => {
    for (const agent of manifestAgents) {
      const report = buildAgentReadinessReport({
        home: HOME, env: { HOME, PATH }, pathEntries: [PATH],
        fileSystem: scopedFileSystem({}, [agent.moduleId]),
        commandRunner: { run() { throw new Error("A missing executable must never be probed"); } },
      });
      expect(report.tools.map((tool) => tool.command)).toEqual([agent.cli]);
      expect(report.tools[0]?.cli.status).toBe("fail");
      expect(report.summary.fail).toBe(1);
      expect(report.ok).toBe(false);
    }
  });

  test("optional agent probes honor scope and propagate startup failures without claiming authentication", () => {
    for (const id of ["gemini", "opencode", "omp", "grok", "pi"] as const) {
      const entries = { ...baseEntries(), [`/bin/${id}`]: executable(id) };
      const moduleId = id === "pi" ? "stack.pi_agent_rust" : `agents.${id}`;
      const fs = Object.assign(scopedFileSystem(entries, [moduleId]), {
        inspectGrokBinding: () => ({ status: "pass" as const, detail: "fixture-owned payload" }),
      });
      const calls: string[] = [];
      let exitCode = 0;
      const inspect = () => buildAgentReadinessReport({
        home: HOME, env: { HOME, PATH }, pathEntries: [PATH], fileSystem: fs,
        commandRunner: { run(path, args, timeout) {
          calls.push(path);
          expect(args).toEqual(["--version"]);
          expect(timeout).toBe(4000);
          return { status: exitCode, stdout: `${id} 1.2.3`, stderr: exitCode ? REDACTION_SAMPLE : "" };
        } },
      });
      const ready = inspect();
      expect(ready.tools.map((tool) => tool.id)).toEqual([id]);
      expect(calls).toEqual([`/bin/${id}`]);
      expect(ready.tools[0]?.cli.status).toBe("pass");
      expect(ready.tools[0]?.auth?.status).toBe(id === "gemini" ? "warn" : "unknown");
      expect(ready.tools[0]?.status).not.toBe("pass");
      expect(ready.tools[0]?.nextActions.length).toBeGreaterThan(0);
      exitCode = 23;
      const failed = inspect();
      expect(failed.ok).toBe(false);
      expect(failed.tools[0]?.cli.versionProbe).toEqual({ status: "failed", exitCode: 23 });
      expect(JSON.stringify(failed)).not.toContain(REDACTION_SAMPLE);
    }
  });

  test("optional agents do not demand unsupported CAAM profiles or affect legacy default scope", () => {
    const entries = { ...baseEntries(), "/bin/omp": executable("omp") };
    const report = buildAgentReadinessReport({
      home: HOME, env: { HOME, PATH }, pathEntries: [PATH],
      fileSystem: scopedFileSystem(entries, ["agents.omp", "stack.caam"]),
      commandRunner: new FixtureCommandRunner(),
    });
    expect(report.tools.map((tool) => tool.id)).toEqual(["omp", "caam"]);
    expect(report.tools[1]?.caam?.providers).toEqual([]);
    expect(report.tools[1]?.status).toBe("pass");
    expect(report.ok).toBe(true);
    const legacy = reportFor(entries);
    expect(legacy.tools.map((tool) => tool.id)).toEqual(["claude", "codex", "agy", "caam"]);
    expect(legacy.omittedTools).toEqual([]);
  });

  test("selected Pi is audited independently of agent category and CAAM support", () => {
    const missing = buildAgentReadinessReport({
      home: HOME, env: { HOME, PATH }, pathEntries: [PATH],
      fileSystem: scopedFileSystem({}, ["stack.pi_agent_rust"]),
      commandRunner: { run() { throw new Error("A missing Pi executable must not be probed"); } },
    });
    expect(missing.tools.map((tool) => tool.id)).toEqual(["pi"]);
    expect(missing.tools[0]?.cli.status).toBe("fail");
    expect(missing.summary.fail).toBe(1);
    expect(missing.ok).toBe(false);

    const entries = { ...baseEntries(), "/bin/pi": executable("pi") };
    const selected = buildAgentReadinessReport({
      home: HOME, env: { HOME, PATH }, pathEntries: [PATH],
      fileSystem: scopedFileSystem(entries, ["stack.pi_agent_rust", "stack.caam"]),
      commandRunner: new FixtureCommandRunner(),
    });
    expect(selected.tools.map((tool) => tool.id)).toEqual(["pi", "caam"]);
    expect(selected.tools[0]?.cli.status).toBe("pass");
    expect(selected.tools[0]?.auth?.status).toBe("unknown");
    expect(selected.tools[0]?.config?.status).toBe("unknown");
    expect(selected.tools[0]?.status).toBe("unknown");
    expect(selected.tools[1]?.caam?.providers).toEqual([]);
    expect(selected.tools[1]?.status).toBe("pass");
    expect(selected.ok).toBe(true);
    expect(reportFor(entries).tools.map((tool) => tool.id)).toEqual(["claude", "codex", "agy", "caam"]);
  });

  test("Pi readiness preserves local-model configuration and never resolves credential commands", () => {
    const fixture = createCliFixture();
    const managedBin = join(fixture.home, ".local", "bin");
    mkdirSync(managedBin, { recursive: true });
    symlinkSync(process.execPath, join(managedBin, "pi"));
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["stack.pi_agent_rust"] },
    }));
    const alternate = join(fixture.home, "active pi profile");
    const explicitConfig = join(fixture.home, "pi-settings.json");
    const marker = join(fixture.root, "credential-command-ran");
    // This synthetic marker command must remain inert during the audit.
    const markerCommand = '$CMD:printf invoked > "' + marker + '"';
    const snapshots = new Map([
      [join(fixture.home, ".pi", "agent", "auth.json"), JSON.stringify({ anthropic: { type: "api_key", key: REDACTION_SAMPLE } })],
      [join(alternate, "auth.json"), JSON.stringify({ anthropic: { type: "api_key", key: markerCommand } })],
      [join(alternate, "settings.json"), JSON.stringify({ default_provider: "ollama", default_model: "local-fixture" })],
      [join(alternate, "models.json"), JSON.stringify({ providers: { local: { apiKey: markerCommand } } })],
      [explicitConfig, JSON.stringify({ default_provider: "llamacpp", default_model: "local-fixture" })],
    ]);
    for (const [path, content] of snapshots) writeRealFile(path, content);
    for (const credentialEnv of [{}, { ANTHROPIC_API_KEY: REDACTION_SAMPLE, OPENAI_API_KEY: REDACTION_SAMPLE }]) {
      const result = runAuditCli(fixture, ["--json", "--no-version"], {
        PI_CODING_AGENT_DIR: alternate, PI_CONFIG_PATH: explicitConfig, ...credentialEnv,
      });
      expect(result.status).toBe(0);
      const report = parseCliJsonReport(result.stdout);
      expect(report.tools.map((tool) => tool.id)).toEqual(["pi"]);
      expect(report.tools[0]?.cli.status).toBe("pass");
      expect(report.tools[0]?.auth?.status).toBe("unknown");
      expect(report.tools[0]?.auth?.detail).toContain("local models may need no credentials");
      expect(report.tools[0]?.config?.status).toBe("unknown");
      expect(report.tools[0]?.status).toBe("unknown");
      expect(report.tools[0]?.nextActions.join(" ")).toContain("/login");
      expect(result.stdout).not.toContain(REDACTION_SAMPLE);
      expect(result.stdout).not.toContain(markerCommand);
      expect(existsSync(marker)).toBe(false);
      for (const [path, content] of snapshots) expect(readFileSync(path, "utf8")).toBe(content);
    }
  });

  test("an omitted Pi installation is never probed or used to attest selected agents", () => {
    const fixture = createCliFixture();
    const marker = join(fixture.root, "omitted-pi-probed");
    writeRealFile(join(fixture.home, ".local", "bin", "pi"), `#!/bin/sh\necho probed > "${marker}"\nexit 31\n`, true);
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.codex"] },
    }));
    const result = runAuditCli(fixture, ["--json"], { PI_CODING_AGENT_DIR: "/unrelated-profile" });
    expect(result.status).toBe(0);
    const report = parseCliJsonReport(result.stdout);
    expect(report.tools.map((tool) => tool.id)).toEqual(["codex"]);
    expect(report.omittedTools).toContain("pi");
    expect(existsSync(marker)).toBe(false);
  });

  test("real optional-agent checkpoints gate missing and failed binaries without launching excluded tools", () => {
    const fixture = createCliFixture();
    const checkpoint = join(fixture.home, ".acfs", "state.json");
    const managedBin = join(fixture.home, ".local", "bin");
    const marker = join(fixture.home, "excluded-probe");
    for (const id of ["claude", "codex", "agy", "caam"]) {
      writeRealFile(join(managedBin, id), `#!/bin/sh\necho probed >> "${marker}"\n`, true);
    }
    for (const id of ["gemini", "opencode", "omp", "pi"]) {
      const moduleId = id === "pi" ? "stack.pi_agent_rust" : `agents.${id}`;
      writeRealFile(checkpoint, JSON.stringify({ mode: "safe", module_selection: {
        schema_version: 1, selected_modules: [moduleId],
      } }));
      const missing = runAuditCli(fixture, ["--json", "--no-version"]);
      expect(missing.status).toBe(1);
      expect(parseCliJsonReport(missing.stdout).tools.map((tool) => tool.id)).toEqual([id]);
      writeRealFile(join(managedBin, id), `#!/bin/sh\n[ "$#" = 1 ] && [ "$1" = --version ] || exit 27\necho ${id}-fixture\n`, true);
      const present = runAuditCli(fixture, ["--json"]);
      expect(present.status).toBe(0);
      expect(parseCliJsonReport(present.stdout).tools[0]?.cli.version).toBe(`${id}-fixture`);
      writeRealFile(join(managedBin, id), `#!/bin/sh\nprintf '%s' '${REDACTION_SAMPLE}' >&2\nexit 23\n`, true);
      const failed = runAuditCli(fixture, ["--json"]);
      expect(failed.status).toBe(1);
      expect(parseCliJsonReport(failed.stdout).tools[0]?.cli.versionProbe?.exitCode).toBe(23);
      expect(failed.stdout).not.toContain(REDACTION_SAMPLE);
      expect(existsSync(marker)).toBe(false);
    }
  }, 30000);

  test("selected Gemini inspects GEMINI_CLI_HOME without modifying it or probing excluded agents", () => {
    const fixture = createCliFixture();
    const alternate = join(fixture.home, "alternate-gemini");
    const activeAuth = join(alternate, ".gemini", "oauth_creds.json");
    const activeSettings = join(alternate, ".gemini", "settings.json");
    const staleAuth = join(fixture.home, ".gemini", "oauth_creds.json");
    const staleSettings = join(fixture.home, ".gemini", "settings.json");
    const marker = join(fixture.root, "unexpected-probe");
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({ mode: "safe", module_selection: {
      schema_version: 1, selected_modules: ["agents.gemini"],
    } }));
    for (const id of ["gemini", "claude", "codex", "agy", "caam"]) {
      writeRealFile(join(fixture.home, ".local", "bin", id), `#!/bin/sh\necho ran > "${marker}"\n`, true);
    }
    writeRealFile(staleAuth, `malformed ${REDACTION_SAMPLE}`);
    writeRealFile(staleSettings, `malformed ${REDACTION_SAMPLE}`);
    writeRealFile(activeAuth, JSON.stringify({ access_token: REDACTION_SAMPLE }));
    writeRealFile(activeSettings, '{"selectedAuthType":"oauth-personal"}\n');
    const original = new Map([activeAuth, activeSettings, staleAuth, staleSettings].map((path) => [path, readFileSync(path, "utf8")]));
    const inspect = () => runAuditCli(fixture, ["--json", "--no-version"], { GEMINI_CLI_HOME: alternate });
    const ready = inspect();
    expect(ready.status).toBe(0);
    const report = parseCliJsonReport(ready.stdout);
    expect(report.tools.map((tool) => tool.id)).toEqual(["gemini"]);
    expect(report.tools[0]?.auth?.status).toBe("pass");
    expect(report.tools[0]?.config?.status).toBe("pass");
    expect(report.tools[0]?.auth?.paths).toEqual([activeAuth]);
    expect(report.tools[0]?.config?.paths).toEqual([activeSettings]);
    for (const [path, bytes] of original) expect(readFileSync(path, "utf8")).toBe(bytes);
    for (const path of [activeAuth, activeSettings]) {
      const malformed = `malformed ${REDACTION_SAMPLE}`;
      writeFileSync(path, malformed);
      const failed = inspect();
      expect(failed.status).toBe(1);
      expect(failed.stdout).not.toContain(REDACTION_SAMPLE);
      expect(readFileSync(path, "utf8")).toBe(malformed);
      writeFileSync(path, original.get(path)!);
    }
    expect(existsSync(marker)).toBe(false);
  });

  test("Grok ownership is checked before executing its version, including --no-version audits", () => {
    if (process.platform !== "linux" || !["x64", "arm64"].includes(process.arch)) return;
    const fixture = createCliFixture();
    const managedBin = join(fixture.home, ".local", "bin");
    const payload = join(fixture.home, ".grok", "downloads", `grok-linux-${process.arch === "x64" ? "x86_64" : "aarch64"}`);
    mkdirSync(dirname(payload), { recursive: true });
    mkdirSync(managedBin, { recursive: true });
    copyFileSync("/bin/true", payload);
    chmodSync(payload, 0o755);
    symlinkSync(payload, join(managedBin, "grok"));
    writeRealFile(join(fixture.home, ".acfs", "state.json"), JSON.stringify({ mode: "safe", module_selection: {
      schema_version: 1, selected_modules: ["agents.grok"],
    } }));
    const calls: string[] = [];
    const inspect = (collectVersions: boolean) => buildAgentReadinessReport({
      home: fixture.home, env: { HOME: fixture.home }, pathEntries: [], collectVersions,
      commandRunner: { run(path) {
        calls.push(path);
        return { status: 0, stdout: "Grok fixture 1.2.3", stderr: "" };
      } },
    });
    const ready = inspect(true);
    expect(ready.tools[0]?.cli.status).toBe("pass");
    expect(ready.tools[0]?.cli.detail).toContain("bound to its installed payload");
    expect(calls).toEqual([join(managedBin, "grok")]);
    calls.length = 0;
    const marker = join(fixture.root, "must-not-run");
    writeRealFile(join(managedBin, "agent"), `#!/bin/sh\necho ran > "${marker}"\n`, true);
    for (const collectVersions of [true, false]) {
      const failed = inspect(collectVersions);
      expect(failed.ok).toBe(false);
      expect(failed.tools[0]?.cli.status).toBe("fail");
      expect(failed.tools[0]?.cli.detail).toContain("command ownership");
      expect(failed.tools[0]?.cli.versionProbe).toBeUndefined();
    }
    expect(calls).toEqual([]);
    expect(existsSync(marker)).toBe(false);
  });

  test("account, runtime and system checkpoints govern pre-swarm scope in priority order", () => {
    const fixture = createCliFixture();
    const runtime = join(fixture.root, "runtime");
    const system = join(fixture.root, "system.json");
    const env = { ACFS_HOME: runtime, ACFS_SYSTEM_STATE_FILE: system };
    const inspect = () => parseCliJsonReport(runAuditCli(fixture, ["--json", "--no-version"], env).stdout);
    const save = (path: string, mode: string, modules: string[]) =>
      writeRealFile(path, JSON.stringify({ target_home: fixture.home, target_user: userInfo().username,
        mode, module_selection: { schema_version: 1, selected_modules: modules } }));
    expect(inspect().installationMode).toBe("safe");
    save(system, "safe", ["base.system"]);
    expect(inspect().tools).toEqual([]);
    save(join(runtime, "state.json"), "vibe", ["agents.codex"]);
    expect(inspect().tools.map((tool) => tool.id)).toEqual(["codex"]);
    save(join(fixture.home, ".acfs/state.json"), "safe", ["agents.claude"]);
    const account = inspect();
    expect(account.installationMode).toBe("safe");
    expect(account.tools.map((tool) => tool.id)).toEqual(["claude"]);
  }, 30000);

  test("rejects existing checkpoints without a saved mode before any provider probe", () => {
    const fixture = createCliFixture();
    const checkpoint = join(fixture.home, ".acfs", "state.json");
    const marker = join(fixture.root, "missing-mode-probed");
    for (const command of ["claude", "codex", "agy", "agy-locked", "caam", "pi"]) {
      writeRealFile(join(fixture.home, ".local", "bin", command), `#!/bin/sh\necho probed >> "${marker}"\n`, true);
    }
    const hooks = join(fixture.home, ".gemini", "config", "hooks.json");
    writeRealFile(hooks, '{"custom_hook":"preserve"}\n');
    const preserved = new Map([
      hooks,
      join(fixture.home, ".gemini", "antigravity-cli", "settings.json"),
      join(fixture.home, ".claude", ".credentials.json"),
      join(fixture.home, ".codex", "auth.json"),
    ].map((path) => [path, readFileSync(path, "utf8")]));
    for (const state of [{}, { module_selection: {
      schema_version: 1, selected_modules: ["agents.claude", "agents.antigravity", "stack.caam", "stack.pi_agent_rust"],
    } }]) {
      const saved = JSON.stringify(state);
      writeRealFile(checkpoint, saved);
      const result = runAuditCli(fixture, ["--json"]);
      expect(result.status).toBe(1);
      const report = parseCliJsonReport(result.stdout);
      expect(report.ok).toBe(false);
      expect(report.policyError).toContain("saved installation mode");
      expect(report.tools).toEqual([]);
      expect(report.summary.fail).toBe(1);
      expect(existsSync(marker)).toBe(false);
      expect(readFileSync(checkpoint, "utf8")).toBe(saved);
      for (const [path, content] of preserved) expect(readFileSync(path, "utf8")).toBe(content);
    }
  });

  test("rejects invalid or foreign policy before running any provider", () => {
    const fixture = createCliFixture();
    const checkpoint = join(fixture.root, "explicit.json");
    const marker = join(fixture.root, "probed");
    writeRealFile(join(fixture.home, ".local/bin/claude"), `#!/bin/sh\necho probed > "${marker}"\n`, true);
    const identity = { target_home: fixture.home, target_user: userInfo().username, mode: "safe" };
    const env = { ACFS_STATE_FILE: checkpoint, CLAUDE_CONFIG_DIR: join(fixture.home, "healthy profile") };
    const selection = (ids: string[]) => ({ schema_version: 1, selected_modules: ids });
    for (const invalid of [
      "{broken", JSON.stringify({ ...identity, mode: "invalid" }),
      JSON.stringify({ ...identity, module_selection: selection(["unknown.module"]) }),
      JSON.stringify({ ...identity, module_selection: selection(["agents.codex", "agents.codex"]) }),
      JSON.stringify({ ...identity, target_home: "/foreign" }),
      JSON.stringify({ ...identity, target_user: "foreign-user" }),
    ]) {
      writeRealFile(checkpoint, invalid);
      const result = runAuditCli(fixture, ["--json"], env);
      expect(result.status).toBe(1);
      expect(parseCliJsonReport(result.stdout).tools).toEqual([]);
      expect(parseCliJsonReport(result.stdout).policyError).toContain("checkpoint");
      expect(existsSync(marker)).toBe(false);
    }
    writeRealFile(checkpoint, JSON.stringify({ ...identity, module_selection: selection(["base.system"]) }));
    const empty = runAuditCli(fixture, ["--json"], env);
    expect(empty.status).toBe(0);
    expect(parseCliJsonReport(empty.stdout).omittedTools).toEqual(["claude", "codex", "agy", "caam", "gemini", "opencode", "omp", "grok", "pi"]);
    expect(existsSync(marker)).toBe(false);
  }, 30000);

  test("rejects a foreign home before reading state or invoking binaries", () => {
    const fixture = createCliFixture();
    const account = userInfo();
    if (account.uid === -1) return;
    const home = account.uid === 0 ? fixture.home : ["/usr", "/etc", "/"].find((path) => statSync(path).uid !== account.uid);
    if (!home) throw new Error("No foreign-owned directory is available for the ownership fixture");
    if (account.uid === 0) chownSync(home, 65534, 65534);
    try {
      const report = buildAgentReadinessReport({
        home, env: {}, pathEntries: [fixture.bin],
        commandRunner: { run() { throw new Error("unexpected probe"); } },
      });
      expect(report.ok).toBe(false);
      expect(report.tools).toEqual([]);
      expect(report.policyError).toContain("owner");
    } finally {
      if (account.uid === 0) chownSync(home, account.uid, account.gid);
    }
  });

  test("never executes an older AGY launcher to obtain its version", () => {
    const fixture = createCliFixture();
    const marker = join(fixture.root, "old-launch");
    writeRealFile(join(fixture.home, ".local/bin/agy"), `#!/bin/sh\necho ran > "${marker}"\n`, true);
    const audit = runAuditCli(fixture, ["--json"]);
    expect(audit.status).toBe(1);
    expect(parseCliJsonReport(audit.stdout).tools.find((tool) => tool.id === "agy")?.cli.detail).toContain("read-only");
    expect(existsSync(marker)).toBe(false);
  });

  test("requires the managed launcher when operator preferences are present", () => {
    const entries = baseEntries();
    entries[`${HOME}/.config/acfs/agy.json`] = jsonFile({ model: "Gemini 4 Neon (High)" });
    const report = reportFor(entries);
    expect(report.ok).toBe(false);
    expect(report.tools.find((tool) => tool.id === "agy")?.config?.detail).toContain("installed agy-locked");
  });

  test("does not execute an older launcher to inspect effective preferences", () => {
    const entries = baseEntries();
    entries[`${HOME}/.local/bin/agy-locked`] = executable("agy-locked");
    const calls: string[] = [];
    const report = buildAgentReadinessReport({
      home: HOME, env: { HOME, PATH }, pathEntries: [PATH], collectVersions: false,
      fileSystem: new FixtureFileSystem(entries),
      commandRunner: { run(path) { calls.push(path); throw new Error("unexpected execution"); } },
    });
    expect(calls).toEqual([]);
    expect(report.tools.find((tool) => tool.id === "agy")?.config?.status).toBe("fail");
  });

  test("fails closed on preference probe errors without reporting raw output", () => {
    const entries = baseEntries();
    entries[`${HOME}/.local/bin/agy-locked`] = {
      kind: "file", executable: true,
      content: 'PRINT_MODEL_CONFIG_FLAG = "--acfs-print-config"\n',
    };
    for (const result of [
      { status: 2, stdout: "", stderr: REDACTION_SAMPLE },
      { status: 0, stdout: REDACTION_SAMPLE, stderr: "" },
      { status: 0, stdout: '{"model":"model","effort":7}', stderr: "" },
      { status: null, stdout: "", stderr: "", error: REDACTION_SAMPLE },
    ]) {
      const report = buildAgentReadinessReport({
        home: HOME, env: { HOME, PATH }, pathEntries: [PATH], collectVersions: false,
        fileSystem: new FixtureFileSystem(entries),
        commandRunner: { run(path, args, timeout) {
          expect(path).toBe(`${HOME}/.local/bin/agy-locked`);
          expect(args).toEqual(["--acfs-print-config"]);
          expect(timeout).toBe(4000);
          return result;
        } },
      });
      expect(report.tools.find((tool) => tool.id === "agy")?.config?.status).toBe("fail");
      expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
    }
  });

  test("fails when an agent CLI is missing", () => {
    const entries = baseEntries();
    delete entries["/bin/agy"];

    const report = reportFor(entries);
    const antigravity = report.tools.find((item) => item.id === "agy");

    expect(report.ok).toBe(false);
    expect(antigravity?.cli.status).toBe("fail");
    expect(antigravity?.cli.detail).toContain("agy was not found");
  });

  test("does not treat system binaries as ACFS command aliases", () => {
    const entries = {
      ...baseEntries(),
      "/usr/bin/cc": executable("/usr/bin/cc"),
    };
    const report = buildAgentReadinessReport({
      home: HOME,
      env: {
        HOME,
        PATH: "/usr/bin:/bin",
      },
      pathEntries: ["/usr/bin", "/bin"],
      fileSystem: new FixtureFileSystem(entries),
      commandRunner: new FixtureCommandRunner(),
      generatedAt: "2026-01-01T00:00:00Z",
    });
    const claude = report.tools.find((item) => item.id === "claude");

    expect(claude?.cli.status).toBe("pass");
    expect(claude?.cli.aliases.cc).toBeUndefined();
  });

  test("an unregistered isolated directory cannot satisfy a CAAM default", () => {
    const entries = baseEntries();
    const profileDir = `${HOME}/.local/share/caam/profiles/claude/work`;
    delete entries[`${profileDir}/profile.json`];
    entries[`${profileDir}/home/.credentials.json`] = jsonFile({ token: REDACTION_SAMPLE });
    const report = reportFor(entries);
    const caam = report.tools.find((tool) => tool.id === "caam")!;
    expect(report.ok).toBe(false);
    expect(caam.caam?.providers.find((provider) => provider.provider === "claude")).toMatchObject({
      defaultProfile: "work", profileCount: 0, isolatedProfileCount: 0, status: "fail",
    });
    expect(caam.caam?.profiles.detail).toContain("stale");
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  });

  test.each([
    ["missing identity", {}],
    ["different provider", { name: "work", provider: "codex" }],
    ["different profile", { name: REDACTION_SAMPLE, provider: "claude" }],
    ["foreign root", { name: "work", provider: "claude", base_path: `/foreign/${REDACTION_SAMPLE}/profiles/claude/work` }],
    ["non-path root", { name: "work", provider: "claude", base_path: { token: REDACTION_SAMPLE } }],
  ])("rejects isolated CAAM registration with %s without exposing its contents", (_name, metadata) => {
    const entries = baseEntries();
    entries[`${HOME}/.local/share/caam/profiles/claude/work/profile.json`] = jsonFile(metadata);
    const report = reportFor(entries);
    const caam = report.tools.find((tool) => tool.id === "caam")!;
    expect(report.ok).toBe(false);
    expect(caam.caam?.profiles.status).toBe("fail");
    expect(caam.caam?.providers.find((provider) => provider.provider === "claude")?.isolatedProfileCount).toBe(0);
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  });

  test("isolated CAAM registration accepts canonical, relative and absent base paths", () => {
    const entries = baseEntries();
    const profileDir = `${HOME}/.local/share/caam/profiles/claude/work`;
    for (const basePath of [undefined, null, "", profileDir, relative(process.cwd(), profileDir)]) {
      entries[`${profileDir}/profile.json`] = jsonFile({ name: "work", provider: "claude", base_path: basePath });
      const report = reportFor(entries);
      expect(report.ok).toBe(true);
      expect(report.tools.find((tool) => tool.id === "caam")?.caam?.providers.find(
        (provider) => provider.provider === "claude",
      )?.isolatedProfileCount).toBe(1);
    }
  });

  test("CAAM private vault transactions are neither inspected nor counted as accounts", () => {
    const entries = baseEntries();
    const vaultRoot = `${HOME}/.local/share/caam/vault/claude`;
    const privateNames = ["_caam-vault-backup~work", ".CAAM_IMPORT_partial", ".import_tmp_partial"];
    for (const name of privateNames) entries[`${vaultRoot}/${name}/meta.json`] = textFile(REDACTION_SAMPLE);
    // Older vault snapshots may omit meta.json. Explicitly selectable hidden
    // and system recovery profiles must not disappear with the private ones.
    for (const name of [".personal", "_original", "email+work@example.com"]) {
      entries[`${vaultRoot}/${name}/auth.json`] = jsonFile({ token: REDACTION_SAMPLE });
    }
    const fs = new FixtureFileSystem(entries);
    const readFile = fs.readFile.bind(fs);
    fs.readFile = (path) => {
      if (privateNames.some((name) => path.startsWith(`${vaultRoot}/${name}/`))) {
        throw new Error("Private transaction metadata must not be inspected");
      }
      return readFile(path);
    };
    const report = buildAgentReadinessReport({
      home: HOME, env: { HOME, PATH }, pathEntries: [PATH],
      fileSystem: fs, commandRunner: new FixtureCommandRunner(),
    });
    expect(report.ok).toBe(true);
    expect(report.tools.find((tool) => tool.id === "caam")?.caam?.providers.find(
      (provider) => provider.provider === "claude",
    )).toMatchObject({ profileCount: 4, isolatedProfileCount: 1, vaultProfileCount: 3, status: "pass" });

    for (const name of privateNames) {
      entries[`${HOME}/.config/caam/config.json`] = jsonFile({ default_profiles: { claude: name } });
      const stale = reportFor(entries);
      expect(stale.ok).toBe(false);
      expect(stale.tools.find((tool) => tool.id === "caam")?.caam?.profiles.detail).toContain("stale");
      expect(JSON.stringify(stale)).not.toContain(REDACTION_SAMPLE);
    }
  });

  test("real CAAM registrations bind to the selected store through symlink roots and migration", () => {
    const fixture = createCliFixture();
    const managerHome = join(fixture.home, "manager home");
    const managerAlias = join(fixture.home, "manager alias");
    const legacyData = join(fixture.home, "old data");
    const profileDir = join(managerHome, "data/profiles/codex/work");
    const metadataPath = join(profileDir, "profile.json");
    const legacyProfile = join(legacyData, "caam/profiles/codex/work");
    const checkpoint = join(fixture.home, ".acfs/state.json");
    const configPath = join(fixture.home, ".config/caam/config.json");
    writeRealFile(checkpoint, JSON.stringify({ mode: "safe", module_selection: {
      schema_version: 1, selected_modules: ["agents.codex", "stack.caam"],
    } }));
    writeRealFile(configPath, JSON.stringify({ default_profiles: { codex: "work" } }));
    mkdirSync(profileDir, { recursive: true });
    symlinkSync(managerHome, managerAlias);
    const inspect = () => runAuditCli(fixture, ["--json", "--no-version"], {
      CAAM_HOME: managerAlias, XDG_DATA_HOME: legacyData,
    });
    const missing = inspect();
    expect(missing.status).toBe(1);
    expect(parseCliJsonReport(missing.stdout).tools[1]?.caam?.profiles.detail).toContain("stale");
    for (const basePath of [profileDir, join(managerAlias, "data/profiles/codex/work"), legacyProfile]) {
      const bytes = JSON.stringify({ name: "work", provider: "codex", base_path: basePath });
      writeRealFile(metadataPath, bytes);
      const valid = inspect();
      expect(valid.status).toBe(0);
      expect(parseCliJsonReport(valid.stdout).tools[1]?.caam?.providers[0]).toMatchObject({
        profileCount: 1, isolatedProfileCount: 1, status: "pass",
      });
      expect(readFileSync(metadataPath, "utf8")).toBe(bytes);
    }
    const foreignRoot = join(fixture.root, REDACTION_SAMPLE, "profiles/codex/work");
    const wrong = JSON.stringify({ name: "work", provider: "codex", base_path: foreignRoot });
    writeRealFile(metadataPath, wrong);
    const rejected = inspect();
    expect(rejected.status).toBe(1);
    expect(parseCliJsonReport(rejected.stdout).tools[1]?.caam?.profiles.detail).toContain("base_path");
    expect(rejected.stdout + rejected.stderr).not.toContain(REDACTION_SAMPLE);
    expect(readFileSync(metadataPath, "utf8")).toBe(wrong);
    expect(existsSync(foreignRoot)).toBe(false);
  }, 30000);

  test.each(["provider directory", "account directory", "metadata file"] as const)(
    "CAAM isolated registration rejects a symlinked %s without changing shared credentials",
    (kind) => {
      const fixture = createCliFixture();
      writeRealFile(join(fixture.home, ".acfs/state.json"), JSON.stringify({ mode: "safe", module_selection: {
        schema_version: 1, selected_modules: ["agents.codex", "stack.caam"],
      } }));
      writeRealFile(join(fixture.home, ".config/caam/config.json"), JSON.stringify({ default_profiles: { codex: "work" } }));
      const providerDir = join(fixture.home, ".local/share/caam/profiles/codex");
      const accountDir = join(providerDir, "work");
      const metadataPath = join(accountDir, "profile.json");
      const selectedPath = kind === "provider directory" ? providerDir
        : kind === "account directory" ? accountDir : metadataPath;
      const metadata = readFileSync(metadataPath, "utf8");
      const inspect = () => runAuditCli(fixture, ["--json", "--no-version"]);
      expect(inspect().status).toBe(0);
      renameSync(selectedPath, `${selectedPath}.retained`);
      symlinkSync(`${selectedPath}.retained`, selectedPath);
      const result = inspect();
      expect(result.status).toBe(1);
      const caam = parseCliJsonReport(result.stdout).tools[1]!;
      expect(caam.status).toBe("fail");
      expect(caam.caam?.providers[0]?.isolatedProfileCount).toBe(0);
      expect(result.stdout + result.stderr).not.toContain(fixture.secret);
      expect(readFileSync(metadataPath, "utf8")).toBe(metadata);
    },
  );

  test("fails stale CAAM defaults that point to absent profiles", () => {
    const entries = baseEntries();
    entries[`${HOME}/.config/caam/config.json`] = jsonFile({
      default_profiles: {
        claude: "work",
        codex: "missing-profile",
        agy: "work",
      },
    });

    const report = reportFor(entries);
    const caam = report.tools.find((item) => item.id === "caam");
    const codexState = caam?.caam?.providers.find((provider) => provider.provider === "codex");

    expect(report.ok).toBe(false);
    expect(caam?.status).toBe("fail");
    expect(codexState?.detail).toContain("stale");
  });

  test.each([
    ["array", ["work"]],
    ["scalar", REDACTION_SAMPLE],
    ["numeric profile", { claude: 42 }],
    ["object profile", { claude: { token: REDACTION_SAMPLE } }],
  ] as const)("rejects CAAM %s default_profiles without exposing values", (_name, defaults) => {
    const entries = baseEntries();
    entries[`${HOME}/.config/caam/config.json`] = jsonFile({ default_profiles: defaults });
    const report = reportFor(entries);
    const caam = report.tools.find((tool) => tool.id === "caam")!;
    expect(report.ok).toBe(false);
    expect(caam.caam?.config.status).toBe("fail");
    expect(caam.caam?.config.detail).toContain("default_profiles");
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  });

  test.each([null, {}, { claude: null }, { claude: "" }])(
    "allows CAAM's unconfigured default_profiles representation %j",
    (defaults) => {
      const entries = baseEntries();
      entries[`${HOME}/.config/caam/config.json`] = jsonFile({ default_profiles: defaults });
      const report = reportFor(entries);
      expect(report.ok).toBe(true);
      const caam = report.tools.find((tool) => tool.id === "caam")!;
      expect(caam.caam?.config.status).toBe("pass");
      expect(caam.caam?.providers.every((provider) => provider.defaultProfile === undefined)).toBe(true);
    },
  );

  test.each(["gemini", "grok", "opencode"] as const)(
    "audits CAAM profiles for selected %s without inspecting omitted providers",
    (provider) => {
      const entries = baseEntries();
      entries[`/bin/${provider}`] = executable(`/bin/${provider}`);
      entries[`${HOME}/.config/caam/config.json`] = jsonFile({
        default_profiles: { [provider]: "work", claude: "stale-unselected" },
      });
      entries[`${HOME}/.local/share/caam/profiles/claude/work/profile.json`] = textFile(REDACTION_SAMPLE);
      const metadata = `${HOME}/.local/share/caam/profiles/${provider}/work/profile.json`;
      const inspect = () => buildAgentReadinessReport({
        home: HOME, env: { HOME, PATH }, pathEntries: [PATH], collectVersions: false,
        fileSystem: Object.assign(scopedFileSystem(entries, [`agents.${provider}`, "stack.caam"]), {
          inspectGrokBinding: () => ({ status: "pass" as const, detail: "fixture-owned payload" }),
        }),
        commandRunner: { run() { throw new Error("Metadata audit must not launch providers"); } },
      });

      const stale = inspect();
      const caam = stale.tools.find((tool) => tool.id === "caam")!;
      expect(stale.ok).toBe(false);
      expect(caam.caam?.providers.map((state) => state.provider)).toEqual([provider]);
      expect(caam.caam?.providers[0]?.detail).toContain("stale");

      entries[metadata] = jsonFile({ name: "work", provider });
      const ready = inspect();
      expect(ready.ok).toBe(true);
      expect(ready.tools.find((tool) => tool.id === "caam")?.status).toBe("pass");

      entries[metadata] = textFile(REDACTION_SAMPLE);
      const malformed = inspect();
      expect(malformed.ok).toBe(false);
      expect(malformed.tools.find((tool) => tool.id === "caam")?.caam?.profiles.detail).toContain("malformed JSON");
      expect(JSON.stringify(malformed)).not.toContain(REDACTION_SAMPLE);
    },
  );

  test("selected optional CAAM providers use XDG config and the CAAM_HOME data store read-only", () => {
    const fixture = createCliFixture();
    symlinkSync(process.execPath, join(fixture.bin, "gemini"));
    const managerHome = join(fixture.home, "manager home");
    const configHome = join(fixture.home, "active configuration");
    const activeConfig = join(configHome, "caam/config.json");
    const legacyConfig = join(fixture.home, ".config/caam/config.json");
    const ignoredManagerConfig = join(managerHome, "config.json");
    const metadata = join(managerHome, "data/vault/gemini/work/meta.json");
    writeRealFile(join(fixture.home, ".acfs/state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.gemini", "stack.caam"] },
    }));
    writeRealFile(activeConfig, JSON.stringify({ default_profiles: { gemini: "work", claude: "stale-unselected" } }));
    writeRealFile(legacyConfig, REDACTION_SAMPLE);
    // CAAM_HOME owns the data store, while CAAM's global config follows XDG.
    writeRealFile(ignoredManagerConfig, REDACTION_SAMPLE);
    writeRealFile(join(managerHome, "data/profiles/claude/work/profile.json"), REDACTION_SAMPLE);
    const env = { CAAM_HOME: managerHome, XDG_CONFIG_HOME: configHome };
    const inspect = () => runAuditCli(fixture, ["--json", "--no-version"], env);

    const stale = inspect();
    expect(stale.status).toBe(1);
    const staleReport = parseCliJsonReport(stale.stdout);
    expect(staleReport.tools.map((tool) => tool.id)).toEqual(["gemini", "caam"]);
    expect(staleReport.tools[1]?.caam?.providers[0]?.detail).toContain("stale");

    writeRealFile(metadata, JSON.stringify({ name: "work", provider: "gemini" }));
    const before = new Map([activeConfig, legacyConfig, ignoredManagerConfig, metadata]
      .map((path) => [path, readFileSync(path, "utf8")]));
    const ready = inspect();
    expect(ready.status).toBe(0);
    const caam = parseCliJsonReport(ready.stdout).tools[1]!;
    expect(caam.caam?.config.paths).toEqual([activeConfig]);
    expect(caam.caam?.providers).toMatchObject([{ provider: "gemini", defaultProfile: "work", profileCount: 1, vaultProfileCount: 1 }]);
    for (const [path, bytes] of before) expect(readFileSync(path, "utf8")).toBe(bytes);

    writeFileSync(metadata, REDACTION_SAMPLE);
    const malformed = inspect();
    expect(malformed.status).toBe(1);
    expect(parseCliJsonReport(malformed.stdout).tools[1]?.caam?.profiles.detail).toContain("malformed JSON");
    expect(malformed.stdout + malformed.stderr).not.toContain(REDACTION_SAMPLE);
    expect(readFileSync(metadata, "utf8")).toBe(REDACTION_SAMPLE);
  }, 30000);

  test.each([
    ["null", null],
    ["array", []],
    ["string", "CaamConfigSecret"],
    ["number", 7],
    ["boolean", false],
  ] as const)("reports a %s CAAM config root as a structured failure", (_name, value) => {
    const fixture = createCliFixture();
    const path = join(fixture.home, ".config/caam/config.json");
    const contents = JSON.stringify(value);
    writeRealFile(path, contents);

    const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    const report = parseCliJsonReport(result.stdout);
    expect(report.ok).toBe(false);
    expect(report.tools).toHaveLength(4);
    const caam = report.tools.find((tool) => tool.id === "caam");
    expect(caam?.caam?.config.status).toBe("fail");
    expect(caam?.caam?.config.detail).toContain("root must be a JSON object");
    expect(report.tools.filter((tool) => tool.id !== "caam").every((tool) => tool.status === "pass")).toBe(true);
    expect(result.stdout + result.stderr).not.toContain("CaamConfigSecret");
    expect(readFileSync(path, "utf8")).toBe(contents);
  });

  test.each([
    ["isolated", ".local/share/caam/profiles/claude/work/profile.json"],
    ["vault", ".local/share/caam/vault/claude/work/meta.json"],
  ])("withholds malformed CAAM %s metadata from JSON and human reports", (_name, relativePath) => {
    const fixture = createCliFixture();
    const path = join(fixture.home, relativePath);
    // JSON engines can quote an offending identifier in their syntax error.
    // Keep this synthetic secret short enough to also catch truncated excerpts.
    const secret = "CaamSecret"; // ubs:ignore[js.security.hardcoded-secrets] Synthetic credential used only to test redaction.
    writeRealFile(path, secret);

    const result = runAuditCli(fixture, ["--json", "--no-version"], {}, 3000);
    expect(result.error).toBeUndefined();
    expect(result.status).toBe(1);
    const report = parseCliJsonReport(result.stdout);
    expect(report.ok).toBe(false);
    expect(report.tools.find((tool) => tool.id === "caam")?.caam?.profiles.status).toBe("fail");
    expect(result.stdout + result.stderr).not.toContain(secret);
    expect(report.tools.find((tool) => tool.id === "caam")?.caam?.profiles.detail).toContain("malformed JSON");

    const human = runAuditCli(fixture, ["--no-version"], {}, 3000);
    expect(human.error).toBeUndefined();
    expect(human.status).toBe(1);
    expect(human.stdout).toContain("[FAIL] Coding Agent Account Manager (caam)");
    expect(human.stdout + human.stderr).not.toContain(secret);
    expect(readFileSync(path, "utf8")).toBe(secret);
  });

  test("reports unreadable config as unknown without exposing contents", () => {
    const entries = baseEntries();
    entries[`${HOME}/.gemini/antigravity-cli/settings.json`] = {
      kind: "file",
      content: JSON.stringify({ credential: REDACTION_SAMPLE }),
      readable: false,
    };
    delete entries[`${HOME}/.gemini/antigravity-cli/antigravity-oauth-token`];

    const report = reportFor(entries);
    const antigravity = report.tools.find((item) => item.id === "agy");

    expect(report.ok).toBe(true);
    expect(antigravity?.status).toBe("unknown");
    expect(antigravity?.config?.status).toBe("unknown");
    expect(JSON.stringify(report)).not.toContain(REDACTION_SAMPLE);
  });

  test.each(["agent-readiness", "agent_readiness", "readiness"])("installed %s does not initialize unrelated doctor libraries", (command) => {
    const fixture = createCliFixture();
    const repo = resolve(dirname(fileURLToPath(import.meta.url)), "../../..");
    const acfsHome = join(fixture.home, ".acfs");
    const marker = join(fixture.root, "doctor-library-loaded");
    const installed: [string, string][] = [
      ["scripts/lib/doctor.sh", "bin/acfs"],
      ["scripts/agent-readiness-audit.sh", "scripts/agent-readiness-audit.sh"],
      ...["agent-readiness-audit.ts", "agent-profile-rehearsal.ts", "binary-architecture.ts"].map(
        (file): [string, string] => [`packages/manifest/src/${file}`, `packages/manifest/src/${file}`],
      ),
    ];
    for (const [from, to] of installed) {
      mkdirSync(dirname(join(acfsHome, to)), { recursive: true });
      copyFileSync(join(repo, from), join(acfsHome, to));
    }
    for (const path of ["scripts/lib/state.sh", "scripts/generated/manifest_index.sh"]) {
      mkdirSync(dirname(join(acfsHome, path)), { recursive: true });
      copyFileSync(join(repo, path), join(acfsHome, path));
    }
    writeRealFile(join(acfsHome, "state.json"), JSON.stringify({
      mode: "safe", module_selection: { schema_version: 1, selected_modules: ["agents.codex"] },
    }));
    // These modules belong to doctor, not readiness. A failing optional module
    // must not execute, delay or abort the separate audit/rehearsal command.
    for (const library of ["output.sh", "progress.sh", "gum_ui.sh", "doctor_fix.sh"]) {
      writeRealFile(join(acfsHome, "scripts", "lib", library),
        "printf '%s\\n' loaded >> \"$ACFS_DOCTOR_TEST_MARKER\"\nexit 73\n");
    }
    const env = { HOME: fixture.home, ACFS_HOME: acfsHome, ACFS_DOCTOR_TEST_MARKER: marker,
      PATH: `${dirname(process.execPath)}:/usr/bin:/bin` };
    const run = (args: string[]) => spawnSync("/bin/bash", [join(acfsHome, "bin", "acfs"), command, ...args], {
      encoding: "utf8", env,
    });
    const audit = run(["--json", "--no-version", "--home", fixture.home, "--path", fixture.bin]);
    expect([0, 1]).toContain(audit.status);
    const report = parseCliJsonReport(audit.stdout);
    expect(report.tools.map((tool) => [tool.id, tool.auth?.status ?? null])).toEqual([
      ["codex", "pass"],
    ]);
    expect(audit.stdout).not.toContain(fixture.secret);
    const rehearsal = run(["--rehearse", "--help"]);
    expect(rehearsal.status).toBe(0);
    expect(rehearsal.stdout).toContain("--profile PROVIDER:NAME");
    expect(existsSync(marker)).toBe(false);
    // Doctor still initializes its own modules; only readiness is independent.
    const doctor = spawnSync("/bin/bash", [join(acfsHome, "bin", "acfs"), "--help"], {
      encoding: "utf8", env,
    });
    expect(doctor.status).toBe(73);
    expect(existsSync(marker)).toBe(true);
  });

  test("installed `acfs agent-readiness` runs the shipped copy through the CLI dispatcher", () => {
    // Mirror install.sh: doctor.sh is bin/acfs, the wrapper lives in scripts/,
    // and the TypeScript keeps its checkout layout under packages/manifest/src.
    const fixture = createCliFixture();
    const repo = resolve(dirname(fileURLToPath(import.meta.url)), "../../..");
    // A checkpoint-free installation uses the canonical home layout. Custom
    // runtimes require their own validated checkpoint before helper dispatch.
    const acfsHome = join(fixture.home, ".acfs");
    const installed: [string, string][] = [
      ["scripts/lib/doctor.sh", "bin/acfs"],
      ["scripts/agent-readiness-audit.sh", "scripts/agent-readiness-audit.sh"],
      ...["agent-readiness-audit.ts", "agent-profile-rehearsal.ts", "binary-architecture.ts"].map(
        (file): [string, string] => [`packages/manifest/src/${file}`, `packages/manifest/src/${file}`],
      ),
    ];
    for (const [from, to] of installed) {
      mkdirSync(dirname(join(acfsHome, to)), { recursive: true });
      copyFileSync(join(repo, from), join(acfsHome, to));
    }
    const run = (args: string[]) =>
      spawnSync("/bin/bash", [join(acfsHome, "bin", "acfs"), ...args], {
        encoding: "utf8",
        env: {
          HOME: fixture.home,
          ACFS_HOME: acfsHome,
          PATH: `${dirname(process.execPath)}:/usr/bin:/bin`,
        },
      });

    // The dispatcher re-derives ACFS_BIN_DIR from the passwd home (by design),
    // so CLI presence reflects the real host; auth comes from --home.
    const audit = run(["agent-readiness", "--json", "--no-version", "--home", fixture.home, "--path", fixture.bin]);
    expect(audit.stderr).not.toContain("not found");
    expect(audit.stderr).not.toContain("unknown option");
    expect([0, 1]).toContain(audit.status);
    const report = parseCliJsonReport(audit.stdout);
    expect(report.tools.map((tool) => [tool.id, tool.auth?.status ?? null])).toEqual([
      ["claude", "pass"],
      ["codex", "pass"],
      ["agy", "pass"],
      ["caam", null],
    ]);
    expect(audit.stdout).not.toContain(fixture.secret);

    const rehearsal = run(["agent-readiness", "--rehearse", "--help"]);
    expect(rehearsal.status).toBe(0);
    expect(rehearsal.stdout).toContain("--profile PROVIDER:NAME");
  });
});
