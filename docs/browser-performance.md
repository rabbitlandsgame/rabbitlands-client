# Browser performance integration

## WebGL terrain and Windows Chrome

The browser exporter selects `web_ground_surface.gdshaderinc` for both ground
materials and streamed road fields. It retains the terrain textures, vertex
colors, contact shading, path masks and authored road UVs. It simplifies
procedural rock, grass and regional border treatments. The road overlay shares
the terrain pass and does not need a second grass texture array. The export
also uses the engine's shader variant without area lights. Recheck the
lighting variant if the game starts using area lights.

For the standard Chrome backend, choose **Settings → Graphics → Performance**.
The preset targets 60 FPS in WebGL and desktop OpenGL Compatibility. Existing
profiles keep their saved frame limit until the player changes it or applies
the preset. Automatic first-run settings for low-end PCs keep their 30 FPS
limit.

At 75% or 50% 3D resolution, Compatibility renders into a smaller world
viewport and lets the existing full-size control enlarge its colour texture.
This avoids asking WebGL to enlarge the depth and stencil buffers each frame.
The HUD and world labels stay at native resolution. Picking uses the world
viewport size, and label collision boxes convert from native pixels into that
same coordinate system. Forward+ and Mobile keep their existing upscalers.

The web build also skips the extra depth pass. On Low, ordinary idle
bystanders that would animate every frame update their poses on staggered
frames. The local player, selected actor, combat target and campaign actors
keep their normal schedules. Combat cue priority stays unchanged.

When benchmarking, use the same
camera, window size and graphics preset. Check actual walking in a visible
window and time initial loading separately. GPU contention and the browser's
choice of graphics backend can affect frame times.

To compare the standard Windows backend with Vulkan locally, serve the
export and launch a separate Chrome profile from the repository root.

```powershell
python godot-client/tools/open_web_prototype.py --graphics-backend vulkan --profile .local/browser-prototype/vulkan
```

## Browser performance baseline

The November 7, 2026 browser work starts from desktop source `eee50d2b`.
Exporting that source includes the shared size-class scenery batches, distance
and shadow budgets, generated prototype LODs, shared actor image textures,
retained local avatars, marker-light limits and map-transition work behind the
arrival curtain. Browser defaults remain Medium with half-size map textures;
existing player preferences are preserved.

## Character and mount preparation

The desktop actor preparer builds on a worker. Browser glTF parsing can still
touch renderer resources, so its adaptation queues the same required raw files
on the main thread, with at most one new file started per process frame. Actor
and mount bodies wait for their source closure to be cached. Selected mounts
are prepared before mounting, and live mount binding is queued outside packet
handlers. Source downloads remain pinned through preparation; changed outfits,
departed actors and retired sources cancel obsolete work.

The internal `browser_actor_preparation` boolean in the generated manifest
allows controlled comparisons of the same export. The normal build enables it.
`--browser-actor-preparation off` retains the earlier browser scheduling.
Diagnostics report queued/prepared files, preparation time, maximum single-file
time, failures and cancellation. One large file can still take a long frame;
this is not a hard per-frame time guarantee.

## Offline scenery detail levels

`tools/build_browser_prototype_lods.py` produces optional index-only sidecars
using the desktop WD-C5 generator and its original eligibility rule. It does
not change GLBs, materials, vertices or full-detail indices. Its CPU-only
temporary project writes under `.local`; select repository-relative prototype
GLBs with repeated `--source` arguments or a JSON list via `--sources-json`.

```powershell
python godot-client/tools/build_browser_prototype_lods.py `
  --godot C:/path/to/Godot_v4.7.2-stable_win64.exe `
  --sources-json .local/browser-performance/prototype-sources.json `
  --out .local/browser-performance/prototype-lods
```

Pass the resulting `index.json` to the browser builder's `--prototype-lods`.
The builder checks source hashes and packages each sidecar next to its source
in the same lazy asset archive. Full preparation saves that archive to disk
before play; extraction remains lazy. Decoded sidecar bytes count toward that
group's memory budget.

The browser validates the engine, policy, source identity, base surface data
and index bounds before applying a sidecar. Missing or invalid data retains the
existing generator. The native desktop generation path is unchanged. The
prepared Landfall/Four Gates cohort considered 442 prototypes and emitted
sidecars for 212 eligible ones (about 9 MB decoded JSON); other prototypes retain
ordinary generation.

## Build identity and hosting

The browser package includes its actual source commit and complete public Git
ancestry, using the supported custom/source identity and standalone distribution.
This permits the normal server minimum-version check without impersonating a
Windows build or weakening enforcement. Keep a full Git checkout when building.

Only the exported `site/` belongs on the launch server. Large payloads continue
to use R2 and verified local caching. See [build instructions](browser-prototype.md)
and [hosting requirements](browser-hosting.md). Runtime rendering, decoding and
animation still use the player's CPU, GPU and memory.

Local build and benchmark output is not a public release. New R2 objects,
deployment and source integration require their separate owner approvals.

## Cached startup

Saved downloads remove network transfer on repeat visits. A new browser tab
still verifies saved bytes, initializes WASM, fills its memory-backed filesystem,
extracts required archives and creates renderer resources. The desktop client
can read its installed loose files directly. These are different startup paths;
cached downloads alone do not make their loading times equal.

The launcher retains only verified initial engine/package buffers, capped at
384 MiB, while full preparation continues to save and verify the complete
catalog. The engine consumes those same buffers rather than reading and hashing
them again. A versioned, single-use proof also avoids hashing the same verified
archive twice across the JavaScript-to-Godot handoff. File length, ZIP entries
and extraction paths remain checked. Older launchers and unavailable or
mismatched proofs retain the ordinary SHA-256 check.

RL head, hair and beard GLBs have individual lazy groups. Creation, actors and
appearance previews admit the selected sources before drawing them and keep
their files pinned through asynchronous reads. Full preparation downloads them
before play; unselected sources no longer need startup extraction into RAM.
The pre-login startup extractor uses a 12 ms slice; interactive extraction keeps
its 2 ms slice and existing residency budget. Neither slice limits a single
indivisible decompression or resource operation.

The browser's arrival camera uses 24 representative views with two actual draws
per view and a 5 second deadline, checked between frames. A blocked render can
exceed that deadline until control returns. This pass never credits full
world-content coverage. Native full and reused sweeps retain their existing
view counts and 20 second deadline. Keep first-turn and mount frame checks
alongside loading-time comparisons when changing this policy.

Music and effects are included in browser packages. Browsers can require a
trusted click or key before audio starts. Compare sound with the game's Master
audio setting enabled, an unmuted browser tab and the intended system output.
The browser uses Godot's default Sample playback; stream-processing counters
alone do not establish whether that path is producing sound.

Two cached local observations of the startup changes (`1b6bfb98`) reached Main
in 16.13 and 16.45 seconds, compared with 24.68â€“29.44 seconds in three
observations of the published `04e30628` build. All five reused saved assets
with zero asset requests. Both cohorts used headed Chrome with its default GPU
selection on the same machine; the earlier launcher was public and the new one
was served on localhost. This is an observed startup comparison, not an
identical-origin benchmark or a gameplay FPS result.

Mandatory startup extraction fell from 940.6 MB in 40 archives to 400.2 MB in
17 archives. The two new runs reused 334.6 MB of initial buffers and accepted
17 single-use archive proofs with no duplicate Godot-side archive hashes.
These measurements end when Main is ready, before authentication or world
arrival. Map construction, actor preparation and arrival rendering still
happen after login.

## Measured result

Four counterbalanced Chrome processes (off/on/on/off), two per arm, used the
same release package, warmed hash cache, Medium quality, full rendering scale,
half map textures and a 60 FPS cap. The fixed Landfall walking/riding route
checked server-confirmed endpoints, first/repeat mounting and dismounting.
All four runs made zero asset requests and reused 243 verified files (1.10 GB).
Timings came from actual engine process ticks, not page animation callbacks.

| Median of each arm's per-run result | Earlier browser scheduling | Deferred preparation |
| --- | ---: | ---: |
| Worst arrival frame | 2,193 ms | 1,396 ms |
| Largest actor body construction | 1,755 ms | 1,193 ms |
| Arrival frame p95 | 22.83 ms | 28.67 ms |
| Gameplay frame p95 | 20.35 ms | 20.56 ms |
| Effective gameplay FPS | 59.16 | 58.98 |

The largest arrival pause fell **36.4%**, and the largest body construction
fell **32.0%**. Spreading work increased arrival p95; steady gameplay FPS did
not improve. Arrival wall time, repeated mounting and peak memory varied, so
these runs do not establish benefits for those measures. Long individual
files and terrain/shader stalls remain.

This measurement used a Core Ultra 9 275HX and RTX 5080 Laptop GPU with Chrome's
ANGLE/Vulkan profile. The same cape WASM hash was used in both arms; dynamic
cloth mode was not separately sampled. It is representative desktop-browser
qualification rather than a hardware-independent performance guarantee.

Actual browser scenery telemetry confirmed 56 offline sidecar hits on this
route. Separate actual-pool checks retained the native generator and exact
geometry/materials, and verified valid hits and invalid/missing fallback with
zero warnings or errors. The local performance evidence is retained in
`.local/browser-performance/qa/actor-ab-fixed-route/`; rejected gate/variable-route
attempts are explicitly excluded from this comparison.
