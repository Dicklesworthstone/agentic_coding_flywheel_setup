#!/usr/bin/env bash
# Nothing loads this file, but it must stay in the checksum ledger: the
# updaters released up to v0.12.1 refuse a new version whose ledger lacks it
# (REQUIRED in update_bootstrap_files), so deleting it would leave existing
# installations unable to update.
