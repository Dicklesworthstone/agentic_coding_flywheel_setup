import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  chmodSync, copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync,
  readFileSync, readdirSync, renameSync, symlinkSync, writeFileSync,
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
import type { PluginArtifactAction, PluginInstallPlan } from "./plugin-plan.js";
import {
  checkPluginInstallPlan, detectPluginInstallTarget, executePluginInstallPlan,
} from "./plugin-runtime.js";

const sourceDirectory = dirname(fileURLToPath(import.meta.url));
const projectRoot = resolve(sourceDirectory, "../../..");
const extension = extname(import.meta.url);
const executableArgs = process.versions.bun ? ["--smol"] : [];
const digest = (bytes: string | Uint8Array): string => createHash("sha256").update(bytes).digest("hex");
const hostTarget = (() => {
  try { return detectPluginInstallTarget(); } catch { return undefined; }
})();
const target = hostTarget ?? { os: "ubuntu", version: "26.04", arch: "x86_64", libc: "glibc" };
const targetText = [target.os, target.version, target.arch, target.libc].join("/");
const executionSkip = !hostTarget || process.getuid?.() === 0 || process.getuid?.() !== process.geteuid?.()
  ? "Requires an unprivileged Linux/glibc user" : false;

function pluginModule(id: string, install: Record<string, unknown>, dependencies: string[] = []) {
  return {
    id, description: "Reviewed raw release artifact acceptance fixture.", category: "tools", phase: 6,
    run_as: "target_user", optional: false, enabled_by_default: false, dependencies,
    install, verify: [] as Array<{ kind: "command_exists"; command: string }>,
    docs_url: "https://example.com/docs",
  };
}

function fixture(mixed = false) {
  const directory = mkdtempSync(join(tmpdir(), "acfs-artifact-cli-"));
  const source = join(directory, "source");
  const home = join(directory, "target-home");
  mkdirSync(source);
  mkdirSync(home, { mode: 0o700 });
  const artifacts = [
    {
      id: "plugin.artifact_fixture.data", assetId: "data",
      url: "https://example.com/releases/v1/payload.bin", targetPath: "data/payload.bin",
      mode: "0644" as const, bytes: Buffer.from([0x00, 0x01, 0x7f, 0x80, 0xff, 0x00]),
    },
    {
      id: "plugin.artifact_fixture.helper", assetId: "helper",
      url: "https://example.com/releases/v1/helper.sh", targetPath: "bin/helper.sh",
      mode: "0755" as const,
      // Publishing an executable must not run it as an installer or health probe.
      bytes: Buffer.from('#!/bin/sh\nprintf "unexpected execution\\n" > "$HOME/artifact-executed"\nexit 97\n'),
    },
  ];
  const copy = {
    id: "plugin.artifact_fixture.bundled", assetId: "defaults",
    sourcePath: "assets/defaults.conf", targetPath: "config/defaults.conf", mode: "0644" as const,
    bytes: Buffer.from("# Reviewed packaged configuration\nenabled=true\n"),
  };
  const modules = artifacts.map((artifact, index) => pluginModule(artifact.id, {
    kind: "release_artifact", assetId: artifact.assetId, url: artifact.url,
    sha256: digest(artifact.bytes), sizeBytes: artifact.bytes.length,
    targetPath: artifact.targetPath, mode: artifact.mode, format: "raw",
  }, index ? [artifacts[index - 1]!.id] : mixed ? [copy.id] : []));
  if (mixed) {
    modules.unshift(pluginModule(copy.id, {
      kind: "copy_asset", assetId: copy.assetId, sourcePath: copy.sourcePath,
      targetPath: copy.targetPath, mode: copy.mode,
    }));
    mkdirSync(join(source, "assets"));
    writeFileSync(join(source, copy.sourcePath), copy.bytes);
  }
  const capabilities = ["release_artifact", ...(mixed ? ["copy_asset", "doctor_check"] : [])];
  const manifest = {
    schema: "acfs.plugin-package.v1", schemaVersion: 1,
    packageId: "artifact.fixture", displayName: "Artifact Fixture", version: "1.0.0",
    description: "Independently reviewed raw release files.",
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
    offline: { bundlingPolicy: "metadata_only", liveAuthRequired: false, providerInteractionRequired: false },
    extensions: mixed ? { archiveFiles: [{ path: copy.sourcePath, sha256: digest(copy.bytes) }] } : {},
  };
  const archive = join(directory, "reviewed-package.tar.gz");
  const reviewPath = join(directory, "maintainer-review.json");
  const review = {
    schema: "acfs.plugin-review.v1", packageId: manifest.packageId, version: manifest.version,
    sourceCommit: manifest.provenance.sourceCommit, packageSha256: "",
    reviewer: "Independently selected artifact maintainer",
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
  writeFileSync(join(source, "README.md"), "Inert reviewed artifact acceptance package.\n");
  writeFileSync(join(source, "LICENSE"), "MIT\n");
  publish();
  const args = ["--archive", archive, "--review", reviewPath, "--target", targetText,
    "--only", artifacts[1]!.id];
  return { directory, source, home, artifacts, copy, manifest, archive, reviewPath, review, args, publish, writeReview };
}
type Fixture = ReturnType<typeof fixture>;
type ArtifactTransport = (action: PluginArtifactAction, signal: AbortSignal) => Promise<Buffer>;

function runPreview(item: Fixture, args = item.args) {
  const result = spawnSync(process.execPath,
    [...executableArgs, join(sourceDirectory, `plugin-install${extension}`), ...args, "--json"],
    { cwd: projectRoot, encoding: "utf8", timeout: 10_000 });
  assert.equal(result.error, undefined);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0, result.stdout + result.stderr);
  return JSON.parse(result.stdout) as {
    status: string; acquisition: string; executionNetworkMode: string; plan: PluginInstallPlan;
    assetDestinations: Array<{ id: string; path: string; mode: string; sha256: string; sizeBytes: number }>;
  };
}

function harness(item: Fixture, transport?: ArtifactTransport) {
  let bundle: Awaited<ReturnType<typeof loadPluginInstallBundle>> | undefined;
  const messages: string[] = [];
  const calls = { execute: 0, artifacts: [] as string[], installers: 0, healthDownloads: 0, caches: 0 };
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
        download: async () => { calls.installers++; assert.fail("Raw artifacts must not use installer execution"); },
        downloadArtifact: async (action, activeSignal) => {
          assert.equal(activeSignal.aborted, false);
          calls.artifacts.push(action.id);
          if (transport) return transport(action, activeSignal);
          const artifact = item.artifacts.find((entry) => entry.id === action.id);
          assert.ok(artifact);
          return Buffer.from(artifact.bytes);
        },
      });
    },
    check: (plan, signal) => checkPluginInstallPlan(plan, {
      home: item.home, signal,
      downloadArtifact: async () => { calls.healthDownloads++; assert.fail("Health checks must not download artifacts"); },
      download: async () => { calls.healthDownloads++; assert.fail("Health checks must not fetch installers"); },
    }),
    prepareCache: async () => { calls.caches++; assert.fail("Artifact plans must fail before cache preparation"); },
    executeCached: async () => { calls.caches++; assert.fail("Artifact plans must fail before cached execution"); },
    write: (message) => messages.push(message),
  };
  const invoke = async (extra: string[] = []) => {
    const code = await pluginInstallMain([...item.args, ...extra, "--json"], services);
    return { code, output: JSON.parse(messages.at(-1)!) };
  };
  return { calls, invoke };
}

function installedPath(item: Fixture, plan: PluginInstallPlan, targetPath: string): string {
  return join(item.home, ".acfs/plugins", item.manifest.packageId, plan.package.pluginSha256, targetPath);
}

test("real artifact CLI preview binds reviewed release metadata and selected dependencies without downloading", async () => {
  const item = fixture();
  const before = readdirSync(item.directory).sort();
  const output = runPreview(item);
  assert.equal(output.status, "planned");
  assert.equal(output.acquisition, "https");
  assert.equal(output.executionNetworkMode, "may_be_required");
  assert.equal(output.plan.package.pluginSha256, digest(readFileSync(item.archive)));
  assert.equal(output.plan.trust.reviewSha256, digest(readFileSync(item.reviewPath)));
  assert.deepEqual(output.plan.requested, [item.artifacts[1]!.id]);
  assert.deepEqual(output.plan.actions.map((action) => action.id), item.artifacts.map((entry) => entry.id));
  assert.equal(runPreview(item).plan.planSha256, output.plan.planSha256);
  for (const artifact of item.artifacts) {
    const action = output.plan.actions.find((entry) => entry.id === artifact.id);
    assert.ok(action?.artifact);
    assert.deepEqual(action.artifact, {
      assetId: artifact.assetId, url: artifact.url, sha256: digest(artifact.bytes),
      sizeBytes: artifact.bytes.length, targetPath: artifact.targetPath, mode: artifact.mode, format: "raw",
    });
    assert.deepEqual(action.verify, []);
    assert.equal(action.installer, undefined);
    assert.equal(action.asset, undefined);
    assert.deepEqual(output.assetDestinations.find((entry) => entry.id === artifact.id), {
      id: artifact.id, path: `~/.acfs/plugins/${item.manifest.packageId}/${output.plan.package.pluginSha256}/${artifact.targetPath}`,
      mode: artifact.mode, sha256: digest(artifact.bytes), sizeBytes: artifact.bytes.length,
    });
  }
  const bundle = await loadPluginInstallBundle(parsePluginInstallArguments(item.args));
  assert.deepEqual(Object.keys(bundle.assets), []);
  const selected = [...item.args];
  selected[selected.indexOf("--only") + 1] = item.artifacts[0]!.id;
  const smaller = runPreview(item, selected).plan;
  assert.deepEqual(smaller.actions.map((action) => action.id), [item.artifacts[0]!.id]);
  assert.notEqual(smaller.planSha256, output.plan.planSha256);
  assert.deepEqual(readdirSync(item.home), []);
  assert.deepEqual(readdirSync(item.directory).sort(), before);
});

test("approved artifact CLI preserves binary bytes and both modes, resumes only missing files, and detects health drift", {
  skip: executionSkip,
}, async () => {
  const item = fixture();
  const command = harness(item);
  const preview = await command.invoke();
  assert.equal(preview.code, 0, JSON.stringify(preview.output));
  const plan = preview.output.plan as PluginInstallPlan;
  const approval = ["--yes", "--accept-plan", plan.planSha256];
  const first = await command.invoke(approval);
  assert.equal(first.code, 0, JSON.stringify(first.output));
  assert.equal(first.output.receipt.status, "complete");
  const paths = item.artifacts.map((artifact) => installedPath(item, plan, artifact.targetPath));
  const inodes = paths.map((path) => lstatSync(path).ino);
  for (const [index, artifact] of item.artifacts.entries()) {
    assert.deepEqual(readFileSync(paths[index]!), artifact.bytes);
    assert.equal(lstatSync(paths[index]!).mode & 0o7777, Number.parseInt(artifact.mode, 8));
  }
  assert.deepEqual(command.calls.artifacts, item.artifacts.map((entry) => entry.id));
  assert.equal((await command.invoke(["--check"])).code, 0);
  assert.equal((await command.invoke(approval)).code, 0);
  assert.equal(command.calls.artifacts.length, 2);
  assert.deepEqual(paths.map((path) => lstatSync(path).ino), inodes);

  renameSync(paths[1]!, paths[1]! + ".saved");
  const resumed = await command.invoke(approval);
  assert.equal(resumed.code, 0, JSON.stringify(resumed.output));
  assert.deepEqual(command.calls.artifacts, [item.artifacts[0]!.id, item.artifacts[1]!.id, item.artifacts[1]!.id]);
  assert.equal(lstatSync(paths[0]!).ino, inodes[0]);
  assert.deepEqual(readFileSync(paths[1]!), item.artifacts[1]!.bytes);
  assert.deepEqual(readFileSync(paths[1]! + ".saved"), item.artifacts[1]!.bytes);
  assert.equal((await command.invoke(["--check"])).output.health.status, "healthy");

  const altered = Buffer.from("User-edited bytes must not be replaced.\n");
  writeFileSync(paths[0]!, altered);
  chmodSync(paths[1]!, 0o644);
  const receiptPath = join(item.home, ".acfs/plugin-installs", `${plan.planSha256}.json`);
  const receiptBeforeCheck = readFileSync(receiptPath);
  const drift = await command.invoke(["--check"]);
  assert.equal(drift.code, 1, JSON.stringify(drift.output));
  assert.equal(drift.output.health.status, "unhealthy");
  assert.deepEqual(drift.output.health.actions.map((action: { passed: boolean }) => action.passed), [false, false]);
  assert.deepEqual(readFileSync(receiptPath), receiptBeforeCheck);
  const conflict = await command.invoke(approval);
  assert.equal(conflict.code, 1, JSON.stringify(conflict.output));
  assert.equal(conflict.output.diagnostic.code, "plugin_asset_conflict");
  assert.deepEqual(readFileSync(paths[0]!), altered);
  assert.equal(lstatSync(paths[1]!).mode & 0o7777, 0o644);
  assert.equal(command.calls.artifacts.length, 3);
  assert.equal(command.calls.installers + command.calls.healthDownloads, 0);
  assert.equal(existsSync(join(item.home, "artifact-executed")), false);
});

test("mixed copy and release dependencies stage every download before publishing any selected file", {
  skip: executionSkip,
}, async () => {
  const item = fixture(true);
  let plan: PluginInstallPlan;
  const command = harness(item, async (action) => {
    for (const targetPath of [item.copy.targetPath, ...item.artifacts.map((entry) => entry.targetPath)]) {
      assert.equal(existsSync(installedPath(item, plan, targetPath)), false);
    }
    const artifact = item.artifacts.find((entry) => entry.id === action.id);
    assert.ok(artifact);
    return Buffer.from(artifact.bytes);
  });
  const preview = await command.invoke();
  assert.equal(preview.code, 0, JSON.stringify(preview.output));
  plan = preview.output.plan;
  assert.equal(preview.output.acquisition, "archive_and_https");
  assert.deepEqual(plan.actions.map((action) => action.id), [item.copy.id, ...item.artifacts.map((entry) => entry.id)]);
  const result = await command.invoke(["--yes", "--accept-plan", plan.planSha256]);
  assert.equal(result.code, 0, JSON.stringify(result.output));
  assert.deepEqual(readFileSync(installedPath(item, plan, item.copy.targetPath)), item.copy.bytes);
  for (const artifact of item.artifacts) {
    assert.deepEqual(readFileSync(installedPath(item, plan, artifact.targetPath)), artifact.bytes);
  }
  assert.equal(command.calls.installers, 0);
});

for (const mutation of ["digest", "short", "long"] as const) {
  test(`artifact ${mutation} mismatch prevents every selected file and installer action`, {
    skip: executionSkip,
  }, async () => {
    const item = fixture(true);
    const command = harness(item, async (action) => {
      const artifact = item.artifacts.find((entry) => entry.id === action.id);
      assert.ok(artifact);
      const bytes = Buffer.from(artifact.bytes);
      if (action.id !== item.artifacts[1]!.id) return bytes;
      if (mutation === "short") return bytes.subarray(0, bytes.length - 1);
      if (mutation === "long") return Buffer.concat([bytes, Buffer.from([0])]);
      bytes[0] = bytes[0]! ^ 1;
      return bytes;
    });
    const preview = await command.invoke();
    assert.equal(preview.code, 0, JSON.stringify(preview.output));
    const plan = preview.output.plan as PluginInstallPlan;
    const result = await command.invoke(["--yes", "--accept-plan", plan.planSha256]);
    assert.equal(result.code, 1, JSON.stringify(result.output));
    assert.equal(result.output.diagnostic.code,
      mutation === "digest" ? "plugin_artifact_hash_mismatch" : "plugin_artifact_size_mismatch");
    assert.equal(existsSync(join(item.home, ".acfs/plugins")), false);
    assert.equal(existsSync(join(item.home, ".acfs/plugin-installs", `${plan.planSha256}.json`)), false);
    assert.deepEqual(command.calls.artifacts, item.artifacts.map((entry) => entry.id));
    assert.equal(command.calls.installers, 0);
    assert.equal(existsSync(join(item.home, "artifact-executed")), false);
  });
}

test("downloaded artifact bytes become owned snapshots before the next transport callback", {
  skip: executionSkip,
}, async () => {
  const item = fixture();
  const offered = Buffer.from(item.artifacts[0]!.bytes);
  const command = harness(item, async (action) => {
    if (action.id === item.artifacts[0]!.id) return offered;
    offered.fill(0x42);
    return Buffer.from(item.artifacts[1]!.bytes);
  });
  const preview = await command.invoke();
  assert.equal(preview.code, 0, JSON.stringify(preview.output));
  const plan = preview.output.plan as PluginInstallPlan;
  const result = await command.invoke(["--yes", "--accept-plan", plan.planSha256]);
  assert.equal(result.code, 0, JSON.stringify(result.output));
  assert.deepEqual(readFileSync(installedPath(item, plan, item.artifacts[0]!.targetPath)), item.artifacts[0]!.bytes);
  assert.equal(command.calls.installers, 0);
});

test("artifact URL changes require new plan consent and release capability requires independent review", async () => {
  const item = fixture();
  const command = harness(item);
  const preview = await command.invoke();
  assert.equal(preview.code, 0, JSON.stringify(preview.output));
  item.manifest.modules[0]!.install.url = "https://example.com/releases/v2/payload.bin";
  item.publish();
  const stale = await command.invoke(["--yes", "--accept-plan", preview.output.plan.planSha256]);
  assert.equal(stale.code, 1, JSON.stringify(stale.output));
  assert.equal(stale.output.diagnostic.code, "plugin_plan_changed");
  assert.equal(command.calls.execute, 0);
  assert.deepEqual(command.calls.artifacts, []);
  assert.deepEqual(readdirSync(item.home), []);
  item.review.approvedCapabilities = ["doctor_check"];
  item.writeReview();
  await assert.rejects(loadPluginInstallBundle(parsePluginInstallArguments(item.args)));
  assert.deepEqual(readdirSync(item.home), []);
});

test("artifact declarations exceeding 64 MiB are refused before transport or state creation", async () => {
  const item = fixture();
  item.manifest.modules[0]!.install.sizeBytes = 64 * 1024 * 1024 + 1;
  item.publish();
  const command = harness(item);
  const result = await command.invoke();
  assert.equal(result.code, 1, JSON.stringify(result.output));
  assert.equal(result.output.diagnostic.code, "plugin_validation_failed");
  assert.equal(command.calls.execute, 0);
  assert.deepEqual(command.calls.artifacts, []);
  assert.deepEqual(readdirSync(item.home), []);
});

for (const mixed of [false, true]) {
  test(`${mixed ? "mixed copy/release" : "release-only"} plans refuse installer caches before dispatch`, async () => {
    const item = fixture(mixed);
    const command = harness(item);
    const preview = await command.invoke();
    assert.equal(preview.code, 0, JSON.stringify(preview.output));
    const cache = join(item.directory, "entrypoint-cache");
    for (const option of ["--prepare-cache", "--installer-cache"]) {
      for (const approved of [false, true]) {
        const result = await command.invoke([option, cache,
          ...(approved ? ["--yes", "--accept-plan", preview.output.plan.planSha256] : [])]);
        assert.equal(result.code, 1, JSON.stringify(result.output));
        assert.equal(result.output.diagnostic.code, "plugin_cache_unsupported_action");
        assert.equal(existsSync(cache), false);
      }
    }
    assert.equal(command.calls.execute + command.calls.caches + command.calls.installers, 0);
    assert.deepEqual(command.calls.artifacts, []);
    assert.deepEqual(readdirSync(item.home), []);
  });
}

test("generator refuses reviewed raw releases before changing output in normal, validation and preview modes", () => {
  const root = mkdtempSync(join(tmpdir(), "acfs-artifact-generator-"));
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
    .map((path) => ({ path, inode: lstatSync(path).ino, sha256: digest(readFileSync(path)) }));
  const before = snapshot();
  const item = fixture();
  for (const mode of [[], ["--validate"], ["--dry-run"]]) {
    const result = spawnSync(process.execPath, [...executableArgs,
      join(root, "packages/manifest/src", `generate${extension}`),
      "--plugin-archive", item.archive, "--plugin-review", item.reviewPath,
      "--plugin-target", targetText, ...mode],
    { cwd: root, encoding: "utf8", timeout: 10_000 });
    assert.equal(result.error, undefined);
    assert.equal(result.signal, null);
    assert.notEqual(result.status, 0, result.stdout + result.stderr);
    assert.match(result.stdout + result.stderr, /release_artifact is supported by plugin:install/);
    assert.deepEqual(snapshot(), before);
  }
});
