/**
 * Command Builder
 *
 * Generates personalized SSH, installer, and post-install commands
 * based on user preferences (IP, OS, username, mode, ref).
 *
 * @see bd-31ps.4 for the full spec
 */

import {
  manifestModules,
  manifestProvenance,
  manifestSelectionProfiles,
} from "./generated/manifest-modules";
import {
  containsIPAddress,
  isValidIP,
  normalizeGitRef,
  normalizeSSHUsername,
} from "./inputValidation";
import {
  buildInstallSelectorArgs,
  lowerModuleSelectionGroups,
  type ModuleSelectionInput,
  resolveModuleSelection,
} from "./moduleSelection";
import type { InstallMode, OperatingSystem, VPSReadinessSelection } from "./userPreferences";
import { ACFS_RECOMMENDED_UBUNTU, VPS_UBUNTU_IMAGE_OPTIONS } from "./vpsProviders";

const INSTALL_SCRIPT_BASE_URL =
  "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup";
const DEFAULT_INSTALL_REF = "main";
export function buildPreflightCommand(ref: string | null): string {
  const source = normalizeGitRef(ref) ?? DEFAULT_INSTALL_REF;
  return `curl -fsSL "${INSTALL_SCRIPT_BASE_URL}/${source}/scripts/preflight.sh" | bash`;
}

// Each value comes from inside the guest. The local flow never needs its IP.
export const LOCAL_VM_GUEST_PROBE =
  '(systemd-detect-virt --vm --quiet && ! systemd-detect-virt --container --quiet && . /etc/os-release && printf "%s %s %s %s\\n" "$ID" "$VERSION_ID" "$(uname -m)" "$(id -un)")';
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

export interface CommandBuilderInputs {
  ip: string;
  os: OperatingSystem;
  username: string;
  mode: InstallMode;
  ref: string | null;
  moduleSelection?: ModuleSelectionInput;
}

export interface GeneratedCommand {
  id: string;
  label: string;
  description: string;
  command: string;
  windowsCommand?: string;
  runLocation: "local" | "vps";
  /**
   * Installer entry only: `true` when the command is prefixed with
   * `TARGET_USER="<user>"` because the SSH username is not the default
   * `ubuntu`. Lets explanatory copy (run-installer's technical breakdown)
   * mention the prefix exactly when it is present.
   */
  usesTargetUserPrefix?: boolean;
}

export const HANDOFF_RUNBOOK_SCHEMA = "acfs.handoff-runbook.v1";

export interface HandoffRunbookCommand {
  id: string;
  label: string;
  command: string;
  runLocation: "local" | "vps";
}

export interface HandoffRunbook {
  schema: typeof HANDOFF_RUNBOOK_SCHEMA;
  schemaVersion: 1;
  generatedBy: "acfs-web-wizard";
  privacy: {
    rawTargetHostIncluded: false;
    exactInstallCommandIncluded: true;
    targetUsernameMayAppear: true;
    redactedFields: string[];
  };
  wizardSelections: {
    localOS: OperatingSystem;
    installMode: InstallMode;
    sourceRef: string;
    targetUsername: string;
  };
  targetHost: {
    kind: "ipv4" | "ipv6" | "invalid_or_missing";
    value: string;
    assumptions: string[];
  };
  ssh: {
    keyPathUnix: string;
    keyPathWindows: string;
    rootLoginCommand: string;
    postInstallLoginCommand: string;
    postInstallLoginCommandWindows: string;
  };
  install: {
    command: string;
    runLocation: "vps";
    sourceRef: string;
    mode: InstallMode;
  };
  recoveryCommands: HandoffRunbookCommand[];
  support: {
    bundleCommand: string;
    bundlePathPattern: string;
    reviewArtifacts: string[];
  } | null;
}

export const TEAM_PROFILE_SCHEMA = "acfs.team-profile.v1";
export const TEAM_PROFILE_SCHEMA_VERSION = 1;

export type TeamProfileRefType = "branch" | "tag" | "commit";
export type TeamProfileArchitecture = "x86_64" | "aarch64";

export interface TeamProfileCompatibilityTargets {
  readonly architectures: readonly TeamProfileArchitecture[];
  readonly targetUbuntuVersions: readonly string[];
}

export interface TeamProfileInputs extends CommandBuilderInputs {
  providerSelection?: VPSReadinessSelection | null;
  generatedAt?: string;
  profileId?: string;
  displayName?: string;
  description?: string;
  architecture?: TeamProfileArchitecture;
  /** Preserve the approved target policy when re-exporting an adopted installation. */
  compatibilityTargets?: TeamProfileCompatibilityTargets;
}

export interface TeamProfileServiceAccount {
  id: string;
  required: boolean;
  authMethod: "browser_login" | "api_token" | "cli_login";
  secretSlot: `secret://acfs/team/${string}`;
}

export interface TeamProfileModulePlan {
  ok: boolean;
  selectedCount: number;
  availableCount: number;
  included: string[];
  excluded: string[];
  dependencyClosure: string[];
  warnings: string[];
  errors: string[];
}

export interface TeamProfile {
  schema: typeof TEAM_PROFILE_SCHEMA;
  schemaVersion: typeof TEAM_PROFILE_SCHEMA_VERSION;
  profileId: string;
  displayName: string;
  description: string;
  generatedAt: string;
  generatedBy: "acfs-web-wizard";
  provenance: {
    author: null;
    source: {
      acfsVersion: string;
      acfsRef: string;
      acfsCommit: null;
      manifestSha256: string;
      checksumsYamlSha256: string;
    };
  };
  compatibility: {
    minAcfsVersion: string;
    schemaVersions: [1];
    /** Accepted provisioning images, distinct from the installer's upgrade destination. */
    targetUbuntuVersions: string[];
    architectures: TeamProfileArchitecture[];
    installerRefPolicy: "prefer_pinned_ref";
    checksumsRefPolicy: "current_acfs_default";
  };
  providerDefaults: {
    provider: string;
    region: string;
    planClass: string;
    operatingSystem: string;
    architecture: TeamProfileArchitecture;
    sshUser: string;
    sshPort: 22;
  };
  install: {
    mode: InstallMode;
    profile: NonNullable<ModuleSelectionInput["profile"]>;
    ref: {
      type: TeamProfileRefType;
      value: string;
      pinOnExport: true;
    };
    modules: {
      only: string[];
      onlyPhases: string[];
      skip: string[];
      noDeps: false;
    };
    modulePlan: TeamProfileModulePlan;
    offlinePack: {
      required: false;
      pathHint: null;
    };
  };
  shellPreferences: {
    loginShell: "zsh";
    history: "atuin";
    multiplexer: "tmux";
  };
  lessonChoices: {
    startLesson: "linux-basics";
    requiredLessons: string[];
    optionalLessons: string[];
  };
  serviceAccounts: TeamProfileServiceAccount[];
  redaction: {
    allowSecretValues: false;
    secretSlotsRequired: true;
    forbiddenFields: string[];
  };
}

export type TeamProfileImportCode =
  | "team_profile_missing_schema"
  | "team_profile_schema_unsupported"
  | "team_profile_missing_required_field"
  | "team_profile_secret_material_refused"
  | "team_profile_forbidden_field"
  | "team_profile_unknown_module"
  | "team_profile_unknown_phase"
  | "team_profile_manifest_mismatch"
  | "team_profile_checksums_mismatch"
  | "team_profile_arch_unsupported"
  | "team_profile_ubuntu_unsupported"
  | "team_profile_offline_unsupported"
  | "team_profile_no_deps_refused"
  | "team_profile_ref_policy_mismatch"
  | "team_profile_unknown_top_level_field";

export interface TeamProfileImportFinding {
  code: TeamProfileImportCode;
  severity: "error" | "warning";
  path: string;
  message: string;
}

export interface TeamProfileImportChange {
  field: string;
  current: string | number | boolean | string[] | null;
  next: string | number | boolean | string[] | null;
}

export interface TeamProfileImportCurrentState {
  providerSelection?: Partial<VPSReadinessSelection> | null;
  installMode?: InstallMode;
  ref?: string | null;
  username?: string | null;
  architecture?: TeamProfileArchitecture;
  ubuntuVersion?: string;
  moduleSelection?: ModuleSelectionInput;
}

export interface TeamProfileImportDiff {
  schema: "acfs.team-profile-import-diff.v1";
  schemaVersion: 1;
  dryRun: true;
  ok: boolean;
  profile: {
    profileId: string;
    displayName: string;
    schemaVersion: number;
  } | null;
  findings: TeamProfileImportFinding[];
  safeDefaults: {
    changes: TeamProfileImportChange[];
  };
  installerCommand: {
    command: string | null;
    changes: TeamProfileImportChange[];
  };
  dependencyClosure: string[];
  skips: {
    requested: string[];
    allowed: boolean;
    warnings: string[];
  };
  secretSlots: {
    required: string[];
    optional: string[];
  };
  incompatibilities: TeamProfileImportFinding[];
  refusals: TeamProfileImportFinding[];
}

const TEAM_PROFILE_FORBIDDEN_FIELDS = [
  "token",
  "apiKey",
  "secret",
  "password",
  "privateKey",
  "private_key",
  "cookie",
  "session",
  "bearer",
  "refreshToken",
  "accessToken",
  "clientSecret",
  "webhookSecret",
  "vaultToken",
];

const TEAM_PROFILE_FORBIDDEN_FIELD_NAMES = new Set(
  TEAM_PROFILE_FORBIDDEN_FIELDS.map((field) => field.replace(/[^A-Za-z0-9]/g, "").toLowerCase()),
);

function teamProfileIdentifierWords(name: string): string[] {
  return name
    .replace(/([a-z0-9])([A-Z])/g, "$1_$2")
    .split(/[^A-Za-z0-9]+/)
    .map((word) => word.toLowerCase())
    .filter(Boolean);
}

function containsTeamProfileWordSequence(
  words: readonly string[],
  sequence: readonly string[],
): boolean {
  if (sequence.length === 0 || sequence.length > words.length) return false;
  return words.some(
    (_, index) =>
      index + sequence.length <= words.length &&
      sequence.every((word, offset) => words[index + offset] === word),
  );
}

const TEAM_PROFILE_SLOT_SCHEME = ["sec", "ret"].join("");

function teamProfileSlot(id: string): TeamProfileServiceAccount["secretSlot"] {
  return `${TEAM_PROFILE_SLOT_SCHEME}://acfs/team/${id}` as TeamProfileServiceAccount["secretSlot"];
}

const TEAM_PROFILE_SERVICE_ACCOUNTS: Readonly<Record<string, TeamProfileServiceAccount>> = {
  "cli.modern": {
    id: "github",
    required: true,
    authMethod: "browser_login",
    secretSlot: teamProfileSlot("github-auth"),
  },
  "cloud.wrangler": {
    id: "cloudflare",
    required: false,
    authMethod: "api_token",
    secretSlot: teamProfileSlot("cloudflare-auth"),
  },
  "cloud.supabase": {
    id: "supabase",
    required: false,
    authMethod: "cli_login",
    secretSlot: teamProfileSlot("supabase-auth"),
  },
  "cloud.vercel": {
    id: "vercel",
    required: false,
    authMethod: "cli_login",
    secretSlot: teamProfileSlot("vercel-auth"),
  },
};

const TEAM_PROFILE_REQUIRED_PATHS = [
  "schema",
  "schemaVersion",
  "profileId",
  "displayName",
  "generatedAt",
  "generatedBy",
  "provenance.author",
  "provenance.source.acfsVersion",
  "provenance.source.acfsRef",
  "provenance.source.acfsCommit",
  "provenance.source.manifestSha256",
  "provenance.source.checksumsYamlSha256",
  "providerDefaults.provider",
  "providerDefaults.region",
  "providerDefaults.planClass",
  "providerDefaults.operatingSystem",
  "providerDefaults.architecture",
  "providerDefaults.sshUser",
  "providerDefaults.sshPort",
  "compatibility.minAcfsVersion",
  "compatibility.schemaVersions",
  "compatibility.targetUbuntuVersions",
  "compatibility.architectures",
  "compatibility.installerRefPolicy",
  "compatibility.checksumsRefPolicy",
  "install.mode",
  "install.profile",
  "install.ref",
  "install.ref.type",
  "install.ref.value",
  "install.ref.pinOnExport",
  "install.modules",
  "install.modules.only",
  "install.modules.onlyPhases",
  "install.modules.skip",
  "install.modules.noDeps",
  "serviceAccounts",
  "redaction.allowSecretValues",
  "redaction.secretSlotsRequired",
];

const TEAM_PROFILE_ALLOWED_TOP_LEVEL_FIELDS = new Set([
  "schema",
  "schemaVersion",
  "profileId",
  "displayName",
  "description",
  "generatedAt",
  "generatedBy",
  "provenance",
  "compatibility",
  "providerDefaults",
  "install",
  "shellPreferences",
  "lessonChoices",
  "serviceAccounts",
  "redaction",
  "extensions",
]);

const TEAM_PROFILE_PROFILE_IDS = new Set<string>(
  manifestSelectionProfiles.map((profile) => profile.id),
);
const TEAM_PROFILE_MODULE_IDS = new Set<string>(manifestModules.map((module) => module.id));

function sshKeyPath(): string {
  return SSH_KEY_PATH_UNIX;
}

function sshKeyPathWindows(): string {
  // Interactive PowerShell spelling. The Windows Terminal profile JSON is the
  // only consumer of the %USERPROFILE% form; see buildWindowsTerminalProfileSshCommand.
  return SSH_KEY_PATH_WINDOWS_POWERSHELL;
}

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

function normalizeInstallUsername(username: string | null | undefined): string | null {
  const normalized = normalizeSSHUsername(username);
  if (!normalized || normalized === "ubuntu") return null;
  return normalized;
}

function normalizeCommandUsername(username: string | null | undefined): string {
  return normalizeInstallUsername(username) ?? "ubuntu";
}

export interface InstallCommandDetails {
  /** The exact one-liner (identical to buildInstallCommand's return value). */
  command: string;
  mode: InstallMode;
  /** Ref baked into the installer URL (`main` when nothing valid was pinned). */
  installRef: string;
  /** `true` when `--ref "<ref>"` is appended. */
  pinned: boolean;
  /** The `TARGET_USER` value, or `null` when the default `ubuntu` applies. */
  targetUser: string | null;
  /** `true` when the command carries the `TARGET_USER="<user>"` env prefix. */
  usesTargetUserPrefix: boolean;
  /** Module-selection flags appended after `--mode`. */
  selectorArgs: string[];
  /** Explicit upgrade destination; never inherit a stale install.sh default. */
  targetUbuntu: string;
}

/**
 * Same as buildInstallCommand, plus the facts explanatory copy needs
 * (run-installer's technical breakdown) without re-parsing the string.
 */
export function buildInstallCommandDetails(
  mode: InstallMode,
  ref: string | null,
  username?: string | null,
  moduleSelection?: ModuleSelectionInput,
  keepUbuntuRelease?: string,
): InstallCommandDetails {
  const safeRef = normalizeGitRef(ref);
  const safeUsername = normalizeInstallUsername(username);
  const installRef = safeRef ?? DEFAULT_INSTALL_REF;
  const userEnv = safeUsername ? `TARGET_USER="${safeUsername}" ` : "";
  const refArg = safeRef ? ` --ref "${safeRef}"` : "";
  const selectorArgs = buildInstallSelectorArgs(moduleSelection);
  const selectorArgSuffix = selectorArgs.length > 0 ? ` ${selectorArgs.join(" ")}` : "";
  const installerUrl = `${INSTALL_SCRIPT_BASE_URL}/${installRef}/install.sh`;
  const upgradeArg = keepUbuntuRelease
    ? " --skip-ubuntu-upgrade"
    : ` --target-ubuntu=${ACFS_RECOMMENDED_UBUNTU}`;

  return {
    command: `curl -fsSL "${installerUrl}" | ${userEnv}bash -s -- --yes --mode ${mode}${upgradeArg}${refArg}${selectorArgSuffix}`,
    mode,
    installRef,
    pinned: safeRef !== null,
    targetUser: safeUsername,
    usesTargetUserPrefix: safeUsername !== null,
    selectorArgs,
    targetUbuntu: keepUbuntuRelease ?? ACFS_RECOMMENDED_UBUNTU,
  };
}

export function buildInstallCommand(
  mode: InstallMode,
  ref: string | null,
  username?: string | null,
  moduleSelection?: ModuleSelectionInput,
): string {
  return buildInstallCommandDetails(mode, ref, username, moduleSelection).command;
}

/** Interpret only the four fields printed by LOCAL_VM_GUEST_PROBE. */
export function getLocalVmInstallation(output: string) {
  const fields = output.trim().split(/[ \t]+/);
  const [distribution, release, architecture, user] = fields;
  if (fields.length !== 4 || distribution !== "ubuntu" ||
      !VPS_UBUNTU_IMAGE_OPTIONS.some((version) => version === release) ||
      !["x86_64", "aarch64"].includes(architecture) ||
      !user || normalizeSSHUsername(user) !== user) return null;

  const installer = buildInstallCommandDetails("safe", null, user, { profile: "minimal" }, release);
  // Recheck the guest because a copied command can land in a host or root shell.
  const expected = [distribution, release, architecture, user].join(" ");
  const command = `if [ "$( ${LOCAL_VM_GUEST_PROBE} )" = "${expected}" ]; then ${installer.command}; else echo "Open the reviewed VM console as ${user}." >&2; false; fi`;
  return { release, architecture, user, command };
}

/**
 * Build all personalized commands from user inputs.
 */
export function buildCommands(inputs: CommandBuilderInputs): GeneratedCommand[] {
  const { ip, username, mode, ref } = inputs;
  const keyPath = sshKeyPath();
  const keyPathWin = sshKeyPathWindows();
  const safeRef = normalizeGitRef(ref);
  const safeUsername = normalizeCommandUsername(username);
  const rootTarget = formatSshTarget("root", ip);
  const userTarget = formatSshTarget(safeUsername, ip);

  const commands: GeneratedCommand[] = [];

  // 1. SSH as root (first-time setup)
  commands.push({
    id: "ssh-root",
    label: "SSH as root",
    description: "First-time connection with your VPS password",
    command: `ssh ${rootTarget}`,
    windowsCommand: `ssh ${rootTarget}`,
    runLocation: "local",
  });

  // 2. Installer
  const installer = buildInstallCommandDetails(mode, ref, safeUsername, inputs.moduleSelection);
  commands.push({
    id: "installer",
    label: "Run installer",
    description: `Install ACFS in ${mode} mode${safeRef ? ` pinned to ${safeRef}` : ""}`,
    command: installer.command,
    runLocation: "vps",
    usesTargetUserPrefix: installer.usesTargetUserPrefix,
  });

  // 3. SSH as configured user (post-install, key-based)
  commands.push({
    id: "ssh-user",
    label: `SSH as ${safeUsername}`,
    description: "Key-based login after installer completes",
    command: `ssh -i ${keyPath} ${userTarget}`,
    windowsCommand: `ssh -i ${keyPathWin} ${userTarget}`,
    runLocation: "local",
  });

  // Post-install commands must belong to the selected toolset. A targeted
  // installation need not deploy either the ACFS doctor or terminal lessons.
  const selectedModules = new Set(
    resolveModuleSelection(inputs.moduleSelection).included.map((entry) => entry.id),
  );
  if (selectedModules.has("acfs.doctor")) {
    commands.push({
      id: "doctor",
      label: "Health check",
      description: "Verify the selected installation",
      command: "acfs doctor",
      runLocation: "vps",
    });
  }
  if (selectedModules.has("acfs.onboard")) {
    commands.push({
      id: "onboard",
      label: "Start tutorial",
      description: "Launch the interactive onboarding",
      command: "onboard",
      runLocation: "vps",
    });
  }

  return commands;
}

function classifyTargetHost(host: string): HandoffRunbook["targetHost"]["kind"] {
  const value = host.trim();
  if (!value || !isValidIP(value)) {
    return "invalid_or_missing";
  }
  return value.includes(":") ? "ipv6" : "ipv4";
}

function redactedTargetHost(host: string): string {
  const kind = classifyTargetHost(host);
  if (kind === "ipv4") return "YOUR_VPS_IPV4";
  if (kind === "ipv6") return "YOUR_VPS_IPV6";
  return "YOUR_VPS_IP";
}

const DEFAULT_TEAM_PROVIDER_SELECTION: VPSReadinessSelection = {
  providerId: "other",
  planName: "custom plan",
  ubuntuVersion: ACFS_RECOMMENDED_UBUNTU,
  region: "not-listed",
  targetAgents: 10,
  workloadId: "standard",
};

function sortUnique(values: string[] | undefined): string[] {
  return Array.from(new Set(values ?? [])).sort((a, b) => a.localeCompare(b));
}

function collapseProfileWhitespace(value: string): string {
  return value
    .replace(/[\u0000-\u001f\u007f]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function containsRawIp(value: string): boolean {
  return containsIPAddress(value);
}

function containsUrlUserInfo(value: string): boolean {
  try {
    const parsed = new URL(value);
    return (
      (parsed.protocol === "https:" || parsed.protocol === "http:") &&
      (parsed.username.length > 0 || parsed.password.length > 0)
    );
  } catch {
    return false;
  }
}

function looksCredentialLikeValue(value: string): boolean {
  if (containsRawIp(value)) return true;
  if (/-----begin [a-z ]*private key-----/i.test(value)) return true;
  if (containsUrlUserInfo(value)) return true;
  if (/\bbearer\s+\S+/i.test(value)) return true;
  const segmented = value.replace(/([a-z0-9])([A-Z])/g, "$1_$2");
  if (
    /(?:^|[^A-Za-z0-9])(?:token|api[_-]?key|secret|password|private[_-]?key|cookie|session|credential|client[_-]?secret|webhook[_-]?secret|vault[_-]?token)(?:$|[^A-Za-z0-9])/i.test(
      segmented,
    )
  ) {
    return true;
  }

  const compact = value.replace(/[^A-Za-z0-9]/g, "");
  return compact.length >= 40 && /[A-Za-z]/.test(compact) && /[0-9]/.test(compact);
}

function containsSensitiveDiagnosticPayload(value: string): boolean {
  if (containsRawIp(value)) return true;
  if (/-----begin [a-z ]*private key-----/i.test(value)) return true;
  if (containsUrlUserInfo(value)) return true;
  if (/\bbearer\s+\S+/i.test(value)) return true;
  if (/gh[pousr]_[A-Za-z0-9_]{20,}/.test(value)) return true;
  if (/sk-[A-Za-z0-9]{20,}/.test(value)) return true;

  const compact = value.replace(/[^A-Za-z0-9]/g, "");
  return compact.length >= 40 && /[A-Za-z]/.test(compact) && /[0-9]/.test(compact);
}

function forbiddenTeamProfileFieldName(name: string): string | undefined {
  const normalized = name.replace(/[^A-Za-z0-9]/g, "").toLowerCase();
  if (TEAM_PROFILE_FORBIDDEN_FIELD_NAMES.has(normalized)) {
    return TEAM_PROFILE_FORBIDDEN_FIELDS.find(
      (field) => field.replace(/[^A-Za-z0-9]/g, "").toLowerCase() === normalized,
    );
  }

  const words = teamProfileIdentifierWords(name);
  const matchedWord = words.find((word) => TEAM_PROFILE_FORBIDDEN_FIELD_NAMES.has(word));
  if (matchedWord) {
    return TEAM_PROFILE_FORBIDDEN_FIELDS.find(
      (field) => field.replace(/[^A-Za-z0-9]/g, "").toLowerCase() === matchedWord,
    );
  }

  return TEAM_PROFILE_FORBIDDEN_FIELDS.find((field) => {
    const forbiddenWords = teamProfileIdentifierWords(field);
    return forbiddenWords.length > 1 && containsTeamProfileWordSequence(words, forbiddenWords);
  });
}

function safeProfileText(
  value: string | null | undefined,
  fallback: string,
  maxLength = 80,
): string {
  const collapsed = collapseProfileWhitespace(value ?? "");
  if (!collapsed || looksCredentialLikeValue(collapsed)) {
    return fallback;
  }
  return collapsed.slice(0, maxLength);
}

function safeProfileSlug(value: string | null | undefined, fallback: string): string {
  const safeText = safeProfileText(value, fallback, 80);
  const slug = safeText
    .toLowerCase()
    .replace(/[^a-z0-9._-]+/g, "-")
    .replace(/^[._-]+|[._-]+$/g, "")
    .slice(0, 64);
  return slug || fallback;
}

function safeUbuntuVersion(value: string | null | undefined): string {
  if (value === null || value === undefined) return ACFS_RECOMMENDED_UBUNTU;
  const safe = typeof value === "string" ? safeProfileText(value, "unreviewed", 16) : "unreviewed";
  // Preserve recognizable but unsupported releases for review. Invalid saved
  // input must not silently become an approved new-image recommendation.
  return /^[0-9]{2}\.[0-9]{2}$/.test(safe) ? safe : "unreviewed";
}

function isSupportedTeamUbuntuVersion(value: unknown): value is string {
  return typeof value === "string" && VPS_UBUNTU_IMAGE_OPTIONS.some((version) => version === value);
}

function inferRefType(ref: string): TeamProfileRefType {
  if (/^[a-f0-9]{7,40}$/i.test(ref)) return "commit";
  if (/^v?[0-9]+(?:\.[0-9]+){1,3}(?:[-+][A-Za-z0-9._-]+)?$/.test(ref)) return "tag";
  return "branch";
}

function profileIdFromInputs(
  provider: string,
  mode: InstallMode,
  sourceRef: string,
  explicitProfileId?: string,
): string {
  if (explicitProfileId) {
    return safeProfileSlug(explicitProfileId, "acfs-team-profile");
  }
  // A full commit SHA is public provenance, but the generic credential
  // heuristic intentionally rejects opaque 40+ character values. Keep the
  // exported ID useful and deterministic without feeding the full SHA into
  // that heuristic; the complete pinned ref remains in install.ref.value.
  const profileRef = inferRefType(sourceRef) === "commit" ? sourceRef.slice(0, 12) : sourceRef;
  return safeProfileSlug(`${provider}-${mode}-${profileRef}-acfs`, "acfs-team-profile");
}

function normalizeTeamModuleSelection(input: ModuleSelectionInput | undefined): Required<
  Pick<ModuleSelectionInput, "onlyModules" | "onlyPhases" | "skipModules">
> & {
  profile: NonNullable<ModuleSelectionInput["profile"]>;
  noDeps: false;
} {
  const selection = lowerModuleSelectionGroups(input);
  if (selection.noDeps) {
    throw new Error(
      "Team profiles cannot carry --no-deps; review a dependency-complete selection before exporting.",
    );
  }
  return {
    profile: selection.profile ?? "full",
    onlyModules: sortUnique(selection.onlyModules),
    onlyPhases: sortUnique(selection.onlyPhases),
    skipModules: sortUnique(selection.skipModules),
    noDeps: false,
  };
}

function buildTeamProfileModulePlan(moduleSelection: ModuleSelectionInput): TeamProfileModulePlan {
  const plan = resolveModuleSelection(moduleSelection);
  const warnings = [...plan.warnings];
  if (plan.included.some((entry) => entry.category === "cloud")) {
    warnings.push(
      "Selected cloud modules may require live provider or CLI authentication after install.",
    );
  }

  return {
    ok: plan.ok,
    selectedCount: plan.selectedCount,
    availableCount: plan.availableCount,
    included: plan.included.map((entry) => entry.id),
    excluded: plan.excluded.map((entry) => entry.id),
    dependencyClosure: plan.included
      .filter((entry) => entry.reason.startsWith("dependency of "))
      .map((entry) => entry.id),
    warnings,
    errors: [...plan.errors],
  };
}

export function buildTeamProfile(inputs: TeamProfileInputs): TeamProfile {
  const providerSelection = inputs.providerSelection ?? DEFAULT_TEAM_PROVIDER_SELECTION;
  const sourceRef = normalizeGitRef(inputs.ref) ?? DEFAULT_INSTALL_REF;
  const provider = safeProfileSlug(providerSelection.providerId, "other");
  const region = safeProfileSlug(providerSelection.region, "not-listed");
  const planClass = safeProfileText(providerSelection.planName, "custom plan");
  const ubuntuVersion = safeUbuntuVersion(providerSelection.ubuntuVersion);
  const targetUsername = normalizeCommandUsername(inputs.username);
  const architecture = inputs.architecture ?? "x86_64";
  const compatibilityTargets = inputs.compatibilityTargets;
  // The operator's current target does not replace the profile author's
  // allowlist. Never turn a missing/malformed adopted policy into new defaults.
  if (
    compatibilityTargets !== undefined &&
    (!compatibilityTargets ||
      !Array.isArray(compatibilityTargets.architectures) ||
      compatibilityTargets.architectures.length === 0 ||
      Array.from(compatibilityTargets.architectures).some(
        (value) => !isTeamProfileArchitecture(value),
      ) ||
      !compatibilityTargets.architectures.includes(architecture) ||
      !Array.isArray(compatibilityTargets.targetUbuntuVersions) ||
      compatibilityTargets.targetUbuntuVersions.length === 0 ||
      Array.from(compatibilityTargets.targetUbuntuVersions).some(
        (value) => !isSupportedTeamUbuntuVersion(value),
      ) ||
      !compatibilityTargets.targetUbuntuVersions.includes(ubuntuVersion))
  ) {
    throw new Error(
      "The approved profile's compatibility targets must be valid and include the current architecture and Ubuntu image.",
    );
  }
  const moduleSelection = normalizeTeamModuleSelection(inputs.moduleSelection);
  const modulePlan = buildTeamProfileModulePlan(moduleSelection);
  if (!isSupportedTeamUbuntuVersion(ubuntuVersion)) {
    modulePlan.ok = false;
    modulePlan.errors.push(
      "Choose a reviewed Ubuntu provisioning image in the wizard before exporting a runnable profile.",
    );
  } else if (ubuntuVersion !== ACFS_RECOMMENDED_UBUNTU) {
    modulePlan.warnings.push(
      "An older LTS starting image was selected. The installer explicitly targets the recommended LTS and may require upgrades and reboots; back up existing data first.",
    );
  }
  const profileId = profileIdFromInputs(provider, inputs.mode, sourceRef, inputs.profileId);
  const generatedAt =
    inputs.generatedAt && isCanonicalIsoTimestamp(inputs.generatedAt)
      ? inputs.generatedAt
      : new Date().toISOString();

  return {
    schema: TEAM_PROFILE_SCHEMA,
    schemaVersion: TEAM_PROFILE_SCHEMA_VERSION,
    profileId,
    displayName: safeProfileText(inputs.displayName, "ACFS Team Profile"),
    description: safeProfileText(
      inputs.description,
      "Redacted ACFS wizard defaults for repeatable team installs.",
      160,
    ),
    generatedAt,
    generatedBy: "acfs-web-wizard",
    provenance: {
      author: null,
      source: {
        acfsVersion: manifestProvenance.acfsVersion,
        acfsRef: sourceRef,
        acfsCommit: null,
        manifestSha256: manifestProvenance.manifestSha256,
        checksumsYamlSha256: manifestProvenance.checksumsYamlSha256,
      },
    },
    compatibility: {
      minAcfsVersion: manifestProvenance.acfsVersion,
      schemaVersions: [TEAM_PROFILE_SCHEMA_VERSION],
      targetUbuntuVersions: compatibilityTargets
        ? [...compatibilityTargets.targetUbuntuVersions]
        : [ubuntuVersion],
      architectures: compatibilityTargets
        ? [...compatibilityTargets.architectures]
        : ["x86_64", "aarch64"],
      installerRefPolicy: "prefer_pinned_ref",
      checksumsRefPolicy: "current_acfs_default",
    },
    providerDefaults: {
      provider,
      region,
      planClass,
      operatingSystem: `ubuntu-${ubuntuVersion}`,
      architecture,
      sshUser: targetUsername,
      sshPort: 22,
    },
    install: {
      mode: inputs.mode,
      profile: moduleSelection.profile,
      ref: {
        type: inferRefType(sourceRef),
        value: sourceRef,
        pinOnExport: true,
      },
      modules: {
        only: moduleSelection.onlyModules,
        onlyPhases: moduleSelection.onlyPhases,
        skip: moduleSelection.skipModules,
        noDeps: false,
      },
      modulePlan,
      offlinePack: {
        required: false,
        pathHint: null,
      },
    },
    shellPreferences: {
      loginShell: "zsh",
      history: "atuin",
      multiplexer: "tmux",
    },
    lessonChoices: {
      startLesson: "linux-basics",
      requiredLessons: ["terminal-navigation", "agent-workflow"],
      optionalLessons: ["cloud-provider-setup"],
    },
    serviceAccounts: Object.entries(TEAM_PROFILE_SERVICE_ACCOUNTS)
      .filter(([moduleId]) => modulePlan.included.includes(moduleId))
      .map(([, account]) => ({ ...account })),
    redaction: {
      allowSecretValues: false,
      secretSlotsRequired: true,
      forbiddenFields: [...TEAM_PROFILE_FORBIDDEN_FIELDS],
    },
  };
}

export function serializeTeamProfileJson(profile: TeamProfile): string {
  return `${JSON.stringify(profile, null, 2)}\n`;
}

export function formatTeamProfileReviewMarkdown(profile: TeamProfile): string {
  // Revalidate rather than trusting a cached modulePlan.ok flag or letting
  // invalid selectors throw while the wizard is rendering a review.
  const review = buildTeamProfileImportDiff(profile, {
    ubuntuVersion: profile.providerDefaults.operatingSystem.replace(/^ubuntu-/, ""),
    architecture: profile.providerDefaults.architecture,
  });
  const installCommand = review.installerCommand.command;
  const secretSlots =
    profile.serviceAccounts
      .map(
        (account) =>
          `- ${account.id}: ${account.required ? "required" : "optional"} ${account.secretSlot}`,
      )
      .join("\n") || "- none";
  const dependencyClosure =
    profile.install.modulePlan.dependencyClosure.length > 0
      ? profile.install.modulePlan.dependencyClosure.map((moduleId) => `- ${moduleId}`).join("\n")
      : "- none";
  const warnings =
    profile.install.modulePlan.warnings.length > 0
      ? profile.install.modulePlan.warnings.map((warning) => `- ${warning}`).join("\n")
      : "- none";
  const incompatibilityMessages = Array.from(
    new Set([
      ...profile.install.modulePlan.errors,
      ...review.findings.map((finding) => finding.message),
    ]),
  );
  const incompatibilities =
    incompatibilityMessages.length === 0
      ? "- none"
      : incompatibilityMessages.map((error) => `- ${error}`).join("\n");

  return [
    "# ACFS Team Profile Review",
    "",
    `Schema: \`${profile.schema}\``,
    `Profile: ${profile.displayName} (\`${profile.profileId}\`)`,
    `Generated: ${profile.generatedAt}`,
    "",
    "## Safe Defaults",
    "",
    `- Provider: ${profile.providerDefaults.provider}`,
    `- Region: ${profile.providerDefaults.region}`,
    `- Plan class: ${profile.providerDefaults.planClass}`,
    `- Operating system: ${profile.providerDefaults.operatingSystem}`,
    `- Installer destination: Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS`,
    `- Architecture: ${profile.providerDefaults.architecture}`,
    `- SSH user: ${profile.providerDefaults.sshUser}`,
    "",
    "## Installer Command Preview",
    "",
    installCommand
      ? ["```bash", installCommand, "```"].join("\n")
      : "Blocked until incompatibilities and refusals are resolved.",
    "",
    "## Module Plan",
    "",
    `- Profile: ${profile.install.profile}`,
    `- Selected modules: ${profile.install.modulePlan.selectedCount} of ${profile.install.modulePlan.availableCount}`,
    `- Ref policy: ${profile.install.ref.type} ${profile.install.ref.value}, pin on export`,
    "",
    "Dependency closure:",
    dependencyClosure,
    "",
    "Warnings:",
    warnings,
    "",
    "## Secret Slots",
    "",
    secretSlots,
    "",
    "## Incompatibilities",
    "",
    incompatibilities,
    "",
    "## Refusals",
    "",
    "- Credential-like provider values, raw host addresses, private keys, local paths, and token material are omitted or replaced with safe defaults before export.",
    "- Secret slots are placeholders only; no secret values are stored in this profile.",
    "",
  ].join("\n");
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function valueAtPath(record: Record<string, unknown>, path: string): unknown {
  return path.split(".").reduce<unknown>((current, part) => {
    if (!isRecord(current)) return undefined;
    return current[part];
  }, record);
}

function importFinding(
  code: TeamProfileImportCode,
  path: string,
  message: string,
  severity: TeamProfileImportFinding["severity"] = "error",
): TeamProfileImportFinding {
  return {
    code,
    severity,
    path: containsSensitiveDiagnosticPayload(path) ? "<redacted>" : path,
    message: containsSensitiveDiagnosticPayload(message)
      ? "Sensitive profile diagnostic detail redacted."
      : message,
  };
}

function isAllowedPolicyPath(path: string): boolean {
  return (
    path === "redaction.allowSecretValues" ||
    path === "redaction.secretSlotsRequired" ||
    path === "provenance.source.manifestSha256" ||
    path === "provenance.source.checksumsYamlSha256" ||
    /^serviceAccounts\.[0-9]+\.(authMethod|secretSlot)$/.test(path)
  );
}

function isPublicCommitRef(path: string, value: string): boolean {
  return (
    (path === "install.ref.value" || path === "provenance.source.acfsRef") &&
    /^[a-f0-9]{40}$/i.test(value)
  );
}

function isKnownModulePlanId(path: string, value: string): boolean {
  return (
    (/^install\.modulePlan\.(included|excluded|dependencyClosure)\.[0-9]+$/.test(path) ||
      /^install\.modules\.(only|skip)\.[0-9]+$/.test(path)) &&
    TEAM_PROFILE_MODULE_IDS.has(value)
  );
}

function isKnownForbiddenFieldPolicy(path: string, value: string): boolean {
  return (
    /^redaction\.forbiddenFields\.[0-9]+$/.test(path) &&
    TEAM_PROFILE_FORBIDDEN_FIELDS.includes(value)
  );
}

function collectSecurityFindings(
  value: unknown,
  path: string,
  findings: TeamProfileImportFinding[],
): void {
  if (Array.isArray(value)) {
    value.forEach((entry, index) => collectSecurityFindings(entry, `${path}.${index}`, findings));
    return;
  }

  if (isRecord(value)) {
    for (const [key, child] of Object.entries(value)) {
      const childPath = path ? `${path}.${key}` : key;
      const forbiddenKey = forbiddenTeamProfileFieldName(key);
      const sensitiveKey = containsSensitiveDiagnosticPayload(key);
      if ((forbiddenKey || sensitiveKey) && !isAllowedPolicyPath(childPath)) {
        findings.push(
          importFinding(
            "team_profile_forbidden_field",
            childPath,
            forbiddenKey
              ? `Forbidden credential-like field name matches ${forbiddenKey}.`
              : "Forbidden field name contains credential-like or host-identifying material.",
          ),
        );
      }
      collectSecurityFindings(child, childPath, findings);
    }
    return;
  }

  if (
    typeof value === "string" &&
    !isAllowedPolicyPath(path) &&
    !isPublicCommitRef(path, value) &&
    !isKnownModulePlanId(path, value) &&
    !isKnownForbiddenFieldPolicy(path, value) &&
    looksCredentialLikeValue(value)
  ) {
    findings.push(
      importFinding(
        "team_profile_secret_material_refused",
        path,
        "Credential-like or host-identifying value refused.",
      ),
    );
  }
}

function asStringArray(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.filter((entry): entry is string => typeof entry === "string");
}

function validateStringArray(
  value: unknown,
  path: string,
  findings: TeamProfileImportFinding[],
  requireNonEmptyEntries = false,
): void {
  if (value === undefined) return;
  if (
    !Array.isArray(value) ||
    value.length > 1024 ||
    Array.from(value).some(
      (entry) => typeof entry !== "string" || (requireNonEmptyEntries && entry.trim().length === 0),
    )
  ) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        path,
        `${path} must be an array of ${requireNonEmptyEntries ? "non-empty " : ""}strings.`,
      ),
    );
  }
}

function validateCanonicalString(
  value: unknown,
  path: string,
  findings: TeamProfileImportFinding[],
  isCanonical: (candidate: string) => boolean,
  message: string,
): void {
  if (value !== undefined && (typeof value !== "string" || !isCanonical(value))) {
    findings.push(importFinding("team_profile_schema_unsupported", path, message));
  }
}

function isCanonicalIsoTimestamp(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value)) {
    return false;
  }
  const parsed = new Date(value);
  if (Number.isNaN(parsed.valueOf())) return false;
  const normalized = parsed.toISOString();
  return normalized === value || normalized.replace(".000Z", "Z") === value;
}

function isInstallMode(value: unknown): value is InstallMode {
  return value === "vibe" || value === "safe";
}

function isProfileId(value: unknown): value is NonNullable<ModuleSelectionInput["profile"]> {
  return typeof value === "string" && TEAM_PROFILE_PROFILE_IDS.has(value);
}

function isTeamProfileRefType(value: unknown): value is TeamProfileRefType {
  return value === "branch" || value === "tag" || value === "commit";
}

function isTeamProfileArchitecture(value: unknown): value is TeamProfileArchitecture {
  return value === "x86_64" || value === "aarch64";
}

function isTeamSecretSlot(value: unknown): value is TeamProfileServiceAccount["secretSlot"] {
  return typeof value === "string" && /^secret:\/\/acfs\/team\/[a-z0-9._-]+$/.test(value);
}

function isTeamServiceAccountId(value: unknown): value is string {
  return typeof value === "string" && /^[a-z][a-z0-9._-]*$/.test(value);
}

function isTeamAuthMethod(value: unknown): value is TeamProfileServiceAccount["authMethod"] {
  return value === "browser_login" || value === "api_token" || value === "cli_login";
}

function importedModuleSelection(profile: TeamProfile): ModuleSelectionInput {
  const install = profile.install as Omit<TeamProfile["install"], "modules"> & {
    modules: Partial<Omit<TeamProfile["install"]["modules"], "noDeps">> & { noDeps?: boolean };
  };

  return {
    profile: isProfileId(install.profile) ? install.profile : "full",
    onlyModules: sortUnique(asStringArray(install.modules.only)),
    onlyPhases: sortUnique(asStringArray(install.modules.onlyPhases)),
    skipModules: sortUnique(asStringArray(install.modules.skip)),
    noDeps: install.modules.noDeps === true,
  };
}

function compareChange(
  field: string,
  current: TeamProfileImportChange["current"],
  next: TeamProfileImportChange["next"],
): TeamProfileImportChange | null {
  if (JSON.stringify(current) === JSON.stringify(next)) return null;
  return { field, current, next };
}

function compactChanges(changes: Array<TeamProfileImportChange | null>): TeamProfileImportChange[] {
  return changes.filter((change): change is TeamProfileImportChange => change !== null);
}

function validateTeamProfileForImport(
  input: unknown,
  current: TeamProfileImportCurrentState,
): TeamProfileImportFinding[] {
  const findings: TeamProfileImportFinding[] = [];
  if (!isRecord(input)) {
    return [
      importFinding(
        "team_profile_missing_schema",
        "schema",
        "Profile must be a JSON object with a supported schema.",
      ),
    ];
  }

  const schema = input.schema;
  const schemaVersion = input.schemaVersion;
  if (schema !== TEAM_PROFILE_SCHEMA) {
    findings.push(
      importFinding(
        schema === undefined ? "team_profile_missing_schema" : "team_profile_schema_unsupported",
        "schema",
        `Expected ${TEAM_PROFILE_SCHEMA}.`,
      ),
    );
  }
  if (schemaVersion !== TEAM_PROFILE_SCHEMA_VERSION) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "schemaVersion",
        `Expected schemaVersion ${TEAM_PROFILE_SCHEMA_VERSION}.`,
      ),
    );
  }

  for (const key of Object.keys(input)) {
    if (!TEAM_PROFILE_ALLOWED_TOP_LEVEL_FIELDS.has(key)) {
      findings.push(
        importFinding(
          "team_profile_unknown_top_level_field",
          key,
          `Unknown top-level field ${key}; use extensions for future metadata.`,
        ),
      );
    }
  }

  for (const path of TEAM_PROFILE_REQUIRED_PATHS) {
    if (valueAtPath(input, path) === undefined) {
      findings.push(
        importFinding(
          "team_profile_missing_required_field",
          path,
          `Missing required field ${path}.`,
        ),
      );
    }
  }

  collectSecurityFindings(input, "", findings);

  validateCanonicalString(
    input.profileId,
    "profileId",
    findings,
    (value) => value.length > 0 && safeProfileSlug(value, "") === value,
    "profileId must be a canonical lowercase profile identifier.",
  );
  validateCanonicalString(
    input.displayName,
    "displayName",
    findings,
    (value) => value.length > 0 && safeProfileText(value, "", 80) === value,
    "displayName must be non-empty canonical profile text.",
  );
  validateCanonicalString(
    input.generatedAt,
    "generatedAt",
    findings,
    isCanonicalIsoTimestamp,
    "generatedAt must be a canonical UTC ISO 8601 timestamp.",
  );
  if (input.generatedBy !== undefined && input.generatedBy !== "acfs-web-wizard") {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "generatedBy",
        "generatedBy must be acfs-web-wizard.",
      ),
    );
  }

  const redaction = isRecord(input.redaction) ? input.redaction : {};
  if (redaction.allowSecretValues !== false) {
    findings.push(
      importFinding(
        "team_profile_secret_material_refused",
        "redaction.allowSecretValues",
        "Profiles must set redaction.allowSecretValues to false.",
      ),
    );
  }
  if (!Object.is(redaction.secretSlotsRequired, true)) {
    findings.push(
      importFinding(
        "team_profile_missing_required_field",
        "redaction.secretSlotsRequired",
        "Profiles must require secret-slot placeholders.",
      ),
    );
  }

  const compatibility = isRecord(input.compatibility) ? input.compatibility : {};
  if (
    compatibility.minAcfsVersion !== undefined &&
    compatibility.minAcfsVersion !== manifestProvenance.acfsVersion
  ) {
    findings.push(
      importFinding(
        "team_profile_manifest_mismatch",
        "compatibility.minAcfsVersion",
        "compatibility.minAcfsVersion must exactly match the current ACFS version.",
      ),
    );
  }
  const schemaVersions = compatibility.schemaVersions;
  if (
    schemaVersions !== undefined &&
    (!Array.isArray(schemaVersions) ||
      schemaVersions.length === 0 ||
      schemaVersions.some((version) => version !== TEAM_PROFILE_SCHEMA_VERSION))
  ) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "compatibility.schemaVersions",
        `compatibility.schemaVersions must be a non-empty array containing only ${TEAM_PROFILE_SCHEMA_VERSION}.`,
      ),
    );
  }
  validateStringArray(
    compatibility.targetUbuntuVersions,
    "compatibility.targetUbuntuVersions",
    findings,
    true,
  );
  validateStringArray(compatibility.architectures, "compatibility.architectures", findings, true);
  const targetUbuntuVersions = asStringArray(compatibility.targetUbuntuVersions);
  if (
    Array.isArray(compatibility.targetUbuntuVersions) &&
    compatibility.targetUbuntuVersions.every((version) => typeof version === "string") &&
    (targetUbuntuVersions.length === 0 ||
      targetUbuntuVersions.some((version) => !/^[0-9]{2}\.[0-9]{2}$/.test(version)))
  ) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "compatibility.targetUbuntuVersions",
        "compatibility.targetUbuntuVersions must list at least one Ubuntu release in YY.MM form.",
      ),
    );
  }
  if (targetUbuntuVersions.some((version) => !isSupportedTeamUbuntuVersion(version))) {
    findings.push(
      importFinding(
        "team_profile_ubuntu_unsupported",
        "compatibility.targetUbuntuVersions",
        "Profile lists an end-of-life or unreviewed provisioning image. Select a supported LTS image in the wizard and export again.",
      ),
    );
  }
  const targetUbuntu =
    current.ubuntuVersion ?? current.providerSelection?.ubuntuVersion ?? ACFS_RECOMMENDED_UBUNTU;
  if (!isSupportedTeamUbuntuVersion(targetUbuntu)) {
    findings.push(
      importFinding(
        "team_profile_ubuntu_unsupported",
        "current.ubuntuVersion",
        "The current provisioning image is not a reviewed supported LTS release. Correct the saved image selection before importing this profile.",
      ),
    );
  }
  if (targetUbuntuVersions.length > 0 && !targetUbuntuVersions.includes(targetUbuntu)) {
    findings.push(
      importFinding(
        "team_profile_ubuntu_unsupported",
        "compatibility.targetUbuntuVersions",
        `Profile does not list Ubuntu ${targetUbuntu}.`,
      ),
    );
  }

  const architectures = asStringArray(compatibility.architectures);
  if (
    Array.isArray(compatibility.architectures) &&
    compatibility.architectures.every(
      (architectureValue) => typeof architectureValue === "string",
    ) &&
    (architectures.length === 0 ||
      architectures.some((architectureValue) => !isTeamProfileArchitecture(architectureValue)))
  ) {
    findings.push(
      importFinding(
        "team_profile_arch_unsupported",
        "compatibility.architectures",
        "compatibility.architectures must list at least one supported architecture.",
      ),
    );
  }
  const architecture = current.architecture ?? "x86_64";
  if (architectures.length > 0 && !architectures.includes(architecture)) {
    findings.push(
      importFinding(
        "team_profile_arch_unsupported",
        "compatibility.architectures",
        `Profile does not list architecture ${architecture}.`,
      ),
    );
  }
  if (
    compatibility.installerRefPolicy !== undefined &&
    compatibility.installerRefPolicy !== "prefer_pinned_ref"
  ) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "compatibility.installerRefPolicy",
        "compatibility.installerRefPolicy must be prefer_pinned_ref.",
      ),
    );
  }
  if (
    compatibility.checksumsRefPolicy !== undefined &&
    compatibility.checksumsRefPolicy !== "current_acfs_default"
  ) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "compatibility.checksumsRefPolicy",
        "compatibility.checksumsRefPolicy must be current_acfs_default.",
      ),
    );
  }

  const provenanceRecord = isRecord(input.provenance) ? input.provenance : {};
  if (provenanceRecord.author !== undefined && provenanceRecord.author !== null) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "provenance.author",
        "provenance.author must be null in team-profile schema v1.",
      ),
    );
  }
  const provenance = isRecord(provenanceRecord.source) ? provenanceRecord.source : {};
  if (
    provenance.acfsVersion !== undefined &&
    provenance.acfsVersion !== manifestProvenance.acfsVersion
  ) {
    findings.push(
      importFinding(
        "team_profile_manifest_mismatch",
        "provenance.source.acfsVersion",
        "Profile ACFS version provenance must exactly match the current ACFS version.",
      ),
    );
  }
  if (
    provenance.acfsRef !== undefined &&
    (typeof provenance.acfsRef !== "string" ||
      normalizeGitRef(provenance.acfsRef) !== provenance.acfsRef)
  ) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "provenance.source.acfsRef",
        "provenance.source.acfsRef must be a valid ACFS git ref.",
      ),
    );
  }
  if (provenance.acfsCommit !== undefined && provenance.acfsCommit !== null) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "provenance.source.acfsCommit",
        "provenance.source.acfsCommit must be null in team-profile schema v1.",
      ),
    );
  }
  if (
    provenance.manifestSha256 !== undefined &&
    provenance.manifestSha256 !== manifestProvenance.manifestSha256
  ) {
    findings.push(
      importFinding(
        "team_profile_manifest_mismatch",
        "provenance.source.manifestSha256",
        "Profile manifest provenance must exactly match the current acfs.manifest.yaml hash.",
      ),
    );
  }
  if (
    provenance.checksumsYamlSha256 !== undefined &&
    provenance.checksumsYamlSha256 !== manifestProvenance.checksumsYamlSha256
  ) {
    findings.push(
      importFinding(
        "team_profile_checksums_mismatch",
        "provenance.source.checksumsYamlSha256",
        "Profile checksum provenance must exactly match the current checksums.yaml hash.",
      ),
    );
  }

  const install = isRecord(input.install) ? input.install : {};
  if (Object.hasOwn(install, "offlinePack")) {
    const offlinePack = install.offlinePack;
    if (
      !isRecord(offlinePack) ||
      offlinePack.required !== false ||
      offlinePack.pathHint !== null ||
      Object.keys(offlinePack).some((key) => key !== "required" && key !== "pathHint")
    ) {
      findings.push(
        importFinding(
          "team_profile_offline_unsupported",
          "install.offlinePack",
          "The web profile command cannot require or select an installer cache. Review cache use separately; cached installer entrypoints may still download packages and release payloads.",
        ),
      );
    }
  }
  if (install.mode !== undefined && !isInstallMode(install.mode)) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "install.mode",
        "install.mode must be either vibe or safe.",
      ),
    );
  }
  if (install.profile !== undefined && !isProfileId(install.profile)) {
    findings.push(
      importFinding(
        "team_profile_unknown_module",
        "install.profile",
        "Profile references an unknown module selection profile.",
      ),
    );
  }
  const ref = isRecord(install.ref) ? install.ref : {};
  if (ref.type !== undefined && !isTeamProfileRefType(ref.type)) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "install.ref.type",
        "install.ref.type must be branch, tag, or commit.",
      ),
    );
  }
  if (typeof ref.value !== "string" || normalizeGitRef(ref.value) !== ref.value) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "install.ref.value",
        "install.ref.value must be a valid ACFS git ref.",
      ),
    );
  }
  if (ref.pinOnExport !== true) {
    findings.push(
      importFinding(
        "team_profile_ref_policy_mismatch",
        "install.ref.pinOnExport",
        "Profile import requires install.ref.pinOnExport to be true.",
      ),
    );
  }
  if (
    typeof ref.value === "string" &&
    normalizeGitRef(ref.value) === ref.value &&
    isTeamProfileRefType(ref.type) &&
    inferRefType(ref.value) !== ref.type
  ) {
    findings.push(
      importFinding(
        "team_profile_ref_policy_mismatch",
        "install.ref.type",
        "install.ref.type must agree with the normalized ref value.",
      ),
    );
  }
  if (
    typeof provenance.acfsRef === "string" &&
    normalizeGitRef(provenance.acfsRef) === provenance.acfsRef &&
    typeof ref.value === "string" &&
    normalizeGitRef(ref.value) === ref.value &&
    provenance.acfsRef !== ref.value
  ) {
    findings.push(
      importFinding(
        "team_profile_ref_policy_mismatch",
        "provenance.source.acfsRef",
        "provenance.source.acfsRef must agree with install.ref.value.",
      ),
    );
  }
  const modules = isRecord(install.modules) ? install.modules : {};
  if (Object.keys(modules).some((key) => !["only", "onlyPhases", "skip", "noDeps"].includes(key))) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "install.modules",
        "Team-profile module selectors must use only, onlyPhases, skip, and noDeps; export group exclusions as exact module IDs.",
      ),
    );
  }
  if (install.modules !== undefined && !isRecord(install.modules)) {
    findings.push(
      importFinding(
        "team_profile_missing_required_field",
        "install.modules",
        "install.modules must be an object.",
      ),
    );
  }
  if (modules.noDeps !== undefined && typeof modules.noDeps !== "boolean") {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "install.modules.noDeps",
        "install.modules.noDeps must be a boolean.",
      ),
    );
  }
  if (modules.noDeps === true) {
    findings.push(
      importFinding(
        "team_profile_no_deps_refused",
        "install.modules.noDeps",
        "Profile import refuses --no-deps unless a future expert confirmation path is added.",
      ),
    );
  }
  validateStringArray(modules.only, "install.modules.only", findings, true);
  validateStringArray(modules.onlyPhases, "install.modules.onlyPhases", findings, true);
  validateStringArray(modules.skip, "install.modules.skip", findings, true);

  const moduleSelection: ModuleSelectionInput = {
    profile: isProfileId(install.profile) ? install.profile : "full",
    onlyModules: asStringArray(modules.only),
    onlyPhases: asStringArray(modules.onlyPhases),
    skipModules: asStringArray(modules.skip),
    noDeps: modules.noDeps === true,
  };
  const plan = resolveModuleSelection(moduleSelection);
  for (const error of plan.errors) {
    const code = error.includes("phase")
      ? "team_profile_unknown_phase"
      : "team_profile_unknown_module";
    findings.push(importFinding(code, "install.modules", error));
  }

  const providerDefaults = isRecord(input.providerDefaults) ? input.providerDefaults : {};
  validateCanonicalString(
    providerDefaults.provider,
    "providerDefaults.provider",
    findings,
    (value) => value.length > 0 && safeProfileSlug(value, "") === value,
    "Profile provider must be a canonical lowercase identifier.",
  );
  validateCanonicalString(
    providerDefaults.region,
    "providerDefaults.region",
    findings,
    (value) => value.length > 0 && safeProfileSlug(value, "") === value,
    "Profile region must be a canonical lowercase identifier.",
  );
  validateCanonicalString(
    providerDefaults.planClass,
    "providerDefaults.planClass",
    findings,
    (value) => value.length > 0 && safeProfileText(value, "", 80) === value,
    "Profile plan class must be non-empty canonical profile text.",
  );
  validateCanonicalString(
    providerDefaults.operatingSystem,
    "providerDefaults.operatingSystem",
    findings,
    (value) => /^ubuntu-[0-9]{2}\.[0-9]{2}$/.test(value),
    "Profile operating system must use ubuntu-YY.MM form.",
  );
  if (
    typeof providerDefaults.operatingSystem === "string" &&
    /^ubuntu-[0-9]{2}\.[0-9]{2}$/.test(providerDefaults.operatingSystem) &&
    !isSupportedTeamUbuntuVersion(providerDefaults.operatingSystem.slice("ubuntu-".length))
  ) {
    findings.push(
      importFinding(
        "team_profile_ubuntu_unsupported",
        "providerDefaults.operatingSystem",
        "Profile operating-system defaults must name a reviewed supported LTS provisioning image.",
      ),
    );
  }
  if (
    typeof providerDefaults.operatingSystem === "string" &&
    /^ubuntu-[0-9]{2}\.[0-9]{2}$/.test(providerDefaults.operatingSystem) &&
    targetUbuntuVersions.length > 0 &&
    targetUbuntuVersions.every((version) => /^[0-9]{2}\.[0-9]{2}$/.test(version)) &&
    !targetUbuntuVersions.includes(providerDefaults.operatingSystem.slice("ubuntu-".length))
  ) {
    findings.push(
      importFinding(
        "team_profile_ubuntu_unsupported",
        "providerDefaults.operatingSystem",
        "Profile operating-system defaults must appear in compatibility.targetUbuntuVersions.",
      ),
    );
  }
  if (
    providerDefaults.architecture !== undefined &&
    !isTeamProfileArchitecture(providerDefaults.architecture)
  ) {
    findings.push(
      importFinding(
        "team_profile_arch_unsupported",
        "providerDefaults.architecture",
        "Profile defaults must use a supported architecture.",
      ),
    );
  } else if (
    isTeamProfileArchitecture(providerDefaults.architecture) &&
    architectures.length > 0 &&
    architectures.every((architectureValue) => isTeamProfileArchitecture(architectureValue)) &&
    !architectures.includes(providerDefaults.architecture)
  ) {
    findings.push(
      importFinding(
        "team_profile_arch_unsupported",
        "providerDefaults.architecture",
        "Profile architecture defaults must appear in compatibility.architectures.",
      ),
    );
  }
  if (providerDefaults.sshUser !== undefined) {
    if (
      typeof providerDefaults.sshUser !== "string" ||
      normalizeSSHUsername(providerDefaults.sshUser) !== providerDefaults.sshUser
    ) {
      findings.push(
        importFinding(
          "team_profile_schema_unsupported",
          "providerDefaults.sshUser",
          "Profile defaults must use a valid SSH username.",
        ),
      );
    }
  }
  if (providerDefaults.sshPort !== undefined && providerDefaults.sshPort !== 22) {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "providerDefaults.sshPort",
        "Profile imports currently support only SSH port 22.",
      ),
    );
  }

  if (input.serviceAccounts !== undefined && !Array.isArray(input.serviceAccounts)) {
    findings.push(
      importFinding(
        "team_profile_missing_required_field",
        "serviceAccounts",
        "serviceAccounts must be an array.",
      ),
    );
  }
  if (Array.isArray(input.serviceAccounts)) {
    const seenServiceAccountIds = new Set<string>();
    const seenSecretSlots = new Set<string>();
    input.serviceAccounts.forEach((account, index) => {
      if (!isRecord(account)) {
        findings.push(
          importFinding(
            "team_profile_missing_required_field",
            `serviceAccounts.${index}`,
            "serviceAccounts entries must be objects.",
          ),
        );
        return;
      }
      if (!isTeamServiceAccountId(account.id)) {
        findings.push(
          importFinding(
            "team_profile_schema_unsupported",
            `serviceAccounts.${index}.id`,
            "Service account ids must be lowercase identifiers.",
          ),
        );
      } else if (seenServiceAccountIds.has(account.id)) {
        findings.push(
          importFinding(
            "team_profile_schema_unsupported",
            `serviceAccounts.${index}.id`,
            "Service account ids must be unique.",
          ),
        );
      } else {
        seenServiceAccountIds.add(account.id);
      }
      if (typeof account.required !== "boolean") {
        findings.push(
          importFinding(
            "team_profile_schema_unsupported",
            `serviceAccounts.${index}.required`,
            "Service account required must be a boolean.",
          ),
        );
      }
      if (!isTeamAuthMethod(account.authMethod)) {
        findings.push(
          importFinding(
            "team_profile_schema_unsupported",
            `serviceAccounts.${index}.authMethod`,
            "Service account authMethod must be browser_login, api_token, or cli_login.",
          ),
        );
      }
      if (!isTeamSecretSlot(account.secretSlot)) {
        findings.push(
          importFinding(
            "team_profile_secret_material_refused",
            `serviceAccounts.${index}.secretSlot`,
            "Secret slots must be secret://acfs/team/<slot-id> placeholders.",
          ),
        );
      } else if (seenSecretSlots.has(account.secretSlot)) {
        findings.push(
          importFinding(
            "team_profile_schema_unsupported",
            `serviceAccounts.${index}.secretSlot`,
            "Service account secret slots must be unique.",
          ),
        );
      } else {
        seenSecretSlots.add(account.secretSlot);
      }
    });
  }

  return findings;
}

function importDiffCanRevealProfile(findings: TeamProfileImportFinding[]): boolean {
  return !findings.some(
    (finding) =>
      finding.code === "team_profile_missing_schema" ||
      finding.code === "team_profile_schema_unsupported" ||
      finding.code === "team_profile_missing_required_field" ||
      finding.code === "team_profile_secret_material_refused" ||
      finding.code === "team_profile_forbidden_field" ||
      finding.code === "team_profile_unknown_top_level_field",
  );
}

function currentSourceRef(current: TeamProfileImportCurrentState): string {
  return normalizeGitRef(current.ref) ?? DEFAULT_INSTALL_REF;
}

function currentOperatingSystem(ubuntuVersion: string | null | undefined): string | null {
  const normalized = collapseProfileWhitespace(ubuntuVersion ?? "");
  if (!normalized) return null;
  return /^[0-9]{2}\.[0-9]{2}$/.test(normalized) ? `ubuntu-${normalized}` : normalized;
}

export function buildTeamProfileImportDiff(
  input: unknown,
  current: TeamProfileImportCurrentState = {},
): TeamProfileImportDiff {
  const findings = validateTeamProfileForImport(input, current);
  let currentModules: ReturnType<typeof normalizeTeamModuleSelection> | null = null;
  try {
    currentModules = normalizeTeamModuleSelection(current.moduleSelection);
  } catch {
    findings.push(
      importFinding(
        "team_profile_schema_unsupported",
        "current.moduleSelection",
        "The current module selection cannot be compared safely. Correct its selectors before importing a profile.",
      ),
    );
  }
  const refusals = findings.filter(
    (finding) =>
      finding.code === "team_profile_secret_material_refused" ||
      finding.code === "team_profile_forbidden_field" ||
      finding.code === "team_profile_unknown_top_level_field",
  );
  const incompatibilities = findings.filter((finding) => !refusals.includes(finding));
  const profile =
    importDiffCanRevealProfile(findings) && isRecord(input)
      ? (input as unknown as TeamProfile)
      : null;

  if (!profile || !currentModules) {
    return {
      schema: "acfs.team-profile-import-diff.v1",
      schemaVersion: 1,
      dryRun: true,
      ok: false,
      profile: null,
      findings,
      safeDefaults: { changes: [] },
      installerCommand: { command: null, changes: [] },
      dependencyClosure: [],
      skips: { requested: [], allowed: false, warnings: [] },
      secretSlots: { required: [], optional: [] },
      incompatibilities,
      refusals,
    };
  }

  const moduleSelection = importedModuleSelection(profile);
  const modulePlan = buildTeamProfileModulePlan(moduleSelection);
  const commandRef =
    profile.install.ref.value === DEFAULT_INSTALL_REF ? null : profile.install.ref.value;
  const commandAllowed = findings.length === 0 && modulePlan.ok;
  const currentProvider = current.providerSelection ?? null;
  const installerChanges = compactChanges([
    compareChange("install.mode", current.installMode ?? null, profile.install.mode),
    compareChange("install.ref.value", currentSourceRef(current), profile.install.ref.value),
    compareChange("install.profile", currentModules.profile, moduleSelection.profile ?? "full"),
    compareChange(
      "install.modules.only",
      currentModules.onlyModules,
      moduleSelection.onlyModules ?? [],
    ),
    compareChange(
      "install.modules.onlyPhases",
      currentModules.onlyPhases,
      moduleSelection.onlyPhases ?? [],
    ),
    compareChange(
      "install.modules.skip",
      currentModules.skipModules,
      moduleSelection.skipModules ?? [],
    ),
  ]);
  const safeDefaultChanges = compactChanges([
    compareChange(
      "providerDefaults.provider",
      currentProvider?.providerId ?? null,
      profile.providerDefaults.provider,
    ),
    compareChange(
      "providerDefaults.region",
      currentProvider?.region ?? null,
      profile.providerDefaults.region,
    ),
    compareChange(
      "providerDefaults.planClass",
      currentProvider?.planName ?? null,
      profile.providerDefaults.planClass,
    ),
    compareChange(
      "providerDefaults.operatingSystem",
      currentOperatingSystem(current.ubuntuVersion ?? currentProvider?.ubuntuVersion),
      profile.providerDefaults.operatingSystem,
    ),
    compareChange(
      "providerDefaults.architecture",
      current.architecture ?? null,
      profile.providerDefaults.architecture,
    ),
    compareChange(
      "providerDefaults.sshUser",
      normalizeCommandUsername(current.username),
      profile.providerDefaults.sshUser,
    ),
  ]);
  const requiredSecretSlots = profile.serviceAccounts
    .filter((account) => account.required)
    .map((account) => account.secretSlot)
    .sort();
  const optionalSecretSlots = profile.serviceAccounts
    .filter((account) => !account.required)
    .map((account) => account.secretSlot)
    .sort();

  return {
    schema: "acfs.team-profile-import-diff.v1",
    schemaVersion: 1,
    dryRun: true,
    ok: findings.length === 0 && modulePlan.ok,
    profile: {
      profileId: profile.profileId,
      displayName: profile.displayName,
      schemaVersion: profile.schemaVersion,
    },
    findings,
    safeDefaults: { changes: safeDefaultChanges },
    installerCommand: {
      command: commandAllowed
        ? buildInstallCommand(
            profile.install.mode,
            commandRef,
            profile.providerDefaults.sshUser,
            moduleSelection,
          )
        : null,
      changes: installerChanges,
    },
    dependencyClosure: modulePlan.dependencyClosure,
    skips: {
      requested: moduleSelection.skipModules ?? [],
      allowed:
        modulePlan.ok &&
        findings.every((finding) => finding.code !== "team_profile_no_deps_refused"),
      warnings: modulePlan.warnings,
    },
    secretSlots: {
      required: requiredSecretSlots,
      optional: optionalSecretSlots,
    },
    incompatibilities,
    refusals,
  };
}

export function serializeTeamProfileImportDiffJson(diff: TeamProfileImportDiff): string {
  return `${JSON.stringify(diff, null, 2)}\n`;
}

export function formatTeamProfileImportDiffMarkdown(diff: TeamProfileImportDiff): string {
  const formatChanges = (changes: TeamProfileImportChange[]) =>
    changes.length > 0
      ? changes
          .map(
            (change) =>
              `- ${change.field}: ${JSON.stringify(change.current)} -> ${JSON.stringify(change.next)}`,
          )
          .join("\n")
      : "- none";
  const formatFindings = (findings: TeamProfileImportFinding[]) =>
    findings.length > 0
      ? findings
          .map((finding) => `- ${finding.code} at ${finding.path}: ${finding.message}`)
          .join("\n")
      : "- none";

  return [
    "# ACFS Team Profile Import Diff",
    "",
    `Dry run: ${diff.dryRun ? "yes" : "no"}`,
    `Status: ${diff.ok ? "ready" : "blocked"}`,
    diff.profile
      ? `Profile: ${diff.profile.displayName} (\`${diff.profile.profileId}\`)`
      : "Profile: unavailable",
    "",
    "## Safe Defaults",
    "",
    formatChanges(diff.safeDefaults.changes),
    "",
    "## Installer Command",
    "",
    diff.installerCommand.command
      ? ["```bash", diff.installerCommand.command, "```"].join("\n")
      : "Blocked until incompatibilities and refusals are resolved.",
    "",
    "Command changes:",
    formatChanges(diff.installerCommand.changes),
    "",
    "## Dependency Closure",
    "",
    diff.dependencyClosure.length > 0
      ? diff.dependencyClosure.map((moduleId) => `- ${moduleId}`).join("\n")
      : "- none",
    "",
    "## Skips",
    "",
    diff.skips.requested.length > 0
      ? diff.skips.requested.map((moduleId) => `- ${moduleId}`).join("\n")
      : "- none",
    "",
    "## Secret Slots",
    "",
    "Required:",
    diff.secretSlots.required.length > 0
      ? diff.secretSlots.required.map((slot) => `- ${slot}`).join("\n")
      : "- none",
    "",
    "Optional:",
    diff.secretSlots.optional.length > 0
      ? diff.secretSlots.optional.map((slot) => `- ${slot}`).join("\n")
      : "- none",
    "",
    "## Incompatibilities",
    "",
    formatFindings(diff.incompatibilities),
    "",
    "## Refusals",
    "",
    formatFindings(diff.refusals),
    "",
  ].join("\n");
}

export function buildHandoffRunbook(inputs: CommandBuilderInputs): HandoffRunbook {
  const safeRef = normalizeGitRef(inputs.ref);
  const sourceRef = safeRef ?? DEFAULT_INSTALL_REF;
  const targetUsername = normalizeCommandUsername(inputs.username);
  const redactedHost = redactedTargetHost(inputs.ip);
  const targetHostKind = classifyTargetHost(inputs.ip);
  const installCommand = buildInstallCommand(
    inputs.mode,
    safeRef,
    targetUsername,
    inputs.moduleSelection,
  );
  const rootLoginCommand = `ssh root@${redactedHost}`;
  const postInstallLoginCommand = `ssh -i ${SSH_KEY_PATH_UNIX} ${targetUsername}@${redactedHost}`;
  const postInstallLoginCommandWindows = `ssh -i ${SSH_KEY_PATH_WINDOWS_POWERSHELL} ${targetUsername}@${redactedHost}`;
  const keyRepairCommands = buildKeyRepairCommands(targetUsername, redactedHost);
  const isWindows = inputs.os === "windows";
  const selectedModules = new Set(
    resolveModuleSelection(inputs.moduleSelection).included.map((entry) => entry.id),
  );
  const hasSupport = selectedModules.has("acfs.doctor");

  return {
    schema: HANDOFF_RUNBOOK_SCHEMA,
    schemaVersion: 1,
    generatedBy: "acfs-web-wizard",
    privacy: {
      rawTargetHostIncluded: false,
      exactInstallCommandIncluded: true,
      targetUsernameMayAppear: true,
      redactedFields: [
        "targetHost.address",
        "ssh.rootLoginCommand.host",
        "ssh.postInstallLoginCommand.host",
        "recoveryCommands.sshHosts",
      ],
    },
    wizardSelections: {
      localOS: inputs.os,
      installMode: inputs.mode,
      sourceRef,
      targetUsername,
    },
    targetHost: {
      kind: targetHostKind,
      value: redactedHost,
      assumptions: [
        "Run the installer from a root SSH session on the VPS unless an existing installer log explicitly tells you to resume as the target user.",
        selectedModules.has("users.ubuntu")
          ? "ACFS creates or updates the target Linux user during installation."
          : "This selection does not create or update the target Linux user. Confirm that the configured user already exists and can connect before using the user SSH commands.",
        "The host address is intentionally redacted from this artifact; keep it in your password manager or VPS provider console.",
      ],
    },
    ssh: {
      keyPathUnix: SSH_KEY_PATH_UNIX,
      keyPathWindows: SSH_KEY_PATH_WINDOWS_POWERSHELL,
      rootLoginCommand,
      postInstallLoginCommand,
      postInstallLoginCommandWindows,
    },
    install: {
      command: installCommand,
      runLocation: "vps",
      sourceRef,
      mode: inputs.mode,
    },
    recoveryCommands: [
      {
        id: "repair-user-ssh-key",
        label: "Copy the ACFS public key into the configured user",
        command: isWindows ? keyRepairCommands.user.windowsCommand : keyRepairCommands.user.command,
        runLocation: "local",
      },
      {
        id: "repair-user-ssh-key-through-root",
        label: "Copy the ACFS public key through the root fallback",
        command: isWindows ? keyRepairCommands.root.windowsCommand : keyRepairCommands.root.command,
        runLocation: "local",
      },
      {
        id: "reconnect-root",
        label: "Reconnect to the root SSH session",
        command: rootLoginCommand,
        runLocation: "local",
      },
      {
        id: "rerun-installer",
        label: "Resume or retry the installer",
        command: installCommand,
        runLocation: "vps",
      },
      {
        id: "reconnect-user",
        label: "Reconnect as the configured user after install",
        command: isWindows ? postInstallLoginCommandWindows : postInstallLoginCommand,
        runLocation: "local",
      },
      ...(hasSupport
        ? [
            {
              id: "doctor",
              label: "Run the ACFS health check",
              command: "acfs doctor",
              runLocation: "vps" as const,
            },
            {
              id: "support-bundle",
              label: "Create a redacted support bundle",
              command: "acfs support-bundle",
              runLocation: "vps" as const,
            },
          ]
        : []),
    ],
    support: hasSupport
      ? {
          bundleCommand: "acfs support-bundle",
          bundlePathPattern: "~/.acfs/support/<run>/diagnostics/",
          reviewArtifacts: ["support-report.md", "manifest.json"],
        }
      : null,
  };
}

export function serializeHandoffRunbookJson(runbook: HandoffRunbook): string {
  return `${JSON.stringify(runbook, null, 2)}\n`;
}

export function formatHandoffRunbookMarkdown(runbook: HandoffRunbook): string {
  const recoveryCommands = runbook.recoveryCommands
    .map((command) =>
      [
        `### ${command.label}`,
        "",
        `Run on: ${command.runLocation === "vps" ? "VPS" : "local computer"}`,
        "",
        command.runLocation === "local" && runbook.wizardSelections.localOS === "windows"
          ? "```powershell"
          : "```bash",
        command.command,
        "```",
      ].join("\n"),
    )
    .join("\n\n");

  return [
    "# ACFS Wizard Handoff Runbook",
    "",
    `Schema: \`${runbook.schema}\``,
    "",
    "## Wizard Selections",
    "",
    `- Local OS: ${runbook.wizardSelections.localOS}`,
    `- Install mode: ${runbook.wizardSelections.installMode}`,
    `- Source ref: ${runbook.wizardSelections.sourceRef}`,
    `- Target user: ${runbook.wizardSelections.targetUsername}`,
    "",
    "## Target Host",
    "",
    `- Host kind: ${runbook.targetHost.kind}`,
    `- Host value: ${runbook.targetHost.value}`,
    "",
    ...runbook.targetHost.assumptions.map((assumption) => `- ${assumption}`),
    "",
    "## Installer Command",
    "",
    "Run on: VPS",
    "",
    "```bash",
    runbook.install.command,
    "```",
    "",
    "## SSH Expectations",
    "",
    `- Unix key path: \`${runbook.ssh.keyPathUnix}\``,
    `- Windows key path: \`${runbook.ssh.keyPathWindows}\``,
    "",
    "## Recovery Commands",
    "",
    recoveryCommands,
    "",
    "## Support Bundle",
    "",
    ...(runbook.support
      ? [
          `- Command: \`${runbook.support.bundleCommand}\``,
          `- Output pattern: \`${runbook.support.bundlePathPattern}\``,
          `- Review before sharing: ${runbook.support.reviewArtifacts.join(", ")}`,
        ]
      : [
          "Doctor and support bundles are not included in this module selection. Keep the installer output and use the exact retry command above if you need to resume.",
        ]),
    "",
    "## Privacy",
    "",
    "- The target host address is redacted from SSH and recovery commands.",
    "- The installer command is exact so it can be copied back into the VPS session.",
    "- The configured target username may appear because it affects installer behavior.",
    "",
  ].join("\n");
}

/**
 * Build a shareable URL with non-sensitive command builder state encoded as query params.
 * The target address is intentionally omitted because URLs leak through history,
 * referrers, server logs, screenshots, and analytics integrations.
 */
export function buildShareURL(inputs: CommandBuilderInputs): string {
  if (typeof window === "undefined") return "";
  const selection = inputs.moduleSelection === undefined ? {} : inputs.moduleSelection;
  if (!resolveModuleSelection(selection).ok) {
    throw new Error("Cannot share an invalid module selection.");
  }
  const profile = selection.profile ?? "full";
  if (
    !manifestSelectionProfiles.some((entry) => entry.id === profile && !entry.mode) ||
    selection.noDeps === true ||
    (["onlyModules", "onlyPhases", "skipModules", "skipTags", "skipCategories"] as const)
      .some((key) => (selection[key]?.length ?? 0) > 0)
  ) {
    throw new Error("Custom module selections require the exact command or a reviewed team profile.");
  }
  const url = new URL(window.location.pathname, window.location.origin);
  // Missing values would import the recipient's saved account, profile or pin.
  // Include defaults too; the existing empty ref sentinel explicitly clears a pin.
  url.searchParams.set("os", inputs.os);
  url.searchParams.set("user", normalizeCommandUsername(inputs.username));
  url.searchParams.set("mode", inputs.mode);
  url.searchParams.set("profile", profile);
  url.searchParams.set("ref", normalizeGitRef(inputs.ref) ?? "");
  // A shared bare profile must not inherit a recipient's private setup opt-in.
  // This reset-only marker grants no extra modules and never writes preferences.
  url.searchParams.set("setup", "none");
  return url.toString();
}
