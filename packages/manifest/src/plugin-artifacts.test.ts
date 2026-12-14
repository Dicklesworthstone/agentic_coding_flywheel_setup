import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { buildPluginInstallPlan, type PlannablePluginModule, type PluginArtifactAction, type PluginPlanInput } from "./plugin-plan.js";
import {
  checkPluginInstallPlan, detectPluginInstallTarget, executePluginInstallPlan,
  inspectPluginInstallPlan, PluginInstallError, recoverPluginInstallPlan,
} from "./plugin-runtime.js";

const hash = (bytes: Buffer): string => createHash("sha256").update(bytes).digest("hex");
const integration = { skip: process.getuid!() === 0 ? "Raw artifacts install as an unprivileged account" : false };
const rejected = (code: string) => (error: unknown): boolean => error instanceof PluginInstallError && error.code === code;
const MiB = 1024 * 1024;

function fixture(payloads: Buffer[]) {
  const home = mkdtempSync(join(tmpdir(), "acfs-plugin-artifacts-"));
  const modules: PlannablePluginModule[] = payloads.map((bytes, index) => ({
    id: `plugin.example.file${index}`, phase: 6, run_as: "target_user", enabled_by_default: false,
    install: [], verify: [], dependencies: index ? [`plugin.example.file${index - 1}`] : [],
    plugin: { packageId: "example", version: "1.0.0", sourceCommit: "a".repeat(40), pluginSha256: "b".repeat(64) },
    release_artifact: { assetId: `file${index}`, url: `https://example.com/file${index}.bin`,
      sha256: hash(bytes), sizeBytes: bytes.length, targetPath: `bin/file${index}`, mode: "0755", format: "raw" },
  }));
  const input: PluginPlanInput = {
    modules, firstPartyModules: [], installers: {}, only: [modules.at(-1)!.id],
    target: detectPluginInstallTarget(), trust: { manifestSha256: "c".repeat(64), checksumsSha256: "d".repeat(64) },
  };
  const plan = buildPluginInstallPlan(input);
  const root = join(home, ".acfs/plugins/example", plan.package.pluginSha256);
  const destination = (index = 0): string => join(root, modules[index]!.release_artifact!.targetPath);
  let fetched = 0;
  const downloadArtifact = async (action: PluginArtifactAction): Promise<Buffer> => {
    fetched++;
    return payloads[modules.findIndex((entry) => entry.id === action.id)]!;
  };
  const download = async (): Promise<Buffer> => { throw new Error("File-only installation must never fetch an installer"); };
  return { home, modules, input, plan, root, destination, downloadArtifact, download, count: () => fetched };
}

function scriptModule(item: ReturnType<typeof fixture>, id: string, bytes: Buffer, dependencies: string[]): PlannablePluginModule {
  item.input.installers[id] = { url: `https://example.com/${id}.sh`, sha256: hash(bytes) };
  return { id: `plugin.example.${id}`, phase: 6, run_as: "target_user", enabled_by_default: false,
    install: [], verify: ["command -v -- bash >/dev/null 2>&1"], dependencies, plugin: { ...item.modules[0]!.plugin! },
    verified_installer: { tool: id, url: `https://example.com/${id}.sh`, runner: "sh" } };
}

test("artifact staging owns returned buffers before a later transport can mutate them", integration, async () => {
  const first = Buffer.from("reviewed first file");
  const second = Buffer.from("reviewed second file");
  const expected = Buffer.from(first);
  const item = fixture([first, second]);
  await executePluginInstallPlan(item.plan, { ...item, downloadArtifact: async (action) => {
    if (action.id.endsWith("file1")) { first.fill(120); return second; }
    return first;
  } });
  assert.deepEqual(readFileSync(item.destination()), expected);
  assert.deepEqual(readFileSync(item.destination(1)), second);
});

test("adding a release does not widen the independent32MiB installer script budget", integration, async () => {
  const item = fixture([Buffer.from("release")]);
  const script = Buffer.alloc(8 * MiB, 35);
  Buffer.from("exit 37\n").copy(script);
  const scripts = Array.from({ length: 5 }, (_, index) => scriptModule(item, `script${index}`, script,
    [index ? `plugin.example.script${index - 1}` : item.modules[0]!.id]));
  item.input.modules = [...item.modules, ...scripts];
  item.input.only = [scripts.at(-1)!.id];
  const plan = buildPluginInstallPlan(item.input);
  await assert.rejects(executePluginInstallPlan(plan, { ...item, download: async () => script }),
    rejected("plugin_download_refused"));
  assert.equal(existsSync(item.root), false);
  assert.equal(existsSync(join(item.home, ".acfs/plugin-installs", `${plan.planSha256}.json`)), false);
});

test("combined128MiB staging refuses a second64MiB release before fetching it when scripts consume room", integration, async () => {
  const large = Buffer.alloc(64 * MiB);
  const item = fixture([large, large]);
  const script = Buffer.from("exit 37\n");
  const before = scriptModule(item, "before", script, []);
  item.modules[0]!.dependencies = [before.id];
  item.input.modules = [before, ...item.modules];
  const plan = buildPluginInstallPlan(item.input);
  await assert.rejects(executePluginInstallPlan(plan, { ...item, download: async () => script }),
    rejected("plugin_download_refused"));
  assert.equal(item.count(), 1);
  assert.equal(existsSync(item.root), false);
});

test("raw artifacts retain their exact publication journal across SIGKILL and explicit recovery", integration, async () => {
  const bytes = Buffer.from("reviewed raw binary bytes");
  const item = fixture([bytes]);
  const code = `
    import {mock} from "bun:test";
    const fs = await import("node:fs"), link = fs.linkSync;
    mock.module("node:fs", () => ({...fs, linkSync(source,target) {
      link(source,target);
      if (String(source).includes("/.asset-")) process.kill(process.pid,"SIGKILL");
    }}));
    const {executePluginInstallPlan} = await import(${JSON.stringify(new URL("./plugin-runtime.ts", import.meta.url).href)});
    await executePluginInstallPlan(${JSON.stringify(item.plan)}, {home:${JSON.stringify(item.home)},
      downloadArtifact:async()=>Buffer.from(${JSON.stringify(bytes.toString("base64"))},"base64")});
  `;
  const child = spawnSync(process.execPath, ["--smol", "--eval", code], { encoding: "utf8", timeout: 10_000 });
  assert.equal(child.signal, "SIGKILL", child.stderr);
  assert.equal(statSync(item.destination()).nlink, 2);
  const inspection = await inspectPluginInstallPlan(item.plan, item);
  assert.equal(inspection.status, "interrupted");
  assert.ok(inspection.receipt!.actions[item.modules[0]!.id]!.assetPublication);
  await recoverPluginInstallPlan(item.plan, inspection.receiptSha256!, item);
  assert.equal(statSync(item.destination()).nlink, 1);
  assert.equal((await executePluginInstallPlan(item.plan, item)).status, "complete");
  assert.equal((await checkPluginInstallPlan(item.plan, item)).status, "healthy");
  assert.deepEqual(readFileSync(item.destination()), bytes);
});
