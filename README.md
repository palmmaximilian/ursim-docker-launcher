# ursim-docker-launcher — run the Universal Robots simulator (URSim) in Docker with one command

A small, dependency-light Bash launcher for the official **Universal Robots URSim**
Docker simulators — both **e-Series** (PolyScope 5) and **CB3** (PolyScope 3). It
fetches available versions live from Docker Hub, lets you pick a robot model and
version from an arrow-key menu, starts (or resumes) the container, opens the
**noVNC** web viewer, and even starts Docker for you if it's not running.

If you develop or test **UR3 / UR5 / UR10 / UR16 / UR15 / UR18 / UR20 / UR30**
programs, URCaps, or RTDE / dashboard integrations and you're tired of typing long
`docker run` commands, this is for you.

```bash
./ursim.sh            # interactive: pick generation → version → robot model
./ursim.sh --e        # e-Series, skip the first menu
./ursim.sh --cb3      # CB3
```

## Features

- **Live version list** — pulls URSim tags straight from Docker Hub, newest first,
  and marks images you've already pulled with `[local]`. Works offline (falls back
  to local images).
- **Arrow-key menus** — pick generation, version, and robot model with ↑/↓ + Enter.
  Pure Bash, no `fzf`/`gum` needed; numbered fallback when there's no terminal.
- **Any robot model** — e-Series (UR3, UR5, UR10, UR16, UR15, UR18, UR20, UR30) and
  CB3 (UR3, UR5, UR10, UR16), plus a **Custom…** entry for new models.
- **Resume or recreate** — detects an existing container for that version and offers
  resume / recreate / cancel.
- **One-click noVNC** — prints and auto-opens the PolyScope web UI in your browser
  (`open` / `xdg-open` / `wslview` / `explorer.exe`).
- **Auto-starts Docker** — if the Docker daemon is down, it launches Docker Desktop
  (macOS / Windows / WSL) or the engine via `systemctl` (Linux) and waits.
- **Cross-platform** — macOS, Linux, WSL, and Windows (Git Bash).
- **Persistent programs & settings** — bind-mounts a `programs/` folder next to the
  script (created automatically) for your `.urp` programs, and keeps PolyScope GUI
  settings and URCaps in named volumes per version.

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
./ursim.sh --no-browser    # don't auto-open noVNC (link still printed)
./ursim.sh --help
```

Once a container is running, open the simulator in your browser:

**noVNC viewer:** <http://localhost:6080/vnc.html?host=localhost&port=6080>

The launcher opens this for you automatically.

## Configuration

| Environment variable | Default | Description |
|--|--|--|
| `URSIM_PROGRAMS` | `programs/` next to `ursim.sh` (auto-created) | host directory bind-mounted to `/ursim/programs` |
| `OPEN_BROWSER` | `1` | set to `0` to disable auto-opening noVNC (same as `--no-browser`) |

```bash
URSIM_PROGRAMS=~/robot/programs ./ursim.sh --e
```

## How it works

The launcher wraps `docker run` / `docker start` for the official images
[`universalrobots/ursim_e-series`](https://hub.docker.com/r/universalrobots/ursim_e-series)
and [`universalrobots/ursim_cb3`](https://hub.docker.com/r/universalrobots/ursim_cb3):

- **Container name:** `ursim-support-<version>`
- **Named volumes** (persist per version): `ursim-support-gui-<version>`,
  `ursim-support-urcaps-<version>`
- **Ports:**
  - e-Series: `6080` (noVNC) `5900` (VNC) `29999` (dashboard) `30001–30004` (primary/secondary/realtime) `30020` (interpreter) `22` (ssh)
  - CB3: `6080` `5900` `29999`

## Tests

```bash
bash tests/ursim_test.sh
```

## Keywords

Universal Robots simulator, URSim, UR simulator, PolyScope simulator, UR robot
Docker, cobot simulator, UR3 UR5 UR10 UR16 UR20 UR30 simulator, e-Series, CB3,
noVNC, RTDE, URCap development, offline robot programming.

## License

MIT
