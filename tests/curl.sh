#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail
cd "$(dirname "$0")/.."

python3 -IB - "$@" <<'PY'
import os
import runpy
import select
import socket
import subprocess
import sys
import time
from pathlib import Path

assets = Path("site/src/assets")
cases = runpy.run_path("tests/fixtures/heads.py")["CASES"]
host = "127.0.0.1"
proc = None

if len(sys.argv) == 1:
    with socket.socket() as probe:
        probe.bind((host, 0))
        port = probe.getsockname()[1]

    proc = subprocess.Popen(
        ["bazel-bin/site/site"],
        env=dict(os.environ, PORT=str(port)),
    )
elif len(sys.argv) == 3 and sys.argv[1] == "--external":
    port = int(sys.argv[2])
else:
    raise SystemExit("usage: bash tests/curl.sh [--external PORT]")


def asset(name):
    return (assets / name).read_bytes()


def rendered(s):
    for raw, entity in [
        (b"&", b"&amp;"),
        (b"<", b"&lt;"),
        (b">", b"&gt;"),
        (b'"', b"&quot;"),
        (b"'", b"&#39;"),
    ]:
        s = s.replace(raw, entity)

    return asset("before.html") + b"<p>" + s + b"</p>" + asset("after.html")


def expected(d):
    status = b"200 OK"
    mime = b"text/html; charset=utf-8"

    if d[0] == "Reject":
        status = b"400 Bad Request"
        mime = b"text/plain; charset=utf-8"
        body = b"Bad request\n"
    elif d[1] == "Missing":
        status = b"404 Not Found"
        body = asset("404.html")
    elif d[1] == "Health":
        mime, body = b"text/plain; charset=utf-8", b"ok"
    elif d[1] == "Style":
        mime, body = b"text/css; charset=utf-8", asset("style.css")
    elif d[1] == "Logo":
        mime, body = b"image/svg+xml", asset("logo.svg")
    else:
        assert d[1] in ("Home", "Echo")
        body = rendered(
            d[2] if d[1] == "Echo" else b"<b>Hello & welcome</b>"
        )

    return (
        b"HTTP/1.1 " + status
        + b"\r\nContent-Type: " + mime
        + b"\r\nContent-Length: " + str(len(body)).encode()
        + b"\r\nConnection: close\r\n\r\n" + body
    )


def verify(name, got, decision):
    want = expected(decision)
    if got != want:
        i = next(
            (i for i, (x, y) in enumerate(zip(got, want)) if x != y),
            min(len(got), len(want)),
        )
        raise AssertionError((name, i, got[i:i+64], want[i:i+64]))


def curl(path, *args):
    return subprocess.check_output([
        "curl", "-q", "-siS", "--http1.1",
        "--noproxy", "*",
        "--path-as-is",
        "--max-time", "8",
        *args,
        f"http://{host}:{port}{path}",
    ])


def raw(parts, eof=False, allow_reset=False):
    with socket.create_connection((host, port), timeout=8) as s:
        for i, part in enumerate(parts):
            if i:
                time.sleep(0.04)
            s.sendall(part)

        if eof:
            s.shutdown(socket.SHUT_WR)

        out = bytearray()

        while True:
            try:
                block = s.recv(16384)
            except ConnectionResetError:
                if allow_reset and out:
                    break
                raise

            if not block:
                break

            out.extend(block)

        return bytes(out)


def slow():
    with socket.create_connection((host, port), timeout=8) as s:
        start = time.monotonic()
        s.sendall(b"GET / HTTP/1.1\r\nHost: x\r\nX: ")

        while time.monotonic() - start < 8:
            try:
                if select.select([s], [], [], 0.25)[0]:
                    assert s.recv(1) == b"", (
                        "unexpected response to unfinished head"
                    )
                    break
                s.sendall(b"a")
            except (BrokenPipeError, ConnectionResetError):
                break

        elapsed = time.monotonic() - start
        assert 4.0 <= elapsed < 7.5, ("deadline", elapsed)
        print(f"trickle closed after {elapsed:.2f}s")


try:
    for _ in range(100):
        if proc is not None and proc.poll() is not None:
            raise SystemExit(f"server exited with {proc.returncode}")
        try:
            with socket.create_connection((host, port), timeout=0.2):
                break
        except OSError:
            time.sleep(0.05)
    else:
        raise SystemExit("server did not start")

    verify("/", curl("/"), ("Accept", "Home"))
    verify("health", curl("/healthz"), ("Accept", "Health"))
    verify("style", curl("/style.css"), ("Accept", "Style"))
    verify("logo", curl("/logo.svg"), ("Accept", "Logo"))
    verify(
        "echo",
        curl("/echo?q=%3Cb%3E+%26+%22%27%C3%A9"),
        ("Accept", "Echo", b"<b> & \"'\xc3\xa9"),
    )
    verify("404", curl("/unknown"), ("Accept", "Missing"))
    verify("400", curl("/echo?q=%00"), ("Reject", "BadQuery"))
    verify("method", curl("/", "-X", "POST"), ("Reject", "BadMethod"))

    for name, request, decision in cases:
        # The transport serves only the first complete head.
        if name == "second":
            decision = ("Accept", "Home")

        verify(
            name,
            raw(
                [request],
                eof=name in ("lf", "truncated"),
                allow_reset=name in ("head-over", "second"),
            ),
            decision,
        )

    verify(
        "split",
        raw([b"GET /healthz HTTP/1.1\r\nHost: x\r", b"\n\r", b"\n"]),
        ("Accept", "Health"),
    )

    slow()

    verify("recovery", curl("/healthz"), ("Accept", "Health"))
    print(
        f"PASS: curl, {len(cases)} socket cases, "
        "split delimiter, deadline, recovery"
    )
finally:
    if proc is not None and proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
PY
