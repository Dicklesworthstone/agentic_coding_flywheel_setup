# Nightly update execution health

`acfs status` now includes the persisted nightly updater's execution result.
A host that deferred its updates every night must not look healthy merely
because its command-line tools are still installed. The nightly wrapper's
resource checks and bounded retries are unchanged; this integration observes
their result without initiating any work.

## Inspect the result

Run as the account whose ACFS installation you are inspecting:

```bash
acfs status
acfs status --short
acfs status --json
```

A resource-blocked installation reports, for example:

```text
ACFS WARN: 27 tools; nightly: retry budget exhausted (load); 4 skipped night(s) since last full success
```

The count is **skipped nights since the last full success**, not necessarily
consecutive calendar nights. Retries on the same date do not add nights.
Observing status never clears this history; only a fully successful update
resets it. A partial update remains a failure for this purpose.

Human output includes the reason. Short output returns `WARN`. JSON adds a
`nightly_update` object alongside the existing status fields:

```json
{
  "health": "warn",
  "code": "skipped",
  "state": {
    "outcome": "skipped",
    "reason": "load",
    "skipped_nights": 4,
    "last_attempt_epoch": 1791777600,
    "last_success_epoch": null,
    "next_retry_epoch": null
  }
}
```

The numbers above are illustrative Unix timestamps. A recorded success has
`health: "pass"`; no record has `health: "skip"`, `code: "not_recorded"`, and
`state: null`. Absence is not a success and does not by itself warn installations
that never enabled the timer. Existing installation errors retain exit code 2;
nightly warnings use exit code 1. The editor contract (`--ide`) inherits the
aggregate warning without changing its schema or querying live sessions.

## Interpret warnings

`skipped` means the resource-check retry budget was exhausted. `retrying` means
a retry was recorded; more than five minutes beyond that deadline becomes
`retry_overdue`. `running` means an update was recorded in progress, not that a
process was proven alive. After the two-hour service budget plus five minutes,
that record becomes `run_overdue`.

`failed` includes partial updates, while `interrupted` records an unfinished
invocation. A success older than three days produces `stale_success`. Invalid
clocks or future-dated records produce clock warnings, not fresh success.

The data comes from `~/.acfs/nightly-update.state`, not scraped log text. The
reader is bounded, rejects ambiguous/trailing records including NUL suffixes,
and does not follow symlinked state files or read FIFOs. Invalid data produces
`invalid_state`; it is neither executed nor overwritten. Paths and raw record
contents are not echoed. Missing or old unsafe-to-source reader code produces
`reader_unavailable` when an execution record exists.

This is not upstream-version attestation, timer enablement detection, or a
live process check. A recent successful update can intentionally omit ACFS
self-update. No network, update, cleanup, timer change, or state write is made
by the new status integration. `acfs doctor` reports the same verdict as its
`updates.nightly_runs` check, with a fix hint for skipped, interrupted and
invalid records.

## Failure notifications and updater discovery

When ntfy notifications are enabled, the nightly wrapper attempts one synchronous,
bounded notification when a trusted run finishes. This includes failures before
the updater starts: a missing updater, a health-record read or write failure,
or a failed options probe. Interruptions also report the stage that was active.
An invalid or foreign installation scope is rejected before notification setup;
lock contention and intentional resource deferral remain quiet.

Notification delivery does not change the updater's exit status. A delivery
failure cannot turn a failed update into a success, and an unavailable notification
service does not invalidate an otherwise completed update. Health records retain
their existing validation and ownership checks; an invalid record is not replaced
just to record the failure.

Before starting updates, the wrapper inspects `acfs-update --help` to determine
whether it supports disabling self-update. That inspection has a 15-second
deadline, including output collection, with a one-second kill grace. Set
`ACFS_NIGHTLY_HELP_TIMEOUT_SECONDS` to an integer from 1 through 120 when a host
needs a different budget. A failed or timed-out probe stops the run and produces
a failure alert. Successful older help output without `--no-self-update` still
uses the legacy update command.


## Resource-checked manual retry

Inspect local update logs and fix the underlying resource condition first.
Run the installed wrapper once without waiting through its retry window:

```bash
ACFS_NIGHTLY_MAX_RETRIES=0 "$HOME/.acfs/scripts/nightly-update.sh"
```

This still checks load and disk and takes the normal update lock. It does not
force an update on an overloaded host. The ordinary default remains two more
resource checks at 30-minute intervals. Do not edit execution state to make
status appear healthy.

## Direct `acfs update --yes` runs

On a host whose load never drops below nproc, the wrapper defers every night,
and `acfs update --yes` (no load gate) is the way to update. Some hosts run it
from a drop-in on `acfs-nightly-update.service` instead of the wrapper. A
completed `acfs update --yes` run records its outcome in the same execution
record, so doctor and status reflect it:

- exit 0 is a full success: it sets the last success and clears the skipped
  nights, exactly like a successful wrapper run;
- exit 1 or 2 records `failed` and keeps the previous success and skip count.

Only a run with the default (full) category selection counts; self-update may
be on or off. `--dry-run`, `--*-only`, `--no-*`, and runs without `--yes`
leave the record alone. While the wrapper holds its lock (during its retry
window and its own update), the wrapper records the outcome instead. A direct
run refreshes an existing, valid record owned by the same user; it never
creates one, so a host that has never run the wrapper keeps `not_recorded`.
To start tracking on such a host, run the wrapper once (the command above).
An update that fails before its summary, including with
`--abort-on-failure`, records the failed attempt during finalization and
preserves the previous success and skipped-night history.

## Bun cloud-tool verification

Wrangler and Vercel updates verify the installed command before publishing a
replacement launcher. The Bun global-directory lookup, package command,
candidate launcher, and any existing launcher each receive their own deadline.
The default is 90 seconds per probe, with a separate bound on the complete
verification sequence. This lets several successful startups finish on a loaded
host without sharing one short deadline.

Set `ACFS_UPDATE_CLOUD_VERIFY_TIMEOUT` to adjust this budget for cloud tools:

```bash
ACFS_UPDATE_CLOUD_VERIFY_TIMEOUT=2m acfs update --yes
```

Positive durations such as `60`, `0.5s`, and `2m` are accepted. Zero and malformed
values are rejected before the package is installed. If the cloud-specific
setting is absent, an explicitly configured `UPDATE_SMOKE_TIMEOUT` still takes
precedence over the 90-second default. Codex retains its 20-second default.

Verification diagnostics identify the phase, exact command, deadline, and exit
status, with the command's output retained in the update log. A timeout is a
failed update even when Bun reported a successful package installation. A failed
candidate or timed-out probe leaves the previous launcher in place, and a
post-install verification failure does not trigger another registry install.

## Unchanged RCH releases

The ordinary RCH update checks the latest release before running its installer.
When `rch`, `rchd`, and `rch-wkr` in the installer's destination all report that
release, the updater records a skip. The destination defaults to the target
account's `~/.local/bin`; `RCH_INSTALL_DIR` also supports an absolute path or a
path relative to that account's home. These settings are resolved in the same
account and environment as the installer, including explicit inline settings
that survive an account handoff. If `RCH_SKIP_FLEET_SYNC=1` is effective there,
a genuinely absent worker is optional; an existing worker must still match.
The updater does not download or run
the installer, drain the daemon, or stage another `rch.tmp.<pid>` client just
to reinstall the same version. Clean commit stamps in version output and the
release tag's leading `v` are handled by the comparison. The required binaries
must also report the same build identity; mixed revisions of the same package
version still require repair.

An actual version change, missing required binary, unsuccessful version/release lookup,
or `--force` keeps the existing verified installer and its drain procedure.
Explicit releases, configuration changes and source checkouts also retain
that path. Snapshots, post-install verification and client rollback use the
same resolved destination, so a healthy command elsewhere cannot conceal a
broken custom installation. Per-tool holds still take precedence over
`--force`. The check does not remove staged clients left by earlier failed updates.

This behavior applies after the updated ACFS runtime is deployed. The nightly
wrapper uses `--no-self-update` by default; run the normal `acfs update --yes`
once to refresh ACFS itself before relying on the new nightly behavior.

## RCH upgrade verification and recovery

A real RCH update succeeds only after the client, daemon and required worker
each complete a bounded `--version` probe in the target account and report the
same version and build stamp. The checks use the installer's destination,
including custom directories. Coherent source builds with dirty or overlay
stamps are accepted after installation; they do not authorize an unchanged
published-release skip. Verification does not start or stop a service.

An installer exit of zero is insufficient: a missing, nonexecutable, crashing,
timed-out or mismatched companion fails the update and records verification
backoff. The next ordinary nightly run respects that backoff instead of
downloading and draining again. The deferred attempt still leaves an unresolved
verification failure: the updater exits 1 if nothing else updated, or 2 if
other updates succeeded. Its summary names the deferred tool and retry reason,
including with `--quiet`. Both the nightly wrapper and a full direct
`acfs update --yes` run keep health at `warn` / `failed`, preserve the previous
last-success time, and retain skipped-night history. Intentional version holds
and verified unchanged releases remain successful skips.

A newly published release, a changed installer
pin or an operator's `--force` retry can lift it. Backoff is cleared only after
the complete required installation verifies successfully.

Rollback history is read and written as the account whose tools are being
updated. Updating another account does not reuse the controller's
`XDG_STATE_HOME` or leave a controller-owned private record behind. Ordinary
same-account runs keep their configured state directory, including relative
paths resolved from the invocation directory. An unreadable record, symlink,
or non-file destination is preserved and rejected. A failed history read or
filter cannot replace the existing records with only the newest failure.

Worker presence is checked both before and after installation. With effective
`RCH_SKIP_FLEET_SYNC=1`, a worker that remains absent is optional. A worker
present before the update must survive it, and a newly installed worker must
also pass verification.

If only a companion fails, the healthy client is retained. If the client itself
fails, ACFS can restore its verified previous snapshot and then recheck the
family. A remaining failure is explicitly reported as `RCH installation still
requires repair`. The client snapshot does not cover the daemon or worker;
ACFS does not replace those binaries or claim complete recovery from a client
rollback. Inspect the named failing binary before retrying the verified installer.

## Unchanged Cargo packages and source utilities

Ordinary maintenance lets Cargo decide whether registry packages (`ast-grep`,
`lsd`, `du-dust`, and `tealdeer`) need an update. It keeps `--locked` and no
longer supplies `--force` on every run. A newer release still installs; an
unchanged release can use Cargo's installed-package record without compiling
again. An explicit `acfs update --force` retains forced reinstallation, subject
to the saved module selection and per-tool holds.

Source utilities (`rust_proxy` and `caut`) skip rebuilding only when the current
upstream commit matches a previous successful build from the same repository,
the installed path and binary bytes still match that build, and a bounded
`--version` probe succeeds. Equal version strings alone do not prove that the
source is unchanged. A changed commit, missing or damaged binary, failed
health probe, `--force`, or `ACFS_SOURCE_REBUILD=1` takes the build path. Legacy
bare commit stamps are insufficient evidence, so the first run after this
change may rebuild once. New receipts use the commit actually checked out,
and are written only after the installed bytes and health verify successfully.

The updater tests a newly built source utility in a temporary directory on the same filesystem,
then atomically replaces the executable and checks it at its final path. If
verification fails, the updater restores the previous executable or removes a
failed first installation. If another process replaces the command during
verification, the updater reports where it retained the previous executable.

Required builds retain artifacts in a per-tool directory under
`~/.cache/acfs/cargo-targets/`, including after a build fails or times out. Source
checkouts remain temporary; compilation runs from the checkout so its
`rust-toolchain.toml` continues to select the intended toolchain. A failed
build remains a failed update even when the installed version string is
unchanged.

These retained artifacts use disk space between updates. An explicit
`CARGO_TARGET_DIR` can place the cache on a suitable volume and overrides the
default artifact cache. For
same-account updates, relative Cargo paths are anchored to the directory from
which the updater was invoked before it changes to the account's home. When
updating another account, caller-owned Cargo homes, target directories and
installation roots are removed from the environment. Custom source-tool
destinations under `CARGO_HOME` remain supported, including outside the home
directory. Cache and receipt checks run as the target account; an unsafe
managed cache path fails without changing its ownership or permissions.

## Regression tests

```bash
python3 tests/unit/test_nightly_update.py
python3 tests/unit/test_nightly_health.py
bats tests/unit/lib/test_doctor_fix_args_and_holds.bats
bash -n scripts/lib/nightly_update.sh scripts/lib/status.sh
shellcheck scripts/lib/nightly_update.sh scripts/lib/status.sh
cd packages/manifest
bun run generate --diff
```

The tests load complete runtime source, not production excerpts. Reader tests
use real files and Bash; status tests control unrelated discovery. A connected
case drives the actual nightly wrapper through four skipped nights, a partial
failure, and success, checking status after each stage. Only resource metrics,
clock/sleep, cleanup, and the external updater are fixtures. No real update,
network request, systemd change, or live-host certification is claimed.
