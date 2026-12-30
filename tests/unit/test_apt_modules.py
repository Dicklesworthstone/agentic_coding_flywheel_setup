#!/usr/bin/env python3
"""Run the shared APT recipes against retained private package/network fixtures.

Only fixed OS/repository/binary paths are redirected in the private helper copy.
External package, network, service, and GPG commands are executable fixtures;
probes still run through real GNU timeout. No host package or service is changed.
"""
import json
import os
from pathlib import Path
import pwd
import shlex
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / "scripts/lib/apt_modules.sh"
UBUNTU_KEYS = Path("/usr/share/keyrings/ubuntu-archive-keyring.gpg")

FIXTURE = r'''#!/bin/bash
set -eu
name=${0##*/}
printf '%s %s\n' "$name" "$*" >> "$TEST_ROOT/calls"
case "$name" in
  apt-get)
    case " $* " in
      *' update '*)
        for arg in "$@"; do
          [[ "$arg" != Dir::Etc::SourceList=* ]] || cat "${arg#*=}" >> "$TEST_ROOT/private-sources"
        done
        exit "${APT_UPDATE_EXIT:-0}" ;;
      *' download minisign '*)
        [[ -n "${NO_DOWNLOAD:-}" ]] || printf 'package\n' > minisign_0.11-1_amd64.deb ;;
      *' install '*)
        [[ "${APT_INSTALL_EXIT:-0}" == 0 ]] || exit "$APT_INSTALL_EXIT"
        for arg in "$@"; do
          case "$arg" in tailscale|vault|postgresql-18|postgresql-client-18)
            printf 'installed\n' > "$TEST_ROOT/$arg.installed" ;;
            /*/minisign_*.deb) [[ -f "$arg" ]] || exit 100 ;;
          esac
        done ;;
      *) exit 91 ;;
    esac ;;
  curl)
    [[ "${CURL_EXIT:-0}" == 0 ]] || exit "$CURL_EXIT"
    if [[ "${*: -1}" == */Packages ]]; then
      [[ "${VAULT_PACKAGE_AVAILABLE:-1}" == 0 ]] || printf 'Package: vault\nVersion: 1.0\n'
    else
      printf '%s\n' "${DOWNLOADED_KEY:-fixture public key}"
    fi ;;
  gpg)
    if [[ " $* " == *' --show-keys '* ]]; then
      [[ "${KEY_PROBE_EXIT:-0}" == 0 ]] || exit "$KEY_PROBE_EXIT"
      [[ "$(cat "${*: -1}")" == 'fixture public key' ]] || exit 2
    else
      cat
      exit "${GPG_EXIT:-0}"
    fi ;;
  lsb_release) printf '%s\n' "${CODENAME:-noble}" ;;
  dpkg) printf '%s\n' "${ARCHITECTURE:-amd64}" ;;
  apt-cache)
    if [[ "$*" == 'pkgnames lib' ]]; then printf '%s\n' libatomic1 libcups2t64 libdrm2; exit 0; fi
    [[ "$*" == 'show minisign' && -n "${MINISIGN_PACKAGE:-}" ]] || exit 100 ;;
  dpkg-query)
    [[ "${PACKAGE_PROBE_EXIT:-0}" == 0 ]] || exit "$PACKAGE_PROBE_EXIT"
    [[ -f "$TEST_ROOT/${*: -1}.installed" ]] || exit 1
    printf '%s' "${PACKAGE_STATUS:-installed}" ;;
  tailscale|vault)
    [[ "${VERSION_EXIT:-0}" == 0 ]] || exit "$VERSION_EXIT"
    [[ -f "$TEST_ROOT/$name.installed" ]] || exit 1
    printf '%s 1.2.3\n' "$name" ;;
  postgres|psql)
    [[ "${VERSION_EXIT:-0}" == 0 ]] || exit "$VERSION_EXIT"
    printf '%s (PostgreSQL) %s\n' "$name" "${PG_VERSION:-18.6}" ;;
  systemctl)
    case "$1" in
      is-enabled)
        [[ -z "${SERVICE_STATE:-enabled}" ]] || printf '%s\n' "${SERVICE_STATE:-enabled}"
        exit "${SERVICE_EXIT:-0}" ;;
      enable) printf 'enabled\n' > "$TEST_ROOT/service.enabled" ;;
      *) exit 92 ;;
    esac ;;
  *) exit 93 ;;
esac
'''


class AptModuleTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-apt-module-"))
        self.bin = self.root / "commands"
        self.bin.mkdir()
        self.apt = self.root / "apt"
        self.apt.mkdir()
        self.keys = self.root / "shared-keyrings"
        self.pg = self.root / "postgres-bin"
        self.pg.mkdir()
        self.release = self.root / "os-release"
        self.release.write_text('ID=ubuntu\nVERSION_ID="26.04"\nVERSION_CODENAME=resolute\n')
        for name in ("apt-get", "apt-cache", "curl", "gpg", "lsb_release", "dpkg", "dpkg-query",
                     "tailscale", "vault", "systemctl", "postgres", "psql"):
            path = (self.pg if name in ("postgres", "psql") else self.bin) / name
            path.write_text(FIXTURE)
            path.chmod(0o755)
        # This is fixture-only substitution, never a production override.
        content = HELPER.read_text()
        for fixed, private in (("/etc/os-release", self.release), ("/etc/apt", self.apt),
                               ("/usr/share/keyrings", self.keys),
                               ("/usr/lib/postgresql/18/bin", self.pg)):
            content = content.replace(fixed, str(private))
        self.helper = self.root / "apt_modules.sh"
        self.helper.write_text(content)
        self.resolver = self.root / "fixture-resolver.sh"
        self.resolver.write_text(r'''
_acfs_apt_system_binary() {
    local name="$1" candidate="" version=""
    case "$name" in
      apt-get|apt-cache|curl|gpg|lsb_release|dpkg|dpkg-query|tailscale|vault|systemctl)
        printf '%s/%s\n' "$TEST_BIN" "$name"; return 0 ;;
      timeout)
        for candidate in /usr/bin/gnutimeout /usr/bin/timeout /bin/timeout; do
            [[ -x "$candidate" ]] || continue
            version="$("$candidate" --version)" || continue
            if [[ "$version" == 'timeout (GNU coreutils) '* ]]; then
                printf '%s\n' "$candidate"; return 0
            fi
        done
        return 1 ;;
    esac
    for candidate in "/usr/bin/$name" "/bin/$name" "/usr/sbin/$name" "/sbin/$name"; do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"; return 0
    done
    return 1
}
''')
        self.env = {**os.environ, "TEST_ROOT": str(self.root), "TEST_BIN": str(self.bin)}

    def run_helper(self, action, module, *args, **env):
        program = 'set -euo pipefail; source "$1"; source "$2"; shift 2; if "$@"; then exit 0; else exit "$?"; fi'
        return subprocess.run(["/bin/bash", "-c", program, "fixture", str(self.helper),
                               str(self.resolver), "acfs_apt_module_" + action, module, *args],
                              env={**self.env, **env}, text=True, capture_output=True, timeout=10)

    def calls(self):
        path = self.root / "calls"
        return path.read_text().splitlines() if path.exists() else []

    def assert_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def mark(self, *packages):
        for package in packages:
            (self.root / (package + ".installed")).write_text("installed\n")

    def test_postgres_missing_native_packages_are_restored_and_verified_as_18(self):
        self.assertEqual(self.run_helper("probe", "db.postgres18").returncode, 1)
        self.assert_ok(self.run_helper("install", "db.postgres18", "repair"))
        self.assert_ok(self.run_helper("probe", "db.postgres18"))
        self.assertIn("apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y --reinstall postgresql-18 postgresql-client-18", self.calls())
        self.assertFalse(any(c.startswith(("curl ", "gpg ", "systemctl ")) for c in self.calls()))

    def test_postgres_refuses_a_different_major_and_incomplete_package(self):
        self.mark("postgresql-18", "postgresql-client-18")
        self.assertEqual(self.run_helper("probe", "db.postgres18", PG_VERSION="17.6").returncode, 1)
        self.assertEqual(self.run_helper("probe", "db.postgres18", PACKAGE_STATUS="unpacked").returncode, 1)

    def test_each_supported_old_ubuntu_uses_its_own_pgdg_release(self):
        for version, codename in (("22.04", "jammy"), ("24.04", "noble")):
            with self.subTest(version=version):
                self.setUp()
                self.release.write_text(f'ID=ubuntu\nVERSION_ID="{version}"\nVERSION_CODENAME={codename}\n')
                self.assert_ok(self.run_helper("install", "db.postgres18", "repair"))
                source = (self.apt / "sources.list.d/pgdg.list").read_text()
                self.assertIn(f" {codename}-pgdg main\n", source)

    def test_unsupported_postgres_release_stops_before_mutation(self):
        self.release.write_text('ID=ubuntu\nVERSION_ID="25.10"\nVERSION_CODENAME=questing\n')
        self.assertEqual(self.run_helper("install", "db.postgres18", "repair").returncode, 2)
        self.assertEqual(self.calls(), [])
        self.assertEqual(list(self.apt.iterdir()), [])

    def test_tailscale_missing_repository_and_package_are_repaired_without_login(self):
        self.assert_ok(self.run_helper("install", "network.tailscale", "repair", CODENAME="questing"))
        self.assert_ok(self.run_helper("probe", "network.tailscale"))
        self.assertIn(" ubuntu noble main", (self.apt / "sources.list.d/tailscale.list").read_text().replace("/stable/ubuntu", " ubuntu"))
        self.assertTrue((self.root / "service.enabled").exists())
        self.assertFalse(any("tailscale up" in c or "restart" in c for c in self.calls()))

    def test_vault_empty_distribution_falls_back_to_noble(self):
        self.assert_ok(self.run_helper("install", "tools.vault", "repair", CODENAME="questing", VAULT_PACKAGE_AVAILABLE="0"))
        self.assertIn(" noble main\n", (self.apt / "sources.list.d/hashicorp.list").read_text())
        self.assert_ok(self.run_helper("probe", "tools.vault"))

    def test_vault_supported_distribution_keeps_its_codename(self):
        self.assert_ok(self.run_helper("install", "tools.vault", "repair", CODENAME="resolute"))
        self.assertIn(" resolute main\n", (self.apt / "sources.list.d/hashicorp.list").read_text())

    def test_valid_existing_key_and_source_are_not_rewritten(self):
        self.assert_ok(self.run_helper("install", "network.tailscale", "repair"))
        key = self.keys / "tailscale-archive-keyring.gpg"
        source = self.apt / "sources.list.d/tailscale.list"
        before = [(p.read_bytes(), p.stat().st_ino, p.stat().st_mtime_ns) for p in (key, source)]
        first = len(self.calls())
        self.assert_ok(self.run_helper("install", "network.tailscale", "repair"))
        self.assertEqual(before, [(p.read_bytes(), p.stat().st_ino, p.stat().st_mtime_ns) for p in (key, source)])
        self.assertFalse(any(c.startswith("curl ") for c in self.calls()[first:]))

    def test_truncated_key_is_retained_before_replacement_on_explicit_repair(self):
        self.keys.mkdir()
        key = self.keys / "tailscale-archive-keyring.gpg"
        key.write_text("truncated old key")
        self.assert_ok(self.run_helper("install", "network.tailscale", "repair"))
        self.assertEqual(key.read_text(), "fixture public key\n")
        retained = list(self.keys.glob(".acfs-key-retained.*/original.gpg"))
        self.assertEqual(len(retained), 1)
        self.assertEqual(retained[0].read_text(), "truncated old key")

    def test_invalid_replacement_keeps_previous_key_and_stops_before_apt(self):
        self.keys.mkdir()
        key = self.keys / "tailscale-archive-keyring.gpg"
        key.write_text("truncated old key")
        result = self.run_helper("install", "network.tailscale", "repair", DOWNLOADED_KEY="still invalid")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(key.read_text(), "truncated old key")
        self.assertFalse(any(c.startswith("apt-get ") for c in self.calls()))

    @unittest.skipUnless(UBUNTU_KEYS.exists() and Path("/usr/bin/gpg").exists(), "needs Ubuntu's keys and gpg")
    def test_real_gpg_checks_a_key_for_an_account_without_a_gnupg_folder(self):
        home = self.root / "new-account"
        home.mkdir()
        keys = UBUNTU_KEYS.read_bytes()
        for content, code in ((keys, 0), (keys[:700], 2), (b"<html>no key</html>\n", 2), (b"", 2)):
            with self.subTest(size=len(content)):
                key = self.root / "downloaded.gpg"
                key.write_bytes(content)
                result = subprocess.run(
                    ["/bin/bash", "-c", 'source "$1"; _acfs_apt_check_key "$2"', "fixture", str(HELPER), str(key)],
                    env={"PATH": "/usr/bin:/bin", "HOME": str(home)}, text=True, capture_output=True, timeout=20)
                self.assertEqual(result.returncode, code, result.stderr)
                self.assertEqual(list(home.iterdir()), [])

    def test_operator_repository_is_preserved_without_key_or_package_changes(self):
        source = self.apt / "sources.list.d/hashicorp.list"
        source.parent.mkdir()
        source.write_text("operator managed source\n")
        result = self.run_helper("install", "tools.vault", "repair")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(source.read_text(), "operator managed source\n")
        self.assertFalse(self.keys.exists())
        self.assertFalse(any(c.startswith("apt-get ") for c in self.calls()))

    def test_refresh_failure_does_not_install_or_enable(self):
        result = self.run_helper("install", "network.tailscale", "repair", APT_UPDATE_EXIT="100")
        self.assertEqual(result.returncode, 100)
        self.assertFalse(any(" install " in c or c.startswith("systemctl ") for c in self.calls()))

    def test_install_failure_does_not_enable_service_or_claim_success(self):
        result = self.run_helper("install", "network.tailscale", "repair", APT_INSTALL_EXIT="100")
        self.assertEqual(result.returncode, 100)
        self.assertFalse(any(c.startswith("systemctl ") for c in self.calls()))

    def test_probe_timeout_and_execution_statuses_are_preserved(self):
        self.mark("vault", "postgresql-18", "postgresql-client-18")
        for code in (124, 137, 126, 127):
            with self.subTest(code=code):
                self.assertEqual(self.run_helper("probe", "tools.vault", VERSION_EXIT=str(code)).returncode, code)
                self.assertEqual(self.run_helper("probe", "db.postgres18", PACKAGE_PROBE_EXIT=str(code)).returncode, code)

    def test_service_disabled_is_distinct_from_masked_or_failed_probe(self):
        self.mark("tailscale")
        self.assertEqual(self.run_helper("probe", "network.tailscale", SERVICE_STATE="disabled", SERVICE_EXIT="1").returncode, 1)
        self.assertEqual(self.run_helper("probe", "network.tailscale", SERVICE_STATE="not-found", SERVICE_EXIT="4").returncode, 1)
        self.assertEqual(self.run_helper("probe", "network.tailscale", SERVICE_STATE="masked", SERVICE_EXIT="1").returncode, 2)
        self.assertEqual(self.run_helper("probe", "network.tailscale", SERVICE_STATE="error", SERVICE_EXIT="1").returncode, 2)
        self.assertEqual(self.run_helper("probe", "network.tailscale", SERVICE_STATE="disabled", SERVICE_EXIT="124").returncode, 124)

    def test_key_probe_timeout_never_replaces_existing_key(self):
        self.keys.mkdir()
        key = self.keys / "tailscale-archive-keyring.gpg"
        key.write_text("fixture public key\n")
        result = self.run_helper("install", "network.tailscale", "repair", KEY_PROBE_EXIT="124")
        self.assertEqual(result.returncode, 124)
        self.assertEqual(key.read_text(), "fixture public key\n")
        self.assertFalse(any(c.startswith(("curl ", "apt-get ")) for c in self.calls()))

    def minisign(self, version, **env):
        self.release.write_text(f'ID=ubuntu\nVERSION_ID="{version}"\n')
        temporary = self.root / "temporary"
        temporary.mkdir(exist_ok=True)
        (self.root / "calls").unlink(missing_ok=True)
        result = self.run_helper("install", "cli.modern.minisign", TMPDIR=str(temporary), **env)
        self.assertEqual(list(temporary.iterdir()), [], "the private package lists stayed behind")
        return result, [c for c in self.calls() if c.startswith("apt-get ")]

    def test_minisign_comes_from_the_release_that_has_it(self):
        result, calls = self.minisign("24.04", MINISIGN_PACKAGE="yes")
        self.assert_ok(result)
        self.assertEqual(calls, ["apt-get -o DPkg::Lock::Timeout=600 install -y minisign"])

    def test_ubuntu_22_04_gets_the_24_04_minisign_without_a_system_source(self):
        for architecture, mirror in (("amd64", "http://archive.ubuntu.com/ubuntu"),
                                     ("arm64", "http://ports.ubuntu.com/ubuntu-ports")):
            with self.subTest(architecture=architecture):
                (self.root / "private-sources").unlink(missing_ok=True)
                result, calls = self.minisign("22.04", ARCHITECTURE=architecture)
                self.assert_ok(result)
                self.assertEqual((self.root / "private-sources").read_text(),
                                 f"deb [signed-by={self.keys}/ubuntu-archive-keyring.gpg] {mirror} noble universe\n")
                self.assertEqual(len(calls), 3)
                for call in calls[:2]:
                    self.assertIn("Dir::Etc::SourceParts=- -o Dir::State::Lists=", call)
                self.assertRegex(calls[2], r"^apt-get -o DPkg::Lock::Timeout=600 --no-remove install -y /.*/minisign_0\.11-1_amd64\.deb$")
                self.assertEqual(list(self.apt.iterdir()), [])

    def test_failed_minisign_download_installs_nothing(self):
        for failure in ({"APT_UPDATE_EXIT": "100"}, {"NO_DOWNLOAD": "yes"}):
            with self.subTest(failure=failure):
                result, calls = self.minisign("22.04", **failure)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(" install " in c for c in calls))

    def test_other_releases_never_borrow_the_24_04_minisign(self):
        result, calls = self.minisign("26.04")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(calls, [])

    def test_mdwb_packages_have_the_names_of_this_release(self):
        self.assert_ok(self.run_helper("install", "utils.mdwb"))
        self.assertIn(" update", self.calls()[0])
        packages = self.calls()[-1].partition(" install -y --no-install-recommends ")[2].split()
        self.assertLessEqual({"git", "libatomic1", "tesseract-ocr", "xvfb", "libcups2t64", "libdrm2"}, set(packages))
        self.assertNotIn("libcups2", packages)

    def test_unknown_module_and_non_apt_platform_do_not_mutate(self):
        self.assertEqual(self.run_helper("install", "agents.codex", "repair").returncode, 2)
        self.assertEqual(self.run_helper("install", "network.tailscale", "repair", ACFS_DISTRO_FAMILY="arch").returncode, 2)
        self.assertEqual(self.calls(), [])


class OptionalAptPackagesTests(unittest.TestCase):
    """The installer's optional package batch, run from install.sh itself.

    The apt-get fixture refuses a whole call that names an unknown package,
    as the real one does.
    """

    UBUNTU_24_04 = "lsd eza bat fd-find btop neovim htop tree ncdu httpie entr mtr pv docker.io docker-compose-v2"

    def install(self, available=UBUNTU_24_04, broken="", docker="none"):
        text = (ROOT / "install.sh").read_text()
        name = "install_optional_apt_packages() {\n"
        self.assertEqual(text.count("\n" + name), 1)
        function = name + text.split("\n" + name)[1].split("\n}\n")[0] + "\n}\n"
        with tempfile.TemporaryDirectory(prefix="acfs-optional-apt-") as folder:
            commands = Path(folder)
            for command, body in {
                "apt-cache": '[[ " $AVAILABLE " == *" $2 "* ]]',
                "apt-get": 'packages=("${@:5}")\nprintf "%s\\n" "${packages[*]}" >> "$CALLS"\n'
                           'for package in "${packages[@]}"; do\n'
                           '  [[ " $AVAILABLE " == *" $package "* && " $BROKEN " != *" $package "* ]] || exit 100\ndone',
                "dpkg-query": '[[ "$*" == "-W -f=\\${db:Status-Status} docker.io" ]] || exit 2\n'
                              'case "$DOCKER" in\n  ubuntu) printf installed ;;\n'
                              '  foreign-after-ubuntu) printf config-files ;;\n  *) exit 1 ;;\nesac',
            }.items():
                (commands / command).write_text(f"#!/bin/bash\n{body}\n")
                (commands / command).chmod(0o755)
            script = ('set -euo pipefail\nSUDO=""\nlog_detail() { printf "%s\\n" "$*"; }\n'
                      'command_exists() { [[ "$1" == docker && "$DOCKER" != none ]]; }\n'
                      f"{function}install_optional_apt_packages\n")
            result = subprocess.run(
                ["/bin/bash", "-c", script], text=True, capture_output=True, timeout=30,
                env={"PATH": f"{folder}:/usr/bin:/bin", "CALLS": f"{folder}/calls",
                     "AVAILABLE": available, "BROKEN": broken, "DOCKER": docker})
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            calls = commands / "calls"
            return (calls.read_text().splitlines() if calls.exists() else []), result.stdout

    def test_names_missing_from_a_release_do_not_break_the_batch(self):
        calls, output = self.install()
        self.assertEqual(calls, [self.UBUNTU_24_04])
        self.assertIn("du-dust not available", output)
        self.assertIn("cosign not available", output)

    def test_docker_from_another_repository_is_left_alone(self):
        # Docker's instructions remove docker.io without purging it, so dpkg
        # still knows the package on such a machine.
        for docker in ("foreign", "foreign-after-ubuntu"):
            with self.subTest(docker=docker):
                calls, _ = self.install(docker=docker)
                self.assertEqual(len(calls), 1)
                self.assertNotIn("docker", calls[0])

    def test_ubuntu_docker_without_compose_gets_compose(self):
        calls, _ = self.install(docker="ubuntu")
        self.assertIn("docker-compose-v2", calls[0].split())

    def test_one_broken_package_does_not_cost_the_others(self):
        calls, output = self.install(broken="btop")
        self.assertEqual(calls[1:], self.UBUNTU_24_04.split())
        self.assertIn("btop could not be installed", output)

    def test_nothing_available_installs_nothing(self):
        self.assertEqual(self.install(available="")[0], [])


class UpdaterAptModuleTests(unittest.TestCase):
    """Actual updater dispatch/runner with private state and inert root helpers."""

    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix="acfs-apt-update-"))
        self.events = self.root / "events"
        self.user = pwd.getpwuid(os.getuid()).pw_name
        self.state = self.root / "checkpoint.json"
        self.select("network.tailscale")
        for name, value in (("probe.exit", "1"), ("post.exit", "0"), ("install.exit", "0"),
                            ("metadata.exit", "0"), ("held-package", "")):
            (self.root / name).write_text(value)
        root = shlex.quote(str(self.root))
        self.dpkg = self.root / "dpkg-query"
        self.dpkg.write_text(r'''#!/bin/bash
set -eu
root=''' + root + r'''
printf 'metadata %s\n' "$*" >> "$root/events"
printf 'DPKG_ROOT=%s DPKG_ADMINDIR=%s\n' "${DPKG_ROOT-unset}" "${DPKG_ADMINDIR-unset}" >> "$root/metadata-env"
code=$(cat "$root/metadata.exit")
[[ "$code" == 0 ]] || exit "$code"
if [[ "$1" == -S ]]; then
    [[ -f "$root/owner" ]] || exit 1
    printf '%s: %s\n' "$(cat "$root/owner")" "${*: -1}"
else
    if [[ "$(cat "$root/held-package")" == "${*: -1}" ]]; then printf hold; else printf install; fi
fi
''')
        self.dpkg.chmod(0o755)
        # This inert library exercises the real clean Bash runner, sudo-prefix
        # contract and post-repair check without invoking package managers.
        (self.root / "apt_modules.sh").write_text(r'''
acfs_apt_module_probe() {
    local root=''' + root + r'''
    printf 'probe %s\n' "$1" >> "$root/events"
    printf 'BASH_ENV=%s APT_CONFIG=%s DPKG_ROOT=%s\n' "${BASH_ENV-unset}" "${APT_CONFIG-unset}" "${DPKG_ROOT-unset}" >> "$root/child-env"
    if [[ -e "$root/repaired" ]]; then return "$(cat "$root/post.exit")"; fi
    return "$(cat "$root/probe.exit")"
}
acfs_apt_module_install() {
    local root=''' + root + r'''
    printf 'install %s\n' "$*" >> "$root/events"
    [[ "$(cat "$root/install.exit")" == 0 ]] || return "$(cat "$root/install.exit")"
    printf repaired > "$root/repaired"
}
''')
        self.env = {**os.environ, "REPO_ROOT": str(ROOT), "TEST_ROOT": str(self.root),
                    "TEST_STATE": str(self.state), "TEST_USER": self.user,
                    "TEST_DPKG": str(self.dpkg)}

    def select(self, *modules):
        self.state.write_text(json.dumps({"target_home": str(self.root), "target_user": self.user,
            "mode": "safe", "module_selection": {"schema_version": 1,
            "selected_modules": list(modules), "requested_modules": list(modules)}}))
        self.state.chmod(0o600)

    def run_dispatch(self, **env):
        program = r'''
source "$REPO_ROOT/scripts/lib/update.sh"
source "$REPO_ROOT/scripts/lib/state.sh"
UPDATE_APT=${TEST_APT:-true}
FORCE_MODE=${TEST_FORCE:-true}
DRY_RUN=${TEST_DRY_RUN:-false}
_UPDATE_STATE_LIBRARY="$TEST_ROOT/state.sh"
UPDATE_LOG_FILE="$TEST_ROOT/update.log"
update_load_module_selection() {
    state_load_module_selection "$TEST_STATE" "$TEST_ROOT" "$TEST_USER" || return $?
    UPDATE_DISTRO_FAMILY=${TEST_FAMILY:-ubuntu}
}
update_skip_held_tool() { [[ "$1" == "${TEST_HOLD:-}" ]]; }
update_binary_path() { [[ -n "${TEST_BINARY:-}" ]] && printf '%s\n' "$TEST_BINARY"; }
update_system_binary_path() {
    if [[ "$1" == dpkg-query ]]; then printf '%s\n' "$TEST_DPKG"; return; fi
    local candidate
    for candidate in "/usr/bin/$1" "/bin/$1" "/usr/sbin/$1" "/sbin/$1"; do
        [[ -x "$candidate" ]] || continue
        printf '%s\n' "$candidate"; return 0
    done
    return 1
}
# Test-only privilege transport: the helper above writes this test's directory.
# Actual sudo/account-switch behavior belongs to the existing updater tests.
update_sudo_prefix() { local -n target="$1"; target=(/usr/bin/env); }
log_item() { printf 'log %s\n' "$*" >> "$TEST_ROOT/events"; }
update_finish_cmd_fail() { ((FAIL_COUNT+=1)); log_item fail "$@"; }
run_cmd() {
    local label="$1" code=0
    shift
    if [[ "$DRY_RUN" == true ]]; then log_item skip "$label" dry-run; return 0; fi
    "$@" || code=$?
    if (( code )); then update_finish_cmd_fail "$label" "exit $code"; else log_item ok "$label"; fi
}
update_apt_modules
printf 'failures=%s\n' "$FAIL_COUNT"
'''
        return subprocess.run(["/bin/bash", "-c", program], env={**self.env, **env},
                              capture_output=True, text=True, timeout=15)

    def read_events(self):
        return self.events.read_text().splitlines() if self.events.exists() else []

    def assert_dispatch_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_scoped_missing_module_is_repaired_then_verified(self):
        result = self.run_dispatch()
        self.assert_dispatch_ok(result)
        self.assertIn("failures=0", result.stdout)
        self.assertEqual([e for e in self.read_events() if e.startswith(("probe ", "install "))],
                         ["probe network.tailscale", "install network.tailscale repair", "probe network.tailscale"])

    def test_no_force_no_apt_foreign_platform_or_other_selection_has_no_repair(self):
        for env in ({"TEST_FORCE": "false"}, {"TEST_APT": "false"}, {"TEST_FAMILY": "arch"}):
            with self.subTest(env=env):
                self.assert_dispatch_ok(self.run_dispatch(**env))
                self.assertFalse(self.events.exists())
        self.select("agents.codex")
        self.assert_dispatch_ok(self.run_dispatch())
        self.assertFalse(self.events.exists())

    def test_legacy_checkpoint_never_expands_into_missing_optional_packages(self):
        self.state.write_text(json.dumps({"mode": "safe", "target_home": str(self.root), "target_user": self.user}))
        self.assert_dispatch_ok(self.run_dispatch())
        self.assertFalse(self.events.exists())

    def test_dry_run_probes_but_does_not_install(self):
        self.assert_dispatch_ok(self.run_dispatch(TEST_DRY_RUN="true"))
        self.assertIn("probe network.tailscale", self.read_events())
        self.assertFalse(any(e.startswith("install ") for e in self.read_events()))

    def test_healthy_module_never_reinstalls(self):
        (self.root / "probe.exit").write_text("0")
        self.assert_dispatch_ok(self.run_dispatch())
        self.assertFalse(any(e.startswith("install ") for e in self.read_events()))

    def test_acfs_holds_stop_before_metadata_and_package_commands(self):
        self.select("db.postgres18")
        for held in ("db.postgres18", "postgres", "postgresql-18", "postgresql-client-18"):
            with self.subTest(held=held):
                self.assert_dispatch_ok(self.run_dispatch(TEST_HOLD=held))
                self.assertFalse(self.events.exists())

    def test_dpkg_holds_cover_each_postgres_package(self):
        self.select("db.postgres18")
        for held in ("postgresql-18", "postgresql-client-18"):
            with self.subTest(held=held):
                (self.root / "held-package").write_text(held)
                self.assert_dispatch_ok(self.run_dispatch())
                self.assertFalse(any(e.startswith(("probe ", "install ")) for e in self.read_events()))

    def test_inconclusive_probes_fail_without_installing(self):
        for code in (2, 124, 137, 126, 127):
            with self.subTest(code=code):
                (self.root / "probe.exit").write_text(str(code))
                result = self.run_dispatch()
                self.assert_dispatch_ok(result)
                self.assertIn("failures=1", result.stdout)
                self.assertFalse(any(e.startswith("install ") for e in self.read_events()))

    def test_repair_and_post_verification_failures_are_reported(self):
        (self.root / "post.exit").write_text("1")
        result = self.run_dispatch()
        self.assert_dispatch_ok(result)
        self.assertIn("failures=1", result.stdout)
        self.assertFalse(any(e.startswith("log ok") for e in self.read_events()))

    def test_external_command_is_preserved_but_expected_package_owner_can_repair(self):
        command = self.root / "existing-tail"
        command.write_text("fixture command")
        command.chmod(0o755)
        self.assert_dispatch_ok(self.run_dispatch(TEST_BINARY=str(command)))
        self.assertFalse(any(e.startswith(("probe ", "install ")) for e in self.read_events()))
        (self.root / "owner").write_text("tailscale:amd64")
        self.assert_dispatch_ok(self.run_dispatch(TEST_BINARY=str(command)))
        self.assertIn("install network.tailscale repair", self.read_events())

    def test_metadata_and_child_environment_cannot_be_redirected(self):
        result = self.run_dispatch(DPKG_ROOT="/unrelated", DPKG_ADMINDIR="/unrelated/db", APT_CONFIG="/unrelated/apt")
        self.assert_dispatch_ok(result)
        self.assertIn("DPKG_ROOT=unset DPKG_ADMINDIR=unset", (self.root / "metadata-env").read_text())
        self.assertIn("BASH_ENV=unset APT_CONFIG=unset DPKG_ROOT=unset", (self.root / "child-env").read_text())

    def test_metadata_failure_prevents_probe_and_repair(self):
        (self.root / "metadata.exit").write_text("124")
        result = self.run_dispatch()
        self.assert_dispatch_ok(result)
        self.assertIn("failures=1", result.stdout)
        self.assertFalse(any(e.startswith(("probe ", "install ")) for e in self.read_events()))


if __name__ == "__main__":
    unittest.main(verbosity=2)
