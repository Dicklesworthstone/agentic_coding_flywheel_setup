import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import {
  buildPluginInstallPlan, type PlannablePluginModule, type PluginInstallAction,
} from "./plugin-plan.js";
import {
  checkPluginInstallPlan, detectPluginInstallTarget, executePluginInstallPlan,
} from "./plugin-runtime.js";

const digest = (bytes: Buffer): string => createHash("sha256").update(bytes).digest("hex");
const integration = {
  skip: process.getuid!() === 0 ? "Raw release execution requires an unprivileged Linux account" : false,
};

function fixture() {
  const home = mkdtempSync(join(tmpdir(), "acfs-plugin-artifact-lifetime-"));
  const now = Date.now();
  const expiresAt = now + 3_600_000;
  const plugin = {
    packageId: "example", version: "1.0.0", sourceCommit: "a".repeat(40), pluginSha256: "b".repeat(64),
  };
  const scripts: Record<string, Buffer> = {
    "plugin.example.before": Buffer.from('printf before > "$HOME/before-installer-ran"\n'),
    "plugin.example.after": Buffer.from('printf after > "$HOME/after-installer-ran"\n'),
  };
  const script = (name: "before" | "after", dependencies: string[]): PlannablePluginModule => ({
    id: `plugin.example.${name}`, phase: 6, run_as: "target_user", enabled_by_default: false,
    install: [], verify: ["command -v -- bash >/dev/null 2>&1"], dependencies, plugin,
    verified_installer: { tool: name, url: `https://example.com/${name}.sh`, runner: "sh" },
  });
  // Executable release files must be published as data, never invoked implicitly.
  const payload = Buffer.from('#!/bin/sh\nprintf unexpected > "$HOME/artifact-executed"\nexit 97\n');
  const artifact: PlannablePluginModule = {
    id: "plugin.example.payload", phase: 6, run_as: "target_user", enabled_by_default: false,
    install: [], verify: [], dependencies: ["plugin.example.before"], plugin,
    release_artifact: {
      assetId: "payload", url: "https://example.com/releases/v1/payload", sha256: digest(payload),
      sizeBytes: payload.length, targetPath: "bin/payload", mode: "0755", format: "raw",
    },
  };
  const modules = [script("before", []), artifact, script("after", [artifact.id])];
  const plan = buildPluginInstallPlan({
    modules, firstPartyModules: [], only: [modules.at(-1)!.id],
    installers: Object.fromEntries(["before", "after"].map((name) => [name, {
      url: `https://example.com/${name}.sh`, sha256: digest(scripts[`plugin.example.${name}`]!),
    }])),
    target: detectPluginInstallTarget(),
    trust: {
      manifestSha256: "c".repeat(64), checksumsSha256: "d".repeat(64), reviewSha256: "e".repeat(64),
      reviewValidity: { reviewedAt: new Date(now - 60_000).toISOString(), expiresAt: new Date(expiresAt).toISOString() },
    },
  });
  const root = join(home, ".acfs/plugins/example", plan.package.pluginSha256);
  const destination = join(root, artifact.release_artifact!.targetPath);
  const receiptPath = join(home, ".acfs/plugin-installs", `${plan.planSha256}.json`);
  const markers = ["before-installer-ran", "after-installer-ran", "artifact-executed"].map((name) => join(home, name));
  return { home, now, expiresAt, scripts, payload, plan, root, destination, receiptPath, markers };
}
type Fixture = ReturnType<typeof fixture>;

function assertNotExecuted(item: Fixture): void {
  assert.equal(existsSync(item.root), false, "No release file may be published while payload acquisition is pending");
  for (const marker of item.markers) assert.equal(existsSync(marker), false, "No selected installer may run before all payloads are accepted");
}

test("a live reviewed mixed plan acquires every payload before execution and resumes exact release bytes", integration, async () => {
  const item = fixture();
  const acquired: string[] = [];
  const download = async (action: PluginInstallAction): Promise<Buffer> => {
    assertNotExecuted(item);
    acquired.push(action.id);
    const bytes = item.scripts[action.id];
    assert.ok(bytes, "Only selected installer payloads may use installer transport");
    return Buffer.from(bytes);
  };
  const receipt = await executePluginInstallPlan(item.plan, {
    home: item.home, download,
    downloadArtifact: async (action) => {
      assertNotExecuted(item);
      acquired.push(action.id);
      return Buffer.from(item.payload);
    },
  });
  assert.equal(receipt.status, "complete");
  assert.deepEqual(acquired, item.plan.actions.map((action) => action.id));
  assert.deepEqual(readFileSync(item.destination), item.payload);
  assert.equal(statSync(item.destination).mode & 0o7777, 0o755);
  assert.equal(statSync(item.destination).nlink, 1);
  assert.equal(readFileSync(item.markers[0]!, "utf8"), "before");
  assert.equal(readFileSync(item.markers[1]!, "utf8"), "after");
  assert.equal(existsSync(item.markers[2]!), false);
  const inode = statSync(item.destination).ino;
  const noDownload = async (): Promise<Buffer> => assert.fail("Health and completed retry must not fetch payloads");
  const options = { home: item.home, download: noDownload, downloadArtifact: noDownload };
  assert.equal((await checkPluginInstallPlan(item.plan, options)).status, "healthy");
  assert.equal((await executePluginInstallPlan(item.plan, options)).status, "complete");
  assert.equal(statSync(item.destination).ino, inode);
  assert.deepEqual(readFileSync(item.destination), item.payload);
});

type Boundary = "artifact_pending" | "artifact_result" | "installer_result";

/** Advance the wall clock at a real transport boundary in an isolated process. */
function expireDuringAcquisition(item: Fixture, boundary: Boundary) {
  const encodedScripts = Object.fromEntries(Object.entries(item.scripts).map(([id, bytes]) => [id, bytes.toString("base64")]));
  const code = `
    import { strict as assert } from "node:assert";
    import { existsSync } from "node:fs";
    const { executePluginInstallPlan, PluginInstallError } = await import(${JSON.stringify(new URL("./plugin-runtime.ts", import.meta.url).href)});
    const boundary = ${JSON.stringify(boundary)};
    const scripts = ${JSON.stringify(encodedScripts)};
    const calls = [];
    const markers = ${JSON.stringify(item.markers)};
    const payload = Buffer.from(${JSON.stringify(item.payload.toString("base64"))}, "base64");
    let expired = false, signal, releasePending;
    Date.now = () => expired ? ${item.expiresAt} : ${item.now};
    const untouched = () => {
      assert.equal(existsSync(${JSON.stringify(item.root)}), false);
      for (const marker of markers) assert.equal(existsSync(marker), false);
    };
    let outcome;
    try {
      outcome = (await executePluginInstallPlan(${JSON.stringify(item.plan)}, {
        home: ${JSON.stringify(item.home)},
        download: async (action, activeSignal) => {
          untouched(); calls.push(action.id); signal = activeSignal;
          if (boundary === "installer_result" && action.id === "plugin.example.after") {
            await Promise.resolve(); expired = true;
          }
          return Buffer.from(scripts[action.id], "base64");
        },
        downloadArtifact: async (action, activeSignal) => {
          untouched(); calls.push(action.id); signal = activeSignal;
          if (boundary === "artifact_pending") {
            expired = true;
            // Deliberately ignore AbortSignal: authority must not depend on cooperation.
            return new Promise((accept) => { releasePending = () => accept(payload); });
          }
          if (boundary === "artifact_result") { await Promise.resolve(); expired = true; }
          return payload;
        },
      })).status;
    } catch (error) {
      outcome = error instanceof PluginInstallError ? error.code : "unexpected:" + String(error);
    }
    const aborted = signal?.aborted === true;
    // A late transport result must stay inert even after the wall clock moves back.
    expired = false;
    if (releasePending) releasePending();
    await new Promise((accept) => setImmediate(accept));
    untouched();
    console.log(JSON.stringify({ outcome, calls, aborted, lateResultReleased: !!releasePending }));
  `;
  const child = spawnSync(process.execPath, ["--smol", "--eval", code], { encoding: "utf8", timeout: 10_000 });
  assert.equal(child.error, undefined, child.stderr);
  assert.equal(child.signal, null, child.stderr);
  assert.equal(child.status, 0, child.stderr);
  return JSON.parse(child.stdout.trim()) as {
    outcome: string; calls: string[]; aborted: boolean; lateResultReleased: boolean;
  };
}

for (const boundary of ["artifact_pending", "artifact_result", "installer_result"] as const) {
  test(`expiry at ${boundary} stops mixed release installation before publication or installer execution`, integration, () => {
    const item = fixture();
    const result = expireDuringAcquisition(item, boundary);
    assert.equal(result.outcome, "plugin_review_expired");
    assert.equal(result.aborted, true);
    assert.equal(result.lateResultReleased, boundary === "artifact_pending");
    assert.deepEqual(result.calls, item.plan.actions.slice(0, boundary === "installer_result" ? 3 : 2).map((action) => action.id));
    assertNotExecuted(item);
    assert.equal(existsSync(item.receiptPath), false, "Expired staging cannot create a successful or running receipt");
  });
}
