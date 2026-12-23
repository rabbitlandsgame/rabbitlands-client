#!/usr/bin/env python3
"""Exercise friend requests with two clients and a disposable server.

Credentials are generated per run, held only in memory, and never printed; the
report records them as REDACTED.

Usage: python tests/integration/buddies_local.py <server-root>
"""

from __future__ import annotations

import asyncio
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from local_server import (  # noqa: E402
    LocalServer, close_client, create_character, disposable_credentials,
    login, packet, read_packet)

RAW_TEXT_C = 0
RAW_TEXT = 0
BUDDY_EVENT = 59
EVENTS = ("offline", "online", "added", "removed", "incoming", "outgoing")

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


def buddy_events(frames) -> list[tuple[str, str]]:
    return [(EVENTS[payload[0]],
             payload[1:].split(b"\0", 1)[0].decode("utf-8"))
            for command, payload in frames if command == BUDDY_EVENT]


def texts(frames) -> str:
    return " | ".join(payload[1:].split(b"\0", 1)[0].decode("utf-8", "replace")
                      for command, payload in frames if command == RAW_TEXT)


async def probe(port: int) -> None:
    watcher_name, watcher_password = disposable_credentials("wat")
    friend_name, friend_password = disposable_credentials("frn")
    await create_character(port, watcher_name, watcher_password)
    await create_character(port, friend_name, friend_password)
    reader, writer, _ = await login(port, watcher_name, watcher_password)
    friend_reader, friend_writer, _ = await login(
        port, friend_name, friend_password)
    try:
        entry = await ask(writer, reader, "#clientcaps friend_requests_v1", 2.0)
        await ask(friend_writer, friend_reader, "#clientcaps friend_requests_v1", 2.0)
        check("a player with an empty list is sent no buddy events at login",
              not buddy_events(entry), str(buddy_events(entry)))

        async def request():
            sent = buddy_events(await ask(writer, reader, f"#add_buddy {friend_name}", 0.6))
            received = buddy_events(await drain(friend_reader, 0.5))
            check("pending on both sides without presence",
                  sent == [("outgoing", friend_name)] and received == [("incoming", watcher_name)],
                  str((sent, received)))

        await request()
        duplicate = await ask(writer, reader, f"#add_buddy {friend_name}", 0.5)
        check("duplicate request refused", not buddy_events(duplicate) and "already" in texts(duplicate))
        refused = await ask(writer, reader, f"#accept_buddy {friend_name}", 0.5)
        check("sender cannot accept", not buddy_events(refused) and "No incoming" in texts(refused))

        declined = await ask(friend_writer, friend_reader, f"#decline_buddy {watcher_name}", 0.5)
        check("decline clears both sides", buddy_events(declined) == [("removed", watcher_name)]
              and buddy_events(await drain(reader, 0.5)) == [("removed", friend_name)])
        await request()
        cancelled = await ask(writer, reader, f"#cancel_buddy {friend_name}", 0.5)
        check("cancel clears both sides", buddy_events(cancelled) == [("removed", friend_name)]
              and buddy_events(await drain(friend_reader, 0.5)) == [("removed", watcher_name)])

        await request()
        await close_client(friend_writer)
        check("pending requests reveal no logout", not buddy_events(await drain(reader, 1.0)))
        friend_reader, friend_writer, _ = await login(port, friend_name, friend_password)
        replay = await ask(friend_writer, friend_reader, "#clientcaps friend_requests_v1", 1.0)
        check("pending requests are restored after reconnect",
              buddy_events(replay) == [("incoming", watcher_name)], str(buddy_events(replay)))
        check("pending requests reveal no login", not buddy_events(await drain(reader, 0.5)))
        accepted = await ask(friend_writer, friend_reader, f"#accept_buddy {watcher_name}", 0.5)
        check("acceptance lists both friends with presence",
              buddy_events(accepted) == [("added", watcher_name), ("online", watcher_name)]
              and buddy_events(await drain(reader, 0.5)) == [("added", friend_name), ("online", friend_name)])
        frames = await ask(writer, reader, "#buddies", 0.5)
        check("the list shows who is here", friend_name in texts(frames) and "here now" in texts(frames))

        # Accepted friends can now see the same player disconnect.
        await close_client(friend_writer)
        left = await drain(reader, 3.0)
        check("accepted friends see logout",
              ("offline", friend_name) in buddy_events(left),
              str(buddy_events(left)))

        frames = await ask(writer, reader, f"#remove_buddy {friend_name}", 2.0)
        check("a friendship can end while the other player is offline",
              [event for event, _name in buddy_events(frames)] == ["removed"],
              str(buddy_events(frames)))

        frames = await ask(writer, reader, "#buddies", 2.0)
        check("leaving the list empty", "empty" in texts(frames),
              texts(frames)[:60])
    finally:
        await close_client(friend_writer)
        await close_client(writer)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    with LocalServer(Path(sys.argv[1]), "eloria-buddies-") as server:
        asyncio.run(probe(server.port))
        failed = [label for label, passed, _ in results if not passed]
        print("\ncredentials: REDACTED")
        print(f"{len(results) - len(failed)}/{len(results)} checks passed")
        if failed:
            print("server log tail:\n" + server.recent_log(40))
        return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
