# ursim-docker-launcher — run the Universal Robots simulator (URSim) in Docker with one command

A small, dependency-light Bash launcher for the official **Universal Robots URSim**
Docker simulators — **e-Series** (PolyScope 5), **CB3** (PolyScope 3) and
**PolyScope X**. It fetches available versions live from Docker Hub, lets you pick a
robot model and version from an arrow-key menu, starts (or resumes) the container,
opens the web UI, and even starts Docker for you if it's not running.

If you develop or test **UR3 / UR5 / UR8L / UR10 / UR16 / UR15 / UR18 / UR20 / UR30**
programs, URCaps, or RTDE / dashboard integrations and you're tired of typing long
`docker run` commands, this is for you.

```bash
./ursim.sh            # interactive: pick generation → version → robot model
./ursim.sh --e        # e-Series, skip the first menu
./ursim.sh --cb3      # CB3
./ursim.sh --px       # PolyScope X
```

A PolyScope X sim and an e-Series/CB3 sim can run **at the same time** — their ports
don't overlap, and PolyScope X takes the first free host port from `8000`.

## Features

- **Live version list** — pulls URSim tags straight from Docker Hub, newest first,
  and marks images you've already pulled with `[local]`. Works offline (falls back
  to local images).
- **Arrow-key menus** — pick generation, version, and robot model with ↑/↓ + Enter.
  Pure Bash, no `fzf`/`gum` needed; numbered fallback when there's no terminal.
- **Any robot model** — e-Series (UR3, UR5, UR10, UR16, UR15, UR18, UR20, UR30), CB3
  (UR3, UR5, UR10, UR16) and PolyScope X (UR3, UR5, UR8L, UR10, UR16, UR18, UR20,
  UR30), plus a **Custom…** entry for new models.
- **Resume or recreate** — detects an existing container for that generation and
  version and offers resume / recreate / cancel.
- **One-click web UI** — prints and auto-opens the simulator in your browser
  (`open` / `xdg-open` / `wslview` / `explorer.exe`): noVNC for e-Series/CB3, the
  PolyScope X HTTP UI for `--px`.
- **Run several sims at once** — PolyScope X grabs the first free host port from
  `8000`, so it coexists with an e-Series sim on `6080`.
- **Auto-starts Docker** — if the Docker daemon is down, it launches Docker Desktop
  (macOS / Windows / WSL) or the engine via `systemctl` (Linux) and waits.
- **Cross-platform** — macOS, Linux, WSL, and Windows (Git Bash).
- **Persistent programs & settings** — bind-mounts a `programs/` folder next to the
  script (created automatically) for your `.urp` programs, and keeps PolyScope GUI
  settings and URCaps in named volumes per version. PolyScope X applications get
  their own `programs-px/` folder.

## Requirements

- [Docker](https://www.docker.com/) (Desktop or Engine)
- `curl` and `jq`
- Bash (works with the macOS system Bash 3.2)

## Install

```bash
git clone https://github.com/palmmaximilian/ursim-docker-launcher.git
cd ursim-docker-launcher
chmod +x ursim.sh
./ursim.sh
```

## Usage

```bash
./ursim.sh                 # full interactive flow
./ursim.sh --e             # e-Series (PolyScope 5), skip generation menu
./ursim.sh --cb3           # CB3 (PolyScope 3)
./ursim.sh --px            # PolyScope X
./ursim.sh --no-browser    # don't auto-open the UI (link still printed)
./ursim.sh --help
```

Once a container is running, open the simulator in your browser:

- **e-Series / CB3 (noVNC):** <http://localhost:6080/vnc.html?host=localhost&port=6080>
- **PolyScope X:** <http://localhost:8000> (or whichever free port it picked — the
  launcher prints it)

The launcher opens this for you automatically.

## Configuration

| Environment variable | Default | Description |
|--|--|--|
| `URSIM_PROGRAMS` | `programs/` next to `ursim.sh` (auto-created) | host directory bind-mounted to `/ursim/programs` (e-Series, CB3) |
| `URSIM_PROGRAMS_PX` | `programs-px/` next to `ursim.sh` (auto-created) | host directory bind-mounted to `/ur/bin/backend/applications` (PolyScope X) |
| `PX_UI_PORT` | first free port from `8000` | host port for the PolyScope X web UI |
| `OPEN_BROWSER` | `1` | set to `0` to disable auto-opening the UI (same as `--no-browser`) |

```bash
URSIM_PROGRAMS=~/robot/programs ./ursim.sh --e
PX_UI_PORT=9000 ./ursim.sh --px
```

## How it works

The launcher wraps `docker run` / `docker start` for the official images
[`universalrobots/ursim_e-series`](https://hub.docker.com/r/universalrobots/ursim_e-series),
[`universalrobots/ursim_cb3`](https://hub.docker.com/r/universalrobots/ursim_cb3) and
[`universalrobots/ursim_polyscopex`](https://hub.docker.com/r/universalrobots/ursim_polyscopex):

- **Container name:** `ursim-support-<generation>-<version>`
- **Named volumes** (e-Series / CB3, persist per generation and version):
  `ursim-support-gui-<generation>-<version>`, `ursim-support-urcaps-<generation>-<version>`
- **Ports:**
  - e-Series: `6080` (noVNC) `5900` (VNC) `29999` (dashboard) `30001–30004` (primary/secondary/realtime) `30020` (interpreter) `22` (ssh)
  - CB3: `6080` `5900` `29999`
  - PolyScope X: one host port (default: first free from `8000`) → container `80` (HTTP UI, no VNC)
- **PolyScope X extras** (per Universal Robots' image docs): runs `--privileged`, on the
  `bridge` network, with `--add-host host.docker.internal:host-gateway`, and is passed
  `HOST_ARCH` (`arm64` on Apple Silicon) plus `ROBOT_TYPE` instead of `ROBOT_MODEL`.

## Tests

```bash
bash tests/ursim_test.sh
```

## Keywords

Universal Robots simulator, URSim, UR simulator, PolyScope simulator, PolyScope X
simulator, UR robot Docker, cobot simulator, UR3 UR5 UR10 UR16 UR20 UR30 simulator,
e-Series, CB3, noVNC, RTDE, URCap development, offline robot programming.

## License

MIT
