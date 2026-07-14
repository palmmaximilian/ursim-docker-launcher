#!/bin/bash
set -euo pipefail

OPEN_BROWSER="${OPEN_BROWSER:-1}"
# Directory holding this script (resolved so the defaults work from any cwd).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Host dirs bind-mounted into the sims. Created on first run.
#   PolyScope 5/3 programs (.urp)      -> /ursim/programs
#   PolyScope X applications           -> /ur/bin/backend/applications
# Override with: URSIM_PROGRAMS=/path / URSIM_PROGRAMS_PX=/path
PROGRAMS_DIR="${URSIM_PROGRAMS:-$SCRIPT_DIR/programs}"
PROGRAMS_PX_DIR="${URSIM_PROGRAMS_PX:-$SCRIPT_DIR/programs-px}"

# ---- pure functions (unit-tested) ----

# gen_config <e-series|cb3|polyscopex> <image|ports|models|model_env|programs_mount|privileged>
#   -> echoes value. Unknown generation or field: message on stderr, return 1.
# `ports` is empty for polyscopex: its only published port is the web UI, whose host
# port is allocated at run time by find_free_port (so a PSX and an e-series sim coexist).
gen_config() {
  local gen="$1" field="$2"
  case "$gen" in
    e-series)
      case "$field" in
        image)          echo "universalrobots/ursim_e-series" ;;
        ports)          echo "6080 5900 29999 30001 30002 30003 30004 30020 22" ;;
        models)         echo "UR3 UR5 UR10 UR16 UR15 UR18 UR20 UR30" ;;
        model_env)      echo "ROBOT_MODEL" ;;
        programs_mount) echo "/ursim/programs" ;;
        privileged)     echo "no" ;;
        *) echo "unknown field: $field" >&2; return 1 ;;
      esac ;;
    cb3)
      case "$field" in
        image)          echo "universalrobots/ursim_cb3" ;;
        ports)          echo "6080 5900 29999" ;;
        models)         echo "UR3 UR5 UR10 UR16" ;;
        model_env)      echo "ROBOT_MODEL" ;;
        programs_mount) echo "/ursim/programs" ;;
        privileged)     echo "no" ;;
        *) echo "unknown field: $field" >&2; return 1 ;;
      esac ;;
    polyscopex)
      case "$field" in
        image)          echo "universalrobots/ursim_polyscopex" ;;
        ports)          echo "" ;;
        models)         echo "UR3 UR5 UR8L UR10 UR16 UR18 UR20 UR30" ;;
        model_env)      echo "ROBOT_TYPE" ;;
        programs_mount) echo "/ur/bin/backend/applications" ;;
        privileged)     echo "yes" ;;
        *) echo "unknown field: $field" >&2; return 1 ;;
      esac ;;
    *) echo "unknown generation: $gen" >&2; return 1 ;;
  esac
}

# host_arch [machine] -> amd64 | arm64  (PolyScope X needs HOST_ARCH; arm64 on Apple Silicon)
host_arch() {
  local m="${1:-$(uname -m)}"
  case "$m" in
    arm64|aarch64) echo "arm64" ;;
    *)             echo "amd64" ;;
  esac
}

# find_free_port <start> -> first free TCP port on 127.0.0.1 in [start, start+99].
# Probes with bash's /dev/tcp (no nc dependency). A successful connect means busy.
find_free_port() {
  local p="$1" end=$(( $1 + 100 ))
  while [ "$p" -lt "$end" ]; do
    if ! (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null; then
      echo "$p"
      return 0
    fi
    p=$(( p + 1 ))
  done
  echo "no free port in $1-$(( end - 1 ))" >&2
  return 1
}

# container_name <gen> <version> -> unique per generation AND version.
# The generation matters: every UR repo publishes a `latest` tag, so without it
# e-series `latest` and cb3 `latest` were the same container and shared volumes.
container_name() {
  echo "ursim-support-$1-$2"
}

# programs_host_dir <gen> -> host dir bind-mounted for that generation
programs_host_dir() {
  case "$1" in
    polyscopex) echo "$PROGRAMS_PX_DIR" ;;
    *)          echo "$PROGRAMS_DIR" ;;
  esac
}

# build_run_args <gen> <version> <model> [ui_port] -> docker run args, ONE PER LINE.
# One-per-line (not one string) so a host path containing spaces stays a single
# argument; the caller reads the lines into an array. ui_port is required for
# polyscopex (its UI is HTTP on container port 80) and unused otherwise.
build_run_args() {
  local gen="$1" version="$2" model="$3" ui_port="${4:-}"
  local image ports p name mount hostdir
  image="$(gen_config "$gen" image)"
  ports="$(gen_config "$gen" ports)"
  name="$(container_name "$gen" "$version")"
  mount="$(gen_config "$gen" programs_mount)"
  hostdir="$(programs_host_dir "$gen")"

  if [ "$gen" = "polyscopex" ]; then
    printf -- '-p\n%s:80\n' "$ui_port"
    printf -- '--add-host\nhost.docker.internal:host-gateway\n'
    printf -- '--network\nbridge\n'
  else
    for p in $ports; do printf -- '-p\n%s:%s\n' "$p" "$p"; done
  fi

  [ "$(gen_config "$gen" privileged)" = "yes" ] && printf -- '--privileged\n'

  # PolyScope X needs the host arch; PolyScope 5/3 don't.
  [ "$gen" = "polyscopex" ] && printf -- '-e\nHOST_ARCH=%s\n' "$(host_arch)"

  printf -- '-e\n%s=%s\n' "$(gen_config "$gen" model_env)" "$model"
  printf -- '-v\n%s:%s\n' "$hostdir" "$mount"

  # GUI/urcaps named volumes are a PolyScope 5/3 layout; PolyScope X has none.
  if [ "$gen" != "polyscopex" ]; then
    printf -- '--mount\nsource=ursim-support-gui-%s-%s,target=/ursim/GUI\n' "$gen" "$version"
    printf -- '--mount\nsource=ursim-support-urcaps-%s-%s,target=/ursim/.urcaps\n' "$gen" "$version"
  fi

  printf -- '--name\n%s\n' "$name"
  printf -- '%s:%s\n' "$image" "$version"
  return 0
}

# sort_tags: stdin = raw tag names; stdout = `latest` (if present) then versions desc
sort_tags() {
  local all latest rest
  all="$(cat)"
  latest="$(printf '%s\n' "$all" | grep -x 'latest' || true)"
  rest="$(printf '%s\n' "$all" | grep -vx 'latest' | grep -v '^$' \
          | sort -t. -k1,1nr -k2,2nr -k3,3nr || true)"
  [ -n "$latest" ] && echo "latest"
  [ -n "$rest" ] && printf '%s\n' "$rest"
  return 0
}

# annotate_local <local_tags_newline_list>: stdin = tags; appends " [local]" to matches
annotate_local() {
  local locals="$1" t
  while IFS= read -r t; do
    [ -z "$t" ] && continue
    if printf '%s\n' "$locals" | grep -Fqx "$t"; then
      printf '%s [local]\n' "$t"
    else
      printf '%s\n' "$t"
    fi
  done
}

# local_tags <image> -> newline list of locally-pulled tags
local_tags() {
  docker images "$1" --format '{{.Tag}}' 2>/dev/null
}

# fetch_tags <image>: stdout = sorted+annotated tag list.
# Falls back to local images if Docker Hub unreachable.
fetch_tags() {
  local image="$1" repo raw
  repo="$image"   # image is already org/name, which is the Hub repo path
  raw="$(curl -fsS "https://hub.docker.com/v2/repositories/$repo/tags?page_size=100" 2>/dev/null \
         | jq -r '.results[].name' 2>/dev/null || true)"
  if [ -z "$raw" ]; then
    echo "Docker Hub unreachable — showing locally-pulled tags only." >&2
    raw="$(local_tags "$image" || true)"   # don't let a docker hiccup abort under set -e
  fi
  printf '%s\n' "$raw" | sort_tags | annotate_local "$(local_tags "$image")"
}

# window_top <cur> <top> <rows> -> new window start that keeps <cur> visible.
# The menu shows a <rows>-tall window into the option list; this scrolls it by the
# minimum needed, so moving down past the last visible row advances by one line
# (and wrapping from the end back to 0 snaps the window back to the top).
window_top() {
  local cur="$1" top="$2" rows="$3"
  [ "$cur" -lt "$top" ] && top="$cur"
  [ "$cur" -ge $(( top + rows )) ] && top=$(( cur - rows + 1 ))
  [ "$top" -lt 0 ] && top=0
  echo "$top"
}

# term_rows -> usable menu height on the tty (option rows only), min 3.
# Leaves room for the prompt line, the status line, and the shell prompt after.
term_rows() {
  local lines
  lines="$(tput lines 2>/dev/null </dev/tty || echo 24)"
  case "$lines" in ''|*[!0-9]*) lines=24 ;; esac
  lines=$(( lines - 4 ))
  [ "$lines" -lt 3 ] && lines=3
  echo "$lines"
}

# choose <prompt> <options...> -> selected option to stdout.
# Interactive: arrow-key menu drawn on the controlling terminal (/dev/tty),
# ↑/↓ move, Enter picks, q/Esc cancels. No deps (pure bash 3.2).
# Long lists (URSim publishes ~50 tags) scroll inside a window sized to the
# terminal — drawing all N rows would push the selected row off-screen.
# Non-interactive (no tty, e.g. piped/cron): numbered fallback read from stdin.
choose() {
  local prompt="$1"; shift
  local opts=("$@") n=$#
  [ "$n" -ge 1 ] || return 1

  # No controlling terminal -> numbered fallback (menu to stderr, number from stdin).
  if ! { exec 3<>/dev/tty; } 2>/dev/null; then
    local j=1 o num
    echo "$prompt" >&2
    for o in "${opts[@]}"; do echo "  $j) $o" >&2; j=$((j+1)); done
    read -r num || return 1
    case "$num" in ''|*[!0-9]*) return 1 ;; esac
    [ "$num" -ge 1 ] && [ "$num" -le "$n" ] && { echo "${opts[$((num-1))]}"; return 0; }
    return 1
  fi

  # Interactive arrow menu on fd 3 (= /dev/tty). stdout stays clean for the result.
  local cur=0 top=0 key esc first=1 i rows up down
  rows="$(term_rows)"
  [ "$rows" -gt "$n" ] && rows="$n"
  printf '%s\n' "$prompt" >&3
  while true; do
    top="$(window_top "$cur" "$top" "$rows")"
    # cursor up over the rows drawn last pass (options + status line)
    if [ "$first" -eq 1 ]; then first=0; else printf '\033[%dA' "$(( rows + 1 ))" >&3; fi
    i="$top"
    while [ "$i" -lt $(( top + rows )) ]; do
      if [ "$i" -eq "$cur" ]; then
        printf '\033[7m\342\235\257 %s \033[0m\033[K\n' "${opts[$i]}" >&3   # reverse-video ❯ row
      else
        printf '  %s\033[K\n' "${opts[$i]}" >&3
      fi
      i=$(( i + 1 ))
    done
    # status line: position, and which way the list continues off-window
    up=""; down=""
    [ "$top" -gt 0 ] && up=" ↑more"
    [ $(( top + rows )) -lt "$n" ] && down=" ↓more"
    printf '\033[2m  [%d/%d]%s%s\033[0m\033[K\n' "$(( cur + 1 ))" "$n" "$up" "$down" >&3
    IFS= read -rsn1 key <&3 || { exec 3>&-; return 1; }
    case "$key" in
      $'\033')
        read -rsn2 esc <&3 || true
        case "$esc" in
          '[A') cur=$(( (cur - 1 + n) % n )) ;;   # up
          '[B') cur=$(( (cur + 1) % n )) ;;       # down
          '[5') read -rsn1 esc <&3 || true; cur=$(( cur - rows )); [ "$cur" -lt 0 ] && cur=0 ;;        # PgUp
          '[6') read -rsn1 esc <&3 || true; cur=$(( cur + rows )); [ "$cur" -ge "$n" ] && cur=$(( n - 1 )) ;;  # PgDn
          '')   exec 3>&-; echo "Cancelled." >&2; return 1 ;;  # bare Esc
        esac
        ;;
      'q'|'Q') exec 3>&-; echo "Cancelled." >&2; return 1 ;;
      ''|$'\n'|$'\r') exec 3>&-; echo "${opts[$cur]}"; return 0 ;;  # Enter
    esac
  done
}

# pick_generation -> echoes "e-series", "cb3" or "polyscopex"
pick_generation() {
  choose "Generation?" "e-series" "cb3" "polyscopex"
}

# pick_version <image> -> echoes bare tag (strips " [local]")
pick_version() {
  local image="$1" tags choice line
  tags="$(fetch_tags "$image")"
  # Build an array one-entry-per-line. Do NOT use unquoted $tags: the " [local]"
  # marker contains a space, so word-splitting would shatter "5.25 [local]" into
  # two bogus menu items ("5.25" and "[local]").
  local opts=()
  while IFS= read -r line; do [ -n "$line" ] && opts+=("$line"); done <<< "$tags"
  choice="$(choose "Version?" "${opts[@]}")"
  echo "${choice% \[local\]}"   # brackets escaped: unescaped [local] is a glob char-class, not literal
}

# pick_model <generation> -> echoes ROBOT_MODEL (handles Custom…)
pick_model() {
  local gen="$1" models choice custom
  models="$(gen_config "$gen" models)"
  choice="$(choose "Robot model?" $models "Custom…")"
  if [ "$choice" = "Custom…" ]; then
    read -r -p "Enter ROBOT_MODEL: " custom
    echo "$custom"
  else
    echo "$choice"
  fi
}

# browser_opener: echo the platform's URL-open command, or empty if none found
browser_opener() {
  if   command -v open         >/dev/null 2>&1; then echo "open"
  elif command -v xdg-open     >/dev/null 2>&1; then echo "xdg-open"
  elif command -v wslview      >/dev/null 2>&1; then echo "wslview"
  elif command -v explorer.exe >/dev/null 2>&1; then echo "explorer.exe"
  fi
}

# open_ui <url>: always print the URL; if enabled and an opener exists, also
# background a poll-then-open so it survives the foreground `exec docker ...`.
open_ui() {
  local url="$1"
  echo "UI: $url"
  [ "$OPEN_BROWSER" = "1" ] || return 0
  local opener; opener="$(browser_opener)"
  if [ -z "$opener" ]; then
    echo "(no browser opener found — open the link above manually)" >&2
    return 0
  fi
  ( local i
    for i in $(seq 1 60); do
      curl -fsS -o /dev/null "$url" 2>/dev/null && break
      sleep 1
    done
    echo "Opening UI in browser ..." >&2
    "$opener" "$url" >/dev/null 2>&1 || true
  ) &
}

# start_docker_daemon: best-effort platform launch of the Docker engine/Desktop.
# Returns 0 if a launch was attempted, 1 if nothing applicable was found.
start_docker_daemon() {
  case "$(uname -s)" in
    Darwin)
      [ -d "/Applications/Docker.app" ] && { open -a Docker; return 0; }
      ;;
    Linux)
      # WSL → launch Windows-side Docker Desktop
      if grep -qi microsoft /proc/version 2>/dev/null; then
        local wexe="/mnt/c/Program Files/Docker/Docker/Docker Desktop.exe"
        [ -x "$wexe" ] && { "$wexe" >/dev/null 2>&1 & return 0; }
      fi
      # Docker Desktop on Linux runs as a user systemd service
      if command -v systemctl >/dev/null 2>&1 \
         && systemctl --user list-unit-files 2>/dev/null | grep -q '^docker-desktop'; then
        systemctl --user start docker-desktop >/dev/null 2>&1 && return 0
      fi
      # Native engine as a system service (needs privileges; try without prompting)
      if command -v systemctl >/dev/null 2>&1; then
        systemctl start docker >/dev/null 2>&1 && return 0
      fi
      ;;
    *)  # Git-Bash / MSYS / Cygwin on Windows
      local cexe="/c/Program Files/Docker/Docker/Docker Desktop.exe"
      [ -x "$cexe" ] && { "$cexe" >/dev/null 2>&1 & return 0; }
      ;;
  esac
  return 1
}

# ensure_docker: make sure the daemon is reachable; if not, try to start it
# (per platform) and wait up to ~2min. Otherwise tell the user to start it.
ensure_docker() {
  docker info >/dev/null 2>&1 && return 0
  echo "Docker daemon not running." >&2
  if start_docker_daemon; then
    echo "Starting Docker ... waiting for it to come up." >&2
    local i
    for i in $(seq 1 60); do
      docker info >/dev/null 2>&1 && { echo "Docker ready." >&2; return 0; }
      sleep 2
    done
    echo "Docker did not become ready in time." >&2
    return 1
  fi
  echo "Couldn't auto-start Docker on this platform. Start it, then re-run." >&2
  return 1
}

# container_exists <name> -> 0 if a container with exact name exists
container_exists() {
  docker ps -a --format '{{.Names}}' | grep -Fxq "$1"   # -F literal, -x whole-line
}

# run_container <generation> <version> <model>
run_container() {
  local gen="$1" version="$2" model="$3"
  local name ui_port="" url hostdir line
  local args=()

  name="$(container_name "$gen" "$version")"

  if [ "$gen" = "polyscopex" ]; then
    # PolyScope X serves an HTTP UI on container port 80. Take a free host port so a
    # PolyScope X sim and an e-series sim can run at the same time.
    ui_port="${PX_UI_PORT:-$(find_free_port 8000)}"
    url="http://localhost:$ui_port"
  else
    url="http://localhost:6080/vnc.html?host=localhost&port=6080"   # noVNC
  fi

  if container_exists "$name"; then
    local action
    action="$(choose "Container $name exists:" "resume" "recreate" "cancel")"
    case "$action" in
      resume)   echo "Starting $name ..."; open_ui "$url"; exec docker start -ai "$name" ;;
      recreate) echo "Removing $name ..."; docker rm -f "$name" >/dev/null ;;
      cancel)   echo "Cancelled."; return 0 ;;
    esac
  fi

  hostdir="$(programs_host_dir "$gen")"
  mkdir -p "$hostdir"   # ensure the bind-mount source exists (consistent across OS)

  echo "Creating $name ($(gen_config "$gen" image):$version, model $model) ..."
  while IFS= read -r line; do args+=("$line"); done < <(build_run_args "$gen" "$version" "$model" "$ui_port")
  open_ui "$url"
  exec docker run -it "${args[@]}"
}

# ---- interactive main ----
main() {
  local gen=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --e|--e-series)    gen="e-series" ;;
      --cb3)             gen="cb3" ;;
      --px|--polyscopex) gen="polyscopex" ;;
      --no-browser)      OPEN_BROWSER=0 ;;
      -h|--help)
        echo "Usage: ursim.sh [--e|--cb3|--px] [--no-browser]"
        echo "  --e / --cb3 / --px   skip the generation menu (e-Series / CB3 / PolyScope X)"
        echo "  --no-browser         don't auto-open the UI (link still printed)"
        echo "Starts Docker automatically if the daemon is down (macOS / Linux / WSL / Windows)."
        echo "Env: URSIM_PROGRAMS=<dir>     host programs dir       (default: programs/ next to this script)"
        echo "     URSIM_PROGRAMS_PX=<dir>  host PolyScope X apps   (default: programs-px/)"
        echo "     PX_UI_PORT=<n>           PolyScope X UI host port (default: first free from 8000)"
        echo "     OPEN_BROWSER=0           same as --no-browser"
        return 0 ;;
      *) echo "Unknown flag: $1" >&2; return 1 ;;
    esac
    shift
  done
  ensure_docker || return 1
  [ -z "$gen" ] && gen="$(pick_generation)"
  local image version model
  image="$(gen_config "$gen" image)"
  version="$(pick_version "$image")"
  model="$(pick_model "$gen")"
  run_container "$gen" "$version" "$model"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
