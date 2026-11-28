import { strict as assert } from "node:assert";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  type ManifestModuleMetadata,
  manifestModules,
  manifestSelectionProfiles,
} from "./generated/manifest-modules";
import {
  buildInstallSelectorArgs,
  formatModuleSelectionPlan,
  getGuidedModuleSelection,
  type ModuleSelectionInput,
  resolveModuleSelection,
  WIZARD_PREREQUISITE_MODULES,
} from "./moduleSelection";
import { productionBash, withGnuCoreutils } from "./test-support/production-shell";

function refuse(input: unknown): void {
  const plan = resolveModuleSelection(input as ModuleSelectionInput);
  assert.equal(plan.ok, false);
  assert.equal(plan.selectedCount, 0);
  assert.deepEqual(plan.included, []);
  assert.ok(plan.errors.length > 0);
  assert.match(formatModuleSelectionPlan(plan), /Status: error/);
  assert.throws(() => buildInstallSelectorArgs(input as ModuleSelectionInput));
}

for (const [name, value] of [
  ["null", null],
  ["array", []],
  ["string", "agents.codex"],
  ["number", 1],
  ["blank module", { onlyModules: [""] }],
  ["blank module mixed with valid module", { onlyModules: ["agents.codex", ""] }],
  ["null modules", { onlyModules: null }],
  ["string modules", { onlyModules: "agents.codex" }],
  ["numeric module", { onlyModules: [1] }],
  ["padded module", { onlyModules: [" agents.codex "] }],
  ["blank phase", { onlyPhases: [""] }],
  ["null phases", { onlyPhases: null }],
  ["string phases", { onlyPhases: "agents" }],
  ["numeric phase", { onlyPhases: [7] }],
  ["blank skipped module", { skipModules: [""] }],
  ["null skipped modules", { skipModules: null }],
  ["string skipped modules", { skipModules: "agents.codex" }],
  ["blank skipped tag", { skipTags: [""] }],
  ["null skipped tags", { skipTags: null }],
  ["numeric skipped category", { skipCategories: [0] }],
  ["blank profile", { profile: "" }],
  ["null profile", { profile: null }],
  ["false profile", { profile: false }],
  ["string noDeps", { noDeps: "true" }],
  ["null noDeps", { noDeps: null }],
  ["misspelled selector", { onlyModule: ["agents.codex"] }],
  ["unknown skip tag", { skipTags: ["not-a-real-tag"] }],
  ["unknown skip category", { skipCategories: ["not-a-real-category"] }],
  ["sparse selection", { onlyModules: Array(2) }],
  ["inherited selectors", Object.create({ onlyModules: [] })],
  ["oversized selection", { onlyModules: Array(1025).fill("agents.codex") }],
] as const) {
  test(`malformed ${name} cannot become a default/full install`, () => refuse(value));
}

test("refuses accessor-backed selection without evaluating it", () => {
  let calls = 0;
  const value = Object.defineProperty({}, "onlyModules", {
    enumerable: true,
    get: () => {
      calls++;
      return [];
    },
  });
  refuse(value);
  assert.equal(calls, 0);
});

test("undefined optional fields and intentionally empty arrays retain default semantics", () => {
  const expected = resolveModuleSelection();
  const actual = resolveModuleSelection({
    profile: undefined,
    onlyModules: [],
    onlyPhases: [],
    skipModules: [],
    skipTags: [],
    skipCategories: [],
    noDeps: undefined,
  });
  assert.deepEqual(actual, expected);
  assert.deepEqual(buildInstallSelectorArgs({ onlyModules: [] }), []);
});

test("every real generated profile and every exact module resolves without widening its dependency closure", () => {
  for (const profile of manifestSelectionProfiles) {
    const plan = resolveModuleSelection({ profile: profile.id });
    assert.equal(plan.ok, true, JSON.stringify(plan.errors));
    assert.ok(plan.selectedCount > 0);
  }
  const byId = new Map(manifestModules.map((module) => [module.id, module]));
  for (const manifestModule of manifestModules) {
    const expected = new Set([manifestModule.id]);
    for (const id of expected) {
      for (const dependency of byId.get(id)!.dependencies) expected.add(dependency);
    }
    const plan = resolveModuleSelection({ onlyModules: [manifestModule.id] });
    assert.equal(plan.ok, true, JSON.stringify(plan.errors));
    assert.deepEqual(new Set(plan.included.map((entry) => entry.id)), expected);
  }
});

test("a dependency added from disabled defaults is not also reported as excluded", () => {
  const modules: ManifestModuleMetadata[] = [
    {
      id: "lang.fixture",
      description: "Runtime",
      category: "lang",
      phase: 6,
      dependencies: [],
      tags: [],
      enabledByDefault: false,
      optional: true,
    },
    {
      id: "agents.fixture",
      description: "Agent",
      category: "agents",
      phase: 7,
      dependencies: ["lang.fixture"],
      tags: [],
      enabledByDefault: true,
      optional: false,
    },
  ];
  const plan = resolveModuleSelection({}, modules, []);
  assert.equal(plan.ok, true);
  assert.deepEqual(
    plan.included.map((entry) => entry.id),
    ["lang.fixture", "agents.fixture"],
  );
  assert.deepEqual(plan.excluded, []);
});

test("explicit noDeps permits skipping a known dependency, never an explicitly requested module", () => {
  const plan = resolveModuleSelection({
    onlyModules: ["agents.codex"],
    skipModules: ["lang.bun"],
    noDeps: true,
  });
  assert.equal(plan.ok, true);
  assert.deepEqual(
    plan.included.map((entry) => entry.id),
    ["agents.codex"],
  );
  assert.match(plan.warnings.join("\n"), /--no-deps/);
  refuse({ onlyModules: ["agents.codex"], skipModules: ["agents.codex"], noDeps: true });
});

for (const mutation of [
  "duplicate",
  "missing",
  "cycle",
  "later-phase",
  "bad-phase",
  "order",
] as const) {
  test(`corrupt manifest ${mutation} never emits an executable plan, even with noDeps`, () => {
    const modules = structuredClone(manifestModules);
    const codex = modules.find((module) => module.id === "agents.codex")!;
    const bun = modules.find((module) => module.id === "lang.bun")!;
    if (mutation === "duplicate") modules.push({ ...codex });
    if (mutation === "missing") codex.dependencies = ["lang.missing"];
    if (mutation === "cycle") {
      codex.phase = 6;
      bun.dependencies = [codex.id];
    }
    if (mutation === "later-phase") bun.phase = 8;
    if (mutation === "bad-phase") bun.phase = NaN;
    if (mutation === "order") modules.reverse();
    for (const noDeps of [false, true]) {
      const plan = resolveModuleSelection({ onlyModules: [codex.id], noDeps }, modules, []);
      assert.equal(plan.ok, false, mutation);
      assert.deepEqual(plan.included, []);
      assert.equal(plan.selectedCount, 0);
    }
  });
}

test("valid selection never mutates caller arrays or the generated catalogue", () => {
  const input: ModuleSelectionInput = {
    onlyModules: ["agents.codex"],
    skipModules: ["tools.vault"],
  };
  const before = JSON.stringify({ input, manifestModules, manifestSelectionProfiles });
  Object.freeze(input.onlyModules);
  Object.freeze(input.skipModules);
  Object.freeze(input);
  resolveModuleSelection(input);
  buildInstallSelectorArgs(input);
  assert.equal(JSON.stringify({ input, manifestModules, manifestSelectionProfiles }), before);
});

/** Parse exactly the argv that Bash receives, not a hand-split command string. */
function selectorRoundTrip(input: ModuleSelectionInput): ModuleSelectionInput {
  const args = buildInstallSelectorArgs(input);
  const result = spawnSync(
    productionBash,
    [
      "--noprofile",
      "--norc",
      "-c",
      `capture() { printf '%s\\0' "$@"; }; capture ${args.join(" ")}`,
    ],
    { encoding: "utf8", env: { PATH: "/usr/bin:/bin", LANG: "C.UTF-8" }, timeout: 5000 },
  );
  assert.equal(result.status, 0, result.stderr);
  const argv = args.length ? result.stdout.split("\0").slice(0, -1) : [];
  const decoded: ModuleSelectionInput = { onlyModules: [], onlyPhases: [], skipModules: [] };
  for (let index = 0; index < argv.length; index++) {
    const flag = argv[index];
    if (flag === "--no-deps") {
      decoded.noDeps = true;
      continue;
    }
    const value = argv[++index];
    assert.ok(value, "a selector flag lost its argument");
    if (flag === "--profile") decoded.profile = value as ModuleSelectionInput["profile"];
    else if (flag === "--only") decoded.onlyModules!.push(value);
    else if (flag === "--only-phase") decoded.onlyPhases!.push(value);
    else if (flag === "--skip") decoded.skipModules!.push(value);
    else assert.fail(`unsupported installer flag ${flag}`);
  }
  return decoded;
}

/** Exercise the production saved-default consumer with a narrow installation fixture. */
function savedInstallationSetup(): string {
  const source = readFileSync(new URL("../../../install.sh", import.meta.url), "utf8");
  const applySaved = source.match(/^acfs_apply_saved_installation_selection\(\) \{[\s\S]*?^\}/m)?.[0];
  assert.ok(applySaved, "the installer must expose its saved-selection consumer");
  return `${applySaved}
ACFS_STATE_SELECTION_MODE=scoped
ACFS_STATE_SELECTED_MODULES=(base.system users.ubuntu lang.bun agents.codex)
ACFS_STATE_REQUESTED_MODULES=(agents.codex)
ACFS_CLI_PROFILE="$profile"
acfs_apply_saved_installation_selection
`;
}

/** Resolve the emitted arguments with the real installer, without installing anything. */
function runInstallerSelection(
  input: ModuleSelectionInput,
  probe: string,
  savedInstallation = false,
  mode?: "safe" | "vibe",
) {
  const args = buildInstallSelectorArgs(input);
  const savedSetup = savedInstallation ? savedInstallationSetup() : "";
  const modeSetup = mode === undefined ? "" : "MODE=" + mode + "\nACFS_MODE_EXPLICIT=true";
  return spawnSync(
    productionBash,
    [
      "--noprofile", "--norc", "-c",
      `set -euo pipefail
source scripts/generated/manifest_index.sh
# Like install.sh, load the generated library and its helpers before resolving.
source scripts/generated/install_agents.sh
${modeSetup}
profile=""
set -- ${args.join(" ")}
while (( $# )); do
  case "$1" in
    --profile) profile="$2"; shift 2 ;;
    --only) ONLY_MODULES+=("$2"); ACFS_EXPLICIT_TARGETED_SELECTION=true; shift 2 ;;
    --only-phase) ONLY_PHASES+=("$2"); ACFS_EXPLICIT_TARGETED_SELECTION=true; shift 2 ;;
    --skip) SKIP_MODULES+=("$2"); shift 2 ;;
    --no-deps) NO_DEPS=true; shift ;;
    *) exit 90 ;;
  esac
done
${savedSetup}
if [[ -n "$profile" ]]; then acfs_apply_profile "$profile"; fi
acfs_resolve_selection
${probe}`,
    ],
    {
      cwd: fileURLToPath(new URL("../../../", import.meta.url)),
      encoding: "utf8",
      env: { PATH: withGnuCoreutils("/usr/bin:/bin"), LANG: "C.UTF-8" },
      timeout: 5000,
    },
  );
}

function installerPlan(input: ModuleSelectionInput, savedInstallation = false) {
  const result = runInstallerSelection(input, `
for module in "\${ACFS_EFFECTIVE_PLAN[@]}"; do
  explicit=false
  if acfs_module_explicitly_selected "$module"; then explicit=true; fi
  printf '%s\\t%s\\n' "$module" "$explicit"
done`, savedInstallation);
  assert.equal(result.status, 0, result.error?.message ?? result.stderr);
  return result.stdout.trim().split("\n").map((line) => {
    const [id, explicit] = line.split("\t");
    return { id, explicit: explicit === "true" };
  });
}

test("implicit installer commands retain the saved subset", () => {
  assert.deepEqual(
    installerPlan({}, true).map((entry) => entry.id),
    ["base.system", "users.ubuntu", "lang.bun", "agents.codex"],
  );
});

const savedInstallationCases: Array<{ name: string; selection: ModuleSelectionInput }> = [
  { name: "Full", selection: { profile: "full" } },
  { name: "Full with exclusions", selection: { profile: "full", skipTags: ["maintenance"] } },
  { name: "Full with explicit roots", selection: { profile: "full", onlyModules: ["lang.go"] } },
  { name: "Safe", selection: { profile: "safe" } },
  { name: "Safe with exclusions", selection: { profile: "safe", skipTags: ["maintenance"] } },
  { name: "Safe with explicit roots", selection: { profile: "safe", onlyModules: ["lang.go"] } },
  { name: "Safe with phase roots", selection: { profile: "safe", onlyPhases: ["agents"] } },
  { name: "Vibe", selection: { profile: "vibe" } },
  { name: "Vibe with exclusions", selection: { profile: "vibe", skipTags: ["maintenance"] } },
  { name: "Vibe with explicit roots", selection: { profile: "vibe", onlyModules: ["lang.go"] } },
  { name: "Vibe with phase roots", selection: { profile: "vibe", onlyPhases: ["agents"] } },
];
for (const { name, selection } of savedInstallationCases) {
  test(`${name} replaces saved defaults with exactly the displayed module plan`, () => {
    assert.deepEqual(
      installerPlan(selection, true).map((entry) => entry.id),
      resolveModuleSelection(selection).included.map((entry) => entry.id),
    );
  });
}

for (const profile of ["safe", "vibe"] as const) {
  for (const mode of ["safe", "vibe"] as const) {
    test(profile + " module scope preserves the separately accepted " + mode + " mode", () => {
      const result = runInstallerSelection({ profile }, 'printf "%s\\n" "$MODE"', true, mode);
      assert.equal(result.status, 0, result.error?.message ?? result.stderr);
      assert.equal(result.stdout.trim(), mode);
    });
  }
}

for (const profile of ["agents-only", "cloud-only", "stack-only"] as const) {
  test(`guided ${profile} preserves native optional roots and dependency intent`, () => {
    const before = installerPlan({ profile });
    const guided = getGuidedModuleSelection(profile, true);
    const after = installerPlan(guided);
    assert.deepEqual(
      after.map((entry) => entry.id),
      resolveModuleSelection(guided).included.map((entry) => entry.id),
    );
    const prerequisites = new Set<string>(WIZARD_PREREQUISITE_MODULES);
    for (const original of before) {
      if (!prerequisites.has(original.id)) {
        assert.deepEqual(after.find((entry) => entry.id === original.id), original, original.id);
      }
    }
    for (const id of prerequisites) assert.ok(after.find((entry) => entry.id === id)?.explicit, id);
    assert.ok(!after.some((entry) => entry.id === "acfs.nightly"));
    assert.ok(!after.some((entry) => entry.id === "acfs.onboard"));
  });
}

test("guided agents tolerate an optional Gemini installer failure but an explicit request fails", () => {
  for (const explicit of [false, true]) {
    const guided = getGuidedModuleSelection("agents-only", true);
    const input = explicit
      ? { ...guided, onlyModules: [...(guided.onlyModules ?? []), "agents.gemini"] }
      : guided;
    const result = runInstallerSelection(input, `
acfs_require_contract() { return 0; }
attempts=0
skipped=""
# Exercise the real generated failure handler; only the external installation is inert.
run_as_target_shell() { while IFS= read -r line; do :; done; attempts=$((attempts + 1)); return 73; }
record_skipped_tool() { skipped="$1"; }
status=0
acfs_generated_install_agents_gemini || status=$?
printf '%s\\t%s\\t%s\\n' "$status" "$attempts" "$skipped"
`);
    assert.equal(result.status, 0, result.error?.message ?? result.stderr);
    assert.equal(result.stdout.trim(), explicit ? "1\t1" : "0\t1\tagents.gemini", result.stderr);
    if (explicit) assert.match(result.stderr, /explicitly requested via --only/);
  }
});

test("mixed selectors preserve native union, exclusions, and explicit precedence", () => {
  const input = {
    onlyModules: ["acfs.doctor", "agents.gemini"],
    onlyPhases: ["agents"],
    skipModules: ["agents.grok"],
  };
  for (const noDeps of [false, true]) {
    const selection = { ...input, noDeps };
    const native = installerPlan(selection);
    assert.deepEqual(native.map((entry) => entry.id), resolveModuleSelection(selection).included.map((entry) => entry.id));
    assert.equal(native.find((entry) => entry.id === "agents.gemini")?.explicit, true);
    assert.equal(native.find((entry) => entry.id === "agents.claude")?.explicit, false);
    assert.ok(!native.some((entry) => entry.id === "agents.grok"));
    assert.equal(native.some((entry) => entry.id === "lang.bun"), !noDeps);
  }
});

test("tag exclusions lower to exact skips including matching disabled defaults", () => {
  const input: ModuleSelectionInput = { skipTags: ["cloud", "maintenance"] };
  const decoded = selectorRoundTrip(input);
  assert.deepEqual(
    decoded.skipModules,
    manifestModules
      .filter((module) => module.tags.some((tag) => input.skipTags!.includes(tag)))
      .map((module) => module.id),
  );
  assert.ok(decoded.skipModules!.includes("tools.vault"));
  assert.ok(decoded.skipModules!.includes("acfs.nightly"));
  assert.deepEqual(
    resolveModuleSelection(decoded).included,
    resolveModuleSelection(input).included,
  );
});

test("category and tag exclusions deduplicate overlaps and preserve explicit skips", () => {
  const input: ModuleSelectionInput = {
    skipModules: ["tools.vault", "tools.vault"],
    skipTags: ["vpn", "networking", "cloud"],
    skipCategories: ["cloud", "network"],
  };
  const decoded = selectorRoundTrip(input);
  assert.equal(decoded.skipModules![0], "tools.vault");
  assert.equal(new Set(decoded.skipModules).size, decoded.skipModules!.length);
  assert.ok(decoded.skipModules!.includes("network.tailscale"));
  assert.ok(decoded.skipModules!.includes("network.ssh_keepalive"));
  assert.deepEqual(
    resolveModuleSelection(decoded).included,
    resolveModuleSelection(input).included,
  );
  assert.deepEqual(
    buildInstallSelectorArgs(input),
    buildInstallSelectorArgs({
      ...input,
      skipTags: [...input.skipTags!].reverse(),
      skipCategories: [...input.skipCategories!].reverse(),
    }),
  );
});

test("group exclusions do not widen a narrow request or bypass dependency conflicts", () => {
  const input: ModuleSelectionInput = { onlyModules: ["agents.codex"], skipCategories: ["cloud"] };
  const decoded = selectorRoundTrip(input);
  assert.deepEqual(decoded.onlyModules, ["agents.codex"]);
  assert.deepEqual(
    resolveModuleSelection(decoded).included,
    resolveModuleSelection(input).included,
  );
  assert.throws(
    () => buildInstallSelectorArgs({ onlyModules: ["agents.codex"], skipTags: ["runtime"] }),
    /depends on skipped/,
  );
  const expert = selectorRoundTrip({
    onlyModules: ["agents.codex"],
    skipTags: ["runtime"],
    noDeps: true,
  });
  assert.equal(expert.noDeps, true);
  assert.deepEqual(
    resolveModuleSelection(expert).included.map((entry) => entry.id),
    ["agents.codex"],
  );
  assert.throws(
    () =>
      buildInstallSelectorArgs({
        onlyModules: ["agents.codex"],
        skipCategories: ["agents"],
        noDeps: true,
      }),
    /was requested/,
  );
});

test("phase profiles retain their profile selection while excluding a matching member", () => {
  const input: ModuleSelectionInput = { profile: "agents-only", skipTags: ["legacy"] };
  const decoded = selectorRoundTrip(input);
  assert.equal(decoded.profile, "agents-only");
  assert.deepEqual(decoded.skipModules, ["agents.gemini"]);
  assert.deepEqual(
    resolveModuleSelection(decoded).included,
    resolveModuleSelection(input).included,
  );
});

const exclusionGroups: ModuleSelectionInput[] = [
  ...[...new Set(manifestModules.flatMap((module) => module.tags))].map((tag) => ({
    skipTags: [tag],
  })),
  ...[...new Set(manifestModules.map((module) => module.category))].map((category) => ({
    skipCategories: [category],
  })),
];
for (const profile of manifestSelectionProfiles) {
  test(`all exclusion groups preserve the exact ${profile.id} profile plan through real Bash argv`, () => {
    for (const group of exclusionGroups) {
      for (const noDeps of [false, true]) {
        const input: ModuleSelectionInput = { ...group, profile: profile.id, noDeps };
        const before = JSON.stringify(input);
        const expected = resolveModuleSelection(input);
        if (!expected.ok) {
          assert.throws(() => buildInstallSelectorArgs(input));
        } else {
          const decoded = selectorRoundTrip(input);
          const actual = resolveModuleSelection(decoded);
          assert.equal(actual.ok, true, JSON.stringify({ input, actual }));
          assert.deepEqual(
            actual.included.map((entry) => entry.id),
            expected.included.map((entry) => entry.id),
          );
          assert.equal(new Set(decoded.skipModules).size, decoded.skipModules!.length);
          assert.deepEqual(actual.warnings, expected.warnings);
        }
        assert.equal(JSON.stringify(input), before);
      }
    }
  });
}
