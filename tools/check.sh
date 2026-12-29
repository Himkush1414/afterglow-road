#!/usr/bin/env bash
# Project checks. One line per suite, then PASS or FAIL.
#
#   tools/check.sh           # full: lint, import, unit tests, content, tool tests, size, privacy
#   tools/check.sh --quick   # lint of changed scripts, secret scan, privacy scan, tool tests
#
# Suites run at the same time, except the import, which goes first, and the
# timing tests, which run alone at the end.
# A suite that cannot run here is reported as SKIPPED with the reason; it
# never passes silently.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root}"
quick=0
[[ "${1:-}" == "--quick" ]] && quick=1

log_dir="$(mktemp -d)"
trap 'rm -rf "${log_dir}"' EXIT
max_jobs="$(nproc)"
SHARD_MB=1500  # memory a test engine may come to need with a large map
timing=0
declare -a names=()   # suites in the order they are reported
declare -A skipped=()

# Starts a suite in the background (at most max_jobs at a time); report()
# collects the results.
run() { # name command...
	local name="$1"; shift
	local log="${log_dir}/${name// /_}"
	names+=("${name}")
	while (($(jobs -rp | wc -l) >= max_jobs)); do wait -n || true; done
	(
		rc=0 start="${SECONDS}"
		"$@" >"${log}.log" 2>&1 || rc=$?
		echo "${rc} $((SECONDS - start))" >"${log}.rc"
	) &
}
# Waits for all suites, prints the failures and the summary; 1 on failure.
report() {
	wait
	local failed=0 name log rc secs
	local -a summary=()
	for name in "${names[@]}"; do
		if [[ -n "${skipped[${name}]:-}" ]]; then
			summary+=("SKIPPED  ${name} (${skipped[${name}]})")
			continue
		fi
		log="${log_dir}/${name// /_}.log"
		rc=missing secs=0
		[[ -f "${log%.log}.rc" ]] && read -r rc secs <"${log%.log}.rc"
		if [[ "${rc}" == 0 ]]; then
			summary+=("PASS     ${name}$(sed -n 's/^tests: \([0-9]* passed\).*/ (\1)/p' "${log}") ${secs} s")
			continue
		fi
		summary+=("FAIL     ${name} ${secs} s")
		failed=1
		# Failures can scroll out of the tail: list them (with their reason
		# lines) first.
		if grep -q '^FAIL  ' "${log}"; then
			printf '\n--- %s (failures) ---\n' "${name}"
			grep -A 8 '^FAIL  ' "${log}" | grep -E '^(FAIL  |      - |--$)'
		fi
		# The same for the Python suites, with the end of each traceback.
		if grep -qE '^(FAIL|ERROR): ' "${log}"; then
			printf '\n--- %s (failures) ---\n' "${name}"
			grep -E -A 40 '^(FAIL|ERROR): ' "${log}" | grep -E '^(FAIL|ERROR): |^  File|^[A-Za-z_.]*(Error|Exception|Interrupt)\b' | head -n 60
		fi
		printf '\n--- %s (last 30 lines) ---\n' "${name}"
		tail -n 30 "${log}"
	done
	printf '\n'
	printf '%s\n' "${summary[@]}"
	return "${failed}"
}
skip() { names+=("$1"); skipped["$1"]="$2"; }

venv="${root}/_local/tools/venv"
gdlint=""
if [[ -x "${venv}/bin/gdlint" ]]; then gdlint="${venv}/bin/gdlint"; elif command -v gdlint >/dev/null; then gdlint="$(command -v gdlint)"; fi

# GDScript lint and format check.
if [[ -n "${gdlint}" ]]; then
	if ((quick)); then
		mapfile -t scripts < <( { git diff --name-only origin/main...HEAD 2>/dev/null; git diff --name-only; git ls-files --others --exclude-standard; } | sort -u | grep '\.gd$' | while read -r f; do [[ -f "$f" ]] && echo "$f"; done)
	else
		mapfile -t scripts < <(git ls-files --cached --others --exclude-standard -- 'game/*.gd' 'tools/*.gd' | while read -r f; do [[ -f "$f" ]] && echo "$f"; done)
	fi
	if ((${#scripts[@]})); then
		run "gdscript lint" "${gdlint}" "${scripts[@]}"
		run "gdscript format" "$(dirname "${gdlint}")/gdformat" --check "${scripts[@]}"
	else
		skip "gdscript lint" "no scripts to check"
	fi
else
	skip "gdscript lint" "gdtoolkit not installed; run tools/setup_toolchain.sh"
fi

run "secret scan" tools/secret_scan.sh --tree
run "private terms scan" tools/private_terms_scan.sh

if ((!quick)); then
	if [[ -n "${GODOT_BIN:-}" || -x "${root}/_local/tools/godot/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64" ]]; then
		run "godot import" tools/godot.sh --headless --import
		wait  # everything below reads the imported files
		run "boot to title" bash -c 'out="$(tools/godot.sh --headless --quit-after 60 2>&1)"; echo "${out}"; grep -q "app: scene title" <<<"${out}" && ! grep -q -E "SCRIPT ERROR|^ERROR" <<<"${out}"'
		if [[ -f game/src/tests/run_tests.gd ]]; then
			# Shards share nothing: each has its own user:// folder. The budget
			# tests measure CPU time, so they run alone at the end.
			shards=$((max_jobs / 2))
			((shards < 1)) && shards=1
			((shards > 12)) && shards=12
			# Each loads the map of its own: no more of them than the free memory
			# holds, or the system kills one in the middle.
			free_mb="$(awk '/^MemAvailable/ {print int($2 / 1024)}' /proc/meminfo 2>/dev/null)"
			if [[ -n "${free_mb}" ]] && ((shards > free_mb / SHARD_MB)); then
				shards=$((free_mb / SHARD_MB))
				((shards < 1)) && shards=1
			fi
			timing=1
			for ((i = 0; i < shards; i++)); do
				run "unit tests $((i + 1)) of ${shards}" env XDG_DATA_HOME="${log_dir}/user_${i}" \
					tools/godot.sh --headless -s res://src/tests/run_tests.gd -- --shard "${i}/${shards}" --skip _budget.gd
			done
		else
			skip "unit tests" "test runner not added yet"
		fi
	else
		skip "godot import" "engine binary not found"
		skip "unit tests" "engine binary not found"
	fi
	if [[ -f tools/validate_content.py ]]; then
		run "content (sample)" python3 tools/validate_content.py game/content_sample
		if [[ -d game/content/data ]]; then
			run "content (local)" python3 tools/validate_content.py game/content
		else
			skip "content (local)" "no local content data"
		fi
		if [[ -f game/content/assetgen/trees.json ]]; then
			run "assets (local)" python3 -m tools.assetgen.validate game/content
		else
			skip "assets (local)" "no local tree preset"
		fi
	else
		skip "content" "validator not added yet"
	fi
	run "file size guard" bash -c 'big=$(git ls-files -z --cached --others --exclude-standard | xargs -0 -r find 2>/dev/null -maxdepth 0 -type f -size +95M); [[ -z "${big}" ]] || { echo "${big}"; exit 1; }'
fi

for t in tests/tools/test_*.sh; do
	run "$(basename "${t}" .sh)" bash "${t}"
done

if ((timing)); then
	wait
	run "timing tests" tools/godot.sh --headless -s res://src/tests/run_tests.gd -- --only _budget.gd
fi

if ! report; then printf 'CHECK: FAIL\n'; exit 1; fi
printf 'CHECK: PASS\n'
