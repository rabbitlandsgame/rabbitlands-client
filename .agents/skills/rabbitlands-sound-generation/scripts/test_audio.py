"""Offline checks. No real API key, account or network access."""
from contextlib import chdir, redirect_stderr, redirect_stdout
from hashlib import sha256
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import httpx
from elevenlabs import ElevenLabs

import audio


class AuthoringTests(unittest.TestCase):
    def setUp(self):
        workspace = TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.home = Path(workspace.name).resolve() / ".local" / "elevenlabs-sfx"
        self.home.mkdir(parents=True)
        self.enterContext(chdir(self.home))
        self.enterContext(redirect_stderr(StringIO()))
        self.out = self.enterContext(redirect_stdout(StringIO()))
        self.calls = []
        self.code = 200

        def reply(request):
            self.calls.append(request)
            return httpx.Response(self.code, content=b"mock audio", headers={"content-type": "audio/mpeg"})

        transport = httpx.MockTransport(reply)
        http = self.enterContext(httpx.Client(transport=transport))
        client = ElevenLabs(api_key="offline", httpx_client=http)
        self.connect = self.enterContext(patch.object(audio, "connect", return_value=client))
        self.plan = SimpleNamespace(tier="starter", status="active")
        self.enterContext(patch.object(client.user.subscription, "get", return_value=self.plan))
        self.cue = ["harbor", "--prompt", "Soft waves", "--seconds", "10"]
        self.submit = ["--submit-one", "--rights-review", "mock-review"]

    def test_previews_and_invalid_inputs_never_connect(self):
        for action in ["sfx", "music"]:
            audio.main([action, *self.cue])
        for args in [
            ["sfx", *self.cue, "--submit-one"],
            ["sfx", *self.cue, "--seconds", "31", *self.submit],
            ["sfx", *self.cue, "--submit", "--rights-review", "mock"],
            ["music", *self.cue, *self.submit],
            ["music", *self.cue, "--seconds", "2", *self.submit, "--individual-indie"],
            ["sfx", "../unsafe", *self.cue[1:], *self.submit],
        ]:
            with self.assertRaises(SystemExit):
                audio.main(args)
        self.connect.assert_not_called()
        self.assertFalse((self.home / "takes").exists())

    def test_refuses_git_root_worktree_and_nested_repo(self):
        for marker in [self.home.parents[1] / ".git", self.home / ".git", self.home / "takes/.git"]:
            marker.parent.mkdir(exist_ok=True)
            marker.write_text("gitdir: dummy")
            with self.assertRaises(audio.AuthoringError):
                audio.main(["sfx", *self.cue, *self.submit])
            marker.unlink()
        self.connect.assert_not_called()

    def test_empty_response_keeps_only_a_partial(self):
        with patch.object(self.connect.return_value.text_to_sound_effects, "convert", return_value=[]):
            with self.assertRaises(audio.AuthoringError):
                audio.main(["sfx", *self.cue, *self.submit])
        self.assertFalse(list((self.home / "takes").glob("*/*.mp3")))
        self.assertEqual(len(list((self.home / "takes").glob("*/*.part"))), 1)

    def test_refuses_unqualified_subscription(self):
        for tier, status in [("free", "free"), ("free", "active"), ("starter", "trialing"),
                             ("creator", "past_due"), ("unknown", "active")]:
            self.plan.tier, self.plan.status = tier, status
            with self.assertRaises(audio.AuthoringError):
                audio.main(["sfx", *self.cue, *self.submit])
        self.assertEqual(self.calls, [])
        self.assertFalse((self.home / "takes").exists())

    def test_sdk_requests_and_private_receipts(self):
        audio.main(["sfx", *self.cue, "--loop", *self.submit])
        audio.main(["music", *self.cue, "--individual-indie", *self.submit])
        self.assertEqual([r.url.path for r in self.calls], ["/v1/sound-generation", "/v1/music"])
        effect, music = [json.loads(r.content) for r in self.calls]
        self.assertTrue(effect["loop"])
        self.assertEqual(effect["duration_seconds"], 10)
        self.assertEqual(music["music_length_ms"], 10000)
        self.assertTrue(music["force_instrumental"])
        receipts = list((self.home / "takes").glob("*/receipt.json"))
        self.assertEqual(len(receipts), 2)
        for receipt in receipts:
            record = json.loads(receipt.read_text())
            self.assertEqual(record["distribution"], "private-review-only")
            self.assertEqual(record["sha256"], sha256(b"mock audio").hexdigest())
            self.assertEqual(next(receipt.parent.glob("*.mp3")).read_bytes(), b"mock audio")
            self.assertNotIn("offline", receipt.read_text())

    def test_no_automatic_retry_after_server_error(self):
        self.code = 503
        with self.assertRaises(Exception):
            audio.main(["sfx", *self.cue, *self.submit])
        self.assertEqual(len(self.calls), 1)
        receipt = next((self.home / "takes").glob("*/receipt.json"))
        self.assertEqual(json.loads(receipt.read_text())["state"], "attempted")
        self.assertFalse(list(receipt.parent.glob("*.mp3")))


if __name__ == "__main__":
    unittest.main()
