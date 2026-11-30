/** Production Bash JSON serialization, with controlled checks rather than live host probes. */
import { strict as assert } from "node:assert";
import { execFileSync } from "node:child_process";
import { webcrypto } from "node:crypto";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { test } from "node:test";
import { runInNewContext } from "node:vm";
import { productionBash, withGnuCoreutils } from "./test-support/production-shell";

const require = createRequire(import.meta.url);
const ts = require("typescript");
const cjs = { exports: {} };
runInNewContext(
  ts.transpileModule(readFileSync(new URL("./doctorReport.ts", import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText,
  { module: cjs, exports: cjs.exports, crypto: webcrypto, TextDecoder },
);
const reader = cjs.exports;

// The override is a test-only seam for running a fetched emitter snapshot in a
// partial checkout. The default always reads the repository's real doctor.sh.
const source = readFileSync(
  process.env.ACFS_DOCTOR_TEST_SOURCE ?? new URL("../../../scripts/lib/doctor.sh", import.meta.url),
  "utf8",
);
const start = source.indexOf("print_json() {");
const end = source.indexOf("\n# Main\n", start);
assert.ok(start >= 0 && end > start, "the actual print_json function must be present");
const emitter = source.slice(start, end);
const quote = (value) => `'${value.replaceAll("'", "'\\''")}'`;

test("maps actual Doctor check IDs to the same modules as the Bash producer", async () => {
  const ownership = source.match(/^doctor_check_module_id\(\) \{[\s\S]*?^\}/m)?.[0];
  assert.ok(ownership, "the production ownership resolver must be present");
  const generated = readFileSync(
    new URL("../../../scripts/generated/doctor_checks.sh", import.meta.url), "utf8",
  );
  const manifestChecks = generated.match(/^declare -a MANIFEST_CHECKS=\([\s\S]*?^\)/m)?.[0];
  assert.ok(manifestChecks, "the canonical generated check table must be present");
  const manifestCjs = { exports: {} };
  runInNewContext(ts.transpileModule(readFileSync(
    new URL("./generated/manifest-modules.ts", import.meta.url), "utf8",
  ), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText, { module: manifestCjs, exports: manifestCjs.exports });
  const known = manifestCjs.exports.manifestModules.map((module) => module.id);
  // Inventory literal IDs used by the current producer, including multiline
  // deep-check calls. No verify/install command from the table is executed.
  const emittedIds = [...new Set([
    ...[...source.matchAll(
      /"((?:identity|workspace|shell|config|path|tool|bun|agent|cloud|stack|symlink|updates|util|deep|services)\.[a-z0-9_.]+)"/g,
    )].map((match) => match[1]),
    // This check uses an unquoted literal in the Bash call site.
    "identity.acfs_sudo_policy",
    // Service check IDs are assembled dynamically by the producer.
    "services.binary_drift.agent_mail",
    "services.binary_drift.cm",
    ...["claude", "codex", "antigravity", "gemini", "vercel", "supabase", "wrangler"].map((service) => `credential.source.${service}`),
    "services.binary_drift.cass",
  ])];
  const rows = execFileSync(productionBash, ["-p", "-s", "--", ...emittedIds], {
    input: [
      "set -euo pipefail",
      manifestChecks,
      ownership,
      'for entry in "${MANIFEST_CHECKS[@]}"; do set -- "$@" "${entry%%\t*}"; done',
      'for id in "$@"; do',
      '  module="$(doctor_check_module_id "$id")" || continue',
      '  printf "%s\\t%s\\n" "$id" "$module"',
      "done",
    ].join("\n"),
    env: { PATH: withGnuCoreutils("/usr/bin:/bin"), LANG: "C.UTF-8", TZ: "UTC" },
    timeout: 10000,
  }).toString().trim().split("\n").map((row) => row.split("\t"));
  assert.ok(rows.length > known.length, "exercise both generated checks and legacy aliases");
  assert.ok(rows.some(([id, module]) =>
    id === "identity.acfs_sudo_policy" && module === "users.ubuntu"),
  "the managed Safe-mode sudo check must belong to user setup");
  for (const [id, module] of [
    ["credential.source.antigravity", "agents.antigravity"],
    ["services.binary_drift.agent_mail", "stack.mcp_agent_mail"],
    ["services.binary_drift.cm", "stack.cm"],
    ["services.binary_drift.cass", "stack.cass"],
  ]) {
    assert.ok(
      rows.some(([actualId, actualModule]) =>
        actualId === id && actualModule === module),
      `${id} must map to ${module}`,
    );
  }
  const mismatches = [];
  for (const [id, module] of rows) {
    assert.ok(known.includes(module), `${id} must have an actual manifest owner`);
    const bytes = Buffer.from(JSON.stringify({
      acfs_version: "0.10.0",
      timestamp: "2026-11-14T12:00:00Z",
      mode: "safe",
      deep_mode: true,
      user: "fixture-user",
      os: { id: "ubuntu", version: "26.04" },
      checks: [{ id, status: "fail", label: "PRIVATE", details: "PRIVATE", fix: null }],
      summary: { pass: 0, warn: 0, fail: 1, skip: 0 },
    }));
    const value = await reader.reviewDoctorReportFile(new Blob([bytes]), {
      host: "203.0.113.7",
      username: "fixture-user",
      mode: "safe",
      installerCommand: "fixture-installer",
      manifestSha256: "a".repeat(64),
      checksumsYamlSha256: "b".repeat(64),
      selectedModuleIds: known,
      knownModuleIds: known,
    }, Date.parse("2026-11-14T12:00:00Z"));
    const result = value.modules.find((entry) => entry.id === module);
    if (result?.counts.fail !== 1 || result.checkCount !== 1 || value.unmapped.fail !== 0)
      mismatches.push(`${id} -> ${module}: ${result?.status ?? "missing"}`);
    assert.equal(value.needsAttention, true);
  }
  assert.deepEqual(mismatches, []);
});

for (const deep of [false, true]) {
  test(`accepts actual print_json output with mixed check results (deep=${deep})`, async () => {
    const checks = [
      { id: "tool.bun", status: "pass" },
      { id: "agent.claude", status: "fail" },
      { id: "agent.codex", status: "skip" },
      { id: "deep.cloud.gh_auth", status: "timeout" },
      { id: "updates.holds", status: "warn" },
    ].map((check) => ({
      ...check,
      label: 'PRIVATE "label"',
      details: "PRIVATE path\nsecond line",
      fix: "do-not-run --private-value",
    }));
    const script = [
      "set -euo pipefail",
      'NODE_BINARY="$1"',
      `json_escape() { printf '%s' "$1" | "$NODE_BINARY" -e 'let text="";process.stdin.on("data",chunk=>text+=chunk);process.stdin.on("end",()=>process.stdout.write(JSON.stringify(text).slice(1,-1)));'; }`,
      `_acfs_doctor_resolve_current_user() { printf 'fixture-user'; }`,
      "ACFS_VERSION=0.9.0",
      "ACFS_MODE=safe",
      `DEEP_MODE=${deep}`,
      "FIX_MODE=false",
      "PASS_COUNT=1",
      "FAIL_COUNT=1",
      "SKIP_COUNT=1",
      "WARN_COUNT=2",
      "DEEP_PASS_COUNT=0",
      "DEEP_FAIL_COUNT=0",
      "DEEP_WARN_COUNT=1",
      "DEEP_CHECK_ELAPSED=1",
      `JSON_CHECKS=(${checks.map((check) => quote(JSON.stringify(check))).join(" ")})`,
      emitter,
      "print_json",
    ].join("\n");
    const bytes = execFileSync(productionBash, ["-p", "-s", "--", process.execPath], {
      input: script,
      env: { PATH: withGnuCoreutils("/usr/bin:/bin"), LANG: "C.UTF-8", TZ: "UTC" },
      timeout: 10000,
    });
    const raw = JSON.parse(bytes.toString());
    assert.equal(raw.deep_mode, deep);
    assert.equal(raw.fixes, undefined);
    assert.equal(raw.summary.warn, 2);
    assert.equal(raw.deep_summary !== undefined, deep);
    const value = await reader.reviewDoctorReportFile(new Blob([bytes]), {
      host: "203.0.113.7",
      username: "fixture-user",
      mode: "safe",
      installerCommand: "fixture-installer",
      manifestSha256: "a".repeat(64),
      checksumsYamlSha256: "b".repeat(64),
      selectedModuleIds: ["lang.bun", "agents.claude"],
      knownModuleIds: ["lang.bun", "agents.claude", "agents.codex"],
    });
    assert.equal(value.modules[0].status, "pass");
    assert.equal(value.modules[1].status, "fail");
    assert.equal(value.unmapped.timeout, 1);
    assert.equal(value.unmapped.warn, 1);
    assert.equal(value.outsideSelection.skip, 1);
    assert.equal(value.userMatches, true);
    assert.equal(value.totals.timeout, 1);
    assert.equal(value.totals.warn, 1);
    assert.ok(!JSON.stringify(value).includes("PRIVATE"));
    assert.ok(!JSON.stringify(value).includes("do-not-run"));
  });
}

test("accepts actual Agent Mail drift output and maps it to the selected module", async () => {
  const functionNames = [
    "doctor_check_module_id",
    "doctor_skip_unselected_check",
    "check_skipped",
    "check",
    "check_with_timeout_status",
    "check_service_binary_drift",
  ];
  const functions = functionNames.map((name) => {
    const definition = source.match(
      new RegExp(`^${name}\\(\\) \\{[\\s\\S]*?^\\}`, "m"),
    )?.[0];
    assert.ok(definition, `the production ${name} function must be present`);
    return definition;
  });
  const row = "agent-mail|stale|fixture replacement requires review";
  const probe = `printf '%s\\n' ${quote(row)}\nexit 1`;

  const script = [
    "set -euo pipefail",
    'NODE_BINARY="$1"',
    // The original direct path also receives an inert script, never a service.
    `exec 9<<<${quote(probe)}`,
    `_acfs_doctor_find_lib_script() { printf '%s\\n' /dev/fd/9; }`,
    `_acfs_doctor_system_binary_path() { command -v "$1"; }`,
    `doctor_runtime_home() { printf '%s\\n' /home/fixture-user; }`,
    `_acfs_doctor_validate_bin_dir_for_home() { printf '%s/.local/bin\\n' "$2"; }`,
    `doctor_runtime_path() { printf '%s\\n' /usr/bin:/bin; }`,
    `state_module_is_selected() { [[ "$1" == stack.mcp_agent_mail ]]; }`,
    `_doctor_run_manifest_check() {
      [[ "$1" == target_user ]] || return 2
      printf '%s\\n' ${quote(row)}
      return 1
    }`,
    `json_escape() { printf '%s' "$1" | "$NODE_BINARY" -e 'let text="";process.stdin.on("data",chunk=>text+=chunk);process.stdin.on("end",()=>process.stdout.write(JSON.stringify(text).slice(1,-1)));'; }`,
    `_acfs_doctor_resolve_current_user() { printf '%s\\n' fixture-user; }`,
    "ACFS_VERSION=0.11.6",
    "ACFS_MODE=safe",
    "JSON_MODE=true",
    "DEEP_MODE=false",
    "FIX_MODE=false",
    "ACFS_STATE_SELECTION_MODE=scoped",
    "DOCTOR_SELECTION_STATE_FILE=/home/fixture-user/.acfs/state.json",
    "TARGET_HOME=/home/fixture-user",
    "TARGET_USER=fixture-user",
    "DEEP_CHECK_TIMEOUT=2",
    "PASS_COUNT=0",
    "FAIL_COUNT=0",
    "SKIP_COUNT=0",
    "WARN_COUNT=0",
    "DEEP_PASS_COUNT=0",
    "DEEP_FAIL_COUNT=0",
    "DEEP_WARN_COUNT=0",
    "MANIFEST_CHECKS=()",
    "JSON_CHECKS=()",
    ...functions,
    emitter,
    "check_service_binary_drift",
    "print_json",
  ].join("\n");

  const bytes = execFileSync(productionBash, ["-p", "-s", "--", process.execPath], {
    input: script,
    env: { PATH: withGnuCoreutils("/usr/bin:/bin"), LANG: "C.UTF-8", TZ: "UTC" },
    timeout: 10000,
  });

  const raw = JSON.parse(bytes.toString());
  assert.ok(
    raw.checks.some((check) =>
      check.id === "services.binary_drift.agent_mail" &&
      check.status === "warn" &&
      check.fix.includes("acfs services restart agent-mail")),
    "the actual drift producer must emit the canonical ID and real service name",
  );

  const value = await reader.reviewDoctorReportFile(new Blob([bytes]), {
    host: "203.0.113.7",
    username: "fixture-user",
    mode: "safe",
    installerCommand: "fixture-installer",
    manifestSha256: "a".repeat(64),
    checksumsYamlSha256: "b".repeat(64),
    selectedModuleIds: ["stack.mcp_agent_mail"],
    knownModuleIds: ["stack.mcp_agent_mail", "stack.cm", "stack.cass"],
  });

  const agentMail = value.modules.find(
    (module) => module.id === "stack.mcp_agent_mail",
  );
  assert.equal(agentMail?.counts.warn, 1);
  assert.equal(agentMail?.status, "warn");
  assert.equal(value.unmapped.warn, 0);
  assert.equal(value.needsAttention, true);
});
