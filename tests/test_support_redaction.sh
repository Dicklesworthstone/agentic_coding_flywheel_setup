#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2317
# SC2034: YELLOW is intentionally kept alongside the shared color palette pattern.
# SC2317: log_* stubs are fallback definitions when support.sh is sourced without logging helpers.
# ============================================================
# Tests for support-bundle redaction rules (bd-31ps.2.2)
#
# Verifies:
# - Known secret patterns are redacted with <REDACTED:type> markers
# - Safe values (git SHAs, version strings, paths) are NOT redacted
# - --no-redact flag disables redaction
# - Binary files are replaced with a redaction marker
# - Redaction count is tracked
# - Manifest includes redaction summary
#
# Usage: bash tests/test_support_redaction.sh
# Exit: 0 if all pass, 1 if any fail
# ============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SUPPORT_SH="$PROJECT_ROOT/scripts/lib/support.sh"

# Test counters
TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

# Colors (respects NO_COLOR)
if [[ -z "${NO_COLOR:-}" ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[0;33m'
    NC='\033[0m'
else
    RED='' GREEN='' YELLOW='' NC=''
fi

pass() {
    TESTS_PASSED=$((TESTS_PASSED + 1))
    TESTS_RUN=$((TESTS_RUN + 1))
    printf "${GREEN}PASS${NC} %s\n" "$1"
}

fail() {
    TESTS_FAILED=$((TESTS_FAILED + 1))
    TESTS_RUN=$((TESTS_RUN + 1))
    printf "${RED}FAIL${NC} %s\n" "$1"
    if [[ -n "${2:-}" ]]; then
        printf "     %s\n" "$2"
    fi
}

# Retain all fixtures and outputs for inspection; never delete them on exit.
TEST_DIR="${ACFS_SUPPORT_REDACTION_TEST_ARTIFACTS_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/acfs_redaction_test_XXXXXX")}"
mkdir -p "$TEST_DIR"

# ============================================================
# Load redact_file and redact_bundle from support.sh
# ============================================================
# Minimal logging stubs (must be defined BEFORE sourcing)
log_step()    { :; }
log_section() { :; }
log_detail()  { :; }
log_success() { :; }
log_warn()    { :; }
log_error()   { :; }

# shellcheck source=../scripts/lib/support.sh
source "$SUPPORT_SH"

REDACT=true
REDACTION_COUNT=0
VERBOSE=false

# ============================================================
# Test helpers
# ============================================================

# Create a test file with given content, run redaction, return content
redact_and_read() {
    local filename="$1"
    local content="$2"
    local filepath="$TEST_DIR/$filename"
    printf '%s' "$content" > "$filepath"
    REDACTION_COUNT=0
    redact_file "$filepath"
    cat "$filepath"
}

# Assert file content contains a string
assert_contains() {
    local test_name="$1"
    local actual="$2"
    local expected="$3"
    if echo "$actual" | grep -qF -- "$expected"; then
        pass "$test_name"
    else
        fail "$test_name" "Expected marker/category was not present"
    fi
}

# Assert file content does NOT contain a string
assert_not_contains() {
    local test_name="$1"
    local actual="$2"
    local unexpected="$3"
    if echo "$actual" | grep -qF -- "$unexpected"; then
        fail "$test_name" "Sensitive fixture value was present in output"
    else
        pass "$test_name"
    fi
}

assert_equals() {
    local test_name="$1"
    local actual="$2"
    local expected="$3"
    if [[ "$actual" == "$expected" ]]; then
        pass "$test_name"
    else
        fail "$test_name" "Expected value did not match"
    fi
}

# Assert REDACTION_COUNT equals expected value
assert_redaction_count() {
    local test_name="$1"
    local expected="$2"
    if [[ "$REDACTION_COUNT" -eq "$expected" ]]; then
        pass "$test_name"
    else
        fail "$test_name" "Expected count=$expected, got count=$REDACTION_COUNT"
    fi
}

# ============================================================
# Tests: support.sh source safety
# ============================================================
echo ""
echo "=== Source Safety ==="

source_output=""
if source_output=$(SUPPORT_SH="$SUPPORT_SH" bash -lc '
    set +e +u
    set +o pipefail
    log_step() { :; }
    log_section() { :; }
    log_detail() { :; }
    log_success() { :; }
    log_warn() { :; }
    log_error() { :; }
    HOME=relative-home
    set -- --bogus keep
    source "$SUPPORT_SH"
    if [[ $- == *e* || $- == *u* ]]; then
        printf "bad-shell-flags:%s\n" "$-"
        exit 1
    fi
    if shopt -qo pipefail; then
        printf "bad-shell-flags:pipefail\n"
        exit 1
    fi
    declare -F redact_file >/dev/null
    declare -F redact_bundle >/dev/null
    printf "%s|%s|%s|%s\n" "$HOME" "$#" "$1" "$2"
' 2>&1); then
    assert_equals "support.sh sourcing preserves caller env and shell flags" "$source_output" "relative-home|2|--bogus|keep"
else
    fail "support.sh sourcing preserves caller env and shell flags" "$source_output"
fi

if jq_bin=$(command -v jq 2>/dev/null); then
    jq_dir="$(dirname "$jq_bin")"
    bash_dir="$(dirname "$BASH")"
    env_output="$(
        env -i PATH="$jq_dir:$bash_dir:/usr/bin:/bin" HOME="$TEST_DIR/no-shell-home" SUPPORT_SH="$SUPPORT_SH" TEST_BUNDLE="$TEST_DIR/no-shell-bundle" JQ_BIN="$jq_bin" "$BASH" -c '
            set -euo pipefail
            unset SHELL
            mkdir -p "$HOME" "$TEST_BUNDLE"
            log_step() { :; }
            log_section() { :; }
            log_detail() { :; }
            log_success() { :; }
            log_warn() { :; }
            log_error() { :; }
            source "$SUPPORT_SH"
            _SUPPORT_CURRENT_HOME="$HOME"
            _SUPPORT_ACFS_HOME=""
            SUPPORT_TARGET_HOME="$HOME"
            SUPPORT_TARGET_USER="tester"
            BUNDLE_FILES=()
            capture_env_summary "$TEST_BUNDLE"
            "$JQ_BIN" -r "[.shell, .hostname, .user, .home, .acfs_home, (.redaction.paths_redacted | tostring), (.redaction.raw_hosts_collected | tostring), (.redaction.raw_paths_collected | tostring)] | join(\"|\")" "$TEST_BUNDLE/environment.json"
        ' 2>&1
    )"
    if [[ "$env_output" == "unknown|<REDACTED:hostname>|<REDACTED:user>|<REDACTED:path>|<REDACTED:path>|true|false|false" ]]; then
        assert_equals "environment summary omits raw host and home identity" "$env_output" "unknown|<REDACTED:hostname>|<REDACTED:user>|<REDACTED:path>|<REDACTED:path>|true|false|false"
    else
        fail "environment summary omits raw host and home identity" "$env_output"
    fi
else
    pass "environment summary omits raw host and home identity (jq unavailable skip)"
fi

# ============================================================
# Tests: Team profile support snapshot
# ============================================================
echo ""
echo "=== Team Profile Support Snapshot ==="

if jq_bin=$(command -v jq 2>/dev/null); then
    team_home="$TEST_DIR/team-home"
    team_bundle="$TEST_DIR/team-bundle"
    mkdir -p "$team_home/.acfs" "$team_bundle"
    printf '%s\n' '{
      "schema": "acfs.team-profile.v1",
      "schemaVersion": 1,
      "profileId": "example-team-vps",
      "install": {
        "mode": "vibe",
        "profile": "full",
        "modules": {
          "only": ["base.system"],
          "onlyPhases": ["4"],
          "skip": ["cloud.vault"],
          "noDeps": false
        },
        "privateNote": "must-not-escape"
      },
      "serviceAccounts": [{
        "id": "github",
        "required": true,
        "authMethod": "browser_login",
        "secretSlot": "secret://acfs/team/github-auth",
        "privateNote": "must-not-escape"
      }],
      "providerDefaults": {"provider": "private-provider.example"},
      "redaction": {"allowSecretValues": false, "secretSlotsRequired": true}
    }' > "$team_home/.acfs/acfs-team-profile.json"

    SUPPORT_TARGET_HOME="$team_home"
    unset ACFS_TEAM_PROFILE_PATH
    BUNDLE_FILES=()
    capture_team_profile_json "$team_bundle"
    team_snapshot="$team_bundle/team_profile.json"
    team_status=$("$jq_bin" -r '.status' "$team_snapshot")
    assert_equals "Team profile default filename is discovered" "$team_status" "pass"
    team_projection=$("$jq_bin" -c '{profileId, install, serviceAccounts}' "$team_snapshot")
    assert_contains "Team profile snapshot includes safe slot requirements" "$team_projection" '"secretSlot":"secret://acfs/team/github-auth"'
    assert_contains "Team profile snapshot includes validated module choices" "$team_projection" '"only":["base.system"]'
    assert_not_contains "Team profile snapshot omits provider defaults" "$(cat "$team_snapshot")" "private-provider.example"
    assert_not_contains "Team profile snapshot omits unknown nested metadata" "$(cat "$team_snapshot")" "must-not-escape"

    printf '%s\n' '{"schema":"acfs.team-profile.v1","schemaVersion":2,"profileId":"bad"}' > "$team_home/.acfs/acfs-team-profile.json"
    capture_team_profile_json "$team_bundle"
    malformed_status=$("$jq_bin" -r '[.status, .capture.status, (.profileId // "omitted")] | join("|")' "$team_snapshot")
    assert_equals "Invalid team profile fails closed without raw fields" "$malformed_status" "warn|skipped|omitted"

    mv "$team_home/.acfs/acfs-team-profile.json" "$team_home/profile-invalid.json"
    printf '%s\n' '{"schema":"acfs.team-profile.v1","schemaVersion":1}' > "$team_home/profile-target.json"
    ln -s "$team_home/profile-target.json" "$team_home/.acfs/acfs-team-profile.json"
    capture_team_profile_json "$team_bundle"
    symlink_status=$("$jq_bin" -r '[.status, .capture.status] | join("|")' "$team_snapshot")
    assert_equals "Symlinked team profile is refused" "$symlink_status" "warn|skipped"
else
    pass "Team profile support snapshot (jq unavailable skip)"
fi

identity_scan_dir="$TEST_DIR/identity-scan"
mkdir -p "$identity_scan_dir"
SUPPORT_TARGET_HOME="$TEST_DIR/private-home"
_SUPPORT_CURRENT_HOME="$SUPPORT_TARGET_HOME"
_SUPPORT_ACFS_HOME="$SUPPORT_TARGET_HOME/.acfs"
REDACT=true
printf 'diagnostic path=%s\n' "$SUPPORT_TARGET_HOME" > "$identity_scan_dir/diagnostic.log"
if support_verify_identity_redaction "$identity_scan_dir" >/dev/null 2>&1; then
    fail "identity postcondition rejects raw home paths" "Raw home path was accepted"
else
    pass "identity postcondition rejects raw home paths"
fi
printf 'diagnostic path=<REDACTED:path>\n' > "$identity_scan_dir/diagnostic.log"
if support_verify_identity_redaction "$identity_scan_dir" >/dev/null 2>&1 \
    && [[ "$SUPPORT_IDENTITY_SCAN_STATUS" == "pass" ]]; then
    pass "identity postcondition accepts redacted final bytes"
else
    fail "identity postcondition accepts redacted final bytes" "Final-byte scan did not pass"
fi

# ============================================================
# Tests: API key patterns
# ============================================================
echo ""
echo "=== API Key Redaction ==="

result=$(redact_and_read "openai.txt" "OPENAI_KEY=sk-abcdefghijklmnopqrstuvwxyz1234567890")
assert_contains "OpenAI sk- key redacted" "$result" "<REDACTED:api_key>"
assert_not_contains "OpenAI sk- key value removed" "$result" "sk-abcdefghijklmnopqrstuvwxyz1234567890"

result=$(redact_and_read "anthropic.txt" "key: sk-ant-api03-aBcDeFgHiJkLmNoPqRsTuVwXyZ")
assert_contains "Anthropic sk-ant- key redacted" "$result" "<REDACTED:api_key>"

result=$(redact_and_read "aws.txt" "AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE")
assert_contains "AWS access key redacted" "$result" "<REDACTED:aws_key>"
assert_not_contains "AWS key value removed" "$result" "AKIAIOSFODNN7EXAMPLE"

# ============================================================
# Tests: GitHub token patterns
# ============================================================
echo ""
echo "=== GitHub Token Redaction ==="

result=$(redact_and_read "ghp.txt" "GITHUB_TOKEN=ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn")
assert_contains "GitHub PAT (ghp_) redacted" "$result" "<REDACTED:github_token>"

result=$(redact_and_read "gho.txt" "oauth: gho_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn")
assert_contains "GitHub OAuth token (gho_) redacted" "$result" "<REDACTED:github_token>"

result=$(redact_and_read "ghu.txt" "app_user: ghu_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn")
assert_contains "GitHub App user token (ghu_) redacted" "$result" "<REDACTED:github_token>"

result=$(redact_and_read "ghs.txt" "token: ghs_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn")
assert_contains "GitHub server token (ghs_) redacted" "$result" "<REDACTED:github_token>"

result=$(redact_and_read "ghr.txt" "refresh: ghr_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn")
assert_contains "GitHub App refresh token (ghr_) redacted" "$result" "<REDACTED:github_token>"

result=$(redact_and_read "ghpat.txt" "PAT=github_pat_ABCDEFGHIJKLMNOPQRSTUVWXYZab")
assert_contains "GitHub fine-grained PAT redacted" "$result" "<REDACTED:github_pat>"

# ============================================================
# Tests: Other service tokens
# ============================================================
echo ""
echo "=== Service Token Redaction ==="

result=$(redact_and_read "vault.txt" "VAULT_TOKEN=hvs.CAESIJaLm0nOpQrStUvWxYz01234")
assert_contains "Vault token redacted" "$result" "<REDACTED:vault_token>"

result=$(redact_and_read "slack.txt" "SLACK_BOT_TOKEN=xoxb-123456789012-abcdefghijkl")
assert_contains "Slack bot token redacted" "$result" "<REDACTED:slack_token>"

# Bare credentials in logs do not necessarily have a secret-looking field name.
result=$(redact_and_read "service_shapes.json" '{"message":"tskey-auth-fixture1234567890 AIza0123456789abcdefghijklmnopqrstuvwxy https://hooks.slack.com/services/T12345678/B12345678/fixtureSlackWebhook123456","api":"tskey-api-fixture0987654321","gov":"https://hooks.slack-gov.com/services/T12345678/B12345678/fixtureGovWebhook123456","discord":"https://discord.com/api/webhooks/123456789012345678/fixtureDiscordWebhook123456?wait=true","escaped":"https:\/\/hooks.slack.com\/services\/T12345678\/B12345678\/fixtureEscapedWebhook123456","case":"HTTPS://HOOKS.SLACK.COM/services/T12345678/B12345678/fixtureUpperWebhook123456","versioned":"https://canary.discord.com/api/v10/webhooks/123456789012345678/fixtureVersionedWebhook123456"}')
assert_contains "Bare Tailscale keys redacted" "$result" "<REDACTED:tailscale_key>"
assert_contains "Bare Google API key redacted" "$result" "<REDACTED:google_api_key>"
assert_contains "Credential-bearing webhook URLs redacted" "$result" "<REDACTED:webhook_url>"
service_secret_number=0
for service_secret in \
    tskey-auth-fixture1234567890 tskey-api-fixture0987654321 \
    AIza0123456789abcdefghijklmnopqrstuvwxy fixtureSlackWebhook123456 \
    fixtureGovWebhook123456 fixtureDiscordWebhook123456 \
    fixtureEscapedWebhook123456 fixtureUpperWebhook123456 fixtureVersionedWebhook123456; do
    service_secret_number=$((service_secret_number + 1))
    assert_not_contains "Service credential payload $service_secret_number removed" "$result" "$service_secret"
done
if jq -e 'type == "object" and (.escaped == "<REDACTED:webhook_url>")' <<<"$result" >/dev/null; then
    pass "Service redaction preserves valid JSON and handles escaped slashes"
else
    fail "Service redaction preserves valid JSON and handles escaped slashes"
fi
public_service_text='Docs: https://hooks.slack.com/services/ https://discord.com/api/webhooks/123456789012345678 https://example.com/api/webhooks/123456789012345678/publicEndpoint123456 tskey-short AIza-short https://hooks.slack.com.evil.test/services/T12345678/B12345678/publicEndpoint123456'
result=$(redact_and_read "public_service_shapes.txt" "$public_service_text")
assert_equals "Public URLs, short format labels and unrelated hosts are preserved" "$result" "$public_service_text"
result=$(redact_and_read "webhook_markup.txt" 'Before [hook](https://hooks.slack.com/services/T12345678/B12345678/fixtureLinkedWebhook123456?wait=true) then `https://discord.com/api/webhooks/123456789012345678/fixtureCodeWebhook123456` after')
assert_equals "Webhook redaction preserves surrounding Markdown delimiters" "$result" 'Before [hook](<REDACTED:webhook_url>) then `<REDACTED:webhook_url>` after'

# ============================================================
# Tests: Bearer tokens and JWTs
# ============================================================
echo ""
echo "=== Bearer & JWT Redaction ==="

result=$(redact_and_read "bearer.txt" "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U")
assert_contains "Bearer token redacted" "$result" "Bearer <REDACTED:bearer>"

result=$(redact_and_read "jwt.txt" "token=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U")
assert_contains "JWT redacted" "$result" "<REDACTED:jwt>"

result=$(redact_and_read "credential_urls.txt" "DATABASE_URL=postgres://acfs:supersecret@db.example.com/app
REDIS_URL=redis://:redispassword@localhost:6379/0
PUBLIC_URL=https://example.com:443/path")
assert_contains "Database URL credentials redacted" "$result" "postgres://<REDACTED:credentials>@db.example.com/app"
assert_contains "Redis URL credentials redacted" "$result" "redis://<REDACTED:credentials>@localhost:6379/0"
assert_contains "Non-credential URL preserved" "$result" "https://example.com:443/path"
assert_not_contains "URL passwords removed" "$result" "supersecret"

# HTTP credentials are identified by their header, not just a known token shape.
# Exercise nested/escaped JSON without rounding public identifiers or rewriting
# similarly named public metadata. Empty and non-string fields remain unchanged.
http_header_json='{"headers":{"Authorization":"Basic fixtureHeaderBasic+tail==","Proxy-Authorization":"Digest username=\"fixtureHeaderUser\", response=\"fixtureHeaderResponse\"","aUtHoRiZaTiOn":"bEaReR fixtureHeaderBearer+fixtureHeaderBearerTail/==","pRoXy-AuThOrIzAtIoN":"fixtureHeaderOpaque"},"document":"{\"Authoriz\\u0061tion\":\"Basic fixtureHeaderEncoded+fixtureHeaderEncodedTail==\",\"publicId\":9007199254740993}","snippet":"Authorization: Basic fixtureHeaderSnippet+fixtureHeaderSnippetTail==\nX-Public-Header: visible","token":"fixtureTokenOpaque","TOKEN":"x","authorizationCount":4,"authorizationPolicy":"public policy","Proxy-Authorization-Policy":"public proxy policy","tokenCount":123,"token_type":"Bearer","eventId":9007199254740993,"unconfigured":{"Authorization":"","Proxy-Authorization":null,"token":"","TOKEN":false}}'
result=$(redact_and_read "http_headers.json" "$http_header_json")
http_case_index=0
for secret in fixtureHeaderBasic fixtureHeaderUser fixtureHeaderResponse \
    fixtureHeaderBearer fixtureHeaderBearerTail fixtureHeaderOpaque \
    fixtureHeaderEncoded fixtureHeaderEncodedTail fixtureHeaderSnippet \
    fixtureHeaderSnippetTail fixtureTokenOpaque; do
    http_case_index=$((http_case_index + 1))
    assert_not_contains "JSON HTTP/token credential absent (case $http_case_index)" "$result" "$secret"
done
if printf '%s' "$result" | jq -e '
    (.headers | to_entries | all(.value == "<REDACTED:authorization>")) and
    (.document | fromjson | .Authorization == "<REDACTED:authorization>") and
    .TOKEN == "<REDACTED:TOKEN>" and .token == "<REDACTED:token>" and
    .authorizationCount == 4 and .authorizationPolicy == "public policy" and
    .["Proxy-Authorization-Policy"] == "public proxy policy" and
    .tokenCount == 123 and .token_type == "Bearer" and
    (.snippet | contains("X-Public-Header: visible")) and
    .unconfigured == {"Authorization":"","Proxy-Authorization":null,"token":"","TOKEN":false}
' >/dev/null; then
    pass "HTTP redaction keeps valid JSON, public metadata and empty fields"
else
    fail "HTTP redaction keeps valid JSON, public metadata and empty fields"
fi
assert_contains "HTTP redaction preserves large public JSON identifiers" "$result" '"eventId":9007199254740993'
assert_contains "HTTP redaction preserves nested large public identifiers" "$result" '\"publicId\":9007199254740993'

http_header_text=$(cat <<'HTTP_HEADERS'
Authorization: Basic fixtureHeaderRawBasic+==
pRoXy-AuThOrIzAtIoN: bAsIc fixtureHeaderRawProxy==
Authorization: Bearer fixtureHeaderRawBearer+fixtureHeaderRawTail/==
Authorization: Digest username="fixtureHeaderRawUser", response="fixtureHeaderRawResponse", nonce="fixtureHeaderRawNonce"
Authorization: "Bearer fixtureHeaderDoubleFirst
fixtureHeaderDoubleTail"
curl -H 'Authorization: Basic fixtureHeaderCurlBasic+==' https://example.com/basic
curl -H "Proxy-Authorization: Digest username=\"fixtureHeaderCurlUser\", response=\"fixtureHeaderCurlResponse\"" https://example.com/digest
Authorization: \"Bearer fixtureHeaderEscapedFirst \\\"fixtureHeaderEscapedTail\"
request bEaReR fixtureHeaderBare+fixtureHeaderBareTail/~==
token=fixtureTokenRaw+fixtureTokenTail/==
TOKEN="fixtureTokenQuotedFirst \"fixtureTokenQuotedTail"
token='fixtureTokenSingleFirst fixtureTokenSingleTail'
token_count=123456789
tokenCount=123456789
authorizationCount=4
Authorization-Policy: public policy
X-Public-Header: visible
HTTP_HEADERS
)
result=$(redact_and_read "http_headers.log" "$http_header_text")
assert_not_contains "Plain and quoted HTTP headers remove every credential segment" "$result" "fixtureHeader"
assert_not_contains "Opaque token assignments remove quoted and punctuation tails" "$result" "fixtureToken"
assert_contains "HTTP redaction preserves Basic request URL" "$result" "https://example.com/basic"
assert_contains "HTTP redaction preserves Digest request URL" "$result" "https://example.com/digest"
assert_contains "HTTP redaction preserves public headers" "$result" "X-Public-Header: visible"
assert_contains "HTTP redaction preserves policy metadata" "$result" "Authorization-Policy: public policy"
assert_contains "HTTP redaction preserves authorization counters" "$result" "authorizationCount=4"
assert_contains "Token redaction preserves snake-case counters" "$result" "token_count=123456789"
assert_contains "Token redaction preserves camelCase counters" "$result" "tokenCount=123456789"

# Session cookies are credentials even when their values do not resemble a
# provider token. Preserve repeated response headers and public metadata.
cookie_header_json='{"headers":{"Cookie":"sid=fixtureCookieSession; csrf=fixtureCookieCsrf","sEt-CoOkIe":"sid=fixtureCookieResponse; Secure; HttpOnly"},"repeated":{"Set-Cookie":["sid=fixtureCookieRepeated", "", "csrf=fixtureCookieRepeatedTail"]},"mixed":{"Set-Cookie":[null,"sid=fixtureCookieMixed",false,9007199254740993,"",-1.25e3],"Cookie":[0,true,"sid=fixtureCookieMixedRequest"]},"document":"{\"Co\\u006fkie\":\"sid=fixtureCookieNested\",\"publicId\":9007199254740993}","snippet":"Cookie: sid=fixtureCookieSnippet; csrf=fixtureCookieSnippetTail\nX-Public-Header: visible","cookieCount":3,"Cookie-Policy":"public policy","Set-Cookie-Policy":"public response policy","eventId":9007199254740993,"unconfigured":{"Cookie":"","Set-Cookie":null,"cookie":false,"setCookie":[],"cookiesEnabled":true}}'
result=$(redact_and_read "cookie_headers.json" "$cookie_header_json")
assert_not_contains "JSON cookie credentials and all repeated values are removed" "$result" "fixtureCookie"
if printf '%s' "$result" | jq -e '
    (.headers | to_entries | all(.value == "<REDACTED:cookie>")) and
    .repeated["Set-Cookie"] == ["<REDACTED:cookie>", "", "<REDACTED:cookie>"] and
    .mixed["Set-Cookie"] == [null,"<REDACTED:cookie>",false,9007199254740993,"",-1250] and
    .mixed.Cookie == [0,true,"<REDACTED:cookie>"] and
    (.document | fromjson | .Cookie == "<REDACTED:cookie>") and
    (.snippet | contains("X-Public-Header: visible")) and
    .cookieCount == 3 and .["Cookie-Policy"] == "public policy" and
    .["Set-Cookie-Policy"] == "public response policy" and
    .unconfigured == {"Cookie":"","Set-Cookie":null,"cookie":false,"setCookie":[],"cookiesEnabled":true}
' >/dev/null; then
    pass "Cookie redaction preserves JSON, header arrays and nonsecret fields"
else
    fail "Cookie redaction preserves JSON, header arrays and nonsecret fields"
fi
assert_contains "Cookie redaction preserves large public JSON identifiers" "$result" '"eventId":9007199254740993'
assert_contains "Cookie redaction preserves nested public JSON identifiers" "$result" '\"publicId\":9007199254740993'
assert_contains "Cookie header arrays preserve exact non-string scalar bytes" "$result" '"Set-Cookie":[null,"<REDACTED:cookie>",false,9007199254740993,"",-1.25e3]'

cookie_header_text=$(cat <<'COOKIE_HEADERS'
Cookie: sid=fixtureCookieRaw; csrf=fixtureCookieRawTail
sEt-CoOkIe: sid=fixtureCookieRawResponse; Secure; HttpOnly; SameSite=Lax
Cookie: "sid=fixtureCookieMultilineFirst
fixtureCookieMultilineTail"
curl -H 'Cookie: sid=fixtureCookieCurl; csrf=fixtureCookieCurlTail' https://example.com/cookies
curl -H "Set-Cookie: sid=\"fixtureCookieQuoted\"; Secure" https://example.com/response
cookieCount=3
Cookie-Policy: public policy
Set-Cookie-Policy: public response policy
X-Public-Header: visible
COOKIE_HEADERS
)
result=$(redact_and_read "cookie_headers.log" "$cookie_header_text")
assert_not_contains "Plain and quoted cookie headers remove every credential segment" "$result" "fixtureCookie"
assert_contains "Cookie redaction preserves public request URLs" "$result" "https://example.com/cookies"
assert_contains "Cookie redaction preserves public response URLs" "$result" "https://example.com/response"
assert_contains "Cookie redaction preserves public headers" "$result" "X-Public-Header: visible"
assert_contains "Cookie redaction preserves cookie policy" "$result" "Cookie-Policy: public policy"
assert_contains "Cookie redaction preserves response policy" "$result" "Set-Cookie-Policy: public response policy"
assert_contains "Cookie redaction preserves public counters" "$result" "cookieCount=3"

# JSON encodings must not bypass token-shape detection in ordinary message
# fields. Nested serialized records must retain exact public number bytes.
encoded_provider_json='{"github":"\u0067hp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn","fine_grained":"\u0067ithub_pat_ABCDEFGHIJKLMNOPQRSTUVWXYZab","tailscale":"\u0074skey-auth-fixtureEncodedTailscale01234567890","google":"\u0041Iza0123456789abcdefghijklmnopqrstuvwxy","api":"\u0073k-fixtureEncodedApi01234567890","vault":"\u0068vs.fixtureEncodedVault01234567890","slack":"\u0078oxb-fixtureEncodedSlack01234567890","aws":"\u0041KIA0123456789ABCDEF","webhook":"\u0068ttps://hooks.slack.com/services/T123/B123/fixtureEncodedWebhook01234567890","pem":"\u002d----BEGIN PRIVATE KEY-----\nfixtureEncodedPemBody\n-----END PRIVATE KEY----- after","url":"\u0070ostgres://user:fixtureEncodedUrlPassword@db.example.com:5432/db","bearer":"\u0042earer abcdefghij+fixtureEncodedBearerSuffix==","bearer_case":"bEaReR\tfixtureEncodedBearer_~+/-== public","document":"{\"message\":\"\\u0067hp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn\",\"eventId\":9007199254740993}","public":"encoded public text \u0041BC","public_urls":"ssh://git@github.com/project https://example.com:443/path","public_bearer_labels":"Bearer scheme; bEaReR policy; token_type=Bearer","eventId":9007199254740993}'
result=$(redact_and_read "encoded_provider.json" "$encoded_provider_json")
assert_not_contains "Encoded credential payloads are absent from diagnostic text" "$result" "fixtureEncoded"
if printf '%s' "$result" | jq -e '
    .github == "<REDACTED:github_token>" and .fine_grained == "<REDACTED:github_pat>" and
    .tailscale == "<REDACTED:tailscale_key>" and .google == "<REDACTED:google_api_key>" and
    .api == "<REDACTED:api_key>" and .vault == "<REDACTED:vault_token>" and
    .slack == "<REDACTED:slack_token>" and .aws == "<REDACTED:aws_key>" and
    .webhook == "<REDACTED:webhook_url>" and .pem == "<REDACTED:private_key> after" and
    .url == "postgres://<REDACTED:credentials>@db.example.com:5432/db" and
    .bearer == "Bearer <REDACTED:bearer>" and
    .bearer_case == "bEaReR <REDACTED:bearer> public" and
    (.document | fromjson | .message == "<REDACTED:github_token>") and
    .public == "encoded public text ABC" and
    .public_urls == "ssh://git@github.com/project https://example.com:443/path" and
    .public_bearer_labels == "Bearer scheme; bEaReR policy; token_type=Bearer"
' >/dev/null; then
    pass "Encoded provider credentials are removed before JSON strings are re-encoded"
else
    fail "Encoded provider credentials are removed before JSON strings are re-encoded"
fi
assert_contains "Encoded redaction preserves public JSON string bytes" "$result" '"public":"encoded public text \u0041BC"'
assert_contains "Encoded redaction preserves large public JSON identifiers" "$result" '"eventId":9007199254740993'
assert_contains "Encoded redaction preserves nested public JSON identifiers" "$result" '\"eventId\":9007199254740993'

# ============================================================
# Tests: Generic secret patterns (KEY=value)
# ============================================================
echo ""
echo "=== Generic Secret Patterns ==="

result=$(redact_and_read "env_secrets.txt" "API_KEY=mysupersecretvalue123
SECRET_KEY=anotherlongsecrethere
ACCESS_TOKEN=verylongtokenvalue99
PASSWORD=hunter2isnotsafe
client_secret=abcdefghijklmnop")
assert_contains "API_KEY redacted" "$result" "<REDACTED:API_KEY>"
assert_contains "SECRET_KEY redacted" "$result" "<REDACTED:SECRET_KEY>"
assert_contains "ACCESS_TOKEN redacted" "$result" "<REDACTED:ACCESS_TOKEN>"
assert_contains "PASSWORD redacted" "$result" "<REDACTED:password>"

result=$(redact_and_read "spaced_env_secrets.txt" "API_KEY = mysupersecretvalue123
DB_PASSWORD = hunter2
VERCEL_TOKEN : vercel-token-value-12345")
assert_contains "Spaced API_KEY redacted" "$result" "API_KEY = <REDACTED:API_KEY>"
assert_contains "Spaced password redacted" "$result" "DB_PASSWORD = <REDACTED:password>"
assert_contains "Spaced colon token redacted" "$result" "VERCEL_TOKEN : <REDACTED:generic_secret>"
assert_not_contains "Spaced secret values removed" "$result" "mysupersecretvalue123"
assert_not_contains "Spaced password value removed" "$result" "hunter2"
assert_not_contains "Spaced token value removed" "$result" "vercel-token-value-12345"

result=$(redact_and_read "prefixed_env_secrets.txt" "GEMINI_API_KEY=AIzaSyExampleValue12345
VERCEL_TOKEN=vercel-token-value-12345
AWS_SECRET_ACCESS_KEY=awssecretaccessvalue123
DB_PASSWORD=hunter2
my-service-token=plain-secret-token-123")
assert_contains "Prefixed API key redacted" "$result" "GEMINI_API_KEY=<REDACTED:API_KEY>"
assert_contains "Prefixed token redacted" "$result" "VERCEL_TOKEN=<REDACTED:generic_secret>"
assert_contains "Prefixed access key redacted" "$result" "AWS_SECRET_ACCESS_KEY=<REDACTED:generic_secret>"
assert_contains "Prefixed password redacted" "$result" "DB_PASSWORD=<REDACTED:password>"
assert_contains "Hyphenated token key redacted" "$result" "my-service-token=<REDACTED:generic_secret>"
assert_not_contains "Prefixed secret values removed" "$result" "AIzaSyExampleValue12345"

result=$(redact_and_read "prefixed_json_secrets.txt" '{"gemini_api_key":"AIzaSyExampleValue12345","db_password":"hunter2"}')
assert_contains "Prefixed JSON API key redacted" "$result" '"gemini_api_key": "<REDACTED:generic_secret>"'
assert_contains "Prefixed JSON password redacted" "$result" '"db_password": "<REDACTED:password>"'

result=$(redact_and_read "tabbed_json_secrets.txt" $'{"api_key"\t:\t"mysupersecretvalue123","db_password"\t:\t"hunter2"}')
assert_contains "Tabbed JSON API key redacted" "$result" '"api_key": "<REDACTED:api_key>"'
assert_contains "Tabbed JSON password redacted" "$result" '"db_password": "<REDACTED:password>"'
assert_not_contains "Tabbed JSON secret values removed" "$result" "mysupersecretvalue123"
assert_not_contains "Tabbed JSON password value removed" "$result" "hunter2"

result=$(redact_and_read "camel_secret_keys.txt" "vercelToken=vercel-token-value-12345
dbPassword=hunter2
tokenCount=123456789")
assert_contains "CamelCase token redacted" "$result" "vercelToken=<REDACTED:generic_secret>"
assert_contains "CamelCase password redacted" "$result" "dbPassword=<REDACTED:password>"
assert_contains "CamelCase metric preserved" "$result" "tokenCount=123456789"

result=$(redact_and_read "camel_json_secrets.txt" '{"geminiApiKey":"AIzaSyExampleValue12345","dbPassword":"hunter2","tokenCount":"123456789"}')
assert_contains "CamelCase JSON API key redacted" "$result" '"geminiApiKey": "<REDACTED:generic_secret>"'
assert_contains "CamelCase JSON password redacted" "$result" '"dbPassword": "<REDACTED:password>"'
assert_contains "CamelCase JSON metric preserved" "$result" '"tokenCount":"123456789"'

result=$(redact_and_read "credential_alias_json.txt" '{"apiKey":"fixture-alias-key-value-2026","MYSQL_PWD":"fixture mysql password phrase","PWD":"/public/workspace","apiKeyCount":"123456789"}')
assert_contains "Top-level apiKey alias redacted in JSON" "$result" '"apiKey": "<REDACTED:apiKey>"'
assert_contains "MYSQL_PWD alias redacted in JSON" "$result" '"MYSQL_PWD": "<REDACTED:password>"'
assert_not_contains "JSON apiKey alias value absent" "$result" "fixture-alias-key-value-2026"
assert_not_contains "JSON MYSQL_PWD alias value absent" "$result" "fixture mysql password phrase"
assert_contains "Public PWD survives alias redaction" "$result" '"PWD":"/public/workspace"'
assert_contains "API key counter survives alias redaction" "$result" '"apiKeyCount":"123456789"'
if printf '%s' "$result" | jq -e '.apiKey == "<REDACTED:apiKey>" and .MYSQL_PWD == "<REDACTED:password>"' >/dev/null; then
    pass "Alias redaction keeps JSON valid"
else
    fail "Alias redaction keeps JSON valid" "Expected redacted fields in valid JSON"
fi

result=$(redact_and_read "credential_alias_shell.txt" "apiKey=fixture-unquoted-key-value-2026
MYSQL_PWD=fixture-unquoted-password-2026
apiKey = \"fixture double quoted key value\"
MYSQL_PWD = 'fixture single quoted password phrase'
apiKey = 'fixture single quoted key value'
MYSQL_PWD = \"fixture double quoted password phrase\"
PWD=/public/workspace
apiKeyCount=123456789")
alias_case_index=0
for secret in "fixture-unquoted-key-value-2026" "fixture-unquoted-password-2026" \
    "fixture double quoted key value" "fixture single quoted password phrase" \
    "fixture single quoted key value" "fixture double quoted password phrase"; do
    alias_case_index=$((alias_case_index + 1))
    assert_not_contains "Shell credential alias value absent (case $alias_case_index)" "$result" "$secret"
done
assert_contains "Quoted key alias masked in full" "$result" 'apiKey = "<REDACTED:apiKey>"'
assert_contains "Quoted password alias masked in full" "$result" "MYSQL_PWD = '<REDACTED:password>'"
assert_contains "Shell public PWD preserved" "$result" "PWD=/public/workspace"
assert_contains "Shell API key counter preserved" "$result" "apiKeyCount=123456789"

result=$(redact_and_read "camel_key_family.json" '{"secretKey":"fixture-secret-key-value-2026","accessKey":"fixture-access-key-value-2026","privateKey":"fixture-private-key-value-2026","privateKeyCount":"123456789"}')
for key in secretKey accessKey privateKey; do
    assert_contains "Camel key family JSON marker: $key" "$result" "\"$key\": \"<REDACTED:$key>\""
    assert_not_contains "Camel key family JSON value absent: $key" "$result" "fixture-${key%Key}-key-value-2026"
done
assert_contains "Private key counter preserved" "$result" '"privateKeyCount":"123456789"'
result=$(redact_and_read "camel_key_family.env" "secretKey='fixture secret key phrase'
accessKey=fixture-access-key-value-2026
privateKey=\"fixture private key phrase\"")
assert_contains "Camel key family single quoted value masked" "$result" "secretKey='<REDACTED:secretKey>'"
assert_contains "Camel key family unquoted value masked" "$result" "accessKey=<REDACTED:accessKey>"
assert_contains "Camel key family double quoted value masked" "$result" 'privateKey="<REDACTED:privateKey>"'

result=$(redact_and_read "quoted_env_secrets.txt" "PASSWORD='correct horse battery staple'
VERCEL_TOKEN = \"quoted token value 12345\"
client_secret = 'quoted client secret value'")
assert_contains "Single-quoted password with spaces redacted" "$result" "PASSWORD='<REDACTED:password>'"
assert_contains "Double-quoted token with spaces redacted" "$result" "VERCEL_TOKEN = \"<REDACTED:generic_secret>\""
assert_contains "Single-quoted client secret with spaces redacted" "$result" "client_secret = '<REDACTED:client_secret>'"
assert_not_contains "Quoted password value removed" "$result" "correct horse battery staple"
assert_not_contains "Quoted token value removed" "$result" "quoted token value 12345"
assert_not_contains "Quoted client secret value removed" "$result" "quoted client secret value"

result=$(redact_and_read "generated_password_log.txt" "WARN: Generated password for 'ubuntu': abcdefghijklmnopqrstuvwxyz123456")
assert_contains "Generated ACFS password redacted" "$result" "Generated password for 'ubuntu': <REDACTED:password>"
assert_not_contains "Generated ACFS password value removed" "$result" "abcdefghijklmnopqrstuvwxyz123456"

result=$(redact_and_read "mail_thread_snippet.json" '{"thread_snippet":"user pasted ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn in a private thread","body_md":"Please inspect /home/alice/private/repo and use token ABCDEFGHIJKLMNOPQRSTUVWXYZ"}')
assert_contains "Agent Mail thread snippet redacted" "$result" '"thread_snippet": "<REDACTED:message_snippet>"'
assert_contains "Agent Mail body redacted" "$result" '"body_md": "<REDACTED:message_snippet>"'
assert_not_contains "Agent Mail private thread text removed" "$result" "private thread"
assert_not_contains "Agent Mail body path removed" "$result" "/home/alice/private"

result=$(redact_and_read "command_diagnostics.json" '{"command":"cd /home/alice/private/repo && OPENAI_API_KEY=sk-abcdefghijklmnopqrstuvwxyz1234567890 cargo test","cwd":"/home/alice/private/repo"}')
assert_contains "Command-line API key redacted" "$result" "<REDACTED:api_key>"
assert_contains "Command-line home path redacted" "$result" "<REDACTED:path>"
assert_not_contains "Command-line API key value removed" "$result" "sk-abcdefghijklmnopqrstuvwxyz1234567890"
assert_not_contains "Command-line private path removed" "$result" "/home/alice/private"

result=$(redact_and_read "openssh_private_key_log.txt" $'before\n-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAA\n-----END OPENSSH PRIVATE KEY-----\nafter')
assert_contains "OpenSSH private key block redacted" "$result" "<REDACTED:private_key>"
assert_not_contains "OpenSSH private key header removed" "$result" "BEGIN OPENSSH PRIVATE KEY"
assert_not_contains "OpenSSH private key payload removed" "$result" "b3BlbnNzaC1rZXktdjE"
assert_contains "Text after private key preserved" "$result" "after"

result=$(redact_and_read "pgp_private_key_log.txt" $'-----BEGIN PGP PRIVATE KEY BLOCK-----\nprivate-payload-line\n-----END PGP PRIVATE KEY BLOCK-----')
assert_contains "PGP private key block redacted" "$result" "<REDACTED:private_key>"
assert_not_contains "PGP private key payload removed" "$result" "private-payload-line"

result=$(redact_and_read "truncated_private_key_log.txt" $'before\n-----BEGIN RSA PRIVATE KEY-----\ntruncated-private-payload')
assert_contains "Truncated private key block redacted" "$result" "<REDACTED:private_key>"
assert_not_contains "Truncated private key header removed" "$result" "BEGIN RSA PRIVATE KEY"
assert_not_contains "Truncated private key payload removed" "$result" "truncated-private-payload"

# ============================================================
# Tests: Opaque credentials in command options and argv diagnostics
# ============================================================
echo ""
echo "=== Command Option Credentials ==="

cli_credentials=$(cat <<'TEXT'
tool login --token fixtureCliSecretToken --region public
tool configure --api-key fixtureCliSecretApiKey --format json
tool configure --client-secret=fixtureCliSecretClient --name public
tool configure --provider.api-key fixtureCliSecretQualified --mode safe
tool configure --tenant-access-token fixtureCliSecretAccess --count 42
tool configure --serviceApiKey fixtureCliSecretCamel --public-metric 17
mysql --password "fixtureCliSecretFirst \"fixtureCliSecretMiddle\" fixtureCliSecretTail" --database public
tool login --token 'fixtureCliSecretSingle words' --region public
tool login --token fixtureCliSecretEscaped\ space --output json
tool login --token 'fixtureCliSecretPartOne'"fixtureCliSecretPartTwo"fixtureCliSecretPartThree --name public
tool login --token=-fixtureCliSecretDash --region public
tool login '--token=fixtureCliSecretWrapped' --region public
tool login "--token=fixtureCliSecretWrappedDouble" --region public
tool login '--api-key' fixtureCliSecretQuotedFlag --region public
tool login "--password" "fixtureCliSecretQuotedPassword" --region public
tool login --token fixtureCliSecretLine\
fixtureCliSecretContinuation --region public
TEXT
)
result=$(redact_and_read "cli_credentials.log" "$cli_credentials")
assert_not_contains "Complete opaque option values and escaped tails are removed" "$result" "fixtureCliSecret"
assert_contains "Long token option receives a marker" "$result" "--token <REDACTED:token>"
assert_contains "Long password option receives a marker" "$result" '--password "<REDACTED:password>"'
assert_contains "Hyphenated API key option receives a marker" "$result" "--api-key <REDACTED:generic_secret>"
assert_contains "Qualified credential option name survives" "$result" "--provider.api-key <REDACTED:generic_secret>"
assert_contains "Public option after a credential survives" "$result" "--region public"
assert_contains "Public database after a quoted password survives" "$result" "--database public"
assert_contains "Public count after a credential survives" "$result" "--count 42"
assert_contains "Public output after escaped space survives" "$result" "--output json"

safe_cli=$(cat <<'TEXT'
tool --token-count 9007199254740993 --api-key-count 7 --password-file public.txt
tool --secret-policy public --tokenizer public --clientSecretPolicy public
tool --token --help --api-key --version
tool --token=
printf 'public following command\n'
tool --password '' --token "" --api-key= --output public
TEXT
)
result=$(redact_and_read "cli_public.log" "$safe_cli")
assert_equals "Public flags, empty credential values and following commands remain exact" "$result" "$safe_cli"

result=$(redact_and_read "cli_commands.json" '{"command":"tool --token fixtureCliSecretJson --region public","nested":"{\"command\":\"tool --api-key fixtureCliSecretNested --format json\"}","public":9007199254740993}')
assert_not_contains "Encoded JSON command strings redact opaque option values" "$result" "fixtureCliSecret"
assert_contains "Encoded JSON command keeps following public option" "$result" "--format json"
assert_contains "Command diagnostics keep large integer bytes" "$result" "9007199254740993"
if jq -e '.command | contains("--region public")' <<< "$result" >/dev/null \
    && jq -er '.nested | fromjson | .command' <<< "$result" >/dev/null; then
    pass "Redacted nested command JSON remains parseable"
else
    fail "Redacted nested command JSON remains parseable"
fi

argv_credentials='{"argv":["cli","--token","fixtureCliSecretArgv","--api-key","fixtureCliSecretArgvKey","--password","fixtureCliSecretArgvPassword","--count",9007199254740993],"nested":[["cli","--client-secret","fixtureCliSecretNestedArgv"]],"encoded":"[\"cli\",\"--token\",\"fixtureCliSecretEncodedArgv\"]","public":["--token-count","9007199254740993","--token","","--password","--verbose",null,false,1e19]}'
result=$(redact_and_read "cli_argv.json" "$argv_credentials")
assert_not_contains "Separate argv credential entries are completely redacted" "$result" "fixtureCliSecret"
assert_contains "Argv diagnostics preserve public large integer bytes" "$result" '"--count",9007199254740993'
assert_contains "Non-credential argv entries remain byte-for-byte intact" "$result" '"public":["--token-count","9007199254740993","--token","","--password","--verbose",null,false,1e19]'
if jq -e '.argv[2] == "<REDACTED:token>" and .argv[6] == "<REDACTED:password>" and
    (.nested[0][2] | startswith("<REDACTED:")) and
    ((.encoded | fromjson)[2] == "<REDACTED:token>")' <<< "$result" >/dev/null; then
    pass "Redacted argv arrays retain structure and use credential markers"
else
    fail "Redacted argv arrays retain structure and use credential markers"
fi

# ============================================================
# Tests: Safe values NOT redacted (false positive prevention)
# ============================================================
echo ""
echo "=== False Positive Prevention ==="

result=$(redact_and_read "safe.txt" 'git_sha=a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2
version=1.23.456
PATH=/usr/local/bin:/usr/bin
TERM=xterm-256color
status=ok
name=ubuntu
HOME=/home/ubuntu
token_count=123456789
secret_rotation_count=987654321')
assert_not_contains "Git SHA not redacted" "$result" "<REDACTED"
assert_contains "Git SHA preserved" "$result" "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2"
assert_contains "Version preserved" "$result" "1.23.456"
assert_contains "PATH preserved" "$result" "/usr/local/bin"
assert_contains "HOME preserved" "$result" "/home/ubuntu"
assert_contains "Metric token_count preserved" "$result" "token_count=123456789"

# Short passwords (< 4 chars) should not be redacted
result=$(redact_and_read "short_pw.txt" "PASSWORD=abc")
assert_not_contains "Short password not redacted" "$result" "<REDACTED"

# ============================================================
# Tests: Binary file handling
# ============================================================
echo ""
echo "=== Binary File Handling ==="

# Create a file with null bytes (binary). Bundle-local binary copies fail closed:
# keep the file path for manifest inventory, but replace opaque bytes with a marker.
printf 'sk-secretkey1234567890abcdef\x00binary' > "$TEST_DIR/binary.bin"
REDACTION_COUNT=0
redact_file "$TEST_DIR/binary.bin"
binary_result=$(cat "$TEST_DIR/binary.bin")
assert_equals "Binary file replaced with marker" "$binary_result" "<REDACTED:binary_file>"
assert_redaction_count "Binary file replacement counted" 1

# ============================================================
# Tests: Redaction count tracking
# ============================================================
echo ""
echo "=== Redaction Counting ==="

REDACTION_COUNT=0
printf 'key1=sk-abcdefghijklmnopqrstuvwxyz1234567890\nkey2=ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn\n' > "$TEST_DIR/multi.txt"
redact_file "$TEST_DIR/multi.txt"
assert_redaction_count "Multiple secrets in one file = 1 file redacted" 1

# ============================================================
# Tests: redact_bundle walks directory
# ============================================================
echo ""
echo "=== Bundle Redaction ==="

REDACT=true
REDACTION_COUNT=0
mkdir -p "$TEST_DIR/bundle/logs"
printf 'token=sk-abcdefghijklmnopqrstuvwxyz1234567890\n' > "$TEST_DIR/bundle/state.json"
printf '%s\n' "{\"message\":\"Generated password for 'ubuntu': abcdefghijklmnopqrstuvwxyz123456\"}" > "$TEST_DIR/bundle/events.jsonl"
printf 'log: ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn\n' > "$TEST_DIR/bundle/logs/install.log"
printf '%s\n' "-----BEGIN PRIVATE KEY-----" "QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo=" "-----END PRIVATE KEY-----" > "$TEST_DIR/bundle/logs/private-key.log"
printf 'safe content no secrets here\n' > "$TEST_DIR/bundle/clean.txt"
redact_bundle "$TEST_DIR/bundle"

state_content=$(cat "$TEST_DIR/bundle/state.json")
jsonl_content=$(cat "$TEST_DIR/bundle/events.jsonl")
log_content=$(cat "$TEST_DIR/bundle/logs/install.log")
private_key_content=$(cat "$TEST_DIR/bundle/logs/private-key.log")
assert_contains "Bundle: state.json redacted" "$state_content" "<REDACTED:api_key>"
assert_contains "Bundle: events.jsonl redacted" "$jsonl_content" "<REDACTED:password>"
assert_not_contains "Bundle: events.jsonl password removed" "$jsonl_content" "abcdefghijklmnopqrstuvwxyz123456"
assert_contains "Bundle: install.log redacted" "$log_content" "<REDACTED:github_token>"
assert_contains "Bundle: private key redacted" "$private_key_content" "<REDACTED:private_key>"
assert_not_contains "Bundle: private key payload removed" "$private_key_content" "QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo="
if [[ "$REDACTION_COUNT" -ge 4 ]]; then
    pass "Bundle: redaction count >= 4"
else
    fail "Bundle: redaction count >= 4" "Got $REDACTION_COUNT"
fi

# Exercise the actual collection -> redaction -> archive writer path. Source
# fixtures stay untouched; inspect the gzip payload, not only a helper result.
http_archive_root="$TEST_DIR/http-archive"
mkdir -p "$http_archive_root/source" "$http_archive_root/diagnostics"
printf '%s\n' "$http_header_json" > "$http_archive_root/source/state.json"
printf '%s\n' "$http_header_text" > "$http_archive_root/source/install-http.log"
printf '%s\n' "$cookie_header_json" > "$http_archive_root/source/cookies.json"
printf '%s\n' "$cookie_header_text" > "$http_archive_root/source/install-cookies.log"
printf '%s\n' "$encoded_provider_json" > "$http_archive_root/source/encoded.json"
printf '%s\n' "$cli_credentials" > "$http_archive_root/source/install-cli.log"
printf '%s\n' "$argv_credentials" > "$http_archive_root/source/argv.json"
BUNDLE_FILES=()
collect_file "$http_archive_root/source/state.json" "$http_archive_root/diagnostics" "state.json"
collect_file "$http_archive_root/source/install-http.log" "$http_archive_root/diagnostics" "logs/install-http.log"
collect_file "$http_archive_root/source/cookies.json" "$http_archive_root/diagnostics" "cookies.json"
collect_file "$http_archive_root/source/install-cookies.log" "$http_archive_root/diagnostics" "logs/install-cookies.log"
collect_file "$http_archive_root/source/encoded.json" "$http_archive_root/diagnostics" "encoded.json"
collect_file "$http_archive_root/source/install-cli.log" "$http_archive_root/diagnostics" "logs/install-cli.log"
collect_file "$http_archive_root/source/argv.json" "$http_archive_root/diagnostics" "argv.json"
redact_bundle "$http_archive_root/diagnostics"
if support_verify_identity_redaction "$http_archive_root/diagnostics" &&
    (cd "$http_archive_root" && support_write_archive "./diagnostics.tar.gz" "diagnostics"); then
    archive_json=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/state.json")
    archive_log=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/logs/install-http.log")
    archive_cookies=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/cookies.json")
    archive_cookie_log=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/logs/install-cookies.log")
    archive_encoded=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/encoded.json")
    archive_cli=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/logs/install-cli.log")
    archive_argv=$(tar -xOzf "$http_archive_root/diagnostics.tar.gz" "diagnostics/argv.json")
    assert_not_contains "Archive: JSON HTTP credentials absent" "$archive_json" "fixtureHeader"
    assert_not_contains "Archive: JSON opaque tokens absent" "$archive_json" "fixtureToken"
    assert_not_contains "Archive: log HTTP credentials absent" "$archive_log" "fixtureHeader"
    assert_not_contains "Archive: log opaque tokens absent" "$archive_log" "fixtureToken"
    assert_contains "Archive: public identifiers preserved" "$archive_json" '"eventId":9007199254740993'
    assert_contains "Archive: public request URL preserved" "$archive_log" "https://example.com/digest"
    assert_not_contains "Archive: JSON session cookies absent" "$archive_cookies" "fixtureCookie"
    assert_not_contains "Archive: log session cookies absent" "$archive_cookie_log" "fixtureCookie"
    assert_not_contains "Archive: encoded credential payloads absent" "$archive_encoded" "fixtureEncoded"
    if jq -e '.github == "<REDACTED:github_token>" and (.document | fromjson | .message == "<REDACTED:github_token>")' <<< "$archive_encoded" >/dev/null; then
        pass "Archive: encoded provider tokens absent after JSON decoding"
    else
        fail "Archive: encoded provider tokens absent after JSON decoding"
    fi
    assert_contains "Archive: encoded public identifiers preserved" "$archive_encoded" '"eventId":9007199254740993'
    assert_not_contains "Archive: command-line credential values absent" "$archive_cli" "fixtureCliSecret"
    assert_not_contains "Archive: argv credential values absent" "$archive_argv" "fixtureCliSecret"
    assert_contains "Archive: public command arguments preserved" "$archive_cli" "--database public"
    assert_contains "Archive: public argv integers preserved" "$archive_argv" '"--count",9007199254740993'
    assert_equals "Archive collection preserves original JSON" "$(cat "$http_archive_root/source/state.json")" "$http_header_json"
    assert_equals "Archive collection preserves original log" "$(cat "$http_archive_root/source/install-http.log")" "$http_header_text"
    assert_equals "Archive collection preserves original cookie JSON" "$(cat "$http_archive_root/source/cookies.json")" "$cookie_header_json"
    assert_equals "Archive collection preserves original cookie log" "$(cat "$http_archive_root/source/install-cookies.log")" "$cookie_header_text"
    assert_equals "Archive collection preserves original encoded JSON" "$(cat "$http_archive_root/source/encoded.json")" "$encoded_provider_json"
    assert_equals "Archive collection preserves original command log" "$(cat "$http_archive_root/source/install-cli.log")" "$cli_credentials"
    assert_equals "Archive collection preserves original argv JSON" "$(cat "$http_archive_root/source/argv.json")" "$argv_credentials"
else
    fail "HTTP credential fixture creates a verified support archive"
fi

# ============================================================
# Tests: --no-redact flag
# ============================================================
echo ""
echo "=== --no-redact Flag ==="

REDACT=false
REDACTION_COUNT=0
printf 'key=sk-abcdefghijklmnopqrstuvwxyz1234567890\n' > "$TEST_DIR/no_redact.json"
mkdir -p "$TEST_DIR/noredact_bundle"
cp "$TEST_DIR/no_redact.json" "$TEST_DIR/noredact_bundle/"
redact_bundle "$TEST_DIR/noredact_bundle"
nr_content=$(cat "$TEST_DIR/noredact_bundle/no_redact.json")
assert_contains "no-redact: secret preserved" "$nr_content" "sk-abcdefghijklmnopqrstuvwxyz1234567890"
assert_redaction_count "no-redact: count stays 0" 0

# ============================================================
# Summary
# ============================================================
echo ""
echo "========================================"
printf "Results: %d/%d passed" "$TESTS_PASSED" "$TESTS_RUN"
if [[ "$TESTS_FAILED" -gt 0 ]]; then
    printf ", ${RED}%d FAILED${NC}" "$TESTS_FAILED"
fi
echo ""
echo "========================================"

if [[ "$TESTS_FAILED" -gt 0 ]]; then
    exit 1
fi
exit 0
