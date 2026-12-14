# ACFS Plugin Verification, Generation, and Target-User Installation

ACFS supports a deliberately narrow plugin installation path: a reviewed
archive, explicit module selection, an approved execution-plan fingerprint,
existing first-party prerequisites, checksum-bound target-user installers,
exact reviewed archive assets, and pinned raw release files.

`plugin:verify` remains read-only. `plugin:install` defaults to a read-only plan
and requires both `--yes` and `--accept-plan` to execute. Neither command changes
canonical generated artifacts. The generator accepts a separately selected
reviewed archive through the explicit workflow below. It still refuses loose
`--plugin`, `--plugins-dir`, `ACFS_PLUGIN_PATHS`, and `ACFS_PLUGINS_DIR` inputs.
Profile-based plugin discovery, elevated capabilities, release-archive extraction,
`manual_step`, and offline installer dependency bundles remain unsupported. See [plugin-manifest-contract.md](plugin-manifest-contract.md)
for the broader design contract; this guide describes the implemented subset.

## Generate reviewed recipes in a checkout

Use the real manifest generator to add one reviewed package to a trusted ACFS
checkout. All three plugin options are required on every invocation; `--flag=value`
and `--flag value` forms are accepted. The archive must pass the same bounded
archive, independent review, capability, target, and canonical graph checks as
`plugin:verify`. The review must approve its exact compressed SHA-256, package
version, source commit, declared capabilities, and selected target.

```bash
cd packages/manifest
bun run generate \
  --plugin-archive /path/to/example-tools.tar.gz \
  --plugin-review /trusted/reviews/example-tools.json \
  --plugin-target ubuntu/26.04/x86_64/glibc --validate

bun run generate \
  --plugin-archive /path/to/example-tools.tar.gz \
  --plugin-review /trusted/reviews/example-tools.json \
  --plugin-target ubuntu/26.04/x86_64/glibc
```

`--validate`, `--dry-run`, and `--diff` retain their ordinary read-only behavior.
Generation writes the existing category scripts, selection index, doctor checks,
integrity ledger, and web metadata in that checkout. It does not install anything
or copy package assets onto the host. Repeating generation with identical inputs
produces identical artifacts. Keep the explicit plugin options when checking
those artifacts with `--diff`; ordinary generation without them restores the
first-party-only artifacts.

Maintenance must keep the modules recorded in the installation's saved selection.
Before deploying runtime or managed shell files, `acfs update` checks the incoming
catalog against that selection. A first-party-only candidate that omits a selected
plugin is refused, preserving the installed runtime and checkpoint. This also
applies to `--no-self-update` and dry-run deployment checks. Prepare a compatible
candidate with the explicit reviewed-generation options before retrying. When
deployment uses a pinned Git revision, its committed catalog is authoritative;
changes in the working tree cannot supply missing modules for that revision.

The archive and external review are rechecked against their exact accepted byte
digests before publication and before read-only modes return. Concurrent edits,
including a review formatting change with identical JSON values, stop generation
before any output is replaced.

Only `verified_installer` recipes can be generated. They remain disabled by default
and use the clean target-user runner with the package's literal script arguments.
`copy_asset` and raw `release_artifact` recipes use standalone `plugin:install`;
generator entry points refuse them before any output changes. The reserved
`manual_step` kind still fails with an executor-not-implemented diagnostic. A review
cannot enable root execution, installer environment overrides, or automatic
selection. The generated selection index makes the validated module and its
dependencies available to the normal installer in that local checkout.

Reviewed generation also checks the normal installer's phase routing before
validation can succeed or outputs can change. The available category order is:

| Phase | Categories, in execution order |
|---|---|
| 3 | `filesystem` (requires `base.filesystem`) |
| 4 | `shell` |
| 5 | `cli`, `network`, `tools` |
| 6 | `lang`, `tools` |
| 7 | `agents` |
| 8 | `db`, `tools`, `cloud` |
| 9 | `tools`, `stack` |
| 10 | `acfs` |

A plugin cannot use a category/phase pair outside these routes or depend on a
category that runs later in the same phase. For example, `tools`/phase 7 has no
dispatch, and a phase-6 `lang` module cannot depend on a phase-6 `tools` module.
The target-user account is an implicit prerequisite even when omitted from the
package's dependency list; it is created in phase 2, so phase-1 plugins are
refused. The `users` category is reserved for authored user normalization and
cannot host generated plugins. The separate `plugin:install` workflow uses its
explicit ordered plan and requires first-party prerequisites to be installed
already.

Filesystem plugins must declare a direct or transitive dependency on
`base.filesystem`. The normal installer enters the filesystem dispatcher only
when this core module is selected. Generation checks that dependency closure
and refuses packages that omit the prerequisite.

Every generated plugin recipe records the accepted archive and exact review-byte
digests. Before any installation check or download, it reads the actual Linux OS
ID/version, architecture, glibc identity, and clock from system files and trusted
system utilities. The host must match the reviewed target exactly, and the clock
must satisfy `reviewedAt <= now < expiresAt`, including millisecond boundaries.
Unavailable probes fail closed. Supported generated execution uses glibc and the
canonical `x86_64` or `aarch64` architecture names; generation can happen on a
different machine. This does not certify first-party ACFS provisioning on every
Linux distribution that can describe a matching plugin target.

Doctor, resume/completion checks, and post-install verification enforce the same
target and review interval before checking plugin commands. An already-installed
executable cannot turn an unsupported host or expired review into successful
verification. Each check carries its guard into the isolated verification shell.

The installer URL and SHA-256 are bound to the validated `checksums.yaml`
snapshot. A changed runtime pin is refused, and checksum verification cannot
refresh metadata to substitute another pin. Refreshing a reviewed recipe requires
revalidation and regeneration with the intended canonical inputs. Generated Bash
uses the normal ACFS orchestration and staging contracts; the separate
`plugin:install` plan fingerprint, cache, lock, and receipt workflow below remains
available when those execution features are needed.

Maintainer acceptance replay (from `packages/manifest`):

```bash
bun test src/generate.test.ts -t 'Reviewed plugin generation'
bun test src/plugin-review.test.ts src/plugin-verify.test.ts src/plugin.test.ts
bun test src/plugin-generation-security.test.ts
```

The generator acceptance fixture builds an inert archive, uses an independently
selected review, and executes generated Bash against recording installer adapters
on the actual test host. It checks deterministic output, unchanged core generation,
binding failures and concurrent input changes before writes, and runtime target,
expiry, and pin refusals across installation and verification. It
does not install an upstream tool or qualify provisioning on another architecture.

## Verify, preview, then install

Run from a trusted checkout with the manifest package's Bun dependencies installed:

```bash
cd packages/manifest
bun run plugin:verify \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc --json

bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli --json
```

The second command prints `status: "planned"`, `mode: "dry-run"`, the dependency
closure, existing first-party prerequisites, exact installer hashes/arguments,
and `plan.planSha256`. It performs no installer downloads, subprocess checks,
or state writes. `--dry-run` makes this default explicit. There is no implicit
"install everything" selection. `--only` accepts comma-separated exact plugin
IDs. `--skip` may exclude other plugin IDs, but skipping a selected module or
any required dependency is an error, not permission to broaden or weaken a plan.

After reviewing the plan, repeat the same inputs **as the target Linux user,
not through sudo**, adding the fingerprint printed by the preview:

```bash
bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli \
  --yes --accept-plan <planSha256-from-preview> --json
```

The CLI reloads the archive and external review and reruns canonical validation.
The plan fingerprint binds package/source/archive provenance, the exact external
review bytes and validity interval, target, canonical manifest and checksum bytes,
selection, prerequisites, installer bytes, arguments, file digest/length, release URL and
format, destination, mode, and verification commands. Changed
reviewer, expiry, approval, or formatting bytes require a new preview, as do other
changed inputs. A saved plan
file is never accepted as executable authority.

The standalone installer keeps the accepted `reviewedAt <= now < expiresAt`
interval active throughout downloads, prerequisite checks, installer execution,
archive-asset and release-file publication, verification, and completion. Expiry
cancels in-flight work and prevents later actions or a successful completion
result. Failure evidence is retained under
the existing execution lock. Renew the review independently and preview the new
plan before retrying; extending a review changes the approval fingerprint.

The example target does not migrate ACFS's root installer defaults or certify
Ubuntu 26.04 support throughout ACFS. Execution checks the actual Linux OS
version, architecture, and glibc against the explicit target. Previewing a plan
on a different host is allowed; executing it there is not.

### Reviewed asset installation

A `copy_asset` action takes bytes from the exact archive snapshot accepted by
the independent review. Its destination is
`~/.acfs/plugins/<packageId>/<packageSha256>/<targetPath>`. JSON previews include
`assetDestinations` with each path, mode, digest and byte length; they never
include raw payloads. `acquisition` is `"archive"` for an asset-only selection,
`"archive_and_https"` for mixed live selections, and retains the existing
entrypoint source values for installer-only selections.

Preview and approval use the same command and plan digest workflow above.
Assets need no downloader or installer subprocess. Before any selected file is
published, the runtime owns and rehashes all selected asset bytes, checks the
aggregate staging budget and rejects conflicting destinations. Only regular
user-owned files inside private plugin directories are accepted. Atomic
publication never replaces an existing target; matching files are reused.

Receipts, explicit interrupted-work recovery, dependency ordering and live
`--check` work for asset and mixed plans. Asset checks establish exact file
content and mode without executing the file. A changed file is unhealthy and
remains untouched if installation is retried. Package updates use a new digest
directory; no automatic upgrade, old-version deletion, PATH editing, or shell
configuration change is implied. See [plugin-authoring.md](plugin-authoring.md)
for a copy recipe.

### Reviewed raw release installation

A `release_artifact` action names one raw HTTPS file with an exact SHA-256,
positive byte length, mode, asset ID and target path. It requires independent
`release_artifact` approval and the same explicit module selection and plan
approval as other plugin actions. Its digest is declared inside the reviewed
package; it does not need an installer entry in `checksums.yaml`.

Preview and verification remain read-only. Approved installation acquires every
pending payload, rejects digest/length mismatches, and then publishes through
the same private-directory, no-clobber and journaled-recovery path as copy assets.
Files are not extracted or executed. JSON previews include their exact placement
in `assetDestinations`; `acquisition` is `"https"` for release-only selections
and `"archive_and_https"` when archive assets are also selected.

A release file can be at most 64 MiB. Combined staging in a release-bearing plan
is capped at 128 MiB, while the existing archive-asset and installer-script
budgets stay unchanged. Live checks compare installed bytes and permissions;
completed healthy releases need no redownload on retry. Missing files are
reacquired, while conflicting files are preserved and refused. See
[plugin-authoring.md](plugin-authoring.md) for the explicit raw-file recipe.

## Prepare and transport verified entrypoints

`--prepare-cache` downloads the entrypoint scripts for the reviewed selection
without installing anything. `--installer-cache` consumes those scripts locally
with **no live entrypoint fallback**. This is a plugin-plan-bound cache, not an
air-gapped installation bundle: upstream scripts may still download packages,
release archives, repositories, or other dependencies when executed.

These cache options support installer-only selections. Any selected
`copy_asset` or `release_artifact`, including one in a mixed plan, causes
`plugin_cache_unsupported_action` before cache reads, writes, or downloads.
Use the reviewed archive with the ordinary install command for asset selections.

Preview preparation first, using the same archive, review, target, and selection:

```bash
bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli \
  --prepare-cache /path/to/new-plugin-cache --json
```

This is still a dry run. It reports `operation: "prepare-cache"` and the plan
fingerprint, but makes no downloads, cache reads, directory changes, or installer
calls. Set `PLAN_SHA256` to the reviewed `plan.planSha256`, then prepare:

```bash
bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli \
  --prepare-cache /path/to/new-plugin-cache \
  --yes --accept-plan "$PLAN_SHA256" --json
```

Preparation reports `status: "cache_prepared"`, never installation completion.
It downloads and verifies all selected entrypoints before creating the output.
The output path must not exist, even as an empty directory. Identical source and
digest acquisitions are deduplicated; identical contents share one stored file.
Publication reserves a new private directory, writes and fsyncs the scripts, and
writes `manifest.json` last as the acceptance marker. Existing output is never
merged, replaced, or deleted. A failed disk publication is retained for inspection
and does not receive a success result; retry using a new output directory.

The exact selected directory contains:

```text
new-plugin-cache/
  manifest.json
  scripts/
    <sha256>.sh
```

Transport the directory, the original plugin archive, and the independently
trusted review to the target. The cache does not include the archive, review,
canonical ACFS checkout, or runtime dependencies. The target must have those
inputs and the manifest package's dependencies available separately. Cache paths
are not part of the execution fingerprint, so relocating an unchanged cache is
supported. Use normal copies that preserve private permissions, not hardlinks.

Preview on the target with `--installer-cache /path/to/transported-plugin-cache`
instead of `--prepare-cache`. The preview reports `acquisition: "cache_required"`
and `cacheValidated: false`: it validates the plan but does not read or certify the
cache. Then apply as the matching non-root target user:

```bash
bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli \
  --installer-cache /path/to/transported-plugin-cache \
  --yes --accept-plan "$PLAN_SHA256" --json
```

Each invocation rebuilds the plan from the current canonical trust files and
valid external review. The cache must match that exact plan and package digest.
Changed selections, targets, installer arguments, verification checks, package
bytes, or canonical trust files require a new matching cache. A cache cannot
extend an expired review or replace canonical installer checksums.

The consumer validates the entire selected cache before starting the runtime,
including entries for previously completed actions. It requires complete unique
coverage, declared members only, canonical JSON, exact URL/tool/hash/size bindings,
and a validity interval capped at the earlier of 30 days or the review's expiry.
Preparation cannot publish a usable cache after approval expires, and a loaded
cache rechecks validity before returning entrypoint bytes. Future-dated or expired caches, unsafe paths,
symlinks, hardlinks, special files, writable-by-others members, or corrupt scripts
are refused before installation-state writes or installer execution. Every script
is read into a bounded verified snapshot; execution never reopens mutable cache
paths. Missing or invalid caches cannot fall back to HTTPS, including on retries.

Limits are 8 MiB per script, 1 MiB for the manifest, 1,024 selected actions, and
32 MiB total script bytes. The 32 MiB runtime staging budget also counts repeated
uses of the same script per action, even when disk storage is deduplicated.
The schema is `acfs.plugin-entrypoint-cache.v1`; its fixed policy explicitly says
`entrypointFetchMode: "cache_only"`, `executionNetworkMode: "may_be_required"`,
and `transitiveClosure: "not_bundled"`.

Cache preparation and consumption cannot be combined, or mixed with `--status`
or `--recover`. Neither mode is selected through environment variables. After
interruption, inspect/recover without cache flags, then use a separate approved
`--installer-cache` invocation to retry. Normal verification, inherited locking,
receipts, and completed-dependency checks remain active during cached installs.

This plugin cache is **not interchangeable** with the first-party
[`acfs installer-cache` format](offline-artifact-pack.md): that format is keyed
to first-party manifest modules, while this one binds a reviewed plugin plan.
Neither format claims to supply transitive artifacts or eliminate networking
from arbitrary upstream installer execution.

## Execution and resume behavior

First-party dependencies must already be installed. Their canonical verification
commands run without privilege elevation; the plugin command never installs,
upgrades, or repairs them. A failed prerequisite stops before downloads. Install
missing prerequisites through the normal ACFS workflow and preview again.

By default, every pending installer is downloaded over verified HTTPS and checked
against `checksums.yaml` before **any** installer runs. With `--installer-cache`,
the same runtime instead receives verified in-memory cache snapshots and cannot
attempt a live entrypoint download. HTTPS redirects cannot downgrade TLS or
add credentials. Downloads are bounded to 8 MiB per entrypoint, 32 MiB total
staging, five redirects, and a 60-second download deadline. Script snapshots
stay in memory and are passed to fixed `/bin/bash` or `/bin/sh` runners over stdin,
not a mutable staged pathname. This is an entrypoint check, not a claim that
upstream installers bundle or cryptographically pin all transitive downloads.

Installers execute noninteractively with literal arguments, an allowlisted
environment, system `timeout`, and `setpriv --no-new-privs`. This prevents
setuid/file-capability privilege gains through exec; it is **not** a filesystem
or network sandbox. Reviewed installers still have the target user's access to
files and network services. They must work without root privileges, interactive
input, inherited credentials, shell startup injection, or an on-disk `$0` script.
The runtime does not forward API keys, tokens, or arbitrary caller environment.
Raw installer output is discarded rather than persisted or exposed as diagnostics.

A kernel `flock` serializes plugin installs for that user. The parent keeps its
locked descriptor open and passes it to execution children. If the parent dies,
surviving descendants that retain the descriptor continue to exclude a retry.
Each plan stores an atomic, fsynced, private receipt at:

```text
~/.acfs/plugin-installs/<planSha256>.json
```

Receipts record per-module `pending`, `running`, `complete`, or `failed` state and
exit codes. Normal retries skip a completed module only after its declared
executables pass fresh checks. A missing executable invalidates its checkpoint.
Failed modules can be retried; already verified dependencies are retained. A
final verification sweep must pass before the command reports completion.

Malformed, mismatched, symlinked, hardlinked, or unsafe state is refused, not
silently replaced. A receipt left with a `running` action after abrupt process
loss is ambiguous: inspect the receipt, installer processes, and installed files
before recovery. The command does not steal a live lock, blindly replay an
interrupted installer, delete evidence, or roll back arbitrary user files.
Installers have a 15-minute runtime limit and bounded TERM/KILL cleanup for their
own process groups. An entrypoint that exits zero but leaves group members behind
is failed with exit code 125 rather than marked successful. SIGINT/SIGTERM
cancellation cannot produce a success result. Deliberately detached processes,
explicitly closed descriptors, or malicious same-user code are not contained by
this mechanism; reviewed installers must not daemonize or tamper with the lease.

## Inspect and recover an interrupted installation

Use the same archive, review, target, and selection as the original installation.
These modes still rebuild and validate the plan, require a valid external review,
and run as the matching target user on the matching host. They do not accept a
saved plan or arbitrary receipt pathname as authority.

```bash
bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli --status --json
```

Status returns `status: "inspected"`, `mode: "status"`, and an `inspection`
containing the exact receipt digest, per-action state, and `recoveryEligible`.
It creates no directories or lock files, modifies no receipts, downloads nothing,
and executes no health or installer commands. It briefly takes the existing lock
for a stable snapshot. A busy lock returns `inspection.status: "busy"` with no
receipt fingerprint to approve. A recorded `complete` receipt is historical:
`healthChecked` is always false. An `incomplete` finalization without a running
action needs an ordinary approved retry, not interruption recovery.

After reviewing the interrupted actions and their possible partial effects,
set `PLAN_SHA256` to `inspection.planSha256` and `RECEIPT_SHA256` to the inspected
`inspection.receiptSha256`, then explicitly approve recovery:

```bash
bun run plugin:install \
  --archive /path/to/example-tools.tar.gz \
  --review /trusted/reviews/example-tools.json \
  --target ubuntu/26.04/x86_64/glibc \
  --only plugin.example_tools.cli \
  --recover --yes --accept-plan "$PLAN_SHA256" \
  --accept-receipt "$RECEIPT_SHA256" --json
```

Recovery acquires the existing exclusive lease and compares the exact receipt
bytes with the approved fingerprint. Changed receipts require a new inspection.
It durably preserves the original bytes in a private file named
`<planSha256>.interrupted-<receiptSha256>.json` before replacing active state.
Only `running` actions become `failed` with an unknown (`null`) exit code;
completed dependencies stay completed. The active receipt records `recoveredFrom`
so the preserved evidence is identifiable. Recovery never marks an interrupted
action successful, downloads payloads, executes plugin files, or runs installers.
A separate normal `--yes --accept-plan` invocation is required to retry; it
rechecks completed dependencies and all existing trust boundaries as usual.

Asset publication records its private staging filename and exact filesystem
identity in the receipt before making the final file visible. If interrupted,
explicit recovery checks that recorded staging inode, its reviewed content and
mode, and any matching final target. It removes only the validated staging alias
created by that action, preserving the final target and unrelated files. A
changed inode, content, mode, or unexpected hardlink refuses recovery. This also
handles interruption after the final link exists but before its temporary alias
has been removed. Recovery does not publish a missing target; the separately
approved retry installs it from the reviewed archive.

Legacy interrupted receipts without `executionProtocol: "inherited-lock-v1"`
remain inspectable but cannot use automatic recovery: an unlocked legacy lock
does not establish that an orphan installer has exited. Unknown protocols,
malformed or noncanonical machine receipts, mismatched plan/package identities,
unsafe files, and conflicting preserved evidence fail closed. Do not edit a
legacy receipt to manufacture protocol support or overwrite the evidence file.
An exact pre-existing backup is accepted after a crash between backup and state
replacement; a different backup is never overwritten.

Install command exits: `0` for a valid preview, prepared cache, verified installation,
successful status query (including busy/not-started), or completed recovery operation; `1`
for trust, planning, state, prerequisite, or execution refusal; `2` for invalid
arguments; `130`/`143` for interrupt/termination. JSON output distinguishes
`status: "planned"`, `"cache_prepared"`, `"inspected"`, `"recovered"`, `"complete"`,
and `"failed"`. Cache preparation success does not mean tools are installed.
Recovery success means state is retryable, not that tools are installed.
`plugin:verify` retains its previous output and exit
contract, including `activation: "disabled"` because it never performs installs.

## External review record

The operator selects a separately trusted review. A JSON review is not a
signature: a package author's self-issued file does not establish independent
trust. Do not generate approval automatically from an untrusted package.

```json
{
  "schema": "acfs.plugin-review.v1",
  "packageId": "example.tools",
  "version": "1.2.3",
  "sourceCommit": "0123456789abcdef0123456789abcdef01234567",
  "packageSha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "reviewer": "maintainer-identity",
  "reviewedAt": "2026-09-17T00:00:00Z",
  "expiresAt": "2026-10-17T00:00:00Z",
  "target": { "os": "ubuntu", "version": "26.04", "arch": "x86_64", "libc": "glibc" },
  "approvedCapabilities": ["verified_installer", "doctor_check", "web_metadata"]
}
```

The digest is illustrative, not an approval. Reviewers must inspect the exact
package, source revision, installer and requested capabilities. The loader checks
the compressed SHA-256 before decompression and reads the same byte snapshot.
Identity, version, commit and complete target tuple must match. All review fields
are required; unknown fields, duplicate keys, malformed times, future-dated or
expired reviews are refused. Expiration is exclusive. Every retry checks review
validity anew before planning or installation begins.

Only baseline `verified_installer`, `copy_asset`, `release_artifact`, `doctor_check`, and `web_metadata` capabilities
can be approved. Root/current-user modules, default-enabled plugins, cross-plugin
dependencies, arbitrary shell, services, release-archive extraction and the
reserved `manual_step` executor remain refused. A review cannot replace
the canonical checksum database or waive these restrictions.

## Archive contract

The required regular files are `acfs-plugin-package/plugin.json`, `README.md`,
and `LICENSE` under that same single root. Produce a portable archive with:

```bash
tar --format=ustar -czf example-tools.tar.gz acfs-plugin-package
sha256sum example-tools.tar.gz
```

Plain GNU tar and POSIX ustar are accepted. Links, devices, FIFOs, extended/sparse
headers, privileged permission bits, traversal, duplicate paths, conflicting
file/directory paths, malformed headers/padding, truncated members and trailing
payloads are refused. Paths use portable ASCII segments beginning with a letter,
digit or underscore, followed by letters, digits, underscores, dots or hyphens.

The three core files are implicitly declared. Every additional regular file must
be under `assets/`, `docs/`, or `provenance/`, declared with exactly `path` and
`sha256` in `extensions.archiveFiles`, and match its content digest:

```json
{"extensions":{"archiveFiles":[{"path":"docs/guide.md","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}}
```

Limits: 16 MiB compressed, 64 MiB expanded, 1 MiB manifest, 8 MiB per other member,
1,024 entries, and 64 KiB external review. JSON must be bounded UTF-8 with no BOM,
duplicate decoded keys, non-finite numbers or excessive nesting/node counts.
Input files must be nonempty, single-link regular files. Archive members are
never extracted, displayed, installed, or interpreted as scripts by the loader.

## APIs and verification

`loadReviewedPluginPackage` binds a real archive and independent review to the
canonical schema, merged graph, phases, capability policy and checksum map.
`loadPluginInstallPlan` reads the canonical checkout's trust files and builds a
selection-specific plan; `buildPluginInstallPlan` is its pure planning core.
`inspectPluginInstallPlan` and `recoverPluginInstallPlan` expose the same receipt
operations for a freshly validated plan; neither executes that plan.
`preparePluginInstallerCache` acquires a complete plan-specific entrypoint cache;
`loadPluginInstallerCache` validates it and returns copied script snapshots;
`executeCachedPluginInstallPlan` connects those snapshots to the existing runtime
without an alternate downloader. These APIs require a freshly reviewed plan,
not an untrusted deserialized plan object with a self-computed digest.
Low-level archive readers still return semantically untrusted `unknown` content.
Do not replace these boundaries with deserialized "valid" results or plan files.

```bash
cd packages/manifest
bun test src/plugin-archive.test.ts src/plugin-review.test.ts src/plugin-verify.test.ts
bun test src/plugin-plan.test.ts src/plugin-runtime.test.ts src/plugin-install.test.ts
bun test src/plugin-supervision.test.ts src/plugin-recovery.test.ts src/plugin-recovery-cli.test.ts
bun test src/plugin-cache.test.ts src/plugin-cache-install.test.ts
bun test src/plugin.test.ts
bun run type-check
bun run generate --validate
```

Runtime tests use real unprivileged Linux processes, kernel locks, receipt files,
and a local TLS server. Run as a non-root Linux user to exercise installation;
the root-refusal case is exercised separately under root. The canonical
archive-to-plan test additionally requires the repository and its YAML/Zod/Bun
dependencies. Local fixture execution is not a live third-party installer test.
Supervision/recovery tests kill a real parent, check the surviving lease, preserve
the ambiguous receipt, and retry without replaying completed dependencies. CLI
routing tests inject a plan loader; they do not substitute for canonical archive,
review, manifest, and checksum integration tests.
Cache integration includes real HTTPS acquisition, server shutdown, directory
transport, and local script execution, plus tamper refusals and cache-backed
retries. It proves local entrypoint acquisition, not a network-denied installation
of all transitive third-party dependencies.
