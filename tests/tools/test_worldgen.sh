#!/usr/bin/env bash
# Unit tests of the world generator (tools/worldgen/tests), one process per
# test module, several at a time. Exits non-zero when any module fails.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${root}"
# The pinned tools environment (tools/setup_toolchain.sh) when it exists, else the PATH python.
export PY=python3
[[ -x _local/tools/venv/bin/python ]] && PY=_local/tools/venv/bin/python
jobs=$(($(nproc) / 2))
((jobs < 1)) && jobs=1
# One math thread per process: numpy's own thread pools in every module would
# compete for the same cores. Set after nproc, which obeys OMP_NUM_THREADS.
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1
# Each module's output is printed whole when it ends, so modules do not mix.
printf '%s\n' tools/worldgen/tests/test_*.py | xargs -P "${jobs}" -I{} bash -c '
	module="${1%.py}"
	rc=0
	out="$("${PY}" -m unittest -v "${module//\//.}" 2>&1)" || rc=1
	printf "== %s\n%s\n" "${module##*/}" "${out}"
	exit "${rc}"' _ {}
