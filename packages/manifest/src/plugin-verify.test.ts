import { strict as assert } from "node:assert";
import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, extname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  assertReviewedPluginInputsUnchanged,
  loadReviewedPluginPackage,
  parsePluginVerifyArguments,
  type ReviewedPluginValidationResult,
} from "./plugin-verify.js";
import type { Manifest } from "./types.js";

const target = { os: "ubuntu", version: "26.04", arch: "x86_64", libc: "glibc" };
const options = () => ({
  target,
  firstPartyManifest: {
    version: 1,
    name: "Plugin verification fixture",
    id: "acfs",
    defaults: { user: "ubuntu", workspace_root: "/data/projects", mode: "vibe" },
    modules: [
      {
        id: "base.system",
        description: "Base system",
        category: "base",
        phase: 1,
        run_as: "target_user",
        optional: false,
        enabled_by_default: true,
        generated: true,
        install: ["echo base"],
        verify: ["true"],
      },
    ],
  } as Manifest,
  installers: { example_tools: { url: "https://example.com/install.sh", sha256: "b".repeat(64) } },
});
function plugin() {
  return {
    schema: "acfs.plugin-package.v1",
    schemaVersion: 1,
    packageId: "example.tools",
    displayName: "Example Tools",
    version: "1.2.3",
    description: "Example plugin.",
    publisher: {
      name: "Example Maintainers",
      contactUrl: "https://example.com/security",
      sourceUrl: "https://github.com/example/tools",
    },
    license: "MIT",
    docsUrl: "https://example.com/docs",
    provenance: {
      generatedAt: "2026-05-08T00:00:00Z",
      sourceRef: "main",
      sourceCommit: "a".repeat(40),
      acfsManifestVersion: 1,
    },
    targets: [
      { os: target.os, versions: [target.version], arch: [target.arch], libc: [target.libc] },
    ],
    capabilities: {
      allowed: ["verified_installer", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency", "default_enabled_module"],
      disallowed: ["arbitrary_shell", "secret_values"],
    },
    modules: [
      {
        id: "plugin.example_tools.cli",
        description: "Example command-line tool.",
        category: "tools",
        phase: 6,
        run_as: "target_user",
        optional: false,
        enabled_by_default: false,
        dependencies: ["base.system"],
        install: {
          kind: "verified_installer",
          tool: "example_tools",
          url: "https://example.com/install.sh",
          runner: "bash",
          args: [],
          env: [],
        },
        verify: [{ kind: "command_exists", command: "example" }],
        docs_url: "https://example.com/docs",
      },
    ],
    offline: {
      bundlingPolicy: "metadata_only",
      liveAuthRequired: false,
      providerInteractionRequired: false,
    },
    extensions: {},
  };
}
function fixture(
  value: Record<string, unknown> & { packageId: string; version: string; provenance: { sourceCommit: string } } = plugin(),
  files: Record<string, Buffer> = {},
  approvedCapabilities = ["verified_installer", "doctor_check"],
) {
  const directory = mkdtempSync(join(tmpdir(), "acfs-plugin-verify-"));
  const packageDir = join(directory, "acfs-plugin-package");
  mkdirSync(packageDir);
  writeFileSync(join(packageDir, "plugin.json"), JSON.stringify(value));
  writeFileSync(join(packageDir, "README.md"), "Example package");
  writeFileSync(join(packageDir, "LICENSE"), "MIT");
  for (const [path, bytes] of Object.entries(files)) {
    mkdirSync(dirname(join(packageDir, path)), { recursive: true });
    writeFileSync(join(packageDir, path), bytes);
  }
  const bytes = execFileSync("tar", [
    "--format=ustar",
    "-czf",
    "-",
    "-C",
    directory,
    "acfs-plugin-package",
  ]);
  const packageSha256 = createHash("sha256").update(bytes).digest("hex");
  const archive = join(directory, "package.tar.gz");
  const review = join(directory, "review.json");
  writeFileSync(archive, bytes);
  writeFileSync(
    review,
    JSON.stringify({
      schema: "acfs.plugin-review.v1",
      packageId: value.packageId,
      version: value.version,
      sourceCommit: value.provenance.sourceCommit,
      packageSha256,
      reviewer: "Test maintainer",
      reviewedAt: new Date(Date.now() - 60_000).toISOString(),
      expiresAt: new Date(Date.now() + 60_000).toISOString(),
      target,
      approvedCapabilities,
    }),
  );
  return { archive, review, packageSha256 };
}

function assertNoReviewMetadata(result: ReviewedPluginValidationResult): void {
  assert.equal(result.valid, false);
  for (const key of ["review", "reviewSha256", "packageSha256", "assets"]) {
    assert.ok(!Object.hasOwn(result, key), `Invalid result disclosed ${key}`);
  }
}

test("CLI arguments require explicit archive, review and target", () => {
  assert.deepEqual(
    parsePluginVerifyArguments([
      "--archive",
      "a.tar.gz",
      "--review",
      "r.json",
      "--target",
      "ubuntu/26.04/x86_64/glibc",
      "--json",
    ]),
    { archive: "a.tar.gz", review: "r.json", target, json: true },
  );
  for (const args of [
    [],
    ["--archive"],
    ["--archive", "--json"],
    ["--unknown", "SECRET"],
    ["--json", "--json"],
    ["--target", "ubuntu/26.04/x86_64/glibc", "--target", "another"],
  ]) {
    assert.throws(() => parsePluginVerifyArguments(args));
  }
});

test("CLI help and invalid-input JSON are runnable without loading package validators", () => {
  const extension = extname(fileURLToPath(import.meta.url));
  const script = fileURLToPath(new URL(`./plugin-verify${extension}`, import.meta.url));
  const help = spawnSync(process.execPath, [script, "--help"], { encoding: "utf8" });
  assert.equal(help.status, 0, help.stderr);
  assert.match(help.stdout, /Never installs/);
  const failure = spawnSync(process.execPath, [script, "--archive", "PRIVATE_PATH", "--json"], {
    encoding: "utf8",
  });
  assert.equal(failure.status, 2, failure.stderr);
  const output = JSON.parse(failure.stdout);
  assert.equal(output.valid, false);
  assert.equal(output.activation, "disabled");
  assert.ok(!failure.stdout.includes("PRIVATE_PATH"));
});

test("canonical integration validates reviewed package and binds normalized provenance", async () => {
  const item = fixture();
  const config = options();
  const before = JSON.stringify(config.firstPartyManifest);
  const result = await loadReviewedPluginPackage(item.archive, item.review, config);
  assert.equal(result.valid, true, JSON.stringify(result.diagnostics));
  assert.ok(result.valid);
  assert.equal(result.manifestModules.length, 1);
  assert.equal(result.manifestModules[0]!.plugin?.pluginSha256, item.packageSha256);
  assert.equal(result.packageSha256, item.packageSha256);
  const reviewBytes = readFileSync(item.review);
  assert.deepEqual(result.review, JSON.parse(reviewBytes.toString("utf8")));
  assert.equal(result.reviewSha256, createHash("sha256").update(reviewBytes).digest("hex"));
  assert.equal(JSON.stringify(config.firstPartyManifest), before);
});

test("reviewed copy assets retain archive bytes and normalize without a canonical installer", async () => {
  const bytes = Buffer.from("Reviewed plugin configuration\n");
  const sha256 = createHash("sha256").update(bytes).digest("hex");
  const base = plugin();
  const value = {
    ...base,
    capabilities: { ...base.capabilities, allowed: ["copy_asset"] },
    modules: [{ ...base.modules[0]!, verify: [], install: {
      kind: "copy_asset", assetId: "config", sourcePath: "assets/config.json",
      targetPath: "config/settings.json", mode: "0644",
    } }],
    extensions: { archiveFiles: [{ path: "assets/config.json", sha256 }] },
  };
  const item = fixture(value, { "assets/config.json": bytes }, ["copy_asset"]);
  const result = await loadReviewedPluginPackage(item.archive, item.review, { ...options(), installers: {} });
  assert.equal(result.valid, true, JSON.stringify(result.diagnostics));
  assert.ok(result.valid);
  assert.deepEqual(result.assets["assets/config.json"]!.bytes, bytes);
  assert.equal(result.assets["assets/config.json"]!.sha256, sha256);
  assert.equal(result.manifestModules[0]!.copy_asset!.sizeBytes, bytes.length);
  assert.equal(result.manifestModules[0]!.copy_asset!.sha256, sha256);
  assert.deepEqual(result.manifestModules[0]!.verify, []);
  assert.equal(result.manifestModules[0]!.verified_installer, undefined);

  const unapproved = fixture(value, { "assets/config.json": bytes });
  const rejected = await loadReviewedPluginPackage(unapproved.archive, unapproved.review, options());
  assertNoReviewMetadata(rejected);
  assert.equal(rejected.diagnostics[0]!.code, "plugin_review_required");
});

test("accepted review and archive metadata survive path changes during canonical validation", async () => {
  const item = fixture();
  const reviewBytes = readFileSync(item.review);
  const pending = loadReviewedPluginPackage(item.archive, item.review, options());
  // The asynchronous canonical checks must use the already accepted snapshots.
  writeFileSync(item.review, "replacement review");
  writeFileSync(item.archive, "replacement archive");
  const result = await pending;
  assert.equal(result.valid, true, JSON.stringify(result.diagnostics));
  assert.ok(result.valid);
  assert.deepEqual(result.review, JSON.parse(reviewBytes.toString("utf8")));
  assert.equal(result.reviewSha256, createHash("sha256").update(reviewBytes).digest("hex"));
  assert.equal(result.packageSha256, item.packageSha256);
  assert.equal(result.manifestModules[0]!.plugin?.pluginSha256, result.packageSha256);
});

test("publication rechecks bind the archive and exact review bytes", async () => {
  for (const changedInput of ["archive", "review"] as const) {
    const item = fixture();
    const result = await loadReviewedPluginPackage(item.archive, item.review, options());
    assert.ok(result.valid, JSON.stringify(result.diagnostics));
    assert.doesNotThrow(() => assertReviewedPluginInputsUnchanged(item.archive, item.review, result));
    if (changedInput === "archive") {
      writeFileSync(item.archive, Buffer.concat([readFileSync(item.archive), Buffer.from("changed")]));
    } else {
      // Even semantically identical JSON is a different maintainer review.
      writeFileSync(item.review, JSON.stringify(JSON.parse(readFileSync(item.review, "utf8")), null, 2));
    }
    assert.throws(
      () => assertReviewedPluginInputsUnchanged(item.archive, item.review, result),
      changedInput === "archive"
        ? /Reviewed plugin archive changed during generation/
        : /External plugin review changed during generation/,
    );
  }
});

test("canonical validation retains the reviewed target across asynchronous imports", async () => {
  const item = fixture();
  const config = { ...options(), target: { ...target } };
  const pending = loadReviewedPluginPackage(item.archive, item.review, config);
  config.target.version = "99.99";
  const result = await pending;
  assert.ok(result.valid, JSON.stringify(result.diagnostics));
  assert.deepEqual(result.review.target, target);
  assert.equal(result.manifestModules.length, 1);
});

test("invalid archive and review results withhold metadata and private review contents", async () => {
  for (const invalidInput of ["archive", "review"]) {
    const item = fixture();
    const review = JSON.parse(readFileSync(item.review, "utf8"));
    review.reviewer = "PRIVATE_REVIEWER";
    if (invalidInput === "review") review.expiresAt = "2000-01-01T00:00:00Z";
    else writeFileSync(item.archive, "invalid archive");
    writeFileSync(item.review, JSON.stringify(review));
    const result = await loadReviewedPluginPackage(item.archive, item.review, options());
    assertNoReviewMetadata(result);
    assert.equal(result.manifestModules.length, 0);
    const output = JSON.stringify(result);
    assert.ok(!output.includes("PRIVATE_REVIEWER"));
    assert.ok(!output.includes(item.review));
    assert.ok(!output.includes(item.archive));
  }
});

test("canonical integration requires the first-party installer checksum and exact URL", async () => {
  const item = fixture();
  for (const installers of [
    {},
    { example_tools: { url: "https://example.com/other.sh", sha256: "b".repeat(64) } },
  ]) {
    const result = await loadReviewedPluginPackage(item.archive, item.review, {
      ...options(),
      installers,
    });
    assertNoReviewMetadata(result);
    assert.equal(result.manifestModules.length, 0);
    assert.ok(
      result.diagnostics.some(
        (entry) => entry.code === "plugin_verified_installer_checksum_required",
      ),
    );
  }
});

test("canonical integration never grants root authority or default enablement from a review", async () => {
  for (const update of [{ run_as: "root" }, { run_as: "current" }, { enabled_by_default: true }]) {
    const data = plugin();
    Object.assign(data.modules[0]!, update);
    const item = fixture(data);
    const result = await loadReviewedPluginPackage(item.archive, item.review, options());
    assertNoReviewMetadata(result);
    assert.equal(result.manifestModules.length, 0);
    assert.ok(result.diagnostics.some((entry) => entry.code === "plugin_review_required"));
  }
});

test("canonical integration rejects merged graph cycles and unsafe verification commands", async () => {
  for (const change of ["cycle", "command"]) {
    const data = plugin();
    if (change === "cycle") data.modules[0]!.dependencies = [data.modules[0]!.id];
    else data.modules[0]!.verify[0]!.command = "example;id";
    const item = fixture(data);
    const result = await loadReviewedPluginPackage(item.archive, item.review, options());
    assertNoReviewMetadata(result);
    assert.equal(result.manifestModules.length, 0);
  }
});
