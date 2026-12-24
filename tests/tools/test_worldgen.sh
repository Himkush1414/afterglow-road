#!/usr/bin/env bash
# Unit tests of the world generator (tools/worldgen/tests), one process per
# test class, several at a time. Exits non-zero when any class fails.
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
# The sample world most modules start from is made once; they read it.
WORLDGEN_TEST_CACHE="$(mktemp -d)"
export WORLDGEN_TEST_CACHE
trap 'rm -rf "${WORLDGEN_TEST_CACHE}"' EXIT
"${PY}" -c 'from tools.worldgen.tests import sample; sample.store()'
# One process per test class (a class shares nothing with the others of its
# module), so that a long module does not hold up the end. unittest itself
# lists them, so none is missed. Each output is printed whole when it ends.
classes="$("${PY}" - <<'EOF'
import unittest

def cases(suite):
    for t in suite:
        yield from cases(t) if isinstance(t, unittest.TestSuite) else [t]

found = unittest.defaultTestLoader.discover("tools/worldgen/tests", top_level_dir=".")
print(*sorted({f"{type(t).__module__}.{type(t).__qualname__}" for t in cases(found)}), sep="\n")
EOF
)"
printf '%s\n' "${classes}" | xargs -P "${jobs}" -I{} bash -c '
	rc=0
	out="$("${PY}" -m unittest -v "$1" 2>&1)" || rc=1
	printf "== %s\n%s\n" "${1##*tests.}" "${out}"
	exit "${rc}"' _ {}
