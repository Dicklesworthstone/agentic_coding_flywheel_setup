# Restore an exported module selection

`acfs export-config` records what is installed, but a version inventory is not a
machine image. `scripts/import-config.py` provides the reverse path for **module
selection**: validate an export, resolve its dependencies with the ordinary ACFS
installer, and optionally install that selection on the destination.

Run the helper with Python 3 from a **trusted, complete ACFS checkout**. It is a
bootstrap helper, not a new installed `acfs` subcommand. It never downloads an
installer named by the export and does not execute exported text as shell code.

## Migrate to another host

On the source host:

```bash
acfs export-config --json --output acfs-export.json
```

Copy that file to the destination. From the destination's trusted ACFS checkout,
preview the resolved plan without starting an installation:

```bash
python3 scripts/import-config.py /path/to/acfs-export.json
python3 scripts/import-config.py /path/to/acfs-export.json --json
```

After reviewing the module list and dependency plan, run:

```bash
python3 scripts/import-config.py /path/to/acfs-export.json --apply
```

The normal installer handles privileges, preflight checks, checksums and
checkpoints. For an explicitly non-interactive restore, add `--yes`. To request
its resume behavior explicitly, add `--resume`. The helper preserves the real
installer's exit status, including partial failures, rather than printing a
success result merely because it started a child process.

The default mode is **safe**, even when the source export says `vibe`. Choose
`--mode vibe` explicitly to opt into that mode on the destination. Restore
commands always include `--skip-ubuntu-upgrade`; a configuration migration is
not an implicit operating-system upgrade. Use the ordinary installer separately
for an intentional OS upgrade.

## Input and output contract

### Recover from an installer checkpoint

If a source installation was interrupted or its machine is unavailable, copy
its saved `~/.acfs/state.json` from backup. From a trusted checkout on the
replacement host, preview and then apply the saved module selection.

```bash
python3 scripts/import-config.py source-state.json --from-checkpoint --json
python3 scripts/import-config.py source-state.json --from-checkpoint --apply
```

Recovery reads the complete `module_selection.selected_modules` list. This
includes selected tools that failed before the source machine could install
them. Each recovered module becomes an explicit destination selection, and the
destination installer resolves its dependencies. The default destination mode
is `safe`. The source account, paths, version pins, completed phases, and resume
commands stay on the source machine. A legacy checkpoint without a recorded
selection cannot supply this list.

On an existing destination, add `--against-current` to preview or install only
missing modules. A saved destination inventory also works with `--against`.
To check the difference alone, add `--check` to either comparison. A checkpoint
records what was selected, so a destination comparison requires an inventory.

### Inventory exports

All three exporter formats are accepted: default YAML, `--json`, and `--minimal`.
For example, `acfs export-config --output acfs-export.yaml` can be restored with
`python3 scripts/import-config.py acfs-export.yaml --apply`.

YAML support deliberately covers the block mappings, quoted scalars and module
list emitted by ACFS, without requiring PyYAML. It does not accept arbitrary YAML
features such as tags, anchors, aliases, merge keys or multiline scalars. Use the
JSON export for other tooling rather than hand-authoring a richer YAML dialect.
Duplicate sections and fields are refused, not silently overwritten.

Minimal
files contain one canonical module ID per line, with optional blank lines and
`#` comments. UTF-8 BOM and CRLF are accepted. Use `-` to read from stdin; applying
from stdin also requires `--yes`, because the export consumes the input stream.

Empty selections, malformed IDs, duplicate JSON keys and oversized inputs are
rejected. Repeated module IDs are deduplicated without changing their order.
Unknown modules and dependency failures are rejected by the installer's existing
`--print-plan` resolver **before** installation. The helper does not maintain a
second dependency graph or bypass dependencies with `--no-deps`.

`--json` emits a preview document with schema `acfs.config-import.v1`, the
normalized module list, destination mode, installer argv and resolved plan.
It cannot be combined with `--apply`, whose terminal belongs to the installer.
`--plan-timeout` bounds each destination-export and installer-plan probe (default
60 seconds, maximum 300), not the actual installation. Each probe also has a
1 MiB combined stdout/stderr limit. `--installer /trusted/checkout/install.sh` selects another local
installer explicitly; this is an executable trust decision, not an export field.

## Install only the missing modules

For an additive restore on a host that already has ACFS, capture a **fresh
export on that destination** and supply it separately:

```bash
acfs export-config --minimal > destination.modules
python3 scripts/import-config.py source-export.yaml --against destination.modules --json
python3 scripts/import-config.py source-export.yaml --against destination.modules --apply
```

The report separates `missing`, `already_present` and `extra` modules. Only
missing modules become explicit installer selections; their dependencies still
go through the ordinary resolver. Extras are reported, never uninstalled. An
empty delta returns `status: "noop"` and does not invoke the installer at all,
including with `--apply`. It cannot fall back to the installer's full default
selection. An empty destination export is valid; an empty source export is not.

Comparison is based on the supplied snapshot (`comparison.basis` is
`supplied_export`), **not a live health check**. A stale or wrong-host destination
export can hide missing or broken tools. Omit `--against` to submit the complete
source selection to the installer, or refresh the destination export before
applying. Credentials and versions are not compared. The JSON report retains
all desired `modules` and separately records the reduced `install_modules`.
Only one input may be stdin; either stdin input requires `--yes` when applying.

### Capture the destination automatically

Run on the destination to avoid manually creating or accidentally reusing an
old comparison file:

```bash
python3 scripts/import-config.py source-export.yaml --against-current --json
python3 scripts/import-config.py source-export.yaml --against-current --apply
```

`--against-current` invokes `scripts/lib/export-config.sh --minimal` from the
**same trusted checkout** selected by `--installer`. It does not discover an
exporter on PATH or accept an executable from the source export. A system Bash
runs the companion script with shell startup hooks disabled. The exporter owns
destination-user resolution and installed-module detection; `--minimal` avoids
the unrelated tool-version inventory probes. Use the same destination user and
context for preview and apply that you would use with `acfs export-config`.

The JSON comparison has `basis: "current_export"`, and includes
`destination_exporter_argv` and `destination_diagnostics`. This is a newly
captured inventory, **not health verification**: the exporter may fall back to
recorded installation state, and presence does not verify versions, credentials
or tool functionality. Capture and apply are not a transactional host lock.

An exporter failure, invalid output, timeout or exceeded output limit prevents
both planning and installation. A successful empty inventory selects the entire
nonempty source selection, never an implicit default install. `--against` and
`--against-current` are mutually exclusive. Apply still requires its ordinary
installer plan to succeed, even after the destination export succeeds.

## Check module drift without planning an installation

`--check` compares module inventories only. It **never invokes the installer or
its dependency resolver**, including when modules are missing:

```bash
# Offline comparison; no local installer is required.
python3 scripts/import-config.py source-export.yaml --against destination.modules --check --json

# Capture the destination first, then check without planning or applying.
python3 scripts/import-config.py source-export.yaml --against-current --check --json
```

Exit **0** means every requested module is present in the destination inventory;
exit **1** means at least one requested module is missing; exit **2** means an
input, usage or exporter error. Extra destination modules do not fail the check.
JSON uses `status: "satisfied"` or `status: "missing"`, retains the ordered
comparison lists, and leaves installer argv and plan empty. Errors go to stderr,
not a misleading successful JSON report. Without `--json`, the helper names
missing modules and explicitly reports that it did not invoke the installer.

The mode requires `--against` or `--against-current` and cannot be combined with
`--apply`. A stdin input is supported without `--yes`, because checks cannot
install anything. An empty desired selection is still rejected. A successful
check is **not** catalogue/dependency validation, functional health, version
verification or credential readiness; two inventories can agree about a module
that the current catalogue no longer supports. Use ordinary preview to resolve
missing modules, and `acfs doctor` separately for health checks.

## What is deliberately not restored

The helper does not restore credentials, SSH keys, API tokens, source-host paths,
accounts, source-host state/checkpoints, arbitrary dotfiles, or recorded tool
versions. Versions in the export remain an inventory; installation uses the
selected checkout's ordinary verified installers. Extra destination modules are
not removed, and the installer retains its existing installed-module checks.
Authentication remains a separate destination-host task.

## Tests

```bash
python3 -m unittest discover -s tests/unit -p test_import_config.py -v
```

Tests use real files, pipes and subprocesses with an inert installer fixture.
They verify parsing, safe defaults, exact argv, resolver refusal, timeout cleanup,
startup-hook isolation, stdin handling, YAML handling, snapshot deltas, no-op
restores, current-destination capture, exporter refusal/limits, read-only drift
checks (including missing/satisfied/error exit codes and absent installers), and
exit-status/signal propagation. They do not
perform a privileged installation or claim a fresh Ubuntu VM end-to-end result.
