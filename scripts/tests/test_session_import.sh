#!/usr/bin/env bash
# Exercise the real import, sanitization and native-conversion pipeline offline.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
export ACFS_SESSION_TEST_LIB="${ACFS_SESSION_TEST_LIB:-$ROOT/scripts/lib/session.sh}"
command -v jq >/dev/null || { printf 'jq is required\n' >&2; exit 1; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/acfs-session-import-test.XXXXXX")
export WORK
printf 'Session import test artifacts: %s\n' "$WORK" >&2
mkdir -p "$WORK/home" "$WORK/tmp" "$WORK/store"
export HOME="$WORK/home" CLAUDE_HOME="$WORK/home/.claude" CODEX_HOME="$WORK/home/.codex" GEMINI_HOME="$WORK/home/.gemini"
export TMPDIR="$WORK/tmp" ACFS_SESSIONS_DIR="$WORK/store"

cat > "$WORK/codex.json" <<'JSON'
[
 {"type":"session_meta","payload":{"id":"recover-codex","cwd":"/project","originator":"codex_cli_rs"}},
 {"type":"turn_context","payload":{"model":"fixture-model"}},
 {"type":"event_msg","timestamp":"2026-10-15T10:00:00Z","payload":{"type":"user_message","message":"Question: password=supersecret123"}},
 {"type":"response_item","timestamp":"2026-10-15T10:00:00Z","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Question: password=supersecret123"}]}},
 {"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"NOT_DIALOGUE"}]}},
 {"type":"event_msg","payload":{"type":"agent_reasoning","text":"NOT_DIALOGUE"}},
 {"type":"response_item","payload":{"type":"function_call_output","output":"NOT_DIALOGUE"}},
 {"type":"response_item","timestamp":"2026-10-15T10:00:01Z","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Recovered answer\n"},{"type":"output_text","text":"with Unicode: café 世界"}]}},
 {"type":"event_msg","timestamp":"2026-10-15T10:00:01Z","payload":{"type":"agent_message","message":"Recovered answer\nwith Unicode: café 世界"}}
]
JSON
jq -c '.[]' "$WORK/codex.json" > "$WORK/codex.jsonl"
cat > "$WORK/claude.json" <<'JSON'
[
 {"type":"file-history-snapshot","snapshot":{}},
 {"type":"user","sessionId":"recover-claude","timestamp":"2026-10-15T11:00:00Z","message":{"role":"user","content":"Question"}},
 {"type":"assistant","sessionId":"recover-claude","timestamp":"2026-10-15T11:00:01Z","message":{"role":"assistant","model":"fixture-model","content":[{"type":"thinking","thinking":"NOT_DIALOGUE"},{"type":"text","text":"Recovered Claude answer"},{"type":"tool_use","input":{"private":"NOT_DIALOGUE"}}]}},
 {"type":"user","sessionId":"recover-claude","message":{"role":"user","content":[{"type":"tool_result","content":"NOT_DIALOGUE"}]}}
]
JSON
cat > "$WORK/acfs.json" <<'JSON'
{"schema_version":1,"session_id":"existing-acfs","agent":"codex","stats":{"turns":2},"sanitized_transcript":[{"role":"user","content":"password=supersecret123","timestamp":"2026-10-15T10:00:00Z"},{"role":"assistant","content":"Recovered ACFS answer","timestamp":"2026-10-15T10:00:01Z"}]}
JSON

# Keep each invocation in a fresh shell, including failures under set -e/-u.
cat > "$WORK/runner.sh" <<'RUN'
#!/usr/bin/env bash
set -euo pipefail
_ACFS_LOGGING_SH_LOADED=1
log_error() { printf 'ERROR: %s\n' "$*" >&2; }
log_warn() { printf 'WARN: %s\n' "$*" >&2; }
log_info() { printf '%s\n' "$*" >&2; }
log_success() { printf '%s\n' "$*" >&2; }
# shellcheck disable=SC1090
source "$ACFS_SESSION_TEST_LIB"
generate_session_id() { printf '%s\n' "${CASE_ID:-imported}"; }
case "${TEST_MODE:-normal}" in
    sanitizer_failure) sanitize_session_export() { return 71; } ;;
    publish_failure) acfs_session_publish_new_file() { return 72; } ;;
    copy_failure) cp() { return 73; } ;;
    jq_missing) acfs_session_system_binary_path() { return 1; } ;;
    no_pipefail) set +o pipefail ;;
    private_render)
        umask 022
        acfs_session_jq() {
            if [[ "$1" == -r && "$2" == *"Canonical transcript;"* ]]; then
                local render_pid="$BASHPID"
                [[ "$(stat -Lc %a "/proc/$render_pid/fd/1")" == 600 ]] || return 74
            fi
            /usr/bin/jq "$@"
        }
        ;;
    changing_source)
        original_defs=$(acfs_session_transcript_jq_defs)
        acfs_session_transcript_jq_defs() {
            printf '%s\n' "$original_defs"
            printf '{}' > "$WORK/changing.json"
        }
        ;;
esac
roundtrip() {
    cass() { cat -- "$WORK/codex.json"; }
    export_session "$WORK/codex.jsonl" --output "$WORK/exported.json" >/dev/null
    import_session "$WORK/exported.json"
}
check_caller_state() {
    trap 'printf "%s\n" caller-exit-preserved >&2' EXIT
    caller() {
        trap 'printf "%s\n" caller-return-preserved >&2' RETURN
        local before
        before=$(umask)
        import_session "$WORK/codex.json" --dry-run >/dev/null
        [[ $(umask) == "$before" ]]
        trap -p RETURN
    }
    caller
    trap -p EXIT
}
"$@"
RUN

passed=0 failed=0
assert() {
    local label=$1
    shift
    if "$@"; then passed=$((passed + 1)); else
        printf 'FAIL: %s\n' "$label" >&2
        failed=$((failed + 1))
    fi
}
export TEST_MODE=normal CASE_ID=imported
run_helper() {
    STATUS=0
    bash "$WORK/runner.sh" "$@" > "$WORK/stdout" 2> "$WORK/stderr" || STATUS=$?
}
json_is() { jq -e "$1" "$2" >/dev/null; }
no_success() { [[ "$STATUS" -ne 0 && ! -s "$WORK/stdout" ]]; }
no_temp_files() { [[ -z $(find "$WORK/tmp" "$WORK/store" -type f -name '*.tmp' -o -type f -name 'acfs_session_*') ]]; }

for kind in codex claude acfs; do
    CASE_ID="$kind"
    run_helper import_session "$WORK/$kind.json" --dry-run
    assert "$kind dry run succeeds" test "$STATUS" -eq 0
    assert "$kind dry run shows actual message count" grep -q 'Messages: 2' "$WORK/stdout"
    assert "$kind dry run never publishes" test ! -e "$WORK/store/$kind.json"
    run_helper import_session "$WORK/$kind.json"
    assert "$kind import succeeds" test "$STATUS" -eq 0
    assert "$kind persists both conversational roles" json_is '[.sanitized_transcript[].role] == ["user","assistant"]' "$WORK/store/$kind.json"
    assert "$kind retains assistant response" json_is '.sanitized_transcript[1].content | startswith("Recovered")' "$WORK/store/$kind.json"
    assert "$kind computes turns from the normalized conversation" json_is '.stats.turns == 2 and (.sanitized_transcript|length) == 2' "$WORK/store/$kind.json"
    assert "$kind sanitizes before publication" bash -c '! grep -Eq "supersecret123|NOT_DIALOGUE" "$1"' _ "$WORK/store/$kind.json"
    assert "$kind input was not modified" grep -q 'Question\|supersecret123' "$WORK/$kind.json"
    assert "$kind private staging is cleaned" no_temp_files
    assert "$kind destination is private" test "$(stat -c %a "$WORK/store/$kind.json")" = 600
    run_helper show_session "$kind" --format json
    assert "$kind imported session is viewable" test "$STATUS" -eq 0
    assert "$kind view preserves both roles" json_is '.sanitized_transcript | length == 2' "$WORK/stdout"
done

CASE_ID=roundtrip
run_helper roundtrip
assert 'CASS export to import roundtrip succeeds' test "$STATUS" -eq 0
assert 'roundtrip preserves the answer and removes secret' json_is '.sanitized_transcript[1].content == "Recovered answer\nwith Unicode: café 世界" and (.sanitized_transcript[0].content | contains("supersecret123") | not)' "$WORK/store/roundtrip.json"
run_helper parse_native_codex_to_canonical "$WORK/codex.jsonl" /project
assert 'native Codex parser succeeds' test "$STATUS" -eq 0
assert 'native and imported dialogue share the same projection' json_is '[.messages[].role] == ["user","assistant"] and .messages[1].content == "Recovered answer\nwith Unicode: café 世界"' "$WORK/stdout"
run_helper convert_session_native "$WORK/codex.jsonl" --from codex --to claude-code --session-id recovered-native --json
assert 'native Codex to Claude conversion succeeds' test "$STATUS" -eq 0
if [[ "$STATUS" == 0 ]]; then
    native=$(jq -r .written_path "$WORK/stdout")
    assert 'native writer receives two complete conversational messages' test "$(jq -s length "$native")" -eq 2
    assert 'native target preserves Unicode answer' bash -c 'jq -es '\''.[1].message.content[0].text == "Recovered answer\nwith Unicode: café 世界"'\'' "$1" >/dev/null' _ "$native"
fi

# Legacy event-only answers and response-only conversations both occur in
# archives. Repeated same-encoding text and repeated turns are not duplicates.
jq '[.[0], {type:"event_msg",payload:{type:"user_message",message:"Again"}}, {type:"event_msg",payload:{type:"agent_message",message:"Legacy answer"}}]' "$WORK/codex.json" > "$WORK/legacy.json"
run_helper convert_to_acfs_schema "$WORK/legacy.json"
assert 'legacy event-only assistant messages are retained' json_is '.sanitized_transcript[1].content == "Legacy answer"' "$WORK/stdout"
jq 'map(select(.type != "event_msg"))' "$WORK/codex.json" > "$WORK/responses.json"
run_helper convert_to_acfs_schema "$WORK/responses.json"
assert 'response-only user and assistant messages are retained' json_is '[.sanitized_transcript[].role] == ["user","assistant"]' "$WORK/stdout"
jq '[.[0], {type:"event_msg",payload:{type:"user_message",message:"Again"}}, {type:"event_msg",payload:{type:"user_message",message:"Again"}}, {type:"event_msg",payload:{type:"task_started"}}, {type:"response_item",payload:{type:"message",role:"user",content:[{type:"input_text",text:"Again"}]}}]' "$WORK/codex.json" > "$WORK/repeated.json"
run_helper convert_to_acfs_schema "$WORK/repeated.json"
assert 'repeated real messages and separate turns are not globally deduplicated' json_is '.sanitized_transcript|length == 3' "$WORK/stdout"
run_helper convert_to_acfs_schema "$WORK/codex.json" claude-code
assert 'conflicting agent hint fails rather than relabels dialogue' no_success

# Unknown, mixed and malformed documents must never create an imported file.
CASE_ID=invalid
for bad in '' broken null '{}' '[]' '[false]' '{"schema_version":1}' \
    '{"schema_version":1,"session_id":"bad","agent":"codex","sanitized_transcript":{}}' \
    '{"schema_version":1,"session_id":"bad","agent":"codex","sanitized_transcript":[{"role":"tool","content":"bad"}]}' \
    '{"schema_version":1,"session_id":"../bad","agent":"codex","sanitized_transcript":[]}' \
    '{"schema_version":1,"session_id":"bad","agent":"codex","sanitized_transcript":[]} {}'; do
    printf '%s' "$bad" > "$WORK/invalid.json"
    for TEST_MODE in normal no_pipefail; do
        run_helper import_session "$WORK/invalid.json"
        assert "$TEST_MODE rejects malformed import: $bad" no_success
        assert 'invalid import never publishes' test ! -e "$WORK/store/invalid.json"
        assert 'failed import cleans staging' no_temp_files
    done
done
TEST_MODE=normal
jq '. + [{type:"session_meta",payload:{id:"different-session"}}]' "$WORK/codex.json" > "$WORK/mixed-ids.json"
run_helper import_session "$WORK/mixed-ids.json"
assert 'multiple session IDs fail instead of blending conversations' no_success
jq --slurpfile claude "$WORK/claude.json" '. + $claude[0]' "$WORK/codex.json" > "$WORK/mixed-agents.json"
run_helper import_session "$WORK/mixed-agents.json"
assert 'mixed provider formats are rejected' no_success
jq '.[7].payload.content[0].text = {}' "$WORK/codex.json" > "$WORK/invalid-text.json"
run_helper import_session "$WORK/invalid-text.json"
assert 'malformed text cannot become stringified object content' no_success

CASE_ID=failure
for TEST_MODE in sanitizer_failure publish_failure copy_failure jq_missing; do
    run_helper import_session "$WORK/codex.json"
    assert "$TEST_MODE returns failure without successful output" no_success
    assert "$TEST_MODE never publishes" test ! -e "$WORK/store/failure.json"
    assert "$TEST_MODE cleans private stages" no_temp_files
done
TEST_MODE=sanitizer_failure
run_helper import_session "$WORK/codex.json" --dry-run
assert 'dry run performs real sanitization checks' no_success
TEST_MODE=normal
CASE_ID=collision
printf '%s\n' 'existing-import-sentinel' > "$WORK/store/collision.json"
before=$(sha256sum "$WORK/store/collision.json")
run_helper import_session "$WORK/acfs.json"
assert 'an ID collision cannot replace a previously imported session' no_success
assert 'existing imported bytes survive collision' test "$before" = "$(sha256sum "$WORK/store/collision.json")"
CASE_ID=snapshot
cp -- "$WORK/codex.json" "$WORK/changing.json"
TEST_MODE=changing_source
run_helper import_session "$WORK/changing.json"
assert 'source changes after parsing do not replace the validated snapshot' test "$STATUS" -eq 0
assert 'snapshot keeps original dialogue' json_is '.sanitized_transcript|length == 2' "$WORK/store/snapshot.json"
assert 'snapshot test actually changed the caller input' json_is '. == {}' "$WORK/changing.json"
TEST_MODE=normal
run_helper check_caller_state
assert 'import preserves caller umask and traps' test "$STATUS" -eq 0
assert 'caller RETURN trap survives' grep -q caller-return-preserved "$WORK/stderr"
assert 'caller EXIT trap survives' grep -q caller-exit-preserved "$WORK/stderr"
for option in --bogus --dry-run-extra; do
    run_helper import_session "$WORK/codex.json" "$option"
    assert 'unknown import arguments are errors' no_success
done
run_helper import_session "$WORK/codex.json" "$WORK/claude.json"
assert 'multiple input files are not silently ignored' no_success

CASE_ID=large
jq -n '[{type:"session_meta",payload:{id:"large-session"}}, {type:"response_item",payload:{type:"message",role:"assistant",content:[{type:"output_text",text:("x" * 262144)}]}}]' > "$WORK/large.json"
run_helper import_session "$WORK/large.json"
assert 'large transcripts stay off argv' test "$STATUS" -eq 0
assert 'large assistant content is not truncated' json_is '.sanitized_transcript[0].content|length == 262144' "$WORK/store/large.json"
assert 'all private staging files are cleaned' no_temp_files

# Exercise the published CASS transcript protocol through a real subprocess.
# This shared provider store is absent locally and contains two conversations;
# neither native-provider parsing nor a path-only export can select it safely.
mkdir -p "$WORK/bin"
cat > "$WORK/bin/cass" <<'PY'
#!/usr/bin/python3
import json
import os
import sys
import time

work = os.environ["WORK"]
args = sys.argv[1:]
mode = os.environ.get("CASS_FIXTURE_MODE", "normal")
source = os.environ["CASS_FIXTURE_SOURCE"]
default_dir = work + "/default cass"
with open(work + "/cass_calls.jsonl", "a", encoding="utf-8") as stream:
    stream.write(json.dumps(args) + "\n")
if args == ["--nowrap", "robot-docs", "paths"]:
    print("paths:\n  data dir default: " + default_dir +
          "\n  db path default: " + default_dir + "/agent_search.db")
    sys.exit(0)
assert len(args) >= 3, args
command = "serve" if args[0] == "serve" else args[2]
# serve is an independent parser: its --db follows the subcommand.
assert (command == "serve" and args[:2] == ["serve", "--db"]) or (
    command == "sessions" and args[0] == "--db"), args

def option(name):
    return args[args.index(name) + 1]

assert os.path.isabs(option("--db")), args
if os.environ.get("CASS_EXPECT_DB"):
    assert option("--db") == os.environ["CASS_EXPECT_DB"], args
if os.environ.get("CASS_EXPECT_DIR"):
    assert option("--data-dir") == os.environ["CASS_EXPECT_DIR"], args
if command == "sessions":
    assert option("--workspace") == "/project/a"
    assert option("--limit") == "1" and args[-1] == "--json"
    print(json.dumps({"sessions": [
        {"path": source, "source_id": "remote-one", "conversation_id": 42,
         "agent": "antigravity", "workspace": "/project/a"},
        {"path": source, "source_id": "remote-one", "conversation_id": 43,
         "agent": "antigravity", "workspace": "/project/a"}]}))
    sys.exit(0)
assert command == "serve" and option("--request-timeout-ms") == "10000", args
request = json.loads(option("--transcript"))
assert request["source_path"] == source and request["source_id"] == "remote-one"
assert request["limit"] == 32
cursor = request["cursor"]

def chunk(mid, index, role, body, start=0, total=None):
    size = len(body.encode("utf-8"))
    end = start + size
    total = end if total is None else total
    return {"message_id": mid, "message_index": index, "role": role, "content": body,
            "byte_offset": start, "end_byte_offset": end, "content_bytes": size,
            "message_content_bytes": total, "message_complete": end == total,
            "partial_message": start != 0 or end != total}

prefix = "Question password=supersecret123\ncafé "
suffix = "世界\0last"
offset = len(prefix.encode("utf-8"))
total = len((prefix + suffix).encode("utf-8"))
first_cursor = {"message_id": 11, "message_index": 1, "byte_offset": offset,
                "content_bytes": total}
last_cursor = {"message_id": 14, "message_index": 8, "byte_offset": 0,
               "content_bytes": None}
if request["conversation_id"] == 43:
    assert cursor is None
    messages = [chunk(91, 1, "user", "The other conversation")]
    following = None
elif request["conversation_id"] == 42 and cursor is None:
    messages = [chunk(11, 1, "user", prefix, total=total)]
    following = first_cursor
elif request["conversation_id"] == 42 and cursor == first_cursor:
    messages = [
        chunk(11, 1, "user", suffix, start=offset, total=total),
        chunk(12, 3, "assistant", "Recovered Antigravity answer ✨"),
        chunk(13, 5, "tool", "password=anotherSecret") ]
    following = last_cursor
else:
    assert request["conversation_id"] == 42 and cursor == last_cursor
    messages = [chunk(14, 8, "system", "")]
    following = None

page = {
    "source_path": source, "source_id": "remote-one",
    "conversation_id": request["conversation_id"],
    "messages": messages, "count": len(messages), "limit": 32,
    "content_bytes": sum(item["content_bytes"] for item in messages),
    "next_cursor": following, "end_of_conversation": following is None,
    "content_source": "canonical_archive", "content_scope": "message_byte_ranges",
    "snapshot_policy": "one_archive_read_transaction_per_page",
    "cross_page_snapshot": False, "cursor_validation": "message_identity_and_length_only",
    "matches_lexical_snapshot": None, "lexical_freshness": "not_checked",
    "preview_only": False, "maintenance_performed": False,
}
if mode == "wrong_identity":
    page["conversation_id"] = 43
elif mode == "wrong_offset":
    messages[0]["end_byte_offset"] += 1
elif mode == "wrong_size":
    messages[0]["content_bytes"] += 1
elif mode == "wrong_anchor" and cursor is not None:
    messages[0]["message_id"] = 999
elif mode == "changed_role" and cursor == first_cursor:
    messages[0]["role"] = "assistant"
elif mode == "repeated_cursor" and cursor == first_cursor:
    page["next_cursor"] = first_cursor
elif mode == "partial_end":
    page["next_cursor"], page["end_of_conversation"] = None, True
elif mode == "empty_page":
    page["messages"], page["count"], page["content_bytes"] = [], 0, 0
elif mode == "snapshot_claim":
    page["cross_page_snapshot"] = True
elif mode == "too_large":
    messages[0]["message_content_bytes"] = 32 * 1024 * 1024 + 1
elif mode == "oversized_response":
    sys.stdout.write("x" * (3 * 1024 * 1024))
    sys.exit(0)
elif mode == "malformed":
    print('{"ok":true')
    sys.exit(0)
elif mode == "duplicate_key":
    print('{"id":1,"ok":true,"ok":false}')
    sys.exit(0)
elif mode == "late_failure" and cursor is not None:
    print(json.dumps({"id": 1, "ok": True, "result": page}))
    sys.exit(9)
elif mode == "slow":
    with open(work + "/slow-cass.pid", "w", encoding="utf-8") as stream:
        stream.write(str(os.getpid()))
    time.sleep(45)
elif mode == "private_key":
    page["messages"] = [chunk(11, 1, "user",
        "-----BEGIN PRIVATE KEY-----\nPRIVATE_FIXTURE\n-----END PRIVATE KEY-----")]
    page["count"] = 1
    page["content_bytes"] = page["messages"][0]["content_bytes"]
    page["next_cursor"], page["end_of_conversation"] = None, True
print(json.dumps({"id": 1, "ok": True, "result": page}))
PY
chmod +x "$WORK/bin/cass"
export PATH="$WORK/bin:$PATH"
export CASS_FIXTURE_SOURCE="/remote/laptop/shared store.db" CASS_FIXTURE_MODE=normal
unset CASS_DB_PATH
: > "$WORK/cass_calls.jsonl"
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --agent antigravity --output "$WORK/canonical.json"
assert 'canonical export succeeds without a local provider file' test "$STATUS" -eq 0
assert 'canonical export preserves exact coordinates and snapshot limits' json_is '.schema_version == 1 and .agent == "antigravity" and .source.source_path == "/remote/laptop/shared store.db" and .source.source_id == "remote-one" and .source.conversation_id == 42 and .source.pages == 3 and .source.cross_page_snapshot == false' "$WORK/canonical.json"
assert 'canonical export preserves message gaps, all roles and empty messages' json_is '[.canonical_transcript[].message_index] == [1,3,5,8] and [.canonical_transcript[].role] == ["user","assistant","tool","system"] and .canonical_transcript[3].content == "" and .stats.turns == 2' "$WORK/canonical.json"
assert 'paged Unicode and embedded NUL survive sanitization' json_is '(.sanitized_transcript[0].content | contains("café 世界\u0000last")) and .sanitized_transcript[1].content == "Recovered Antigravity answer ✨"' "$WORK/canonical.json"
assert 'canonical dialogue and tool output are both sanitized' bash -c '! grep -qE "supersecret123|anotherSecret" "$1"' _ "$WORK/canonical.json"
assert 'canonical traversal uses defaults and exactly three transcript requests' bash -c 'jq -es '\''.[0] == ["--nowrap","robot-docs","paths"] and ([.[] | select(.[0] == "serve")] | length) == 3 and all(.[]; .[0] != "export")'\'' "$1" >/dev/null' _ "$WORK/cass_calls.jsonl"
CASE_ID=canonical-import
run_helper import_session "$WORK/canonical.json"
assert 'unsupported native provider roundtrips through ACFS schema import' test "$STATUS" -eq 0
assert 'import retains complete provider-neutral dialogue' json_is '.agent == "antigravity" and (.sanitized_transcript | length) == 2 and .sanitized_transcript[1].content == "Recovered Antigravity answer ✨"' "$WORK/store/canonical-import.json"

run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 43
assert 'the second conversation in the same provider store exports independently' json_is '.source.conversation_id == 43 and .sanitized_transcript[0].content == "The other conversation"' "$WORK/stdout"
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --no-sanitize
assert 'complete byte ranges are reassembled before optional sanitization' json_is '.sanitized_transcript[0].content == "Question password=supersecret123\ncafé 世界\u0000last"' "$WORK/stdout"
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --format markdown
assert 'canonical Markdown export succeeds' test "$STATUS" -eq 0
assert 'Markdown includes complete non-dialogue content and snapshot provenance' bash -c 'grep -aq "## \"tool\"" "$1" && grep -aq "not one immutable snapshot" "$1" && ! grep -aq "anotherSecret" "$1"' _ "$WORK/stdout"
TEST_MODE=private_render
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --format markdown --output "$WORK/private-render.md"
assert 'Markdown rendering stays private under caller umask 022' test "$STATUS" -eq 0
TEST_MODE=normal

# Bind both discovery and paging to the same archive, including split layouts.
export CASS_EXPECT_DB="$WORK/selected archive.db" CASS_EXPECT_DIR="$WORK/separate data"
: > "$WORK/cass_calls.jsonl"
CASS_DB_PATH="$WORK/ignored-env.db" run_helper export_recent_session /project/a json --cass-db "$CASS_EXPECT_DB" --cass-data-dir "$CASS_EXPECT_DIR"
assert 'recent export binds discovery and all pages to explicit archive context' test "$STATUS" -eq 0
assert 'recent export retains selected source/provider/conversation' json_is '.source.conversation_id == 42 and .source.source_id == "remote-one" and .agent == "antigravity"' "$WORK/stdout"
assert 'recent export performs one discovery then exact transcript paging' bash -c 'jq -es '\''length == 4 and .[0][2] == "sessions" and all(.[1:][]; .[0] == "serve")'\'' "$1" >/dev/null' _ "$WORK/cass_calls.jsonl"
STATUS=0
bash "$ROOT/scripts/lib/doctor.sh" session recent --workspace /project/a --cass-db "$CASS_EXPECT_DB" --cass-data-dir "$CASS_EXPECT_DIR" > "$WORK/stdout" 2> "$WORK/stderr" || STATUS=$?
assert 'public recent command forwards the chosen archive context' test "$STATUS" -eq 0
assert 'public recent command returns the exact canonical conversation' json_is '.source.conversation_id == 42 and .agent == "antigravity"' "$WORK/stdout"
export CASS_EXPECT_DB="$WORK/default cass/agent_search.db" CASS_EXPECT_DIR="$WORK/default cass"
run_helper export_recent_session /project/a json
assert 'recent export remains usable with automatic default context' test "$STATUS" -eq 0
export CASS_EXPECT_DB="$WORK/env archive.db" CASS_EXPECT_DIR="$WORK"
CASS_DB_PATH="$CASS_EXPECT_DB" run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42
assert 'exported CASS_DB_PATH selects the archive and its containing directory' test "$STATUS" -eq 0
export CASS_EXPECT_DIR="$WORK/data-only" CASS_EXPECT_DB="$WORK/data-only/agent_search.db"
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --cass-data-dir "$CASS_EXPECT_DIR"
assert 'data-directory override resolves its own canonical database' test "$STATUS" -eq 0
unset CASS_EXPECT_DB CASS_EXPECT_DIR

mkdir -p "$WORK/dotenv-project"
printf 'CASS_DB_PATH=/another/archive.db\n' > "$WORK/dotenv-project/.env"
STATUS=0
(
    cd "$WORK/dotenv-project"
    bash "$WORK/runner.sh" export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42
) > "$WORK/stdout" 2> "$WORK/stderr" || STATUS=$?
assert 'unexported dotenv database override cannot silently choose the default archive' no_success
assert 'dotenv ambiguity is reported with an actionable override' grep -q 'CASS_DB_PATH is set in .env' "$WORK/stderr"

# Publication protects both provider history and the CASS archive/sidecars.
printf 'archive-sentinel\n' > "$WORK/protected.db"
for suffix in '' -wal -shm -journal; do
    run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --cass-db "$WORK/protected.db" --output "$WORK/protected.db$suffix"
    assert "canonical export cannot replace archive component $suffix" no_success
done
assert 'selected archive bytes remain intact' grep -qx archive-sentinel "$WORK/protected.db"
ln "$WORK/protected.db" "$WORK/archive-hardlink"
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --cass-db "$WORK/protected.db" --output "$WORK/archive-hardlink"
assert 'canonical export refuses a hardlink to its archive' no_success
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --output "$CASS_FIXTURE_SOURCE"
assert 'canonical export refuses to materialize output over its source identity' no_success
mkfifo "$WORK/provider.pipe"
CASS_FIXTURE_SOURCE="$WORK/provider.pipe" run_helper export_session "$WORK/provider.pipe" --source-id remote-one --conversation-id 42 --output "$WORK/from-fifo.json"
assert 'canonical export never opens the provider path even when it is a FIFO' test "$STATUS" -eq 0

for CASS_FIXTURE_MODE in wrong_identity wrong_offset wrong_size wrong_anchor changed_role repeated_cursor partial_end empty_page snapshot_claim too_large oversized_response malformed duplicate_key late_failure; do
    printf 'existing-export-sentinel\n' > "$WORK/failed-canonical.json"
    run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --output "$WORK/failed-canonical.json"
    assert "$CASS_FIXTURE_MODE fails without partial stdout" no_success
    assert "$CASS_FIXTURE_MODE preserves an existing destination" grep -qx existing-export-sentinel "$WORK/failed-canonical.json"
    assert "$CASS_FIXTURE_MODE cleans export staging" no_temp_files
done
CASS_FIXTURE_MODE=private_key
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42 --no-sanitize
assert 'canonical no-sanitize cannot export private-key material' no_success
CASS_FIXTURE_MODE=slow
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id 42
assert 'a stalled CASS transcript request reaches its deadline without output' no_success
assert 'a timed-out CASS process is reaped' bash -c '! kill -0 "$(cat "$1")" 2>/dev/null' _ "$WORK/slow-cass.pid"
CASS_FIXTURE_MODE=normal
for flag in --source-id --conversation-id --cass-db --cass-data-dir --agent; do
    run_helper export_session "$CASS_FIXTURE_SOURCE" "$flag"
    assert "missing value for $flag is rejected" no_success
done
for id in 0 -1 1.5 9007199254740992 18446744073709551616; do
    run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one --conversation-id "$id"
    assert "invalid or inexact canonical conversation ID $id is rejected" no_success
done
run_helper export_session "$CASS_FIXTURE_SOURCE" --source-id remote-one
assert 'canonical coordinates cannot be partially specified' no_success
run_helper export_session "$CASS_FIXTURE_SOURCE" --conversation-id 42
assert 'a conversation ID without its source is rejected' no_success
assert 'canonical operations leave no private staging files' no_temp_files
printf 'Session import: %s assertions passed; %s failed\n' "$passed" "$failed"
[[ "$failed" == 0 ]]
