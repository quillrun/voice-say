"""The app-run daemon exits when the app's end of its stdin closes."""
import os
import threading

from voice_say.http_server import exit_when_closed


def test_on_close_runs_when_the_writer_closes():
    read_fd, write_fd = os.pipe()
    closed = threading.Event()
    with os.fdopen(read_fd, "rb", buffering=0) as stream:
        exit_when_closed(stream, closed.set)
        os.write(write_fd, b"still here")
        assert not closed.wait(0.2)
        os.close(write_fd)
        assert closed.wait(2)
