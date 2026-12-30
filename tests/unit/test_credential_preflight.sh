#!/usr/bin/env bash
# ============================================================
# Unit tests for ACFS credential/environment preflight
# ============================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CREDENTIAL_PREFLIGHT_SH="$REPO_ROOT/scripts/lib/credential_preflight.sh"

TESTS_PASSED=0
TESTS_FAILED=0
ARTIFACT_DIR="${ACFS_CREDENTIAL_PREFLIGHT_TEST_ARTIFACTS_DIR:-${TMPDIR:-/tmp}/acfs-credential-preflight-test-artifacts-$(date +%Y%m%d-%H%M%S)-$$}"

mkdir -p "$ARTIFACT_DIR"

pass() {
    TESTS_PASSED=$((TESTS_PASSED + 1))
    echo "PASS: $1"
}

fail() {
    TESTS_FAILED=$((TESTS_FAILED + 1))
    echo "FAIL: $1"
    if [[ -n "${2:-}" ]]; then
        echo "  Reason: $2"
    fi
}

write_fixture() {
    local path="$1"
    local body="$2"

    mkdir -p "$(dirname "$path")"
    printf '%s\n' "$body" > "$path"
}

assert_category_present() {
    local json_file="$1"
    local category="$2"

    jq -e --arg category "$category" '.findings[] | select(.category == $category)' "$json_file" >/dev/null
}

assert_no_raw_secret() {
    local json_file="$1"
    local secret="$2"

    ! grep -Fq "$secret" "$json_file"
}

assert_file_no_raw_secret() {
    local file_path="$1"
    local secret="$2"

    ! grep -Fq "$secret" "$file_path"
}

test_detects_common_fake_secret_shapes_without_printing_values() {
    local fixture="$ARTIFACT_DIR/common/.zshrc"
    local output="$ARTIFACT_DIR/common.json"

    write_fixture "$fixture" 'OPENAI_API_KEY=sk-abcdefghijklmnopqrstuvwxyz1234567890
GITHUB_TOKEN=ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn
AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE
Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.examplepayload.signaturevalue
DATABASE_URL=postgres://acfs:supersecret@db.example.test/app
'

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "api_key" || return 1
    assert_category_present "$output" "github_token" || return 1
    assert_category_present "$output" "aws_key" || return 1
    assert_category_present "$output" "bearer_token" || return 1
    assert_category_present "$output" "credential_url" || return 1
    assert_no_raw_secret "$output" "sk-abcdefghijklmnopqrstuvwxyz1234567890" || return 1
    assert_no_raw_secret "$output" "supersecret" || return 1
    jq -e '.safety.raw_secret_values_printed == false and .safety.user_files_mutated == false' "$output" >/dev/null || return 1

    pass "detects_common_fake_secret_shapes_without_printing_values"
}

test_secret_matrix_detects_categories_without_value_leaks() {
    local fixture="$ARTIFACT_DIR/matrix/.env"
    local json_output="$ARTIFACT_DIR/matrix.json"
    local human_output="$ARTIFACT_DIR/matrix.human"
    local secret=""

    write_fixture "$fixture" 'OPENAI_API_KEY=sk-fakeacfscredentialmatrix000001
GITHUB_TOKEN=ghp_FAKEACFSCREDENTIALMATRIX0000000001
GITHUB_FINE=github_pat_FAKEACFSMATRIX_123456789012345678901234
VAULT_TOKEN=hvs.FAKEACFSCREDENTIALMATRIX001
SLACK_BOT_TOKEN=xoxb-fake-acfs-credential-matrix
Authorization: Bearer fakeacfscredentialmatrixbearer001
SESSION_JWT=eyJfakeacfsmatrix.eyJfakeacfsmatrix.fakeacfsmatrixsig
DATABASE_URL=postgres://acfs:fake-matrix-password@app.example.invalid/db
DB_PASSWORD=fake-matrix-password-002
'

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$json_output"; then
        return 1
    fi
    if bash "$CREDENTIAL_PREFLIGHT_SH" --file "$fixture" > "$human_output"; then
        return 1
    fi

    for category in api_key github_token github_pat vault_token slack_token bearer_token jwt credential_url password; do
        assert_category_present "$json_output" "$category" || return 1
        grep -Fq "$category" "$human_output" || return 1
    done

    for secret in \
        "sk-fakeacfscredentialmatrix000001" \
        "ghp_FAKEACFSCREDENTIALMATRIX0000000001" \
        "github_pat_FAKEACFSMATRIX_123456789012345678901234" \
        "hvs.FAKEACFSCREDENTIALMATRIX001" \
        "xoxb-fake-acfs-credential-matrix" \
        "fakeacfscredentialmatrixbearer001" \
        "eyJfakeacfsmatrix.eyJfakeacfsmatrix.fakeacfsmatrixsig" \
        "fake-matrix-password"
    do
        assert_file_no_raw_secret "$json_output" "$secret" || return 1
        assert_file_no_raw_secret "$human_output" "$secret" || return 1
    done

    jq -e '
      .status == "warn" and
      .summary.findings >= 9 and
      .safety.raw_secret_values_printed == false and
      .safety.raw_snippets_printed == false and
      .safety.user_files_mutated == false
    ' "$json_output" >/dev/null || return 1

    pass "secret_matrix_detects_categories_without_value_leaks"
}

test_detects_private_key_marker() {
    local fixture="$ARTIFACT_DIR/private-key/id_rsa.log"
    local output="$ARTIFACT_DIR/private-key.json"

    write_fixture "$fixture" 'before
-----BEGIN OPENSSH PRIVATE KEY-----
not-real-key-material
-----END OPENSSH PRIVATE KEY-----
after
'

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "private_key" || return 1
    assert_no_raw_secret "$output" "not-real-key-material" || return 1

    pass "detects_private_key_marker"
}

test_benign_examples_pass() {
    local fixture="$ARTIFACT_DIR/benign/.env"
    local output="$ARTIFACT_DIR/benign.json"
    local human_output="$ARTIFACT_DIR/benign.human"

    write_fixture "$fixture" 'GITHUB_TOKEN=your-token-here
OPENAI_API_KEY=<REDACTED:api_key>
git_sha=a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2
version=1.2.3
PASSWORD=abc
'

    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output" || return 1
    jq -e '.status == "pass" and .summary.findings == 0 and .summary.files_scanned == 1' "$output" >/dev/null || return 1
    bash "$CREDENTIAL_PREFLIGHT_SH" --file "$fixture" > "$human_output" || return 1
    grep -Fq "PASS: credential preflight" "$human_output" || return 1

    pass "benign_examples_pass"
}

test_uses_system_path_not_shadowed_tools() {
    local test_dir="$ARTIFACT_DIR/path-shadow"
    local fake_bin="$test_dir/bin"
    local fixture="$test_dir/.env"
    local output="$test_dir/output.json"
    local marker="$test_dir/shadowed-tool-ran"
    local binary_name=""

    mkdir -p "$fake_bin"
    write_fixture "$fixture" 'GITHUB_TOKEN=your-token-here'
    for binary_name in date dirname jq; do
        cat > "$fake_bin/$binary_name" <<'EOF'
#!/usr/bin/env bash
printf 'shadowed tool should not run: %s\n' "$0" > "$CRED_PREFLIGHT_POISON_MARKER"
exit 99
EOF
        chmod +x "$fake_bin/$binary_name"
    done

    CRED_PREFLIGHT_POISON_MARKER="$marker" \
        PATH="$fake_bin:/usr/bin:/bin" \
        bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output" || return 1

    [[ ! -e "$marker" ]] || return 1
    jq -e '.status == "pass" and .summary.files_scanned == 1' "$output" >/dev/null || return 1

    pass "uses_system_path_not_shadowed_tools"
}

test_detects_hex_encoded_secret_values_under_secret_keys() {
    local fixture="$ARTIFACT_DIR/hex-secret/.env"
    local output="$ARTIFACT_DIR/hex-secret.json"
    local secret="0123456789abcdef0123456789abcdef"

    write_fixture "$fixture" "API_KEY=$secret"

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "generic_secret" || return 1
    assert_no_raw_secret "$output" "$secret" || return 1

    pass "detects_hex_encoded_secret_values_under_secret_keys"
}

test_json_secret_value_detection_ignores_unrelated_placeholder_words() {
    local fixture="$ARTIFACT_DIR/json-value/config.json"
    local output="$ARTIFACT_DIR/json-value.json"
    local secret="real-secret-value-12345"

    write_fixture "$fixture" "{\"api_key\":\"$secret\",\"note\":\"example fixture text\"}"

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "generic_secret" || return 1
    assert_no_raw_secret "$output" "$secret" || return 1

    pass "json_secret_value_detection_ignores_unrelated_placeholder_words"
}

test_detects_later_secret_pairs_on_same_line() {
    local fixture="$ARTIFACT_DIR/later-pairs/config.env"
    local output="$ARTIFACT_DIR/later-pairs.json"
    local json_secret="real-json-secret-12345"
    local shell_secret="real-shell-secret-12345"

    write_fixture "$fixture" "{\"note\":\"example fixture text\",\"api_key\":\"$json_secret\"}
export PATH=/usr/local/bin API_TOKEN=$shell_secret"

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    jq -e '.summary.findings >= 2' "$output" >/dev/null || return 1
    assert_category_present "$output" "generic_secret" || return 1
    assert_no_raw_secret "$output" "$json_secret" || return 1
    assert_no_raw_secret "$output" "$shell_secret" || return 1

    pass "detects_later_secret_pairs_on_same_line"
}

test_detects_secret_pair_after_specific_pattern_on_same_line() {
    local fixture="$ARTIFACT_DIR/specific-and-generic/config.env"
    local output="$ARTIFACT_DIR/specific-and-generic.json"
    local api_key="sk-fakeacfscredentialmatrix000001"
    local password="real-password-value-12345"

    write_fixture "$fixture" "OPENAI_API_KEY=$api_key DB_PASSWORD=$password"

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "api_key" || return 1
    assert_category_present "$output" "password" || return 1
    assert_no_raw_secret "$output" "$api_key" || return 1
    assert_no_raw_secret "$output" "$password" || return 1
    jq -e '.summary.findings == 2' "$output" >/dev/null || return 1

    pass "detects_secret_pair_after_specific_pattern_on_same_line"
}

test_shell_references_are_not_literal_secrets() {
    # The deployed acfs.manifest.yaml assigns passwd_entry="$(...)", which
    # flagged every install. A reference is what the remediation asks for.
    local fixture="$ARTIFACT_DIR/references/setup.sh"
    local output="$ARTIFACT_DIR/references.json"
    local literal_fixture="$ARTIFACT_DIR/references-literal/.env"
    local literal_output="$ARTIFACT_DIR/references-literal.json"
    local secret='$ecretValue@99'

    write_fixture "$fixture" 'passwd_entry="$(acfs_generated_getent_passwd_entry "$current_user")"
DB_PASSWORD=${DB_PASSWORD:-}
api_token=$API_TOKEN'

    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output" || return 1
    jq -e '.status == "pass" and .summary.findings == 0' "$output" >/dev/null || return 1

    # A literal that merely starts with "$" is still a literal.
    write_fixture "$literal_fixture" "ADMIN_PASSWORD=$secret"
    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$literal_fixture" > "$literal_output"; then
        return 1
    fi
    assert_category_present "$literal_output" "password" || return 1
    assert_no_raw_secret "$literal_output" "$secret" || return 1

    pass "shell_references_are_not_literal_secrets"
}

test_password_keys_keep_password_category_after_placeholder_checks() {
    local fixture="$ARTIFACT_DIR/password-category/.env"
    local output="$ARTIFACT_DIR/password-category.json"
    local secret="real-password-value-12345"

    write_fixture "$fixture" "DB_PASSWORD=$secret"

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "password" || return 1
    assert_no_raw_secret "$output" "$secret" || return 1

    pass "password_keys_keep_password_category_after_placeholder_checks"
}

test_numeric_secret_values_are_not_placeholders() {
    local fixture="$ARTIFACT_DIR/numeric-secrets/input.env"
    local json_fixture="$ARTIFACT_DIR/numeric-secrets/input.json"
    local output="$ARTIFACT_DIR/numeric-secrets.json"
    local fixture_path
    local secret=58391724
    write_fixture "$fixture" "DB_PASSWORD=$secret"
    write_fixture "$json_fixture" "{\"password\":\"$secret\"}"
    for fixture_path in "$fixture" "$json_fixture"; do
        cp "$fixture_path" "$fixture_path.before"
        if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture_path" > "$output"; then return 1; fi
        assert_category_present "$output" password || return 1
        assert_no_raw_secret "$output" "$secret" || return 1
        cmp -s "$fixture_path" "$fixture_path.before" || return 1
    done
    pass "numeric_secret_values_are_not_placeholders"
}

test_numeric_json_credentials_are_checked_with_counter_controls() {
    local fixture="$ARTIFACT_DIR/numeric-json/input.json"
    local output="$ARTIFACT_DIR/numeric-json.json"
    local human="$ARTIFACT_DIR/numeric-json.human"
    local secret=58391724
    write_fixture "$fixture" "{\"password\":$secret,\"api_token\":$secret,\"max_tokens\":16384,\"api_key_count\":70391}"
    cp "$fixture" "$fixture.before"
    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then return 1; fi
    assert_category_present "$output" password || return 1
    assert_category_present "$output" generic_secret || return 1
    jq -e '.status == "warn" and .summary.findings == 2' "$output" >/dev/null || return 1
    assert_no_raw_secret "$output" "$secret" || return 1
    if bash "$CREDENTIAL_PREFLIGHT_SH" --human --file "$fixture" > "$human"; then return 1; fi
    assert_file_no_raw_secret "$human" "$secret" || return 1
    cmp -s "$fixture" "$fixture.before" || return 1
    pass "numeric_json_credentials_are_checked_with_counter_controls"
}

test_embedded_placeholder_words_do_not_hide_literals() {
    local fixture="$ARTIFACT_DIR/embedded-markers/input.env"
    local json_fixture="$ARTIFACT_DIR/embedded-markers/input.json"
    local output="$ARTIFACT_DIR/embedded-markers.json"
    local human="$ARTIFACT_DIR/embedded-markers.human"
    local word secret fixture_path
    for word in example dummy redacted placeholder changeme test-token; do
        secret="fixture-${word}-private-value-2026"
        write_fixture "$fixture" "API_TOKEN=$secret"
        write_fixture "$json_fixture" "{\"api_key\":\"$secret\"}"
        for fixture_path in "$fixture" "$json_fixture"; do
            cp "$fixture_path" "$fixture_path.before"
            if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture_path" > "$output"; then return 1; fi
            assert_category_present "$output" generic_secret || return 1
            assert_no_raw_secret "$output" "$secret" || return 1
            if bash "$CREDENTIAL_PREFLIGHT_SH" --human --file "$fixture_path" > "$human"; then return 1; fi
            assert_file_no_raw_secret "$human" "$secret" || return 1
            cmp -s "$fixture_path" "$fixture_path.before" || return 1
        done
    done
    pass "embedded_placeholder_words_do_not_hide_literals"
}

test_literal_parameter_defaults_are_exposures_without_execution() {
    local fixture="$ARTIFACT_DIR/literal-defaults/input.sh"
    local output="$ARTIFACT_DIR/literal-defaults.json"
    local marker="$ARTIFACT_DIR/literal-defaults/must-not-execute"
    local secret=fixture-private-default-2026
    write_fixture "$fixture" "DB_PASSWORD=\${DB_PASSWORD:-$secret}
API_TOKEN=\${API_TOKEN:=$secret}
AUTH_SECRET=\${AUTH_SECRET:-\${BACKUP_SECRET:-$secret}}
touch '$marker'"
    cp "$fixture" "$fixture.before"
    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then return 1; fi
    assert_category_present "$output" password || return 1
    assert_category_present "$output" generic_secret || return 1
    assert_no_raw_secret "$output" "$secret" || return 1
    [[ ! -e "$marker" ]] || return 1
    cmp -s "$fixture" "$fixture.before" || return 1
    pass "literal_parameter_defaults_are_exposures_without_execution"
}

test_complete_markers_and_public_numeric_counters_pass() {
    local fixture="$ARTIFACT_DIR/marker-controls/input.env"
    local output="$ARTIFACT_DIR/marker-controls.json"
    write_fixture "$fixture" 'API_TOKEN=example
API_KEY=dummy
DB_PASSWORD=changeme
AUTH_TOKEN=test-token
AUTH_SECRET=your_github_token
OPENAI_API_KEY="<REDACTED:api_key>"
DB_PASSWORD=${DB_PASSWORD}
DB_PASSWORD=${DB_PASSWORD:-}
API_TOKEN=$API_TOKEN
AUTH_TOKEN=${AUTH_TOKEN:-$BACKUP_TOKEN}
AUTH_SECRET=${AUTH_SECRET:-${BACKUP_SECRET}}
DB_PASSWORD=${DB_PASSWORD:-changeme}
MAX_TOKENS=16384
token_count=42017
api_key_count=70391
password_length=18'
    cp "$fixture" "$fixture.before"
    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output" || return 1
    jq -e '.status == "pass" and .summary.findings == 0' "$output" >/dev/null || return 1
    cmp -s "$fixture" "$fixture.before" || return 1
    pass "complete_markers_and_public_numeric_counters_pass"
}

test_quoted_placeholder_word_prefixes_are_not_complete_markers() {
    local fixture="$ARTIFACT_DIR/quoted-marker-prefixes/input.env"
    local output="$ARTIFACT_DIR/quoted-marker-prefixes.json"
    local human="$ARTIFACT_DIR/quoted-marker-prefixes.human"
    local secret='example private-password-value-2026'
    write_fixture "$fixture" "DB_PASSWORD=\"$secret\"
API_TOKEN='dummy private-token-value-2026'"
    cp "$fixture" "$fixture.before"
    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then return 1; fi
    assert_category_present "$output" password || return 1
    assert_category_present "$output" generic_secret || return 1
    assert_no_raw_secret "$output" "$secret" || return 1
    assert_no_raw_secret "$output" 'private-token-value-2026' || return 1
    if bash "$CREDENTIAL_PREFLIGHT_SH" --human --file "$fixture" > "$human"; then return 1; fi
    assert_file_no_raw_secret "$human" 'private-password-value-2026' || return 1
    assert_file_no_raw_secret "$human" 'private-token-value-2026' || return 1
    cmp -s "$fixture" "$fixture.before" || return 1
    pass "quoted_placeholder_word_prefixes_are_not_complete_markers"
}

test_binary_and_unreadable_files_are_skipped() {
    local binary_file="$ARTIFACT_DIR/skipped/binary.bin"
    local unreadable_file="$ARTIFACT_DIR/skipped/unreadable.env"
    local output="$ARTIFACT_DIR/skipped.json"

    mkdir -p "$(dirname "$binary_file")"
    printf 'abc\0def\n' > "$binary_file"
    printf 'GITHUB_TOKEN=ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn\n' > "$unreadable_file"
    chmod 000 "$unreadable_file"

    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$binary_file" --file "$unreadable_file" > "$output" || return 1
    jq -e '
      .status == "pass" and
      .summary.findings == 0 and
      (.skipped_files[] | select(.reason == "binary")) and
      (.skipped_files[] | select(.reason == "unreadable"))
    ' "$output" >/dev/null || return 1
    assert_no_raw_secret "$output" "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn" || return 1

    # Longer than one line of od's output, and several of them: the check used
    # to miss most such files at random where od writes line by line.
    local index
    local -a long_binaries=()
    for index in {1..10}; do
        { printf '\0'; seq "$index" 600; } > "$ARTIFACT_DIR/skipped/long-$index.bin"
        long_binaries+=(--file "$ARTIFACT_DIR/skipped/long-$index.bin")
    done
    bash "$CREDENTIAL_PREFLIGHT_SH" --json "${long_binaries[@]}" > "$output" || return 1
    jq -e '.summary.files_scanned == 0 and ([.skipped_files[] | select(.reason == "binary")] | length) == 10' \
        "$output" >/dev/null || return 1

    pass "binary_and_unreadable_files_are_skipped"
}

test_excluded_paths_are_opted_out() {
    local fixture="$ARTIFACT_DIR/excluded/.env"
    local output="$ARTIFACT_DIR/excluded.json"

    write_fixture "$fixture" 'GITHUB_TOKEN=ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn'

    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" --exclude "$fixture" > "$output" || return 1
    jq -e '
      .status == "pass" and
      .summary.findings == 0 and
      (.skipped_files[] | select(.reason == "excluded_by_option"))
    ' "$output" >/dev/null || return 1
    assert_no_raw_secret "$output" "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn" || return 1

    pass "excluded_paths_are_opted_out"
}

test_default_scan_covers_shell_history_and_acfs_state() {
    local home_dir="$ARTIFACT_DIR/default-home"
    local acfs_home="$home_dir/.acfs"
    local output="$ARTIFACT_DIR/default.json"

    mkdir -p "$acfs_home"
    write_fixture "$home_dir/.zsh_history" 'export SLACK_BOT_TOKEN=xoxb-123456789012-abcdefghijkl'
    write_fixture "$acfs_home/state.json" '{"access_token":"realistic-token-value-12345"}'

    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --home "$home_dir" --acfs-home "$acfs_home" > "$output"; then
        return 1
    fi

    assert_category_present "$output" "slack_token" || return 1
    assert_category_present "$output" "generic_secret" || return 1
    jq -e '
      (.findings[] | select(.source == "shell_history")) and
      (.findings[] | select(.source == "acfs_state"))
    ' "$output" >/dev/null || return 1
    assert_no_raw_secret "$output" "realistic-token-value-12345" || return 1

    pass "default_scan_covers_shell_history_and_acfs_state"
}

test_credential_aliases_detected_without_values_or_mutation() {
    local fixture="$ARTIFACT_DIR/aliases/input.json"
    local shell_fixture="$ARTIFACT_DIR/aliases/input.env"
    local output="$ARTIFACT_DIR/aliases.json"
    local shell_output="$ARTIFACT_DIR/aliases-shell.json"
    local fixture_path output_path secret
    write_fixture "$fixture" '{"apiKey":"fixture-alias-key-value-2026","MYSQL_PWD":"fixture mysql password phrase","PWD":"/public/workspace","apiKeyCount":"123456789"}'
    write_fixture "$shell_fixture" 'apiKey="fixture-alias-key-value-2026"
MYSQL_PWD="fixture mysql password phrase"
PWD=/public/workspace
apiKeyCount=123456789'
    for fixture_path in "$fixture" "$shell_fixture"; do
        cp "$fixture_path" "$fixture_path.before"
        if [[ "$fixture_path" == "$fixture" ]]; then output_path="$output"; else output_path="$shell_output"; fi
        if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture_path" > "$output_path"; then
            return 1
        else
            [[ $? -eq 1 ]] || return 1
        fi
        assert_category_present "$output_path" "generic_secret" || return 1
        assert_category_present "$output_path" "password" || return 1
        jq -e '.status == "warn" and .summary.findings == 2 and .safety.raw_secret_values_printed == false' "$output_path" >/dev/null || return 1
        for secret in "fixture-alias-key-value-2026" "fixture mysql password phrase"; do
            assert_no_raw_secret "$output_path" "$secret" || return 1
        done
        cmp -s "$fixture_path" "$fixture_path.before" || return 1
    done
    pass "credential_aliases_detected_without_values_or_mutation"
}

test_camel_key_family_is_detected_without_value_leaks() {
    local fixture="$ARTIFACT_DIR/camel-family/input.json"
    local output="$ARTIFACT_DIR/camel-family.json"
    write_fixture "$fixture" '{"secretKey":"fixture-secret-key-value-2026","accessKey":"fixture-access-key-value-2026","privateKey":"fixture-private-key-value-2026","privateKeyCount":"123456789"}'
    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then return 1; fi
    jq -e '.status == "warn" and .summary.findings == 3' "$output" >/dev/null || return 1
    assert_no_raw_secret "$output" "fixture-secret-key-value-2026" || return 1
    assert_no_raw_secret "$output" "fixture-access-key-value-2026" || return 1
    assert_no_raw_secret "$output" "fixture-private-key-value-2026" || return 1
    pass "camel_key_family_is_detected_without_value_leaks"
}

test_public_pwd_and_api_key_counters_are_not_credentials() {
    local fixture="$ARTIFACT_DIR/public-aliases/input.json"
    local output="$ARTIFACT_DIR/public-aliases.json"
    write_fixture "$fixture" '{"PWD":"/public/workspace","apiKeyCount":"123456789","publicKeyFingerprint":"abcdef0123456789"}'
    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output" || return 1
    jq -e '.status == "pass" and .summary.findings == 0' "$output" >/dev/null || return 1
    pass "public_pwd_and_api_key_counters_are_not_credentials"
}

test_bare_service_patterns_are_detected_without_values_or_mutation() {
    local fixture="$ARTIFACT_DIR/service-shapes/input.log"
    local output="$ARTIFACT_DIR/service-shapes.json"
    local secret
    write_fixture "$fixture" 'Observed tskey-auth-fixture1234567890
Observed tskey-api-fixture0987654321
GOOGLE_API_KEY=AIza0123456789abcdefghijklmnopqrstuvwxy
Observed https://hooks.slack.com/services/T12345678/B12345678/fixtureSlackWebhook123456
WEBHOOK_TOKEN=https://hooks.slack-gov.com/services/T12345678/B12345678/fixtureGovWebhook123456
Observed https://discord.com/api/webhooks/123456789012345678/fixtureDiscordWebhook123456?wait=true
{"message":"https:\/\/hooks.slack.com\/services\/T12345678\/B12345678\/fixtureEscapedWebhook123456"}
Observed HTTPS://HOOKS.SLACK.COM/services/T12345678/B12345678/fixtureUpperWebhook123456
Observed https://canary.discord.com/api/v10/webhooks/123456789012345678/fixtureVersionedWebhook123456'
    cp "$fixture" "$fixture.before"
    if bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output"; then
        return 1
    else
        [[ $? -eq 1 ]] || return 1
    fi
    jq -e '.status == "warn" and .summary.findings == 9 and
      ([.findings[] | select(.category == "tailscale_key")] | length) == 2 and
      ([.findings[] | select(.category == "google_api_key")] | length) == 1 and
      ([.findings[] | select(.category == "webhook_url")] | length) == 6 and
      .safety.raw_secret_values_printed == false and .safety.user_files_mutated == false' "$output" >/dev/null || return 1
    for secret in tskey-auth-fixture1234567890 tskey-api-fixture0987654321 \
        AIza0123456789abcdefghijklmnopqrstuvwxy fixtureSlackWebhook123456 \
        fixtureGovWebhook123456 fixtureDiscordWebhook123456 \
        fixtureEscapedWebhook123456 fixtureUpperWebhook123456 fixtureVersionedWebhook123456; do
        assert_no_raw_secret "$output" "$secret" || return 1
    done
    cmp -s "$fixture" "$fixture.before" || return 1
    pass "bare_service_patterns_are_detected_without_values_or_mutation"
}

test_public_service_urls_and_short_labels_pass() {
    local fixture="$ARTIFACT_DIR/public-service/input.log"
    local output="$ARTIFACT_DIR/public-service.json"
    write_fixture "$fixture" 'https://hooks.slack.com/services/
https://discord.com/api/webhooks/123456789012345678
https://example.com/api/webhooks/123456789012345678/publicEndpoint123456
https://hooks.slack.com.evil.test/services/T12345678/B12345678/publicEndpoint123456
tskey-short AIza-short'
    bash "$CREDENTIAL_PREFLIGHT_SH" --json --file "$fixture" > "$output" || return 1
    jq -e '.status == "pass" and .summary.findings == 0' "$output" >/dev/null || return 1
    pass "public_service_urls_and_short_labels_pass"
}

test_report_larger_than_one_command_argument() {
    local output="$ARTIFACT_DIR/large.json"

    # Linux allows 128 KiB per argument and macOS 1 MiB for all of them.
    bash -c '
        source "$1"
        finding="$(jq -nc --arg file "$(printf "f%.0s" {1..400})" "{file: \$file, line: 1, category: \"api_key\"}")"
        for (( i = 0; i < 3000; i++ )); do CRED_PREFLIGHT_FINDINGS+=("$finding"); done
        CRED_PREFLIGHT_SKIPPED=("{\"file\":\"a.bin\",\"source\":\"file\",\"reason\":\"binary\"}")
        credential_preflight_render_json
    ' _ "$CREDENTIAL_PREFLIGHT_SH" > "$output" || return 1
    jq -e '
        .status == "warn" and .summary.findings == 3000 and (.findings | length) == 3000 and
        .summary.categories == [{category: "api_key", count: 3000}] and
        .summary.skipped == 1 and .skipped_files[0].reason == "binary"
    ' "$output" >/dev/null || return 1

    pass "report_larger_than_one_command_argument"
}

run_test() {
    local name="$1"

    if "$name"; then
        return 0
    fi

    fail "$name" "see $ARTIFACT_DIR for fixtures and outputs"
}

main() {
    run_test test_detects_common_fake_secret_shapes_without_printing_values
    run_test test_secret_matrix_detects_categories_without_value_leaks
    run_test test_detects_private_key_marker
    run_test test_benign_examples_pass
    run_test test_uses_system_path_not_shadowed_tools
    run_test test_detects_hex_encoded_secret_values_under_secret_keys
    run_test test_json_secret_value_detection_ignores_unrelated_placeholder_words
    run_test test_detects_later_secret_pairs_on_same_line
    run_test test_detects_secret_pair_after_specific_pattern_on_same_line
    run_test test_password_keys_keep_password_category_after_placeholder_checks
    run_test test_shell_references_are_not_literal_secrets
    run_test test_numeric_secret_values_are_not_placeholders
    run_test test_numeric_json_credentials_are_checked_with_counter_controls
    run_test test_embedded_placeholder_words_do_not_hide_literals
    run_test test_literal_parameter_defaults_are_exposures_without_execution
    run_test test_complete_markers_and_public_numeric_counters_pass
    run_test test_quoted_placeholder_word_prefixes_are_not_complete_markers
    run_test test_binary_and_unreadable_files_are_skipped
    run_test test_excluded_paths_are_opted_out
    run_test test_default_scan_covers_shell_history_and_acfs_state
    run_test test_credential_aliases_detected_without_values_or_mutation
    run_test test_camel_key_family_is_detected_without_value_leaks
    run_test test_public_pwd_and_api_key_counters_are_not_credentials
    run_test test_bare_service_patterns_are_detected_without_values_or_mutation
    run_test test_public_service_urls_and_short_labels_pass
    run_test test_report_larger_than_one_command_argument

    echo ""
    echo "Tests passed: $TESTS_PASSED"
    echo "Tests failed: $TESTS_FAILED"

    if [[ $TESTS_FAILED -gt 0 ]]; then
        exit 1
    fi
}

main "$@"
