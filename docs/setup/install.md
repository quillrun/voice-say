# Install

Get voice-say running locally: prerequisites, the plug-and-play `make` flow, and a health check.

voice-say is a **local** text-to-speech system. There are no API keys, and with the
default setup your text and audio never leave the Mac. The first render downloads the voice model
and a spaCy English model once, and read-along fetches Apple's speech asset once. A single Python daemon owns the render pipeline; thin clients (the `voice-say`
command line and a macOS app) talk to it over loopback HTTP at `127.0.0.1:8890`.

## Prerequisites

| Requirement | Notes |
|---|---|
| **Python 3.10–3.12** | Runs the aiohttp daemon and the `voice-say` CLI. `make setup` builds the venv with `python3.12`, else `python3.11`, else `python3.10`, else [uv](https://docs.astral.sh/uv/)'s Python 3.12. With no uv on the Mac it asks (y/N, `VOICE_SAY_INSTALL_UV=1` answers yes for CI) before running uv's installer, which puts the one `uv` file in `~/.local/bin` and edits no shell files. `SETUP_PYTHON=<path>` picks another Python. No Homebrew needed. |
| **A TTS backend** | At least one OpenAI-compatible speech backend listening locally, run as its own service outside this repo: Pocket TTS in the [Nativ](https://runnativ.ai) app (nothing to install here), or Kokoro on mlx-audio's server, installed by `make kokoro`, which needs `brew install espeak-ng` on macOS. See [backends.md](./backends.md). |
| **`afconvert`, `afplay`** | Built into macOS. The daemon joins and trims longform chunks in Python and encodes the result to AAC (`.m4a`) with `afconvert`. Elsewhere it keeps the joined `.wav`. The CLI plays with `afplay` when mpv is missing. |
| **`mpv`** (optional) | CLI playback with pause, seek and `--fast` streaming. Not needed for `--no-play` renders or for the macOS app (native `AVAudioPlayer`). |
| **`socat`** (optional) | Used by `voice-ctl` to drive the CLI's mpv IPC socket. |
| **macOS 26 + Xcode Command Line Tools** (optional) | Read-along word timings (`swiftc` builds a helper on macOS 26's Speech framework). `make setup` skips it on older macOS; read-along stays off. The macOS app needs macOS 26 and Xcode. |

## Plug-and-play flow (`make`)

With the macOS app, no terminal is needed after the build:

```sh
make setup    # venv + deps + config + `voice-say`/`voice-ctl` in ~/.local/bin
make app      # clients/macos/build/VoiceSay.app
open clients/macos/build/VoiceSay.app
```

When no LaunchAgent runs this repo's daemon, the app starts it itself (the daemon venv's
Python, `-m voice_say.http_server`, on the port the app talks to), shows it in
Settings › Services with Start, Restart and Stop, and stops it when the app quits. Its output
goes to `~/Library/Logs/VoiceSay/daemon.log`. A daemon already answering, such as one started
with `make run`, is used as it is and left running.

From the terminal:

```sh
make setup    # venv + deps + config + `voice-say`/`voice-ctl` in ~/.local/bin
export PATH="$HOME/.local/bin:$PATH"   # if make setup said it is not on PATH
make doctor   # optional: check deps (Python or uv, afconvert, optional mpv / socat)
VOICE_SAY_DEFAULT_BACKEND=nativ make run   # terminal 1: the daemon, speaking through Nativ
voice-say render "Hello from voice-say"   # terminal 2
```

With Kokoro instead of Nativ:

```sh
make kokoro       # one time: the backend in its own venv (needs brew install espeak-ng)
make kokoro-run   # terminal 1: the backend on 127.0.0.1:8000
make run          # terminal 2: the daemon (reads port from config/env)
voice-say render "Hello from voice-say"   # terminal 3
```

`make setup` builds the daemon venv, installs the package + the `voice-say`/`voice-ctl` CLI
(into `~/.local/bin`), and seeds `config.local.toml`. macOS's default `PATH` does not
include `~/.local/bin`; when yours does not, `make setup` ends by saying so, and
`voice-say` is "command not found" until you add it. To keep it for new terminals:

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
```

`make run` starts **only the daemon** — it does not start any TTS backend. Backends
are separate services; bring one up first (`make kokoro-run` for the default, or see
[backends.md](./backends.md)), then start the daemon.

## Optional: start the daemon at login (launchd)

`make run` keeps the daemon in a terminal, and the app runs it only while the app is open.
To have macOS start it at login instead, with the app's Start/Restart/Stop controls driving
launchd, install the LaunchAgent
template from the repo root after `make setup`:

```sh
sed -e "s|__PYTHON__|$PWD/daemon/.venv/bin/python|g" \
    -e "s|__WORKDIR__|$PWD/daemon|g" \
    -e "s|__LOGDIR__|$HOME/Library/Logs|g" \
    daemon/launchd/local.voicesay.daemon.plist.example \
  > ~/Library/LaunchAgents/local.voicesay.daemon.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.voicesay.daemon.plist
curl -s http://127.0.0.1:8890/health
```

To remove it: `launchctl bootout gui/$(id -u)/local.voicesay.daemon`, then delete the plist.
The speech backend is not covered by this; start it as before.

## Optional: move old audio aside (retention job)

`voice_say.retention` moves audio that was played to the end and not played again
for 180 days into `voice-archive/.cold/` (starred and bookmarked entries stay). The
row and transcript stay in the library, and `GET /audio/{ts}` still serves a moved
file. Nothing is deleted, and no disk space is freed. Adding `--purge` deletes that old audio
for good, including what was already moved to `.cold/`. Try it first with `.venv/bin/python -m voice_say.retention --dry-run`
from `daemon/`. To run it monthly (04:00 on the 1st), install its LaunchAgent the
same way:

```sh
sed -e "s|__PYTHON__|$PWD/daemon/.venv/bin/python|g" \
    -e "s|__WORKDIR__|$PWD/daemon|g" \
    -e "s|__LOGDIR__|$HOME/Library/Logs|g" \
    daemon/launchd/local.voicesay.retention.plist.example \
  > ~/Library/LaunchAgents/local.voicesay.retention.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.voicesay.retention.plist
```

`--cold-days N` changes the age (`0` turns the job off); `--purge` deletes old audio
instead of moving it.

## Verify

With the daemon running, hit the health endpoint:

```sh
curl http://127.0.0.1:8890/health
```

A healthy daemon returns a JSON body. For a deeper probe that also checks backend
reachability:

```sh
curl 'http://127.0.0.1:8890/health?deep=1'
```

If `curl` cannot connect, the daemon is not running — re-run `make run`. The CLI
surfaces this same condition as exit code `6` (daemon unreachable).

## Next steps

- [configuration.md](./configuration.md) — every config key, precedence, and the
  equivalent environment variables.
- [customization.md](./customization.md) — change voice/backend, tune the
  say/render threshold, define your own tags, change ports, enable CORS.
- [backends.md](./backends.md) — bring up each backend and the speech contract.
- [../../clients/macos/README.md](../../clients/macos/README.md) — build and run the
  native macOS app (`make app`), its full-window Settings screen, and the
  procedurally generated app icon.
- [distribution.md](./distribution.md) — the source/repo distribution model (build
  locally, no Apple ID); plus the optional Developer ID + notarization path if you
  ever hand a prebuilt app to another Mac.
