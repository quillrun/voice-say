"""Slow audio work (concat, seam pad, trim, encode) runs off the event loop:
while a longform render sits in a blocking concat, /health still answers."""
from __future__ import annotations

import asyncio
import time

from aiohttp.test_utils import TestClient, TestServer

from voice_say.http_server import build_app


async def test_health_answers_during_a_slow_concat(isolated_paths, slow_concat):
    started, t_start = slow_concat(1.0)

    async with TestClient(TestServer(build_app())) as cli:
        render = asyncio.create_task(cli.post(
            "/render_longform", json={"text": "x" * 1100 + "\n\n" + "x" * 1100,
                                      "backend": "test-lf", "mode": "stream"}))
        # Polled, not awaited via the loop: on a blocked loop nothing would
        # run until the concat returned, which is exactly what's measured.
        while not started.is_set():
            await asyncio.sleep(0.005)
        r = await cli.get("/health")
        took = time.perf_counter() - t_start[0]
        assert r.status == 200
        assert took < 0.3, f"/health answered {took:.2f}s after the concat began"
        assert (await render).status == 200
