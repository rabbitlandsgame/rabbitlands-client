"""Small file batches for the paired map publisher. No Git or network operations."""
from __future__ import annotations

from contextlib import contextmanager
import hashlib
import os
import time
from pathlib import Path
import tempfile


@contextmanager
def lock(path: Path):
    """One baker per task tree. The OS releases the lock even on interruption."""
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_symlink():
        raise ValueError(f"Linked bake lock: {path}")
    with path.open("a+b") as stream:
        stream.seek(0)
        try:
            if os.name == "nt":
                import msvcrt
                msvcrt.locking(stream.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as exc:
            raise ValueError(f"Map bake could not acquire {path}. Check for a concurrent build.") from exc
        yield


def read(path: Path):
    if path.is_symlink():
        raise ValueError(f"Linked publication target: {path}")
    return path.read_bytes() if path.exists() else None


def _digest(path: Path):
    if path.is_symlink():
        raise ValueError(f"Linked publication target: {path}")
    try:
        with path.open("rb") as stream:
            return hashlib.file_digest(stream, "sha256").digest()
    except FileNotFoundError:
        return None


def _swap(path: Path, staged: Path | None):
    """A Windows reader can briefly deny delete/rename access. Never truncate in place."""
    original = _digest(path)
    for attempt in range(8):
        try:
            if attempt and _digest(path) != original:
                raise ValueError(f"Publication target changed while locked: {path}")
            if staged is None:
                path.unlink(missing_ok=True)
            else:
                staged.replace(path)
            return
        except OSError as exc:
            if attempt == 7 or getattr(exc, "winerror", None) not in (5, 32, 33):
                raise
            time.sleep(.01 * (2 ** attempt))


def replace(path: Path, payload: bytes | None):
    if payload is None:
        _swap(path, None)
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=path.parent) as work:
            staged = Path(work) / path.name
            staged.write_bytes(payload)
            _swap(path, staged)


def install(outputs: dict[Path, bytes | None]):
    """Skip equal bytes, replace each file atomically and roll back on a failed write.

    Only for the small, already validated publication records, grids and
    overlays. Input paths come from the publisher, never from a downloaded plan.
    """
    previous = {path: read(path) for path in outputs}
    changed = []
    try:
        for path, data in outputs.items():
            if previous[path] == data:
                continue
            if read(path) != previous[path]:
                raise ValueError(f"Publication target changed: {path}")
            replace(path, data)
            changed.append(path)
        for path, data in outputs.items():
            if read(path) != data:
                raise ValueError(f"Publication did not read back: {path}")
    except BaseException:
        for path in reversed(changed):
            if read(path) == outputs[path]:
                replace(path, previous[path])
        raise
    return changed
