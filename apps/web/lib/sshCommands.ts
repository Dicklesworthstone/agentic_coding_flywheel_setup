/**
 * The SSH commands: logging in with the ACFS key, and repairing that login.
 * Apart from commandBuilder.ts so that a page that shows only these doesn't
 * load the installer's commands and the team profiles.
 */

import { isValidIP, normalizeSSHUsername } from "./inputValidation";

export const SSH_KEY_PATH_UNIX = "~/.ssh/acfs_ed25519";
export const SSH_PUBLIC_KEY_PATH_UNIX = `${SSH_KEY_PATH_UNIX}.pub`;
// Two Windows spellings of the same key path, because the two places we show
// it are parsed by different programs:
//
//   - Interactive PowerShell (the wizard tells Windows users to use Windows
//     Terminal, whose default shell is PowerShell): `$HOME\.ssh\...` is
//     expanded by PowerShell before ssh.exe sees it. `%USERPROFILE%` is
//     cmd.exe syntax and PowerShell passes it LITERALLY, so ssh reports
//     "no such identity" and silently falls back to password auth. This
//     matches app/wizard/generate-ssh-key's existing `$HOME\.ssh\...` usage.
//   - Windows Terminal profile `commandline` JSON: that string is launched by
//     Windows without a shell, so `$HOME` is never expanded there, but
//     `%USERPROFILE%` is (#302). Use the PROFILE constant ONLY for that JSON.
export const SSH_KEY_PATH_WINDOWS_POWERSHELL = "$HOME\\.ssh\\acfs_ed25519";
export const SSH_PUBLIC_KEY_PATH_WINDOWS_POWERSHELL = `${SSH_KEY_PATH_WINDOWS_POWERSHELL}.pub`;
export const SSH_KEY_PATH_WINDOWS_TERMINAL_PROFILE = "%USERPROFILE%\\.ssh\\acfs_ed25519";
// ssh refuses a private key that other accounts can read. Windows has no
// chmod; icacls drops the inherited access and leaves only the current user.
export const SSH_KEY_PERMISSIONS_COMMAND = "chmod 600 ~/.ssh/acfs_ed25519";
export const SSH_KEY_PERMISSIONS_WINDOWS_COMMAND = `icacls ${SSH_KEY_PATH_WINDOWS_POWERSHELL} /inheritance:r /grant:r "$($env:USERNAME):F"`;
export const SSH_FOLDER_PERMISSIONS_COMMAND = "mkdir -p ~/.ssh && chmod 700 ~/.ssh";
export const SSH_FOLDER_PERMISSIONS_WINDOWS_COMMAND =
  'icacls $HOME\\.ssh /grant "$($env:USERNAME):(OI)(CI)F"';
const SAFE_SSH_HOST_PLACEHOLDERS = new Set(["YOUR_VPS_IP", "YOUR_VPS_IPV4", "YOUR_VPS_IPV6"]);

export interface SshKeyLoginCommands {
  /** POSIX shells (macOS Terminal, Linux, WSL). */
  command: string;
  /** Interactive PowerShell in Windows Terminal. */
  windowsCommand: string;
}

/**
 * Key-based `ssh -i … user@host` login, in the two spellings the wizard shows
 * for typing into a terminal. Use this instead of hand-rolling
 * `ssh -i %USERPROFILE%\…` on wizard pages: that form only works inside the
 * Windows Terminal profile JSON (see buildWindowsTerminalProfileSshCommand).
 */
export function buildSshKeyLoginCommands(
  username: string,
  host: string,
  extraArgs: string = "",
): SshKeyLoginCommands {
  const target = formatSshTarget(username, host);
  const args = extraArgs.trim() ? ` ${extraArgs.trim()}` : "";
  return {
    command: `ssh -i ${SSH_KEY_PATH_UNIX}${args} ${target}`,
    windowsCommand: `ssh -i ${SSH_KEY_PATH_WINDOWS_POWERSHELL}${args} ${target}`,
  };
}

/**
 * The `commandline` value for a Windows Terminal profile. Windows launches
 * this string without a shell, so `$HOME` would never be expanded there; only
 * `%USERPROFILE%` is (#302). Never show this string as something to type.
 */
export function buildWindowsTerminalProfileSshCommand(username: string, host: string): string {
  // Windows expands USERPROFILE before splitting the native command line.
  // Preserve a home directory containing spaces as one identity-file argument.
  return `ssh -i "${SSH_KEY_PATH_WINDOWS_TERMINAL_PROFILE}" ${formatSshTarget(username, host)}`;
}

/**
 * PowerShell-safe remote script that installs the piped-in public key.
 *
 * Constraints (why this is not the bash script with different quoting):
 *   - The whole remote script is wrapped in PowerShell SINGLE quotes, which
 *     PowerShell never interpolates, so `$…` is safe from PowerShell — but a
 *     single quote inside would have to be doubled, so the script uses none.
 *   - Windows PowerShell 5.1 (still the default shell in Windows Terminal on
 *     many machines) does NOT escape embedded double quotes when it hands an
 *     argument to a native executable, so `"$acfs_pubkey"` would reach the
 *     VPS as an unquoted `$acfs_pubkey` and word-split the key. PowerShell
 *     7.3+ escapes them correctly. A script with NO double quotes behaves the
 *     same under both, so the key is staged in a temp file and compared with
 *     `grep -Fxf` instead of being held in a quoted variable.
 *   - PowerShell pipes to native commands with CRLF line endings, so the
 *     first step strips `\r`. `\\r` / `\\n` reach the remote shell as `\r` /
 *     `\n`, which `tr` and `printf` interpret.
 */
function buildKeyRepairRemoteScriptForPowerShell(
  sshDir: string,
  authorizedKeys: string,
  ownerSteps: string[],
): string {
  return [
    "acfs_key=$(mktemp)",
    "&& tr -d \\\\r | grep -m 1 . > $acfs_key",
    "&& test -s $acfs_key",
    `&& test ! -L ${sshDir}`,
    ...ownerSteps,
    `&& test ! -L ${authorizedKeys}`,
    `&& touch ${authorizedKeys}`,
    `&& chmod 600 ${authorizedKeys}`,
    `&& { [ ! -s ${authorizedKeys} ] || tail -c 1 ${authorizedKeys} | od -An -t u1 | grep -qw 10 || printf \\\\n >> ${authorizedKeys}; }`,
    `&& { grep -qxFf $acfs_key ${authorizedKeys} || cat $acfs_key >> ${authorizedKeys}; }`,
    "&& rm -f $acfs_key",
  ].join(" ");
}

export function formatSshHost(host: string): string {
  const normalized = host.trim().replace(/^\[|\]$/g, "");
  if (SAFE_SSH_HOST_PLACEHOLDERS.has(normalized)) {
    return normalized;
  }
  if (!isValidIP(normalized)) {
    return "YOUR_VPS_IP";
  }
  // OpenSSH's user@host argument accepts bare IPv6 addresses. Brackets are
  // only needed by SCP's host:path grammar: here they become part of the
  // hostname, and unquoted brackets also trigger glob expansion in zsh.
  return normalized;
}

export function formatSshTarget(username: string, host: string): string {
  const safeUsername =
    username.trim() === "root" ? "root" : (normalizeSSHUsername(username) ?? "ubuntu");
  return `${safeUsername}@${formatSshHost(host)}`;
}

/** SCP uses a colon to separate host and path, so its IPv6 host needs brackets. */
export function formatScpTarget(username: string, host: string): string {
  const target = formatSshTarget(username, host);
  const separator = target.indexOf("@");
  const address = target.slice(separator + 1);
  return address.includes(":")
    ? `${target.slice(0, separator + 1)}[${address}]`
    : target;
}

/** Enroll one pasted public key from an already authenticated root terminal. */
export function buildRootSessionKeyRepairCommand(username: string): string {
  const account = normalizeSSHUsername(username);
  if (!account) throw new Error("A valid non-root SSH account is required");
  return [
    "(IFS= read -r key",
    "&& printf '%s\\n' \"$key\" | ssh-keygen -lf - >/dev/null",
    `&& printf '%s\\n' "$key" | sh -c '${buildRootKeyRepairRemoteScript(account)}')`,
  ].join(" ");
}

export function buildRootKeyRepairCommand(username: string, host: string): string {
  const safeUsername = normalizeSSHUsername(username) ?? "ubuntu";
  const rootTarget = formatSshTarget("root", host);
  return `cat ~/.ssh/acfs_ed25519.pub | ssh ${rootTarget} '${buildRootKeyRepairRemoteScript(safeUsername)}'`;
}

/**
 * Existing users may have a custom home and an unrelated primary group. Read
 * one authoritative passwd record before making any changes, including the key
 * tempfile. Never invent /home/<user> or a same-name group during recovery.
 *
 * Empty IFS plus disabled globbing keeps each nonempty expansion literal even
 * when the server's home contains spaces or shell metacharacters. This lets the
 * same readable, quote-free script survive Windows PowerShell 5.1 native argument
 * passing as well as POSIX shells. Account fields are validated before use.
 */
function buildRootKeyRepairRemoteScript(username: string): string {
  const sshDir = "$acfs_home/.ssh";
  const authorizedKeys = `${sshDir}/authorized_keys`;
  const keyRepair = buildKeyRepairRemoteScriptForPowerShell(sshDir, authorizedKeys, [
    `&& install -d -m 700 -o $acfs_uid -g $acfs_gid -- ${sshDir}`,
  ]);
  return [
    "set -f; IFS=;",
    `acfs_account=$(getent passwd ${username})`,
    "&& case $acfs_account in *[[:cntrl:]]*) false;; *) test ${#acfs_account} -gt 0;; esac",
    "&& test $(printf %s $acfs_account | tr -cd : | wc -c) -eq 6",
    `&& test $(printf %s $acfs_account | cut -d: -f1) = ${username}`,
    "&& acfs_uid=$(printf %s $acfs_account | cut -d: -f3)",
    "&& acfs_gid=$(printf %s $acfs_account | cut -d: -f4)",
    "&& case $acfs_uid:$acfs_gid in :*|*:|*[!0-9:]*) false;; *) test $acfs_uid -gt 0 && test $acfs_uid -le 4294967294 && test $acfs_gid -le 4294967294;; esac",
    "&& acfs_home=$(printf %s $acfs_account | cut -d: -f6)",
    "&& case $acfs_home in /|/*/) false;; /*) test -d $acfs_home && test ! -L $acfs_home;; *) false;; esac",
    "&& test $(stat -c %u -- $acfs_home) -eq $acfs_uid",
    "|| { printf %s\\\\n ACFS-recovery-refused-invalid-target-account >&2; exit 1; };",
    keyRepair,
    `&& chown $acfs_uid:$acfs_gid -- ${authorizedKeys}`,
    `&& chmod 600 ${authorizedKeys}`,
  ].join(" ");
}

/**
 * PowerShell variant of buildRootKeyRepairCommand (type into Windows Terminal).
 */
export function buildRootKeyRepairCommandWindows(username: string, host: string): string {
  const safeUsername = normalizeSSHUsername(username) ?? "ubuntu";
  const rootTarget = formatSshTarget("root", host);
  return `Get-Content ${SSH_PUBLIC_KEY_PATH_WINDOWS_POWERSHELL} | ssh ${rootTarget} '${buildRootKeyRepairRemoteScript(safeUsername)}'`;
}

/**
 * PowerShell variant of buildUserKeyRepairCommand (type into Windows Terminal).
 */
export function buildUserKeyRepairCommandWindows(username: string, host: string): string {
  const safeUsername = normalizeSSHUsername(username) ?? "ubuntu";
  const userTarget = formatSshTarget(safeUsername, host);
  const sshDir = "~/.ssh";
  const authorizedKeys = `${sshDir}/authorized_keys`;
  const remoteScript = buildKeyRepairRemoteScriptForPowerShell(sshDir, authorizedKeys, [
    `&& install -d -m 700 ${sshDir}`,
    `&& chmod 700 ${sshDir}`,
  ]);

  return `Get-Content ${SSH_PUBLIC_KEY_PATH_WINDOWS_POWERSHELL} | ssh ${userTarget} '${remoteScript}'`;
}

export interface KeyRepairCommand {
  /** POSIX shell form (bash/zsh on macOS, Linux, WSL). */
  command: string;
  /** PowerShell form for Windows Terminal. */
  windowsCommand: string;
  runLocation: "local";
}

export interface KeyRepairCommands {
  /** Copy the key through the configured user (no root needed). */
  user: KeyRepairCommand;
  /** Copy the key through root when the user login itself is broken. */
  root: KeyRepairCommand;
}

/**
 * Both key-repair commands in both shell dialects, shaped so a page can spread
 * them straight into `<CommandCard {...repair.user} />`.
 */
export function buildKeyRepairCommands(username: string, host: string): KeyRepairCommands {
  return {
    user: {
      command: buildUserKeyRepairCommand(username, host),
      windowsCommand: buildUserKeyRepairCommandWindows(username, host),
      runLocation: "local",
    },
    root: {
      command: buildRootKeyRepairCommand(username, host),
      windowsCommand: buildRootKeyRepairCommandWindows(username, host),
      runLocation: "local",
    },
  };
}

export function buildUserKeyRepairCommand(username: string, host: string): string {
  const safeUsername = normalizeSSHUsername(username) ?? "ubuntu";
  const userTarget = formatSshTarget(safeUsername, host);
  const sshDir = "~/.ssh";
  const authorizedKeys = `${sshDir}/authorized_keys`;

  return [
    `cat ~/.ssh/acfs_ed25519.pub | ssh ${userTarget}`,
    `"read -r acfs_pubkey`,
    `&& test ! -L ${sshDir}`,
    `&& install -d -m 700 ${sshDir}`,
    `&& chmod 700 ${sshDir}`,
    `&& test ! -L ${authorizedKeys}`,
    `&& touch ${authorizedKeys}`,
    `&& chmod 600 ${authorizedKeys}`,
    `&& { [ ! -s ${authorizedKeys} ] || tail -c 1 ${authorizedKeys} | od -An -t u1 | grep -qw 10 || printf '\\n' >> ${authorizedKeys}; }`,
    `&& if ! grep -qxF \\"\\$acfs_pubkey\\" ${authorizedKeys}; then printf '%s\\n' \\"\\$acfs_pubkey\\" >> ${authorizedKeys}; fi"`,
  ].join(" ");
}
