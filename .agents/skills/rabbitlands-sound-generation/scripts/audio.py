"""Private Rabbit Lands audio authoring. The default action is an offline preview."""
import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
import re
import sys
from uuid import uuid4


class AuthoringError(Exception):
    pass


MUSIC_TERMS = "https://elevenlabs.io/music-terms"
TERMS = "https://elevenlabs.io/creative-terms"
MODEL = "eleven_text_to_sound_v3"
NO_RETRY = {"max_retries": 0}


def private_home():
    home = Path.cwd().resolve(strict=True)
    if home.name != "elevenlabs-sfx" or home.parent.name != ".local":
        raise AuthoringError("Run from the private .local/elevenlabs-sfx folder outside Git.")
    for path in (home, *home.parents):
        if (path / ".git").exists() or ((path / "HEAD").is_file() and (path / "objects").is_dir()):
            raise AuthoringError("Private authoring inside a Git checkout is disabled.")
    for path in (home / ".env", home / "takes"):
        if path.is_symlink() or path.is_junction() or path.resolve().parent != home:
            raise AuthoringError("Refusing redirected key or output paths.")
    if (home / "takes" / ".git").exists():
        raise AuthoringError("Audio storage must stay outside Git.")
    return home


def connect(home):
    from dotenv import dotenv_values

    # Never pick up a parent project's dotenv file or an unrelated account.
    key = dotenv_values(home / ".env", interpolate=False).get("ELEVENLABS_API_KEY")
    if not key:
        raise AuthoringError("Missing ElevenLabs key in private environment.")
    from elevenlabs import ElevenLabs

    return ElevenLabs(api_key=key, follow_redirects=False, timeout=600)


def account(client):
    subscription = client.user.subscription.get(request_options=NO_RETRY)
    return {"tier": subscription.tier, "status": subscription.status}


def render(client, home, args, request):
    plan = account(client)
    if plan["status"] != "active" or plan["tier"].lower() not in {
        "starter", "creator", "pro", "scale", "business", "enterprise"
    }:
        raise AuthoringError("No recognized active paid tier. Review the subscription before generating.")
    music = args.action == "music"
    generate = client.music.compose if music else client.text_to_sound_effects.convert
    filename = "music.mp3" if music else "effect.mp3"
    now = datetime.now(timezone.utc)
    folder = home / "takes" / f"{args.cue}-{now:%Y%m%dT%H%M%SZ}-{uuid4().hex[:10]}"
    folder.mkdir(mode=0o700, parents=True, exist_ok=False)
    record = dict(request=request, cue=args.cue, created_utc=now.isoformat(), plan=plan,
                  terms=MUSIC_TERMS if music else TERMS, exhibit="A" if music else "4",
                  use="individual-indie-game" if music else "game-effect",
                  rights_review=args.rights_review,
                  distribution="private-review-only", state="attempted")
    receipt = folder / "receipt.json"

    def save():
        temp = folder / "receipt.tmp"
        temp.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
        temp.replace(receipt)

    save()
    print(f"Private receipt: {receipt}", flush=True)
    partial = folder / (filename + ".part")
    digest = hashlib.sha256()
    with partial.open("xb") as stream:
        for block in generate(**request, request_options=NO_RETRY):
            stream.write(block)
            digest.update(block)
        if not stream.tell():
            raise AuthoringError("Empty response. Check usage before considering another take.")
    partial.rename(folder / filename)
    record.update(state="received", sha256=digest.hexdigest())
    save()
    print(f"Private review only: {folder / filename}")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("doctor", help="Read subscription tier and status without generating audio")
    for action in ("sfx", "music"):
        take = sub.add_parser(action, allow_abbrev=False, help="Preview or submit one authorized take")
        take.add_argument("cue")
        take.add_argument("--prompt", required=True)
        take.add_argument("--seconds", type=float, required=True)
        take.add_argument("--rights-review", help="Private reference to the commercial rights review")
        take.add_argument("--submit-one", action="store_true", help="Spend credits on one approved take")
        if action == "music":
            take.add_argument("--individual-indie", action="store_true",
                              help="Confirm individual licensee and current Indie Game eligibility")
        else:
            take.add_argument("--loop", action="store_true")
            take.add_argument("--influence", type=float, default=0.3)
    args = parser.parse_args(argv)
    if args.action == "doctor":
        print(json.dumps(account(connect(private_home()))))
        return
    if not re.fullmatch("[a-z][a-z0-9_-]{0,47}", args.cue):
        parser.error("Use a short lowercase cue ID starting with a letter.")
    if not args.prompt.strip():
        parser.error("Supply an original prompt.")
    if args.action == "music":
        if not 3 <= args.seconds <= 600:
            parser.error("Music requires 3–600 seconds.")
        request = dict(model_id="music_v2_5", prompt=args.prompt.strip(),
                       music_length_ms=round(args.seconds * 1000), force_instrumental=True,
                       output_format="mp3_44100_128")
        if args.submit_one and not args.individual_indie:
            parser.error("Confirm the individual licensee and Indie Game eligibility first.")
    else:
        if not 0.5 <= args.seconds <= 30 or not 0 <= args.influence <= 1:
            parser.error("Supply 0.5–30 seconds and influence between 0 and 1.")
        request = dict(model_id=MODEL, text=args.prompt.strip(), duration_seconds=args.seconds,
                       prompt_influence=args.influence, loop=args.loop, output_format="mp3_44100_128")
    if not args.submit_one:
        print(json.dumps({"preview_only": True, "cue": args.cue, "request": request}, indent=2))
        return
    if not (args.rights_review or "").strip():
        parser.error("Provide the reference to the reviewed rights evidence.")
    home = private_home()
    render(connect(home), home, args, request)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # Provider responses may include private inputs or headers.
        detail = str(exc) if isinstance(exc, AuthoringError) else type(exc).__name__
        print(f"Stopped ({detail}). Check local setup, plan, receipt and usage before retrying.",
              file=sys.stderr)
        sys.exit(1)
