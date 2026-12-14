import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  chmodSync, copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync,
  readFileSync, readdirSync, symlinkSync, writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, extname, join, resolve } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { parse as parseYaml } from "yaml";
import {
  loadPluginInstallBundle, parsePluginInstallArguments, pluginInstallMain,
  type PluginInstallCommandServices,
} from "./plugin-install.js";
import { buildPluginArchive, pluginArchiveBytes } from "./plugin-pack.js";
import type { PluginInstallPlan } from "./plugin-plan.js";
import {
  checkPluginInstallPlan, detectPluginInstallTarget, executePluginInstallPlan,
  inspectPluginInstallPlan,
} from "./plugin-runtime.js";

const sourceDirectory = dirname(fileURLToPath(import.meta.url));
const projectRoot = resolve(sourceDirectory, "../../..");
const extension = extname(import.meta.url);
const executableArgs = process.versions.bun ? ["--smol"] : [];
const hash = (bytes: string | Uint8Array): string => createHash("sha256").update(bytes).digest("hex");
const hostTarget = (() => {
  try { return detectPluginInstallTarget(); } catch { return undefined; }
})();
const target = hostTarget ?? { os: "ubuntu", version: "26.04", arch: "x86_64", libc: "glibc" };
const targetText = [target.os, target.version, target.arch, target.libc].join("/");
const executionSkip = !hostTarget || process.getuid?.() === 0 || process.getuid?.() !== process.geteuid?.()
  ? "Requires an unprivileged Linux/glibc user" : false;

function pluginModule(id: string, install: Record<string, unknown>, verify: Array<{ kind: "command_exists"; command: string }> = []) {
  return {
    id, description: "Reviewed asset acceptance fixture.", category: "tools", phase: 6,
    run_as: "target_user", optional: false, enabled_by_default: false,
    dependencies: [] as string[], install, verify, docs_url: "https://example.com/docs",
  };
}

function fixture(mixed = false) {
  const directory = mkdtempSync(join(tmpdir(), "acfs-asset-cli-"));
  const source = join(directory, "source");
  const home = join(directory, "target-home");
  mkdirSync(join(source, "assets"), { recursive: true });
  mkdirSync(home, { mode: 0o700 });
  const assets = [
    {
      id: "plugin.asset_fixture.settings", assetId: "settings",
      sourcePath: "assets/settings.toml", targetPath: "config/settings.toml", mode: "0644" as const,
      bytes: Buffer.from("[tool]\nenabled = true\n"),
    },
    {
      id: "plugin.asset_fixture.helper", assetId: "helper",
      sourcePath: "assets/helper.sh", targetPath: "bin/helper.sh", mode: "0755" as const,
      // A copied executable is never implicitly an installer or a health command.
      bytes: Buffer.from('#!/bin/sh\nprintf "unexpected execution\\n" > "$HOME/asset-executed"\nexit 97\n'),
    },
  ];
  const modules = assets.map((asset) => pluginModule(asset.id, {
    kind: "copy_asset", assetId: asset.assetId, sourcePath: asset.sourcePath,
    targetPath: asset.targetPath, mode: asset.mode,
  }));
  if (mixed) {
    const checksums = parseYaml(readFileSync(join(projectRoot, "checksums.yaml"), "utf8"));
    modules.push(pluginModule("plugin.asset_fixture.installer", {
      kind: "verified_installer", tool: "bun", url: checksums.installers.bun.url,
      runner: "bash", args: [], env: [],
    }, [{ kind: "command_exists", command: "bun" }]));
  }
  const capabilities = ["copy_asset", "doctor_check", ...(mixed ? ["verified_installer"] : [])];
  const manifest = {
    schema: "acfs.plugin-package.v1", schemaVersion: 1,
    packageId: "asset.fixture", displayName: "Asset Fixture", version: "1.0.0",
    description: "Reviewed packaged configuration and executable assets.",
    publisher: {
      name: "Acceptance Maintainer", contactUrl: "https://example.com/security",
      sourceUrl: "https://example.com/source",
    },
    license: "MIT",
    provenance: {
      generatedAt: "2026-05-08T00:00:00Z", sourceRef: "main", sourceCommit: "a".repeat(40),
      acfsManifestVersion: parseYaml(readFileSync(join(projectRoot, "acfs.manifest.yaml"), "utf8")).version,
    },
    targets: [{ os: target.os, versions: [target.version], arch: [target.arch], libc: [target.libc] }],
    capabilities: { allowed: capabilities, reviewRequired: [] as string[], disallowed: ["arbitrary_shell", "secret_values"] },
    modules,
    offline: { bundlingPolicy: mixed ? "metadata_only" : "bundled", liveAuthRequired: false, providerInteractionRequired: false },
    extensions: { archiveFiles: assets.map((asset) => ({ path: asset.sourcePath, sha256: hash(asset.bytes) })) },
  };
  const archive = join(directory, "reviewed-package.tar.gz");
  const reviewPath = join(directory, "maintainer-review.json");
  const review = {
    schema: "acfs.plugin-review.v1", packageId: manifest.packageId, version: manifest.version,
    sourceCommit: manifest.provenance.sourceCommit, packageSha256: "",
    reviewer: "Independently selected acceptance maintainer",
    reviewedAt: new Date(Date.now() - 60_000).toISOString(),
    expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
    target, approvedCapabilities: [...capabilities],
  };
  const writeReview = () => writeFileSync(reviewPath, JSON.stringify(review) + "\n");
  const publish = () => {
    writeFileSync(join(source, "plugin.json"), JSON.stringify(manifest) + "\n");
    const build = buildPluginArchive(source);
    writeFileSync(archive, pluginArchiveBytes(build));
    review.packageSha256 = build.packageSha256;
    writeReview();
  };
  writeFileSync(join(source, "README.md"), "Inert asset acceptance package.\n");
  writeFileSync(join(source, "LICENSE"), "MIT\n");
  for (const asset of assets) writeFileSync(join(source, asset.sourcePath), asset.bytes);
  publish();
  const args = ["--archive", archive, "--review", reviewPath, "--target", targetText,
    "--only", modules.map((module) => module.id).join(",")];
  return { directory, source, home, assets, manifest, archive, reviewPath, review, args, publish, writeReview };
}
type Fixture = ReturnType<typeof fixture>;

function runPreview(item: Fixture, args = item.args) {
  const result = spawnSync(process.execPath,
    [...executableArgs, join(sourceDirectory, `plugin-install${extension}`), ...args, "--json"],
    { cwd: projectRoot, encoding: "utf8", timeout: 10_000 });
  assert.equal(result.error, undefined);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0, result.stdout + result.stderr);
  return JSON.parse(result.stdout) as { status: string; acquisition: string; plan: PluginInstallPlan };
}

function harness(item: Fixture) {
  let bundle: Awaited<ReturnType<typeof loadPluginInstallBundle>> | undefined;
  const messages: string[] = [];
  const calls = { execute: 0, download: 0, prepareCache: 0, executeCached: 0 };
  const services: PluginInstallCommandServices = {
    loadPlan: async (options) => {
      bundle = await loadPluginInstallBundle(options);
      return bundle.plan;
    },
    execute: async (plan, signal) => {
      calls.execute++;
      assert.ok(bundle);
      return executePluginInstallPlan(plan, {
        home: item.home, signal, assets: bundle.assets,
        download: async () => { calls.download++; assert.fail("copy_asset must never fetch an installer"); },
      });
    },
    check: (plan, signal) => checkPluginInstallPlan(plan, { home: item.home, signal }),
    inspect: (plan, signal) => inspectPluginInstallPlan(plan, { home: item.home, signal }),
    prepareCache: async () => { calls.prepareCache++; assert.fail("Asset plans must fail before cache preparation"); },
    executeCached: async () => { calls.executeCached++; assert.fail("Asset plans must fail before cached execution"); },
    write: (message) => messages.push(message),
  };
  const invoke = async (extra: string[] = []) => {
    const code = await pluginInstallMain([...item.args, ...extra, "--json"], services);
    return { code, output: JSON.parse(messages.at(-1)!) };
  };
  return { services, calls, invoke };
}

function installedPath(item: Fixture, plan: PluginInstallPlan, targetPath: string): string {
  return join(item.home, ".acfs/plugins", item.manifest.packageId, plan.package.pluginSha256, targetPath);
}

test("real asset CLI preview binds reviewed bytes, modes and explicit selection without installing", () => {
  const item = fixture();
  const before = readdirSync(item.directory).sort();
  const output = runPreview(item);
  assert.equal(output.status, "planned");
  assert.equal(output.acquisition, "archive");
  assert.equal(output.plan.package.pluginSha256, hash(readFileSync(item.archive)));
  assert.equal(output.plan.trust.reviewSha256, hash(readFileSync(item.reviewPath)));
  assert.match(output.plan.planSha256, /^[a-f0-9]{64}$/);
  assert.equal(runPreview(item).plan.planSha256, output.plan.planSha256);
  assert.equal(output.plan.actions.length, 2);
  for (const asset of item.assets) {
    const action = output.plan.actions.find((entry) => entry.id === asset.id)!;
    assert.ok(action && "asset" in action && action.asset);
    assert.deepEqual(action.asset, {
      assetId: asset.assetId, sourcePath: asset.sourcePath, targetPath: asset.targetPath,
      mode: asset.mode, sha256: hash(asset.bytes), sizeBytes: asset.bytes.length,
    });
    assert.deepEqual(action.verify, []);
    assert.equal(action.installer, undefined);
  }
  const selection = [...item.args];
  selection[selection.indexOf("--only") + 1] = item.assets[0]!.id;
  const selected = runPreview(item, selection).plan;
  assert.deepEqual(selected.actions.map((action) => action.id), [item.assets[0]!.id]);
  assert.notEqual(selected.planSha256, output.plan.planSha256);
  assert.deepEqual(readdirSync(item.home), []);
  assert.deepEqual(readdirSync(item.directory).sort(), before);
});

test("approved asset CLI installs both modes, remains idempotent, and reports content/mode drift without replacing it", {
  skip: executionSkip,
}, async () => {
  const item = fixture();
  const command = harness(item);
  const preview = await command.invoke();
  assert.equal(preview.code, 0, JSON.stringify(preview.output));
  const plan = preview.output.plan as PluginInstallPlan;
  const approval = ["--yes", "--accept-plan", plan.planSha256];
  const applied = await command.invoke(approval);
  assert.equal(applied.code, 0, JSON.stringify(applied.output));
  assert.equal(applied.output.status, "complete");
  const paths = item.assets.map((asset) => installedPath(item, plan, asset.targetPath));
  const inodes = paths.map((path) => lstatSync(path).ino);
  for (const [index, asset] of item.assets.entries()) {
    assert.deepEqual(readFileSync(paths[index]!), asset.bytes);
    assert.equal(lstatSync(paths[index]!).mode & 0o7777, Number.parseInt(asset.mode, 8));
  }
  assert.equal(existsSync(join(item.home, "asset-executed")), false);
  assert.equal((await command.invoke(["--check"])).output.health.status, "healthy");
  assert.equal((await command.invoke(approval)).code, 0);
  assert.deepEqual(paths.map((path) => lstatSync(path).ino), inodes);

  const receiptPath = join(item.home, ".acfs/plugin-installs", `${plan.planSha256}.json`);
  const receiptBeforeHealth = readFileSync(receiptPath);
  const altered = Buffer.from("User configuration must survive a conflicting reinstall.\n");
  writeFileSync(paths[0]!, altered);
  chmodSync(paths[1]!, 0o644);
  const checked = await command.invoke(["--check"]);
  assert.equal(checked.code, 1, JSON.stringify(checked.output));
  assert.equal(checked.output.health.status, "unhealthy");
  assert.deepEqual(checked.output.health.actions.map((action: { passed: boolean }) => action.passed), [false, false]);
  assert.deepEqual(readFileSync(receiptPath), receiptBeforeHealth);
  const retry = await command.invoke(approval);
  assert.equal(retry.code, 1, JSON.stringify(retry.output));
  assert.equal(retry.output.diagnostic.code, "plugin_asset_conflict");
  assert.deepEqual(readFileSync(paths[0]!), altered);
  assert.equal(lstatSync(paths[1]!).mode & 0o7777, 0o644);
  assert.deepEqual(paths.map((path) => lstatSync(path).ino), inodes);
  assert.equal(command.calls.download, 0);
  assert.equal(command.calls.prepareCache + command.calls.executeCached, 0);
  assert.equal(existsSync(join(item.home, "asset-executed")), false);
});

test("asset CLI refuses stale plan consent and missing copy capability review before creating state", async () => {
  const item = fixture();
  const command = harness(item);
  const preview = await command.invoke();
  assert.equal(preview.code, 0, JSON.stringify(preview.output));
  item.manifest.modules[0]!.install.mode = "0755";
  item.publish();
  const stale = await command.invoke(["--yes", "--accept-plan", preview.output.plan.planSha256]);
  assert.equal(stale.code, 1, JSON.stringify(stale.output));
  assert.equal(stale.output.diagnostic.code, "plugin_plan_changed");
  assert.equal(command.calls.execute, 0);
  assert.deepEqual(readdirSync(item.home), []);
  item.review.approvedCapabilities = ["doctor_check"];
  item.writeReview();
  await assert.rejects(loadPluginInstallBundle(parsePluginInstallArguments(item.args)));
  assert.deepEqual(readdirSync(item.home), []);
});

test("asset execution consumes the accepted archive snapshot with zero installer downloads", {
  skip: executionSkip,
}, async () => {
  const item = fixture();
  const bundle = await loadPluginInstallBundle(parsePluginInstallArguments(item.args));
  // Once accepted, execution uses the verified in-memory bytes, never a fresh
  // extraction or an authoring-directory read that can race the approved plan.
  writeFileSync(item.archive, "Archive changed after its accepted snapshot.\n");
  for (const asset of item.assets) writeFileSync(join(item.source, asset.sourcePath), "Changed source\n");
  let downloads = 0;
  const receipt = await executePluginInstallPlan(bundle.plan, {
    home: item.home, assets: bundle.assets,
    download: async () => { downloads++; assert.fail("Asset-only execution attempted a network download"); },
  });
  assert.equal(receipt.status, "complete");
  for (const asset of item.assets) {
    assert.deepEqual(readFileSync(installedPath(item, bundle.plan, asset.targetPath)), asset.bytes);
  }
  assert.equal(downloads, 0);
  assert.equal(existsSync(join(item.home, "asset-executed")), false);
});

for (const mixed of [false, true]) {
  test(`${mixed ? "mixed installer/asset" : "asset-only"} CLI refuses both cache modes before any cache or runtime callback`, async () => {
    const item = fixture(mixed);
    const command = harness(item);
    const preview = await command.invoke();
    assert.equal(preview.code, 0, JSON.stringify(preview.output));
    assert.equal(preview.output.acquisition, mixed ? "archive_and_https" : "archive");
    const cache = join(item.directory, "entrypoint-cache");
    for (const option of ["--prepare-cache", "--installer-cache"]) {
      for (const approved of [false, true]) {
        const extra = [option, cache, ...(approved ? ["--yes", "--accept-plan", preview.output.plan.planSha256] : [])];
        const result = await command.invoke(extra);
        assert.equal(result.code, 1, JSON.stringify(result.output));
        assert.equal(result.output.diagnostic.code, "plugin_cache_unsupported_action");
        assert.equal(existsSync(cache), false);
        assert.deepEqual(readdirSync(item.home), []);
      }
    }
    assert.deepEqual(command.calls, { execute: 0, download: 0, prepareCache: 0, executeCached: 0 });
  });
}

test("generator rejects reviewed asset and mixed packages before changing any output in every mode", () => {
  const root = mkdtempSync(join(tmpdir(), "acfs-asset-generator-"));
  const files = ["acfs.manifest.yaml", "checksums.yaml", "VERSION", "README.md", "scripts/lib/security.sh",
    ...readdirSync(sourceDirectory).filter((name) => name.endsWith(extension) && !name.endsWith(`.test${extension}`))
      .map((name) => `packages/manifest/src/${name}`)];
  for (const file of files) {
    const destination = join(root, file);
    mkdirSync(dirname(destination), { recursive: true });
    copyFileSync(join(projectRoot, file), destination);
  }
  symlinkSync(join(projectRoot, "packages/manifest/node_modules"), join(root, "node_modules"), "dir");
  const directories = ["scripts/generated", "apps/web/lib/generated"];
  for (const directory of directories) {
    mkdirSync(join(root, directory), { recursive: true });
    writeFileSync(join(root, directory, "existing.txt"), "Existing generated output must survive.\n");
  }
  const snapshot = () => [...directories.flatMap((directory) => readdirSync(join(root, directory)).sort()
    .map((name) => join(root, directory, name))), join(root, "README.md")]
    .map((path) => ({ path, inode: lstatSync(path).ino, sha256: hash(readFileSync(path)) }));
  const before = snapshot();
  for (const mixed of [false, true]) {
    const item = fixture(mixed);
    for (const mode of [[], ["--validate"], ["--dry-run"]]) {
      const result = spawnSync(process.execPath, [...executableArgs,
        join(root, "packages/manifest/src", `generate${extension}`),
        "--plugin-archive", item.archive, "--plugin-review", item.reviewPath,
        "--plugin-target", targetText, ...mode],
      { cwd: root, encoding: "utf8", timeout: 10_000 });
      assert.equal(result.error, undefined);
      assert.equal(result.signal, null);
      assert.notEqual(result.status, 0, result.stdout + result.stderr);
      assert.match(result.stdout + result.stderr, /copy_asset is supported by plugin:install/);
      assert.deepEqual(snapshot(), before);
    }
  }
});
