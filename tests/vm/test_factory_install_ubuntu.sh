#!/usr/bin/env bash
# ============================================================
# ACFS Factory Ubuntu Installer E2E
#
# Authoritative system-level check for the beginner path on a real
# systemd-capable Ubuntu host:
#
#   root@fresh-ubuntu:~# curl .../install.sh | bash -s -- --yes --mode vibe
#
# This is intentionally not a Docker test. It expects SSH access to a freshly
# provisioned host and verifies user creation, SSH key merge, systemd user
# services, tool availability, warning-free doctor health, and idempotency.
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

SSH_TARGET="${ACFS_FACTORY_SSH_TARGET:-}"
SSH_KEY="${ACFS_FACTORY_SSH_KEY:-}"
SSH_PORT="${ACFS_FACTORY_SSH_PORT:-}"
REF="${ACFS_REF:-main}"
MODE="${ACFS_FACTORY_MODE:-vibe}"
TARGET_USERNAME="${ACFS_FACTORY_TARGET_USERNAME:-ubuntu}"
EXPECT_UBUNTU_VERSION="${ACFS_FACTORY_EXPECT_UBUNTU_VERSION:-24.04}"
EXPECT_FINAL_UBUNTU_VERSION="${ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION:-24.04}"
TARGET_UBUNTU_VERSION="${ACFS_FACTORY_TARGET_UBUNTU:-}"
EXPECT_NO_TARGET_USER="${ACFS_FACTORY_EXPECT_NO_TARGET_USER:-true}"
INSTALL_TIMEOUT_SECONDS="${ACFS_FACTORY_INSTALL_TIMEOUT_SECONDS:-14400}"
POST_REBOOT_TIMEOUT_SECONDS="${ACFS_FACTORY_POST_REBOOT_TIMEOUT_SECONDS:-14400}"
ALLOW_INSTALL_REBOOT="${ACFS_FACTORY_ALLOW_INSTALL_REBOOT:-false}"
PUBLIC_KEY_FILE="${ACFS_FACTORY_PUBLIC_KEY_FILE:-}"
PROVISIONING_PACKET="${ACFS_FACTORY_PROVISIONING_PACKET:-}"
INSTALL_URL="${ACFS_FACTORY_INSTALL_URL:-}"
ARTIFACTS_DIR="${ACFS_FACTORY_ARTIFACTS_DIR:-}"
TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
REF_EXPLICIT=$([[ -n "${ACFS_REF+x}" ]] && printf true || printf false)
MODE_EXPLICIT=$([[ -n "${ACFS_FACTORY_MODE+x}" ]] && printf true || printf false)
TARGET_USERNAME_EXPLICIT=$([[ -n "${ACFS_FACTORY_TARGET_USERNAME+x}" ]] && printf true || printf false)
EXPECT_UBUNTU_EXPLICIT=$([[ -n "${ACFS_FACTORY_EXPECT_UBUNTU_VERSION+x}" ]] && printf true || printf false)
EXPECT_FINAL_UBUNTU_EXPLICIT=$([[ -n "${ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION+x}" ]] && printf true || printf false)
TARGET_UBUNTU_EXPLICIT=$([[ -n "$TARGET_UBUNTU_VERSION" ]] && printf true || printf false)
PACKET_PROFILE=""
PACKET_ONLY_MODULES_CSV=""
PACKET_ONLY_PHASES_CSV=""
PACKET_SKIP_MODULES_CSV=""
PACKET_NO_DEPS=false
PROVISIONING_PACKET_VALIDATED=false

usage() {
    cat <<'EOF'
tests/vm/test_factory_install_ubuntu.sh - authoritative ACFS factory-host E2E

Usage:
  tests/vm/test_factory_install_ubuntu.sh --ssh-target root@HOST [options]

Required:
  --ssh-target <target>       Fresh Ubuntu host reachable by SSH, usually root@IP.

Options:
  --ssh-key <path>            Private key for SSH/scp.
  --ssh-port <port>           SSH port.
  --ref <ref>                 ACFS ref to install (default: ACFS_REF or main).
  --mode <mode>               Install mode: vibe or safe (default: vibe).
  --target-username <name>    Expected non-root ACFS user (default: ubuntu).
  --provisioning-packet <path> Provider provisioning packet JSON to validate and map.
  --packet <path>             Alias for --provisioning-packet.
  --expect-ubuntu <version>   Required initial VERSION_ID from /etc/os-release (default: 24.04).
  --target-ubuntu <version>   Pass --target-ubuntu=<version> to the installer (opt-in release
                              upgrade, as the wizard command does). A packet's install.command
                              supplies this when it requests a target. An upgrade reboots the
                              host, so it requires --allow-install-reboot.
  --expect-final-ubuntu <ver> Required final VERSION_ID after install/resume (default: the
                              --target-ubuntu release, else the initial version).
  --allow-existing-target-user Do not fail if the target user exists before install.
  --allow-install-reboot      Treat SSH disconnects during install as expected and reconnect.
  --public-key-file <path>    Public key to seed into root authorized_keys before install.
  --install-timeout <seconds> Timeout per installer run (default: 14400).
  --post-reboot-timeout <sec> Timeout for reboot/resume follow-up (default: 14400).
  --install-url <url>         Override install.sh URL. Defaults to GitHub raw URL for --ref.
  --artifacts-dir <path>      Local artifact directory.
  --help                      Show this help.

Environment equivalents:
  ACFS_FACTORY_SSH_TARGET
  ACFS_FACTORY_SSH_KEY
  ACFS_FACTORY_SSH_PORT
  ACFS_FACTORY_MODE
  ACFS_FACTORY_TARGET_USERNAME
  ACFS_FACTORY_PROVISIONING_PACKET
  ACFS_FACTORY_EXPECT_UBUNTU_VERSION
  ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION
  ACFS_FACTORY_TARGET_UBUNTU
  ACFS_FACTORY_EXPECT_NO_TARGET_USER
  ACFS_FACTORY_ALLOW_INSTALL_REBOOT
  ACFS_FACTORY_PUBLIC_KEY_FILE
  ACFS_FACTORY_INSTALL_TIMEOUT_SECONDS
  ACFS_FACTORY_POST_REBOOT_TIMEOUT_SECONDS
  ACFS_FACTORY_INSTALL_URL
  ACFS_FACTORY_ARTIFACTS_DIR

Notes:
  - This test is meant for a disposable, freshly provisioned VM/VPS.
  - By default it fails if the target user already exists before install.
  - It does not clean up the remote host; preserve it for failure forensics or
    destroy it using your provider tooling after reviewing artifacts.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --ssh-target)
            SSH_TARGET="${2:-}"
            shift 2
            ;;
        --ssh-key)
            SSH_KEY="${2:-}"
            shift 2
            ;;
        --ssh-port)
            SSH_PORT="${2:-}"
            shift 2
            ;;
        --ref)
            REF="${2:-}"
            REF_EXPLICIT=true
            shift 2
            ;;
        --mode)
            MODE="${2:-}"
            MODE_EXPLICIT=true
            shift 2
            ;;
        --target-username)
            TARGET_USERNAME="${2:-}"
            TARGET_USERNAME_EXPLICIT=true
            shift 2
            ;;
        --provisioning-packet|--packet)
            PROVISIONING_PACKET="${2:-}"
            shift 2
            ;;
        --expect-ubuntu)
            EXPECT_UBUNTU_VERSION="${2:-}"
            EXPECT_UBUNTU_EXPLICIT=true
            shift 2
            ;;
        --expect-final-ubuntu)
            EXPECT_FINAL_UBUNTU_VERSION="${2:-}"
            EXPECT_FINAL_UBUNTU_EXPLICIT=true
            shift 2
            ;;
        --target-ubuntu)
            TARGET_UBUNTU_VERSION="${2:-}"
            TARGET_UBUNTU_EXPLICIT=true
            shift 2
            ;;
        --allow-existing-target-user)
            EXPECT_NO_TARGET_USER=false
            shift
            ;;
        --allow-install-reboot)
            ALLOW_INSTALL_REBOOT=true
            shift
            ;;
        --public-key-file)
            PUBLIC_KEY_FILE="${2:-}"
            shift 2
            ;;
        --install-timeout)
            INSTALL_TIMEOUT_SECONDS="${2:-}"
            shift 2
            ;;
        --post-reboot-timeout)
            POST_REBOOT_TIMEOUT_SECONDS="${2:-}"
            shift 2
            ;;
        --install-url)
            INSTALL_URL="${2:-}"
            shift 2
            ;;
        --artifacts-dir)
            ARTIFACTS_DIR="${2:-}"
            shift 2
            ;;
        --help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

# An ordinary install keeps the host release; an opt-in --target-ubuntu run
# ends on the target. An explicit --expect-final-ubuntu always wins. Re-applied
# after a provisioning packet supplies the initial release and target.
apply_final_ubuntu_default() {
    if [[ "$EXPECT_FINAL_UBUNTU_EXPLICIT" != "true" ]]; then
        EXPECT_FINAL_UBUNTU_VERSION="${TARGET_UBUNTU_VERSION:-$EXPECT_UBUNTU_VERSION}"
    fi
}
apply_final_ubuntu_default

if [[ -n "$TARGET_UBUNTU_VERSION" && ! "$TARGET_UBUNTU_VERSION" =~ ^[0-9]{2}\.[0-9]{2}$ ]]; then
    echo "ERROR: --target-ubuntu must look like 26.04 (got: $TARGET_UBUNTU_VERSION)" >&2
    exit 1
fi

if [[ -z "$SSH_TARGET" ]]; then
    echo "ERROR: --ssh-target is required (for example: root@203.0.113.10)" >&2
    exit 1
fi

case "$MODE" in
    vibe|safe) ;;
    *)
        echo "ERROR: --mode must be vibe or safe (got: $MODE)" >&2
        exit 1
        ;;
esac

if [[ ${#TARGET_USERNAME} -gt 32 || ! "$TARGET_USERNAME" =~ ^[a-z_][a-z0-9._-]*$ || "$TARGET_USERNAME" == "root" ]]; then
    echo "ERROR: --target-username must be a valid non-root Linux username" >&2
    exit 1
fi

if [[ -z "$REF" ]]; then
    echo "ERROR: --ref cannot be empty" >&2
    exit 1
fi

if [[ ! "$INSTALL_TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] || [[ "$INSTALL_TIMEOUT_SECONDS" -lt 60 ]]; then
    echo "ERROR: --install-timeout must be an integer >= 60" >&2
    exit 1
fi

if [[ ! "$POST_REBOOT_TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] || [[ "$POST_REBOOT_TIMEOUT_SECONDS" -lt 60 ]]; then
    echo "ERROR: --post-reboot-timeout must be an integer >= 60" >&2
    exit 1
fi

if [[ -n "$PUBLIC_KEY_FILE" && ! -r "$PUBLIC_KEY_FILE" ]]; then
    echo "ERROR: --public-key-file is not readable: $PUBLIC_KEY_FILE" >&2
    exit 1
fi

if [[ -z "$ARTIFACTS_DIR" ]]; then
    ARTIFACTS_DIR="$REPO_ROOT/tests/artifacts/factory-install-${TIMESTAMP}"
fi
mkdir -p "$ARTIFACTS_DIR"

require_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "ERROR: required command not found: $1" >&2
        exit 1
    fi
}

require_cmd ssh
require_cmd scp
require_cmd date
require_cmd mkdir
require_cmd base64
require_cmd jq

ssh_args=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20)
scp_args=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20)
known_hosts_file="$ARTIFACTS_DIR/known_hosts"
touch "$known_hosts_file"
ssh_args+=(-o "UserKnownHostsFile=$known_hosts_file")
scp_args+=(-o "UserKnownHostsFile=$known_hosts_file")
if [[ -n "$SSH_KEY" ]]; then
    ssh_args+=(-i "$SSH_KEY")
    scp_args+=(-i "$SSH_KEY")
fi
if [[ -n "$SSH_PORT" ]]; then
    ssh_args+=(-p "$SSH_PORT")
    scp_args+=(-P "$SSH_PORT")
fi

public_key_b64=""
if [[ -n "$PUBLIC_KEY_FILE" ]]; then
    if base64 --help 2>&1 | grep -q -- '-w'; then
        public_key_b64="$(base64 -w0 "$PUBLIC_KEY_FILE")"
    else
        public_key_b64="$(base64 "$PUBLIC_KEY_FILE" | tr -d '\n')"
    fi
fi

redact_local_factory_artifacts() {
    local support_lib="$REPO_ROOT/scripts/lib/support.sh"

    if [[ ! -r "$support_lib" ]]; then
        echo "ERROR: support redaction library missing: $support_lib" >&2
        return 1
    fi

    (
        # shellcheck source=../../scripts/lib/support.sh
        source "$support_lib"
        REDACT=true
        REDACTION_COUNT=0
        VERBOSE=false
        redact_bundle "$ARTIFACTS_DIR"
    )
}

write_factory_sentinel_artifacts() {
    local status="$1"
    local failure_category="$2"
    local exit_code="$3"
    local error_msg="${4:-}"

    local manifest_file="$ARTIFACTS_DIR/factory-sentinel-manifest.json"
    local summary_file="$ARTIFACTS_DIR/factory-sentinel-summary.md"

    local packet_json="{}"
    local packet_projection_status="not_supplied"
    if [[ -n "$PROVISIONING_PACKET" ]]; then
        packet_projection_status="not_validated"
    fi
    if [[ "$PROVISIONING_PACKET_VALIDATED" == "true" && -f "$PROVISIONING_PACKET" ]]; then
        packet_projection_status="unavailable"
        if packet_json="$(jq -ce '{
                schema: .schema,
                schemaVersion: .schemaVersion,
                stage: .stage,
                provider: {id: .provider.id, name: .provider.name, automationLevel: .provider.automationLevel},
                region: {id: .region.id, label: .region.label, readinessStatus: .region.readinessStatus},
                osImage: {distribution: .osImage.distribution, version: .osImage.version, readinessStatus: .osImage.readinessStatus},
                access: {username: .access.username},
                install: {
                    mode: .install.mode,
                    sourceRef: .install.sourceRef,
                    moduleSelection: (.install.moduleSelection // null)
                }
            }' "$PROVISIONING_PACKET" 2>/dev/null)"; then
            packet_projection_status="captured"
        else
            packet_json="{}"
        fi
    fi

    local target_redacted sanitized_error_msg
    if [[ "$SSH_TARGET" == *@* ]]; then
        target_redacted="${SSH_TARGET%%@*}@<REDACTED:host>"
    else
        target_redacted="<REDACTED:host>"
    fi
    if [[ -n "$SSH_TARGET" && "$error_msg" == *"$SSH_TARGET"* ]]; then
        sanitized_error_msg="Factory host operation failed; target address redacted."
    else
        sanitized_error_msg="$error_msg"
    fi

    jq -n \
            --arg schema "acfs.factory-sentinel-manifest.v1" \
            --arg timestamp "$TIMESTAMP" \
            --arg status "$status" \
            --arg failure_category "$failure_category" \
            --argjson exit_code "$exit_code" \
            --arg error_msg "$sanitized_error_msg" \
            --arg ssh_target_redacted "$target_redacted" \
            --arg ref "$REF" \
            --arg mode "$MODE" \
            --arg expect_ubuntu "$EXPECT_UBUNTU_VERSION" \
            --arg expect_final_ubuntu "$EXPECT_FINAL_UBUNTU_VERSION" \
            --arg target_ubuntu "$TARGET_UBUNTU_VERSION" \
            --arg target_username "$TARGET_USERNAME" \
            --arg packet_projection_status "$packet_projection_status" \
            --argjson packet "$packet_json" \
            '{
                schema: $schema,
                timestamp: $timestamp,
                status: $status,
                failureCategory: $failure_category,
                exitCode: $exit_code,
                errorMessage: (if $error_msg != "" then $error_msg else null end),
                target: {
                    host: $ssh_target_redacted,
                    ref: $ref,
                    mode: $mode,
                    username: $target_username,
                    expectedInitialUbuntu: $expect_ubuntu,
                    expectedFinalUbuntu: $expect_final_ubuntu,
                    requestedTargetUbuntu: (if $target_ubuntu != "" then $target_ubuntu else null end)
                },
                provisioningPacketProjection: {
                    status: $packet_projection_status,
                    packet: (if $packet == {} then null else $packet end)
                },
                artifacts: [
                    "factory-e2e.log",
                    "factory-e2e.jsonl",
                    "install.log",
                    "idempotency.log",
                    "user-rerun.log",
                    "factory-sentinel-manifest.json",
                    "factory-sentinel-summary.md"
                ]
            }' > "$manifest_file"

    cat > "$summary_file" <<EOF
# ACFS Factory Host Sentinel Report

- **Status**: ${status}
- **Timestamp**: ${TIMESTAMP}
- **Failure Category**: ${failure_category}
- **Exit Code**: ${exit_code}
- **Ref**: ${REF}
- **Mode**: ${MODE}
- **Target Username**: ${TARGET_USERNAME}
- **Expected OS**: Ubuntu ${EXPECT_UBUNTU_VERSION} -> ${EXPECT_FINAL_UBUNTU_VERSION}
- **Requested --target-ubuntu**: ${TARGET_UBUNTU_VERSION:-none}

## Failure Diagnostics
$([[ -n "$sanitized_error_msg" ]] && echo "- **Error**: ${sanitized_error_msg}" || echo "None")

## Provisioning Packet
$([[ -n "$PROVISIONING_PACKET" ]] && echo "Packet supplied; projection status: ${packet_projection_status}" || echo "No packet supplied (direct factory run)")
EOF
}

validate_provisioning_packet() {
    if [[ -z "$PROVISIONING_PACKET" ]]; then
        return 0
    fi
    if [[ ! -f "$PROVISIONING_PACKET" ]]; then
        echo "ERROR: provisioning packet file not found: $PROVISIONING_PACKET" >&2
        write_factory_sentinel_artifacts "failed" "provider_setup" 2 "provisioning packet file not found"
        redact_local_factory_artifacts
        exit 2
    fi

    local validator="$REPO_ROOT/scripts/lib/provisioning_packet.sh"
    if [[ ! -r "$validator" ]]; then
        echo "ERROR: provisioning packet validator not found: $validator" >&2
        write_factory_sentinel_artifacts "failed" "provider_setup" 2 "provisioning packet validator unavailable"
        redact_local_factory_artifacts
        exit 2
    fi

    local val_out
    if ! val_out="$(bash "$validator" --file "$PROVISIONING_PACKET" --json 2>&1)"; then
        echo "ERROR: provisioning packet failed validation: $val_out" >&2
        write_factory_sentinel_artifacts "failed" "provider_setup" 2 "provisioning packet failed validation: $val_out"
        redact_local_factory_artifacts
        exit 2
    fi
    PROVISIONING_PACKET_VALIDATED=true

    if [[ -n "$INSTALL_URL" ]]; then
        echo "ERROR: --install-url cannot be combined with a provisioning packet" >&2
        write_factory_sentinel_artifacts "failed" "provider_setup" 2 "install URL override conflicts with provisioning packet source intent"
        redact_local_factory_artifacts
        exit 2
    fi

    local packet_init_os packet_ref packet_mode packet_username packet_location
    local packet_command packet_target=""
    packet_init_os="$(jq -er '.osImage.version' "$PROVISIONING_PACKET")"
    packet_ref="$(jq -er '.install.sourceRef' "$PROVISIONING_PACKET")"
    packet_mode="$(jq -er '.install.mode' "$PROVISIONING_PACKET")"
    packet_username="$(jq -er '.access.username' "$PROVISIONING_PACKET")"
    packet_location="$(jq -er '.install.commandRunLocation' "$PROVISIONING_PACKET")"
    packet_command="$(jq -er '.install.command' "$PROVISIONING_PACKET")"

    # The wizard's command opts into an upgrade with --target-ubuntu=VER; replay
    # that request rather than silently installing on the image's release.
    if [[ "$packet_command" == *--target-ubuntu* ]]; then
        if [[ "$packet_command" =~ (^|[[:space:]])--target-ubuntu(=|[[:space:]]+)([0-9]{2}\.[0-9]{2})([[:space:]]|$) ]]; then
            packet_target="${BASH_REMATCH[3]}"
        else
            echo "ERROR: provisioning packet install.command has an unparseable --target-ubuntu" >&2
            write_factory_sentinel_artifacts "failed" "provider_setup" 2 "packet install.command has an unparseable --target-ubuntu"
            redact_local_factory_artifacts
            exit 2
        fi
    fi

    if [[ "$packet_location" != "vps-root-shell" ]]; then
        echo "ERROR: factory SSH execution requires install.commandRunLocation=vps-root-shell" >&2
        write_factory_sentinel_artifacts "failed" "provider_setup" 2 "packet install location is not compatible with the SSH factory runner"
        redact_local_factory_artifacts
        exit 2
    fi

    if [[ "$REF_EXPLICIT" == "true" && "$REF" != "$packet_ref" ]] \
        || [[ "$MODE_EXPLICIT" == "true" && "$MODE" != "$packet_mode" ]] \
        || [[ "$TARGET_USERNAME_EXPLICIT" == "true" && "$TARGET_USERNAME" != "$packet_username" ]] \
        || [[ "$EXPECT_UBUNTU_EXPLICIT" == "true" && "$EXPECT_UBUNTU_VERSION" != "$packet_init_os" ]] \
        || [[ "$TARGET_UBUNTU_EXPLICIT" == "true" && "$TARGET_UBUNTU_VERSION" != "$packet_target" ]]; then
        echo "ERROR: explicit factory arguments conflict with the provisioning packet" >&2
        write_factory_sentinel_artifacts "failed" "provider_setup" 2 "explicit factory arguments conflict with provisioning packet intent"
        redact_local_factory_artifacts
        exit 2
    fi

    REF="$packet_ref"
    MODE="$packet_mode"
    TARGET_USERNAME="$packet_username"
    EXPECT_UBUNTU_VERSION="$packet_init_os"
    TARGET_UBUNTU_VERSION="$packet_target"
    apply_final_ubuntu_default
    PACKET_PROFILE="$(jq -r '.install.moduleSelection.profile // empty' "$PROVISIONING_PACKET")"
    PACKET_ONLY_MODULES_CSV="$(jq -r '(.install.moduleSelection.onlyModules // []) | join(",")' "$PROVISIONING_PACKET")"
    PACKET_ONLY_PHASES_CSV="$(jq -r '(.install.moduleSelection.onlyPhases // []) | join(",")' "$PROVISIONING_PACKET")"
    PACKET_SKIP_MODULES_CSV="$(jq -r '(.install.moduleSelection.skipModules // []) | join(",")' "$PROVISIONING_PACKET")"
    PACKET_NO_DEPS="$(jq -r '.install.moduleSelection.noDeps // false' "$PROVISIONING_PACKET")"
}

validate_provisioning_packet

# A release upgrade reboots the host mid-install; without reconnect handling the
# run would be reported as an installer failure instead of being followed.
if [[ -n "$TARGET_UBUNTU_VERSION" && "$TARGET_UBUNTU_VERSION" != "$EXPECT_UBUNTU_VERSION" \
    && "$ALLOW_INSTALL_REBOOT" != "true" ]]; then
    echo "ERROR: --target-ubuntu $TARGET_UBUNTU_VERSION upgrades from $EXPECT_UBUNTU_VERSION and reboots the host; pass --allow-install-reboot" >&2
    write_factory_sentinel_artifacts "failed" "provider_setup" 2 "release upgrade requested without --allow-install-reboot"
    redact_local_factory_artifacts
    exit 2
fi

if [[ -z "$INSTALL_URL" ]]; then
    INSTALL_URL="https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/${REF}/install.sh?acfs_factory_e2e=${TIMESTAMP}"
fi

remote_dir="/var/log/acfs/factory-e2e-${TIMESTAMP}"
remote_runner="${remote_dir}/remote-runner.sh"
local_runner="${ARTIFACTS_DIR}/remote-runner.sh"

echo "[factory-e2e] Target: $SSH_TARGET" >&2
echo "[factory-e2e] Ref: $REF" >&2
echo "[factory-e2e] Mode: $MODE" >&2
echo "[factory-e2e] Expected initial Ubuntu: $EXPECT_UBUNTU_VERSION" >&2
echo "[factory-e2e] Expected final Ubuntu: $EXPECT_FINAL_UBUNTU_VERSION" >&2
echo "[factory-e2e] Requested --target-ubuntu: ${TARGET_UBUNTU_VERSION:-none}" >&2
echo "[factory-e2e] Allow install reboot: $ALLOW_INSTALL_REBOOT" >&2
echo "[factory-e2e] Artifacts: $ARTIFACTS_DIR" >&2

# shellcheck disable=SC2029  # remote_dir is intentionally generated locally.
if ! ssh "${ssh_args[@]}" "$SSH_TARGET" "mkdir -p '$remote_dir' && chmod 700 '$remote_dir'" 2>/dev/null; then
    echo "ERROR: failed initial SSH connection to $SSH_TARGET" >&2
    write_factory_sentinel_artifacts "failed" "ssh" 1 "failed initial SSH connection to $SSH_TARGET"
    redact_local_factory_artifacts
    exit 1
fi

cat > "$local_runner" <<'REMOTE_RUNNER'
#!/usr/bin/env bash
set -euo pipefail

: "${ACFS_FACTORY_REMOTE_DIR:?}"
: "${ACFS_FACTORY_INSTALL_URL:?}"
: "${ACFS_FACTORY_REF:?}"
: "${ACFS_FACTORY_MODE:?}"
: "${ACFS_FACTORY_TARGET_USERNAME:?}"
: "${ACFS_FACTORY_EXPECT_UBUNTU_VERSION:?}"
: "${ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION:?}"
: "${ACFS_FACTORY_EXPECT_NO_TARGET_USER:?}"
: "${ACFS_FACTORY_INSTALL_TIMEOUT_SECONDS:?}"
: "${ACFS_FACTORY_POST_REBOOT_TIMEOUT_SECONDS:?}"
: "${ACFS_FACTORY_RUN_MODE:?}"
: "${ACFS_FACTORY_PROFILE:=}"
: "${ACFS_FACTORY_ONLY_MODULES_CSV:=}"
: "${ACFS_FACTORY_ONLY_PHASES_CSV:=}"
: "${ACFS_FACTORY_SKIP_MODULES_CSV:=}"
: "${ACFS_FACTORY_NO_DEPS:=false}"
: "${ACFS_FACTORY_TARGET_UBUNTU:=}"

REMOTE_LOG="${ACFS_FACTORY_REMOTE_DIR}/factory-e2e.log"
REMOTE_JSONL="${ACFS_FACTORY_REMOTE_DIR}/factory-e2e.jsonl"
INSTALL_LOG="${ACFS_FACTORY_REMOTE_DIR}/install.log"
IDEMPOTENCY_LOG="${ACFS_FACTORY_REMOTE_DIR}/idempotency.log"
USER_RERUN_LOG="${ACFS_FACTORY_REMOTE_DIR}/user-rerun.log"

mkdir -p "$ACFS_FACTORY_REMOTE_DIR"
exec > >(tee -a "$REMOTE_LOG") 2>&1

json_escape() {
    local value="${1-}"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//$'\n'/\\n}"
    value="${value//$'\r'/\\r}"
    printf '%s' "$value"
}

log_event() {
    local phase="$1"
    local status="$2"
    local message="${3-}"
    printf '{"ts":"%s","phase":"%s","status":"%s","message":"%s"}\n' \
        "$(date -Iseconds)" \
        "$(json_escape "$phase")" \
        "$(json_escape "$status")" \
        "$(json_escape "$message")" >> "$REMOTE_JSONL"
    printf '[%s] %s: %s\n' "$status" "$phase" "$message"
}

fail() {
    log_event "$1" "fail" "${2-}"
    exit 1
}

pass() {
    log_event "$1" "ok" "${2-}"
}

FACTORY_REDACTED_ARTIFACT_DIR=""

run_step() {
    local phase="$1"
    shift
    log_event "$phase" "start" "$*"
    if "$@"; then
        pass "$phase" "$*"
    else
        local rc=$?
        fail "$phase" "exit $rc: $*"
    fi
}

run_target_step() {
    local phase="$1"
    local script="$2"
    local target_home=""
    local target_path=""

    target_home="$(getent passwd "$ACFS_FACTORY_TARGET_USERNAME" | cut -d: -f6)"
    [[ -n "$target_home" ]] || fail "$phase" "unable to resolve target-user home"
    target_path="$target_home/.local/bin:$target_home/.acfs/bin:$target_home/.cargo/bin:$target_home/.bun/bin:$target_home/.atuin/bin:$target_home/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

    log_event "$phase" "start" "$script"
    if sudo -n -u "$ACFS_FACTORY_TARGET_USERNAME" env ACFS_DOCTOR_CI=true HOME="$target_home" PATH="$target_path" bash -lc "$script"; then
        pass "$phase" "$script"
    else
        local rc=$?
        fail "$phase" "exit $rc: $script"
    fi
}

require_command() {
    command -v "$1" >/dev/null 2>&1 || fail "preflight.command.$1" "missing command"
    pass "preflight.command.$1" "found"
}

append_public_key_to_root() {
    local key_b64="${ACFS_FACTORY_PUBLIC_KEY_B64:-}"
    local public_key=""
    local last_char=""

    [[ -n "$key_b64" ]] || return 0
    require_command base64
    public_key="$(printf '%s' "$key_b64" | base64 -d)"
    [[ -n "$public_key" ]] || fail "preflight.public_key" "decoded public key is empty"

    mkdir -p /root/.ssh
    touch /root/.ssh/authorized_keys
    chmod 700 /root/.ssh
    chmod 600 /root/.ssh/authorized_keys

    if grep -Fxq "$public_key" /root/.ssh/authorized_keys 2>/dev/null; then
        pass "preflight.public_key" "root authorized_keys already contains seeded key"
        return 0
    fi

    if [[ -s /root/.ssh/authorized_keys ]]; then
        last_char="$(tail -c 1 /root/.ssh/authorized_keys | od -An -t u1 | tr -d ' ' 2>/dev/null || true)"
        if [[ "$last_char" != "10" ]]; then
            printf '\n' >> /root/.ssh/authorized_keys
        fi
    fi
    printf '%s\n' "$public_key" >> /root/.ssh/authorized_keys
    pass "preflight.public_key" "seeded root authorized_keys"
}

run_install_once() {
    local phase="$1"
    local log_file="$2"
    local as_user="${3:-root}"
    local rc=0
    local -a shell=(bash)

    if [[ "$as_user" != "root" ]]; then
        # From the user's home: it cannot read root's working directory.
        shell=(env -C "/home/$as_user" sudo -n -H -u "$as_user" bash -l)
    fi

    log_event "$phase" "start" "curl public installer as $as_user"
    set +e
    timeout "$ACFS_FACTORY_INSTALL_TIMEOUT_SECONDS" "${shell[@]}" -s -- \
        "$ACFS_FACTORY_INSTALL_URL" \
        "$ACFS_FACTORY_MODE" \
        "$ACFS_FACTORY_REF" \
        "$ACFS_FACTORY_TARGET_USERNAME" \
        "$ACFS_FACTORY_PROFILE" \
        "$ACFS_FACTORY_ONLY_MODULES_CSV" \
        "$ACFS_FACTORY_ONLY_PHASES_CSV" \
        "$ACFS_FACTORY_SKIP_MODULES_CSV" \
        "$ACFS_FACTORY_NO_DEPS" \
        "$ACFS_FACTORY_TARGET_UBUNTU" > "$log_file" 2>&1 <<'INSTALL_SCRIPT'
set -euo pipefail
install_url="$1"
mode="$2"
ref="$3"
target_username="$4"
profile="$5"
only_modules_csv="$6"
only_phases_csv="$7"
skip_modules_csv="$8"
no_deps="$9"
target_ubuntu="${10}"
installer_args=(--yes --mode "$mode" --ref "$ref")
if [[ -n "$target_ubuntu" ]]; then
    installer_args+=("--target-ubuntu=$target_ubuntu")
fi
if [[ -n "$profile" ]]; then
    installer_args+=(--profile "$profile")
fi
if [[ -n "$only_modules_csv" ]]; then
    IFS=',' read -r -a only_modules <<< "$only_modules_csv"
    for selector in "${only_modules[@]}"; do
        installer_args+=(--only "$selector")
    done
fi
if [[ -n "$only_phases_csv" ]]; then
    IFS=',' read -r -a only_phases <<< "$only_phases_csv"
    for selector in "${only_phases[@]}"; do
        installer_args+=(--only-phase "$selector")
    done
fi
if [[ -n "$skip_modules_csv" ]]; then
    IFS=',' read -r -a skip_modules <<< "$skip_modules_csv"
    for selector in "${skip_modules[@]}"; do
        installer_args+=(--skip "$selector")
    done
fi
if [[ "$no_deps" == "true" ]]; then
    installer_args+=(--no-deps)
fi
curl -fsSL "$install_url" | TARGET_USER="$target_username" bash -s -- "${installer_args[@]}"
INSTALL_SCRIPT
    rc=$?
    set -e

    if [[ "$rc" -ne 0 ]]; then
        tail -n 80 "$log_file" || true
        fail "$phase" "installer exited $rc; see $log_file"
    fi

    pass "$phase" "installer completed"
}

assert_ubuntu_version() {
    local phase="$1"
    local expected="$2"

    if [[ ! -r /etc/os-release ]]; then
        fail "${phase}.os_release" "/etc/os-release is missing"
    fi

    # shellcheck disable=SC1091
    source /etc/os-release
    [[ "${ID:-}" == "ubuntu" ]] || fail "${phase}.os" "expected ubuntu, got ${ID:-unknown}"
    if [[ "$expected" != "any" ]]; then
        [[ "${VERSION_ID:-}" == "$expected" ]] || \
            fail "${phase}.os_version" "expected ${expected}, got ${VERSION_ID:-unknown}"
    fi
    pass "${phase}.os" "Ubuntu ${VERSION_ID:-unknown}"
}

assert_systemd_host() {
    local init_name=""
    require_command systemctl
    init_name="$(ps -p 1 -o comm= 2>/dev/null | awk '{print $1}')"
    [[ "$init_name" == "systemd" ]] || fail "preflight.systemd" "PID 1 is ${init_name:-unknown}, not systemd"
    systemctl --version >/dev/null
    pass "preflight.systemd" "systemd is PID 1"
}

assert_fresh_user_state() {
    if id "$ACFS_FACTORY_TARGET_USERNAME" >/dev/null 2>&1; then
        if [[ "$ACFS_FACTORY_EXPECT_NO_TARGET_USER" == "true" ]]; then
            fail "preflight.fresh_user" "target user already exists before install"
        fi
        pass "preflight.fresh_user" "target user pre-exists and was allowed"
    else
        pass "preflight.fresh_user" "target user does not exist before install"
    fi
}

assert_target_user() {
    local home=""
    local uid=""
    local foreign=""
    id "$ACFS_FACTORY_TARGET_USERNAME" >/dev/null 2>&1 || fail "post.user" "target user was not created"
    home="$(getent passwd "$ACFS_FACTORY_TARGET_USERNAME" | cut -d: -f6)"
    [[ "$home" == "/home/$ACFS_FACTORY_TARGET_USERNAME" ]] || fail "post.user_home" "unexpected target-user home: ${home:-empty}"
    [[ -d "$home" ]] || fail "post.home_dir" "target-user home missing"
    uid="$(id -u "$ACFS_FACTORY_TARGET_USERNAME")"
    [[ -d "/run/user/$uid" ]] || fail "post.runtime_dir" "/run/user/$uid missing"
    pass "post.user" "target user, home, and runtime dir exist"

    # A file that root left behind locks the user out of acfs undo, acfs doctor
    # --fix and their own rerun. Running services delete files while find looks.
    foreign="$(find "$home" -xdev ! -user "$ACFS_FACTORY_TARGET_USERNAME" -print -quit || true)"
    [[ -z "$foreign" ]] || fail "post.user_files" "$foreign does not belong to $ACFS_FACTORY_TARGET_USERNAME"
    pass "post.user_files" "everything in $home belongs to the target user"
}

assert_ssh_key_merge() {
    local key_b64="${ACFS_FACTORY_PUBLIC_KEY_B64:-}"
    local public_key=""
    local count=""
    local last_char=""

    [[ -n "$key_b64" ]] || {
        pass "post.ssh_keys" "no seeded public key requested"
        return 0
    }

    public_key="$(printf '%s' "$key_b64" | base64 -d)"
    local authorized_keys="/home/$ACFS_FACTORY_TARGET_USERNAME/.ssh/authorized_keys"
    [[ -f "$authorized_keys" ]] || fail "post.ssh_keys" "authorized_keys missing"
    grep -Fxq "$public_key" "$authorized_keys" || fail "post.ssh_keys" "seeded key missing from target-user authorized_keys"
    count="$(grep -Fxc "$public_key" "$authorized_keys" || true)"
    [[ "$count" == "1" ]] || fail "post.ssh_keys" "seeded key count expected 1, got $count"
    last_char="$(tail -c 1 "$authorized_keys" | od -An -t u1 | tr -d ' ' 2>/dev/null || true)"
    [[ "$last_char" == "10" ]] || fail "post.ssh_keys" "authorized_keys does not end with newline"
    pass "post.ssh_keys" "seeded key merged exactly once with trailing newline"
}

assert_agent_mail_systemd() {
    run_target_step "post.agent_mail_health" 'curl -fsS --max-time 10 http://127.0.0.1:8765/health/liveness >/dev/null'
    run_target_step "post.agent_mail_systemd" '
uid="$(id -u)"
runtime_dir="/run/user/$uid"
export XDG_RUNTIME_DIR="$runtime_dir"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
systemctl --user show-environment >/dev/null
systemctl --user is-active --quiet agent-mail.service
'
}

assert_acfs_surface() {
    require_command sudo
    if [[ "$ACFS_FACTORY_MODE" == "vibe" ]]; then
        run_target_step "post.sudo_nopasswd" 'sudo -n true'
    else
        pass "post.sudo_nopasswd" "safe mode does not require passwordless sudo"
    fi
    run_target_step "post.path_core" 'for cmd in acfs acfs-update onboard; do command -v "$cmd" >/dev/null; done'
    run_target_step "post.shell_startup" 'zsh -ic "command -v acfs >/dev/null && command -v onboard >/dev/null"'
    run_target_step "post.doctor" '
doctor_json="$(acfs doctor --json)"
printf "%s\n" "$doctor_json" | jq -e ".summary.fail == 0 and .summary.warn == 0" >/dev/null || {
    printf "%s\n" "$doctor_json"
    exit 1
}
'
    run_target_step "post.stack_bins" 'for cmd in am ntm dcg ru cass cm caam slb ubs bv br; do command -v "$cmd" >/dev/null; done'
    # The installed tree must run the shipped audit (bin/acfs ->
    # scripts/agent-readiness-audit.sh -> packages/manifest/src). Agents are not
    # signed in on a fresh host, so only the report shape is asserted.
    run_target_step "post.agent_readiness" 'acfs agent-readiness --json --no-version | jq -e "[.tools[].id] == [\"claude\",\"codex\",\"agy\",\"pi\",\"caam\"]" >/dev/null'
    run_target_step "post.dcg_guard" 'dcg test "git reset --hard" 2>&1 | grep -Eqi "deny|block"'
    assert_agent_mail_systemd
    run_target_step "post.nightly_timer" '
uid="$(id -u)"
runtime_dir="/run/user/$uid"
export XDG_RUNTIME_DIR="$runtime_dir"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"
systemctl --user is-enabled acfs-nightly-update.timer >/dev/null
'
}

redact_factory_artifacts() {
    local target_home="/home/$ACFS_FACTORY_TARGET_USERNAME"
    local support_lib="$target_home/.acfs/scripts/lib/support.sh"
    local stage="${ACFS_FACTORY_REMOTE_DIR}/redacted-artifacts-$(date +%s)"
    local file=""

    [[ -r "$support_lib" ]] || fail "artifacts.redaction" "support redaction library missing: $support_lib"

    mkdir -p \
        "$stage/factory" \
        "$stage/var-log-acfs" \
        "$stage/target-acfs-logs"

    for file in "$REMOTE_LOG" "$REMOTE_JSONL" "$INSTALL_LOG" "$IDEMPOTENCY_LOG" "$USER_RERUN_LOG"; do
        [[ -f "$file" ]] || continue
        cp -f "$file" "$stage/factory/"
    done
    if [[ -d /var/log/acfs ]]; then
        cp -a /var/log/acfs/. "$stage/var-log-acfs/" 2>/dev/null || true
    fi
    if [[ -d "$target_home/.acfs/logs" ]]; then
        cp -a "$target_home/.acfs/logs/." "$stage/target-acfs-logs/" 2>/dev/null || true
    fi

    # shellcheck source=/dev/null
    source "$support_lib"
    REDACT=true
    REDACTION_COUNT=0
    VERBOSE=false
    redact_bundle "$stage"

    FACTORY_REDACTED_ARTIFACT_DIR="$stage"
    pass "artifacts.redaction" "redacted diagnostic artifact copy"
}

collect_artifacts() {
    local archive="${ACFS_FACTORY_REMOTE_DIR}/factory-e2e-artifacts.tar.gz"

    redact_factory_artifacts
    [[ -n "$FACTORY_REDACTED_ARTIFACT_DIR" ]] || fail "artifacts.archive" "redacted artifact directory was not created"
    tar -czf "$archive" -C "$FACTORY_REDACTED_ARTIFACT_DIR" . 2>/dev/null || \
        fail "artifacts.archive" "failed to archive redacted diagnostics"
    pass "artifacts.remote_archive" "$archive"
}

upgrade_recovery_failed() {
    # The continuation is a transient --collect unit, so once it fails only
    # this boot's journal remembers it. Either failure is final until a human
    # intervenes; without this check the wait burns the whole timeout.
    systemctl is-failed --quiet acfs-upgrade-resume.service && return 0
    systemctl is-active --quiet acfs-continue-install.service && return 1
    local last=""
    last=$(journalctl -b -u acfs-continue-install.service -o cat --no-pager 2>/dev/null \
        | grep -E "Failed with result|Deactivated successfully|^Started " | tail -n 1 || true)
    [[ "$last" == *"Failed with result"* ]]
}

wait_for_post_install_ready() {
    local deadline=$((SECONDS + ACFS_FACTORY_POST_REBOOT_TIMEOUT_SECONDS))
    local target_home="/home/$ACFS_FACTORY_TARGET_USERNAME"
    local target_path="$target_home/.local/bin:$target_home/.acfs/bin:$target_home/.cargo/bin:$target_home/.bun/bin:$target_home/.atuin/bin:$target_home/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin"

    while [[ "$SECONDS" -lt "$deadline" ]]; do
        if upgrade_recovery_failed; then
            journalctl -b -u acfs-upgrade-resume.service -u acfs-continue-install.service -n 80 --no-pager || true
            fail "post.wait_ready" "upgrade resume or installer continuation failed; see journal above"
        fi
        # The continuation writes ~/.acfs/VERSION and installs acfs before it
        # finishes; asserting while it still runs would race the installer.
        if ! systemctl is-active --quiet acfs-continue-install.service \
            && id "$ACFS_FACTORY_TARGET_USERNAME" >/dev/null 2>&1 \
            && [[ -f "$target_home/.acfs/VERSION" ]] \
            && sudo -n -u "$ACFS_FACTORY_TARGET_USERNAME" env ACFS_DOCTOR_CI=true HOME="$target_home" PATH="$target_path" bash -lc 'command -v acfs >/dev/null' >/dev/null 2>&1; then
            pass "post.wait_ready" "ACFS files and target user are present"
            return 0
        fi
        log_event "post.wait_ready" "wait" "installation/resume still in progress"
        sleep 30
    done

    fail "post.wait_ready" "timed out waiting for ACFS install/resume to finish"
}

post_install_assertions() {
    wait_for_post_install_ready
    assert_ubuntu_version "post.final" "$ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION"
    assert_target_user
    assert_ssh_key_merge
    assert_acfs_surface

    run_install_once "install.idempotency_run" "$IDEMPOTENCY_LOG"
    assert_ubuntu_version "post.idempotency_final" "$ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION"
    assert_target_user
    assert_ssh_key_merge
    # The installer only warns when its upgrade step does not run.
    run_target_step "post.upgrade_record" 'acfs undo --list | grep "Installed ACFS .* again"'
    assert_acfs_surface

    # Safe mode has no passwordless sudo, so nobody could answer the prompt.
    if [[ "$ACFS_FACTORY_MODE" == "vibe" ]]; then
        run_install_once "install.user_rerun" "$USER_RERUN_LOG" "$ACFS_FACTORY_TARGET_USERNAME"
        assert_target_user
        assert_acfs_surface
    fi
}

main() {
    log_event "start" "ok" "factory E2E starting"
    require_command awk
    require_command cp
    require_command curl
    require_command cut
    require_command find
    require_command getent
    require_command grep
    require_command id
    require_command md5sum
    require_command od
    require_command ps
    require_command sed
    require_command tail
    require_command tar
    require_command timeout
    require_command tr

    if [[ "$ACFS_FACTORY_RUN_MODE" == "post-only" ]]; then
        post_install_assertions
        collect_artifacts
        pass "complete" "factory E2E post-install assertions passed"
        return 0
    fi

    assert_ubuntu_version "preflight.initial" "$ACFS_FACTORY_EXPECT_UBUNTU_VERSION"
    assert_systemd_host
    assert_fresh_user_state
    append_public_key_to_root

    run_install_once "install.first_run" "$INSTALL_LOG"
    post_install_assertions

    collect_artifacts
    pass "complete" "factory E2E passed"
}

main "$@"
REMOTE_RUNNER

chmod 700 "$local_runner"
scp "${scp_args[@]}" "$local_runner" "$SSH_TARGET:$remote_runner"

run_remote_runner() {
    local run_mode="$1"
    local remote_command_string=""
    local -a remote_command=(
        env
        "ACFS_FACTORY_REMOTE_DIR=$remote_dir"
        "ACFS_FACTORY_INSTALL_URL=$INSTALL_URL"
        "ACFS_FACTORY_REF=$REF"
        "ACFS_FACTORY_MODE=$MODE"
        "ACFS_FACTORY_TARGET_USERNAME=$TARGET_USERNAME"
        "ACFS_FACTORY_EXPECT_UBUNTU_VERSION=$EXPECT_UBUNTU_VERSION"
        "ACFS_FACTORY_EXPECT_FINAL_UBUNTU_VERSION=$EXPECT_FINAL_UBUNTU_VERSION"
        "ACFS_FACTORY_EXPECT_NO_TARGET_USER=$EXPECT_NO_TARGET_USER"
        "ACFS_FACTORY_INSTALL_TIMEOUT_SECONDS=$INSTALL_TIMEOUT_SECONDS"
        "ACFS_FACTORY_POST_REBOOT_TIMEOUT_SECONDS=$POST_REBOOT_TIMEOUT_SECONDS"
        "ACFS_FACTORY_PUBLIC_KEY_B64=$public_key_b64"
        "ACFS_FACTORY_PROFILE=$PACKET_PROFILE"
        "ACFS_FACTORY_ONLY_MODULES_CSV=$PACKET_ONLY_MODULES_CSV"
        "ACFS_FACTORY_ONLY_PHASES_CSV=$PACKET_ONLY_PHASES_CSV"
        "ACFS_FACTORY_SKIP_MODULES_CSV=$PACKET_SKIP_MODULES_CSV"
        "ACFS_FACTORY_NO_DEPS=$PACKET_NO_DEPS"
        "ACFS_FACTORY_TARGET_UBUNTU=$TARGET_UBUNTU_VERSION"
        "ACFS_FACTORY_RUN_MODE=$run_mode"
        bash
        "$remote_runner"
    )

    printf -v remote_command_string '%q ' "${remote_command[@]}"
    # shellcheck disable=SC2029  # remote_command_string is a locally assembled argv.
    ssh "${ssh_args[@]}" "$SSH_TARGET" "$remote_command_string"
}

wait_for_ssh_ready() {
    local deadline=$((SECONDS + POST_REBOOT_TIMEOUT_SECONDS))

    while [[ "$SECONDS" -lt "$deadline" ]]; do
        if ssh "${ssh_args[@]}" "$SSH_TARGET" true >/dev/null 2>&1; then
            echo "[factory-e2e] SSH is reachable again" >&2
            return 0
        fi
        echo "[factory-e2e] Waiting for SSH after install/reboot..." >&2
        sleep 20
    done

    return 1
}

remote_boot_id() {
    ssh "${ssh_args[@]}" "$SSH_TARGET" cat /proc/sys/kernel/random/boot_id 2>/dev/null
}

# A failed first run is a reboot handoff only if the guest goes down, comes
# back with a new boot ID, or has a shutdown scheduled. An installer that just
# failed would otherwise be waited on for the whole post-reboot timeout.
installer_reboot_started() {
    local deadline=$((SECONDS + 300)) current=""
    while [[ "$SECONDS" -lt "$deadline" ]]; do
        if ! current="$(remote_boot_id)" || [[ "$current" != "$initial_boot_id" ]]; then
            return 0
        fi
        if ssh "${ssh_args[@]}" "$SSH_TARGET" test -e /run/systemd/shutdown/scheduled 2>/dev/null; then
            return 0
        fi
        sleep 15
    done
    return 1
}

collect_remote_artifacts() {
    echo "[factory-e2e] Collecting remote artifacts from $remote_dir" >&2
    scp "${scp_args[@]}" "$SSH_TARGET:$remote_dir/factory-e2e.log" "$ARTIFACTS_DIR/" 2>/dev/null || true
    scp "${scp_args[@]}" "$SSH_TARGET:$remote_dir/factory-e2e.jsonl" "$ARTIFACTS_DIR/" 2>/dev/null || true
    scp "${scp_args[@]}" "$SSH_TARGET:$remote_dir/install.log" "$ARTIFACTS_DIR/" 2>/dev/null || true
    scp "${scp_args[@]}" "$SSH_TARGET:$remote_dir/idempotency.log" "$ARTIFACTS_DIR/" 2>/dev/null || true
    scp "${scp_args[@]}" "$SSH_TARGET:$remote_dir/user-rerun.log" "$ARTIFACTS_DIR/" 2>/dev/null || true
    scp "${scp_args[@]}" "$SSH_TARGET:$remote_dir/factory-e2e-artifacts.tar.gz" "$ARTIFACTS_DIR/" 2>/dev/null || true
    redact_local_factory_artifacts
}

initial_boot_id="$(remote_boot_id || true)"
remote_status=0
set +e
run_remote_runner "full"
remote_status=$?
set -e

if [[ "$remote_status" -ne 0 && "$ALLOW_INSTALL_REBOOT" == "true" ]] \
    && [[ -n "$initial_boot_id" ]] && ! installer_reboot_started; then
    echo "[factory-e2e] Initial SSH run exited $remote_status and the guest neither rebooted nor scheduled a reboot; reporting the installer failure." >&2
elif [[ "$remote_status" -ne 0 && "$ALLOW_INSTALL_REBOOT" == "true" ]]; then
    echo "[factory-e2e] Initial SSH run exited $remote_status; treating as possible installer reboot." >&2
    if wait_for_ssh_ready; then
        post_deadline=$((SECONDS + POST_REBOOT_TIMEOUT_SECONDS))
        while [[ "$SECONDS" -lt "$post_deadline" ]]; do
            initial_boot_id="$(remote_boot_id || true)"
            set +e
            run_remote_runner "post-only"
            remote_status=$?
            set -e
            [[ "$remote_status" -eq 0 ]] && break
            # Only another reboot justifies a retry. Its installer rerun could
            # repair what the failed check found, and the test would pass.
            if [[ -n "$initial_boot_id" ]] && ! installer_reboot_started; then
                echo "[factory-e2e] Post-reboot assertions exited $remote_status without another reboot; reporting the failure." >&2
                break
            fi
            echo "[factory-e2e] The guest rebooted during the assertions (exit $remote_status); starting them again." >&2
            wait_for_ssh_ready || break
        done
    fi
fi

collect_remote_artifacts

failure_category="none"
err_detail=""
if [[ "$remote_status" -ne 0 ]]; then
    if [[ -f "$ARTIFACTS_DIR/factory-e2e.jsonl" ]] && grep -q '"status":"fail"' "$ARTIFACTS_DIR/factory-e2e.jsonl" 2>/dev/null; then
        failed_step="$(grep '"status":"fail"' "$ARTIFACTS_DIR/factory-e2e.jsonl" | tail -n1 | jq -r '.phase // empty' 2>/dev/null || true)"
        failed_step_detail="$(grep '"status":"fail"' "$ARTIFACTS_DIR/factory-e2e.jsonl" | tail -n1 | jq -r '.message // empty' 2>/dev/null || true)"
        err_detail="Step $failed_step failed: $failed_step_detail"
        case "$failed_step" in
            preflight*|os*|user_state*) failure_category="provider_setup" ;;
            install*) failure_category="installer" ;;
            post*|doctor*) failure_category="post_install_doctor" ;;
            *) failure_category="installer" ;;
        esac
    else
        failure_category="installer"
        err_detail="Remote runner exited with status $remote_status"
    fi
    write_factory_sentinel_artifacts "failed" "$failure_category" "$remote_status" "$err_detail"
    redact_local_factory_artifacts
    echo "ERROR: factory E2E failed with exit code $remote_status. Artifacts: $ARTIFACTS_DIR" >&2
    exit "$remote_status"
fi

write_factory_sentinel_artifacts "success" "none" 0
redact_local_factory_artifacts

echo "[factory-e2e] PASS: factory Ubuntu installer E2E passed. Artifacts: $ARTIFACTS_DIR" >&2
