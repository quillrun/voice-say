# Changelog

All notable changes to voice-say are documented here. Format roughly follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## 2.1.1 — 2026-12-10

### Changed
- Quickstart: a Nativ path that skips espeak-ng and Kokoro, with Nativ as the daemon's default backend. The Nativ setup doc says how to make it the default and where its entry lives for a changed port.

## 2.1.0 — 2026-12-10

### Added
- Nativ built in as a voice provider: Pocket TTS in the [Nativ](https://runnativ.ai) app on its default port 8080, eight voices. Download Pocket TTS in Nativ, then pick Nativ in Settings.

## 2.0.2 — 2026-11-29

### Added
- README: a 72-second demo video at the top (`docs/media/voicesay-demo.mp4`).

### Fixed
- macOS app: the voice picker's preview clip is keyed by backend and voice. It plays `samples/<backend>/<voice>.mp3` first, then the flat `<voice>.mp3` (bundled, then `<archive_root>/_samples` the same way), so a voice id on two backends no longer plays one clip for both, and play state follows the backend too. `build-app.sh` bundles the per-backend subfolders of `VOICE_SAY_SAMPLES`.
- macOS reader: a long paragraph no longer splits after Mr., Mrs. or another title abbreviation (the split took the title's period for a sentence end).
- A render against a backend that has never answered fails at once and says nothing is listening at its URL, with the command that starts the default backend (it waited 20 s and gave no hint).
- The daemon exits on Ctrl-C or SIGTERM while the app or another `/events` client is connected (it kept running until killed).
- `voice_say.retention --purge` deletes audio the monthly job already moved to `.cold/` (it skipped it, so no space was freed), and never deletes a file outside the archive root.
- `voice-say history` and `search` no longer print tags hidden with `--remove-tag`. `voice-say set --clear-tags` hides the render-time tags too. `voice-say set --delete` also trashes audio that retention moved to `.cold/`.
- `voice-say render`: non-ASCII text survives a non-UTF-8 locale, and `--` ends the flags so text can start with `--`. `voice-ctl toggle` and `seek` say that socat is missing instead of "no playback".
- A backslash in a `[pronounce]` value no longer fails the render. `POST /config` with a non-finite number and `GET /search` with a NUL byte return 400, and an oversize request body returns 413 (they returned 500, 500 and 400).
- macOS app: `build-app.sh` stops with one readable line when Pillow is missing and falls back to ad-hoc signing when the self-signed certificate is not a usable identity. A `voicesay.daemonURL` override is named in the "daemon isn't answering" hint. One compiler warning removed.
- macOS app: the header totals (hours, size, characters) no longer count trashed renders after a reload or a reconnect.
- `voice-say render` says the render was cancelled and exits 3 when its episode is cancelled from the app (it printed a Python traceback and exited 1).

### Changed
- Docs: the mlx-audio links point at `Neywa-Labs/mlx-audio`, and docs/setup/backends.md shows one mlx-audio server running several models (a Qwen3-TTS entry beside Kokoro).
- The example config's `data_root` is `~/.local/share/voice-say` (was `./data` inside the clone, where a re-clone or `git clean` removed the library). An existing `config.local.toml` keeps its own value.
- Docs: the privacy wording says what is true on first use. Your text and audio stay on the Mac with the default setup, and the first render downloads the Kokoro model (about 355 MB) and a spaCy English model, and read-along downloads Apple's speech asset. The Quickstart has the clone step and names the third terminal. Mock mode can be tried from a fresh clone. The HTTP API, CLI, data-model and architecture pages were checked against the code again.
- The screenshots are in sRGB.
- `voice-say render` no longer writes `voice-last.path` to the per-user temp dir (nothing read it).
- Duplicated and unused code removed in the daemon, the CLI, the app and both test suites, with no change in behaviour.

## 2.0.1 — 2026-10-27

### Fixed
- macOS app: a daemon on another port can be set with `defaults write local.voicesay.VoiceSay voicesay.daemonURL http://127.0.0.1:<port>` (the override key was undocumented and misnamed). Render before the daemon has answered says the daemon isn't answering, instead of "unknown backend kokoro". Backends are shown and probed at the `url` the daemon reports, so one on another host no longer shows as down. A voice without a sample clip has no preview row (was a disabled button). Starting a backend with no LaunchAgent points at the `service` entry in docs/setup/backends.md. The cold-start voice is `af_heart`, Kokoro's default; the User-Agent carries the app version.
- `voice-say render --out`: the copy takes the extension of the audio the backend made, with a warning when the path named another (a `.mp3` path got WAV bytes).
- `voice-say voices` says why a list is empty.
- Docs checked against the code: tag normalization, the voices response shapes, the render-gate rule, HTTP status codes (413 over-length, 409s), `/stats`, archive names, the app's folder-access permission, align and `[pronounce]` settings, the optional retention job.

### Removed
- `voice-say render --format` (it never reached the daemon; the backend decides the format).
- The pre-rename environment names (`SAY_MCP_*`, `SAY_MOCK_*`, `SAY_DEFAULT_*`, `SAY_TIMEOUT`, `SAY_*_THRESHOLD`): only `VOICE_SAY_*` is read.
- Code paths for daemons older than 2.0.0 in `voice-say render` and `voice-say restart`.

### Changed
- `voice-ctl`: the fallback that controls other apps when no voice-say player is live is an optional `media-remote` command you provide (beside `voice-ctl`, on PATH, or `$VOICE_CTL_MEDIA_REMOTE`).
- CI runs the tests on Python 3.10 too. `pyproject.toml` lists macOS, a readme and the project URLs.
- Contributing: a pull request needs `make test` (and the Swift tests for app changes); bugs and ideas go to the issues.

## 2.0.0 — 2026-10-26

First public release.
