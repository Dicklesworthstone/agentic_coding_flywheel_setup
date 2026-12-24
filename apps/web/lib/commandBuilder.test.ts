import { describe, expect, test } from "bun:test";
import {
  chownSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  buildCommands,
  buildHandoffRunbook,
  buildInstallCommand,
  buildInstallCommandDetails,
  buildShareURL,
  buildTeamProfile,
  buildTeamProfileImportDiff,
  formatHandoffRunbookMarkdown,
  formatTeamProfileImportDiffMarkdown,
  formatTeamProfileReviewMarkdown,
  serializeHandoffRunbookJson,
  serializeTeamProfileImportDiffJson,
  serializeTeamProfileJson,
} from "./commandBuilder";
import { getGuidedModuleSelection, type ModuleSelectionInput } from "./moduleSelection";
import {
  buildKeyRepairCommands,
  buildRootKeyRepairCommand,
  buildRootKeyRepairCommandWindows,
  buildSshKeyLoginCommands,
  buildUserKeyRepairCommand,
  buildUserKeyRepairCommandWindows,
  buildWindowsTerminalProfileSshCommand,
  formatScpTarget,
  formatSshTarget,
} from "./sshCommands";
import { withGnuCoreutils } from "./test-support/production-shell";

describe("formatSshTarget", () => {
  test("formats valid IPv4 and IPv6 SSH targets", () => {
    expect(formatSshTarget("root", "203.0.113.42")).toBe("root@203.0.113.42");
    expect(formatSshTarget("ubuntu", "2001:db8::42")).toBe("ubuntu@2001:db8::42");
    expect(formatSshTarget("ubuntu", "[2001:db8::42]")).toBe("ubuntu@2001:db8::42");
    expect(formatSshTarget("ubuntu", "YOUR_VPS_IPV4")).toBe("ubuntu@YOUR_VPS_IPV4");
  });

  test("does not serialize shell metacharacters into copyable SSH targets", () => {
    const target = formatSshTarget("bad user;sudo", "203.0.113.42; touch /tmp/acfs-owned");

    expect(target).toBe("ubuntu@YOUR_VPS_IP");
    expect(target).not.toContain(";");
    expect(target).not.toContain("touch");
    expect(target).not.toContain("bad user");
  });

  test("OpenSSH parses an IPv6 destination as an address without resolving brackets", () => {
    // -G prints effective configuration without opening a network connection;
    // -F avoids depending on the developer's SSH config or ProxyCommand.
    const result = Bun.spawnSync({
      cmd: ["ssh", "-G", "-F", "/dev/null", formatSshTarget("ubuntu", "2001:db8::42")],
      stdout: "pipe",
      stderr: "pipe",
    });
    expect(result.exitCode).toBe(0);
    expect(new TextDecoder().decode(result.stdout).split("\n")).toContain("hostname 2001:db8::42");
  });

  test("copied IPv6 login commands survive shells that reject unmatched globs", () => {
    const login = buildSshKeyLoginCommands("ubuntu", "2001:db8::42");
    const result = Bun.spawnSync({
      cmd: ["bash", "-O", "failglob", "-c", `ssh() { printf '%s\\n' "$@"; }\n${login.command}`],
      stdout: "pipe",
      stderr: "pipe",
    });
    expect(result.exitCode).toBe(0);
    expect(new TextDecoder().decode(result.stdout).trim().split("\n").at(-1)).toBe(
      "ubuntu@2001:db8::42",
    );
  });
});

describe("formatScpTarget", () => {
  test("brackets IPv6 only for SCP's host:path grammar", () => {
    expect(formatScpTarget("root", "2001:db8::42")).toBe("root@[2001:db8::42]");
    expect(formatScpTarget("root", "[2001:db8::42]")).toBe("root@[2001:db8::42]");
    expect(formatScpTarget("ubuntu", "203.0.113.42")).toBe("ubuntu@203.0.113.42");
    expect(formatScpTarget("bad;user", "bad;host")).toBe("ubuntu@YOUR_VPS_IP");
  });
});

describe("buildRootKeyRepairCommand", () => {
  test("copies the ACFS public key through root without appending duplicates", () => {
    const command = buildRootKeyRepairCommand("dev-user", "203.0.113.42");

    expect(command).toContain("cat ~/.ssh/acfs_ed25519.pub | ssh root@203.0.113.42");
    expect(command).toContain("getent passwd dev-user");
    expect(command).toContain("test ! -L $acfs_home/.ssh");
    expect(command).toContain("tail -c 1 $acfs_home/.ssh/authorized_keys");
    expect(command).toContain("grep -qw 10");
    expect(command).toContain(
      "grep -qxFf $acfs_key $acfs_home/.ssh/authorized_keys",
    );
    expect(command).toContain(
      "|| cat $acfs_key >> $acfs_home/.ssh/authorized_keys",
    );
    expect(command).not.toContain("/home/dev-user");
  });

  test("preserves the remote literal-expansion guards after local shell parsing", () => {
    const command = buildRootKeyRepairCommand("ubuntu", "203.0.113.42");
    const result = Bun.spawnSync({
      cmd: ["bash", "-lc", `ssh() { printf '%s\\n' "$2"; }\n${command}`],
      env: { ...process.env, HOME: "/tmp/acfs-missing-home-for-test" },
      stderr: "pipe",
      stdout: "pipe",
    });

    expect(result.exitCode).toBe(0);

    const remoteCommand = new TextDecoder().decode(result.stdout);
    expect(remoteCommand).toBe(`${rootRepairScript("powershell", "ubuntu")}\n`);
    expect(remoteCommand).toContain("set -f; IFS=;");
    expect(remoteCommand).toContain("grep -qxFf $acfs_key $acfs_home/.ssh/authorized_keys");
    expect(remoteCommand).toContain("cat $acfs_key >> $acfs_home/.ssh/authorized_keys");
    expect(remoteCommand).not.toContain("$acfs_pubkey");
  });

  test("falls back to ubuntu for usernames the installer would reject", () => {
    const command = buildRootKeyRepairCommand("Bad User", "2001:db8::42");

    expect(command).toContain("ssh root@2001:db8::42");
    expect(command).toContain("getent passwd ubuntu");
    expect(command).not.toContain("Bad User");
  });

  test("treats root as the bootstrap account, not the ACFS target user", () => {
    const command = buildRootKeyRepairCommand("root", "203.0.113.42");

    expect(command).toContain("ssh root@203.0.113.42");
    expect(command).toContain("getent passwd ubuntu");
    expect(command).not.toContain("getent passwd root");
    expect(command).not.toContain("/root/.ssh/authorized_keys");
  });
});

describe("buildUserKeyRepairCommand", () => {
  test("copies the ACFS public key through the configured user without root", () => {
    const command = buildUserKeyRepairCommand("dev-user", "203.0.113.42");

    expect(command).toContain("cat ~/.ssh/acfs_ed25519.pub | ssh dev-user@203.0.113.42");
    expect(command).toContain("read -r acfs_pubkey");
    expect(command).toContain("test ! -L ~/.ssh");
    expect(command).toContain("install -d -m 700 ~/.ssh");
    expect(command).toContain("tail -c 1 ~/.ssh/authorized_keys");
    expect(command).toContain('if ! grep -qxF \\"\\$acfs_pubkey\\" ~/.ssh/authorized_keys; then');
    expect(command).toContain("printf '%s\\n' \\\"\\$acfs_pubkey\\\" >> ~/.ssh/authorized_keys");
    expect(command).not.toContain("ssh root@");
    expect(command).not.toContain("sudo");
    expect(command).not.toContain("cat >> ~/.ssh/authorized_keys");
  });

  test("preserves public key quoting after local shell parsing", () => {
    const command = buildUserKeyRepairCommand("ubuntu", "203.0.113.42");
    const result = Bun.spawnSync({
      cmd: ["bash", "-lc", `ssh() { printf '%s\\n' "$2"; }\n${command}`],
      env: { ...process.env, HOME: "/tmp/acfs-missing-home-for-test" },
      stderr: "pipe",
      stdout: "pipe",
    });

    expect(result.exitCode).toBe(0);

    const remoteCommand = new TextDecoder().decode(result.stdout);
    expect(remoteCommand).toContain('grep -qxF "$acfs_pubkey" ~/.ssh/authorized_keys');
    expect(remoteCommand).toContain("printf '%s\\n' \"$acfs_pubkey\" >> ~/.ssh/authorized_keys");
    expect(remoteCommand).not.toContain("grep -qxF $acfs_pubkey");
    expect(remoteCommand).not.toContain("printf '%s\\n' $acfs_pubkey");
  });

  test("falls back to ubuntu for usernames the installer would reject", () => {
    const command = buildUserKeyRepairCommand("Bad User", "2001:db8::42");

    expect(command).toContain("ssh ubuntu@2001:db8::42");
    expect(command).not.toContain("Bad User");
  });
});

/**
 * Extract the remote script from a PowerShell repair command. The script is
 * the single-quoted argument to ssh; there must be exactly one such string.
 */
function remoteScriptOf(windowsCommand: string): string {
  const parts = windowsCommand.split("'");
  expect(parts).toHaveLength(3);
  return parts[1]!;
}

function runRemoteScriptLocally(
  script: string,
  home: string,
  stdin: string,
): { exitCode: number; stderr: string } {
  const result = Bun.spawnSync({
    cmd: ["bash", "-c", script],
    env: { ...process.env, HOME: home },
    stdin: new TextEncoder().encode(stdin),
    stderr: "pipe",
    stdout: "pipe",
  });
  return {
    exitCode: result.exitCode,
    stderr: new TextDecoder().decode(result.stderr),
  };
}

function rootRepairScript(platform: "posix" | "powershell", username = "dev-user"): string {
  if (platform === "powershell") {
    return remoteScriptOf(buildRootKeyRepairCommandWindows(username, "203.0.113.42"));
  }
  // Exercise local shell parsing too: values intended for the VPS must survive
  // the laptop shell without interpolation or word splitting.
  const result = Bun.spawnSync({
    cmd: [
      "bash", "-c",
      `cat() { :; }; ssh() { printf '%s' "$2"; }; ${buildRootKeyRepairCommand(username, "203.0.113.42")}`,
    ],
    stdout: "pipe",
    stderr: "pipe",
  });
  expect(result.exitCode).toBe(0);
  return new TextDecoder().decode(result.stdout);
}

function rootRepairFixture(platform: "posix" | "powershell") {
  const root = mkdtempSync(join(tmpdir(), "acfs-root-key-repair-"));
  const home = join(root, "existing home 'quoted' [literal] $dollar");
  const temporary = join(root, "temporary");
  mkdirSync(home, { mode: 0o700 });
  mkdirSync(temporary, { mode: 0o700 });
  // A root test runner can still exercise a non-root target account without
  // changing the real passwd database or creating any system users.
  if (process.getuid?.() === 0) chownSync(home, 1001, 1002);
  const uid = statSync(home).uid;
  const gid = statSync(home).gid;
  const account = `dev-user:x:${uid}:${gid}:Fixture account:${home}:/bin/bash`;
  const script = rootRepairScript(platform);
  const run = (record = account, input = "ssh-ed25519 AAAAFixtureKey user comment\r\n", getentStatus = 0) => {
    const result = Bun.spawnSync({
      cmd: ["bash", "-c", `
getent() {
  test "$1" = passwd && test "$2" = dev-user || return 98
  printf '%s\\n' "$ACFS_TEST_ACCOUNT"
  return "$ACFS_TEST_GETENT_STATUS"
}
install() {
  test "\${!#}" = "$ACFS_TEST_HOME/.ssh" || return 97
  command install "$@"
}
${script}`],
      env: {
        ...process.env,
        // The repair runs `stat -c` and `install -o` as on Ubuntu.
        PATH: withGnuCoreutils(process.env.PATH ?? "/usr/bin:/bin"),
        TMPDIR: temporary,
        ACFS_TEST_HOME: home,
        ACFS_TEST_ACCOUNT: record,
        ACFS_TEST_GETENT_STATUS: String(getentStatus),
      },
      stdin: new TextEncoder().encode(input),
      stdout: "pipe",
      stderr: "pipe",
    });
    return { code: result.exitCode, error: new TextDecoder().decode(result.stderr) };
  };
  return { root, home, temporary, uid, gid, account, run };
}

for (const platform of ["posix", "powershell"] as const) {
  describe(`${platform} root key recovery uses the server account`, () => {
    test("repairs an existing account's nonstandard home with numeric ownership", () => {
      const fixture = rootRepairFixture(platform);
      const { home, uid, gid } = fixture;
      const keyFile = join(home, ".ssh/authorized_keys");
      const first = fixture.run();
      expect(first).toEqual({ code: 0, error: "" });
      expect(readFileSync(keyFile, "utf8")).toBe("ssh-ed25519 AAAAFixtureKey user comment\n");
      expect(statSync(join(home, ".ssh")).mode & 0o777).toBe(0o700);
      expect(statSync(keyFile).mode & 0o777).toBe(0o600);
      expect(statSync(keyFile).uid).toBe(uid);
      expect(statSync(keyFile).gid).toBe(gid);
      expect(fixture.run().code).toBe(0);
      expect(readFileSync(keyFile, "utf8")).toBe("ssh-ed25519 AAAAFixtureKey user comment\n");
    });

    test("preserves existing keys and repairs a missing trailing newline", () => {
      const fixture = rootRepairFixture(platform);
      mkdirSync(join(fixture.home, ".ssh"), { mode: 0o755 });
      const keyFile = join(fixture.home, ".ssh/authorized_keys");
      writeFileSync(keyFile, "ssh-ed25519 AAAAOldKey previous user", { mode: 0o644 });
      expect(fixture.run().code).toBe(0);
      expect(readFileSync(keyFile, "utf8")).toBe(
        "ssh-ed25519 AAAAOldKey previous user\nssh-ed25519 AAAAFixtureKey user comment\n",
      );
      expect(statSync(join(fixture.home, ".ssh")).mode & 0o777).toBe(0o700);
      expect(statSync(keyFile).mode & 0o777).toBe(0o600);
    });

    test("refuses unresolved, malformed or privileged identities before filesystem changes", () => {
      const fixture = rootRepairFixture(platform);
      const { home, uid, gid, account } = fixture;
      for (const record of [
        "",
        `other-user:x:${uid}:${gid}::${home}:/bin/bash`,
        `dev-user:x:0:${gid}::${home}:/bin/bash`,
        `dev-user:x:invalid:${gid}::${home}:/bin/bash`,
        `dev-user:x:4294967295:${gid}::${home}:/bin/bash`,
        `dev-user:x:${uid}:4294967295::${home}:/bin/bash`,
        `dev-user:x:18446744073709551616:${gid}::${home}:/bin/bash`,
        `dev-user:x:${uid}:18446744073709551616::${home}:/bin/bash`,
        `dev-user:x:${uid + 1}:${gid}::${home}:/bin/bash`,
        `dev-user:x:${uid}:::${home}:/bin/bash`,
        `dev-user:x:${uid}:${gid}::relative/home:/bin/bash`,
        `dev-user:x:${uid}:${gid}::/:/bin/bash`,
        `dev-user:x:${uid}:${gid}::${home}/missing:/bin/bash`,
        `${account}\n${account}`,
      ]) {
        expect(fixture.run(record).code).not.toBe(0);
        expect(existsSync(join(home, ".ssh"))).toBe(false);
        expect(readdirSync(fixture.temporary)).toEqual([]);
      }
      expect(fixture.run(account, "ssh-ed25519 AAAAFixtureKey\n", 2).code).not.toBe(0);
      expect(readdirSync(home)).toEqual([]);
    });

    test("refuses symlinked SSH directories and key files without following them", () => {
      const directory = rootRepairFixture(platform);
      const external = join(directory.root, "other-directory");
      mkdirSync(external);
      symlinkSync(external, join(directory.home, ".ssh"));
      expect(directory.run().code).not.toBe(0);
      expect(readdirSync(external)).toEqual([]);
      const file = rootRepairFixture(platform);
      const externalFile = join(file.root, "other-file");
      writeFileSync(externalFile, "must not change");
      mkdirSync(join(file.home, ".ssh"), { mode: 0o700 });
      symlinkSync(externalFile, join(file.home, ".ssh/authorized_keys"));
      expect(file.run().code).not.toBe(0);
      expect(readFileSync(externalFile, "utf8")).toBe("must not change");
    });
  });
}

describe("buildUserKeyRepairCommandWindows", () => {
  const publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleKeyMaterialForTests acfs";

  test("pipes the key from PowerShell without any double quotes or escapes", () => {
    const command = buildUserKeyRepairCommandWindows("dev-user", "203.0.113.42");

    expect(
      command.startsWith("Get-Content $HOME\\.ssh\\acfs_ed25519.pub | ssh dev-user@203.0.113.42 '"),
    ).toBe(true);
    expect(command.endsWith("'")).toBe(true);
    // Windows PowerShell 5.1 strips embedded double quotes when calling a
    // native exe, and `\"` is not an escape in PowerShell, so neither may appear.
    expect(command).not.toContain('"');
    expect(command).not.toContain("%USERPROFILE%");
    expect(command).not.toContain("$acfs_pubkey");
    expect(command).not.toContain("sudo");
    expect(command).not.toContain("ssh root@");

    const remoteScript = remoteScriptOf(command);
    expect(remoteScript).toContain("tr -d \\\\r");
    expect(remoteScript).toContain("test ! -L ~/.ssh");
    expect(remoteScript).toContain("install -d -m 700 ~/.ssh");
    expect(remoteScript).toContain("grep -qxFf $acfs_key ~/.ssh/authorized_keys");
    expect(remoteScript).toContain("cat $acfs_key >> ~/.ssh/authorized_keys");
  });

  test("remote script appends the key once, strips CRLF, and is idempotent", () => {
    const home = mkdtempSync(join(tmpdir(), "acfs-key-repair-"));
    try {
      const script = remoteScriptOf(buildUserKeyRepairCommandWindows("ubuntu", "203.0.113.42"));
      const authorizedKeys = join(home, ".ssh", "authorized_keys");

      // PowerShell pipes to native commands with CRLF line endings.
      const first = runRemoteScriptLocally(script, home, `${publicKey}\r\n`);
      expect(first.stderr).toBe("");
      expect(first.exitCode).toBe(0);
      expect(readFileSync(authorizedKeys, "utf8")).toBe(`${publicKey}\n`);
      expect(statSync(join(home, ".ssh")).mode & 0o777).toBe(0o700);
      expect(statSync(authorizedKeys).mode & 0o777).toBe(0o600);

      const second = runRemoteScriptLocally(script, home, `${publicKey}\r\n`);
      expect(second.exitCode).toBe(0);
      expect(readFileSync(authorizedKeys, "utf8")).toBe(`${publicKey}\n`);
    } finally {
      rmSync(home, { recursive: true, force: true });
    }
  });

  test("remote script repairs a missing trailing newline before appending", () => {
    const home = mkdtempSync(join(tmpdir(), "acfs-key-repair-"));
    try {
      mkdirSync(join(home, ".ssh"), { mode: 0o700 });
      const authorizedKeys = join(home, ".ssh", "authorized_keys");
      writeFileSync(authorizedKeys, "ssh-ed25519 AAAAExistingKey other", { mode: 0o600 });

      const script = remoteScriptOf(buildUserKeyRepairCommandWindows("ubuntu", "203.0.113.42"));
      const result = runRemoteScriptLocally(script, home, `${publicKey}\n`);

      expect(result.exitCode).toBe(0);
      expect(readFileSync(authorizedKeys, "utf8")).toBe(
        `ssh-ed25519 AAAAExistingKey other\n${publicKey}\n`,
      );
    } finally {
      rmSync(home, { recursive: true, force: true });
    }
  });

  test("remote script fails closed on empty input instead of appending a blank line", () => {
    const home = mkdtempSync(join(tmpdir(), "acfs-key-repair-"));
    try {
      const script = remoteScriptOf(buildUserKeyRepairCommandWindows("ubuntu", "203.0.113.42"));
      const result = runRemoteScriptLocally(script, home, "\r\n");

      expect(result.exitCode).not.toBe(0);
    } finally {
      rmSync(home, { recursive: true, force: true });
    }
  });

  test("falls back to ubuntu for usernames the installer would reject", () => {
    const command = buildUserKeyRepairCommandWindows("Bad User", "2001:db8::42");

    expect(command).toContain("ssh ubuntu@2001:db8::42 '");
    expect(command).not.toContain("Bad User");
  });
});

describe("buildRootKeyRepairCommandWindows", () => {
  test("copies the key through root into the target user's home without quotes", () => {
    const command = buildRootKeyRepairCommandWindows("dev-user", "203.0.113.42");

    expect(
      command.startsWith("Get-Content $HOME\\.ssh\\acfs_ed25519.pub | ssh root@203.0.113.42 '"),
    ).toBe(true);
    expect(command.endsWith("'")).toBe(true);
    expect(command).not.toContain('"');
    expect(command).not.toContain("%USERPROFILE%");
    expect(command).not.toContain("$acfs_pubkey");

    const remoteScript = remoteScriptOf(command);
    expect(remoteScript).toContain("getent passwd dev-user");
    expect(remoteScript).toContain("test ! -L $acfs_home/.ssh");
    expect(remoteScript).toContain("install -d -m 700 -o $acfs_uid -g $acfs_gid -- $acfs_home/.ssh");
    expect(remoteScript).toContain("grep -qxFf $acfs_key $acfs_home/.ssh/authorized_keys");
    expect(remoteScript).toContain("cat $acfs_key >> $acfs_home/.ssh/authorized_keys");
    expect(remoteScript).toContain("chown $acfs_uid:$acfs_gid -- $acfs_home/.ssh/authorized_keys");
    expect(remoteScript).toContain("chmod 600 $acfs_home/.ssh/authorized_keys");
  });

  test("treats root as the bootstrap account, not the ACFS target user", () => {
    const command = buildRootKeyRepairCommandWindows("root", "203.0.113.42");

    expect(command).toContain("ssh root@203.0.113.42 '");
    expect(command).toContain("getent passwd ubuntu");
    expect(command).not.toContain("getent passwd root");
    expect(command).not.toContain("/root/.ssh/authorized_keys");
  });
});

describe("buildKeyRepairCommands", () => {
  test("pairs every repair command with its PowerShell variant", () => {
    const repair = buildKeyRepairCommands("dev-user", "203.0.113.42");

    expect(repair.user.command).toBe(buildUserKeyRepairCommand("dev-user", "203.0.113.42"));
    expect(repair.user.windowsCommand).toBe(
      buildUserKeyRepairCommandWindows("dev-user", "203.0.113.42"),
    );
    expect(repair.root.command).toBe(buildRootKeyRepairCommand("dev-user", "203.0.113.42"));
    expect(repair.root.windowsCommand).toBe(
      buildRootKeyRepairCommandWindows("dev-user", "203.0.113.42"),
    );
    expect(repair.user.runLocation).toBe("local");
    expect(repair.root.runLocation).toBe("local");
  });
});

describe("buildSshKeyLoginCommands", () => {
  test("uses ~ for POSIX shells and $HOME for interactive PowerShell", () => {
    const login = buildSshKeyLoginCommands("dev-user", "203.0.113.42");

    expect(login.command).toBe("ssh -i ~/.ssh/acfs_ed25519 dev-user@203.0.113.42");
    expect(login.windowsCommand).toBe("ssh -i $HOME\\.ssh\\acfs_ed25519 dev-user@203.0.113.42");
    expect(login.windowsCommand).not.toContain("%USERPROFILE%");
  });

  test("threads extra ssh arguments (port forwards) into both variants", () => {
    const login = buildSshKeyLoginCommands("ubuntu", "2001:db8::42", "-L 1455:localhost:1455");

    expect(login.command).toBe(
      "ssh -i ~/.ssh/acfs_ed25519 -L 1455:localhost:1455 ubuntu@2001:db8::42",
    );
    expect(login.windowsCommand).toBe(
      "ssh -i $HOME\\.ssh\\acfs_ed25519 -L 1455:localhost:1455 ubuntu@2001:db8::42",
    );
  });

  test("does not serialize shell metacharacters", () => {
    const login = buildSshKeyLoginCommands("bad user;sudo", "203.0.113.42; touch /tmp/x");

    expect(login.command).toBe("ssh -i ~/.ssh/acfs_ed25519 ubuntu@YOUR_VPS_IP");
    expect(login.windowsCommand).not.toContain(";");
  });
});

describe("buildWindowsTerminalProfileSshCommand", () => {
  test("keeps %USERPROFILE% only for the Windows Terminal profile commandline", () => {
    const commandline = buildWindowsTerminalProfileSshCommand("dev-user", "203.0.113.42");

    expect(commandline).toBe('ssh -i "%USERPROFILE%\\.ssh\\acfs_ed25519" dev-user@203.0.113.42');
    expect(commandline).not.toContain("$HOME");
  });
});

describe("buildInstallCommandDetails", () => {
  test("reports the TARGET_USER prefix and pin state alongside the exact command", () => {
    const details = buildInstallCommandDetails("safe", "v1.2.3", "admin", {
      profile: "stack-only",
    });

    expect(details.command).toBe(
      buildInstallCommand("safe", "v1.2.3", "admin", { profile: "stack-only" }),
    );
    expect(details.command).toContain('TARGET_USER="admin"');
    expect(details.usesTargetUserPrefix).toBe(true);
    expect(details.targetUser).toBe("admin");
    expect(details.pinned).toBe(true);
    expect(details.installRef).toBe("v1.2.3");
    expect(details.mode).toBe("safe");
    expect(details.selectorArgs).toEqual(["--profile", '"stack-only"']);
  });

  test("reports no prefix for the default ubuntu user and no pin for main", () => {
    const details = buildInstallCommandDetails("vibe", null, "ubuntu");

    expect(details.command).toBe(buildInstallCommand("vibe", null, "ubuntu"));
    expect(details.usesTargetUserPrefix).toBe(false);
    expect(details.targetUser).toBeNull();
    expect(details.pinned).toBe(false);
    expect(details.installRef).toBe("main");
    expect(details.selectorArgs).toEqual([]);
  });
});

describe("buildInstallCommand", () => {
  test("omits TARGET_USER for the default ubuntu user", () => {
    const command = buildInstallCommand("vibe", null, "ubuntu");

    expect(command).not.toContain("TARGET_USER=");
    expect(command).toContain("--mode vibe");
    expect(command).not.toContain("$(date +%s)");
  });

  test("includes TARGET_USER and --ref for a customized install", () => {
    const command = buildInstallCommand("safe", "v1.2.3", "admin");

    expect(command).toContain('TARGET_USER="admin"');
    expect(command).toContain('--ref "v1.2.3"');
    expect(command).toContain("/v1.2.3/install.sh");
    expect(command).toContain("--mode safe");
  });

  test("omits TARGET_USER when the username does not match the installer contract", () => {
    const command = buildInstallCommand("vibe", null, "Admin");

    expect(command).not.toContain("TARGET_USER=");
    expect(command).not.toContain("Admin");
  });

  test("omits TARGET_USER for root so setup targets ubuntu instead", () => {
    const command = buildInstallCommand("vibe", null, "root");

    expect(command).not.toContain("TARGET_USER=");
    expect(command).not.toContain('TARGET_USER="root"');
  });

  test("rejects the legacy master branch in generated install commands", () => {
    const command = buildInstallCommand("vibe", "master", "ubuntu");

    expect(command).toContain("/main/install.sh");
    expect(command).not.toContain("/master/install.sh");
    expect(command).not.toContain('--ref "master"');
  });

  test("appends manifest-backed module profile for profile previews", () => {
    const command = buildInstallCommand("vibe", null, "ubuntu", {
      profile: "cloud-only",
    });

    expect(command).toContain('--profile "cloud-only"');
    expect(command).not.toContain("db.postgres18");
  });

  test("appends explicit module selectors when specific only or skip modules are provided", () => {
    const command = buildInstallCommand("vibe", null, "ubuntu", {
      onlyModules: ["cloud.wrangler", "cloud.supabase"],
      skipModules: ["tools.vault"],
    });

    expect(command).toContain('--only "cloud.wrangler"');
    expect(command).toContain('--only "cloud.supabase"');
    expect(command).toContain('--skip "tools.vault"');
  });

  test("refuses invalid module selectors instead of serializing them", () => {
    expect(() =>
      buildInstallCommand("vibe", null, "ubuntu", {
        onlyModules: ["agents.codex;sudo"],
      }),
    ).toThrow("Unknown module id in --only: agents.codex;sudo");
  });
});

describe("buildCommands", () => {
  test("propagates the customized username into installer and SSH commands", () => {
    const commands = buildCommands({
      ip: "10.20.30.40",
      os: "windows",
      username: "admin",
      mode: "safe",
      ref: null,
    });

    const installer = commands.find((command) => command.id === "installer");
    const sshUser = commands.find((command) => command.id === "ssh-user");

    expect(installer?.command).toContain('TARGET_USER="admin"');
    expect(sshUser?.command).toContain("admin@10.20.30.40");
    // Typed into interactive PowerShell: $HOME is expanded there, %USERPROFILE%
    // is cmd.exe syntax and would be passed literally (no such identity).
    expect(sshUser?.windowsCommand).toBe("ssh -i $HOME\\.ssh\\acfs_ed25519 admin@10.20.30.40");
    expect(sshUser?.windowsCommand).not.toContain("%USERPROFILE%");
    expect(installer?.usesTargetUserPrefix).toBe(true);
  });

  test("flags the installer entry without a TARGET_USER prefix for the default user", () => {
    const commands = buildCommands({
      ip: "10.20.30.40",
      os: "mac",
      username: "ubuntu",
      mode: "vibe",
      ref: null,
    });

    const installer = commands.find((command) => command.id === "installer");

    expect(installer?.command).not.toContain("TARGET_USER=");
    expect(installer?.usesTargetUserPrefix).toBe(false);
  });

  test("falls back to ubuntu when the username input is invalid", () => {
    const commands = buildCommands({
      ip: "10.20.30.40",
      os: "mac",
      username: "bad user",
      mode: "vibe",
      ref: null,
    });

    const installer = commands.find((command) => command.id === "installer");
    const sshUser = commands.find((command) => command.id === "ssh-user");

    expect(installer?.command).not.toContain("TARGET_USER=");
    expect(sshUser?.label).toBe("SSH as ubuntu");
    expect(sshUser?.command).toContain("ubuntu@10.20.30.40");
  });

  test("falls back to ubuntu when the username input is root", () => {
    const commands = buildCommands({
      ip: "10.20.30.40",
      os: "mac",
      username: "root",
      mode: "vibe",
      ref: null,
    });

    const installer = commands.find((command) => command.id === "installer");
    const sshUser = commands.find((command) => command.id === "ssh-user");

    expect(installer?.command).not.toContain("TARGET_USER=");
    expect(sshUser?.label).toBe("SSH as ubuntu");
    expect(sshUser?.command).toContain("ubuntu@10.20.30.40");
  });

  test("accepts lowercase usernames with dots and hyphens", () => {
    const commands = buildCommands({
      ip: "10.20.30.40",
      os: "linux",
      username: "dev-user.1",
      mode: "vibe",
      ref: null,
    });

    const installer = commands.find((command) => command.id === "installer");
    const sshUser = commands.find((command) => command.id === "ssh-user");

    expect(installer?.command).toContain('TARGET_USER="dev-user.1"');
    expect(sshUser?.label).toBe("SSH as dev-user.1");
    expect(sshUser?.command).toContain("dev-user.1@10.20.30.40");
  });

  test("propagates optional module selection into the installer command", () => {
    const commands = buildCommands({
      ip: "10.20.30.40",
      os: "mac",
      username: "ubuntu",
      mode: "vibe",
      ref: null,
      moduleSelection: { profile: "stack-only" },
    });

    const installer = commands.find((command) => command.id === "installer");

    expect(installer?.command).toContain('--profile "stack-only"');
  });
});

describe("buildHandoffRunbook", () => {
  const forbiddenCommandSnippets =
    /\bmaster\b|rm\s+-rf|git\s+reset|git\s+clean|\b(?:npm|yarn|pnpm)\b/i;

  function expectSafeHandoffArtifacts(artifacts: string[], rawHost: string | null) {
    for (const artifact of artifacts) {
      expect(artifact).not.toMatch(forbiddenCommandSnippets);
      if (rawHost) {
        expect(artifact).not.toContain(rawHost);
      }
    }
  }

  test("records the exact installer command while redacting the target host", () => {
    const runbook = buildHandoffRunbook({
      ip: "203.0.113.42",
      os: "mac",
      username: "dev-user",
      mode: "safe",
      ref: "v1.2.3",
    });

    const json = serializeHandoffRunbookJson(runbook);

    expect(runbook.schema).toBe("acfs.handoff-runbook.v1");
    expect(runbook.install.command).toContain('TARGET_USER="dev-user"');
    expect(runbook.install.command).toContain('--ref "v1.2.3"');
    expect(runbook.install.command).toContain("/v1.2.3/install.sh");
    expect(runbook.recoveryCommands[0]).toMatchObject({
      id: "repair-user-ssh-key",
      runLocation: "local",
    });
    expect(runbook.recoveryCommands[0]?.command).toContain("ssh dev-user@YOUR_VPS_IPV4");
    expect(runbook.recoveryCommands[0]?.command).not.toContain("ssh root@");
    const rootFallbackRepair = runbook.recoveryCommands.find(
      (command) => command.id === "repair-user-ssh-key-through-root",
    );
    expect(rootFallbackRepair).toMatchObject({
      runLocation: "local",
    });
    expect(rootFallbackRepair?.command).toContain("ssh root@YOUR_VPS_IPV4");
    expect(rootFallbackRepair?.command).toContain("getent passwd dev-user");
    expect(rootFallbackRepair?.command).toContain("$acfs_home/.ssh/authorized_keys");
    expect(runbook.targetHost.kind).toBe("ipv4");
    expect(runbook.targetHost.value).toBe("YOUR_VPS_IPV4");
    expect(runbook.privacy.rawTargetHostIncluded).toBe(false);
    expect(json).not.toContain("203.0.113.42");
    expect(json).toContain("YOUR_VPS_IPV4");
  });

  test("uses a missing host placeholder when wizard state has no valid target", () => {
    const runbook = buildHandoffRunbook({
      ip: "",
      os: "windows",
      username: "bad user",
      mode: "vibe",
      ref: "bad ref",
    });

    expect(runbook.targetHost.kind).toBe("invalid_or_missing");
    expect(runbook.targetHost.value).toBe("YOUR_VPS_IP");
    expect(runbook.wizardSelections.targetUsername).toBe("ubuntu");
    expect(runbook.wizardSelections.sourceRef).toBe("main");
    expect(runbook.install.command).not.toContain("TARGET_USER=");
    expect(runbook.install.command).not.toContain("--ref");
  });

  test("renders a deterministic markdown handoff with support bundle references", () => {
    const runbook = buildHandoffRunbook({
      ip: "2001:db8::42",
      os: "linux",
      username: "ubuntu",
      mode: "vibe",
      ref: null,
    });

    const markdown = formatHandoffRunbookMarkdown(runbook);

    expect(markdown).toContain("# ACFS Wizard Handoff Runbook");
    expect(markdown).toContain("Schema: `acfs.handoff-runbook.v1`");
    expect(markdown).toContain("Host kind: ipv6");
    expect(markdown).toContain("ssh root@YOUR_VPS_IPV6");
    expect(markdown).toContain("Copy the ACFS public key through the root fallback");
    expect(markdown).toContain("getent passwd ubuntu");
    expect(markdown).toContain("$acfs_home/.ssh/authorized_keys");
    expect(markdown).toContain("acfs support-bundle");
    expect(markdown).not.toContain("2001:db8::42");
  });

  test("keeps handoff artifacts safe across normal missing and malformed wizard state", () => {
    const scenarios = [
      {
        name: "normal IPv4 wizard state",
        inputs: {
          ip: "203.0.113.42",
          os: "mac" as const,
          username: "ubuntu",
          mode: "vibe" as const,
          ref: null,
        },
        expectedHostKind: "ipv4",
        expectedSourceRef: "main",
        rawHost: "203.0.113.42",
      },
      {
        name: "missing target host and invalid optional fields",
        inputs: {
          ip: "",
          os: "windows" as const,
          username: "bad user",
          mode: "safe" as const,
          ref: "bad ref",
        },
        expectedHostKind: "invalid_or_missing",
        expectedSourceRef: "main",
        rawHost: null,
      },
      {
        name: "malformed target host and legacy branch input",
        inputs: {
          ip: "192.0.2.10; rm -rf /",
          os: "linux" as const,
          username: "Admin;sudo",
          mode: "vibe" as const,
          ref: "master",
        },
        expectedHostKind: "invalid_or_missing",
        expectedSourceRef: "main",
        rawHost: "192.0.2.10",
      },
    ];

    for (const scenario of scenarios) {
      const runbook = buildHandoffRunbook(scenario.inputs);
      const json = serializeHandoffRunbookJson(runbook);
      const markdown = formatHandoffRunbookMarkdown(runbook);

      expect(runbook.targetHost.kind).toBe(scenario.expectedHostKind);
      expect(runbook.targetHost.value).not.toBe(scenario.rawHost);
      expect(runbook.wizardSelections.sourceRef).toBe(scenario.expectedSourceRef);
      expect(runbook.install.command).toContain(`/${scenario.expectedSourceRef}/install.sh`);
      expect(runbook.support?.bundleCommand).toBe("acfs support-bundle");
      expect(runbook.support?.reviewArtifacts).toEqual(["support-report.md", "manifest.json"]);
      expect(runbook.recoveryCommands.map((command) => command.command)).toContain(
        "acfs support-bundle",
      );
      for (const command of runbook.recoveryCommands) {
        expect(command.command).not.toMatch(/<[^>]+>/);
      }

      expectSafeHandoffArtifacts(
        [json, markdown, ...runbook.recoveryCommands.map((command) => command.command)],
        scenario.rawHost,
      );
    }
  });
});

describe("buildTeamProfile", () => {
  const generatedAt = "2026-05-08T00:00:00Z";

  test("exports normal wizard state as a deterministic redacted team profile", () => {
    const profile = buildTeamProfile({
      ip: "203.0.113.42",
      os: "mac",
      username: "dev-user",
      mode: "safe",
      ref: "v1.2.3",
      generatedAt,
      providerSelection: {
        providerId: "contabo",
        planName: "Cloud VPS 16",
        ubuntuVersion: "26.04",
        region: "us",
        targetAgents: 10,
        workloadId: "standard",
      },
      moduleSelection: {
        profile: "cloud-only",
      },
    });
    const json = serializeTeamProfileJson(profile);
    const review = formatTeamProfileReviewMarkdown(profile);

    expect(profile.schema).toBe("acfs.team-profile.v1");
    expect(profile.schemaVersion).toBe(1);
    expect(profile.profileId).toBe("contabo-safe-v1.2.3-acfs");
    expect(profile.providerDefaults).toMatchObject({
      provider: "contabo",
      region: "us",
      planClass: "Cloud VPS 16",
      operatingSystem: "ubuntu-26.04",
      sshUser: "dev-user",
      sshPort: 22,
    });
    expect(profile.install.profile).toBe("cloud-only");
    expect(profile.install.ref).toEqual({
      type: "tag",
      value: "v1.2.3",
      pinOnExport: true,
    });
    expect(profile.install.modulePlan.included).toContain("cloud.vercel");
    expect(profile.install.modulePlan.warnings).toContain(
      "Selected cloud modules may require live provider or CLI authentication after install.",
    );
    expect(review).toContain("# ACFS Team Profile Review");
    expect(review).toContain('--profile "cloud-only"');
    expect(json).not.toContain("203.0.113.42");
    expect(review).not.toContain("203.0.113.42");
  });

  test("falls back to safe defaults for empty or malformed wizard state", () => {
    const profile = buildTeamProfile({
      ip: "",
      os: "windows",
      username: "Bad User",
      mode: "vibe",
      ref: "bad ref",
      generatedAt,
      providerSelection: null,
    });
    const json = serializeTeamProfileJson(profile);

    expect(profile.profileId).toBe("other-vibe-main-acfs");
    expect(profile.providerDefaults.provider).toBe("other");
    expect(profile.providerDefaults.region).toBe("not-listed");
    expect(profile.providerDefaults.planClass).toBe("custom plan");
    expect(profile.providerDefaults.operatingSystem).toBe("ubuntu-26.04");
    expect(profile.providerDefaults.sshUser).toBe("ubuntu");
    expect(profile.install.ref.value).toBe("main");
    expect(profile.install.ref.type).toBe("branch");
    expect(profile.install.modules.noDeps).toBe(false);
    expect(profile.install.modulePlan.ok).toBe(true);
    expect(json).not.toContain("Bad User");
    expect(json).not.toContain("bad ref");
  });

  test("redacts credential-looking provider values before serialization", () => {
    const profile = buildTeamProfile({
      ip: "198.51.100.10",
      os: "linux",
      username: "admin",
      mode: "safe",
      ref: null,
      generatedAt,
      description: "Support host is [2001:db8::42] during setup.",
      providerSelection: {
        providerId: "Bearer <credential>",
        planName: "postgres://<user>:<password>@example.invalid/db",
        ubuntuVersion: "26.04",
        region: "203.0.113.42",
        targetAgents: 4,
        workloadId: "light",
      },
    });
    const json = serializeTeamProfileJson(profile);

    expect(profile.providerDefaults.provider).toBe("other");
    expect(profile.providerDefaults.region).toBe("not-listed");
    expect(profile.providerDefaults.planClass).toBe("custom plan");
    expect(profile.description).toBe("Redacted ACFS wizard defaults for repeatable team installs.");
    expect(json).not.toContain("Bearer");
    expect(json).not.toContain("postgres://");
    expect(json).not.toContain("203.0.113.42");
    expect(json).not.toContain("198.51.100.10");
    expect(json).not.toContain("2001:db8::42");
  });

  test("keeps safe unknown provider choices without weakening the schema", () => {
    const profile = buildTeamProfile({
      ip: "",
      os: "mac",
      username: "ubuntu",
      mode: "vibe",
      ref: "feature/team-profiles",
      generatedAt,
      providerSelection: {
        providerId: "Internal Dev Provider",
        planName: "Prototype Plan",
        ubuntuVersion: "24.04",
        region: "eu-central-1",
        targetAgents: 6,
        workloadId: "standard",
      },
    });

    expect(profile.providerDefaults.provider).toBe("internal-dev-provider");
    expect(profile.providerDefaults.region).toBe("eu-central-1");
    expect(profile.providerDefaults.planClass).toBe("Prototype Plan");
    expect(profile.compatibility.targetUbuntuVersions).toEqual(["24.04"]);
    expect(profile.install.ref).toEqual({
      type: "branch",
      value: "feature/team-profiles",
      pinOnExport: true,
    });
  });

  test("emits v1 schema provenance and secret-slot metadata only", () => {
    const profile = buildTeamProfile({
      ip: "",
      os: "linux",
      username: "ubuntu",
      mode: "vibe",
      ref: null,
      generatedAt,
    });

    expect(profile.schema).toBe("acfs.team-profile.v1");
    expect(profile.schemaVersion).toBe(1);
    expect(profile.provenance.source.manifestSha256).toMatch(/^[a-f0-9]{64}$/);
    expect(profile.provenance.source.checksumsYamlSha256).toMatch(/^[a-f0-9]{64}$/);
    expect(profile.redaction.allowSecretValues).toBe(false);
    expect(profile.redaction.secretSlotsRequired).toBe(true);
    expect(
      profile.serviceAccounts.every((account) =>
        account.secretSlot.startsWith("secret://acfs/team/"),
      ),
    ).toBe(true);
  });

  test("replaces a malformed caller-supplied timestamp with a canonical UTC timestamp", () => {
    const profile = buildTeamProfile({
      ip: "",
      os: "linux",
      username: "ubuntu",
      mode: "vibe",
      ref: null,
      generatedAt: "2026-02-31T00:00:00Z",
    });

    expect(profile.generatedAt).not.toBe("2026-02-31T00:00:00Z");
    expect(profile.generatedAt).toBe(new Date(profile.generatedAt).toISOString());
  });
});

describe("buildTeamProfileImportDiff", () => {
  const generatedAt = "2026-05-08T00:00:00Z";

  function sampleProfile() {
    return buildTeamProfile({
      ip: "203.0.113.42",
      os: "mac",
      username: "dev-user",
      mode: "safe",
      ref: "v1.2.3",
      generatedAt,
      providerSelection: {
        providerId: "contabo",
        planName: "Cloud VPS 16",
        ubuntuVersion: "26.04",
        region: "us",
        targetAgents: 10,
        workloadId: "standard",
      },
      moduleSelection: {
        profile: "cloud-only",
      },
    });
  }

  test("builds a machine-readable dry-run diff for a compatible profile", () => {
    const diff = buildTeamProfileImportDiff(sampleProfile(), {
      providerSelection: {
        providerId: "other",
        planName: "custom plan",
        region: "not-listed",
      },
      installMode: "vibe",
      ref: null,
      username: "ubuntu",
      moduleSelection: { profile: "full" },
    });
    const json = serializeTeamProfileImportDiffJson(diff);
    const markdown = formatTeamProfileImportDiffMarkdown(diff);

    expect(diff.schema).toBe("acfs.team-profile-import-diff.v1");
    expect(diff.dryRun).toBe(true);
    expect(diff.ok).toBe(true);
    expect(diff.safeDefaults.changes.map((change) => change.field)).toContain(
      "providerDefaults.provider",
    );
    expect(diff.installerCommand.command).toContain('--ref "v1.2.3"');
    expect(diff.installerCommand.command).toContain('--profile "cloud-only"');
    expect(diff.secretSlots.required).toEqual([]);
    expect(diff.secretSlots.optional).toEqual([
      "secret://acfs/team/cloudflare-auth",
      "secret://acfs/team/supabase-auth",
      "secret://acfs/team/vercel-auth",
    ]);
    expect(json).toContain('"dryRun": true');
    expect(markdown).toContain("Status: ready");
    expect(markdown).toContain("## Installer Command");
  });

  test("round-trips a pinned full commit SHA without false secret or OS changes", () => {
    const commitSha = "a1b6c2f34aac7596e676688c36cb57cbbb869f3c";
    const profile = buildTeamProfile({
      ip: "203.0.113.42",
      os: "mac",
      username: "dev-user",
      mode: "safe",
      ref: commitSha,
      generatedAt,
      providerSelection: {
        providerId: "contabo",
        planName: "Cloud VPS 16",
        ubuntuVersion: "26.04",
        region: "us",
        targetAgents: 10,
        workloadId: "standard",
      },
      moduleSelection: {
        profile: "cloud-only",
      },
    });

    const diff = buildTeamProfileImportDiff(profile, {
      providerSelection: {
        providerId: "contabo",
        planName: "Cloud VPS 16",
        ubuntuVersion: "26.04",
        region: "us",
      },
      installMode: "safe",
      ref: commitSha,
      ubuntuVersion: "26.04",
      username: "dev-user",
      architecture: "x86_64",
      moduleSelection: { profile: "cloud-only" },
    });

    expect(profile.profileId).toBe("contabo-safe-a1b6c2f34aac-acfs");
    expect(profile.install.ref).toEqual({
      type: "commit",
      value: commitSha,
      pinOnExport: true,
    });
    expect(diff.ok).toBe(true);
    expect(diff.refusals).toEqual([]);
    expect(diff.safeDefaults.changes).toEqual([]);
    expect(diff.installerCommand.command).toContain(`--ref "${commitSha}"`);
  });

  test("blocks newer schemas before exposing profile contents", () => {
    const profile = {
      ...sampleProfile(),
      schemaVersion: 2,
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities.map((finding) => finding.code)).toContain(
      "team_profile_schema_unsupported",
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("reports missing required fields without generating commands", () => {
    const profile = sampleProfile();
    const incomplete = {
      ...profile,
      providerDefaults: {
        ...profile.providerDefaults,
      },
    };
    delete (incomplete.providerDefaults as Partial<typeof incomplete.providerDefaults>).provider;

    const diff = buildTeamProfileImportDiff(incomplete);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.findings).toContainEqual(
      expect.objectContaining({
        code: "team_profile_missing_required_field",
        path: "providerDefaults.provider",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects malformed generation metadata, provenance refs, and SSH ports", () => {
    const original = sampleProfile();
    const diff = buildTeamProfileImportDiff({
      ...original,
      generatedAt: "2026-02-31T00:00:00Z",
      generatedBy: "third-party-importer",
      provenance: {
        ...original.provenance,
        source: {
          ...original.provenance.source,
          acfsRef: "main;touch /tmp/acfs",
        },
      },
      providerDefaults: {
        ...original.providerDefaults,
        sshPort: 2222,
      },
    });

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "generatedAt",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "generatedBy",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "provenance.source.acfsRef",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "providerDefaults.sshPort",
        }),
      ]),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("requires coherent schema-v1 provenance before deriving an installer command", () => {
    const original = sampleProfile();
    const missingVersion = {
      ...original,
      provenance: {
        ...original.provenance,
        source: {
          ...original.provenance.source,
        },
      },
    };
    delete (missingVersion.provenance.source as Partial<typeof missingVersion.provenance.source>)
      .acfsVersion;

    const missingDiff = buildTeamProfileImportDiff(missingVersion);
    expect(missingDiff.ok).toBe(false);
    expect(missingDiff.findings).toContainEqual(
      expect.objectContaining({
        code: "team_profile_missing_required_field",
        path: "provenance.source.acfsVersion",
      }),
    );

    const mismatchDiff = buildTeamProfileImportDiff({
      ...original,
      install: {
        ...original.install,
        ref: {
          ...original.install.ref,
          value: "release/profile-test",
        },
      },
    });
    expect(mismatchDiff.ok).toBe(false);
    expect(mismatchDiff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_ref_policy_mismatch",
        path: "provenance.source.acfsRef",
      }),
    );
    expect(mismatchDiff.installerCommand.command).toBeNull();

    const malformedDiff = buildTeamProfileImportDiff({
      ...original,
      provenance: {
        author: "operator@example.test",
        source: {
          ...original.provenance.source,
          acfsVersion: "0.0.0",
          acfsCommit: "a".repeat(40),
        },
      },
      compatibility: {
        ...original.compatibility,
        minAcfsVersion: "0.0.0",
      },
    });
    expect(malformedDiff.ok).toBe(false);
    expect(malformedDiff.incompatibilities).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ path: "provenance.author" }),
        expect.objectContaining({ path: "provenance.source.acfsVersion" }),
        expect.objectContaining({ path: "provenance.source.acfsCommit" }),
        expect.objectContaining({ path: "compatibility.minAcfsVersion" }),
      ]),
    );
    expect(malformedDiff.installerCommand.command).toBeNull();
  });

  test("rejects empty or non-string provenance hashes instead of bypassing integrity checks", () => {
    const original = sampleProfile();
    const malformedProfiles = [
      {
        path: "provenance.source.manifestSha256",
        code: "team_profile_manifest_mismatch",
        profile: {
          ...original,
          provenance: {
            ...original.provenance,
            source: {
              ...original.provenance.source,
              manifestSha256: "",
            },
          },
        },
      },
      {
        path: "provenance.source.checksumsYamlSha256",
        code: "team_profile_checksums_mismatch",
        profile: {
          ...original,
          provenance: {
            ...original.provenance,
            source: {
              ...original.provenance.source,
              checksumsYamlSha256: 0,
            },
          },
        },
      },
    ];

    for (const malformed of malformedProfiles) {
      const diff = buildTeamProfileImportDiff(malformed.profile);

      expect(diff.ok).toBe(false);
      expect(diff.findings).toContainEqual(
        expect.objectContaining({
          code: malformed.code,
          path: malformed.path,
        }),
      );
      expect(diff.installerCommand.command).toBeNull();
    }
  });

  test("refuses secret-bearing profiles without echoing credential-like values", () => {
    const credentialLikeValue = ["Bea", "rer <credential>"].join("");
    const profile = {
      ...sampleProfile(),
      extensions: {
        providerToken: credentialLikeValue,
      },
    };
    const diff = buildTeamProfileImportDiff(profile);
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.refusals.map((finding) => finding.code)).toContain("team_profile_forbidden_field");
    expect(diff.refusals.map((finding) => finding.code)).toContain(
      "team_profile_secret_material_refused",
    );
    expect(json).not.toContain("Bearer");
    expect(json).not.toContain("<credential>");
  });

  test("refuses and redacts HTTP URL userinfo even without a password", () => {
    const userinfoUrl = "https://alice@example.com/plugin";
    const original = sampleProfile();
    const diff = buildTeamProfileImportDiff({
      ...original,
      extensions: {
        mirrorUrl: userinfoUrl,
      },
    });
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.refusals).toContainEqual(
      expect.objectContaining({
        code: "team_profile_secret_material_refused",
        path: "extensions.mirrorUrl",
      }),
    );
    expect(json).not.toContain("alice");
    expect(json).not.toContain(userinfoUrl);
  });

  test("refuses and redacts an IPv6 address embedded in profile text", () => {
    const embeddedIp = "Support host is [2001:db8::42] during setup.";
    const original = sampleProfile();
    const diff = buildTeamProfileImportDiff({
      ...original,
      extensions: {
        supportNote: embeddedIp,
      },
    });
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.refusals).toContainEqual(
      expect.objectContaining({
        code: "team_profile_secret_material_refused",
        path: "extensions.supportNote",
      }),
    );
    expect(json).not.toContain("2001:db8::42");
    expect(json).not.toContain(embeddedIp);
  });

  test("refuses and redacts credential material embedded in a field name", () => {
    const credentialLikeKey = ["ghp_", "A1".repeat(12)].join("");
    const original = sampleProfile();
    const diff = buildTeamProfileImportDiff({
      ...original,
      extensions: {
        [credentialLikeKey]: "ignored",
      },
    });
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.refusals).toContainEqual(
      expect.objectContaining({
        code: "team_profile_forbidden_field",
        path: "<redacted>",
      }),
    );
    expect(json).not.toContain(credentialLikeKey);
  });

  test("does not reject ordinary field names that only contain credential substrings", () => {
    const original = sampleProfile();
    const diff = buildTeamProfileImportDiff({
      ...original,
      extensions: {
        tokenizerModel: "sentencepiece",
        sessionlessMode: true,
      },
    });

    expect(diff.ok).toBe(true);
    expect(diff.refusals).toHaveLength(0);
  });

  test("refuses split multi-word credential phrases inside longer field names", () => {
    for (const credentialField of ["rotatedApiKeyValue", "backup_private_key_path"]) {
      const original = sampleProfile();
      const diff = buildTeamProfileImportDiff({
        ...original,
        extensions: {
          [credentialField]: "short-auth-value",
        },
      });

      expect(diff.ok).toBe(false);
      expect(diff.profile).toBeNull();
      expect(diff.refusals).toContainEqual(
        expect.objectContaining({
          code: "team_profile_forbidden_field",
          path: `extensions.${credentialField}`,
        }),
      );
      expect(serializeTeamProfileImportDiffJson(diff)).not.toContain("short-auth-value");
    }
  });

  test("does not reject ordinary values that only contain credential substrings", () => {
    const original = sampleProfile();
    const diff = buildTeamProfileImportDiff({
      ...original,
      extensions: {
        parser: "tokenizer",
        runtimeMode: "sessionless",
      },
    });

    expect(diff.ok).toBe(true);
    expect(diff.refusals).toHaveLength(0);
  });

  test("does not let ignored redaction metadata hide credential material", () => {
    const credentialLikeValue = ["Bea", "rer redaction-bypass"].join("");
    const original = sampleProfile();
    const profile = {
      ...original,
      redaction: {
        ...original.redaction,
        password: credentialLikeValue,
      },
    };
    const diff = buildTeamProfileImportDiff(profile);
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.refusals).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          code: "team_profile_forbidden_field",
          path: "redaction.password",
        }),
        expect.objectContaining({
          code: "team_profile_secret_material_refused",
          path: "redaction.password",
        }),
      ]),
    );
    expect(json).not.toContain(credentialLikeValue);
  });

  test("only exempts known manifest ids in imported module plans", () => {
    const profile = sampleProfile();
    const credentialLikeModuleId = "api_token-value-that-must-not-be-trusted";
    const diff = buildTeamProfileImportDiff({
      ...profile,
      install: {
        ...profile.install,
        modulePlan: {
          ...profile.install.modulePlan,
          excluded: [...profile.install.modulePlan.excluded, credentialLikeModuleId],
        },
      },
    });
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.refusals).toContainEqual(
      expect.objectContaining({
        code: "team_profile_secret_material_refused",
        path: `install.modulePlan.excluded.${profile.install.modulePlan.excluded.length}`,
      }),
    );
    expect(json).not.toContain(credentialLikeModuleId);
  });

  test("only exempts canonical policy names in redaction metadata", () => {
    const original = sampleProfile();
    const credentialLikePolicy = ["Bea", "rer policy-array-bypass"].join("");
    const diff = buildTeamProfileImportDiff({
      ...original,
      redaction: {
        ...original.redaction,
        forbiddenFields: [...original.redaction.forbiddenFields, credentialLikePolicy],
      },
    });
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.refusals).toContainEqual(
      expect.objectContaining({
        code: "team_profile_secret_material_refused",
        path: `redaction.forbiddenFields.${original.redaction.forbiddenFields.length}`,
      }),
    );
    expect(json).not.toContain(credentialLikePolicy);
  });

  test("rejects invalid import refs before building a command preview", () => {
    const malformedRef = "feature/test;touch /tmp/acfs";
    const profile = {
      ...sampleProfile(),
      install: {
        ...sampleProfile().install,
        ref: {
          ...sampleProfile().install.ref,
          value: malformedRef,
        },
      },
    };
    const diff = buildTeamProfileImportDiff(profile);
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_schema_unsupported",
        path: "install.ref.value",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
    expect(json).not.toContain(malformedRef);
  });

  test("rejects malformed credential-slot placeholders before exposing import details", () => {
    const rawCredential = ["Bea", "rer should-not-appear"].join("");
    const profile = {
      ...sampleProfile(),
      serviceAccounts: [
        {
          ...sampleProfile().serviceAccounts[0],
          secretSlot: rawCredential,
        },
      ],
    };
    const diff = buildTeamProfileImportDiff(profile);
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.refusals).toContainEqual(
      expect.objectContaining({
        code: "team_profile_secret_material_refused",
        path: "serviceAccounts.0.secretSlot",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
    expect(json).not.toContain(rawCredential);
  });

  test("rejects malformed service account metadata before the typed import cast", () => {
    const credentialLikeAuthMethod = ["Bea", "rer should-not-appear"].join("");
    const original = sampleProfile();
    const profile = {
      ...original,
      serviceAccounts: [
        {
          ...original.serviceAccounts[0],
          required: "false",
          authMethod: credentialLikeAuthMethod,
        },
        {
          ...original.serviceAccounts[1],
          id: original.serviceAccounts[0].id,
          secretSlot: original.serviceAccounts[0].secretSlot,
        },
      ],
    };
    const diff = buildTeamProfileImportDiff(profile);
    const json = serializeTeamProfileImportDiffJson(diff);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "serviceAccounts.0.required",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "serviceAccounts.0.authMethod",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "serviceAccounts.1.id",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "serviceAccounts.1.secretSlot",
        }),
      ]),
    );
    expect(diff.installerCommand.command).toBeNull();
    expect(json).not.toContain(credentialLikeAuthMethod);
  });

  test("rejects malformed display and provider defaults before the typed import cast", () => {
    const original = sampleProfile();
    const providerDefaults = {
      ...original.providerDefaults,
      provider: { id: "contabo" },
      planClass: ["Cloud VPS 16"],
      operatingSystem: "debian-13",
    };
    delete (providerDefaults as Partial<typeof providerDefaults>).region;
    const diff = buildTeamProfileImportDiff({
      ...original,
      displayName: { text: original.displayName },
      providerDefaults,
    });

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "displayName",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "providerDefaults.provider",
        }),
        expect.objectContaining({
          code: "team_profile_missing_required_field",
          path: "providerDefaults.region",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "providerDefaults.planClass",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "providerDefaults.operatingSystem",
        }),
      ]),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("shows provider mismatches as safe default changes", () => {
    const diff = buildTeamProfileImportDiff(sampleProfile(), {
      providerSelection: {
        providerId: "hetzner",
        planName: "CX51",
        region: "eu-central",
      },
      installMode: "safe",
      ref: "v1.2.3",
      username: "dev-user",
      moduleSelection: { profile: "cloud-only" },
    });

    expect(diff.ok).toBe(true);
    expect(diff.safeDefaults.changes).toContainEqual({
      field: "providerDefaults.provider",
      current: "hetzner",
      next: "contabo",
    });
    expect(diff.safeDefaults.changes).toContainEqual({
      field: "providerDefaults.planClass",
      current: "CX51",
      next: "Cloud VPS 16",
    });
    expect(diff.installerCommand.changes).toEqual([]);
  });

  test("blocks dry-run command output when module selectors are incompatible", () => {
    const profile = {
      ...sampleProfile(),
      install: {
        ...sampleProfile().install,
        profile: "full",
        modules: {
          only: ["not.real"],
          onlyPhases: [],
          skip: [],
          noDeps: false,
        },
      },
    };
    const diff = buildTeamProfileImportDiff(profile);
    const markdown = formatTeamProfileImportDiffMarkdown(diff);

    expect(diff.ok).toBe(false);
    expect(diff.incompatibilities.map((finding) => finding.code)).toContain(
      "team_profile_unknown_module",
    );
    expect(diff.installerCommand.command).toBeNull();
    expect(markdown).toContain("Blocked until incompatibilities and refusals are resolved.");
  });

  test("rejects non-string module selectors instead of silently widening the install", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      install: {
        ...original.install,
        profile: "full",
        modules: {
          only: [42],
          onlyPhases: [],
          skip: [],
          noDeps: false,
        },
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_schema_unsupported",
        path: "install.modules.only",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects blank module selectors instead of silently widening the install", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      install: {
        ...original.install,
        profile: "full",
        modules: {
          only: ["   "],
          onlyPhases: [],
          skip: [],
          noDeps: false,
        },
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_schema_unsupported",
        path: "install.modules.only",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects malformed compatibility arrays", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      compatibility: {
        ...original.compatibility,
        targetUbuntuVersions: [25.1],
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_schema_unsupported",
        path: "compatibility.targetUbuntuVersions",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects empty compatibility arrays instead of treating them as universal", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      compatibility: {
        ...original.compatibility,
        targetUbuntuVersions: [],
        architectures: [],
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_schema_unsupported",
        path: "compatibility.targetUbuntuVersions",
      }),
    );
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_arch_unsupported",
        path: "compatibility.architectures",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects unsupported compatibility schema versions and architectures", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      compatibility: {
        ...original.compatibility,
        schemaVersions: [99],
        architectures: ["x86_64", "mips64"],
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_schema_unsupported",
        path: "compatibility.schemaVersions",
      }),
    );
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_arch_unsupported",
        path: "compatibility.architectures",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects missing or unsupported compatibility policies", () => {
    const original = sampleProfile();
    const compatibility: Partial<typeof original.compatibility> = {
      ...original.compatibility,
      checksumsRefPolicy: "profile_override" as typeof original.compatibility.checksumsRefPolicy,
    };
    delete compatibility.installerRefPolicy;
    const diff = buildTeamProfileImportDiff({
      ...original,
      compatibility,
    });

    expect(diff.ok).toBe(false);
    expect(diff.profile).toBeNull();
    expect(diff.incompatibilities).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          code: "team_profile_missing_required_field",
          path: "compatibility.installerRefPolicy",
        }),
        expect.objectContaining({
          code: "team_profile_schema_unsupported",
          path: "compatibility.checksumsRefPolicy",
        }),
      ]),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects defaults that contradict the profile compatibility contract", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      compatibility: {
        ...original.compatibility,
        targetUbuntuVersions: ["26.04"],
        architectures: ["x86_64"],
      },
      providerDefaults: {
        ...original.providerDefaults,
        operatingSystem: "ubuntu-24.04",
        architecture: "aarch64",
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.incompatibilities).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          code: "team_profile_ubuntu_unsupported",
          path: "providerDefaults.operatingSystem",
        }),
        expect.objectContaining({
          code: "team_profile_arch_unsupported",
          path: "providerDefaults.architecture",
        }),
      ]),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("rejects a ref type that contradicts the normalized ref value", () => {
    const original = sampleProfile();
    const profile = {
      ...original,
      install: {
        ...original.install,
        ref: {
          ...original.install.ref,
          type: "branch",
        },
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_ref_policy_mismatch",
        path: "install.ref.type",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });

  test("blocks unknown module selection profiles instead of silently falling back to full", () => {
    const profile = {
      ...sampleProfile(),
      install: {
        ...sampleProfile().install,
        profile: "not-a-real-profile",
      },
    };
    const diff = buildTeamProfileImportDiff(profile);

    expect(diff.ok).toBe(false);
    expect(diff.incompatibilities).toContainEqual(
      expect.objectContaining({
        code: "team_profile_unknown_module",
        path: "install.profile",
      }),
    );
    expect(diff.installerCommand.command).toBeNull();
  });
});

describe("buildShareURL", () => {
  test("drops unrelated query params from the current page URL", () => {
    const originalWindow = globalThis.window;

    Object.defineProperty(globalThis, "window", {
      value: {
        location: {
          href: "https://acfs.dev/wizard/launch-onboarding?utm_source=share",
          origin: "https://acfs.dev",
          pathname: "/wizard/launch-onboarding",
        },
      },
      configurable: true,
    });

    try {
      const shareURL = buildShareURL({
        ip: "10.20.30.40",
        os: "mac",
        username: "ubuntu",
        mode: "vibe",
        ref: null,
      });

      expect(shareURL).toBe("https://acfs.dev/wizard/launch-onboarding?os=mac&user=ubuntu&mode=vibe&profile=full&ref=&setup=none");
      expect(shareURL).not.toContain("10.20.30.40");
      expect(shareURL).not.toContain("utm_source=");
    } finally {
      Object.defineProperty(globalThis, "window", {
        value: originalWindow,
        configurable: true,
      });
    }
  });

  test("drops usernames that the installer would reject", () => {
    const originalWindow = globalThis.window;

    Object.defineProperty(globalThis, "window", {
      value: {
        location: {
          href: "https://acfs.dev/wizard/launch-onboarding",
          origin: "https://acfs.dev",
          pathname: "/wizard/launch-onboarding",
        },
      },
      configurable: true,
    });

    try {
      const shareURL = buildShareURL({
        ip: "10.20.30.40",
        os: "linux",
        username: "Admin",
        mode: "safe",
        ref: null,
      });

      expect(shareURL).toBe("https://acfs.dev/wizard/launch-onboarding?os=linux&user=ubuntu&mode=safe&profile=full&ref=&setup=none");
      expect(shareURL).not.toContain("10.20.30.40");
    } finally {
      Object.defineProperty(globalThis, "window", {
        value: originalWindow,
        configurable: true,
      });
    }
  });

  test("includes profile parameter in share URL when not default full", () => {
    const originalWindow = globalThis.window;

    Object.defineProperty(globalThis, "window", {
      value: {
        location: {
          href: "https://acfs.dev/wizard/launch-onboarding",
          origin: "https://acfs.dev",
          pathname: "/wizard/launch-onboarding",
        },
      },
      configurable: true,
    });

    try {
      const shareURL = buildShareURL({
        ip: "10.20.30.40",
        os: "mac",
        username: "ubuntu",
        mode: "vibe",
        ref: null,
        moduleSelection: { profile: "minimal" },
      });

      expect(shareURL).toBe(
        "https://acfs.dev/wizard/launch-onboarding?os=mac&user=ubuntu&mode=vibe&profile=minimal&ref=&setup=none",
      );
    } finally {
      Object.defineProperty(globalThis, "window", {
        value: originalWindow,
        configurable: true,
      });
    }
  });
});

describe("complete shared installation settings", () => {
  test("retains public account, profile and source choices without including the target host", () => {
    const originalWindow = globalThis.window;
    Object.defineProperty(globalThis, "window", {
      value: { location: { origin: "https://acfs.dev", pathname: "/wizard/run-installer" } },
      configurable: true,
    });
    try {
      const url = new URL(buildShareURL({
        ip: "203.0.113.42",
        os: "windows",
        username: "dev-user",
        mode: "safe",
        ref: "release/reviewed",
        moduleSelection: { profile: "cloud-only" },
      }));
      expect(Array.from(url.searchParams.entries())).toEqual([
        ["os", "windows"],
        ["user", "dev-user"],
        ["mode", "safe"],
        ["profile", "cloud-only"],
        ["ref", "release/reviewed"],
        ["setup", "none"],
      ]);
      expect(url.toString()).not.toContain("203.0.113.42");
    } finally {
      Object.defineProperty(globalThis, "window", { value: originalWindow, configurable: true });
    }
  });

  test("refuses selections a profile-only link cannot preserve", () => {
    const originalWindow = globalThis.window;
    Object.defineProperty(globalThis, "window", {
      value: { location: { origin: "https://acfs.dev", pathname: "/wizard/run-installer" } },
      configurable: true,
    });
    const selections: ModuleSelectionInput[] = [
      null as unknown as ModuleSelectionInput,
      { onlyModules: ["agents.claude"] },
      { onlyPhases: ["7"] },
      { skipModules: ["acfs.nightly"] },
      { skipTags: ["maintenance"] },
      { skipCategories: ["cloud"] },
      { noDeps: true },
      { profile: "safe" },
      { profile: "vibe" },
      { onlyModules: [""] },
      getGuidedModuleSelection("cloud-only", true),
    ];
    try {
      for (const moduleSelection of selections) {
        expect(() => buildShareURL({
          ip: "203.0.113.42", os: "linux", username: "ubuntu",
          mode: "safe", ref: null, moduleSelection,
        })).toThrow();
      }
    } finally {
      Object.defineProperty(globalThis, "window", { value: originalWindow, configurable: true });
    }
  });
});

describe("selected post-install commands", () => {
  const inputs = {
    ip: "203.0.113.42",
    os: "linux" as const,
    username: "ubuntu",
    mode: "safe" as const,
    ref: null,
  };

  for (const profile of ["agents-only", "cloud-only", "stack-only"] as const) {
    test(`${profile} omits unselected health and tutorial commands without changing its selector`, () => {
      const commands = buildCommands({ ...inputs, moduleSelection: { profile } });
      expect(commands.some((entry) => entry.command === "acfs doctor")).toBe(false);
      expect(commands.some((entry) => entry.command === "onboard")).toBe(false);
      expect(commands.find((entry) => entry.id === "installer")?.command).toContain(`--profile "${profile}"`);
      expect(commands.find((entry) => entry.id === "installer")?.command).not.toContain('--only "acfs.doctor"');
    });
  }

  for (const profile of ["full", "minimal"] as const) {
    test(`${profile} retains both selected post-install commands`, () => {
      const commands = buildCommands({ ...inputs, moduleSelection: { profile } });
      expect(commands.find((entry) => entry.id === "doctor")?.command).toBe("acfs doctor");
      expect(commands.find((entry) => entry.id === "onboard")?.command).toBe("onboard");
    });
  }

  test("health and tutorial selection are independent", () => {
    for (const [moduleId, expected, absent] of [
      ["acfs.doctor", "acfs doctor", "onboard"],
      ["acfs.onboard", "onboard", "acfs doctor"],
    ] as const) {
      const commands = buildCommands({ ...inputs, moduleSelection: { onlyModules: [moduleId] } });
      expect(commands.some((entry) => entry.command === expected)).toBe(true);
      expect(commands.some((entry) => entry.command === absent)).toBe(false);
      expect(commands.find((entry) => entry.id === "installer")?.command).toContain(`--only "${moduleId}"`);
    }
  });
});

describe("selection-aware handoff exports", () => {
  const inputs = {
    ip: "203.0.113.42",
    os: "mac",
    username: "dev-user",
    mode: "safe",
    ref: "v1.2.3",
    generatedAt: "2026-05-08T00:00:00Z",
  } as const;

  test("exports support recovery only when the selected installation provides it", () => {
    const scenarios: Array<{ selection: ModuleSelectionInput; hasSupport: boolean }> = [
      { selection: {}, hasSupport: true },
      { selection: { onlyModules: ["lang.go"] }, hasSupport: false },
      { selection: { profile: "cloud-only" }, hasSupport: false },
      { selection: { skipModules: ["acfs.doctor"] }, hasSupport: false },
      { selection: { onlyModules: ["acfs.doctor"] }, hasSupport: true },
      { selection: getGuidedModuleSelection("cloud-only", true), hasSupport: true },
    ];

    for (const { selection, hasSupport } of scenarios) {
      const runbook = buildHandoffRunbook({ ...inputs, moduleSelection: selection });
      const json = serializeHandoffRunbookJson(runbook);
      const markdown = formatHandoffRunbookMarkdown(runbook);
      const commands = runbook.recoveryCommands.map((command) => command.command);
      expect(runbook.install.command).toBe(
        buildInstallCommand(inputs.mode, inputs.ref, inputs.username, selection),
      );
      expect(runbook.recoveryCommands.find((command) => command.id === "rerun-installer")?.command)
        .toBe(runbook.install.command);
      expect(commands.includes("acfs doctor")).toBe(hasSupport);
      expect(commands.includes("acfs support-bundle")).toBe(hasSupport);
      expect(runbook.support !== null).toBe(hasSupport);
      expect(JSON.parse(json).support).toEqual(runbook.support);
      expect(markdown.includes("`acfs support-bundle`")).toBe(hasSupport);
      if (!hasSupport) {
        expect(markdown).toContain("Doctor and support bundles are not included");
      }
      expect(json).not.toContain(inputs.ip);
      expect(markdown).not.toContain(inputs.ip);
    }
  });

  test("does not promise account creation when expert selection excludes the user module", () => {
    const runbook = buildHandoffRunbook({
      ...inputs,
      moduleSelection: { onlyModules: ["lang.go"], noDeps: true },
    });
    expect(runbook.targetHost.assumptions.join("\n")).toContain(
      "Confirm that the configured user already exists and can connect",
    );
    expect(runbook.targetHost.assumptions).not.toContain(
      "ACFS creates or updates the target Linux user during installation.",
    );
    const withDependencies = buildHandoffRunbook({
      ...inputs,
      moduleSelection: { onlyModules: ["lang.go"] },
    });
    expect(withDependencies.targetHost.assumptions).toContain(
      "ACFS creates or updates the target Linux user during installation.",
    );
  });

  test("uses the selected local shell for key repair and reconnect commands", () => {
    for (const os of ["mac", "linux", "windows"] as const) {
      for (const ip of ["203.0.113.42", "2001:db8::42"]) {
        const runbook = buildHandoffRunbook({ ...inputs, os, ip });
        const host = ip.includes(":") ? "YOUR_VPS_IPV6" : "YOUR_VPS_IPV4";
        const repair = buildKeyRepairCommands(inputs.username, host);
        const command = (id: string) =>
          runbook.recoveryCommands.find((entry) => entry.id === id)?.command;
        expect(command("repair-user-ssh-key")).toBe(
          os === "windows" ? repair.user.windowsCommand : repair.user.command,
        );
        expect(command("repair-user-ssh-key-through-root")).toBe(
          os === "windows" ? repair.root.windowsCommand : repair.root.command,
        );
        expect(command("reconnect-user")).toBe(
          os === "windows"
            ? `ssh -i $HOME\\.ssh\\acfs_ed25519 ${inputs.username}@${host}`
            : `ssh -i ~/.ssh/acfs_ed25519 ${inputs.username}@${host}`,
        );
        const markdown = formatHandoffRunbookMarkdown(runbook);
        expect(markdown.includes("```powershell")).toBe(os === "windows");
        expect(markdown).toContain(`Run on: VPS\n\n\`\`\`bash\n${runbook.install.command}`);
        expect(markdown).not.toContain(ip);
      }
    }
  });

  test("exports fresh service-account slots only for selected providing modules", () => {
    const scenarios: Array<{ selection: ModuleSelectionInput; ids: string[] }> = [
      { selection: {}, ids: ["github"] },
      { selection: { onlyModules: ["lang.go"] }, ids: [] },
      { selection: { onlyModules: ["cli.modern"] }, ids: ["github"] },
      { selection: { onlyModules: ["cloud.wrangler"] }, ids: ["cloudflare"] },
      { selection: { onlyModules: ["cloud.supabase"] }, ids: ["supabase"] },
      { selection: { onlyModules: ["cloud.vercel"] }, ids: ["vercel"] },
      { selection: { profile: "cloud-only" }, ids: ["cloudflare", "supabase", "vercel"] },
      {
        selection: { onlyPhases: ["8"], skipModules: ["cloud.supabase"] },
        ids: ["cloudflare", "vercel"],
      },
      {
        selection: getGuidedModuleSelection("cloud-only", true),
        ids: ["cloudflare", "supabase", "vercel"],
      },
    ];
    for (const { selection, ids } of scenarios) {
      const profile = buildTeamProfile({ ...inputs, moduleSelection: selection });
      expect(profile.serviceAccounts.map((account) => account.id)).toEqual(ids);
      const serialized = serializeTeamProfileJson(profile);
      const importedProfile = JSON.parse(serialized);
      const imported = buildTeamProfileImportDiff(importedProfile);
      expect(imported.ok).toBe(true);
      expect(imported.secretSlots).toEqual({
        required: profile.serviceAccounts
          .filter((account) => account.required)
          .map((account) => account.secretSlot)
          .sort(),
        optional: profile.serviceAccounts
          .filter((account) => !account.required)
          .map((account) => account.secretSlot)
          .sort(),
      });
      expect(serializeTeamProfileJson(importedProfile)).toBe(serialized);
      if (ids.length === 0) {
        expect(formatTeamProfileReviewMarkdown(profile)).toContain("## Secret Slots\n\n- none");
      }
    }
  });

  test("editing one exported account cannot change another or any later export", () => {
    const first = buildTeamProfile(inputs);
    const second = buildTeamProfile(inputs);
    const account = first.serviceAccounts[0];
    const original = { ...account };
    expect(account).not.toBe(second.serviceAccounts[0]);
    try {
      account.id = "custom";
      account.required = false;
      account.secretSlot = "secret://acfs/team/custom-auth";
      expect(second.serviceAccounts[0]).toEqual(original);
      expect(buildTeamProfile(inputs).serviceAccounts[0]).toEqual(original);
    } finally {
      Object.assign(account, original);
    }
  });

  test("preserves authored imported account requirements independently of module defaults", () => {
    const profile = buildTeamProfile({ ...inputs, moduleSelection: { onlyModules: ["lang.go"] } });
    profile.serviceAccounts = [
      {
        id: "github",
        required: true,
        authMethod: "browser_login",
        secretSlot: "secret://acfs/team/github-auth",
      },
      {
        id: "private-registry",
        required: true,
        authMethod: "api_token",
        secretSlot: "secret://acfs/team/registry-auth",
      },
      {
        id: "custom-cloud",
        required: false,
        authMethod: "cli_login",
        secretSlot: "secret://acfs/team/custom-cloud-auth",
      },
    ];
    const serialized = serializeTeamProfileJson(profile);
    const importedProfile = JSON.parse(serialized);
    const imported = buildTeamProfileImportDiff(importedProfile);
    expect(imported.ok).toBe(true);
    expect(importedProfile.serviceAccounts).toEqual(profile.serviceAccounts);
    expect(imported.secretSlots.required).toEqual([
      "secret://acfs/team/github-auth",
      "secret://acfs/team/registry-auth",
    ]);
    expect(imported.secretSlots.optional).toEqual(["secret://acfs/team/custom-cloud-auth"]);
    expect(serializeTeamProfileJson(importedProfile)).toBe(serialized);
  });
});
