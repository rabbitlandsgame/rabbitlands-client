"""Carry qualified Linux package bytes from a dry run to the same commit's release.

The exact-key cache is disposable and untrusted. Its only inputs are a run number
and candidate part bytes. The set and proof come separately from GitHub's
content-linux artifact of a successful dispatch, never from the cache.
"""
from __future__ import annotations

import io
import json
import os
from pathlib import Path
import re
import subprocess
import zipfile

import desktop_r2 as r2
import shared_release_assets as shared


# Leave room for the import and world caches. A large replacement or a first
# release with no previous signed inventory takes the normal build path.
MAX_DELTA = 2 * 1024**3
MAX_ARTIFACT = 64 * 1024**2
MARKER = "dry-run.json"


def changed_packages(content_set: dict, previous: dict | None) -> list:
    """Only an identical signed package (including every part URL) may be omitted."""
    known = {package["id"]: package for package in (previous or {}).get("packages", [])}
    return [package for package in content_set["packages"]
            if package["id"] in r2.REQUIRED_PACKAGES or known.get(package["id"]) != package]


def part_names(selected: list) -> set[str]:
    return {shared.name(part["sha256"]) for package in selected for part in package["parts"]}


def retain(folder: Path, parts: Path, selected: list) -> bool:
    """Link the delta before the normal dry-run cleanup. Never publish an incomplete cache."""
    run = os.environ.get("GITHUB_RUN_ID", "")
    attempt = os.environ.get("GITHUB_RUN_ATTEMPT", "")
    if not re.fullmatch(r"[1-9][0-9]{0,18}", run) or not re.fullmatch(r"[1-9][0-9]{0,8}", attempt):
        return False
    if sum(package["size"] for package in selected) > MAX_DELTA:
        return False
    folder.mkdir(parents=True, exist_ok=False)
    for name in sorted(part_names(selected)):
        (folder / name).hardlink_to(parts / name)
    (folder / MARKER).write_text(json.dumps({"run": int(run), "attempt": int(attempt)}), encoding="ascii")
    return True


def discard_restored_parts(cache: Path, runner_temp: Path) -> None:
    """Free the runner's optional delta before a cold build takes its disk reservation."""
    folder = cache / "qualified-linux"
    if (cache != runner_temp / "rabbitlands-content-cache" or folder.is_symlink()
            or folder.is_junction() or not folder.is_dir()):
        return
    for path in folder.iterdir():
        if (path.name == MARKER or shared.is_name(path.name)) and (path.is_symlink() or path.is_file()):
            path.unlink()


def _api(path: str) -> bytes:
    """GET only, with the job token on GitHub's API. Don't echo API or redirect errors."""
    result = subprocess.run(["gh", "api", "--hostname", "github.com",
                             f"repos/{r2.REPOSITORY}/actions/{path}"],
                            capture_output=True, timeout=90, check=True)
    return result.stdout


def _require(ok, why: str):
    if not ok:
        raise ValueError(why)


def read_artifact(folder: Path, commit: str, workflow: str) -> tuple[bytes, dict, int]:
    """Resolve a cache hint through the repository's own Actions API.

    Check the workflow, ref, result, source repository and attempt before
    fetching the one immutable artifact. Read only known, bounded ZIP members.
    """
    hint = folder / MARKER
    _require(not folder.is_symlink() and not hint.is_symlink() and hint.is_file()
             and hint.stat().st_size <= 256, "missing dry-run cache marker")
    marker = r2._parse_json(hint.read_bytes())
    _require(isinstance(marker, dict) and type(marker.get("run")) is int
             and 0 < marker["run"] < 10**19 and type(marker.get("attempt")) is int
             and marker["attempt"] > 0, "invalid dry-run cache marker")
    number = marker["run"]
    run = r2._parse_json(_api(f"runs/{number}"))
    _require(isinstance(run, dict) and run.get("id") == number
             and run.get("run_attempt") == marker["attempt"]
             and run.get("path") == workflow and run.get("event") == "workflow_dispatch"
             and run.get("status") == "completed" and run.get("conclusion") == "success"
             and run.get("head_sha") == commit and run.get("head_branch") in ("develop", "master")
             and f"refs/heads/{run['head_branch']}" == os.environ.get("GITHUB_REF")
             and all(isinstance(run.get(key), dict) and run[key].get("full_name") == r2.REPOSITORY
                     for key in ("repository", "head_repository")), "not a matching successful dispatch")
    listing = r2._parse_json(_api(f"runs/{number}/artifacts?name=content-linux"))
    _require(isinstance(listing, dict) and listing.get("total_count") == 1
             and isinstance(listing.get("artifacts"), list) and len(listing["artifacts"]) == 1,
             "missing or ambiguous dry-run artifact")
    item = listing["artifacts"][0]
    _require(isinstance(item, dict) and item.get("name") == "content-linux"
             and item.get("expired") is False and type(item.get("id")) is int and item["id"] > 0
             and type(item.get("size_in_bytes")) is int and 0 < item["size_in_bytes"] <= MAX_ARTIFACT
             and isinstance(item.get("workflow_run"), dict) and item["workflow_run"].get("id") == number
             and item["workflow_run"].get("head_sha") == commit, "wrong or expired dry-run artifact")
    data = _api(f"artifacts/{item['id']}/zip")
    _require(len(data) == item["size_in_bytes"] and item.get("digest") == "sha256:" + r2.sha256_hex(data),
             "dry-run archive digest mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        _require(sorted(archive.namelist()) == ["set.json", "summary.md", "verified.json"]
                 and archive.getinfo("set.json").file_size <= r2.MAX_SET_BYTES
                 and archive.getinfo("verified.json").file_size <= MAX_ARTIFACT, "bad dry-run members")
        payload = archive.read("set.json")
        record = r2._parse_json(archive.read("verified.json"))
    _require(isinstance(record, dict) and record.get("dry_run") is True and record.get("uploaded") is False
             and record.get("commit") == commit and record.get("platform") == "linux"
             and record.get("source") == "ci" and record.get("schema") == 1
             and record.get("set_sha256") == r2.sha256_hex(payload) and record.get("set_bytes") == len(payload),
             "not a qualified dry-run content set")
    return payload, record, number
