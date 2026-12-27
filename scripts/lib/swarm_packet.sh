#!/usr/bin/env bash
# ============================================================
# ACFS Swarm Packet - per-agent startup packet generator
#
# Builds a bounded prompt packet for one Beads issue. The packet
# packages current repo instructions, Beads metadata, bounded CASS/CM context,
# and Agent Mail/RCH/UBS workflow commands for NTM prompt injection.
# ============================================================

set -euo pipefail

SWARM_PACKET_FORMAT="markdown"
SWARM_PACKET_BEAD_ID=""
SWARM_PACKET_BEAD_FILE=""
SWARM_PACKET_REPO_ROOT="${PWD}"
SWARM_PACKET_AGENT_NAME="${AGENT_NAME:-agent}"
SWARM_PACKET_ROLE="implementation"
SWARM_PACKET_MAX_CHARS=9000
SWARM_PACKET_CM_FILE=""
SWARM_PACKET_CASS_FILE=""
SWARM_PACKET_AGENTS_FILE=""
SWARM_PACKET_README_FILE=""
SWARM_PACKET_NO_LIVE_CONTEXT=false
SWARM_PACKET_WARNINGS=()

swarm_packet_usage() {
    cat <<'EOF'
Usage: acfs swarm packet --bead ID [OPTIONS]
       acfs swarm packet --deliver PACKET.json --help
       acfs swarm packet --deliver-batch BATCH.json [--expect-sha256 HASH --send]
       acfs swarm packet --prepare-batch DIRECTORY --help

Options:
  --json                Emit machine-readable JSON
  --markdown            Emit Markdown packet (default)
  --bead ID             Beads issue ID, for example bd-1234
  --bead-id ID          Alias for --bead
  --bead-file FILE      Read Beads JSON from a fixture or saved br show output
  --repo PATH           Repository root (default: current directory)
  --agent-name NAME     Agent identity or launch slot label
  --role NAME           Agent role hint (default: implementation)
  --max-chars N         Maximum Markdown packet size (default: 9000)
  --agents-file FILE    AGENTS.md path override
  --readme-file FILE    README.md path override
  --cm-file FILE        Bounded CM context fixture
  --cass-file FILE      Bounded CASS search fixture
  --no-live-context     Do not run cm or cass when fixture files are absent
  --help, -h            Show this help

The generator does not update Beads, send Agent Mail, reserve files, start agents,
run builds, or edit generated files. Live CM retrieval may update memory/history
caches. Use --no-live-context or saved context files to avoid those backend writes.
Python 3 and jq are required. Inputs are limited to 1 MiB; each live probe has a
12-second deadline. Credentials are redacted before text is shortened for a packet.
EOF
}

swarm_packet_parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --json)
                SWARM_PACKET_FORMAT="json"
                shift
                ;;
            --markdown)
                SWARM_PACKET_FORMAT="markdown"
                shift
                ;;
            --bead|--bead-id)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: $1 requires a Beads issue ID" >&2
                    return 2
                fi
                SWARM_PACKET_BEAD_ID="$2"
                shift 2
                ;;
            --bead-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --bead-file requires a path" >&2
                    return 2
                fi
                SWARM_PACKET_BEAD_FILE="$2"
                shift 2
                ;;
            --repo)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --repo requires a path" >&2
                    return 2
                fi
                SWARM_PACKET_REPO_ROOT="$2"
                shift 2
                ;;
            --agent-name)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --agent-name requires a value" >&2
                    return 2
                fi
                SWARM_PACKET_AGENT_NAME="$2"
                shift 2
                ;;
            --role)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --role requires a value" >&2
                    return 2
                fi
                SWARM_PACKET_ROLE="$2"
                shift 2
                ;;
            --max-chars)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --max-chars requires a positive integer" >&2
                    return 2
                fi
                SWARM_PACKET_MAX_CHARS="$2"
                shift 2
                ;;
            --agents-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --agents-file requires a path" >&2
                    return 2
                fi
                SWARM_PACKET_AGENTS_FILE="$2"
                shift 2
                ;;
            --readme-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --readme-file requires a path" >&2
                    return 2
                fi
                SWARM_PACKET_README_FILE="$2"
                shift 2
                ;;
            --cm-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --cm-file requires a path" >&2
                    return 2
                fi
                SWARM_PACKET_CM_FILE="$2"
                shift 2
                ;;
            --cass-file)
                if [[ -z "${2:-}" || "$2" == -* ]]; then
                    echo "Error: --cass-file requires a path" >&2
                    return 2
                fi
                SWARM_PACKET_CASS_FILE="$2"
                shift 2
                ;;
            --no-live-context)
                SWARM_PACKET_NO_LIVE_CONTEXT=true
                shift
                ;;
            --help|-h)
                swarm_packet_usage
                return 100
                ;;
            *)
                echo "Error: unknown option: $1" >&2
                echo "Run 'acfs swarm packet --help' for usage." >&2
                return 2
                ;;
        esac
    done

    if [[ -z "$SWARM_PACKET_BEAD_ID" && -z "$SWARM_PACKET_BEAD_FILE" ]]; then
        echo "Error: --bead or --bead-file is required" >&2
        return 2
    fi

    if [[ ! "$SWARM_PACKET_MAX_CHARS" =~ ^[0-9]+$ ]] || (( SWARM_PACKET_MAX_CHARS < 2000 )); then
        echo "Error: --max-chars requires an integer >= 2000" >&2
        return 2
    fi

    if [[ ! -d "$SWARM_PACKET_REPO_ROOT" ]]; then
        echo "Error: repository root not found: $SWARM_PACKET_REPO_ROOT" >&2
        return 2
    fi

    SWARM_PACKET_REPO_ROOT="$(CDPATH= cd -P -- "$SWARM_PACKET_REPO_ROOT" && pwd -P)" || return 2
    if [[ -z "$SWARM_PACKET_AGENTS_FILE" ]]; then
        SWARM_PACKET_AGENTS_FILE="$SWARM_PACKET_REPO_ROOT/AGENTS.md"
    fi
    if [[ -z "$SWARM_PACKET_README_FILE" ]]; then
        SWARM_PACKET_README_FILE="$SWARM_PACKET_REPO_ROOT/README.md"
    fi
}

swarm_packet_binary_path() {
    local name="${1:-}"
    local path_value=""

    [[ -n "$name" ]] || return 1
    case "$name" in
        .|..|*/*) return 1 ;;
    esac

    path_value="$(command -v "$name" 2>/dev/null || true)"
    [[ -n "$path_value" && -x "$path_value" ]] || return 1
    printf '%s\n' "$path_value"
}

# Validate complete bounded bytes before Bash can discard NULs or a byte cut can
# break a UTF-8 character/quoted credential. Do not return a partial input.
swarm_packet_read_text_file() {
    local path_value="$1"
    local label="$2"
    python3 -I - "$path_value" "$label" <<'PY_ACFS_PACKET_FILE'
import os
import stat
import sys

LIMIT = 1048576
path, label = sys.argv[1:]
try:
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise ValueError("must be a regular file")
        data = stream.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise ValueError("exceeds 1 MiB")
    if b"\x00" in data:
        raise ValueError("contains a NUL byte")
    data.decode("utf-8")
    sys.stdout.buffer.write(data)
except UnicodeError:
    print("Error: " + label + " is not valid UTF-8 text", file=sys.stderr)
    sys.exit(2)
except ValueError as exc:
    print("Error: " + label + " " + str(exc), file=sys.stderr)
    sys.exit(2)
except OSError:
    print("Error: " + label + " could not be read", file=sys.stderr)
    sys.exit(2)
PY_ACFS_PACKET_FILE
}

swarm_packet_read_file_excerpt() {
    local path_value="$1"
    local label="$2"
    local max_chars="$3"
    local excerpt=""

    if [[ ! -f "$path_value" ]]; then
        SWARM_PACKET_WARNINGS+=("$label not found: $path_value")
        return 0
    fi

    excerpt="$(swarm_packet_read_text_file "$path_value" "$label")" || return 2
    excerpt="$(swarm_packet_sanitize_context_text "$excerpt" source)" || return 2
    swarm_packet_limit_text "$excerpt" "$max_chars"
}

swarm_packet_limit_text() {
    local text="$1"
    local max_chars="$2"
    local notice="${3:-[truncated for packet size]}"

    # Count Unicode characters independently of the caller's locale. Never cut
    # through an encoded character, including in the final delivered Markdown.
    printf '%s' "$text" | python3 -I -c '
import sys
try:
    text = sys.stdin.buffer.read().decode("utf-8")
except UnicodeError:
    print("Error: packet text is not valid UTF-8", file=sys.stderr)
    sys.exit(2)
limit = int(sys.argv[1])
if len(text) > limit:
    text = text[:limit] + "\n" + sys.argv[2]
sys.stdout.buffer.write(text.encode("utf-8"))
' "$max_chars" "$notice"
}

swarm_packet_sanitize_context_text() {
    local text="$1"
    local -a context_rules=()
    # Context services return both structured JSON and shell snippets inside
    # JSON strings. Decode those strings before masking complete quoted values;
    # a raw text substitution can otherwise leave the rest of a password behind.
    # jq is already required by the packet generator. Work on string tokens,
    # not whole parsed objects: serializing a whole object can round public
    # identifiers with older jq versions. Leave other bytes and metadata intact.
    text="$(printf '%s' "$text" | jq -Rrs '
      # Opaque credentials occur in JSON fields, HTTP headers, environment
      # assignments and CLI flags. Match complete suffixes, preserving metadata
      # such as service_api_key_count, X-Api-Key-Count and clientSecretPolicy.
      def aliases:
        "password|passwd|secret|token|api[_-]?secret|(?:api|secret|access|private)[_-]?key|MYSQL_PWD"
        + "|(?:access|refresh|id|auth)[_-]?token|client[_-]?secret";
      def header_name: "(?i:(?:proxy[-_]?)?authorization|(?:set[-_]?)?cookie)";
      def credential_name:
        "(?i:(?:[a-z0-9]+[._-])*(?:" + aliases + "))"
        + "|[A-Za-z][A-Za-z0-9]*(?:Password|Passwd|Secret|Token|ApiKey|APIKey|SecretKey|AccessKey|PrivateKey)"
        + "|[A-Z0-9_]*(?:PASSWORD|PASSWD|SECRET|TOKEN|API_?KEY|ACCESS_KEY|PRIVATE_KEY)[A-Z0-9_]*";
      def string_token: "\"(?:\\\\.|[^\"\\\\])*\"";
      # HTTP clients commonly represent repeated Set-Cookie fields as a list.
      # Mask its string tokens in place, preserving empty entries and spacing.
      def string_list:
        "\\[\\s*(?:" + string_token + "(?:\\s*,\\s*" + string_token + ")*)?\\s*\\]";
      def mask_field_value:
        if . == "\"\"" or . == "null" or . == "false"
          or test("^-?0(?:[.]0+)?(?:[eE][+-]?[0-9]+)?$")
          or test("^(?:\\[\\s*\\]|\\{\\s*\\})$") then .
        elif test("^" + string_list + "$") then
          gsub("(?<item>" + string_token + ")";
            if .item == "\"\"" then .item else "\"[redacted]\"" end)
        else "\"[redacted]\"" end;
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
            # Malformed or truncated containers have no trustworthy end.
            # Keep their entire remaining tail out of the resulting packet.
            | if (try ($tail[:$length] | fromjson | true) catch false)
              then $length else ($tail | length) end
          else
            ([match("^(?:-?(?:0|[1-9][0-9]*)(?:[.][0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null)(?=[\\s,}\\]]|$)")][0].length
              // ($tail | length))
          end;
      def redact_fields:
        # Find complete field names before examining their values. Tokenizing
        # arbitrary prose as JSON strings can swallow the opening quote of a
        # credential field after an earlier unmatched quote.
        . as $text
        | reduce (match(string_token + "\\s*:\\s*"; "g")) as $field
          ({parts:[], end:0};
            if $field.offset < .end then .
            else (try ($field.string | match("^" + string_token).string | fromjson) catch null) as $key
              | if ($key != null and ($key | test("^(" + credential_name + "|" + header_name + ")$"))) then
                  ($field.offset + $field.length) as $start
                  | ($text[$start:] | field_value_length) as $length
                  | .parts += [$text[.end:$start], ($text[$start:($start + $length)] | mask_field_value)]
                  | .end = ($start + $length)
                else . end
            end)
        # Splice original slices rather than re-serializing JSON: public large
        # integers, exponent notation, spacing and source quotations stay exact.
        | (.parts + [$text[.end:]] | join(""));
      # Authorization schemes and cookie headers can carry several credentials
      # and quoted parameters. Keep them out of the scalar
      # assignment matcher, which would mask only Bearer/Basic and leak its tail.
      # Match once: rematching a masked quoted curl header could swallow its
      # public URL. Complete quoted values also take priority over line bounds.
      def redact_headers:
        ("\\b(?:" + header_name + ")[ \\t]*:[ \\t]*") as $header
        | gsub(
            "\u0027(?<single_prefix>[ \\t]*" + $header + ")(?:\\\\.|[^\u0027\\\\])+(?<single_tail>\u0027|$)"
            + "|\"(?<double_prefix>[ \\t]*" + $header + ")(?:\\\\.|[^\"\\\\])+(?<double_tail>\"|$)"
            + "|(?<double_value_prefix>" + $header + ")\"(?:\\\\.|[^\"\\\\])+(?<double_value_tail>\"|$)"
            + "|(?<single_value_prefix>" + $header + ")\u0027(?:\\\\.|[^\u0027\\\\])+(?<single_value_tail>\u0027|$)"
            + "|(?<line_prefix>" + $header + ")[^\\r\\n]+";
            if .single_prefix != null then "\u0027\(.single_prefix)[credential redacted]\(.single_tail)"
            elif .double_prefix != null then "\"\(.double_prefix)[credential redacted]\(.double_tail)"
            elif .double_value_prefix != null then "\(.double_value_prefix)\"[credential redacted]\(.double_value_tail)"
            elif .single_value_prefix != null then "\(.single_value_prefix)\u0027[credential redacted]\(.single_value_tail)"
            else "\(.line_prefix)[credential redacted]" end);
      # Apply value patterns to decoded strings, before re-encoding them into
      # JSON. A whole-document sed pass misses Unicode-escaped token prefixes
      # and PEM markers in nested session records. Preserve public JSON number
      # bytes and endpoint metadata; only URL userinfo containing a password is
      # a credential (ssh://git@host and ordinary host:port URLs stay useful).
      # Some text logs retain escaped slashes without forming a JSON document.
      def url_slash: "(?:/|\\\\/)";
      def webhook_url:
        "(?i:https?:" + url_slash + "{2}(?:hooks[.]slack(?:-gov)?[.]com" + url_slash
        + "services" + url_slash + "[A-Za-z0-9_-]+" + url_slash + "[A-Za-z0-9_-]+" + url_slash
        + "|(?:canary[.]|ptb[.])?discord(?:app)?[.]com" + url_slash + "api" + url_slash
        + "(?:v[0-9]+" + url_slash + ")?webhooks" + url_slash + "[0-9]+" + url_slash
        + "))[A-Za-z0-9_-]{8,}[^\\s\"\u0027<>`)]*";
      def redact_values:
        gsub("-----BEGIN (?<kind>[^-\\r\\n]*PRIVATE KEY[^-\\r\\n]*)-----(?s:.*?)(?:-----END \\k<kind>-----|\\z)";
          "[private key redacted]")
        | gsub("(?<scheme>[A-Za-z][A-Za-z0-9+.-]*:" + url_slash + "{2})[^\\s/@?#\"\u0027<>`]*:[^\\s/@?#\"\u0027<>`]+@";
          "\(.scheme)[credentials redacted]@")
        | gsub("(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}"; "[github token redacted]")
        | gsub("github_pat_[A-Za-z0-9_]{20,}"; "[github token redacted]")
        | gsub("tskey-[A-Za-z0-9-]{10,}"; "[tailscale key redacted]")
        | gsub("AIza[A-Za-z0-9_-]{35,}"; "[google api key redacted]")
        | gsub(webhook_url; "[webhook url redacted]")
        | gsub("sk-[A-Za-z0-9_-]{20,}"; "[api key redacted]")
        | gsub("hvs\\.[A-Za-z0-9_-]{20,}"; "[vault token redacted]")
        | gsub("xox[bpsar]-[A-Za-z0-9-]{10,}"; "[slack token redacted]")
        | gsub("AKIA[0-9A-Z]{16}"; "[aws key id redacted]")
        | gsub("\\b(?<scheme>(?i:Bearer))[ \\t]+[A-Za-z0-9._~+/-]{10,}=*"; "\(.scheme) [bearer token redacted]")
        | gsub("eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}"; "[jwt redacted]");
      def redact_text:
        redact_fields
        | redact_headers
        # An empty shell assignment must not consume the next command. Keep
        # multiline YAML support and handle both --key=value and --key value.
        | ("(?<prefix>\\b(?:" + credential_name + ")\\b(?:[ \\t]*=[ \\t]*|\\s*:\\s*)"
           + "|(?<![A-Za-z0-9_.-])--(?:" + credential_name + ")[ \\t]+(?![ \\t-]))") as $prefix
        | gsub($prefix + "(?<opening>\\\\[\"\u0027])[^\\r\\n]*";
            "\(.prefix)\(.opening)[redacted]\(.opening)")
        | gsub($prefix + "\"(?<value>(?:\\\\.|[^\"\\\\])+)(?<tail>\"|$)";
            "\(.prefix)\"[redacted]\(.tail)")
        | gsub($prefix + "\u0027(?<value>(?:\\\\.|[^\u0027\\\\])+)(?<tail>\u0027|$)";
            "\(.prefix)\u0027[redacted]\(.tail)")
        | gsub($prefix + "(?:\\\\(?:\\r?\\n|.)|[^\\s\"\u0027\\\\])+"; "\(.prefix)[redacted]")
        | redact_values;
      def redact_context:
        . as $input | (try ($input | fromjson | true) catch false) as $is_json
        | redact_fields
        | gsub("(?<literal>" + string_token + ")";
            .literal as $raw
            | (try ($raw | fromjson) catch null) as $value
            | if $value == null then $raw
              else ($value | redact_context) as $safe
                | if $safe == $value then $raw else $safe | tojson end
              end)
        | if $is_json then . else redact_text end;
      redact_context
    ')" || {
        echo "Error: credential redaction failed; no packet was created" >&2
        return 1
    }
    # Repository quotations are current instructions, not generated advice.
    # Preserve their command spellings (including forbidden-command examples)
    # while still removing credentials. Historical hints receive the recommended
    # br/bv/rch forms; titles and tags retain their literal tool names.
    if [[ "${2:-}" != "metadata" && "${2:-}" != "source" ]]; then
        context_rules=(
            -e 's/^([[:space:]]*)bv([[:space:]]*)$/\1bv --robot-next\2/g'
            -e 's/^([[:space:]]*)bd[[:space:]]+/\1br /g'
            -e 's/^([[:space:]]*)cargo[[:space:]]+(test|build|clippy)/\1rch exec -- cargo \2/g'
        )
    fi
    if [[ "${2:-}" != "source" ]]; then
        context_rules+=(
            -e 's/rm[[:space:]]+-rf/[unsafe cleanup command redacted]/g'
            -e 's/git[[:space:]]+reset[[:space:]]+--hard/[destructive git command redacted]/g'
            -e 's/git[[:space:]]+clean[[:space:]]+-fd/[destructive git cleanup command redacted]/g'
        )
    fi
    if (( ${#context_rules[@]} )); then
        printf '%s\n' "$text" | sed -E "${context_rules[@]}"
    else
        printf '%s\n' "$text"
    fi
}

# Bound each live probe before its output reaches Bash. A plain timeout can
# leave TERM-resistant descendants holding a pipe open, and trimming after
# command substitution does not bound memory. Python is already required for
# packet preparation/delivery; if unavailable, never run an unbounded fallback.
# Exit 124 means the deadline expired; 125 means output was excessive/invalid.
swarm_packet_run_bounded() {
    local timeout_seconds="$1"
    shift
    local python_bin=""
    python_bin="$(swarm_packet_binary_path python3 2>/dev/null || true)"
    if [[ -z "$python_bin" ]]; then
        echo "Error: Python 3 is required for bounded live packet retrieval" >&2
        return 127
    fi
    "$python_bin" -I - "$SWARM_PACKET_REPO_ROOT" "$timeout_seconds" "$@" <<'PY_ACFS_PACKET_PROBE'
import os
import selectors
import signal
import subprocess
import sys
import time

LIMIT = 1048576
cwd, duration, *argv = sys.argv[1:]
process = None
output = bytearray()
diagnostics = bytearray()


class OutputLimit(Exception):
    pass


def cancelled(signum, frame):
    raise KeyboardInterrupt


for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
    signal.signal(sig, cancelled)

try:
    deadline = time.monotonic() + float(duration)
    process = subprocess.Popen(argv, cwd=cwd, stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               start_new_session=True)
    with selectors.DefaultSelector() as selector:
        selector.register(process.stdout, selectors.EVENT_READ, output)
        selector.register(process.stderr, selectors.EVENT_READ, diagnostics)
        while selector.get_map():
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise subprocess.TimeoutExpired(argv, float(duration))
            events = selector.select(remaining)
            if not events:
                raise subprocess.TimeoutExpired(argv, float(duration))
            for key, _ in events:
                chunk = os.read(key.fd, 16384)
                if not chunk:
                    selector.unregister(key.fileobj)
                    continue
                if len(output) + len(diagnostics) + len(chunk) > LIMIT:
                    raise OutputLimit
                key.data.extend(chunk)
    code = process.wait(timeout=max(0.001, deadline - time.monotonic()))
    if code != 0:
        sys.exit(code if code >= 0 else 128 - code)
    # Shell variables cannot preserve NULs; refuse instead of silently changing
    # an issue ID or credential. Invalid UTF-8 must not become trusted context.
    output.decode("utf-8")
    if b"\x00" in output:
        raise OutputLimit
    sys.stderr.buffer.write(diagnostics)
    sys.stdout.buffer.write(output)
except subprocess.TimeoutExpired:
    print("Error: packet retrieval exceeded its time limit", file=sys.stderr)
    sys.exit(124)
except (OutputLimit, UnicodeError):
    print("Error: packet retrieval output exceeds 1 MiB or is not valid UTF-8 text", file=sys.stderr)
    sys.exit(125)
except KeyboardInterrupt:
    print("Error: packet retrieval interrupted", file=sys.stderr)
    sys.exit(130)
except OSError:
    print("Error: packet retrieval could not run", file=sys.stderr)
    sys.exit(127)
finally:
    if process is not None:
        # Kill the entire session group even after its leader exits: a child may
        # retain stdout/stderr or keep working after the original probe finishes.
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=1)
        except subprocess.TimeoutExpired:
            # A kernel-blocked child may not reap immediately after SIGKILL;
            # cleanup must not turn a bounded probe into another unbounded wait.
            pass
        process.stdout.close()
        process.stderr.close()
PY_ACFS_PACKET_PROBE
}

swarm_packet_collect_tool_context() {
    local tool_name="$1"
    local fixture_file="$2"
    local query="$3"
    local -a context_command=()

    if [[ -n "$fixture_file" ]]; then
        [[ -f "$fixture_file" ]] || return 0
        swarm_packet_read_text_file "$fixture_file" "$tool_name context fixture"
        return $?
    fi

    if [[ "$SWARM_PACKET_NO_LIVE_CONTEXT" == true ]]; then
        SWARM_PACKET_WARNINGS+=("$tool_name context unavailable: no fixture file supplied and live context disabled")
        return 0
    fi

    if ! swarm_packet_binary_path "$tool_name" >/dev/null 2>&1; then
        SWARM_PACKET_WARNINGS+=("$tool_name context unavailable: command not found")
        return 0
    fi

    if [[ "$tool_name" == "cm" ]]; then
        context_command=(cm context "$query" --workspace "$SWARM_PACKET_REPO_ROOT" --limit 5 --history 3 --json)
    else
        # Startup retrieval must not launch index maintenance or model work.
        # The summary preset omits snippets, which agents need for useful hints.
        context_command=(cass search "$query" --workspace "$SWARM_PACKET_REPO_ROOT" --limit 5
            --fields "title,snippet,source_path,line_number,agent" --json --max-tokens 1200
            --mode lexical --no-maintenance)
    fi
    # Keep CLI diagnostics on stderr, not in agent prompts. The caller records
    # failures: an array mutation here would be lost in command substitution.
    # The caller redacts this complete bounded text before shortening it. Cutting
    # inside a quoted JSON secret first can make the credential unrecognizable.
    swarm_packet_run_bounded 12 "${context_command[@]}"
}

swarm_packet_collect_bead_json() {
    local raw_json=""

    if [[ -n "$SWARM_PACKET_BEAD_FILE" ]]; then
        if [[ ! -f "$SWARM_PACKET_BEAD_FILE" ]]; then
            echo "Error: bead file not found: $SWARM_PACKET_BEAD_FILE" >&2
            return 2
        fi
        raw_json="$(swarm_packet_read_text_file "$SWARM_PACKET_BEAD_FILE" "Beads JSON")" || return 2
    else
        if ! swarm_packet_binary_path br >/dev/null 2>&1; then
            echo "Error: br is required when --bead-file is not supplied" >&2
            return 2
        fi
        raw_json="$(BEADS_DIR="$SWARM_PACKET_REPO_ROOT/.beads" swarm_packet_run_bounded 12 br show "$SWARM_PACKET_BEAD_ID" --json --no-db)" || {
            echo "Error: Beads retrieval failed; no packet was created" >&2
            return 2
        }
    fi

    if ! jq -e . >/dev/null 2>&1 <<<"$raw_json"; then
        echo "Error: Beads JSON is malformed" >&2
        return 2
    fi

    jq -ces --arg id "$SWARM_PACKET_BEAD_ID" '
      if length == 1 then .[0] else error("expected one Beads JSON document") end
      | (if type == "array" then . elif type == "object" then [.] else [] end)
      | (if $id != "" then map(select(.id == $id)) else . end)
      | if length == 1 then .[0] else error("expected exactly one selected Bead") end
      | if (.id | type) == "string" and (.id | test("^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$"))
           and all(.description, .design, .acceptance_criteria; . == null or type == "string")
        then . else error("invalid Bead identity or task brief") end
    ' <<<"$raw_json"
}

swarm_packet_indent_text() {
    sed 's/^/    /'
}

swarm_packet_json_array_from_args() {
    local jq_bin="$1"
    shift

    if [[ $# -eq 0 ]]; then
        printf '[]'
        return 0
    fi

    # Preserve each argument, including embedded newlines, as one JSON string.
    # Not through a NUL-separated pipe: jq 1.6 (Ubuntu 22.04) stops at the first NUL.
    "$jq_bin" -n '$ARGS.positional' --args -- "$@"
}

swarm_packet_build_markdown() {
    local bead_id="$1"
    local bead_title="$2"
    local bead_status="$3"
    local bead_priority="$4"
    local bead_labels="$5"
    local agents_excerpt="$6"
    local readme_excerpt="$7"
    local cm_context="$8"
    local cass_context="$9"
    local warnings_block="${10}"
    local task_brief="${11}"
    local context_safety_note="${12}"
    local agents_block=""
    local readme_block=""
    local cm_block=""
    local cass_block=""

    agents_block="$(printf '%s\n' "$agents_excerpt" | swarm_packet_indent_text)"
    readme_block="$(printf '%s\n' "$readme_excerpt" | swarm_packet_indent_text)"
    cm_block="$(printf '%s\n' "$cm_context" | swarm_packet_indent_text)"
    cass_block="$(printf '%s\n' "$cass_context" | swarm_packet_indent_text)"

    cat <<EOF
# ACFS Swarm Startup Packet

Agent: $SWARM_PACKET_AGENT_NAME
Role: $SWARM_PACKET_ROLE
Repository: $SWARM_PACKET_REPO_ROOT
Bead: $bead_id
Title: $bead_title
Status: $bead_status
Priority: $bead_priority
Labels: $bead_labels

## Assigned Task

$task_brief

## Source Priority

1. Current AGENTS.md, README.md, and live code in this repository.
2. Current Beads output for $bead_id.
3. Agent Mail reservations and inbox state.
4. Bounded CM and CASS context below, used only as hints because it may drift.

$context_safety_note

## Start Checks

Run these before editing:

    bv --robot-next
    bv --robot-triage
    br ready --json
    br show $bead_id --json

Confirm $bead_id is still ready or intentionally assigned to you. If live Beads or repo instructions disagree with this packet, follow the live repo.

## Agent Mail

Use MCP Agent Mail before editing:

    fetch_inbox(project_key="$SWARM_PACKET_REPO_ROOT", agent_name="$SWARM_PACKET_AGENT_NAME", include_bodies=true)
    acknowledge_message(project_key="$SWARM_PACKET_REPO_ROOT", agent_name="$SWARM_PACKET_AGENT_NAME", message_id=<id>)
    file_reservation_paths(project_key="$SWARM_PACKET_REPO_ROOT", agent_name="$SWARM_PACKET_AGENT_NAME", paths=[<exact files>], exclusive=true, reason="$bead_id")
    send_message(project_key="$SWARM_PACKET_REPO_ROOT", sender_name="$SWARM_PACKET_AGENT_NAME", to=[<recipient>], thread_id="$bead_id", subject="[$bead_id] Start: $bead_title", body_md=<short plan>)

Reserve only the files you will edit. If reservations conflict, narrow the path set or pick another ready Bead.

## Work Rules

- Keep the slice narrow and tied to $bead_id.
- Do not manually edit generated files under scripts/generated.
- Do not delete files or run destructive cleanup.
- Use only robot BV modes in automated sessions.
- Use RCH for CPU-heavy Rust gates:

    rch exec -- cargo test
    rch exec -- cargo clippy

- Run focused gates first, then widen to the repo-required gates for touched surfaces.
- Run UBS on changed files before committing:

    ubs \$(git diff --name-only --cached)

## Closeout

After implementation and verification:

    br close $bead_id --reason "Completed"
    br sync --flush-only
    git push origin main
    git push origin main:master

Then release Agent Mail reservations and send a completion message in thread $bead_id with commit, gates, and any follow-up Beads.

## Drift Checks

- Re-read AGENTS.md and README.md sections that affect the touched files.
- Re-run br show $bead_id --json before closing.
- Check git status before staging so peer work is not included.
- Treat CM and CASS context as stale unless current files confirm it.

## Current Repo Instructions Excerpt

$agents_block

## README Excerpt

$readme_block

## CM Context

$cm_block

## CASS Context

$cass_block

## Packet Warnings

$warnings_block
EOF
}

swarm_packet_build_report() {
    local jq_bin=""
    local bead_json=""
    local bead_id=""
    local bead_title=""
    local bead_status=""
    local bead_priority=""
    local bead_labels_json=""
    local bead_labels_text=""
    local label_json="" label=""
    local -a safe_labels=()
    local query=""
    local task_brief=""
    local agents_excerpt=""
    local readme_excerpt=""
    local cm_context=""
    local cass_context=""
    local warnings_json=""
    local warnings_block=""
    local packet_markdown=""
    local packet_char_count=0
    local output_truncated=false
    local truncate_limit=0
    local status_value="pass"
    local cm_warning_count_before=0
    local cass_warning_count_before=0
    local context_status=0
    local live_cm_context=false
    local context_safety_note="Generation uses read-only context retrieval."

    jq_bin="$(swarm_packet_binary_path jq 2>/dev/null || true)"
    if [[ -z "$jq_bin" ]]; then
        echo "Error: jq is required for swarm packet generation" >&2
        return 2
    fi
    if ! swarm_packet_binary_path python3 >/dev/null 2>&1; then
        echo "Error: Python 3 is required for packet input validation" >&2
        return 2
    fi

    bead_json="$(swarm_packet_collect_bead_json)" || return 2
    bead_id="$("$jq_bin" -r --arg fallback "$SWARM_PACKET_BEAD_ID" '.id // $fallback' <<<"$bead_json")"
    bead_title="$("$jq_bin" -r '.title // "Untitled Bead"' <<<"$bead_json")"
    bead_title="$(swarm_packet_sanitize_context_text "$bead_title" metadata)" || return 2
    bead_status="$("$jq_bin" -r '.status // "unknown"' <<<"$bead_json")"
    bead_status="$(swarm_packet_sanitize_context_text "$bead_status" metadata)" || return 2
    bead_priority="$("$jq_bin" -r '(.priority // "unknown") | tostring' <<<"$bead_json")"
    bead_priority="$(swarm_packet_sanitize_context_text "$bead_priority" metadata)" || return 2
    # Validate before process substitution: a jq failure in its producer would
    # otherwise become an apparently successful empty label list.
    if ! bead_labels_json="$("$jq_bin" -c '
      (if .labels == null then [] else .labels end) |
      if type != "array" then error("Bead labels must be an array of strings")
      elif all(.[]; type == "string") then .
      else error("Bead labels must be an array of strings") end
    ' <<<"$bead_json")"; then
        return 2
    fi
    while IFS= read -r label_json; do
        label="$("$jq_bin" -r . <<<"$label_json")"
        label="$(swarm_packet_sanitize_context_text "$label" metadata)" || return 2
        safe_labels+=("$label")
    done < <("$jq_bin" -c '.[]' <<<"$bead_labels_json")
    bead_labels_json="$(swarm_packet_json_array_from_args "$jq_bin" "${safe_labels[@]}")"
    bead_labels_text="$("$jq_bin" -r 'if length == 0 then "none" else join(", ") end' <<<"$bead_labels_json")"

    if [[ -z "$bead_id" || "$bead_id" == "null" ]]; then
        echo "Error: Beads JSON did not include an issue id" >&2
        return 2
    fi
    SWARM_PACKET_BEAD_ID="$bead_id"

    # The delivered prompt needs the actual task, not just its title. Keep
    # acceptance criteria alongside the description; never silently omit them.
    task_brief="$("$jq_bin" -r '
      [["Description", .description], ["Design", .design], ["Acceptance criteria", .acceptance_criteria]]
      | map(select(.[1] != null and .[1] != ""))
      | if length == 0 then "No task brief recorded. Read the current Bead and agree on scope before editing."
        else .[] | "### " + .[0] + "\n\n" + .[1] + "\n" end
    ' <<<"$bead_json")"
    task_brief="$(swarm_packet_sanitize_context_text "$task_brief" source)" || return 2
    task_brief="$(printf '%s' "$task_brief" | swarm_packet_indent_text)"

    query="$bead_id $bead_title in $SWARM_PACKET_REPO_ROOT"
    if [[ ! -f "$SWARM_PACKET_AGENTS_FILE" ]]; then
        SWARM_PACKET_WARNINGS+=("AGENTS.md not found: $SWARM_PACKET_AGENTS_FILE")
    fi
    if [[ ! -f "$SWARM_PACKET_README_FILE" ]]; then
        SWARM_PACKET_WARNINGS+=("README.md not found: $SWARM_PACKET_README_FILE")
    fi

    agents_excerpt="$(swarm_packet_read_file_excerpt "$SWARM_PACKET_AGENTS_FILE" "AGENTS.md" 1800)" || return 2
    readme_excerpt="$(swarm_packet_read_file_excerpt "$SWARM_PACKET_README_FILE" "README.md" 1600)" || return 2

    cm_warning_count_before=${#SWARM_PACKET_WARNINGS[@]}
    if [[ -n "$SWARM_PACKET_CM_FILE" && ! -f "$SWARM_PACKET_CM_FILE" ]]; then
        SWARM_PACKET_WARNINGS+=("cm context unavailable: fixture not found: $SWARM_PACKET_CM_FILE")
    elif [[ -z "$SWARM_PACKET_CM_FILE" && "$SWARM_PACKET_NO_LIVE_CONTEXT" == true ]]; then
        SWARM_PACKET_WARNINGS+=("cm context unavailable: no fixture file supplied and live context disabled")
    elif [[ -z "$SWARM_PACKET_CM_FILE" ]] && ! swarm_packet_binary_path cm >/dev/null 2>&1; then
        SWARM_PACKET_WARNINGS+=("cm context unavailable: command not found")
    elif [[ -z "$SWARM_PACKET_CM_FILE" ]]; then
        live_cm_context=true
        context_safety_note="Generation leaves repository and Beads unchanged. Live CM retrieval may update memory/history caches."
    fi
    if cm_context="$(swarm_packet_collect_tool_context cm "$SWARM_PACKET_CM_FILE" "$query")"; then
        :
    else
        context_status=$?
        SWARM_PACKET_WARNINGS+=("cm context unavailable: command exited $context_status")
    fi
    cm_context="$(swarm_packet_sanitize_context_text "$cm_context")" || return 2
    cm_context="$(swarm_packet_limit_text "$cm_context" 1800)" || return 2
    if [[ -z "$cm_context" ]]; then
        if (( ${#SWARM_PACKET_WARNINGS[@]} == cm_warning_count_before )); then
            SWARM_PACKET_WARNINGS+=("cm context unavailable: command returned no output")
        fi
        cm_context="No CM context available. Continue from current repo files and Beads."
    fi

    cass_warning_count_before=${#SWARM_PACKET_WARNINGS[@]}
    if [[ -n "$SWARM_PACKET_CASS_FILE" && ! -f "$SWARM_PACKET_CASS_FILE" ]]; then
        SWARM_PACKET_WARNINGS+=("cass context unavailable: fixture not found: $SWARM_PACKET_CASS_FILE")
    elif [[ -z "$SWARM_PACKET_CASS_FILE" && "$SWARM_PACKET_NO_LIVE_CONTEXT" == true ]]; then
        SWARM_PACKET_WARNINGS+=("cass context unavailable: no fixture file supplied and live context disabled")
    elif [[ -z "$SWARM_PACKET_CASS_FILE" ]] && ! swarm_packet_binary_path cass >/dev/null 2>&1; then
        SWARM_PACKET_WARNINGS+=("cass context unavailable: command not found")
    fi
    if cass_context="$(swarm_packet_collect_tool_context cass "$SWARM_PACKET_CASS_FILE" "$query")"; then
        :
    else
        context_status=$?
        SWARM_PACKET_WARNINGS+=("cass context unavailable: command exited $context_status")
    fi
    cass_context="$(swarm_packet_sanitize_context_text "$cass_context")" || return 2
    cass_context="$(swarm_packet_limit_text "$cass_context" 1800)" || return 2

    if [[ -z "$cass_context" ]]; then
        if (( ${#SWARM_PACKET_WARNINGS[@]} == cass_warning_count_before )); then
            SWARM_PACKET_WARNINGS+=("cass context unavailable: command returned no output")
        fi
        cass_context="No CASS context available. Continue from current repo files and Beads."
    fi

    warnings_json="$(swarm_packet_json_array_from_args "$jq_bin" "${SWARM_PACKET_WARNINGS[@]}")"
    if [[ "$("$jq_bin" -r 'length' <<<"$warnings_json")" != "0" ]]; then
        status_value="warn"
        warnings_block="$("$jq_bin" -r '.[] | "- " + .' <<<"$warnings_json")"
    else
        warnings_block="- none"
    fi

    packet_markdown="$(swarm_packet_build_markdown \
        "$bead_id" \
        "$bead_title" \
        "$bead_status" \
        "$bead_priority" \
        "$bead_labels_text" \
        "$agents_excerpt" \
        "$readme_excerpt" \
        "$cm_context" \
        "$cass_context" \
        "$warnings_block" \
        "$task_brief" \
        "$context_safety_note")"

    packet_char_count="$(printf '%s' "$packet_markdown" | "$jq_bin" -Rs 'length')" || return 2
    if (( packet_char_count > SWARM_PACKET_MAX_CHARS )); then
        output_truncated=true
        truncate_limit=$((SWARM_PACKET_MAX_CHARS - 90))
        if (( truncate_limit < 1500 )); then
            truncate_limit="$SWARM_PACKET_MAX_CHARS"
        fi
        packet_markdown="$(swarm_packet_limit_text "$packet_markdown" "$truncate_limit" \
            $'\n[truncated: rerun with a larger --max-chars for more context]')" || return 2
    fi

    # The task brief above carries description/design/acceptance criteria.
    # Do not duplicate the raw Bead object into the shareable JSON packet.
    "$jq_bin" -n \
        --arg generated_at "$(date -Iseconds)" \
        --arg status "$status_value" \
        --arg agent_name "$SWARM_PACKET_AGENT_NAME" \
        --arg role "$SWARM_PACKET_ROLE" \
        --arg repo_root "$SWARM_PACKET_REPO_ROOT" \
        --arg agents_file "$SWARM_PACKET_AGENTS_FILE" \
        --arg readme_file "$SWARM_PACKET_README_FILE" \
        --arg bead_id "$bead_id" \
        --arg bead_title "$bead_title" \
        --arg bead_status "$bead_status" \
        --arg bead_priority "$bead_priority" \
        --argjson bead_labels "$bead_labels_json" \
        --arg agents_excerpt "$agents_excerpt" \
        --arg readme_excerpt "$readme_excerpt" \
        --arg cm_context "$cm_context" \
        --arg cass_context "$cass_context" \
        --argjson warnings "$warnings_json" \
        --arg packet_markdown "$packet_markdown" \
        --argjson max_chars "$SWARM_PACKET_MAX_CHARS" \
        --arg output_truncated "$output_truncated" \
        --arg live_cm_context "$live_cm_context" \
        '{
          schema_version: 1,
          generated_at: $generated_at,
          status: $status,
          agent: {name: $agent_name, role: $role},
          repository: {path: $repo_root, agents_file: $agents_file, readme_file: $readme_file},
          bead: {
            id: $bead_id,
            title: $bead_title,
            status: $bead_status,
            priority: $bead_priority,
            labels: $bead_labels
          },
          source_priority: [
            "Current AGENTS.md, README.md, and live code in this repository",
            "Current Beads output for the selected issue",
            "Agent Mail reservations and inbox state",
            "Bounded CM and CASS context as drift-prone hints"
          ],
          context: {
            agents_excerpt: $agents_excerpt,
            readme_excerpt: $readme_excerpt,
            cm: {
              status: (if ($cm_context | startswith("No CM context available.")) then "missing" else "available" end),
              text: $cm_context
            },
            cass: {
              status: (if ($cass_context | startswith("No CASS context available.")) then "missing" else "available" end),
              text: $cass_context
            }
          },
          commands: {
            start_checks: ["bv --robot-next", "bv --robot-triage", "br ready --json", ("br show " + $bead_id + " --json")],
            agent_mail: [
              "fetch_inbox(project_key=\"" + $repo_root + "\", agent_name=\"" + $agent_name + "\", include_bodies=true)",
              "acknowledge_message(project_key=\"" + $repo_root + "\", agent_name=\"" + $agent_name + "\", message_id=<id>)",
              "file_reservation_paths(project_key=\"" + $repo_root + "\", agent_name=\"" + $agent_name + "\", paths=[<exact files>], exclusive=true, reason=\"" + $bead_id + "\")",
              "send_message(project_key=\"" + $repo_root + "\", sender_name=\"" + $agent_name + "\", to=[<recipient>], thread_id=\"" + $bead_id + "\", subject=\"[" + $bead_id + "] Start: " + $bead_title + "\", body_md=<short plan>)"
            ],
            gates: ["rch exec -- cargo test", "rch exec -- cargo clippy", "ubs $(git diff --name-only --cached)"],
            closeout: ["br close " + $bead_id + " --reason \"Completed\"", "br sync --flush-only", "git push origin main", "git push origin main:master"]
          },
          drift_checks: [
            "Re-read AGENTS.md and README.md sections that affect the touched files",
            "Re-run br show " + $bead_id + " --json before closing",
            "Check git status before staging so peer work is not included",
            "Treat CM and CASS context as stale unless current files confirm it"
          ],
          safety: {
            read_only: ($live_cm_context != "true"),
            live_cm_context_requested: ($live_cm_context == "true"),
            launches_agents: false,
            mutates_beads: false,
            sends_agent_mail: false,
            reserves_files: false,
            runs_builds: false,
            edits_generated_files: false
          },
          warnings: $warnings,
          output: {
            format: "markdown",
            max_chars: $max_chars,
            char_count: ($packet_markdown | length),
            truncated: ($output_truncated == "true")
          },
          packet_markdown: $packet_markdown
        }'
}

swarm_packet_main() {
    local parse_status=0
    local report=""
    local jq_bin=""

    set +e
    swarm_packet_parse_args "$@"
    parse_status=$?
    set -e

    if [[ $parse_status -eq 100 ]]; then
        return 0
    elif [[ $parse_status -ne 0 ]]; then
        return "$parse_status"
    fi

    report="$(swarm_packet_build_report)"
    if [[ "$SWARM_PACKET_FORMAT" == "json" ]]; then
        printf '%s\n' "$report"
        return 0
    fi

    jq_bin="$(swarm_packet_binary_path jq 2>/dev/null || true)"
    if [[ -z "$jq_bin" ]]; then
        echo "Error: jq is required for Markdown packet extraction" >&2
        return 2
    fi
    "$jq_bin" -r '.packet_markdown' <<<"$report"
}

# Delivery is a separate execution path; ordinary generation does not send prompts.
swarm_packet_deliver() {
    command -v python3 >/dev/null 2>&1 || { echo 'Error: python3 is required for packet delivery' >&2; return 2; }
    python3 -I - "${BASH_SOURCE[0]}" "$@" <<'PY_ACFS_PACKET_DELIVERY'
"""Opt-in packet delivery through NTM's durable robot-send protocol."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time

LIMIT = 1024 * 1024
SCHEMA = "acfs.packet-delivery.v1"
BATCH_SCHEMA = "acfs.packet-delivery-batch.v1"
MAX_DELIVERIES = 32
AGENT_TYPES = ("claude", "codex", "antigravity")
NATIVE_AGENTS = {"claude": "claude", "codex": "codex", "agy": "antigravity", "agy-real": "antigravity"}
RUNTIME = Path(sys.argv.pop(1)).resolve(strict=True)


class DeliveryError(Exception):
    pass


def require(ok, message):
    if not ok:
        raise DeliveryError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encode(value):
    return (json.dumps(value, sort_keys=True, ensure_ascii=True, indent=2) + "\n").encode()


def parse(data):
    def pairs(items):
        result = {}
        for key, value in items:
            require(key not in result, "Duplicate JSON key; regenerate the input.")
            result[key] = value
        return result
    try:
        require(len(data) <= LIMIT, "Input exceeds 1 MiB.")
        return json.loads(data.decode("utf-8"), object_pairs_hook=pairs,
                          parse_constant=lambda _: (_ for _ in ()).throw(DeliveryError("Invalid JSON number.")))
    except (ValueError, UnicodeError, RecursionError):
        raise DeliveryError("Invalid JSON input.") from None


def directory(path):
    path = Path(os.path.abspath(path))
    for item in [*reversed(path.parents), path]:
        info = item.lstat()
        require(stat.S_ISDIR(info.st_mode), "Directory path contains a link or non-directory.")
    return path


def read_file(path, private=False):
    path = Path(os.path.abspath(path))
    directory(path.parent)
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as handle:
        info = os.fstat(handle.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1, "Expected a single-link regular file.")
        if private:
            require(info.st_uid == os.geteuid() and info.st_mode & 0o077 == 0,
                    "Receipt must be owned by this user and private (mode 0600).")
        data = handle.read(LIMIT + 1)
    require(len(data) <= LIMIT, "Input exceeds 1 MiB.")
    return data


def run(argv, cwd, payload=b"", timeout=30, *, scope_beads=False):
    # File-backed pipes bound memory and keep the prompt out of argv/logs. Poll
    # output size while the subprocess runs, not just after a flooding process exits.
    with tempfile.TemporaryFile() as inp, tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        inp.write(payload)
        inp.seek(0)
        env = dict(os.environ, BEADS_DIR=str(Path(cwd) / ".beads")) if scope_beads else None
        proc = subprocess.Popen(argv, cwd=cwd, env=env, stdin=inp, stdout=out, stderr=err, start_new_session=True)
        deadline = time.monotonic() + timeout
        try:
            while proc.poll() is None:
                require(time.monotonic() < deadline, "Command timed out; inspect the receipt before retrying.")
                require(os.fstat(out.fileno()).st_size + os.fstat(err.fileno()).st_size <= LIMIT,
                        "Command output exceeded its limit; inspect the receipt before retrying.")
                time.sleep(0.05)
            require(os.fstat(out.fileno()).st_size + os.fstat(err.fileno()).st_size <= LIMIT,
                    "Command output exceeded its limit.")
            out.seek(0)
            return proc.returncode, out.read(LIMIT + 1)
        finally:
            # Also clean up descendants that outlive the parent or inherit output.
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait()


def binary(name):
    value = shutil.which(name)
    require(value is not None, "Required command is unavailable: " + name)
    return os.path.abspath(value)


def target_check(tmux, request):
    code, output = run([tmux, "display-message", "-p", "-t", request["pane"],
                        "#{session_name}\t#{pane_id}\t#{pane_current_path}\t#{pane_dead}\t#{pane_current_command}"], request["repo"])
    try:
        session, pane, cwd, dead, command = output.decode("utf-8").rstrip("\n").split("\t")
        path = Path(cwd).resolve(strict=True)
        root = Path(request["repo"])
        require(code == 0 and session == request["session"] and pane == request["pane"]
                and dead == "0" and NATIVE_AGENTS.get(command) == request["agent_type"]
                and (path == root or root in path.parents),
                "Target pane is not the requested native agent in this session/repository.")
    except (ValueError, UnicodeError):
        raise DeliveryError("Unable to verify the target pane.") from None


def outcome(response, request, target, receipt_query=False):
    require(isinstance(response, dict), "Unrecognized NTM response; inspect the receipt.")
    operation = response.get("operation")
    require(isinstance(operation, dict), "NTM did not return a durable operation; inspect the receipt.")
    require(response.get("session") == request["session"]
            and operation.get("operation_id") == request["operation_id"]
            and operation.get("payload_sha256") == request["payload_sha256"]
            and operation.get("payload_bytes") == request["payload_bytes"],
            "NTM receipt does not match this packet and session; no automatic retry.")
    result = response.get("outcome") if receipt_query else response
    admissions = operation.get("admissions")
    submitted = (response.get("success") is True and operation.get("status") == "completed"
                 and isinstance(result, dict) and result.get("success") is True
                 and result.get("targets") == [target] and result.get("successful") == [target]
                 and result.get("failed") == []
                 and admissions == [{"target": target, "state": "submitted"}])
    return "submitted" if submitted else "unconfirmed"


def publish_intent(path, request, target):
    # Create-only intent is the recovery boundary. Never delete/replace it on an
    # error: a killed client may already have submitted keystrokes to the agent.
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as handle:
        handle.write(encode({"schema": SCHEMA, "request": request, "target": target}))
        handle.flush()
        os.fsync(handle.fileno())
    fd = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def single_arguments(arguments=None):
    parser = argparse.ArgumentParser(prog="acfs swarm packet --deliver", allow_abbrev=False,
        description="Preview a saved packet, then explicitly submit it to one existing NTM agent. "
                    "This can start paid model work. Reusing a receipt only queries the outcome; it never resends.")
    parser.add_argument("packet")
    parser.add_argument("--repo", default=os.getcwd())
    parser.add_argument("--session", required=True)
    parser.add_argument("--pane", required=True, help="Stable tmux pane ID, e.g. %%42 (not a pane index)")
    parser.add_argument("--agent-type", choices=(*AGENT_TYPES, "agy"), required=True)
    parser.add_argument("--operation-id", required=True)
    parser.add_argument("--receipt", required=True, help="New private intent file; reuse to reconcile without resending")
    parser.add_argument("--expect-sha256", help="Packet file hash from preview; required with --send")
    parser.add_argument("--send", action="store_true")
    args = parser.parse_args(arguments)
    if args.agent_type == "agy":
        args.agent_type = "antigravity"
    return args


def prepare(args):
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}", args.session), "Invalid session name.")
    require(re.fullmatch(r"%[0-9]{1,10}", args.pane), "Use a stable tmux pane ID such as %42.")
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", args.operation_id), "Invalid operation ID.")
    repo = directory(args.repo)
    packet_bytes = read_file(args.packet)
    packet = parse(packet_bytes)
    require(isinstance(packet, dict) and type(packet.get("schema_version")) is int
            and packet["schema_version"] == 1 and packet.get("status") in ("pass", "warn"),
            "Expected a schema-1 swarm packet JSON report.")
    require(isinstance(packet.get("repository"), dict) and packet["repository"].get("path") == str(repo),
            "Packet repository does not match --repo.")
    require(isinstance(packet.get("output"), dict) and packet["output"].get("truncated") is False,
            "Packet is incomplete; regenerate it with a larger --max-chars.")
    bead = packet.get("bead")
    require(isinstance(bead, dict) and isinstance(bead.get("id"), str)
            and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", bead["id"]), "Invalid packet Bead ID.")
    text = packet.get("packet_markdown")
    require(isinstance(text, str) and text.startswith("# ACFS Swarm Startup Packet\n")
            and not any(ord(c) < 32 and c not in "\n\t" for c in text), "Invalid packet prompt.")
    payload = text.encode("utf-8")
    require(1 <= len(payload) <= 65536, "Packet prompt must fit in 64 KiB.")
    packet_hash = digest(packet_bytes)
    require(args.expect_sha256 is None or args.expect_sha256 == packet_hash,
            "Packet changed since review; preview it again.")
    request = {"repo": str(repo), "session": args.session, "pane": args.pane,
               "agent_type": args.agent_type, "operation_id": args.operation_id,
               "bead_id": bead["id"], "packet_sha256": packet_hash,
               "payload_sha256": digest(payload), "payload_bytes": len(payload)}
    receipt = Path(os.path.abspath(args.receipt))
    directory(receipt.parent)
    require(receipt != Path(os.path.abspath(args.packet)), "Receipt must not replace the packet.")
    argv = ["ntm", "--robot-send=" + args.session, "--panes=" + args.pane,
            "--type=" + args.agent_type, "--msg-file=-", "--op-id=" + args.operation_id,
            "--robot-format=json", "--no-cass", "--with-memory=false"]
    report = {"schema": SCHEMA, "status": "preview", "request": request,
              "receipt": str(receipt), "ntm_argv": argv,
              "sends_prompt": False, "agent_execution_verified": False,
              "note": "Submission can start paid model work. No agent is spawned, interrupted, or trusted automatically. "
                      "Beads claims and Agent Mail registration/reservations remain the agent's responsibility."}
    report["send_command"] = shlex.join(["acfs", "swarm", "packet", "--deliver", os.path.abspath(args.packet),
        "--repo", str(repo), "--session", args.session, "--pane", args.pane, "--agent-type", args.agent_type,
        "--operation-id", args.operation_id, "--receipt", str(receipt), "--expect-sha256", packet_hash, "--send"])
    return {"args": args, "request": request, "receipt": receipt, "payload": payload,
            "argv": argv, "report": report, "packet_path": Path(os.path.abspath(args.packet))}


def existing_intent(prepared):
    receipt, request = prepared["receipt"], prepared["request"]
    if not receipt.exists() and not receipt.is_symlink():
        return None
    saved = parse(read_file(receipt, private=True))
    require(isinstance(saved, dict) and saved.get("schema") == SCHEMA and saved.get("request") == request
            and isinstance(saved.get("target"), str), "Receipt belongs to a different delivery; it was not changed.")
    return saved


def unclaimed_ready_bead(bead, implicit_open=False):
    """A ready-list entry alone is not evidence that nobody owns the work."""
    return (isinstance(bead, dict)
            and bead.get("status", "open" if implicit_open else None) == "open"
            and bead.get("assignee") in (None, "")
            and bead.get("blocked", False) is False
            and bead.get("blocked_by", []) == [])


def check_ready_bead(br, request, repo):
    code, data = run([br, "ready", "--json"], repo, scope_beads=True)
    ready = parse(data)
    require(code == 0 and isinstance(ready, list) and len(ready) <= 2048
            and all(isinstance(bead, dict) and isinstance(bead.get("id"), str)
                    and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", bead["id"]) for bead in ready)
            and len({bead["id"] for bead in ready}) == len(ready),
            "The current ready queue is invalid or ambiguous; no prompt was sent.")
    matches = [bead for bead in ready if bead["id"] == request["bead_id"]]
    require(len(matches) == 1 and unclaimed_ready_bead(matches[0], implicit_open=True),
            "Bead is not unassigned, open and unblocked in the current ready queue; no prompt was sent.")


def deliver(prepared):
    args, request, receipt = prepared["args"], prepared["request"], prepared["receipt"]
    payload, argv, report = prepared["payload"], prepared["argv"], dict(prepared["report"])
    repo = Path(request["repo"])
    report.pop("send_command", None)
    saved = existing_intent(prepared)
    ntm = binary("ntm")
    if saved is not None:
        report["status"] = "unconfirmed"
        try:
            code, data = run([ntm, "--robot-send-receipt=" + args.operation_id, "--robot-format=json"], repo)
            if code == 0:
                report["status"] = outcome(parse(data), request, saved["target"], receipt_query=True)
        except (DeliveryError, OSError):
            pass
        report["reconciled_only"] = True
    else:
        tmux, br = binary("tmux"), binary("br")
        check_ready_bead(br, request, repo)
        target_check(tmux, request)
        code, data = run([ntm, *[a for a in argv[1:] if not a.startswith("--op-id=")], "--dry-run"], repo, payload)
        preview = parse(data)
        require(code == 0 and isinstance(preview, dict) and preview.get("success") is True
                and preview.get("session") == args.session and preview.get("dry_run") is True
                and preview.get("blocked") is False and preview.get("successful") == []
                and preview.get("failed") == [] and isinstance(preview.get("would_send_to"), list)
                and len(preview["would_send_to"]) == 1 and isinstance(preview["would_send_to"][0], str),
                "NTM did not confirm exactly one matching agent target; no prompt was sent.")
        # NTM can enable CM injection from its config even with a false CLI
        # flag. Refuse that mode rather than silently adding unreviewed context.
        for key in ("cm_injection", "memory_injection", "cass_injection"):
            enrichment = preview.get(key)
            require(enrichment is None or (isinstance(enrichment, dict) and enrichment.get("enabled") is False),
                    "Disable NTM send-time context injection before delivering an already-reviewed packet.")
        target = preview["would_send_to"][0]
        # NTM's preview and pane probes can take time. A task claimed or blocked
        # meanwhile must not create a new delivery intent. This is a fresh
        # observation, not a claim; the receiving agent still reserves its work.
        check_ready_bead(br, request, repo)
        target_check(tmux, request)
        publish_intent(receipt, request, target)
        report["status"] = "unconfirmed"
        report["sends_prompt"] = True
        try:
            code, data = run([ntm, *argv[1:]], repo, payload)
            if code == 0:
                report["status"] = outcome(parse(data), request, target)
        except (DeliveryError, OSError):
            pass
        report["reconciled_only"] = False
    report["recovery"] = "Run the identical --deliver command with the same receipt to query NTM; ACFS will not resend."
    return report, 0 if report["status"] == "submitted" else 1


def main(arguments=None):
    args = single_arguments(arguments)
    prepared = prepare(args)
    if args.send:
        require(args.expect_sha256 == prepared["request"]["packet_sha256"],
                "Preview first and pass --expect-sha256 with --send.")
        report, code = deliver(prepared)
    else:
        report, code = prepared["report"], 0
    print(encode(report).decode(), end="")
    return code


def error_message(exc):
    if isinstance(exc, DeliveryError):
        return str(exc)
    return "Delivery interrupted or unavailable; retain the receipt and reconcile before retrying."


def batch_main(arguments):
    parser = argparse.ArgumentParser(prog="acfs swarm packet --deliver-batch", allow_abbrev=False,
        description="Review and deliver distinct work packets to up to 32 existing agents. "
                    "Stops at an uncertain outcome; subsequent runs reconcile earlier receipts before continuing.")
    parser.add_argument("batch")
    parser.add_argument("--expect-sha256", help="Combined review hash from preview (binds batch and every packet)")
    parser.add_argument("--send", action="store_true")
    args = parser.parse_args(arguments)
    batch_path = Path(os.path.abspath(args.batch))
    batch_bytes = read_file(batch_path)
    spec = parse(batch_bytes)
    require(isinstance(spec, dict) and set(spec) == {"schema", "deliveries"}
            and spec["schema"] == BATCH_SCHEMA and isinstance(spec["deliveries"], list)
            and 1 <= len(spec["deliveries"]) <= MAX_DELIVERIES,
            "Expected a packet-delivery-batch.v1 manifest containing 1 through 32 deliveries.")
    keys = {"packet", "repo", "session", "pane", "agent_type", "operation_id", "receipt"}
    prepared = []
    seen_panes, seen_ops, seen_receipts, seen_beads = set(), set(), set(), set()
    # Complete local validation first: a bad later packet must not leave an
    # earlier agent working. Keep the reviewed payloads in memory, not mutable
    # filenames or freshly regenerated time-varying context between sends.
    for item in spec["deliveries"]:
        require(isinstance(item, dict) and set(item) == keys
                and all(isinstance(value, str) and value and "\0" not in value for value in item.values()),
                "Each delivery must provide exactly packet, repo, session, pane, agent_type, operation_id and receipt strings.")
        require(item["agent_type"] in AGENT_TYPES, "Unsupported delivery agent type.")
        values = dict(item)
        for key in ("packet", "repo", "receipt"):
            values[key] = os.path.abspath(batch_path.parent / values[key])
        single = argparse.Namespace(**values, expect_sha256=None, send=False)
        current = prepare(single)
        request = current["request"]
        pane = int(request["pane"][1:])
        bead_key = (request["repo"], request["bead_id"])
        require(pane not in seen_panes, "A batch may target each stable pane only once.")
        require(request["operation_id"] not in seen_ops, "Each batch delivery needs a distinct operation ID.")
        require(current["receipt"] not in seen_receipts, "Each batch delivery needs a distinct receipt file.")
        require(bead_key not in seen_beads, "A batch cannot assign the same repository Bead more than once.")
        seen_panes.add(pane)
        seen_ops.add(request["operation_id"])
        seen_receipts.add(current["receipt"])
        seen_beads.add(bead_key)
        existing_intent(current)  # validate prior intent without invoking NTM
        prepared.append(current)
    input_paths = {batch_path, *(entry["packet_path"] for entry in prepared)}
    require(not input_paths.intersection(seen_receipts), "A receipt must not replace any batch or packet input.")
    review = {"schema": BATCH_SCHEMA, "manifest_sha256": digest(batch_bytes),
              "deliveries": [{"request": entry["request"], "receipt": str(entry["receipt"]),
                              "packet": str(entry["packet_path"])} for entry in prepared]}
    review_hash = digest(encode(review))
    require(args.expect_sha256 is None or args.expect_sha256 == review_hash,
            "Batch or packet changed since review; preview the entire batch again.")
    report = {"schema": BATCH_SCHEMA, "status": "preview", "review_sha256": review_hash,
              "manifest_sha256": review["manifest_sha256"], "agent_execution_verified": False,
              "delivery_count": len(prepared), "sends_prompt": False,
              "note": "Each submission can start paid model work. This is sequential dispatch, not an atomic work claim. "
                      "Receiving agents must coordinate edits and reservations; no agent is spawned or interrupted."}
    if not args.send:
        report["deliveries"] = [entry["report"] for entry in prepared]
        report["send_command"] = shlex.join(["acfs", "swarm", "packet", "--deliver-batch", str(batch_path),
                                            "--expect-sha256", review_hash, "--send"])
        print(encode(report).decode(), end="")
        return 0
    require(args.expect_sha256 == review_hash, "Preview the batch first and pass --expect-sha256 with --send.")
    results = []
    stopped = False
    exit_code = 0
    for entry in prepared:
        if stopped:
            result = dict(entry["report"], status="not_attempted")
            result.pop("send_command", None)
        else:
            try:
                result, code = deliver(entry)
            except (DeliveryError, OSError, UnicodeError, KeyboardInterrupt) as exc:
                result = dict(entry["report"], status="error", error=error_message(exc))
                result.pop("send_command", None)
                # A signal can land just after NTM submission. Treat any intent
                # file as possibly submitted, never as permission to start over.
                result["submission_may_have_occurred"] = entry["receipt"].exists()
                code = 2
            if code:
                stopped, exit_code = True, code
        results.append(result)
    report["status"] = "stopped" if stopped else "submitted"
    report["sends_prompt"] = any(item.get("sends_prompt") for item in results)
    report["deliveries"] = results
    report["summary"] = {key: sum(item["status"] == key for item in results)
                         for key in ("submitted", "unconfirmed", "error", "not_attempted")}
    report["summary"]["reconciled"] = sum(item.get("reconciled_only") is True for item in results)
    report["recovery"] = "Keep the unchanged batch, packets and receipts. Repeat this command to query existing intents " \
                         "and continue only after earlier submissions are confirmed. Never delete receipts to force a resend."
    print(encode(report).decode(), end="")
    return exit_code


def scoped_assignments(data, allow_empty=False):
    """Recheck declared write sets, rather than trusting a saved pass label."""
    report = parse(data)
    require(isinstance(report, dict) and type(report.get("schema_version")) is int
            and report["schema_version"] == 1 and report.get("status") in ("pass", "warn")
            and report.get("advisory_only") is True
            and isinstance(report.get("scope_admission"), dict)
            and report["scope_admission"].get("mode") == "explicit-scopes",
            "Use acfs swarm assign --scopes-file to produce explicit scoped assignments.")
    items = report.get("assignments")
    require(isinstance(items, list) and (0 if allow_empty else 1) <= len(items) <= MAX_DELIVERIES,
            "Preparation needs 1 through 32 assigned tasks; no batch was written.")
    slots, beads, previous_paths = set(), set(), []
    for item in items:
        require(isinstance(item, dict) and type(item.get("slot")) is int
                and 1 <= item["slot"] <= 100 and item["slot"] not in slots
                and isinstance(item.get("bead_id"), str)
                and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", item["bead_id"])
                and item["bead_id"] not in beads and item.get("issue_type") != "epic"
                and item.get("role") in ("implementation", "review", "testing", "documentation")
                and item.get("scope_source") == "explicit", "Invalid or duplicate scoped assignment.")
        paths = item.get("reservation_surfaces")
        require(isinstance(paths, list) and 1 <= len(paths) <= 32
                and all(isinstance(p, str) and 1 <= len(p) <= 256
                        and re.fullmatch(r"[A-Za-z0-9_.*?/ -]+", p)
                        and all(part not in ("", ".", "..") for part in p.split("/")) for p in paths)
                and len(set(paths)) == len(paths), "Each task needs valid explicit relative write scopes.")
        for left in paths:
            for right in previous_paths:
                if not any(c in left + right for c in "*?"):
                    # As in swarm_assign.sh: a literal may name a directory.
                    overlap = left == right or left.startswith(right + "/") or right.startswith(left + "/")
                else:
                    a, b = re.split(r"[*?]", left, maxsplit=1)[0], re.split(r"[*?]", right, maxsplit=1)[0]
                    overlap = a.startswith(b) or b.startswith(a)
                require(not overlap, "Assigned write scopes overlap; regenerate independent assignments.")
        dependency = item.get("dependency_position", {})
        require(isinstance(dependency, dict) and dependency.get("blocked_by", []) == [],
                "An assigned task has unresolved dependency blockers.")
        slots.add(item["slot"])
        beads.add(item["bead_id"])
        previous_paths.extend(paths)
    return report, sorted(items, key=lambda item: item["slot"])


def preparation_targets(values, items=None):
    require(1 <= len(values) <= MAX_DELIVERIES, "Provide 1 through 32 preparation targets.")
    targets, panes, names = {}, set(), set()
    for value in values:
        parts = value.split(":")
        require(len(parts) == 4, "Use --target SLOT:AGENT_NAME:claude|codex|antigravity:%PANE.")
        slot, name, agent_type, pane = parts
        if agent_type == "agy":
            agent_type = "antigravity"
        require(re.fullmatch(r"[0-9]{1,3}", slot) and 1 <= int(slot) <= 100
                and re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]{0,63}", name)
                and agent_type in AGENT_TYPES and re.fullmatch(r"%[0-9]{1,10}", pane),
                "Invalid target slot, agent name, native agent type or stable pane ID.")
        slot, pane = int(slot), "%" + str(int(pane[1:]))
        require(slot not in targets and pane not in panes and name not in names,
                "Targets must have distinct slots, panes and Agent Mail identities.")
        targets[slot] = {"name": name, "agent_type": agent_type, "pane": pane}
        panes.add(pane)
        names.add(name)
    if items is not None:
        require(set(targets) == {item["slot"] for item in items},
                "Provide exactly one --target for every assigned slot (not idle slots).")
    return targets


def allocate_preparation(args, repo, targets, bash):
    """Use the installed allocator's ranking and scope policy, not a second scheduler."""
    require(set(targets) == set(range(1, len(targets) + 1)),
            "Automatic selection requires consecutive target slots starting at 1.")
    allocator = RUNTIME.with_name("swarm_assign.sh")
    require(allocator.is_file() and not allocator.is_symlink(), "The installed scoped allocator is unavailable.")
    # Pin explicit input bytes before invoking the allocator from the target
    # repository. Relative input paths belong to the caller's cwd, not --repo.
    sources = {}
    for key, path in (("scopes", args.scopes_file), ("ready", args.ready_file), ("triage", args.triage_file)):
        if path is not None:
            sources[key + ".json"] = read_file(path)
    with tempfile.TemporaryDirectory(prefix="acfs-assignment-inputs-") as temporary:
        scratch = Path(temporary)
        argv = [bash, str(allocator), "--json", "--agents", str(len(targets))]
        for name, data in sources.items():
            path = scratch / name
            path.write_bytes(data)
            argv += ["--" + name.removesuffix(".json") + "-file", str(path)]
        if args.roles is not None:
            argv += ["--roles", args.roles]
        elif args.profile is not None:
            argv += ["--profile", args.profile]
        code, data = run(argv, repo, timeout=60, scope_beads=True)
    require(code == 0, "Scoped work selection failed; inspect the scope, ready and triage inputs. No bundle was written.")
    assignments, items = scoped_assignments(data, allow_empty=True)
    require(isinstance(assignments.get("inputs"), dict)
            and assignments["inputs"].get("requested_agents") == len(targets),
            "The selected role count must match the number of target slots.")
    idle = assignments.get("idle_agents")
    require(isinstance(idle, list) and all(isinstance(item, dict) and type(item.get("slot")) is int for item in idle),
            "Allocator did not return usable idle-slot evidence.")
    all_slots = [item["slot"] for item in items] + [item["slot"] for item in idle]
    require(len(all_slots) == len(targets) and set(all_slots) == set(targets),
            "Allocator slot identities do not match the reviewed target map.")
    return data, assignments, items, sources


def preparation_bead(value, bead_id):
    records = value if isinstance(value, list) else [value]
    require(len(records) <= 2048 and all(isinstance(item, dict) and isinstance(item.get("id"), str)
                                      for item in records), "Expected Beads JSON objects with IDs.")
    require(len({item["id"] for item in records}) == len(records), "Duplicate Bead IDs in task input.")
    matches = [item for item in records if item["id"] == bead_id]
    require(len(matches) == 1, "A selected Bead is missing from the task input.")
    bead = matches[0]
    require(unclaimed_ready_bead(bead) and bead.get("issue_type") != "epic",
            "A selected Bead is assigned, no longer open, blocked, or needs decomposition.")
    require(isinstance(bead.get("title"), str) and bead["title"].strip()
            and all(bead.get(key) is None or isinstance(bead[key], str)
                    for key in ("description", "design", "acceptance_criteria")), "Invalid Bead task brief.")
    require(isinstance(bead.get("labels", []), list)
            and all(isinstance(label, str) for label in bead.get("labels", [])), "Invalid Bead labels.")
    require(len(encode(bead)) <= 65536, "Selected Bead exceeds 64 KiB; split the task before dispatch.")
    return bead


def publish_preparation(output, artifacts, parent_identity):
    """Create a private bundle; batch.json is the last, completion-defining write."""
    parent = directory(output.parent)
    parent_fd = os.open(parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(parent_fd)
        require((info.st_dev, info.st_ino) == parent_identity,
                "Output parent changed while preparing; no bundle was published.")
        os.mkdir(output.name, mode=0o700, dir_fd=parent_fd)
        root_fd = os.open(output.name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent_fd)
        try:
            os.fchmod(root_fd, 0o700)
            for name, data in artifacts.items():
                fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=root_fd)
                with os.fdopen(fd, "wb") as handle:
                    os.fchmod(handle.fileno(), 0o600)
                    handle.write(data)
                    handle.flush()
                    os.fsync(handle.fileno())
            os.fsync(root_fd)
            require(os.path.samestat(os.stat(output, follow_symlinks=False), os.fstat(root_fd)),
                    "Bundle path changed during publication; inspect the retained files.")
        finally:
            os.close(root_fd)
        os.fsync(parent_fd)
    finally:
        os.close(parent_fd)


def preparation_main(arguments):
    parser = argparse.ArgumentParser(prog="acfs swarm packet --prepare-batch", allow_abbrev=False,
        description="Turn scoped assignments into complete per-agent packets and a reviewable delivery batch. "
                    "Creates a new private directory; does not send prompts or launch agents.")
    parser.add_argument("output", help="New directory; existing work is never overwritten")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--assignments", help="JSON from acfs swarm assign --scopes-file")
    source.add_argument("--scopes-file", help="Select independent ready work with the installed allocator")
    roles = parser.add_mutually_exclusive_group()
    roles.add_argument("--roles", help="Automatic selection role mix; count must match target slots")
    roles.add_argument("--profile", choices=("balanced", "codex-heavy", "review-heavy", "docs-heavy"),
                       help="Automatic selection role profile (default: balanced)")
    parser.add_argument("--ready-file", help="Saved br ready JSON for automatic selection; otherwise probe br")
    parser.add_argument("--triage-file", help="Saved bv triage JSON for automatic selection; {} disables enrichment")
    parser.add_argument("--repo", required=True)
    parser.add_argument("--session", required=True)
    parser.add_argument("--target", action="append", required=True,
                        help="SLOT:AGENT_NAME:claude|codex|antigravity:%%PANE (agy is an alias)")
    parser.add_argument("--beads-file", help="Saved full Beads objects; otherwise read br show for each assignment")
    parser.add_argument("--no-live-context", action="store_true", help="Do not query CM or CASS during preparation")
    args = parser.parse_args(arguments)
    require(args.scopes_file is not None or all(value is None for value in
            (args.roles, args.profile, args.ready_file, args.triage_file)),
            "Role profiles and ready/triage inputs require --scopes-file, not saved --assignments.")
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}", args.session), "Invalid session name.")
    repo = directory(args.repo)
    output = Path(os.path.abspath(args.output))
    parent = directory(output.parent)
    require(not os.path.lexists(output), "Output directory already exists; no files were changed.")
    info = parent.stat()
    parent_identity = (info.st_dev, info.st_ino)
    bash = binary("bash")
    binary("jq")
    targets = preparation_targets(args.target)
    source_artifacts = {}
    if args.scopes_file is not None:
        assignments_bytes, assignments, items, source_artifacts = allocate_preparation(args, repo, targets, bash)
    else:
        assignments_bytes = read_file(args.assignments)
        assignments, items = scoped_assignments(assignments_bytes)
        require(set(targets) == {item["slot"] for item in items},
                "Provide exactly one --target for every assigned slot (not idle slots).")
    selection = {"mode": "scoped-allocation" if args.scopes_file is not None else "saved-assignments",
                 "repository": str(repo), "requested_targets": len(targets),
                 "input_sha256": {name: digest(data) for name, data in source_artifacts.items()}}
    idle_targets = [{**item, "target": targets[item["slot"]]} for item in assignments.get("idle_agents", [])
                    if isinstance(item, dict) and item.get("slot") in targets]
    if not items:
        print(encode({"schema": "acfs.packet-preparation.v1", "status": "no_work", "delivery_count": 0,
                      "selection": selection, "sends_prompt": False, "directory_created": False,
                      "idle_targets": idle_targets, "assignment_report": assignments,
                      "note": "No independent scoped task is ready. No packet or delivery manifest was created."}).decode(), end="")
        return 1
    saved_beads = parse(read_file(args.beads_file)) if args.beads_file else None
    br = None if args.beads_file else binary("br")
    selected = []
    # Fetch all task descriptions before any output publication. A bad later
    # task cannot leave a ready-to-send manifest containing earlier tasks.
    for item in items:
        value = saved_beads
        if br:
            code, data = run([br, "show", item["bead_id"], "--json", "--no-db"], repo, scope_beads=True)
            require(code == 0, "Unable to read an assigned Bead; no bundle was written.")
            value = parse(data)
        selected.append(preparation_bead(value, item["bead_id"]))
    artifacts = {"assignments.json": assignments_bytes, **source_artifacts}
    deliveries, mapping = [], []
    # Fresh random operation namespace avoids collisions between independently
    # prepared bundles. Recovery reuses the stored manifest, never regenerates it.
    namespace = "acfs-" + os.urandom(12).hex()
    with tempfile.TemporaryDirectory(prefix="acfs-packet-prepare-") as temporary:
        scratch = Path(temporary)
        for item, bead in zip(items, selected):
            slot, target = item["slot"], targets[item["slot"]]
            bead_path = scratch / "bead.json"
            bead_path.write_bytes(encode(bead))
            argv = [bash, str(RUNTIME), "--bead", bead["id"], "--bead-file", str(bead_path),
                    "--repo", str(repo), "--agent-name", target["name"], "--role", item["role"],
                    "--max-chars", "65536", "--json"]
            if args.no_live_context:
                argv.append("--no-live-context")
            code, data = run(argv, repo, timeout=60)
            require(code == 0, "Packet generation failed; no bundle was written.")
            packet = parse(data)
            require(isinstance(packet, dict) and isinstance(packet.get("output"), dict)
                    and packet["output"].get("truncated") is False, "Task packet was truncated; narrow the task.")
            paths = item["reservation_surfaces"]
            scope_text = ("## Declared Write Scope\n\n" + "\n".join("    " + path for path in paths)
                          + "\n\nThese are the explicitly assigned write surfaces, not acquired reservations.\n"
                            "Acquire Agent Mail reservations before editing. If work needs other paths,\n"
                            "stop and renegotiate this assignment rather than expanding it silently.\n\n")
            packet["packet_markdown"] = packet["packet_markdown"].replace("## Source Priority\n", scope_text + "## Source Priority\n", 1)
            packet["output"]["char_count"] = len(packet["packet_markdown"])
            packet["preparation"] = {"assignment_sha256": digest(assignments_bytes), "slot": slot,
                                     "declared_write_scopes": paths, "reservations_acquired": False,
                                     "bead_source": "file" if args.beads_file else "live-br-show"}
            name = "packet-" + str(slot).zfill(2)
            packet_data = encode(packet)
            packet_path = scratch / (name + ".json")
            packet_path.write_bytes(packet_data)
            operation_id = namespace + "-" + str(slot)
            # Use the same packet and target validator as delivery before
            # publishing, with scratch-only receipt paths (no receipt is created).
            prepare(argparse.Namespace(packet=str(packet_path), repo=str(repo), session=args.session,
                pane=target["pane"], agent_type=target["agent_type"], operation_id=operation_id,
                receipt=str(scratch / (name + ".receipt.json")), expect_sha256=None, send=False))
            artifacts[name + ".json"] = packet_data
            artifacts[name + ".md"] = packet["packet_markdown"].encode("utf-8")
            deliveries.append({"packet": name + ".json", "repo": str(repo), "session": args.session,
                               "pane": target["pane"], "agent_type": target["agent_type"],
                               "operation_id": operation_id, "receipt": name + ".receipt.json"})
            mapping.append({"slot": slot, "agent": target["name"], "bead_id": bead["id"],
                            "pane": target["pane"], "role": item["role"], "packet": name + ".json",
                            "packet_sha256": digest(packet_data), "declared_write_scopes": paths})
    artifacts["batch.json"] = encode({"schema": BATCH_SCHEMA, "deliveries": deliveries})
    require(sum(len(data) for data in artifacts.values()) <= 16 * LIMIT, "Prepared bundle exceeds 16 MiB.")
    publish_preparation(output, artifacts, parent_identity)
    print(encode({"schema": "acfs.packet-preparation.v1", "status": "prepared", "directory": str(output),
                  "delivery_count": len(deliveries), "assignments": mapping,
                  "source_assignment_sha256": digest(assignments_bytes), "sends_prompt": False,
                  "selection": selection, "idle_targets": idle_targets,
                  "live_reservations_checked": False, "agent_execution_verified": False,
                  "idle_agents": assignments.get("idle_agents", []),
                  "preview_command": shlex.join(["acfs", "swarm", "packet", "--deliver-batch", str(output / "batch.json")]),
                  "note": "Review every packet Markdown file, then preview the batch. Sending requires a separate hash-bound command. "
                          "Saved assignments have no host identity; verify --repo and the current Beads/Agent Mail state."}).decode(), end="")
    return 0


def cancelled(signum, frame):
    raise KeyboardInterrupt


for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
    signal.signal(sig, cancelled)
try:
    if sys.argv[1:2] == ["--prepare"]:
        sys.exit(preparation_main(sys.argv[2:]))
    sys.exit(batch_main(sys.argv[2:]) if sys.argv[1:2] == ["--batch"] else main())
except (DeliveryError, OSError, UnicodeError, KeyboardInterrupt) as exc:
    message = error_message(exc)
    print(encode({"schema": SCHEMA, "status": "error", "error": message,
                  "agent_execution_verified": False}).decode(), end="")
    sys.exit(2)
PY_ACFS_PACKET_DELIVERY
}

# Each packet names its own repository. Drop caller overrides at this CLI
# boundary, including for NTM children; pin one-shot tracker probes per repo.
unset BEADS_DIR BEADS_DB BD_DB BD_DATABASE BEADS_JSONL BEADS_CACHE_DIR

if [[ "${1:-}" == "--deliver" ]]; then
    shift
    swarm_packet_deliver "$@"
elif [[ "${1:-}" == "--deliver-batch" ]]; then
    shift
    swarm_packet_deliver --batch "$@"
elif [[ "${1:-}" == "--prepare-batch" ]]; then
    shift
    swarm_packet_deliver --prepare "$@"
else
    swarm_packet_main "$@"
fi
