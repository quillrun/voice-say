"""scripts/make-venv.sh (run by `make setup`): with no Python 3.10-3.12 on PATH
the daemon venv is built by uv, and uv is installed first when missing, after a yes (VOICE_SAY_INSTALL_UV=1 or the terminal). Every
tool it calls is a stub in a bare PATH, so no Python or network is touched."""
from __future__ import annotations

import subprocess
from pathlib import Path

MAKE_VENV = Path(__file__).resolve().parents[2] / "scripts" / "make-venv.sh"


def _bare_path(tmp_path: Path) -> Path:
    """A PATH dir holding only env and sh, so no real Python or uv is found."""
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    for tool in ("/usr/bin/env", "/bin/sh"):
        (bin_dir / Path(tool).name).symlink_to(tool)
    return bin_dir


def _stub(path: Path, body: str) -> None:
    path.write_text(f"#!/bin/sh\n{body}\n")
    path.chmod(0o755)


def _run(tmp_path: Path, bin_dir: Path, **extra_env: str) -> subprocess.CompletedProcess:
    env = {"PATH": str(bin_dir), "HOME": str(tmp_path / "home"), **extra_env}
    return subprocess.run(["/bin/bash", str(MAKE_VENV)], cwd=tmp_path, env=env,
                          capture_output=True, text=True, timeout=30)


def test_without_a_python_uv_builds_the_venv(tmp_path):
    bin_dir = _bare_path(tmp_path)
    calls = tmp_path / "uv-args"
    _stub(bin_dir / "uv", f'echo "$@" > "{calls}"')
    result = _run(tmp_path, bin_dir)
    assert result.returncode == 0, result.stderr
    assert calls.read_text().split() == [
        "venv", "--seed", "--allow-existing", "--python", "3.12", "daemon/.venv"]


def test_without_uv_the_installer_runs_first_and_edits_no_shell_files(tmp_path):
    bin_dir = _bare_path(tmp_path)
    calls = tmp_path / "uv-args"
    installer = (f'/bin/mkdir -p "$UV_INSTALL_DIR"\n'
                 f'printf \'#!/bin/sh\\necho "$@" > {calls}\\n\' > "$UV_INSTALL_DIR/uv"\n'
                 f'/bin/chmod +x "$UV_INSTALL_DIR/uv"\n'
                 f'echo "$UV_NO_MODIFY_PATH" > {tmp_path / "no-modify-path"}')
    _stub(bin_dir / "curl", f"/bin/cat <<'EOF'\n{installer}\nEOF")
    result = _run(tmp_path, bin_dir, VOICE_SAY_INSTALL_UV="1")
    assert result.returncode == 0, result.stderr
    assert "astral.sh/uv/install.sh" in result.stdout
    assert (tmp_path / "home" / ".local" / "bin" / "uv").exists()
    assert (tmp_path / "no-modify-path").read_text().strip() == "1"
    assert calls.read_text().split()[:2] == ["venv", "--seed"]


def test_without_uv_and_without_a_yes_nothing_is_installed(tmp_path):
    bin_dir = _bare_path(tmp_path)
    _stub(bin_dir / "curl", f'touch "{tmp_path / "curl-ran"}"')
    result = _run(tmp_path, bin_dir)
    assert result.returncode == 1
    assert "Install uv now? [y/N]" in result.stderr
    assert not (tmp_path / "curl-ran").exists()


def test_setup_python_still_picks_the_interpreter(tmp_path):
    bin_dir = _bare_path(tmp_path)
    calls = tmp_path / "python-args"
    _stub(bin_dir / "mypython", f'[ "$1" = -m ] && echo "$@" > "{calls}"\n'
                                'case "$2" in *platform*) echo 3.11.9 ;; esac\nexit 0')
    env = {"PATH": str(bin_dir), "HOME": str(tmp_path), "SETUP_PYTHON": "mypython"}
    result = subprocess.run(["/bin/bash", str(MAKE_VENV)], cwd=tmp_path, env=env,
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stderr
    assert calls.read_text().split() == ["-m", "venv", "daemon/.venv"]
    assert "mypython (3.11.9)" in result.stdout
