# SPDX-License-Identifier: GPL-3.0-or-later
"""Pure-stdlib loopback TCP client connecting Blender to Touch Deck on 127.0.0.1.

No `bpy` imports exist here so socket threads never touch Blender data.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import queue
import socket
import threading
import time
from typing import Any

MAX_LINE_BYTES = 4096
DEFAULT_PORT = 47831


def default_bridge_config_path() -> Path:
    """Locate `%APPDATA%/com.touchdeck.desktop/blender-bridge.json` (Tauri app_data_dir)."""
    appdata = os.environ.get("APPDATA")
    if appdata:
        candidates = [
            Path(appdata) / "com.touchdeck.desktop" / "blender-bridge.json",
            Path(appdata) / "TouchDeck" / "blender-bridge.json",
        ]
        for c in candidates:
            if c.exists():
                return c
        return candidates[0]
    return Path.home() / ".touch-deck-data" / "blender-bridge.json"


def load_bridge_config(custom_path: str = "") -> tuple[int, str] | None:
    path = Path(custom_path.strip()) if custom_path.strip() else default_bridge_config_path()
    if not path.is_file():
        return None
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        port = int(raw.get("port", DEFAULT_PORT))
        token = str(raw.get("token", "")).strip()
        if not (1 <= port <= 65535) or len(token) != 64:
            return None
        return port, token
    except Exception:
        return None


def parse_command_line(line: str) -> dict[str, Any] | None:
    if not line or len(line) > MAX_LINE_BYTES:
        return None
    try:
        obj = json.loads(line)
        if not isinstance(obj, dict):
            return None
        return obj
    except Exception:
        return None


class LocalBridgeClient:
    """Daemon thread managing one token-authenticated 127.0.0.1 socket."""

    def __init__(self, config_path: str = "", port_override: int = 0, token_override: str = "") -> None:
        self.config_path = config_path
        self.port_override = port_override
        self.token_override = token_override
        self.inbox: queue.Queue[dict[str, Any]] = queue.Queue(maxsize=512)
        self.outbox: queue.Queue[str] = queue.Queue(maxsize=64)
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None
        self.connected = False
        self.port = DEFAULT_PORT
        self.last_error = ""

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop.clear()
        self._thread = threading.Thread(
            target=self._run_loop,
            name="touch-deck-blender-bridge",
            daemon=True,
        )
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        self.connected = False
        if self._thread and self._thread.is_alive():
            self._thread.join(timeout=1.0)
        self._thread = None

    def send_state(self, state: dict[str, Any]) -> None:
        if not self.connected:
            return
        payload = json.dumps({"type": "state", "state": state}, separators=(",", ":"))
        if len(payload) >= MAX_LINE_BYTES:
            return
        try:
            self.outbox.put_nowait(payload + "\n")
        except queue.Full:
            pass

    def _resolve_endpoint(self) -> tuple[int, str] | None:
        if self.port_override > 0 and len(self.token_override.strip()) == 64:
            return self.port_override, self.token_override.strip()
        return load_bridge_config(self.config_path)

    def _run_loop(self) -> None:
        while not self._stop.is_set():
            cfg = self._resolve_endpoint()
            if cfg is None:
                self.connected = False
                self.last_error = "Open Touch Deck on PC to generate bridge token"
                self._stop.wait(1.5)
                continue

            port, token = cfg
            self.port = port
            sock: socket.socket | None = None
            try:
                sock = socket.create_connection(("127.0.0.1", port), timeout=2.0)
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                sock.settimeout(0.2)

                auth_line = json.dumps({"type": "auth", "token": token}) + "\n"
                sock.sendall(auth_line.encode("utf-8"))

                # Wait up to 2.5 s for auth_ok.
                buf = b""
                deadline = time.monotonic() + 2.5
                authed = False
                while not self._stop.is_set() and time.monotonic() < deadline:
                    try:
                        chunk = sock.recv(4096)
                        if not chunk:
                            break
                        buf += chunk
                        if b"\n" in buf:
                            first, buf = buf.split(b"\n", 1)
                            msg = parse_command_line(first.decode("utf-8", errors="ignore"))
                            if msg and msg.get("type") == "auth_ok":
                                authed = True
                            break
                    except socket.timeout:
                        continue

                if not authed:
                    self.last_error = "Bridge token rejected (restart or reset token)"
                    sock.close()
                    self._stop.wait(1.5)
                    continue

                self.connected = True
                self.last_error = ""

                while not self._stop.is_set():
                    # Flush any queued outgoing state frames first.
                    while True:
                        try:
                            out_line = self.outbox.get_nowait()
                            sock.sendall(out_line.encode("utf-8"))
                        except queue.Empty:
                            break

                    try:
                        chunk = sock.recv(4096)
                        if not chunk:
                            break
                        buf += chunk
                        if len(buf) > MAX_LINE_BYTES * 4:
                            buf = b""
                            continue
                        while b"\n" in buf:
                            raw_line, buf = buf.split(b"\n", 1)
                            parsed = parse_command_line(raw_line.decode("utf-8", errors="ignore"))
                            if parsed and parsed.get("type") == "cmd":
                                try:
                                    self.inbox.put_nowait(parsed)
                                except queue.Full:
                                    pass
                    except socket.timeout:
                        continue
            except OSError:
                self.last_error = "Waiting for Touch Deck PC app on 127.0.0.1"
            finally:
                self.connected = False
                if sock is not None:
                    try:
                        sock.close()
                    except OSError:
                        pass
            self._stop.wait(1.5)
