---
name: rabbitlands-sound-generation
description: Plan, generate and privately review Rabbit Lands sound effects, looping ambience and instrumental game music with ElevenLabs. Use for cue prompts, paid takes, plan eligibility, licensing and R2 packaging questions. Excludes voice cloning, speech and release automation.
---

# Rabbit Lands audio authoring

Work from the maintained client skill. Read `docs/asset-authoring.md` before using existing authoring sources. Preserve the public CC0 and CC BY workflow described in `eloria-assets/source/audio/README.md`. Keep ElevenLabs recordings, derivatives, prompts, approval records and keys in the private authoring folder outside every checkout. Do not add these recordings to the public source manifest or grant a Creative Commons license to them.

## Prepare a cue

Use a lowercase cue ID and the event, perspective, material and environment. Plan one take first. Run the PowerShell examples from the client checkout. From elsewhere, replace the first line with the absolute path to this skill folder.

```powershell
$skill = (Resolve-Path .agents/skills/rabbitlands-sound-generation).Path
$audio = Join-Path $skill scripts/audio.py
$private = 'C:\rabbitlands\.local\elevenlabs-sfx'
$py = Join-Path $private '.venv/Scripts/python.exe'
& $py -B $audio sfx wood_pickup --seconds 0.7 --prompt 'Single dry wooden clack and a soft leather pouch rustle, close, clean tail'
& $py -B $audio sfx harbor_air --seconds 18 --loop --prompt 'Steady breeze, rope tension and gentle waves against a timber pier, distant gulls, no speech or music'
& $py -B $audio music landfall_dawn --seconds 60 --prompt 'Warm harbor dawn in 6/8, wooden flute and plucked lute, subdued soft strings, 76 BPM, sparse motif, return quietly to the opening harmony'
```

These previews only print request settings. If the private environment is absent, use Python 3.12+ directly for previews. SFX v3 supports 0.5–30 seconds, optional looping and `--influence` from 0 to 1. Music v2.5 uses instrumental prompt mode for 3–600 seconds. Compose by mood, tempo, instrumentation and phrasing. Never send artist, band, songwriter, publisher or label names, song or album titles, or recognizable lyrics. Use only cleared inputs. Keep secrets and player data out of prompts.

## Before spending credits

1. In the private folder, run `& $py -B $audio doctor` to read tier and status. The Python environment uses `scripts/requirements.txt` and loads only the local `.env` for the key. If missing, create the environment outside Git under `.local/elevenlabs-sfx` with restricted filesystem access and follow ElevenLabs CLI onboarding there. Limit key access to Sound Effects, Music and user read where possible. Keep keys out of chat, command arguments, Git, browser clients and builds.
2. Check the current [commercial guidance](https://elevenlabs.io/docs/help-center/legal/can-i-publish-the-content-i-generate-on-the-platform), applicable service terms below and account limits. Use an eligible active paid plan and released, commercially eligible models. Record dated evidence of the terms, plan, intended use and rights review privately. The helper checks the plan and records a review reference. The reference alone cannot establish permission.
3. For **effects**, review [ElevenCreative Exhibit 4 §2](https://elevenlabs.io/creative-terms). Game use requires combining the output with other material. Keep isolated effects and samples private, including edited versions.
4. For **music**, review [Music Terms §§2–4 and Exhibit A](https://elevenlabs.io/music-terms). This helper covers individual licensees making a qualifying Indie Game. Reconfirm lifetime game revenue under USD 500,000 across versions, editions and DLC, and developer or publisher revenue from all games under USD 1 million in the last completed financial year. Include affiliates and all monetization, net of platform, storefront and distribution fees, refunds and chargebacks. Monitor both limits after release. If eligibility ends, §4.7 gives 60 days to obtain Studio Game rights or stop using the music, subject to its existing-copy exception. Reassess if the licensee changes. Check both monthly generation and download allowances, including other usage. Use the stricter applicable limit if marketing estimates differ. When reviewing Starter, check Exhibit A for the generation and download minute caps separately. Starter does not cover music streaming distribution. Never create a downloadable music library without written rights.
5. Show the owner the cue, prompt, duration, variation count and estimated spend using current account pricing. Obtain scoped approval before spending. Prior receipts, credentials and previews provide no permission. Confirm community sharing settings before submitting private work.

## Submit and review

Run from `$private` using `Push-Location $private` and restore the previous directory in `finally`. Repeat the approved preview command with `--rights-review` followed by a private evidence reference and `--submit-one`. Music also needs `--individual-indie` after checking eligibility. Each command makes one generation request with SDK retries disabled. Check usage and the receipt before considering another attempt after any interruption. Never assume a failed response was free.

Review the MP3 and `receipt.json` under `takes/` locally. Keep the original and SHA-256 intact. Record edited versions and their parent hash privately. Check transients, clipping, unwanted voices, similarity to existing works, volume beside existing cues and the seam across several loop cycles. For music, test transitions between exploration, interior and battle cues. A requested musical return does not guarantee a seamless loop. Keep rejected takes private.

## Private build review

When the owner requests package testing, follow [private gameplay audio](../../../docs/asset-authoring.md#private-gameplay-audio). Keep reviewed WAV and Ogg copies, their hashes and the review manifest outside Git. The local desktop packager takes an explicit `--private-audio` manifest and imports in isolation. Test the public fallback and mixed core separately, compare public audio pack hashes, and verify that gameplay can play each cue while personal playback cannot select private music. No review output is approved for distribution.

## Delivery decision

Private review ends here. A separate downloadable sound pack risks exposing a collection even with signed URLs or an opaque extension. Rabbit Lands already splits imported audio into `app/packs/audio.pck` in `godot-client/tools/pck_split.py`. Do not assume that route clears either license. Before shipping, review actual player access and redistribution terms. Seek written ElevenLabs confirmation for an ambiguous pack or explicit written permission for standalone distribution. Prefer cleared audio integrated with other game content through a private build step and keep public builds functional with existing licensed fallbacks.

Do not upload, modify runtime assets, push or release as part of generation. Follow `docs/desktop-r2-delivery.md` and obtain the owner's required approval for any subsequent R2 operation.
