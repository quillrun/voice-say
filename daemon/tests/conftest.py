"""Shared test fixtures.

The durable store is one SQLite db (`voice.db`); audio
stays as files under ARCHIVE_ROOT. `isolated_paths` redirects both into a
per-test tmp dir so tests never touch the real archive / db.
"""
from __future__ import annotations

import importlib.util
import threading
import time
from pathlib import Path

import pytest
from aiohttp import web
from aiohttp.test_utils import TestClient, TestServer

import voice_say.engine as engine
from voice_say import _db, _sinks, config
from voice_say.http_server import build_app


def pytest_configure(config: pytest.Config) -> None:
    """Fail loudly if the async plugin is missing.

    The resume / stream / cancel / finalize suite is almost entirely
    `async def` tests run under asyncio_mode='auto'. Without pytest-asyncio
    those tests are silently SKIPPED — a green-looking run that never
    exercised the feature. Error at collection time instead of letting a
    silent skip masquerade as a pass. Run via the daemon venv:
    `daemon/.venv/bin/python -m pytest`."""
    if importlib.util.find_spec("pytest_asyncio") is None:
        raise pytest.UsageError(
            "pytest-asyncio is not installed — the async resume/stream tests "
            "would silently SKIP. Install dev deps (pip install -e '.[dev]') "
            "or run via daemon/.venv/bin/python -m pytest.")


@pytest.fixture(autouse=True)
def _no_alignment(monkeypatch):
    """The daemon starts the read-along aligner when its helper is built;
    tests never run the recognizer (test_align.py injects a fake aligner)."""
    monkeypatch.setattr(config, "ALIGN_ENABLED", False)
    monkeypatch.setattr(engine, "aligner", None)


@pytest.fixture
def isolated_paths(tmp_path: Path, monkeypatch):
    """Redirect the audio archive to tmp and point the SQLite store at a
    throwaway db. Yields {'archive', 'db'}."""
    archive = tmp_path / "voice-archive"
    db = tmp_path / "voice.db"
    monkeypatch.setattr(engine, "ARCHIVE_ROOT", archive)
    monkeypatch.setattr(_sinks, "ARCHIVE_ROOT", archive)
    _db.connect(db)
    _db.init_schema()
    yield {"archive": archive, "db": db}
    _db.close()


@pytest.fixture
def catalog(monkeypatch):
    """Two launchd-managed test backends in place of the committed catalog:
    `tts-a` in the url form, `tts-b` in the older host + port form."""
    specs = {
        "tts-a": {"url": "http://127.0.0.1:9101", "model": "tts-model", "voices": ["v1"],
                  "service": {"kind": "launchd", "label": "local.voicesay.tts-a"}},
        "tts-b": {"host": "127.0.0.1", "port": 9102, "model": "tts-model", "voices": [],
                  "service": {"kind": "launchd", "label": "local.voicesay.tts-b"}},
    }
    monkeypatch.setattr(config, "load_backends", lambda: specs)
    monkeypatch.setattr(engine, "BACKENDS", engine._build_backends())
    return engine.BACKENDS


@pytest.fixture
async def client(isolated_paths):
    async with TestClient(TestServer(build_app())) as cli:
        yield cli


@pytest.fixture
async def serve():
    """Start an aiohttp app on a free loopback port: `await serve(app)` returns
    the port. Extra keyword arguments go to the AppRunner. Servers stop at teardown."""
    runners: list[web.AppRunner] = []

    async def start(app: web.Application, **runner_kwargs) -> int:
        runner = web.AppRunner(app, **runner_kwargs)
        await runner.setup()
        runners.append(runner)
        site = web.TCPSite(runner, "127.0.0.1", 0)
        await site.start()
        return site._server.sockets[0].getsockname()[1]

    yield start
    for runner in runners:
        await runner.cleanup()


@pytest.fixture
def make_backend():
    """Build a synthetic wav backend: `make_backend("id", **field_overrides)`."""
    def build(id: str, **overrides) -> engine.Backend:
        fields = dict(label=id, port=1, default_voice="af_alloy", voices=("af_alloy",),
                      supports_speed=False, supports_emotion_tags=True, accent="#888888",
                      timeout_s=60.0, output_format="wav")
        return engine.Backend(id=id, **(fields | overrides))
    return build


@pytest.fixture
def chunking_catalog(monkeypatch, make_backend):
    """Pin a synthetic single-entry catalog. A catalog entry with a large
    longform_chunk_max would fold the multi-chunk fixtures into one chunk, so
    the synthetic backend keeps the global LONGFORM_CHUNK_MAX."""
    monkeypatch.setattr(engine, "BACKENDS", {"test-stream": make_backend("test-stream")})


@pytest.fixture
def stub_sinks(monkeypatch, tmp_path, isolated_paths):
    """Stub the audio sinks + db so _finalize_longform runs with no I/O deps.

    Returns {'inserts': [...]} — the canonical rows that would have been
    written (empty after a cancel, length 1 after a finalize)."""
    inserts: list[dict] = []

    def fake_concat(wav_paths, out_stem):
        out = tmp_path / f"{out_stem}.mp3"
        out.write_bytes(b"ID3concat-mp3")
        return out

    def fake_probe(path, fmt="mp3"):
        try:
            return float(len(Path(path).read_bytes())) / 10.0
        except OSError:
            return 1.0

    def fake_insert(entry):
        inserts.append(dict(entry))

    monkeypatch.setattr(engine._sinks, "concat_wavs_to_archive", fake_concat)
    monkeypatch.setattr(engine._sinks, "probe_duration_s", fake_probe)
    monkeypatch.setattr(engine._db, "insert_render", fake_insert)
    return {"inserts": inserts}


@pytest.fixture
def created_wavs(monkeypatch) -> list[Path]:
    """Every transient chunk WAV the engine creates, so a test can assert it was cleaned up."""
    created: list[Path] = []
    real_mkstemp = engine.tempfile.mkstemp

    def tracking_mkstemp(*args, **kwargs):
        fd, name = real_mkstemp(*args, **kwargs)
        if "stream" in Path(name).name or "vs-lf" in Path(name).name:
            created.append(Path(name))
        return fd, name

    monkeypatch.setattr(engine.tempfile, "mkstemp", tracking_mkstemp)
    return created


@pytest.fixture
def render_row():
    """A complete renders row: `render_row(ts, **field_overrides)`."""
    def build(ts: str, **overrides) -> dict:
        return {"ts": ts, "kind": "render", "backend": "kokoro", "voice": "af_alloy", "speed": 1.0,
                "format": "mp3", "chars": 5, "words": 1, "duration_s": 0.0, "bytes": 100,
                "archive_name": "a.mp3", "archive_path": "/tmp/a.mp3", "text": "x",
                "tags": []} | overrides
    return build


@pytest.fixture
def slow_concat(monkeypatch, tmp_path, make_backend):
    """Longform on the backend "test-lf" with TTS and sinks stubbed and the concat
    blocking its thread. `slow_concat(seconds)` returns the event set when the
    concat begins and the perf_counter time of that moment."""
    def arm(seconds: float) -> tuple[threading.Event, list[float]]:
        started = threading.Event()
        began: list[float] = []

        async def fake_tts(*_a, **_k):
            return b"RIFF" + b"\0" * 64

        def concat(wavs, stem):
            began.append(time.perf_counter())
            started.set()
            time.sleep(seconds)
            out = tmp_path / f"{stem}.mp3"
            out.write_bytes(b"ID3")
            return out

        monkeypatch.setattr(engine, "BACKENDS", {"test-lf": make_backend("test-lf")})
        monkeypatch.setattr(engine, "_tts_post", fake_tts)
        monkeypatch.setattr(engine._sinks, "concat_wavs_to_archive", concat)
        monkeypatch.setattr(engine._sinks, "trim_chunk_silence_inplace", lambda p, **k: p)
        monkeypatch.setattr(engine._sinks, "probe_duration_s", lambda p, fmt="mp3": 1.0)
        return started, began
    return arm
