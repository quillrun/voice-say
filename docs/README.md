# voice-say

Local text-to-speech — turn text into spoken audio on your own machine.

voice-say is a small text-to-speech system that runs on your computer. There are no API keys, and with the default setup your text and audio never leave your machine. You type or send some text, voice-say renders it to an audio file using a local speech backend, and plays it back. A single background service (the **daemon**) does all the work, and two front ends talk to it: a **macOS app** and the **`voice-say` command line** (`voice-say render` makes audio, the other commands work the library). Every render is saved to a tidy on-disk archive so you can find and replay it later.

## How it fits together

```mermaid
flowchart LR
    subgraph Clients
        APP["macOS app"]
        CLI["voice-say command line"]
    end

    DAEMON["voice-say daemon<br/>127.0.0.1:8890"]

    subgraph Backends["Speech backends (separate services)"]
        KOKORO["mlx-audio server, Kokoro<br/>127.0.0.1:8000"]
        OTHER["any OpenAI-compatible<br/>speech server"]
    end

    subgraph Artefacts["Saved on disk"]
        AUDIO["audio archive"]
        DB["voice.db (SQLite)"]
    end

    APP --> DAEMON
    CLI --> DAEMON

    DAEMON --> KOKORO
    DAEMON --> OTHER

    DAEMON --> AUDIO
    DAEMON --> DB
```

The clients never touch the speech backends directly. They all funnel through the daemon, which keeps the saved files consistent no matter how you ask for a render.

## Quickstart

Everything below assumes you are in the project folder. The first setup downloads Python packages
for the backend, and the first render downloads the voice model (about 355 MB from Hugging Face) and a
spaCy English model (about 13 MB), so it needs network access. After that, renders need no downloads.

**1. Install (one time).** This builds the Python environment, writes a local config, links the
`voice-say` commands into `~/.local/bin`, and installs the default speech backend (Kokoro) in its own
environment:

```bash
brew install espeak-ng   # for Kokoro only (mpv and socat are optional, for CLI pause and seek)
make setup
export PATH="$HOME/.local/bin:$PATH"   # if `make setup` said ~/.local/bin is not on PATH
make kokoro
```

**2. Start the backend and the daemon, then render your first line:**

```bash
make kokoro-run    # terminal 1: the speech backend on 127.0.0.1:8000
make run           # terminal 2: the daemon on 127.0.0.1:8890
voice-say render "Hello from voice-say"   # terminal 3
```

`make run` starts the daemon only — the speech backend is a separate service (see
[Backends](setup/backends.md)). The render uses the configured default backend/voice
and **plays immediately**. The audio file is saved to your archive automatically.

**3. Play it again any time** by opening the macOS app and clicking the entry in your render history, or re-run `voice-say render` with new text.

## Documentation index

### Guides
- [User guide](guide/user-guide.md) — the macOS app, start to finish
- [FAQ & troubleshooting](guide/faq.md) — common questions and quick fixes

### Setup
- [Install](setup/install.md) — get voice-say running
- [Configuration](setup/configuration.md) — every setting and its default
- [Customization](setup/customization.md) — voices, tags, and personal tweaks
- [Backends](setup/backends.md) — the speech backends and how to choose one
- [Distribution](setup/distribution.md) — the source/repo distribution model

### API reference
- [HTTP API](api/http-api.md) — the daemon's endpoints
- [CLI](api/cli.md) — the `voice-say` commands (`render` included) and their flags

### Internals
- [Architecture](internals/architecture.md) — how the pieces connect
- [Data model](internals/data-model.md) — the audio file and SQLite row a render produces
- [SSE & state](internals/sse-and-state.md) — live updates and playback memory
- [Mock mode](internals/mock-mode.md) — exercise the full render lifecycle with no model
- [Tags](internals/tags.md) — the open tag vocabulary
- [Security](internals/security.md) — the trust model and what leaves the machine
- [Diagrams](diagrams.md) — the architecture, render, streaming and data flows in one gallery

### Overview
- [Overview](product/overview.md) — what voice-say is and what it's for
- [Use cases](product/use-cases.md) — concrete scenarios

### Project
- [Working notes](../CONTRIBUTING.md) — conventions for changing this tree
- [Security notes](../SECURITY.md) — trust model in [internals/security.md](internals/security.md)
- [Issues](https://github.com/quillrun/voice-say/issues) — bugs and ideas
