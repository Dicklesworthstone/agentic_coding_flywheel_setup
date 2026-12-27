#!/usr/bin/env bash
# shellcheck disable=SC1091
# ============================================================
# ACFS Installer - Session Export Library
# Defines schema and validation for agent session exports
# ============================================================
#
# Part of EPIC: Agent Session Sharing and Replay (0sb)
# See bead c61 for design decisions.
#
# ============================================================
# SESSION EXPORT SCHEMA (TypeScript Interface)
# ============================================================
#
# Schema lives inline per AGENTS.md guidance (no separate schema file).
# Version field allows future evolution.
#
# ```typescript
# interface SessionExport {
#     schema_version: 1;              // Always 1 for this version
#     exported_at: string;            // ISO8601 timestamp
#     session_id: string;             // Unique session identifier
#     agent: "claude-code" | "codex" | "gemini";
#     model: string;                  // e.g., "opus-4.5", "gpt-5.2-codex"
#     summary: string;                // Brief description of what happened
#     duration_minutes: number;       // Session length
#     stats: {
#         turns: number;              // Conversation turns
#         files_created: number;
#         files_modified: number;
#         commands_run: number;
#     };
#     outcomes: Array<{
#         type: "file_created" | "file_modified" | "command_run";
#         path?: string;              // For file operations
#         description: string;
#     }>;
#     key_prompts: string[];          // Notable prompts for learning
#     sanitized_transcript: Array<{
#         role: "user" | "assistant";
#         content: string;            // Post-sanitization
#         timestamp: string;          // ISO8601
#     }>;
# }
# ```
#
# DESIGN DECISIONS:
# - Schema versioned for evolution (schema_version: 1)
# - Fields designed for post-sanitization data (no raw secrets)
# - Focused on value: outcomes show what happened, key_prompts show how
# - Not a raw dump - curated for learning and replay
#
# ============================================================
# CASS (Coding Agent Session Search) API REFERENCE
# ============================================================
#
# CASS is the backend for session discovery and export. See bead eli for research.
#
# Version Info:
#   API Version: 1, Contract Version: 1, Crate: 0.2.0+
#
# Supported Connectors (agents):
#   claude_code, codex, gemini, cursor, amp, cline, aider, opencode, chatgpt, pi_agent
#
# Key Commands:
#   cass stats --json              # Session counts by agent/workspace
#   cass search "query" --json     # Full-text search with JSON output
#   cass export <path> --format json  # Export session to JSON array
#   cass sessions --workspace DIR --json  # Canonical session enumeration
#   cass serve --db DB --data-dir DIR --transcript JSON  # Exact archive read
#   cass status --json             # Health check with index freshness
#   cass capabilities --json       # Feature/connector discovery
#
# CASS Export JSON Structure (per message):
#   {
#     "agentId": "abc123",           // Short session identifier
#     "sessionId": "uuid",           // Full session UUID
#     "cwd": "/path/to/project",     // Working directory
#     "gitBranch": "main",           // Git branch (optional)
#     "timestamp": "ISO8601",        // Message timestamp
#     "type": "user|assistant",      // Message type
#     "uuid": "message-uuid",        // Message UUID
#     "parentUuid": "uuid|null",     // For threading
#     "message": {
#       "role": "user|assistant",
#       "content": "...",            // String or array of content blocks
#       "model": "claude-opus-4-5",  // For assistant messages
#       "usage": {...}               // Token usage stats
#     }
#   }
#
# Export modes:
#   - Legacy local-file export uses the provider's native JSON format.
#   - Canonical export requires source_path, source_id and conversation_id.
#   - Canonical paths identify archive records; no provider file is opened.
#   - Transcript pages preserve bodies/roles, not a restorable full archive.
#   - Pages are separate read transactions, not one immutable snapshot.
#
# Session File Locations:
#   Claude Code: ~/.claude/projects/<project>/agent-*.jsonl
#   Codex: ~/.codex/sessions/<year>/<month>/<day>/*.jsonl
#   Gemini: ~/.gemini/tmp/<hash>/session.jsonl
#
# ============================================================

# Source logging if not already loaded
if [[ -z "${_ACFS_LOGGING_SH_LOADED:-}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=logging.sh
    source "${SCRIPT_DIR}/logging.sh" 2>/dev/null || true
fi

# ============================================================
# VALIDATION
# ============================================================

readonly ACFS_SESSION_ID_MAX_LENGTH=128
readonly ACFS_SESSION_LOCK_WAIT_SECONDS=120

acfs_session_validate_id() {
    local session_id="${1:-}"
    local label="${2:-Session ID}"

    if [[ -z "$session_id" ]] || [[ ${#session_id} -gt $ACFS_SESSION_ID_MAX_LENGTH ]] ||
        [[ ! "$session_id" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
        log_error "$label must be 1-${ACFS_SESSION_ID_MAX_LENGTH} characters using only letters, digits, '_' or '-'"
        return 1
    fi

    return 0
}

acfs_session_system_binary_path() {
    local name="${1:-}"
    local candidate=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..)
            return 1
            ;;
        *[!A-Za-z0-9._+-]*)
            return 1
            ;;
    esac

    for candidate in \
        "/usr/bin/$name" \
        "/bin/$name" \
        "/usr/local/bin/$name" \
        "/usr/local/sbin/$name" \
        "/usr/sbin/$name" \
        "/sbin/$name"
    do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"
        return 0
    done

    return 1
}

acfs_session_jq() {
    local jq_bin=""

    jq_bin="$(acfs_session_system_binary_path jq 2>/dev/null || true)"
    if [[ -z "$jq_bin" ]]; then
        log_error "jq is required for session operations but not installed"
        return 1
    fi

    "$jq_bin" "$@"
}

# Validate a session export JSON file against the schema
# Usage: validate_session_export "/path/to/export.json"
# Returns: 0 on success, 1 on validation failure
validate_session_export() {
    local file="$1"

    # Check file exists
    if [[ ! -f "$file" ]]; then
        log_error "Session export file not found: $file"
        return 1
    fi

    # Check it's valid JSON
    if ! acfs_session_jq -e . "$file" >/dev/null 2>&1; then
        log_error "Invalid JSON in session export: $file"
        return 1
    fi

    # Check required top-level fields exist and contain usable values
    if ! acfs_session_jq -e '
        (.schema_version != null)
        and (.session_id | type == "string" and test("\\S"))
        and (.agent | type == "string" and test("\\S"))
    ' "$file" >/dev/null 2>&1; then
        log_error "Invalid session export: missing required fields (schema_version, session_id, agent)"
        return 1
    fi

    local session_id
    session_id="$(acfs_session_jq -r '.session_id' "$file")" || {
        log_error "Invalid session export: unable to read session_id"
        return 1
    }
    if ! acfs_session_validate_id "$session_id" "Session export ID"; then
        return 1
    fi

    # Check schema version compatibility
    local version
    version=$(acfs_session_jq -r '.schema_version' "$file")
    if [[ "$version" != "1" ]]; then
        log_warn "Session schema version $version may not be fully compatible (expected: 1)"
    fi

    # Validate agent field is one of the known agents
    local agent
    agent=$(acfs_session_jq -r '.agent' "$file")
    case "$agent" in
        claude-code|codex|gemini)
            ;;
        *)
            log_warn "Unknown agent type: $agent (expected: claude-code, codex, or gemini)"
            ;;
    esac

    # Validate stats object exists and has expected fields
    if ! acfs_session_jq -e '.stats.turns != null' "$file" >/dev/null 2>&1; then
        log_warn "Session export missing stats.turns field"
    fi

    return 0
}

# Get schema version from a session export
# Usage: get_session_schema_version "/path/to/export.json"
# Returns: schema version number or "unknown"
get_session_schema_version() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        echo "unknown"
        return 1
    fi

    acfs_session_jq -r '.schema_version // "unknown"' "$file" 2>/dev/null || echo "unknown"
}

# Get session summary from an export
# Usage: get_session_summary "/path/to/export.json"
get_session_summary() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        echo ""
        return 1
    fi

    acfs_session_jq -r '.summary // ""' "$file" 2>/dev/null || echo ""
}

# Get session agent from an export
# Usage: get_session_agent "/path/to/export.json"
get_session_agent() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        echo ""
        return 1
    fi

    acfs_session_jq -r '.agent // ""' "$file" 2>/dev/null || echo ""
}

# Check if jq is available (required for session operations)
# Usage: check_session_deps
check_session_deps() {
    if ! acfs_session_system_binary_path jq >/dev/null 2>&1; then
        log_error "jq is required for session operations but not installed"
        return 1
    fi
    return 0
}

# ============================================================
# SANITIZATION
# ============================================================
#
# Sanitization patterns for removing secrets from session exports.
# See bead 1xq for design decisions.
#
# ACFS_SANITIZE_OPTIONAL=1 enables optional patterns (IPs, emails)

# Core redaction patterns - always applied
# These patterns detect secrets that MUST be redacted
readonly REDACT_PATTERNS=(
    # OpenAI API keys (sk-..., sk-proj-...)
    'sk-[a-zA-Z0-9_-]{20,}'

    # Anthropic API keys (sk-ant-...)
    'sk-ant-[a-zA-Z0-9_-]{20,}'

    # Google API keys (AIza...)
    'AIza[a-zA-Z0-9_-]{35}'

    # GitHub Fine-grained PATs
    'github_pat_[a-zA-Z0-9_]{50,}'

    # GitHub Personal Access Tokens
    'ghp_[a-zA-Z0-9]{36}'

    # GitHub OAuth tokens
    'gho_[a-zA-Z0-9]{36}'

    # GitHub App tokens
    'ghs_[a-zA-Z0-9]{36}'

    # GitHub Refresh tokens
    'ghr_[a-zA-Z0-9]{36}'

    # Slack Bot tokens
    'xoxb-[a-zA-Z0-9-]+'

    # Slack User tokens
    'xoxp-[a-zA-Z0-9-]+'

    # AWS Access Keys
    'AKIA[A-Z0-9]{16}'

    # HuggingFace Tokens
    'hf_[a-zA-Z0-9]{34}'

    # Stripe Secret Keys (live and test)
    '[rs]k_(live|test)_[a-zA-Z0-9]{24,}'
)

# Optional redaction patterns - applied when ACFS_SANITIZE_OPTIONAL=1
# These may have higher false positive rates
readonly OPTIONAL_REDACT_PATTERNS=(
    # IPv4 addresses
    '[0-9]{1,3}(\.[0-9]{1,3}){3}'

    # Email addresses
    '[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}'
)

readonly ACFS_PRIVATE_KEY_PEM_PATTERN='-----BEGIN ([A-Z0-9][A-Z0-9 -]* )?PRIVATE KEY( BLOCK)?-----'

acfs_session_redact_private_key_blocks() {
    local awk_bin=""

    awk_bin="$(acfs_session_system_binary_path awk 2>/dev/null || true)"
    if [[ -z "$awk_bin" ]]; then
        log_error "awk is required for private-key redaction but not installed"
        return 1
    fi

    "$awk_bin" '
        BEGIN {
            in_private_key = 0
            begin_pattern = "-----BEGIN ([A-Z0-9][A-Z0-9 -]* )?PRIVATE KEY( BLOCK)?-----"
            end_pattern = "-----END ([A-Z0-9][A-Z0-9 -]* )?PRIVATE KEY( BLOCK)?-----"
        }
        {
            upper_line = toupper($0)
            if (in_private_key) {
                if (upper_line ~ end_pattern) {
                    in_private_key = 0
                }
                next
            }
            if (upper_line ~ begin_pattern) {
                print "[PRIVATE_KEY_REDACTED]"
                if (upper_line !~ end_pattern) {
                    in_private_key = 1
                }
                next
            }
            print
        }
    '
}

acfs_session_assert_no_private_key_material() {
    local file="${1:-}"
    local grep_bin=""
    local grep_status=0

    if [[ ! -f "$file" ]] || [[ -L "$file" ]]; then
        log_error "Cannot verify private-key redaction for unsafe file: $file"
        return 1
    fi

    grep_bin="$(acfs_session_system_binary_path grep 2>/dev/null || true)"
    if [[ -z "$grep_bin" ]]; then
        log_error "grep is required to verify private-key redaction but not installed"
        return 1
    fi

    LC_ALL=C "$grep_bin" -Eiq -- "$ACFS_PRIVATE_KEY_PEM_PATTERN" "$file" 2>/dev/null || grep_status=$?
    case "$grep_status" in
        0)
            log_error "Private-key material remains after session sanitization; refusing output"
            return 1
            ;;
        1)
            return 0
            ;;
        *)
            log_error "Failed to verify session output for private-key material"
            return 1
            ;;
    esac
}

# Use one redactor for text and JSON exports. Work on original JSON tokens:
# round-tripping the full object through jq can round large public identifiers.
# Secret object keys retain their existing broad matching and redact complete
# values, including arrays, objects, booleans, nulls, and empty strings.
acfs_session_sanitize_stream() {
    local core_pattern optional_pattern redact_optional=false
    printf -v core_pattern '%s|' "${REDACT_PATTERNS[@]}"
    printf -v optional_pattern '%s|' "${OPTIONAL_REDACT_PATTERNS[@]}"
    [[ "${ACFS_SANITIZE_OPTIONAL:-0}" != "1" ]] || redact_optional=true

    acfs_session_jq -Rrs \
        --arg core_pattern "${core_pattern%|}" \
        --arg optional_pattern "${optional_pattern%|}" \
        --argjson redact_optional "$redact_optional" '
      def string_token: "\"(?:\\\\.|[^\"\\\\])*\"";
      def secret_names: "password|secret|api_key|apikey|auth_token|access_token|private_key|secret_key";
      # Opaque OAuth credentials and HTTP headers need name-based redaction;
      # provider token patterns cannot recognize arbitrary bearer/cookie values.
      # New names are exact so tokenCount and authorizationPolicy stay useful.
      def oauth_name:
        "(?i:(?:[a-z0-9]+[._-])*(?:(?:access|refresh|id|auth)_?token|client_?secret))";
      def header_name: "(?i:(?:proxy[-_]?)?authorization|(?:set[-_]?)?cookie)";
      def exact_secret_names: oauth_name + "|(?i:token)|" + header_name;
      def is_secret_key:
        test(secret_names; "i") or test("^(?:" + exact_secret_names + ")$");
      def redact_private_keys:
        gsub("(?is)-----BEGIN ([A-Z0-9][A-Z0-9 -]* )?PRIVATE KEY( BLOCK)?-----.*?-----END ([A-Z0-9][A-Z0-9 -]* )?PRIVATE KEY( BLOCK)?-----"; "[PRIVATE_KEY_REDACTED]") |
        gsub("(?is)-----BEGIN ([A-Z0-9][A-Z0-9 -]* )?PRIVATE KEY( BLOCK)?-----.*$"; "[PRIVATE_KEY_REDACTED]");
      def field_value_length:
        . as $tail
        | if startswith("\"") then
            ([match("^" + string_token)][0].length // ($tail | length))
          elif startswith("{") or startswith("[") then
            (first(foreach (match(string_token + "|[{}\\[\\]]|[^\"{}\\[\\]]+|."; "g")) as $token
              ({closers:[], end:null};
                if $token.string == "\"" then .end = ($tail | length)
                elif $token.string == "{" then .closers += ["}"]
                elif $token.string == "[" then .closers += ["]"]
                elif $token.string == "}" or $token.string == "]" then
                  if .closers[-1] != $token.string then .end = ($tail | length)
                  else .closers = .closers[:-1]
                    | if (.closers | length) == 0 then .end = ($token.offset + $token.length) else . end
                  end
                else . end;
                if .end != null then .end else empty end)) // ($tail | length)) as $length
            # A malformed container has no trustworthy end. Mask the entire
            # remaining tail rather than publishing part of a credential.
            | if (try ($tail[:$length] | fromjson | true) catch false)
              then $length else ($tail | length) end
          else
            ([match("^(?:-?(?:0|[1-9][0-9]*)(?:[.][0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null)(?=[\\s,}\\]]|$)")][0].length
              // ($tail | length))
          end;
      def redact_fields:
        # Transcript prose can contain JSON fragments without itself being
        # JSON. Find field names first so earlier unmatched prose quotes cannot
        # hide credentials, and splice original slices to retain public numbers.
        . as $text
        | reduce (match(string_token + "\\s*:\\s*"; "g")) as $field
          ({parts:[], end:0};
            if $field.offset < .end then .
            else (try ($field.string | match("^" + string_token).string | fromjson) catch null) as $key
              | if ($key != null and ($key | is_secret_key)) then
                  ($field.offset + $field.length) as $start
                  | ($text[$start:] | field_value_length) as $length
                  | .parts += [$text[.end:$start], "\"[REDACTED]\""]
                  | .end = ($start + $length)
                else . end
            end)
        | (.parts + [$text[.end:]] | join(""));
      # Mask complete header values, including Digest parameters and multiple
      # cookies. A scalar assignment match would leave the bearer token behind.
      # Use one pass so re-matching a quoted curl header cannot consume its URL.
      def redact_headers:
        ("\\b(?:" + header_name + ")[ \\t]*:[ \\t]*") as $header
        # Indented HTTP continuation lines remain part of the sensitive value.
        | "[^\\r\\n]*(?:\\r?\\n[ \\t]+[^\\r\\n]*)*" as $line_tail
        | gsub(
            "\u0027(?<single_prefix>[ \\t]*" + $header + ")(?:\\\\.|[^\u0027\\\\])+(?<single_tail>\u0027|$)"
            + "|\"(?<double_prefix>[ \\t]*" + $header + ")(?:\\\\.|[^\"\\\\])+(?<double_tail>\"|$)"
            + "|(?<double_value_prefix>" + $header + ")\"(?:\\\\.|[^\"\\\\])+(?<double_value_tail>\"|$)" + $line_tail
            + "|(?<single_value_prefix>" + $header + ")\u0027(?:\\\\.|[^\u0027\\\\])+(?<single_value_tail>\u0027|$)" + $line_tail
            + "|(?<line_prefix>" + $header + ")" + $line_tail;
            if .single_prefix != null then "\u0027\(.single_prefix)[SECRET_REDACTED]\(.single_tail)"
            elif .double_prefix != null then "\"\(.double_prefix)[SECRET_REDACTED]\(.double_tail)"
            elif .double_value_prefix != null then "\(.double_value_prefix)\"[SECRET_REDACTED]\(.double_value_tail)"
            elif .single_value_prefix != null then "\(.single_value_prefix)\u0027[SECRET_REDACTED]\(.single_value_tail)"
            else "\(.line_prefix)[SECRET_REDACTED]" end);
      def redact_inline:
        ("(?<prefix>(?:(?i:" + secret_names + ")|\\b(?:" + exact_secret_names + ")\\b)[\"\u0027]?\\s*[:=]\\s*)") as $prefix
        | gsub($prefix + "(?<opening>\\\\[\"\u0027])[^\\r\\n]*";
            "\(.prefix)\(.opening)[SECRET_REDACTED]\(.opening)")
        | gsub($prefix + "\"(?<value>(?:\\\\.|[^\"\\\\])+)(?<tail>\"|$)";
            "\(.prefix)\"[SECRET_REDACTED]\(.tail)")
        | gsub($prefix + "\u0027(?<value>(?:\\\\.|[^\u0027\\\\])+)(?<tail>\u0027|$)";
            "\(.prefix)\u0027[SECRET_REDACTED]\(.tail)")
        | gsub($prefix + "(?<value>[^\\s\"\u0027\\\\\\}\\]\\),;\\[]+)";
            "\(.prefix)[SECRET_REDACTED]")
        # Retain the existing fallback for other inline credential forms.
        | gsub("(?i)(password|secret|api_key|apikey|auth_token|access_token)[\"\\s:=]+[\"\u0027]?[^\\s\"\u0027\\}\\]\\),;\\[]{8,}[\"\u0027]?"; "[SECRET_REDACTED]");
      def sanitize:
        . as $input | (try ($input | fromjson | true) catch false) as $is_json
        | if $is_json then
            # Keys include their colon, so a value string cannot be mistaken
            # for a key. Only punctuation tokens affect container depth.
            reduce (match(string_token + "(?:\\s*:\\s*)?|[{}\\[\\],:]|\\s+|[^\\s{}\\[\\],:\"]+"; "g") | .string) as $token
              ({text:"", secret:false, depth:0};
                if .depth > 0 then
                  if $token == "{" or $token == "[" then .depth += 1
                  elif $token == "}" or $token == "]" then .depth -= 1
                  else . end
                elif .secret then
                  if ($token | test("^\\s+$")) then .text += $token
                  else .text += "\"[REDACTED]\"" | .secret = false
                    | if $token == "{" or $token == "[" then .depth = 1 else . end
                  end
                elif ($token | test("^" + string_token + "\\s*:\\s*$")) then
                  .text += $token
                  | .secret = ($token | match("^" + string_token).string | fromjson | is_secret_key)
                elif ($token | startswith("\"")) then
                  ($token | fromjson) as $value | ($value | sanitize) as $safe
                  | .text += (if $safe == $value then $token else ($safe | tojson) end)
                else .text += $token end)
            | .text
          else
            redact_private_keys | redact_fields | redact_headers | redact_inline
            | gsub($core_pattern; "[REDACTED]"; "i")
            | if $redact_optional then gsub($optional_pattern; "[REDACTED]"; "i") else . end
          end;
      sanitize
    '
}

# Usage: sanitize_content [file|content] (or reads from stdin).
sanitize_content() {
    if [[ $# -gt 0 && -f "$1" ]]; then
        acfs_session_sanitize_stream < "$1"
    elif [[ $# -gt 0 ]]; then
        (
            set -o pipefail
            printf '%s' "$1" | acfs_session_sanitize_stream
        )
    else
        acfs_session_sanitize_stream
    fi
}

acfs_session_remove_temp_files() {
    local path
    for path in "$@"; do
        if [[ -n "$path" ]]; then
            rm -f -- "$path" 2>/dev/null || true
        fi
    done
}

# Sanitize a session export JSON file in place
# Usage: sanitize_session_export "/path/to/export.json"
# Returns: 0 on success, 1 on failure
sanitize_session_export() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        log_error "Session export file not found: $file"
        return 1
    fi

    # Require one JSON document; treating a JSON stream as plain text could
    # miss secret-bearing structures in later documents.
    if ! acfs_session_jq -es 'length == 1' "$file" >/dev/null 2>&1; then
        log_error "Invalid JSON in session export: $file"
        return 1
    fi

    # Create temp file for atomic write (same directory to guarantee atomic rename).
    local tmpfile
    local file_dir="${file%/*}"
    if [[ -z "$file_dir" ]]; then
        file_dir="/"
    elif [[ "$file_dir" == "$file" ]]; then
        file_dir="."
    fi

    tmpfile=$(mktemp "${file_dir}/acfs_session_sanitize.XXXXXX" 2>/dev/null) || {
        log_error "Failed to create temp file for sanitization in: $file_dir"
        return 1
    }

    if ! acfs_session_sanitize_stream < "$file" > "$tmpfile"; then
        acfs_session_remove_temp_files "$tmpfile"
        log_error "Failed to sanitize session export"
        return 1
    fi

    if ! acfs_session_jq -es 'length == 1' "$tmpfile" >/dev/null 2>&1; then
        acfs_session_remove_temp_files "$tmpfile"
        log_error "Sanitization produced invalid JSON; refusing output"
        return 1
    fi

    if ! acfs_session_assert_no_private_key_material "$tmpfile"; then
        acfs_session_remove_temp_files "$tmpfile"
        return 1
    fi

    # Atomic replace
    if ! mv -- "$tmpfile" "$file"; then
        acfs_session_remove_temp_files "$tmpfile"
        log_error "Failed to write sanitized session export"
        return 1
    fi
    return 0
}

# Check if content contains potential secrets (pre-sanitization check)
# Usage: contains_secrets "content string"
# Returns: 0 if secrets detected, 1 if clean
contains_secrets() {
    local content="$1"

    if printf '%s' "$content" | grep -qiE -- "$ACFS_PRIVATE_KEY_PEM_PATTERN" 2>/dev/null; then
        return 0
    fi

    # Match common key/value secrets (preserve case-insensitive detection).
    if printf '%s' "$content" | grep -qiE '(password|secret|api_key|apikey|auth_token|access_token)[\"[:space:]:=]+[\"'\''"]?[^[:space:]\"'\''"]{8,}[\"'\''"]?' 2>/dev/null; then
        return 0
    fi

    for pattern in "${REDACT_PATTERNS[@]}"; do
        if printf '%s' "$content" | grep -qE "$pattern" 2>/dev/null; then
            return 0
        fi
    done

    return 1
}

# ============================================================
# SESSION LISTING (via CASS)
# ============================================================

# Check if CASS is installed
# Usage: check_cass_installed
# Returns: 0 if installed, 1 otherwise
check_cass_installed() {
    if ! command -v cass >/dev/null 2>&1; then
        return 1
    fi
    return 0
}

# List recent sessions via CASS search
# Usage: list_sessions [--json] [--days N] [--agent AGENT] [--limit N]
# Returns: Session list to stdout
list_sessions() {
    local output_json=false
    local days=30
    local agent=""
    local limit=20

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --json)
                output_json=true
                shift
                ;;
            --days)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--days requires a numeric value"
                    return 1
                fi
                if [[ ! "$2" =~ ^[0-9]+$ ]] || [[ ! "$2" =~ [1-9] ]]; then
                    log_error "--days requires a positive integer"
                    return 1
                fi
                days="$2"
                shift 2
                ;;
            --agent)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--agent requires a value"
                    return 1
                fi
                agent="$2"
                shift 2
                ;;
            --limit)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--limit requires a numeric value"
                    return 1
                fi
                if [[ ! "$2" =~ ^[0-9]+$ ]] || [[ ! "$2" =~ [1-9] ]]; then
                    log_error "--limit requires a positive integer"
                    return 1
                fi
                limit="$2"
                shift 2
                ;;
            *)
                log_error "Unknown session list argument: $1"
                return 1
                ;;
        esac
    done

    # Check CASS is installed
    if ! check_cass_installed; then
        if [[ "$output_json" == "true" ]]; then
            echo '{"error": "CASS not installed", "install": "See https://github.com/Dicklesworthstone/coding_agent_session_search"}'
        else
            log_error "CASS (Coding Agent Session Search) is not installed"
            log_info "Install from: https://github.com/Dicklesworthstone/coding_agent_session_search"
        fi
        return 1
    fi

    check_session_deps || return 1

    # Freeze the window once. Re-evaluating --days on each page can change the
    # cursor's filter fingerprint and lose sessions at the moving boundary.
    local window now_iso since until page_limit
    now_iso=$(session_now_iso) || return 1
    if ! window=$(acfs_session_jq -ecn --arg now "$now_iso" --arg days "$days" --arg limit "$limit" '
        ($limit | tonumber) as $limit |
        if $limit > 10000 then error("--limit must not exceed 10000 sessions") else . end |
        ($now | fromdateiso8601) as $now_epoch |
        {since: (($now_epoch - ($days | tonumber) * 86400) | todateiso8601),
         until: $now, page_limit: ([1000, ([100, $limit] | max)] | min)}
    '); then
        log_error "Unable to construct session search window or limit"
        return 1
    fi
    since=$(acfs_session_jq -r '.since' <<< "$window") || return 1
    until=$(acfs_session_jq -r '.until' <<< "$window") || return 1
    page_limit=$(acfs_session_jq -r '.page_limit' <<< "$window") || return 1

    # Fetch metadata rather than full transcripts. CASS limits message hits;
    # ACFS limits distinct sessions, so those two limits must be independent.
    # A provider store can contain multiple canonical conversations. Retain
    # all three coordinates required by CASS canonical transcript reads.
    local cass_args=("search" "*" "--limit" "$page_limit" "--since" "$since" "--until" "$until"
        "--json" "--robot-meta" "--fields" "source_path,source_id,conversation_id,agent,workspace,created_at,title")

    if [[ -n "$agent" ]]; then
        cass_args+=("--agent" "$agent")
    fi

    local response listing cursor="" pages=0 done_listing=false
    local state='{"sessions":[],"seen":{},"path_kinds":{},"cursors":{},"hits_scanned":0}'
    local cursor_args=()
    while [[ "$done_listing" != true ]]; do
        # A broken backend must not turn a discovery command into an endless
        # scan. Reaching this safety bound is an error, never a partial success.
        if [[ "$pages" -ge 1000 ]]; then
            log_error "Session discovery exceeded 1000 CASS pages; narrow --days or --agent"
            return 1
        fi
        # Capture status separately: a pipeline would hide CASS failures behind jq.
        if ! response=$(cass "${cass_args[@]}" "${cursor_args[@]}"); then
            log_error "Failed to query CASS"
            return 1
        fi
        pages=$((pages + 1))
        # Feed accumulated metadata through stdin, not argv (large result sets
        # otherwise hit the OS argument-size limit). Validate every page before
        # publishing anything, including pages after a successful first one.
        if ! state=$(acfs_session_jq -ecs --arg limit "$limit" '
            def optional_false: . == null or . == false;
            # jq builds using IEEE-754 numbers cannot safely distinguish IDs
            # beyond 2^53-1. Refuse them instead of merging rounded identities.
            def canonical_id:
                type == "number" and . >= 1 and . <= 9007199254740991 and . == floor;
            if length != 2 then error("expected one CASS response") else . end |
            .[0] as $state | .[1] |
            if type != "object" or has("error") or (.hits | type) != "array"
            then error("invalid CASS search response") else . end |
            if (._meta | type) != "object" or (._meta | has("next_cursor") | not)
            then error("missing CASS pagination metadata") else . end |
            if ((.budget == null or (.budget | type) == "object") and
                (.budget.timed_out | optional_false) and
                (._meta.timed_out | optional_false) and
                (._meta.partial_results | optional_false)) | not
            then error("incomplete CASS search response") else . end |
            if (._meta.next_cursor == null or
                (._meta.next_cursor | type == "string" and length > 0)) | not
            then error("invalid CASS pagination cursor") else . end |
            if all(.hits[];
                type == "object" and
                (.source_path | type == "string" and test("\\S")) and
                (.agent | type == "string" and test("\\S")) and
                (.workspace | type == "string") and
                (.source_id == null or (.source_id | type == "string" and length > 0)) and
                (.conversation_id == null or (.conversation_id | canonical_id)) and
                (.title == null or (.title | type == "string")) and
                (.created_at == null or (.created_at | type == "number"))) | not
            then error("invalid CASS search hit") else . end |
            . as $page |
            reduce .hits[] as $hit ($state;
                ($hit.source_id // "local") as $source |
                (if $hit.conversation_id == null then "source_path" else "canonical" end) as $kind |
                ([$source, $hit.agent, $hit.source_path] | tojson) as $path_key |
                (if $kind == "canonical" then [$kind, $source, $hit.conversation_id]
                 else [$kind, $source, $hit.agent, $hit.source_path] end | tojson) as $key |
                if .path_kinds[$path_key] != null and .path_kinds[$path_key] != $kind
                then error("ambiguous CASS session identity: mixed canonical and path-only hits")
                elif (.seen | has($key)) then
                    .sessions[.seen[$key]] as $existing |
                    if $existing.source_path != $hit.source_path or
                       $existing.agent != $hit.agent or $existing.workspace != $hit.workspace
                    then error("conflicting CASS session identity metadata") else . end
                elif (.sessions | length) >= ($limit | tonumber)
                then . else
                    .path_kinds[$path_key] = $kind |
                    .seen[$key] = (.sessions | length) |
                    .sessions += [{source_path: $hit.source_path,
                        source_id: $source, conversation_id: $hit.conversation_id,
                        identity_kind: $kind, agent: $hit.agent,
                        workspace: $hit.workspace, created_at: $hit.created_at,
                        title: ($hit.title // "")}]
                end) |
            .hits_scanned += ($page.hits | length) |
            .next_cursor = $page._meta.next_cursor |
            .done = ((.sessions | length) >= ($limit | tonumber) or .next_cursor == null) |
            if .done then .
            elif .cursors[.next_cursor] == true then error("CASS pagination cursor cycle")
            else .cursors[.next_cursor] = true end
        ' <<< "$state"$'\n'"$response"); then
            log_error "Invalid or incomplete JSON search results from CASS"
            return 1
        fi
        done_listing=$(acfs_session_jq -r '.done' <<< "$state") || return 1
        if [[ "$done_listing" != true ]]; then
            cursor=$(acfs_session_jq -r '.next_cursor' <<< "$state") || return 1
            cursor_args=("--cursor" "$cursor")
        fi
    done

    if ! listing=$(acfs_session_jq -e --arg days "$days" --arg limit "$limit" --arg agent "$agent" \
        --arg since "$since" --arg until "$until" --argjson pages "$pages" '
        {sessions: .sessions, total: (.sessions | length),
         by_agent: (.sessions | group_by(.agent) | map({agent: .[0].agent, count: length})),
         by_workspace: (.sessions | group_by(.workspace) | map({workspace: .[0].workspace, count: length})),
         query_info: {days: ($days | tonumber), agent: $agent,
                      limit: ($limit | tonumber), limit_unit: "sessions", offset: 0,
                      since: $since, until: $until, pages: $pages,
                      hits_scanned: .hits_scanned, exhausted: (.next_cursor == null)}}
    ' <<< "$state"); then
        log_error "Failed to assemble session listing"
        return 1
    fi

    if [[ "$output_json" == "true" ]]; then
        printf '%s\n' "$listing"
    else
        acfs_session_jq -r '
            "Recent Sessions (last \(.query_info.days) days):",
            (if .total == 0 then "  No matching sessions found." else
                (.sessions[] | "  \(.agent | @json) | \(.workspace | @json) | \(.source_path | @json) | source=\(.source_id | @json) | conversation=\(.conversation_id // "unavailable")"),
                "", "  By Agent (listed sessions):",
                (.by_agent[] | "    \(.agent | @json): \(.count) sessions"),
                "  Workspaces (listed sessions):",
                (.by_workspace[] | "    \(.workspace | @json): \(.count) sessions")
             end),
            "  Listed Sessions: \(.total)",
            "  Limit: \(.query_info.limit) distinct sessions; scanned \(.query_info.hits_scanned) matching hits across \(.query_info.pages) pages.",
            "Canonical CASS reads require source_path, source_id and conversation_id together.",
            "For path-only entries, verify the source before exporting a provider file."
        ' <<< "$listing"
    fi
}

# Read CASS's canonical archive without opening a provider history file.
# Python's standard library keeps paging, UTF-8 offsets, subprocess deadlines,
# and pipe byte limits independent of the caller's shell settings. CASS page
# transactions are independent; exported provenance never claims a snapshot.
acfs_session_cass_archive() {
    local python_bin="" cass_bin=""
    python_bin="$(acfs_session_system_binary_path python3 2>/dev/null || true)"
    cass_bin="$(type -P cass 2>/dev/null || true)"
    if [[ -z "$python_bin" || -z "$cass_bin" ]]; then
        log_error "Canonical session export requires python3 and a CASS executable"
        return 1
    fi
    "$python_bin" -I - "$cass_bin" "$@" <<'PY'
import datetime
import hashlib
import json
import os
import re
import selectors
import signal
import subprocess
import sys
import time

CASS, MODE, *ARGS = sys.argv[1:]
MAX_CONTENT = 32 * 1024 * 1024
MAX_PAGES = 1024
MAX_INTEGER = 9007199254740991  # Preserve integers through the jq import pipeline.
deadline = time.monotonic() + 120


def require(condition, message):
    if not condition:
        raise ValueError(message)


def integer(value, minimum=0, maximum=MAX_INTEGER):
    return type(value) is int and minimum <= value <= maximum


def text(value, label, maximum=16384):
    require(isinstance(value, str) and value.strip() and "\0" not in value,
            "Invalid " + label)
    require(len(value.encode("utf-8")) <= maximum, label + " is too long")
    return value


def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        require(key not in obj, "Duplicate JSON key in CASS response")
        obj[key] = value
    return obj


def invalid_constant(_value):
    raise ValueError("Non-finite JSON number in CASS response")


def decode(raw):
    return json.loads(raw, object_pairs_hook=unique_object,
                      parse_constant=invalid_constant)


def run_cass(arguments, stdout_limit=2 * 1024 * 1024):
    # Drain both pipes with a byte cap. communicate() alone would buffer an
    # unbounded response before it could be rejected. Kill the process group
    # on failure so a timed-out one-shot cannot leave a reader behind.
    end = min(deadline, time.monotonic() + 15)
    require(end > time.monotonic(), "CASS export exceeded its 120-second budget")
    process = subprocess.Popen([CASS, *arguments], stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               start_new_session=True)
    output = {"stdout": bytearray(), "stderr": bytearray()}
    selector = selectors.DefaultSelector()
    selector.register(process.stdout, selectors.EVENT_READ, "stdout")
    selector.register(process.stderr, selectors.EVENT_READ, "stderr")
    completed = False
    try:
        while selector.get_map():
            remaining = end - time.monotonic()
            require(remaining > 0, "CASS request exceeded its time budget")
            for key, _events in selector.select(remaining):
                chunk = os.read(key.fd, 65536)
                if not chunk:
                    selector.unregister(key.fileobj)
                    continue
                target = output[key.data]
                target.extend(chunk)
                limit = stdout_limit if key.data == "stdout" else 128 * 1024
                require(len(target) <= limit, "CASS response exceeded its byte budget")
        remaining = end - time.monotonic()
        require(remaining > 0, "CASS request exceeded its time budget")
        status = process.wait(timeout=remaining)
        require(status == 0, "CASS request failed (exit " + str(status) +
                "); canonical export requires CASS transcript support")
        decoded = bytes(output["stdout"]).decode("utf-8")
        completed = True
        return decoded
    finally:
        selector.close()
        if not completed:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        process.wait()
        process.stdout.close()
        process.stderr.close()


def context(database, directory):
    database = database or os.environ.get("CASS_DB_PATH", "")
    if not database and "CASS_DB_PATH" not in os.environ:
        # CASS loads the nearest .env before parsing options. Its passive path
        # docs do not expose a DB override from that file. Refuse ambiguity
        # instead of silently selecting a different archive; never source it.
        parent = os.getcwd()
        while True:
            candidate = os.path.join(parent, ".env")
            if os.path.exists(candidate):
                require(os.path.isfile(candidate) and os.path.getsize(candidate) <= 65536,
                        "Cannot inspect CASS .env defaults; supply --cass-db")
                with open(candidate, "rb") as stream:
                    dotenv = stream.read(65537)
                require(len(dotenv) <= 65536 and not re.search(
                    rb"(?m)^\s*(?:export\s+)?CASS_DB_PATH\s*=", dotenv),
                    "CASS_DB_PATH is set in .env; export it or supply --cass-db")
                break
            above = os.path.dirname(parent)
            if above == parent:
                break
            parent = above
    if not database and not directory:
        # This passive documentation command uses CASS's own platform/env
        # defaults without status/health maintenance or opening an archive.
        paths = run_cass(["--nowrap", "robot-docs", "paths"], 65536)
        defaults = {}
        for line in paths.splitlines():
            for key, prefix in (("directory", "  data dir default: "),
                                ("database", "  db path default: ")):
                if line.startswith(prefix):
                    require(key not in defaults, "Ambiguous CASS default paths")
                    defaults[key] = line[len(prefix):]
        require(set(defaults) == {"directory", "database"},
                "Cannot resolve CASS defaults; supply --cass-db or --cass-data-dir")
        database, directory = defaults["database"], defaults["directory"]
    elif not database:
        database = os.path.join(directory, "agent_search.db")
    elif not directory:
        directory = os.path.dirname(os.path.abspath(database))
    return {"db": os.path.abspath(text(database, "CASS database path")),
            "data_dir": os.path.abspath(text(directory, "CASS data directory"))}


def cursor_value(value):
    require(isinstance(value, dict) and
            set(value) == {"message_id", "message_index", "byte_offset", "content_bytes"},
            "Invalid CASS transcript cursor")
    require(integer(value["message_id"], 1) and integer(value["message_index"], 1)
            and integer(value["byte_offset"], 0, MAX_CONTENT) and
            (value["content_bytes"] is None or
             integer(value["content_bytes"], value["byte_offset"], MAX_CONTENT)),
            "Invalid CASS transcript cursor coordinates")
    return value


def export(ctx, source_path, source_id, conversation, agent):
    text(source_path, "source path")
    text(source_id, "source ID")
    require(conversation.isascii() and conversation.isdecimal(),
            "Conversation ID must be a positive integer")
    conversation = int(conversation)
    require(integer(conversation, 1), "Conversation ID exceeds the exact JSON integer range")
    agent = text(agent or "unknown", "agent label", 128)
    if agent == "claude_code":
        agent = "claude-code"
    selection = {"source_path": source_path, "source_id": source_id,
                 "conversation_id": conversation}
    messages, seen_ids, seen_cursors = [], set(), set()
    cursor, pending = None, None
    content_bytes, last_index = 0, 0
    for page_number in range(1, MAX_PAGES + 1):
        request = {**selection, "limit": 32, "cursor": cursor}
        response = decode(run_cass([
            "serve", "--db", ctx["db"], "--data-dir", ctx["data_dir"],
            "--request-timeout-ms", "10000", "--transcript",
            json.dumps(request, ensure_ascii=True, separators=(",", ":"))]))
        require(isinstance(response, dict) and response.get("ok") is True and
                type(response.get("id")) is int and response["id"] == 1 and
                "error" not in response,
                "Invalid CASS transcript response")
        page = response.get("result")
        require(isinstance(page, dict), "Missing CASS transcript page")
        require(all(page.get(key) == value for key, value in selection.items()) and
                integer(page.get("conversation_id"), 1),
                "CASS returned a different conversation")
        require(page.get("content_source") == "canonical_archive" and
                page.get("content_scope") == "message_byte_ranges" and
                page.get("snapshot_policy") == "one_archive_read_transaction_per_page" and
                page.get("cross_page_snapshot") is False and
                page.get("cursor_validation") == "message_identity_and_length_only" and
                page.get("preview_only") is False and
                page.get("maintenance_performed") is False,
                "Unsupported CASS transcript provenance")
        chunks = page.get("messages")
        require(isinstance(chunks, list) and len(chunks) <= 32 and
                integer(page.get("count"), 0, 32) and page["count"] == len(chunks) and
                type(page.get("limit")) is int and page["limit"] == 32,
                "Invalid CASS transcript page size")
        if cursor is not None:
            require(bool(chunks) and isinstance(chunks[0], dict) and
                    all(chunks[0].get(key) == cursor[key]
                        for key in ("message_id", "message_index", "byte_offset")) and
                    (cursor["content_bytes"] is None or
                     chunks[0].get("message_content_bytes") == cursor["content_bytes"]),
                    "CASS cursor anchor changed")
        page_bytes = 0
        for chunk in chunks:
            require(isinstance(chunk, dict), "Invalid CASS transcript chunk")
            mid, index = chunk.get("message_id"), chunk.get("message_index")
            start, end = chunk.get("byte_offset"), chunk.get("end_byte_offset")
            total, size = chunk.get("message_content_bytes"), chunk.get("content_bytes")
            body, role = chunk.get("content"), chunk.get("role")
            require(integer(mid, 1) and integer(index, 1) and
                    integer(total, 0, MAX_CONTENT) and integer(start, 0, total) and
                    integer(end, start, total) and integer(size, 0, 32768) and
                    isinstance(body, str), "Invalid CASS message coordinates")
            text(role, "message role", 128)
            require(len(body.encode("utf-8")) == size == end - start,
                    "Noncontiguous CASS message bytes")
            complete = end == total
            require(chunk.get("message_complete") is complete and
                    chunk.get("partial_message") is (start != 0 or not complete) and
                    (complete or size > 0), "Invalid CASS message completion")
            if pending is None:
                require(start == 0 and index > last_index and mid not in seen_ids,
                        "Duplicate or out-of-order CASS message")
                seen_ids.add(mid)
                pending = {"message_id": mid, "message_index": index, "role": role,
                           "total": total, "size": 0, "parts": []}
            require((mid, index, role, total, start) ==
                    (pending["message_id"], pending["message_index"], pending["role"],
                     pending["total"], pending["size"]),
                    "CASS message changed during paging")
            pending["parts"].append(body)
            pending["size"] = end
            page_bytes += size
            content_bytes += size
            require(content_bytes <= MAX_CONTENT, "CASS transcript exceeds 32 MiB")
            if complete:
                messages.append({"message_id": mid, "message_index": index,
                                 "role": role, "content": "".join(pending["parts"])})
                last_index, pending = index, None
        require(integer(page.get("content_bytes"), 0, 32768) and
                page["content_bytes"] == page_bytes, "Invalid CASS page byte count")
        finished, following = page.get("end_of_conversation"), page.get("next_cursor")
        require(type(finished) is bool, "Invalid CASS end-of-conversation marker")
        if finished:
            require(following is None and pending is None,
                    "CASS ended with an incomplete message")
            break
        require(bool(chunks), "CASS returned an empty continuation page")
        following = cursor_value(following)
        if pending is not None:
            require(following == {"message_id": pending["message_id"],
                                 "message_index": pending["message_index"],
                                 "byte_offset": pending["size"],
                                 "content_bytes": pending["total"]},
                    "CASS continuation skips message bytes")
        else:
            require(following["byte_offset"] == 0 and following["content_bytes"] is None
                    and following["message_index"] > last_index and
                    following["message_id"] not in seen_ids,
                    "CASS continuation repeats a completed message")
        cursor_key = tuple(following[key] for key in
                           ("message_id", "message_index", "byte_offset", "content_bytes"))
        require(cursor_key not in seen_cursors, "CASS repeated a transcript cursor")
        seen_cursors.add(cursor_key)
        cursor = following
    else:
        raise ValueError("CASS transcript exceeds the 1024-page budget")
    dialogue = [{"role": item["role"], "content": item["content"]}
                for item in messages if item["role"] in ("user", "assistant")]
    identity = json.dumps([ctx["db"], source_path, source_id, conversation],
                          ensure_ascii=True, separators=(",", ":")).encode("utf-8")
    return {
        "schema_version": 1,
        "exported_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "session_id": "cass-" + hashlib.sha256(identity).hexdigest()[:32],
        "agent": agent,
        "summary": "Canonical CASS conversation " + str(conversation),
        "stats": {"turns": len(dialogue), "canonical_messages": len(messages)},
        "sanitized_transcript": dialogue,
        "canonical_transcript": messages,
        "source": {
            **selection, "backend": "cass", "content_source": "canonical_archive",
            "db_path": ctx["db"], "data_dir": ctx["data_dir"],
            "agent_label_source": "caller" if agent != "unknown" else "unavailable",
            "pages": page_number, "retrieved_content_bytes": content_bytes,
            "snapshot_policy": "one_archive_read_transaction_per_page",
            "cross_page_snapshot": False,
            "cursor_validation": "message_identity_and_length_only",
            "preview_only": False, "maintenance_performed": False,
        },
    }


try:
    ctx = context(ARGS[0], ARGS[1])
    if MODE == "context":
        result = ctx
    elif MODE == "sessions":
        result = decode(run_cass(["--db", ctx["db"], "sessions", "--data-dir",
                                 ctx["data_dir"], "--workspace", ARGS[2],
                                 "--limit", ARGS[3], "--json"]))
    elif MODE == "export":
        result = export(ctx, *ARGS[2:])
    else:
        raise ValueError("Unknown CASS archive operation")
    print(json.dumps(result, ensure_ascii=True, separators=(",", ":"), allow_nan=False))
except (ValueError, KeyError, IndexError, OSError, subprocess.SubprocessError,
        RecursionError) as error:
    print("Canonical CASS operation failed: " + str(error), file=sys.stderr)
    sys.exit(1)

PY
}


# Get canonical session details for a specific workspace.
# Usage: get_workspace_sessions <workspace_path> [limit] [cass_db] [cass_data_dir]
get_workspace_sessions() {
    local workspace="${1:-}"
    local limit="${2:-10}"
    local cass_db="${3:-}" cass_data_dir="${4:-}"
    local response=""

    if [[ -z "$workspace" ]]; then
        log_error "Workspace path required"
        return 1
    fi
    if [[ ! "$limit" =~ ^[0-9]+$ ]] || [[ ! "$limit" =~ [1-9] ]] || [[ "$limit" -gt 10000 ]]; then
        log_error "Workspace session limit must be an integer from 1 to 10000"
        return 1
    fi
    if [[ $# -gt 4 ]]; then
        log_error "Unexpected workspace session argument: ${5}"
        return 1
    fi
    if ! check_cass_installed; then
        log_error "CASS not installed"
        return 1
    fi
    check_session_deps || return 1

    # CASS has a first-class session enumeration surface. Do not approximate
    # workspace sessions with wildcard message hits: one conversation can have
    # many messages, and provider stores may contain multiple conversations.
    if [[ -n "$cass_db" || -n "$cass_data_dir" ]]; then
        response=$(acfs_session_cass_archive sessions "$cass_db" "$cass_data_dir" "$workspace" "$limit") || return 1
    elif ! response=$(cass sessions --workspace "$workspace" --limit "$limit" --json); then
        log_error "Failed to list CASS sessions for workspace: $workspace"
        return 1
    fi
    if ! acfs_session_jq -es '
        if length != 1 then false else .[0] |
        type == "object" and (has("error") | not) and
        (.sessions | type == "array") and
        all(.sessions[];
            type == "object" and
            (.path | type == "string" and test("\\S") and (index("\u0000") | not)) and
            (.agent | type == "string" and test("\\S") and (index("\u0000") | not)) and
            (.workspace == null or (.workspace | type == "string")) and
            (.source_id == null or (.source_id | type == "string" and test("\\S") and (index("\u0000") | not))) and
            (.conversation_id == null or
                ((.conversation_id | type == "number" and . > 0 and . <= 9007199254740991 and . == floor) and
                 (.source_id | type == "string" and test("\\S")))))
        end
    ' <<< "$response" >/dev/null; then
        log_error "Invalid JSON session results from CASS"
        return 1
    fi

    printf '%s\n' "$response"
}

# ============================================================
# SESSION EXPORT
# ============================================================

acfs_session_validate_export_destination() {
    local session_path="$1" output_file="$2"
    local source_kind="${3:-file}" realpath_bin="" source_name="" output_name=""

    if [[ -L "$output_file" ]] || { [[ -e "$output_file" ]] && [[ ! -f "$output_file" ]]; }; then
        log_error "Refusing unsafe session export destination (expected a regular file): $output_file"
        return 1
    fi
    if [[ "$session_path" -ef "$output_file" ]]; then
        log_error "Refusing to overwrite source session history: $output_file"
        return 1
    fi
    if [[ "$source_kind" == canonical ]]; then
        realpath_bin="$(acfs_session_system_binary_path realpath 2>/dev/null || true)"
        if [[ -z "$realpath_bin" ]] ||
            ! source_name=$("$realpath_bin" -m -- "$session_path") ||
            ! output_name=$("$realpath_bin" -m -- "$output_file"); then
            log_error "Failed to check canonical session export destination"
            return 1
        fi
        if [[ "$source_name" == "$output_name" ]]; then
            log_error "Refusing to overwrite source session history: $output_file"
            return 1
        fi
    fi
    return 0
}

acfs_session_validate_archive_destination() {
    local database="$1" output_file="$2" suffix=""
    for suffix in "" -wal -shm -journal; do
        acfs_session_validate_export_destination "${database}${suffix}" "$output_file" canonical || return 1
    done
}

# Publish only complete, sanitized bytes. Pin the source and staged input before
# changing directories, then stage on the destination filesystem so a failed
# cross-device move can never fall back to truncating an existing output file.
# The subshell keeps its descriptors, working directory, and cleanup trap local.
acfs_session_publish_export() (
    local staged_path="$1" session_path="$2" output_file="$3"
    local source_kind="${4:-file}" source_guard=""
    local cass_db="${5:-}"
    local output_dir="${output_file%/*}" output_name="${output_file##*/}"
    local staged_fd session_fd tmp_publish="" mv_bin=""

    if [[ -z "$output_name" || "$output_name" == . || "$output_name" == .. ]]; then
        log_error "Refusing unsafe session export destination (expected a file path): $output_file"
        return 1
    fi
    [[ "$output_dir" != "$output_file" ]] || output_dir=.
    [[ -n "$output_dir" ]] || output_dir=/
    if [[ ! -f "$staged_path" || -L "$staged_path" ]] ||
        ! exec {staged_fd}<"$staged_path"; then
        log_error "Failed to open session export for publication"
        return 1
    fi
    if [[ "$source_kind" == canonical ]]; then
        source_guard="$session_path"
        [[ "$source_guard" == /* ]] || source_guard="$PWD/$source_guard"
    else
        if ! exec {session_fd}<"$session_path"; then
            log_error "Failed to open session export for publication"
            return 1
        fi
        source_guard="/dev/fd/$session_fd"
    fi
    if ! cd -P -- "$output_dir"; then
        log_error "Failed to write exported session to: $output_file"
        return 1
    fi
    acfs_session_validate_export_destination "$source_guard" "./$output_name" "$source_kind" || return 1
    if [[ -n "$cass_db" ]]; then
        acfs_session_validate_archive_destination "$cass_db" "./$output_name" || return 1
    fi

    mv_bin="$(acfs_session_system_binary_path mv 2>/dev/null || true)"
    if [[ -z "$mv_bin" ]]; then
        log_error "mv is required to publish session exports but not installed"
        return 1
    fi
    tmp_publish=$(mktemp './.acfs-session-export.XXXXXX') || {
        log_error "Failed to stage exported session in: $output_dir"
        return 1
    }
    trap 'acfs_session_remove_temp_files "$tmp_publish"' EXIT
    if ! cat <&"$staged_fd" > "$tmp_publish"; then
        log_error "Failed to stage exported session to: $output_file"
        return 1
    fi
    acfs_session_validate_export_destination "$source_guard" "./$output_name" "$source_kind" || return 1
    if [[ -n "$cass_db" ]]; then
        acfs_session_validate_archive_destination "$cass_db" "./$output_name" || return 1
    fi
    # -T treats the destination as one file even if it becomes a directory.
    # rename replaces a final symlink rather than following it; never retry by
    # opening the destination for writing after a publication failure.
    if ! "$mv_bin" -T -- "$tmp_publish" "./$output_name"; then
        log_error "Failed to write exported session to: $output_file"
        return 1
    fi
    tmp_publish=""
)

# Export a provider file or an exact canonical conversation with sanitization.
# Canonical selection requires --source-id and --conversation-id together;
# --cass-db/--cass-data-dir override archive defaults and --agent labels it.
# Usage: export_session <session_path> [--format json|markdown] [--no-sanitize] [--output FILE]
# Returns: Exported content to stdout (or file if --output specified)
export_session() {
    local session_path=""
    local format="json"
    local sanitize=true
    local output_file=""
    local status=0
    local source_id="" conversation_id="" agent="" cass_db="" cass_data_dir=""
    local source_kind="file"
    local context=""

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --format)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--format requires a value (json or markdown)"
                    return 1
                fi
                format="$2"
                shift 2
                ;;
            --no-sanitize)
                sanitize=false
                shift
                ;;
            --source-id|--conversation-id|--agent|--cass-db|--cass-data-dir)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "$1 requires a value"
                    return 1
                fi
                case "$1" in
                    --source-id) source_id="$2" ;;
                    --conversation-id) conversation_id="$2" ;;
                    --agent) agent="$2" ;;
                    --cass-db) cass_db="$2" ;;
                    --cass-data-dir) cass_data_dir="$2" ;;
                esac
                shift 2
                ;;
            --output|-o)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--output requires a file path"
                    return 1
                fi
                output_file="$2"
                shift 2
                ;;
            -*)
                # An unknown option used to be warned about and skipped while
                # the export still ran (and could overwrite --output). The
                # `acfs session` dispatcher answers -h/--help before this.
                log_error "Unknown option: $1"
                log_info "Usage: export_session <session_path> [--format json|markdown] [--no-sanitize] [--output FILE]"
                return 1
                ;;
            *)
                if [[ -n "$session_path" ]]; then
                    log_error "Only one source session may be exported at a time"
                    return 1
                fi
                session_path="$1"
                shift
                ;;
        esac
    done

    # Validate session path
    if [[ -z "$session_path" ]]; then
        log_error "Session path required"
        log_info "Usage: export_session <session_path> [--format json|markdown]"
        log_info "Find sessions with: cass search \"<query>\" or list_sessions"
        return 1
    fi

    if [[ -n "$source_id" || -n "$conversation_id" ]]; then
        if [[ -z "$source_id" || ! "$conversation_id" =~ ^[1-9][0-9]*$ || ${#conversation_id} -gt 16 ]]; then
            log_error "Canonical export requires --source-id and a positive --conversation-id together"
            return 1
        fi
        source_kind="canonical"
        check_session_deps || return 1
    elif [[ -n "$cass_db" || -n "$cass_data_dir" || -n "$agent" ]]; then
        log_error "Archive options require --source-id and --conversation-id"
        return 1
    elif [[ ! -f "$session_path" ]]; then
        log_error "Session file not found: $session_path"
        return 1
    fi

    case "$format" in
        json|markdown) ;;
        *)
            log_error "Unsupported export format: $format (expected json or markdown)"
            return 1
            ;;
    esac

    if [[ -n "$output_file" ]]; then
        acfs_session_validate_export_destination "$session_path" "$output_file" "$source_kind" || return 1
    fi

    # Check CASS is installed
    if ! check_cass_installed; then
        log_error "CASS not installed"
        return 1
    fi

    if [[ "$source_kind" == canonical ]]; then
        context=$(acfs_session_cass_archive context "$cass_db" "$cass_data_dir") || return 1
        cass_db=$(acfs_session_jq -er '.db + "."' <<< "$context") || return 1
        cass_db=${cass_db%.}
        cass_data_dir=$(acfs_session_jq -er '.data_dir + "."' <<< "$context") || return 1
        cass_data_dir=${cass_data_dir%.}
        if [[ -n "$output_file" ]]; then
            acfs_session_validate_archive_destination "$cass_db" "$output_file" || return 1
        fi
    fi

    # Use a temp file for the export to handle large sessions efficiently
    local tmp_export
    tmp_export=$(mktemp "${TMPDIR:-/tmp}/acfs_session_export.XXXXXX" 2>/dev/null) || {
        log_error "Failed to create temp file for session export"
        return 1
    }
    local tmp_sanitized=""
    tmp_sanitized=$(mktemp "${TMPDIR:-/tmp}/acfs_session_render.XXXXXX" 2>/dev/null) || {
        acfs_session_remove_temp_files "$tmp_export"
        log_error "Failed to create private temp file for session rendering"
        return 1
    }

    # Canonical content is always JSON until validation and sanitization finish.
    # A failed page cannot publish a prefix of an otherwise valid conversation.
    if [[ "$source_kind" == canonical ]]; then
        if ! acfs_session_cass_archive export "$cass_db" "$cass_data_dir" "$session_path" \
            "$source_id" "$conversation_id" "$agent" > "$tmp_export"; then
            status=1
        fi
    elif ! cass export "$session_path" --format "$format" > "$tmp_export" 2>/dev/null; then
        log_error "Failed to export session: $session_path"
        status=1
    fi
    if [[ "$status" -eq 0 && ! -s "$tmp_export" ]]; then
        log_error "Exported session is empty: $session_path"
        status=1
    elif [[ "$status" -eq 0 && "$sanitize" == "true" ]]; then
        if [[ "$format" == "json" || "$source_kind" == canonical ]]; then
            # In-place JSON sanitization
            if ! sanitize_session_export "$tmp_export"; then
                log_error "Sanitization failed; refusing to output unsanitized export"
                status=1
            fi
        else
            # Text-based sanitization (stream through sed to new temp file)
            if sanitize_content "$tmp_export" > "$tmp_sanitized"; then
                if ! mv -- "$tmp_sanitized" "$tmp_export"; then
                    acfs_session_remove_temp_files "$tmp_sanitized"
                    log_error "Sanitization failed; refusing to output unsanitized export"
                    status=1
                fi
            else
                acfs_session_remove_temp_files "$tmp_sanitized"
                log_error "Sanitization failed; refusing to output unsanitized export"
                status=1
            fi
        fi
    fi

    # Private keys are never exportable, even when the caller explicitly disables
    # the broader token sanitizer. This postcondition catches redactor drift and
    # prevents --no-sanitize from becoming a private-key exfiltration switch.
    if [[ "$status" -eq 0 ]] && ! acfs_session_assert_no_private_key_material "$tmp_export"; then
        status=1
    fi

    if [[ "$status" -eq 0 && "$source_kind" == canonical && "$format" == markdown ]]; then
        if ! acfs_session_jq -r '
            "# Session: \(.session_id)\n",
            "Agent: \(.agent | @json)  ",
            "Source: \(.source.source_id | @json) / conversation \(.source.conversation_id)  ",
            "Path: \(.source.source_path | @json)\n",
            "Canonical transcript; pages are separate archive reads, not one immutable snapshot.\n",
            (.canonical_transcript[] | "## \(.role | @json) (message \(.message_index))\n\n\(.content)\n")
        ' "$tmp_export" > "$tmp_sanitized" || ! mv -- "$tmp_sanitized" "$tmp_export"; then
            log_error "Failed to render canonical session as Markdown"
            status=1
        fi
    fi

    if [[ "$status" -eq 0 && -n "$output_file" ]]; then
        if ! acfs_session_publish_export "$tmp_export" "$session_path" "$output_file" "$source_kind" "$cass_db"; then
            status=1
        fi
        if [[ "$status" -eq 0 ]]; then
            log_success "Exported to: $output_file"
        fi
    elif [[ "$status" -eq 0 ]]; then
        if ! cat "$tmp_export"; then
            log_error "Failed to stream exported session output"
            status=1
        fi
    fi

    acfs_session_remove_temp_files "$tmp_export" "$tmp_sanitized"
    return "$status"
}

# Find and export the most recent session in a workspace.
# Usage: export_recent_session [workspace] [json|markdown] [--cass-db FILE] [--cass-data-dir DIR]
export_recent_session() {
    local workspace="${1:-$(pwd)}"
    local format="${2:-json}"
    local response="" recent_session=""
    local context="" cass_db="" cass_data_dir="" source_id="" conversation_id="" agent=""

    if [[ $# -ge 2 ]]; then shift 2; else shift "$#"; fi
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --cass-db|--cass-data-dir)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "$1 requires a path"
                    return 1
                fi
                if [[ "$1" == --cass-db ]]; then cass_db="$2"; else cass_data_dir="$2"; fi
                shift 2
                ;;
            *)
                log_error "Unexpected recent-session export argument: $1"
                return 1
                ;;
        esac
    done
    case "$format" in
        json|markdown) ;;
        *)
            log_error "Unsupported export format: $format (expected json or markdown)"
            return 1
            ;;
    esac

    check_session_deps || return 1
    # Resolve once, so discovery and canonical export cannot select different
    # databases through defaults or environment overrides. No status maintenance.
    context=$(acfs_session_cass_archive context "$cass_db" "$cass_data_dir") || return 1
    cass_db=$(acfs_session_jq -er '.db + "."' <<< "$context") || return 1
    cass_db=${cass_db%.}
    cass_data_dir=$(acfs_session_jq -er '.data_dir + "."' <<< "$context") || return 1
    cass_data_dir=${cass_data_dir%.}

    # Use CASS's native session ordering, not the first wildcard message hit.
    response=$(get_workspace_sessions "$workspace" 1 "$cass_db" "$cass_data_dir") || return 1
    if ! recent_session=$(acfs_session_jq -er '
        if (.sessions | length) == 0 then empty
        else .sessions[0].path + "." end
    ' <<< "$response"); then
        log_error "No sessions found for workspace: $workspace"
        return 1
    fi
    recent_session=${recent_session%.}

    conversation_id=$(acfs_session_jq -r '.sessions[0].conversation_id // empty' <<< "$response") || return 1
    if [[ -n "$conversation_id" ]]; then
        source_id=$(acfs_session_jq -er '.sessions[0].source_id + "."' <<< "$response") || return 1
        agent=$(acfs_session_jq -er '.sessions[0].agent + "."' <<< "$response") || return 1
        export_session "$recent_session" --format "$format" --source-id "${source_id%.}" \
            --conversation-id "$conversation_id" --agent "${agent%.}" \
            --cass-db "$cass_db" --cass-data-dir "$cass_data_dir"
    else
        # Older CASS versions have path-only entries. Retain local-file export
        # for those; never silently discard canonical coordinates when present.
        export_session "$recent_session" --format "$format"
    fi
}

# Shared text projection for CASS exports and native Codex conversion. Keep
# provider parsing in one place so importing and resuming preserve the same
# conversational messages. Tool payloads and reasoning are not dialogue.
acfs_session_transcript_jq_defs() {
    cat <<'JQ'
def transcript_text:
    if . == null then ""
    elif type == "string" then .
    elif type == "array" then
        map(if type == "string" then .
            elif type != "object" then error("invalid transcript content block")
            elif (.type == null or .type == "text" or .type == "input_text" or .type == "output_text") then
                if (.text | type) == "string" then .text else error("invalid transcript text") end
            else "" end) | join("")
    else error("invalid transcript content") end;

def transcript_timestamp:
    if . == null then "" elif type == "string" then .
    else error("invalid transcript timestamp") end;

def single_session_id:
    unique | if length == 1 and (.[0] | type == "string" and test("\\S")) then .[0]
    else error("expected exactly one source session ID") end;

def codex_session_id:
    [.[] | select(.type == "session_meta") | .payload.id] | single_session_id;

def codex_messages:
    reduce .[] as $entry ({messages: [], mirror: null};
        if $entry.type == "event_msg" and
           ($entry.payload.type == "task_started" or $entry.payload.type == "task_complete" or
            $entry.payload.type == "turn_started" or $entry.payload.type == "turn_complete") then
            .mirror = null
        else
            (if $entry.type == "event_msg" and
                ($entry.payload.type == "user_message" or $entry.payload.type == "agent_message") then
                {role: (if $entry.payload.type == "user_message" then "user" else "assistant" end),
                 content: ($entry.payload.message | transcript_text),
                 timestamp: ($entry.timestamp | transcript_timestamp), encoding: "event"}
             elif $entry.type == "response_item" and
                  ($entry.payload.type == null or $entry.payload.type == "message") and
                  ($entry.payload.role == "user" or $entry.payload.role == "assistant") then
                {role: $entry.payload.role, content: ($entry.payload.content | transcript_text),
                 timestamp: ($entry.timestamp | transcript_timestamp), encoding: "response"}
             else null end) as $message |
            if $message == null or $message.content == "" then .
            # Pair adjacent event/response representations, never globally
            # unique() message text: genuine repeated turns must survive.
            elif .mirror != null and .mirror.encoding != $message.encoding and
                 .mirror.role == $message.role and .mirror.content == $message.content then
                .mirror = null
            else .messages += [($message | del(.encoding))] | .mirror = $message end
        end) | .messages;
JQ
}

# Convert a single supported CASS export to our schema format. The caller must
# sanitize this projection before publishing it (import_session does so).
# Usage: convert_to_acfs_schema <cass.json | raw_json>
# Returns: ACFS-schema JSON to stdout
convert_to_acfs_schema() {
    local input="${1:-}"
    local agent_hint="${2:-}"
    if [[ -z "$input" ]]; then
        return 1
    fi

    check_session_deps || return 1
    case "$agent_hint" in
        claude_code) agent_hint="claude-code" ;;
        ""|unknown|claude-code|codex) ;;
        *) log_error "Unsupported CASS export agent hint: $agent_hint"; return 1 ;;
    esac

    local defs filter
    defs=$(acfs_session_transcript_jq_defs) || return 1
    filter="$(
        cat <<'JQ'
        if length != 1 then error("expected one CASS export document") else .[0] end |
        if type != "array" then error("expected a CASS record array")
        elif all(.[]; type == "object") | not then error("invalid CASS record") else . end |
        any(.[]; .type == "user" or .type == "assistant") as $claude |
        any(.[]; .type == "session_meta" or .type == "event_msg" or .type == "response_item") as $codex |
        if $claude == $codex then error("unrecognized or mixed CASS export formats") else . end |
        (if $claude then "claude-code" else "codex" end) as $agent |
        if $agent_hint != "" and $agent_hint != "unknown" and $agent_hint != $agent
        then error("CASS export agent hint conflicts with its records") else . end |
        (if $claude then
            [.[] | select(.type == "user" or .type == "assistant") | .sessionId] | single_session_id
         else codex_session_id end) as $id |
        (if $claude then
            [.[] | select(.type == "user" or .type == "assistant") |
             if .message.role != null and .message.role != .type
             then error("conflicting Claude message role") else . end |
             {role: .type, content: (.message.content | transcript_text),
              timestamp: (.timestamp | transcript_timestamp)} | select(.content != "")]
         else codex_messages end) as $messages |
        if ($messages | length) == 0 then error("source session has no conversational messages") else . end |
        (if $claude then [.[] | .message.model?]
         else [.[] | select(.type == "turn_context") | .payload.model?] end |
         map(select(type == "string" and length > 0)) | .[0] // "unknown") as $model |
        {
            schema_version: 1,
            exported_at: (now | todateiso8601),
            session_id: $id,
            agent: $agent,
            model: $model,
            summary: "Exported session",
            duration_minutes: 0,
            stats: {
                turns: ($messages | length),
                files_created: 0,
                files_modified: 0,
                commands_run: 0
            },
            outcomes: [],
            key_prompts: [],
            sanitized_transcript: $messages
        }
JQ
    )"
    filter="$defs"$'\n'"$filter"

    # Prefer raw JSON when the argument clearly looks like JSON.
    if [[ "$input" == "{"* || "$input" == "["* ]]; then
        acfs_session_jq -es --arg agent_hint "$agent_hint" "$filter" <<<"$input"
        return $?
    fi

    # Prefer a readable path (regular file or FIFO like /dev/fd/*).
    if [[ -r "$input" ]]; then
        acfs_session_jq -es --arg agent_hint "$agent_hint" "$filter" -- "$input"
        return $?
    fi

    # Fall back to treating the input as raw JSON.
    acfs_session_jq -es --arg agent_hint "$agent_hint" "$filter" <<<"$input"
}

# ============================================================
# NATIVE SESSION CONVERSION (X -> Y)
# ============================================================
#
# Converts one provider's native session file into another provider's
# native storage format and location.
#
# Supported providers: claude-code, codex, gemini

session_generate_uuid() {
    if [[ -r /proc/sys/kernel/random/uuid ]]; then
        tr '[:upper:]' '[:lower:]' < /proc/sys/kernel/random/uuid
        return 0
    fi
    if command -v uuidgen >/dev/null 2>&1; then
        uuidgen | tr '[:upper:]' '[:lower:]'
        return 0
    fi
    # Best-effort fallback: generate enough entropy in one pass.
    local seed
    seed=$( (date +%s%N; head -c 32 /dev/urandom | sha256sum) | sha256sum | cut -d' ' -f1)
    printf '%s-%s-%s-%s-%s\n' \
        "${seed:0:8}" \
        "${seed:8:4}" \
        "${seed:12:4}" \
        "${seed:16:4}" \
        "${seed:20:12}"
}

session_now_iso() {
    date -u +"%Y-%m-%dT%H:%M:%SZ"
}

acfs_session_sanitize_abs_nonroot_path() {
    local path_value="${1:-}"

    [[ -n "$path_value" ]] || return 1
    path_value="${path_value%/}"
    [[ -n "$path_value" ]] || return 1
    [[ "$path_value" == /* ]] || return 1
    [[ "$path_value" != "/" ]] || return 1
    case "$path_value" in
        *$'\n'*|*$'\r'*|*$'\t'*) return 1 ;;
        */../*|*/..|*/./*|*/.) return 1 ;;
    esac
    printf '%s\n' "$path_value"
}

acfs_session_child_path() {
    local root="${1:-}"
    local leaf="${2:-}"

    root="$(acfs_session_sanitize_abs_nonroot_path "$root" 2>/dev/null || true)"
    if [[ -z "$root" ]] || [[ -z "$leaf" ]] || [[ "$leaf" == "." ]] || [[ "$leaf" == ".." ]] ||
        [[ "$leaf" == */* ]] || [[ "$leaf" == *$'\n'* ]] || [[ "$leaf" == *$'\r'* ]]; then
        log_error "Refusing unsafe session storage path"
        return 1
    fi

    printf '%s/%s\n' "$root" "$leaf"
}

acfs_session_assert_direct_child_path() {
    local root="${1:-}"
    local path="${2:-}"

    root="$(acfs_session_sanitize_abs_nonroot_path "$root" 2>/dev/null || true)"
    if [[ -z "$root" ]] || [[ -z "$path" ]] || [[ "${path%/*}" != "$root" ]]; then
        log_error "Session path escapes its intended storage directory: $path"
        return 1
    fi

    return 0
}

acfs_session_require_new_destination() {
    local root="${1:-}"
    local path="${2:-}"

    acfs_session_assert_direct_child_path "$root" "$path" || return 1
    if [[ -e "$path" ]] || [[ -L "$path" ]]; then
        log_error "Refusing to overwrite existing session destination: $path"
        return 1
    fi

    return 0
}

acfs_session_create_new_file() {
    local root="${1:-}"
    local path="${2:-}"

    acfs_session_require_new_destination "$root" "$path" || return 1
    if ! (set -o noclobber; : > "$path") 2>/dev/null; then
        log_error "Failed to create new session destination without overwriting: $path"
        return 1
    fi
    if [[ ! -f "$path" ]] || [[ -L "$path" ]]; then
        log_error "Created session destination is not a safe regular file: $path"
        return 1
    fi

    return 0
}

acfs_session_publish_new_file() {
    local staged_path="${1:-}"
    local root="${2:-}"
    local destination="${3:-}"
    local mv_bin=""

    if [[ ! -f "$staged_path" ]] || [[ -L "$staged_path" ]]; then
        log_error "Refusing to publish unsafe staged session file: $staged_path"
        return 1
    fi
    acfs_session_require_new_destination "$root" "$destination" || return 1

    mv_bin="$(acfs_session_system_binary_path mv 2>/dev/null || true)"
    if [[ -z "$mv_bin" ]]; then
        log_error "mv is required to publish imported sessions but not installed"
        return 1
    fi

    # -n makes a destination race non-destructive. Some mv implementations return
    # success when they skip an existing destination, so the staged-file check is
    # the authoritative proof that publication actually occurred.
    if ! "$mv_bin" -n -- "$staged_path" "$destination" 2>/dev/null || [[ -e "$staged_path" ]]; then
        log_error "Refusing to overwrite existing session destination: $destination"
        return 1
    fi
    if [[ ! -f "$destination" ]] || [[ -L "$destination" ]]; then
        log_error "Published session destination is not a safe regular file: $destination"
        return 1
    fi

    return 0
}

acfs_session_home_base() {
    local base_home=""

    base_home="$(acfs_session_sanitize_abs_nonroot_path "${TARGET_HOME:-}" 2>/dev/null || true)"
    if [[ -z "$base_home" ]]; then
        base_home="$(acfs_session_sanitize_abs_nonroot_path "${HOME:-}" 2>/dev/null || true)"
    fi
    [[ -n "$base_home" ]] || return 1

    printf '%s\n' "$base_home"
}

acfs_session_provider_home_dir() {
    local env_name="$1"
    local default_leaf="$2"
    local explicit_home="${!env_name-}"
    local home_dir=""

    if [[ -n "$explicit_home" ]]; then
        home_dir="$(acfs_session_sanitize_abs_nonroot_path "$explicit_home" 2>/dev/null || true)"
        if [[ -z "$home_dir" ]]; then
            log_error "Invalid $env_name: $explicit_home"
            return 1
        fi
        printf '%s\n' "$home_dir"
        return 0
    fi

    local base_home=""
    base_home="$(acfs_session_home_base 2>/dev/null || true)"
    if [[ -z "$base_home" ]]; then
        log_error "Unable to resolve $env_name; set $env_name, TARGET_HOME, or HOME"
        return 1
    fi

    printf '%s/%s\n' "$base_home" "$default_leaf"
}

acfs_session_default_sessions_dir() {
    local base_home=""

    base_home="$(acfs_session_home_base 2>/dev/null || true)"
    [[ -n "$base_home" ]] || return 1

    printf '%s/.acfs/sessions\n' "$base_home"
}

acfs_session_storage_dir() {
    local sessions_dir=""

    if [[ -n "${ACFS_SESSIONS_DIR:-}" ]]; then
        sessions_dir="$(acfs_session_sanitize_abs_nonroot_path "$ACFS_SESSIONS_DIR" 2>/dev/null || true)"
        if [[ -z "$sessions_dir" ]]; then
            log_error "Invalid ACFS_SESSIONS_DIR: $ACFS_SESSIONS_DIR"
            return 1
        fi
    else
        sessions_dir="$(acfs_session_default_sessions_dir 2>/dev/null || true)"
        if [[ -z "$sessions_dir" ]]; then
            log_error "Unable to resolve session storage directory; set HOME, TARGET_HOME, or ACFS_SESSIONS_DIR"
            return 1
        fi
    fi

    ACFS_SESSIONS_DIR="$sessions_dir"
    printf '%s\n' "$ACFS_SESSIONS_DIR"
}

session_project_dir_key_claude() {
    local workspace="${1:-/tmp}"
    printf '%s' "$workspace" | sed -E 's/[^[:alnum:]]/-/g'
}

session_project_hash_gemini() {
    local workspace="${1:-/tmp}"
    if command -v sha256sum >/dev/null 2>&1; then
        printf '%s' "$workspace" | sha256sum | awk '{print $1}'
        return 0
    fi
    if command -v shasum >/dev/null 2>&1; then
        printf '%s' "$workspace" | shasum -a 256 | awk '{print $1}'
        return 0
    fi
    log_error "No SHA256 tool found (need sha256sum or shasum)"
    return 1
}

session_project_dir_key_gemini() {
    local workspace="${1:-/tmp}"
    local home_dir=""
    home_dir="$(acfs_session_provider_home_dir GEMINI_HOME ".gemini")" || return 1
    local tmp_root="$home_dir/tmp"

    # Prefer an existing native project directory keyed by .project_root.
    if [[ -d "$tmp_root" ]]; then
        local d project_root dir_name first_match=""
        while IFS= read -r -d '' d; do
            [[ -f "$d/.project_root" ]] || continue
            project_root="$(tr -d '\r\n' < "$d/.project_root" 2>/dev/null || true)"
            if [[ "$project_root" == "$workspace" ]]; then
                dir_name="$(basename "$d")"
                [[ -z "$first_match" ]] && first_match="$dir_name"
                # Prefer native project-key directories (non hash-like names).
                if [[ ! "$dir_name" =~ ^[0-9a-f]{64}$ ]]; then
                    printf '%s\n' "$dir_name"
                    return 0
                fi
            fi
        done < <(find "$tmp_root" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
        if [[ -n "$first_match" ]]; then
            printf '%s\n' "$first_match"
            return 0
        fi
    fi

    # Fallback for first-time conversion into a workspace with no existing Gemini dir.
    local key
    key="$(basename "$workspace" 2>/dev/null || true)"
    if [[ -z "$key" || "$key" == "/" || "$key" == "." ]]; then
        key="$(printf '%s' "$workspace" | sed -E 's#^/##; s#/+#-#g')"
    fi
    key="$(printf '%s' "$key" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^[:alnum:]]+/-/g; s/^-+//; s/-+$//')"
    [[ -z "$key" ]] && key="default-project"
    printf '%s\n' "$key"
}

parse_native_claude_to_canonical() {
    local input_file="$1"
    local workspace_hint="$2"
    jq -s --arg workspace_hint "$workspace_hint" '
        def flatten_content:
            if . == null then ""
            elif type == "string" then .
            elif type == "array" then
                ([ .[]? |
                    if . == null then ""
                    elif type == "string" then .
                    elif type == "object" then
                        (.text? // .content? // .output? // "")
                    else "" end
                 ] | join(""))
            elif type == "object" then (.text? // .content? // .output? // "")
            else "" end;

        {
            workspace: (([ .[] | .cwd? | select(type == "string" and length > 0) ] | .[0]) // ($workspace_hint // "/tmp")),
            source_session_id: (([ .[] | .sessionId? | select(type == "string" and length > 0) ] | .[0]) // "unknown"),
            messages: [
                .[] |
                select(.type == "user" or .type == "assistant") |
                {
                    role: (if .type == "assistant" then "assistant" else "user" end),
                    content: ((.message.content? // .content?) | flatten_content),
                    timestamp: (.timestamp? // "")
                } |
                select(.content | type == "string") |
                select((.content | length) > 0)
            ]
        }
    ' "$input_file"
}

parse_native_codex_to_canonical() {
    local input_file="$1"
    local workspace_hint="$2"
    local defs
    defs=$(acfs_session_transcript_jq_defs) || return 1
    acfs_session_jq -es --arg workspace_hint "$workspace_hint" "$defs"'
        if all(.[]; type == "object") | not then error("invalid Codex record") else . end |
        {
            workspace: (([ .[] | select(.type == "session_meta") | .payload.cwd? | select(type == "string" and length > 0) ] | .[0]) // ($workspace_hint // "/tmp")),
            source_session_id: codex_session_id,
            messages: codex_messages
        }
    ' -- "$input_file"
}

parse_native_gemini_to_canonical() {
    local input_file="$1"
    local workspace_hint="$2"
    jq --arg workspace_hint "$workspace_hint" '
        def flatten_content:
            if . == null then ""
            elif type == "string" then .
            elif type == "array" then
                ([ .[]? |
                    if . == null then ""
                    elif type == "string" then .
                    elif type == "object" then (.text? // .content? // "")
                    else "" end
                 ] | join(""))
            elif type == "object" then (.text? // .content? // "")
            else "" end;

        {
            workspace: ($workspace_hint // "/tmp"),
            source_session_id: (.sessionId // "unknown"),
            project_hash: (.projectHash // ""),
            messages: [
                (.messages // [])[] |
                {
                    role: (if ((.type // "") | ascii_downcase) == "user" then "user" else "assistant" end),
                    content: (.content | flatten_content),
                    timestamp: (.timestamp // "")
                } |
                select(.content | type == "string") |
                select((.content | length) > 0)
            ]
        }
    ' "$input_file"
}

parse_native_to_canonical() {
    local input_file="$1"
    local source_agent="$2"
    local workspace_hint="$3"

    case "$source_agent" in
        claude-code)
            parse_native_claude_to_canonical "$input_file" "$workspace_hint"
            ;;
        codex)
            parse_native_codex_to_canonical "$input_file" "$workspace_hint"
            ;;
        gemini)
            parse_native_gemini_to_canonical "$input_file" "$workspace_hint"
            ;;
        *)
            log_error "Unsupported source agent: $source_agent"
            return 1
            ;;
    esac
}

write_native_claude_from_canonical() {
    local canonical_file="$1"
    local workspace="$2"
    local target_session_id="$3"
    local dry_run="$4"

    acfs_session_validate_id "$target_session_id" "Target session ID" || return 1

    local home_dir=""
    home_dir="$(acfs_session_provider_home_dir CLAUDE_HOME ".claude")" || return 1
    local dir_key
    dir_key="$(session_project_dir_key_claude "$workspace")" || return 1
    local target_dir="$home_dir/projects/$dir_key"
    local target_path=""
    target_path="$(acfs_session_child_path "$target_dir" "${target_session_id}.jsonl")" || return 1
    acfs_session_require_new_destination "$target_dir" "$target_path" || return 1

    if [[ "$dry_run" != "true" ]]; then
        if ! mkdir -p "$target_dir"; then
            log_error "Failed to create Claude session directory: $target_dir"
            return 1
        fi
        local target_tmp=""
        target_tmp=$(mktemp "${target_dir}/.${target_session_id}.XXXXXX.tmp") || {
            log_error "Failed to stage Claude session in: $target_dir"
            return 1
        }

        local parent_uuid=""
        local msg_count=0
        local first_prompt=""
        local created_ts
        created_ts="$(session_now_iso)"
        local msg
        while IFS= read -r msg; do
            [[ -z "$msg" ]] && continue
            local role content msg_ts entry_uuid
            role="$(jq -r '.role // "user"' <<<"$msg")"
            content="$(jq -r '.content // ""' <<<"$msg")"
            msg_ts="$(jq -r '.timestamp // ""' <<<"$msg")"
            [[ -z "$msg_ts" ]] && msg_ts="$created_ts"
            entry_uuid="$(session_generate_uuid)"

            if [[ -z "$first_prompt" && "$role" == "user" ]]; then
                first_prompt="$content"
            fi

            if ! jq -cn \
                --arg parent "$parent_uuid" \
                --arg cwd "$workspace" \
                --arg sid "$target_session_id" \
                --arg role "$role" \
                --arg content "$content" \
                --arg uuid "$entry_uuid" \
                --arg ts "$msg_ts" '
                {
                    parentUuid: (if $parent == "" then null else $parent end),
                    isSidechain: false,
                    userType: "external",
                    cwd: $cwd,
                    sessionId: $sid,
                    version: "2.1.32",
                    gitBranch: "main",
                    type: (if $role == "assistant" then "assistant" else "user" end),
                    message: (
                        if $role == "assistant" then
                            { role: "assistant", content: [{type: "text", text: $content}] }
                        else
                            { role: "user", content: $content }
                        end
                    ),
                    uuid: $uuid,
                    timestamp: $ts
                }
            ' >> "$target_tmp"; then
                acfs_session_remove_temp_files "$target_tmp"
                log_error "Failed to stage Claude session message"
                return 1
            fi

            parent_uuid="$entry_uuid"
            msg_count=$((msg_count + 1))
        done < <(jq -c '.messages[]' "$canonical_file")

        if ! (
            local lock_path=""
            local flock_bin=""
            # Keep the data-free lock file permanently; unlinking lock files creates
            # split-lock races and would violate ACFS's no-deletion discipline.
            lock_path="$(acfs_session_child_path "$target_dir" ".acfs-session-conversion.lock")" || return 1
            flock_bin="$(acfs_session_system_binary_path flock 2>/dev/null || true)"
            if [[ -z "$flock_bin" ]]; then
                log_error "Trusted flock is required for concurrent-safe Claude session conversion"
                return 1
            fi
            if [[ -L "$lock_path" ]] || { [[ -e "$lock_path" ]] && [[ ! -f "$lock_path" ]]; }; then
                log_error "Refusing unsafe Claude session lock: $lock_path"
                return 1
            fi
            umask 077
            if ! exec 9>>"$lock_path"; then
                log_error "Failed to open Claude session lock: $lock_path"
                return 1
            fi
            if ! "$flock_bin" -x -w "$ACFS_SESSION_LOCK_WAIT_SECONDS" 9; then
                log_error "Timed out waiting for Claude session conversion lock: $lock_path"
                return 1
            fi
            acfs_session_require_new_destination "$target_dir" "$target_path" || return 1

            # Update/seed sessions-index while the workspace transaction lock is held.
            local index_file=""
            index_file="$(acfs_session_child_path "$target_dir" "sessions-index.json")" || return 1
            local index_tmp
            local index_existed=false
            index_tmp=$(mktemp "${target_dir}/.sessions-index.XXXXXX.tmp") || return 1
            if [[ -L "$index_file" ]] || { [[ -e "$index_file" ]] && [[ ! -f "$index_file" ]]; }; then
                acfs_session_remove_temp_files "$index_tmp"
                log_error "Refusing unsafe Claude sessions-index: $index_file"
                return 1
            fi
            if [[ -f "$index_file" ]]; then
                index_existed=true
            fi

            local file_mtime_ms
            file_mtime_ms=$(( $(date +%s) * 1000 ))

            local -a index_jq_args=(
                --arg sid "$target_session_id"
                --arg full "$target_path"
                --arg first_prompt "$first_prompt"
                --arg created "$created_ts"
                --arg modified "$created_ts"
                --arg project "$workspace"
                --arg summary "Converted session"
                --argjson mtime "$file_mtime_ms"
                --argjson count "$msg_count"
            )
            local index_filter='
                .version = (if (.version | type) == "number" then .version else 1 end) |
                .entries = (
                    (.entries // [])
                    | map(select(.sessionId != $sid))
                    + [{
                        sessionId: $sid,
                        fullPath: $full,
                        fileMtime: $mtime,
                        firstPrompt: $first_prompt,
                        summary: $summary,
                        messageCount: $count,
                        created: $created,
                        modified: $modified,
                        gitBranch: "main",
                        projectPath: $project,
                        isSidechain: false
                    }]
                )
            '

            if [[ "$index_existed" == "true" ]]; then
                if ! jq "${index_jq_args[@]}" "$index_filter" "$index_file" > "$index_tmp"; then
                    acfs_session_remove_temp_files "$index_tmp"
                    log_error "Failed to update Claude sessions-index: $index_file"
                    return 1
                fi
            elif ! printf '{"version":1,"entries":[]}\n' | jq "${index_jq_args[@]}" "$index_filter" > "$index_tmp"; then
                acfs_session_remove_temp_files "$index_tmp"
                log_error "Failed to create Claude sessions-index: $index_file"
                return 1
            fi

            if ! acfs_session_publish_new_file "$target_tmp" "$target_dir" "$target_path"; then
                acfs_session_remove_temp_files "$index_tmp"
                return 1
            fi

            if [[ "$index_existed" == "true" ]]; then
                if ! mv -- "$index_tmp" "$index_file"; then
                    acfs_session_remove_temp_files "$index_tmp"
                    log_error "Failed to write Claude sessions-index: $index_file"
                    return 1
                fi
            elif ! acfs_session_publish_new_file "$index_tmp" "$target_dir" "$index_file"; then
                acfs_session_remove_temp_files "$index_tmp"
                log_error "Failed to publish Claude sessions-index: $index_file"
                return 1
            fi
        ); then
            acfs_session_remove_temp_files "$target_tmp"
            return 1
        fi
    fi

    printf '%s\n' "$target_path"
}

write_native_codex_from_canonical() {
    local canonical_file="$1"
    local workspace="$2"
    local target_session_id="$3"
    local dry_run="$4"

    acfs_session_validate_id "$target_session_id" "Target session ID" || return 1

    local home_dir=""
    home_dir="$(acfs_session_provider_home_dir CODEX_HOME ".codex")" || return 1
    local now_slug date_path now_iso
    now_slug="$(date -u +%Y-%m-%dT%H-%M-%S)"
    date_path="$(date -u +%Y/%m/%d)"
    now_iso="$(session_now_iso)"

    local target_dir="$home_dir/sessions/$date_path"
    local target_path=""
    target_path="$(acfs_session_child_path "$target_dir" "rollout-${now_slug}-${target_session_id}.jsonl")" || return 1
    acfs_session_require_new_destination "$target_dir" "$target_path" || return 1

    if [[ "$dry_run" != "true" ]]; then
        if ! mkdir -p "$target_dir"; then
            log_error "Failed to create Codex session directory: $target_dir"
            return 1
        fi
        local target_tmp=""
        target_tmp=$(mktemp "${target_dir}/.${target_session_id}.XXXXXX.tmp") || {
            log_error "Failed to stage Codex session in: $target_dir"
            return 1
        }

        if ! jq -cn \
            --arg sid "$target_session_id" \
            --arg cwd "$workspace" \
            --arg ts "$now_iso" '
            {
                timestamp: $ts,
                type: "session_meta",
                payload: {
                    id: $sid,
                    timestamp: $ts,
                    cwd: $cwd,
                    originator: "acfs_session_bridge",
                    cli_version: "unknown",
                    source: "cli",
                    model_provider: "openai"
                }
            }
        ' >> "$target_tmp"; then
            acfs_session_remove_temp_files "$target_tmp"
            log_error "Failed to stage Codex session metadata"
            return 1
        fi

        local msg
        while IFS= read -r msg; do
            [[ -z "$msg" ]] && continue
            local role content msg_ts
            role="$(jq -r '.role // "assistant"' <<<"$msg")"
            content="$(jq -r '.content // ""' <<<"$msg")"
            msg_ts="$(jq -r '.timestamp // ""' <<<"$msg")"
            [[ -z "$msg_ts" ]] && msg_ts="$now_iso"

            if [[ "$role" == "user" ]]; then
                if ! jq -cn \
                    --arg ts "$msg_ts" \
                    --arg content "$content" '
                    {
                        timestamp: $ts,
                        type: "event_msg",
                        payload: {
                            type: "user_message",
                            message: $content,
                            images: [],
                            local_images: [],
                            text_elements: []
                        }
                    }
                ' >> "$target_tmp"; then
                    acfs_session_remove_temp_files "$target_tmp"
                    log_error "Failed to stage Codex user message"
                    return 1
                fi
            else
                if ! jq -cn \
                    --arg ts "$msg_ts" \
                    --arg content "$content" '
                    {
                        timestamp: $ts,
                        type: "response_item",
                        payload: {
                            type: "message",
                            role: "assistant",
                            content: [
                                {
                                    type: "output_text",
                                    text: $content
                                }
                            ]
                        }
                    }
                ' >> "$target_tmp"; then
                    acfs_session_remove_temp_files "$target_tmp"
                    log_error "Failed to stage Codex assistant message"
                    return 1
                fi
            fi
        done < <(jq -c '.messages[]' "$canonical_file")

        if ! acfs_session_publish_new_file "$target_tmp" "$target_dir" "$target_path"; then
            acfs_session_remove_temp_files "$target_tmp"
            return 1
        fi
    fi

    printf '%s\n' "$target_path"
}

write_native_gemini_from_canonical() {
    local canonical_file="$1"
    local workspace="$2"
    local target_session_id="$3"
    local dry_run="$4"

    acfs_session_validate_id "$target_session_id" "Target session ID" || return 1

    local home_dir=""
    home_dir="$(acfs_session_provider_home_dir GEMINI_HOME ".gemini")" || return 1
    local hash
    hash="$(jq -r '.project_hash // ""' "$canonical_file" 2>/dev/null || true)"
    if [[ -z "$hash" || "$hash" == "null" ]]; then
        hash="$(session_project_hash_gemini "$workspace")" || return 1
    fi

    local now_iso file_stub
    now_iso="$(session_now_iso)"
    file_stub="$(date -u +%Y-%m-%dT%H-%M)-${target_session_id}"

    local dir_key
    dir_key="$(session_project_dir_key_gemini "$workspace")" || return 1
    local root_dir="$home_dir/tmp/$dir_key"
    local chats_dir="$root_dir/chats"
    local target_path=""
    target_path="$(acfs_session_child_path "$chats_dir" "session-${file_stub}.json")" || return 1
    local logs_path=""
    local project_root_file=""
    logs_path="$(acfs_session_child_path "$root_dir" "logs.json")" || return 1
    project_root_file="$(acfs_session_child_path "$root_dir" ".project_root")" || return 1
    acfs_session_require_new_destination "$chats_dir" "$target_path" || return 1

    if [[ "$dry_run" != "true" ]]; then
        if ! mkdir -p "$chats_dir"; then
            log_error "Failed to create Gemini session directory: $chats_dir"
            return 1
        fi
        local target_tmp=""
        target_tmp=$(mktemp "${chats_dir}/.${target_session_id}.XXXXXX.tmp") || {
            log_error "Failed to stage Gemini session in: $chats_dir"
            return 1
        }

        local msg_tmp logs_tmp=""
        msg_tmp=$(mktemp "${TMPDIR:-/tmp}/acfs_gemini_msgs.XXXXXX") || {
            acfs_session_remove_temp_files "$target_tmp"
            return 1
        }

        local first_ts=""
        local last_ts="$now_iso"
        local msg
        while IFS= read -r msg; do
            [[ -z "$msg" ]] && continue
            local role content msg_ts entry_id
            role="$(jq -r '.role // "assistant"' <<<"$msg")"
            content="$(jq -r '.content // ""' <<<"$msg")"
            msg_ts="$(jq -r '.timestamp // ""' <<<"$msg")"
            [[ -z "$msg_ts" ]] && msg_ts="$now_iso"
            [[ -z "$first_ts" ]] && first_ts="$msg_ts"
            last_ts="$msg_ts"
            entry_id="$(session_generate_uuid)"

            if ! jq -cn \
                --arg id "$entry_id" \
                --arg ts "$msg_ts" \
                --arg role "$role" \
                --arg content "$content" '
                {
                    id: $id,
                    timestamp: $ts,
                    type: (if $role == "user" then "user" else "gemini" end),
                    content: [{text: $content}]
                }
            ' >> "$msg_tmp"; then
                acfs_session_remove_temp_files "$target_tmp" "$msg_tmp"
                log_error "Failed to stage Gemini session message"
                return 1
            fi
        done < <(jq -c '.messages[]' "$canonical_file")

        [[ -z "$first_ts" ]] && first_ts="$now_iso"

        local messages_json
        if ! messages_json="$(jq -s '.' "$msg_tmp")"; then
            acfs_session_remove_temp_files "$target_tmp" "$msg_tmp" "$logs_tmp"
            log_error "Failed to assemble Gemini message payload"
            return 1
        fi

        if ! jq -cn \
            --arg sid "$target_session_id" \
            --arg hash "$hash" \
            --arg start "$first_ts" \
            --arg updated "$last_ts" \
            --argjson messages "$messages_json" '
            {
                sessionId: $sid,
                projectHash: $hash,
                startTime: $start,
                lastUpdated: $updated,
                messages: $messages,
                summary: ""
            }
        ' > "$target_tmp"; then
            acfs_session_remove_temp_files "$target_tmp" "$msg_tmp" "$logs_tmp"
            log_error "Failed to write Gemini chat file: $target_path"
            return 1
        fi

        # Keep logs.json in sync with user prompts for native discoverability.
        local user_log_entries
        if ! user_log_entries="$(jq -c --arg sid "$target_session_id" '
            [ .messages
              | map(select(.role == "user"))
              | to_entries[]
              | {
                    sessionId: $sid,
                    messageId: .key,
                    type: "user",
                    message: .value.content,
                    timestamp: (if (.value.timestamp | length) > 0 then .value.timestamp else (now | todateiso8601) end)
                }
            ]
        ' "$canonical_file")"; then
            acfs_session_remove_temp_files "$target_tmp" "$msg_tmp"
            log_error "Failed to stage Gemini log entries"
            return 1
        fi

        if ! (
            local lock_path=""
            local flock_bin=""
            # Keep the data-free lock file permanently; unlinking lock files creates
            # split-lock races and would violate ACFS's no-deletion discipline.
            lock_path="$(acfs_session_child_path "$root_dir" ".acfs-session-conversion.lock")" || return 1
            flock_bin="$(acfs_session_system_binary_path flock 2>/dev/null || true)"
            if [[ -z "$flock_bin" ]]; then
                log_error "Trusted flock is required for concurrent-safe Gemini session conversion"
                return 1
            fi
            if [[ -L "$lock_path" ]] || { [[ -e "$lock_path" ]] && [[ ! -f "$lock_path" ]]; }; then
                log_error "Refusing unsafe Gemini session lock: $lock_path"
                return 1
            fi
            umask 077
            if ! exec 9>>"$lock_path"; then
                log_error "Failed to open Gemini session lock: $lock_path"
                return 1
            fi
            if ! "$flock_bin" -x -w "$ACFS_SESSION_LOCK_WAIT_SECONDS" 9; then
                log_error "Timed out waiting for Gemini session conversion lock: $lock_path"
                return 1
            fi
            acfs_session_require_new_destination "$chats_dir" "$target_path" || return 1

            if [[ -L "$project_root_file" ]] || { [[ -e "$project_root_file" ]] && [[ ! -f "$project_root_file" ]]; }; then
                log_error "Refusing unsafe Gemini project-root file: $project_root_file"
                return 1
            fi
            if [[ -f "$project_root_file" ]]; then
                local existing_project_root=""
                existing_project_root="$(tr -d '\r\n' < "$project_root_file" 2>/dev/null || true)"
                if [[ "$existing_project_root" != "$workspace" ]]; then
                    log_error "Refusing to overwrite Gemini project-root metadata: $project_root_file"
                    return 1
                fi
            else
                acfs_session_create_new_file "$root_dir" "$project_root_file" || return 1
                if ! printf '%s\n' "$workspace" >> "$project_root_file"; then
                    log_error "Failed to write Gemini project-root metadata: $project_root_file"
                    return 1
                fi
            fi

            if [[ -L "$logs_path" ]] || { [[ -e "$logs_path" ]] && [[ ! -f "$logs_path" ]]; }; then
                acfs_session_remove_temp_files "$msg_tmp"
                log_error "Refusing unsafe Gemini logs file: $logs_path"
                return 1
            fi

            local logs_existed=false
            logs_tmp=$(mktemp "${root_dir}/.logs.XXXXXX.tmp") || {
                acfs_session_remove_temp_files "$msg_tmp"
                return 1
            }
            if [[ -f "$logs_path" ]]; then
                logs_existed=true
                if ! jq --argjson add "$user_log_entries" '. + $add' "$logs_path" > "$logs_tmp"; then
                    acfs_session_remove_temp_files "$msg_tmp" "$logs_tmp"
                    log_error "Refusing to replace malformed Gemini logs file: $logs_path"
                    return 1
                fi
            elif ! printf '%s\n' "$user_log_entries" > "$logs_tmp"; then
                acfs_session_remove_temp_files "$msg_tmp" "$logs_tmp"
                log_error "Failed to stage Gemini logs file: $logs_path"
                return 1
            fi

            if ! acfs_session_publish_new_file "$target_tmp" "$chats_dir" "$target_path"; then
                acfs_session_remove_temp_files "$logs_tmp"
                return 1
            fi

            if [[ "$logs_existed" == "true" ]]; then
                if ! mv -- "$logs_tmp" "$logs_path"; then
                    acfs_session_remove_temp_files "$msg_tmp" "$logs_tmp"
                    log_error "Failed to update Gemini logs file: $logs_path"
                    return 1
                fi
            elif ! acfs_session_publish_new_file "$logs_tmp" "$root_dir" "$logs_path"; then
                acfs_session_remove_temp_files "$msg_tmp" "$logs_tmp"
                log_error "Failed to publish Gemini logs file: $logs_path"
                return 1
            fi
        ); then
            acfs_session_remove_temp_files "$target_tmp" "$msg_tmp" "$logs_tmp"
            return 1
        fi

        acfs_session_remove_temp_files "$msg_tmp" "$logs_tmp"
    fi

    printf '%s\n' "$target_path"
}

write_native_from_canonical() {
    local canonical_file="$1"
    local target_agent="$2"
    local workspace="$3"
    local target_session_id="$4"
    local dry_run="$5"

    acfs_session_validate_id "$target_session_id" "Target session ID" || return 1

    case "$target_agent" in
        claude-code)
            write_native_claude_from_canonical "$canonical_file" "$workspace" "$target_session_id" "$dry_run"
            ;;
        codex)
            write_native_codex_from_canonical "$canonical_file" "$workspace" "$target_session_id" "$dry_run"
            ;;
        gemini)
            write_native_gemini_from_canonical "$canonical_file" "$workspace" "$target_session_id" "$dry_run"
            ;;
        *)
            log_error "Unsupported target agent: $target_agent"
            return 1
            ;;
    esac
}

infer_native_agent_from_file() {
    local file="$1"
    if [[ ! -f "$file" || ! -s "$file" ]]; then
        return 1
    fi

    # Gemini JSON object shape.
    if jq -e 'type == "object" and .sessionId and .messages' "$file" >/dev/null 2>&1; then
        echo "gemini"
        return 0
    fi

    # JSONL shapes for Claude/Codex.
    local first_line
    first_line="$(head -n 1 "$file" 2>/dev/null || true)"
    if [[ -z "$first_line" ]]; then
        return 1
    fi

    if jq -e '.type == "session_meta" and (.payload.id != null)' >/dev/null 2>&1 <<<"$first_line"; then
        echo "codex"
        return 0
    fi
    if jq -e '(.sessionId != null) and (.message != null)' >/dev/null 2>&1 <<<"$first_line"; then
        echo "claude-code"
        return 0
    fi
    return 1
}

# Convert a native provider session file into another provider-native session.
# Usage:
#   convert_session_native <input_file> --from <agent> --to <agent> [--workspace PATH] [--session-id ID] [--dry-run] [--json]
convert_session_native() {
    local input_file=""
    local from_agent=""
    local to_agent=""
    local workspace_hint=""
    local target_session_id=""
    local dry_run=false
    local output_json=true

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --from)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--from requires a source agent"
                    return 1
                fi
                from_agent="${2:-}"
                shift 2
                ;;
            --to)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--to requires a target agent"
                    return 1
                fi
                to_agent="${2:-}"
                shift 2
                ;;
            --workspace)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--workspace requires a path"
                    return 1
                fi
                workspace_hint="${2:-}"
                shift 2
                ;;
            --session-id)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--session-id requires a value"
                    return 1
                fi
                target_session_id="${2:-}"
                shift 2
                ;;
            --dry-run)
                dry_run=true
                shift
                ;;
            --json)
                output_json=true
                shift
                ;;
            --no-json)
                output_json=false
                shift
                ;;
            -*)
                log_error "Unknown option: $1"
                return 1
                ;;
            *)
                if [[ -z "$input_file" ]]; then
                    input_file="$1"
                else
                    log_error "Unexpected positional argument: $1"
                    return 1
                fi
                shift
                ;;
        esac
    done

    if [[ -z "$input_file" ]]; then
        log_error "Input file required"
        log_info "Usage: convert_session_native <input_file> --from <agent> --to <agent>"
        return 1
    fi
    if [[ ! -f "$input_file" ]]; then
        log_error "Input file not found: $input_file"
        return 1
    fi

    if [[ -z "$from_agent" ]]; then
        from_agent="$(infer_native_agent_from_file "$input_file" || true)"
        if [[ -z "$from_agent" ]]; then
            log_error "Unable to infer source agent; pass --from"
            return 1
        fi
    fi
    if [[ -z "$to_agent" ]]; then
        log_error "Target agent required (--to)"
        return 1
    fi

    if [[ -z "$target_session_id" ]]; then
        target_session_id="$(session_generate_uuid)"
    fi
    if ! acfs_session_validate_id "$target_session_id" "Target session ID"; then
        return 1
    fi

    local canonical_tmp
    canonical_tmp=$(mktemp "${TMPDIR:-/tmp}/acfs_native_canonical.XXXXXX") || {
        log_error "Failed to create temp file for canonical conversion"
        return 1
    }

    if ! parse_native_to_canonical "$input_file" "$from_agent" "$workspace_hint" > "$canonical_tmp"; then
        acfs_session_remove_temp_files "$canonical_tmp"
        log_error "Failed to parse source session into canonical format"
        return 1
    fi

    local workspace
    workspace="$(jq -r '.workspace // ""' "$canonical_tmp")"
    if [[ -z "$workspace" || "$workspace" == "null" ]]; then
        workspace="${workspace_hint:-$(pwd)}"
    fi

    local msg_count
    msg_count="$(jq -r '.messages | length' "$canonical_tmp")"
    if [[ "${msg_count:-0}" -le 0 ]]; then
        acfs_session_remove_temp_files "$canonical_tmp"
        log_error "Source session has no conversational messages to convert"
        return 1
    fi

    local source_session_id
    source_session_id="$(jq -r '.source_session_id // "unknown"' "$canonical_tmp")"
    if ! acfs_session_validate_id "$source_session_id" "Source session ID"; then
        acfs_session_remove_temp_files "$canonical_tmp"
        return 1
    fi

    local written_path
    if ! written_path="$(write_native_from_canonical "$canonical_tmp" "$to_agent" "$workspace" "$target_session_id" "$dry_run")"; then
        acfs_session_remove_temp_files "$canonical_tmp"
        log_error "Failed to write target-native session"
        return 1
    fi

    local output_status=0
    if [[ "$output_json" == "true" ]]; then
        if ! jq -cn \
            --arg source_agent "$from_agent" \
            --arg target_agent "$to_agent" \
            --arg source_session_id "$source_session_id" \
            --arg target_session_id "$target_session_id" \
            --arg input_file "$input_file" \
            --arg written_path "$written_path" \
            --arg workspace "$workspace" \
            --argjson message_count "$msg_count" \
            --arg dry_run "$dry_run" '
            {
                source_agent: $source_agent,
                target_agent: $target_agent,
                source_session_id: $source_session_id,
                target_session_id: $target_session_id,
                input_file: $input_file,
                written_path: $written_path,
                workspace: $workspace,
                message_count: $message_count,
                dry_run: ($dry_run == "true"),
                resume_command: (
                    if $target_agent == "claude-code" then ("claude -r " + $target_session_id)
                    elif $target_agent == "codex" then ("codex exec resume " + $target_session_id)
                    elif $target_agent == "gemini" then ("gemini --resume " + $target_session_id)
                    else ""
                    end
                )
            }
        '; then
            output_status=1
        fi
    else
        echo "Source: $from_agent ($source_session_id)"
        echo "Target: $to_agent ($target_session_id)"
        echo "Written: $written_path"
    fi

    acfs_session_remove_temp_files "$canonical_tmp"
    return "$output_status"
}

# ============================================================
# SESSION IMPORT
# ============================================================

# Default session storage directory
if [[ -z "${ACFS_SESSIONS_DIR:-}" ]]; then
    ACFS_SESSIONS_DIR="$(acfs_session_default_sessions_dir 2>/dev/null || true)"
fi

# Infer agent type from a CASS export JSON file.
# CASS exports include per-message models (for assistant turns), which is a
# better signal than the user-chosen export filename/path.
infer_agent_from_cass_export() {
    local export_file="${1:-}"

    local originator=""
    originator="$(jq -r '([.[] | select(.type == "session_meta") | .payload.originator? | select(type == "string" and length > 0)] | .[0] // "")' "$export_file" 2>/dev/null)" || originator=""

    case "${originator,,}" in
        *claude*|*anthropic*) echo "claude-code"; return 0 ;;
        *gemini*) echo "gemini"; return 0 ;;
        *codex*|*openai*) echo "codex"; return 0 ;;
    esac

    local model=""
    model="$(jq -r '([.[] | select(.type == "assistant") | .message.model? | select(type == "string" and length > 0)] | .[0] // "")' "$export_file" 2>/dev/null)" || model=""
    if [[ -z "$model" ]]; then
        model="$(jq -r '([.[] | select(.type == "turn_context") | .payload.model? | select(type == "string" and length > 0)] | .[0] // "")' "$export_file" 2>/dev/null)" || model=""
    fi

    case "${model,,}" in
        *claude*|*anthropic*) echo "claude-code" ;;
        *gemini*) echo "gemini" ;;
        *gpt*|*openai*|*codex*) echo "codex" ;;
        *)
            # Last-resort heuristic: some users export files into paths that still include
            # the agent data directory (e.g., ~/.claude/...).
            case "$export_file" in
                *"/.claude/"*) echo "claude-code" ;;
                *"/.codex/"*) echo "codex" ;;
                *"/.gemini/"*) echo "gemini" ;;
                *) echo "unknown" ;;
            esac
            ;;
    esac
}

# Generate a unique session ID
generate_session_id() {
    if command -v xxd >/dev/null 2>&1; then
        head -c 4 /dev/urandom | xxd -p
        return 0
    fi
    if command -v od >/dev/null 2>&1; then
        head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n'
        return 0
    fi
    date +%s%N | sha256sum | head -c 8
}

# Import a session file for local viewing/reference
# Usage: import_session <file> [--dry-run]
import_session() (
    local file=""
    local dry_run=false
    local sessions_dir=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run) dry_run=true; shift ;;
            --)
                shift
                if [[ -n "$file" || $# != 1 ]]; then
                    log_error "Exactly one session file is required"
                    return 1
                fi
                file="$1"; shift
                ;;
            -*) log_error "Unknown session import option: $1"; return 1 ;;
            *)
                if [[ -n "$file" ]]; then
                    log_error "Exactly one session file is required"
                    return 1
                fi
                file="$1"; shift
                ;;
        esac
    done

    if [[ -z "$file" ]]; then
        log_error "Session file required"
        log_info "Usage: import_session <file.json> [--dry-run]"
        return 1
    fi

    if [[ ! -f "$file" ]]; then
        log_error "File not found: $file"
        return 1
    fi

    check_session_deps || return 1

    # Parse the caller's file once into a private snapshot. All validation,
    # summaries and persistence use that snapshot, not a second read of a file
    # which may have changed. This subshell owns its EXIT trap; caller traps and
    # umask are unaffected, including when the library is used without set -e.
    local tmp_source="" tmp_normalized="" tmp_publish=""
    umask 077
    trap 'acfs_session_remove_temp_files "$tmp_source" "$tmp_normalized" "$tmp_publish"' EXIT
    tmp_source=$(mktemp "${TMPDIR:-/tmp}/acfs_session_import.XXXXXX") || return 1
    tmp_normalized=$(mktemp "${TMPDIR:-/tmp}/acfs_session_normalized.XXXXXX") || return 1
    if ! acfs_session_jq -es '
        if length == 1 then .[0] else error("expected one session export document") end
    ' -- "$file" > "$tmp_source"; then
        log_error "Invalid JSON: $file"
        return 1
    fi

    if acfs_session_jq -e 'type == "array"' "$tmp_source" >/dev/null; then
        if ! convert_to_acfs_schema "$tmp_source" > "$tmp_normalized"; then
            log_error "Failed to convert CASS export to ACFS schema"
            return 1
        fi
    elif acfs_session_jq -e 'type == "object" and has("schema_version")' "$tmp_source" >/dev/null; then
        cp -- "$tmp_source" "$tmp_normalized" || return 1
    else
        log_error "Unrecognized session format"; return 1
    fi

    validate_session_export "$tmp_normalized" || return 1
    if ! acfs_session_jq -e '
        (.sanitized_transcript | type == "array") and
        all(.sanitized_transcript[];
            type == "object" and (.role == "user" or .role == "assistant") and
            (.content | type == "string") and
            (.timestamp == null or (.timestamp | type == "string")))
    ' "$tmp_normalized" >/dev/null; then
        log_error "Invalid session transcript"
        return 1
    fi
    # Dry runs must exercise the same normalization and secret-removal path.
    if ! sanitize_session_export "$tmp_normalized"; then
        log_error "Sanitization failed; refusing to import unsanitized session"
        return 1
    fi
    validate_session_export "$tmp_normalized" || return 1

    local summary
    summary=$(acfs_session_jq -r '
        "Session Summary:",
        "  Session ID: \(.session_id | @json)",
        "  Agent: \(.agent | @json)",
        "  Messages: \(.sanitized_transcript | length)",
        "  Time: \((.sanitized_transcript[0].timestamp // .exported_at // "unknown") | @json) to \((.sanitized_transcript[-1].timestamp // .exported_at // "unknown") | @json)"
    ' "$tmp_normalized") || return 1

    if [[ "$dry_run" == "true" ]]; then
        printf '\n%s\n\n(Dry run - nothing imported)\n' "$summary"
        return $?
    fi

    sessions_dir="$(acfs_session_storage_dir)" || return 1
    if ! mkdir -p "$sessions_dir"; then
        log_error "Failed to create session storage directory: $sessions_dir"
        return 1
    fi
    local local_id
    local dest=""
    local_id="$(generate_session_id)" || {
        log_error "Failed to generate local session ID"
        return 1
    }
    if ! acfs_session_validate_id "$local_id" "Generated local session ID"; then
        return 1
    fi
    dest="$(acfs_session_child_path "$sessions_dir" "${local_id}.json")" || return 1
    acfs_session_require_new_destination "$sessions_dir" "$dest" || return 1

    # Stage on the destination filesystem for an atomic, no-clobber publish.
    tmp_publish=$(mktemp "${sessions_dir}/.${local_id}.XXXXXX.tmp") || return 1
    if ! cp -- "$tmp_normalized" "$tmp_publish" ||
       ! acfs_session_publish_new_file "$tmp_publish" "$sessions_dir" "$dest"; then
        log_error "Failed to write imported session: $dest"
        return 1
    fi

    printf '\n%s\n\nImported as: %s\nView with: show_session %s\n' "$summary" "$local_id" "$local_id"
)

# Show an imported session
# Usage: show_session <id> [--format json|markdown|summary]
show_session() {
    local session_id="" format="summary"
    local sessions_dir=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --format)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    log_error "--format requires a value (json, markdown, or summary)"
                    return 1
                fi
                format="$2"
                shift 2
                ;;
            -*) shift ;;
            *) session_id="$1"; shift ;;
        esac
    done

    if [[ -z "$session_id" ]]; then
        log_error "Session ID required"
        return 1
    fi
    if ! acfs_session_validate_id "$session_id" "Session ID"; then
        return 1
    fi

    sessions_dir="$(acfs_session_storage_dir)" || return 1

    local file=""
    file="$(acfs_session_child_path "$sessions_dir" "${session_id}.json")" || return 1
    if [[ ! -f "$file" ]] || [[ -L "$file" ]]; then
        log_error "Session not found: $session_id"
        return 1
    fi

    case "$format" in
        json) jq '.' "$file" ;;
        markdown)
            jq -r '
                "# Session: \(.session_id)\n",
                "**Agent:** \(.agent)  ",
                "**Turns:** \(.stats.turns // 0)\n",
                "## Transcript\n",
                (.sanitized_transcript[:20][] |
                    "### \(.role) (\(.timestamp[:19]))\n\n\(.content)\n"
                )
            ' "$file" 2>/dev/null
            ;;
        *)
            jq -r '
                "Session: \(.session_id)",
                "Agent: \(.agent)  Model: \(.model // "unknown")",
                "Turns: \(.stats.turns // 0)\n",
                "First exchanges:",
                (.sanitized_transcript[:4][] |
                    "  [\(.role)]: \(.content[:80] | gsub("\n"; " "))..."
                )
            ' "$file" 2>/dev/null
            ;;
    esac
}

# List imported sessions
list_imported_sessions() {
    local sessions_dir=""
    sessions_dir="$(acfs_session_storage_dir 2>/dev/null || true)"

    if [[ -z "$sessions_dir" ]] || [[ ! -d "$sessions_dir" ]]; then
        echo "No imported sessions. Import with: import_session <file.json>"
        return 0
    fi

    echo ""
    echo "Imported Sessions:"
    printf "  %-10s %-12s %-20s\n" "ID" "AGENT" "SESSION_ID"
    echo "  $(printf '%.0s-' {1..50})"

    for f in "$sessions_dir"/*.json; do
        [[ -f "$f" ]] || continue
        [[ ! -L "$f" ]] || continue
        local id; id=$(basename "$f" .json)
        jq -r '"  \("'"$id"'")   \(.agent[:12])   \(.session_id)"' "$f" 2>/dev/null
    done
}
