#!/usr/bin/env python3
"""Local, dependency-free adapter between Orbit and Achievement Watcher Next.

Binds the HTTP side to loopback only. The WebSocket client connects to the
AW Next loopback feed and only sends the documented `bridge-game` command.
"""

from __future__ import annotations

import argparse
from collections import OrderedDict, deque
from concurrent.futures import ThreadPoolExecutor, as_completed
import base64
import hashlib
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import queue
import re
import secrets
import shutil
import socket
import struct
import subprocess
import threading
import time
import tempfile
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import Request, urlopen
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, Optional

BRIDGE_VERSION = "1.7.9"
MAX_HTTP_BODY = 64 * 1024
MAX_STEAM_RESPONSE = 8 * 1024 * 1024
MAX_STEAM_TRAILER = 160 * 1024 * 1024
STEAM_TRAILER_TTL = 30 * 24 * 60 * 60
STEAM_TRAILER_CACHE_MAX = 2 * 1024 * 1024 * 1024
# Store appdetails JSON can contain large descriptions, screenshots and media
# records. Entry-count-only limits can still retain hundreds of megabytes.
STEAM_API_MEMORY_CACHE_MAX = 48 * 1024 * 1024
STEAM_API_DISK_CACHE_MAX = 128 * 1024 * 1024
STEAM_API_DISK_CACHE_MAX_ENTRIES = 1024
STEAM_API_DISK_CACHE_CLEAN_INTERVAL = 12
STEAM_APPDETAILS_MIN_INTERVAL = 1.0
STEAM_SEARCH_MIN_INTERVAL = 0.75
STEAM_RATE_LIMIT_DEFAULT_COOLDOWN = 90.0
ORBIT_LOG_MAX_BYTES = 5 * 1024 * 1024
ORBIT_LOG_BACKUP_COUNT = 2
ORBIT_LOGGER = logging.getLogger("orbit.bridge")
ORBIT_LOGGER.addHandler(logging.NullHandler())
ORBIT_LOG_PATH = ""
ORBIT_LOG_ERROR = ""

# Client events are accepted only from the loopback-bound QML helper endpoint.
# Whitelisting fields prevents the log from accidentally recording cookies,
# tokens, launch options, full URLs, or arbitrary request payloads.
LOG_SAFE_FIELDS = {
    "source", "page", "mode", "generation", "phase", "endpoint", "method",
    "term", "query", "queryIndex", "queryCount", "searchCount", "candidateCount",
    "candidateIds", "appids", "appid", "appidCount", "batch", "batchSize",
    "checked", "requested", "available", "unavailable", "transportErrors",
    "valid", "eligible", "owned", "explicit", "nonGame", "lowMatch",
    "rejected", "failed", "resultCount", "result", "reason", "durationMs",
    "status", "httpStatus", "responseBytes", "cache", "cacheHit", "cacheEntries",
    "cacheBytes", "progress", "shown", "seedCount", "historyCount", "historyTier",
    "retryAfter", "cooldownSeconds", "bridgeVersion", "clientVersion", "message", "error",
    "sampleNames", "sampleDecisions", "name", "score", "searchMatch", "popularity",
    "rawResults", "filteredNonGames", "bodyBytes",
    "logPath", "logEnabled", "maxBytes", "totalDurationMs", "targetCount",
    "port", "attempt", "level", "trailerCached", "trailerBytes", "movieCount",
    "assetCount", "detailsCount", "streamBytes", "rangeStart", "rangeEnd",
}


def _log_value(value: Any, depth: int = 0):
    """Return small, safe JSON values suitable for the local diagnostic log."""
    if depth > 2:
        return "[truncated]"
    if value is None or isinstance(value, (bool, int, float)):
        return value
    if isinstance(value, str):
        text = re.sub(r"[\r\n\x00-\x1f]+", " ", value).strip()
        # Never persist credentials, cookies, or URL query strings in logs.
        text = re.sub(r"(?i)(authorization|cookie|token|secret|api[_-]?key|password)\s*[:=]\s*[^\s,;]+", r"\1=<redacted>", text)
        text = re.sub(r"(https?://[^\s?]+)\?[^\s]+", r"\1?[redacted]", text)
        try:
            home = str(Path.home())
            if home and home != "/":
                text = text.replace(home, "~")
        except Exception:
            pass
        return text[:360]
    if isinstance(value, (list, tuple)):
        return [_log_value(item, depth + 1) for item in list(value)[:12]]
    if isinstance(value, dict):
        result = {}
        for key, item in list(value.items())[:24]:
            name = str(key)
            if name in LOG_SAFE_FIELDS and not re.search(r"(?i)(secret|token|password|cookie|key)", name):
                result[name] = _log_value(item, depth + 1)
        return result
    return str(type(value).__name__)


class PrivateRotatingFileHandler(RotatingFileHandler):
    """RotatingFileHandler that reapplies private permissions after each rollover."""

    def _open(self):
        stream = super()._open()
        try:
            os.chmod(self.baseFilename, 0o600)
        except OSError:
            pass
        return stream


def configure_logging(path: Optional[Path] = None) -> str:
    """Create a private rotating log file; never make logging a startup dependency."""
    global ORBIT_LOG_PATH, ORBIT_LOG_ERROR
    candidates = []
    if path is not None:
        candidates.append(Path(path).expanduser())
    else:
        state_value = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
        state_home = Path(state_value).expanduser()
        if not state_home.is_absolute():
            state_home = Path.home() / ".local" / "state"
        candidates.append(state_home / "orbit" / "logs" / "orbit.log")
        data_value = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")
        data_home = Path(data_value).expanduser()
        if not data_home.is_absolute():
            data_home = Path.home() / ".local" / "share"
        candidates.append(data_home / "orbit-aw-bridge" / "logs" / "orbit.log")
        uid = str(os.getuid()) if hasattr(os, "getuid") else "user"
        candidates.append(Path(tempfile.gettempdir()) / ("orbit-logs-" + uid) / "orbit.log")

    for log_path in candidates:
        handler = None
        try:
            log_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            try:
                os.chmod(log_path.parent, 0o700)
            except OSError:
                pass
            handler = PrivateRotatingFileHandler(str(log_path), maxBytes=ORBIT_LOG_MAX_BYTES,
                                                  backupCount=ORBIT_LOG_BACKUP_COUNT, encoding="utf-8", delay=False)
            handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
            ORBIT_LOGGER.handlers.clear()
            ORBIT_LOGGER.addHandler(handler)
            ORBIT_LOGGER.setLevel(logging.DEBUG)
            ORBIT_LOGGER.propagate = False
            try:
                os.chmod(log_path, 0o600)
            except OSError:
                pass
            ORBIT_LOG_PATH = str(log_path)
            ORBIT_LOG_ERROR = ""
            log_event("logger_ready", level="INFO", logPath=ORBIT_LOG_PATH,
                      logEnabled=True, maxBytes=ORBIT_LOG_MAX_BYTES)
            return ORBIT_LOG_PATH
        except OSError as exc:
            ORBIT_LOG_ERROR = str(exc)
            if handler:
                try:
                    handler.close()
                except Exception:
                    pass

    ORBIT_LOG_PATH = ""
    if not ORBIT_LOGGER.handlers:
        ORBIT_LOGGER.addHandler(logging.NullHandler())
    return ""


def log_event(event: str, level: str = "INFO", **fields) -> None:
    """Write one compact structured event; deliberately ignore logging failures."""
    try:
        safe_event = re.sub(r"[^A-Za-z0-9_.-]+", "_", str(event or "unknown"))[:80]
        safe_fields = {}
        for key, value in fields.items():
            if key in LOG_SAFE_FIELDS and not re.search(r"(?i)(secret|token|password|cookie|key)", key):
                safe_fields[key] = _log_value(value)
        payload = {"event": safe_event, **safe_fields}
        message = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        method = {"DEBUG": ORBIT_LOGGER.debug, "WARNING": ORBIT_LOGGER.warning,
                  "ERROR": ORBIT_LOGGER.error}.get(str(level).upper(), ORBIT_LOGGER.info)
        method(message)
    except Exception:
        # Diagnostics must never break recommendation loading or the bridge.
        return


class SteamUpstreamError(RuntimeError):
    def __init__(self, message: str, status: int = 0, retry_after: float = 0.0):
        super().__init__(message)
        self.status = int(status or 0)
        self.retry_after = max(0.0, float(retry_after or 0.0))


def json_bytes(value: Any) -> bytes:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def recv_exact(sock: socket.socket, size: int, buffered: bytearray) -> bytes:
    """Read exactly size bytes, consuming any bytes retained by the handshake."""
    while len(buffered) < size:
        chunk = sock.recv(max(4096, size - len(buffered)))
        if not chunk:
            raise ConnectionError("Achievement Watcher Next closed the WebSocket")
        buffered.extend(chunk)
    result = bytes(buffered[:size])
    del buffered[:size]
    return result


def websocket_handshake(sock: socket.socket, host: str, port: int) -> bytes:
    key = base64.b64encode(secrets.token_bytes(16)).decode("ascii")
    request = (
        f"GET / HTTP/1.1\r\n"
        f"Host: {host}:{port}\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {key}\r\n"
        "Sec-WebSocket-Version: 13\r\n"
        "User-Agent: Orbit-AW-Bridge/1.0\r\n"
        "\r\n"
    ).encode("ascii")
    sock.sendall(request)

    response = bytearray()
    while b"\r\n\r\n" not in response:
        part = sock.recv(4096)
        if not part:
            raise ConnectionError("AW Next closed the WebSocket handshake")
        response.extend(part)
        if len(response) > 16 * 1024:
            raise ConnectionError("AW Next WebSocket handshake was unexpectedly large")

    separator = response.find(b"\r\n\r\n")
    header_bytes = bytes(response[:separator])
    # A server may send the first WebSocket frame in the same TCP packet as
    # its 101 response. Preserve those bytes instead of dropping an early event.
    initial_frame_bytes = bytes(response[separator + 4:])
    header = header_bytes.decode("latin-1", "replace")
    first_line = header.split("\r\n", 1)[0]
    if " 101 " not in first_line:
        raise ConnectionError(f"AW Next refused the WebSocket handshake ({first_line})")

    headers: Dict[str, str] = {}
    for line in header.split("\r\n")[1:]:
        if ":" in line:
            name, value = line.split(":", 1)
            headers[name.strip().lower()] = value.strip()

    expected = base64.b64encode(
        hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
    ).decode("ascii")
    if headers.get("sec-websocket-accept") != expected:
        raise ConnectionError("AW Next returned an invalid WebSocket accept key")
    return initial_frame_bytes


def send_frame(sock: socket.socket, payload: bytes, opcode: int = 0x1, send_lock: Optional[threading.Lock] = None) -> None:
    mask = secrets.token_bytes(4)
    length = len(payload)
    first = bytes([0x80 | (opcode & 0x0F)])
    if length < 126:
        header = first + bytes([0x80 | length])
    elif length <= 0xFFFF:
        header = first + bytes([0x80 | 126]) + struct.pack("!H", length)
    else:
        header = first + bytes([0x80 | 127]) + struct.pack("!Q", length)
    masked = bytes(byte ^ mask[i % 4] for i, byte in enumerate(payload))
    packet = header + mask + masked
    if send_lock is None:
        sock.sendall(packet)
    else:
        with send_lock:
            sock.sendall(packet)


def read_frame(sock: socket.socket, buffered: bytearray) -> tuple[bool, int, bytes]:
    first, second = recv_exact(sock, 2, buffered)
    final = (first & 0x80) != 0
    opcode = first & 0x0F
    masked = (second & 0x80) != 0
    length = second & 0x7F
    if length == 126:
        length = struct.unpack("!H", recv_exact(sock, 2, buffered))[0]
    elif length == 127:
        length = struct.unpack("!Q", recv_exact(sock, 8, buffered))[0]
    if length > 8 * 1024 * 1024:
        raise ConnectionError("AW Next sent an unexpectedly large WebSocket frame")
    mask = recv_exact(sock, 4, buffered) if masked else b""
    payload = recv_exact(sock, length, buffered) if length else b""
    if masked:
        payload = bytes(byte ^ mask[i % 4] for i, byte in enumerate(payload))
    return final, opcode, payload


class BridgeService:
    def __init__(self, aw_host: str = "127.0.0.1", aw_port: int = 8082, request_timeout: float = 12.0):
        self.aw_host = aw_host
        self.aw_port = aw_port
        self.request_timeout = request_timeout
        self._lock = threading.RLock()
        self._send_lock = threading.Lock()
        self._socket: Optional[socket.socket] = None
        self._connected = False
        self._status = "Waiting for Achievement Watcher Next…"
        self._event_seq = 0
        self._instance_id = secrets.token_hex(8)
        self._last_event: Optional[dict] = None
        self._events = deque(maxlen=128)
        self._pending: Dict[str, queue.Queue] = {}
        self._outgoing: queue.Queue = queue.Queue()
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._connection_loop, name="AWNext-WebSocket", daemon=True)

    def start(self) -> None:
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        with self._lock:
            sock = self._socket
        if sock:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                sock.close()
            except OSError:
                pass

    def status(self) -> dict:
        with self._lock:
            return {
                "ok": True,
                "bridgeVersion": BRIDGE_VERSION,
                "instanceId": self._instance_id,
                "connected": self._connected,
                "status": self._status,
                "eventSeq": self._event_seq,
                "event": self._last_event,
                "events": list(self._events),
            }

    def request_game(self, request: dict) -> dict:
        started = time.perf_counter()
        game_name = str(request.get("name") or "")[:160]
        appid = request.get("steamAppId")
        with self._lock:
            if not self._connected:
                log_event("awnext_game_lookup_unavailable", level="WARNING", name=game_name,
                          appid=appid, result="not_connected")
                raise RuntimeError("Not connected to Achievement Watcher Next. Start AW Next and enable its WebSocket notification feed.")

        log_event("awnext_game_lookup_started", name=game_name, appid=appid)
        request_id = "orbit-" + secrets.token_hex(8)
        waiter: queue.Queue = queue.Queue(maxsize=1)
        with self._lock:
            self._pending[request_id] = waiter

        command = {"cmd": "bridge-game", "id": request_id}
        for key in ("name", "exe", "launchOptions", "steamAppId"):
            value = request.get(key)
            if value is not None and value != "":
                command[key] = value

        self._outgoing.put(command)
        try:
            reply = waiter.get(timeout=self.request_timeout)
            log_event("awnext_game_lookup_finished", name=game_name, appid=appid,
                      result="reply_received", durationMs=round((time.perf_counter() - started) * 1000))
            return reply
        except queue.Empty as exc:
            log_event("awnext_game_lookup_timeout", level="WARNING", name=game_name, appid=appid,
                      durationMs=round((time.perf_counter() - started) * 1000),
                      error="Achievement Watcher Next lookup timed out")
            raise TimeoutError("Achievement Watcher Next did not answer the game lookup in time.") from exc
        except Exception as exc:
            log_event("awnext_game_lookup_failed", level="ERROR", name=game_name, appid=appid,
                      durationMs=round((time.perf_counter() - started) * 1000), error=str(exc))
            raise
        finally:
            with self._lock:
                self._pending.pop(request_id, None)

    def _connection_loop(self) -> None:
        attempt = 0
        endpoint = f"ws://{self.aw_host}:{self.aw_port}"
        while not self._stop.is_set():
            sock: Optional[socket.socket] = None
            was_connected = False
            attempt += 1
            try:
                with self._lock:
                    self._status = f"Connecting to AW Next at {self.aw_host}:{self.aw_port}…"
                log_event("awnext_connecting", endpoint=endpoint, attempt=attempt)
                sock = socket.create_connection((self.aw_host, self.aw_port), timeout=4)
                sock.settimeout(5)
                initial_frame_bytes = websocket_handshake(sock, self.aw_host, self.aw_port)
                sock.settimeout(None)
                with self._lock:
                    self._socket = sock
                    self._connected = True
                    self._status = "Connected to Achievement Watcher Next"
                was_connected = True
                log_event("awnext_connected", endpoint=endpoint, attempt=attempt)

                reader = threading.Thread(target=self._reader_loop, args=(sock, initial_frame_bytes), name="AWNext-WebSocketReader", daemon=True)
                reader.start()
                while reader.is_alive() and not self._stop.is_set():
                    try:
                        command = self._outgoing.get(timeout=0.25)
                    except queue.Empty:
                        continue
                    try:
                        send_frame(sock, json_bytes(command), send_lock=self._send_lock)
                    except OSError:
                        self._outgoing.put(command)
                        raise
                reader.join(timeout=0.5)
            except Exception as exc:  # Connection errors are shown in /status and retried.
                with self._lock:
                    self._connected = False
                    self._status = str(exc) or "AW Next connection closed"
                log_event("awnext_connection_error", level="WARNING", endpoint=endpoint,
                          attempt=attempt, error=str(exc))
            finally:
                with self._lock:
                    if self._socket is sock:
                        self._socket = None
                    self._connected = False
                    if was_connected and not self._stop.is_set():
                        self._status = "Connection closed; retrying AW Next…"
                if was_connected:
                    log_event("awnext_disconnected", level="WARNING" if not self._stop.is_set() else "INFO",
                              endpoint=endpoint, attempt=attempt,
                              result="retrying" if not self._stop.is_set() else "stopped")
                if sock:
                    try:
                        sock.close()
                    except OSError:
                        pass
            self._stop.wait(2.0)
        log_event("awnext_connection_loop_stopped", endpoint=endpoint, attempt=attempt)

    def _reader_loop(self, sock: socket.socket, initial_frame_bytes: bytes = b"") -> None:
        buffered = bytearray(initial_frame_bytes)
        fragments = bytearray()
        fragment_opcode = 0
        try:
            while not self._stop.is_set():
                final, opcode, payload = read_frame(sock, buffered)
                if opcode == 0x8:  # close
                    break
                if opcode == 0x9:  # ping
                    send_frame(sock, payload, opcode=0xA, send_lock=self._send_lock)
                    continue
                if opcode == 0xA:  # pong
                    continue
                if opcode in (0x1, 0x2):
                    fragments = bytearray(payload)
                    fragment_opcode = opcode
                    if final:
                        self._handle_payload(fragment_opcode, bytes(fragments))
                        fragments.clear()
                        fragment_opcode = 0
                elif opcode == 0x0 and fragment_opcode:
                    fragments.extend(payload)
                    if final:
                        self._handle_payload(fragment_opcode, bytes(fragments))
                        fragments.clear()
                        fragment_opcode = 0
        except (OSError, ConnectionError, ValueError):
            pass

    def _handle_payload(self, opcode: int, payload: bytes) -> None:
        if opcode != 0x1:
            return
        try:
            message = json.loads(payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return
        if not isinstance(message, dict):
            return

        if message.get("cmd") == "bridge-game":
            if message.get("id"):
                with self._lock:
                    waiter = self._pending.get(str(message.get("id")))
                if waiter is not None:
                    try:
                        waiter.put_nowait(message)
                    except queue.Full:
                        pass
            # A late reply to a timed-out request is still a reply, not an unlock.
            return

        # AW Next's notification feed carries unlocks from many supported sources.
        with self._lock:
            self._event_seq += 1
            self._last_event = message
            self._events.append({"seq": self._event_seq, "event": message})
            event_seq = self._event_seq
        # Log only a small allow-listed event summary, never the full AW payload.
        log_event("awnext_notification_received", level="DEBUG", result="notification",
                  appid=message.get("steamAppId") or message.get("appid"),
                  name=message.get("gameName") or message.get("name"),
                  progress=event_seq)


class SteamStoreProxy:
    """Small allow-listed proxy for the public Steam Store JSON endpoints.

    Requests run in the local helper instead of directly from Pegasus QML,
    avoiding Qt XMLHttpRequest cross-origin/TLS differences. Only three fixed
    Steam endpoints are exposed; callers cannot provide arbitrary URLs.
    """

    def __init__(self, fetcher=None, timeout: float = 12.0, history_path: Optional[Path] = None):
        self._fetcher = fetcher or self._fetch_upstream
        self.timeout = timeout
        self._lock = threading.RLock()
        self._history_lock = threading.RLock()
        self._cache: OrderedDict[str, tuple[float, dict]] = OrderedDict()
        self._cache_sizes: Dict[str, int] = {}
        self._cache_bytes = 0
        self._disk_cleanup_counter = 0
        self.api_memory_cache_max = STEAM_API_MEMORY_CACHE_MAX
        self.api_disk_cache_max = STEAM_API_DISK_CACHE_MAX
        self.api_disk_cache_max_entries = STEAM_API_DISK_CACHE_MAX_ENTRIES
        self._rate_lock = threading.RLock()
        self._next_request_at = 0.0
        self._cooldown_until = 0.0
        self._last_upstream_error = ""
        self._last_upstream_status = 0
        self._last_upstream_endpoint = ""
        self._upstream_counts = {"success": 0, "failure": 0, "rateLimited": 0}
        self._appdetails_counts = {"requested": 0, "available": 0, "unavailable": 0, "transportErrors": 0}
        self._cache_counts = {"memoryHits": 0, "diskHits": 0, "misses": 0, "writes": 0, "memoryBytes": 0, "diskEvictions": 0}

        data_home_value = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")
        data_home = Path(data_home_value).expanduser()
        if not data_home.is_absolute():
            data_home = Path.home() / ".local" / "share"
        self.history_path = Path(history_path) if history_path else data_home / "orbit-aw-bridge" / "recommendation-history.json"
        self._trailer_locks: Dict[str, threading.Lock] = {}

        cache_value = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
        cache_home = Path(cache_value).expanduser()
        if not cache_home.is_absolute():
            cache_home = Path.home() / ".cache"
        self.cache_storage_error = ""
        self.cache_root = cache_home / "orbit"
        self.trailer_dir = self.cache_root / "steam-trailers"
        self.api_cache_dir = self.cache_root / "steam-api"
        self.cache_persistent = self._prepare_cache_dirs()
        self._cleanup_disk_cache()
        self._cleanup_trailers()

    def _prepare_cache_dirs(self) -> bool:
        """Prepare private cache directories, falling back without killing the bridge."""
        candidates = [self.cache_root, Path.home() / ".cache" / "orbit",
                      Path(tempfile.gettempdir()) / ("orbit-cache-" + str(os.getuid() if hasattr(os, "getuid") else "user"))]
        last_error = ""
        for candidate in candidates:
            try:
                candidate.mkdir(parents=True, exist_ok=True, mode=0o700)
                os.chmod(candidate, 0o700)
                trailer = candidate / "steam-trailers"
                api = candidate / "steam-api"
                trailer.mkdir(parents=True, exist_ok=True, mode=0o700)
                api.mkdir(parents=True, exist_ok=True, mode=0o700)
                os.chmod(trailer, 0o700)
                os.chmod(api, 0o700)
                probe = api / ".orbit-write-test"
                probe.write_text("ok", encoding="ascii")
                probe.unlink(missing_ok=True)
                self.cache_root = candidate
                self.trailer_dir = trailer
                self.api_cache_dir = api
                self.cache_storage_error = "" if candidate == (Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")).expanduser() / "orbit") else "Using fallback cache directory because the configured XDG cache directory was not writable."
                return True
            except OSError as exc:
                last_error = str(exc)
        self.cache_storage_error = last_error or "No writable cache directory is available."
        # The bridge and catalog must still start even if disk caching is not writable.
        fallback = Path(tempfile.gettempdir()) / ("orbit-cache-" + str(os.getpid()))
        self.cache_root = fallback
        self.trailer_dir = fallback / "steam-trailers"
        self.api_cache_dir = fallback / "steam-api"
        try:
            self.trailer_dir.mkdir(parents=True, exist_ok=True)
            self.api_cache_dir.mkdir(parents=True, exist_ok=True)
        except OSError:
            pass
        return False

    def _disk_cache_path(self, url: str) -> Path:
        digest = hashlib.sha256(url.encode("utf-8")).hexdigest()
        return self.api_cache_dir / (digest + ".json")

    def _read_disk_cache(self, url: str):
        if not self.cache_persistent:
            return None
        path = self._disk_cache_path(url)
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
            expires = float(payload.get("expires", 0))
            data = payload.get("data")
            if expires > time.time() and isinstance(data, (dict, list)):
                # Disk eviction uses mtime as LRU order; refresh it on a hit so
                # frequently reused searches/details stay ahead of cold records.
                try:
                    os.utime(path, None)
                except OSError:
                    pass
                return data, max(0.0, expires - time.time())
            path.unlink(missing_ok=True)
        except (OSError, ValueError, TypeError, json.JSONDecodeError):
            try:
                path.unlink(missing_ok=True)
            except OSError:
                pass
        return None

    @staticmethod
    def _json_size(value) -> int:
        try:
            return len(json_bytes(value))
        except (TypeError, ValueError, OverflowError):
            return 0

    def _put_memory_cache(self, url: str, expires: float, data) -> None:
        """Insert a response into an LRU cache with a strict byte budget."""
        size = self._json_size(data)
        with self._lock:
            old_size = self._cache_sizes.pop(url, 0)
            if url in self._cache:
                self._cache.pop(url, None)
                self._cache_bytes = max(0, self._cache_bytes - old_size)
            # A single huge appdetails response must not defeat the total cap.
            if size <= 0 or size > self.api_memory_cache_max:
                self._cache_counts["memoryBytes"] = self._cache_bytes
                return
            self._cache[url] = (expires, data)
            self._cache_sizes[url] = size
            self._cache_bytes += size
            self._cache.move_to_end(url)
            while self._cache and (self._cache_bytes > self.api_memory_cache_max or len(self._cache) > 256):
                oldest_url, _oldest = self._cache.popitem(last=False)
                removed_size = self._cache_sizes.pop(oldest_url, 0)
                self._cache_bytes = max(0, self._cache_bytes - removed_size)
            self._cache_counts["memoryBytes"] = self._cache_bytes

    def _cleanup_disk_cache(self) -> None:
        """Bound the persistent JSON cache by age, entry count and total bytes."""
        try:
            now = time.time()
            files = []
            for path in self.api_cache_dir.iterdir():
                try:
                    if not path.is_file():
                        continue
                    stat = path.stat()
                    if path.suffix == ".tmp":
                        if now - stat.st_mtime > 3600:
                            path.unlink(missing_ok=True)
                        continue
                    if path.suffix != ".json":
                        continue
                    # All public Store records have a TTL no longer than one day.
                    # Remove stale files defensively, even if a previous process
                    # terminated before normal cache maintenance ran.
                    if now - stat.st_mtime > 8 * 24 * 60 * 60:
                        path.unlink(missing_ok=True)
                        self._cache_counts["diskEvictions"] += 1
                        continue
                    files.append((stat.st_mtime, stat.st_size, path))
                except OSError:
                    continue
            total = sum(size for _mtime, size, _path in files)
            entries = len(files)
            for _mtime, size, path in sorted(files, key=lambda row: row[0]):
                if total <= self.api_disk_cache_max and entries <= self.api_disk_cache_max_entries:
                    break
                try:
                    path.unlink(missing_ok=True)
                    total -= size
                    entries -= 1
                    self._cache_counts["diskEvictions"] += 1
                except OSError:
                    pass
        except OSError as exc:
            self.cache_storage_error = str(exc)

    def _write_disk_cache(self, url: str, data, ttl: float) -> None:
        if not self.cache_persistent or ttl <= 0:
            return
        path = self._disk_cache_path(url)
        fd, temp_name = tempfile.mkstemp(prefix=".steam-api.", suffix=".tmp", dir=str(self.api_cache_dir))
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                json.dump({"expires": time.time() + ttl, "data": data}, handle,
                          ensure_ascii=False, separators=(",", ":"))
                handle.flush()
                os.fsync(handle.fileno())
            os.chmod(temp_name, 0o600)
            os.replace(temp_name, path)
            self._cache_counts["writes"] += 1
            self._disk_cleanup_counter += 1
            cleanup_due = self._disk_cleanup_counter >= STEAM_API_DISK_CACHE_CLEAN_INTERVAL
            if cleanup_due:
                self._disk_cleanup_counter = 0
        except OSError as exc:
            self.cache_storage_error = str(exc)
            try:
                os.unlink(temp_name)
            except OSError:
                pass
        else:
            if cleanup_due:
                self._cleanup_disk_cache()

    @staticmethod
    def _is_positive_appdetails(url: str, payload) -> bool:
        if "/api/appdetails" not in url:
            return True
        query = parse_qs(urlsplit(url).query)
        appid = query.get("appids", [""])[0]
        entry = payload.get(str(appid)) if isinstance(payload, dict) else None
        if isinstance(entry, dict):
            return entry.get("success") is True and isinstance(entry.get("data"), dict)
        return isinstance(payload, dict) and payload.get("success") is True and isinstance(payload.get("data"), dict)

    def _wait_for_upstream_slot(self, url: str) -> None:
        endpoint = urlsplit(url).path
        interval = STEAM_APPDETAILS_MIN_INTERVAL if "/api/appdetails" in endpoint else STEAM_SEARCH_MIN_INTERVAL
        with self._rate_lock:
            now = time.monotonic()
            if self._cooldown_until > now:
                remaining = self._cooldown_until - now
                status = self._last_upstream_status or 429
                raise SteamUpstreamError(
                    f"Steam Store temporarily rate-limited this connection (HTTP {status}); retry in about {int(remaining + 0.99)} seconds.",
                    status=status, retry_after=remaining)
            wait = self._next_request_at - now
            if wait > 0:
                time.sleep(wait)
            self._next_request_at = time.monotonic() + interval
            self._last_upstream_endpoint = endpoint

    def _set_upstream_cooldown(self, status: int, retry_after: float = 0.0, message: str = "") -> None:
        duration = retry_after if retry_after > 0 else (180.0 if status == 403 else STEAM_RATE_LIMIT_DEFAULT_COOLDOWN)
        duration = min(max(duration, 15.0), 300.0)
        with self._rate_lock:
            self._cooldown_until = max(self._cooldown_until, time.monotonic() + duration)
            self._last_upstream_status = int(status)
            self._last_upstream_error = message or f"Steam Store replied HTTP {status}"
            self._upstream_counts["rateLimited"] += 1

    def diagnostics(self) -> dict:
        now = time.monotonic()
        with self._rate_lock:
            cooldown = max(0, int(self._cooldown_until - now))
            upstream = {
                "success": self._upstream_counts["success"],
                "failure": self._upstream_counts["failure"],
                "rateLimited": self._upstream_counts["rateLimited"],
                "lastStatus": self._last_upstream_status,
                "lastEndpoint": self._last_upstream_endpoint,
                "lastError": self._last_upstream_error,
                "cooldownSeconds": cooldown,
            }
        def count_files(folder, suffix):
            try:
                files = list(folder.glob("*" + suffix))
                return len(files), sum(item.stat().st_size for item in files if item.is_file())
            except OSError:
                return 0, 0
        api_count, api_bytes = count_files(self.api_cache_dir, ".json")
        trailer_count, trailer_bytes = count_files(self.trailer_dir, ".mp4")
        with self._lock:
            memory_entries = len(self._cache)
            memory_bytes = self._cache_bytes
        history_readable = True
        history_writable = False
        history_error = ""
        try:
            history_count = len(self.recommendation_history().get("ids", []))
            history_parent = self.history_path.parent
            history_parent.mkdir(parents=True, exist_ok=True)
            history_writable = os.access(history_parent, os.W_OK)
            if self.history_path.exists():
                history_writable = history_writable and os.access(self.history_path, os.W_OK)
        except (OSError, ValueError, TypeError) as exc:
            history_count = 0
            history_readable = False
            history_error = str(exc)
        return {
            "ok": True,
            "bridgeVersion": BRIDGE_VERSION,
            "cache": {
                "persistent": bool(self.cache_persistent),
                "writable": bool(self.cache_persistent),
                "apiEntries": api_count,
                "apiBytes": api_bytes,
                "apiDiskLimitBytes": self.api_disk_cache_max,
                "apiDiskLimitEntries": self.api_disk_cache_max_entries,
                "apiMemoryEntries": memory_entries,
                "apiMemoryBytes": memory_bytes,
                "apiMemoryLimitBytes": self.api_memory_cache_max,
                "trailerEntries": trailer_count,
                "trailerBytes": trailer_bytes,
                "storageError": self.cache_storage_error,
            },
            "history": {"readable": history_readable, "writable": history_writable,
                        "entries": history_count, "error": history_error},
            "cacheCounters": dict(self._cache_counts),
            "appdetails": dict(self._appdetails_counts),
            "upstream": upstream,
            "logging": {
                "enabled": bool(ORBIT_LOG_PATH),
                "path": ORBIT_LOG_PATH,
                "error": ORBIT_LOG_ERROR,
                "maxBytes": ORBIT_LOG_MAX_BYTES,
                "backupFiles": ORBIT_LOG_BACKUP_COUNT,
            },
        }

    @staticmethod
    def _parse_retry_after(value: str) -> float:
        value = str(value or "").strip()
        if not value:
            return 0.0
        try:
            return max(0.0, float(value))
        except ValueError:
            try:
                from email.utils import parsedate_to_datetime
                return max(0.0, parsedate_to_datetime(value).timestamp() - time.time())
            except Exception:
                return 0.0

    @staticmethod
    def _valid_appids(values) -> list[int]:
        if not isinstance(values, (list, tuple)):
            return []
        out = []
        seen = set()
        for value in values:
            try:
                appid = int(value)
            except (TypeError, ValueError, OverflowError):
                continue
            if 0 < appid < 2**31 and appid not in seen:
                seen.add(appid)
                out.append(appid)
        return out

    def recommendation_history(self) -> dict:
        """Return the recent recommendation IDs shared by all Orbit pages/sessions."""
        with self._history_lock:
            try:
                payload = json.loads(self.history_path.read_text(encoding="utf-8"))
                ids = self._valid_appids(payload.get("ids", []) if isinstance(payload, dict) else [])
            except (OSError, ValueError, TypeError):
                ids = []
            return {"ids": ids, "limit": 1000}

    def record_recommendation_history(self, appids) -> dict:
        """Append shown AppIDs to a bounded, atomic on-disk recency history."""
        incoming = self._valid_appids(appids)
        if not incoming:
            return self.recommendation_history()
        with self._history_lock:
            try:
                payload = json.loads(self.history_path.read_text(encoding="utf-8"))
                existing = self._valid_appids(payload.get("ids", []) if isinstance(payload, dict) else [])
            except (OSError, ValueError, TypeError):
                existing = []
            for appid in incoming:
                if appid in existing:
                    existing.remove(appid)
                existing.append(appid)
            existing = existing[-1000:]
            self.history_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            # Recommendation history is user-local state. Keep its directory
            # private too, not only the JSON file written atomically below.
            try:
                os.chmod(self.history_path.parent, 0o700)
            except OSError:
                pass
            fd, temp_name = tempfile.mkstemp(prefix=".recommendation-history.", suffix=".tmp",
                                             dir=str(self.history_path.parent))
            try:
                with os.fdopen(fd, "w", encoding="utf-8") as handle:
                    json.dump({"ids": existing, "updated": int(time.time())}, handle, separators=(",", ":"))
                    handle.flush()
                    os.fsync(handle.fileno())
                os.chmod(temp_name, 0o600)
                os.replace(temp_name, self.history_path)
            except Exception:
                try:
                    os.unlink(temp_name)
                except OSError:
                    pass
                raise
            return {"ids": existing, "limit": 1000}

    def _fetch_upstream(self, url: str):
        request = Request(url, headers={
            "Accept": "application/json",
            "User-Agent": "Orbit-Pegasus-Theme/2.5.9 (+local metadata cache)",
        })
        endpoint = urlsplit(url).path
        query = parse_qs(urlsplit(url).query)
        context = {"endpoint": endpoint}
        if query.get("term"):
            context["term"] = query.get("term", [""])[0]
        if query.get("appids"):
            context["appidCount"] = len([x for x in query.get("appids", [""])[0].split(",") if x])
        request_started = time.perf_counter()
        for attempt in range(3):
            self._wait_for_upstream_slot(url)
            log_event("steam_upstream_request", level="DEBUG", **context, attempt=attempt + 1)
            attempt_started = time.perf_counter()
            try:
                with urlopen(request, timeout=self.timeout) as response:
                    if response.status != 200:
                        raise SteamUpstreamError(f"Steam Store replied HTTP {response.status}", response.status)
                    body = response.read(MAX_STEAM_RESPONSE + 1)
                if len(body) > MAX_STEAM_RESPONSE:
                    raise RuntimeError("Steam Store response exceeded the 8 MiB safety limit")
                try:
                    data = json.loads(body.decode("utf-8"))
                except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                    raise RuntimeError("Steam Store returned invalid JSON") from exc
                with self._rate_lock:
                    self._upstream_counts["success"] += 1
                    self._last_upstream_status = 200
                    self._last_upstream_error = ""
                log_event("steam_upstream_success", **context, httpStatus=200,
                          responseBytes=len(body), durationMs=round((time.perf_counter() - attempt_started) * 1000),
                          totalDurationMs=round((time.perf_counter() - request_started) * 1000))
                return data
            except HTTPError as exc:
                status = int(exc.code)
                retry_after = self._parse_retry_after(exc.headers.get("Retry-After", "")) if exc.headers else 0.0
                try:
                    exc.close()
                except Exception:
                    pass
                message = f"Steam Store replied HTTP {status} on {endpoint}"
                log_event("steam_upstream_http_error", level="WARNING", **context, httpStatus=status,
                          retryAfter=retry_after, attempt=attempt + 1,
                          durationMs=round((time.perf_counter() - attempt_started) * 1000), message=message)
                if status in (429, 403):
                    self._set_upstream_cooldown(status, retry_after, message)
                    with self._rate_lock:
                        self._upstream_counts["failure"] += 1
                    raise SteamUpstreamError(message, status, retry_after)
                if status in (500, 502, 503, 504) and attempt < 2:
                    time.sleep(1.0 * (attempt + 1))
                    continue
                with self._rate_lock:
                    self._upstream_counts["failure"] += 1
                    self._last_upstream_status = status
                    self._last_upstream_error = message
                raise SteamUpstreamError(message, status)
            except (URLError, TimeoutError, OSError) as exc:
                reason = getattr(exc, "reason", exc)
                if attempt < 2:
                    time.sleep(0.7 * (attempt + 1))
                    continue
                message = f"Could not reach Steam Store: {reason}"
                with self._rate_lock:
                    self._upstream_counts["failure"] += 1
                    self._last_upstream_error = message
                log_event("steam_upstream_transport_error", level="ERROR", **context,
                          attempt=attempt + 1, durationMs=round((time.perf_counter() - attempt_started) * 1000),
                          message=message)
                raise RuntimeError(message) from exc
        raise RuntimeError("Steam Store request failed after retries")

    @staticmethod
    def _region(value: str) -> str:
        value = str(value or "it").strip().lower()
        return value if re.fullmatch(r"[a-z]{2}", value) else "it"

    @staticmethod
    def _language(value: str) -> str:
        value = str(value or "english").strip().lower()
        return value if re.fullmatch(r"[a-z-]{2,16}", value) else "english"

    def _cached_json(self, url: str, ttl: float):
        now = time.monotonic()
        with self._lock:
            cached = self._cache.get(url)
            if cached and cached[0] > now:
                self._cache.move_to_end(url)
                self._cache_counts["memoryHits"] += 1
                log_event("steam_api_cache_hit", level="DEBUG", endpoint=urlsplit(url).path, cache="memory")
                return cached[1]
            if cached:
                self._cache.pop(url, None)
                self._cache_bytes = max(0, self._cache_bytes - self._cache_sizes.pop(url, 0))
                self._cache_counts["memoryBytes"] = self._cache_bytes
        disk = self._read_disk_cache(url)
        if disk is not None:
            data, remaining = disk
            self._put_memory_cache(url, time.monotonic() + remaining, data)
            with self._lock:
                self._cache_counts["diskHits"] += 1
            log_event("steam_api_cache_hit", level="DEBUG", endpoint=urlsplit(url).path, cache="disk")
            return data
        with self._lock:
            self._cache_counts["misses"] += 1
        log_event("steam_api_cache_miss", level="DEBUG", endpoint=urlsplit(url).path)
        data = self._fetcher(url)
        if not isinstance(data, (dict, list)):
            raise RuntimeError("Steam Store proxy received a non-JSON response")
        positive = self._is_positive_appdetails(url, data)
        # Successful full metadata is stable enough to cache for a day; a
        # Steam success:false / age-gated / unavailable record is only kept in
        # memory briefly so a transient restriction does not poison the disk cache.
        effective_ttl = ttl if positive else min(ttl, 180.0)
        self._put_memory_cache(url, time.monotonic() + effective_ttl, data)
        if positive:
            self._write_disk_cache(url, data, effective_ttl)
        return data

    def featured(self, cc="it", language="english"):
        params = urlencode({"cc": self._region(cc), "l": self._language(language)})
        return self._cached_json(f"https://store.steampowered.com/api/featuredcategories/?{params}", 900.0)

    def search(self, term: str, cc="it", language="english"):
        term = str(term or "").strip()
        if not term or len(term) > 100:
            raise ValueError("Search term must contain 1 to 100 characters")
        params = urlencode({"term": term, "l": self._language(language), "cc": self._region(cc)})
        return self._cached_json(f"https://store.steampowered.com/api/storesearch/?{params}", 600.0)

    @staticmethod
    def _safe_asset_filename(value: Any) -> str:
        value = str(value or "").strip()
        if not value or len(value) > 240 or "\\" in value:
            return ""
        parts = value.split("/")
        if any(part in ("", ".", "..") for part in parts):
            return ""
        if not re.fullmatch(r"[A-Za-z0-9._/-]+", value):
            return ""
        return value

    @classmethod
    def _resolve_store_asset(cls, appid: int, assets: dict, keys) -> str:
        asset_format = str(assets.get("asset_url_format") or "")
        expected = f"steam/apps/{appid}/"
        if not asset_format.startswith(expected) or "${FILENAME}" not in asset_format:
            return ""
        for key in keys:
            filename = cls._safe_asset_filename(assets.get(key))
            if filename:
                relative = asset_format.replace("${FILENAME}", filename)
                # The format is supplied by Steam but constrained to this AppID
                # to prevent an unexpected host/path being reflected to QML.
                if relative.startswith(expected) and ".." not in relative.split("?")[0].split("/"):
                    return "https://shared.steamstatic.com/store_item_assets/" + relative
        return ""

    def assets(self, appids, cc="it", language="english"):
        """Resolve modern hash-based Steam library artwork with legacy fallbacks."""
        if isinstance(appids, str):
            raw_ids = appids.split(",")
        elif isinstance(appids, (list, tuple)):
            raw_ids = list(appids)
        else:
            raw_ids = [appids]
        ids = []
        for raw in raw_ids:
            try:
                appid = int(str(raw).strip())
            except (TypeError, ValueError):
                raise ValueError("App IDs must be comma-separated positive integers")
            if appid <= 0 or appid >= 2**31:
                raise ValueError("App IDs must be positive 32-bit integers")
            if appid not in ids:
                ids.append(appid)
        if not ids or len(ids) > 30:
            raise ValueError("Request between 1 and 30 Steam AppIDs at a time")

        region = self._region(cc).upper()
        lang = self._language(language)
        input_json = {
            "ids": [{"appid": appid} for appid in ids],
            "context": {"language": lang, "country_code": region, "steam_realm": 1},
            "data_request": {"include_assets": True},
        }
        params = urlencode({"input_json": json.dumps(input_json, separators=(",", ":"))})
        url = "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?" + params
        payload = self._cached_json(url, 86400.0)
        response = payload.get("response", {}) if isinstance(payload, dict) else {}
        store_items = response.get("store_items", []) if isinstance(response, dict) else []
        by_id = {}
        for item in store_items if isinstance(store_items, list) else []:
            if not isinstance(item, dict):
                continue
            try:
                appid = int(item.get("appid", 0))
            except (TypeError, ValueError):
                continue
            if appid not in ids or not isinstance(item.get("assets"), dict):
                continue
            assets = item["assets"]
            portrait = self._resolve_store_asset(appid, assets,
                ("library_capsule_2x", "library_600x900_2x", "library_capsule", "library_600x900"))
            portrait_small = self._resolve_store_asset(appid, assets,
                ("library_capsule", "library_600x900"))
            header = self._resolve_store_asset(appid, assets, ("header", "header_2x"))
            hero = self._resolve_store_asset(appid, assets, ("library_hero_2x", "library_hero"))
            candidates = []
            for candidate in (portrait, portrait_small,
                f"https://shared.steamstatic.com/store_item_assets/steam/apps/{appid}/library_600x900_2x.jpg",
                f"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/{appid}/library_600x900_2x.jpg",
                f"https://cdn.akamai.steamstatic.com/steam/apps/{appid}/library_600x900.jpg"):
                if candidate and candidate not in candidates:
                    candidates.append(candidate)
            by_id[str(appid)] = {
                "portraitImage": candidates[0] if candidates else "",
                "portraitCandidates": candidates,
                "headerImage": header,
                "heroImage": hero,
            }
        # Return an entry for every requested AppID so the caller can keep its
        # old cache/header fallback when Steam has no published library capsule.
        for appid in ids:
            by_id.setdefault(str(appid), {"portraitImage": "", "portraitCandidates": [],
                                          "headerImage": "", "heroImage": ""})
        return {"items": by_id}

    def _cleanup_trailers(self) -> None:
        """Keep the persistent trailer cache useful without letting it grow forever."""
        now = time.time()
        files = []
        try:
            for path in self.trailer_dir.glob("*"):
                try:
                    if not path.is_file() or path.suffix == ".part":
                        if path.suffix == ".part" and now - path.stat().st_mtime > 3600:
                            path.unlink(missing_ok=True)
                        continue
                    age = now - path.stat().st_mtime
                    if age > STEAM_TRAILER_TTL:
                        path.unlink(missing_ok=True)
                        continue
                    files.append((path.stat().st_mtime, path.stat().st_size, path))
                except OSError:
                    pass
            total = sum(size for _mtime, size, _path in files)
            if total > STEAM_TRAILER_CACHE_MAX:
                for _mtime, size, path in sorted(files, key=lambda item: item[0]):
                    if total <= STEAM_TRAILER_CACHE_MAX:
                        break
                    try:
                        path.unlink(missing_ok=True)
                        total -= size
                    except OSError:
                        pass
        except OSError:
            pass

    @staticmethod
    def _is_mp4(path: Path) -> bool:
        """Check the ISO-BMFF file signature before exposing a trailer to Qt."""
        try:
            with path.open("rb") as handle:
                head = handle.read(32)
            return len(head) >= 8 and head[4:8] == b"ftyp"
        except OSError:
            return False

    @staticmethod
    def _is_webm(path: Path) -> bool:
        """Check the EBML signature used by WebM before serving a fallback trailer."""
        try:
            with path.open("rb") as handle:
                return handle.read(4) == b"\x1aE\xdf\xa3"
        except OSError:
            return False

    @classmethod
    def _is_trailer(cls, path: Path, extension: str = "") -> bool:
        # Temporary downloads end in `.part`, so validate against the intended
        # destination extension rather than the temporary filename.
        suffix = (extension or path.suffix).lower()
        return cls._is_mp4(path) if suffix == ".mp4" else cls._is_webm(path) if suffix == ".webm" else False

    @staticmethod
    def _trailer_content_type(path: Path) -> str:
        return "video/webm" if path.suffix.lower() == ".webm" else "video/mp4"

    def _download_trailer(self, url: str, target: Path) -> None:
        """Download one candidate atomically, rejecting HTML/error pages and oversized files."""
        request = Request(url, headers={
            "Accept": "video/mp4,video/webm,video/*;q=0.9,application/octet-stream;q=0.8,*/*;q=0.1",
            "User-Agent": "Orbit-Pegasus-Theme/2.5.3 (+local trailer cache)",
        })
        fd, temp_name = tempfile.mkstemp(prefix=target.stem + ".", suffix=".part", dir=str(self.trailer_dir))
        temp_path = Path(temp_name)
        written = 0
        try:
            with os.fdopen(fd, "wb") as handle:
                with urlopen(request, timeout=30) as response:
                    content_length = response.headers.get("Content-Length")
                    if content_length:
                        try:
                            declared = int(content_length)
                            if declared > MAX_STEAM_TRAILER:
                                raise RuntimeError("Steam trailer exceeds Orbit's 160 MiB safety limit")
                        except (TypeError, ValueError):
                            pass
                    content_type = str(response.headers.get("Content-Type", "")).lower()
                    if content_type and not (content_type.startswith("video/") or
                                             "octet-stream" in content_type or
                                             content_type.startswith("application/mp4")):
                        raise RuntimeError("Steam CDN did not return a video response")
                    while True:
                        chunk = response.read(1024 * 1024)
                        if not chunk:
                            break
                        written += len(chunk)
                        if written > MAX_STEAM_TRAILER:
                            raise RuntimeError("Steam trailer exceeded Orbit's 160 MiB safety limit")
                        handle.write(chunk)
                handle.flush()
                os.fsync(handle.fileno())

            if written < 8 or not self._is_trailer(temp_path, target.suffix):
                raise RuntimeError("Steam CDN response is not a valid MP4 or WebM trailer")
            os.replace(temp_path, target)
        finally:
            try:
                temp_path.unlink(missing_ok=True)
            except OSError:
                pass

    def _download_adaptive_trailer(self, url: str, target: Path) -> None:
        """Remux a Steam HLS/DASH H.264 stream into a local MP4 for Qt 5.15.

        Qt Multimedia builds commonly used by Pegasus do not reliably play
        adaptive manifests directly. FFmpeg reads the manifest and its segments,
        then stream-copies compatible H.264/AAC tracks into a seekable MP4.
        """
        ffmpeg = shutil.which("ffmpeg")
        if not ffmpeg:
            raise RuntimeError("Steam only provides an adaptive HLS/DASH trailer; install ffmpeg to convert it")
        parsed = urlsplit(url)
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            raise RuntimeError("Steam returned an invalid adaptive trailer URL")

        fd, temp_name = tempfile.mkstemp(prefix=target.stem + ".", suffix=".part", dir=str(self.trailer_dir))
        os.close(fd)
        temp_path = Path(temp_name)
        command = [
            ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-rw_timeout", "30000000",
            "-user_agent", "Orbit-Pegasus-Theme/2.5.3 (+local trailer cache)",
            "-headers", "Referer: https://store.steampowered.com/\r\n",
            "-i", url,
            "-map", "0:v:0", "-map", "0:a?",
            "-c", "copy", "-movflags", "+faststart", "-f", "mp4",
            str(temp_path),
        ]
        try:
            try:
                subprocess.run(command, check=True, timeout=150, capture_output=True, text=True)
            except subprocess.TimeoutExpired as exc:
                raise RuntimeError("Steam adaptive trailer conversion timed out after 150 seconds") from exc
            except subprocess.CalledProcessError as exc:
                detail = (exc.stderr or "").strip()
                raise RuntimeError("FFmpeg could not convert Steam's adaptive trailer" +
                                   (f": {detail[-300:]}" if detail else "")) from exc
            if not temp_path.is_file() or temp_path.stat().st_size < 8 or not self._is_mp4(temp_path):
                raise RuntimeError("FFmpeg did not produce a valid MP4 trailer")
            if temp_path.stat().st_size > MAX_STEAM_TRAILER:
                raise RuntimeError("Steam trailer exceeds Orbit's 160 MiB safety limit")
            os.replace(temp_path, target)
        finally:
            try:
                temp_path.unlink(missing_ok=True)
            except OSError:
                pass

    def trailer(self, appid, cc="it", language="english"):
        """Return a cached, locally served MP4 or WebM, trying Steam variants.

        MP4 is preferred for broad Qt 5.15 decoder support. Alternative MP4
        qualities and WebM are fallbacks; every downloaded file is signature-checked.
        """
        try:
            appid = int(str(appid).strip())
        except (TypeError, ValueError):
            raise ValueError("AppID must be a positive integer")
        if appid <= 0 or appid >= 2**31:
            raise ValueError("AppID must be a positive 32-bit integer")

        self._cleanup_trailers()
        details = self.appdetails(str(appid), cc, language)
        entry = details.get(str(appid), {})
        data = entry.get("data") if isinstance(entry, dict) else None
        if not isinstance(data, dict):
            raise RuntimeError("Steam returned no game details for this AppID")

        movies = data.get("movies") if isinstance(data.get("movies"), list) else []
        movies = sorted(movies, key=lambda movie: bool(movie.get("highlight")) if isinstance(movie, dict) else False,
                        reverse=True)
        quality_order = ("720", "1080", "480", "360", "max")
        choices = []
        seen = set()

        def add_media(media, extension, adaptive=False):
            variants = []
            if isinstance(media, dict):
                for quality in quality_order:
                    url = media.get(quality)
                    if isinstance(url, str) and url:
                        variants.append(url)
            elif isinstance(media, str) and media:
                variants.append(media)
            for url in variants:
                if url not in seen:
                    seen.add(url)
                    choices.append((url, extension, adaptive))

        # Keep progressive MP4/WebM first for older Qt 5.15 builds. Current
        # Steam Store payloads often omit these fields and expose HLS/DASH
        # manifests instead; those are remuxed locally by FFmpeg below.
        for movie in movies:
            if isinstance(movie, dict):
                add_media(movie.get("mp4"), ".mp4")
        for movie in movies:
            if isinstance(movie, dict):
                add_media(movie.get("webm"), ".webm")
        for field in ("hls_h264", "dash_h264"):
            for movie in movies:
                if isinstance(movie, dict):
                    add_media(movie.get(field), ".mp4", adaptive=True)

        failures = []
        for url, extension, adaptive in choices:
            parsed = urlsplit(url)
            if parsed.scheme not in ("http", "https") or not parsed.netloc:
                failures.append("Steam returned an invalid trailer URL")
                continue
            digest = hashlib.sha1(url.encode("utf-8")).hexdigest()[:16]
            target = self.trailer_dir / f"{appid}-{digest}{extension}"
            with self._lock:
                trailer_lock = self._trailer_locks.setdefault(digest, threading.Lock())
            with trailer_lock:
                if target.is_file() and target.stat().st_size > 0 and \
                        time.time() - target.stat().st_mtime <= STEAM_TRAILER_TTL and self._is_trailer(target):
                    try:
                        os.utime(target, None)
                    except OSError:
                        pass
                    log_event("steam_trailer_cache_hit", appid=appid, trailerCached=True,
                              trailerBytes=target.stat().st_size, result="cached")
                    return {"appid": appid, "path": str(target), "cached": True,
                            "mediaType": self._trailer_content_type(target)}
                if target.exists():
                    target.unlink(missing_ok=True)
                try:
                    trailer_started = time.perf_counter()
                    if adaptive:
                        self._download_adaptive_trailer(url, target)
                    else:
                        self._download_trailer(url, target)
                    log_event("steam_trailer_downloaded", appid=appid, trailerCached=False,
                              trailerBytes=target.stat().st_size, result="downloaded",
                              durationMs=round((time.perf_counter() - trailer_started) * 1000),
                              reason="adaptive" if adaptive else "progressive")
                    return {"appid": appid, "path": str(target), "cached": False,
                            "mediaType": self._trailer_content_type(target)}
                except (HTTPError, URLError, TimeoutError, OSError, RuntimeError) as exc:
                    failures.append(str(exc) or "Steam trailer download failed")
                    log_event("steam_trailer_candidate_failed", level="WARNING", appid=appid,
                              reason=str(exc))
                    continue

        message = "; ".join(dict.fromkeys(failures))
        raise RuntimeError(message[:500] if message else
                           "Steam returned no progressive or adaptive H.264 trailer (MP4/WebM/HLS/DASH)")

    def appdetails(self, appids, cc="it", language="english"):
        """Return full appdetails for up to ten IDs without multi-ID requests.

        Steam's Store endpoint currently rejects CSV appids when the caller
        requests the full metadata payload (HTTP 400). Multi-ID requests are
        restricted to a narrow price_overview filter, which is insufficient
        for Orbit's descriptions, screenshots, trailers, genres and publishers.
        Fetch each app separately, concurrently but conservatively, then merge
        the results into the ID-keyed shape expected by the QML client.
        """
        if isinstance(appids, str):
            raw_ids = appids.split(",")
        elif isinstance(appids, (list, tuple)):
            raw_ids = list(appids)
        else:
            raw_ids = [appids]
        ids = []
        for raw in raw_ids:
            try:
                appid = int(str(raw).strip())
            except (TypeError, ValueError):
                raise ValueError("App IDs must be comma-separated positive integers")
            if appid <= 0 or appid >= 2**31:
                raise ValueError("App IDs must be positive 32-bit integers")
            if appid not in ids:
                ids.append(appid)
        if not ids or len(ids) > 10:
            raise ValueError("Request between 1 and 10 Steam AppIDs at a time")

        region = self._region(cc)
        language = self._language(language)
        batch_started = time.perf_counter()
        log_event("appdetails_batch_start", count=len(ids), appids=ids)

        def fetch_one(appid: int):
            params = urlencode({"appids": str(appid), "cc": region, "l": language})
            url = f"https://store.steampowered.com/api/appdetails?{params}"
            with self._rate_lock:
                self._appdetails_counts["requested"] += 1
            try:
                payload = self._cached_json(url, 86400.0)
                if not isinstance(payload, dict):
                    entry = {"success": False, "error": "Steam returned an invalid appdetails object"}
                else:
                    entry = payload.get(str(appid))
                    if not isinstance(entry, dict):
                        # A few storefront edge cases return the appdetails object directly.
                        entry = payload if "data" in payload and "success" in payload else {
                            "success": False, "error": "Steam returned no details for this AppID"}
                is_available = entry.get("success") is True and isinstance(entry.get("data"), dict)
                with self._rate_lock:
                    if is_available:
                        self._appdetails_counts["available"] += 1
                    else:
                        self._appdetails_counts["unavailable"] += 1
                if is_available:
                    log_event("appdetails_item_available", level="DEBUG", appid=appid,
                              result="available")
                else:
                    log_event("appdetails_item_unavailable", level="INFO", appid=appid,
                              result="unavailable", reason=str(entry.get("error", "success_false"))[:160])
                return str(appid), entry
            except Exception as exc:
                with self._rate_lock:
                    self._appdetails_counts["transportErrors"] += 1
                log_event("appdetails_item_error", level="WARNING", appid=appid,
                          httpStatus=int(getattr(exc, "status", 0) or 0), message=str(exc))
                raise

        merged = {}
        # Keep concurrency low to avoid bursts against Steam's unofficial Store API.
        with ThreadPoolExecutor(max_workers=min(2, len(ids))) as pool:
            futures = {pool.submit(fetch_one, appid): appid for appid in ids}
            for future in as_completed(futures):
                appid = futures[future]
                try:
                    key, value = future.result()
                    merged[key] = value
                except Exception as exc:
                    merged[str(appid)] = {
                        "success": False,
                        "status": int(getattr(exc, "status", 0) or 0),
                        "error": str(exc) or "Steam appdetails request failed",
                    }
        # Preserve caller ordering for deterministic QML iteration and tests.
        result = {str(appid): merged.get(str(appid), {"success": False, "error": "No response"}) for appid in ids}
        available = sum(1 for entry in result.values() if isinstance(entry, dict)
                        and entry.get("success") is True and isinstance(entry.get("data"), dict))
        unavailable = len(ids) - available
        log_event("appdetails_batch_finish", count=len(ids), available=available, unavailable=unavailable,
                  durationMs=round((time.perf_counter() - batch_started) * 1000))
        return result


class OrbitHttpHandler(BaseHTTPRequestHandler):
    server_version = f"OrbitAWBridge/{BRIDGE_VERSION}"
    protocol_version = "HTTP/1.1"

    @property
    def bridge(self) -> BridgeService:
        return self.server.bridge  # type: ignore[attr-defined]

    @staticmethod
    def _is_client_disconnect(exc: BaseException) -> bool:
        return isinstance(exc, (BrokenPipeError, ConnectionResetError, ConnectionAbortedError)) or (
            isinstance(exc, OSError) and getattr(exc, "errno", None) in (32, 54, 103, 104)
        )

    def handle_one_request(self) -> None:
        # Qt Multimedia routinely aborts an in-flight range request when a user
        # skips, seeks, pauses, or closes a trailer. Treat that as normal media
        # lifecycle, not an unhandled server exception printed by systemd.
        try:
            super().handle_one_request()
        except OSError as exc:
            if self._is_client_disconnect(exc):
                self.close_connection = True
                return
            raise

    def _headers(self, status: int, body: bytes, content_type: str = "application/json; charset=utf-8") -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _json(self, status: int, value: dict) -> None:
        self._headers(status, json_bytes(value))

    def do_OPTIONS(self) -> None:  # noqa: N802
        self._headers(204, b"")

    def _serve_trailer(self, appid: str, cc: str, language: str, head_only: bool = False) -> None:
        try:
            result = self.server.steam_proxy.trailer(appid, cc, language)
            path = Path(str(result.get("path", ""))).resolve()
            root = self.server.steam_proxy.trailer_dir.resolve()
            if root not in path.parents or not path.is_file():
                raise RuntimeError("Trailer cache path is invalid")
            size = path.stat().st_size
            start = 0
            end = size - 1
            range_header = self.headers.get("Range", "")
            if range_header.startswith("bytes="):
                raw = range_header[6:].split(",", 1)[0].strip()
                if raw:
                    if raw.startswith("-"):
                        length = int(raw[1:] or "0")
                        if length > 0:
                            start = max(0, size - length)
                    else:
                        pieces = raw.split("-", 1)
                        start = int(pieces[0])
                        if len(pieces) > 1 and pieces[1]:
                            end = int(pieces[1])
                    if start >= size or start < 0 or end < start:
                        self.send_response(416)
                        self.send_header("Content-Range", f"bytes */{size}")
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                        return
                    end = min(end, size - 1)
                    status = 206
                else:
                    status = 200
            else:
                status = 200

            length = end - start + 1
            log_event("steam_trailer_stream_start", level="DEBUG", appid=appid,
                      httpStatus=206 if status == 206 else 200, streamBytes=length,
                      rangeStart=start, rangeEnd=end, result="head" if head_only else "get")
            self.send_response(status)
            self.send_header("Content-Type", self.server.steam_proxy._trailer_content_type(path))
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(length))
            self.send_header("X-Content-Type-Options", "nosniff")
            if status == 206:
                self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            self.send_header("Cache-Control", "private, max-age=21600")
            self.end_headers()
            if head_only:
                return
            with open(path, "rb") as handle:
                handle.seek(start)
                remaining = length
                while remaining:
                    chunk = handle.read(min(1024 * 1024, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
            log_event("steam_trailer_stream_finished", level="DEBUG", appid=appid,
                      streamBytes=length, result="complete")
        except OSError as exc:
            if self._is_client_disconnect(exc):
                log_event("steam_trailer_stream_aborted", level="DEBUG", appid=appid,
                          reason="client disconnected or cancelled range request")
                self.close_connection = True
                return
            log_event("steam_trailer_stream_error", level="ERROR", appid=appid, message=str(exc))
            self._json(502, {"ok": False, "error": str(exc) or "Steam trailer request failed"})
        except (ValueError, TypeError) as exc:
            log_event("steam_trailer_range_invalid", level="WARNING", appid=appid, message=str(exc))
            self._json(400, {"ok": False, "error": "Invalid trailer range or AppID"})
        except Exception as exc:
            log_event("steam_trailer_stream_unexpected_error", level="ERROR", appid=appid, message=str(exc))
            self._json(502, {"ok": False, "error": str(exc) or "Steam trailer request failed"})

    def do_HEAD(self) -> None:  # noqa: N802
        parsed = urlsplit(self.path)
        query = parse_qs(parsed.query, keep_blank_values=True)
        one = lambda key, default="": query.get(key, [default])[0]
        if parsed.path == "/steam/trailer-file":
            self._serve_trailer(one("appid"), one("cc", "it"), one("l", "english"), head_only=True)
        else:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()

    def do_GET(self) -> None:  # noqa: N802
        parsed = urlsplit(self.path)
        query = parse_qs(parsed.query, keep_blank_values=True)
        one = lambda key, default="": query.get(key, [default])[0]
        if parsed.path == "/status":
            self._json(200, self.bridge.status())
        elif parsed.path == "/health":
            self._json(200, {"ok": True, "bridgeVersion": BRIDGE_VERSION, "steamProxy": True})
        elif parsed.path == "/steam/recommendation-history":
            self._json(200, self.server.steam_proxy.recommendation_history())
        elif parsed.path == "/steam/diagnostics":
            self._json(200, self.server.steam_proxy.diagnostics())
        elif parsed.path == "/steam/featured":
            self._steam_request(lambda: self.server.steam_proxy.featured(one("cc", "it"), one("l", "english")))
        elif parsed.path == "/steam/search":
            self._steam_request(lambda: self.server.steam_proxy.search(one("term"), one("cc", "it"), one("l", "english")))
        elif parsed.path == "/steam/appdetails":
            self._steam_request(lambda: self.server.steam_proxy.appdetails(one("appids"), one("cc", "it"), one("l", "english")))
        elif parsed.path == "/steam/assets":
            self._steam_request(lambda: self.server.steam_proxy.assets(one("appids"), one("cc", "it"), one("l", "english")))
        elif parsed.path == "/steam/trailer":
            def trailer_metadata():
                result = self.server.steam_proxy.trailer(one("appid"), one("cc", "it"), one("l", "english"))
                public_result = {
                    "appid": result.get("appid"),
                    "cached": bool(result.get("cached")),
                    "url": "http://127.0.0.1:" + str(self.server.server_address[1]) + "/steam/trailer-file?appid=" + one("appid")
                }
                return public_result
            self._steam_request(trailer_metadata)
        elif parsed.path == "/steam/trailer-file":
            self._serve_trailer(one("appid"), one("cc", "it"), one("l", "english"))
        else:
            self._json(404, {"ok": False, "error": "Unknown endpoint"})

    def _steam_request(self, callback) -> None:
        endpoint = urlsplit(self.path).path
        query = parse_qs(urlsplit(self.path).query, keep_blank_values=True)
        context = {"endpoint": endpoint}
        if query.get("term"):
            context["term"] = query.get("term", [""])[0]
        if query.get("appids"):
            context["appidCount"] = len([x for x in query.get("appids", [""])[0].split(",") if x])
        if query.get("appid"):
            context["appid"] = query.get("appid", [""])[0]
        started = time.perf_counter()
        log_event("local_steam_request_start", level="DEBUG", **context)
        status = 200
        error_message = ""
        try:
            data = callback()
        except SteamUpstreamError as exc:
            # Preserve the upstream status instead of turning Steam's 403/429
            # into an opaque local 502. The QML client can stop its fan-out and
            # show a useful retry/cooldown message without sending more calls.
            status = exc.status if 400 <= exc.status <= 599 else 503
            error_message = str(exc) or "Steam Store request failed"
            self._json(status, {"ok": False, "status": status, "retryAfter": exc.retry_after,
                                "error": error_message})
        except ValueError as exc:
            status = 400
            error_message = str(exc)
            self._json(status, {"ok": False, "error": error_message})
        except TimeoutError as exc:
            status = 504
            error_message = str(exc)
            self._json(status, {"ok": False, "error": error_message})
        except Exception as exc:
            status = 502
            error_message = str(exc) or "Steam Store request failed"
            self._json(status, {"ok": False, "error": error_message})
        else:
            payload = data if isinstance(data, dict) else {"data": data}
            if endpoint == "/steam/search":
                items = payload.get("items", []) if isinstance(payload, dict) else []
                result_count = len(items) if isinstance(items, list) else 0
            elif endpoint == "/steam/appdetails":
                result_count = len(payload) if isinstance(payload, dict) else 0
            elif endpoint == "/steam/assets":
                result_count = len(payload.get("items", {})) if isinstance(payload.get("items"), dict) else 0
            else:
                result_count = 0
            self._json(200, payload)
            log_event("local_steam_request_finish", **context, httpStatus=200,
                      resultCount=result_count, durationMs=round((time.perf_counter() - started) * 1000))
            return
        log_event("local_steam_request_finish", level="WARNING" if status < 500 else "ERROR",
                  **context, httpStatus=status, durationMs=round((time.perf_counter() - started) * 1000),
                  error=error_message)

    def do_POST(self) -> None:  # noqa: N802
        parsed = urlsplit(self.path)
        if parsed.path not in ("/bridge-game", "/steam/recommendation-history", "/client-log"):
            self._json(404, {"ok": False, "error": "Unknown endpoint"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            if parsed.path == "/client-log":
                log_event("client_log_rejected", level="WARNING", reason="invalid_content_length")
            self._json(400, {"ok": False, "error": "Invalid Content-Length"})
            return
        if length <= 0 or length > MAX_HTTP_BODY:
            if parsed.path == "/client-log":
                log_event("client_log_rejected", level="WARNING", reason="invalid_body_size", bodyBytes=length)
            self._json(413, {"ok": False, "error": "Request body must be between 1 byte and 64 KiB"})
            return
        try:
            request = json.loads(self.rfile.read(length).decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            if parsed.path == "/client-log":
                log_event("client_log_rejected", level="WARNING", reason="invalid_json", bodyBytes=length)
            self._json(400, {"ok": False, "error": "Request body must be valid UTF-8 JSON"})
            return
        if parsed.path == "/client-log":
            if not isinstance(request, dict):
                log_event("client_log_rejected", level="WARNING", reason="non_object_json", bodyBytes=length)
                self._json(400, {"ok": False, "error": "Client log event must be a JSON object"})
                return
            event = re.sub(r"[^A-Za-z0-9_.-]+", "_", str(request.get("event", "unknown")))[:72]
            level = str(request.get("level", "INFO")).upper()
            if level not in ("DEBUG", "INFO", "WARNING", "ERROR"):
                level = "INFO"
            details = request.get("details", {})
            if not isinstance(details, dict):
                details = {}
            safe_details = {key: value for key, value in details.items() if key in LOG_SAFE_FIELDS}
            safe_details.setdefault("source", "qml")
            log_event("qml." + event, level=level, **safe_details)
            self._json(202, {"ok": True})
            return

        if parsed.path == "/steam/recommendation-history":
            if not isinstance(request, dict) or not isinstance(request.get("ids", []), list):
                self._json(400, {"ok": False, "error": "Recommendation history must contain an ids array"})
                return
            if len(request.get("ids", [])) > 100:
                self._json(413, {"ok": False, "error": "At most 100 recommendation IDs may be recorded per request"})
                return
            try:
                self._json(200, self.server.steam_proxy.record_recommendation_history(request.get("ids", [])))
            except OSError as exc:
                self._json(500, {"ok": False, "error": "Could not save recommendation history: " + str(exc)})
            return

        if not isinstance(request, dict) or not isinstance(request.get("name"), str) or not request["name"].strip():
            self._json(400, {"ok": False, "error": "A non-empty game name is required"})
            return

        safe_request: dict = {"name": request["name"].strip()[:512]}
        for field in ("exe", "launchOptions"):
            value = request.get(field)
            if isinstance(value, str) and value.strip():
                safe_request[field] = value.strip()[:4096]
        app_id = request.get("steamAppId")
        if isinstance(app_id, (int, float)) and not isinstance(app_id, bool) and 0 < app_id < 2**31:
            safe_request["steamAppId"] = int(app_id)

        try:
            reply = self.bridge.request_game(safe_request)
        except TimeoutError as exc:
            self._json(504, {"ok": False, "error": str(exc)})
        except RuntimeError as exc:
            self._json(503, {"ok": False, "error": str(exc)})
        except Exception as exc:
            self._json(502, {"ok": False, "error": f"Bridge request failed: {exc}"})
        else:
            self._json(200, {"ok": True, "reply": reply})

    def handle_error(self) -> None:
        exc_type, exc_value, exc_tb = __import__("sys").exc_info()
        if exc_value is not None and self._is_client_disconnect(exc_value):
            log_event("http_client_disconnect", level="DEBUG", endpoint=urlsplit(self.path).path)
            return
        log_event("http_handler_unhandled_error", level="ERROR",
                  endpoint=urlsplit(getattr(self, "path", "")).path,
                  message=str(exc_value) if exc_value else "unknown handler exception")
        try:
            ORBIT_LOGGER.error("http_handler_traceback", exc_info=(exc_type, exc_value, exc_tb))
        except Exception:
            pass

    def log_message(self, fmt: str, *args: Any) -> None:
        # Access logs go to the rotating Orbit file instead of journalctl.
        try:
            log_event("http_access", level="DEBUG", message=(fmt % args)[:300])
        except Exception:
            return


def main() -> int:
    parser = argparse.ArgumentParser(description="Orbit ↔ Achievement Watcher Next local bridge")
    parser.add_argument("--aw-host", default="127.0.0.1", help="AW Next WebSocket host (default: 127.0.0.1)")
    parser.add_argument("--aw-port", type=int, default=8082, help="AW Next WebSocket port (default: 8082)")
    parser.add_argument("--http-port", type=int, default=8765, help="Orbit local HTTP port (default: 8765)")
    parser.add_argument("--request-timeout", type=float, default=12.0, help="Seconds to wait for an AW Next lookup")
    parser.add_argument("--config-file", default="", help="Explicit Orbit bridge JSON config path")
    args = parser.parse_args()

    log_path = configure_logging()
    log_event("bridge_starting", bridgeVersion=BRIDGE_VERSION, port=args.http_port,
              source="systemd", logPath=log_path or "unavailable")
    # Do not offer a non-loopback bind option: game-library details should stay local.
    bridge = BridgeService(args.aw_host, args.aw_port, args.request_timeout)
    bridge.start()
    server = ThreadingHTTPServer(("127.0.0.1", args.http_port), OrbitHttpHandler)
    server.daemon_threads = True
    server.bridge = bridge  # type: ignore[attr-defined]
    server.steam_proxy = SteamStoreProxy()  # type: ignore[attr-defined]
    log_event("bridge_started", bridgeVersion=BRIDGE_VERSION, port=args.http_port,
              logEnabled=bool(log_path), logPath=log_path or "unavailable",
              cachePersistent=bool(server.steam_proxy.cache_persistent))
    print(f"Orbit AW Bridge {BRIDGE_VERSION} listening at http://127.0.0.1:{args.http_port}")
    print(f"Orbit diagnostic log: {log_path or 'unavailable; see journalctl'}")
    print(f"Connecting to Achievement Watcher Next at ws://{args.aw_host}:{args.aw_port}")
    print("Keep this window open while using Orbit. Press Ctrl+C to stop.")
    try:
        server.serve_forever(poll_interval=0.25)
    except KeyboardInterrupt:
        print("\nStopping Orbit AW Bridge…")
    finally:
        log_event("bridge_stopping", bridgeVersion=BRIDGE_VERSION)
        server.shutdown()
        server.server_close()
        bridge.stop()
        bridge._thread.join(timeout=1.0)
        log_event("bridge_stopped", bridgeVersion=BRIDGE_VERSION)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
