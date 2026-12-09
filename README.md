<div align="center">

<img src="docs/images/icon.png" width="112" alt="voice-say icon">

# voice-say

**Turn any text into audio you keep — rendered on your Mac, saved in a library you can search.**

Local text-to-speech for macOS: a native app with read-along, a CLI your coding agent can call,
and one small daemon behind both. Kokoro by default; any OpenAI-compatible speech server plugs in.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-Apple%20silicon-lightgrey.svg)](#requirements)
[![Privacy](https://img.shields.io/badge/privacy-local%20by%20default-success.svg)](docs/internals/security.md)

<a href="docs/media/voicesay-demo.mp4"><img src="docs/media/voicesay-demo-poster.jpg" alt="Play the 72-second VoiceSay demo: a lesson rendered to an episode, read-along, the library, and a coding agent speaking when its tests pass"></a>

<sub>72-second demo · narration voice: Boson AI's Higgs Audio</sub>

</div>

## What you get

### A library for everything you've listened to

Every render is kept: the audio file, and the full transcript in a local SQLite database. Search
every transcript, star, tag, bookmark, and group episodes into series. Open a row and it plays
right there, with a waveform you can scrub.

<img src="docs/images/player.png" alt="A render opened in the library: player with waveform, bookmarks, tags">

### Read along

The reader shows the transcript next to the audio and follows the voice word by word. The word
timings come from macOS's on-device speech recognizer, measured on the audio itself, so every
voice and backend gets them. Nothing leaves the Mac.

<img src="docs/images/reader.png" alt="The reader: transcript with the part already heard bright and the rest dimmed, waveform and stats above">

### Paste text, pick a voice

Paste an article, a chapter or your own notes, give it a title or a series, choose a voice and a
speed. Long texts render in the background and land in the library when they are done; pause one
and it is kept as a draft you can resume.

<img src="docs/images/compose.png" alt="The compose screen: title, series, text, voice and speed">

### A CLI your agent can drive

`voice-say render` makes audio from a terminal or a script, and the other `voice-say` commands
work the library. Machine-readable output and stable exit codes make it easy for a coding agent;
[`skills/voice-say/SKILL.md`](skills/voice-say/SKILL.md) is a ready Agent Skill.

```bash
voice-say render "Build finished. 235 tests passed."         # speak it, file it in the library
voice-say render --no-play --json --title="Notes from this week" --file=notes.md
voice-say search "rabbit hole" --json                        # full-text search over every transcript
voice-say history --limit 5
```

### Private by default

Synthesis runs on your machine, the daemon listens on `127.0.0.1` only, and there are no accounts
or API keys. Nothing is metered: render as much as your hardware allows. With the default setup
your text and audio never leave the Mac. The first render downloads the Kokoro model from Hugging
Face and a spaCy English model once, and read-along fetches Apple's speech asset once. A backend
you configure on another host receives your text.

## Quickstart

On a Mac with Apple silicon and Homebrew:

```bash
git clone https://github.com/quillrun/voice-say && cd voice-say
brew install mpv socat ffmpeg espeak-ng python@3.12   # the daemon and Kokoro use Python 3.12
make setup            # one-time: Python env + config + `voice-say`/`voice-ctl` in ~/.local/bin
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc   # if make setup said ~/.local/bin is not on PATH
make kokoro           # one-time: the default speech backend in its own venv
make kokoro-run       # terminal 1: the backend on 127.0.0.1:8000
make run              # terminal 2: the daemon on 127.0.0.1:8890
voice-say render "Hello from voice-say"   # terminal 3: the first render downloads and loads the model, later ones are sub-second
make app              # optional: build the macOS app → clients/macos/build/VoiceSay.app
```

With [Nativ](https://runnativ.ai) as the voice instead of Kokoro, leave out `espeak-ng`, `make kokoro` and `make kokoro-run`. Download Pocket TTS in the Nativ app and keep Nativ open, then:

```bash
VOICE_SAY_DEFAULT_BACKEND=nativ make run   # terminal 1: the daemon, speaking through Nativ on 127.0.0.1:8080
voice-say render "Hello from Nativ"        # terminal 2
```

The daemon and the speech backend are separate processes; check both with
`curl 'http://127.0.0.1:8890/health?deep=1'`. Renders use the configured default backend/voice
and play immediately — saved to your archive automatically. No account, no keys. The first render
needs network access for the model downloads, and after that your text stays on your machine.

## Backends

The daemon does not synthesize audio itself: it sends each render to a speech server over the
OpenAI-compatible `POST /v1/audio/speech` contract. The default is Kokoro-82M (Apache-2.0) on
[mlx-audio](https://github.com/Neywa-Labs/mlx-audio)'s server, installed by `make kokoro`. Any other
compatible server is an entry with two fields (`url` and `model`); voices are asked from the server when
it lists them. The same mlx-audio server runs its other speech models too: an entry with the same `url`
and another `model`, such as Qwen3-TTS. [Nativ](https://runnativ.ai) is built in: download Pocket TTS in
the Nativ app, then pick Nativ in VoiceSay's Settings. See [docs/setup/backends.md](docs/setup/backends.md).

## Documentation

Start at **[docs/README.md](docs/README.md)**, the full index:

- **Guides**: [User guide](docs/guide/user-guide.md) · [FAQ & troubleshooting](docs/guide/faq.md)
- **Setup**: [Install](docs/setup/install.md) · [Configuration](docs/setup/configuration.md) · [Backends](docs/setup/backends.md) · [Customization](docs/setup/customization.md)
- **Reference**: [CLI](docs/api/cli.md) · [HTTP API](docs/api/http-api.md)
- **How it works**: [Architecture](docs/internals/architecture.md) · [Data model](docs/internals/data-model.md) · [Security](docs/internals/security.md)

## Requirements

- **macOS** with **Python 3.10–3.12** for the daemon and CLI (`make setup` uses `python3.12`, else 3.11, else 3.10; `SETUP_PYTHON=<path>` picks another).
- **`ffmpeg`** for longform chunk concat/trim.
- **`mpv` + `socat`** for CLI playback.
- At least one TTS backend reachable from the daemon (see [docs/setup/backends.md](docs/setup/backends.md)). The default, Kokoro on mlx-audio, needs an Apple silicon Mac, Python 3.12 or older and `espeak-ng`.
- **macOS 26 + Xcode** (or the Command Line Tools for read-along only) for the macOS app and for read-along word timings. Without them `make setup` skips the read-along helper; renders and the CLI work as before.

## Contributing & security

- **Contributions:** pull requests and issues are welcome. **[CONTRIBUTING.md](CONTRIBUTING.md)** has the dev setup, the tests a pull request needs and how to add a backend.
- **[SECURITY.md](SECURITY.md)** — reporting; trust model in [docs/internals/security.md](docs/internals/security.md).

## License

[MIT](LICENSE).
