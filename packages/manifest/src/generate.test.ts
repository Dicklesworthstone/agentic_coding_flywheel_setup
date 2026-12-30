/**
 * Tests for ACFS Manifest Generator outputs
 * Related: bead dvt.2
 *
 * Validates that generated scripts match expected content from real fixtures.
 * Uses actual acfs.manifest.yaml and validates against generated outputs.
 */

import { beforeAll, describe, expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  linkSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  renameSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { parse as parseYaml } from "yaml";
import {
  buildAgentRoster,
  findUnexpectedGeneratedPaths,
  generateAgentRosterMarkdown,
  generateCategoryScript,
  generateDoctorChecks,
  generateManifestIndex,
  generatedFileModeMatches,
  generateAgentRosterSummaryMarkdown,
  generateWebAgents,
  isOptionalVerifyCommand,
  normalizeVerifiedInstallerScriptArgs,
  README_AGENT_ROSTER_BEGIN,
  README_AGENT_ROSTER_END,
  README_AGENT_SUMMARY_BEGIN,
  README_AGENT_SUMMARY_END,
  renderReadmeAgentRoster,
  stripOptionalVerifySuffix,
} from "./generate.js";
import { parseManifestFile } from "./parser.js";
import { buildPluginArchive, pluginArchiveBytes } from "./plugin-pack.js";
import { type Manifest, MODULE_CATEGORIES, type Module } from "./types.js";
import {
  getCategories,
  getModuleCategory,
  getTransitiveDependencies,
  resolveModuleCategory,
  sortModulesByInstallOrder,
  toGeneratedFunctionName,
} from "./utils.js";

const __dirname = dirname(fileURLToPath(import.meta.url));
const PROJECT_ROOT = resolve(__dirname, "../../..");
const MANIFEST_PATH = resolve(PROJECT_ROOT, "acfs.manifest.yaml");
const GENERATED_DIR = resolve(PROJECT_ROOT, "scripts/generated");
const WEB_GENERATED_DIR = resolve(PROJECT_ROOT, "apps/web/lib/generated");
const MANIFEST_INDEX_PATH = resolve(GENERATED_DIR, "manifest_index.sh");

describe("Pinned TUI release installers", () => {
  const releases = {
    lazygit: {
      version: "0.44.1",
      x86: "84682f4ad5a449d0a3ffbc8332200fe8651aee9dd91dcd8d87197ba6c2450dbc",
      arm: "26a435f47b691325c086dad2f84daa6556df5af8efc52b6ed624fa657605c976",
    },
    lazydocker: {
      version: "0.23.3",
      x86: "1f3c7037326973b85cb85447b2574595103185f8ed067b605dd43cc201bc8786",
      arm: "ae7bed0309289396d396b8502b2d78d153a4f8ce8add042f655332241e7eac31",
    },
  } as const;
  let scripts: Record<"rendered" | "committed", string>;

  beforeAll(() => {
    const parsed = parseManifestFile(process.env.ACFS_LAZY_TEST_MANIFEST ?? MANIFEST_PATH);
    if (!parsed.success || !parsed.data) throw new Error("Unable to parse TUI installer manifest");
    scripts = {
      rendered: generateCategoryScript(parsed.data, "tools"),
      committed: readFileSync(process.env.ACFS_LAZY_TEST_GENERATED ?? resolve(GENERATED_DIR, "install_tools.sh"), "utf8"),
    };
  });

  function runInstaller(tool: keyof typeof releases, architecture: string,
    source: keyof typeof scripts, scenario = "success") {
    const root = mkdtempSync(resolve(tmpdir(), "acfs-tui-release-"));
    const payloadDir = resolve(root, "payload");
    const installDir = resolve(root, "bin");
    mkdirSync(payloadDir);
    mkdirSync(installDir);
    // A successful check prints nothing, so the tool leaves its own evidence.
    const payload = `#!/bin/sh\nprintf '%s\\n' '${tool} fixture-version' | /usr/bin/tee "$TEST_ROOT/version-called"\n`;
    writeFileSync(resolve(payloadDir, tool), payload);
    const archive = resolve(root, "release.tar.gz");
    const packed = spawnSync("/usr/bin/tar", ["-czf", archive, "-C", payloadDir, tool], { encoding: "utf8" });
    expect(packed.status, packed.stderr).toBe(0);
    const fixtureHash = createHash("sha256").update(readFileSync(archive)).digest("hex");
    const release = releases[tool];
    const functionName = toGeneratedFunctionName(`tools.${tool}`);
    const start = scripts[source].indexOf(`${functionName}() {\n`);
    const end = scripts[source].indexOf("\n}\n", start);
    expect(start).toBeGreaterThanOrEqual(0);
    expect(end).toBeGreaterThan(start);
    const original = scripts[source].slice(start, end + 3);
    expect(original).toContain(`acfs_lazytui_release ${tool}`);
    const security = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/security.sh"), "utf8");
    expect(security).toContain(release.arm);
    expect(security).toContain(release.x86);
    // Only the two trust anchors change for this offline archive fixture.
    // The emitted install function and shared release selector stay intact;
    // real sha256sum, tar and chmod still gate publication. The two trusted
    // executable lookups point only at inert fixture uname/curl executables.
    const modulePath = resolve(root, "module.sh");
    writeFileSync(modulePath, original);
    writeFileSync(resolve(root, "security.sh"),
      security.replaceAll(release.arm, fixtureHash).replaceAll(release.x86, fixtureHash) + String.raw`
acfs_security_system_binary_path() {
  [[ "$1" == uname ]] || return 1
  printf '%s\n' "$TEST_ROOT/uname-fixture"
}
acfs_security_curl_binary_path() { printf '%s\n' "$TEST_ROOT/curl-fixture"; }
acfs_security_configure_curl
`);
    writeFileSync(resolve(root, "uname-fixture"), String.raw`#!/bin/bash
case "$*" in -s) printf 'Linux\n';; -m) printf '%s\n' "$TEST_ARCH";; *) exit 97;; esac
`);
    writeFileSync(resolve(root, "curl-fixture"), String.raw`#!/bin/bash
set -euo pipefail
if [[ "$*" == '--help all' ]]; then printf '%s\n' '--proto'; exit 0; fi
printf '%s\n' "$@" > "$TEST_ROOT/curl-called"
[[ "$1" == -q && " $* " == *" --proto =https "* && " $* " == *" --proto-redir =https "* ]] || exit 22
[[ "$TEST_SCENARIO" != download ]] || exit 22
output="" url=""
while (( $# )); do
  case "$1" in
    -o) output="$2"; shift ;;
    https://*) url="$1" ;;
  esac
  shift
done
[[ "$url" == "$TEST_URL" && "$output" == "$TEST_ROOT/"* ]] || exit 22
if [[ "$TEST_SCENARIO" == corrupt ]]; then
  printf '%s\n' 'corrupted release bytes' > "$output"
else
  command cp "$TEST_ARCHIVE" "$output"
fi
`);
    chmodSync(resolve(root, "uname-fixture"), 0o755);
    chmodSync(resolve(root, "curl-fixture"), 0o755);
    const expectedArchitecture = architecture === "x86_64" ? "x86_64" : "arm64";
    const expectedUrl = `https://github.com/jesseduffield/${tool}/releases/download/v${release.version}/${tool}_${release.version}_Linux_${expectedArchitecture}.tar.gz`;
    const harness = String.raw`
set -euo pipefail
apt-get() {
  printf '%s\n' "$@" > "$TEST_ROOT/apt-called"
  [[ "$TEST_SCENARIO" == apt ]] || return 1
  command cp "$TEST_ROOT/payload/$TEST_TOOL" "$TEST_ROOT/bin/$TEST_TOOL"
  command chmod +x "$TEST_ROOT/bin/$TEST_TOOL"
}
tar() {
  printf '%s\n' "$@" > "$TEST_ROOT/tar-called"
  [[ $# == 5 && "$1" == -xzf && "$3" == -C && "$4" == /usr/local/bin && "$5" == "$TEST_TOOL" ]] || return 91
  command tar -xzf "$2" -C "$TEST_ROOT/bin" "$5"
}
chmod() {
  printf '%s\n' "$@" > "$TEST_ROOT/chmod-called"
  [[ $# == 2 && "$1" == +x && "$2" == "/usr/local/bin/$TEST_TOOL" ]] || return 92
  command chmod +x "$TEST_ROOT/bin/$TEST_TOOL"
}
# Retain every fixture, including the production installer's temporary archive.
rm() { :; }
export -f apt-get tar chmod rm
source "$TEST_HELPERS"
source "$TEST_MODULE"
acfs_require_contract() { :; }
acfs_generated_ensure_selection() { :; }
should_run_module() { return 0; }
log_step() { :; }
log_info() { :; }
log_success() { :; }
log_error() { printf '%s\n' "$*" >&2; }
run_as_root_shell() { bash -euo pipefail; }
run_as_target() {
  : > "$TEST_ROOT/verify-called"
  ACFS_BIN_DIR="$TEST_ROOT/bin" "$@"
}
"$TEST_FUNCTION"
`;
    const result = spawnSync("/usr/bin/bash", ["-c", harness], {
      encoding: "utf8", timeout: 5000,
      env: {
        PATH: "/usr/bin:/bin", HOME: root, TMPDIR: root, ACFS_LIB_DIR: root,
        TEST_ROOT: root, TEST_ARCH: architecture, TEST_SCENARIO: scenario,
        TEST_TOOL: tool, TEST_ARCHIVE: archive, TEST_URL: expectedUrl,
        TEST_MODULE: modulePath, TEST_FUNCTION: functionName,
        TEST_HELPERS: resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh"),
      },
    });
    return { root, result, expectedUrl, payload, installed: resolve(installDir, tool),
      called: (name: string) => existsSync(resolve(root, `${name}-called`)),
      call: (name: string) => readFileSync(resolve(root, `${name}-called`), "utf8"),
    };
  }

  for (const source of ["rendered", "committed"] as const) {
    for (const tool of ["lazygit", "lazydocker"] as const) {
      for (const architecture of ["x86_64", "aarch64", "arm64"]) {
        test(`${source} ${tool} installs the pinned ${architecture} release and verifies it`, () => {
          const run = runInstaller(tool, architecture, source);
          expect(run.result.status, run.result.stdout + run.result.stderr).toBe(0);
          expect(run.call("curl").split("\n")).toContain(run.expectedUrl);
          expect(run.called("tar")).toBe(true);
          expect(run.called("chmod")).toBe(true);
          expect(run.called("verify")).toBe(true);
          expect(readFileSync(run.installed, "utf8")).toBe(run.payload);
          expect(lstatSync(run.installed).mode & 0o111).not.toBe(0);
          expect(run.call("version")).toBe(`${tool} fixture-version\n`);
        });
      }
      for (const scenario of ["download", "corrupt"]) {
        test(`${source} ${tool} refuses ${scenario} failure before installation`, () => {
          const run = runInstaller(tool, "x86_64", source, scenario);
          expect(run.result.status).not.toBe(0);
          expect(run.call("curl").split("\n")).toContain(run.expectedUrl);
          expect(run.called("tar")).toBe(false);
          expect(run.called("chmod")).toBe(false);
          expect(run.called("verify")).toBe(false);
          expect(existsSync(run.installed)).toBe(false);
          if (scenario === "corrupt") expect(run.result.stderr).toContain("did NOT match");
        });
      }
      test(`${source} ${tool} refuses an unsupported architecture before downloads or verification`, () => {
        const run = runInstaller(tool, "riscv64", source);
        expect(run.result.status).not.toBe(0);
        expect(run.result.stderr).toContain(`No reviewed ${tool} release for Linux/riscv64`);
        expect(run.called("curl")).toBe(false);
        expect(run.called("tar")).toBe(false);
        expect(run.called("verify")).toBe(false);
      });
    }
    test(`${source} lazygit retains its successful apt installation path`, () => {
      const run = runInstaller("lazygit", "aarch64", source, "apt");
      expect(run.result.status, run.result.stdout + run.result.stderr).toBe(0);
      expect(run.called("apt")).toBe(true);
      expect(run.called("curl")).toBe(false);
      expect(run.called("tar")).toBe(false);
      expect(run.called("verify")).toBe(true);
      expect(run.call("version")).toBe("lazygit fixture-version\n");
    });
  }
});

describe("Pinned AADC release installer (#435)", () => {
  const releaseBase = "https://github.com/Dicklesworthstone/aadc/releases/download/v0.2.0/";
  const releases = [
    ["Linux", "x86_64", "aadc-linux-amd64.tar.xz", "aae532dfba82fe013b39fe6cd7f6a7241a2efefd45a54ccb8572f54710c26d07"],
    ["Linux", "aarch64", "aadc-linux-arm64.tar.xz", "33e10bb4ce964f3b07fceff3c53b324029f214390516dcb4a578a7ceba695f00"],
    ["Darwin", "x86_64", "aadc-darwin-amd64.tar.xz", "8b230e7b460ada2c6d76960636d6309f53b4801e8af619760576d6a6426fc825"],
    ["Darwin", "arm64", "aadc-darwin-arm64.tar.xz", "ab07bd848f91aca9a8f57e9619a0bde01884ee1735d88d78fcc120803b317d9d"],
  ] as const;
  const helpers = resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh");
  const security = resolve(PROJECT_ROOT, "scripts/lib/security.sh");
  const legacy = readFileSync(resolve(PROJECT_ROOT, "install.sh"), "utf8");
  let manifest: Manifest;
  let scripts: Record<"rendered" | "committed", string>;

  function shellFunction(script: string, name: string) {
    const start = script.indexOf(`\n${name}() {\n`);
    if (start < 0) throw new Error(`Missing real function: ${name}`);
    const end = script.indexOf("\n}\n", start);
    if (end < 0) throw new Error(`Unterminated real function: ${name}`);
    return script.slice(start + 1, end + 3);
  }

  beforeAll(() => {
    const parsed = parseManifestFile(MANIFEST_PATH);
    if (!parsed.success || !parsed.data) throw new Error("Unable to parse AADC manifest");
    manifest = parsed.data;
    scripts = {
      rendered: generateCategoryScript(manifest, "tools"),
      committed: readFileSync(resolve(GENERATED_DIR, "install_tools.sh"), "utf8"),
    };
  });

  function runInstaller(source: keyof typeof scripts, platform = "Linux", arch = "x86_64", scenario = "success") {
    const home = mkdtempSync(resolve(tmpdir(), "acfs aadc release-"));
    const moduleFile = resolve(home, "module.sh");
    const fakeUname = resolve(home, "uname");
    const payload = resolve(home, "installer.sh");
    writeFileSync(moduleFile, [
      shellFunction(scripts[source], "acfs_generated_system_binary_path"),
      shellFunction(scripts[source], "acfs_generated_install_utils_aadc"),
    ].join("\n"));
    writeFileSync(fakeUname, `#!/bin/sh\ncase "$1" in -s) printf '%s\\n' '${platform}';; -m) printf '%s\\n' '${arch}';; *) exit 1;; esac\n`, { mode: 0o755 });
    const body = [
      "#!/bin/bash", "set -euo pipefail",
      'printf "%s\\n" "$@" > "$HOME/installer-argv"',
      'printf "skip=%s\\nlock=%s\\ntmp=%s\\nartifact=%s\\nhooks=%s|%s\\n" "${SKIP_CHECKSUM:-unset}" "${LOCK_FILE:-unset}" "${TMPDIR:-unset}" "${ARTIFACT_URL:-unset}" "${BASH_ENV:-unset}" "${ENV:-unset}" > "$HOME/installer-env"',
      `exit ${scenario === "installer-failure" ? 17 : 0}`, "",
    ].join("\n");
    writeFileSync(payload, body);
    writeFileSync(resolve(home, "hook.sh"), 'printf "UNTRUSTED-HOOK\\n" >&2\n');
    // The real clean runner and private staging checks run. Only the download
    // is replaced by locally hashed inert bytes and uname by a platform fixture.
    // Account metadata points at the isolated home; process identity is real.
    const harness = String.raw`
set -euo pipefail
source "$TEST_SECURITY"
source "$TEST_HELPERS"
source "$TEST_MODULE"
TARGET_USER="$(/usr/bin/id -un)"
TARGET_HOME="$TEST_HOME"
declare -A ACFS_PLAN_REASON=([utils.aadc]="explicitly requested")
_acfs_getent_passwd_entry() { printf '%s:x:%s:%s::%s:/bin/bash\n' "$TARGET_USER" "$(/usr/bin/id -u)" "$(/usr/bin/id -g)" "$TARGET_HOME"; }
acfs_security_system_binary_path() {
  if [[ "$1" == uname ]]; then printf '%s\n' "$TEST_UNAME"; else _acfs_system_binary_path "$@"; fi
}
acfs_require_contract() { :; }
acfs_generated_ensure_selection() { :; }
should_run_module() { [[ "$TEST_SCENARIO" != unselected ]]; }
log_step() { :; }; log_info() { :; }; log_success() { :; }
log_error() { printf 'ERROR: %s\n' "$*" >&2; }
log_warn() { printf 'WARN: %s\n' "$*" >&2; }
acfs_security_init() { :; }
get_checksum() { printf '%s\n' "$TEST_HASH"; }
verify_checksum() {
  [[ "$1" == https://raw.githubusercontent.com/Dicklesworthstone/aadc/v0.2.0/install.sh && "$3" == aadc ]] || return 91
  : > "$TEST_HOME/downloaded"
  [[ "$TEST_SCENARIO" != checksum-failure ]] || return 1
  local digest
  digest="$(/usr/bin/sha256sum "$TEST_PAYLOAD")"
  [[ "$digest" == "$2 "* ]] || return 1
  /bin/cat "$TEST_PAYLOAD"
}
acfs_security_mktemp() { /usr/bin/mktemp "$TEST_HOME/staged.XXXXXX"; }
_acfs_remove_temp_files() { :; }
# Keep the complete fixture, including staging files, for inspection.
eval "real_$(declare -f acfs_generated_system_binary_path)"
acfs_generated_system_binary_path() { [[ "$1" != rm ]] || { printf '/usr/bin/true\n'; return; }; real_acfs_generated_system_binary_path "$@"; }
acfs_run_verification_heredoc() { /bin/cat >> "$TEST_HOME/verified"; }
cargo() { printf 'SOURCE-BUILD-STARTED\n' >&2; return 99; }
export -f cargo
export SKIP_CHECKSUM=1 ARTIFACT_URL=https://unreviewed.invalid/latest.tar.xz
export BASH_ENV="$TEST_HOME/hook.sh" ENV="$TEST_HOME/hook.sh"
[[ "$TEST_SCENARIO" != dry-run ]] || DRY_RUN=true
acfs_generated_install_utils_aadc
`;
    const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", harness], {
      cwd: home, encoding: "utf8", timeout: 10000,
      env: {
        PATH: "/usr/bin:/bin", HOME: home, TEST_HOME: home, TERM: "dumb",
        TEST_MODULE: moduleFile, TEST_UNAME: fakeUname, TEST_PAYLOAD: payload,
        TEST_HELPERS: helpers, TEST_SECURITY: security, TEST_SCENARIO: scenario,
        TEST_HASH: createHash("sha256").update(body).digest("hex"),
      },
    });
    if (result.error) throw result.error;
    expect(result.stdout + result.stderr).not.toContain("SOURCE-BUILD-STARTED");
    expect(result.stdout + result.stderr).not.toContain("UNTRUSTED-HOOK");
    const read = (name: string) => existsSync(resolve(home, name)) ? readFileSync(resolve(home, name), "utf8") : "";
    return { home, result, read };
  }

  test("AADC remains optional and selecting it needs no Rust toolchain", () => {
    const module = manifest.modules.find((candidate) => candidate.id === "utils.aadc")!;
    expect(module.optional).toBe(true);
    expect(module.enabled_by_default).toBe(false);
    expect(getTransitiveDependencies(manifest, "utils.aadc").map((dependency) => dependency.id)).not.toContain("lang.rust");
    expect(module.install).toEqual([]);
  });

  for (const source of ["rendered", "committed"] as const) {
    for (const [platform, arch, asset, checksum] of releases) {
      test(`${source} AADC passes the reviewed ${platform}/${arch} release through the clean runner`, () => {
        const run = runInstaller(source, platform, arch);
        expect(run.result.status, run.result.stderr).toBe(0);
        expect(run.read("installer-argv").trim().split("\n")).toEqual([
          "--dest", `${run.home}/.local/bin`, "--verify", "--version", "v0.2.0",
          "--artifact-url", releaseBase + asset, "--checksum", checksum,
        ]);
        expect(run.read("installer-env")).toContain(`skip=0\nlock=${run.home}/.cache/acfs/aadc-install.lock\n`);
        expect(run.read("installer-env")).toContain(`tmp=${run.home}/.cache/acfs/installer-tmp/aadc.`);
        expect(run.read("installer-env")).toContain("artifact=unset\nhooks=unset|unset\n");
        expect(run.read("verified")).toContain("aadc --version");
        expect(run.read("verified")).toContain("aadc --help");
      });
    }
    for (const scenario of ["checksum-failure", "installer-failure", "unsupported-platform"]) {
      test(`${source} AADC fails closed on ${scenario} without source compilation`, () => {
        const run = runInstaller(source, "Linux", scenario === "unsupported-platform" ? "riscv64" : "x86_64", scenario);
        expect(run.result.status).not.toBe(0);
        expect(run.read("verified")).toBe("");
        if (scenario !== "installer-failure") expect(run.read("installer-argv")).toBe("");
        if (scenario === "unsupported-platform") expect(run.result.stderr).toContain("no reviewed AADC release artifact");
      });
    }
    for (const scenario of ["dry-run", "unselected"]) {
      test(`${source} AADC ${scenario} performs no downloads or execution`, () => {
        const run = runInstaller(source, "Linux", "x86_64", scenario);
        expect(run.result.status, run.result.stderr).toBe(0);
        expect(existsSync(resolve(run.home, "downloaded"))).toBe(false);
        expect(run.read("installer-argv")).toBe("");
        expect(run.read("verified")).toBe("");
      });
    }
  }

  for (const runner of ["helper", "legacy"] as const) {
    test(`${runner} AADC environment allowlist rejects verification bypass and escaped locks`, () => {
      const home = mkdtempSync(resolve(tmpdir(), "acfs-aadc-env-"));
      mkdirSync(resolve(home, ".cache/acfs"), { recursive: true });
      const script = [
        'source "$TEST_HELPERS"',
        ...(runner === "legacy" ? [shellFunction(legacy, "_acfs_clean_runner_env_allowed")] : []),
        '_acfs_clean_runner_env_allowed "$HOME" SKIP_CHECKSUM=0 || exit 1',
        '_acfs_clean_runner_env_allowed "$HOME" "LOCK_FILE=$HOME/.cache/acfs/aadc-install.lock" || exit 2',
        'for value in SKIP_CHECKSUM=1 LOCK_FILE=/tmp/aadc-install.lock "LOCK_FILE=$HOME/.cache/acfs/../aadc-install.lock" ARTIFACT_URL=https://unreviewed.invalid/aadc; do',
        '  if _acfs_clean_runner_env_allowed "$HOME" "$value"; then exit 3; fi',
        'done',
        '/bin/mv "$HOME/.cache/acfs" "$HOME/original-acfs"',
        '/bin/ln -s "$HOME/original-acfs" "$HOME/.cache/acfs"',
        'if _acfs_clean_runner_env_allowed "$HOME" "LOCK_FILE=$HOME/.cache/acfs/aadc-install.lock"; then exit 4; fi',
      ].join("\n");
      const result = spawnSync("/bin/bash", ["-euo", "pipefail", "-c", script], {
        encoding: "utf8", env: { PATH: "/usr/bin:/bin", HOME: home, TEST_HELPERS: helpers },
      });
      expect(result.status, result.stderr).toBe(0);
    });
  }
});

describe("FrankenSearch installer mode (#536)", () => {
  const version = "v1.13.0";
  const artifactChecksum = "AB".repeat(32);
  let scripts: Record<"rendered" | "committed", string>;

  beforeAll(() => {
    const parsed = parseManifestFile(MANIFEST_PATH);
    if (!parsed.success || !parsed.data) throw new Error("Unable to parse FrankenSearch manifest");
    scripts = {
      rendered: generateCategoryScript(parsed.data, "stack"),
      committed: readFileSync(resolve(GENERATED_DIR, "install_stack.sh"), "utf8"),
    };
  });

  function runInstaller(source: keyof typeof scripts, platform = "Linux", arch = "x86_64", scenario = "success") {
    const home = mkdtempSync(resolve(tmpdir(), "acfs fsfs mode-"));
    const moduleFile = resolve(home, "module.sh");
    const payload = resolve(home, "installer.sh");
    const functions = ["acfs_generated_system_binary_path", "acfs_generated_install_stack_frankensearch"];
    writeFileSync(moduleFile, functions.map((name) => {
      const start = scripts[source].indexOf(`\n${name}() {\n`);
      const end = scripts[source].indexOf("\n}\n", start);
      if (start < 0 || end < start) throw new Error(`Missing generated function: ${name}`);
      return scripts[source].slice(start + 1, end + 3);
    }).join("\n"));
    // Match the upstream CLI contract: choosing an archive does not change
    // model provisioning. Only --lite skips loading models absent from lite.
    const body = String.raw`#!/bin/bash
set -euo pipefail
printf '%s\n' "$@" > "$HOME/installer-argv"
lite=false
artifact=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --lite) lite=true; shift ;;
    --artifact-url) artifact="$2"; shift 2 ;;
    *) shift ;;
  esac
done
if [[ "$artifact" == */fsfs-lite-* && "$lite" != true ]]; then
  printf 'lite binary cannot load semantic models\n' >&2
  exit 17
fi
printf '%s\n' "$lite" > "$HOME/installer-lite"
`;
    writeFileSync(payload, body);
    const harness = String.raw`
set -euo pipefail
source "$TEST_SECURITY"
source "$TEST_HELPERS"
source "$TEST_MODULE"
TARGET_USER="$(/usr/bin/id -un)"
TARGET_HOME="$TEST_HOME"
declare -A ACFS_PLAN_REASON=([stack.frankensearch]="explicitly requested")
_acfs_getent_passwd_entry() { printf '%s:x:%s:%s::%s:/bin/bash\n' "$TARGET_USER" "$(/usr/bin/id -u)" "$(/usr/bin/id -g)" "$TARGET_HOME"; }
uname() { case "$1" in -s) printf '%s\n' "$TEST_PLATFORM" ;; -m) printf '%s\n' "$TEST_ARCH" ;; *) return 1 ;; esac; }
acfs_require_contract() { :; }
acfs_generated_ensure_selection() { :; }
should_run_module() { return 0; }
log_step() { :; }; log_success() { :; }
log_info() { printf 'INFO: %s\n' "$*" >&2; }
log_error() { printf 'ERROR: %s\n' "$*" >&2; }
log_warn() { printf 'WARN: %s\n' "$*" >&2; }
acfs_security_init() { :; }
get_checksum() { printf '%s\n' "$TEST_HASH"; }
acfs_curl() {
  local url=""
  for url in "$@"; do :; done
  printf '%s\n' "$url" >> "$TEST_HOME/requests"
  case "$url" in
    https://api.github.com/repos/Dicklesworthstone/frankensearch/releases\?per_page=10)
      printf '[{"tag_name":"v1.13.0"}]\n' ;;
    https://github.com/Dicklesworthstone/frankensearch/releases/latest)
      printf 'https://github.com/Dicklesworthstone/frankensearch/releases/tag/v1.13.0\n' ;;
    https://github.com/Dicklesworthstone/frankensearch/releases/download/*/*.sha256)
      [[ "$TEST_SCENARIO" != missing-checksum ]] || return 22
      if [[ "$TEST_SCENARIO" == invalid-checksum ]]; then printf 'invalid checksum\n'; else printf '%s  fsfs-fixture.tar.xz\n' "$TEST_CHECKSUM"; fi ;;
    *) return 99 ;;
  esac
}
verify_checksum() {
  [[ "$1" == https://raw.githubusercontent.com/Dicklesworthstone/frankensearch/refs/heads/main/install.sh && "$3" == fsfs ]] || return 91
  : > "$TEST_HOME/installer-downloaded"
  local digest
  digest="$(/usr/bin/sha256sum "$TEST_PAYLOAD")"
  [[ "$digest" == "$2 "* ]] || return 1
  /bin/cat "$TEST_PAYLOAD"
}
acfs_security_mktemp() { /usr/bin/mktemp "$TEST_HOME/staged.XXXXXX"; }
# Retain isolated staging files for inspection; no installed files are touched.
_acfs_remove_temp_files() { :; }
acfs_run_verification_heredoc() { /bin/cat > "$TEST_HOME/verified"; }
acfs_generated_install_stack_frankensearch
`;
    const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", harness], {
      cwd: home, encoding: "utf8", timeout: 10000,
      env: {
        PATH: "/usr/bin:/bin", HOME: home, TEST_HOME: home,
        TEST_PLATFORM: platform, TEST_ARCH: arch, TEST_SCENARIO: scenario,
        TEST_MODULE: moduleFile, TEST_PAYLOAD: payload,
        TEST_SECURITY: resolve(PROJECT_ROOT, "scripts/lib/security.sh"),
        TEST_HELPERS: resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh"),
        TEST_HASH: createHash("sha256").update(body).digest("hex"),
        TEST_CHECKSUM: artifactChecksum,
        ACFS_FSFS_VERSION: scenario === "discovery" ? "" : version,
      },
    });
    if (result.error) throw result.error;
    const read = (name: string) => existsSync(resolve(home, name)) ? readFileSync(resolve(home, name), "utf8") : "";
    return { home, result, read };
  }

  for (const source of ["rendered", "committed"] as const) {
    for (const [arch, target] of [
      ["x86_64", "x86_64-unknown-linux-musl"],
      ["amd64", "x86_64-unknown-linux-musl"],
      ["aarch64", "aarch64-unknown-linux-musl"],
      ["arm64", "aarch64-unknown-linux-musl"],
    ]) {
      test(`${source} FrankenSearch ${arch} lite artifact skips model provisioning`, () => {
        const run = runInstaller(source, "Linux", arch);
        expect(run.result.status, run.result.stderr).toBe(0);
        const args = run.read("installer-argv").trim().split("\n");
        expect(args.filter((arg) => arg === "--lite")).toHaveLength(1);
        expect(args.filter((arg) => arg !== "--lite")).toEqual([
          "--easy-mode", "--version", version,
          "--artifact-url", `https://github.com/Dicklesworthstone/frankensearch/releases/download/${version}/fsfs-lite-1.13.0-${target}.tar.xz`,
          "--checksum", artifactChecksum.toLowerCase(),
        ]);
        expect(run.read("installer-lite")).toBe("true\n");
        expect(run.read("verified")).toContain("fsfs version || fsfs --help");
        expect(run.result.stderr).toContain("keyword-only search");
      });
    }
    test(`${source} FrankenSearch discovered releases also use lite mode`, () => {
      const run = runInstaller(source, "Linux", "x86_64", "discovery");
      expect(run.result.status, run.result.stderr).toBe(0);
      expect(run.read("requests")).toContain("/releases?per_page=10\n");
      expect(run.read("installer-lite")).toBe("true\n");
    });
    test(`${source} FrankenSearch Darwin preserves the upstream default model mode`, () => {
      const run = runInstaller(source, "Darwin", "arm64");
      expect(run.result.status, run.result.stderr).toBe(0);
      expect(run.read("installer-argv")).toBe("--easy-mode\n");
      expect(run.read("installer-lite")).toBe("false\n");
      expect(run.read("requests")).toBe("");
      expect(run.read("verified")).toContain("fsfs version || fsfs --help");
      expect(run.result.stderr).not.toContain("keyword-only search");
    });
    for (const scenario of ["missing-checksum", "invalid-checksum", "unsupported-arch"]) {
      test(`${source} FrankenSearch ${scenario} never executes the upstream installer`, () => {
        const run = runInstaller(source, "Linux", scenario === "unsupported-arch" ? "riscv64" : "x86_64", scenario);
        expect(run.result.status, run.result.stderr).toBe(1);
        expect(existsSync(resolve(run.home, "installer-downloaded"))).toBe(false);
        expect(run.read("installer-argv")).toBe("");
        expect(run.read("verified")).toBe("");
        expect(run.result.stderr).toContain("explicitly requested via --only");
      });
    }
  }
});

describe("Generator publication preflight", () => {
  test("reviewed dispatch policy matches the production category and phase call order", async () => {
    const { GENERATED_PHASE_CATEGORY_ORDER } = await import("./generate.js");
    const installer = readFileSync(resolve(PROJECT_ROOT, "install.sh"), "utf8");
    const calls = Array.from(installer.matchAll(
      /^\s*acfs_run_generated_category_phase\s+"([a-z_]+)"\s+"(\d+)"/gm,
    ), (match) => [Number(match[2]), match[1]]);
    const allowed = Object.entries(GENERATED_PHASE_CATEGORY_ORDER)
      .sort(([left], [right]) => Number(left) - Number(right))
      .flatMap(([phase, categories]) => categories.map((category) => [Number(phase), category]));
    expect(calls.length).toBeGreaterThan(0);
    expect(allowed).toEqual(calls);
    // The users callsite is dormant: account creation is authored orchestration
    // even when generated categories are explicitly enabled. Keep that gate
    // visible alongside the callsite map instead of treating it as reachable.
    const categoryGate = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", [
      "set -euo pipefail",
      'source "$1"',
      "log_warn() { :; }",
      "ACFS_USE_GENERATED=1",
      "ACFS_USE_GENERATED_USERS=1",
      "ACFS_USE_GENERATED_TOOLS=1",
      "ONLY_MODULES=(plugin.example_tools.cli)",
      'acfs_use_generated_for_category tools || exit 3',
      'if acfs_use_generated_for_category users; then exit 4; fi',
    ].join("\n"), "category-gate", resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
      encoding: "utf8", timeout: 5000, env: { PATH: "/usr/bin:/bin", NO_COLOR: "1" },
    });
    expect(categoryGate.status, categoryGate.stdout + categoryGate.stderr).toBe(0);
    expect(categoryGate.signal).toBeNull();
    expect(categoryGate.error).toBeUndefined();
  });

  test("reviewed filesystem dispatch honors the actual enclosing base selection gate", () => {
    const installer = readFileSync(resolve(PROJECT_ROOT, "install.sh"), "utf8");
    const functions = ["acfs_legacy_module_selected", "setup_filesystem"].map((name) => {
      const source = installer.match(new RegExp("^" + name + "\\(\\) \\{[\\s\\S]*?^\\}", "m"));
      expect(source).not.toBeNull();
      return source![0];
    });
    for (const baseSelected of [false, true]) {
      const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", [
        "set -euo pipefail",
        'source "$1"',
        ...functions,
        "set_phase() { :; }; log_step() { :; }; log_detail() { :; }; log_success() { :; }",
        "ACFS_USE_GENERATED_FILESYSTEM=1",
        "ACFS_GENERATED_SELECTION_READY=true",
        "declare -A ACFS_EFFECTIVE_RUN=([plugin.example_tools.cli]=1)",
        ...(baseSelected ? ["ACFS_EFFECTIVE_RUN[base.filesystem]=1"] : []),
        'acfs_run_generated_category_phase() { printf "dispatch|%s|%s\\n" "$1" "$2"; }',
        'acfs_install_early_doctor() { printf "early-doctor\\n"; }',
        'try_step() { printf "Unexpected legacy action\\n" >&2; return 91; }',
        "setup_filesystem",
      ].join("\n"), "filesystem-gate", resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
        encoding: "utf8", timeout: 5000, env: { PATH: "/usr/bin:/bin", NO_COLOR: "1" },
      });
      expect(result.status, result.stdout + result.stderr).toBe(0);
      expect(result.signal).toBeNull();
      expect(result.error).toBeUndefined();
      expect(result.stdout).toBe(baseSelected ? "dispatch|filesystem|3\nearly-doctor\n" : "");
    }
  });

  function fixture() {
    const root = mkdtempSync(resolve(tmpdir(), "acfs-generator-publication-"));
    const ledger = readFileSync(resolve(GENERATED_DIR, "internal_checksums.sh"), "utf8");
    const files = new Set([
      ...Array.from(ledger.matchAll(/^\s*\[([^\]]+)\]="[a-f0-9]{64}"$/gm), (match) => match[1]!),
      "README.md",
      ...readdirSync(__dirname)
        .filter((name) => name.endsWith(".ts") && !name.endsWith(".test.ts"))
        .map((name) => `packages/manifest/src/${name}`),
    ]);
    for (const file of files) {
      const destination = resolve(root, file);
      mkdirSync(dirname(destination), { recursive: true });
      copyFileSync(resolve(PROJECT_ROOT, file), destination);
    }
    // Only dependency resolution is shared; all generator inputs and outputs
    // are real, private copies. No production entrypoint or fs call is mocked.
    symlinkSync(resolve(PROJECT_ROOT, "packages/manifest/node_modules"), resolve(root, "node_modules"), "dir");
    const runWithEnvironment = (environment: NodeJS.ProcessEnv, ...args: string[]) => spawnSync(process.execPath,
      ["run", resolve(root, "packages/manifest/src/generate.ts"), ...args],
      { cwd: root, encoding: "utf8", timeout: 5000, env: { ...process.env, ...environment } });
    const run = (...args: string[]) => runWithEnvironment({}, ...args);
    const initial = run();
    expect(initial.status, initial.stdout + initial.stderr).toBe(0);
    return { root, run, runWithEnvironment };
  }

  function publicationSnapshot(root: string, except?: string) {
    return ["scripts/generated", "apps/web/lib/generated"].flatMap((directory) =>
      readdirSync(resolve(root, directory)).map((name) => resolve(root, directory, name)),
    ).filter((path) => path !== except).map((path) => ({
      path,
      sha256: createHash("sha256").update(readFileSync(path)).digest("hex"),
      inode: lstatSync(path).ino,
    }));
  }

  for (const kind of ["symlink", "dangling symlink", "hardlink", "directory"] as const) {
    test(`unsafe late ${kind} preserves every earlier output`, () => {
      const item = fixture();
      const early = resolve(item.root, "scripts/generated/install_base.sh");
      writeFileSync(early, "# Existing output must survive rejected generation\n");
      const late = resolve(item.root, "apps/web/lib/generated/manifest-web-index.ts");
      renameSync(late, resolve(item.root, "retained-web-index.ts"));
      const outside = resolve(item.root, "outside-target");
      if (kind !== "dangling symlink") writeFileSync(outside, "private outside contents\n");
      if (kind === "symlink" || kind === "dangling symlink") symlinkSync(outside, late);
      else if (kind === "hardlink") linkSync(outside, late);
      else mkdirSync(late);
      const before = lstatSync(late);
      const earlyInode = lstatSync(early).ino;
      const outputsBefore = publicationSnapshot(item.root, late);
      const diff = item.run("--diff");
      expect(diff.status, diff.stdout + diff.stderr).toBe(1);
      expect(diff.stdout).toContain("[DIFF] web/manifest-web-index.ts");
      const result = item.run();
      expect(result.status, result.stdout + result.stderr).not.toBe(0);
      expect(readFileSync(early, "utf8")).toBe("# Existing output must survive rejected generation\n");
      expect(lstatSync(early).ino).toBe(earlyInode);
      expect(lstatSync(late).ino).toBe(before.ino);
      expect(publicationSnapshot(item.root, late)).toEqual(outputsBefore);
      if (kind === "dangling symlink") expect(existsSync(outside)).toBe(false);
      else expect(readFileSync(outside, "utf8")).toBe("private outside contents\n");
      expect(result.stdout).not.toContain("Generated:");
    });
  }

  test("invalid README regions refuse before changing any output", () => {
    const item = fixture();
    const readme = resolve(item.root, "README.md");
    writeFileSync(readme, "Handwritten documentation without generated region markers\n");
    const before = publicationSnapshot(item.root);
    const result = item.run();
    expect(result.status, result.stdout + result.stderr).not.toBe(0);
    expect(result.stderr).toContain("generated region");
    expect(publicationSnapshot(item.root)).toEqual(before);
    expect(readFileSync(readme, "utf8")).toBe("Handwritten documentation without generated region markers\n");
    expect(result.stdout).not.toContain("Generated:");
  });

  test("dry-run and diff report a bad README without writing outputs", () => {
    const item = fixture();
    writeFileSync(resolve(item.root, "README.md"), "Missing generated region markers\n");
    const before = publicationSnapshot(item.root);
    const preview = item.run("--dry-run");
    expect(preview.status, preview.stdout + preview.stderr).toBe(0);
    expect(preview.stdout).toContain("Cannot update generated region");
    const diff = item.run("--diff");
    expect(diff.status, diff.stdout + diff.stderr).toBe(1);
    expect(diff.stdout).toContain("[DIFF] README.md");
    expect(publicationSnapshot(item.root)).toEqual(before);
  });

  test("invalid README does not create missing output directories", () => {
    const item = fixture();
    writeFileSync(resolve(item.root, "README.md"), "Missing generated region markers\n");
    const directories = ["scripts/generated", "apps/web/lib/generated"];
    for (const [index, directory] of directories.entries()) {
      renameSync(resolve(item.root, directory), resolve(item.root, `retained-generated-${index}`));
    }
    const result = item.run();
    expect(result.status, result.stdout + result.stderr).not.toBe(0);
    expect(result.stderr).toContain("generated region");
    for (const directory of directories) expect(existsSync(resolve(item.root, directory))).toBe(false);
  });

  test("valid generation replaces stale outputs and passes its real drift check", () => {
    const item = fixture();
    const path = resolve(item.root, "scripts/generated/install_base.sh");
    const expected = readFileSync(path);
    writeFileSync(path, "# Stale generated bytes\n");
    const result = item.run();
    expect(result.status, result.stdout + result.stderr).toBe(0);
    expect(readFileSync(path)).toEqual(expected);
    const diff = item.run("--diff");
    expect(diff.status, diff.stdout + diff.stderr).toBe(0);
    expect(diff.stdout).toContain("All generated files are up to date.");
  });

  describe("Reviewed plugin generation", () => {
    function hostTarget() {
      const release = readFileSync("/etc/os-release", "utf8");
      const field = (name: string) => {
        const value = release.match(new RegExp("^" + name + "=(.*)$", "m"))?.[1];
        if (!value) throw new Error("Missing host release field " + name);
        return value.replace(/^["']|["']$/g, "");
      };
      const arch = spawnSync("/usr/bin/uname", ["-m"], { encoding: "utf8", timeout: 5000 });
      const libc = spawnSync("/usr/bin/getconf", ["GNU_LIBC_VERSION"], {
        encoding: "utf8", timeout: 5000,
      });
      expect(arch.status, arch.stderr).toBe(0);
      expect(libc.status, libc.stderr).toBe(0);
      expect(libc.stdout).toMatch(/^glibc /);
      return { os: field("ID"), version: field("VERSION_ID"), arch: arch.stdout.trim(), libc: "glibc" };
    }

    function reviewedPackage(root: string, target = hostTarget()) {
      const source = resolve(root, "plugin-source");
      mkdirSync(source);
      const checksumData = parseYaml(readFileSync(resolve(root, "checksums.yaml"), "utf8")) as {
        installers: Record<string, { url: string; sha256: string }>;
      };
      const firstParty = parseManifestFile(resolve(root, "acfs.manifest.yaml"));
      if (!firstParty.success || !firstParty.data) {
        throw new Error("Unable to parse canonical manifest for reviewed package fixture");
      }
      const installer = checksumData.installers.bun!;
      const manifest = {
        schema: "acfs.plugin-package.v1", schemaVersion: 1,
        packageId: "example.tools", displayName: "Example Tools", version: "1.2.3",
        description: "Reviewed generator fixture.",
        publisher: {
          name: "Example Maintainers", contactUrl: "https://example.com/security",
          sourceUrl: "https://example.com/source",
        },
        license: "MIT", docsUrl: "https://example.com/docs",
        provenance: {
          generatedAt: "2026-05-08T00:00:00Z", sourceRef: "main",
          sourceCommit: "a".repeat(40), acfsManifestVersion: firstParty.data.version,
        },
        targets: [{ os: target.os, versions: [target.version], arch: [target.arch], libc: [target.libc] }],
        capabilities: {
          allowed: ["verified_installer", "doctor_check"],
          reviewRequired: [] as string[], disallowed: ["arbitrary_shell", "secret_values"],
        },
        modules: [{
          id: "plugin.example_tools.cli", description: "Reviewed CLI fixture.",
          category: "tools", phase: 6, run_as: "target_user",
          optional: false, enabled_by_default: false, dependencies: [] as string[],
          install: {
            kind: "verified_installer", tool: "bun", url: installer.url,
            runner: "bash", args: [], env: [],
          } as Record<string, unknown>,
          verify: [{ kind: "command_exists", command: "bun" }],
          docs_url: "https://example.com/docs",
        }],
        offline: { bundlingPolicy: "metadata_only", liveAuthRequired: false, providerInteractionRequired: false },
        extensions: {},
      };
      const archive = resolve(root, "reviewed-package.tar.gz");
      const reviewPath = resolve(root, "maintainer-review.json");
      const review = {
        schema: "acfs.plugin-review.v1", packageId: manifest.packageId, version: manifest.version,
        sourceCommit: manifest.provenance.sourceCommit, packageSha256: "",
        reviewer: "Acceptance maintainer",
        reviewedAt: new Date(Date.now() - 60_000).toISOString(),
        expiresAt: new Date(Date.now() + 86_400_000).toISOString(),
        target, approvedCapabilities: [...manifest.capabilities.allowed],
      };
      const writeReview = () => writeFileSync(reviewPath, JSON.stringify(review, null, 2) + "\n");
      const publish = () => {
        writeFileSync(resolve(source, "plugin.json"), JSON.stringify(manifest, null, 2) + "\n");
        const build = buildPluginArchive(source);
        writeFileSync(archive, pluginArchiveBytes(build));
        review.packageSha256 = build.packageSha256;
        writeReview();
      };
      writeFileSync(resolve(source, "README.md"), "Inert reviewed package for real generator acceptance.\n");
      writeFileSync(resolve(source, "LICENSE"), "MIT\n");
      publish();
      const args = [
        "--plugin-archive", archive, "--plugin-review", reviewPath,
        "--plugin-target", [target.os, target.version, target.arch, target.libc].join("/"),
      ];
      return { source, archive, reviewPath, manifest, review, installer, args, publish, writeReview };
    }

    function completeSnapshot(root: string) {
      const readme = resolve(root, "README.md");
      return [...publicationSnapshot(root), {
        path: readme,
        sha256: createHash("sha256").update(readFileSync(readme)).digest("hex"),
        inode: lstatSync(readme).ino,
      }];
    }

    function outputBytes(root: string) {
      return completeSnapshot(root).map(({ path, sha256 }) => ({ path, sha256 }));
    }

    function runPlugin(root: string, installer: { url: string; sha256: string }) {
      const runtime = mkdtempSync(resolve(root, "plugin-runtime-"));
      // Supply inert selection/logging and external installer adapters. The
      // real generated function, target guard, review-time guard, staging,
      // chmod, and argument construction execute unchanged.
      const program = [
        "set -euo pipefail",
        'source "$TEST_GENERATED"',
        'TARGET_USER="$(/usr/bin/id -un)"',
        'TARGET_HOME="$TEST_RUNTIME"',
        "acfs_require_contract() { :; }",
        "acfs_generated_ensure_selection() { :; }",
        "should_run_module() { return 0; }",
        "log_step() { :; }; log_success() { :; }; log_info() { :; }",
        'log_error() { printf "ERROR: %s\\n" "$*" >&2; }',
        'log_warn() { printf "WARN: %s\\n" "$*" >&2; }',
        'acfs_security_init() { printf "security-init\\n" >> "$TEST_RUNTIME/actions"; }',
        'declare -A KNOWN_INSTALLERS=([bun]="$TEST_INSTALLER_URL")',
        'get_checksum() { [[ "$1" == bun ]] && printf "%s\\n" "$TEST_INSTALLER_SHA256"; }',
        'verify_checksum() {',
        '  printf "download|%s|%s|%s\\n" "$1" "$2" "$3" >> "$TEST_RUNTIME/actions"',
        '  printf "# Inert installer fixture\\n"',
        "}",
        'acfs_security_mktemp() { /usr/bin/mktemp "$TEST_RUNTIME/staged.XXXXXX"; }',
        "_acfs_remove_temp_files() { :; }",
        'run_as_target_runner() {',
        '  printf "runner|%s\\n" "$1" >> "$TEST_RUNTIME/actions"',
        '  printf "%s\\n" "$@" > "$TEST_RUNTIME/argv"',
        '  /bin/cat "$2" > "$TEST_RUNTIME/staged-copy"',
        '  /usr/bin/stat -c "%a" "$2" > "$TEST_RUNTIME/staged-mode"',
        "}",
        'acfs_run_verification_heredoc() {',
        '  printf "verify|%s\\n" "$1" >> "$TEST_RUNTIME/actions"',
        '  /bin/cat > "$TEST_RUNTIME/verification"',
        "}",
        "acfs_generated_install_plugin_example_tools_cli",
      ].join("\n");
      const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", program], {
        cwd: root, encoding: "utf8", timeout: 5000,
        env: {
          PATH: "/usr/bin:/bin", HOME: runtime, TEST_RUNTIME: runtime,
          TEST_GENERATED: resolve(root, "scripts/generated/install_tools.sh"),
          TEST_INSTALLER_URL: installer.url, TEST_INSTALLER_SHA256: installer.sha256,
        },
      });
      expect(result.signal).toBeNull();
      expect(result.error).toBeUndefined();
      const read = (name: string) => existsSync(resolve(runtime, name))
        ? readFileSync(resolve(runtime, name), "utf8") : "";
      return { runtime, result, read };
    }

    test("real CLI generates deterministic reviewed outputs and retains ordinary generation", () => {
      const item = fixture();
      const ordinary = outputBytes(item.root);
      const plugin = reviewedPackage(item.root);
      const previewBefore = completeSnapshot(item.root);
      for (const mode of ["--validate", "--dry-run"]) {
        const preview = item.run(...plugin.args, mode);
        expect(preview.status, preview.stdout + preview.stderr).toBe(0);
        expect(completeSnapshot(item.root)).toEqual(previewBefore);
      }
      const generated = item.run(...plugin.args);
      expect(generated.status, generated.stdout + generated.stderr).toBe(0);
      const tools = readFileSync(resolve(item.root, "scripts/generated/install_tools.sh"), "utf8");
      expect(tools).toContain("acfs_generated_install_plugin_example_tools_cli()");
      expect(tools).toContain("[plugin: example.tools@1.2.3]");
      expect(tools).toContain(createHash("sha256").update(readFileSync(plugin.reviewPath)).digest("hex"));
      const doctor = readFileSync(resolve(item.root, "scripts/generated/doctor_checks.sh"), "utf8");
      expect(doctor).toContain("plugin.example_tools.cli\tReviewed CLI fixture.");
      expect(doctor).toContain("command -v -- bun");
      const web = readFileSync(resolve(item.root, "apps/web/lib/generated/manifest-modules.ts"), "utf8");
      expect(web).toContain('id: "plugin.example_tools.cli"');
      expect(web).toContain(plugin.review.packageSha256);
      const index = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", [
        'source "$1"',
        'id=plugin.example_tools.cli',
        'printf "%s\\n" "$ACFS_MANIFEST_SHA256"',
        'declare -p ACFS_MODULE_DEFAULT ACFS_MODULE_PLUGIN_SHA256',
      ].join("\n"), "index", resolve(item.root, "scripts/generated/manifest_index.sh")], {
        encoding: "utf8", timeout: 5000,
      });
      expect(index.status, index.stdout + index.stderr).toBe(0);
      expect(index.stdout).toContain('[plugin.example_tools.cli]="0"');
      expect(index.stdout).toContain(plugin.review.packageSha256);
      const first = outputBytes(item.root);
      const equalArgs = plugin.args.filter((_, i) => i % 2 === 0)
        .map((option, i) => option + "=" + plugin.args[i * 2 + 1]);
      const repeated = item.run(...equalArgs);
      expect(repeated.status, repeated.stdout + repeated.stderr).toBe(0);
      expect(outputBytes(item.root)).toEqual(first);
      const diff = item.run(...plugin.args, "--diff");
      expect(diff.status, diff.stdout + diff.stderr).toBe(0);
      const restored = item.run();
      expect(restored.status, restored.stdout + restored.stderr).toBe(0);
      expect(outputBytes(item.root)).toEqual(ordinary);
    });

    test("generated reviewed module performs only its declared installer and verification", () => {
      const item = fixture();
      const plugin = reviewedPackage(item.root);
      const generated = item.run(...plugin.args);
      expect(generated.status, generated.stdout + generated.stderr).toBe(0);
      const execution = runPlugin(item.root, plugin.installer);
      expect(execution.result.status, execution.result.stdout + execution.result.stderr).toBe(0);
      expect(execution.read("actions")).toBe([
        "security-init",
        ["download", plugin.installer.url, plugin.installer.sha256, "bun"].join("|"),
        "runner|bash",
        "verify|target_user",
        "",
      ].join("\n"));
      const argv = execution.read("argv").trimEnd().split("\n");
      expect(argv).toHaveLength(2);
      expect(argv[0]).toBe("bash");
      expect(argv[1]).toStartWith(resolve(execution.runtime, "staged."));
      expect(execution.read("staged-copy")).toBe("# Inert installer fixture\n");
      expect(execution.read("staged-mode")).toBe("444\n");
      expect(execution.read("verification")).toContain("acfs_reviewed_plugin_verify() {");
      expect(execution.read("verification")).toContain("command -v -- bun >/dev/null 2>&1\n");
      expect(execution.read("verification")).toContain(
        "# Review SHA-256: " + createHash("sha256").update(readFileSync(plugin.reviewPath)).digest("hex"),
      );
    });

    for (const scenario of [
      "unreachable category phase", "reverse same-phase category dependency", "implicit later-phase user dependency",
      "authored-only users category", "missing filesystem prerequisite",
    ]) {
      test("refuses reviewed " + scenario + " before changing generated outputs", () => {
        const item = fixture();
        const plugin = reviewedPackage(item.root);
        const selected = plugin.manifest.modules[0]!;
        if (scenario === "unreachable category phase") {
          selected.phase = 7;
        } else if (scenario === "implicit later-phase user dependency") {
          selected.category = "base";
          selected.phase = 1;
        } else if (scenario === "authored-only users category") {
          selected.category = "users";
          selected.phase = 2;
        } else if (scenario === "missing filesystem prerequisite") {
          selected.category = "filesystem";
          selected.phase = 3;
        } else {
          selected.category = "lang";
          selected.dependencies = ["plugin.example_tools.dependency"];
          plugin.manifest.modules.push({
            ...structuredClone(selected),
            id: "plugin.example_tools.dependency", category: "tools", dependencies: [],
          });
        }
        plugin.publish();
        const before = completeSnapshot(item.root);
        for (const mode of [["--validate"], []]) {
          const result = item.run(...plugin.args, ...mode);
          expect(result.status, result.stdout + result.stderr).not.toBe(0);
          expect(result.signal).toBeNull();
          expect(result.error).toBeUndefined();
          if (scenario === "implicit later-phase user dependency") {
            expect(result.stderr).toContain("users.ubuntu");
            expect(result.stderr).toContain("later phase");
          } else if (scenario === "authored-only users category") {
            expect(result.stderr).toContain("users");
            expect(result.stderr).toMatch(/authored|orchestration|dispatch/i);
          } else if (scenario === "missing filesystem prerequisite") {
            expect(result.stderr).toContain("base.filesystem");
            expect(result.stderr).toMatch(/dependency|selection|dispatch/i);
          } else {
            expect(result.stderr).toMatch(/dispatch|category.*phase|execution order/i);
          }
          expect(completeSnapshot(item.root)).toEqual(before);
          expect(result.stdout).not.toContain("Generated:");
        }
      });
    }

    test("reviewed same-phase dependencies in production category order remain generatable", () => {
      const item = fixture();
      const plugin = reviewedPackage(item.root);
      const selected = plugin.manifest.modules[0]!;
      selected.dependencies = ["plugin.example_tools.dependency"];
      plugin.manifest.modules.push({
        ...structuredClone(selected),
        id: "plugin.example_tools.dependency", category: "lang", dependencies: [],
      });
      plugin.publish();
      const result = item.run(...plugin.args);
      expect(result.status, result.stdout + result.stderr).toBe(0);
      const index = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c",
        'source "$1"; printf "%s\\n" "${ACFS_MODULES_IN_ORDER[@]}"', "index",
        resolve(item.root, "scripts/generated/manifest_index.sh")], {
        encoding: "utf8", timeout: 5000,
      });
      expect(index.status, index.stdout + index.stderr).toBe(0);
      expect(index.stdout.split("\n").filter((id) => id.startsWith("plugin."))).toEqual([
        "plugin.example_tools.dependency", "plugin.example_tools.cli",
      ]);
      expect(readFileSync(resolve(item.root, "scripts/generated/install_lang.sh"), "utf8"))
        .toContain("acfs_generated_install_plugin_example_tools_dependency()");
      expect(readFileSync(resolve(item.root, "scripts/generated/install_tools.sh"), "utf8"))
        .toContain("acfs_generated_install_plugin_example_tools_cli()");
    });

    for (const dependency of ["direct", "transitive"] as const) {
      test(`reviewed filesystem ${dependency} prerequisite resolves the production selection gate`, () => {
        const item = fixture();
        const plugin = reviewedPackage(item.root);
        const selected = plugin.manifest.modules[0]!;
        selected.category = "filesystem";
        selected.phase = 3;
        selected.dependencies = [dependency === "direct" ? "base.filesystem" : "plugin.example_tools.dependency"];
        if (dependency === "transitive") {
          plugin.manifest.modules.push({
            ...structuredClone(selected),
            id: "plugin.example_tools.dependency", dependencies: ["base.filesystem"],
          });
        }
        plugin.publish();
        const result = item.run(...plugin.args);
        expect(result.status, result.stdout + result.stderr).toBe(0);
        const selection = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", [
          "set -euo pipefail",
          'source "$1"',
          'source "$2"',
          "ACFS_MANIFEST_INDEX_LOADED=true",
          "ONLY_MODULES=(plugin.example_tools.cli)",
          "acfs_resolve_selection",
          'printf "%s\\n" "${ACFS_EFFECTIVE_PLAN[@]}"',
        ].join("\n"), "selection", resolve(item.root, "scripts/lib/install_helpers.sh"),
        resolve(item.root, "scripts/generated/manifest_index.sh")], {
          encoding: "utf8", timeout: 5000, env: { PATH: "/usr/bin:/bin", NO_COLOR: "1" },
        });
        expect(selection.status, selection.stdout + selection.stderr).toBe(0);
        expect(selection.signal).toBeNull();
        expect(selection.error).toBeUndefined();
        const plan = selection.stdout.trimEnd().split("\n");
        expect(plan).toContain("base.filesystem");
        expect(plan.indexOf("base.filesystem")).toBeLessThan(plan.indexOf(selected.id));
        if (dependency === "transitive") {
          expect(plan.indexOf("base.filesystem")).toBeLessThan(plan.indexOf("plugin.example_tools.dependency"));
          expect(plan.indexOf("plugin.example_tools.dependency")).toBeLessThan(plan.indexOf(selected.id));
        }
      });
    }

    for (const scenario of [
      "archive digest", "review source", "review target", "review grants",
      "review expiry", "package capabilities", "target argument", "unimplemented executor",
    ]) {
      test("refuses changed " + scenario + " before any generated output changes", () => {
        const item = fixture();
        const plugin = reviewedPackage(item.root);
        const args = [...plugin.args];
        if (scenario === "archive digest") {
          writeFileSync(resolve(plugin.source, "README.md"), "Changed inert package documentation.\n");
          const changed = buildPluginArchive(plugin.source);
          writeFileSync(plugin.archive, pluginArchiveBytes(changed));
        } else if (scenario === "review source") {
          plugin.review.sourceCommit = "b".repeat(40);
          plugin.writeReview();
        } else if (scenario === "review target") {
          plugin.review.target = { ...plugin.review.target, version: "0" };
          plugin.writeReview();
        } else if (scenario === "review grants") {
          plugin.review.approvedCapabilities = ["verified_installer"];
          plugin.writeReview();
        } else if (scenario === "review expiry") {
          plugin.review.expiresAt = new Date(Date.now() - 1_000).toISOString();
          plugin.writeReview();
        } else if (scenario === "package capabilities") {
          plugin.manifest.capabilities.allowed.push("web_metadata");
          plugin.publish();
        } else if (scenario === "target argument") {
          args[5] = [plugin.review.target.os, "0", plugin.review.target.arch, plugin.review.target.libc].join("/");
        } else {
          plugin.manifest.modules[0]!.install = { kind: "manual_step", instructions: "Read the package documentation." };
          plugin.publish();
        }
        const before = completeSnapshot(item.root);
        const result = item.run(...args);
        expect(result.status, result.stdout + result.stderr).not.toBe(0);
        expect(result.signal).toBeNull();
        expect(result.error).toBeUndefined();
        if (scenario === "unimplemented executor") {
          expect(result.stderr).toContain("executor is not implemented");
        }
        expect(completeSnapshot(item.root)).toEqual(before);
        expect(result.stdout).not.toContain("Generated:");
      });
    }

    for (const input of ["archive", "review"] as const) {
      test(`refuses ${input} mutation during reviewed generation before publication or previews`, () => {
        const item = fixture();
        const plugin = reviewedPackage(item.root);
        const inputPath = input === "archive" ? plugin.archive : plugin.reviewPath;
        const acceptedBytes = readFileSync(inputPath);
        const before = completeSnapshot(item.root);
        for (const [index, mode] of [[], ["--validate"], ["--diff"], ["--dry-run"]].entries()) {
          writeFileSync(inputPath, acceptedBytes);
          const marker = resolve(item.root, `mutation-${index}`);
          const preload = resolve(item.root, `mutate-reviewed-input-${index}.ts`);
          // Deliver a concurrent byte change after the real loader's first
          // accepted-input check, before validation returns or output writes.
          writeFileSync(preload, `import { appendFileSync, writeFileSync } from "node:fs";
const output = console.log.bind(console);
let changed = false;
console.log = (...args) => {
  if (!changed && typeof args[0] === "string" && args[0].startsWith("Review SHA-256:")) {
    changed = true;
    appendFileSync(${JSON.stringify(inputPath)}, "\\n");
    writeFileSync(${JSON.stringify(marker)}, "changed");
  }
  output(...args);
};
`);
          const result = spawnSync(process.execPath, [
            "run", "--preload", preload, resolve(item.root, "packages/manifest/src/generate.ts"),
            ...plugin.args, ...mode,
          ], { cwd: item.root, encoding: "utf8", timeout: 5000 });
          expect(result.signal).toBeNull();
          expect(result.error).toBeUndefined();
          expect(existsSync(marker), result.stdout + result.stderr).toBe(true);
          expect(result.status).not.toBe(0);
          expect(result.stderr).toContain("changed during generation");
          expect(result.stdout).not.toContain("Generated:");
          expect(completeSnapshot(item.root)).toEqual(before);
        }
      });
    }

    test("raw, ambient, incomplete, and duplicate plugin inputs remain disabled before writes", () => {
      const item = fixture();
      const plugin = reviewedPackage(item.root);
      const before = completeSnapshot(item.root);
      const cases: { args: string[]; environment?: NodeJS.ProcessEnv }[] = [
        { args: ["--plugin", resolve(plugin.source, "plugin.json")] },
        { args: ["--plugins-dir", plugin.source] },
        { args: [...plugin.args, "--plugin", resolve(plugin.source, "plugin.json")] },
        { args: plugin.args, environment: { ACFS_PLUGIN_PATHS: plugin.source } },
        { args: plugin.args, environment: { ACFS_PLUGINS_DIR: plugin.source } },
        { args: plugin.args, environment: { ACFS_PLUGIN_PATHS: "" } },
        { args: plugin.args, environment: { ACFS_PLUGINS_DIR: "" } },
        { args: plugin.args.slice(0, 2) },
        { args: plugin.args.slice(0, 4) },
        { args: [...plugin.args, "--plugin-review", plugin.reviewPath] },
        { args: [...plugin.args, "--plugin-target=" + plugin.args[5]] },
        { args: [plugin.archive] },
      ];
      for (const entry of cases) {
        const result = item.runWithEnvironment(entry.environment ?? {}, ...entry.args);
        expect(result.status, result.stdout + result.stderr).not.toBe(0);
        expect(result.signal).toBeNull();
        expect(result.error).toBeUndefined();
        expect(completeSnapshot(item.root)).toEqual(before);
        expect(result.stdout).not.toContain("Generated:");
      }
    });

    test("generated target guard refuses a different host before installer actions", () => {
      const item = fixture();
      const target = { ...hostTarget(), version: "0" };
      const plugin = reviewedPackage(item.root, target);
      const generated = item.run(...plugin.args);
      expect(generated.status, generated.stdout + generated.stderr).toBe(0);
      const execution = runPlugin(item.root, plugin.installer);
      expect(execution.result.status).not.toBe(0);
      expect(execution.result.stderr).toMatch(/target/i);
      expect(execution.read("actions")).toBe("");
      expect(readdirSync(execution.runtime)).toEqual([]);
    });

    for (const field of ["url", "sha256"] as const) {
      test("generated module refuses changed installer " + field + " before staging or download", () => {
        const item = fixture();
        const plugin = reviewedPackage(item.root);
        const generated = item.run(...plugin.args);
        expect(generated.status, generated.stdout + generated.stderr).toBe(0);
        const installer = {
          ...plugin.installer,
          [field]: field === "url" ? "https://example.com/changed-installer.sh" : "f".repeat(64),
        };
        const execution = runPlugin(item.root, installer);
        expect(execution.result.status).not.toBe(0);
        expect(execution.result.stderr).toContain("differs from the reviewed generation input");
        expect(execution.read("actions")).toBe("security-init\n");
        expect(readdirSync(execution.runtime)).toEqual(["actions"]);
      });
    }

    test("generated review expiry guard refuses a review that expires after generation", async () => {
      const item = fixture();
      const plugin = reviewedPackage(item.root);
      plugin.review.expiresAt = new Date(Date.now() + 2_500).toISOString();
      plugin.writeReview();
      const generated = item.run(...plugin.args);
      expect(generated.status, generated.stdout + generated.stderr).toBe(0);
      await Bun.sleep(Math.max(0, Date.parse(plugin.review.expiresAt) - Date.now() + 100));
      const execution = runPlugin(item.root, plugin.installer);
      expect(execution.result.status).not.toBe(0);
      expect(execution.result.stderr).toMatch(/expir|review/i);
      expect(execution.read("actions")).toBe("");
      expect(readdirSync(execution.runtime)).toEqual([]);
    });
  });
});

describe("Generator optional verify parsing", () => {
  test("reports stale generated paths without deleting them", () => {
    expect(
      findUnexpectedGeneratedPaths(
        ["/repo/generated/current.sh"],
        ["/repo/generated/current.sh", "/repo/generated/install_old.sh"],
      ),
    ).toEqual(["/repo/generated/install_old.sh"]);
    expect(
      findUnexpectedGeneratedPaths(["/repo/generated/current.sh"], ["/repo/generated/current.sh"]),
    ).toEqual([]);
  });

  test("treats umask-derived permission bits as not drifted", () => {
    // What git records: only the owner executable bit. A checkout under
    // umask 002 (0664/0775) or 077 (0600/0700) must not read as drift (#391).
    expect(generatedFileModeMatches(0o644, 0o644)).toBe(true);
    expect(generatedFileModeMatches(0o664, 0o644)).toBe(true);
    expect(generatedFileModeMatches(0o600, 0o644)).toBe(true);
    expect(generatedFileModeMatches(0o755, 0o755)).toBe(true);
    expect(generatedFileModeMatches(0o775, 0o755)).toBe(true);
    expect(generatedFileModeMatches(0o700, 0o755)).toBe(true);
  });

  test("reports a flipped executable bit as drift", () => {
    expect(generatedFileModeMatches(0o644, 0o755)).toBe(false);
    expect(generatedFileModeMatches(0o664, 0o755)).toBe(false);
    expect(generatedFileModeMatches(0o755, 0o644)).toBe(false);
    expect(generatedFileModeMatches(0o700, 0o644)).toBe(false);
  });

  test("strips optional true suffixes with trailing comments", () => {
    const command = "ms doctor || true # optional until credentials are configured";

    expect(isOptionalVerifyCommand(command)).toBe(true);
    expect(stripOptionalVerifySuffix(command)).toBe("ms doctor");
  });

  test("leaves non-optional commands unchanged", () => {
    const command = "if tool --version; then true; fi";

    expect(isOptionalVerifyCommand(command)).toBe(false);
    expect(stripOptionalVerifySuffix(command)).toBe(command);
  });

  test("normalizes a manifest-only verified-installer separator exactly once", () => {
    expect(
      normalizeVerifiedInstallerScriptArgs("stack.frankensearch", ["--", "--easy-mode"]),
    ).toEqual(["--easy-mode"]);
    expect(normalizeVerifiedInstallerScriptArgs("stack.frankensearch", ["--easy-mode"])).toEqual([
      "--easy-mode",
    ]);
    expect(() =>
      normalizeVerifiedInstallerScriptArgs("stack.frankensearch", ["-c", "attacker", "--"]),
    ).toThrow("runner options before --");
  });

  test("places every module installer in a private generated namespace", () => {
    expect(toGeneratedFunctionName("stack.ntm")).toBe("acfs_generated_install_stack_ntm");
    expect(toGeneratedFunctionName("agents.antigravity")).toBe(
      "acfs_generated_install_agents_antigravity",
    );
  });
});

describe("Generated manifest_index.sh content", () => {
  let manifestIndexContent: string;
  let manifest: Manifest;

  beforeAll(() => {
    // Parse the real manifest
    const parseResult = parseManifestFile(MANIFEST_PATH);
    expect(parseResult.success).toBe(true);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }
    manifest = parseResult.data;

    // Read the generated manifest_index.sh
    expect(existsSync(MANIFEST_INDEX_PATH)).toBe(true);
    manifestIndexContent = readFileSync(MANIFEST_INDEX_PATH, "utf-8");
  });

  test("manifest_index.sh exists and is non-empty", () => {
    expect(manifestIndexContent.length).toBeGreaterThan(0);
  });

  test("contains auto-generated header", () => {
    expect(manifestIndexContent).toContain("AUTO-GENERATED FROM acfs.manifest.yaml");
    expect(manifestIndexContent).toContain("DO NOT EDIT");
  });

  test("contains ACFS_MANIFEST_SHA256", () => {
    expect(manifestIndexContent).toContain("ACFS_MANIFEST_SHA256=");
    // SHA256 is 64 hex characters
    const sha256Match = manifestIndexContent.match(/ACFS_MANIFEST_SHA256="([a-f0-9]{64})"/);
    expect(sha256Match).not.toBeNull();
  });

  test("installed commands round-trip exactly through the sourced generated index", () => {
    const modules = manifest.modules.filter((module) => module.installed_check?.command);
    const result = spawnSync("bash", ["-euo", "pipefail", "-s", "--", ...modules.map((module) => module.id)], {
      encoding: "utf8",
      input: manifestIndexContent + '\nfor id in "$@"; do printf "%s\\0" "${ACFS_MODULE_INSTALLED_CHECK[$id]}"; done\n',
    });
    expect(result.status, result.stderr).toBe(0);
    expect(result.stderr).toBe("");
    // Grok's child shell must receive the exact canonical ownership helpers,
    // followed by its unchanged authored command. Other modules still require
    // an exact raw-command round trip; do not normalize shell source here.
    const securitySource = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/security.sh"), "utf8");
    const grokHelperBlocks = [...securitySource.matchAll(
      /^# BEGIN ACFS GROK COMMAND HELPERS\n([\s\S]*?)\n# END ACFS GROK COMMAND HELPERS$/gm,
    )];
    expect(grokHelperBlocks).toHaveLength(1);
    const grokPrelude = "# Shared Grok command ownership checks from security.sh.\n"
      + grokHelperBlocks[0]![1]! + "\n\n";
    const expectedCommands = modules.map((module) => {
      const authoredCommand = module.installed_check!.command;
      return (module.id === "agents.grok" ? grokPrelude + authoredCommand : authoredCommand) + "\0";
    });
    expect(result.stdout).toBe(expectedCommands.join(""));
    for (const command of result.stdout.split("\0").slice(0, -1)) {
      const syntax = spawnSync("bash", ["-n"], { input: command, encoding: "utf8" });
      expect(syntax.status, syntax.stderr).toBe(0);
    }
  });

  for (const [label, command, expectedStatus] of [
    ["comment followed by failure", "# This comment must not hide the failed probe\nfalse\n", 1],
    ["loop with newline separators", "for value in first second; do\n  test -n \"$value\" || exit 1\ndone\n", 0],
    ["function body with a failing probe", "probe() {\n  false\n}\nprobe\n", 1],
    ["quoted heredoc and substitutions", "cat <<'LITERAL' >/dev/null\n$HOME `echo unsafe` $(echo unsafe) \\\nLITERAL\ntest \"a'b\" = \"a'b\"\n", 0],
  ] as const) {
    test(`installed-check dispatch preserves ${label}`, () => {
      const fixture = {
        ...manifest,
        modules: [{
          ...manifest.modules[0]!, id: "base.fixture", dependencies: [],
          installed_check: { run_as: "current" as const, command },
        }],
      } satisfies Manifest;
      const generated = generateManifestIndex(fixture, "a".repeat(64));
      const result = spawnSync("bash", ["-euo", "pipefail", "-s", "--",
        resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
        encoding: "utf8",
        env: { PATH: process.env.PATH || "/usr/bin:/bin", HOME: process.env.HOME || "/tmp" },
        input: 'source "$1"\n' + generated + '\nacfs_module_is_installed base.fixture\n',
      });
      expect(result.status, result.stderr).toBe(expectedStatus);
      expect(result.stdout).toBe("");
      expect(result.stderr).toBe("");
    });
  }

  test("live verification metadata preserves required checks and execution context", () => {
    const checks = [
      "# Preserve a comment and newline\ntest \"a'b\" = \"a'b\"",
      "cat <<'LITERAL' >/dev/null\n$HOME `echo unsafe` $(echo unsafe) \\\nLITERAL",
      "false || true # optional until configured",
    ];
    const fixture = {
      ...manifest,
      modules: [{
        ...manifest.modules[0]!, id: "base.fixture", dependencies: [],
        run_as: "current" as const, verify: checks,
      }],
    } satisfies Manifest;
    const generated = generateManifestIndex(fixture, "a".repeat(64));
    const result = spawnSync("bash", ["-euo", "pipefail", "-s"], {
      encoding: "utf8",
      input: generated + '\nprintf "%s\\0" "${ACFS_MODULE_VERIFY_COUNT[base.fixture]}" "${ACFS_MODULE_VERIFY_RUN_AS[base.fixture]}" "${ACFS_MODULE_VERIFY_COMMAND[base.fixture.0]}" "${ACFS_MODULE_VERIFY_COMMAND[base.fixture.1]}"\n',
    });
    expect(result.status, result.stderr).toBe(0);
    expect(result.stdout).toBe(["2", "current", checks[0], checks[1], ""].join("\0"));
  });

  for (const [label, checks, expectedStatus] of [
    ["failed dependency after successful presence check", ["false\ntrue", "true"], 1],
    ["healthy required checks and tolerated optional failure", ["true", "false || true"], 0],
    ["generated helper inside a child shell", ['test -n "$(acfs_generated_resolve_current_user)"'], 0],
  ] as const) {
    test(`module skip requires verification: ${label}`, () => {
      const fixture = {
        ...manifest,
        modules: [{
          ...manifest.modules[0]!, id: "base.fixture", dependencies: [],
          run_as: "current" as const,
          installed_check: { run_as: "current" as const, command: "true" },
          verify: [...checks],
        }],
      } satisfies Manifest;
      const result = spawnSync("bash", ["-euo", "pipefail", "-s", "--",
        resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
        encoding: "utf8",
        env: { PATH: process.env.PATH || "/usr/bin:/bin", HOME: process.env.HOME || "/tmp" },
        input: 'source "$1"\n' + generateManifestIndex(fixture, "a".repeat(64)) +
          '\nacfs_should_skip_module base.fixture\n',
      });
      expect(result.status, result.stderr).toBe(expectedStatus);
      expect(result.stdout).toBe("");
      expect(result.stderr).toBe("");
    });
  }

  test("CLI verification covers the required package bundle", () => {
    const cli = manifest.modules.find((module) => module.id === "cli.modern")!;
    const checks = cli.verify.filter((command) => !isOptionalVerifyCommand(command));
    for (const command of ["rg --version", "tmux -V", "fzf --version", "direnv version", "jq --version",
      "gh --version", "git-lfs version", "rsync --version", "strace --version",
      "command -v lsof", "command -v dig", "command -v nc", "command -v zstd", "command -v minisign"]) {
      expect(checks).toContain(command);
    }
  });

  test("contains ACFS_MODULES_IN_ORDER array", () => {
    expect(manifestIndexContent).toContain("ACFS_MODULES_IN_ORDER=(");
  });

  test("all modules are in ACFS_MODULES_IN_ORDER", () => {
    for (const module of manifest.modules) {
      expect(manifestIndexContent).toContain(`"${module.id}"`);
    }
  });

  test("ACFS_MODULE_VERIFIED_INSTALLER_TOOL maps exactly the verified-installer modules (#389)", () => {
    const mapMatch = manifestIndexContent.match(
      /declare -gA ACFS_MODULE_VERIFIED_INSTALLER_TOOL=\(\s*([\s\S]*?)\s*\)/,
    );
    expect(mapMatch).not.toBeNull();
    const entries = new Map<string, string>();
    for (const line of mapMatch![1].split("\n")) {
      const entry = line.trim().match(/^\['([^']+)'\]="([^"]*)"$/);
      if (entry) entries.set(entry[1], entry[2]);
    }
    const expected = manifest.modules.filter((m) => m.verified_installer?.tool);
    expect(entries.size).toBe(expected.length);
    for (const module of expected) {
      expect(entries.get(module.id)).toBe(module.verified_installer!.tool);
    }
    // install.sh's legacy stack phase resolves tool keys back to module ids,
    // so a tool key must identify one module.
    const tools = [...entries.values()];
    expect(new Set(tools).size).toBe(tools.length);
    expect(entries.get("stack.power_failure_resumer")).toBe("pfr");
  });

  test("modules are in dependency-respecting order", () => {
    // Extract the order from the file
    const orderMatch = manifestIndexContent.match(/ACFS_MODULES_IN_ORDER=\(\s*([\s\S]*?)\s*\)/);
    expect(orderMatch).not.toBeNull();

    const orderContent = orderMatch![1];
    const moduleIds = orderContent
      .split("\n")
      .map((line) => line.trim())
      .filter((line) => line.startsWith('"') && line.endsWith('"'))
      .map((line) => line.slice(1, -1));

    // Verify each module appears after its dependencies
    const moduleIndex = new Map(moduleIds.map((id, idx) => [id, idx]));

    for (const module of manifest.modules) {
      if (module.dependencies) {
        const moduleIdx = moduleIndex.get(module.id);
        expect(moduleIdx).toBeDefined();

        for (const dep of module.dependencies) {
          const depIdx = moduleIndex.get(dep);
          expect(depIdx).toBeDefined();
          expect(depIdx!).toBeLessThan(moduleIdx!);
        }
      }
    }
  });

  test("contains ACFS_MODULE_PHASE associative array", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_PHASE=(");
  });

  test("all modules have phase entries", () => {
    for (const module of manifest.modules) {
      const expectedPhase = module.phase ?? 1;
      // Generator emits associative-array keys as `[module.id]` (unquoted, safe for our IDs).
      expect(manifestIndexContent).toContain(`['${module.id}']="${expectedPhase}"`);
    }
  });

  test("contains ACFS_MODULE_DEPS associative array", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_DEPS=(");
  });

  test("publishes the canonical category order for shell consumers", () => {
    expect(manifestIndexContent).toContain("ACFS_CATEGORIES_IN_ORDER=(");
    for (const category of MODULE_CATEGORIES) {
      expect(manifestIndexContent).toContain(`  "${category}"`);
    }
  });

  test("dependencies are correctly formatted", () => {
    for (const module of manifest.modules) {
      const dependencies = [...(module.dependencies ?? [])];
      // Install or verify as the target user needs the account first (#461).
      if (
        (module.run_as === "target_user" ||
          (module.verify_run_as ?? module.run_as) === "target_user") &&
        module.id !== "users.ubuntu" &&
        !dependencies.includes("users.ubuntu")
      ) {
        dependencies.push("users.ubuntu");
      }
      const deps = dependencies.join(",");
      // Generator emits associative-array keys as `[module.id]` (unquoted, safe for our IDs).
      expect(manifestIndexContent).toContain(`['${module.id}']="${deps}"`);
    }
  });

  test("contains ACFS_MODULE_FUNC associative array", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_FUNC=(");
  });

  test("function names follow the isolated convention", () => {
    for (const module of manifest.modules) {
      const expectedFunc = toGeneratedFunctionName(module.id);
      if (module.generated === false) {
        expect(manifestIndexContent).not.toContain(`['${module.id}']="${expectedFunc}"`);
      } else {
        expect(manifestIndexContent).toContain(`['${module.id}']="${expectedFunc}"`);
      }
    }
    expect(manifestIndexContent).not.toMatch(/="install_[a-z]/);
  });

  test("records generated versus orchestration-owned modules explicitly", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_GENERATED=(");
    for (const module of manifest.modules) {
      expect(manifestIndexContent).toContain(
        `['${module.id}']="${module.generated === false ? "0" : "1"}"`,
      );
    }
  });

  test("contains ACFS_MODULE_CATEGORY associative array", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_CATEGORY=(");
  });

  test("categories are correctly derived from module IDs", () => {
    for (const module of manifest.modules) {
      const category = module.category ?? getModuleCategory(module.id);
      // Generator emits associative-array keys as `[module.id]` (unquoted, safe for our IDs).
      expect(manifestIndexContent).toContain(`['${module.id}']="${category}"`);
    }
  });

  test("contains ACFS_MODULE_TAGS associative array", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_TAGS=(");
  });

  test("contains ACFS_MODULE_DEFAULT associative array", () => {
    expect(manifestIndexContent).toContain("declare -gA ACFS_MODULE_DEFAULT=(");
  });

  test("default values match manifest", () => {
    for (const module of manifest.modules) {
      const expectedDefault = module.enabled_by_default ? "1" : "0";
      // Generator emits associative-array keys as `[module.id]` (unquoted, safe for our IDs).
      expect(manifestIndexContent).toContain(`['${module.id}']="${expectedDefault}"`);
    }
  });

  test("contains ACFS_MANIFEST_INDEX_LOADED flag", () => {
    expect(manifestIndexContent).toContain("ACFS_MANIFEST_INDEX_LOADED=true");
  });
});

describe("Generated category scripts exist", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (parseResult.success && parseResult.data) {
      manifest = parseResult.data;
    }
  });

  test("category install scripts exist for each category", () => {
    const categories = getCategories(manifest);

    for (const category of categories) {
      const categoryPath = resolve(GENERATED_DIR, `install_${category}.sh`);
      expect(existsSync(categoryPath)).toBe(true);
    }
  });

  test("doctor_checks.sh exists", () => {
    const doctorPath = resolve(GENERATED_DIR, "doctor_checks.sh");
    expect(existsSync(doctorPath)).toBe(true);
  });

  test("install_all.sh exists", () => {
    const installAllPath = resolve(GENERATED_DIR, "install_all.sh");
    expect(existsSync(installAllPath)).toBe(true);
  });

  test("generated installers honor manifest module selection", () => {
    const agentsPath = resolve(GENERATED_DIR, "install_agents.sh");
    const content = readFileSync(agentsPath, "utf-8");

    expect(content).toContain("acfs_generated_ensure_selection()");
    expect(content).toContain('source "$manifest_index"');
    expect(content).toContain("acfs_generated_ensure_selection || return 1");
    expect(content).toContain('if ! should_run_module "${module_id}"; then');
    expect(content).toContain('log_info "Skipping agents.gemini (not selected)"');
  });
});

describe("Generated verified installer args", () => {
  test("Antigravity installs into the configured bin directory and keeps argument neighbors literal", () => {
    const parsed = parseManifestFile(MANIFEST_PATH);
    if (!parsed.success || !parsed.data) throw new Error("Unable to parse Antigravity manifest");
    const manifest = parsed.data;
    const extractCommand = (content: string) => {
      const start = content.indexOf("acfs_generated_install_agents_antigravity() {\n");
      const end = content.indexOf("\n}\n", start);
      expect(start).toBeGreaterThanOrEqual(0);
      expect(end).toBeGreaterThan(start);
      const match = content.slice(start, end).match(/elif (run_as_target_runner [^\n]+); then/);
      if (!match) throw new Error("Antigravity verified invocation not found");
      return match[1];
    };
    const renderedCommand = (argument?: string) => {
      const fixtureManifest = structuredClone(manifest);
      const module = fixtureManifest.modules.find((entry) => entry.id === "agents.antigravity");
      if (!module?.verified_installer) throw new Error("Antigravity installer missing");
      if (argument !== undefined) module.verified_installer.args = ["--dir", argument];
      return extractCommand(generateCategoryScript(fixtureManifest, "agents"));
    };
    const legacy = readFileSync(resolve(PROJECT_ROOT, "install.sh"), "utf8").match(
      /if ! (try_step_optional "Installing Antigravity CLI" acfs_run_verified_upstream_script_as_target [^\n]+); then/,
    );
    if (!legacy) throw new Error("Legacy Antigravity verified invocation not found");
    const commands = [
      ["rendered", renderedCommand()],
      ["committed", extractCommand(readFileSync(resolve(GENERATED_DIR, "install_agents.sh"), "utf8"))],
      ["legacy", legacy[1]],
    ];
    const cases: Array<{
      name: string; command: string; custom: boolean; suffix?: string; literal?: string;
    }> = [];
    for (const [name, command] of commands) {
      cases.push({ name: name + " custom", command, custom: true });
      cases.push({ name: name + " default", command, custom: false });
    }
    const neighbor = '$(touch "$INJECTION_SENTINEL")';
    const unsupportedFallback = '${ACFS_BIN_DIR:-$(touch "$INJECTION_SENTINEL")}';
    cases.push({
      name: "literal neighbor", custom: true, suffix: neighbor,
      command: renderedCommand("${ACFS_BIN_DIR:-$TARGET_HOME/.local/bin}" + neighbor),
    });
    cases.push({
      name: "literal unsupported fallback", custom: false, literal: unsupportedFallback,
      command: renderedCommand(unsupportedFallback),
    });

    for (const scenario of cases) {
      const root = mkdtempSync(resolve(tmpdir(), "acfs-agy-bin-"));
      const targetHome = resolve(root, "target home");
      const callerHome = resolve(root, "caller home");
      const customBin = resolve(targetHome, "custom bin");
      mkdirSync(targetHome);
      mkdirSync(callerHome);
      const installer = resolve(root, "installer.sh");
      const destinationFile = resolve(root, "destination");
      const sentinel = resolve(root, "unexpected-evaluation");
      writeFileSync(installer, [
        "#!/bin/bash", "set -euo pipefail",
        'destination="$HOME/.local/bin"',
        "if (( $# > 0 )); then",
        '  [[ $# == 2 && "$1" == --dir ]] || exit 92',
        '  destination="$2"',
        "fi",
        'mkdir -p -- "$destination"',
        'printf "%s\\n" "Antigravity fixture" > "$destination/agy"',
        'printf "%s\\n" "$destination" > "$TEST_DESTINATION"',
      ].join("\n") + "\n");
      const env: Record<string, string | undefined> = {
        ...process.env, HOME: callerHome, TARGET_HOME: targetHome,
        TEST_INSTALLER: installer, TEST_DESTINATION: destinationFile,
        INJECTION_SENTINEL: sentinel,
      };
      if (scenario.custom) env.ACFS_BIN_DIR = customBin;
      else delete env.ACFS_BIN_DIR;
      const harness = [
        "set -euo pipefail",
        'verified_installer_file="$TEST_INSTALLER"',
        'run_as_target_runner() { HOME="$TARGET_HOME" "$@"; }',
        'acfs_run_verified_upstream_script_as_target() {',
        '  [[ "$1" == antigravity && "$2" == bash ]] || return 91',
        "  shift 2",
        '  HOME="$TARGET_HOME" /bin/bash "$verified_installer_file" "$@"',
        "}",
        'try_step_optional() { shift; "$@"; }',
        scenario.command,
      ].join("\n");
      const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", harness], {
        cwd: root, env, encoding: "utf8", timeout: 5000,
      });
      expect(result.status, scenario.name + ": " + result.stderr).toBe(0);
      const expected = scenario.literal
        ?? ((scenario.custom ? customBin : resolve(targetHome, ".local/bin")) + (scenario.suffix ?? ""));
      expect(readFileSync(destinationFile, "utf8"), scenario.name).toBe(expected + "\n");
      expect(existsSync(resolve(root, expected, "agy")), scenario.name).toBe(true);
      expect(existsSync(resolve(callerHome, ".local/bin/agy")), scenario.name).toBe(false);
      if (scenario.custom) expect(existsSync(resolve(targetHome, ".local/bin/agy")), scenario.name).toBe(false);
      expect(existsSync(sentinel), scenario.name).toBe(false);
    }
  });

  test("legacy verified-installer calls have matching manifest producers", () => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    expect(parseResult.success).toBe(true);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }

    const installContent = readFileSync(resolve(PROJECT_ROOT, "install.sh"), "utf-8");
    const legacyCalls = Array.from(
      installContent.matchAll(
        /\bacfs_run_verified_upstream_script_as_target(?:_with_env)?\s+"([a-z][a-z0-9_]*)"\s+"(bash|sh)"/g,
      ),
      (match) => ({ tool: match[1], runner: match[2] }),
    );
    const producers = new Map(
      parseResult.data.modules.flatMap((module) =>
        module.verified_installer
          ? [[module.verified_installer.tool, module.verified_installer.runner] as const]
          : [],
      ),
    );

    expect(legacyCalls.length).toBeGreaterThan(0);
    expect(
      Array.from(new Set(legacyCalls.map(({ tool }) => tool))).filter(
        (tool) => !producers.has(tool),
      ),
    ).toEqual([]);
    for (const { tool, runner } of legacyCalls) {
      expect(producers.get(tool)).toBe(runner);
    }

    const stackLibrary = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/stack.sh"), "utf-8");
    const slbStart = stackLibrary.indexOf("install_slb() {");
    const slbEnd = stackLibrary.indexOf("\n}", slbStart);
    const slbInstaller = stackLibrary.slice(slbStart, slbEnd);

    expect(slbStart).toBeGreaterThanOrEqual(0);
    expect(slbEnd).toBeGreaterThan(slbStart);
    expect(slbInstaller).toContain('_stack_run_verified_installer "$tool"');
    expect(slbInstaller).not.toContain("git clone");
  });

  test("generated verified installers never stream verification output into an interpreter", () => {
    for (const filename of [
      "install_shell.sh",
      "install_lang.sh",
      "install_tools.sh",
      "install_agents.sh",
      "install_stack.sh",
    ]) {
      const generatedPath = resolve(GENERATED_DIR, filename);
      expect(existsSync(generatedPath)).toBe(true);
      const generatedContent = readFileSync(generatedPath, "utf-8");

      expect(generatedContent).not.toMatch(/verify_checksum[^\n]*\|/);
    }

    const agentsContent = readFileSync(resolve(GENERATED_DIR, "install_agents.sh"), "utf-8");
    expect(agentsContent).toContain(
      'fetch_and_run_with_runner bash "$nvm_url" "$nvm_sha256" "nvm"',
    );
    expect(agentsContent).toContain(
      'fetch_and_run_with_runner bash "$patch_url" "$patch_sha256" "gemini_patch"',
    );
  });

  test("generated scripts detect the target user instead of hardcoding ubuntu", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain('_ACFS_DETECTED_USER="${SUDO_USER:-}"');
    expect(stackContent).toContain(
      '_ACFS_DETECTED_USER="$(acfs_generated_resolve_current_user 2>/dev/null || true)"',
    );
    expect(stackContent).not.toContain('_ACFS_DETECTED_USER="${SUDO_USER:-$(whoami)}"');
    expect(stackContent).not.toContain('TARGET_USER="${TARGET_USER:-ubuntu}"');
  });

  test("verified-installer guards do not depend on external grep", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    const agentsPath = resolve(GENERATED_DIR, "install_agents.sh");
    expect(existsSync(stackPath)).toBe(true);
    expect(existsSync(agentsPath)).toBe(true);
    const generatedContent = [
      readFileSync(stackPath, "utf-8"),
      readFileSync(agentsPath, "utf-8"),
    ].join("\n");

    expect(generatedContent).toContain(
      'known_installers_decl="$(declare -p KNOWN_INSTALLERS 2>/dev/null || true)"',
    );
    expect(generatedContent).toContain('if [[ "$known_installers_decl" == declare\\ -A* ]]; then');
    expect(generatedContent).not.toContain(
      "declare -p KNOWN_INSTALLERS 2>/dev/null | grep -q 'declare -A'",
    );
  });

  test("generated direct-exec headers resolve TARGET_HOME via helpers and fail closed", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain("if declare -f _acfs_resolve_target_home >/dev/null 2>&1; then");
    expect(stackContent).toContain(
      'TARGET_HOME="$(_acfs_resolve_target_home "${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"',
    );
    expect(stackContent).toContain(
      "log_error \"Invalid TARGET_HOME for '${TARGET_USER}': ${TARGET_HOME:-<empty>} (must be an absolute path and cannot be '/')\"",
    );
    expect(stackContent).not.toContain('TARGET_HOME="/home/${TARGET_USER}"');
    expect(stackContent).not.toContain('TARGET_HOME="/home/${TARGET_USER:-ubuntu}"');
    expect(stackContent).toContain("printf '%s\\n'");
    expect(stackContent).not.toContain("printf '%s\n'");
  });

  test("stack.mcp_agent_mail dest uses TARGET_HOME directly without caller HOME fallback", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    // Regression guard: the outer shell expands verified-installer args before
    // run_as_target_runner switches users, so any HOME fallback here can route
    // the install into the caller home instead of TARGET_HOME.
    expect(stackContent).not.toContain("${TARGET_HOME:-${HOME:-/home/${TARGET_USER:-ubuntu}}}");
    expect(stackContent).not.toContain("${HOME:-/home/${TARGET_USER:-ubuntu}}");
    expect(stackContent).toContain('"$TARGET_HOME"');
    expect(stackContent).toContain("'/mcp_agent_mail'");
    expect(stackContent).toContain("'AM_INSTALL_SKIP_MCP_SETUP=1'");
    expect(stackContent).toContain("'AM_INSTALL_SKIP_REMOTE_HTTP_READINESS=1'");
  });

  test("stack.mcp_agent_mail writes an explicit managed no-auth service instead of tmux", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain('cat > "$unit_file" <<UNIT_EOF');
    expect(stackContent).toContain("systemd_unit_path_escape() {");
    expect(stackContent).toContain('value="${value//%/%%}"');
    expect(stackContent).toContain('value="${value//\\$/\\$\\$}"');
    expect(stackContent).toContain("WorkingDirectory=$storage_root_unit");
    expect(stackContent).toContain("Environment=$storage_root_env");
    expect(stackContent).toContain("Environment=$database_url_env");
    expect(stackContent).toContain(
      "ExecStart=${am_bin_exec} serve-http --no-tui --host 127.0.0.1 --port 8765 --path ${am_mcp_path_exec}",
    );
    expect(stackContent).not.toContain("Environment=STORAGE_ROOT=$storage_root");
    expect(stackContent).not.toContain("ExecStartPre=${am_bin_exec} migrate");
    expect(stackContent).not.toContain("ExecStart=$am_bin serve-http");
    expect(stackContent).toContain("systemctl --user enable agent-mail.service");
    expect(stackContent).toContain("systemctl --user restart agent-mail.service");
    expect(stackContent).toContain(
      "agent_mail_service_curl -fsS --max-time 10 http://127.0.0.1:8765/health/liveness",
    );
    expect(stackContent).toContain("http://127.0.0.1:8765/health/readiness");
    expect(stackContent).toContain("max_wait=240");
    expect(stackContent).not.toContain("am service install >/dev/null");
    expect(stackContent).not.toContain('tmux new-session -d -s "$tmux_session"');
  });

  test("no verified installer can wait for an answer on the terminal", () => {
    // MDWB asked "Proceed with installation?" into a captured file and waited
    // forever when the installer was started from a local copy.
    const calls = readdirSync(GENERATED_DIR)
      .filter((name) => /^install_[a-z]+\.sh$/.test(name))
      .flatMap((name) => readFileSync(resolve(GENERATED_DIR, name), "utf-8").split("\n"))
      .filter((line) => /run_as_target_runner .*"\$verified_installer_file"/.test(line));
    expect(calls.length).toBeGreaterThan(40);
    expect(calls.filter((line) => !line.endsWith(" < /dev/null; then"))).toEqual([]);
  });

  test("stack.ru passes RU_NON_INTERACTIVE via env in generated installer", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain(
      `run_as_target_runner 'env' 'RU_NON_INTERACTIVE=1' 'bash' "$verified_installer_file"`,
    );
    expect(stackContent).not.toContain(
      'verify_checksum "$url" "$expected_sha256" "$tool" | run_as_target_runner \'env\' \'RU_NON_INTERACTIVE=1\'',
    );
    expect(stackContent).toContain('_acfs_remove_temp_files "$verified_installer_file"');
  });

  test("stack.cass prepares and uses a target-owned installer TMPDIR", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain(
      `local verified_installer_tmpdir_template="$TARGET_HOME"'/.cache/acfs/installer-tmp/cass.XXXXXX'`,
    );
    expect(stackContent).not.toContain("installer TMPDIR template contains whitespace");
    expect(stackContent).toContain("elif ! acfs_security_init; then");
    expect(stackContent).toContain(
      `verified_installer_tmpdir="$(acfs_prepare_installer_tmpdir "$TARGET_HOME" 'cass' run_as_target)"`,
    );
    expect(stackContent).not.toContain(
      'run_as_target "$verified_installer_mkdir_bin" -p "$verified_installer_tmpdir_parent"',
    );
    expect(stackContent).toContain(
      '[[ "$verified_installer_tmpdir" != "$verified_installer_tmpdir_prefix"* || -z "$verified_installer_tmpdir_suffix"',
    );
    expect(stackContent).toContain(
      '|| -L "$verified_installer_tmpdir" || -L "$verified_installer_tmpdir_parent" ]]',
    );
    expect(stackContent).toContain(
      `run_as_target_runner 'env' "TMPDIR=$verified_installer_tmpdir" 'bash' "$verified_installer_file" '--easy-mode' '--verify'`,
    );
    expect(stackContent).toContain(
      'verify_checksum "$url" "$expected_sha256" "$tool" > "$verified_installer_file"',
    );
    expect(stackContent).toContain(
      '"$verified_installer_chmod_bin" 0444 "$verified_installer_file"',
    );
  });

  test("agent wrapper/link install heredocs include primary-bin helpers in child shell", () => {
    const agentsPath = resolve(GENERATED_DIR, "install_agents.sh");
    expect(existsSync(agentsPath)).toBe(true);
    const agentsContent = readFileSync(agentsPath, "utf-8");

    const generatedPreludeIndex = agentsContent.indexOf(
      "# Generated helper functions used by this child shell.",
    );
    const preludeIndex = agentsContent.indexOf(
      "# Primary-bin helper functions used by this child shell.",
    );
    const linkIndex = agentsContent.indexOf(
      'acfs_link_primary_bin_command "$claude_candidate" "claude"',
    );
    const installIndex = agentsContent.indexOf(
      'acfs_install_executable_into_primary_bin "$wrapper_tmp" "codex"',
    );

    expect(generatedPreludeIndex).toBeGreaterThanOrEqual(0);
    expect(preludeIndex).toBeGreaterThanOrEqual(0);
    expect(preludeIndex).toBeGreaterThan(generatedPreludeIndex);
    expect(linkIndex).toBeGreaterThan(preludeIndex);
    expect(installIndex).toBeGreaterThan(preludeIndex);
    expect(agentsContent).toContain("acfs_generated_system_binary_path() {");
    expect(agentsContent).toContain("acfs_child_primary_bin_dir() {");
    expect(agentsContent).toContain("acfs_child_primary_bin_tool_path() {");
    expect(agentsContent).toContain(
      'mkdir_bin="$(acfs_child_primary_bin_tool_path mkdir)" || return 1',
    );
    expect(agentsContent).toContain('ln_bin="$(acfs_child_primary_bin_tool_path ln)" || return 1');
    expect(agentsContent).toContain(
      'install_bin="$(acfs_child_primary_bin_tool_path install)" || return 1',
    );
    expect(agentsContent).toContain("Root primary bin command must be an absolute trusted path");
    expect(agentsContent).toContain("ACFS_BIN_DIR is unset and HOME is not a usable absolute path");
    expect(agentsContent).not.toContain("${ACFS_BIN_DIR:-${HOME:-}/.local/bin}");
    expect(agentsContent).not.toContain("acfs_child_run_root_bin_command mkdir -p");
    expect(agentsContent).not.toContain("acfs_child_run_root_bin_command ln -sf");
    expect(agentsContent).not.toContain("acfs_child_run_root_bin_command install -m 0755");
    expect(agentsContent).toContain("acfs_install_executable_into_primary_bin() {");
    expect(agentsContent).toContain("acfs_link_primary_bin_command() {");
  });

  test("stack.meta_skill uses only its verified installer on every architecture", () => {
    // meta_skill v0.2.3 publishes checksummed aarch64 Linux archives and its
    // pinned installer fails closed without one, so ARM64 is not refused
    // up front (the 2026-10-09 arm64 install got ms through install.sh).
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");
    const start = stackContent.indexOf("acfs_generated_install_stack_meta_skill() {");
    expect(start).toBeGreaterThanOrEqual(0);
    const body = stackContent.slice(start, stackContent.indexOf("\n}\n", start));

    expect(body).toContain('KNOWN_INSTALLERS[$tool]');
    expect(body).not.toContain("uname -m");
    expect(body).not.toContain("unsupported architecture");
    expect(stackContent).not.toContain(
      "cargo install --git https://github.com/Dicklesworthstone/meta_skill",
    );
  });

  test("stack.frankensearch selects lite Linux release artifacts", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain("local -a fsfs_installer_args=('--easy-mode')");
    expect(stackContent).toContain('fsfs_target="x86_64-unknown-linux-musl"');
    expect(stackContent).toContain('fsfs_target="aarch64-unknown-linux-musl"');
    expect(stackContent).toContain(
      "https://github.com/Dicklesworthstone/frankensearch/releases/latest",
    );
    expect(stackContent).toContain(
      "https://api.github.com/repos/Dicklesworthstone/frankensearch/releases?per_page=10",
    );
    expect(stackContent).toContain("done < <(acfs_curl --connect-timeout 30 --max-time 60");
    expect(stackContent).toContain(
      'fsfs_candidate="$(acfs_curl --connect-timeout 30 --max-time 60',
    );
    expect(stackContent).toContain('fsfs_checksum="$(acfs_curl --connect-timeout 30 --max-time 60');
    expect(stackContent).not.toContain("done < <(curl -fsSL --connect-timeout 30 --max-time 60");
    expect(stackContent).not.toContain(
      'fsfs_candidate="$(curl -fsSL --connect-timeout 30 --max-time 60',
    );
    expect(stackContent).not.toContain(
      'fsfs_checksum="$(curl -fsSL --connect-timeout 30 --max-time 60',
    );
    expect(stackContent).toContain('for fsfs_version in "${fsfs_candidates[@]}"; do');
    expect(stackContent).toContain("fsfs-lite-${fsfs_version_bare}-${fsfs_target}.tar.xz");
    expect(stackContent).toContain("awk 'NR == 1 { print $1 }'");
    expect(stackContent).toContain('--checksum "${fsfs_checksum,,}"');
    expect(stackContent).toContain(
      "unable to resolve a FrankenSearch lite artifact with a checksum",
    );
    expect(stackContent).toContain(
      'run_as_target_runner \'bash\' "$verified_installer_file" "${fsfs_installer_args[@]}"',
    );
  });

  test("stack.slb uses the checksum-verified installer path", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");
    const slbStart = stackContent.indexOf("acfs_generated_install_stack_slb() {");
    const nextModule = stackContent.indexOf("\nacfs_generated_install_stack_", slbStart + 1);
    const slbContent = stackContent.slice(slbStart, nextModule);

    expect(slbStart).toBeGreaterThanOrEqual(0);
    expect(nextModule).toBeGreaterThan(slbStart);
    expect(slbContent).toContain('local tool="slb"');
    expect(slbContent).toContain('verify_checksum "$url" "$expected_sha256" "$tool"');
    expect(slbContent).toContain(
      `run_as_target_runner 'env' 'INSTALL_DIR='"$TARGET_HOME"'/.local/bin' 'bash' "$verified_installer_file"`,
    );
    expect(slbContent).not.toContain("git clone");
    expect(slbContent).not.toContain("SLB_TMP");
  });

  test("stack.pcr emits a pre-install Claude check before the verified installer", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    const precheckIndex = stackContent.indexOf(
      'log_warn "stack.pcr: Skipping PCR - Claude Code not found"',
    );
    const installerIndex = stackContent.indexOf('local tool="pcr"');

    expect(precheckIndex).toBeGreaterThanOrEqual(0);
    expect(stackContent).toContain("command -v claude >/dev/null 2>&1");
    expect(installerIndex).toBeGreaterThan(precheckIndex);
  });

  test("stack hook verification parses Claude settings hook commands instead of grepping raw text", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).toContain("claude_settings_has_command_hook() {");
    expect(stackContent).toContain("dcg install --force");
    expect(stackContent).toContain("dcg_command_pattern='(^|[[:space:]/])dcg([[:space:]]|$)'");
    expect(stackContent).toContain(
      "pcr_command_pattern='(^|[[:space:]/])claude-post-compact-reminder([[:space:]]|$)'",
    );
    expect(stackContent).not.toContain('grep -q "dcg" "$settings"');
    expect(stackContent).not.toContain('grep -q "dcg" "$alt_settings"');
    expect(stackContent).not.toContain('grep -q "claude-post-compact-reminder" "$settings"');
    expect(stackContent).not.toContain('grep -q "claude-post-compact-reminder" "$alt_settings"');
  });

  test("multi-line install summaries skip comment-only lines", () => {
    const stackPath = resolve(GENERATED_DIR, "install_stack.sh");
    expect(existsSync(stackPath)).toBe(true);
    const stackContent = readFileSync(stackPath, "utf-8");

    expect(stackContent).not.toContain(
      "install command failed: # Wait for the managed Agent Mail service to become healthy.",
    );
    expect(stackContent).toContain(
      "stack.mcp_agent_mail: install command failed: for candidate in /usr/bin/curl /bin/curl ",
    );
  });

  test("multi-line install summaries skip leading helper function bodies", () => {
    const shellPath = resolve(GENERATED_DIR, "install_shell.sh");
    expect(existsSync(shellPath)).toBe(true);
    const shellContent = readFileSync(shellPath, "utf-8");

    expect(shellContent).not.toContain("dry-run: install: profile_path_has_fragment() {");
    expect(shellContent).not.toContain("install command failed: profile_path_has_fragment() {");
    expect(shellContent).toContain("dry-run: install: if [[ ! -f ~/.profile ]]; then");
    expect(shellContent).toContain("install command failed: if [[ ! -f ~/.profile ]]; then");
    expect(shellContent).toContain("dry-run: install: if [[ ! -f ~/.zprofile ]]; then");
    expect(shellContent).toContain("install command failed: if [[ ! -f ~/.zprofile ]]; then");
    expect(shellContent).not.toContain("dry-run: install: exit 1 (target_user)");
    expect(shellContent).not.toContain("shell.omz: install command failed: exit 1");
    // The ~/.zshrc block sources state.sh before it defines its helper.
    expect(shellContent).not.toContain("dry-run: install: acfs_zshrc_is_managed_loader() {");
    expect(shellContent).not.toContain("install command failed: acfs_zshrc_is_managed_loader() {");
    expect(shellContent).toContain(
      'dry-run: install: source \\"\\${ACFS_LIB_DIR:-\\$acfs_root/scripts/lib}/state.sh\\" --selection-only',
    );
    expect(shellContent).toContain(
      'shell.omz: install command failed: source \\"\\${ACFS_LIB_DIR:-\\$acfs_root/scripts/lib}/state.sh\\" --selection-only',
    );
  });

  test("network modules emit post-install messages into generated installers", () => {
    const networkPath = resolve(GENERATED_DIR, "install_network.sh");
    expect(existsSync(networkPath)).toBe(true);
    const networkContent = readFileSync(networkPath, "utf-8");

    expect(networkContent).toContain(
      'log_info "Tailscale installed! To connect your VPS to your Tailscale network:"',
    );
    expect(networkContent).toContain(
      'log_info "SSH keepalive configured! Your connections will now survive VPN/NAT timeouts."',
    );
  });

  test("workspace agents alias checks require active alias lines", () => {
    const acfsPath = resolve(GENERATED_DIR, "install_acfs.sh");
    expect(existsSync(acfsPath)).toBe(true);
    const acfsContent = readFileSync(acfsPath, "utf-8");

    expect(acfsContent).toContain("acfs_has_active_agents_alias() {");
    expect(acfsContent).not.toContain('grep -q "alias agents=" ~/.zshrc.local');
    expect(acfsContent).toContain(
      "dry-run: install: if ! acfs_has_active_agents_alias ~/.zshrc.local; then",
    );
    expect(acfsContent).toContain(
      "dry-run: verify: acfs_has_active_agents_alias ~/.zshrc.local || acfs_has_active_agents_alias ~/.zshrc",
    );
  });
});

describe("Base system prerequisites", () => {
  const parsed = parseManifestFile(MANIFEST_PATH);
  if (!parsed.success || !parsed.data) throw new Error("Unable to parse base dependency manifest");
  const base = parsed.data.modules.find((module) => module.id === "base.system")!;

  function runCheck(command: string, missingParser: boolean, missingPrivilegeTool = "") {
    // Exercise the exact predicates with isolated Python, modeling a bare
    // Python 3.10 host. Privilege tools expose only their harmless version
    // probes, independently of whether this test machine has sudo installed.
    const unavailableImports = [
      "import builtins, importlib.util",
      "real_import = builtins.__import__",
      "real_spec = importlib.util.find_spec",
      "def unavailable_import(name, *args, **kwargs):",
      "    if name == 'tomli': raise ModuleNotFoundError('fixture: parser unavailable')",
      "    return real_import(name, *args, **kwargs)",
      "builtins.__import__ = unavailable_import",
      "importlib.util.find_spec = lambda name, *a, **k: None if name == 'tomllib' else real_spec(name, *a, **k)",
    ].join("\n");
    const interpreter = String.raw`
function /usr/bin/python3 {
    if [[ "$FIXTURE_MISSING_PARSER" == true && $# == 3 && "$1" == -I && "$2" == -c ]]; then
        command /usr/bin/python3 -I -c "$FIXTURE_IMPORT_FILTER"$'\n'"$3"
    else
        command /usr/bin/python3 "$@"
    fi
}
function /usr/bin/sudo {
    [[ "$*" == --version && "$FIXTURE_MISSING_PRIVILEGE_TOOL" != sudo ]]
}
function /usr/sbin/visudo {
    [[ "$*" == --version && "$FIXTURE_MISSING_PRIVILEGE_TOOL" != visudo ]]
}
`;
    return spawnSync("/bin/bash", ["--noprofile", "--norc", "-euo", "pipefail", "-c", interpreter + command], {
      encoding: "utf8",
      timeout: 10000,
      env: { ...process.env, FIXTURE_MISSING_PARSER: String(missingParser),
        FIXTURE_IMPORT_FILTER: unavailableImports,
        FIXTURE_MISSING_PRIVILEGE_TOOL: missingPrivilegeTool },
    });
  }

  test("installed_check refuses Python without a usable system TOML parser", () => {
    const check = base.installed_check!.command;
    const available = runCheck(check, false);
    expect(available.status).toBe(0);
    const absent = runCheck(check, true);
    expect(absent.status).not.toBe(0);
  });

  test("required verification rejects missing TOML even after package success", () => {
    const check = base.verify.find((command) => command.includes("tomllib"));
    expect(check).toBeDefined();
    if (!check) throw new Error("The base module must verify isolated system TOML parsing");
    expect(runCheck(check, false).status).toBe(0);
    expect(runCheck(check, true).status).not.toBe(0);
  });

  test("installed_check refuses missing sudo or its policy validator", () => {
    const check = base.installed_check!.command;
    expect(runCheck(check, false).status).toBe(0);
    for (const tool of ["sudo", "visudo"]) {
      expect(runCheck(check, false, tool).status).not.toBe(0);
    }
  });

  test("required verification checks both privilege executables after package success", () => {
    for (const tool of ["sudo", "visudo"]) {
      const executable = tool === "sudo" ? "/usr/bin/sudo" : "/usr/sbin/visudo";
      const check = base.verify.find((command) => command.startsWith(executable));
      expect(check).toBeDefined();
      if (!check) throw new Error(`The base module must verify ${executable}`);
      expect(runCheck(check, false).status).toBe(0);
      expect(runCheck(check, false, tool).status).not.toBe(0);
    }
  });

  test("the generated base installer invokes parser repair after installing Python", () => {
    const generated = generateCategoryScript(parsed.data!, "base");
    const packageAt = generated.indexOf("\napt-get -o DPkg::Lock::Timeout=600 install -y ");
    const repairAt = generated.indexOf("\nacfs_ensure_system_toml_parser\n");
    expect(packageAt).toBeGreaterThan(0);
    expect(repairAt).toBeGreaterThan(packageAt);
    expect(generated.slice(packageAt, repairAt)).toContain("python3");
    expect(generated.slice(packageAt, repairAt)).toContain(
      'source "${ACFS_LIB_DIR:?}/install_helpers.sh"',
    );
  });
});

describe("Generated filesystem script hardening", () => {
  let filesystemContent: string;

  beforeAll(() => {
    const filesystemPath = resolve(GENERATED_DIR, "install_filesystem.sh");
    expect(existsSync(filesystemPath)).toBe(true);
    filesystemContent = readFileSync(filesystemPath, "utf-8");
  });

  test("fails closed when TARGET_HOME cannot be resolved instead of guessing /home/$TARGET_USER", () => {
    expect(filesystemContent).not.toContain('target_home="/home/${TARGET_USER:-ubuntu}"');
    expect(filesystemContent).toContain(
      "ERROR: Unable to resolve TARGET_HOME for '${TARGET_USER:-ubuntu}'; export TARGET_HOME explicitly",
    );
  });

  test("prefers trusted passwd home and rejects inherited TARGET_HOME fallback", () => {
    const trustedHomeIndex = filesystemContent.indexOf(
      'target_home="$(acfs_generated_passwd_home_from_entry "$_acfs_passwd_entry" 2>/dev/null || true)"',
    );

    expect(filesystemContent).toContain('target_home=""');
    expect(filesystemContent).toContain('explicit_target_home="${TARGET_HOME:-}"');
    expect(filesystemContent).not.toContain(
      'if [[ -z "$target_home" && -n "$explicit_target_home" ]]; then',
    );
    expect(filesystemContent).not.toContain('target_home="$explicit_target_home"');
    expect(filesystemContent).not.toContain(
      'target_home="${TARGET_HOME:-}"\nif [[ -z "$target_home" ]]; then',
    );
    expect(filesystemContent).not.toContain('target_home="${TARGET_HOME%/}"');
    expect(trustedHomeIndex).toBeGreaterThanOrEqual(0);
  });

  test("direct generated installers repair TARGET_HOME without inherited fallback", () => {
    const resolvedHomeIndex = filesystemContent.indexOf(
      '_ACFS_RESOLVED_TARGET_HOME="$(_acfs_resolve_target_home "${TARGET_USER}" "$_ACFS_EXPLICIT_TARGET_HOME" || true)"',
    );

    expect(filesystemContent).toContain('_ACFS_EXPLICIT_TARGET_HOME="${TARGET_HOME:-}"');
    expect(filesystemContent).toContain('_ACFS_RESOLVED_TARGET_HOME=""');
    expect(filesystemContent).toContain('if [[ -n "$_ACFS_RESOLVED_TARGET_HOME" ]]; then');
    expect(filesystemContent).toContain('TARGET_HOME="${_ACFS_RESOLVED_TARGET_HOME%/}"');
    expect(filesystemContent).not.toMatch(
      /^\s*elif \[\[ -n "\$_ACFS_EXPLICIT_TARGET_HOME" \]\]; then$/m,
    );
    expect(filesystemContent).not.toMatch(/^\s*TARGET_HOME="\$_ACFS_EXPLICIT_TARGET_HOME"$/m);
    expect(filesystemContent).not.toMatch(/^\s*TARGET_HOME="\$\{TARGET_HOME%\/}"$/m);
    expect(resolvedHomeIndex).toBeGreaterThanOrEqual(0);
  });

  test("does not recursively chown /data (avoid over-broad ownership changes)", () => {
    // The shared publisher writes the guide as its target identity. Neither
    // docs nor the workspace requires a recursive chown after publication.
    expect(filesystemContent).toContain(
      'acfs_install_workspace_template "$target_home" /data/projects',
    );
    expect(filesystemContent).not.toMatch(/chown\s+-R[^\n]*\s\/data\b/);
  });

  test("refuses symlinked /data paths (hardening against symlink tricks)", () => {
    expect(filesystemContent).toContain("Refusing to use symlinked path");
    expect(filesystemContent).toContain("for p in /data /data/projects /data/cache; do");
    expect(filesystemContent).toContain('if [[ -e "$p" && -L "$p" ]]; then');
  });

  test("uses no-dereference recursive chown for the ACFS dir", () => {
    expect(filesystemContent).toContain("chown -hR");
  });

  test("generated helper functions are in scope for child-shell heredocs", () => {
    expect(filesystemContent).toContain("# Generated helper functions used by this child shell.");
    expect(filesystemContent).toContain("acfs_generated_system_binary_path() {");
    expect(filesystemContent).toContain("*[!A-Za-z0-9._+-]*)");
    expect(filesystemContent).toContain(
      '_acfs_passwd_entry="$(acfs_generated_getent_passwd_entry "${TARGET_USER:-ubuntu}" 2>/dev/null || true)"',
    );
  });
});

describe("generated manifest verification runtime", () => {
  let checksFile: string;
  let standaloneFile: string;
  let directChecksFile: string;
  let fixtureRoot: string;

  beforeAll(() => {
    const result = parseManifestFile(MANIFEST_PATH);
    if (!result.success || !result.data) throw new Error("Unable to parse verification manifest");
    fixtureRoot = mkdtempSync(resolve(tmpdir(), "acfs-generated-verification-"));
    const generatedDir = resolve(fixtureRoot, "scripts/generated");
    mkdirSync(generatedDir, { recursive: true });
    symlinkSync(resolve(PROJECT_ROOT, "scripts/lib"), resolve(fixtureRoot, "scripts/lib"));
    checksFile = resolve(generatedDir, "doctor_checks.sh");
    standaloneFile = resolve(fixtureRoot, "standalone/doctor_checks.sh");
    mkdirSync(dirname(standaloneFile));
    const rendered = generateDoctorChecks(result.data);
    writeFileSync(checksFile, rendered);
    writeFileSync(standaloneFile, rendered);
    directChecksFile = resolve(generatedDir, "direct_checks.sh");
    const fixtureModule = result.data.modules[0];
    if (!fixtureModule) throw new Error("Verification manifest has no modules");
    writeFileSync(directChecksFile, generateDoctorChecks({
      ...result.data,
      modules: [{ ...fixtureModule, run_as: "current", verify_run_as: "current", verify: ["true", "false; true"] }],
    }));
  });

  function runCheck(command: string, options: {
    context?: "root" | "current" | "target_user" | "invalid";
    budget?: string;
    setup?: string;
    after?: string;
    standalone?: boolean;
  } = {}) {
    const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-p", "-c", [
      'source "$1"',
      'TARGET_USER="$(/usr/bin/id -un)"',
      'TARGET_HOME=""',
      'MODE=vibe',
      options.setup ?? "",
      'status=0',
      'run_manifest_check_command "$2" "$3" "$4" || status=$?',
      options.after ?? "",
      'exit "$status"',
    ].join("\n"), "_", options.standalone ? standaloneFile : checksFile,
    options.context ?? "current", command, options.budget ?? "1", fixtureRoot], {
      encoding: "utf8", timeout: 5000, input: "unused installer input\n",
      env: { PATH: "/usr/sbin:/usr/bin:/sbin:/bin", HOME: process.env.HOME, TERM: "dumb" },
    });
    expect(result.error, result.stderr).toBeUndefined();
    return result;
  }

  test("standalone CLI loads its adjacent runtime and reports an earlier command failure", () => {
    const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-p", directChecksFile], {
      encoding: "utf8", timeout: 5000,
      env: { PATH: "/usr/sbin:/usr/bin:/sbin:/bin", HOME: process.env.HOME, TERM: "dumb" },
    });
    expect(result.error, result.stderr).toBeUndefined();
    expect(result.status, result.stderr).toBe(1);
    expect(result.stdout).toContain("Passed: 1, Failed: 1, Skipped: 0");
  });

  for (const context of ["current", "target_user"] as const) {
    test(`${context} verification preserves success and earlier command failures`, () => {
      expect(runCheck("true", { context }).status).toBe(0);
      expect(runCheck("false; true", { context }).status).toBe(1);
      expect(runCheck("exit 17", { context }).status).toBe(17);
    });
  }

  test("a native probe honors its explicit deadline", () => {
    const result = runCheck("sleep 1", { budget: "0.1" });
    expect([124, 137]).toContain(result.status);
  });

  test("probe stdin is EOF without consuming the caller's installer input", () => {
    const result = runCheck("! read -r unexpected", {
      after: 'IFS= read -r remaining; [[ "$remaining" == "unused installer input" ]] || exit 19',
    });
    expect(result.status, result.stderr).toBe(0);
  });

  test("startup hooks, exported functions and unrelated environment cannot alter a check", () => {
    const hook = resolve(fixtureRoot, "startup.sh");
    const marker = resolve(fixtureRoot, "startup-ran");
    const readMarker = resolve(fixtureRoot, "read-hook-ran");
    writeFileSync(hook, `printf corrupted > '${marker}'\n`);
    for (const context of ["current", "target_user"] as const) {
      const result = runCheck('[[ -z "${BASH_ENV:-}${ENV:-}${ACFS_TEST_SECRET:-}" ]] && ! declare -F inherited_probe', {
        context,
        setup: [
          'export BASH_ENV="$5/startup.sh" ENV="$5/startup.sh" ACFS_TEST_SECRET=private',
          'inherited_probe() { return 42; }; export -f inherited_probe',
          'ACFS_TEST_READ_MARKER="$5/read-hook-ran"',
          'read() { printf corrupted > "$ACFS_TEST_READ_MARKER"; builtin read "$@"; }; export -f read',
        ].join("\n"),
        after: '[[ "$BASH_ENV" == "$5/startup.sh" && "$ACFS_TEST_SECRET" == private ]] && declare -Fx inherited_probe >/dev/null || exit 21',
      });
      expect(result.status, `${context}: ${result.stderr}`).toBe(0);
      expect(existsSync(marker)).toBe(false);
      expect(existsSync(readMarker)).toBe(false);
    }
  });

  test("target checks use the target bin path and preserve mode/distro without ambient PATH", () => {
    const primaryBin = resolve(fixtureRoot, "primary bin");
    const ambientBin = resolve(fixtureRoot, "ambient");
    mkdirSync(primaryBin); mkdirSync(ambientBin);
    writeFileSync(resolve(primaryBin, "acfs-fixture-probe"), "#!/bin/sh\nexit 0\n", { mode: 0o755 });
    writeFileSync(resolve(ambientBin, "acfs-fixture-probe"), "#!/bin/sh\nexit 19\n", { mode: 0o755 });
    const result = runCheck('[[ "$MODE" == safe && "$ACFS_DISTRO_FAMILY" == arch && "$RUSTUP_AUTO_INSTALL" == 0 ]] && [[ "$HOME" == "$TARGET_HOME" ]] && acfs-fixture-probe', {
      context: "target_user",
      setup: 'MODE=safe; ACFS_DISTRO_FAMILY=arch; ACFS_BIN_DIR="$5/primary bin"; export PATH="$5/ambient:$PATH"',
    });
    expect(result.status, result.stderr).toBe(0);
  });

  test("current checks retain standard local system install paths without ambient PATH", () => {
    const result = runCheck([
      '[[ ":$PATH:" == *:/usr/local/bin:* && ":$PATH:" == *:/usr/local/sbin:* && ":$PATH:" == *:/snap/bin:* ]]',
      '[[ ":$PATH:" == *:/usr/local/bin:*:/usr/bin:* ]]',
      '[[ "$PATH" != *ambient-untrusted* ]]',
    ].join("\n"), {
      setup: 'export PATH="/ambient-untrusted:$PATH"',
    });
    expect(result.status, result.stderr).toBe(0);
  });

  test("target checks discover gcloud SDK tools in the resolved home without ambient PATH", () => {
    const sdkBin = resolve(fixtureRoot, "cloud home/google-cloud-sdk/bin");
    const ambientBin = resolve(fixtureRoot, "cloud ambient");
    mkdirSync(sdkBin, { recursive: true }); mkdirSync(ambientBin);
    writeFileSync(resolve(sdkBin, "acfs-cloud-fixture"), "#!/bin/sh\nexit 0\n", { mode: 0o755 });
    writeFileSync(resolve(ambientBin, "acfs-cloud-fixture"), "#!/bin/sh\nexit 19\n", { mode: 0o755 });
    const result = runCheck([
      '[[ "$(command -v acfs-cloud-fixture)" == "$HOME/google-cloud-sdk/bin/acfs-cloud-fixture" ]]',
      'acfs-cloud-fixture',
    ].join("\n"), {
      context: "target_user",
      setup: [
        'ACFS_TEST_HOME="$5/cloud home"; TARGET_HOME="$5/wrong home"',
        '_acfs_getent_passwd_entry() { printf "%s:x:1000:1000::%s:/bin/bash\\n" "$1" "$ACFS_TEST_HOME"; }',
        'export PATH="$5/cloud ambient:$PATH"',
      ].join("\n"),
    });
    expect(result.status, result.stderr).toBe(0);
  });

  test("probe policy survives a transport that clears the exported environment", () => {
    const result = runCheck([
      '[[ "$RUSTUP_AUTO_INSTALL" == 0 && "$UV_NO_CONFIG" == 1 && "$MODE" == safe && "$ACFS_DISTRO_FAMILY" == arch ]]',
      '[[ ":$PATH:" == *:/usr/local/bin:* && ":$PATH:" == *:/snap/bin:* ]]',
      '[[ ":$PATH:" == *:/usr/local/bin:*:/usr/bin:* ]]',
    ].join("\n"), {
      context: "root",
      // Exercise sudo-like environment filtering without claiming a privilege transition.
      setup: [
        'MODE=safe; ACFS_DISTRO_FAMILY=arch; export RUSTUP_AUTO_INSTALL=1',
        'run_as_root_shell() { /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin /bin/bash --noprofile --norc -p -c "$1"; }',
      ].join("\n"),
    });
    expect(result.status, result.stderr).toBe(0);
  });

  for (const binDir of ["relative/bin", "/"]) {
    test(`invalid target bin directory ${JSON.stringify(binDir)} fails before the probe`, () => {
      const result = runCheck("echo SHOULD_NOT_RUN", {
        context: "target_user", setup: `ACFS_BIN_DIR=${JSON.stringify(binDir)}`,
      });
      expect(result.status, result.stderr).toBe(1);
      expect(result.stdout).not.toContain("SHOULD_NOT_RUN");
      expect(result.stderr).toContain("ACFS_BIN_DIR must be an absolute path");
    });
  }

  for (const budget of ["", "0", "0.0", "-1", "--help", "forever"]) {
    test(`invalid timeout ${JSON.stringify(budget)} fails before executing a probe`, () => {
      const result = runCheck("echo SHOULD_NOT_RUN", { budget });
      expect(result.status, result.stderr).toBe(2);
      expect(result.stdout).not.toContain("SHOULD_NOT_RUN");
    });
  }

  test("missing shared runtime fails closed without executing the check", () => {
    const result = runCheck("echo SHOULD_NOT_RUN", { standalone: true });
    expect(result.status, result.stderr).toBe(127);
    expect(result.stdout).not.toContain("SHOULD_NOT_RUN");
  });

  test("unknown execution contexts cannot silently fall back to the current account", () => {
    const result = runCheck("echo SHOULD_NOT_RUN", { context: "invalid" });
    expect(result.status, result.stderr).toBe(2);
    expect(result.stdout).not.toContain("SHOULD_NOT_RUN");
  });
});

describe("doctor_checks.sh content", () => {
  let doctorContent: string;
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (parseResult.success && parseResult.data) {
      manifest = parseResult.data;
    }

    const doctorPath = resolve(GENERATED_DIR, "doctor_checks.sh");
    doctorContent = readFileSync(doctorPath, "utf-8");
  });

  test("contains MANIFEST_CHECKS array", () => {
    expect(doctorContent).toContain("declare -a MANIFEST_CHECKS=(");
  });

  test("contains run_manifest_checks function", () => {
    expect(doctorContent).toContain("run_manifest_checks()");
  });

  test("all modules have at least one verify check", () => {
    for (const module of manifest.modules) {
      // Each module should have entries in the checks
      expect(doctorContent).toContain(module.id);
    }
  });

  test("uses tab delimiter for check entries", () => {
    // The format is: ID<TAB>DESCRIPTION<TAB>CHECK_COMMAND<TAB>REQUIRED/OPTIONAL<TAB>RUN_AS
    // Tab character should be present in the entries
    expect(doctorContent).toContain("\\t");
  });

  test("multiline verify commands are encoded as single-line records", () => {
    // lang.nvm verify is a YAML literal block (multi-line). The generator must encode it
    // so the MANIFEST_CHECKS record stays on one line and can be parsed via read/IFS.
    const nvmLine = doctorContent.match(/^ {4}"lang\.nvm[^\n]*"$/m);
    expect(nvmLine).not.toBeNull();
    expect(nvmLine![0]).toContain("\\\\n");
  });

  test("includes run_as context for generated checks", () => {
    expect(doctorContent).toMatch(/lang\.bun[^\n]*\ttarget_user"/);
    expect(doctorContent).toMatch(/base\.system\.1[^\n]*\troot"/);
  });

  test("every check runs in its module's verify context (#461)", () => {
    const contexts = new Map<string, string>();
    for (const match of doctorContent.matchAll(/^ {4}"([a-z0-9_.]+)\t[^\n]*\t([a-z_]+)"$/gm)) {
      contexts.set(match[1]!, match[2]!);
    }
    for (const module of manifest.modules) {
      const expected = module.verify_run_as ?? module.run_as;
      module.verify.forEach((_, index) => {
        const id = module.verify.length > 1 ? `${module.id}.${index + 1}` : module.id;
        expect(contexts.get(id), id).toBe(expected);
      });
    }
  });

  test("user-facing tools installed by root verify as the target user (#461)", () => {
    // A copy in the target user's ~/.local/bin satisfies these modules'
    // installed_check, so their verify must not use root's system-only PATH.
    for (const id of ["tools.lazygit", "tools.lazydocker", "lang.go", "tools.vault", "cli.modern.1"]) {
      expect(doctorContent).toMatch(new RegExp(`^ {4}"${id.replace(/\./g, "\\.")}\\t[^\\n]*\\ttarget_user"$`, "m"));
    }
    // System state stays root.
    for (const id of ["base.system.1", "shell.zsh", "network.tailscale.2", "network.ssh_keepalive.1"]) {
      expect(doctorContent).toMatch(new RegExp(`^ {4}"${id.replace(/\./g, "\\.")}\\t[^\\n]*\\troot"$`, "m"));
    }
  });

  test("generated manifest-check helper uses hardened target PATH ordering", () => {
    const helpers = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh"), "utf8");
    expect(doctorContent).toContain(
      'acfs_run_verification_shell "$run_as" "$cmd" "$timeout_seconds" </dev/null',
    );
    expect(helpers).toContain(
      'local system_path_prefix="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"',
    );
    expect(helpers).toContain('local command_path="$target_path_prefix:$system_path_prefix${current_path:+:$current_path}"');
    expect(doctorContent).toContain('export HOME="${HOME:-}" PATH="/usr/sbin:/usr/bin:/sbin:/bin"');
  });

  test("run_manifest_check_command resolves target homes without /home guesses", () => {
    const helpers = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh"), "utf8");
    expect(helpers).toContain(
      'user_home="$(_acfs_resolve_target_home "$user" "$explicit_user_home_for_repair" || true)"',
    );
    expect(doctorContent).not.toContain('target_home="/home/$target_user"');
    expect(helpers).toContain(
      "log_error \"Invalid TARGET_HOME for '$user': ${displayed_user_home:-<empty>} (must be an absolute path and cannot be '/')\"",
    );
  });

  test("run_manifest_check_command repairs target_home without inherited fallback", () => {
    const helpers = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh"), "utf8");
    expect(helpers).toContain('local user_home=""');
    expect(helpers).toContain('passwd_entry="$(_acfs_getent_passwd_entry "$user" 2>/dev/null || true)"');
    expect(helpers).toContain('user_home="$(_acfs_passwd_home_from_entry "$passwd_entry" 2>/dev/null || true)"');
    expect(helpers).toContain('if [[ -z "$user_home" ]]; then');
    expect(helpers).toContain('user_home="$(_acfs_resolve_target_home "$user" "$explicit_user_home_for_repair" || true)"');
    expect(helpers).not.toMatch(/^\s*user_home="\$explicit_user_home"$/m);
    expect(doctorContent).not.toContain('target_home="$explicit_target_home"');
  });

  test("target_user doctor checks receive TARGET_USER and TARGET_HOME env", () => {
    expect(doctorContent).toContain(
      'export TARGET_USER="${TARGET_USER:-ubuntu}" TARGET_HOME="${TARGET_HOME:-}"',
    );
  });

  test("root doctor checks still run when TARGET_HOME is unresolved", () => {
    const helpers = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh"), "utf8");
    expect(doctorContent).toContain('export TARGET_USER="${TARGET_USER:-ubuntu}" TARGET_HOME="${TARGET_HOME:-}"');
    expect(helpers).toContain('[[ -n "${TARGET_HOME:-}" ]] && env_args+=("TARGET_HOME=$TARGET_HOME")');
    expect(helpers).toContain('root) run_as_root_shell "$bounded_cmd" </dev/null ;;');
  });

  test("doctor checks inject generated helpers into child bash commands that need them", () => {
    expect(doctorContent).toContain('if [[ "$cmd" == *"acfs_generated_"* ]]; then');
    expect(doctorContent).toContain(
      'helper_prelude="$(builtin declare -f acfs_generated_system_binary_path acfs_generated_resolve_current_user acfs_generated_getent_passwd_entry acfs_generated_passwd_home_from_entry 2>/dev/null || true)"',
    );
    expect(doctorContent).toContain('cmd="${helper_prelude}"$\'\\n\'"${cmd}"');
  });
});

describe("verify_run_as execution context (#461)", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }
    manifest = parseResult.data;
  });

  function fixtureManifest(verifyRunAs?: Module["verify_run_as"]): Manifest {
    const base = manifest.modules.find((module) => module.id === "base.system");
    const users = manifest.modules.find((module) => module.id === "users.ubuntu");
    if (!base || !users) throw new Error("fixture needs base.system and users.ubuntu");
    const fixture: Module = {
      id: "tools.fixture_tui",
      description: "Fixture TUI installed system-wide",
      category: "tools",
      run_as: "root",
      ...(verifyRunAs === undefined ? {} : { verify_run_as: verifyRunAs }),
      optional: false,
      enabled_by_default: true,
      generated: true,
      phase: 5,
      install: ["install -m 0755 /dev/null /usr/local/bin/fixture-tui"],
      verify: ["fixture-tui --version", "command -v fixture-tui || true"],
      dependencies: ["base.system"],
    };
    return { ...manifest, modules: [base, users, fixture] };
  }

  function fixtureFunction(categoryScript: string): string {
    const start = categoryScript.indexOf("\nacfs_generated_install_tools_fixture_tui() {");
    expect(start).toBeGreaterThanOrEqual(0);
    const end = categoryScript.indexOf("\n}\n", start);
    return categoryScript.slice(start, end);
  }

  test("doctor rows carry verify_run_as instead of run_as", () => {
    const rows = generateDoctorChecks(fixtureManifest("target_user"))
      .split("\n")
      .filter((line) => line.startsWith('    "tools.fixture_tui'));
    expect(rows).toHaveLength(2);
    for (const row of rows) expect(row).toMatch(/\ttarget_user"$/);
  });

  test("doctor rows fall back to run_as when verify_run_as is absent", () => {
    const rows = generateDoctorChecks(fixtureManifest())
      .split("\n")
      .filter((line) => line.startsWith('    "tools.fixture_tui'));
    expect(rows).toHaveLength(2);
    for (const row of rows) expect(row).toMatch(/\troot"$/);
  });

  test("the installer installs in run_as and verifies in verify_run_as", () => {
    const body = fixtureFunction(generateCategoryScript(fixtureManifest("target_user"), "tools"));
    // Heredoc bodies start at column 0; the dry-run log lines quote them indented.
    const installAt = body.indexOf("\ninstall -m 0755 /dev/null /usr/local/bin/fixture-tui\n");
    const requiredVerifyAt = body.indexOf("\nfixture-tui --version\n");
    const optionalVerifyAt = body.indexOf("\ncommand -v fixture-tui\n");
    expect(installAt).toBeGreaterThan(0);
    expect(requiredVerifyAt).toBeGreaterThan(installAt);
    expect(optionalVerifyAt).toBeGreaterThan(requiredVerifyAt);
    // The helper that opens each heredoc is on the line before its body.
    const helperBefore = (at: number) => body.slice(body.lastIndexOf("if !", at), at);
    expect(helperBefore(installAt)).toContain("run_as_root_shell");
    expect(helperBefore(requiredVerifyAt)).toContain("acfs_run_verification_heredoc target_user");
    expect(helperBefore(optionalVerifyAt)).toContain("acfs_run_verification_heredoc target_user");
    expect(body).toContain('log_info "dry-run: verify: fixture-tui --version (target_user)"');
    expect(body).toContain('log_info "dry-run: verify (optional): command -v fixture-tui (target_user)"');
  });

  test("the installer verifies in run_as when verify_run_as is absent", () => {
    const body = fixtureFunction(generateCategoryScript(fixtureManifest(), "tools"));
    expect(body).toContain("acfs_run_verification_heredoc root");
    expect(body).not.toContain("acfs_run_verification_heredoc target_user");
    expect(body).toContain('log_info "dry-run: verify: fixture-tui --version (root)"');
  });

  for (const context of ["root", "target_user", "current"] as const) {
    test(`generated verification runs a literal helper prelude with isolated stdin as ${context}`, () => {
      const data = fixtureManifest(context);
      const module = data.modules.find((entry) => entry.id === "tools.fixture_tui")!;
      module.install = [];
      module.verify = [
        'false || true',
        [
          '[[ $# -eq 0 && "$0" == "$BASH" ]]',
          '[[ "$(acfs_generated_system_binary_path bash)" == /usr/bin/bash ]]',
          'if IFS= read -r line; then exit 1; fi',
          "printf '%s\\n' 'literal $HOME' \"$CHECK_CONTEXT\"",
        ].join("\n"),
      ];
      const directory = mkdtempSync(resolve(tmpdir(), "acfs-fresh-verify-"));
      const category = resolve(directory, "tools.sh");
      // The installer hides what a successful check says; keep a copy.
      const checked = resolve(directory, "checked");
      writeFileSync(category, generateCategoryScript(data, "tools"));
      const result = spawnSync("/bin/bash", ["-euo", "pipefail", "-c", `
source "$1"
source "$2"
acfs_require_contract() { :; }
acfs_generated_ensure_selection() { :; }
should_run_module() { return 0; }
run_as_root_shell() { CHECK_CONTEXT=root /bin/bash -c "$1" | tee -a "$CHECKED"; }
run_as_target_shell() { CHECK_CONTEXT=target_user /bin/bash -c "$1" | tee -a "$CHECKED"; }
run_as_current_shell() { CHECK_CONTEXT=current /bin/bash -c "$1" | tee -a "$CHECKED"; }
acfs_generated_install_tools_fixture_tui
IFS= read -r line
printf 'installer input: %s\\n' "$line"
`, "_", category, resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
        encoding: "utf8", timeout: 5000, input: "still available\n",
        env: { PATH: "/usr/bin:/bin", HOME: tmpdir(), CHECKED: checked },
      });
      expect(result.status, result.stderr).toBe(0);
      expect(result.stderr).toContain("Optional verify failed: tools.fixture_tui");
      expect(readFileSync(checked, "utf8")).toBe(`literal $HOME\n${context}\n`);
      expect(result.stdout).toBe("installer input: still available\n");
    });
  }

  test("the installer's live verification index verifies in verify_run_as", () => {
    // acfs_verify_module_commands (skip-if-installed, phase completion and
    // resume, `acfs_verify_module cli.modern`) dispatches on this index, so it
    // must agree with the generated post-install verify above.
    const entry = (index: string) => {
      const start = index.indexOf("declare -gA ACFS_MODULE_VERIFY_RUN_AS=(\n");
      expect(start).toBeGreaterThanOrEqual(0);
      return index
        .slice(start, index.indexOf("\n)\n", start))
        .split("\n")
        .find((line) => line.startsWith("  ['tools.fixture_tui']="));
    };
    expect(entry(generateManifestIndex(fixtureManifest("target_user"), "a".repeat(64)))).toBe(
      `  ['tools.fixture_tui']="target_user"`,
    );
    expect(entry(generateManifestIndex(fixtureManifest(), "a".repeat(64)))).toBe(
      `  ['tools.fixture_tui']="root"`,
    );

    const result = spawnSync("bash", ["-euo", "pipefail", "-s", "--",
      resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
      encoding: "utf8",
      env: { PATH: process.env.PATH || "/usr/bin:/bin", HOME: process.env.HOME || "/tmp" },
      input: 'source "$1"\n' + generateManifestIndex(fixtureManifest("target_user"), "a".repeat(64)) +
        '\ncalls=()\n' +
        'run_as_target_shell() { calls+=("target_user:$1"); }\n' +
        'run_as_root_shell() { calls+=("root:$1"); }\n' +
        'run_as_current_shell() { calls+=("current:$1"); }\n' +
        'acfs_verify_module_commands tools.fixture_tui\n' +
        'printf "count=%d\n%s\n" "${#calls[@]}" "${calls[0]}"\n',
    });
    expect(result.status, result.stderr).toBe(0);
    expect(result.stdout).toMatch(/^count=1\ntarget_user:/);
    expect(result.stdout).toContain("fixture-tui\\ --version");
    expect(result.stdout).not.toMatch(/^(root|current):/m);
  });

  test("a target-user verify makes the module depend on users.ubuntu", () => {
    const deps = (index: string) => {
      const start = index.indexOf("declare -gA ACFS_MODULE_DEPS=(\n");
      expect(start).toBeGreaterThanOrEqual(0);
      return index
        .slice(start, index.indexOf("\n)\n", start))
        .split("\n")
        .find((line) => line.startsWith("  ['tools.fixture_tui']="));
    };
    expect(deps(generateManifestIndex(fixtureManifest("target_user"), "a".repeat(64)))).toBe(
      `  ['tools.fixture_tui']="base.system,users.ubuntu"`,
    );
    expect(deps(generateManifestIndex(fixtureManifest(), "a".repeat(64)))).toBe(
      `  ['tools.fixture_tui']="base.system"`,
    );
  });
});

describe("Agent Mail readiness helper generation", () => {
  const command = [
    "declare -F acfs_agent_mail_health_probe >/dev/null || exit 71",
    "probe_rc=0",
    "acfs_agent_mail_health_probe /usr/bin/curl http://127.0.0.1:9 0 1 false 3 10 || probe_rc=$?",
    '[[ "$probe_rc" -eq 1 ]] || exit 72',
    "printf 'deadline helper available\\n'",
  ].join("\n");

  function fixture(): Manifest {
    const parsed = parseManifestFile(MANIFEST_PATH);
    if (!parsed.success || !parsed.data) throw new Error("Cannot parse readiness fixture manifest");
    return {
      ...parsed.data,
      modules: [{
        ...parsed.data.modules[0]!, id: "stack.readiness_fixture", category: "stack", phase: 9,
        run_as: "current", verify_run_as: "current", dependencies: [], generated: true,
        installed_check: undefined, pre_install_check: undefined, verified_installer: undefined,
        install: [command], verify: [command],
      }],
    };
  }

  test("fresh installer children can probe before the services library is deployed", () => {
    const directory = mkdtempSync(resolve(tmpdir(), "acfs-readiness-generated-"));
    const category = resolve(directory, "install_stack.sh");
    writeFileSync(category, generateCategoryScript(fixture(), "stack"));
    const result = spawnSync("/bin/bash", ["-euo", "pipefail", "-c", `
source "$1"
source "$2"
acfs_require_contract() { :; }
acfs_generated_ensure_selection() { :; }
should_run_module() { return 0; }
run_as_current_shell() {
    # The installer hides what a successful check says; keep a copy.
    if (( $# )); then /bin/bash --noprofile --norc -c "$1" | tee "$HOME/checked";
    else /bin/bash --noprofile --norc; fi
}
acfs_generated_install_stack_readiness_fixture
`, "_", category, resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
      encoding: "utf8", timeout: 5000,
      env: { PATH: "/usr/bin:/bin", HOME: directory },
    });
    expect(result.status, result.stderr).toBe(0);
    expect(result.stdout.match(/^deadline helper available$/gm)).toHaveLength(1);
    expect(readFileSync(resolve(directory, "checked"), "utf8")).toBe("deadline helper available\n");
  });

  for (const surface of ["resume", "doctor"] as const) {
    test(`${surface} checks carry their own executable readiness helper`, () => {
      const generated = surface === "resume"
        ? generateManifestIndex(fixture(), "a".repeat(64))
        : generateDoctorChecks(fixture());
      const extract = surface === "resume"
        ? 'printf "%s" "${ACFS_MODULE_VERIFY_COMMAND[stack.readiness_fixture.0]}"'
        : 'IFS=$\'\\t\' read -r id description command optional context <<< "${MANIFEST_CHECKS[0]}"; printf "%b" "$command"';
      const generatedPath = resolve(mkdtempSync(resolve(tmpdir(), "acfs-readiness-check-")), "checks.sh");
      writeFileSync(generatedPath, generated);
      const source = spawnSync("/bin/bash", ["-euo", "pipefail", "-c", 'source "$1"\n' + extract, "_", generatedPath], {
        encoding: "utf8", timeout: 5000,
      });
      expect(source.status, source.stderr).toBe(0);
      const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", source.stdout], {
        encoding: "utf8", timeout: 5000, env: { PATH: "/usr/bin:/bin", HOME: tmpdir() },
      });
      expect(result.status, result.stderr).toBe(0);
      expect(result.stdout).toBe("deadline helper available\n");
    });
  }
});

describe("APT module helper generation", () => {
  test("fresh installer children have package helpers before the runtime is deployed", () => {
    const parsed = parseManifestFile(MANIFEST_PATH);
    if (!parsed.success || !parsed.data) throw new Error("Cannot parse APT helper fixture manifest");
    const command = [
      "declare -F acfs_apt_module_install >/dev/null || exit 71",
      "declare -F acfs_apt_module_probe >/dev/null || exit 72",
      '[[ ! -e "$HOME/.acfs" ]] || exit 73',
      "install_rc=0",
      // An unsupported module returns before OS probes or filesystem mutation.
      "acfs_apt_module_install unsupported.fixture || install_rc=$?",
      '[[ "$install_rc" -eq 2 ]] || exit 74',
      "printf 'APT helpers available in fresh child\\n'",
    ].join("\n");
    const fixture: Manifest = {
      ...parsed.data,
      modules: [{
        ...parsed.data.modules[0]!, id: "tools.apt_fixture", category: "tools", phase: 8,
        run_as: "root", verify_run_as: "root", dependencies: [], generated: true,
        installed_check: undefined, pre_install_check: undefined, verified_installer: undefined,
        install: [command], verify: [command],
      }],
    };
    const directory = mkdtempSync(resolve(tmpdir(), "acfs-apt-generated-"));
    const category = resolve(directory, "install_tools.sh");
    writeFileSync(category, generateCategoryScript(fixture, "tools"));
    const result = spawnSync("/bin/bash", ["-euo", "pipefail", "-c", `
source "$1"
source "$2"
acfs_require_contract() { :; }
acfs_generated_ensure_selection() { :; }
should_run_module() { return 0; }
run_as_root_shell() {
    if (( $# )); then /bin/bash --noprofile --norc -p -c "$1" | tee "$HOME/checked";
    else /bin/bash --noprofile --norc -p; fi
}
acfs_generated_install_tools_apt_fixture
`, "_", category, resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh")], {
      encoding: "utf8", timeout: 5000,
      env: { PATH: "/usr/bin:/bin", HOME: directory },
    });
    expect(result.status, result.stderr).toBe(0);
    expect(result.stdout.match(/^APT helpers available in fresh child$/gm)).toHaveLength(1);
    expect(readFileSync(resolve(directory, "checked"), "utf8")).toBe("APT helpers available in fresh child\n");
    expect(existsSync(resolve(directory, ".acfs"))).toBe(false);
  });
});

describe("Utils: sortModulesByInstallOrder", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (parseResult.success && parseResult.data) {
      manifest = parseResult.data;
    }
  });

  test("returns all modules", () => {
    const sorted = sortModulesByInstallOrder(manifest);
    expect(sorted.length).toBe(manifest.modules.length);
  });

  test("dependencies come before dependents", () => {
    const sorted = sortModulesByInstallOrder(manifest);
    const indexMap = new Map(sorted.map((m, i) => [m.id, i]));

    for (const module of manifest.modules) {
      if (module.dependencies) {
        const moduleIdx = indexMap.get(module.id)!;
        for (const dep of module.dependencies) {
          const depIdx = indexMap.get(dep);
          expect(depIdx).toBeDefined();
          expect(depIdx!).toBeLessThan(moduleIdx);
        }
      }
    }
  });

  test("respects phase ordering", () => {
    const sorted = sortModulesByInstallOrder(manifest);

    // Group by phase
    const phaseGroups = new Map<number, Module[]>();
    for (const module of sorted) {
      const phase = module.phase ?? 1;
      const group = phaseGroups.get(phase) ?? [];
      group.push(module);
      phaseGroups.set(phase, group);
    }

    // Phases should appear in order
    let lastPhase = 0;
    for (const module of sorted) {
      const phase = module.phase ?? 1;
      expect(phase).toBeGreaterThanOrEqual(lastPhase);
      lastPhase = phase;
    }
  });
});

describe("Utils: getTransitiveDependencies", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (parseResult.success && parseResult.data) {
      manifest = parseResult.data;
    }
  });

  test("returns empty for module with no dependencies", () => {
    const deps = getTransitiveDependencies(manifest, "base.system");
    // base.system typically has no dependencies
    const baseModule = manifest.modules.find((m) => m.id === "base.system");
    if (!baseModule?.dependencies?.length) {
      expect(deps.length).toBe(0);
    }
  });

  test("includes all transitive dependencies", () => {
    // Find a module with nested dependencies
    // agents.codex -> lang.bun -> base.system
    const codexDeps = getTransitiveDependencies(manifest, "agents.codex");

    // Should include lang.bun and base.system
    const depIds = codexDeps.map((d) => d.id);
    expect(depIds).toContain("lang.bun");
    expect(depIds).toContain("base.system");
  });

  test("handles diamond dependencies without duplicates", () => {
    // Find any module that has shared dependencies
    const allDeps = getTransitiveDependencies(manifest, "stack.ultimate_bug_scanner");
    const depIds = allDeps.map((d) => d.id);

    // No duplicates
    const uniqueIds = new Set(depIds);
    expect(uniqueIds.size).toBe(depIds.length);
  });

  test("returns empty for non-existent module", () => {
    const deps = getTransitiveDependencies(manifest, "nonexistent.module");
    expect(deps.length).toBe(0);
  });
});

describe("Utils: getCategories", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (parseResult.success && parseResult.data) {
      manifest = parseResult.data;
    }
  });

  test("returns all unique categories", () => {
    const categories = getCategories(manifest);
    expect([...categories].sort()).toEqual([...MODULE_CATEGORIES].sort());
  });

  test("returns no duplicates", () => {
    const categories = getCategories(manifest);
    const uniqueCategories = new Set(categories);
    expect(uniqueCategories.size).toBe(categories.length);
  });
});

describe("Generated script headers", () => {
  test("executable generated headers canonicalize their trust root and derive directness locally", () => {
    const scriptContent = readFileSync(resolve(GENERATED_DIR, "install_stack.sh"), "utf-8");

    expect(scriptContent.startsWith("#!/bin/bash -p\n")).toBe(true);
    expect(scriptContent).toContain(
      'ACFS_GENERATED_SCRIPT_PATH="$(/usr/bin/readlink -f -- "${BASH_SOURCE[0]}" 2>/dev/null)"',
    );
    expect(scriptContent).toContain(
      "unset ACFS_BOOTSTRAP_DIR ACFS_LIB_DIR ACFS_GENERATED_DIR ACFS_ASSETS_DIR",
    );
    expect(scriptContent).toContain('if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then');
    expect(scriptContent).not.toContain("ACFS_GENERATED_DIRECT_EXECUTION");
    expect(scriptContent).not.toContain(
      'ACFS_GENERATED_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")"',
    );
  });

  test("nested category sourcing cannot suppress the install_all direct refusal", () => {
    const installAllContent = readFileSync(resolve(GENERATED_DIR, "install_all.sh"), "utf-8");

    expect(installAllContent).toContain('source "$ACFS_GENERATED_SCRIPT_DIR/install_base.sh"');
    const refusal = "install_all.sh is a source-only generated harness; run install.sh";
    expect(installAllContent).toContain(refusal);
    expect(installAllContent.indexOf(refusal)).toBeLessThan(
      installAllContent.indexOf('source "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh"'),
    );
    expect(installAllContent).not.toContain("ACFS_GENERATED_DIRECT_EXECUTION");
    expect(installAllContent).toContain("acfs_generated_install_all() {");
    expect(installAllContent).not.toContain("\ninstall_all() {");
  });

  test("every category file is source-only and exposes no dependency-incomplete aggregate", () => {
    for (const category of MODULE_CATEGORIES) {
      const categoryContent = readFileSync(
        resolve(GENERATED_DIR, `install_${category}.sh`),
        "utf-8",
      );

      expect(categoryContent).toContain(
        `install_${category}.sh is a source-only library; run install.sh --only <module-id>`,
      );
      expect(categoryContent).toContain("exit 2");
      expect(categoryContent.indexOf("source-only library")).toBeLessThan(
        categoryContent.indexOf('source "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh"'),
      );
      expect(categoryContent).not.toContain(`\ninstall_${category}() {`);
    }

    const usersContent = readFileSync(resolve(GENERATED_DIR, "install_users.sh"), "utf-8");
    expect(usersContent).toContain(
      "Orchestrator-owned modules omitted from this library: users.ubuntu",
    );
    expect(usersContent).not.toContain("acfs_generated_install_users_ubuntu() {");
  });

  test("direct generated install harnesses refuse before runtime setup", () => {
    for (const filename of [
      ...MODULE_CATEGORIES.map((category) => `install_${category}.sh`),
      "install_all.sh",
    ]) {
      const result = spawnSync("/bin/bash", [resolve(GENERATED_DIR, filename)], {
        encoding: "utf-8",
      });

      expect(result.status).toBe(2);
      expect(result.stderr).toContain("source-only");
      expect(result.stderr).not.toContain("Unable to canonicalize generated installer path");
    }
  });

  test("all generated scripts have consistent header", () => {
    for (const category of MODULE_CATEGORIES) {
      const scriptPath = resolve(GENERATED_DIR, `install_${category}.sh`);
      const content = readFileSync(scriptPath, "utf-8");

      // Check for standard header elements
      expect(content).toStartWith("#!/bin/bash -p\n");
      expect(content).toContain("AUTO-GENERATED");
      expect(content).toContain("set -euo pipefail");
      expect(content).toContain("ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE=1");
      expect(content.indexOf("unset ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE")).toBeLessThan(
        content.indexOf("ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE=1"),
      );
    }
  });

  test("source mode ignores an inherited force marker and preserves its orchestrator runner", () => {
    const scriptPath = resolve(GENERATED_DIR, "install_base.sh");
    const result = spawnSync(
      "bash",
      [
        "-c",
        [
          "set -euo pipefail",
          'run_as_target() { printf "orchestrator-runner\\n"; }',
          'source "$1"',
          "run_as_target",
          '[[ -z "${ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE+x}" ]]',
        ].join("; "),
        "_",
        scriptPath,
      ],
      {
        encoding: "utf8",
        env: {
          PATH: process.env.PATH || "/usr/bin:/bin",
          ACFS_FORCE_INSTALL_HELPERS_SECURITY_REDEFINE: "1",
        },
      },
    );

    expect(result.status, result.stderr).toBe(0);
    expect(result.stdout).toBe("orchestrator-runner\n");
  });

  test("generated scripts source logging.sh", () => {
    const scriptPath = resolve(GENERATED_DIR, "install_lang.sh");
    if (existsSync(scriptPath)) {
      const content = readFileSync(scriptPath, "utf-8");
      expect(content).toContain('source "$ACFS_GENERATED_SCRIPT_DIR/../lib/logging.sh"');
    }
  });

  test("generated scripts source install_helpers.sh", () => {
    const scriptPath = resolve(GENERATED_DIR, "install_agents.sh");
    if (existsSync(scriptPath)) {
      const content = readFileSync(scriptPath, "utf-8");
      expect(content).toContain('source "$ACFS_GENERATED_SCRIPT_DIR/../lib/install_helpers.sh"');
    }
  });

  test("internal checksum ledger is closed, inert data for its controlled runtime set", () => {
    const content = readFileSync(resolve(GENERATED_DIR, "internal_checksums.sh"), "utf-8");
    const rawEntries: Array<[string, string]> = [];
    const checksums = new Map<string, string>();
    for (const line of content.split("\n")) {
      const match = line.match(/^\s*\[([^\]]+)]="([a-f0-9]{64})"\s*$/);
      if (match) {
        rawEntries.push([match[1], match[2]]);
        checksums.set(match[1], match[2]);
      }
    }

    expect(content).toContain("ACFS_INTERNAL_CHECKSUMS_SCHEMA=1");
    expect(content).not.toContain("ACFS_INTERNAL_CHECKSUMS_GENERATED=");
    expect(content).not.toContain("$(date");
    const countMatch = content.match(/^ACFS_INTERNAL_CHECKSUMS_COUNT=(\d+)$/m);
    expect(countMatch).not.toBeNull();
    expect(rawEntries.length).toBe(checksums.size);
    expect(Number(countMatch?.[1])).toBe(checksums.size);
    expect(checksums.size).toBe(120);

    const mandatoryPaths = [
      "install.sh",
      "checksums.yaml",
      "scripts/preflight.sh",
      "scripts/lib/security.sh",
      "scripts/lib/apt_modules.sh",
      "scripts/lib/holds.sh",
      "scripts/lib/github_api.sh",
      "scripts/lib/contract.sh",
      "scripts/lib/update.sh",
      "scripts/lib/doctor.sh",
      "scripts/lib/acfs-services.sh",
      "scripts/lib/doctor_fix.sh",
      "scripts/lib/offline_artifact_pack.sh",
      "scripts/lib/provisioning_packet.sh",
      "scripts/lib/autofix.sh",
      "scripts/lib/autofix_existing.sh",
      "scripts/lib/ubuntu_upgrade.sh",
      "scripts/lib/upgrade_resume.sh",
      "scripts/lib/install_helpers.sh",
      "scripts/lib/logging.sh",
      "scripts/lib/output.sh",
      "scripts/lib/gum_ui.sh",
      "scripts/lib/progress.sh",
      "scripts/lib/state.sh",
      "scripts/lib/report.sh",
      "scripts/lib/error_tracking.sh",
      "scripts/lib/session.sh",
      "scripts/lib/errors.sh",
      "scripts/lib/user.sh",
      "scripts/lib/tools.sh",
      "scripts/lib/tailscale.sh",
      "scripts/lib/webhook.sh",
      "scripts/lib/notify.sh",
      "scripts/lib/stack.sh",
      "scripts/lib/export-config.sh",
      "scripts/acfs-global",
      "scripts/acfs-update",
      "scripts/lib/nightly_update.sh",
      "scripts/templates/acfs-upgrade-resume.service",
      "scripts/templates/acfs-nightly-update.service",
      "scripts/templates/acfs-nightly-update.timer",
      "packages/onboard/onboard.sh",
      "VERSION",
      "acfs.manifest.yaml",
      "acfs/AGENTS.md",
      "acfs/onboard/docs/ntm/command_palette.md",
      "acfs/tmux/tmux.conf",
      "acfs/zsh/acfs.zshrc",
      "acfs/zsh/p10k.zsh",
      "scripts/completions/_acfs",
      "scripts/completions/acfs.bash",
      "scripts/generate-root-agents-md.sh",
      "scripts/lib/agy_e2e_harness.sh",
      "scripts/lib/agy_locked.py",
      "scripts/lib/agy_model_guard.sh",
      "scripts/lib/capacity.sh",
      "scripts/lib/changelog.sh",
      "scripts/lib/cheatsheet.sh",
      "scripts/lib/continue.sh",
      "scripts/lib/credential_preflight.sh",
      "scripts/lib/dashboard.sh",
      "scripts/lib/info.sh",
      "scripts/lib/landing_plane.sh",
      "scripts/lib/module_selector.sh",
      "scripts/lib/newproj.sh",
      "scripts/lib/newproj_agents.sh",
      "scripts/lib/newproj_detect.sh",
      "scripts/lib/newproj_errors.sh",
      "scripts/lib/newproj_logging.sh",
      "scripts/lib/newproj_screens.sh",
      "scripts/lib/newproj_screens/screen_agents_preview.sh",
      "scripts/lib/newproj_screens/screen_confirmation.sh",
      "scripts/lib/newproj_screens/screen_directory.sh",
      "scripts/lib/newproj_screens/screen_features.sh",
      "scripts/lib/newproj_screens/screen_progress.sh",
      "scripts/lib/newproj_screens/screen_project_name.sh",
      "scripts/lib/newproj_screens/screen_success.sh",
      "scripts/lib/newproj_screens/screen_tech_stack.sh",
      "scripts/lib/newproj_screens/screen_welcome.sh",
      "scripts/lib/newproj_tui.sh",
      "scripts/lib/ntm_policy.py",
      "scripts/lib/notifications.sh",
      "scripts/lib/policy_lint.sh",
      "scripts/lib/provenance.sh",
      "scripts/lib/rescue.sh",
      "scripts/lib/status.sh",
      "scripts/lib/support.sh",
      "scripts/lib/swarm_assign.sh",
      "scripts/lib/swarm_calibration.sh",
      "scripts/lib/swarm_convergence.sh",
      "scripts/lib/swarm_doctor.sh",
      "scripts/lib/swarm_fleet_probe.sh",
      "scripts/lib/swarm_inventory.sh",
      "scripts/lib/swarm_launch.sh",
      "scripts/lib/swarm_launch_recovery.py",
      "scripts/lib/swarm_packet.sh",
      "scripts/lib/swarm_plan.sh",
      "scripts/lib/swarm_simulation.sh",
      "scripts/lib/swarm_status.sh",
      "scripts/services-setup.sh",
      // `acfs agent-readiness` ships the audit with its TypeScript sources.
      "scripts/agent-readiness-audit.sh",
      "packages/manifest/src/agent-readiness-audit.ts",
      "packages/manifest/src/agent-profile-rehearsal.ts",
      "packages/manifest/src/binary-architecture.ts",
      "scripts/generated/manifest_index.sh",
      "scripts/generated/doctor_checks.sh",
      "scripts/generated/install_all.sh",
      ...MODULE_CATEGORIES.map((category) => `scripts/generated/install_${category}.sh`),
    ];
    for (const path of mandatoryPaths) {
      expect(checksums.has(path)).toBe(true);
    }

    for (const [path, expected] of checksums) {
      const actual = createHash("sha256")
        .update(readFileSync(resolve(PROJECT_ROOT, path)))
        .digest("hex");
      expect(expected).toBe(actual);
    }

    const installer = readFileSync(resolve(PROJECT_ROOT, "install.sh"), "utf-8");
    const requiredBlock = installer.match(
      /local -a required_paths=\(\n([\s\S]*?)\n\s*\)\n\s*if \(\( parsed_count/,
    );
    expect(requiredBlock).not.toBeNull();
    const runtimeRequiredPathList = (requiredBlock?.[1] ?? "")
      .split("\n")
      .map((line) => line.trim())
      .filter(Boolean);
    const runtimeRequiredPaths = new Set(runtimeRequiredPathList);
    expect(runtimeRequiredPathList.length).toBe(runtimeRequiredPaths.size);
    expect(runtimeRequiredPaths).toEqual(new Set(checksums.keys()));

    const literalInstallAssets = Array.from(
      installer.matchAll(/\binstall_asset\s+"([^"$]+)"/g),
      (match) => match[1],
    );
    expect(literalInstallAssets.length).toBeGreaterThan(0);
    expect(literalInstallAssets).toContain("scripts/lib/swarm_launch.sh");
    expect(literalInstallAssets).toContain("scripts/lib/swarm_fleet_probe.sh");
    // install.sh admits exactly these inert Markdown assets outside the ledger
    // (_acfs_internal_asset_is_rendered_data); every other literal asset must
    // be a ledger member.
    const renderedDataAssets = new Set(["CHANGELOG.md"]);
    const renderedDataBody =
      installer.match(/_acfs_internal_asset_is_rendered_data\(\) \{\n([\s\S]*?)\n\}\n/)?.[1] ?? "";
    for (const path of renderedDataAssets) {
      expect(renderedDataBody).toContain(`        ${path})\n`);
      expect(checksums.has(path)).toBe(false);
    }
    expect(
      literalInstallAssets.filter((path) => !checksums.has(path) && !renderedDataAssets.has(path)),
    ).toEqual([]);
    expect(installer).toContain("if (( line_count > 256 ))");
    expect(installer).toContain(
      "install_asset: Source asset is outside the internal checksum contract:",
    );
    expect(installer).toContain(
      "install_asset: Staged asset does not match the verified source:",
    );
    expect(installer).toContain(
      "Unexpected generated script is outside the internal checksum contract:",
    );

    const updater = readFileSync(resolve(PROJECT_ROOT, "scripts/lib/update.sh"), "utf-8");
    expect(updater).toContain("Refusing unexpected generated runtime asset:");
    expect(updater).toContain("Refusing unexpected generated runtime asset from $source_ref:");
    expect(updater).not.toContain('_acfs_sync_deployed_file "scripts/generated/$generated_name"');

    const driftChecker = readFileSync(
      resolve(PROJECT_ROOT, "scripts/check-manifest-drift.sh"),
      "utf-8",
    );
    const driftRequiredBlock = driftChecker.match(
      /INTERNAL_CHECKSUM_REQUIRED_PATHS=\(\n([\s\S]*?)\n\)/,
    );
    expect(driftRequiredBlock).not.toBeNull();
    const driftRequiredPathList = (driftRequiredBlock?.[1] ?? "")
      .split("\n")
      .map((line) => line.trim())
      .filter(Boolean);
    const driftRequiredPaths = new Set(driftRequiredPathList);
    expect(driftRequiredPathList.length).toBe(driftRequiredPaths.size);
    expect(driftRequiredPaths).toEqual(new Set(checksums.keys()));
  });

  test("generated system-binary resolvers exclude locally managed prefixes", () => {
    const manifestResult = parseManifestFile(MANIFEST_PATH);
    expect(manifestResult.success).toBe(true);
    if (!manifestResult.success || !manifestResult.data) {
      throw new Error(`Failed to parse manifest: ${manifestResult.error?.message}`);
    }

    const generatedScripts = [
      "install_all.sh",
      "doctor_checks.sh",
      ...getCategories(manifestResult.data).map((category) => `install_${category}.sh`),
    ];

    for (const filename of generatedScripts) {
      const content = readFileSync(resolve(GENERATED_DIR, filename), "utf-8");
      const pathInvariant = 'export PATH="/usr/sbin:/usr/bin:/sbin:/bin"';
      expect(content).toContain(pathInvariant);
      expect(content.indexOf(pathInvariant)).toBeLessThan(
        content.indexOf("ACFS_GENERATED_SCRIPT_DIR="),
      );
      expect(content).toContain('"/usr/bin/$name"');
      expect(content).toContain('"/usr/sbin/$name"');
      expect(content).not.toContain('"/usr/local/bin/$name"');
      expect(content).not.toContain('"/usr/local/sbin/$name"');
    }
  });
});

// ============================================================
// Web Data Generation Tests
// ============================================================

describe("Generated web data files exist", () => {
  const webFiles = [
    "manifest-modules.ts",
    "manifest-tools.ts",
    "manifest-tldr.ts",
    "manifest-commands.ts",
    "manifest-lessons-index.ts",
    "manifest-agents.ts",
    "manifest-web-index.ts",
  ];

  for (const filename of webFiles) {
    test(`${filename} exists`, () => {
      const filepath = resolve(WEB_GENERATED_DIR, filename);
      expect(existsSync(filepath)).toBe(true);
    });
  }
});

describe("Generated web files have correct headers", () => {
  const webFiles = [
    "manifest-modules.ts",
    "manifest-tools.ts",
    "manifest-tldr.ts",
    "manifest-commands.ts",
    "manifest-lessons-index.ts",
    "manifest-agents.ts",
    "manifest-web-index.ts",
  ];

  for (const filename of webFiles) {
    test(`${filename} contains auto-generated header`, () => {
      const filepath = resolve(WEB_GENERATED_DIR, filename);
      if (existsSync(filepath)) {
        const content = readFileSync(filepath, "utf-8");
        expect(content).toContain("AUTO-GENERATED FROM acfs.manifest.yaml");
        expect(content).toContain("DO NOT EDIT");
      }
    });
  }
});

describe("manifest-modules.ts structure", () => {
  let content: string;
  let manifest: Manifest;

  beforeAll(() => {
    const filepath = resolve(WEB_GENERATED_DIR, "manifest-modules.ts");
    content = readFileSync(filepath, "utf-8");
    const parseResult = parseManifestFile(MANIFEST_PATH);
    expect(parseResult.success).toBe(true);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }
    manifest = parseResult.data;
  });

  test("exports ManifestModuleMetadata interface", () => {
    expect(content).toContain("export interface ManifestModuleMetadata");
  });

  test("interface has resolver fields", () => {
    expect(content).toContain("id: string;");
    expect(content).toContain("description: string;");
    expect(content).toContain("category: string;");
    expect(content).toContain("phase: number;");
    expect(content).toContain("dependencies: string[];");
    expect(content).toContain("tags: string[];");
    expect(content).toContain("enabledByDefault: boolean;");
    expect(content).toContain("optional: boolean;");
  });

  test("exports manifest and checksum provenance for team profile exports", () => {
    expect(content).toContain("export interface ManifestProvenanceMetadata");
    expect(content).toContain("export const manifestProvenance = {");
    expect(content).toMatch(/manifestSha256: "[a-f0-9]{64}"/);
    expect(content).toMatch(/checksumsYamlSha256: "[a-f0-9]{64}"/);
  });

  test("exports all module metadata and selection profiles", () => {
    expect(content).toContain("export const manifestModules: ManifestModuleMetadata[] = [");
    expect(content).toContain(
      "export const manifestSelectionProfiles: ManifestSelectionProfile[] = [",
    );
    expect(content).toContain('id: "minimal"');
    expect(content).toContain('"stack.mcp_agent_mail"');
    expect(content).toContain('id: "cloud-only"');
    expect(content).toContain('"cloud.wrangler"');
  });

  test("target-user modules carry the generated user-normalization dependency", () => {
    for (const module of manifest.modules.filter((entry) => entry.run_as === "target_user")) {
      const moduleBlock = content.match(
        new RegExp(`id: "${module.id.replaceAll(".", "\\.")}"[\\s\\S]*?\\n  },`),
      )?.[0];
      expect(moduleBlock).toBeDefined();
      expect(moduleBlock).toContain('"users.ubuntu"');
    }
  });
});

describe("manifest-tools.ts structure", () => {
  let content: string;

  beforeAll(() => {
    const filepath = resolve(WEB_GENERATED_DIR, "manifest-tools.ts");
    content = readFileSync(filepath, "utf-8");
  });

  test("exports ManifestWebTool interface", () => {
    expect(content).toContain("export interface ManifestWebTool");
  });

  test("interface has required fields", () => {
    expect(content).toContain("id: string;");
    expect(content).toContain("moduleId: string;");
    expect(content).toContain("displayName: string;");
    expect(content).toContain("shortName: string;");
    expect(content).toContain("tagline: string;");
    expect(content).toContain("icon: string;");
    expect(content).toContain("color: string;");
    expect(content).toContain("features: string[];");
    expect(content).toContain("techStack: string[];");
    expect(content).toContain("useCases: string[];");
  });

  test("exports manifestTools array", () => {
    expect(content).toContain("export const manifestTools: ManifestWebTool[] = [");
  });

  test("is valid TypeScript (array is properly closed)", () => {
    expect(content).toContain("];");
  });
});

describe("manifest-tldr.ts structure", () => {
  let content: string;

  beforeAll(() => {
    const filepath = resolve(WEB_GENERATED_DIR, "manifest-tldr.ts");
    content = readFileSync(filepath, "utf-8");
  });

  test("exports ManifestTldrTool interface", () => {
    expect(content).toContain("export interface ManifestTldrTool");
  });

  test("interface has required TL;DR fields", () => {
    expect(content).toContain("id: string;");
    expect(content).toContain("moduleId: string;");
    expect(content).toContain("displayName: string;");
    expect(content).toContain("shortName: string;");
    expect(content).toContain("tagline: string;");
    expect(content).toContain("tldrSnippet: string;");
    expect(content).toContain("icon: string;");
    expect(content).toContain("color: string;");
    expect(content).toContain("features: string[];");
    expect(content).toContain("techStack: string[];");
    expect(content).toContain("useCases: string[];");
  });

  test("exports manifestTldrTools array", () => {
    expect(content).toContain("export const manifestTldrTools: ManifestTldrTool[] = [");
  });
});

describe("manifest-commands.ts structure", () => {
  let content: string;

  beforeAll(() => {
    const filepath = resolve(WEB_GENERATED_DIR, "manifest-commands.ts");
    content = readFileSync(filepath, "utf-8");
  });

  test("exports ManifestCommand interface", () => {
    expect(content).toContain("export interface ManifestCommand");
  });

  test("interface has required fields", () => {
    expect(content).toContain("moduleId: string;");
    expect(content).toContain("displayName: string;");
    expect(content).toContain("moduleCategory: string;");
    expect(content).toContain("cliName: string;");
    expect(content).toContain("cliAliases: string[];");
    expect(content).toContain("description: string;");
  });

  test("exports manifestCommands array", () => {
    expect(content).toContain("export const manifestCommands: ManifestCommand[] = [");
  });
});

describe("manifest-lessons-index.ts structure", () => {
  let content: string;

  beforeAll(() => {
    const filepath = resolve(WEB_GENERATED_DIR, "manifest-lessons-index.ts");
    content = readFileSync(filepath, "utf-8");
  });

  test("exports ManifestLessonLink interface", () => {
    expect(content).toContain("export interface ManifestLessonLink");
  });

  test("interface has required fields", () => {
    expect(content).toContain("moduleId: string;");
    expect(content).toContain("lessonSlug: string;");
    expect(content).toContain("displayName: string;");
  });

  test("exports manifestLessonLinks array", () => {
    expect(content).toContain("export const manifestLessonLinks: ManifestLessonLink[] = [");
  });

  test("exports lessonSlugByModuleId lookup", () => {
    expect(content).toContain("export const lessonSlugByModuleId: Record<string, string> = {");
  });
});

describe("manifest-web-index.ts barrel exports", () => {
  let content: string;

  beforeAll(() => {
    const filepath = resolve(WEB_GENERATED_DIR, "manifest-web-index.ts");
    content = readFileSync(filepath, "utf-8");
  });

  test("re-exports manifest modules and selection profiles", () => {
    expect(content).toContain(
      "export { manifestModules, manifestSelectionProfiles, manifestProvenance } from './manifest-modules'",
    );
    expect(content).toContain("ManifestModuleMetadata");
    expect(content).toContain("ManifestSelectionProfile");
    expect(content).toContain("ManifestProvenanceMetadata");
    expect(content).toContain("ManifestPluginProvenance");
  });

  test("re-exports manifestTools", () => {
    expect(content).toContain("export { manifestTools } from './manifest-tools'");
    expect(content).toContain("export type { ManifestWebTool } from './manifest-tools'");
  });

  test("re-exports manifestTldrTools", () => {
    expect(content).toContain("export { manifestTldrTools } from './manifest-tldr'");
    expect(content).toContain("export type { ManifestTldrTool } from './manifest-tldr'");
  });

  test("re-exports manifestCommands", () => {
    expect(content).toContain("export { manifestCommands } from './manifest-commands'");
    expect(content).toContain("export type { ManifestCommand } from './manifest-commands'");
  });

  test("re-exports manifestLessonLinks", () => {
    expect(content).toContain(
      "export { manifestLessonLinks, lessonSlugByModuleId } from './manifest-lessons-index'",
    );
    expect(content).toContain("export type { ManifestLessonLink } from './manifest-lessons-index'");
  });

  test("re-exports the compatible-agent roster", () => {
    expect(content).toContain(
      "export { manifestAgents, defaultManifestAgents } from './manifest-agents'",
    );
    expect(content).toContain(
      "export type { ManifestAgent, ManifestAgentStatus } from './manifest-agents'",
    );
  });
});

describe("Compatible agent roster (#392)", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }
    manifest = parseResult.data;
  });

  test("covers every agent-category and agent-tagged module in the manifest", () => {
    const agentModuleIds = manifest.modules
      .filter((module) => resolveModuleCategory(module) === "agents" || module.tags?.includes("agent"))
      .map((module) => module.id)
      .sort();

    expect(
      buildAgentRoster(manifest)
        .map((entry) => entry.moduleId)
        .sort(),
    ).toEqual(agentModuleIds);
  });

  test("derives install status from the installer flags, not from agent metadata", () => {
    for (const entry of buildAgentRoster(manifest)) {
      const module = manifest.modules.find((candidate) => candidate.id === entry.moduleId);
      expect(module).toBeDefined();
      const expected = module!.tags?.includes("legacy")
        ? "legacy"
        : module!.enabled_by_default === true && module!.optional !== true
          ? "default"
          : "optional";
      expect(entry.status).toBe(expected);
    }
  });

  test("orders rows by status then module id so regeneration is stable", () => {
    const roster = buildAgentRoster(manifest);
    const rank = { default: 0, optional: 1, legacy: 2 } as const;
    const keys = roster.map((entry) => `${rank[entry.status]}:${entry.moduleId}`);

    expect(keys).toEqual([...keys].sort());
    expect(buildAgentRoster(manifest)).toEqual(roster);
  });

  test("renders one Markdown row per agent with no cell-breaking characters", () => {
    const roster = buildAgentRoster(manifest);
    const markdown = generateAgentRosterMarkdown(manifest);
    const rows = markdown
      .split("\n")
      .filter(
        (line) => line.startsWith("| ") && !line.startsWith("|---") && !line.startsWith("| Agent "),
      );

    expect(rows).toHaveLength(roster.length);
    for (const entry of roster) {
      expect(markdown).toContain(`\`${entry.moduleId}\``);
      expect(markdown).toContain(entry.displayName);
      expect(markdown).toContain(entry.docsUrl);
    }
    for (const row of rows) {
      // 7 columns between a leading and trailing pipe => 9 split parts, and no
      // cell may smuggle in an unescaped pipe or a raw newline.
      expect(row.split(/(?<!\\)\|/)).toHaveLength(9);
    }
  });

  test("both README regions match the manifest and re-rendering is a no-op", () => {
    const readme = readFileSync(resolve(PROJECT_ROOT, "README.md"), "utf-8");

    for (const [beginMarker, endMarker, body] of [
      [README_AGENT_ROSTER_BEGIN, README_AGENT_ROSTER_END, generateAgentRosterMarkdown(manifest)],
      [
        README_AGENT_SUMMARY_BEGIN,
        README_AGENT_SUMMARY_END,
        generateAgentRosterSummaryMarkdown(manifest),
      ],
    ] as const) {
      const begin = readme.indexOf(beginMarker);
      const end = readme.indexOf(endMarker);
      expect(begin).toBeGreaterThan(-1);
      expect(end).toBeGreaterThan(begin);
      expect(readme.slice(begin + beginMarker.length, end)).toBe(`\n${body}\n`);
    }

    const rendered = renderReadmeAgentRoster(readme, manifest);
    expect(rendered).toBe(readme);
    expect(renderReadmeAgentRoster(rendered, manifest)).toBe(readme);
  });

  test("the TL;DR summary counts every agent module by status", () => {
    const roster = buildAgentRoster(manifest);
    const summary = generateAgentRosterSummaryMarkdown(manifest);

    expect(summary).toContain(`${roster.length} module${roster.length === 1 ? "" : "s"}`);
    expect(summary.includes("\n")).toBe(false);
    for (const status of ["default", "optional", "legacy"] as const) {
      const group = roster.filter((entry) => entry.status === status);
      if (group.length === 0) continue;
      for (const entry of group) {
        expect(summary).toContain(entry.displayName);
      }
    }
  });

  test("README prose no longer undercounts the agent roster", () => {
    const readme = readFileSync(resolve(PROJECT_ROOT, "README.md"), "utf-8");

    expect(readme).not.toContain(
      "Three AI coding agents by default (Claude Code, Codex CLI, Antigravity CLI), plus optional OpenCode, oh-my-pi (omp), and Grok CLI",
    );
    expect(readme).toContain(generateAgentRosterSummaryMarkdown(manifest));
    for (const entry of buildAgentRoster(manifest)) {
      expect(readme).toContain(entry.moduleId);
    }
  });

  test("rejects a README without a usable generated region", () => {
    const summaryRegion = `${README_AGENT_SUMMARY_BEGIN}\n${README_AGENT_SUMMARY_END}`;
    const rosterRegion = `${README_AGENT_ROSTER_BEGIN}\n${README_AGENT_ROSTER_END}`;

    expect(() => renderReadmeAgentRoster("no markers here", manifest)).toThrow(/missing/i);
    expect(() => renderReadmeAgentRoster(summaryRegion, manifest)).toThrow(
      /missing the compatible-agents generated region/i,
    );
    expect(() => renderReadmeAgentRoster(rosterRegion, manifest)).toThrow(
      /missing the compatible-agents-summary generated region/i,
    );
    expect(() =>
      renderReadmeAgentRoster(
        `${summaryRegion}\n${README_AGENT_ROSTER_END}\n${README_AGENT_ROSTER_BEGIN}`,
        manifest,
      ),
    ).toThrow(/out of order/i);
    expect(() =>
      renderReadmeAgentRoster(
        `${summaryRegion}\n${README_AGENT_ROSTER_BEGIN}\n${rosterRegion}`,
        manifest,
      ),
    ).toThrow(/more than one/i);
    expect(() =>
      renderReadmeAgentRoster(
        `${summaryRegion}\n${rosterRegion}\n${README_AGENT_ROSTER_END}`,
        manifest,
      ),
    ).toThrow(/more than one/i);
  });

  test("replaces only the marked regions and keeps the surrounding prose", () => {
    const source = [
      "before",
      README_AGENT_SUMMARY_BEGIN,
      "stale summary",
      README_AGENT_SUMMARY_END,
      "middle",
      README_AGENT_ROSTER_BEGIN,
      "stale table",
      README_AGENT_ROSTER_END,
      "after",
      "",
    ].join("\n");
    const rendered = renderReadmeAgentRoster(source, manifest);

    expect(rendered.startsWith("before\n")).toBe(true);
    expect(rendered).toContain(`${README_AGENT_SUMMARY_END}\nmiddle\n`);
    expect(rendered.endsWith(`${README_AGENT_ROSTER_END}\nafter\n`)).toBe(true);
    expect(rendered).not.toContain("stale table");
    expect(rendered).not.toContain("stale summary");
    expect(renderReadmeAgentRoster(rendered, manifest)).toBe(rendered);
  });

  test("generated web roster carries every row plus the default subset", () => {
    const generated = generateWebAgents(manifest);
    const onDisk = readFileSync(resolve(WEB_GENERATED_DIR, "manifest-agents.ts"), "utf-8");

    expect(onDisk).toBe(generated);
    expect(generated).toContain("export interface ManifestAgent");
    expect(generated).toContain("export const defaultManifestAgents");
    for (const entry of buildAgentRoster(manifest)) {
      expect(generated).toContain(`moduleId: "${entry.moduleId}"`);
      expect(generated).toContain(`status: "${entry.status}"`);
    }
  });
});

describe("Web generation determinism", () => {
  test("running generator twice produces identical output", () => {
    // Read all generated web files
    const webFiles = [
      "manifest-tools.ts",
      "manifest-tldr.ts",
      "manifest-commands.ts",
      "manifest-lessons-index.ts",
      "manifest-web-index.ts",
    ];

    const firstRun: Record<string, string> = {};
    for (const filename of webFiles) {
      const filepath = resolve(WEB_GENERATED_DIR, filename);
      firstRun[filename] = readFileSync(filepath, "utf-8");
    }

    // The content should be stable (deterministic)
    // Since we just ran the generator, re-reading should give the same content
    for (const filename of webFiles) {
      const filepath = resolve(WEB_GENERATED_DIR, filename);
      const secondRead = readFileSync(filepath, "utf-8");
      expect(secondRead).toBe(firstRun[filename]);
    }
  });
});

describe("Web generation with current manifest (no web metadata)", () => {
  let manifest: Manifest;

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (parseResult.success && parseResult.data) {
      manifest = parseResult.data;
    }
  });

  test("generates empty arrays when no modules have web metadata", () => {
    const hasWebModules = manifest.modules.some((m) => m.web && m.web.visible !== false);

    // If no modules have web metadata, arrays should be empty
    if (!hasWebModules) {
      const toolsContent = readFileSync(resolve(WEB_GENERATED_DIR, "manifest-tools.ts"), "utf-8");
      // Empty array: no entries between [ and ];
      const toolsMatch = toolsContent.match(/manifestTools: ManifestWebTool\[\] = \[\s*\];/);
      expect(toolsMatch).not.toBeNull();
    }
  });

  test("web file count matches manifest web-visible modules", () => {
    const webVisibleCount = manifest.modules.filter((m) => m.web && m.web.visible !== false).length;

    const toolsContent = readFileSync(resolve(WEB_GENERATED_DIR, "manifest-tools.ts"), "utf-8");
    // Count entries by counting moduleId occurrences (each tool entry has exactly one)
    const entries = toolsContent.match(/moduleId: "/g);
    const entryCount = entries ? entries.length : 0;
    expect(entryCount).toBe(webVisibleCount);
  });
});

describe("agents.claude post-install link step", () => {
  function claudeLinkStep(): string {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }
    const step = parseResult.data.modules.find((module) => module.id === "agents.claude")
      ?.install[0];
    if (typeof step !== "string") throw new Error("agents.claude install step missing");
    return step;
  }

  // Lay out what `claude install` (the native installer) publishes:
  // ~/.local/bin/claude -> ~/.local/share/claude/versions/<ver>.
  function nativeLayoutHome(): string {
    const home = mkdtempSync(resolve(tmpdir(), "acfs-claude-link-"));
    const versions = resolve(home, ".local/share/claude/versions");
    mkdirSync(versions, { recursive: true });
    mkdirSync(resolve(home, ".local/bin"), { recursive: true });
    writeFileSync(resolve(versions, "9.9.9"), "#!/bin/sh\necho claude\n");
    chmodSync(resolve(versions, "9.9.9"), 0o755);
    symlinkSync(resolve(versions, "9.9.9"), resolve(home, ".local/bin/claude"));
    return home;
  }

  function runStep(home: string, binDir?: string): { status: number | null; links: string } {
    const linkLog = resolve(home, "link.log");
    const script = [
      `acfs_link_primary_bin_command() { printf '%s %s\\n' "$1" "$2" >> ${JSON.stringify(linkLog)}; }`,
      claudeLinkStep(),
    ].join("\n");
    const result = spawnSync("bash", ["-euo", "pipefail", "-c", script], {
      encoding: "utf8",
      env: { PATH: "/usr/bin:/bin", HOME: home, ...(binDir ? { ACFS_BIN_DIR: binDir } : {}) },
    });
    return {
      status: result.status,
      links: existsSync(linkLog) ? readFileSync(linkLog, "utf8") : "",
    };
  }

  test("accepts the native installer layout without relinking", () => {
    const home = nativeLayoutHome();
    expect(runStep(home)).toEqual({ status: 0, links: "" });
  });

  test("links a custom ACFS bin dir to the native launcher", () => {
    const home = nativeLayoutHome();
    const binDir = resolve(home, "acfs-bin");
    mkdirSync(binDir);
    expect(runStep(home, binDir)).toEqual({
      status: 0,
      links: `${resolve(home, ".local/bin/claude")} claude\n`,
    });
  });

  test("repoints a stale custom-bin link from the old layout to the native launcher", () => {
    const home = nativeLayoutHome();
    const legacy = resolve(home, ".claude/local/bin");
    mkdirSync(legacy, { recursive: true });
    writeFileSync(resolve(legacy, "claude"), "#!/bin/sh\necho old\n");
    chmodSync(resolve(legacy, "claude"), 0o755);
    const binDir = resolve(home, "acfs-bin");
    mkdirSync(binDir);
    symlinkSync(resolve(legacy, "claude"), resolve(binDir, "claude"));
    expect(runStep(home, binDir)).toEqual({
      status: 0,
      links: `${resolve(home, ".local/bin/claude")} claude\n`,
    });
  });

  test("links the legacy layout into the default bin dir when no native launcher exists", () => {
    const home = mkdtempSync(resolve(tmpdir(), "acfs-claude-link-"));
    const legacy = resolve(home, ".claude/local/bin");
    mkdirSync(legacy, { recursive: true });
    writeFileSync(resolve(legacy, "claude"), "#!/bin/sh\necho old\n");
    chmodSync(resolve(legacy, "claude"), 0o755);
    expect(runStep(home)).toEqual({ status: 0, links: `${resolve(legacy, "claude")} claude\n` });
  });

  test("still fails when no runnable claude exists anywhere", () => {
    const home = mkdtempSync(resolve(tmpdir(), "acfs-claude-link-"));
    expect(runStep(home).status).not.toBe(0);
  });
});

describe("stack.cass per-run installer TMPDIR cleanup", () => {
  // Runs the real generated module and shared private staging helper. Only
  // upstream verification/execution is stubbed; all filesystem checks are real.
  const harness = [
    "set -uo pipefail",
    'gen="$1"',
    'source "$2"',
    'umask "$TEST_UMASK"',
    `eval "$(sed -n '/^acfs_generated_system_binary_path()/,/^}$/p' "$gen")"`,
    `eval "$(sed -n '/^acfs_generated_install_stack_cass()/,/^}$/p' "$gen")"`,
    "acfs_require_contract() { return 0; }",
    "acfs_generated_ensure_selection() { return 0; }",
    "should_run_module() { return 0; }",
    "log_step() { :; }",
    "log_info() { :; }",
    "log_success() { :; }",
    'acfs_run_verification_heredoc() { [[ "$1" == target_user ]] && grep -Fxq "cass --help || cass --version"; }',
    "log_error() { printf 'ERROR %s\\n' \"$*\" >&2; }",
    "log_warn() { printf 'WARN %s\\n' \"$*\" >&2; }",
    // Record what the shared helper hands back so scenarios prove the exact
    // directory existed and is gone, not merely that nothing is left.
    'eval "real_$(declare -f acfs_prepare_installer_tmpdir)"',
    "acfs_prepare_installer_tmpdir() {",
    '  local made=""',
    '  made="$(real_acfs_prepare_installer_tmpdir "$@")" || return',
    '  printf "%s\\n" "$made" > "$TARGET_HOME/made-tmpdir"',
    '  printf "%s\\n" "$made"',
    "}",
    'run_as_target() { "$@"; }',
    'acfs_security_init() { [[ "$SCENARIO" != "setup" ]]; }',
    "declare -A KNOWN_INSTALLERS=([cass]='https://example.invalid/cass.sh')",
    "get_checksum() { printf '%064d\\n' 0; }",
    'verify_checksum() { : > "$TARGET_HOME/download-called"; [[ "$SCENARIO" != "checksum" ]] || return 1; printf "#!/bin/bash\\n"; }',
    'acfs_security_mktemp() { mktemp "$TARGET_HOME/staged.XXXXXX"; }',
    '_acfs_remove_temp_files() { rm -f -- "$@"; }',
    "run_as_target_runner() {",
    '  local tmp="${2#TMPDIR=}"',
    '  printf "%s\\n" "$tmp" > "$TARGET_HOME/seen-tmpdir"',
    '  stat -c "%a" "$TARGET_HOME/.cache" "$TARGET_HOME/.cache/acfs" "$TARGET_HOME/.cache/acfs/installer-tmp" "$tmp" > "$TARGET_HOME/seen-modes"',
    '  [[ -d "$tmp" ]] && : > "$tmp/build-artifact"',
    '  [[ "$SCENARIO" != "runner" ]] || return 7',
    "}",
    'if [[ "$SCENARIO" == "escape" ]]; then',
    '  acfs_prepare_installer_tmpdir() { mkdir -p "$TARGET_HOME/victim"; printf "%s\\n" "$TARGET_HOME/victim"; }',
    "fi",
    'if [[ "$SCENARIO" == "rm-missing" ]]; then',
    "  eval \"real_$(declare -f acfs_generated_system_binary_path)\"",
    '  acfs_generated_system_binary_path() { [[ "$1" != "rm" ]] || return 1; real_acfs_generated_system_binary_path "$@"; }',
    "fi",
    "status=0",
    "acfs_generated_install_stack_cass || status=$?",
    'umask > "$TARGET_HOME/final-umask"',
    'printf "status=%s reason=%s\\n" "$status" "${ACFS_LAST_MODULE_FAILURE_REASON:-}"',
  ].join("\n");

  function runCass(scenario: string, mask = "022", fresh = false, legacyParents = false) {
    const home = mkdtempSync(resolve(tmpdir(), scenario === "spaces" ? "acfs cass tmpdir-" : "acfs-cass-tmpdir-"));
    const parent = resolve(home, ".cache/acfs/installer-tmp");
    const sibling = resolve(parent, "cass.KEEP01");
    if (!fresh) {
      mkdirSync(sibling, { recursive: true });
      writeFileSync(resolve(sibling, "other-run"), "x");
    }
    if (legacyParents) {
      chmodSync(resolve(home, ".cache/acfs"), 0o775);
      chmodSync(parent, 0o775);
    }
    if (scenario === "unsafe-cache") chmodSync(resolve(home, ".cache"), 0o775);
    const result = spawnSync("bash", ["-c", harness, "_", resolve(GENERATED_DIR, "install_stack.sh"), resolve(PROJECT_ROOT, "scripts/lib/security.sh")], {
      encoding: "utf8",
      env: { PATH: "/usr/bin:/bin", HOME: home, TARGET_HOME: home, SCENARIO: scenario, TEST_UMASK: mask },
    });
    const readMarker = (name: string) => {
      const file = resolve(home, name);
      return existsSync(file) ? readFileSync(file, "utf8").trim() : "";
    };
    return {
      home,
      parent,
      sibling,
      made: readMarker("made-tmpdir"),
      seen: readMarker("seen-tmpdir"),
      modes: readMarker("seen-modes").split("\n").filter(Boolean).map((mode) => parseInt(mode, 8)),
      finalUmask: readMarker("final-umask"),
      downloaded: existsSync(resolve(home, "download-called")),
      stdout: result.stdout,
      stderr: result.stderr,
    };
  }

  function expectOnlyThisRunRemoved(run: ReturnType<typeof runCass>) {
    expect(run.made.startsWith(`${run.parent}/cass.`)).toBe(true);
    expect(run.made).not.toBe(run.sibling);
    expect(existsSync(run.made)).toBe(false);
    expect(readdirSync(run.parent)).toEqual(["cass.KEEP01"]);
    expect(existsSync(resolve(run.sibling, "other-run"))).toBe(true);
  }

  test("removes the run's TMPDIR after a successful install and keeps success", () => {
    const run = runCass("success");
    expect(run.stdout).toMatch(/^status=0 reason=$/m);
    expect(run.seen).toBe(run.made);
    expectOnlyThisRunRemoved(run);
  });

  test("removes the run's TMPDIR after a checksum failure and keeps the reason", () => {
    const run = runCass("checksum");
    expect(run.stdout).toMatch(/^status=[1-9]\d* reason=checksum$/m);
    expect(run.seen).toBe("");
    expectOnlyThisRunRemoved(run);
  });

  test("removes the run's TMPDIR after an installer failure and keeps the reason", () => {
    const run = runCass("runner");
    expect(run.stdout).toMatch(/^status=[1-9]\d* reason=installer execution$/m);
    expect(run.seen).toBe(run.made);
    expectOnlyThisRunRemoved(run);
  });

  test("refuses setup failure before creating a TMPDIR or downloading", () => {
    const run = runCass("setup");
    expect(run.stdout).toMatch(/^status=[1-9]\d* reason=environment setup$/m);
    expect(run.made).toBe("");
    expect(run.seen).toBe("");
    expect(run.downloaded).toBe(false);
    expect(readdirSync(run.parent)).toEqual(["cass.KEEP01"]);
    expect(existsSync(resolve(run.sibling, "other-run"))).toBe(true);
  });

  test("never deletes an escaped directory returned by the staging helper", () => {
    const run = runCass("escape");
    expect(run.stdout).toMatch(/^status=[1-9]\d* reason=environment setup$/m);
    expect(run.seen).toBe("");
    expect(existsSync(resolve(run.home, "victim"))).toBe(true);
    expect(existsSync(resolve(run.sibling, "other-run"))).toBe(true);
  });

  for (const mask of ["002", "022"]) {
    test(`fresh generated install creates a private ancestry under umask ${mask}`, () => {
      const run = runCass("success", mask, true);
      expect(run.stdout, run.stderr).toMatch(/^status=0 reason=$/m);
      expect(run.modes).toEqual([0o700, 0o700, 0o700, 0o700]);
      expect(run.finalUmask).toBe(`0${mask}`);
      expect(run.seen).toBe(run.made);
      expect(existsSync(run.made)).toBe(false);
      expect(readdirSync(run.parent)).toEqual([]);
    });

    test(`generated install safely tightens legacy owned 0775 parents under umask ${mask}`, () => {
      const run = runCass("success", mask, false, true);
      expect(run.stdout, run.stderr).toMatch(/^status=0 reason=$/m);
      expect(run.modes).toHaveLength(4);
      expect(run.modes.every((mode) => (mode & 0o022) === 0)).toBe(true);
      expect(run.modes[3]).toBe(0o700);
      expect(run.stderr).toContain(resolve(run.home, ".cache/acfs"));
      expect(run.finalUmask).toBe(`0${mask}`);
      expectOnlyThisRunRemoved(run);
    });
  }

  test("refuses a shared writable cache before downloads and reports its exact component", () => {
    const run = runCass("unsafe-cache", "002");
    expect(run.stdout).toMatch(/^status=[1-9]\d* reason=environment setup$/m);
    expect(run.made).toBe("");
    expect(run.seen).toBe("");
    expect(run.downloaded).toBe(false);
    expect(run.stderr).toContain(resolve(run.home, ".cache"));
    expect(lstatSync(resolve(run.home, ".cache")).mode & 0o777).toBe(0o775);
    expect(existsSync(resolve(run.sibling, "other-run"))).toBe(true);
  });

  test("preserves quoted target-home paths containing spaces", () => {
    const run = runCass("spaces", "002", true);
    expect(run.stdout, run.stderr).toMatch(/^status=0 reason=$/m);
    expect(run.seen).toBe(run.made);
    expect(run.modes).toEqual([0o700, 0o700, 0o700, 0o700]);
    expect(run.finalUmask).toBe("0002");
    expect(existsSync(run.made)).toBe(false);
  });

  test("a cleanup problem warns without changing the install result", () => {
    const run = runCass("rm-missing");
    expect(run.stdout).toMatch(/^status=0 reason=$/m);
    expect(run.stderr).toContain("trusted rm not found; leaving installer TMPDIR");
    expect(run.seen).toBe(run.made);
    expect(existsSync(resolve(run.made, "build-artifact"))).toBe(true);
  });
});

describe("apt-only modules on non-apt distro families (#477)", () => {
  let manifest: Manifest;

  // Modules whose install calls apt-get but falls back to a non-apt path when
  // apt is unavailable, so they need no gate. Each entry must say why.
  const APT_WITH_NON_APT_FALLBACK = new Map([
    ["tools.lazygit", "falls back to the pinned upstream release binary"],
  ]);
  const APT_GATE_COMMAND =
    'command -v apt-get >/dev/null 2>&1 && [[ "${ACFS_DISTRO_FAMILY:-ubuntu}" != arch ]]';
  const APT_GATED_MODULES = [
    "base.system",
    "cli.modern",
    "db.postgres18",
    "lang.go",
    "network.tailscale",
    "shell.zsh",
    "tools.vault",
  ];

  beforeAll(() => {
    const parseResult = parseManifestFile(MANIFEST_PATH);
    if (!parseResult.success || !parseResult.data) {
      throw new Error(`Failed to parse manifest: ${parseResult.error?.message}`);
    }
    manifest = parseResult.data;
  });

  function usesApt(module: Module): boolean {
    return /\bapt-get\b|\/etc\/apt\/|\bacfs_apt_module_install\b/.test(module.install.join("\n"));
  }

  function generatedFunction(categoryScript: string, moduleId: string): string {
    const start = categoryScript.indexOf(`\n${toGeneratedFunctionName(moduleId)}() {\n`);
    expect(start, moduleId).toBeGreaterThanOrEqual(0);
    return categoryScript.slice(start, categoryScript.indexOf("\n}\n", start));
  }

  test("every module that installs with apt refuses non-apt systems up front", () => {
    const gated: string[] = [];
    for (const module of manifest.modules) {
      if (module.generated === false || !usesApt(module)) continue;
      if (APT_WITH_NON_APT_FALLBACK.has(module.id)) continue;
      // families excluding arch would also keep it off Arch, but these modules'
      // tools are needed there; only their install path is apt-specific.
      expect(module.pre_install_check?.command, module.id).toBe(APT_GATE_COMMAND);
      // The refusal names the manual route instead of a dead end. PostgreSQL
      // has no manual route: its installed check only recognizes the Ubuntu
      // packages, so it points Arch at the default installer path instead.
      expect(module.pre_install_check?.skip_message, module.id).toMatch(
        module.id === "db.postgres18"
          ? /On Arch, run the installer without --only\/--skip: its default path installs and initializes PostgreSQL with pacman$/
          : /Install .+ with your package manager instead \(Arch: sudo pacman -S --needed [^)]+\), then re-run$/,
      );
      gated.push(module.id);
    }
    expect(gated.sort()).toEqual(APT_GATED_MODULES);
    for (const id of APT_WITH_NON_APT_FALLBACK.keys()) {
      const module = manifest.modules.find((candidate) => candidate.id === id);
      expect(module && usesApt(module), `${id} no longer uses apt; drop it from the allowlist`).toBe(
        true,
      );
    }
  });

  test("the generated gate runs before the first install command", () => {
    const checked: string[] = [];
    for (const module of manifest.modules) {
      if (module.pre_install_check?.command !== APT_GATE_COMMAND) continue;
      checked.push(module.id);
      const category = resolveModuleCategory(module);
      const body = generatedFunction(
        readFileSync(resolve(GENERATED_DIR, `install_${category}.sh`), "utf-8"),
        module.id,
      );
      const delimiter = `INSTALL_${module.id.replace(/\./g, "_").toUpperCase()}`;
      const gateAt = body.indexOf(`<<'${delimiter}_PRE_INSTALL_CHECK'\n${APT_GATE_COMMAND}\n`);
      const installAt = body.indexOf(`<<'${delimiter}'\n`);
      expect(gateAt, module.id).toBeGreaterThan(0);
      expect(installAt, module.id).toBeGreaterThan(gateAt);
      // Everything before the gate block is selection bookkeeping, never apt
      // or /etc/apt (network.tailscale wrote its apt source before failing).
      const gateBlockAt = body.lastIndexOf('    if [[ "${DRY_RUN:-false}" = "true" ]]; then\n', gateAt);
      expect(gateBlockAt, module.id).toBeGreaterThan(0);
      expect(body.slice(0, gateBlockAt), module.id).not.toMatch(/apt-get|\/etc\/apt/);
    }
    expect(checked.sort()).toEqual(APT_GATED_MODULES);
  });

  test("system packages come from root before the tool's own installer runs", () => {
    const mdwb = generateCategoryScript(manifest, "tools").split("\nacfs_generated_install_utils_mdwb() {\n")[1] ?? "";
    const rootAt = mdwb.indexOf("run_as_root_shell <<'INSTALL_UTILS_MDWB'\n");
    const recipeAt = mdwb.indexOf(
      '\n[[ "${ACFS_DISTRO_FAMILY:-ubuntu}" == arch ]] || acfs_apt_module_install utils.mdwb\nINSTALL_UTILS_MDWB\n',
    );
    expect(rootAt).toBeGreaterThan(0);
    expect(recipeAt).toBeGreaterThan(rootAt);
    expect(mdwb.indexOf("run_as_target_runner 'bash'")).toBeGreaterThan(recipeAt);
  });

  test("a module declared for other distro families skips before installing", () => {
    const srps = manifest.modules.find((module) => module.id === "stack.srps");
    if (!srps) throw new Error("stack.srps not found");
    expect(srps.families).toEqual(["ubuntu"]);

    for (const script of [
      generateCategoryScript(manifest, "stack"),
      readFileSync(resolve(GENERATED_DIR, "install_stack.sh"), "utf-8"),
    ]) {
      const body = generatedFunction(script, "stack.srps");
      const guardAt = body.indexOf('    case "${ACFS_DISTRO_FAMILY:-ubuntu}" in\n        ubuntu) ;;\n');
      expect(guardAt).toBeGreaterThan(body.indexOf("should_run_module"));
      expect(body.indexOf('log_step "Installing stack.srps"')).toBeGreaterThan(guardAt);
      expect(body.indexOf("verified_installer")).toBeGreaterThan(guardAt);
      expect(body).toContain(
        'log_info "Skipping stack.srps (not supported on the ${ACFS_DISTRO_FAMILY:-ubuntu} distro family; supported: ubuntu)"',
      );
    }

    // A module with no families declaration applies everywhere: no guard.
    const cass = generatedFunction(generateCategoryScript(manifest, "stack"), "stack.cass");
    expect(cass).not.toContain("ACFS_DISTRO_FAMILY");
  });
});


describe("uv archive verification prerequisite", () => {
  // Exercise the actual runners and producers. Only network staging, host
  // capacity, and the env transport are fixtures; the guard stays unchanged.
  // Retain every fixture tree for inspection.
  const helperPath = process.env.ACFS_UV_PREREQ_TEST_HELPERS
    || resolve(PROJECT_ROOT, "scripts/lib/install_helpers.sh");
  const legacyPath = process.env.ACFS_UV_PREREQ_TEST_INSTALL
    || resolve(PROJECT_ROOT, "install.sh");
  const generatedPath = process.env.ACFS_UV_PREREQ_TEST_GENERATED
    || resolve(GENERATED_DIR, "install_lang.sh");
  const legacySource = readFileSync(legacyPath, "utf8");
  const generatedSource = readFileSync(generatedPath, "utf8");

  function shellQuote(value: string): string {
    return "'" + value.replaceAll("'", "'\\''") + "'";
  }

  function shellFunction(source: string, name: string, subshell = false): string {
    const marker = "\n" + name + "() " + (subshell ? "(" : "{") + "\n";
    const start = source.indexOf(marker);
    if (start < 0) throw new Error("Missing real function: " + name);
    const endMarker = subshell ? "\n)\n" : "\n}\n";
    const end = source.indexOf(endMarker, start + marker.length);
    if (end < 0) throw new Error("Unterminated real function: " + name);
    return source.slice(start + 1, end + endMarker.length);
  }

  type Runner = "helper" | "legacy";
  type Mode = "working" | "missing" | "failing" | "incorrect";
  type Surface = "generated" | "legacy" | "direct" | "options" | "hook";
  function runFixture(runner: Runner, mode: Mode, surface: Surface,
                      tool = "uv", inlineEnv = false) {
    const root = mkdtempSync(resolve(tmpdir(), "acfs-uv-prerequisite-"));
    const targetBin = resolve(root, "target-bin");
    const callerBin = resolve(root, "caller-bin");
    mkdirSync(targetBin);
    mkdirSync(callerBin);
    // Multicall coreutils dispatches by argv[0] and rejects the fixture alias.
    // Forward through env's real name without changing argv or installer stdin.
    writeFileSync(resolve(targetBin, "fixture_env"), '#!/bin/sh\nexec /usr/bin/env "$@"\n', { mode: 0o755 });
    symlinkSync("/usr/bin/sha256sum", resolve(callerBin, "sha256sum"));
    const verifier = {
      working: "/usr/bin/sha256sum",
      missing: "",
      failing: "/usr/bin/false",
      incorrect: "/usr/bin/md5sum",
    }[mode];
    if (verifier) symlinkSync(verifier, resolve(targetBin, "sha256sum"));
    const body = [
      'printf "installer-started|%s|%s\\n" "$1" "${2:-}"',
      'printf "target-path=%s\\n" "$PATH"',
      'printf "hooks=%s|%s\\n" "${BASH_ENV:-unset}" "${ENV:-unset}"',
      'printf "inline-env=%s\\n" "${RU_NON_INTERACTIVE:-unset}"',
      'if [ "${3:-}" = "--fixture-exit-23" ]; then exit 23; fi',
      'exit 0',
      "",
    ].join("\n");
    const fixture = resolve(root, "installer.sh");
    writeFileSync(fixture, body);
    chmodSync(fixture, 0o444);
    const hook = resolve(root, "untrusted-hook.sh");
    writeFileSync(hook, 'printf "UNTRUSTED-HOOK\\n"\n');
    const sourceLines = ['source ' + shellQuote(helperPath)];
    if (runner === "legacy") {
      sourceLines.push(
        shellFunction(legacySource, "_acfs_clean_runner_env_allowed"),
        shellFunction(legacySource, "_acfs_validate_clean_runner_command"),
        shellFunction(legacySource, "run_as_target"),
        shellFunction(legacySource, "run_as_target_runner", true),
      );
    }
    const program = [
      "set -euo pipefail",
      ...sourceLines,
      shellFunction(legacySource, "acfs_run_verified_upstream_script_as_target_with_env"),
      shellFunction(generatedSource, "acfs_generated_install_lang_" + (tool === "uv" ? "uv" : "rust")),
      'TARGET_USER="$(/usr/bin/id -un)"',
      'TARGET_HOME="$FIXTURE_ROOT"',
      'fixture_env() {',
      '  local -a argv=("$@")',
      '  local index',
      '  for index in "${!argv[@]}"; do',
      '    case "${argv[index]}" in',
      '      -i) ;;',
      '      PATH=*) argv[index]="PATH=$FIXTURE_BIN" ;;',
      '      *=*) ;;',
      '      *) break ;;',
      '    esac',
      '  done',
      '  /usr/bin/env "${argv[@]}"',
      '}',
      'fixture_df() { printf "Filesystem 1024-blocks Used Available Capacity Mounted on\\nfixture 8000000 0 8000000 0%% /tmp\\n"; }',
      '_acfs_system_binary_path() {',
      '  case "$1" in',
      '    env) printf "fixture_env\\n" ;;',
      '    df) printf "fixture_df\\n" ;;',
      '    *) [[ -x "/usr/bin/$1" ]] && printf "/usr/bin/%s\\n" "$1" ;;',
      '  esac',
      '}',
      'acfs_early_system_binary_path() { _acfs_system_binary_path "$@"; }',
      'acfs_early_resolve_current_user() { _acfs_resolve_current_user; }',
      'acfs_early_getent_passwd_entry() { _acfs_getent_passwd_entry "$@"; }',
      'acfs_home_for_user() { _acfs_resolve_target_home "$@"; }',
      'acfs_generated_system_binary_path() { _acfs_system_binary_path "$@"; }',
      'log_error() { printf "ERROR: %s\\n" "$*" >&2; }',
      'log_warn() { printf "WARN: %s\\n" "$*" >&2; }',
      'log_info() { :; }; log_step() { :; }; log_success() { :; }; log_detail() { :; }',
      'acfs_require_contract() { :; }; acfs_generated_ensure_selection() { :; }; should_run_module() { :; }',
      'run_as_target_shell() { /bin/cat >/dev/null; }',
      'acfs_run_verification_heredoc() { /bin/cat >/dev/null; }',
      'acfs_security_init() { :; }; acfs_load_upstream_checksums() { :; }',
      'declare -A KNOWN_INSTALLERS=([uv]="https://fixture.invalid/uv.sh" [rust]="https://fixture.invalid/rust.sh")',
      'declare -A ACFS_UPSTREAM_URLS=([uv]="https://fixture.invalid/uv.sh" [rust]="https://fixture.invalid/rust.sh")',
      'declare -A ACFS_UPSTREAM_SHA256=([uv]="$EXPECTED_HASH" [rust]="$EXPECTED_HASH")',
      'get_checksum() { printf "%s\\n" "$EXPECTED_HASH"; }',
      'verify_fixture() {',
      '  local digest',
      '  if [[ -x /usr/bin/shasum ]]; then',
      '    digest="$(/usr/bin/shasum -a 256 "$FIXTURE_SCRIPT")" || return',
      '  else',
      '    digest="$(/usr/bin/sha256sum "$FIXTURE_SCRIPT")" || return',
      '  fi',
      '  [[ "${digest%% *}" == "$EXPECTED_HASH" ]] || return 1',
      '  printf "outer-verification-passed\\n" >&2',
      '}',
      'verify_checksum() { verify_fixture || return; /bin/cat "$FIXTURE_SCRIPT"; }',
      'acfs_security_mktemp() { printf "%s/staged-installer.sh\\n" "$FIXTURE_ROOT"; }',
      'acfs_stage_verified_installer() { verify_fixture || return; printf -v "$1" "%s" "$FIXTURE_SCRIPT"; }',
      '_acfs_remove_temp_files() { :; }',
      // Poison the caller after Bash starts; a real env-i child must not
      // inherit these functions or startup hooks, or the caller-only PATH.
      'sha256sum() { printf "POISONED-FUNCTION\\n"; return 0; }',
      'export -f sha256sum',
      'export BASH_ENV="$FIXTURE_HOOK" ENV="$FIXTURE_HOOK"',
      'case "$SURFACE" in',
      '  generated) acfs_generated_install_lang_' + (tool === "uv" ? "uv" : "rust") + ' ;;',
      '  legacy) acfs_run_verified_upstream_script_as_target_with_env "$FIXTURE_TOOL" sh "$INLINE_ENV" "argument with spaces" "--literal" ;;',
      '  direct) run_as_target_runner --acfs-require-sha256sum sh -s -- "argument with spaces" "--literal" --fixture-exit-23 < "$FIXTURE_SCRIPT" ;;',
      '  options) run_as_target_runner --acfs-require-sha256sum sh -c "printf installer-started" ;;',
      '  hook) run_as_target_runner --acfs-require-sha256sum env "BASH_ENV=$FIXTURE_HOOK" sh "$FIXTURE_SCRIPT" ;;',
      'esac',
    ].join("\n");
    const result = spawnSync("/bin/bash", ["--noprofile", "--norc", "-c", program], {
      cwd: root,
      encoding: "utf8",
      timeout: 10000,
      env: {
        HOME: root, PATH: callerBin + ":/usr/bin:/bin", TERM: "dumb",
        FIXTURE_ROOT: root, FIXTURE_BIN: targetBin, FIXTURE_SCRIPT: fixture,
        FIXTURE_HOOK: hook, EXPECTED_HASH: createHash("sha256").update(body).digest("hex"),
        FIXTURE_TOOL: tool, SURFACE: surface,
        INLINE_ENV: inlineEnv ? "RU_NON_INTERACTIVE=1" : "",
      },
    });
    if (result.error) throw result.error;
    expect(result.stdout + result.stderr).not.toContain("UNTRUSTED-HOOK");
    expect(result.stdout + result.stderr).not.toContain("POISONED-FUNCTION");
    return { ...result, root, targetBin };
  }

  for (const runner of ["helper", "legacy"] as const) {
    for (const surface of ["generated", "legacy"] as const) {
      for (const mode of ["missing", "failing", "incorrect"] as const) {
        test(runner + " " + surface + " rejects " + mode + " target verifier", () => {
          const result = runFixture(runner, mode, surface);
          expect(result.stderr).toContain("outer-verification-passed");
          expect(result.status).not.toBe(0);
          expect(result.stderr).toContain("working sha256sum is required");
          expect(result.stdout).not.toContain("installer-started");
        });
      }

      test(runner + " " + surface + " executes with a working target verifier", () => {
        const result = runFixture(runner, "working", surface);
        expect(result.status, result.stderr).toBe(0);
        expect(result.stdout).toContain("installer-started");
        expect(result.stdout).toContain("target-path=" + result.targetBin);
        expect(result.stdout).toContain("hooks=unset|unset");
      });

      test(runner + " " + surface + " leaves other installers unchanged", () => {
        const result = runFixture(runner, "missing", surface, "rust");
        expect(result.status, result.stderr).toBe(0);
        expect(result.stdout).toContain("installer-started");
      });
    }

    test(runner + " preserves stdin, argument boundaries, and installer status", () => {
      const result = runFixture(runner, "working", "direct");
      expect(result.status, result.stderr).toBe(23);
      expect(result.stdout).toContain("installer-started|argument with spaces|--literal");
    });

    test(runner + " keeps accepted inline environment after the prerequisite", () => {
      const result = runFixture(runner, "working", "legacy", "uv", true);
      expect(result.status, result.stderr).toBe(0);
      expect(result.stdout).toContain("inline-env=1");
    });

    for (const surface of ["options", "hook"] as const) {
      test(runner + " does not weaken validation for " + surface, () => {
        const result = runFixture(runner, "working", surface);
        expect(result.status).not.toBe(0);
        expect(result.stdout).not.toContain("installer-started");
        expect(result.stderr).toContain(surface === "options"
          ? "regular, non-symlink absolute script file"
          : "unapproved clean runner environment variable: BASH_ENV");
      });
    }
  }
});
