import { describe, expect, test } from "bun:test";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, truncateSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import {
  collectPluginInputPaths,
  enforcePluginActivationBoundary,
  enforceRawPluginActivationBoundary,
  generateCategoryScript,
  generateDoctorChecks,
  generateManifestIndex,
  generateWebCommands,
  generateWebModules,
  generateWebTools,
  PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE,
  type ReviewedPluginGenerationContext,
} from "./generate.js";
import {
  formatPluginDiagnostics,
  loadPluginManifestFromFile,
  MAX_PLUGIN_JSON_NESTING_DEPTH,
  MAX_PLUGIN_JSON_NODES,
  MAX_PLUGIN_MANIFEST_BYTES,
  mergeValidatedPlugins,
  type PluginValidationOptions,
  validatePluginPackage,
} from "./plugin.js";
import { parseManifestFile } from "./parser.js";
import { ModuleSchema } from "./schema.js";
import type { Manifest } from "./types.js";

const PACKAGE_CHECKSUM = "a".repeat(64);
const INSTALLER_CHECKSUM = "b".repeat(64);
const ARTIFACT_CHECKSUM = "c".repeat(64);
const INSTALLER_URL = "https://example.com/install.sh";

function firstPartyManifest(): Manifest {
  return {
    version: 1,
    name: "ACFS Test Manifest",
    id: "acfs",
    defaults: {
      user: "ubuntu",
      workspace_root: "/data/projects",
      mode: "vibe",
    },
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
      {
        id: "lang.bun",
        description: "Bun runtime",
        category: "lang",
        phase: 6,
        run_as: "target_user",
        optional: false,
        enabled_by_default: true,
        generated: true,
        install: ["echo bun"],
        verify: ["bun --version"],
      },
    ],
  };
}

function validationOptions(
  overrides: Partial<PluginValidationOptions> = {},
): PluginValidationOptions {
  return {
    firstPartyManifest: firstPartyManifest(),
    installers: {
      example_tools: {
        url: INSTALLER_URL,
        sha256: INSTALLER_CHECKSUM,
      },
    },
    target: {
      os: "ubuntu",
      version: "25.10",
      arch: "x86_64",
      libc: "glibc",
    },
    packageSha256: PACKAGE_CHECKSUM,
    expectedPackageSha256: PACKAGE_CHECKSUM,
    ...overrides,
  };
}

function validPlugin(): Record<string, unknown> {
  return {
    schema: "acfs.plugin-package.v1",
    schemaVersion: 1,
    packageId: "example.tools",
    displayName: "Example Tools",
    version: "1.2.3",
    description: "Installable ACFS modules for Example Tools.",
    publisher: {
      name: "Example Maintainers",
      contactUrl: "https://example.com/security",
      sourceUrl: "https://github.com/example/acfs-plugin-example",
    },
    license: "Apache-2.0",
    docsUrl: "https://example.com/acfs-plugin-example",
    provenance: {
      generatedAt: "2026-05-08T00:00:00Z",
      sourceRef: "main",
      sourceCommit: "0123456789abcdef0123456789abcdef01234567",
      acfsManifestVersion: 1,
    },
    targets: [
      {
        os: "ubuntu",
        versions: ["25.10"],
        arch: ["x86_64"],
        libc: ["glibc"],
      },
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
        dependencies: ["lang.bun"],
        install: {
          kind: "verified_installer",
          tool: "example_tools",
          url: INSTALLER_URL,
          runner: "bash",
          args: [],
          env: [],
        },
        verify: [{ kind: "command_exists", command: "example" }],
        docs_url: "https://example.com/acfs-plugin-example/cli",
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

function diagnosticCodes(plugin: Record<string, unknown>, options = validationOptions()): string[] {
  return validatePluginPackage(plugin, options).diagnostics.map((diagnostic) => diagnostic.code);
}

function copyAssetFixture(bytes = Buffer.from("Reviewed configuration\n")) {
  const plugin = validPlugin();
  const module = (plugin.modules as Record<string, unknown>[])[0]!;
  const sha256 = createHash("sha256").update(bytes).digest("hex");
  const sourcePath = "assets/config.json";
  const install: Record<string, unknown> = {
    kind: "copy_asset", assetId: "config", sourcePath, targetPath: "config/settings.json", mode: "0644",
  };
  module.install = install;
  module.verify = [];
  plugin.capabilities = { allowed: ["copy_asset"], reviewRequired: [], disallowed: [] };
  plugin.extensions = { archiveFiles: [{ path: sourcePath, sha256 }] };
  const asset = { sha256, sizeBytes: bytes.length, bytes: Buffer.from(bytes) };
  const options = validationOptions({ assets: { [sourcePath]: asset } });
  return { plugin, module, install, asset, options };
}

function releaseArtifactFixture() {
  const plugin = validPlugin();
  const module = (plugin.modules as Record<string, unknown>[])[0]!;
  const install: Record<string, unknown> = {
    kind: "release_artifact", assetId: "example-linux", url: "https://example.com/releases/example",
    sha256: ARTIFACT_CHECKSUM, sizeBytes: 4096, targetPath: "bin/example", mode: "0755", format: "raw",
  };
  module.install = install;
  module.verify = [];
  plugin.capabilities = { allowed: ["release_artifact"], reviewRequired: [], disallowed: [] };
  return { plugin, module, install, options: validationOptions({ installers: {} }) };
}

test("raw artifact normalizes without a first-party installer key or synthetic command check", () => {
  const item = releaseArtifactFixture();
  item.install.sha256 = ARTIFACT_CHECKSUM.toUpperCase();
  const result = validatePluginPackage(item.plugin, item.options);
  expect(result.valid).toBe(true);
  expect(result.diagnostics).toEqual([]);
  const module = result.manifestModules[0]!;
  expect(module.release_artifact).toEqual({
    assetId: "example-linux", url: "https://example.com/releases/example", sha256: ARTIFACT_CHECKSUM,
    sizeBytes: 4096, targetPath: "bin/example", mode: "0755", format: "raw",
  });
  expect(module.install).toEqual([]);
  expect(module.verify).toEqual([]);
  expect(module.generated).toBe(true);
  expect(module.verified_installer).toBeUndefined();
  expect(module.copy_asset).toBeUndefined();
  expect(ModuleSchema.safeParse(module).success).toBe(true);
});

test("raw artifact requires explicit format and positive bounded exact length", () => {
  for (const format of [undefined, "", "tar.gz", "zip", "auto", "RAW"]) {
    const item = releaseArtifactFixture();
    item.install.format = format;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  for (const sizeBytes of [undefined, 0, -1, 1.5, "4096", 64 * 1024 * 1024 + 1]) {
    const item = releaseArtifactFixture();
    item.install.sizeBytes = sizeBytes;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  for (const sizeBytes of [1, 64 * 1024 * 1024]) {
    const item = releaseArtifactFixture();
    item.install.sizeBytes = sizeBytes;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(true);
  }
});

test("raw artifact rejects unsafe URL authority, fragments and alternate protocols", () => {
  for (const url of [
    "http://example.com/tool", "file:///tmp/tool", "https://user:password@example.com/tool",
    "https://@example.com/tool", "https://example.com/tool#fragment", "https://example.com/tool#",
    " https://example.com/tool", "https://example.com/tool\n", "https://example.com/a b",
    "https:\\example.com\\tool", "https://example.com/" + "a".repeat(4096),
  ]) {
    const item = releaseArtifactFixture();
    item.install.url = url;
    expect(validatePluginPackage(item.plugin, item.options).valid, JSON.stringify(url)).toBe(false);
  }
});

test("raw artifact requires digest, concrete modes and canonical destination", () => {
  for (const sha256 of [undefined, "", "c".repeat(63), "z".repeat(64)]) {
    const item = releaseArtifactFixture();
    item.install.sha256 = sha256;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  for (const mode of ["755", "executable", "04755", "0777", 0o755]) {
    const item = releaseArtifactFixture();
    item.install.mode = mode;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  for (const targetPath of ["/bin/example", "../example", "a/./example", "a//example", ".hidden", "a b", "a\\b", "a".repeat(256)]) {
    const item = releaseArtifactFixture();
    item.install.targetPath = targetPath;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  const item = releaseArtifactFixture();
  item.install.mode = "0644";
  expect(validatePluginPackage(item.plugin, item.options).valid).toBe(true);
});

test("raw artifact forbids extraction, commands, alternate recipes and unapproved behavior", () => {
  for (const field of ["sourcePath", "extract", "stripComponents", "runner", "args", "env", "commands", "fallback_url"]) {
    const item = releaseArtifactFixture();
    item.install[field] = "unexpected";
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  for (const field of ["copy_asset", "release_artifact", "verified_installer", "installed_check", "pre_install_check", "verify_run_as"]) {
    const item = releaseArtifactFixture();
    item.module[field] = {};
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  for (const field of ["run_as", "enabled_by_default"] as const) {
    const item = releaseArtifactFixture();
    item.module[field] = field === "run_as" ? "root" : true;
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
  }
  const item = releaseArtifactFixture();
  item.plugin.capabilities = { allowed: [], reviewRequired: [], disallowed: [] };
  expect(diagnosticCodes(item.plugin, item.options)).toContain("plugin_capability_undeclared");
});

test("raw artifact retains command-check approval and copy limits without mixed recipes", () => {
  const item = releaseArtifactFixture();
  const module = validatePluginPackage(item.plugin, item.options).manifestModules[0]!;
  const copy = copyAssetFixture();
  const copyModule = validatePluginPackage(copy.plugin, copy.options).manifestModules[0]!;
  expect(ModuleSchema.safeParse({ ...module, copy_asset: copyModule.copy_asset }).success).toBe(false);
  expect(ModuleSchema.safeParse({ ...module, install: ["echo unsafe"] }).success).toBe(false);
  expect(ModuleSchema.safeParse({ ...module, plugin: undefined }).success).toBe(false);
  expect(ModuleSchema.safeParse({ ...copyModule, copy_asset: { ...copyModule.copy_asset, sizeBytes: 8 * 1024 * 1024 + 1 } }).success).toBe(false);
  item.module.verify = [{ kind: "command_exists", command: "example" }];
  expect(diagnosticCodes(item.plugin, item.options)).toContain("plugin_capability_undeclared");
  item.plugin.capabilities = { allowed: ["release_artifact", "doctor_check"], reviewRequired: [], disallowed: [] };
  expect(validatePluginPackage(item.plugin, item.options).valid).toBe(true);
});

describe("copy_asset package validation", () => {
  test("normalizes a declared archive file into an intrinsic-verification recipe", () => {
    for (const bytes of [Buffer.from("Reviewed configuration\n"), Buffer.alloc(0)]) {
      const item = copyAssetFixture(bytes);
      const result = validatePluginPackage(item.plugin, item.options);
      expect(result.valid).toBe(true);
      expect(result.diagnostics).toEqual([]);
      const module = result.manifestModules[0]!;
      expect(module.copy_asset).toEqual({
        assetId: "config", sourcePath: "assets/config.json", targetPath: "config/settings.json",
        mode: "0644", sha256: item.asset.sha256, sizeBytes: bytes.length,
      });
      expect(module.generated).toBe(true);
      expect(module.install).toEqual([]);
      expect(module.verify).toEqual([]);
      expect(module.verified_installer).toBeUndefined();
      expect(ModuleSchema.safeParse(module).success).toBe(true);
    }
  });

  test("accepts executable file mode without introducing a shell install", () => {
    const item = copyAssetFixture(Buffer.from("#!/bin/sh\nexit 0\n"));
    item.install.mode = "0755";
    const result = validatePluginPackage(item.plugin, item.options);
    expect(result.valid).toBe(true);
    expect(result.manifestModules[0]!.copy_asset!.mode).toBe("0755");
    expect(result.manifestModules[0]!.install).toEqual([]);
  });

  test("refuses an absent, undeclared, duplicate or changed asset snapshot", () => {
    for (const change of ["missing", "undeclared", "duplicate", "bytes", "size", "digest"] as const) {
      const item = copyAssetFixture();
      if (change === "missing") item.options.assets = undefined;
      if (change === "undeclared") item.plugin.extensions = {};
      if (change === "duplicate") item.plugin.extensions = { archiveFiles: [
        { path: "assets/config.json", sha256: item.asset.sha256 },
        { path: "assets/config.json", sha256: item.asset.sha256 },
      ] };
      if (change === "bytes") item.asset.bytes[0] = item.asset.bytes[0]! ^ 1;
      if (change === "size") item.asset.sizeBytes++;
      if (change === "digest") item.asset.sha256 = "c".repeat(64);
      const result = validatePluginPackage(item.plugin, item.options);
      expect(result.valid).toBe(false);
      expect(result.manifestModules).toEqual([]);
      expect(result.diagnostics.some((entry) => entry.code === "plugin_artifact_hash_required")).toBe(true);
    }
  });

  test("refuses noncanonical destinations and sources outside declared assets", () => {
    const paths = ["/absolute", "../escape", "a/../escape", "a//file", "a/./file", "a/", "a\\file", ".hidden", "-option", "a b", "a\nfile", "a".repeat(256)];
    for (const value of paths) {
      const item = copyAssetFixture();
      item.install.targetPath = value;
      const result = validatePluginPackage(item.plugin, item.options);
      expect(result.valid).toBe(false);
      expect(result.diagnostics.some((entry) => entry.path === "modules[0].install.targetPath")).toBe(true);
    }
    for (const sourcePath of ["docs/config.json", "README.md", "assets/../config.json"]) {
      const item = copyAssetFixture();
      item.install.sourcePath = sourcePath;
      item.plugin.extensions = { archiveFiles: [{ path: sourcePath, sha256: item.asset.sha256 }] };
      item.options.assets = { [sourcePath]: item.asset };
      expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
    }
  });

  test("refuses nonconcrete modes, undeclared capabilities and contradictory recipes", () => {
    for (const mode of ["644", "755", "04755", "0777", "static", "", 0o644]) {
      const item = copyAssetFixture();
      item.install.mode = mode;
      expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
    }
    for (const field of ["sha256", "sizeBytes", "url", "runner", "script", "commands"]) {
      const item = copyAssetFixture();
      item.install[field] = "unreviewed";
      expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
    }
    for (const field of ["verified_installer", "copy_asset", "installed_check", "pre_install_check", "verify_run_as"]) {
      const item = copyAssetFixture();
      item.module[field] = {};
      expect(validatePluginPackage(item.plugin, item.options).valid).toBe(false);
    }
    const item = copyAssetFixture();
    item.plugin.capabilities = { allowed: [], reviewRequired: [], disallowed: [] };
    expect(diagnosticCodes(item.plugin, item.options)).toContain("plugin_capability_undeclared");
  });

  test("requires doctor_check only for optional explicit command checks", () => {
    const item = copyAssetFixture();
    item.module.verify = [{ kind: "command_exists", command: "example" }];
    expect(diagnosticCodes(item.plugin, item.options)).toContain("plugin_capability_undeclared");
    item.plugin.capabilities = { allowed: ["copy_asset", "doctor_check"], reviewRequired: [], disallowed: [] };
    expect(validatePluginPackage(item.plugin, item.options).valid).toBe(true);
  });

  test("canonical module schema refuses mixed recipes, elevation and unbound copies", () => {
    const item = copyAssetFixture();
    const module = validatePluginPackage(item.plugin, item.options).manifestModules[0]!;
    for (const override of [
      { install: ["echo unreviewed"] }, { enabled_by_default: true }, { run_as: "root" },
      { plugin: undefined }, { id: "tools.example" },
      { verified_installer: { tool: "example_tools", runner: "bash", env: [], args: [] } },
      { installed_check: { command: "true", run_as: "target_user" } },
      { copy_asset: { ...module.copy_asset, mode: "04755" } },
    ]) expect(ModuleSchema.safeParse({ ...module, ...override }).success).toBe(false);
    const installer = validPlugin();
    (installer.modules as Record<string, unknown>[])[0]!.verify = [];
    expect(validatePluginPackage(installer, validationOptions()).valid).toBe(false);
  });
});

describe("validatePluginPackage", () => {
  test("accepts a valid verified-installer plugin and returns normalized modules", () => {
    const result = validatePluginPackage(validPlugin(), validationOptions());

    expect(result.valid).toBe(true);
    expect(result.diagnostics).toHaveLength(0);
    expect(result.manifestModules).toHaveLength(1);
    expect(result.manifestModules[0].id).toBe("plugin.example_tools.cli");
    expect(result.manifestModules[0].verified_installer?.tool).toBe("example_tools");
    expect(result.manifestModules[0].verified_installer?.url).toBe(INSTALLER_URL);
    expect(result.manifestModules[0].verify).toEqual(["command -v -- example >/dev/null 2>&1"]);
    expect(result.manifestModules[0].plugin).toEqual({
      packageId: "example.tools",
      version: "1.2.3",
      pluginSha256: PACKAGE_CHECKSUM,
      sourceRef: "main",
      sourceCommit: "0123456789abcdef0123456789abcdef01234567",
    });
    expect(ModuleSchema.safeParse(result.manifestModules[0]).success).toBe(true);
  });

  test("rejects unsupported schema versions", () => {
    const plugin = validPlugin();
    plugin.schemaVersion = 99;

    expect(diagnosticCodes(plugin)).toContain("plugin_schema_unsupported");
  });

  test("rejects control characters in package versions before normalization", () => {
    const plugin = validPlugin();
    plugin.version = "1.2.3\nprintf compromised";

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "version",
        message: expect.stringContaining("control characters"),
      }),
    );
  });

  test("rejects packages authored for a different ACFS manifest version", () => {
    const plugin = validPlugin();
    const provenance = plugin.provenance as Record<string, unknown>;
    provenance.acfsManifestVersion = 2;

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_schema_unsupported",
        path: "provenance.acfsManifestVersion",
      }),
    );
  });

  test("rejects malformed provenance timestamps", () => {
    const plugin = validPlugin();
    const provenance = plugin.provenance as Record<string, unknown>;
    provenance.generatedAt = "2026-05-08 00:00:00";

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "provenance.generatedAt",
      }),
    );
  });

  test("rejects non-HTTPS plugin documentation URLs before web normalization", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], docs_url: "javascript:alert(1)" };

    const result = validatePluginPackage(plugin, validationOptions());
    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "modules[0].docs_url",
      }),
    );
  });

  test("rejects non-HTTPS external plugin web links", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      web: { href: "http://example.com/plugin" },
    };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "modules[0].web.href",
      }),
    );
  });

  test("rejects scheme-relative plugin web links", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      web: { href: "//attacker" },
    };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "modules[0].web.href",
      }),
    );
  });

  test("rejects a package when no independently trusted archive hash is supplied", () => {
    const result = validatePluginPackage(
      validPlugin(),
      validationOptions({ expectedPackageSha256: undefined }),
    );

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_package_hash_mismatch",
        path: "<package>",
        context: expect.objectContaining({ expectedPackageSha256Prefix: "<missing>" }),
      }),
    );
    expect(result.manifestModules).toHaveLength(0);
  });

  test("rejects an archive hash mismatch without exposing full hashes", () => {
    const actualHash = "b".repeat(64);
    const result = validatePluginPackage(
      validPlugin(),
      validationOptions({ packageSha256: actualHash }),
    );

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_package_hash_mismatch",
        context: {
          packageSha256Prefix: actualHash.slice(0, 12),
          expectedPackageSha256Prefix: PACKAGE_CHECKSUM.slice(0, 12),
        },
      }),
    );
    expect(formatPluginDiagnostics(result)).not.toContain(actualHash);
    expect(formatPluginDiagnostics(result)).not.toContain(PACKAGE_CHECKSUM);
  });

  test("rejects a malformed actual archive hash without echoing it", () => {
    const malformedHash = "z".repeat(64);
    const result = validatePluginPackage(
      validPlugin(),
      validationOptions({ packageSha256: malformedHash }),
    );

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_package_hash_mismatch",
        context: {
          packageSha256Prefix: "<invalid>",
          expectedPackageSha256Prefix: PACKAGE_CHECKSUM.slice(0, 12),
        },
      }),
    );
    expect(formatPluginDiagnostics(result)).not.toContain(malformedHash);
    expect(result.manifestModules).toHaveLength(0);
  });

  test("detects duplicate plugin module IDs", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules.push(structuredClone(modules[0]));

    expect(diagnosticCodes(plugin)).toContain("plugin_module_collision");
  });

  test("detects first-party module ID collisions", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], id: "lang.bun" };

    const codes = diagnosticCodes(plugin);
    expect(codes).toContain("plugin_module_collision");
    expect(codes).toContain("plugin_generated_function_collision");
  });

  test("does not claim a function collision with orchestration-owned modules", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], id: "lang.bun" };
    const manifest = firstPartyManifest();
    const bun = manifest.modules.find((module) => module.id === "lang.bun");
    if (!bun) throw new Error("test fixture missing lang.bun");
    bun.generated = false;

    const codes = diagnosticCodes(plugin, validationOptions({ firstPartyManifest: manifest }));
    expect(codes).toContain("plugin_module_collision");
    expect(codes).not.toContain("plugin_generated_function_collision");
  });

  test("detects generated function collisions with already loaded plugins", () => {
    const result = validatePluginPackage(
      validPlugin(),
      validationOptions({ existingPluginModuleIds: ["plugin.example.tools.cli"] }),
    );

    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_generated_function_collision",
        moduleId: "plugin.example_tools.cli",
      }),
    );
  });

  test("rejects categories outside the shared canonical category set", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], category: "tooling" };

    expect(diagnosticCodes(plugin)).toContain("plugin_missing_required_field");
  });

  test("reuses one-shot existing plugin iterables across all validation passes", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], dependencies: ["plugin.other.dep"] };
    const existingPluginIds = (function* () {
      yield "plugin.other.dep";
    })();

    const result = validatePluginPackage(
      plugin,
      validationOptions({ existingPluginModuleIds: existingPluginIds }),
    );

    expect(
      result.diagnostics.some((diagnostic) => diagnostic.code === "plugin_dependency_invalid"),
    ).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_review_required",
        path: "modules[0].dependencies",
      }),
    );
  });

  test("rejects missing verified-installer checksum entries", () => {
    const result = validatePluginPackage(validPlugin(), validationOptions({ installers: {} }));

    expect(result.valid).toBe(false);
    expect(result.diagnostics[0].code).toBe("plugin_verified_installer_checksum_required");
    expect(formatPluginDiagnostics(result)).toContain(
      "plugin_verified_installer_checksum_required",
    );
  });

  test("rejects verified-installer URL drift from checksums.yaml", () => {
    const result = validatePluginPackage(
      validPlugin(),
      validationOptions({
        installers: {
          example_tools: {
            url: "https://example.com/other-install.sh",
            sha256: INSTALLER_CHECKSUM,
          },
        },
      }),
    );

    expect(result.valid).toBe(false);
    expect(
      result.diagnostics.some(
        (diagnostic) => diagnostic.code === "plugin_verified_installer_checksum_required",
      ),
    ).toBe(true);
  });

  test("rejects unsupported verified-installer runners", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        ...((modules[0].install as Record<string, unknown>) ?? {}),
        runner: "python",
      },
    };

    expect(diagnosticCodes(plugin)).toContain("plugin_disallowed_behavior");
  });

  test("rejects malformed verified-installer arrays instead of silently dropping them", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        ...((modules[0].install as Record<string, unknown>) ?? {}),
        env: [42],
        args: "--yes",
      },
    };

    const invalidPaths = validatePluginPackage(plugin, validationOptions())
      .diagnostics.filter((diagnostic) => diagnostic.code === "plugin_missing_required_field")
      .map((diagnostic) => diagnostic.path);
    expect(invalidPaths).toContain("modules[0].install.env");
    expect(invalidPaths).toContain("modules[0].install.args");
  });

  test("rejects environment variables that could bypass the verified installer file", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        ...((modules[0].install as Record<string, unknown>) ?? {}),
        env: ["BASH_ENV=/tmp/unreviewed-startup"],
      },
    };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        path: "modules[0].install.env",
      }),
    );
  });

  test("rejects the runner-option delimiter that can execute before the verified file", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        ...((modules[0].install as Record<string, unknown>) ?? {}),
        args: ["-c", "echo unverified", "--"],
      },
    };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        path: "modules[0].install.args",
      }),
    );
  });

  test("rejects raw verification shell commands", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], verify: ["example --version"] };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "modules[0].verify[0]",
      }),
    );
  });

  test("rejects shell syntax in declarative command-existence checks", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      verify: [{ kind: "command_exists", command: "example;false" }],
    };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "modules[0].verify[0].command",
      }),
    );
  });

  test("requires doctor_check capability for module verification commands", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };

    expect(diagnosticCodes(plugin)).toContain("plugin_capability_undeclared");
  });

  test("requires web_metadata capability when a module supplies web metadata", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      web: { display_name: "Example CLI" },
    };

    expect(diagnosticCodes(plugin)).toContain("plugin_capability_undeclared");
  });

  test("rejects verification commands when doctor_check is declared but disallowed", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency", "default_enabled_module"],
      disallowed: ["arbitrary_shell", "secret_values", "doctor_check"],
    };

    const codes = diagnosticCodes(plugin);
    expect(codes).toContain("plugin_disallowed_behavior");
    expect(codes).not.toContain("plugin_capability_undeclared");
  });

  test("rejects web metadata when web_metadata is declared but disallowed", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency", "default_enabled_module"],
      disallowed: ["arbitrary_shell", "secret_values", "web_metadata"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      web: { display_name: "Example CLI" },
    };

    const codes = diagnosticCodes(plugin);
    expect(codes).toContain("plugin_disallowed_behavior");
    expect(codes).not.toContain("plugin_capability_undeclared");
  });

  test("rejects dependency on missing modules", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], dependencies: ["missing.module"] };

    expect(diagnosticCodes(plugin)).toContain("plugin_dependency_invalid");
  });

  test("rejects unsupported target platforms", () => {
    const result = validatePluginPackage(
      validPlugin(),
      validationOptions({
        target: {
          os: "ubuntu",
          version: "25.10",
          arch: "aarch64",
          libc: "glibc",
        },
      }),
    );

    expect(result.valid).toBe(false);
    expect(result.diagnostics[0].code).toBe("plugin_target_unsupported");
  });

  test("fails closed when the validation target is omitted", () => {
    const result = validatePluginPackage(validPlugin(), validationOptions({ target: undefined }));

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_target_unsupported",
        path: "<validation-target>",
      }),
    );
  });

  test("rejects disallowed executable install fields", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "verified_installer",
        tool: "example_tools",
        url: INSTALLER_URL,
        runner: "bash",
        command: "curl https://example.com/install.sh | bash",
      },
    };

    expect(diagnosticCodes(plugin)).toContain("plugin_disallowed_behavior");
  });

  test("rejects executable fields hidden inside nested install metadata", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "verified_installer",
        tool: "example_tools",
        url: INSTALLER_URL,
        runner: "bash",
        extensions: {
          payload: {
            command: "ignored-but-executable-shaped",
          },
        },
      },
    };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        path: "modules[0].install.extensions.payload.command",
      }),
    );
  });

  test("rejects non-normalized plugin artifact target paths", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["release_artifact", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "release_artifact",
        url: "https://example.com/tool.tar.gz",
        sha256: ARTIFACT_CHECKSUM,
        assetId: "example-linux-x86_64",
        targetPath: "bin/./example",
        mode: "executable",
      },
    };

    expect(diagnosticCodes(plugin)).toContain("plugin_archive_layout_invalid");
  });

  test("refuses legacy archive-shaped release recipes without explicit raw format", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["release_artifact", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "release_artifact",
        url: "https://example.com/tool.tar.gz",
        sha256: ARTIFACT_CHECKSUM,
        assetId: "example-linux-x86_64",
        targetPath: "bin/example",
        mode: "executable",
      },
    };

    const result = validatePluginPackage(plugin, validationOptions());
    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        path: "modules[0].install.format",
      }),
    );
  });

  test("requires all declarative release artifact fields", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["release_artifact", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "release_artifact",
        url: "https://example.com/tool.tar.gz",
        sha256: ARTIFACT_CHECKSUM,
        targetPath: "bin/example",
      },
    };

    const missingPaths = validatePluginPackage(plugin, validationOptions())
      .diagnostics.filter((diagnostic) => diagnostic.code === "plugin_missing_required_field")
      .map((diagnostic) => diagnostic.path);
    expect(missingPaths).toContain("modules[0].install.assetId");
    expect(missingPaths).toContain("modules[0].install.mode");
  });

  test("requires all declarative copy asset fields", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["copy_asset", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "copy_asset",
        sourcePath: "assets/example",
        targetPath: "bin/example",
      },
    };

    const missingPaths = validatePluginPackage(plugin, validationOptions())
      .diagnostics.filter((diagnostic) => diagnostic.code === "plugin_missing_required_field")
      .map((diagnostic) => diagnostic.path);
    expect(missingPaths).toContain("modules[0].install.assetId");
    expect(missingPaths).toContain("modules[0].install.mode");
  });

  test("requires a manual step blocking decision", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["manual_step", "doctor_check"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      install: {
        kind: "manual_step",
        summary: "Complete the documented setup.",
        docs_url: "https://example.com/manual-setup",
      },
    };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_missing_required_field",
        path: "modules[0].install.blocking",
      }),
    );
  });

  test("rejects credential-bearing fields without echoing values", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    const forbiddenKey = ["to", "ken"].join("");
    modules[0] = { ...modules[0], [forbiddenKey]: "redacted-fixture-value" };

    const result = validatePluginPackage(plugin, validationOptions());
    const secretDiagnostic = result.diagnostics.find(
      (diagnostic) => diagnostic.code === "plugin_secret_material_refused",
    );

    expect(secretDiagnostic).toBeDefined();
    expect(secretDiagnostic?.context?.value).toBe("<redacted>");
    expect(result.package).toBeUndefined();
    expect(formatPluginDiagnostics(result)).not.toContain("redacted-fixture-value");
  });

  test("rejects compound credential field names instead of requiring an exact key match", () => { // ubs:ignore[js.security.hardcoded-secrets] - This test deliberately rejects a synthetic credential value.
    const plugin = validPlugin();
    plugin.extensions = { databasePassword: "short-secret-value" }; // ubs:ignore[js.security.hardcoded-secrets] - Synthetic rejection fixture, not a credential.

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.package).toBeUndefined();
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_secret_material_refused",
        path: "extensions.databasePassword",
      }),
    );
    expect(JSON.stringify(result)).not.toContain("short-secret-value");
  });

  test("rejects split multi-word credential phrases inside longer field names", () => {
    for (const credentialField of ["rotatedApiKeyValue", "backup_private_key_path"]) {
      const plugin = validPlugin();
      plugin.extensions = { [credentialField]: "short-auth-value" };

      const result = validatePluginPackage(plugin, validationOptions());

      expect(result.valid).toBe(false);
      expect(result.package).toBeUndefined();
      expect(result.diagnostics).toContainEqual(
        expect.objectContaining({
          code: "plugin_secret_material_refused",
          path: `extensions.${credentialField}`,
        }),
      );
      expect(JSON.stringify(result)).not.toContain("short-auth-value");
    }
  });

  test("rejects and redacts credentials embedded in URL userinfo", () => {
    const plugin = validPlugin();
    plugin.extensions = {
      endpoint: "https://alice:swordfish@example.com/plugin",
    };

    const result = validatePluginPackage(plugin, validationOptions());
    const serialized = JSON.stringify(result);

    expect(result.valid).toBe(false);
    expect(result.package).toBeUndefined();
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_secret_material_refused",
        path: "extensions.endpoint",
      }),
    );
    expect(serialized).not.toContain("alice");
    expect(serialized).not.toContain("swordfish");
  });

  test("rejects embedded IPv6 literals without returning the host value", () => {
    const plugin = validPlugin();
    const hostValue = ["2001", "db8", "", "42"].join(":");
    plugin.description = `Private deployment host [${hostValue}]`;

    const result = validatePluginPackage(plugin, validationOptions());
    const serialized = JSON.stringify(result);

    expect(result.valid).toBe(false);
    expect(result.package).toBeUndefined();
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_secret_material_refused",
        path: "description",
      }),
    );
    expect(serialized).not.toContain(hostValue);
  });

  test("rejects representative provider token shapes beyond legacy prefixes", () => {
    const tokenValues = [
      ["github", "_pat_", "A1".repeat(16)].join(""),
      ["hvs", ".", "A1".repeat(12)].join(""),
      ["xoxb", "-", "A1".repeat(8)].join(""),
      ["AKIA", "A1".repeat(8)].join(""),
      ["AIza", "A1".repeat(16)].join(""),
    ];

    for (const tokenValue of tokenValues) {
      const plugin = validPlugin();
      plugin.description = `Credential ${tokenValue}`;

      const result = validatePluginPackage(plugin, validationOptions());
      expect(result.valid).toBe(false);
      expect(result.package).toBeUndefined();
      expect(result.diagnostics).toContainEqual(
        expect.objectContaining({
          code: "plugin_secret_material_refused",
          path: "description",
        }),
      );
      expect(JSON.stringify(result)).not.toContain(tokenValue);
    }
  });

  test("fails closed on cyclic input instead of recursing indefinitely", () => {
    const plugin = validPlugin();
    const cyclicExtension: Record<string, unknown> = {};
    cyclicExtension.self = cyclicExtension;
    plugin.extensions = cyclicExtension;

    expect(() => validatePluginPackage(plugin, validationOptions())).not.toThrow();
    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("cyclic object references"),
      }),
    );
  });

  test("rejects accessor-bearing input without invoking the accessor", () => {
    const plugin = validPlugin();
    const extensions: Record<string, unknown> = {};
    let accessorInvoked = false;
    Object.defineProperty(extensions, "payload", {
      enumerable: true,
      get() {
        accessorInvoked = true;
        throw new Error("accessor must not execute");
      },
    });
    plugin.extensions = extensions;

    const result = validatePluginPackage(plugin, validationOptions());

    expect(accessorInvoked).toBe(false);
    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("accessor properties"),
      }),
    );
  });

  test("rejects hostile array prototypes without invoking inherited methods", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as unknown[];
    let inheritedMethodInvoked = false;
    const hostilePrototype = Object.create(Array.prototype) as Record<string, unknown>;
    Object.defineProperty(hostilePrototype, "map", {
      value() {
        inheritedMethodInvoked = true;
        throw new Error("inherited array method must not execute");
      },
    });
    Object.setPrototypeOf(modules, hostilePrototype);

    const result = validatePluginPackage(plugin, validationOptions());

    expect(inheritedMethodInvoked).toBe(false);
    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("standard JSON arrays"),
      }),
    );
  });

  test("rejects proxy input without invoking reflection traps", () => {
    const plugin = validPlugin();
    let reflectionTrapInvoked = false;
    plugin.extensions = new Proxy(
      {},
      {
        getPrototypeOf() {
          reflectionTrapInvoked = true;
          throw new Error("proxy reflection trap must not execute");
        },
        ownKeys() {
          reflectionTrapInvoked = true;
          throw new Error("proxy reflection trap must not execute");
        },
      },
    );

    const result = validatePluginPackage(plugin, validationOptions());

    expect(reflectionTrapInvoked).toBe(false);
    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("Proxy objects"),
      }),
    );
  });

  test("bounds direct object validation by JSON node count", () => {
    const plugin = validPlugin();
    plugin.extensions = {
      nodes: Array.from({ length: MAX_PLUGIN_JSON_NODES }, () => null),
    };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("maximum JSON node count"),
      }),
    );
  });

  test("applies the direct object string budget in UTF-8 bytes", () => {
    const plugin = validPlugin();
    plugin.extensions = {
      multibyteText: "界".repeat(Math.floor(MAX_PLUGIN_MANIFEST_BYTES / 3) + 1),
    };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("accepted size budget"),
      }),
    );
  });

  test("includes object keys in the direct object string budget", () => {
    const plugin = validPlugin();
    const oversizedKey = "k".repeat(MAX_PLUGIN_MANIFEST_BYTES + 1);
    plugin.extensions = { [oversizedKey]: null };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("accepted size budget"),
        path: "<root>",
      }),
    );
  });

  test("rejects sparse arrays whose declared length exceeds the validation budget", () => {
    const plugin = validPlugin();
    const sparseEntries: unknown[] = [];
    sparseEntries.length = MAX_PLUGIN_JSON_NODES + 1;
    plugin.extensions = { sparseEntries };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("maximum item count"),
      }),
    );
  });

  test("rejects sparse arrays even when their declared length is within budget", () => {
    const plugin = validPlugin();
    const sparseEntries: unknown[] = [];
    sparseEntries.length = 3;
    sparseEntries[1] = "present";
    plugin.extensions = { sparseEntries };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("sparse arrays"),
      }),
    );
  });

  test("rejects direct object values outside the JSON primitive domain", () => {
    const nonJsonValues: unknown[] = [
      undefined,
      1n,
      Symbol("not-json"),
      () => true,
      Number.NaN,
      Number.POSITIVE_INFINITY,
    ];

    for (const nonJsonValue of nonJsonValues) {
      const plugin = validPlugin();
      plugin.extensions = { nonJsonValue };

      const result = validatePluginPackage(plugin, validationOptions());

      expect(result.valid).toBe(false);
      expect(result.package).toBeUndefined();
      expect(result.diagnostics).toContainEqual(
        expect.objectContaining({
          code: "plugin_disallowed_behavior",
        }),
      );
      expect(() => JSON.stringify(result)).not.toThrow();
    }
  });

  test("does not confuse ordinary words containing secret-name substrings with credential fields", () => {
    const plugin = validPlugin();
    plugin.extensions = {
      tokenizerModel: "sentencepiece",
      sessionlessMode: true,
    };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(true);
    expect(result.diagnostics).toHaveLength(0);
  });

  test("rejects and redacts credential material embedded in a field name", () => {
    const plugin = validPlugin();
    const credentialLikeKey = ["ghp_", "A1".repeat(12)].join("");
    plugin.extensions = { [credentialLikeKey]: "ignored" };

    const result = validatePluginPackage(plugin, validationOptions());
    const serializedDiagnostics = JSON.stringify(result.diagnostics);

    expect(result.valid).toBe(false);
    expect(result.package).toBeUndefined();
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_secret_material_refused",
        path: "<redacted>",
      }),
    );
    expect(serializedDiagnostics).not.toContain(credentialLikeKey);
    expect(formatPluginDiagnostics(result)).not.toContain(credentialLikeKey);
  });

  test("surfaces review-required root execution", () => {
    const plugin = validPlugin();
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], run_as: "root" };

    const result = validatePluginPackage(plugin, validationOptions());

    expect(result.valid).toBe(false);
    expect(
      result.diagnostics.some((diagnostic) => diagnostic.code === "plugin_review_required"),
    ).toBe(true);
  });

  test("does not let a package self-classify root execution as allowed", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer", "doctor_check", "root_run_as"],
      reviewRequired: ["cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], run_as: "root" };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_review_required",
        path: "modules[0].run_as",
      }),
    );
  });

  test("treats current-user execution as review-required because the installer may be root", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer", "doctor_check", "root_run_as"],
      reviewRequired: ["cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], run_as: "current" };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_review_required",
        path: "modules[0].run_as",
      }),
    );
  });

  test("does not let a package self-classify cross-plugin dependencies as allowed", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer", "doctor_check", "cross_plugin_dependency"],
      reviewRequired: ["root_run_as"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], dependencies: ["plugin.other.dep"] };

    expect(
      validatePluginPackage(
        plugin,
        validationOptions({ existingPluginModuleIds: ["plugin.other.dep"] }),
      ).diagnostics,
    ).toContainEqual(
      expect.objectContaining({
        code: "plugin_review_required",
        path: "modules[0].dependencies",
      }),
    );
  });

  test("requires maintainer review before a plugin module is enabled by default", () => {
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer", "doctor_check", "default_enabled_module"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = { ...modules[0], enabled_by_default: true };

    expect(validatePluginPackage(plugin, validationOptions()).diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_review_required",
        path: "modules[0].enabled_by_default",
      }),
    );
  });
});

describe("loadPluginManifestFromFile", () => {
  test("loads and validates a valid JSON plugin file", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-plugin-test-"));
    const pluginPath = join(dir, "plugin.json");
    const plugin = validPlugin();
    const pluginBytes = JSON.stringify(plugin, null, 2);
    writeFileSync(pluginPath, pluginBytes, "utf-8");

    const result = loadPluginManifestFromFile(pluginPath, validationOptions());
    expect(result.valid).toBe(true);
    expect(result.manifestModules.length).toBe(1);
    expect(result.manifestModules[0].id).toBe("plugin.example_tools.cli");
    expect(result.manifestModules[0].plugin?.pluginSha256).toBe(PACKAGE_CHECKSUM);
  });

  test("refuses to infer an archive hash from extracted manifest bytes", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-untrusted-plugin-test-"));
    const pluginPath = join(dir, "plugin.json");
    writeFileSync(pluginPath, JSON.stringify(validPlugin()), "utf-8");
    const opts = validationOptions();
    delete opts.expectedPackageSha256;
    delete opts.packageSha256;

    const result = loadPluginManifestFromFile(pluginPath, opts);

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "plugin_package_hash_mismatch",
        context: {
          packageSha256Prefix: "<missing>",
          expectedPackageSha256Prefix: "<missing>",
        },
      }),
    );
  });

  test("refuses YAML before parsing even when its content is valid JSON", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-yaml-plugin-test-"));
    const pluginPath = join(dir, "plugin.yaml");
    const pluginBytes = JSON.stringify(validPlugin());
    writeFileSync(pluginPath, pluginBytes, "utf-8");

    const result = loadPluginManifestFromFile(pluginPath, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toEqual([
      expect.objectContaining({
        code: "plugin_archive_layout_invalid",
        path: "<file>",
      }),
    ]);
  });

  test("refuses an oversized manifest before syntax parsing", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-oversized-plugin-test-"));
    const pluginPath = join(dir, "plugin.json");
    writeFileSync(pluginPath, "{", "utf-8");
    truncateSync(pluginPath, MAX_PLUGIN_MANIFEST_BYTES + 1);

    const result = loadPluginManifestFromFile(pluginPath, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toEqual([
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        path: "<file>",
        context: {
          sizeBytes: MAX_PLUGIN_MANIFEST_BYTES + 1,
          maximumBytes: MAX_PLUGIN_MANIFEST_BYTES,
        },
      }),
    ]);
  });

  test("refuses invalid UTF-8 that a lossy decoder could turn into valid JSON", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-invalid-utf8-plugin-test-"));
    const pluginPath = join(dir, "plugin.json");
    const pluginBytes = Buffer.from(JSON.stringify(validPlugin()), "utf-8");
    const displayNameOffset = pluginBytes.indexOf(Buffer.from("Example Tools"));
    expect(displayNameOffset).toBeGreaterThanOrEqual(0);
    pluginBytes[displayNameOffset] = 0xff;
    writeFileSync(pluginPath, pluginBytes);

    const result = loadPluginManifestFromFile(pluginPath, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toEqual([
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("valid UTF-8"),
      }),
    ]);
  });

  test("refuses duplicate JSON keys instead of silently accepting the last value", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-duplicate-key-plugin-test-"));
    const pluginPath = join(dir, "plugin.json");
    const pluginBytes = JSON.stringify(validPlugin()).replace(
      '"displayName":"Example Tools"',
      '"displayName":"Decoy","displayName":"Example Tools"',
    );
    writeFileSync(pluginPath, pluginBytes, "utf-8");

    const result = loadPluginManifestFromFile(pluginPath, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toEqual([
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("duplicate object keys"),
      }),
    ]);
  });

  test("refuses excessive JSON nesting before recursive schema inspection", () => {
    const dir = mkdtempSync(join(tmpdir(), "acfs-deep-json-plugin-test-"));
    const pluginPath = join(dir, "plugin.json");
    const plugin = validPlugin();
    const nestedValue = `${'{"next":'.repeat(MAX_PLUGIN_JSON_NESTING_DEPTH + 1)}null${"}".repeat(MAX_PLUGIN_JSON_NESTING_DEPTH + 1)}`;
    const pluginBytes = JSON.stringify({ ...plugin, extensions: undefined }).replace(
      /}$/,
      `,"extensions":${nestedValue}}`,
    );
    writeFileSync(pluginPath, pluginBytes, "utf-8");

    const result = loadPluginManifestFromFile(pluginPath, validationOptions());

    expect(result.valid).toBe(false);
    expect(result.manifestModules).toHaveLength(0);
    expect(result.diagnostics).toEqual([
      expect.objectContaining({
        code: "plugin_disallowed_behavior",
        message: expect.stringContaining("maximum JSON nesting depth"),
      }),
    ]);
  });

  test("fails closed on non-existent or invalid JSON file", () => {
    const missingPath = "/non/existent/path/plugin.json";
    const result = loadPluginManifestFromFile(missingPath, validationOptions());
    expect(result.valid).toBe(false);
    expect(result.diagnostics.length).toBeGreaterThan(0);
    expect(formatPluginDiagnostics(result)).not.toContain(missingPath);
  });
});

describe("collectPluginInputPaths", () => {
  test("keeps unbound plugin paths behind the activation trust boundary", () => {
    expect(() => enforcePluginActivationBoundary([])).not.toThrow();
    expect(() => enforcePluginActivationBoundary(["/tmp/plugin.json"])).toThrow(
      PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE,
    );
    const ambientPaths = collectPluginInputPaths([], { ACFS_PLUGIN_PATHS: "plugin.json" }, "/tmp");
    expect(() => enforcePluginActivationBoundary(ambientPaths)).toThrow(
      PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE,
    );
  });

  test("refuses raw plugin inputs before resolving paths or reading directories", () => {
    const unavailable = () => PLUGIN_ACTIVATION_UNAVAILABLE_MESSAGE;
    expect(() =>
      enforceRawPluginActivationBoundary(
        ["--validate", "--plugin", "/definitely/missing/plugin.json"],
        {},
      ),
    ).toThrow(unavailable());
    expect(() =>
      enforceRawPluginActivationBoundary(["--plugins-dir=/definitely/missing/plugins"], {}),
    ).toThrow(unavailable());
    expect(() =>
      enforceRawPluginActivationBoundary([], {
        ACFS_PLUGIN_PATHS: "/definitely/missing/plugin.json",
      }),
    ).toThrow(unavailable());
    expect(() =>
      enforceRawPluginActivationBoundary([], {
        ACFS_PLUGINS_DIR: "/definitely/missing/plugins",
      }),
    ).toThrow(unavailable());
    expect(() => enforceRawPluginActivationBoundary(["--validate"], {})).not.toThrow();
  });

  test("accepts documented control flags but rejects unknown arguments", () => {
    expect(
      collectPluginInputPaths(
        ["--dry-run", "--verbose", "--validate", "--diff", "--help", "-h"],
        {},
      ),
    ).toEqual([]);

    expect(() => collectPluginInputPaths(["--plguin", "plugin.json"], {})).toThrow(
      "Unknown generator option: --plguin",
    );
    expect(() => collectPluginInputPaths(["plugin.json"], {})).toThrow(
      "Unexpected positional argument: plugin.json",
    );
  });

  test("refuses missing option values and missing directories", () => {
    const workingDirectory = mkdtempSync(join(tmpdir(), "acfs-plugin-input-errors-"));

    expect(() => collectPluginInputPaths(["--plugin"], {}, workingDirectory)).toThrow(
      "--plugin requires a value",
    );
    expect(() =>
      collectPluginInputPaths(["--plugins-dir", "missing"], {}, workingDirectory),
    ).toThrow("is not a readable plugin package directory");
  });

  test("expands supported directory entries deterministically", () => {
    const directory = mkdtempSync(join(tmpdir(), "acfs-plugin-inputs-"));
    const first = join(directory, "a.json");
    const second = join(directory, "b.json");
    writeFileSync(second, "{}\n", "utf8");
    writeFileSync(first, "{}\n", "utf8");
    writeFileSync(join(directory, "ignored.yaml"), "{}\n", "utf8");
    writeFileSync(join(directory, "notes.txt"), "ignored\n", "utf8");

    expect(collectPluginInputPaths(["--plugins-dir", directory], {})).toEqual([first, second]);
  });

  test("refuses explicitly configured empty plugin inputs", () => {
    const directory = mkdtempSync(join(tmpdir(), "acfs-empty-plugin-inputs-"));

    expect(() => collectPluginInputPaths([], { ACFS_PLUGIN_PATHS: "  " })).toThrow(
      "ACFS_PLUGIN_PATHS must name at least one plugin package",
    );
    expect(() => collectPluginInputPaths([], { ACFS_PLUGINS_DIR: directory })).toThrow(
      "contains no JSON plugin packages",
    );
  });
});

describe("mergeValidatedPlugins", () => {
  test("merges validated plugin modules into manifest without modifying original", () => {
    const manifest = firstPartyManifest();
    const plugin = validPlugin();
    const validationResult = validatePluginPackage(plugin, validationOptions());
    expect(validationResult.valid).toBe(true);

    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    expect(merged.modules.length).toBe(manifest.modules.length + 1);
    expect(merged.modules.some((m) => m.id === "plugin.example_tools.cli")).toBe(true);
    // Original manifest is unmodified
    expect(manifest.modules.length).toBe(2);
  });

  test("throws if attempting to merge an invalid plugin result", () => {
    const manifest = firstPartyManifest();
    const invalidResult = {
      valid: false,
      diagnostics: [
        {
          code: "plugin_missing_required_field" as const,
          message: "Invalid plugin",
          path: "<root>",
          severity: "error" as const,
        },
      ],
      manifestModules: [],
    };

    expect(() => mergeValidatedPlugins(manifest, [invalidResult])).toThrow();
  });
});

describe("Installer, doctor, and web metadata generation from validated plugins", () => {
  function reviewedContext(): ReviewedPluginGenerationContext {
    return {
      packageSha256: PACKAGE_CHECKSUM,
      reviewSha256: "d".repeat(64),
      installers: validationOptions().installers!,
      review: {
        schema: "acfs.plugin-review.v1",
        packageId: "example.tools",
        version: "1.2.3",
        sourceCommit: "0123456789abcdef0123456789abcdef01234567",
        packageSha256: PACKAGE_CHECKSUM,
        reviewer: "Generator test maintainer",
        reviewedAt: new Date(Date.now() - 60_000).toISOString(),
        expiresAt: new Date(Date.now() + 86_400_000).toISOString(),
        target: { os: "ubuntu", version: "25.10", arch: "x86_64", libc: "glibc" },
        approvedCapabilities: ["verified_installer", "doctor_check"],
      },
    };
  }

  test("generates category script with plugin module function and labels", () => {
    const manifest = firstPartyManifest();
    const plugin = validPlugin();
    const validationResult = validatePluginPackage(plugin, validationOptions());
    expect(validationResult.valid).toBe(true);

    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    const categoryScript = generateCategoryScript(merged, "tools", reviewedContext());

    expect(categoryScript).toContain("[plugin: example.tools@1.2.3]");
    expect(categoryScript).toContain("d".repeat(64));
  });

  test("refuses plugin execution generation without an independent reviewed context", () => {
    const manifest = firstPartyManifest();
    const validationResult = validatePluginPackage(validPlugin(), validationOptions());
    expect(validationResult.valid).toBe(true);
    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    expect(() => generateCategoryScript(merged, "tools")).toThrow();
    expect(() => generateDoctorChecks(merged)).toThrow();
    expect(() => generateManifestIndex(merged, "test-sha256")).toThrow();
  });

  test("refuses altered normalized plugin provenance despite a reviewed context", () => {
    const manifest = firstPartyManifest();
    const validationResult = validatePluginPackage(validPlugin(), validationOptions());
    expect(validationResult.valid).toBe(true);

    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    const pluginModule = merged.modules.find((module) => module.id === "plugin.example_tools.cli");
    expect(pluginModule?.plugin).toBeDefined();
    pluginModule!.plugin!.version = "1.2.4";
    expect(() => generateCategoryScript(merged, "tools", reviewedContext())).toThrow();
  });

  test("generates doctor checks with plugin verify command and tab delimiter", () => {
    const manifest = firstPartyManifest();
    const plugin = validPlugin();
    const validationResult = validatePluginPackage(plugin, validationOptions());
    expect(validationResult.valid).toBe(true);

    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    const doctorChecks = generateDoctorChecks(merged, reviewedContext());

    expect(doctorChecks).toContain("plugin.example_tools.cli\tExample command-line tool.");
    expect(doctorChecks).toContain("command -v -- example");
  });

  test("generates manifest index with plugin provenance arrays", () => {
    const manifest = firstPartyManifest();
    const plugin = validPlugin();
    const validationResult = validatePluginPackage(plugin, validationOptions());
    expect(validationResult.valid).toBe(true);

    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    const indexScript = generateManifestIndex(merged, "test-sha256", reviewedContext());

    expect(indexScript).toContain("['plugin.example_tools.cli']=\"example.tools\"");
    expect(indexScript).toContain("['plugin.example_tools.cli']=\"1.2.3\"");
    expect(indexScript).toContain("ACFS_MODULE_PLUGIN_PACKAGE=(");
    expect(indexScript).toContain("ACFS_MODULE_PLUGIN_VERSION=(");
    expect(indexScript).toContain("ACFS_MODULE_PLUGIN_SHA256=(");
  });

  test("generates web modules and tools with ManifestPluginProvenance", () => {
    const manifest = firstPartyManifest();
    const plugin = validPlugin();
    plugin.capabilities = {
      allowed: ["verified_installer", "doctor_check", "web_metadata"],
      reviewRequired: ["root_run_as", "cross_plugin_dependency"],
      disallowed: ["arbitrary_shell", "secret_values"],
    };
    const modules = plugin.modules as Record<string, unknown>[];
    modules[0] = {
      ...modules[0],
      web: {
        display_name: "Example CLI",
        tagline: "Example CLI tool",
        cli_name: "example",
        visible: true,
      },
    };
    const validationResult = validatePluginPackage(plugin, validationOptions());
    expect(validationResult.valid).toBe(true);

    const merged = mergeValidatedPlugins(manifest, [validationResult]);
    const webModules = generateWebModules(merged, "1.0.0", "manifest-hash", "checksums-hash");
    const webTools = generateWebTools(merged);
    const webCommands = generateWebCommands(merged);

    expect(webModules).toContain("export interface ManifestPluginProvenance {");
    expect(webModules).toContain('packageId: "example.tools"');
    expect(webModules).toContain('version: "1.2.3"');

    expect(webTools).toContain(
      "import type { ManifestPluginProvenance } from './manifest-modules';",
    );
    expect(webTools).toContain("plugin?: ManifestPluginProvenance;");
    expect(webTools).toContain('packageId: "example.tools"');

    expect(webCommands).toContain('moduleId: "plugin.example_tools.cli"');
    expect(webCommands).toContain('cliName: "example"');
  });
});

describe("Documentation plugin example fixtures", () => {
  // The contract's plugin.json is the example authors copy, so it must validate
  // against the real ACFS manifest (its version and dependencies), not only a
  // synthetic one. (The review-workflow doc stopped carrying a package fixture
  // in f3a93457.)
  test("plugin-manifest-contract example validates against the canonical manifest", () => {
    const docPath = resolve(__dirname, "../../../docs/operations/plugin-manifest-contract.md");
    const docContent = readFileSync(docPath, "utf-8");
    const jsonMatch = docContent.match(/## Manifest Schema[\s\S]*?```json\n([\s\S]*?)\n```/);
    expect(jsonMatch).not.toBeNull();
    const parsed = JSON.parse(jsonMatch![1]);

    const canonical = parseManifestFile(resolve(__dirname, "../../../acfs.manifest.yaml"));
    expect(canonical.success).toBe(true);
    const result = validatePluginPackage(
      parsed,
      validationOptions({
        firstPartyManifest: canonical.data!,
        target: { os: "ubuntu", version: "26.04", arch: "x86_64", libc: "glibc" },
      }),
    );
    if (!result.valid) {
      console.error("Doc example validation failed:", formatPluginDiagnostics(result));
    }
    expect(result.valid).toBe(true);
    expect(result.manifestModules.map((module) => module.id)).toEqual(["plugin.example_tools.cli"]);
  });
});
