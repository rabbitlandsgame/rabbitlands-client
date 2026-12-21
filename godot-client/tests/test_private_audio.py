"""Private desktop cue checks. All normal test inputs come from the public catalog."""
import json
import os
from pathlib import Path
import shutil
import sys

import pytest

CLIENT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(CLIENT / "tools"))
import package_client as package
import pck_split as pck
import private_audio as audio


def make_manifest(tmp):
    cues = []
    for kind, target, filename in (("effect", "item_pickup", "world_effect.wav"),
                                   ("music", "inn", "music_home_town.ogg")):
        path = tmp / filename
        shutil.copyfile(CLIENT / "assets/audio" / filename, path)
        cues.append(dict(kind=kind, target=target, file=filename, sha256=pck.sha256(path)))
    path = tmp / "manifest.json"
    path.write_text(json.dumps(dict(schema=1, purpose="review", cues=cues)))
    return path


def test_manifest_boundary(tmp_path):
    manifest = make_manifest(tmp_path)
    with pytest.raises(ValueError, match="standalone"):
        audio.read_manifest(manifest, review=False)
    base = json.loads(manifest.read_text())
    for changes in (dict(file="../world_effect.wav"), dict(file="bad.mp3"), dict(target="../../escape"),
                    dict(sha256="0" * 64), dict(kind="voice")):
        manifest.write_text(json.dumps(dict(base, cues=[base["cues"][0] | changes])))
        with pytest.raises(ValueError):
            audio.read_manifest(manifest, review=True)
    manifest.write_text(json.dumps(dict(base, cues=base["cues"] * 2)))
    with pytest.raises(ValueError, match="Duplicate"):
        audio.read_manifest(manifest, review=True)
    manifest.write_text(json.dumps(dict(base, purpose="distribution")))
    with pytest.raises(ValueError, match="clearance"):
        audio.read_manifest(manifest, review=False)
    manifest.write_text(json.dumps(dict(base, purpose="distribution", clearance=None)))
    with pytest.raises(ValueError, match="clearance"):
        audio.read_manifest(manifest, review=False)
    manifest.write_text(json.dumps(dict(base, purpose="distribution", clearance="reviewed-test")))
    cleared = audio.read_manifest(manifest, review=False)
    assert len(cleared) == 2 and not any(c["review"] for c in cleared)
    (tmp_path / ".git").write_text("gitdir: worktree")
    with pytest.raises(ValueError, match="outside Git"):
        audio.read_manifest(manifest, review=True)


@pytest.mark.parametrize("name", [audio.INDEX, audio.DIRECTORY + "file.wav",
                                  pck.GAMEPLAY_IMPORT + "effect.wav-f.sample"])
def test_public_project_guard(tmp_path, name):
    audio.guard_project(tmp_path)
    stray = tmp_path / name
    stray.parent.mkdir(parents=True)
    stray.touch()
    with pytest.raises(ValueError, match="audio"):
        audio.guard_project(tmp_path)


def test_private_routing(tmp_path):
    assert pck.classify(".godot/imported/rlgame_music_inn.ogg-f.oggvorbisstr") is None
    assert pck.classify(".godot/imported/music_inn.ogg-f.oggvorbisstr")[0] == "audio"
    cues = audio.read_manifest(make_manifest(tmp_path), review=True)
    cues[0]["target"] = "absent"
    with pytest.raises(ValueError, match="Unknown"):
        audio._prepare(CLIENT, tmp_path / "fixture", cues)


# A small executable project runs the real audio director and jukebox with
# just their external dependencies stubbed. Exercise both plain and mixed PCKs.
PROJECT = b'''config_version=5
[application]
config/name="Game audio probe"
run/main_scene="res://main.tscn"
[autoload]
ContentPacks="*res://src/boot/content_packs.gd"
AppState="*res://state.gd"
AmbientAudioBinder="*res://ambient.gd"
EloriaProtocol="*res://protocol.gd"
'''
PROBE = b'''extends Node
func _ready():
    var director = load("res://src/audio/audio_director.gd").new()
    add_child(director)
    var player = director._program_player
    var jukebox = director.jukebox
    var private_count = 0
    var effect = 0
    var song = 0
    var event = InputEventKey.new()
    event.pressed = true
    event.ctrl_pressed = true
    event.shift_pressed = true
    if FileAccess.file_exists(director.GAMEPLAY_AUDIO):
        var index = JSON.parse_string(FileAccess.get_file_as_string(director.GAMEPLAY_AUDIO))
        assert(director.is_processing_input() == index.review)
        for cue in index.cues:
            if cue.kind == "effect":
                var voice = director._voices[director._next_voice]
                event.keycode = KEY_1 + effect
                get_viewport().push_input(event)
                if index.review:
                    assert(voice.stream == director._streams[cue.target])
                else:
                    assert(voice.stream == null)
                effect += 1
                assert(director.play(cue.target))
                assert(director._streams[cue.target].resource_path.ends_with(cue.file))
            else:
                player.stop(false)
                event.keycode = KEY_F1 + song
                get_viewport().push_input(event)
                if not index.review:
                    assert(player.current_track().is_empty())
                    assert(player.request("@" + cue.target))
                song += 1
                var key = "rlgame_music_" + cue.target
                await get_tree().create_timer(0.1).timeout
                assert(player.current_track() == key)
                assert(not player.play_track(key))
                assert(not key in director.music_names())
                assert(jukebox.track_info(key).is_empty())
                jukebox.choose("song", key)
                assert(jukebox.mode == "game")
                assert(player._choose_track() != key)
            private_count += 1
        event.keycode = KEY_0
        get_viewport().push_input(event)
        if index.review:
            assert(player.current_track().is_empty())
        else:
            assert(not player.current_track().is_empty())
            assert(director.soundscape != null)
            assert(director._review_rows.is_empty())
            player.stop(false)
        if director.soundscape:
            assert(director.soundscape.harvest_key("Copper") == "mine_strike")
            for outcome in [[1,0,"armor_block"],[1,5,"combat_hit"],[3,0,"combat_miss"]]:
                AppState.combat_state = {"event":outcome[0],"recent_damage":outcome[1]}
                director._on_combat_changed()
                var voice = director._voices[(director._next_voice + 7) % 8]
                assert(voice.stream == director._streams[outcome[2]])
                var before = director._next_voice
                director._on_combat_changed()
                assert(before == director._next_voice)
            await get_tree().process_frame
            event.keycode = KEY_A
            get_viewport().push_input(event)
            if not index.review:
                assert(director._review_panel == null)
        if director.soundscape and index.review:
            var panel = director._review_panel
            await get_tree().process_frame
            assert(panel.visible, "review window hidden")
            assert(panel.results.item_count == index.cues.size(), "unfiltered cue count")
            panel.filter.select(2)
            panel.refresh()
            assert(panel.results.item_count == 1)
            panel.listen(0)
            assert(panel._solo.playing)
            panel.dismiss()
            assert(not panel._solo.playing)
    else:
        assert(not director.is_processing_input())
        assert(not director.play("harbor_bell"))
        assert(director.play("item_pickup"))
        assert(player.request("@inn"))
        assert(player.current_track() == "open_track")
    await get_tree().create_timer(0.1).timeout
    assert(jukebox.library().size() == 1)
    assert(player.play_track("open_track"))
    print("AUDIO_OK ", private_count)
    await get_tree().create_timer(0.1).timeout
    director.stop_all()
    director.queue_free()
    await get_tree().create_timer(1.0).timeout
    get_tree().quit()
'''


def exercise(tmp, godot, manifest):
    cues = audio.read_manifest(manifest, review=True)
    logs = tmp / "logs"
    logs.mkdir(parents=True)
    source = tmp / "public"
    folder = source / "assets/audio"
    folder.mkdir(parents=True)
    (source / "project.godot").write_text("config_version=5\n")
    profiles = tmp / "profiles"
    profiles.mkdir()
    env = dict(os.environ, HOME=str(profiles), APPDATA=str(profiles), LOCALAPPDATA=str(profiles),
               XDG_CONFIG_HOME=str(profiles), XDG_DATA_HOME=str(profiles))
    sounds = sorted({"item_pickup"} | {c["target"] for c in cues if c["kind"] == "effect"})
    sounds = [s for s in sounds if s != "harbor_bell" and s not in audio.EXTRA]
    catalog = dict(sounds=[dict(name=s, file=s + ".wav") for s in sounds],
                   music=[dict(name="open_track", file="music_the_inner_world.ogg")])
    for row in catalog["sounds"] + catalog["music"]:
        shutil.copyfile(CLIENT / "assets/audio" / row["file"], folder / row["file"])
    package.run_godot(godot, ["--headless", "--editor", "--path", str(source), "--import"],
                      logs / "public.log", timeout=90, env=env, cwd=source)
    programs = {"inn"} | {c["target"] for c in cues if c["kind"] == "music"}
    files = {
        "project.godot": PROJECT,
        ".godot/global_script_class_cache.cfg": b"list=[]\n",
        "main.tscn": b'[gd_scene format=3]\n[ext_resource path="res://probe.gd" type="Script" id="1"]\n'
                     b'[node name="Main" type="Node"]\nscript = ExtResource("1")\n',
        "probe.gd": PROBE,
        "state.gd": b"extends Node\nsignal state_changed\nsignal sound_requested\nsignal music_requested\n"
                    b"signal gameplay_message\nsignal magic_state_received\nsignal quest_started\n"
                    b"signal missile_fired\nsignal ground_missile_fired\nvar authenticated=false\n"
                    b"signal special_effect_requested\nvar combat_state={}\nvar actors={}\nvar local_actor_id=0\n"
                    b'var inventory={}\nvar harvest={}\nvar connection_state=""\n',
        "protocol.gd": b"extends Node\nenum {COMBAT_EVENT_HIT,COMBAT_EVENT_INCOMING,COMBAT_EVENT_MISS,COMBAT_EVENT_DODGE}\n",
        "ambient.gd": b"extends Node\nfunc _looping(stream): return stream\n",
        "assets/audio/catalog.json": json.dumps(catalog).encode(),
        "assets/audio/music-program.json": json.dumps(dict(programs={
            key: dict(tracks=["open_track"]) for key in programs})).encode(),
    }
    for name in ["boot/content_packs", "audio/audio_director", "audio/music_program_player",
                 "audio/audio_mix", "audio/jukebox", "audio/audio_review", "audio/gameplay_soundscape"]:
        path = "src/" + name + ".gd"
        files[path] = (CLIENT / path).read_bytes()
    for path in list(folder.glob("*.import")) + list((source / ".godot/imported").glob("*")):
        if path.suffix in (".sample", ".oggvorbisstr", ".import"):
            files[path.relative_to(source).as_posix()] = path.read_bytes()
    distribution = tmp / "distribution.json"
    distribution.write_text(json.dumps(dict(json.loads(manifest.read_text()), purpose="distribution",
                                            clearance="public test fixtures")))
    released = audio.read_manifest(distribution, review=False)
    for mode, selected in (("public", []), ("mixed", cues), ("distribution", released)):
        app = tmp / "stages" / mode / "app"
        mono = app / "RabbitLands.pck"
        pck.write_pack(mono, {k: pck.Source(data=v) for k, v in files.items()}, fmt=4, version=(4, 7, 2))
        expected = set()
        if selected:
            expected = audio.inject(godot, CLIENT, mono, logs, selected, package.run_godot)
            assert len(expected) == 2 * len(cues) + 1
        package.split_client_pack(godot, CLIENT, app, logs)
        audio.verify(app, expected, selected)
        if mode == "distribution":
            with pytest.raises(ValueError, match="review mode"):
                audio.verify(app, expected, cues)
        core = pck.read_pack(mono)
        assert not any(name.endswith((".ogg", ".wav", ".mp3")) for name in core.entries)
        assert not any(audio.reserved(n) for n in pck.read_pack(app / "packs/audio.pck").entries)
        env[package.CONTENT_PACKS_VARIABLE] = str(app / "packs")
        text = package.run_godot(godot, ["--headless", "--main-pack", str(mono), "--quit-after", "600"],
                                 logs / (mode + "-run.log"), timeout=90, env=env, cwd=profiles)
        assert "ERROR:" not in text and f"AUDIO_OK {len(cues) if expected else 0}" in text, text[-2500:]
        assert pck.sha256(tmp / "stages/public/app/packs/audio.pck") == pck.sha256(app / "packs/audio.pck")


def test_gameplay_only(tmp_path):
    godot = Path(os.environ.get("ELORIA_GODOT") or CLIENT / "Godot_v4.7.2-stable_win64.exe")
    if not godot.is_file():
        pytest.skip("Set ELORIA_GODOT to a Godot 4.7.2 editor")
    manifest = make_manifest(tmp_path)
    data = json.loads(manifest.read_text())
    for slot in ("harbor_bell", "armor_block", "combat_hit", "combat_miss", "mine_air", "mine_strike"):
        data["cues"].append(dict(data["cues"][0], target=slot))
    manifest.write_text(json.dumps(data))
    exercise(tmp_path, godot, manifest)
    app = tmp_path / "stages/mixed/app"
    shutil.copyfile(tmp_path / "world_effect.wav", app / "renamed.bin")
    expected = set(filter(audio.reserved, pck.read_pack(app / "RabbitLands.pck").entries))
    with pytest.raises(ValueError, match="Loose"):
        audio.verify(app, expected, audio.read_manifest(manifest, review=True))
