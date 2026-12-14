import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync, lstatSync, mkdtempSync, readFileSync, readdirSync, statSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import type { VerifiedPluginAsset } from "./plugin-archive.js";
import {
  buildPluginInstallPlan, type PluginPlanInput, type PlannablePluginModule,
} from "./plugin-plan.js";
import {
  checkPluginInstallPlan, detectPluginInstallTarget, executePluginInstallPlan,
  inspectPluginInstallPlan, PluginInstallError, recoverPluginInstallPlan,
} from "./plugin-runtime.js";

const digest = (bytes: Buffer): string => createHash("sha256").update(bytes).digest("hex");
const integration = {
  skip: process.getuid!() === 0 ? "Asset execution requires an unprivileged Linux account" : false,
};
const rejected = (code: string) => (error: unknown): boolean =>
  error instanceof PluginInstallError && error.code === code;

function fixture(lifetime: "active" | "expired" | "future" = "active", mixed = false) {
  const home = mkdtempSync(join(tmpdir(), "acfs-plugin-asset-lifetime-"));
  const now = Date.now();
  const reviewedAt = now + (lifetime === "future" ? 60_000 : -60_000);
  const expiresAt = now + (lifetime === "expired" ? -1 : lifetime === "future" ? 120_000 : 60_000);
  const assets: Record<string, VerifiedPluginAsset> = {};
  const assetModules: PlannablePluginModule[] = ["reviewed configuration\n", "#!/bin/sh\nexit 0\n"].map((content, index) => {
    const bytes = Buffer.from(content);
    const sourcePath = `assets/item${index}`;
    const sha256 = digest(bytes);
    assets[sourcePath] = { bytes, sha256, sizeBytes: bytes.length };
    return {
      id: `plugin.example.item${index}`, phase: 6, run_as: "target_user",
      enabled_by_default: false, install: [], verify: [],
      dependencies: index ? [`plugin.example.item${index - 1}`] : [],
      plugin: { packageId: "example", version: "1.0.0", sourceCommit: "a".repeat(40), pluginSha256: "b".repeat(64) },
      copy_asset: {
        assetId: `item${index}`, sourcePath, targetPath: `config/item${index}`,
        mode: index ? "0755" : "0644", sha256, sizeBytes: bytes.length,
      },
    };
  });
  const installer = Buffer.from('printf executed > "$HOME/later-installer-ran"\n');
  const modules = [...assetModules];
  if (mixed) modules.push({
    id: "plugin.example.tool", phase: 6, run_as: "target_user", enabled_by_default: false,
    install: [], verify: ["command -v -- bash >/dev/null 2>&1"],
    dependencies: [assetModules.at(-1)!.id], plugin: { ...assetModules[0]!.plugin! },
    verified_installer: { tool: "example", url: "https://example.com/install.sh", runner: "sh", args: [] },
  });
  const input: PluginPlanInput = {
    modules, firstPartyModules: [], only: [modules.at(-1)!.id],
    installers: mixed ? { example: { url: "https://example.com/install.sh", sha256: digest(installer) } } : {},
    target: detectPluginInstallTarget(),
    trust: {
      manifestSha256: "c".repeat(64), checksumsSha256: "d".repeat(64), reviewSha256: "e".repeat(64),
      reviewValidity: { reviewedAt: new Date(reviewedAt).toISOString(), expiresAt: new Date(expiresAt).toISOString() },
    },
  };
  const plan = buildPluginInstallPlan(input);
  const root = join(home, ".acfs/plugins/example", plan.package.pluginSha256);
  const destination = (index = 0): string => join(root, assetModules[index]!.copy_asset!.targetPath);
  const receiptPath = join(home, ".acfs/plugin-installs", `${plan.planSha256}.json`);
  let downloads = 0;
  const download = async (): Promise<Buffer> => {
    downloads++;
    assert.equal(mixed, true, "Copy-only plans must not use installer transport");
    return Buffer.from(installer);
  };
  return { home, plan, assets, assetModules, root, destination, receiptPath,
    installer, download, reviewedAt, expiresAt, count: () => downloads };
}
type Fixture = ReturnType<typeof fixture>;

/** Include inode/link evidence as well as bytes, so refused retries cannot tidy it away. */
function filesystemSnapshot(home: string): Record<string, unknown> {
  const snapshot: Record<string, unknown> = {};
  const visit = (directory: string): void => {
    for (const name of readdirSync(directory).sort()) {
      const path = join(directory, name);
      const info = lstatSync(path);
      snapshot[path] = { dev: info.dev, ino: info.ino, mode: info.mode, nlink: info.nlink,
        uid: info.uid, bytes: info.isFile() ? readFileSync(path) : null };
      if (info.isDirectory()) visit(path);
    }
  };
  visit(home);
  return snapshot;
}

async function assertExpiredOperationsPreserveEvidence(item: Fixture): Promise<void> {
  const before = filesystemSnapshot(item.home);
  const receipt = readFileSync(item.receiptPath);
  const originalNow = Date.now;
  Date.now = () => item.expiresAt;
  try {
    await assert.rejects(executePluginInstallPlan(item.plan, item), rejected("plugin_review_expired"));
    await assert.rejects(checkPluginInstallPlan(item.plan, { home: item.home }), rejected("plugin_review_expired"));
    const inspection = await inspectPluginInstallPlan(item.plan, { home: item.home });
    assert.equal(inspection.healthChecked, false);
    assert.equal(inspection.receiptSha256, digest(receipt));
    await assert.rejects(recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, { home: item.home }),
      rejected("plugin_review_expired"));
  } finally {
    Date.now = originalNow;
  }
  assert.deepEqual(filesystemSnapshot(item.home), before);
}

type Boundary = "staging_write" | "publication_link" | "health_read" | "recovery_read" | "crash_after_link";

/** Change time at real asset IO in an isolated process, never after a clock-call count. */
function atFilesystemBoundary(item: Fixture, boundary: Boundary) {
  const serialized = Object.fromEntries(Object.entries(item.assets).map(([path, asset]) =>
    [path, { ...asset, bytes: asset.bytes.toString("base64") }]));
  const script = `
    import { mock } from "bun:test";
    const fs = await import("node:fs");
    const write = fs.writeFileSync, link = fs.linkSync, read = fs.readSync;
    const boundary = ${JSON.stringify(boundary)};
    const destination = ${JSON.stringify(item.destination())};
    const originalNow = Date.now;
    let advanced = false;
    Date.now = () => advanced ? ${item.expiresAt} : originalNow();
    const openedPath = (fd) => fs.readlinkSync("/proc/self/fd/" + fd);
    const staging = (path) => String(path).includes("/.asset-");
    mock.module("node:fs", () => ({ ...fs,
      writeFileSync(file, data, ...args) {
        const result = write(file, data, ...args);
        if (boundary === "staging_write" && typeof file === "number" && staging(openedPath(file))) advanced = true;
        return result;
      },
      linkSync(source, target) {
        const result = link(source, target);
        if (staging(source)) {
          if (boundary === "crash_after_link") process.kill(process.pid, "SIGKILL");
          if (boundary === "publication_link") advanced = true;
        }
        return result;
      },
      readSync(fd, ...args) {
        const count = read(fd, ...args);
        if (count > 0 && ((boundary === "health_read" && openedPath(fd) === destination) ||
            (boundary === "recovery_read" && staging(openedPath(fd))))) advanced = true;
        return count;
      },
    }));
    const runtime = await import(${JSON.stringify(new URL("./plugin-runtime.ts", import.meta.url).href)});
    const plan = ${JSON.stringify(item.plan)};
    const assets = ${JSON.stringify(serialized)};
    for (const asset of Object.values(assets)) asset.bytes = Buffer.from(asset.bytes, "base64");
    let downloads = 0;
    const options = { home: ${JSON.stringify(item.home)}, assets,
      download: async () => { downloads++; return Buffer.from(${JSON.stringify(item.installer.toString("base64"))}, "base64"); } };
    let outcome;
    try {
      if (boundary === "health_read") outcome = (await runtime.checkPluginInstallPlan(plan, options)).status;
      else if (boundary === "recovery_read") {
        const inspection = await runtime.inspectPluginInstallPlan(plan, options);
        await runtime.recoverPluginInstallPlan(plan, inspection.receiptSha256, options);
        outcome = "recovered";
      } else outcome = (await runtime.executePluginInstallPlan(plan, options)).status;
    } catch (error) {
      outcome = error instanceof runtime.PluginInstallError ? error.code : "unexpected:" + String(error);
    }
    console.log(JSON.stringify({ outcome, boundaryReached: advanced, downloads }));
  `;
  const child = spawnSync(process.execPath, ["--smol", "--eval", script], { encoding: "utf8", timeout: 10_000 });
  if (boundary === "crash_after_link") {
    assert.equal(child.signal, "SIGKILL", child.stderr);
    return null;
  }
  assert.equal(child.status, 0, child.stderr);
  const report = JSON.parse(child.stdout.trim()) as { outcome: string; boundaryReached: boolean; downloads: number };
  assert.equal(report.boundaryReached, true, "The test must reach the actual asset filesystem operation");
  assert.equal(report.outcome, "plugin_review_expired", child.stdout + child.stderr);
  return report;
}

for (const lifetime of ["expired", "future"] as const) {
  test(`${lifetime} asset reviews refuse execution, health and recovery before creating state`, integration, async () => {
    const item = fixture(lifetime);
    const code = lifetime === "expired" ? "plugin_review_expired" : "plugin_review_not_yet_valid";
    await assert.rejects(executePluginInstallPlan(item.plan, item), rejected(code));
    await assert.rejects(checkPluginInstallPlan(item.plan, { home: item.home }), rejected(code));
    await assert.rejects(recoverPluginInstallPlan(item.plan, "f".repeat(64), { home: item.home }), rejected(code));
    assert.deepEqual(readdirSync(item.home), []);
    assert.equal(item.count(), 0);
  });
}

test("valid asset review installs exact files, verifies health and reuses their inodes without transport", integration, async () => {
  const item = fixture();
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  const inodes = item.assetModules.map((module, index) => {
    const asset = module.copy_asset!;
    assert.deepEqual(readFileSync(item.destination(index)), item.assets[asset.sourcePath]!.bytes);
    const info = statSync(item.destination(index));
    assert.equal(info.mode & 0o7777, Number.parseInt(asset.mode, 8));
    assert.equal(info.nlink, 1);
    return info.ino;
  });
  assert.equal((await checkPluginInstallPlan(item.plan, { home: item.home })).status, "healthy");
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  assert.deepEqual(item.assetModules.map((_, index) => statSync(item.destination(index)).ino), inodes);
  assert.equal(item.count(), 0);
  await assertExpiredOperationsPreserveEvidence(item);
});

for (const boundary of ["staging_write", "publication_link"] as const) {
  test(`expiry at asset ${boundary} preserves failure evidence and prevents the next asset and installer`, integration, async () => {
    const item = fixture("active", true);
    const report = atFilesystemBoundary(item, boundary)!;
    assert.equal(report.downloads, 1, "The later installer may be staged, but it must never execute");
    const receipt = JSON.parse(readFileSync(item.receiptPath, "utf8"));
    assert.equal(receipt.status, "failed");
    const first = receipt.actions[item.assetModules[0]!.id];
    if (boundary === "staging_write") {
      assert.deepEqual(first, { status: "failed", exitCode: 130 });
      assert.equal(existsSync(item.destination()), false);
    } else {
      assert.equal(first.status, "running");
      assert.equal(first.exitCode, null);
      assert.match(first.assetPublication.basename, /^\.asset-[a-f0-9-]+\.tmp$/);
      assert.deepEqual(readFileSync(item.destination()), item.assets["assets/item0"]!.bytes);
      assert.equal(statSync(item.destination()).nlink, 1);
    }
    assert.deepEqual(receipt.actions[item.assetModules[1]!.id], { status: "pending", exitCode: null });
    assert.deepEqual(receipt.actions["plugin.example.tool"], { status: "pending", exitCode: null });
    assert.equal(existsSync(item.destination(1)), false);
    assert.equal(existsSync(join(item.home, "later-installer-ran")), false);
    await assertExpiredOperationsPreserveEvidence(item);
  });
}

test("expiry while health reads a matching copied asset cannot report healthy or change its receipt", integration, async () => {
  const item = fixture();
  await executePluginInstallPlan(item.plan, item);
  const before = filesystemSnapshot(item.home);
  const report = atFilesystemBoundary(item, "health_read")!;
  assert.equal(report.downloads, 0);
  assert.deepEqual(filesystemSnapshot(item.home), before);
});

test("valid recovery consumes only the journaled staging alias and resumes the exact copied asset", integration, async () => {
  const item = fixture();
  atFilesystemBoundary(item, "crash_after_link");
  const original = readFileSync(item.receiptPath);
  const receipt = JSON.parse(original.toString("utf8"));
  const publication = receipt.actions[item.assetModules[0]!.id].assetPublication;
  const staging = join(dirname(item.destination()), publication.basename);
  const inode = statSync(item.destination()).ino;
  assert.equal(statSync(staging).ino, inode);
  assert.equal(statSync(staging).nlink, 2);
  const inspection = await inspectPluginInstallPlan(item.plan, { home: item.home });
  assert.equal(inspection.status, "interrupted");
  const recovery = await recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, { home: item.home });
  assert.deepEqual(readFileSync(join(dirname(item.receiptPath), recovery.preservedReceipt)), original);
  assert.equal(existsSync(staging), false);
  assert.equal(statSync(item.destination()).nlink, 1);
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  assert.equal(statSync(item.destination()).ino, inode);
  assert.equal((await checkPluginInstallPlan(item.plan, { home: item.home })).status, "healthy");
  assert.equal(item.count(), 0);
});

test("expiry during recovery's staging read preserves the active receipt and linked publication evidence", integration, async () => {
  const item = fixture();
  atFilesystemBoundary(item, "crash_after_link");
  const original = readFileSync(item.receiptPath);
  const receipt = JSON.parse(original.toString("utf8"));
  const publication = receipt.actions[item.assetModules[0]!.id].assetPublication;
  const staging = join(dirname(item.destination()), publication.basename);
  const inode = statSync(staging).ino;
  const report = atFilesystemBoundary(item, "recovery_read")!;
  assert.equal(report.downloads, 0);
  assert.deepEqual(readFileSync(item.receiptPath), original);
  assert.deepEqual(readFileSync(staging), item.assets["assets/item0"]!.bytes);
  assert.deepEqual(readFileSync(item.destination()), item.assets["assets/item0"]!.bytes);
  assert.equal(statSync(staging).ino, inode);
  assert.equal(statSync(item.destination()).ino, inode);
  assert.equal(statSync(staging).nlink, 2);
  assert.equal(statSync(item.destination()).nlink, 2);
  const backup = join(dirname(item.receiptPath), `${item.plan.planSha256}.interrupted-${digest(original)}.json`);
  assert.deepEqual(readFileSync(backup), original);
  assert.equal((await inspectPluginInstallPlan(item.plan, { home: item.home })).status, "interrupted");
  await assertExpiredOperationsPreserveEvidence(item);
});
