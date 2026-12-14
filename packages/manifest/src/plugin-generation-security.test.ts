import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { generateCategoryScript, type ReviewedPluginGenerationContext } from "./generate.js";
import { detectPluginInstallTarget } from "./plugin-runtime.js";
import type { Manifest } from "./types.js";

const projectRoot = resolve(dirname(fileURLToPath(import.meta.url)), "../../..");
const installerUrl = "https://example.com/reviewed-installer.sh";
const reviewedBody = "# Inert reviewed installer fixture\n";
const updatedBody = "# Inert updated installer fixture\n";
const sha256 = (bytes: string) => createHash("sha256").update(bytes).digest("hex");
const hostTarget = (() => {
  try {
    return detectPluginInstallTarget();
  } catch {
    return undefined;
  }
})();

function generationFixture(tool: string, args: string[] = [], sourceCommit = "a".repeat(40)) {
  assert.ok(hostTarget, "Runtime fixture requires a supported Linux/glibc host");
  const context: ReviewedPluginGenerationContext = {
    packageSha256: "c".repeat(64),
    reviewSha256: "d".repeat(64),
    installers: { [tool]: { url: installerUrl, sha256: sha256(reviewedBody) } },
    review: {
      schema: "acfs.plugin-review.v1",
      packageId: "example.tools",
      version: "1.2.3",
      sourceCommit: sourceCommit.toLowerCase(),
      packageSha256: "c".repeat(64),
      reviewer: "Generation test maintainer",
      reviewedAt: new Date(Date.now() - 60_000).toISOString(),
      expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
      target: hostTarget,
      approvedCapabilities: ["verified_installer", "doctor_check"],
    },
  };
  const manifest: Manifest = {
    version: 1,
    name: "Reviewed generation fixture",
    id: "acfs",
    defaults: { user: "ubuntu", workspace_root: "/data/projects", mode: "vibe" },
    modules: [{
      id: "plugin.example_tools.cli",
      description: "Inert reviewed command fixture",
      category: "tools",
      phase: 6,
      run_as: "target_user",
      optional: false,
      enabled_by_default: false,
      generated: true,
      install: [],
      verify: ["command -v -- example >/dev/null 2>&1"],
      verified_installer: { tool, url: installerUrl, runner: "bash", args, env: [] },
      plugin: {
        packageId: "example.tools",
        version: "1.2.3",
        pluginSha256: "c".repeat(64),
        sourceRef: "main",
        sourceCommit,
      },
    }],
  };
  return generateCategoryScript(manifest, "tools", context);
}

function runFixture(
  generated: string,
  tool: string,
  body: string,
  entrypoint: "module" | "verifier" = "module",
) {
  const directory = mkdtempSync(join(tmpdir(), "acfs-plugin-generation-security-"));
  const script = join(directory, "install_tools.sh");
  const download = join(directory, "download.txt");
  const refresh = join(directory, "refreshed-checksums.yaml");
  writeFileSync(script, generated);
  writeFileSync(download, body);
  writeFileSync(refresh, [
    "installers:",
    `  ${tool}:`,
    `    url: "${installerUrl}"`,
    `    sha256: "${sha256(body)}"`,
    "",
  ].join("\n"));
  // The real security verifier, checksum parser, digest calculation, and
  // generated module execute. Only transport, staging location, and the final
  // installer/verification actions are inert adapters confined to this fixture.
  const program = [
    "set -euo pipefail",
    'source "$TEST_GENERATED"',
    'source "$TEST_SECURITY"',
    'TARGET_USER="$(/usr/bin/id -un)"',
    'TARGET_HOME="$TEST_DIRECTORY"',
    "acfs_require_contract() { :; }",
    "acfs_generated_ensure_selection() { :; }",
    "should_run_module() { return 0; }",
    "ACFS_SECURITY_READY=true",
    "KNOWN_INSTALLERS=()",
    "LOADED_CHECKSUMS=()",
    'KNOWN_INSTALLERS["$TEST_TOOL"]="$TEST_URL"',
    'LOADED_CHECKSUMS["$TEST_TOOL"]="$TEST_PIN"',
    "ACFS_CHECKSUMS_REMOTE_REFRESHED=false",
    'acfs_security_mktemp() { /usr/bin/mktemp "$TEST_DIRECTORY/staged.XXXXXX"; }',
    "_acfs_remove_temp_files() { :; }",
    'acfs_download_to_file() {',
    '  printf "download|%s\\n" "$1" >> "$TEST_DIRECTORY/actions"',
    '  /bin/cat "$TEST_DOWNLOAD" > "$2"',
    "}",
    'acfs_fetch_fresh_checksums_to_file() {',
    '  printf "metadata-refresh\\n" >> "$TEST_DIRECTORY/actions"',
    '  /bin/cat "$TEST_REFRESH" > "$1"',
    "}",
    'acfs_curl() { printf "unexpected-transport\\n" >> "$TEST_DIRECTORY/actions"; return 1; }',
    'acfs_aadc_release_args() { printf "unexpected-release-args\\n" >> "$TEST_DIRECTORY/actions"; return 1; }',
    'run_as_target_runner() {',
    '  printf "runner\\n" >> "$TEST_DIRECTORY/actions"',
    '  printf "%s\\0" "$@" > "$TEST_DIRECTORY/runner-argv"',
    '  if [[ "${1:-}" == --acfs-require-sha256sum ]]; then shift; fi',
    '  printf "%s\\0" "$@" > "$TEST_DIRECTORY/argv"',
    '  /bin/cat "$2" > "$TEST_DIRECTORY/staged-copy"',
    "}",
    'acfs_run_verification_heredoc() {',
    '  printf "verify|%s\\n" "$1" >> "$TEST_DIRECTORY/actions"',
    '  /bin/cat > "$TEST_DIRECTORY/verification"',
    "}",
    'if [[ "$TEST_ENTRYPOINT" == verifier ]]; then',
    '  verify_checksum "$TEST_URL" "$TEST_PIN" "$TEST_TOOL"',
    "else",
    "  acfs_generated_install_plugin_example_tools_cli",
    "fi",
  ].join("\n");
  const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", program], {
    encoding: "utf8",
    timeout: 10_000,
    env: {
      PATH: "/usr/bin:/bin",
      HOME: directory,
      TMPDIR: directory,
      NO_COLOR: "1",
      TEST_DIRECTORY: directory,
      TEST_GENERATED: script,
      TEST_SECURITY: join(projectRoot, "scripts/lib/security.sh"),
      TEST_DOWNLOAD: download,
      TEST_REFRESH: refresh,
      TEST_TOOL: tool,
      TEST_URL: installerUrl,
      TEST_PIN: sha256(reviewedBody),
      TEST_ENTRYPOINT: entrypoint,
    },
  });
  assert.equal(result.error, undefined);
  assert.equal(result.signal, null);
  const read = (name: string) => existsSync(join(directory, name))
    ? readFileSync(join(directory, name), "utf8") : "";
  return { directory, result, read };
}

test("reviewed generation preserves its installer pin while ordinary verification may refresh", {
  skip: hostTarget === undefined,
}, () => {
  const generated = generationFixture("example_tools");
  // Positive control: the same real verifier and local adapters can follow
  // ordinary first-party metadata refresh and accept the updated inert bytes.
  const ordinary = runFixture(generated, "example_tools", updatedBody, "verifier");
  assert.equal(ordinary.result.status, 0, ordinary.result.stderr);
  assert.equal(ordinary.result.stdout, updatedBody);
  assert.equal(ordinary.read("actions"), `download|${installerUrl}\nmetadata-refresh\n`);

  const reviewed = runFixture(generated, "example_tools", updatedBody);
  assert.notEqual(reviewed.result.status, 0);
  assert.match(reviewed.result.stderr, /[Cc]hecksum mismatch/);
  assert.equal(reviewed.read("actions"), `download|${installerUrl}\n`);
  assert.equal(reviewed.read("argv"), "");
  assert.equal(reviewed.read("staged-copy"), "");
  assert.equal(reviewed.read("verification"), "");
});

test("reviewed generation accepts normalized uppercase source commits", {
  skip: hostTarget === undefined,
}, () => {
  const generated = generationFixture("example_tools", [], "A".repeat(40));
  const run = runFixture(generated, "example_tools", reviewedBody);
  assert.equal(run.result.status, 0, run.result.stderr);
  assert.equal(run.read("staged-copy"), reviewedBody);
  assert.equal(run.read("actions"), `download|${installerUrl}\nrunner\nverify|target_user\n`);
});

for (const tool of ["uv", "aadc", "fsfs"]) {
  test(`reviewed ${tool} recipe preserves literal installer arguments and required runner checks`, {
    skip: hostTarget === undefined,
  }, () => {
    const args = ["--prefix=$TARGET_HOME/tools", "${TARGET_USER}", "$$", "two words", "a'b"];
    const generated = generationFixture(tool, args);
    const run = runFixture(generated, tool, reviewedBody);
    assert.equal(run.result.status, 0, run.result.stderr);
    const argv = run.read("argv").split("\0");
    assert.equal(argv.pop(), "");
    assert.equal(argv[0], "bash");
    assert.ok(argv[1]!.startsWith(join(run.directory, "staged.")));
    assert.deepEqual(argv.slice(2), args);
    const runnerArgv = run.read("runner-argv").split("\0");
    assert.equal(runnerArgv.pop(), "");
    assert.deepEqual(runnerArgv, tool === "uv" ? ["--acfs-require-sha256sum", ...argv] : argv);
    assert.equal(run.read("staged-copy"), reviewedBody);
    assert.equal(run.read("actions"), `download|${installerUrl}\nrunner\nverify|target_user\n`);
  });
}
