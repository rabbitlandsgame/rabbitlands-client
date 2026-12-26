#!/usr/bin/env python3
"""Prove quest tracking against the real server.

Take a real story from its unflagged greeting through acceptance. The
Four Gates profile offers Doric's story to a fresh character.

Credentials are generated per run, held only in memory, and never printed; the
report records them as REDACTED.

Usage: python tests/integration/quest_tracking_local.py <server-root>
"""

from __future__ import annotations

import asyncio
import struct
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from local_server import (  # noqa: E402
    LocalServer, close_client, create_character, disposable_credentials,
    login, packet, read_packet)

RAW_TEXT_C = 0
MOVE_TO = 1
TOUCH_PLAYER = 28
RESPOND_TO_NPC = 29
POPUP_REPLY = 50
WHAT_QUEST_IS_THIS_ID = 63

RAW_TEXT = 0
NPC_TEXT = 30
NPC_OPTIONS_LIST = 31
DISPLAY_POPUP = 83
ADD_NEW_ACTOR = 1
ADD_NEW_ENHANCED_ACTOR = 51
ADD_NEW_ACTOR_EXTENDED = 247
NEXT_NPC_MESSAGE_IS_QUEST = 92
HERE_IS_QUEST_ID = 93

results: list[tuple[str, bool, str]] = []


def check(label: str, passed: bool, detail: str = "") -> None:
    results.append((label, passed, detail))
    print(("PASS " if passed else "FAIL ") + label
          + (f"  [{detail}]" if detail else ""))


async def drain(reader, seconds: float = 1.5) -> list[tuple[int, bytes]]:
    frames: list[tuple[int, bytes]] = []
    loop = asyncio.get_running_loop()
    deadline = loop.time() + seconds
    while True:
        remaining = deadline - loop.time()
        if remaining <= 0:
            return frames
        try:
            frames.append(await read_packet(reader, remaining))
        except (asyncio.TimeoutError, asyncio.IncompleteReadError):
            return frames


async def ask(writer, reader, text: str, seconds: float = 1.5):
    writer.write(packet(RAW_TEXT_C, text.encode("utf-8") + b"\0"))
    await writer.drain()
    return await drain(reader, seconds)


def quest_ids(frames) -> list[int]:
    return [struct.unpack("<H", payload)[0]
            for command, payload in frames if command == HERE_IS_QUEST_ID]


def texts(frames) -> str:
    return " | ".join(payload[1:].split(b"\0", 1)[0].decode("utf-8", "replace")
                      for command, payload in frames if command == RAW_TEXT)


def four_gates_settings(root: Path, terrain: Path) -> str:
    """Use the Four Gates home, including the normal Lantern Reach entry.

    The shipped settings refer to a container volume. Build just this town
    from the server's own walk grid so the path can go around Nash.
    """
    sys.path.insert(0, str(root / "tools"))
    from authored_collision import read_grid
    from generate_nymara_maps import make_map, REGION_AMBIENT
    grid = read_grid(root / "tools/collision/four_gates.escg.gz")
    target = terrain / "maps/nymara/four_gates.elm"
    target.parent.mkdir(parents=True)
    make_map(target, width=grid.cells // 6, height=grid.cells // 6,
             placements=[], ambient=REGION_AMBIENT, height_at=grid.at)
    settings = (root / "config/eloria/server.txt").read_text(encoding="utf-8")
    overrides = {"home_map": "four_gates", "map_data_directory": terrain.as_posix(),
                 "player_move_interval_ms": "100", "player_run_interval_ms": "100"}
    return "\n".join([line for line in settings.splitlines()
                      if line.partition("=")[0].strip() not in overrides]
                     + [f"{key} = {value}" for key, value in overrides.items()]) + "\n"


def option(frames, actor_id: int, phrase: str) -> int | None:
    """Use the reply offered to this player, even if the menu is reordered."""
    for command, data in frames:
        if command != NPC_OPTIONS_LIST:
            continue
        offset = 0
        while offset < len(data):
            length, = struct.unpack_from("<H", data, offset)
            start = offset + 2
            end = start + length
            reply, speaker = struct.unpack_from("<HH", data, end)
            if actor_id == speaker and phrase.encode() in data[start:end]:
                return reply
            offset = end + 4
    return None


def describes_story(frames) -> bool:
    relevant = [command for command, _ in frames
                if command in (NEXT_NPC_MESSAGE_IS_QUEST, HERE_IS_QUEST_ID, NPC_TEXT)]
    return (relevant == [NEXT_NPC_MESSAGE_IS_QUEST, HERE_IS_QUEST_ID, NPC_TEXT]
            and quest_ids(frames) == [10])


async def probe(port: int) -> None:
    name, password = disposable_credentials("qst")
    await create_character(port, name, password)
    reader, writer, _actor_id = await login(port, name, password)
    try:
        await drain(reader, 2.0)

        # Asking about a quest by id, which had no command at all before.
        writer.write(packet(WHAT_QUEST_IS_THIS_ID, struct.pack("<H", 1)))
        await writer.drain()
        answered = await drain(reader, 2.0)
        check("asking what a quest is answers with its id and its name",
              quest_ids(answered) == [1] and "cout" in texts(answered),
              str(quest_ids(answered)) + " " + texts(answered)[:70])

        writer.write(packet(WHAT_QUEST_IS_THIS_ID, struct.pack("<H", 4242)))
        await writer.drain()
        unknown = await drain(reader, 2.0)
        check("an id this world does not know still gets a reply",
              quest_ids(unknown) == [4242] and "not a quest" in texts(unknown),
              texts(unknown)[:70])

        # Follow the same skip prompt as a client on the Four Gates profile.
        await ask(writer, reader, "#clientcaps lantern_tutorial_v1")
        prompt = await ask(writer, reader, "#tutorial stop")
        offered = any(command == DISPLAY_POPUP and payload[:2] == struct.pack("<H", 4100)
                      for command, payload in prompt)
        check("Lantern Reach offers the crossing to Four Gates", offered)
        if not offered:
            return

        async def send(command, payload, seconds=1.5):
            writer.write(packet(command, payload))
            await writer.drain()
            return await drain(reader, seconds)

        frames = await send(POPUP_REPLY, struct.pack("<HBB", 4100, 1, 1), 2.5)
        doric = next((struct.unpack_from("<HHH", payload)
                      for command, payload in frames
                      if command in (ADD_NEW_ACTOR, ADD_NEW_ENHANCED_ACTOR,
                                     ADD_NEW_ACTOR_EXTENDED)
                      and b"Lamp-Trimmer Doric Ashen" in payload), None)
        check("the lamp trimmer is at Four Gates", doric is not None)
        if doric is None:
            return

        # Use the actual NPC post and walk there on the authored terrain.
        actor, x, y = doric
        await send(MOVE_TO, struct.pack("<HH", x - 1, y), 7.0)
        greeting = await send(TOUCH_PLAYER, struct.pack("<I", actor))
        check("Doric's ordinary greeting is not quest dialogue",
              any(c == NPC_TEXT for c, _ in greeting)
              and not any(c in (NEXT_NPC_MESSAGE_IS_QUEST, HERE_IS_QUEST_ID)
                          for c, _ in greeting))
        title = "The Ninety-Second Lamp"
        work = option(greeting, actor, title)
        check("a new arrival can ask about the lamp", work is not None)
        if work is None:
            return

        story = await send(RESPOND_TO_NPC, struct.pack("<HH", actor, work))
        check("the quest flag and id precede Doric's offer", describes_story(story))
        accept = option(story, actor, "I will do it.")
        check("the player can choose whether to take the job", accept is not None
              and option(story, actor, "Not now.") is not None)
        if accept is None:
            return

        agreed = await send(RESPOND_TO_NPC, struct.pack("<HH", actor, accept))
        check("acceptance identifies the same quest and gives its first task",
              describes_story(agreed) and title in texts(agreed)
              and "Gather 12 Resin" in texts(agreed))
    finally:
        await close_client(writer)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    root = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(prefix="rabbitlands-quest-maps-") as maps:
        settings = four_gates_settings(root, Path(maps))
        with LocalServer(root, "rabbitlands-quests-", overrides={"--settings": settings}) as server:
            asyncio.run(probe(server.port))
    failed = [label for label, passed, _ in results if not passed]
    print("\ncredentials: REDACTED")
    print(f"{len(results) - len(failed)}/{len(results)} checks passed")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
