import { strict as assert } from "node:assert";
import { test } from "node:test";
import {
  buildPluginInstallPlan,
  type PlannablePluginModule,
  PluginPlanError,
  pluginReviewValidityBounds,
  type PluginPlanInput,
} from "./plugin-plan.js";

function module(id: string, dependencies: string[] = []): PlannablePluginModule {
  return {
    id: `plugin.example.${id}`,
    phase: 6,
    run_as: "target_user",
    enabled_by_default: false,
    dependencies,
    install: [],
    verify: [`command -v -- ${id} >/dev/null 2>&1`],
    plugin: {
      packageId: "example",
      version: "1.0.0",
      sourceCommit: "a".repeat(40),
      pluginSha256: "b".repeat(64),
    },
    verified_installer: {
      tool: "example",
      url: "https://example.com/install.sh",
      runner: "bash",
      args: [],
      env: [],
    },
  };
}
function input(): PluginPlanInput {
  return {
    modules: [module("app", ["plugin.example.lib", "lang.bun"]), module("lib"), module("unused")],
    firstPartyModules: [
      { id: "lang.bun", phase: 6, dependencies: ["base.system"], verify: ["bun --version"] },
      { id: "base.system", phase: 1, verify: ["command -v curl"] },
    ],
    installers: { example: { url: "https://example.com/install.sh", sha256: "c".repeat(64) } },
    target: { os: "ubuntu", version: "26.04", arch: "x86_64", libc: "glibc" },
    trust: { manifestSha256: "d".repeat(64), checksumsSha256: "e".repeat(64) },
    only: ["plugin.example.app"],
  };
}
function invalid(change: (config: PluginPlanInput) => void): void {
  const config = input();
  change(config);
  assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
}

function assetModule(id: string, targetPath = `${id}.json`): PlannablePluginModule {
  return {
    ...module(id), verified_installer: undefined, verify: [],
    copy_asset: {
      assetId: id, sourcePath: `assets/${id}.json`, targetPath, mode: "0644",
      sha256: "a".repeat(64), sizeBytes: 12,
    },
  };
}

function artifactModule(id: string, targetPath = `${id}.bin`): PlannablePluginModule {
  const { copy_asset, ...base } = assetModule(id, targetPath);
  const { sourcePath: _source, ...file } = copy_asset!;
  return { ...base, release_artifact: { ...file, url: `https://example.com/${id}.bin`, format: "raw" } };
}

test("raw release plans bind exact URL, length, format and placement without installer pins", () => {
  const config = input();
  config.modules = [artifactModule("binary")];
  config.only = [config.modules[0]!.id];
  config.installers = {};
  const plan = buildPluginInstallPlan(config);
  assert.deepEqual(plan.actions, [{ id: config.modules[0]!.id, artifact: config.modules[0]!.release_artifact, verify: [] }]);
  assert.equal(Object.hasOwn(plan.actions[0]!, "installer"), false);
  assert.equal(Object.hasOwn(plan.actions[0]!, "asset"), false);
  for (const change of [{ url: "https://example.com/revised.bin" }, { sizeBytes: 13 },
    { targetPath: "bin/revised" }, { mode: "0755" as const }, { sha256: "b".repeat(64) }]) {
    const changed = { ...config, modules: [{ ...config.modules[0]!, release_artifact: { ...config.modules[0]!.release_artifact!, ...change } }] };
    assert.notEqual(buildPluginInstallPlan(changed).planSha256, plan.planSha256);
  }
});

test("raw release planning rejects unsupported formats, unsafe URLs and competing recipes", () => {
  for (const change of [{ format: "tar.gz" }, { sizeBytes: 0 }, { sizeBytes: 64 * 1024 * 1024 + 1 },
    { url: "http://example.com/file" }, { url: "https://user@example.com/file" },
    { url: "https://@example.com/file" }, { url: "https://example.com/file#" },
    { url: " https://example.com/file" }, { url: "https://example.com/\\file" },
    { url: "https://example.com/" + "x".repeat(4096) }]) {
    const config = input();
    const artifact = artifactModule("binary");
    Object.assign(artifact.release_artifact!, change);
    config.modules = [artifact];
    config.only = [artifact.id];
    assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
  }
  for (const competing of ["copy_asset", "verified_installer"] as const) {
    const config = input();
    const artifact = artifactModule("binary");
    if (competing === "copy_asset") artifact.copy_asset = assetModule("config").copy_asset;
    else artifact.verified_installer = module("tool").verified_installer;
    config.modules = [artifact];
    config.only = [artifact.id];
    assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
  }
});

test("copy and raw-release destinations share one collision boundary", () => {
  for (const target of ["config", "config/nested.bin"]) {
    const config = input();
    config.modules = [assetModule("settings", "config"), artifactModule("binary", target)];
    config.only = config.modules.map((entry) => entry.id);
    assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
  }
});

test("release files admit 64MiB each while retaining copy32MiB and combined128MiB budgets", () => {
  const config = input();
  config.modules = [artifactModule("first"), artifactModule("second")];
  for (const entry of config.modules) entry.release_artifact!.sizeBytes = 64 * 1024 * 1024;
  config.only = config.modules.map((entry) => entry.id);
  assert.equal(buildPluginInstallPlan(config).actions.length, 2);
  config.modules = [...config.modules, artifactModule("third")];
  config.only = config.modules.map((entry) => entry.id);
  assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
  config.modules = [artifactModule("binary"), ...Array.from({ length: 5 }, (_, index) => {
    const asset = assetModule(`copy${index}`);
    asset.copy_asset!.sizeBytes = 8 * 1024 * 1024;
    return asset;
  })];
  config.only = config.modules.map((entry) => entry.id);
  assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
});

test("copy assets plan without shell checks or installer pins and bind exact placement metadata", () => {
  const config = input();
  config.modules = [assetModule("config")];
  config.only = ["plugin.example.config"];
  config.installers = {};
  const plan = buildPluginInstallPlan(config);
  assert.deepEqual(plan.actions, [{ id: "plugin.example.config", asset: config.modules[0]!.copy_asset, verify: [] }]);
  assert.equal(Object.hasOwn(plan.actions[0]!, "installer"), false);
  assert.equal(Object.isFrozen(plan.actions[0]!.asset), true);
  for (const change of [
    { assetId: "other" }, { sourcePath: "assets/other.json" }, { targetPath: "nested/config.json" },
    { sha256: "b".repeat(64) }, { sizeBytes: 13 }, { mode: "0755" as const },
  ]) {
    const changed = { ...config, modules: [{ ...config.modules[0]!, copy_asset: { ...config.modules[0]!.copy_asset!, ...change } }] };
    assert.notEqual(buildPluginInstallPlan(changed).planSha256, plan.planSha256);
  }
});

test("copy asset and installer dependencies retain their execution order", () => {
  const config = input();
  const asset = assetModule("config");
  const tool = module("app", [asset.id]);
  config.modules = [tool, asset];
  const plan = buildPluginInstallPlan(config);
  assert.deepEqual(plan.actions.map((action) => action.id), [asset.id, tool.id]);
  assert.ok(plan.actions[0]!.asset);
  assert.ok(plan.actions[1]!.installer);
});

test("copy asset planning refuses collisions including nonadjacent lexical ancestors", () => {
  for (const targets of [["config", "config"], ["config", "config-other", "config/value.json"]]) {
    const config = input();
    config.modules = targets.map((target, index) => assetModule(`asset${index}`, target));
    config.only = config.modules.map((entry) => entry.id);
    assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
  }
});

test("copy asset planning refuses unsafe placement, unknown bytes and competing recipes", () => {
  for (const change of [
    { targetPath: "../escape" }, { targetPath: "/absolute" }, { targetPath: "path//file" },
    { targetPath: "path/./file" }, { targetPath: "path\\file" }, { targetPath: ".hidden" },
    { sourcePath: "docs/config.json" }, { mode: "4755" }, { mode: "0666" },
    { sha256: "bad" }, { sizeBytes: -1 }, { sizeBytes: 8 * 1024 * 1024 + 1 },
  ]) {
    const config = input();
    const asset = assetModule("config");
    Object.assign(asset.copy_asset!, change);
    config.modules = [asset];
    config.only = [asset.id];
    assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
  }
  const config = input();
  const asset = assetModule("config");
  asset.verified_installer = module("app").verified_installer;
  config.modules = [asset];
  config.only = [asset.id];
  assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
});

test("copy asset total bytes are bounded at preview, including repeated source members", () => {
  const config = input();
  config.modules = Array.from({ length: 5 }, (_, index) => {
    const asset = assetModule(`asset${index}`);
    asset.copy_asset!.sizeBytes = 8 * 1024 * 1024;
    asset.copy_asset!.sourcePath = "assets/shared.bin";
    return asset;
  });
  config.only = config.modules.map((entry) => entry.id);
  assert.throws(() => buildPluginInstallPlan(config), PluginPlanError);
});

test("explicit selection includes transitive dependencies but never the rest of the package", () => {
  const plan = buildPluginInstallPlan(input());
  assert.deepEqual(
    plan.actions.map((action) => action.id),
    ["plugin.example.lib", "plugin.example.app"],
  );
  assert.deepEqual(
    plan.prerequisites.map((entry) => entry.id),
    ["base.system", "lang.bun"],
  );
  assert.deepEqual(plan.actions[1]!.verify, ["app"]);
  assert.equal(plan.actions[0]!.installer.sha256, "c".repeat(64));
  assert.ok(!JSON.stringify(plan).includes("unused"));
});

test("same selected graph is deterministic across module and dependency enumeration", () => {
  const config = input();
  const plan = buildPluginInstallPlan(config);
  config.modules = [...config.modules].reverse();
  config.firstPartyModules = [...config.firstPartyModules].reverse();
  config.modules.find((entry) => entry.id.endsWith(".app"))!.dependencies!.reverse();
  assert.deepEqual(buildPluginInstallPlan(config), plan);
});

test("binds an external review digest and validity without changing synthetic plans", () => {
  const config = input();
  const synthetic = buildPluginInstallPlan(config);
  assert.equal(Object.hasOwn(synthetic.trust, "reviewSha256"), false);

  config.trust.reviewSha256 = "F".repeat(64);
  config.trust.reviewValidity = {
    reviewedAt: "2026-12-01T00:00:00Z",
    expiresAt: "2027-01-01T00:00:00Z",
  };
  const reviewed = buildPluginInstallPlan(config);
  assert.equal(reviewed.trust.reviewSha256, "f".repeat(64));
  assert.notEqual(reviewed.planSha256, synthetic.planSha256);
  assert.deepEqual(buildPluginInstallPlan(config), reviewed);
  config.trust.reviewSha256 = "f".repeat(64);
  assert.deepEqual(buildPluginInstallPlan(config), reviewed);
  config.trust.reviewSha256 = "a".repeat(64);
  const changed = buildPluginInstallPlan(config);
  assert.notEqual(changed.planSha256, reviewed.planSha256);
  assert.deepEqual(changed.actions, reviewed.actions);
});

test("review validity is canonical, independently owned, frozen and fingerprinted", () => {
  const config = input();
  config.trust.reviewSha256 = "f".repeat(64);
  config.trust.reviewValidity = {
    reviewedAt: "2026-12-01T00:00:00Z",
    expiresAt: "2027-01-01T00:00:00Z",
  };
  const plan = buildPluginInstallPlan(config);
  assert.deepEqual(plan.trust.reviewValidity, {
    reviewedAt: "2026-12-01T00:00:00.000Z",
    expiresAt: "2027-01-01T00:00:00.000Z",
  });
  assert.deepEqual(pluginReviewValidityBounds(plan.trust), {
    reviewedAt: Date.parse("2026-12-01T00:00:00Z"),
    expiresAt: Date.parse("2027-01-01T00:00:00Z"),
  });
  config.trust.reviewValidity.reviewedAt = "2026-12-01T00:00:00.000Z";
  config.trust.reviewValidity.expiresAt = "2027-01-01T00:00:00.000Z";
  assert.deepEqual(buildPluginInstallPlan(config), plan);
  assert.throws(() => { plan.trust.reviewValidity!.expiresAt = "2028-01-01T00:00:00Z"; }, TypeError);
  config.trust.reviewValidity.expiresAt = "2027-01-02T00:00:00Z";
  const changed = buildPluginInstallPlan(config);
  assert.notEqual(changed.planSha256, plan.planSha256);
  assert.deepEqual(changed.actions, plan.actions);
  assert.equal(plan.trust.reviewValidity!.expiresAt, "2027-01-01T00:00:00.000Z");
});

test("external review digest and validity must be supplied together", () => {
  invalid((config) => { config.trust.reviewSha256 = "f".repeat(64); });
  invalid((config) => {
    config.trust.reviewValidity = {
      reviewedAt: "2026-12-01T00:00:00Z", expiresAt: "2027-01-01T00:00:00Z",
    };
  });
  assert.equal(pluginReviewValidityBounds(input().trust), undefined);
});

for (const validity of [
  null, {}, [], "2026-12-01T00:00:00Z",
  { reviewedAt: "2026-12-01T00:00:00Z" },
  { reviewedAt: "2026-12-01T00:00:00Z", expiresAt: "2026-12-01T00:00:00Z" },
  { reviewedAt: "2026-12-02T00:00:00Z", expiresAt: "2026-12-01T00:00:00Z" },
  { reviewedAt: "2026-02-30T00:00:00Z", expiresAt: "2027-01-01T00:00:00Z" },
  { reviewedAt: "2026-12-01T00:00:00+00:00", expiresAt: "2027-01-01T00:00:00Z" },
  { reviewedAt: "2026-12-01T00:00:00Z", expiresAt: "not-a-date" },
  { reviewedAt: "2026-12-01T00:00:00Z", expiresAt: "2027-01-01T00:00:00Z", ignored: true },
]) {
  test(`refuses malformed review validity ${JSON.stringify(validity)}`, () => {
    invalid((config) => {
      config.trust.reviewSha256 = "f".repeat(64);
      config.trust.reviewValidity = validity as NonNullable<PluginPlanInput["trust"]["reviewValidity"]>;
    });
  });
}

for (const digest of ["", "short", "g".repeat(64), "f".repeat(63), "f".repeat(65)]) {
  test(`refuses a malformed supplied review digest ${JSON.stringify(digest)}`, () =>
    invalid((config) => {
      config.trust.reviewSha256 = digest;
    }));
}

test("plan owns and freezes all nested values without freezing or mutating caller input", () => {
  const config = input();
  const before = JSON.stringify(config);
  const plan = buildPluginInstallPlan(config);
  assert.equal(JSON.stringify(config), before);
  assert.throws(() => plan.actions[0]!.installer.args.push("x"), TypeError);
  config.modules[1]!.verified_installer!.args!.push("new");
  assert.deepEqual(plan.actions[0]!.installer.args, []);
});

for (const only of [
  [],
  [""],
  ["plugin.example.missing"],
  ["base.system"],
  ["../escape"],
  ["plugin.example.app", "plugin.example.app"],
  [1] as unknown as string[],
]) {
  test(`refuses invalid explicit selection ${JSON.stringify(only)}`, () =>
    invalid((config) => {
      config.only = only;
    }));
}
for (const skip of [
  ["plugin.example.app"],
  ["plugin.example.lib"],
  ["base.system"],
  ["missing"],
  ["plugin.example.unused", "plugin.example.unused"],
]) {
  test(`refuses contradictory or malformed skips ${JSON.stringify(skip)}`, () =>
    invalid((config) => {
      config.skip = skip;
    }));
}

test("allows skipping unselected modules without widening the plan", () => {
  const config = input();
  config.skip = ["plugin.example.unused"];
  assert.equal(buildPluginInstallPlan(config).actions.length, 2);
});
for (const issue of ["cycle", "unknown", "phase", "duplicate", "first-party-edge"]) {
  test(`rejects invalid dependency graph: ${issue}`, () =>
    invalid((config) => {
      if (issue === "cycle") config.modules[1]!.dependencies = ["plugin.example.app"];
      if (issue === "unknown") config.modules[1]!.dependencies = ["lang.missing"];
      if (issue === "phase") config.modules[1]!.phase = 9;
      if (issue === "duplicate") config.modules = [...config.modules, config.modules[0]!];
      if (issue === "first-party-edge")
        config.firstPartyModules[1]!.dependencies = ["plugin.example.lib"];
    }));
}
for (const change of [
  (config: PluginPlanInput) => {
    config.modules[0]!.run_as = "root";
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.run_as = "current";
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.enabled_by_default = true;
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.install = ["touch injected"];
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verify = ["echo injected"];
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verify = [];
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.plugin!.pluginSha256 = "f".repeat(64);
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.plugin!.packageId = "other";
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verified_installer!.env = ["BASH_ENV=attack"];
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verified_installer!.runner = "python";
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verified_installer!.fallback_url = "https://example.com/evil";
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verified_installer!.args = ["--"];
  },
  (config: PluginPlanInput) => {
    config.modules[0]!.verified_installer!.args = ["\0"];
  },
  (config: PluginPlanInput) => {
    config.installers = {};
  },
  (config: PluginPlanInput) => {
    config.installers.example!.sha256 = "bad";
  },
  (config: PluginPlanInput) => {
    config.installers.example!.url = "https://example.com/other";
  },
  (config: PluginPlanInput) => {
    config.trust.manifestSha256 = "";
  },
  (config: PluginPlanInput) => {
    config.target.libc = "";
  },
  (config: PluginPlanInput) => {
    config.firstPartyModules[0]!.verify = [];
  },
]) {
  test(`rejects execution-boundary mutation ${change.toString()}`, () => invalid(change));
}

test("binds every execution-relevant change into the plan fingerprint", () => {
  const original = buildPluginInstallPlan(input()).planSha256;
  for (const change of [
    (config: PluginPlanInput) => {
      config.modules[0]!.verified_installer!.args = ["--yes"];
    },
    (config: PluginPlanInput) => {
      config.modules[0]!.verify = ["command -v -- other >/dev/null 2>&1"];
    },
    (config: PluginPlanInput) => {
      config.installers.example!.sha256 = "f".repeat(64);
    },
    (config: PluginPlanInput) => {
      config.firstPartyModules[0]!.verify = ["bun --revision"];
    },
    (config: PluginPlanInput) => {
      config.trust.checksumsSha256 = "f".repeat(64);
    },
    (config: PluginPlanInput) => {
      config.target.arch = "aarch64";
    },
  ]) {
    const config = input();
    change(config);
    assert.notEqual(buildPluginInstallPlan(config).planSha256, original);
  }
});

test("refuses inherited installer entries", () =>
  invalid((config) => {
    config.installers = Object.create({ example: config.installers.example });
  }));

test("the full selected closure respects phase order across independent roots", () => {
  const config = input();
  config.modules = [
    { ...module("first", ["plugin.example.setup", "lang.first"]), phase: 6 },
    { ...module("last", ["plugin.example.early", "lang.early"]), phase: 7 },
    { ...module("setup"), phase: 5 },
    { ...module("early"), phase: 4 },
    module("unused"),
  ];
  config.firstPartyModules = [
    { id: "lang.first", phase: 6, verify: ["first --version"] },
    { id: "lang.early", phase: 2, verify: ["early --version"] },
  ];
  config.only = ["plugin.example.first", "plugin.example.last"];
  const plan = buildPluginInstallPlan(config);
  assert.deepEqual(
    plan.actions.map((action) => action.id),
    ["plugin.example.early", "plugin.example.setup", "plugin.example.first", "plugin.example.last"],
  );
  assert.deepEqual(
    plan.prerequisites.map((entry) => entry.id),
    ["lang.early", "lang.first"],
  );
  assert.deepEqual(plan.dependencyIds, [
    "lang.early", "plugin.example.early", "plugin.example.setup", "lang.first",
  ]);
  assert.ok(!plan.actions.some((action) => action.id === "plugin.example.unused"));

  config.modules = [...config.modules].reverse();
  config.firstPartyModules = [...config.firstPartyModules].reverse();
  config.only = [...config.only].reverse();
  for (const entry of config.modules) entry.dependencies?.reverse();
  assert.deepEqual(buildPluginInstallPlan(config), plan);
});

test("phase ordering preserves same-phase dependency order rather than sorting by ID", () => {
  const config = input();
  config.modules = [
    module("a_app", ["plugin.example.z_library"]),
    module("z_library", ["plugin.example.m_runtime"]),
    module("m_runtime"),
  ];
  config.firstPartyModules = [];
  config.only = ["plugin.example.a_app"];
  const before = JSON.stringify(config);
  const plan = buildPluginInstallPlan(config);
  assert.deepEqual(
    plan.actions.map((action) => action.id),
    ["plugin.example.m_runtime", "plugin.example.z_library", "plugin.example.a_app"],
  );
  assert.equal(JSON.stringify(config), before);
});
