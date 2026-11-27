#!/usr/bin/env python3
"""Offline tests for Orbit's allow-listed Steam Store metadata proxy."""
from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import tempfile
import threading
from http.server import ThreadingHTTPServer
from urllib.error import HTTPError
import io
import logging
from urllib.parse import parse_qs, urlsplit
from urllib.request import Request, urlopen
from unittest.mock import patch
import orbit_aw_bridge as bridge_module  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from orbit_aw_bridge import OrbitHttpHandler, SteamStoreProxy, SteamUpstreamError  # noqa: E402

# Logging is isolated to a private temporary file during the test run.
log_test_dir = tempfile.TemporaryDirectory(prefix="orbit-log-suite-")
log_test_path = Path(log_test_dir.name) / "logs" / "orbit.log"
assert bridge_module.configure_logging(log_test_path) == str(log_test_path)
bridge_module.log_event("test_redaction", query="fighting games", token="DO_NOT_LOG_THIS",
                        message="authorization=secret-value https://example.test/path?cookie=private")
assert log_test_path.is_file()
assert (log_test_path.stat().st_mode & 0o777) == 0o600
log_text = log_test_path.read_text(encoding="utf-8")
assert "fighting games" in log_text and "DO_NOT_LOG_THIS" not in log_text
assert "cookie=private" not in log_text

# Log rotation must preserve private file permissions and a bounded number of backups.
rotation_path = Path(log_test_dir.name) / "rotation" / "orbit.log"
rotation_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
rotation_logger = logging.getLogger("orbit.test.rotation")
rotation_logger.handlers.clear()
rotation_logger.setLevel(logging.INFO)
rotation_logger.propagate = False
rotation_handler = bridge_module.PrivateRotatingFileHandler(
    str(rotation_path), maxBytes=180, backupCount=2, encoding="utf-8")
rotation_handler.setFormatter(logging.Formatter("%(message)s"))
rotation_logger.addHandler(rotation_handler)
for index in range(12):
    rotation_logger.info("rotation-entry-%02d-%s", index, "x" * 80)
rotation_handler.flush()
assert rotation_path.is_file() and (rotation_path.stat().st_mode & 0o777) == 0o600
rotation_backups = sorted(rotation_path.parent.glob("orbit.log.*"))
assert rotation_backups and len(rotation_backups) <= 2
assert all((item.stat().st_mode & 0o777) == 0o600 for item in rotation_backups)
rotation_logger.removeHandler(rotation_handler)
rotation_handler.close()

# Isolate integration-test caches from the user's real cache and from earlier test runs.
api_test_cache = tempfile.TemporaryDirectory(prefix="orbit-steam-api-suite-")
os.environ["XDG_CACHE_HOME"] = api_test_cache.name
os.environ["XDG_DATA_HOME"] = api_test_cache.name + "/data"

calls = []
def fake_fetcher(url: str):
    calls.append(url)
    parsed = urlsplit(url)
    query = parse_qs(parsed.query)
    if "featuredcategories" in url:
        return {"top_sellers": {"items": [{"id": 620, "type": "app"}]}}
    if "storesearch" in url:
        return {"items": [{"id": 440, "type": "app"}]}
    if "appdetails" in url:
        # The proxy must always call appdetails one AppID at a time for full
        # details. Steam currently rejects full multi-AppID requests with 400.
        ids = query.get("appids", [""])[0].split(",")
        assert len(ids) == 1, "full appdetails requests must contain exactly one AppID"
        appid = ids[0]
        name = {"620": "Portal 2", "440": "Team Fortress 2"}.get(appid, "Unknown")
        return {appid: {"success": True, "data": {"steam_appid": int(appid), "name": name, "screenshots": []}}}
    raise AssertionError("unexpected upstream URL: " + url)

proxy = SteamStoreProxy(fetcher=fake_fetcher)
featured = proxy.featured("IT", "english")
assert featured["top_sellers"]["items"][0]["id"] == 620
proxy.featured("IT", "english")
assert len(calls) == 1, "featured endpoint should be cached"
assert "cc=it" in calls[0]
assert proxy.search("FromSoftware", "it", "english")["items"][0]["id"] == 440

details = proxy.appdetails("620,440")
assert details["620"]["success"] is True and details["620"]["data"]["name"] == "Portal 2"
assert details["440"]["success"] is True and details["440"]["data"]["name"] == "Team Fortress 2"
appdetails_stats = proxy.diagnostics().get("appdetails", {})
assert appdetails_stats.get("requested") == 2 and appdetails_stats.get("available") == 2
assert appdetails_stats.get("unavailable") == 0 and appdetails_stats.get("transportErrors") == 0
appdetail_urls = [url for url in calls if "appdetails" in url]
assert len(appdetail_urls) == 2, "two IDs should produce two upstream appdetails requests"
for url in appdetail_urls:
    query = parse_qs(urlsplit(url).query)
    assert len(query.get("appids", [""])[0].split(",")) == 1


# Steam's current StoreBrowse assets endpoint returns hash-based library
# capsules. Verify the bridge resolves those into real image URLs and keeps
# legacy CDN alternatives for titles without a published hashed capsule.
asset_requests = []
def asset_fetcher(url: str):
    asset_requests.append(url)
    query = parse_qs(urlsplit(url).query)
    input_json = json.loads(query.get("input_json", ["{}"]) [0])
    assert input_json["data_request"]["include_assets"] is True
    assert input_json["context"]["country_code"] == "IT"
    return {"response": {"store_items": [{
        "appid": 777,
        "success": 1,
        "assets": {
            "asset_url_format": "steam/apps/777/${FILENAME}?t=12345",
            "library_capsule_2x": "abc123/library_600x900_2x.jpg",
            "library_capsule": "abc123/library_600x900.jpg",
            "header": "def456/header.jpg",
            "library_hero": "ghi789/library_hero.jpg",
        }
    }]}}
asset_proxy = SteamStoreProxy(fetcher=asset_fetcher)
asset_result = asset_proxy.assets("777,778", "it", "english")
assert asset_result["items"]["777"]["portraitImage"].endswith("abc123/library_600x900_2x.jpg?t=12345")
assert len(asset_result["items"]["777"]["portraitCandidates"]) >= 4
assert "/def456/header.jpg" in asset_result["items"]["777"]["headerImage"]
assert asset_result["items"]["778"]["portraitCandidates"] == []
assert len(asset_requests) == 1
assert asset_proxy.assets("777,778", "it", "english")["items"]["777"]["portraitImage"] == asset_result["items"]["777"]["portraitImage"]
assert len(asset_requests) == 1, "SteamStoreBrowse asset metadata should be cached"
try:
    asset_proxy.assets("777,not-an-id")
except ValueError:
    pass
else:
    raise AssertionError("invalid asset AppID was accepted")
assert SteamStoreProxy._safe_asset_filename("../outside.jpg") == ""

# A failed app should not discard successful details for its batch companions.
def partial_fetcher(url: str):
    if "appdetails" not in url:
        raise AssertionError("unexpected URL")
    appid = parse_qs(urlsplit(url).query).get("appids", [""])[0]
    if appid == "999":
        raise RuntimeError("Steam Store replied HTTP 400")
    return {appid: {"success": True, "data": {"steam_appid": int(appid), "name": "Working game"}}}

partial_proxy = SteamStoreProxy(fetcher=partial_fetcher)
partial = partial_proxy.appdetails("620,999")
assert partial["620"]["success"] is True
assert partial["999"]["success"] is False and "HTTP 400" in partial["999"]["error"]
partial_stats = partial_proxy.diagnostics().get("appdetails", {}) if 'partial_proxy' in globals() else partial.diagnostics().get("appdetails", {})
assert partial_stats.get("requested") == 2 and partial_stats.get("available") == 1
assert partial_stats.get("transportErrors") == 1

# The trailer path should try another quality when Steam's preferred variant
# returns an invalid response, verify the MP4 signature, and cache the result.
trailer_calls = []
def trailer_fetcher(url: str):
    if "appdetails" not in url:
        raise AssertionError("unexpected URL")
    appid = parse_qs(urlsplit(url).query).get("appids", [""])[0]
    return {appid: {"success": True, "data": {
        "steam_appid": int(appid),
        "movies": [{"highlight": True, "mp4": {
            "720": "https://cdn.example/broken-720.mp4",
            "max": "https://cdn.example/fallback.mp4"
        }}]
    }}}

trailer_proxy = SteamStoreProxy(fetcher=trailer_fetcher)
# The main proxy fixture already queried AppID 620. Remove that one fixture
# cache entry so the trailer-specific mock supplies its own movie metadata.
trailer_url = "https://store.steampowered.com/api/appdetails?appids=620&cc=it&l=english"
trailer_proxy._disk_cache_path(trailer_url).unlink(missing_ok=True)
trailer_proxy._cache.pop(trailer_url, None)
trailer_cache_tmp = tempfile.TemporaryDirectory(prefix="orbit-steam-proxy-test-")
trailer_proxy.trailer_dir = Path(trailer_cache_tmp.name)
real_trailer_downloader = trailer_proxy._download_trailer.__func__.__get__(trailer_proxy, SteamStoreProxy)
def fake_download(url, target):
    trailer_calls.append(url)
    if "broken-720" in url:
        raise RuntimeError("invalid preferred quality")
    target.write_bytes(b"\x00\x00\x00\x18ftypisom\x00\x00\x00\x00valid-mp4")
trailer_proxy._download_trailer = fake_download
trailer = trailer_proxy.trailer("620")
assert trailer_calls == ["https://cdn.example/broken-720.mp4", "https://cdn.example/fallback.mp4"]
assert trailer["cached"] is False and trailer_proxy._is_mp4(Path(trailer["path"]))
assert trailer_proxy.trailer("620")["cached"] is True, "successful trailer should be reused from the local cache"

# A WebM-only Steam movie remains playable as a final fallback and is served
# with its proper MIME type instead of being mislabeled as MP4.
webm_cache_tmp = tempfile.TemporaryDirectory(prefix="orbit-steam-webm-test-")
def webm_fetcher(url: str):
    appid = parse_qs(urlsplit(url).query).get("appids", [""])[0]
    return {appid: {"success": True, "data": {
        "steam_appid": int(appid),
        "movies": [{"webm": "https://cdn.example/only-webm.webm"}]
    }}}
webm_proxy = SteamStoreProxy(fetcher=webm_fetcher)
webm_proxy.trailer_dir = Path(webm_cache_tmp.name)
def fake_webm_download(_url, target):
    target.write_bytes(b"\x1aE\xdf\xa3" + b"\x00" * 32)
webm_proxy._download_trailer = fake_webm_download
webm_trailer = webm_proxy.trailer("621")
assert Path(webm_trailer["path"]).suffix == ".webm"
assert webm_trailer["mediaType"] == "video/webm"
assert webm_proxy._is_trailer(Path(webm_trailer["path"]))

# Modern Steam Store records can contain only HLS/DASH manifests. The bridge
# must pass HLS to FFmpeg conversion rather than reporting "no playable trailer".
hls_cache_tmp = tempfile.TemporaryDirectory(prefix="orbit-steam-hls-test-")
def hls_fetcher(url: str):
    appid = parse_qs(urlsplit(url).query).get("appids", [""])[0]
    return {appid: {"success": True, "data": {
        "steam_appid": int(appid),
        "movies": [{"hls_h264": "https://video.example/trailer/hls_264_master.m3u8", "highlight": True}]
    }}}
hls_proxy = SteamStoreProxy(fetcher=hls_fetcher)
hls_proxy.trailer_dir = Path(hls_cache_tmp.name)
hls_calls = []
def fake_hls_remux(url, target):
    hls_calls.append(url)
    target.write_bytes(b"\x00\x00\x00\x18ftypisom\x00\x00\x00\x00valid-hls-remux")
hls_proxy._download_adaptive_trailer = fake_hls_remux
hls_trailer = hls_proxy.trailer("622")
assert hls_calls == ["https://video.example/trailer/hls_264_master.m3u8"]
assert Path(hls_trailer["path"]).suffix == ".mp4"
assert hls_trailer["mediaType"] == "video/mp4"
assert hls_proxy._is_mp4(Path(hls_trailer["path"]))

# If HLS fails, a DASH H.264 manifest is retained as a fallback candidate.
dash_cache_tmp = tempfile.TemporaryDirectory(prefix="orbit-steam-dash-test-")
def dash_fetcher(url: str):
    appid = parse_qs(urlsplit(url).query).get("appids", [""])[0]
    return {appid: {"success": True, "data": {
        "steam_appid": int(appid),
        "movies": [{"hls_h264": "https://video.example/trailer/broken.m3u8",
                    "dash_h264": "https://video.example/trailer/h264.mpd", "highlight": True}]
    }}}
dash_proxy = SteamStoreProxy(fetcher=dash_fetcher)
dash_proxy.trailer_dir = Path(dash_cache_tmp.name)
dash_calls = []
def fake_dash_remux(url, target):
    dash_calls.append(url)
    if url.endswith("broken.m3u8"):
        raise RuntimeError("HLS manifest unavailable")
    target.write_bytes(b"\x00\x00\x00\x18ftypisom\x00\x00\x00\x00valid-dash-remux")
dash_proxy._download_adaptive_trailer = fake_dash_remux
dash_trailer = dash_proxy.trailer("623")
assert dash_calls == ["https://video.example/trailer/broken.m3u8", "https://video.example/trailer/h264.mpd"]
assert dash_proxy._is_mp4(Path(dash_trailer["path"]))

# The real downloader must reject a response that claims to be MP4 but is HTML.
class FakeResponse:
    status = 200
    headers = {"Content-Length": "32", "Content-Type": "video/mp4"}
    def __init__(self, body): self.body = body
    def __enter__(self): return self
    def __exit__(self, *_args): return False
    def read(self, _size=-1):
        body, self.body = self.body, b""
        return body

invalid_target = trailer_proxy.trailer_dir / "invalid-signature-test.mp4"
try:
    with patch.object(bridge_module, "urlopen", return_value=FakeResponse(b"<html>not a movie</html>")):
        try:
            real_trailer_downloader("https://cdn.example/not-video.mp4", invalid_target)
        except RuntimeError as error:
            assert "valid MP4" in str(error)
        else:
            raise AssertionError("downloader accepted a non-MP4 response")
    assert not invalid_target.exists()

    valid_mp4_target = trailer_proxy.trailer_dir / "valid-signature-test.mp4"
    valid_mp4 = b"\x00\x00\x00\x18ftypisom\x00\x00\x00\x00valid-mp4"
    with patch.object(bridge_module, "urlopen", return_value=FakeResponse(valid_mp4)):
        real_trailer_downloader("https://cdn.example/valid-video.mp4", valid_mp4_target)
    assert valid_mp4_target.read_bytes() == valid_mp4 and trailer_proxy._is_mp4(valid_mp4_target)
    valid_mp4_target.unlink(missing_ok=True)

    valid_webm_target = trailer_proxy.trailer_dir / "valid-signature-test.webm"
    valid_webm = b"\x1aE\xdf\xa3" + b"\x00" * 32
    with patch.object(bridge_module, "urlopen", return_value=FakeResponse(valid_webm)):
        real_trailer_downloader("https://cdn.example/valid-video.webm", valid_webm_target)
    assert valid_webm_target.read_bytes() == valid_webm and trailer_proxy._is_webm(valid_webm_target)
    valid_webm_target.unlink(missing_ok=True)
finally:
    invalid_target.unlink(missing_ok=True)


# Persistent metadata cache must survive a bridge process restart, and its
# directories/files must remain private to the user (0700/0600).
persistent_tmp = tempfile.TemporaryDirectory(prefix="orbit-api-cache-test-")
with patch.dict(os.environ, {"XDG_CACHE_HOME": persistent_tmp.name, "XDG_DATA_HOME": persistent_tmp.name + "/data"}):
    persistent_calls = []
    def persistent_fetcher(url):
        persistent_calls.append(url)
        if "appdetails" in url:
            appid = parse_qs(urlsplit(url).query).get("appids", [""])[0]
            return {appid: {"success": True, "data": {"steam_appid": int(appid), "name": "Disk Cached Game"}}}
        return {"items": [{"id": 99001, "type": "app"}]}
    first_proxy = SteamStoreProxy(fetcher=persistent_fetcher)
    first_proxy.search("disk-cache-test")
    first_proxy.appdetails("99001")
    assert first_proxy.cache_persistent is True
    cache_root = Path(persistent_tmp.name) / "orbit"
    assert cache_root.stat().st_mode & 0o777 == 0o700
    assert (cache_root / "steam-api").stat().st_mode & 0o777 == 0o700
    assert all((cache_root / "steam-api").glob("*.json"))
    assert all(path.stat().st_mode & 0o777 == 0o600 for path in (cache_root / "steam-api").glob("*.json"))
    restarted_calls = []
    second_proxy = SteamStoreProxy(fetcher=lambda url: (restarted_calls.append(url), (_ for _ in ()).throw(AssertionError("disk cache missed")))[1])
    assert second_proxy.search("disk-cache-test")["items"][0]["id"] == 99001
    assert second_proxy.appdetails("99001")["99001"]["data"]["name"] == "Disk Cached Game"
    assert restarted_calls == [], "positive Steam metadata should survive bridge restarts"
    assert second_proxy.diagnostics()["cache"]["persistent"] is True
    second_proxy.record_recommendation_history([99001, 99002])
    history_dir = Path(persistent_tmp.name) / "data" / "orbit-aw-bridge"
    history_file = history_dir / "recommendation-history.json"
    assert history_dir.stat().st_mode & 0o777 == 0o700
    assert history_file.stat().st_mode & 0o777 == 0o600
persistent_tmp.cleanup()

# The in-memory metadata cache must obey a byte budget, not only an entry cap.
mem_tmp = tempfile.TemporaryDirectory(prefix="orbit-api-memory-budget-")
with patch.dict(os.environ, {"XDG_CACHE_HOME": mem_tmp.name, "XDG_DATA_HOME": mem_tmp.name + "/data"}):
    memory_calls = []
    def memory_fetcher(url):
        memory_calls.append(url)
        term = parse_qs(urlsplit(url).query).get("term", ["x"])[0]
        return {"items": [{"id": 800001, "name": term + ("x" * 120)}]}
    memory_proxy = SteamStoreProxy(fetcher=memory_fetcher)
    memory_proxy.api_memory_cache_max = 260
    memory_proxy.search("first-memory-entry")
    memory_proxy.search("second-memory-entry")
    assert memory_proxy._cache_bytes <= 260
    assert memory_proxy.diagnostics()["cache"]["apiMemoryBytes"] <= 260
    first_url = next(url for url in memory_proxy._cache if "first-memory-entry" in url) if any("first-memory-entry" in url for url in memory_proxy._cache) else ""
    assert not first_url, "oldest memory cache entry should be evicted under byte pressure"
    disk_hits_before = memory_proxy._cache_counts["diskHits"]
    memory_proxy.search("first-memory-entry")
    assert memory_proxy._cache_counts["diskHits"] == disk_hits_before + 1, "evicted memory entry should still be served from persistent cache"
mem_tmp.cleanup()

# The persistent API cache has both a byte ceiling and an entry ceiling.
disk_tmp = tempfile.TemporaryDirectory(prefix="orbit-api-disk-budget-")
with patch.dict(os.environ, {"XDG_CACHE_HOME": disk_tmp.name, "XDG_DATA_HOME": disk_tmp.name + "/data"}):
    def disk_fetcher(url):
        term = parse_qs(urlsplit(url).query).get("term", ["x"])[0]
        return {"items": [{"id": 800002, "name": term + ("z" * 80)}]}
    disk_proxy = SteamStoreProxy(fetcher=disk_fetcher)
    disk_proxy.api_disk_cache_max = 1800
    disk_proxy.api_disk_cache_max_entries = 2
    for index in range(12):
        disk_proxy.search("disk-budget-" + str(index))
    disk_files = list(disk_proxy.api_cache_dir.glob("*.json"))
    disk_bytes = sum(path.stat().st_size for path in disk_files)
    assert len(disk_files) <= 2 and disk_bytes <= 1800, "persistent metadata cache exceeded its configured budget"
    diagnostic_cache = disk_proxy.diagnostics()["cache"]
    assert diagnostic_cache["apiDiskLimitBytes"] == 1800
    assert diagnostic_cache["apiDiskLimitEntries"] == 2
    assert disk_proxy._cache_counts["diskEvictions"] > 0

disk_tmp.cleanup()

# A 429 must become a typed upstream error, start a cooldown, and prevent an
# immediate burst of follow-up calls. No Steam account/API key is involved.
rate_tmp = tempfile.TemporaryDirectory(prefix="orbit-rate-limit-test-")
rate_calls = []
def rate_limited_open(request, timeout=0):
    rate_calls.append(request.full_url)
    raise HTTPError(request.full_url, 429, "Too Many Requests", {"Retry-After": "60"}, io.BytesIO(b"rate limited"))
with patch.dict(os.environ, {"XDG_CACHE_HOME": rate_tmp.name, "XDG_DATA_HOME": rate_tmp.name + "/data"}):
    rate_proxy = SteamStoreProxy(timeout=1)
    with patch.object(bridge_module, "urlopen", side_effect=rate_limited_open):
        try:
            rate_proxy.search("cooldown-test")
        except SteamUpstreamError as exc:
            assert exc.status == 429 and exc.retry_after >= 59
        else:
            raise AssertionError("Steam HTTP 429 was not preserved")
        try:
            rate_proxy.search("second-call-during-cooldown")
        except SteamUpstreamError as exc:
            assert exc.status == 429 and exc.retry_after > 0
        else:
            raise AssertionError("rate limit cooldown did not block a follow-up call")
    diagnostics = rate_proxy.diagnostics()
    assert diagnostics["upstream"]["lastStatus"] == 429
    assert diagnostics["upstream"]["cooldownSeconds"] > 0
    assert diagnostics["upstream"]["rateLimited"] == 1
    assert len(rate_calls) == 1, "cooldown should avoid repeated upstream hits"
rate_tmp.cleanup()

for invalid in ("", "abc", "-1", "1,2,3,4,5,6,7,8,9,10,11"):
    try:
        proxy.appdetails(invalid)
    except ValueError:
        pass
    else:
        raise AssertionError("invalid AppID input was accepted: " + repr(invalid))
for invalid in ("", "x" * 101):
    try:
        proxy.search(invalid)
    except ValueError:
        pass
    else:
        raise AssertionError("invalid search term was accepted")

# Exercise the actual loopback HTTP handler without contacting Steam or AW Next.
class DummyBridge:
    def status(self):
        return {"ok": True}

server = ThreadingHTTPServer(("127.0.0.1", 0), OrbitHttpHandler)
server.bridge = DummyBridge()
server.steam_proxy = proxy
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
base = f"http://127.0.0.1:{server.server_address[1]}"
try:
    with urlopen(base + "/steam/featured?cc=it&l=english", timeout=2) as response:
        data = json.loads(response.read().decode("utf-8"))
        assert data["top_sellers"]["items"][0]["id"] == 620
    with urlopen(base + "/steam/diagnostics", timeout=2) as response:
        data = json.loads(response.read().decode("utf-8"))
        assert data["ok"] is True and "upstream" in data and "cache" in data
        assert data["logging"]["enabled"] is True and data["logging"]["path"] == str(log_test_path)
    client_log_body = json.dumps({"event": "recommendation_batch_test", "level": "INFO",
        "details": {"page": "discover", "generation": 3, "candidateCount": 24,
                    "resultCount": 12, "api_key": "DO_NOT_LOG_THIS_EITHER"}}).encode("utf-8")
    with urlopen(Request(base + "/client-log", data=client_log_body,
                         headers={"Content-Type": "application/json"}, method="POST"), timeout=2) as response:
        assert response.status == 202
        assert json.loads(response.read().decode("utf-8"))["ok"] is True
    updated_log = log_test_path.read_text(encoding="utf-8")
    assert "qml.recommendation_batch_test" in updated_log and '"page":"discover"' in updated_log
    assert "DO_NOT_LOG_THIS_EITHER" not in updated_log
    # Rejected QML client-log requests are now diagnosable without persisting
    # their raw body. The real theme log showed two unexplained HTTP 400s.
    try:
        urlopen(Request(base + "/client-log", data=b"{invalid-json",
                        headers={"Content-Type": "application/json"}, method="POST"), timeout=2)
    except HTTPError as exc:
        assert exc.code == 400
        exc.read()
    else:
        raise AssertionError("malformed client log JSON was accepted")
    updated_log = log_test_path.read_text(encoding="utf-8")
    assert '"event":"client_log_rejected"' in updated_log and '"reason":"invalid_json"' in updated_log
    assert "invalid-json" not in updated_log
    with urlopen(base + "/steam/search?term=action&cc=it&l=english", timeout=2) as response:
        data = json.loads(response.read().decode("utf-8"))
        assert data["items"][0]["id"] == 440
    with urlopen(base + "/steam/appdetails?appids=620,440&cc=it&l=english", timeout=2) as response:
        data = json.loads(response.read().decode("utf-8"))
        assert data["620"]["data"]["name"] == "Portal 2"
        assert data["440"]["data"]["name"] == "Team Fortress 2"
    server.steam_proxy = asset_proxy
    with urlopen(base + "/steam/assets?appids=777,778&cc=it&l=english", timeout=2) as response:
        data = json.loads(response.read().decode("utf-8"))
        assert data["items"]["777"]["portraitImage"].endswith("abc123/library_600x900_2x.jpg?t=12345")
    server.steam_proxy = proxy
    class RateLimitedProxy:
        def search(self, *_args, **_kwargs):
            raise SteamUpstreamError("Steam Store replied HTTP 429", 429, 30)
    server.steam_proxy = RateLimitedProxy()
    try:
        urlopen(base + "/steam/search?term=limited", timeout=2)
    except HTTPError as error:
        payload = json.loads(error.read().decode("utf-8"))
        assert error.code == 429 and payload["status"] == 429 and payload["retryAfter"] == 30
    else:
        raise AssertionError("local Steam proxy did not preserve upstream HTTP 429")
    server.steam_proxy = proxy
    assert OrbitHttpHandler._is_client_disconnect(BrokenPipeError(32, "broken pipe"))
    assert OrbitHttpHandler._is_client_disconnect(ConnectionResetError(104, "connection reset"))
    assert not OrbitHttpHandler._is_client_disconnect(OSError(5, "I/O error"))

    try:
        urlopen(base + "/steam/appdetails?appids=not-an-id", timeout=2)
    except HTTPError as error:
        assert error.code == 400
    else:
        raise AssertionError("invalid HTTP AppID should return 400")

    # Qt Multimedia probes media with HEAD and then streams byte ranges. Both
    # methods must be supported by the loopback file endpoint.
    server.steam_proxy = trailer_proxy
    trailer_url = base + "/steam/trailer-file?appid=620"
    head_request = Request(trailer_url, method="HEAD")
    with urlopen(head_request, timeout=2) as response:
        assert response.status == 200
        assert response.headers.get("Accept-Ranges") == "bytes"
        assert int(response.headers.get("Content-Length", "0")) == Path(trailer["path"]).stat().st_size
    range_request = Request(trailer_url, headers={"Range": "bytes=4-11"})
    with urlopen(range_request, timeout=2) as response:
        payload = response.read()
        assert response.status == 206
        assert response.headers.get("Content-Range", "").startswith("bytes 4-11/")
        assert payload == Path(trailer["path"]).read_bytes()[4:12]
    server.steam_proxy = webm_proxy
    with urlopen(Request(base + "/steam/trailer-file?appid=621", method="HEAD"), timeout=2) as response:
        assert response.headers.get("Content-Type") == "video/webm"
finally:
    server.shutdown()
    server.server_close()
    thread.join(timeout=2)
    trailer_cache_tmp.cleanup()
    webm_cache_tmp.cleanup()
    hls_cache_tmp.cleanup()
    dash_cache_tmp.cleanup()
    api_test_cache.cleanup()
    for _handler in list(bridge_module.ORBIT_LOGGER.handlers):
        try:
            _handler.flush()
            _handler.close()
        except Exception:
            pass
        bridge_module.ORBIT_LOGGER.removeHandler(_handler)
    log_test_dir.cleanup()

print("Steam Store proxy tests: PASS (appdetails, hash-based artwork lookup/cache, disconnect handling, MP4/WebM/HLS/DASH validation, trailer cache, HEAD/Range streaming, loopback HTTP wiring)")
