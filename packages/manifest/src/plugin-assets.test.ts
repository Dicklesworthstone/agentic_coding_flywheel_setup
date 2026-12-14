import { strict as assert } from "node:assert";
import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  chmodSync, existsSync, linkSync, mkdirSync, mkdtempSync, readFileSync,
  renameSync, statSync, symlinkSync, writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import type { VerifiedPluginAsset } from "./plugin-archive.js";
import { buildPluginInstallPlan, type PluginPlanInput, type PlannablePluginModule } from "./plugin-plan.js";
import {
  checkPluginInstallPlan, detectPluginInstallTarget, downloadPluginInstaller,
  executePluginInstallPlan, inspectPluginInstallPlan, PluginInstallError, recoverPluginInstallPlan,
} from "./plugin-runtime.js";

const digest = (bytes: Buffer): string => createHash("sha256").update(bytes).digest("hex");
const integration = { skip: process.getuid!() === 0 ? "Asset execution requires an unprivileged Linux account" : false };
const rejected = (code: string) => (error: unknown): boolean =>
  error instanceof PluginInstallError && error.code === code;

function fixture(contents = ['{"configured":true}\n'], modes: Array<"0644" | "0755"> = []) {
  const now = Date.now();
  const home = mkdtempSync(join(tmpdir(), "acfs-plugin-assets-"));
  const assets: Record<string, VerifiedPluginAsset> = {};
  const modules: PlannablePluginModule[] = contents.map((content, index) => {
    const bytes = Buffer.from(content);
    const sourcePath = `assets/item${index}.json`;
    const sha256 = digest(bytes);
    assets[sourcePath] = { bytes, sha256, sizeBytes: bytes.length };
    return {
      id: `plugin.example.item${index}`, phase: 6, run_as: "target_user",
      enabled_by_default: false, install: [], verify: [],
      dependencies: index ? [`plugin.example.item${index - 1}`] : [],
      plugin: { packageId: "example", version: "1.0.0", sourceCommit: "a".repeat(40), pluginSha256: "b".repeat(64) },
      copy_asset: { assetId: `item${index}`, sourcePath, targetPath: `config/item${index}.json`,
        mode: modes[index] ?? "0644", sha256, sizeBytes: bytes.length },
    };
  });
  const input: PluginPlanInput = {
    modules, firstPartyModules: [], installers: {}, only: [modules.at(-1)!.id],
    target: detectPluginInstallTarget(),
    trust: {
      manifestSha256: "c".repeat(64), checksumsSha256: "d".repeat(64), reviewSha256: "e".repeat(64),
      reviewValidity: {
        reviewedAt: new Date(now - 60_000).toISOString(),
        expiresAt: new Date(now + 60 * 60_000).toISOString(),
      },
    },
  };
  const plan = buildPluginInstallPlan(input);
  const root = join(home, ".acfs/plugins/example", plan.package.pluginSha256);
  const destination = (index = 0): string => join(root, modules[index]!.copy_asset!.targetPath);
  const receiptPath = join(home, ".acfs/plugin-installs", `${plan.planSha256}.json`);
  let downloads = 0;
  const download = async (): Promise<Buffer> => {
    downloads++;
    throw new Error("Copy-only plans must not call installer transport");
  };
  return { home, input, modules, plan, assets, root, destination, receiptPath, download, count: () => downloads };
}

test("copy-only installation publishes exact modes and bytes, checks health and resumes without network", integration, async () => {
  const item = fixture(['{"configured":true}\n', "#!/bin/sh\nexit 0\n", ""], ["0644", "0755", "0644"]);
  const receipt = await executePluginInstallPlan(item.plan, item);
  assert.equal(receipt.status, "complete");
  assert.equal(item.count(), 0);
  for (let index = 0; index < item.modules.length; index++) {
    const recipe = item.modules[index]!.copy_asset!;
    assert.deepEqual(readFileSync(item.destination(index)), item.assets[recipe.sourcePath]!.bytes);
    const stat = statSync(item.destination(index));
    assert.equal(stat.mode & 0o7777, Number.parseInt(recipe.mode, 8));
    assert.equal(stat.nlink, 1);
    assert.equal(stat.uid, process.getuid!());
    assert.deepEqual(receipt.actions[item.modules[index]!.id], { status: "complete", exitCode: 0 });
  }
  for (const directory of [dirname(item.root), item.root, dirname(item.destination())])
    assert.equal(statSync(directory).mode & 0o777, 0o700);
  assert.equal((await checkPluginInstallPlan(item.plan, { home: item.home })).status, "healthy");
  const before = statSync(item.destination()).ino;
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  assert.equal(statSync(item.destination()).ino, before);
  assert.equal(item.count(), 0);
});

for (const change of ["content", "mode", "missing"] as const) {
  test(`asset health detects ${change} drift and preserves existing contents`, integration, async () => {
    const item = fixture();
    await executePluginInstallPlan(item.plan, item);
    if (change === "content") writeFileSync(item.destination(), "user customization\n");
    if (change === "mode") chmodSync(item.destination(), 0o600);
    if (change === "missing") renameSync(item.destination(), item.destination() + ".saved");
    const before = readFileSync(item.receiptPath);
    const health = await checkPluginInstallPlan(item.plan, { home: item.home });
    assert.equal(health.status, "unhealthy");
    assert.equal(health.actions[0]!.passed, false);
    assert.deepEqual(readFileSync(item.receiptPath), before);
    if (change === "missing") {
      assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
      assert.equal((await checkPluginInstallPlan(item.plan, { home: item.home })).status, "healthy");
    } else {
      const content = readFileSync(item.destination());
      const mode = statSync(item.destination()).mode;
      await assert.rejects(executePluginInstallPlan(item.plan, item), rejected("plugin_asset_conflict"));
      assert.deepEqual(readFileSync(item.destination()), content);
      assert.equal(statSync(item.destination()).mode, mode);
    }
  });
}

for (const mutation of ["bytes", "length", "digest", "missing"] as const) {
  test(`all reviewed asset payloads are checked before any publication: ${mutation}`, integration, async () => {
    const item = fixture(["first", "second"]);
    const snapshot = item.assets["assets/item1.json"]!;
    if (mutation === "bytes") snapshot.bytes.fill(120);
    if (mutation === "length") snapshot.sizeBytes++;
    if (mutation === "digest") snapshot.sha256 = "f".repeat(64);
    const assets = mutation === "missing" ? { "assets/item0.json": item.assets["assets/item0.json"]! } : item.assets;
    await assert.rejects(executePluginInstallPlan(item.plan, { ...item, assets }), rejected("plugin_asset_hash_mismatch"));
    assert.equal(existsSync(item.destination()), false);
    assert.equal(existsSync(item.root), false);
    assert.equal(existsSync(item.receiptPath), false);
    assert.equal(item.count(), 0);
  });
}

test("preflight finds a later conflicting destination before publishing an earlier asset", integration, async () => {
  const item = fixture(["first", "second"]);
  mkdirSync(dirname(item.destination(1)), { recursive: true, mode: 0o700 });
  writeFileSync(item.destination(1), "user owned content", { mode: 0o644 });
  await assert.rejects(executePluginInstallPlan(item.plan, item), rejected("plugin_asset_conflict"));
  assert.equal(existsSync(item.destination()), false);
  assert.equal(readFileSync(item.destination(1), "utf8"), "user owned content");
});

for (const hazard of ["symlink", "hardlink", "fifo", "directory", "ancestor", "permissions"] as const) {
  test(`asset placement refuses unsafe ${hazard} without publishing any selected file`, integration, async () => {
    const item = fixture(["first", "second"]);
    mkdirSync(dirname(item.destination(1)), { recursive: true, mode: 0o700 });
    const outside = join(item.home, "outside");
    writeFileSync(outside, "preserved", { mode: 0o644 });
    if (hazard === "symlink") symlinkSync(outside, item.destination(1));
    if (hazard === "hardlink") linkSync(outside, item.destination(1));
    if (hazard === "fifo") execFileSync("/usr/bin/mkfifo", [item.destination(1)]);
    if (hazard === "directory") mkdirSync(item.destination(1), { mode: 0o700 });
    if (hazard === "ancestor") {
      const prior = dirname(item.destination()) + "-preserved";
      renameSync(dirname(item.destination()), prior);
      symlinkSync(prior, dirname(item.destination()));
    }
    if (hazard === "permissions") chmodSync(item.root, 0o775);
    await assert.rejects(executePluginInstallPlan(item.plan, item), rejected("plugin_asset_unsafe"));
    assert.equal(existsSync(item.destination()), false);
    assert.equal(readFileSync(outside, "utf8"), "preserved");
    assert.equal(item.count(), 0);
  });
}

test("an existing exact file is accepted without replacing its inode", integration, async () => {
  const item = fixture();
  mkdirSync(dirname(item.destination()), { recursive: true, mode: 0o700 });
  writeFileSync(item.destination(), item.assets["assets/item0.json"]!.bytes, { mode: 0o644 });
  const before = statSync(item.destination()).ino;
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  assert.equal(statSync(item.destination()).ino, before);
});

function addInstaller(item: ReturnType<typeof fixture>, script: string): Buffer {
  const bytes = Buffer.from(script);
  item.input.modules = [...item.modules, {
    id: "plugin.example.tool", phase: 6, run_as: "target_user", enabled_by_default: false,
    install: [], verify: ["command -v -- bash >/dev/null 2>&1"],
    dependencies: [item.modules.at(-1)!.id], plugin: { ...item.modules[0]!.plugin! },
    verified_installer: { tool: "example", url: "https://example.com/install.sh", runner: "sh", args: [] },
  }];
  item.input.only = ["plugin.example.tool"];
  item.input.installers = { example: { url: "https://example.com/install.sh", sha256: digest(bytes) } };
  return bytes;
}

test("mixed plans stage an owned copy before downloader mutation and preserve dependency order", integration, async () => {
  const item = fixture(["reviewed content\n"]);
  const script = addInstaller(item,
    `test "$(cat "$HOME/.acfs/plugins/example/${item.plan.package.pluginSha256}/config/item0.json")" = 'reviewed content'\n`);
  const plan = buildPluginInstallPlan(item.input);
  assert.equal((await executePluginInstallPlan(plan, { home: item.home, assets: item.assets,
    download: async () => { item.assets["assets/item0.json"]!.bytes.fill(120); return script; },
  })).status, "complete");
  assert.equal(readFileSync(item.destination(), "utf8"), "reviewed content\n");
});

test("a destination appearing after preflight is preserved and records a failed action", integration, async () => {
  const item = fixture();
  const script = addInstaller(item, "exit 0\n");
  const plan = buildPluginInstallPlan(item.input);
  await assert.rejects(executePluginInstallPlan(plan, { home: item.home, assets: item.assets,
    download: async () => {
      mkdirSync(dirname(item.destination()), { recursive: true, mode: 0o700 });
      writeFileSync(item.destination(), "created concurrently", { mode: 0o644 });
      return script;
    },
  }), rejected("plugin_asset_conflict"));
  assert.equal(readFileSync(item.destination(), "utf8"), "created concurrently");
  const receipt = JSON.parse(readFileSync(join(item.home, ".acfs/plugin-installs", `${plan.planSha256}.json`), "utf8"));
  assert.equal(receipt.status, "failed");
  assert.equal(receipt.actions[item.modules[0]!.id].status, "failed");
  assert.equal(receipt.actions["plugin.example.tool"].status, "pending");
});

test("final verification rejects a later installer changing an already copied asset", integration, async () => {
  const item = fixture();
  const script = addInstaller(item,
    `printf changed > "$HOME/.acfs/plugins/example/${item.plan.package.pluginSha256}/config/item0.json"\n`);
  const plan = buildPluginInstallPlan(item.input);
  await assert.rejects(executePluginInstallPlan(plan, { home: item.home, assets: item.assets, download: async () => script }),
    rejected("plugin_verification_failed"));
  const health = await checkPluginInstallPlan(plan, { home: item.home });
  assert.equal(health.status, "incomplete");
  assert.equal(health.actions.find((action) => action.id === item.modules[0]!.id)!.passed, false);
});

test("copy assets reuse interrupted receipt recovery and reverify existing files before completion", integration, async () => {
  const item = fixture();
  const receipt = await executePluginInstallPlan(item.plan, item);
  const inode = statSync(item.destination()).ino;
  receipt.status = "running";
  receipt.actions[item.modules[0]!.id] = { status: "running", exitCode: null };
  writeFileSync(item.receiptPath, JSON.stringify(receipt) + "\n");
  const inspection = await inspectPluginInstallPlan(item.plan, { home: item.home });
  assert.equal(inspection.status, "interrupted");
  const recovery = await recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, { home: item.home });
  assert.deepEqual(recovery.retryModuleIds, [item.modules[0]!.id]);
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  assert.equal(statSync(item.destination()).ino, inode);
  assert.equal(item.count(), 0);
});

test("asset actions cannot enter installer transport", async () => {
  const item = fixture();
  await assert.rejects(downloadPluginInstaller(item.plan.actions[0]!, new AbortController().signal),
    rejected("plugin_download_refused"));
});

function crashPublication(item: ReturnType<typeof fixture>, point: "before_link" | "after_link" | "after_unlink" | "unlink_error"): void {
  const serialized = Object.fromEntries(Object.entries(item.assets).map(([path, asset]) =>
    [path, { ...asset, bytes: asset.bytes.toString("base64") }]));
  const script = `
    import { mock } from "bun:test";
    const fs = await import("node:fs");
    const link = fs.linkSync, unlink = fs.unlinkSync;
    const point = ${JSON.stringify(point)};
    mock.module("node:fs", () => ({ ...fs,
      linkSync(source, target) {
        if (String(source).includes("/.asset-") && point === "before_link") process.kill(process.pid, "SIGKILL");
        link(source, target);
        if (String(source).includes("/.asset-") && point === "after_link") process.kill(process.pid, "SIGKILL");
      },
      unlinkSync(path) {
        if (String(path).includes("/.asset-") && point === "unlink_error") throw Object.assign(new Error("injected unlink failure"), { code: "EIO" });
        unlink(path);
        if (String(path).includes("/.asset-") && point === "after_unlink") process.kill(process.pid, "SIGKILL");
      },
    }));
    const { executePluginInstallPlan } = await import(${JSON.stringify(new URL("./plugin-runtime.ts", import.meta.url).href)});
    const assets = ${JSON.stringify(serialized)};
    for (const asset of Object.values(assets)) asset.bytes = Buffer.from(asset.bytes, "base64");
    await executePluginInstallPlan(${JSON.stringify(item.plan)}, { home: ${JSON.stringify(item.home)}, assets });
  `;
  const child = spawnSync(process.execPath, ["--smol", "--eval", script], { encoding: "utf8", timeout: 10_000 });
  if (point === "unlink_error") assert.equal(child.status, 1, child.stderr);
  else assert.equal(child.signal, "SIGKILL", child.stderr);
}

for (const point of ["before_link", "after_link", "after_unlink"] as const) {
  test(`real SIGKILL at ${point} preserves journal evidence and recovers only its staging alias`, integration, async () => {
    const item = fixture();
    crashPublication(item, point);
    const original = readFileSync(item.receiptPath);
    const receipt = JSON.parse(original.toString("utf8"));
    const publication = receipt.actions[item.modules[0]!.id].assetPublication;
    assert.match(publication.basename, /^\.asset-[a-f0-9-]+\.tmp$/);
    const staging = join(dirname(item.destination()), publication.basename);
    assert.equal(existsSync(staging), point !== "after_unlink");
    assert.equal(existsSync(item.destination()), point !== "before_link");
    if (point === "after_link") assert.equal(statSync(item.destination()).nlink, 2);
    const inspection = await inspectPluginInstallPlan(item.plan, { home: item.home });
    assert.equal(inspection.status, "interrupted");
    const recovery = await recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, { home: item.home });
    assert.equal(existsSync(staging), false);
    assert.deepEqual(readFileSync(join(dirname(item.receiptPath), recovery.preservedReceipt)), original);
    if (point !== "before_link") assert.equal(statSync(item.destination()).nlink, 1);
    assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
    assert.equal((await checkPluginInstallPlan(item.plan, { home: item.home })).status, "healthy");
    assert.equal(item.count(), 0);
  });
}

for (const mutation of ["identity", "extra_link", "content", "mode", "replacement"] as const) {
  test(`publication recovery preserves mismatched ${mutation} evidence and every filesystem name`, integration, async () => {
    const item = fixture();
    crashPublication(item, "after_link");
    const receipt = JSON.parse(readFileSync(item.receiptPath, "utf8"));
    const publication = receipt.actions[item.modules[0]!.id].assetPublication;
    const staging = join(dirname(item.destination()), publication.basename);
    if (mutation === "identity") {
      publication.ino = (BigInt(publication.ino) + 1n).toString();
      writeFileSync(item.receiptPath, JSON.stringify(receipt) + "\n");
    }
    if (mutation === "extra_link") linkSync(staging, join(item.home, "unrelated-link"));
    if (mutation === "content") writeFileSync(item.destination(), "changed content");
    if (mutation === "mode") chmodSync(item.destination(), 0o600);
    if (mutation === "replacement") {
      renameSync(staging, staging + ".preserved");
      writeFileSync(staging, item.assets["assets/item0.json"]!.bytes, { mode: 0o644 });
    }
    const beforeReceipt = readFileSync(item.receiptPath);
    const beforeStaging = readFileSync(staging);
    const beforeTarget = readFileSync(item.destination());
    const inspection = await inspectPluginInstallPlan(item.plan, { home: item.home });
    await assert.rejects(recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, { home: item.home }),
      rejected("plugin_asset_unsafe"));
    assert.deepEqual(readFileSync(item.receiptPath), beforeReceipt);
    assert.deepEqual(readFileSync(staging), beforeStaging);
    assert.deepEqual(readFileSync(item.destination()), beforeTarget);
    const backup = `${item.plan.planSha256}.interrupted-${inspection.receiptSha256}.json`;
    assert.deepEqual(readFileSync(join(dirname(item.receiptPath), backup)), beforeReceipt);
  });
}

test("publication recovery requires the exact inspected receipt before touching its staging name", integration, async () => {
  const item = fixture();
  crashPublication(item, "after_link");
  const before = readFileSync(item.receiptPath);
  const receipt = JSON.parse(before.toString("utf8"));
  const staging = join(dirname(item.destination()), receipt.actions[item.modules[0]!.id].assetPublication.basename);
  await assert.rejects(recoverPluginInstallPlan(item.plan, "f".repeat(64), { home: item.home }),
    rejected("plugin_receipt_changed"));
  assert.equal(existsSync(staging), true);
  assert.equal(statSync(item.destination()).nlink, 2);
  assert.deepEqual(readFileSync(item.receiptPath), before);
});

test("a staging cleanup error retains running inode evidence for explicit recovery", integration, async () => {
  const item = fixture();
  crashPublication(item, "unlink_error");
  const receipt = JSON.parse(readFileSync(item.receiptPath, "utf8"));
  assert.equal(receipt.status, "failed");
  assert.equal(receipt.actions[item.modules[0]!.id].status, "running");
  assert.ok(receipt.actions[item.modules[0]!.id].assetPublication);
  assert.equal(statSync(item.destination()).nlink, 2);
  const inspection = await inspectPluginInstallPlan(item.plan, { home: item.home });
  assert.equal(inspection.status, "interrupted");
  await recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, { home: item.home });
  assert.equal(statSync(item.destination()).nlink, 1);
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
});
