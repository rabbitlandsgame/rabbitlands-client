"""Manual real-binary Ubuntu 20.04/22.04 compatibility and updater checks.

Prepare with the supported local editor and Linux release template, then run
--run inside each test.Dockerfile image with the prepared folder at /checks.
Only the fixture's transport redirects signed release URLs to localhost. The
production verifier, installation, handoff and launch code stay unchanged.
"""
from __future__ import annotations
import argparse
import base64
import ctypes
import functools
import hashlib
import http.server
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import threading
import time


GAME = '''extends Node
func _ready() -> void:
    Engine.max_fps = 30
    var extension := OS.get_executable_path().get_base_dir().path_join("bin/client_runtime/client_runtime.gdextension")
    var status := GDExtensionManager.load_extension(extension)
    if status != GDExtensionManager.LOAD_STATUS_OK and status != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
        push_error("NATIVE_LOAD_FAILED: %d" % status)
        get_tree().quit(11)
        return
    if not ClassDB.can_instantiate("RabbitLandsClientRuntime"):
        get_tree().quit(12)
        return
    var runtime = ClassDB.instantiate("RabbitLandsClientRuntime")
    var file := FileAccess.open(OS.get_environment("RL_TEST_GAME_PROOF"), FileAccess.WRITE)
    file.store_string(JSON.stringify({"display": DisplayServer.get_name(),
        "renderer": RenderingServer.get_current_rendering_method(), "gpu": RenderingServer.get_video_adapter_name(),
        "native": runtime.get_class(), "args": Array(OS.get_cmdline_user_args())}))
    file.close()
    print("NATIVE_GAME_STARTED")
    await get_tree().create_timer(0.2).timeout
    get_tree().quit(int(OS.get_environment("RL_TEST_GAME_EXIT")))
'''


def prepare(args):
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding, rsa
    client = Path(__file__).resolve().parents[1]
    sys.path.insert(0, str(client / "tools"))
    import asset_packages
    import client_release
    import desktop_helpers
    import release_manifest
    import shared_release_assets
    from linux_download_helper import bootstrap_script
    out = args.prepare.resolve()
    if out.exists():
        raise ValueError("Preparation output must be a new directory")
    out.mkdir(parents=True)
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    public = key.public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo).decode()
    identity = dict(schema=1, platform="linux", repository="rabbitlandsgame/rabbitlands-client", distribution="github", public_key=public)
    appdata = out / "editor-profile"
    env = dict(os.environ, APPDATA=str(appdata), LOCALAPPDATA=str(appdata))
    def run_godot(godot, options, log, timeout):
        result = subprocess.run([str(godot), *map(str, options)], env=env, capture_output=True, text=True, timeout=timeout)
        Path(log).parent.mkdir(parents=True, exist_ok=True)
        Path(log).write_text(result.stdout + result.stderr, encoding="utf-8")
        if result.returncode or "SCRIPT ERROR" in result.stdout + result.stderr:
            raise RuntimeError(Path(log).read_text(encoding="utf-8"))
    game = out / "game-project"
    game.mkdir()
    (game / "project.godot").write_text('config_version=5\n[application]\nconfig/name="RL compatibility test"\nrun/main_scene="res://main.tscn"\n'
        '[display]\nwindow/size/viewport_width=440\nwindow/size/viewport_height=100\n'
        '[rendering]\nrenderer/rendering_method="gl_compatibility"\n[audio]\ndriver/driver="Dummy"\n')
    (game / "main.tscn").write_text('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://game.gd" id="1"]\n'
        '[node name="Game" type="Node"]\nscript=ExtResource("1")\n')
    (game / "game.gd").write_text(GAME)
    (game / "export_presets.cfg").write_text('[preset.0]\nname="Linux"\nplatform="Linux"\nexport_filter="all_resources"\n'
        '[preset.0.options]\ncustom_template/release=' + json.dumps(args.template.resolve().as_posix()) + '\nbinary_format/embed_pck=false\n')
    exported = out / "game-export"
    exported.mkdir()
    run_godot(args.godot, ["--headless", "--path", game, "--import"], out / "game-import.log", 120)
    run_godot(args.godot, ["--headless", "--path", game, "--export-release", "Linux", exported / "RabbitLands.x86_64"], out / "game-export.log", 120)
    helper = out / "helpers"
    project = out / "helper-project"
    def fixture_export(godot, options, log, timeout):
        (project / "fixture_transport.gd").write_text('extends "res://src/updates/update_transport.gd"\n'
            'func fetch(url: String, path := "", limit := Release.MAX_MANIFEST_BYTES) -> Dictionary:\n'
            '\treturn await super.fetch(OS.get_environment("RL_TEST_ENDPOINT") + "/" + url.get_file(), path, limit)\n')
        (project / "fixture_launcher.gd").write_text('extends "res://src/updates/launcher.gd"\n'
            'func _new_transport() -> Node:\n\treturn load("res://fixture_transport.gd").new()\n')
        scene = project / "main.tscn"
        scene.write_text(scene.read_text().replace('path="res://src/updates/launcher.gd"', 'path="res://fixture_launcher.gd"'))
        run_godot(godot, options, log, timeout)
    desktop_helpers.export_into(helper, client, identity, platform="linux", godot=args.godot,
        run_godot=fixture_export, project=project, work=out / "helper-export", template=args.template,
        template_choice="official")
    helper_bytes = (helper / "RabbitLands-updater.x86_64").read_bytes()
    helper_hash = hashlib.sha256(helper_bytes).hexdigest()
    served = out / "served"
    served.mkdir()
    rows = {}
    for kind in ("updater", "uninstall"):
        name = shared_release_assets.name(helper_hash, kind, "x86_64")
        (served / name).write_bytes(helper_bytes)
        rows[kind] = dict(url=shared_release_assets.base(identity["repository"]) + "/" + name, size=len(helper_bytes), sha256=helper_hash)
    for letter in ("a", "b"):
        commit = letter * 40
        metadata = dict(identity, commit=commit, ancestors=["a" * 40, commit], release_build=True)
        stage = out / ("RabbitLands-Linux-test-" + letter)
        app = stage / "app"
        shutil.copytree(exported, app)
        shutil.copytree(args.native, app / "bin/client_runtime")
        (app / "client-release.json").write_text(json.dumps(metadata))
        (stage / "eloria-assets").mkdir()
        (stage / "eloria-assets/world.json").write_text(json.dumps({"revision": letter}))
        base = f'https://github.com/{identity["repository"]}/releases/download/client-{commit}'
        packages = asset_packages.build(stage, base)
        for package in packages:
            for part in package["parts"]:
                name = part["url"].rsplit("/", 1)[1]
                shutil.copyfile(out / name, served / name)
        release = release_manifest.release_payload(schema=2, repository=identity["repository"], commit=commit,
            ancestors=metadata["ancestors"], platform="linux", version=stage.name, packages=packages, helpers=rows,
            launch_args=["--server=test.invalid", "--port=2001"], capabilities=release_manifest.folder_capabilities(client))
        raw = json.dumps(release, separators=(",", ":")).encode()
        envelope = dict(payload=base64.b64encode(raw).decode(), signature=base64.b64encode(key.sign(raw, padding.PKCS1v15(), hashes.SHA256())).decode())
        (out / ("release-" + letter + ".json")).write_text(json.dumps(envelope))
        if letter == "a":
            (out / "download.sh").write_text(bootstrap_script(rows["updater"], envelope), newline="\n")
    if args.old_native:
        shutil.copyfile(args.old_native, out / "incompatible-runtime.so")
    shutil.copyfile(__file__, out / "run-checks.py")
    print("Prepared real Linux engine, helper, signed install/update fixtures and native library:", out)


def run_checks(root):
    root = root.resolve()
    result = {"os": Path("/etc/os-release").read_text(), "glibc": os.confstr("CS_GNU_LIBC_VERSION"), "checks": {}}
    old = root / "incompatible-runtime.so"
    if old.exists():
        old_run = subprocess.run([sys.executable, "-c", "import ctypes,sys;ctypes.CDLL(sys.argv[1])", str(old)], capture_output=True, text=True)
        assert old_run.returncode != 0 and "GLIBC_2." in old_run.stderr, old_run.stderr
        result["checks"]["published_library_rejected"] = old_run.stderr.strip()
    library = root / "RabbitLands-Linux-test-a/app/bin/client_runtime/client_runtime.so"
    ctypes.CDLL(str(library))
    result["checks"]["rebuilt_library_loads"] = True
    home = root / "test-home"
    home.mkdir()
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home / "data"), XDG_CONFIG_HOME=str(home / "config"),
               GODOT_SILENCE_ROOT_WARNING="1", RL_TEST_GAME_PROOF=str(root / "game-proof.json"))
    served = root / "served"
    requests = []
    class Handler(http.server.SimpleHTTPRequestHandler):
        def do_GET(self):
            requests.append(self.path)
            super().do_GET()
        def log_message(self, *_args):
            pass
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=str(served)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env["RL_TEST_ENDPOINT"] = "http://127.0.0.1:%d" % server.server_port
    install = root / "Games with spaces ' $() ;" / "RabbitLands"
    install.parent.mkdir()
    temporary = root / "installer-temporary"
    temporary.mkdir()
    updater = temporary / "updater"
    shutil.copyfile(root / "helpers/RabbitLands-updater.x86_64", updater)
    updater.chmod(0o700)
    # No display: updater-only fresh installation and self-replacement must work.
    env.pop("DISPLAY", None)
    env.pop("WAYLAND_DISPLAY", None)
    def execute(command, label, environment=env, timeout=120):
        completed = subprocess.run(command, env=environment, capture_output=True, text=True, timeout=timeout)
        (root / (label + ".log")).write_text(completed.stdout + completed.stderr)
        return completed
    log = root / "install.log"
    with log.open("w") as output:
        parent = subprocess.Popen([str(updater), "--headless", "--", "--root", str(install),
            "--install-update", "--update-only", "--install-manifest", str(root / "release-a.json")],
            cwd=str(temporary), env=env, stdout=output, stderr=subprocess.STDOUT)
        assert parent.wait(timeout=60) == 0, log.read_text()
        shutil.rmtree(temporary)
        deadline = time.monotonic() + 90
        while not (install / "RabbitLands.sh").exists() or (install / ".eloria-launcher-lock").exists():
            assert time.monotonic() < deadline, log.read_text()
            time.sleep(0.1)
    assert "ERROR:" not in log.read_text(), log.read_text()
    for name in ("RabbitLands.sh", "RabbitLands-debug.sh", "RabbitLands-compatibility.sh", "RabbitLands-safe-mode.sh"):
        assert os.access(install / name, os.X_OK), name
    result["checks"]["headless_fresh_install_handoff_and_launchers"] = True
    helper = install / "RabbitLands-updater.x86_64"
    changed = execute([str(helper), "--headless", "--", "--root", str(install), "--update-only",
                       "--install-manifest", str(root / "release-b.json")], "update")
    assert changed.returncode == 0 and "ERROR:" not in changed.stdout + changed.stderr, changed.stdout + changed.stderr
    assert json.loads((install / "app/client-release.json").read_text())["commit"] == "b" * 40
    result["checks"]["signed_update_without_display"] = True
    graphical = execute(["xvfb-run", "-a", "-s", "-screen 0 800x600x24", "sh", str(install / "RabbitLands-compatibility.sh")], "graphical")
    assert graphical.returncode == 0, graphical.stdout + graphical.stderr
    proof = json.loads((root / "game-proof.json").read_text())
    assert proof["display"] != "headless" and proof["renderer"] == "gl_compatibility" and proof["native"] == "RabbitLandsClientRuntime", proof
    assert "--graphical-game" not in proof["args"] and "--client-compatibility" in proof["args"], proof
    result["checks"]["terminal_updater_graphical_native_game"] = proof
    failing = execute(["sh", str(install / "RabbitLands-compatibility.sh")], "no-display-game")
    early_log = install / "eloria-compatibility-startup.log"
    assert failing.returncode != 0 and early_log.is_file() and early_log.stat().st_size, failing.stdout + failing.stderr
    result["checks"]["early_graphics_failure_retains_log_and_exit_status"] = True
    crashing_env = dict(env, RL_TEST_GAME_EXIT="17")
    failed_game = execute(["xvfb-run", "-a", "sh", str(install / "RabbitLands.sh")], "game-exit", crashing_env)
    assert failed_game.returncode == 17, failed_game.stdout + failed_game.stderr
    result["checks"]["game_failure_propagates"] = True
    explicit = execute([str(helper), "--headless", "--", "--root", str(install), "--launch-only"], "headless-game")
    assert explicit.returncode == 0, explicit.stdout + explicit.stderr
    assert json.loads((root / "game-proof.json").read_text())["display"] == "headless"
    result["checks"]["explicit_headless_game_preserved"] = True
    # Intercept curl's network transport only. The generated shell script,
    # pinned helper checksum and production signature checks remain unchanged.
    commands = root / "fixture-commands"
    commands.mkdir()
    curl = commands / "curl"
    curl.write_bytes(('#!/usr/bin/python3\nimport os,sys,urllib.request\n'
                    'url=os.environ["RL_TEST_ENDPOINT"]+"/"+sys.argv[-1].rsplit("/",1)[-1]\n'
                    'urllib.request.urlretrieve(url,sys.argv[sys.argv.index("--output")+1])\n').encode())
    curl.chmod(0o755)
    shell_env = dict(crashing_env, PATH=str(commands) + ":" + os.environ["PATH"])
    shell_parent = root / "Shell installer ' $() ;"
    shell_run = execute(["xvfb-run", "-a", "sh", str(root / "download.sh"), str(shell_parent)], "shell-install", shell_env)
    assert shell_run.returncode == 17, shell_run.stdout + shell_run.stderr
    shell_log = (shell_parent / "RabbitLands-install.log").read_text()
    assert "NATIVE_GAME_STARTED" in shell_log and "Couldn't return to previous working directory" not in shell_log, shell_log
    assert (shell_parent / "RabbitLands/RabbitLands.sh").is_file()
    result["checks"]["download_script_handoff_logging_and_exit_status"] = True
    server.shutdown()
    result["requests"] = len(requests)
    (root / "result.json").write_text(json.dumps(result, indent=2))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prepare", type=Path)
    parser.add_argument("--run", type=Path)
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--template", type=Path)
    parser.add_argument("--native", type=Path)
    parser.add_argument("--old-native", type=Path)
    args = parser.parse_args()
    if args.prepare:
        prepare(args)
    elif args.run:
        run_checks(args.run)
    else:
        parser.error("Choose --prepare or --run")
