#!/bin/bash
# Plain-bash unit tests for ursim.sh pure functions. No network, no docker.
set -u
DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$DIR/ursim.sh"   # source guard prevents main() from running

fail=0
assert_eq() { # $1=desc $2=expected $3=actual
  if [ "$2" = "$3" ]; then
    printf 'ok   - %s\n' "$1"
  else
    printf 'FAIL - %s\n      expected: [%s]\n      actual:   [%s]\n' "$1" "$2" "$3"
    fail=1
  fi
}

# tests appended by later tasks

assert_eq "e-series image"  "universalrobots/ursim_e-series" "$(gen_config e-series image)"
assert_eq "cb3 image"       "universalrobots/ursim_cb3"      "$(gen_config cb3 image)"
assert_eq "e-series ports"  "6080 5900 29999 30001 30002 30003 30004 30020 22" "$(gen_config e-series ports)"
assert_eq "cb3 ports"       "6080 5900 29999"                "$(gen_config cb3 ports)"
assert_eq "e-series models" "UR3 UR5 UR10 UR16 UR15 UR18 UR20 UR30" "$(gen_config e-series models)"
assert_eq "cb3 models"      "UR3 UR5 UR10 UR16"              "$(gen_config cb3 models)"

# --- polyscopex generation ---
assert_eq "px image"          "universalrobots/ursim_polyscopex" "$(gen_config polyscopex image)"
assert_eq "px ports"          ""                                 "$(gen_config polyscopex ports)"
assert_eq "px models"         "UR3 UR5 UR8L UR10 UR16 UR18 UR20 UR30" "$(gen_config polyscopex models)"
assert_eq "px model_env"      "ROBOT_TYPE"                       "$(gen_config polyscopex model_env)"
assert_eq "px programs_mount" "/ur/bin/backend/applications"     "$(gen_config polyscopex programs_mount)"
assert_eq "px privileged"     "yes"                              "$(gen_config polyscopex privileged)"

# --- new fields on the existing generations ---
assert_eq "e-series model_env"      "ROBOT_MODEL"       "$(gen_config e-series model_env)"
assert_eq "cb3 model_env"           "ROBOT_MODEL"       "$(gen_config cb3 model_env)"
assert_eq "e-series programs_mount" "/ursim/programs"   "$(gen_config e-series programs_mount)"
assert_eq "cb3 programs_mount"      "/ursim/programs"   "$(gen_config cb3 programs_mount)"
assert_eq "e-series privileged"     "no"                "$(gen_config e-series privileged)"
assert_eq "cb3 privileged"          "no"                "$(gen_config cb3 privileged)"

# --- unknown field must fail loudly, not echo nothing and succeed ---
assert_eq "unknown field exits 1"  "1" "$(gen_config e-series bogus 2>/dev/null; echo $?)"
assert_eq "unknown field is quiet on stdout" "" "$(gen_config e-series bogus 2>/dev/null)"
assert_eq "unknown gen exits 1"    "1" "$(gen_config nope image 2>/dev/null; echo $?)"

TAGS_IN=$'5.24\nlatest\n5.25\n5.9\n5.25.2\n5.10'
TAGS_OUT=$'latest\n5.25.2\n5.25\n5.24\n5.10\n5.9'
assert_eq "sort_tags: latest first then version desc" "$TAGS_OUT" "$(printf '%s\n' "$TAGS_IN" | sort_tags)"

LOCALS=$'5.25\nlatest'
IN=$'latest\n5.25\n5.24'
OUT=$'latest [local]\n5.25 [local]\n5.24'
assert_eq "annotate_local marks pulled tags" "$OUT" "$(printf '%s\n' "$IN" | annotate_local "$LOCALS")"

# sort_tags edge cases (regression: must not abort under set -e)
assert_eq "sort_tags: only latest"     "latest"  "$(printf 'latest\n'      | sort_tags)"
assert_eq "sort_tags: empty input"     ""        "$(printf ''              | sort_tags)"
assert_eq "sort_tags: no latest"       $'5.2\n5.1' "$(printf '5.1\n5.2\n'  | sort_tags)"
# annotate_local: '.' must be literal, not regex wildcard
assert_eq "annotate_local: dot is literal" $'5.25\n5x25 [local]' "$(printf '5.25\n5x25\n' | annotate_local '5x25')"

# --- host_arch ---
assert_eq "host_arch x86_64"  "amd64" "$(host_arch x86_64)"
assert_eq "host_arch arm64"   "arm64" "$(host_arch arm64)"
assert_eq "host_arch aarch64" "arm64" "$(host_arch aarch64)"
assert_eq "host_arch unknown falls back to amd64" "amd64" "$(host_arch riscv64)"
assert_eq "host_arch no arg uses uname" "$(host_arch "$(uname -m)")" "$(host_arch)"

# --- find_free_port ---
if command -v python3 >/dev/null 2>&1; then
  # python3 grabs an ephemeral port, writes it to a file, then holds it open.
  PORTFILE="$(mktemp)"
  python3 -c 'import socket,sys,time
s = socket.socket()
s.bind(("127.0.0.1", 0))
s.listen(5)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
time.sleep(30)' "$PORTFILE" &
  PYPID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$PORTFILE" ] && break; sleep 0.2; done
  BUSY="$(cat "$PORTFILE")"

  assert_eq "find_free_port skips a busy port" "skipped" \
    "$(r="$(find_free_port "$BUSY")"; [ "$r" != "$BUSY" ] && [ "$r" -gt "$BUSY" ] && echo skipped || echo "returned $r")"

  kill "$PYPID" 2>/dev/null || true
  wait "$PYPID" 2>/dev/null || true
  rm -f "$PORTFILE"

  # the same port, now released, is free again -> returned as-is
  assert_eq "find_free_port returns a free start port" "$BUSY" "$(find_free_port "$BUSY")"
else
  printf 'skip - find_free_port tests (no python3)\n'
fi

# --- container_name: generation in the name (every repo publishes `latest`) ---
assert_eq "container_name e-series"   "ursim-support-e-series-5.25"    "$(container_name e-series 5.25)"
assert_eq "container_name polyscopex" "ursim-support-polyscopex-10.13.0" "$(container_name polyscopex 10.13.0)"
assert_eq "container_name latest does not collide across gens" "no-collision" \
  "$([ "$(container_name e-series latest)" != "$(container_name cb3 latest)" ] && echo no-collision || echo COLLIDES)"

# --- programs_host_dir ---
PROGRAMS_DIR="/hostpath/programs"
PROGRAMS_PX_DIR="/hostpath/programs-px"
assert_eq "programs_host_dir e-series"   "/hostpath/programs"    "$(programs_host_dir e-series)"
assert_eq "programs_host_dir cb3"        "/hostpath/programs"    "$(programs_host_dir cb3)"
assert_eq "programs_host_dir polyscopex" "/hostpath/programs-px" "$(programs_host_dir polyscopex)"

# --- build_run_args: one argument per line ---
PX_EXPECTED=$'-p\n8000:80\n--add-host\nhost.docker.internal:host-gateway\n--network\nbridge\n--privileged\n-e\nHOST_ARCH='"$(host_arch)"$'\n-e\nROBOT_TYPE=UR20\n-v\n/hostpath/programs-px:/ur/bin/backend/applications\n--name\nursim-support-polyscopex-10.13.0\nuniversalrobots/ursim_polyscopex:10.13.0'
assert_eq "build_run_args polyscopex" "$PX_EXPECTED" "$(build_run_args polyscopex 10.13.0 UR20 8000)"

E_EXPECTED=$'-p\n6080:6080\n-p\n5900:5900\n-p\n29999:29999\n-p\n30001:30001\n-p\n30002:30002\n-p\n30003:30003\n-p\n30004:30004\n-p\n30020:30020\n-p\n22:22\n-e\nROBOT_MODEL=UR5\n-v\n/hostpath/programs:/ursim/programs\n--mount\nsource=ursim-support-gui-e-series-5.25,target=/ursim/GUI\n--mount\nsource=ursim-support-urcaps-e-series-5.25,target=/ursim/.urcaps\n--name\nursim-support-e-series-5.25\nuniversalrobots/ursim_e-series:5.25'
assert_eq "build_run_args e-series" "$E_EXPECTED" "$(build_run_args e-series 5.25 UR5 "")"

# a host path with a space must stay one argument (one line)
PROGRAMS_PX_DIR="/host path/programs-px"
assert_eq "build_run_args keeps spaced path on one line" "/host path/programs-px:/ur/bin/backend/applications" \
  "$(build_run_args polyscopex 10.13.0 UR20 8000 | grep -F '/host path/')"
PROGRAMS_PX_DIR="/hostpath/programs-px"

# --- window_top <cur> <top> <rows> : scroll window that keeps the cursor visible ---
assert_eq "window_top: cursor inside window, no scroll"  "0"  "$(window_top 3 0 10)"
assert_eq "window_top: cursor below window scrolls down" "1"  "$(window_top 10 0 10)"
assert_eq "window_top: cursor above window scrolls up"   "5"  "$(window_top 5 8 10)"
assert_eq "window_top: wrap to last item pins to bottom" "37" "$(window_top 46 0 10)"
assert_eq "window_top: wrap to first item pins to top"   "0"  "$(window_top 0 37 10)"
assert_eq "window_top: window taller than list stays 0"  "0"  "$(window_top 2 0 50)"

[ "$fail" = 0 ] && printf '\nALL PASS\n' || { printf '\nFAILURES\n'; exit 1; }
