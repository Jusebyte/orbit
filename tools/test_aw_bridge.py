#!/usr/bin/env python3
"""End-to-end protocol test using a local mock AW Next WebSocket server."""
import importlib.util
import json
import os
import socket
import struct
import sys
import threading
import time
import tempfile
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

SCRIPT = Path(__file__).with_name("orbit_aw_bridge.py")
spec = importlib.util.spec_from_file_location("orbit_aw_bridge", SCRIPT)
aw = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = aw
spec.loader.exec_module(aw)


def read_exact(sock, length):
    out = bytearray()
    while len(out) < length:
        part = sock.recv(length - len(out))
        if not part:
            raise ConnectionError("client disconnected")
        out.extend(part)
    return bytes(out)


def read_client_frame(sock):
    first, second = read_exact(sock, 2)
    fin = bool(first & 0x80)
    opcode = first & 0x0F
    masked = bool(second & 0x80)
    if not masked:
        raise AssertionError("client-to-server WebSocket frames must be masked")
    length = second & 0x7F
    if length == 126:
        length = struct.unpack("!H", read_exact(sock, 2))[0]
    elif length == 127:
        length = struct.unpack("!Q", read_exact(sock, 8))[0]
    mask = read_exact(sock, 4) if masked else b""
    body = read_exact(sock, length) if length else b""
    if masked:
        body = bytes(byte ^ mask[i % 4] for i, byte in enumerate(body))
    return fin, opcode, body


def send_server_frame(sock, payload, opcode=1, final=True):
    if isinstance(payload, dict):
        payload = json.dumps(payload).encode("utf-8")
    elif isinstance(payload, str):
        payload = payload.encode("utf-8")
    first = (0x80 if final else 0) | opcode
    length = len(payload)
    if length < 126:
        header = bytes([first, length])
    elif length <= 0xFFFF:
        header = bytes([first, 126]) + struct.pack("!H", length)
    else:
        header = bytes([first, 127]) + struct.pack("!Q", length)
    sock.sendall(header + payload)


class CaptureSocket:
    def __init__(self):
        self.data = b""

    def sendall(self, data):
        self.data += data


class MockAWNext:
    def __init__(self):
        self.server = socket.socket()
        self.server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.server.bind(("127.0.0.1", 0))
        self.server.listen(1)
        self.port = self.server.getsockname()[1]
        self.received = []
        self.error = None
        self.connection = None
        self.pong_seen = False
        self.late_reply_sent = False
        self.thread = threading.Thread(target=self.run, daemon=True)
        self.thread.start()

    def run(self):
        try:
            conn, _ = self.server.accept()
            self.connection = conn
            conn.settimeout(8)
            request = bytearray()
            while b"\r\n\r\n" not in request:
                request.extend(conn.recv(4096))
            header = bytes(request).decode("latin-1")
            key = next(line.split(":", 1)[1].strip() for line in header.split("\r\n") if line.lower().startswith("sec-websocket-key:"))
            accept = aw.base64.b64encode(aw.hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
            conn.sendall(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n").encode())
            send_server_frame(conn, b"orbit-ping", opcode=9)
            while True:
                fin, opcode, body = read_client_frame(conn)
                if opcode == 8:
                    return
                if opcode == 10:
                    self.pong_seen = body == b"orbit-ping"
                    continue
                if opcode != 1:
                    continue
                command = json.loads(body.decode())
                self.received.append(command)
                reply = {
                    "cmd": "bridge-game",
                    "id": command["id"],
                    "bridge": 1,
                    "found": True,
                    "game": {
                        "id": "steam-12345",
                        "name": command.get("name", "Mock Game"),
                        "total": 2,
                        "unlocked": 1,
                        "achievements": [
                            {"id": "a1", "name": "First", "description": "First unlock", "icon": "http://127.0.0.1:8082/bridge/icon/a1", "unlocked": True, "unlockedAt": 1790000000, "rarity": 22.5},
                            {"id": "a2", "name": "Second", "description": "Still locked", "iconLocked": "http://127.0.0.1:8082/bridge/icon/a2", "unlocked": False, "progress": {"current": 3, "max": 10}},
                        ],
                    },
                }
                if command.get("name") == "No Reply":
                    # Force the helper's request timeout, then deliver a late
                    # bridge-game response. It must not become an unlock event.
                    time.sleep(0.55)
                    send_server_frame(conn, reply)
                    self.late_reply_sent = True
                    continue
                reply_bytes = json.dumps(reply).encode("utf-8")
                split = len(reply_bytes) // 2
                send_server_frame(conn, reply_bytes[:split], opcode=1, final=False)
                send_server_frame(conn, reply_bytes[split:], opcode=0, final=True)
                send_server_frame(conn, {"type": "achievement", "appID": "steam-12345", "name": "Second"})
                send_server_frame(conn, {"type": "achievement", "appID": "steam-other", "name": "Other game"})
                send_server_frame(conn, b"{malformed-json")
        except Exception as exc:
            self.error = exc
        finally:
            if self.connection:
                try:
                    self.connection.close()
                except OSError:
                    pass
            self.server.close()


def get_json(url):
    with urllib.request.urlopen(url, timeout=3) as response:
        return response.status, json.loads(response.read().decode("utf-8"))


def post_json(url, payload):
    data = json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=5) as response:
        return response.status, json.loads(response.read().decode("utf-8"))


def main():
    log_tmp = tempfile.TemporaryDirectory(prefix="orbit-aw-bridge-log-test-")
    log_path = Path(log_tmp.name) / "logs" / "orbit.log"
    assert aw.configure_logging(log_path) == str(log_path)

    # Exercise the client's 64-bit payload length path independently of HTTP's
    # 64 KiB request ceiling; AW Next replies may use larger server frames.
    capture = CaptureSocket()
    aw.send_frame(capture, b"z" * 65536)
    assert capture.data[1] & 0x7F == 127
    assert struct.unpack("!Q", capture.data[2:10])[0] == 65536
    mask = capture.data[10:14]
    encoded = capture.data[14:]
    assert bytes(byte ^ mask[i % 4] for i, byte in enumerate(encoded)) == b"z" * 65536

    mock = MockAWNext()
    bridge = aw.BridgeService("127.0.0.1", mock.port, request_timeout=4)
    bridge.start()

    http = ThreadingHTTPServer(("127.0.0.1", 0), aw.OrbitHttpHandler)
    http.daemon_threads = True
    http.bridge = bridge
    http_thread = threading.Thread(target=http.serve_forever, daemon=True)
    http_thread.start()
    base = f"http://127.0.0.1:{http.server_port}"

    try:
        deadline = time.time() + 4
        while time.time() < deadline and not bridge.status()["connected"]:
            time.sleep(0.05)
        assert bridge.status()["connected"], f"bridge did not connect: {bridge.status()}"

        status, body = get_json(base + "/health")
        assert status == 200 and body["ok"] is True and body["bridgeVersion"] == aw.BRIDGE_VERSION

        status, body = get_json(base + "/status")
        assert status == 200 and body["connected"] is True and body["instanceId"]
        bridge_instance_id = body["instanceId"]

        # Recommendation recency is persisted by the helper so the Discover and
        # Suggestions clients share one history across page instances/restarts.
        http.steam_proxy = aw.SteamStoreProxy(fetcher=lambda _url: {}, history_path=Path(__file__).with_name(".test-recommendation-history.json"))
        status, body = get_json(base + "/steam/recommendation-history")
        assert status == 200 and body["ids"] == []
        status, body = post_json(base + "/steam/recommendation-history", {"ids": [101, 202, 101, -5, "bad"]})
        assert status == 200 and body["ids"] == [101, 202]
        status, body = get_json(base + "/steam/recommendation-history")
        assert status == 200 and body["ids"] == [101, 202]
        # A newly-created helper instance must reload the same file from disk.
        history_path = Path(__file__).with_name(".test-recommendation-history.json")
        http.steam_proxy = aw.SteamStoreProxy(fetcher=lambda _url: {}, history_path=history_path)
        status, body = get_json(base + "/steam/recommendation-history")
        assert status == 200 and body["ids"] == [101, 202]
        try:
            history_path.unlink(missing_ok=True)
        except OSError:
            pass

        options = urllib.request.Request(base + "/bridge-game", method="OPTIONS")
        with urllib.request.urlopen(options, timeout=2) as response:
            assert response.status == 204
            assert response.headers.get("Access-Control-Allow-Origin") is None, "loopback helper must not grant wildcard browser CORS"

        status, body = post_json(base + "/bridge-game", {
            "name": "Example RPG",
            "exe": "C:/Games/Example/" + ("long-folder/" * 16) + "game.exe",
            "launchOptions": "--fullscreen",
            "steamAppId": 12345,
        })
        assert status == 200 and body["ok"] is True
        reply = body["reply"]
        assert reply["found"] is True and reply["game"]["total"] == 2
        assert reply["game"]["achievements"][1]["progress"] == {"current": 3, "max": 10}
        assert mock.received and mock.received[0]["cmd"] == "bridge-game"
        assert mock.received[0]["exe"].endswith("game.exe") and len(mock.received[0]["exe"]) > 125
        assert mock.received[0]["steamAppId"] == 12345
        assert mock.received[0]["id"].startswith("orbit-")

        # The live unlock feed is preserved in status for Orbit's game-id match.
        deadline = time.time() + 2
        live = None
        while time.time() < deadline:
            live = bridge.status()
            if live["eventSeq"] > 0:
                break
            time.sleep(0.05)
        assert live and live["eventSeq"] == 2 and live["event"]["appID"] == "steam-other"
        deadline = time.time() + 1
        while time.time() < deadline and not mock.pong_seen:
            time.sleep(0.02)
        assert mock.pong_seen, "client did not reply to server ping"
        assert len(live["events"]) == 2
        assert live["events"][0]["event"]["appID"] == "steam-12345"
        assert live["events"][1]["event"]["appID"] == "steam-other"

        # The helper retains a bounded history while keeping a monotonically increasing cursor.
        for index in range(130):
            bridge._handle_payload(1, aw.json_bytes({"type": "achievement", "appID": "overflow-" + str(index)}))
        bridge._handle_payload(1, aw.json_bytes({"cmd": "bridge-game", "id": "orbit-late-reply", "found": True}))
        retained = bridge.status()
        assert retained["eventSeq"] == 132 and len(retained["events"]) == 128
        assert retained["events"][0]["seq"] == 5 and retained["events"][-1]["seq"] == 132
        assert retained["instanceId"] == bridge_instance_id

        # A slow AW Next reply becomes a gateway timeout, and its late response
        # must be ignored rather than added to the live-unlock event stream.
        bridge.request_timeout = 0.2
        timed_out = urllib.request.Request(
            base + "/bridge-game",
            data=json.dumps({"name": "No Reply"}).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )
        try:
            urllib.request.urlopen(timed_out, timeout=3)
            raise AssertionError("slow AW Next request did not time out")
        except urllib.error.HTTPError as exc:
            assert exc.code == 504
            timeout_body = json.loads(exc.read().decode("utf-8"))
            assert "did not answer" in timeout_body["error"]
        deadline = time.time() + 2
        while time.time() < deadline and not mock.late_reply_sent:
            time.sleep(0.02)
        assert mock.late_reply_sent, "mock did not deliver the late response"
        time.sleep(0.15)  # Allow the reader thread to process the just-sent reply.
        assert bridge.status()["eventSeq"] == 132, "late bridge-game reply was misclassified as an unlock event"

        # A helper that is not connected fails fast instead of queuing requests forever.
        disconnected = aw.BridgeService("127.0.0.1", 1, request_timeout=0.1)
        try:
            disconnected.request_game({"name": "Offline"})
            raise AssertionError("disconnected bridge accepted a request")
        except RuntimeError:
            pass

        # Invalid request data is rejected by the HTTP layer without reaching AW Next.
        for invalid_body, expected_status in ((b"{}", 400), (b"{bad json", 400)):
            bad = urllib.request.Request(base + "/bridge-game", data=invalid_body, headers={"Content-Type": "application/json"})
            try:
                urllib.request.urlopen(bad, timeout=2)
                raise AssertionError("invalid bridge request was not rejected")
            except urllib.error.HTTPError as exc:
                assert exc.code == expected_status

        oversized = urllib.request.Request(
            base + "/bridge-game", data=b"x" * (aw.MAX_HTTP_BODY + 1),
            headers={"Content-Type": "application/json"},
        )
        try:
            urllib.request.urlopen(oversized, timeout=2)
            raise AssertionError("oversized HTTP request was not rejected")
        except urllib.error.HTTPError as exc:
            assert exc.code == 413

        unknown = urllib.request.Request(base + "/unknown", method="GET")
        try:
            urllib.request.urlopen(unknown, timeout=2)
            raise AssertionError("unknown endpoint was not rejected")
        except urllib.error.HTTPError as exc:
            assert exc.code == 404

        print("AW Next bridge integration test: PASS (coalesced handshake data, masked 16/64-bit frames, ping/pong, fragmented replies, request routing, unlock JSON, burst history, late-reply filtering, timeout/disconnect, loopback HTTP, no wildcard CORS, invalid/oversized input)")
    finally:
        http.shutdown()
        http.server_close()
        bridge.stop()
        if mock.connection:
            try:
                mock.connection.close()
            except OSError:
                pass
        mock.thread.join(timeout=1)
        http_thread.join(timeout=1)
        for handler in list(aw.ORBIT_LOGGER.handlers):
            try:
                handler.flush()
            except Exception:
                pass
        log_contents = log_path.read_text(encoding="utf-8")
        for expected_event in ("awnext_connecting", "awnext_connected", "awnext_game_lookup_started",
                               "awnext_game_lookup_finished", "awnext_notification_received",
                               "awnext_game_lookup_timeout"):
            assert expected_event in log_contents, f"missing persistent log event: {expected_event}"
        assert "--fullscreen" not in log_contents and "launchOptions" not in log_contents, "AW launch options leaked into diagnostics"
        assert (log_path.stat().st_mode & 0o777) == 0o600
        log_tmp.cleanup()


if __name__ == "__main__":
    main()
