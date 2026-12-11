"""Small daemon fixes: stale temp files are swept at startup, the local
config is written atomically (and a broken one is refused, not
overwritten), and cancelling an episode that is already
saving answers 409 instead of a false ok."""
from __future__ import annotations

import asyncio
import math
import os
import shutil
import subprocess
import time
from array import array
from pathlib import Path

import pytest
from aiohttp.test_utils import TestClient, TestServer

from voice_say import _sinks, config
from voice_say.http_server import STATE_KEY, build_app


def test_sweep_removes_only_old_vs_files(tmp_path):
    old, fresh, other = tmp_path / "vs-lf-0001-a.wav", tmp_path / "vs-pad-b.wav", tmp_path / "keep.wav"
    for p in (old, fresh, other):
        p.write_bytes(b"x")
    past = time.time() - 2 * _sinks.STALE_TEMP_S
    os.utime(old, (past, past))
    os.utime(other, (past, past))
    assert _sinks.sweep_stale_temps(root=tmp_path) == 1
    assert not old.exists() and fresh.exists() and other.exists()


def test_local_config_write_is_atomic(tmp_path, monkeypatch):
    path = tmp_path / "config.local.toml"
    monkeypatch.setenv("VOICE_SAY_CONFIG", str(path))
    config.write_local({"default_voice": "a"})
    import tomli_w

    def boom(*_a, **_k):
        raise OSError("disk full")
    monkeypatch.setattr(tomli_w, "dump", boom)
    with pytest.raises(OSError):
        config.write_local({"default_voice": "b"})
    assert 'default_voice = "a"' in path.read_text()          # old file intact


def test_broken_local_config_is_an_error_not_overwritten(tmp_path, monkeypatch):
    path = tmp_path / "config.local.toml"
    path.write_text('data_root = "/x"\ncors_origins = \n')            # a hand-edit typo
    monkeypatch.setenv("VOICE_SAY_CONFIG", str(path))
    with pytest.raises(config.ConfigError, match="cannot parse"):
        config.write_local({"default_voice": "b"})
    assert path.read_text().startswith('data_root = "/x"')              # left as it was


@pytest.mark.parametrize("raw", ["*", ["http://a"], "http://a, http://b"])
def test_cors_origin_refuses_wildcards_and_lists(raw):
    with pytest.raises(config.ConfigError):
        config._resolve_cors_origin(raw)
    assert config._resolve_cors_origin(" http://localhost:5173 ") == "http://localhost:5173"


needs_afconvert = pytest.mark.skipif(not Path(_sinks.AFCONVERT).exists(),
                                     reason="needs macOS's afconvert")


@needs_afconvert
@pytest.mark.parametrize("rate", [22050, 24000, 48000])
def test_resume_lead_keeps_the_backends_sample_rate(tmp_path, rate):
    pcm = tmp_path / "draft.wav"
    tone = [int(9000 * math.sin(2 * math.pi * 220 * i / rate)) for i in range(rate // 2)]
    _sinks._write_pcm(pcm, array("h", tone), rate)
    m4a = tmp_path / "draft.m4a"
    subprocess.run([_sinks.AFCONVERT, "-f", "m4af", "-d", "aac", str(pcm), str(m4a)], check=True)
    wav = _sinks.decode_to_wav(m4a)
    try:
        assert _sinks._wav_layout(wav)[2] == rate
    finally:
        wav.unlink(missing_ok=True)


@needs_afconvert
@pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="needs ffmpeg to make the mp3")
def test_an_mp3_draft_from_before_2_2_still_decodes(tmp_path):
    mp3 = tmp_path / "draft.mp3"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                    "sine=frequency=220:sample_rate=22050:duration=0.5", str(mp3)], check=True)
    wav = _sinks.decode_to_wav(mp3)
    try:
        assert _sinks._wav_layout(wav) == (1, 2, 22050)
        # Core Audio keeps the encoder's ~75 ms of edge padding, silence the trim removes.
        assert _sinks.probe_duration_s(wav, "wav") == pytest.approx(0.5, abs=0.1)
    finally:
        wav.unlink(missing_ok=True)


def test_reload_refreshes_allowed_tags_and_max_chunks(tmp_path, monkeypatch):
    path = tmp_path / "config.local.toml"
    monkeypatch.setenv("VOICE_SAY_CONFIG", str(path))
    monkeypatch.delenv("VOICE_SAY_LONGFORM_MAX_CHUNKS", raising=False)
    monkeypatch.setattr(config, "ALLOWED_TAGS", config.ALLOWED_TAGS)
    monkeypatch.setattr(config, "LONGFORM_MAX_CHUNKS", config.LONGFORM_MAX_CHUNKS)
    path.write_text('allowed_tags = ["news"]\nlongform_max_chunks = 7\n')
    config.reload()
    try:
        assert config.ALLOWED_TAGS == ["news"] and config.LONGFORM_MAX_CHUNKS == 7
    finally:
        monkeypatch.undo()
        config.reload()


async def test_cancel_while_saving_is_409(isolated_paths, slow_concat):
    started, _ = slow_concat(0.5)
    async with TestClient(TestServer(build_app())) as cli:
        render = asyncio.create_task(cli.post(
            "/render_longform", json={"text": "x" * 1100 + "\n\n" + "y" * 1100,
                                      "backend": "test-lf", "mode": "stream"}))
        while not started.is_set():
            await asyncio.sleep(0.005)
        (episode_id,) = list(cli.server.app[STATE_KEY].episodes._episodes)
        r = await cli.post(f"/episode/{episode_id}/cancel")
        assert r.status == 409
        assert (await render).status == 200                     # the row landed


def test_normalize_tag_matches_the_apps_sanitizer():
    from voice_say.engine import normalize_tag
    assert normalize_tag("News!!") == "news"
    assert normalize_tag("  Daily Notes_v6 ") == "daily-notes-v6"
    assert normalize_tag("--a  -- b--") == "a-b"
    assert normalize_tag("!!!") == ""


def test_a_tilde_data_root_expands_to_the_home_directory(monkeypatch):
    monkeypatch.setenv("VOICE_SAY_DATA_ROOT", "~/.local/share/voice-say")
    assert config._path("data_root", "VOICE_SAY_DATA_ROOT", None) == Path.home() / ".local/share/voice-say"


def test_a_relative_data_root_is_made_absolute(monkeypatch, tmp_path):
    """The daemon hands archive paths to clients in other directories, so a
    relative data_root counts from where it was written, never the daemon's cwd."""
    local = tmp_path / "conf" / "config.local.toml"
    local.parent.mkdir()
    local.write_text('data_root = "./data"\n')
    monkeypatch.setenv("VOICE_SAY_CONFIG", str(local))
    monkeypatch.delenv("VOICE_SAY_DATA_ROOT", raising=False)
    monkeypatch.setattr(config, "_FILE", config._load_files())
    monkeypatch.chdir(tmp_path)
    assert config._path("data_root", "VOICE_SAY_DATA_ROOT", None) == (local.parent / "data").resolve()
    monkeypatch.setenv("VOICE_SAY_DATA_ROOT", "rel")
    assert config._path("data_root", "VOICE_SAY_DATA_ROOT", None) == (tmp_path / "rel").resolve()
    monkeypatch.setenv("VOICE_SAY_DATA_ROOT", "/abs/root")
    assert config._path("data_root", "VOICE_SAY_DATA_ROOT", None) == Path("/abs/root")


def test_committed_example_config_stays_generic():
    """A fresh clone runs on config.example.toml: the default backend is the
    one the setup installs, with its generic voice and an open tag list."""
    example = config._toml_load(config.DAEMON_DIR / "config.example.toml")
    assert example["default_backend"] == "kokoro"
    assert example["default_voice"] == "default"
    assert example["allowed_tags"] == []
