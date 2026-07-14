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

assert_eq "build_port_args" "-p 6080:6080 -p 5900:5900 -p 29999:29999" "$(build_port_args 6080 5900 29999)"

# sort_tags edge cases (regression: must not abort under set -e)
assert_eq "sort_tags: only latest"     "latest"  "$(printf 'latest\n'      | sort_tags)"
assert_eq "sort_tags: empty input"     ""        "$(printf ''              | sort_tags)"
assert_eq "sort_tags: no latest"       $'5.2\n5.1' "$(printf '5.1\n5.2\n'  | sort_tags)"
# annotate_local: '.' must be literal, not regex wildcard
assert_eq "annotate_local: dot is literal" $'5.25\n5x25 [local]' "$(printf '5.25\n5x25\n' | annotate_local '5x25')"

[ "$fail" = 0 ] && printf '\nALL PASS\n' || { printf '\nFAILURES\n'; exit 1; }
