"""The Actions-side release tool (tools/desktop_release_ci.py) with fakes for every outside system.

No network, R2, GitHub, compiler or Godot: HTTPS is a dictionary, Godot,
the native build and the shipped binaries are fake runs, the commit is a
throwaway Git repository and the release key is a throwaway RSA key.
"""
import hashlib
import inspect
import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import threading
import time
import zipfile

import pytest

GODOT = Path(__file__).resolve().parents[1]
TOOLS = GODOT / "tools"
sys.path.insert(0, str(TOOLS))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import desktop_r2 as r2  # noqa: E402
import desktop_release_ci as ci  # noqa: E402
import helper_template as ht  # noqa: E402
import pck_split  # noqa: E402
import release_manifest as rm  # noqa: E402
import upload_desktop_assets as up  # noqa: E402
import test_release_manifest as fx  # noqa: E402
from test_helper_template import pin_templates  # noqa: E402

key = fx.key
other_key = fx.other_key
SEQUENCE = fx.SEQUENCE


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# --- A commit with an R2-aware reader ---------------------------------------------------

def git(cwd, *args) -> str:
    return fx.git(cwd, *args)


def native_inputs() -> dict:
    import client_runtime_package
    files = {"godot-client/native/client_runtime/Cargo.toml": b"[package]\nname = \"client_runtime\"\n",
             "godot-client/native/client_runtime/src/lib.rs": b"// runtime\n",
             "godot-client/native/client_runtime/CMakeLists.txt": b"project(client_runtime)\n"}
    for relative in client_runtime_package.EXTERNAL_SOURCE_INPUTS:
        files[relative.as_posix()] = b"// " + relative.name.encode() + b"\n"
    return files


def helper_sources(*, reader: bool) -> dict:
    """This checkout's helper inputs, with (reader) or without the R2 reader's
    declarations (W1a: DESKTOP_ASSETS and the 2000 package limit)."""
    files = {}
    for name in ("release.gd", "launcher.gd", "launch_options.gd", "package_updates.gd", "package_download.gd",
                 "update_transport.gd", "bootstrap.gd", "uninstall.gd", "startup_update.gd", "linux_launchers.json"):
        data = (GODOT / "src/updates" / name).read_bytes()
        if name == "release.gd":
            text = data.decode("utf-8")
            if not reader:
                text = text.replace(fx.R2_LINE, "")
            for line in (fx.SCHEMA3_LINE, fx.R2_LINE) if reader else ():
                if line not in text:
                    text += "\n" + line
            data = text.encode("utf-8")
        if name == "package_updates.gd":
            old, new = (b"> 850", b"> 2000") if reader else (b"> 2000", b"> 850")
            data = data.replace(b"release.packages.size() " + old, b"release.packages.size() " + new)
        files[f"godot-client/src/updates/{name}"] = data
    for name in ("rabbitlands-icon.png", "rabbitlands-icon.ico", "rabbitlands-mark-64.png"):
        files[f"godot-client/assets/branding/{name}"] = (GODOT / "assets/branding" / name).read_bytes()
    for name in ("verify_client_release.gd", "install_client_payload.gd"):
        files[f"godot-client/tools/{name}"] = (TOOLS / name).read_bytes()
    return files


@pytest.fixture(scope="module")
def repo(tmp_path_factory, key):
    path = tmp_path_factory.mktemp("repo")
    git(path, "init", "-q", "-b", "develop")
    old = fx.commit_tree(path, {rm.PUBLIC_KEY: key.public, **helper_sources(reader=False), **native_inputs(),
                                "godot-client/assets/audio/CREDITS.txt": b"Audio credits\n",
                                "godot-client/project.godot": b'[application]\nconfig/name="Rabbit Lands"\n'},
                         "reader without R2 rows")
    reader = fx.commit_tree(path, helper_sources(reader=True), "R2-aware reader")
    commit = fx.commit_tree(path, {"godot-client/data/notes.txt": b"release\n"}, "release")
    return type("Repo", (), {"path": path, "old": old, "reader": reader, "commit": commit})


def identity_of(repo, platform, key, tmp_path, commit=None):
    return ci.release_identity(repo.path, commit or repo.commit, platform, key.public, tmp_path / "id")


def test_release_identity_uses_the_committed_map_record_even_with_a_sparse_checkout(tmp_path, key):
    import map_release

    repo = tmp_path / "repo"
    repo.mkdir()
    git(repo, "init", "-q", "-b", "develop")
    record = f"{map_release.V2}/{map_release.RECORD}"

    def version(value):
        return json.dumps({"server": {"stages": {"m4": {"manifestBlockSha256": value}}}}).encode()

    previous = fx.commit_tree(repo, {record: version("a" * 64)}, "pre-pairing client")
    commit = fx.commit_tree(repo, {"godot-client/tools/map_release.py": b"# paired release\n",
                                  record: version("b" * 64)}, "paired client")
    invalid = fx.commit_tree(repo, {record: version("truncated")}, "bad publication")
    (repo / record).unlink()
    for platform in ("windows", "linux"):
        identity = ci.release_identity(repo, commit, platform, key.public, tmp_path / "identity")
        assert identity["map_publication_sha256"] == "b" * 64
        assert identity["commit"] == commit
    assert "map_publication_sha256" not in ci.release_identity(repo, previous, "windows", key.public, tmp_path)
    with pytest.raises(ci.CiError, match="Invalid map publication digest"):
        ci.release_identity(repo, invalid, "linux", key.public, tmp_path)
    git(repo, "add", "-u")
    git(repo, "commit", "-qm", "missing publication")
    with pytest.raises(ci.CiError, match="no map publication record"):
        ci.release_identity(repo, git(repo, "rev-parse", "HEAD"), "windows", key.public, tmp_path)


# --- A Godot PCK and a local stage --------------------------------------------------------------

def make_pck(entries: dict, *, fmt=3, flags=2, magic=b"GDPC") -> bytes:
    base, data, offsets = 112, b"", {}
    for name, content in entries.items():
        offsets[name] = len(data)
        data += content + b"\0" * (-len(content) % 16)
    directory = struct.pack("<I", len(entries))
    for name, content in entries.items():
        raw = ("res://" + name).encode()
        raw += b"\0" * (-len(raw) % 4)
        directory += struct.pack("<I", len(raw)) + raw + struct.pack("<QQ16sI", offsets[name], len(content),
                                                                     hashlib.md5(content).digest(), 0)
    header = struct.pack("<4sIIIIIQQ", magic, fmt, 4, 7, 2, flags, base, base + len(data)) + b"\0" * 64
    return header + b"\0" * (base - len(header)) + data + directory


def core_pck(identity: dict, extensions=None, **extra) -> bytes:
    entries = {"project.binary": b"ECFG", "data/client_release.json": json.dumps(identity).encode(),
               "src/app/main.tscn": b"[gd_scene]\n", **extra}
    if extensions is not None:
        entries[".godot/extension_list.cfg"] = "".join(line + "\n" for line in extensions).encode()
    return make_pck(entries)


TEXTURE = ".godot/imported/ground.png-0123456789abcdef.ctex"
SOUND = ".godot/imported/howl.ogg-0123456789abcdef.oggvorbisstr"


def split_layout(identity: dict, packs: dict, *, rows=None, core_extra=None) -> tuple[bytes, dict]:
    """A split PCK (pck_split): the core pack declaring app/packs/<name>.pck, and those packs."""
    files, declared = {}, []
    for name, entries in sorted(packs.items()):
        data = make_pck(entries)
        files[f"app/packs/{name}.pck"] = data
        declared.append({"file": f"packs/{name}.pck", "bytes": len(data), "entries": len(entries),
                         "sha256": sha(data), "feature": ""})
    if rows:
        declared = rows(declared)
    core = core_pck(identity, **{pck_split.MANIFEST: pck_split.manifest_bytes(declared)}, **(core_extra or {}))
    return core, files


def texture_pack() -> str:
    return pck_split.classify(TEXTURE)[0]


def make_stage(root: Path, platform: str, identity: dict, *, pck: bytes | None = None, descriptor=None,
               extra=None) -> Path:
    content = {**fx.CONTENT, "app/RabbitLands.pck": pck if pck is not None else core_pck(identity),
               **(extra or {})}
    stage = fx.make_stage(root, platform, None, commit=identity["commit"], content=content)
    meta = json.dumps(descriptor if descriptor is not None else identity).encode()
    (stage / "app/client-release.json").write_bytes(meta)
    (stage / "app/data/client_release.json").write_bytes(meta)
    return stage


def make_set(stage: Path, platform: str, identity: dict, pem: bytes, work: Path, *, source="r2",
             mutate=None, builder=None) -> tuple[dict, dict]:
    """desktop_content's set for `stage` plus the part bytes, by URL."""
    packages = fx.content_packages(stage, work, source)
    parts = {}
    for path in (work / "view").glob("RabbitLands-pkg-*.zip.part"):
        digest = path.name.removeprefix("RabbitLands-pkg-").removesuffix(".zip.part")
        parts[r2.derived_part_url(digest, source)] = path.read_bytes()
    content_set = {
        "kind": r2.SET_KIND, "set_schema": r2.SET_SCHEMA, "source": source, "repository": r2.REPOSITORY,
        "commit": identity["commit"], "platform": platform, "version": stage.name,
        "public_key_sha256": r2.public_key_sha256(pem), "asset_base": r2.DESKTOP_ASSETS,
        "ci_paths": [*r2.CI_PATHS, *r2.CI_PREFIXES], "packages": packages, "optional_packages": [],
        "builder": builder or {"mode": "release", "tools_commit": identity["commit"], "tools_dirty": False,
                               "release_build": True, "local_engine_sha256": "0" * 64,
                               "local_native_library_sha256": "1" * 64, "package_format": "deflate1"},
        "qualification": {"smoke": ["legacy", "human-testing"], "split_pck": False}}
    if mutate:
        mutate(content_set, parts)
    return content_set, parts


class FakeHttp:
    """Anonymous HTTPS as a dictionary; records every call in order."""

    def __init__(self, objects=None):
        self.objects = dict(objects or {})
        self.calls = []

    def request(self, method, url, *, limit, headers=None, keep_body=True):
        self.calls.append((method, url))
        body = self.objects.get(url)
        if body is None:
            return up.HttpResponse(404, {})
        if method == "HEAD":
            return up.HttpResponse(200, {"content-length": str(len(body))})
        if len(body) > limit:
            raise up.UploadError("http-too-large", url)
        return up.HttpResponse(200, {}, body, sha(body), len(body))

    def download(self, url, path, *, limit):
        self.calls.append(("GET", url))
        body = self.objects.get(url)
        if body is None:
            return 404, 0, ""
        Path(path).write_bytes(body[:limit])
        return 200, min(len(body), limit), sha(body[:limit])

    def gets(self):
        return [url for method, url in self.calls if method == "GET"]


def publish_set(http: FakeHttp, content_set: dict, parts: dict, platform="windows") -> str:
    data = r2.canonical_bytes(content_set)
    http.objects[r2.set_url(platform, sha(data))] = data
    http.objects.update(parts)
    return sha(data)


@pytest.fixture
def scene(tmp_path, repo, key):
    """A valid r2 content set of `repo.commit` on a fake custom domain."""
    identity = identity_of(repo, "windows", key, tmp_path)
    stage = make_stage(tmp_path / "local", "windows", identity)
    content_set, parts = make_set(stage, "windows", identity, key.public, tmp_path / "pack")
    http = FakeHttp()
    digest = publish_set(http, content_set, parts)
    return type("Scene", (), {"identity": identity, "stage": stage, "set": content_set, "parts": parts,
                              "http": http, "sha256": digest})


def run_verify(scene, repo, tmp_path, **changes):
    options = dict(platform="windows", set_sha256=scene.sha256, commit=repo.commit, repo=repo.path,
                   http=scene.http, work=tmp_path / "work", out=tmp_path / "content-windows", published=None)
    options.update(changes)
    return ci.verify_content(**options)


# --- verify-content -------------------------------------------------------------------------

def test_verify_content_accepts_a_valid_set_and_writes_the_artifact(scene, repo, tmp_path):
    record = run_verify(scene, repo, tmp_path)
    out = tmp_path / "content-windows"
    assert (out / "set.json").read_bytes() == r2.canonical_bytes(scene.set)
    assert record["set_sha256"] == scene.sha256 and record["reader"] == {"schema": 3, "reader_cap": 2000}
    assert len(record["verified_packages"]) == len(scene.set["packages"])
    assert record["core_pck"]["extensions"] == []
    summary = (out / "summary.md").read_text(encoding="ascii")
    assert scene.sha256 in summary and "core `client` package changed: yes" in summary
    assert json.loads((out / "verified.json").read_text())["kind"] == ci.CONTENT_KIND
    assert not list((tmp_path / "work/parts").iterdir())  # downloaded parts are released after checking


def test_head_comes_before_every_get(scene, repo, tmp_path):
    run_verify(scene, repo, tmp_path)
    seen = set()
    for method, url in scene.http.calls:
        if method == "HEAD":
            seen.add(url)
        else:
            assert url in seen, url
    assert len([1 for method, _ in scene.http.calls if method == "HEAD"]) == len(scene.parts) + 1


def test_parallel_downloads_are_bounded_and_never_repeat_a_part(scene, repo, tmp_path, monkeypatch):
    active = high_water = calls = 0
    lock = threading.Lock()
    barrier = threading.Barrier(ci.WORKERS, timeout=10)
    original = scene.http.download
    assert len(scene.parts) > ci.WORKERS

    def download(*args, **kwargs):
        nonlocal active, high_water, calls
        with lock:
            active += 1
            calls += 1
            high_water = max(active, high_water)
            wait = calls <= ci.WORKERS
        if wait:
            barrier.wait()
        try:
            return original(*args, **kwargs)
        finally:
            with lock:
                active -= 1

    monkeypatch.setattr(scene.http, "download", download)
    record = run_verify(scene, repo, tmp_path)
    assert high_water == ci.WORKERS and record["downloaded_parts"] == len(scene.parts)
    assert sorted(url for url in scene.http.gets() if url in scene.parts) == sorted(scene.parts)


def test_content_checks_every_part_on_independent_reused_connections(monkeypatch):
    from contextlib import nullcontext
    from types import SimpleNamespace
    client = ci.Fetcher(timeout=11)
    monkeypatch.setattr(ci.urllib.request, "getproxies", lambda: {})
    monkeypatch.setattr(client, "request", lambda *a, **k: pytest.fail("unexpected fallback"))
    parts = {}
    for i in range(40):
        digest = sha(str(i).encode())
        parts[digest] = {"url": r2.part_url(digest), "size": 50 + i, "sha256": digest}
    expected = {"/" + r2.part_key(key): row["size"] for key, row in parts.items()}
    connections, checked = [], []
    barrier = threading.Barrier(ci.WORKERS, timeout=10)

    class Connection:
        def __init__(self, origin, timeout):
            assert origin == ci.urllib.parse.urlsplit(r2.PUBLIC_ORIGIN).hostname and timeout == 11
            self.owner = threading.get_ident()
            self.closed = False
            connections.append(self)
            barrier.wait()

        def request(self, method, path, headers):
            assert not self.closed and self.owner == threading.get_ident()
            assert method == "HEAD" and headers == {"User-Agent": up.USER_AGENT}
            checked.append(path)
            self.path = path

        def getresponse(self):
            def header(name):
                assert name == "Content-Length"
                return str(expected[self.path])
            return nullcontext(SimpleNamespace(read=lambda: b"", status=200, getheader=header))

        def close(self):
            self.closed = True

    monkeypatch.setattr(ci.http.client, "HTTPSConnection", Connection)
    assert ci._part_heads(client, parts) == dict.fromkeys(parts, True)
    assert sorted(checked) == sorted(expected)
    assert len(connections) == ci.WORKERS and all(conn.closed for conn in connections)


@pytest.mark.parametrize("case", ["proxy", "redirect", "interrupted", "missing", "wrong-size", "disallowed"])
def test_content_connections_preserve_transport_and_integrity_rules(monkeypatch, case):
    from contextlib import nullcontext
    from types import SimpleNamespace
    client = ci.Fetcher()
    digest = "a" * 64
    url = r2.part_url(digest)
    part = {"url": url, "size": 5, "sha256": digest}
    if case == "disallowed":
        part["url"] = r2.github_pool_url(digest)
    attempts, closed, delays, fallback = [], [], [], []

    class Connection:
        def __init__(self, *a, **kw):
            assert case not in ("proxy", "disallowed")

        def request(self, method, path, headers):
            attempts.append(path)
            if case == "interrupted" and len(attempts) == 1:
                raise ci.http.client.RemoteDisconnected()

        def getresponse(self):
            status = {"missing": 404, "redirect": 302}.get(case, 200)
            value = "6" if case == "wrong-size" else "5"
            return nullcontext(SimpleNamespace(read=lambda: b"", status=status, getheader=lambda name: value))

        def close(self):
            closed.append(True)

    def guarded(method, target, *, limit):
        assert (method, target, limit) == ("HEAD", url, 0)
        fallback.append(target)
        return up.HttpResponse(200, {"content-length": "5"})

    monkeypatch.setattr(client, "request", guarded)
    monkeypatch.setattr(ci.urllib.request, "getproxies", lambda: {"https": "configured"} if case == "proxy" else {})
    monkeypatch.setattr(ci.http.client, "HTTPSConnection", Connection)
    monkeypatch.setattr(ci.time, "sleep", delays.append)
    if case == "disallowed":
        with pytest.raises(ci.CiError, match="part-url"):
            ci._part_heads(client, {digest: part})
        assert not attempts and not fallback
        return
    assert ci._part_heads(client, {digest: part}) == {digest: case not in ("missing", "wrong-size")}
    assert fallback == ([url] if case in ("proxy", "redirect") else [])
    assert len(attempts) == {"proxy": 0, "interrupted": 2}.get(case, 1)
    assert delays == ([2] if case == "interrupted" else [])
    assert bool(closed) == (case != "proxy")


def test_content_reads_retry_transient_failures_only(monkeypatch):
    delays = []
    monkeypatch.setattr(ci.time, "sleep", delays.append)
    reads = iter([up.HttpResponse(503, {}), up.HttpResponse(429, {}), up.HttpResponse(200, {})])
    assert ci._read_content(lambda: next(reads)).status == 200
    assert delays == [2, 8]
    delays.clear()
    assert ci._read_content(lambda: (404, 0, ""))[0] == 404 and not delays
    assert ci._read_content(lambda: (503, 0, ""))[0] == 503 and delays == [2, 8]
    delays.clear()

    def unavailable():
        if not delays:
            raise up.UploadError("http-error", "timeout")
        raise ci.CiError("http-too-large")

    with pytest.raises(ci.CiError, match="http-too-large"):
        ci._read_content(unavailable)
    assert delays == [2]
    delays.clear()

    def interrupted():
        raise ci.http.client.IncompleteRead(b"partial")

    with pytest.raises(ci.CiError, match="http-error"):
        ci._read_content(interrupted)
    assert delays == [2, 8]


def test_only_packages_the_published_release_lacks_are_downloaded(scene, repo, tmp_path):
    known = [package for package in scene.set["packages"] if package["id"] not in r2.REQUIRED_PACKAGES][:3]
    assert known
    # an R2-era published release names the same R2 part URLs: those parts were fetched by its content job
    published = {"commit": fx.PARENT, "version": "RabbitLands-Windows-20261101-fedcba987", "packages": known}
    record = run_verify(scene, repo, tmp_path, published=published)
    known_urls = {part["url"] for package in known for part in package["parts"]}
    assert not known_urls & set(scene.http.gets())
    assert set(scene.http.gets()) - known_urls  # the new packages are fetched
    heads = {url for method, url in scene.http.calls if method == "HEAD"}
    assert known_urls <= heads  # still present on R2
    assert len(record["verified_packages"]) == len(scene.set["packages"]) - len(known)
    assert record["diff"]["unchanged"] == len(known) and record["diff"]["previous_commit"] == fx.PARENT
    # a GitHub-hosted published release (the first R2 release follows one) names no R2 URL: fetch everything
    hosted = {"packages": [dict(package, parts=[dict(part, url=r2.github_pool_url(part["sha256"]))
                                                for part in package["parts"]]) for package in known]}
    scene.http.calls.clear()
    first = run_verify(scene, repo, tmp_path / "first", published=hosted)
    assert known_urls <= set(scene.http.gets()) and len(first["verified_packages"]) == len(scene.set["packages"])
    assert first["diff"]["unchanged"] == len(known)  # the same bytes: players download nothing again
    # same URLs but other file rows (a set claiming new rows for old bytes) is not "known"
    relabelled = json.loads(json.dumps(known))
    relabelled[0]["files"][0]["sha256"] = "0" * 64
    scene.http.calls.clear()
    run_verify(scene, repo, tmp_path / "relabelled", published={"packages": relabelled})
    assert {part["url"] for part in known[0]["parts"]} <= set(scene.http.gets())
    # the descriptor and the core pack are always checked, known or not
    required = [package for package in scene.set["packages"] if package["id"] in r2.REQUIRED_PACKAGES]
    again = run_verify(scene, repo, tmp_path / "again", published={"packages": required})
    assert {item["id"] for item in again["verified_packages"]} >= set(r2.REQUIRED_PACKAGES)


def _refused(code, scene_or_http, repo, tmp_path, **changes):
    with pytest.raises(r2.DesktopR2Error) as error:
        run_verify(scene_or_http, repo, tmp_path, **changes)
    assert error.value.code == code, error.value
    return error.value


def test_wrong_commit_is_refused(scene, repo, tmp_path):
    _refused("commit", scene, repo, tmp_path, commit=repo.reader)


def test_a_commit_without_the_r2_reader_is_refused(scene, repo, tmp_path):
    _refused("reader-lacks-r2", scene, repo, tmp_path, commit=repo.old)


def test_wrong_platform_is_refused(scene, repo, tmp_path):
    data = r2.canonical_bytes(scene.set)
    scene.http.objects[r2.set_url("linux", scene.sha256)] = data  # a Windows set at the Linux key
    _refused("platform", scene, repo, tmp_path, platform="linux")


def test_wrong_key_is_refused(repo, key, other_key, tmp_path):
    identity = identity_of(repo, "windows", key, tmp_path)
    stage = make_stage(tmp_path / "local", "windows", identity)
    content_set, parts = make_set(stage, "windows", identity, other_key.public, tmp_path / "pack")
    http = FakeHttp()
    digest = publish_set(http, content_set, parts)
    with pytest.raises(r2.SetError) as error:
        ci.verify_content(platform="windows", set_sha256=digest, commit=repo.commit, repo=repo.path, http=http,
                          work=tmp_path / "w", out=tmp_path / "o", published=None)
    assert error.value.code == "public-key"


def _scene_with(repo, key, tmp_path, *, platform="windows", descriptor=None, pck=None, extra=None, mutate=None,
                builder=None):
    identity = identity_of(repo, platform, key, tmp_path)
    stage = make_stage(tmp_path / "local", platform, identity, descriptor=descriptor,
                       pck=pck(identity) if callable(pck) else pck, extra=extra)
    content_set, parts = make_set(stage, platform, identity, key.public, tmp_path / "pack", mutate=mutate,
                                  builder=builder)
    http = FakeHttp()
    digest = publish_set(http, content_set, parts, platform)
    return type("Scene", (), {"identity": identity, "http": http, "sha256": digest, "set": content_set})


def test_a_descriptor_that_is_not_the_commits_identity_is_refused(repo, key, tmp_path):
    identity = identity_of(repo, "windows", key, tmp_path)
    for index, descriptor in enumerate((dict(identity, release_build=False), dict(identity, ancestors=[repo.commit]),
                                        dict(identity, distribution="standalone"))):
        scene = _scene_with(repo, key, tmp_path / str(index), descriptor=descriptor)
        _refused("descriptor", scene, repo, tmp_path / str(index))


def test_a_core_pack_with_another_identity_is_refused(repo, key, tmp_path):
    scene = _scene_with(repo, key, tmp_path, pck=lambda identity: core_pck(dict(identity, commit=fx.PARENT)))
    _refused("pck-identity", scene, repo, tmp_path)
    missing = _scene_with(repo, key, tmp_path / "m", pck=make_pck({"project.binary": b"ECFG"}))
    _refused("pck-identity", missing, repo, tmp_path / "m")


def test_extension_list_may_name_only_the_ci_runtime(repo, key, tmp_path):
    good = _scene_with(repo, key, tmp_path / "good", pck=lambda identity: core_pck(identity, [ci.RUNTIME_DESCRIPTOR]))
    assert run_verify(good, repo, tmp_path / "good")["core_pck"]["extensions"] == [ci.RUNTIME_DESCRIPTOR]
    evil = _scene_with(repo, key, tmp_path / "evil", pck=lambda identity: core_pck(
        identity, [ci.RUNTIME_DESCRIPTOR, "res://addons/evil/evil.gdextension"]))
    _refused("pck-extension-list", evil, repo, tmp_path / "evil")


@pytest.mark.parametrize("url_for", [
    lambda part: r2.github_pool_url(part["sha256"]),
    lambda part: f"{r2.PUBLIC_ORIGIN}browser/assets/{part['sha256']}.bin",
    lambda part: r2.part_url(part["sha256"]).replace(".bin", ".zip.part"),
    lambda part: r2.part_url("0" * 64),
])
def test_a_non_derived_part_url_is_refused(repo, key, tmp_path, url_for):
    def mutate(content_set, parts):
        part = content_set["packages"][0]["parts"][0]
        part["url"] = url_for(part)
    scene = _scene_with(repo, key, tmp_path, mutate=mutate)
    _refused("part-url", scene, repo, tmp_path)


def _add_row(path, *, package_index=0):
    def mutate(content_set, parts):
        package = content_set["packages"][package_index]
        package["files"].append({"path": path, "size": 0, "sha256": "e" * 64})
        package["file_count"] += 1
    return mutate


@pytest.mark.parametrize("path, code", [
    ("app/RabbitLands.exe", "ci-path"),
    ("app/bin/Client_Runtime/client_runtime.dll", "ci-path"),
    ("APP/RabbitLands.EXE", "path-unsafe"),
    ("app/assets/ui/BIG BANNER.PNG", "path-duplicate"),
    ("app/tools/helper.dll", "native-extension"),
])
def test_ci_paths_and_case_collisions_are_refused(repo, key, tmp_path, path, code):
    scene = _scene_with(repo, key, tmp_path, mutate=_add_row(path))
    _refused(code, scene, repo, tmp_path)


@pytest.mark.parametrize("data, kind", [(fx.pe_bytes(b"tool"), "pe"), (fx.elf_bytes(b"tool"), "elf"),
                                        (bytes.fromhex("cffaedfe") + b"\0" * 28, "macho")])
def test_native_magic_in_a_new_package_is_refused(repo, key, tmp_path, data, kind):
    scene = _scene_with(repo, key, tmp_path, extra={"app/assets/ui/innocent.dat": data})
    error = _refused("native-magic", scene, repo, tmp_path)
    assert kind in str(error) and "innocent.dat" in str(error)


def _split_scene(repo, key, tmp_path, packs, **options):
    identity = identity_of(repo, "windows", key, tmp_path)
    core, files = split_layout(identity, packs, **options)
    return _scene_with(repo, key, tmp_path, pck=core, extra=files)


SPLIT_PACKS = {"audio": {SOUND: b"OggS" + b"s" * 300}, "video": {"assets/video/login.ogv": b"OggS" + b"v" * 200}}


def test_verify_content_reads_the_split_layout_and_each_new_content_pack(repo, key, tmp_path, monkeypatch):
    scene = _split_scene(repo, key, tmp_path, {texture_pack(): {TEXTURE: b"GST2" + b"t" * 400}, **SPLIT_PACKS})
    read = []
    real = pck_split.read_pack
    monkeypatch.setattr(pck_split, "read_pack", lambda path: read.append(Path(path).name) or real(path))
    record = run_verify(scene, repo, tmp_path)
    packs = sorted(f"packs/{name}.pck" for name in (texture_pack(), "audio", "video"))
    assert record["core_pck"]["layout"]["split"] is True and record["core_pck"]["layout"]["packs"] == 3
    assert sorted(record["core_pck"]["content_packs_checked"]) == packs
    assert sorted(read) == sorted(["RabbitLands.pck", *(path.split("/")[1] for path in packs)])
    assert not list((tmp_path / "work/extracted/packs").iterdir())  # each pack is released once read
    summary = (tmp_path / "content-windows" / "summary.md").read_text(encoding="ascii")
    assert "PCK: split, 3 content packs" in summary and "3 new or changed packs read entry by entry" in summary
    # a pack the published release holds is not downloaded; its row is still held to the core's declaration
    known = [package for package in scene.set["packages"] if package["id"] == "pck-audio"]
    again = run_verify(scene, repo, tmp_path / "again", published={"packages": known})
    assert "packs/audio.pck" not in again["core_pck"]["content_packs_checked"]
    assert again["core_pck"]["layout"]["packs"] == 3


def test_a_single_pack_release_has_no_content_packs(scene, repo, tmp_path):
    record = run_verify(scene, repo, tmp_path)
    assert record["core_pck"]["layout"] == {"split": False, "packs": 0, "bytes": 0, "features": []}
    assert "PCK: a single pack" in (tmp_path / "content-windows" / "summary.md").read_text(encoding="ascii")


def _declared(**change):
    def edit(rows):
        return [dict(row, **change) if row["file"] == "packs/audio.pck" else row for row in rows]
    return edit


@pytest.mark.parametrize("label, packs, options, code, needle", [
    ("script", {"audio": {SOUND: b"s", "src/app/evil.gd": b"extends Node\n"}}, {}, "pck-content-pack",
     "src/app/evil.gd"),
    ("extension-list", {"audio": {SOUND: b"s", ".godot/extension_list.cfg": b"res://evil.gdextension\n"}}, {},
     "pck-content-pack", "extension_list.cfg"),
    ("override", {"audio": {SOUND: b"s"}}, {"core_extra": {SOUND: b"boot"}}, "pck-content-pack",
     "the core pack holds too"),
    ("other-pack", {"audio": {TEXTURE: b"t"}}, {}, "pck-content-pack", TEXTURE),
    ("entries", {"audio": {SOUND: b"s"}}, {"rows": _declared(entries=9)}, "pck-content-pack", "declares 9"),
    ("bytes", {"audio": {SOUND: b"s"}}, {"rows": _declared(bytes=1)}, "pck-layout", "size and SHA-256"),
    ("undeclared", {"audio": {SOUND: b"s"}}, {"rows": lambda rows: []}, "pck-layout", "does not declare"),
    ("unshipped", {"audio": {SOUND: b"s"}}, {"rows": lambda rows: [*rows, dict(rows[0], file="packs/gone.pck")]},
     "pck-layout", "not shipped"),
])
def test_a_split_layout_ci_must_not_sign_is_refused(repo, key, tmp_path, label, packs, options, code, needle):
    with pytest.raises(r2.DesktopR2Error) as error:
        run_verify(_split_scene(repo, key, tmp_path, packs, **options), repo, tmp_path)
    assert error.value.code == code and needle in str(error.value), (label, error.value)
    assert not (tmp_path / "content-windows" / "set.json").exists()


def test_a_reader_with_the_r2_base_but_the_850_limit_is_refused(scene, repo, tmp_path, monkeypatch):
    monkeypatch.setattr(rm, "commit_capabilities", lambda path, commit: rm.ReaderCapabilities(
        schema3=True, r2_rows=True, package_limit=850))
    error = _refused("reader-lacks-r2", scene, repo, tmp_path)
    assert "2000" in str(error)


def test_a_dev_mode_set_is_refused(repo, key, tmp_path):
    scene = _scene_with(repo, key, tmp_path, builder={"mode": "dev", "tools_dirty": True, "release_build": True})
    _refused("builder", scene, repo, tmp_path)


def test_fetch_verified_never_gets_before_a_matching_head(tmp_path):
    url, body = r2.part_url("a" * 64), b"part bytes"
    for objects, served_length in (({}, None), ({url: body}, len(body) + 1)):
        http = FakeHttp(objects)
        if served_length:
            http.request = lambda method, address, **kw: up.HttpResponse(200, {"content-length": str(served_length)})
        with pytest.raises(ci.CiError) as error:
            ci.fetch_verified(http, url, tmp_path / "p.bin", size=len(body), sha256=sha(body))
        assert error.value.code == "part-head" and not [c for c in http.calls if c[0] == "GET"]
    http = FakeHttp({url: body})
    with pytest.raises(ci.CiError) as error:
        ci.fetch_verified(http, url, tmp_path / "p.bin", size=len(body), sha256="0" * 64)
    assert error.value.code == "part-hash" and not (tmp_path / "p.bin").exists()
    assert http.calls == [("HEAD", url), ("GET", url)]
    assert ci.fetch_verified(http, url, tmp_path / "p.bin", size=len(body), sha256=sha(body)).read_bytes() == body


def test_tampered_or_missing_parts_and_sets_are_refused(scene, repo, tmp_path):
    _refused("set-missing", scene, repo, tmp_path, set_sha256="9" * 64)
    url = next(iter(scene.parts))
    scene.http.objects[url] = bytes([scene.parts[url][0] ^ 1]) + scene.parts[url][1:]
    _refused("part-hash", scene, repo, tmp_path / "tampered")
    del scene.http.objects[url]
    _refused("part-missing", scene, repo, tmp_path / "missing")


# --- Package member checks and the PCK reader ------------------------------------------------

def _zip_package(tmp_path, files: dict, *, codec=None, stored_ok=True) -> tuple[dict, Path]:
    import zstandard
    rows, path = [], tmp_path / "package.zip"
    with zipfile.ZipFile(path, "w") as archive:
        for index, (name, data) in enumerate(files.items()):
            row = {"path": name, "size": len(data), "sha256": sha(data)}
            if codec:
                row["codec"] = codec
            rows.append(row)
            for chunk in range((len(data) + ci.CHUNK_BYTES - 1) // ci.CHUNK_BYTES):
                piece = data[chunk * ci.CHUNK_BYTES:(chunk + 1) * ci.CHUNK_BYTES]
                if codec:
                    frame = zstandard.ZstdCompressor(level=3).compress(piece)
                    archive.writestr(f"files/{index:06d}/{chunk:06d}", frame,
                                     compress_type=zipfile.ZIP_STORED if stored_ok else zipfile.ZIP_DEFLATED)
                else:
                    archive.writestr(f"files/{index:06d}/{chunk:06d}", piece, compress_type=zipfile.ZIP_DEFLATED)
        archive.writestr("inventory.json", json.dumps(rows, separators=(",", ":")))
    data = path.read_bytes()
    first, second = tmp_path / "p1", tmp_path / "p2"
    first.write_bytes(data[:100])
    second.write_bytes(data[100:])
    package = {"id": "map-x-00", "sha256": sha(data), "size": len(data), "files": rows}
    return package, [first, second]


def test_verify_package_reads_split_parts_deflate_and_zstd(tmp_path):
    files = {"eloria-assets/maps/x/a.bin": os.urandom(9 * 1024 * 1024), "eloria-assets/maps/x/b.json": b"{}",
             "eloria-assets/maps/x/empty.txt": b""}
    for codec in (None, "zstd"):
        folder = tmp_path / str(codec)
        folder.mkdir()
        package, parts = _zip_package(folder, files, codec=codec)
        target = folder / "a.bin"
        assert ci.verify_package(package, parts, extract={"eloria-assets/maps/x/a.bin": target})["files"] == 3
        assert target.read_bytes() == files["eloria-assets/maps/x/a.bin"]
    folder = tmp_path / "deflated-zstd"
    folder.mkdir()
    package, parts = _zip_package(folder, files, codec="zstd", stored_ok=False)
    with pytest.raises(ci.CiError) as error:
        ci.verify_package(package, parts)
    assert error.value.code == "member-codec"


def test_verify_package_refuses_inventory_and_member_tampering(tmp_path):
    package, parts = _zip_package(tmp_path, {"app/data/a.json": b'{"a": 1}', "app/data/b.json": b'{"b": 2}'})
    for change, code in ((lambda p: p["files"][0].update(sha256="0" * 64), "package-inventory"),
                         (lambda p: p["files"].pop(), "package-members"),
                         (lambda p: p.update(sha256="0" * 64), "package-hash")):
        variant = json.loads(json.dumps(package))
        change(variant)
        with pytest.raises(ci.CiError) as error:
            ci.verify_package(variant, parts)
        assert error.value.code == code


def _one_member_package(tmp_path, data: bytes, member: bytes, *, codec=None, compress_type=zipfile.ZIP_STORED,
                        flag_bits=0) -> tuple[dict, list]:
    """A one-file package whose only chunk entry holds `member` (written as given)."""
    row = {"path": "eloria-assets/maps/x/a.bin", "size": len(data), "sha256": sha(data)}
    if codec:
        row["codec"] = codec
    path = tmp_path / "member.zip"
    with zipfile.ZipFile(path, "w") as archive:
        info = zipfile.ZipInfo("files/000000/000000")
        info.compress_type = compress_type
        archive.writestr(info, member)
        archive.writestr("inventory.json", json.dumps([row], separators=(",", ":")))
    raw = bytearray(path.read_bytes())
    if flag_bits:
        central = raw.find(bytes.fromhex("504b0102"))  # the first central directory record
        raw[central + 8:central + 10] = struct.pack("<H", flag_bits)
        path.write_bytes(bytes(raw))
    return {"id": "map-x-00", "sha256": sha(bytes(raw)), "size": len(raw), "files": [row]}, [path]


def test_verify_package_reads_members_as_the_updater_does(tmp_path):
    """Stored or deflate entries only, no encryption flag, and a zstd chunk is one frame decoded
    into exactly the chunk size (package_updates.gd decode_chunk): never the size a frame header
    claims, and nothing after the frame."""
    import zstandard
    data = b"rabbit lands " * 1000
    frame = zstandard.ZstdCompressor().compress(data)
    cases = {
        "ok": (frame, {}, None),
        "extra-after-frame": (frame + b"junk", {}, "member-size"),
        "second-frame": (frame + zstandard.ZstdCompressor().compress(b"x"), {}, "member-size"),
        "header-claims-more": (zstandard.ZstdCompressor().compress(data + bytes(64 << 20)), {}, "member-size"),
        "unknown-size-longer": (zstandard.ZstdCompressor(write_content_size=False).compress(data + b"!"), {},
                                "member-size"),
        "lzma": (frame, {"compress_type": zipfile.ZIP_LZMA}, "member-format"),
        "encrypted-flag": (frame, {"flag_bits": 1}, "member-format"),
    }
    for name, (member, options, code) in cases.items():
        folder = tmp_path / name
        folder.mkdir()
        package, parts = _one_member_package(folder, data, member, codec="zstd", **options)
        if code is None:
            assert ci.verify_package(package, parts)["files"] == 1, name
            continue
        with pytest.raises(ci.CiError) as error:
            ci.verify_package(package, parts)
        assert error.value.code == code, name
    # a deflate entry that declares another size than its row is refused before it is inflated
    folder = tmp_path / "deflate-size"
    folder.mkdir()
    package, parts = _one_member_package(folder, data, data + b"!", compress_type=zipfile.ZIP_DEFLATED)
    with pytest.raises(ci.CiError) as error:
        ci.verify_package(package, parts)
    assert error.value.code == "member-size"


def test_the_pck_reader_is_pck_split(tmp_path, monkeypatch):
    entries = {"data/client_release.json": b'{"commit": "x"}', "a/b.txt": b"hello"}
    for fmt in (3, 4):
        path = tmp_path / f"v{fmt}.pck"
        path.write_bytes(make_pck(entries, fmt=fmt))
        found = ci.read_pck(path)
        assert isinstance(found, pck_split.Pack) and set(found.entries) == set(entries)
        assert ci.pck_entry(found, "a/b.txt") == b"hello" and ci.pck_entry(found, "missing") is None
    # pck_split's rules: a relative file base only (flags 2), no encryption, formats 3 and 4
    for name, data in (("magic", make_pck(entries, magic=b"XXXX")), ("v2", make_pck(entries, fmt=2)),
                       ("encrypted", make_pck(entries, flags=3)), ("absolute", make_pck(entries, flags=0)),
                       ("short", b"GDPC"), ("trailing", make_pck(entries) + b"x")):
        path = tmp_path / f"{name}.pck"
        path.write_bytes(data)
        with pytest.raises(r2.DesktopR2Error) as error:
            ci.read_pck(path)
        assert error.value.code == "pck" and str(tmp_path) not in str(error.value), name
    calls = []
    real = pck_split.read_pack
    monkeypatch.setattr(pck_split, "read_pack", lambda path: calls.append(Path(path).name) or real(path))
    ci.read_pck(tmp_path / "v4.pck")
    assert calls == ["v4.pck"]
    # one reader: the CI tool parses no PCK header or directory of its own
    source = (TOOLS / "desktop_release_ci.py").read_text(encoding="ascii")
    assert "GDPC" not in source and "import struct" not in source and "_PCK_HEADER" not in source


def test_content_diff_reports_changes_extensions_and_bytes(scene):
    previous = json.loads(json.dumps(scene.set))
    previous["packages"] = [package for package in previous["packages"] if package["id"] != "audio-00"
                            and not package["id"].startswith("audio")]
    for package in previous["packages"]:
        package["files"] = [entry for entry in package["files"] if not entry["path"].endswith(".ogg")]
    changed = next(package for package in previous["packages"] if package["id"] == "client")
    changed["sha256"] = "0" * 64
    previous["packages"].append({"id": "gone-00", "sha256": "1" * 64, "size": 1, "files": [], "parts": []})
    diff = ci.content_diff(scene.set, previous)
    assert diff["client_changed"] and "client" in diff["changed"] and diff["removed"] == ["gone-00"]
    assert any(pid.startswith("audio") for pid in diff["added"]) and "ogg" in diff["new_extensions"]
    assert diff["new_bytes"] == sum(package["size"] for package in scene.set["packages"]
                                    if package["id"] in diff["added"] + diff["changed"])
    text = ci.summary_markdown("windows", "a" * 64, fx.COMMIT, diff)
    assert "`gone-00`" in text and "new file extensions: ogg" in text


# --- executables: native runtime, engine, helper, then root files --------------------------------

def fake_native(repo_path: Path, platform: str):
    import client_runtime_package

    def build(repo, commit, platform_, work):
        payload = Path(work) / "native-payload"
        payload.mkdir(parents=True)
        library = payload / client_runtime_package.LIBRARIES[platform_]
        from test_linux_abi import elf_with_versions
        library.write_bytes(fx.pe_bytes(b"runtime") if platform_ == "windows" else elf_with_versions("GLIBC_2.31"))
        descriptor = payload / "client_runtime.gdextension"
        descriptor.write_bytes(b"[configuration]\nentry_symbol = \"client_runtime_init\"\n")
        (payload / "runtime-manifest.json").write_text(json.dumps({
            "abi": client_runtime_package.ABI, "engine_major": 4, "engine_minor": 7, "platform": platform_,
            "architecture": "x86_64", "library": library.name,
            "source_digest": client_runtime_package.source_digest(Path(repo)),
            "library_sha256": sha(library.read_bytes()), "descriptor_sha256": sha(descriptor.read_bytes())}))
        return payload
    return build


HELPER_TEMPLATE = b"MZ-pinned-helper-template"


@pytest.fixture(autouse=True)
def helper_template_downloads(monkeypatch, tmp_path):
    """The helper template pinned to fake bytes; its pinned download is a fake that
    serves them and records each URL (no test downloads a real template)."""
    pin_templates(monkeypatch, tmp_path, HELPER_TEMPLATE, place=False)
    fetched = []

    def download(url, size, sha256, target):
        fetched.append(url)
        Path(target).write_bytes(HELPER_TEMPLATE)
    monkeypatch.setattr(ht, "_download", download)
    return fetched


def fake_engine(repo, platform, godot, template, run_godot, work, target):
    fake_engine.templates.append(Path(template))
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes((fx.pe_bytes if platform == "windows" else fx.elf_bytes)(b"engine"))
    return target


fake_engine.templates = []


def fake_godot(calls):
    def run_godot(godot, args, log, timeout):
        calls.append(list(args))
        if "--export-release" in args:
            Path(args[-1]).write_bytes(b"MZ-helper-" + args[args.index("--export-release") + 1].encode())
    return run_godot


@pytest.fixture
def checkout(repo, tmp_path):
    """The workflow's checkout of the dispatched commit."""
    path = tmp_path / "checkout"
    # Windows runners default to core.autocrlf=true: the tool must read committed bytes anyway
    git(tmp_path, "-c", "core.autocrlf=true", "clone", "-q", str(repo.path), str(path))
    git(path, "checkout", "-q", "--detach", repo.commit)
    return path


def run_executables(repo, checkout, key, tmp_path, platform="windows", *, set_override=None):
    identity = identity_of(repo, platform, key, tmp_path)
    stage = make_stage(tmp_path / "local", platform, identity)
    content_set, _ = make_set(stage, platform, identity, key.public, tmp_path / "pack")
    content = tmp_path / f"content-{platform}"
    content.mkdir()
    (content / "set.json").write_bytes(r2.canonical_bytes(set_override or content_set))
    godot, template = tmp_path / "godot", tmp_path / "template"
    godot.write_bytes(b"editor")
    template.write_bytes(b"template")
    calls = []
    record = ci.executables(platform=platform, commit=repo.commit, repo=checkout, godot=godot, template=template,
                            content_dir=content, out=tmp_path / f"exec-{platform}", work=tmp_path / "work",
                            run_godot=fake_godot(calls), native_builder=fake_native(checkout, platform),
                            engine_exporter=fake_engine, http=None, previous=None)
    return record, calls, content_set, content


def test_root_files_come_after_the_helper_with_the_production_server(repo, checkout, key, tmp_path):
    record, calls, content_set, _ = run_executables(repo, checkout, key, tmp_path)
    root = tmp_path / "exec-windows/root"
    assert [args[args.index("--path") + 2] for args in calls] == ["--import", "--export-release"]
    launcher = (root / "RabbitLands.bat").read_text(encoding="ascii")
    assert "RabbitLands-updater.exe" in launcher and "app\\RabbitLands.exe" not in launcher
    assert "-- --launch-only --server=game.rabbitlandsgame.com --port=2001" in launcher
    assert json.loads((root / "launcher-defaults.json").read_text()) == {"args": fx.LAUNCH_ARGS}
    assert record["launch_args"] == fx.LAUNCH_ARGS
    testing = (root / "RabbitLands (optimization testing).bat").read_text(encoding="utf-8")
    assert "RABBITLANDS_OPTIMIZATION_PROFILE=human-testing" in testing and "RabbitLands.bat" in testing
    for name in ("RabbitLands (legacy runtime).bat", "RabbitLands (debug console).bat",
                 "RabbitLands (compatibility).bat", "RabbitLands (safe mode).bat", "README.txt"):
        assert (root / name).is_file(), name
    assert (root / "AUDIO-CREDITS.txt").read_bytes() == b"Audio credits\n"
    names = [row["name"] for row in record["root_files"]]
    assert names == sorted(names) and "AUDIO-CREDITS.txt" in names and "RabbitLands-updater.exe" not in names
    for row in record["root_files"]:
        assert sha((root / row["name"]).read_bytes()) == row["sha256"]
    rm._check_launch_args(record["launch_args"])
    r2.manifest_additions(platform="windows", sequence=SEQUENCE, helpers_fingerprint=record["helpers_fingerprint"],
                          root_files=record["root_files"], source="r2", set_sha256="a" * 64)


def test_linux_launchers_start_the_updater_and_are_executable(repo, checkout, key, tmp_path):
    record, _, _, _ = run_executables(repo, checkout, key, tmp_path, "linux")
    root = tmp_path / "exec-linux/root"
    script = (root / "RabbitLands.sh").read_text(encoding="ascii")
    assert "./RabbitLands-updater.x86_64 --headless -- --launch-only --graphical-game" in script
    assert json.loads((root / "launcher-defaults.json").read_text())["args"] == ["--server=game.rabbitlandsgame.com", "--port=2001"]
    assert (root / "RabbitLands (optimization testing).sh").is_file()
    assert record["helpers"]["updater"]["url"].endswith(".x86_64")


def test_executables_write_ci_packages_and_helper_rows(repo, checkout, key, tmp_path):
    record, _, content_set, _ = run_executables(repo, checkout, key, tmp_path)
    ids = [package["id"] for package in record["ci_packages"]]
    assert ids == ["engine", "native-runtime"]
    engine, native = record["ci_packages"]
    assert [entry["path"] for entry in engine["files"]] == ["app/RabbitLands.exe"]
    assert {entry["path"] for entry in native["files"]} == {
        "app/bin/client_runtime/client_runtime.dll", "app/bin/client_runtime/client_runtime.gdextension",
        "app/bin/client_runtime/runtime-manifest.json"}
    for package in record["ci_packages"]:
        for part in package["parts"]:
            assert part["url"] == r2.github_pool_url(part["sha256"])
            assert sha((tmp_path / "exec-windows/parts" / part["url"].rsplit("/", 1)[1]).read_bytes()) == part["sha256"]
    helper = (tmp_path / "exec-windows/root/RabbitLands-updater.exe").read_bytes()
    assert record["helpers"]["updater"] == {"url": rm.helper_url(sha(helper), "updater", "windows"),
                                            "size": len(helper), "sha256": sha(helper)}
    assert record["helpers_reused"] is False and record["native"]["cache_hit"] is False
    assert record["comparison"]["engine_equal"] is False  # a QA record, not a gate
    assert record["version"] == content_set["version"]


def test_root_files_refuse_to_run_before_the_helper_exists(checkout, tmp_path):
    root = tmp_path / "root"
    root.mkdir()
    with pytest.raises(ci.CiError) as error:
        ci.write_root_files(root, checkout, "windows", fx.version(), fx.COMMIT)
    assert error.value.code == "root-order"


def test_native_builds_never_come_from_a_cache(tmp_path, monkeypatch):
    import release_native_runtime
    (tmp_path / "native" / "native-cache").mkdir(parents=True)
    with pytest.raises(ci.CiError) as error:
        ci.build_native(tmp_path, fx.COMMIT, "windows", tmp_path / "native")
    assert error.value.code == "native-cache"
    monkeypatch.setattr(release_native_runtime, "prepare_runtime", lambda *args, **kwargs: {"cache_hit": True})
    with pytest.raises(ci.CiError):
        ci.build_native(tmp_path, fx.COMMIT, "windows", tmp_path / "fresh")


def test_windows_engine_export_uses_the_game_preset_without_its_pack(checkout, tmp_path):
    import package_client
    calls = []

    def run_godot(godot, args, log, timeout):
        calls.append(args)
        if "--export-release" in args:
            Path(args[-1]).write_bytes(b"MZ-engine")
            Path(args[-1]).with_suffix(".pck").write_bytes(b"GDPC-tiny")
    target = tmp_path / "stage/app/RabbitLands.exe"
    ci.export_engine(checkout, "windows", tmp_path / "godot", tmp_path / "template", run_godot, tmp_path / "work",
                     target)
    assert target.read_bytes() == b"MZ-engine" and not target.with_suffix(".pck").exists()
    project = tmp_path / "work/engine-project"
    assert (project / "export_presets.cfg").read_text(encoding="utf-8") == package_client.EXPORT_PRESETS
    assert 'config/name="Rabbit Lands"' in (project / "project.godot").read_text(encoding="utf-8")
    assert calls[1][calls[1].index("--export-release") + 1] == "Windows Desktop"
    template = tmp_path / "linux-template"
    template.write_bytes(b"\x7fELF-template")
    linux = ci.export_engine(checkout, "linux", tmp_path / "godot", template, run_godot, tmp_path / "w2",
                             tmp_path / "stage/app/RabbitLands.x86_64")
    assert linux.read_bytes() == b"\x7fELF-template" and len(calls) == 2


# --- the helper template (UD-09) --------------------------------------------------------------

def test_executables_fetch_the_pinned_helper_template_only_to_export_it(repo, checkout, key, tmp_path,
                                                                          helper_template_downloads):
    fake_engine.templates.clear()
    record, calls, _, _ = run_executables(repo, checkout, key, tmp_path)
    chosen = ht.selection("windows")
    assert helper_template_downloads == [chosen["url"]]  # fetched once, from the pinned URL
    fetched = tmp_path / "work/helper-template" / chosen["file"]
    preset = (tmp_path / "work/helper/helper-project/export_presets.cfg").read_text(encoding="utf-8")
    assert f'custom_template/release="{fetched.resolve().as_posix()}"' in preset
    assert record["helper_template"] == {key: chosen[key] for key in ("template", "file", "size", "sha256")}
    assert record["helper_template"]["sha256"] == sha(HELPER_TEMPLATE)
    # the game's engine keeps the official template
    assert fake_engine.templates == [tmp_path / "template"]
    identity = identity_of(repo, "windows", key, tmp_path)
    files = ci.helpers.project_files(None, identity, "windows", read=ci.helpers.git_reader(checkout, repo.commit))
    assert record["helpers_fingerprint"] == ci.helpers.fingerprint(
        files, platform="windows", editor_sha256=sha(b"editor"), template_sha256=sha(HELPER_TEMPLATE))


def test_executables_reuse_the_previous_helper_without_any_template(repo, checkout, key, tmp_path,
                                                                    helper_template_downloads, monkeypatch):
    from test_desktop_helpers import FakeHttp
    summary = tmp_path / "summary.md"
    monkeypatch.setenv("GITHUB_STEP_SUMMARY", str(summary))
    first, _, _, content = run_executables(repo, checkout, key, tmp_path)
    assert "- `helpers_reused`: false\n- Previous release: none verified" in summary.read_text(encoding="utf-8")
    helper = (tmp_path / "exec-windows/root/RabbitLands-updater.exe").read_bytes()
    previous = {"platform": "windows", "commit": "c" * 40, "helpers_fingerprint": first["helpers_fingerprint"],
                **{kind: first["helpers"][kind] for kind in rm.HELPER_KINDS}}
    http = FakeHttp({first["helpers"]["updater"]["url"]: helper})
    helper_template_downloads.clear()
    calls = []
    godot = tmp_path / "godot"
    record = ci.executables(platform="windows", commit=repo.commit, repo=checkout, godot=godot,
                            template=tmp_path / "template", content_dir=content, out=tmp_path / "exec-again",
                            work=tmp_path / "work-again", run_godot=fake_godot(calls),
                            native_builder=fake_native(checkout, "windows"), engine_exporter=fake_engine, http=http,
                            previous=previous)
    assert record["helpers_reused"] is True and record["helpers"] == first["helpers"]
    # The owner reads this before approving desktop-sign.
    assert f"- `helpers_reused`: true\n- Previous release: `{'c' * 40}`\n" in summary.read_text(encoding="utf-8")
    assert helper_template_downloads == [] and not (tmp_path / "work-again/helper-template").exists()
    assert not any("--export-release" in args and "Windows Desktop" in args and "helper" in str(args)
                   for args in calls)
    assert record["helper_template"] == first["helper_template"]


def test_a_helper_template_that_is_not_the_pin_stops_the_build(repo, checkout, key, tmp_path, monkeypatch):
    monkeypatch.setattr(ht, "_download", lambda url, size, sha256, target: Path(target).write_bytes(b"MZ-other"))
    with pytest.raises(ci.CiError) as error:
        run_executables(repo, checkout, key, tmp_path)
    assert error.value.code == "helper-template"
    assert not (tmp_path / "exec-windows/root/RabbitLands-updater.exe").exists()


# --- sign ---------------------------------------------------------------------------------------

def sign_inputs(repo, checkout, key, tmp_path, platform="windows", **changes):
    record, _, content_set, content = run_executables(repo, checkout, key, tmp_path, platform, **changes)
    return {platform: {"source": "r2", "set_sha256": sha((content / "set.json").read_bytes()), "content": content,
                       "exec": tmp_path / f"exec-{platform}"}}, content_set, record


def test_sign_builds_and_signs_the_schema_3_manifest(repo, checkout, key, tmp_path):
    inputs, content_set, record = sign_inputs(repo, checkout, key, tmp_path)
    out = tmp_path / "envelopes"
    result = ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=key.private, out=out,
                     sequence=SEQUENCE)
    manifest = out / f"{content_set['version']}-windows.json"
    assert (out / "RabbitLands-windows.json").read_bytes() == manifest.read_bytes()
    _, payload = rm.verify(manifest.read_bytes(), key.public)
    assert payload["schema"] == 3 and payload["sequence"] == SEQUENCE
    digest = inputs["windows"]["set_sha256"]
    assert payload["content"] == {"source": "r2", "set": {"sha256": digest, "url": r2.set_url("windows", digest)}}
    assert payload["helpers_fingerprint"] == record["helpers_fingerprint"]
    assert payload["root_files"] == record["root_files"] and payload["launch_args"] == fx.LAUNCH_ARGS
    assert result["windows"]["margin"] == r2.MAX_ENVELOPE_BYTES - manifest.stat().st_size
    assert json.loads((out / "sign.json").read_text())["platforms"]["windows"]["schema"] == 3
    assert key.private not in b"".join(path.read_bytes() for path in out.rglob("*") if path.is_file())


def test_sign_refuses_a_set_other_than_the_dispatched_one(repo, checkout, key, tmp_path):
    inputs, _, _ = sign_inputs(repo, checkout, key, tmp_path)
    for value in ("0" * 64, ""):
        with pytest.raises(ci.CiError) as error:
            ci.sign(commit=repo.commit, repo=checkout, key_pem=key.private, out=tmp_path / "o", sequence=SEQUENCE,
                    inputs={"windows": {**inputs["windows"], "set_sha256": value}})
        assert error.value.code == "set-hash"
    assert not (tmp_path / "o").exists()


def test_sign_refuses_another_key_and_another_build(repo, checkout, key, other_key, tmp_path):
    inputs, _, _ = sign_inputs(repo, checkout, key, tmp_path)
    with pytest.raises(rm.SigningError):
        ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=other_key.private, out=tmp_path / "o")
    with pytest.raises(r2.DesktopR2Error):
        ci.sign(commit=repo.reader, repo=checkout, inputs=inputs, key_pem=key.private, out=tmp_path / "o2")


def test_sign_applies_the_envelope_gate(repo, checkout, key, tmp_path):
    identity = identity_of(repo, "windows", key, tmp_path)
    stage = make_stage(tmp_path / "local", "windows", identity)
    content_set, _ = make_set(stage, "windows", identity, key.public, tmp_path / "pack")
    rows = [{"path": f"eloria-assets/maps/huge/f{index:06d}.bin", "size": 0, "sha256": "e" * 64}
            for index in range(99000)]
    package = next(p for p in content_set["packages"] if p["id"].startswith("map-"))
    package["files"], package["file_count"], package["unpacked_size"] = rows, len(rows), 0
    inputs, _, _ = sign_inputs(repo, checkout, key, tmp_path / "x", set_override=content_set)
    with pytest.raises(r2.EnvelopeError) as error:
        ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=key.private, out=tmp_path / "o",
                sequence=SEQUENCE)
    assert error.value.code == "envelope-too-large"


def test_pointer_subcommand_signs_a_pointer_to_the_envelope(repo, checkout, key, tmp_path):
    inputs, content_set, _ = sign_inputs(repo, checkout, key, tmp_path)
    ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=key.private, out=tmp_path / "env",
            sequence=SEQUENCE)
    manifest = tmp_path / "env" / f"{content_set['version']}-windows.json"
    path = ci.pointer(platform="windows", manifest=manifest, release_id=11, run_id=12, rollback=False,
                      key_pem=key.private, repo=checkout, commit=repo.commit, out=tmp_path / "ptr",
                      sequence=SEQUENCE + 900)
    assert path.name == "RabbitLands-windows-pointer.json"
    checked = up.check_release_pair(path.read_bytes(), lambda p, v: manifest.read_bytes(), platform="windows",
                                    public_pem=key.public, commit=repo.commit, release_id=11)
    assert checked.pointer["run_id"] == 12 and checked.pointer["sequence"] == SEQUENCE + 900
    # a forward pointer names the dispatched commit's own manifest; only a rollback may name an older one
    with pytest.raises(ci.CiError) as error:
        ci.pointer(platform="windows", manifest=manifest, release_id=11, run_id=13, rollback=False,
                   key_pem=key.private, repo=checkout, commit=repo.reader, out=tmp_path / "ptr-other",
                   sequence=SEQUENCE + 900)
    assert error.value.code == "pointer-commit" and not (tmp_path / "ptr-other").exists()
    back = ci.pointer(platform="windows", manifest=manifest, release_id=11, run_id=14, rollback=True,
                      key_pem=key.private, repo=checkout, commit=repo.reader, out=tmp_path / "ptr-back",
                      sequence=SEQUENCE + 960)
    _, value = rm.verify(back.read_bytes(), key.public, limit=r2.MAX_POINTER_BYTES)
    assert value["rollback"] is True and value["target"]["commit"] == repo.commit


def test_key_comes_only_from_the_environment_and_is_removed(monkeypatch):
    monkeypatch.delenv(ci.SIGNING_SECRET, raising=False)
    with pytest.raises(ci.CiError) as error:
        ci._pop_key()
    assert error.value.code == "signing-key-missing"
    monkeypatch.setenv(ci.SIGNING_SECRET, "-----BEGIN PRIVATE KEY-----")
    assert ci._pop_key().startswith(b"-----BEGIN") and ci.SIGNING_SECRET not in os.environ
    # a mangled secret is refused without echoing any of its text
    monkeypatch.setenv(ci.SIGNING_SECRET, "-----BEGIN PRIVATE KEY-----\nsecr\u00e9t\n")
    with pytest.raises(ci.CiError) as error:
        ci._pop_key()
    assert error.value.code == "signing-key" and "secr" not in str(error.value)
    assert ci.SIGNING_SECRET not in os.environ


# --- installers and stage -------------------------------------------------------------------------

def signed(repo, checkout, key, tmp_path, platform="windows", source="r2"):
    inputs, content_set, record = sign_inputs(repo, checkout, key, tmp_path, platform)
    ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=key.private, out=tmp_path / "envelopes",
            sequence=SEQUENCE)
    return tmp_path / "envelopes" / f"{content_set['version']}-{platform}.json", content_set, record


def test_linux_installer_is_the_checksum_verifying_download_script(repo, checkout, key, tmp_path):
    envelope, content_set, record = signed(repo, checkout, key, tmp_path, "linux")
    calls = []
    script = ci.installers(platform="linux", commit=repo.commit, repo=checkout, envelope=envelope,
                           exec_dir=tmp_path / "exec-linux", out=tmp_path / "installers", work=tmp_path / "iw",
                           godot=tmp_path / "godot", run_godot=fake_godot(calls))
    text = script.read_text(encoding="utf-8")
    assert script.name == f"{content_set['version']}-download.sh"
    assert record["helpers"]["updater"]["url"] in text and record["helpers"]["updater"]["sha256"] in text
    embedded = text.split("<<'RABBITLANDS_MANIFEST'\n", 1)[1].split("\nRABBITLANDS_MANIFEST", 1)[0]
    assert json.loads(embedded) == json.loads(envelope.read_bytes())
    verify = calls[-1]
    assert "--script" in verify and verify[verify.index("--script") + 1].endswith("verify_client_release.gd")
    request = json.loads(Path(verify[-1]).read_text())
    assert request["identity"]["commit"] == repo.commit and request["manifest"] == str(envelope.resolve())


def test_windows_setup_waits_for_the_w2_and_b8_hooks(repo, checkout, key, tmp_path, monkeypatch):
    import package_client
    envelope, _, _ = signed(repo, checkout, key, tmp_path, "windows")
    _, release = rm.verify(envelope.read_bytes(), key.public, limit=r2.MAX_ENVELOPE_BYTES)
    assert release["schema"] == rm.SCHEMA_CODEC and any(p["url"].startswith(r2.DESKTOP_ASSETS) for p in release["parts"])
    # W2 (package_client's online setup) and HOOK-B8 (the commit's setup helper) are both present.
    ci.installer_preconditions(release, checkout, repo.commit)
    # An online setup script without schema 3 (before W2) is refused.
    monkeypatch.setattr(package_client, "ONLINE_INSTALLER_SCHEMAS", (1, 2))
    with pytest.raises(ci.CiError) as error:
        ci.installers(platform="windows", commit=repo.commit, repo=checkout, envelope=envelope,
                      exec_dir=tmp_path / "exec-windows", out=tmp_path / "i", work=tmp_path / "iw",
                      verify_with_godot=False)
    assert error.value.code == "installer-schema"
    monkeypatch.undo()
    # So is one that does not accept R2 rows.
    monkeypatch.setattr(package_client, "ONLINE_INSTALLER_R2_ROWS", False)
    with pytest.raises(ci.CiError) as error:
        ci.installer_preconditions(release, checkout, repo.commit)
    assert error.value.code == "installer-r2"
    monkeypatch.undo()
    # And a commit whose setup helper lacks the schema-3 gate (before HOOK-B8).
    real_show = rm._git_show
    monkeypatch.setattr(rm, "_git_show", lambda repo_, commit, path: (
        "" if path.endswith("install_client_payload.gd") else real_show(repo_, commit, path)))
    with pytest.raises(ci.CiError) as error:
        ci.installer_preconditions(release, checkout, repo.commit)
    assert error.value.code == "installer-helper"


def test_windows_setup_is_built_from_a_skeleton_stage(repo, checkout, key, tmp_path, monkeypatch):
    import package_client
    envelope, content_set, record = signed(repo, checkout, key, tmp_path, "windows")
    monkeypatch.setattr(ci, "installer_preconditions", lambda release, repo_, commit: None)
    seen = {}

    def online_installer(stage, godot, iscc, version, launch_args, logs):
        seen.update(stage=stage, version=version, launch_args=launch_args, storage=package_client.STORAGE,
                    files=sorted(path.relative_to(stage).as_posix() for path in stage.rglob("*") if path.is_file()))
        manifest = stage.parent / f"{stage.name}-windows.json"
        assert manifest.read_bytes() == envelope.read_bytes()
        setup = stage.parent / f"{stage.name}-setup.exe"
        setup.write_bytes(b"MZ-setup")
        return setup
    previous = package_client.STORAGE
    setup = ci.installers(platform="windows", commit=repo.commit, repo=checkout, envelope=envelope,
                          exec_dir=tmp_path / "exec-windows", out=tmp_path / "i", work=tmp_path / "iw",
                          verify_with_godot=False, online_installer=online_installer)
    assert setup.read_bytes() == b"MZ-setup" and package_client.STORAGE is previous
    assert seen["version"] == content_set["version"].split("-", 2)[2] and seen["launch_args"] == fx.LAUNCH_ARGS
    assert {"RabbitLands-updater.exe", "RabbitLands.bat", "app/client-release.json",
            "app/assets/branding/rabbitlands-icon.ico"} <= set(seen["files"])
    part = record["ci_packages"][0]["parts"][0]
    assert seen["storage"].part_matches(part["url"].rsplit("/", 1)[1], part)
    assert not seen["storage"].part_matches(part["url"].rsplit("/", 1)[1], dict(part, sha256="0" * 64))


class FakeSink:
    def __init__(self):
        self.accepted = []

    def accept(self, path, row):
        self.accepted.append((path.name, row))


def test_stage_uploads_pool_parts_helpers_and_draft_files(repo, checkout, key, tmp_path):
    exec_dirs, installer_dirs = {}, {}
    for platform in ("windows", "linux"):
        envelope, content_set, _ = signed(repo, checkout, key, tmp_path / platform, platform)
        exec_dirs[platform] = tmp_path / platform / f"exec-{platform}"
        installer_dirs[platform] = tmp_path / platform / "installers"
        installer_dirs[platform].mkdir()
        suffix = "setup.exe" if platform == "windows" else "download.sh"
        name = f"{content_set['version']}-{suffix}"
        (installer_dirs[platform] / name).write_bytes(b"installer " + platform.encode())
    envelopes = tmp_path / "envelopes"
    envelopes.mkdir()
    signs = {}
    for platform in ("windows", "linux"):
        for path in (tmp_path / platform / "envelopes").iterdir():
            if path.name != "sign.json":
                shutil.copyfile(path, envelopes / path.name)
        signs.update(json.loads((tmp_path / platform / "envelopes/sign.json").read_text())["platforms"])
    (envelopes / "sign.json").write_text(json.dumps({"platforms": signs}))
    sink = FakeSink()
    result = ci.stage(commit=repo.commit, release_id=5, exec_dirs=exec_dirs, envelopes=envelopes,
                      installer_dirs=installer_dirs, work=tmp_path / "stage-work", sink=sink, public_pem=key.public)
    names = [name for name, _ in sink.accepted]
    assert len(names) == len(result["uploads"])
    assert sum(name.startswith("RabbitLands-pkg-") and name.endswith(".zip.part") for name in names) >= 4
    for platform, extension in (("windows", "exe"), ("linux", "x86_64")):
        assert any(name.startswith("RabbitLands-updater-") and name.endswith("." + extension) for name in names)
        assert any(name.startswith("RabbitLands-uninstall-") and name.endswith("." + extension) for name in names)
        assert f"RabbitLands-{platform}.json" in names
    assert any(name.endswith("-setup.exe") for name in names) and any(name.endswith("-download.sh") for name in names)
    import shared_release_assets
    for name, row in sink.accepted:
        if shared_release_assets.is_name(name):
            assert shared_release_assets.NAME.fullmatch(name)[2] == row["sha256"]
    # a CI part or a manifest changed after signing stops the job before anything is uploaded
    part = next((exec_dirs["linux"] / "parts").iterdir())
    original = part.read_bytes()
    part.write_bytes(original + b"!")
    late = FakeSink()
    with pytest.raises(ci.CiError):
        ci.stage(commit=repo.commit, release_id=5, exec_dirs=exec_dirs, envelopes=envelopes,
                 installer_dirs=installer_dirs, work=tmp_path / "stage-work2", sink=late, public_pem=key.public)
    part.write_bytes(original)
    # manifests signed for another commit are never staged into this commit's draft
    with pytest.raises(ci.CiError) as error:
        ci.stage(commit=repo.reader, release_id=5, exec_dirs=exec_dirs, envelopes=envelopes,
                 installer_dirs=installer_dirs, work=tmp_path / "stage-other", sink=late, public_pem=key.public)
    assert error.value.code == "stage-manifest"
    manifest = next(path for path in envelopes.iterdir() if path.name.endswith("-windows.json")
                    and path.name.startswith("RabbitLands-Windows-"))
    manifest.write_bytes(manifest.read_bytes().replace(b'"signature":"', b'"signature":"A'))
    with pytest.raises(ci.CiError):
        ci.stage(commit=repo.commit, release_id=5, exec_dirs=exec_dirs, envelopes=envelopes,
                 installer_dirs=installer_dirs, work=tmp_path / "stage-work3", sink=late, public_pem=key.public)
    assert late.accepted == []


# --- e2e ------------------------------------------------------------------------------------------

def startup_line(profile: str, *, native=None) -> str:
    import full_optimization_package as full
    testing = profile == "human-testing"
    value = {"profile": {"features": full.FEATURES if testing else full.DEFAULT_FEATURES, "profile": profile,
                         "human_testing": testing, "reason": "human_testing_selected" if testing else "default_legacy"},
             "runtime": {"mode": "rust" if testing else "legacy",
                         "native_available": testing if native is None else native},
             "remote": {"backend": "rust" if testing else "legacy"},
             "admission": {"mode": "rust" if testing else "legacy", "worker_limit": 1},
             "prepared": {"catalog_present": True, "mode": "auto" if testing else "raw",
                          "node_policy": "lazy-source-v1" if testing else "retain"},
             "effects": {"requested": "heat_bolt" if testing else "legacy"}}
    return "RABBITLANDS_OPTIMIZATION_STARTUP " + json.dumps(value)


class FakeRuns:
    """The shipped binaries, simulated: the updater installs the signed files, the game prints startup lines."""

    def __init__(self, release, stage: Path, helper: Path, *, native=None, recheck_downloads=0):
        self.release, self.stage, self.helper = release, stage, helper
        self.native, self.recheck_downloads = native, recheck_downloads
        self.commands = []

    def __call__(self, command, log, *, timeout, env=None, cwd=None, on_poll=None):
        command = [str(item) for item in command]
        self.commands.append(command)
        text = ""
        if "--install-update" in command:
            root = Path(command[command.index("--root") + 1])
            for package in self.release["packages"]:
                for entry in package["files"]:
                    target = root / entry["path"]
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(self.stage / entry["path"], target)
            shutil.copyfile(self.helper, root / self.helper.name)
            text = "RL_PROGRESS|100|Installing verified game files\n"
        elif any(item.endswith(("RabbitLands.exe", "RabbitLands.x86_64")) for item in command):
            import package_client
            profile = "human-testing" if "--optimization-profile=human-testing" in command else "legacy"
            text = f"{package_client.VRAM_SELF_TEST_OK}\n{startup_line(profile, native=self.native)}\n"
        elif "--update-only" in command:
            total = len(self.release["packages"])
            text = (f"RL_PROGRESS|100|Changed packages ready: {self.recheck_downloads} of {total} "
                    "packages needed downloads\n")
        elif "sh" in command:  # download.sh
            target = Path(command[-1]) / "RabbitLands"
            (target / "app").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(self.stage / "app/client-release.json", target / "app/client-release.json")
        elif "/VERYSILENT" in command:  # setup.exe
            target = Path(next(arg[5:] for arg in command if arg.startswith("/DIR=")))
            (target / "app").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(self.stage / ci.DESCRIPTOR, target / ci.DESCRIPTOR)
        Path(log).parent.mkdir(parents=True, exist_ok=True)
        Path(log).write_text(text, encoding="utf-8")
        return 0, text


class FakeDisplay:
    """A VirtualDisplay that only records its life."""

    def __init__(self):
        self.live, self.commands = False, []

    def start(self, command, log):
        self.commands.append([str(item) for item in command])
        self.live = True
        return ":7"

    def stop(self):
        self.live = False


class HandoverRuns(FakeRuns):
    """A fresh install as it really goes: the process `run` waits for hands over and exits. The installed
    helper, a windowed process, then needs the display named on its command line, after `run` has returned,
    and download.sh's goes on to start the game, which never quits by itself."""

    def __init__(self, *args, display, **options):
        super().__init__(*args, **options)
        self.display, self.helpers, self.game = display, [], False

    def __call__(self, command, log, *, timeout, env=None, cwd=None, on_poll=None):
        command = [str(item) for item in command]
        if "--install-update" in command or "sh" in command:
            self.commands.append(command)
            self.helpers.append(command)
            return 0, ""
        if "pkill" in command:
            self.game = False
        return super().__call__(command, log, timeout=timeout, env=env, cwd=cwd)

    def alive(self):
        """E2E's poll: one helper makes progress per poll."""
        if self.helpers:
            command = self.helpers.pop(0)
            # xvfb-run stops its server when its command returns; the helper then has no display.
            if "DISPLAY=:7" in command and "xvfb-run" not in command and self.display.live:
                super().__call__(command, self.stage.parent / "helper.log", timeout=1)
                self.game = "sh" in command
            return True
        return self.game


def handover_scene(repo, checkout, key, tmp_path):
    runner, _, release = e2e_scene(repo, checkout, key, tmp_path, "linux")
    runs = HandoverRuns(release, tmp_path / "e2e-stage", tmp_path / "exec-linux/root" / ci.helpers.BINARIES["linux"],
                        display=runner.display_server)
    runner.run, runner.alive = runs, runs.alive
    import linux_download_helper
    script = tmp_path / "download.sh"
    script.write_text(linux_download_helper.bootstrap_script(
        release["updater"], json.loads((tmp_path / "envelopes" / f"{release['version']}-linux.json").read_bytes())),
        encoding="utf-8")
    return runner, runs, script


def e2e_scene(repo, checkout, key, tmp_path, platform, **fake):
    envelope, content_set, record = signed(repo, checkout, key, tmp_path, platform)
    _, release = rm.verify(envelope.read_bytes(), key.public)
    stage = tmp_path / "e2e-stage"
    (stage / "app/bin/client_runtime").mkdir(parents=True)
    local = tmp_path / "local" / content_set["version"]
    for package in release["packages"]:
        for entry in package["files"]:
            source = (tmp_path / "work/ci-stage" if r2.is_ci_path(entry["path"]) else local) / entry["path"]
            target = stage / entry["path"]
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
    exec_dir = tmp_path / f"exec-{platform}"
    runs = FakeRuns(release, stage, exec_dir / "root" / ci.helpers.BINARIES[platform], **fake)
    runner = ci.E2E(platform=platform, envelope=envelope, exec_dir=exec_dir, work=tmp_path / "e2e",
                    public_pem=key.public, run=runs, user="rl-e2e-test" if platform == "linux" else None,
                    alive=lambda: False, sleep=lambda seconds: None,
                    display_server=FakeDisplay() if platform == "linux" else None)
    return runner, runs, release


def test_e2e_linux_display_outlives_the_updater_that_hands_over(repo, checkout, key, tmp_path):
    """T's failure: xvfb-run stopped its server when the updater exited, before the installed helper needed it."""
    runner, runs, script = handover_scene(repo, checkout, key, tmp_path)
    receipt = runner.run_all(installer=script)
    assert all(step["ok"] for step in receipt["steps"])
    assert not any("xvfb-run" in command for command in runs.commands)
    assert runner.display_server.live is False


def test_e2e_linux_download_script_waits_for_the_helper_and_stops_the_game(repo, checkout, key, tmp_path):
    """download.sh returns at the handover. The installed helper installs later and starts a game that never quits."""
    runner, runs, script = handover_scene(repo, checkout, key, tmp_path)
    receipt = runner.run_all(installer=script)
    assert [step["ok"] for step in receipt["steps"] if step["step"] == "download-sh-run"] == [True]
    assert runs.commands[-1] == ["sudo", "-n", "pkill", "-KILL", "-u", "rl-e2e-test"] and runs.game is False


def test_e2e_linux_download_script_fails_when_its_helper_dies(repo, checkout, key, tmp_path):
    runner, runs, script = handover_scene(repo, checkout, key, tmp_path)
    original = runs.alive

    def dies():
        if runs.helpers and "sh" in runs.helpers[0]:
            runs.helpers.clear()
        return original()
    runner.alive = dies
    with pytest.raises(ci.CiError) as error:
        runner.run_all(installer=script)
    assert error.value.code == "e2e-download-sh-run"
    assert runner.receipt["steps"][-1] == {"step": "download-sh-run", "ok": False, "code": 0, "quiet_polls": 3,
                                          "game_started": False}


@pytest.mark.parametrize("started,code,passes", [(True, -9, True), (True, 137, True), (True, 124, False),
                                                  (True, 1, False), (False, 124, False)])
def test_terminal_installer_waits_for_the_game_and_never_passes_on_timeout_alone(
        repo, checkout, key, tmp_path, started, code, passes, monkeypatch):
    runner, runs, script = handover_scene(repo, checkout, key, tmp_path)
    root = runner.work / "download-sh/RabbitLands"
    leases = runner.work / "home/.local/share/godot/app_userdata/Eloria/client-updates" / sha(str(root).encode())[:24]
    leases.mkdir(parents=True)
    monkeypatch.setattr(ci.subprocess, "run", lambda *a, **k: subprocess.CompletedProcess(a, 0, "987\n"))

    def terminal(command, log, *, timeout, on_poll=None, **options):
        if "sh" not in command:
            return runs(command, log, timeout=timeout, **options)
        FakeRuns.__call__(runs, command, log, timeout=timeout)
        on_poll()  # descriptor exists but the game hasn't started
        (leases / "running-987.json").write_text('{"pid": 123}')
        on_poll()
        assert not any("pkill" in row for row in runs.commands)
        if started:
            (leases / "running-987.json").write_text('{"pid": 987}')
            on_poll()
            assert "pkill" in runs.commands[-1]
        return code, ""
    runner.run = terminal
    if passes:
        receipt = runner.run_all(installer=script, suite="installer")
        assert receipt["steps"][-1]["game_started"] is True
    else:
        with pytest.raises(ci.CiError, match="download-sh-run"):
            runner.run_all(installer=script, suite="installer")
    assert sum("pkill" in command for command in runs.commands) == 1


def test_parallel_e2e_combines_only_matching_complete_receipts(repo, checkout, key, tmp_path, monkeypatch):
    import actions_release
    import finalize_runner_release as final
    runner, runs, script = handover_scene(repo, checkout, key, tmp_path)
    updater = runner.run_all(installer=script, suite="updater")
    assert not any("sh" in row for row in runs.commands)
    other = ci.E2E(platform="linux", envelope=runner.envelope, exec_dir=runner.exec_dir, work=tmp_path / "separate",
                   public_pem=key.public, run=runs, user=runner.user, alive=runs.alive,
                   sleep=lambda _: None, display_server=runner.display_server)
    installer = other.run_all(installer=script, suite="installer")
    assert [row["step"] for row in installer["steps"]] == ["updater-row", "download-sh-content", "download-sh-run"]
    monkeypatch.setattr(ci, "REPO", checkout)
    monkeypatch.setattr(actions_release, "dispatch_commit", lambda workflow: repo.commit)
    monkeypatch.setattr(actions_release, "sign_record", lambda *a: {"linux": {
        "manifest": runner.envelope.name, "sha256": sha(runner.envelope.read_bytes())}})

    def merge(first, second):
        for name, data in (("updater", first), ("installer", second)):
            ci._write(tmp_path / name / "e2e.json", ci._json_bytes(data))
        return ci.merge_e2e("linux", runner.envelope.parent, tmp_path / "updater", tmp_path / "installer",
                            tmp_path / "merged")

    assert merge(updater, installer)["steps"] == 13
    rows = json.loads((tmp_path / "merged/e2e.json").read_text())["steps"]
    assert tuple(row["step"] for row in rows) == (*final.E2E_STEPS, *final.E2E_PLATFORM_STEPS["linux"])
    for invalid in (updater, dict(installer, manifest_sha256="0" * 64), dict(installer, commit="0" * 40),
                    dict(installer, steps=installer["steps"][:-1]),
                    dict(installer, steps=[dict(r, ok=False) for r in installer["steps"]])):
        with pytest.raises(ci.CiError, match="receipt"):
            merge(updater, invalid)
    installer["steps"][-1]["ok"] = False
    with pytest.raises(ValueError, match="did not pass"):
        merge(updater, installer)
    assert json.loads((tmp_path / "merged/e2e.json").read_text())["steps"] == rows


@pytest.mark.parametrize("disk_available", [True, False])
def test_parallel_windows_receipts_preserve_setup_and_its_disk_exception(
        repo, checkout, key, tmp_path, monkeypatch, disk_available):
    import actions_release
    import finalize_runner_release as final
    runner, runs, release = e2e_scene(repo, checkout, key, tmp_path, "windows")
    setup = ci._write(tmp_path / "setup.exe", b"fixture setup")
    updater = runner.run_all(installer=setup, suite="updater")
    assert not any("/VERYSILENT" in command for command in runs.commands)
    other = ci.E2E(platform="windows", envelope=runner.envelope, exec_dir=runner.exec_dir,
                   work=tmp_path / "separate", public_pem=key.public, run=runs)
    disk = shutil.disk_usage(tmp_path)._replace(free=10**12 if disk_available else 0)
    monkeypatch.setattr(shutil, "disk_usage", lambda _: disk)
    installer = other.run_all(installer=setup, suite="installer")
    assert (other.work / "setup-install" / ci.DESCRIPTOR).is_file() == disk_available
    assert not other.root.exists()
    assert [row["step"] for row in installer["steps"]] == ["updater-row", "setup-exe"]
    monkeypatch.setattr(ci, "REPO", checkout)
    monkeypatch.setattr(actions_release, "dispatch_commit", lambda workflow: repo.commit)
    monkeypatch.setattr(actions_release, "sign_record", lambda *a: {"windows": {
        "manifest": runner.envelope.name, "sha256": sha(runner.envelope.read_bytes())}})
    ci._write(tmp_path / "updater/e2e.json", ci._json_bytes(dict(updater, seconds=12)))
    ci._write(tmp_path / "installer/e2e.json", ci._json_bytes(dict(installer, seconds=9)))
    output = tmp_path / "merged"
    result = ci.merge_e2e("windows", runner.envelope.parent, tmp_path / "updater", tmp_path / "installer", output)
    assert result == final.check_e2e(output, release)
    assert result["seconds"] == 12 and result["setup_exe"] == ("passed" if disk_available else "skipped-disk")
    assert json.loads((output / "e2e.json").read_bytes())["suite_seconds"] == {"updater": 12, "installer": 9}


def test_e2e_linux_stops_the_session_when_a_step_fails(repo, checkout, key, tmp_path):
    runner, runs, _ = e2e_scene(repo, checkout, key, tmp_path, "linux")
    runner.check_files = lambda: runner.step("installed-files", False)
    with pytest.raises(ci.CiError):
        runner.run_all()
    assert runs.commands[-1][:4] == ["sudo", "-n", "pkill", "-KILL"] and runner.display_server.live is False


def test_e2e_linux_refuses_a_display_that_does_not_start(repo, checkout, key, tmp_path):
    runner, runs, _ = e2e_scene(repo, checkout, key, tmp_path, "linux")

    def fails(command, log):
        raise ci.CiError("e2e-display", "the virtual display did not start")
    runner.display_server.start = fails
    with pytest.raises(ci.CiError) as error:
        runner.run_all()
    assert error.value.code == "e2e-display"
    assert not any("--install-update" in command for command in runs.commands)


def test_e2e_linux_alive_ignores_what_a_windowed_helper_leaves_on_the_display(repo, checkout, key, tmp_path,
                                                                              monkeypatch):
    """The display stays up for the whole leg, and so do the session services a windowed Godot autolaunches on it.
    Counting them as the install would hold every wait until its one-hour deadline."""
    runner, _, _ = e2e_scene(repo, checkout, key, tmp_path, "linux")
    table = ["Xvfb -displayfd 1 -screen 0 1280x720x24 -nolisten tcp", "dbus-launch --autolaunch 0123 --binary-syntax",
             "/usr/bin/dbus-daemon --syslog-only --fork --session", "/usr/libexec/at-spi-bus-launcher"]

    def pgrep(command, **options):
        assert command[:3] == ["pgrep", "-u", "rl-e2e-test"]
        pattern = command[command.index("-f") + 1] if "-f" in command else ""
        return subprocess.CompletedProcess(command, 0 if any(pattern in line for line in table) else 1)
    monkeypatch.setattr(ci.subprocess, "run", pgrep)
    assert runner._alive() is False
    table.append(f"{runner.root}/RabbitLands-updater.x86_64 -- --root {runner.root} --install-update")
    assert runner._alive() is True


def test_virtual_display_reports_its_number_and_stops(tmp_path):
    server = [sys.executable, "-c", "import time; print(7, flush=True); time.sleep(60)"]
    display = ci.VirtualDisplay()
    assert display.start(server, tmp_path / "logs/xvfb.log") == ":7"
    process = display.process
    assert process.poll() is None
    display.stop()
    assert process.poll() is not None and display.process is None
    display.stop()


def test_logged_run_observes_a_live_child_before_it_exits(tmp_path, monkeypatch):
    monkeypatch.setattr(ci, "LAUNCH_POLL_SECONDS", 0.02)
    ready, close = tmp_path / "ready", tmp_path / "close"
    program = ("from pathlib import Path\nimport sys, time\nPath(sys.argv[1]).touch()\n"
               "while not Path(sys.argv[2]).exists(): time.sleep(0.01)\nprint('stopped')")

    def observe():
        if ready.exists():
            close.touch()

    code, log = ci.run_logged([sys.executable, "-c", program, ready, close], tmp_path / "log", timeout=10,
                              on_poll=observe)
    assert code == 0 and log.strip() == "stopped"


def test_logged_run_reaps_the_child_if_launch_detection_fails(tmp_path, monkeypatch):
    monkeypatch.setattr(ci, "LAUNCH_POLL_SECONDS", 0.02)
    created = []
    spawn = subprocess.Popen

    def track(*args, **kwargs):
        created.append(spawn(*args, **kwargs))
        return created[-1]

    def refuse():
        raise ci.CiError("observer")

    monkeypatch.setattr(ci.subprocess, "Popen", track)
    command = [sys.executable, "-c", "import time; time.sleep(10)"]
    with pytest.raises(ci.CiError, match="observer"):
        ci.run_logged(command, tmp_path / "log", timeout=5, on_poll=refuse)
    assert created[0].returncode is not None
    assert ci.run_logged(command, tmp_path / "log", timeout=0.1)[0] == 124
    assert created[1].returncode is not None


def test_virtual_display_stop_tolerates_a_server_it_may_not_signal():
    """On a runner the direct child is sudo, root's: end_session has stopped its user, and this signal is refused."""
    class Sudo:
        def terminate(self):
            raise PermissionError(1, "Operation not permitted")

        def wait(self, timeout):
            raise subprocess.TimeoutExpired("sudo", timeout)
    display = ci.VirtualDisplay()
    display.process = Sudo()
    display.stop()
    assert display.process is None


@pytest.mark.parametrize("program", ["import sys; sys.exit(1)", "import time; time.sleep(60)"],
                         ids=["exits", "hangs"])
def test_virtual_display_refuses_a_server_without_a_number(tmp_path, program):
    display = ci.VirtualDisplay(wait_seconds=1)
    with pytest.raises(ci.CiError) as error:
        display.start([sys.executable, "-c", program], tmp_path / "xvfb.log")
    assert error.value.code == "e2e-display" and display.process is None


def test_e2e_linux_installs_from_the_envelope_as_an_unprivileged_user_on_one_display(repo, checkout, key, tmp_path):
    runner, runs, release = e2e_scene(repo, checkout, key, tmp_path, "linux")
    import linux_download_helper
    script = tmp_path / "download.sh"
    script.write_text(linux_download_helper.bootstrap_script(
        release["updater"], json.loads((tmp_path / "envelopes" / f"{release['version']}-linux.json").read_bytes())),
        encoding="utf-8")
    receipt = runner.run_all(installer=script)
    install = next(command for command in runs.commands if "--install-update" in command)
    assert install[:5] == ["sudo", "-n", "-u", "rl-e2e-test", "--"] and "env" in install and "-i" in install
    assert "DISPLAY=:7" in install and "xvfb-run" not in install
    server = runner.display_server.commands[0]
    assert server[:5] == ["sudo", "-n", "-u", "rl-e2e-test", "--"] and "env" in server and "-i" in server
    assert not any(item.startswith("DISPLAY=") for item in server)
    assert server[server.index("Xvfb"):] == list(ci.VirtualDisplay.COMMAND)
    assert install[install.index("--install-manifest") + 1].endswith("install-manifest.json")
    assert "--update-only" in install
    assert any(command[:3] == ["sudo", "-n", "useradd"] for command in runs.commands)
    smokes = [command for command in runs.commands if any(item.endswith("RabbitLands.x86_64") for item in command)]
    assert len(smokes) == 2 and all(command[:4] == ["sudo", "-n", "-u", "rl-e2e-test"] for command in smokes)
    assert all("ELORIA_VRAM_SELF_TEST=1" in command for command in smokes)
    assert not any(item.startswith("DISPLAY=") for command in smokes for item in command)
    assert "--optimization-profile=human-testing" in smokes[1]
    steps = {step["step"]: step for step in receipt["steps"]}
    for name in ("updater-row", "install-started", "installed", "installed-files", "smoke-legacy",
                 "startup-legacy", "smoke-human-testing", "startup-human-testing", "recheck",
                 "download-sh-content", "download-sh-run"):
        assert steps[name]["ok"] is True, name
    assert steps["startup-human-testing"]["runtime"] == {"mode": "rust", "native_available": True}
    recheck = next(command for command in runs.commands
                   if "--update-only" in command and "--install-update" not in command)
    assert "--install-manifest" in recheck and "DISPLAY=:7" in recheck


def test_e2e_windows_runs_the_shipped_binaries_with_throwaway_user_dirs(repo, checkout, key, tmp_path):
    runner, runs, _ = e2e_scene(repo, checkout, key, tmp_path, "windows")
    receipt = runner.run_all()
    install = next(command for command in runs.commands if "--install-update" in command)
    assert install[0].endswith("RabbitLands-updater.exe") and "--install-manifest" in install
    assert not any("sudo" in command or "DISPLAY" in " ".join(command) for command in runs.commands)
    assert all(step["ok"] for step in receipt["steps"])


def test_e2e_fails_when_the_opt_in_profile_lacks_the_native_runtime(repo, checkout, key, tmp_path):
    runner, _, _ = e2e_scene(repo, checkout, key, tmp_path, "windows", native=False)
    with pytest.raises(ci.CiError) as error:
        runner.run_all()
    assert error.value.code == "e2e-startup-human-testing"
    assert runner.receipt["steps"][-1]["ok"] is False


def test_e2e_recheck_must_download_nothing(repo, checkout, key, tmp_path):
    runner, _, _ = e2e_scene(repo, checkout, key, tmp_path, "windows", recheck_downloads=1)
    with pytest.raises(ci.CiError) as error:
        runner.run_all()
    assert error.value.code == "e2e-recheck"


def test_e2e_refuses_a_shipped_updater_that_is_not_the_signed_row(repo, checkout, key, tmp_path):
    runner, _, _ = e2e_scene(repo, checkout, key, tmp_path, "windows")
    helper = tmp_path / "exec-windows/root/RabbitLands-updater.exe"
    helper.write_bytes(helper.read_bytes() + b"!")
    with pytest.raises(ci.CiError) as error:
        runner.run_all()
    assert error.value.code == "e2e-updater-row"


# --- build-content: the ci content leg ------------------------------------------------------------

CODELOAD = "https://codeload.github.com/rabbitlandsgame/rabbitlands-client/tar.gz/"


@pytest.fixture(autouse=True)
def no_source_download(monkeypatch):
    """No test streams a real source archive; the codeload fixture serves a local one."""
    import runner_source

    def refuse(url, timeout):
        raise AssertionError("tests never download: " + url)
    monkeypatch.setattr(runner_source, "urlopen", refuse)


@pytest.fixture
def ci_checkout(repo, tmp_path):
    """The content-ci job's checkout: the dispatched commit, on an origin branch of the client repository."""
    remote = tmp_path / "remote" / "rabbitlandsgame" / "rabbitlands-client.git"
    remote.parent.mkdir(parents=True)
    git(tmp_path, "clone", "-q", "--bare", str(repo.path), remote.as_posix())
    path = tmp_path / "ci-checkout"
    git(tmp_path, "clone", "-q", remote.as_posix(), str(path))
    git(path, "checkout", "-q", "--detach", repo.commit)
    return path


@pytest.fixture
def codeload(repo, monkeypatch):
    """GitHub's source archive of the commit, served to runner_source (git archive, no line-ending change)."""
    import runner_source
    archive = subprocess.run(["git", "-C", str(repo.path), "-c", "core.autocrlf=false", "archive", "--format=tar.gz",
                              f"--prefix=rabbitlands-client-{repo.commit}/", repo.commit],
                             capture_output=True, check=True).stdout
    requested = []

    def urlopen(url, timeout):
        requested.append(url)
        return io.BytesIO(archive)
    monkeypatch.setattr(runner_source, "urlopen", urlopen)
    return requested


class PoolSink:
    """GitHubSink as the pools see it: an accepted part is downloadable at its pool URL."""

    def __init__(self, http, publish=True):
        self.http, self.publish, self.accepted = http, publish, []
        self.uploaded_bytes = self.reused_bytes = 0

    def accept(self, path, row):
        import shared_release_assets
        data = Path(path).read_bytes()
        assert len(data) == row["size"] and sha(data) == row["sha256"] and Path(path).name == row["name"]
        self.accepted.append(dict(row))
        if self.publish:
            self.http.objects[shared_release_assets.download_url(r2.REPOSITORY, row["name"])] = data
        self.uploaded_bytes += row["size"]


class FakeContentLeg(ci.ContentLeg):
    """The ci leg with fake tools, graphics, native toolchain and GitHub. package() does what
    package_client does in runner mode: a --no-checkout worktree whose files runner_source
    streams from the commit's archive and checks blob by blob, then a qualified stage."""
    PREFLIGHT_BYTES = 0

    def __init__(self, *, identity, sink=None, package_code=0, pck=None, extra=None, **options):
        super().__init__(**options)
        self.identity, self.package_code, self.pck, self.extra = identity, package_code, pck, extra
        self.calls, self.argv, self.storage, self.environment = [], None, None, None
        self.pool_sink = sink if sink is not None else PoolSink(self.http)
        self.materialized = {}

    def install_tools(self, root):
        self.calls.append("tools")
        root.mkdir(parents=True)
        godot = root / "Godot_v4.7.2-stable"
        godot.write_bytes(b"editor")
        return {"godot": godot, "env": {"RL_TEST_TOOL_DATA": str(root / "data")}}

    def prepare_graphics(self, godot, check, root):
        self.calls.append("graphics")
        assert os.environ.get("RL_TEST_TOOL_DATA")  # Godot work runs inside the tool environment

    def prepare_native(self, native_cache, check, root):
        self.calls.append("native")
        assert not native_cache.exists()  # no native build from a cache
        return {"selected_commit": self.commit, "platform": self.platform}

    def package(self, argv, storage):
        import runner_source
        self.calls.append("package")
        self.argv, self.storage = list(argv), storage
        self.environment = {name: os.environ.get(name) for name in (ci.SIGNING_SECRET, "RL_TEST_TOOL_DATA")}
        build, output = (Path(argv[argv.index(flag) + 1]) for flag in ("--build-dir", "--out"))
        self.git("worktree", "add", "--detach", "--no-checkout", str(build), self.commit)
        runner_source.materialize(build, self.commit, self.git, storage)
        self.materialized = {path.relative_to(build).as_posix(): path.read_bytes()
                             for path in build.rglob("*") if path.is_file() and ".git" not in path.parts
                             and path.name != ".git"}
        if self.package_code:
            return self.package_code
        stage = make_stage(output, self.platform, self.identity, pck=self.pck, extra=self.extra)
        earlier = time.time_ns() - 60 * 10 ** 9
        os.utime(stage / ".eloria-package", ns=(earlier, earlier))
        logs = output / ".build" / "logs" / f"{self.platform}-{stage.name.split('-', 2)[2]}"
        logs.mkdir(parents=True)
        (logs / "optimization-proof.json").write_text(json.dumps({
            "status": "verified_before_signing", "commit": self.commit, "platform": self.platform}))
        for name in ("smoke.log", "smoke-human-testing.log"):
            (logs / name).write_text("RABBITLANDS_OPTIMIZATION_STARTUP {}\n")
        return 0

    def sink(self, rows):
        assert rows and all(row["name"] for row in rows)
        self.calls.append("sink")
        return self.pool_sink


def content_leg(repo, ci_checkout, key, tmp_path, platform="windows", *, dry_run=False, release_id=None,
                cls=None, **extra):
    if release_id is None:
        release_id = "0" if dry_run else "77"
    options = dict(platform=platform, commit=repo.commit, release_id=release_id,
                   dry_run=dry_run, repo=ci_checkout, work=tmp_path / "content-work",
                   out=tmp_path / f"content-{platform}", cache=tmp_path / "content-cache", http=FakeHttp(),
                   published=None, runner_temp=tmp_path, sleep=lambda seconds: None)
    options.update(extra)
    return (cls or FakeContentLeg)(identity=identity_of(repo, platform, key, tmp_path / "identity"), **options)


def flag(argv, name):
    return argv[argv.index(name) + 1]


def test_ci_reuse_requires_current_platform_and_partitioned_signed_rows(scene):
    package = next(p for p in scene.set["packages"] if p["id"].startswith("audio-"))
    previous = dict(scene.set, packages=[package])
    assert ci._pool_candidates(previous, "windows") == {}  # R2
    for part in package["parts"]:
        part["url"] = r2.github_pool_url(part["sha256"])
    assert ci._pool_candidates(previous, "windows") == {package["id"]: package}
    assert ci._pool_candidates(previous, "linux") == {}
    assert ci._pool_candidates(dict(previous, repository="other/owner"), "windows") == {}
    assert ci._pool_candidates(dict(previous, packages=[package, package]), "windows") == {}
    for changes in ({"id": "engine"}, {"id": "native-runtime"}, {"id": "client"},
                    {"id": "release-descriptor"}, {"feature": "music"}, {"codec": "zstd"},
                    {"parts": []}, {"size": package["size"] + 1}):
        assert ci._pool_candidates(dict(previous, packages=[dict(package, **changes)]), "windows") == {}
    for part in package["parts"]:
        part["url"] = r2.github_pool_url(part["sha256"], partitioned=False)
    assert ci._pool_candidates(previous, "windows") == {}


@pytest.mark.parametrize("state", ["present", "missing", "conflicting", "wrong-key"])
def test_runner_reuses_only_identical_signed_archives_after_building_the_stage(
        repo, ci_checkout, key, tmp_path, codeload, monkeypatch, state):
    import asset_packages
    import desktop_content
    identity = identity_of(repo, "linux", key, tmp_path / "old-id")
    old_stage = make_stage(tmp_path / "old", "linux", identity)
    old, objects = make_set(old_stage, "linux", identity, key.public, tmp_path / "old-parts", source="ci")
    release = {"repository": r2.REPOSITORY, "platform": "linux", "commit": fx.PARENT,
               "version": "prior", "packages": old["packages"]}
    signed = up.sign_envelope(r2.canonical_bytes(release), fx.rsa_key().private if state == "wrong-key" else key.private)
    audio = "app/assets/audio/howl.ogg"
    leg = content_leg(repo, ci_checkout, key, tmp_path / "next", "linux", published="auto",
                      extra={audio: b"OggS" + b"b" * 1000})
    leg.http.objects[desktop_content.GITHUB_LATEST + "RabbitLands-linux.json"] = signed
    leg.http.objects.update(objects)
    confirmed, packed = [], []
    original = asset_packages.write_payload

    def track(stage, files, output):
        packed.extend(f["path"] for f in files)
        return original(stage, files, output)

    def confirm(rows):
        assert not leg.pool_sink.accepted and rows and not confirmed
        assert all(len(objects[r["url"]]) == r["size"] and sha(objects[r["url"]]) == r["sha256"] for r in rows)
        confirmed.extend(rows)
        if state == "conflicting":
            raise ValueError("conflicting pool digest")
        if state == "missing":
            del leg.http.objects[rows[0]["url"]]
            return False
        assert state == "present"
        leg.pool_sink.reused_bytes = sum(row["size"] for row in rows)
        return True

    monkeypatch.setattr(asset_packages, "write_payload", track)
    leg.pool_sink.reuse = confirm
    if state == "conflicting":
        with pytest.raises(ValueError, match="conflicting pool digest"):
            leg.run()
        assert confirmed and not leg.pool_sink.accepted and not leg.out.exists()
        return
    record = leg.run()
    assert leg.calls == ["tools", "graphics", "native", "package", "sink"]
    now = json.loads((leg.out / "set.json").read_bytes())
    changed = ci.dry.changed_packages(now, release)
    assert {p["id"] for p in changed} == set(r2.REQUIRED_PACKAGES) | {asset_packages.package_id(audio)}
    expected = changed if state == "present" else now["packages"]
    assert record["reused_packages"] == len(now["packages"]) - len(expected)
    assert ("unchanged packages reused" in (leg.out / "summary.md").read_text()) == (state == "present")
    assert {r["name"] for r in leg.pool_sink.accepted} == ci.dry.part_names(expected)
    assert set(packed) == {f["path"] for p in expected for f in p["files"]}
    assert packed.count(audio) == (2 if state == "missing" else 1)
    assert bool(confirmed) == (state != "wrong-key")
    assert {url for method, url in leg.http.calls if method == "HEAD"} == {
        part["url"] for p in now["packages"] for part in p["parts"]}
    assert record["pool"]["bytes"] == record["pool"]["reused_bytes"] + record["pool"]["uploaded_bytes"]


def test_build_content_materializes_packages_packs_with_pool_urls_and_uploads_through_the_sink(
        repo, ci_checkout, key, tmp_path, codeload):
    import runner_release
    import shared_release_assets
    leg = content_leg(repo, ci_checkout, key, tmp_path)
    record = leg.run()
    assert leg.calls == ["tools", "graphics", "native", "package", "sink"]
    # the source came from the commit's archive, checked against its blobs
    assert codeload == [CODELOAD + repo.commit]
    assert leg.materialized["godot-client/data/notes.txt"] == b"release\n"
    assert leg.materialized["godot-client/data/update_public.pem"] == key.public
    # package_client: content only, with full qualification and no key anywhere
    argv = leg.argv
    for name in ("--no-client-updates", "--release-build", "--full-optimizations", "--prepared-world", "--no-zip",
                 "--no-fetch"):
        assert name in argv, name
    for name in ("--update-signing-key", "--installer", "--online-installer", "--shared-release-assets"):
        assert name not in argv, name
    assert flag(argv, "--distribution") == "github" and flag(argv, "--server") == ci.SERVER
    assert flag(argv, "--ref") == repo.commit and flag(argv, "--platform") == "windows"
    root = leg.work / f"content-windows-{repo.commit}"
    assert Path(flag(argv, "--build-dir")) == root / "source" and Path(flag(argv, "--out")) == root / "downloads"
    assert Path(flag(argv, "--update-public-key")).read_bytes() == key.public
    cache = ci.content_cache_dirs(leg.cache, "windows")
    assert Path(flag(argv, "--vram-cache")) == cache["assets"] / "vram"
    assert Path(flag(argv, "--world-preparation-cache")) == cache["world"]
    assert leg.environment == {ci.SIGNING_SECRET: None, "RL_TEST_TOOL_DATA": str(leg.work / "toolchain/data")}
    assert "RL_TEST_TOOL_DATA" not in os.environ  # restored afterwards
    # runner mode with an upload sink that refuses: package_client publishes nothing in this leg
    assert isinstance(leg.storage, runner_release.RunnerStorage)
    assert leg.storage.source == root / "source/godot-client" and leg.storage.previous_packages == {}
    keys = ci.content_cache_keys(ci.git_runner(ci_checkout), repo.commit, "windows")
    assert leg.storage.asset_cache.key == keys["asset_key"]
    with pytest.raises(ci.CiError) as error:
        leg.storage.sink.accept(tmp_path / "x", {})
    assert error.value.code == "package-upload"
    # content-P: the set (GitHub pool URLs), the record and the owner's summary, nothing else
    out = tmp_path / "content-windows"
    assert sorted(path.name for path in out.iterdir()) == ["set.json", "summary.md", "verified.json"]
    set_bytes = (out / "set.json").read_bytes()
    content_set = r2.parse_set_bytes(set_bytes)
    assert content_set["source"] == "ci" and content_set["commit"] == repo.commit
    assert content_set["builder"]["mode"] == "release" and content_set["builder"]["tools_dirty"] is False
    parts = {part["sha256"]: part for package in content_set["packages"] for part in package["parts"]}
    assert parts and all(part["url"] == r2.github_pool_url(digest) for digest, part in parts.items())
    assert not any(r2.is_ci_path(entry["path"]) for package in content_set["packages"] for entry in package["files"])
    # every distinct part went once through the sink, by its pool name, and is downloadable there
    accepted = leg.pool_sink.accepted
    assert sorted(row["sha256"] for row in accepted) == sorted(parts)
    for row in accepted:
        assert row == {"name": shared_release_assets.name(row["sha256"]), "size": parts[row["sha256"]]["size"],
                       "sha256": row["sha256"]}
    heads = [url for method, url in leg.http.calls if method == "HEAD"]
    assert sorted(heads) == sorted(part["url"] for part in parts.values())
    assert record == json.loads((out / "verified.json").read_text())
    assert record["kind"] == ci.CONTENT_KIND and record["source"] == "ci" and record["uploaded"] is True
    assert record["set_sha256"] == sha(set_bytes) and record["dry_run"] is False
    assert record["pool"]["parts"] == len(parts) and record["pool"]["uploaded_bytes"] == sum(
        part["size"] for part in parts.values())
    assert record["caches"]["asset_key"] == keys["asset_key"] and record["caches"]["world_key"] == keys["world_key"]
    assert "source: ci" in (out / "summary.md").read_text(encoding="ascii")
    for path in out.iterdir():
        data = path.read_bytes()
        assert b"PRIVATE KEY" not in data and ci.SIGNING_SECRET.encode() not in data, path.name
        assert str(tmp_path).encode() not in data and tmp_path.as_posix().encode() not in data, path.name
    # the local parts, the build worktree and the stage are released; the caches stay for the save steps
    assert not list((root / "content-pack/parts").glob("*.zip.part"))
    assert not (root / "source").exists() and not (root / "downloads" / content_set["version"]).exists()
    listing = git(ci_checkout, "worktree", "list", "--porcelain").splitlines()
    assert sum(line.startswith("worktree ") for line in listing) == 1  # the build worktree is unregistered
    assert (cache["assets"] / "state.json").is_file()


def test_a_ci_set_from_build_content_signs_with_github_pool_rows(repo, ci_checkout, key, tmp_path, codeload):
    content_leg(repo, ci_checkout, key, tmp_path).run()
    content = tmp_path / "content-windows"
    godot, template = tmp_path / "godot", tmp_path / "template"
    godot.write_bytes(b"editor")
    template.write_bytes(b"template")
    ci.executables(platform="windows", commit=repo.commit, repo=ci_checkout, godot=godot, template=template,
                   content_dir=content, out=tmp_path / "exec-windows", work=tmp_path / "exec-work",
                   run_godot=fake_godot([]), native_builder=fake_native(ci_checkout, "windows"),
                   engine_exporter=fake_engine, http=None, previous=None)
    inputs = {"windows": {"source": "ci", "set_sha256": "", "content": content, "exec": tmp_path / "exec-windows"}}
    result = ci.sign(commit=repo.commit, repo=ci_checkout, inputs=inputs, key_pem=key.private,
                     out=tmp_path / "envelopes", sequence=SEQUENCE)
    _, payload = rm.verify((tmp_path / "envelopes" / result["windows"]["manifest"]).read_bytes(), key.public)
    digest = sha((content / "set.json").read_bytes())
    assert payload["content"] == {"source": "ci", "set": {"sha256": digest}}  # a ci set is a CI artifact, not on R2
    assert payload["schema"] == 3 and result["windows"]["source"] == "ci"
    for package in payload["packages"]:
        for part in package["parts"]:
            assert part["url"] == r2.github_pool_url(part["sha256"]), package["id"]


def test_a_dry_run_builds_and_packs_but_sends_nothing_and_cannot_be_signed(repo, ci_checkout, key, tmp_path,
                                                                           codeload):
    class NoSink:
        def accept(self, path, row):
            pytest.fail("a dry run uploads nothing")
    leg = content_leg(repo, ci_checkout, key, tmp_path, dry_run=True, sink=NoSink())
    leg.sink = lambda rows: pytest.fail("a dry run opens no GitHub sink")
    record = leg.run()
    assert record["dry_run"] is True and record["uploaded"] is False and record["pool"]["uploaded_bytes"] == 0
    assert not [url for method, url in leg.http.calls if method == "HEAD"]
    root = tmp_path / "content-work" / f"content-windows-{repo.commit}"
    assert not list((root / "content-pack/parts").glob("*.zip.part"))  # released anyway
    assert "dry run" in (tmp_path / "content-windows/summary.md").read_text(encoding="ascii")
    content = tmp_path / "content-windows"
    digest = sha((content / "set.json").read_bytes())
    with pytest.raises(ci.CiError) as error:
        ci._check_ci_content(content, platform="windows", commit=repo.commit, set_sha256=digest)
    assert error.value.code == "ci-content"


def dry_api(monkeypatch, commit, files):
    """The cache contains no trusted metadata, only a pointer to this GitHub run."""
    import actions_release
    monkeypatch.setenv("GITHUB_REF", "refs/heads/develop")
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as archive:
        for name, value in files.items():
            archive.writestr(name, value)
    blob = data.getvalue()
    source = {"full_name": r2.REPOSITORY}
    run = {"id": 42, "run_attempt": 1, "path": actions_release.R2_WORKFLOW, "event": "workflow_dispatch",
           "status": "completed", "conclusion": "success", "head_sha": commit, "head_branch": "develop",
           "head_repository": source, "repository": source}
    item = {"name": "content-linux", "id": 7, "size_in_bytes": len(blob), "digest": "sha256:" + sha(blob),
            "expired": False, "workflow_run": {"id": 42, "head_sha": commit}}

    def api(path):
        return {"runs/42": ci._json_bytes(run), "artifacts/7/zip": blob,
                "runs/42/artifacts?name=content-linux": ci._json_bytes({"total_count": 1, "artifacts": [item]})}[path]
    monkeypatch.setattr(ci.dry, "_api", api)
    return run, item


def test_dry_run_provenance_checks_run_attempt_repository_branch_and_artifact(tmp_path, monkeypatch):
    import actions_release
    folder = tmp_path / "cache"
    ci._write(folder / ci.dry.MARKER, b'{"run":42,"attempt":1}')
    record = {"schema": 1, "dry_run": True, "uploaded": False, "source": "ci", "platform": "linux",
              "commit": fx.COMMIT, "set_bytes": 2, "set_sha256": sha(b"{}")}
    files = {"set.json": b"{}", "summary.md": b"dry", "verified.json": ci._json_bytes(record)}
    run, item = dry_api(monkeypatch, fx.COMMIT, files)

    def read():
        return ci.dry.read_artifact(folder, fx.COMMIT, actions_release.R2_WORKFLOW)

    assert read() == (b"{}", record, 42)
    for target, changes in (
            (run, {"id": 33, "run_attempt": 2, "path": "other.yml", "head_branch": "master",
                   "event": "pull_request", "head_sha": fx.PARENT, "status": "waiting", "conclusion": "failure",
                   "repository": None, "head_repository": {"full_name": "fork/client"}}),
            (item, {"expired": True, "name": "exec-linux", "size_in_bytes": 12, "digest": "sha256:" + "0" * 64,
                    "workflow_run": {"id": 3, "head_sha": fx.COMMIT}})):
        for field, bad in changes.items():
            with monkeypatch.context() as m:
                m.setitem(target, field, bad)
                with pytest.raises(ValueError):
                    read()
    for changed in ({"set.json": b"[]"}, {"../unexpected": b"no"},
                    {"verified.json": ci._json_bytes(dict(record, dry_run=False, uploaded=True))}):
        dry_api(monkeypatch, fx.COMMIT, {**files, **changed})
        with pytest.raises(ValueError):
            read()


def test_dry_run_caps_the_delta_and_frees_only_the_runner_copy(tmp_path, monkeypatch):
    import shared_release_assets as shared
    cache = tmp_path / "rabbitlands-content-cache"
    delta = cache / "qualified-linux"
    digest = sha(b"test")
    name = shared.name(digest)
    source = ci._write(tmp_path / "parts" / name, b"test")
    rows = [{"size": 4, "parts": [{"sha256": digest}]}]
    monkeypatch.setenv("GITHUB_RUN_ID", "42")
    monkeypatch.setenv("GITHUB_RUN_ATTEMPT", "1")
    monkeypatch.setattr(ci.dry, "MAX_DELTA", 3)
    assert not ci.dry.retain(delta, source.parent, rows) and not delta.exists()
    monkeypatch.setattr(ci.dry, "MAX_DELTA", 4)
    assert ci.dry.retain(delta, source.parent, rows)
    unrelated = ci._write(delta / "unrelated", b"leave alone")
    ci.dry.discard_restored_parts(cache, tmp_path / "another-runner")
    assert (delta / name).is_file()
    ci.dry.discard_restored_parts(cache, tmp_path)
    assert list(delta.iterdir()) == [unrelated] and source.read_bytes() == b"test"


def test_dry_run_api_outage_falls_back_to_the_full_build_in_the_same_job(
        repo, ci_checkout, key, tmp_path, codeload, monkeypatch):
    import shared_release_assets as shared
    cache = tmp_path / "rabbitlands-content-cache"
    delta = cache / "qualified-linux"
    ci._write(delta / ci.dry.MARKER, b'{"run":42,"attempt":1}')
    leftover = ci._write(delta / shared.name(sha(b"leftover")), b"leftover")
    leg = content_leg(repo, ci_checkout, key, tmp_path, "linux", cache=cache)

    def unavailable(path):
        assert path == "runs/42"
        raise subprocess.TimeoutExpired("gh", 90)

    monkeypatch.setattr(ci.dry, "_api", unavailable)
    assert leg.reuse() is None and not leg.out.exists() and not leg.calls
    # build-content is invoked with the very same work, output and cache paths.
    record = leg.run()
    assert not leftover.exists() and not (delta / ci.dry.MARKER).exists()
    assert record["uploaded"] is True and "dry_run_id" not in record
    assert leg.calls == ["tools", "graphics", "native", "package", "sink"]
    assert codeload == [CODELOAD + repo.commit]


def test_linux_dry_run_rechecks_the_delta_and_pool_before_signing(repo, ci_checkout, key, tmp_path,
                                                                  codeload, monkeypatch):
    monkeypatch.setenv("GITHUB_RUN_ID", "42")
    monkeypatch.setenv("GITHUB_RUN_ATTEMPT", "1")
    outputs = tmp_path / "outputs"
    monkeypatch.setenv("GITHUB_OUTPUT", str(outputs))
    # Produce a previous inventory with some identical packages.
    identity = identity_of(repo, "linux", key, tmp_path / "old-id")
    previous, old_parts = make_set(make_stage(tmp_path / "old", "linux", identity), "linux", identity,
                                   key.public, tmp_path / "old-parts", source="ci")
    # Even a byte-identical core must be packed and decoded again.
    import asset_packages
    import desktop_content
    signed = up.sign_envelope(r2.canonical_bytes(previous), key.private)
    dry = content_leg(repo, ci_checkout, key, tmp_path / "dry", "linux", dry_run=True, published="auto",
                      extra={"app/assets/audio/howl.ogg": b"OggSchanged"})
    dry.http.objects[desktop_content.GITHUB_LATEST + "RabbitLands-linux.json"] = signed
    packed = []
    original = asset_packages.write_payload

    def track(stage, rows, output):
        packed.extend(row["path"] for row in rows)
        return original(stage, rows, output)

    with monkeypatch.context() as m:
        m.setattr(asset_packages, "write_payload", track)
        evidence = dry.run()
    assert evidence["uploaded"] is False and "sink" not in dry.calls
    assert not [url for method, url in dry.http.calls if method == "HEAD"]
    assert evidence["reused_packages"] == evidence["pool"]["reused_bytes"] == evidence["pool"]["uploaded_bytes"] == 0
    assert b"pool checks deferred" in (dry.out / "summary.md").read_bytes()
    with pytest.raises(ci.CiError, match="ci-content"):
        ci._check_ci_content(dry.out, platform="linux", commit=repo.commit, set_sha256=evidence["set_sha256"])
    assert "retained=true" in outputs.read_text()
    files = {p.name: p.read_bytes() for p in dry.out.iterdir()}
    run, _ = dry_api(monkeypatch, repo.commit, files)
    packages = json.loads(files["set.json"])["packages"]
    delta = dry.cache / "qualified-linux"
    changed = ci.dry.changed_packages({"packages": packages}, previous)
    assert {p["id"] for p in changed} == set(r2.REQUIRED_PACKAGES) | {asset_packages.package_id("app/assets/audio/howl.ogg")}
    assert evidence["deferred_packages"] == len(packages) - len(changed) > 0
    assert sorted(packed) == sorted(f["path"] for p in changed for f in p["files"])
    assert {p.name for p in delta.iterdir()} == ci.dry.part_names(changed) | {ci.dry.MARKER}
    assert len(list(delta.glob("*.part"))) < evidence["pool"]["parts"]

    def release(name):
        leg = content_leg(repo, ci_checkout, key, tmp_path / name, "linux", cache=dry.cache, published=previous)
        leg.http.objects.update(old_parts)

        def reuse(rows):
            assert all(r["url"] in old_parts and sha(old_parts[r["url"]]) == r["sha256"] for r in rows)
            leg.pool_sink.reused_bytes = sum(row["size"] for row in rows)
            return True
        leg.pool_sink.reuse = reuse
        return leg

    # Poison the cache without changing its size. No upload can be attempted.
    path = next(delta.glob("*.part"))
    good = path.read_bytes()
    path.write_bytes(bytes([good[0] ^ 1]) + good[1:])
    invalid = release("damaged")
    assert invalid.reuse() is None and invalid.calls == [] and not invalid.out.exists()
    path.write_bytes(good)
    missing = release("missing")
    missing.pool_sink.reuse = lambda rows: False
    assert missing.reuse() is None and not missing.pool_sink.accepted and not missing.out.exists()

    def conflicting_digest(rows):
        raise ValueError("A completed shared download conflicts with its signed checksum.")

    conflict = release("conflict")
    conflict.pool_sink.reuse = conflicting_digest
    with pytest.raises(ValueError, match="conflicts"):
        conflict.reuse()
    assert not conflict.pool_sink.accepted and not conflict.out.exists()
    with monkeypatch.context() as m:
        m.setitem(run, "conclusion", "failure")
        invalid = release("failed")
        assert invalid.reuse() is None and not invalid.calls
    with monkeypatch.context() as m:
        changed = json.loads(files["set.json"])
        changed["qualification"]["smoke"] = ["legacy"]
        data = r2.canonical_bytes(changed)
        proof = dict(evidence, set_bytes=len(data), set_sha256=sha(data))
        dry_api(m, repo.commit, {**files, "set.json": data, "verified.json": ci._json_bytes(proof)})
        invalid = release("incomplete-qualification")
        assert invalid.reuse() is None and not invalid.calls
    real = release("real")
    result = real.reuse()
    assert real.calls == ["sink"] and codeload == [CODELOAD + repo.commit]
    assert result["dry_run_id"] == 42 and result["uploaded"] is True and result["dry_run"] is False
    assert result["set_sha256"] == sha(files["set.json"]) and (real.out / "set.json").read_bytes() == files["set.json"]
    assert result["pool"]["reused_bytes"] and result["pool"]["uploaded_bytes"]
    assert result["pool"]["bytes"] == result["pool"]["reused_bytes"] + result["pool"]["uploaded_bytes"]
    assert len([url for method, url in real.http.calls if method == "HEAD"]) == evidence["pool"]["parts"]
    assert ci._check_ci_content(real.out, platform="linux", commit=repo.commit,
                                set_sha256=result["set_sha256"]) == result
    assert {"client", "release-descriptor"} <= {p["id"] for p in result["verified_packages"]}
    # The normal executable job still supplies its own fresh engine and runtime.
    godot, template = tmp_path / "godot-linux", tmp_path / "template-linux"
    godot.write_bytes(b"editor")
    template.write_bytes(b"template")
    binaries = tmp_path / "exec-linux"
    ci.executables(platform="linux", commit=repo.commit, repo=ci_checkout, godot=godot, template=template,
                   content_dir=real.out, out=binaries, work=tmp_path / "exec-work",
                   run_godot=fake_godot([]), native_builder=fake_native(ci_checkout, "linux"),
                   engine_exporter=fake_engine, http=None, previous=None)
    signed = ci.sign(commit=repo.commit, repo=ci_checkout, key_pem=key.private, out=tmp_path / "envelopes",
                     inputs={"linux": {"source": "ci", "content": real.out, "exec": binaries}}, sequence=SEQUENCE)
    _, release_data = rm.verify((tmp_path / "envelopes" / signed["linux"]["manifest"]).read_bytes(), key.public)
    assert release_data["content"]["set"]["sha256"] == sha(files["set.json"])
    with pytest.raises(ci.CiError, match="arguments"):
        content_leg(repo, ci_checkout, key, tmp_path / "bad", "linux", dry_run=True).reuse()
    with pytest.raises(ci.CiError, match="arguments"):
        content_leg(repo, ci_checkout, key, tmp_path / "win", "windows").reuse()


def test_sign_takes_a_ci_set_only_as_build_content_left_it(repo, checkout, key, tmp_path):
    identity = identity_of(repo, "windows", key, tmp_path)
    stage = make_stage(tmp_path / "local-ci", "windows", identity)
    ci_set, _ = make_set(stage, "windows", identity, key.public, tmp_path / "pack-ci", source="ci")
    record, _, _, content = run_executables(repo, checkout, key, tmp_path, set_override=ci_set)
    digest = sha((content / "set.json").read_bytes())
    good = {"kind": ci.CONTENT_KIND, "source": "ci", "platform": "windows", "commit": repo.commit,
            "set_sha256": digest, "uploaded": True}
    inputs = {"windows": {"source": "ci", "set_sha256": "", "content": content, "exec": tmp_path / "exec-windows"}}
    for index, verified in enumerate((None, dict(good, uploaded=False), dict(good, set_sha256="0" * 64),
                                      dict(good, source="r2"), dict(good, commit=repo.reader),
                                      dict(good, platform="linux"), dict(good, kind="other"))):
        (content / "verified.json").unlink(missing_ok=True)
        if verified is not None:
            (content / "verified.json").write_text(json.dumps(verified))
        with pytest.raises(ci.CiError) as error:
            ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=key.private,
                    out=tmp_path / f"o{index}", sequence=SEQUENCE)
        assert error.value.code == "ci-content" and not (tmp_path / f"o{index}").exists()
    (content / "verified.json").write_text(json.dumps(good))
    result = ci.sign(commit=repo.commit, repo=checkout, inputs=inputs, key_pem=key.private, out=tmp_path / "ok",
                     sequence=SEQUENCE)
    assert result["windows"]["source"] == "ci" and result["windows"]["set_sha256"] == digest


def test_build_content_refuses_before_any_work(repo, ci_checkout, key, tmp_path, monkeypatch):
    def refused(code, **changes):
        leg = content_leg(repo, ci_checkout, key, tmp_path, **changes)
        with pytest.raises(ci.CiError) as error:
            leg.run()
        assert error.value.code == code
        assert leg.calls == [] and not (tmp_path / "content-work").exists()
    refused("arguments", release_id="0")                      # a real run names its draft
    refused("arguments", dry_run=True, release_id="5")        # a dry run has none
    refused("arguments", release_id="-1")
    refused("arguments", commit="ABC")
    refused("location", work=ci_checkout / "work")
    refused("location", cache=ci_checkout / "cache")
    refused("location", work=tmp_path)                        # a folder that holds the checkout
    (tmp_path / "busy").mkdir()
    (tmp_path / "busy/old.json").write_text("{}")
    refused("out-not-empty", out=tmp_path / "busy")
    # a native build that came from anywhere but this run (a cache) is refused before any tool runs
    stale = content_leg(repo, ci_checkout, key, tmp_path / "native")
    (stale.work / "native-cache" / "windows").mkdir(parents=True)
    with pytest.raises(ci.CiError) as error:
        stale.run()
    assert error.value.code == "native-cache" and stale.calls == []
    monkeypatch.setenv(ci.SIGNING_SECRET, key.private.decode())
    refused("signing-key-present")
    assert os.environ[ci.SIGNING_SECRET]  # refused, not consumed: this leg never touches the key


def test_build_content_fails_on_a_failed_package_and_on_parts_the_pools_do_not_serve(
        repo, ci_checkout, key, tmp_path, codeload):
    leg = content_leg(repo, ci_checkout, key, tmp_path / "a", package_code=1)
    with pytest.raises(ci.CiError) as error:
        leg.run()
    assert error.value.code == "package" and "sink" not in leg.calls

    class Broken(FakeContentLeg):
        def package(self, argv, storage):
            raise RuntimeError("FAILED: export")  # package_client.PackageError is a RuntimeError
    broken = content_leg(repo, ci_checkout, key, tmp_path / "b", cls=Broken)
    with pytest.raises(ci.CiError) as error:
        broken.run()
    assert error.value.code == "package"
    delays = []
    silent = content_leg(repo, ci_checkout, key, tmp_path / "c", sleep=delays.append)
    silent.pool_sink.publish = False
    with pytest.raises(ci.CiError) as error:
        silent.run()
    assert error.value.code == "pool-missing" and delays == list(ci.POOL_CONFIRM_DELAYS[1:])
    assert not (tmp_path / "c/content-windows/verified.json").exists()

    class ShortPool(PoolSink):  # the pool answers 200, but not with the part's exact length
        def accept(self, path, row):
            super().accept(path, row)
            url = r2.github_pool_url(row["sha256"])
            self.http.objects[url] = self.http.objects[url][:-1]
    short = content_leg(repo, ci_checkout, key, tmp_path / "d")
    short.pool_sink = ShortPool(short.http)
    with pytest.raises(ci.CiError) as error:
        short.run()
    assert error.value.code == "pool-missing"
    assert not (tmp_path / "d/content-windows/verified.json").exists()


def test_build_content_cleans_up_only_its_own_build(repo, ci_checkout, key, tmp_path, codeload):
    class Moved(FakeContentLeg):  # the build root's owner record names another build by cleanup time
        def package(self, argv, storage):
            code = super().package(argv, storage)
            (storage.root / ".runner-release.json").write_text(json.dumps(
                {"repository": r2.REPOSITORY, "commit": repo.reader}))
            return code
    leg = content_leg(repo, ci_checkout, key, tmp_path, cls=Moved)
    with pytest.raises(ci.CiError) as error:
        leg.run()
    assert error.value.code == "cleanup"
    root = leg.work / f"content-windows-{repo.commit}"
    assert (root / "source").is_dir()  # nothing was removed
    assert [path for path in (root / "downloads").iterdir() if (path / ".eloria-package").is_file()]


def test_build_content_refuses_a_stage_that_is_not_the_commits_build(repo, ci_checkout, key, tmp_path, codeload):
    leg = content_leg(repo, ci_checkout, key, tmp_path / "descriptor")
    leg.identity = dict(leg.identity, release_build=False)  # the stage package_client left names another build
    with pytest.raises(ci.CiError) as error:
        leg.run()
    assert error.value.code == "descriptor" and "sink" not in leg.calls
    identity = identity_of(repo, "windows", key, tmp_path / "pck-identity")
    other = content_leg(repo, ci_checkout, key, tmp_path / "pck", pck=core_pck(dict(identity, commit=fx.PARENT)))
    with pytest.raises(ci.CiError) as error:
        other.run()
    assert error.value.code == "pck-identity" and "sink" not in other.calls
    evil = content_leg(repo, ci_checkout, key, tmp_path / "ext", pck=core_pck(
        identity, [ci.RUNTIME_DESCRIPTOR, "res://addons/evil/evil.gdextension"]))
    with pytest.raises(ci.CiError) as error:
        evil.run()
    assert error.value.code == "pck-extension-list"


def test_build_content_checks_the_split_layout_of_its_stage(repo, ci_checkout, key, tmp_path, codeload, monkeypatch):
    import desktop_content
    identity = identity_of(repo, "windows", key, tmp_path / "identity")
    core, files = split_layout(identity, SPLIT_PACKS)
    leg = content_leg(repo, ci_checkout, key, tmp_path / "good", pck=core, extra=files)
    record = leg.run()
    assert record["core_pck"]["layout"]["split"] is True
    assert sorted(record["core_pck"]["content_packs_checked"]) == ["packs/audio.pck", "packs/video.pck"]
    core, files = split_layout(identity, {"audio": {SOUND: b"s", "src/app/evil.gd": b"extends Node\n"}})
    evil = content_leg(repo, ci_checkout, key, tmp_path / "evil", pck=core, extra=files)
    with pytest.raises(r2.DesktopR2Error) as error:
        evil.run()
    assert error.value.code == "pck-content-pack" and "sink" not in evil.calls
    # the leg checks the stage itself, not only through desktop_content.pack's own layout check
    monkeypatch.setattr(desktop_content, "read_pck_layout", lambda stage, rows: {
        "split": True, "packs": 1, "bytes": 0, "features": []})
    again = content_leg(repo, ci_checkout, key, tmp_path / "evil-again", pck=core, extra=files)
    with pytest.raises(r2.DesktopR2Error) as error:
        again.run()
    assert error.value.code == "pck-content-pack" and "sink" not in again.calls


@pytest.mark.parametrize("url_for", [
    lambda digest: r2.part_url(digest),                                # an R2 row in a ci set
    lambda digest: r2.github_pool_url(digest, partitioned=False),      # the legacy pool: not where GitHubSink puts it
    lambda digest: r2.github_pool_url("0" * 64),                       # another part's name
])
def test_pool_rows_are_exactly_where_github_sink_stores_them(tmp_path, url_for):
    import shared_release_assets
    digest = sha(b"part")
    parts = tmp_path / "parts"
    parts.mkdir()
    (parts / shared_release_assets.name(digest)).write_bytes(b"part")
    row = {"url": r2.github_pool_url(digest), "size": 4, "sha256": digest}
    leg = ci.ContentLeg(platform="linux", commit=fx.COMMIT, release_id=1, dry_run=False, repo=tmp_path / "r",
                        work=tmp_path / "w", out=tmp_path / "o", cache=tmp_path / "c", http=FakeHttp())
    assert leg._pool_rows({"packages": [{"parts": [row]}, {"parts": [dict(row)]}]}, parts) == [
        {"name": shared_release_assets.name(digest), "size": 4, "sha256": digest, "url": row["url"]}]
    with pytest.raises(ci.CiError) as error:
        leg._pool_rows({"packages": [{"parts": [dict(row, url=url_for(digest))]}]}, parts)
    assert error.value.code == "pool-url"
    with pytest.raises(ci.CiError) as error:  # one pool name, two sizes
        leg._pool_rows({"packages": [{"parts": [row]}, {"parts": [dict(row, size=5)]}]}, parts)
    assert error.value.code == "pool-url"
    with pytest.raises(ci.CiError) as error:
        leg._pool_rows({"packages": [{"parts": [dict(row, size=5)]}]}, parts)
    assert error.value.code == "local-part"


def test_default_seams_are_the_hosted_builds_tools(monkeypatch, tmp_path):
    import package_client
    import runner_release
    import setup_runner_tools
    seen = {}
    monkeypatch.setattr(runner_release, "GitHubSink",
                        lambda release_id, expected: seen.setdefault("sink", (release_id, list(expected))))
    monkeypatch.setattr(package_client, "main", lambda argv, storage: seen.setdefault("main", (argv, storage)) and 0)
    monkeypatch.setattr(setup_runner_tools, "install",
                        lambda platform, root, installers=True: seen.setdefault("tools", (platform, root, installers)))
    leg = ci.ContentLeg(platform="linux", commit=fx.COMMIT, release_id=12, dry_run=False, repo=tmp_path / "repo",
                        work=tmp_path / "w", out=tmp_path / "o", cache=tmp_path / "c", http=FakeHttp())
    leg.sink([{"name": "part"}])
    leg.package(["--platform", "linux"], "storage")
    leg.install_tools(tmp_path / "t")
    assert seen == {"sink": (12, ["part"]), "main": (["--platform", "linux"], "storage"),
                    "tools": ("linux", tmp_path / "t", False)}  # no Inno: this leg builds no installer
    source = inspect.getsource(ci.ContentLeg)
    assert "update-signing-key" not in source and "SIGNING_SECRET in os.environ" in source


def test_content_cache_keys_are_exact_and_follow_their_inputs(tmp_path):
    repository = tmp_path / "keys"
    git(tmp_path, "init", "-q", "-b", "develop", str(repository))
    base = fx.commit_tree(repository, {"godot-client/assets/ui/icon.png": b"png",
                                       "godot-client/src/world/terrain.gd": b"extends Node\n",
                                       "godot-client/src/ui/hud.gd": b"extends Node\n",
                                       "godot-client/tools/package_client.py": b"# tools\n",
                                       "godot-client/tests/test_x.py": b"# test\n"}, "base")
    run = ci.git_runner(repository)
    keys = ci.content_cache_keys(run, base, "windows")
    assert keys == ci.content_cache_keys(run, base, "windows")  # deterministic
    assert keys["asset_key"].startswith("rl-desktop-ci-rl-assets-v1-windows-")  # never desktop-release.yml's keys
    assert keys["world_key"].startswith("rl-desktop-ci-world-v1-windows-")
    assert ci.content_cache_keys(run, base, "linux") != keys
    changes = {"ui": ({"godot-client/src/ui/hud.gd": b"extends Control\n"}, False, False),
               "test": ({"godot-client/tests/test_x.py": b"# other\n"}, False, False),
               "world": ({"godot-client/src/world/terrain.gd": b"extends Node3D\n"}, False, True),
               "asset": ({"godot-client/assets/ui/icon.png": b"png2"}, True, True),
               "tool": ({"godot-client/tools/package_client.py": b"# tools 2\n"}, True, True)}
    previous = keys
    for name, (files, asset_changes, world_changes) in changes.items():
        commit = fx.commit_tree(repository, files, name)
        current = ci.content_cache_keys(run, commit, "windows")
        assert (current["asset_key"] != previous["asset_key"]) == asset_changes, name
        assert (current["world_key"] != previous["world_key"]) == world_changes, name
        previous = current
    with pytest.raises(ci.CiError):
        ci.content_cache_keys(run, "HEAD", "windows")
    expected = {"assets": Path("cache/assets-linux"), "world": Path("cache/world")}
    assert ci.content_cache_dirs(Path("cache"), "linux") == expected


def test_cli_build_content_needs_the_dispatched_workflow_and_cache_keys_go_to_outputs(tmp_path, monkeypatch,
                                                                                      capsys):
    for name in ("GITHUB_ACTIONS", "GITHUB_REPOSITORY", "GITHUB_REF", "GITHUB_EVENT_NAME", "GITHUB_WORKFLOW_REF"):
        monkeypatch.delenv(name, raising=False)
    code = ci.main(["build-content", "--platform", "linux", "--commit", "a" * 40, "--release-id", "0",
                    "--dry-run", "true", "--cache", str(tmp_path / "c"), "--work", str(tmp_path / "w"),
                    "--out", str(tmp_path / "o")])
    assert code == 1 and "master or develop" in capsys.readouterr().err
    assert not (tmp_path / "w").exists() and not (tmp_path / "o").exists()
    outputs = tmp_path / "outputs"
    monkeypatch.setenv("GITHUB_OUTPUT", str(outputs))
    head = ci.git_runner(ci.REPO)("rev-parse", "HEAD").strip()
    assert ci.main(["content-cache-key", "--platform", "linux", "--commit", head]) == 0
    values = dict(line.split("=", 1) for line in outputs.read_text().splitlines())
    assert values == ci.content_cache_keys(ci.git_runner(ci.REPO), head, "linux")


# --- Artifacts and the CLI -------------------------------------------------------------------------

def test_artifact_digest_detects_changed_extra_and_missing_files(tmp_path):
    folder = tmp_path / "content-windows"
    (folder / "sub").mkdir(parents=True)
    (folder / "set.json").write_bytes(b"{}")
    (folder / "sub/verified.json").write_bytes(b"[]")
    digest = ci.tree_digest(folder)
    assert ci.check_artifact(folder, digest) == digest
    (folder / "extra").write_bytes(b"")
    with pytest.raises(ci.CiError):
        ci.check_artifact(folder, digest)
    (folder / "extra").unlink()
    (folder / "set.json").write_bytes(b"{ }")
    with pytest.raises(ci.CiError):
        ci.check_artifact(folder, digest)


def test_artifact_digest_orders_rows_by_path_text_on_every_system(tmp_path):
    """A Windows producer and an ubuntu consumer must agree. Windows sorts Path objects
    case-insensitively and by component; the digest orders rows by the POSIX path string."""
    folder = tmp_path / "exec-windows"
    names = ["root/README.txt", "root/RabbitLands.bat", "root/rabbitlands-icon.ico", "sub-y", "sub/x"]
    for index, name in enumerate(names):
        (folder / name).parent.mkdir(parents=True, exist_ok=True)
        (folder / name).write_bytes(bytes([index]))
    rows = [[name, 1, sha(bytes([index]))] for index, name in enumerate(names)]
    assert sorted(rows) == rows  # the names above are already in path-text order
    assert ci.tree_digest(folder) == sha(r2.canonical_bytes(rows))


def test_cli_refusals_exit_2_and_print_no_key(tmp_path, monkeypatch, capsys, key):
    monkeypatch.setenv(ci.SIGNING_SECRET, key.private.decode())
    code = ci.main(["sign", "--commit", "0" * 40, "--windows-source", "r2", "--windows-set-sha256", "a" * 64,
                    "--windows-content", str(tmp_path), "--windows-exec", str(tmp_path), "--out", str(tmp_path / "o")])
    output = capsys.readouterr()
    assert code == 2 and "PRIVATE" not in output.out + output.err and ci.SIGNING_SECRET not in os.environ
    assert ci.main(["artifact-digest", "--dir", str(tmp_path), "--expect", "0" * 64]) == 2
    assert ci.main(["artifact-digest", "--dir", str(tmp_path), "--expect", ""]) == 2
    assert ci.main(["artifact-digest", "--dir", str(tmp_path)]) == 0


def test_source_is_ascii_without_machine_paths_or_r2_writes():
    text = "".join((TOOLS / name).read_bytes().decode("ascii")
                   for name in ("desktop_release_ci.py", "desktop_dry_run.py"))
    for needle in ("C:/", "C:\\", "/Users/", "scratchpad", "AppData/Local/Temp", "put_object", "delete_object",
                   "boto3", "load_r2_config", "r2-upload"):
        assert needle not in text, needle
    assert subprocess.run(["git", "--version"], capture_output=True).returncode == 0
