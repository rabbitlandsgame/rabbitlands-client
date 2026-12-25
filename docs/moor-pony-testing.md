# Moor Pony in-game test

For a current client and server pair, start in Landfall. From the client
checkout, set `$godot` to the path of the supported executable and run

```powershell
python tools/test_moor_pony_in_game.py --godot $godot --landfall
```

The launcher opens the game with a temporary rider on a local server
and a new disposable database. Closing the game stops the server and removes
the test account. The sibling server checkout, Python and Godot 4.7.2 are needed.
The launcher starts with a close camera. Normal zoom and camera controls work.

- Press **R** or click **Mount pony**. Calling takes 1.5 seconds and works while moving.
- Click to travel, or use the ordinary movement keys. **Shift** runs while
  using the keyboard. `#walk` and `#run` also select the movement pace.
- Press **Space** or click **Gallop** while in running mode. Press again to stop
  galloping. Space is reserved for gallop. Endurance lasts eight moving
  seconds and refills over eight seconds outside melee.
- Press **R** or click **Dismount** to return to foot movement. R also cancels a
  summon. Both shortcuts can be changed in **Settings → Controls → Mounts**.

Ride into range and use your normal attack. A melee engagement cancels a
call in progress. A mounted rider on a current client and server can stay
in the saddle, including on a miss. After dismounting, wait for combat to
end before calling again. Death, immobilization, restricted areas, sitting,
gathering, crafting and ground interactions still require being on foot.

The character wears their existing outfit on the v8 pony. Handheld
equipment appears for a combat action and the reins rest on the saddle.
The rider takes up the reins again after the action ends.
Playback follows actual movement speed, with trot cadence reduced to half its
previous rate for review. Walk and gallop cadence are unchanged. The test paces
remain 1.67, 5 and 7.5 metres per second.
Mounting and dismounting switch the pose immediately.

The mounted cape hangs closer down the rider's back and over the pony's
hindquarters at walk and trot. A gentle ripple travels toward the hem at trot.
Galloping gradually lifts the cape into a trailing drape and doubles the ripple
amplitude. Slowing returns it to the closer drape and gentler wave. Standing
still settles the wave. The existing cloth bones retain their material lengths and
shoulder spacing while clearing the animated saddle and rump. Dismounting
restores the normal on-foot cape simulation. The pony retains its original clips.

## Normal Landfall server

The independent server profile enables the Moor Pony for every character on
all published outdoor maps, including all 15 Landfall maps. Nearby objects and
narrow paths do not restrict mounting or automatically dismount the rider.
Ordinary player collision still blocks movement through obstacles.
Ownership is saved automatically on login,
including for characters using an older client. Riding and mount visibility
require `mounts_v1`. Staying mounted through melee also needs
`mounted_melee_v1` and a server that supports it. The visuals, R/Space shortcuts and test paces above
also apply to the normal server.

The compact mount controls follow the player, immediately to the right of the
name and resource bars, with the same outlined-text style and similar font size.

Riding can continue between permitted maps, including gauntlets when the
server enables them. Restricted maps dismount the rider. On reconnect,
the pony remains owned and the character starts on foot.

Operators can disable riding without deleting ownership. Server settings and
deployment instructions are maintained in the private server handbook.

## Review combat offline

Run the six-panel viewer with a local Godot 4.7.2 executable. It uses the
same mount and equipment code as the game. Omit `--melee` to see the bow
and spell review. Add `--mount=giant_rat` after `--melee` to compare all
six actions on one animal. The IDs are in `mount_profiles.gd`.

```powershell
& $godot --path godot-client --windowed --resolution 1500x1000 res://src/dev/mounted_actions_showcase.tscn -- --melee
```

Click a rider to enlarge the panel. Click again to return to the grid.
Press **Space** to pause, **.** to advance one frame while paused, the
**left and right arrows** to turn the cameras and **R** to restart.
Check that the shield stays on the same flank between a cut and a bash.
Watch the two blades alternate during Flurry and the support hand stay on
the shaft during a thrust. After the last block or recoil the reins should
return to the fingers. These are pose checks. Use a local server to check
approach, hit resolution and the response of another character.

```powershell
& $godot --headless --path godot-client --script res://tests/test_mounted_melee.gd -- --all
& $godot --headless --path godot-client --script res://tests/test_mounted_arsenal.gd -- --all
```

## Loopback checks

The separate `--mount-prototype` switch still requires a loopback listener
and uses the original three-map disposable test area. The legacy
`test-moor-pony-in-game.bat` defaults to Four Gates. This route needs
identical Four Gates map digests on both sides. If the test reports a
package mismatch, use `--landfall` with the matching Landfall assets.

```powershell
python tools/test_moor_pony_in_game.py --probe
python tools/test_moor_pony_in_game.py --godot <Godot executable> --smoke
python tools/test_moor_pony_in_game.py --landfall --probe
python tools/test_moor_pony_in_game.py --landfall --godot <Godot executable> --smoke
```

The smoke run drives the real game through mounting, walking, trotting,
galloping and dismounting. Add `--mount-id` to select an animal. Choosing a
mount other than the pony automatically selects Landfall.

### Fight from the saddle

Use `--melee` with `shield`, `sword`, `paired`, `spear`, `greatsword` or
`unarmed` to check an actual engagement. The launcher starts a disposable
Landfall server, equips the rider, mounts through the selection window and
orders an attack on a river otter three tiles away. The check fails if the
rider loses the mount, the active grip differs from the loadout or the
attack fails to reach contact and recover. A miss is a valid combat roll.
For a short weapon, look for a single paw, hoof or claw attack directed
at the otter. A spear can use the rider's downward thrust. Check that the
mount control and combat panel stay clear of each other during the fight.

```powershell
python tools/test_moor_pony_in_game.py --godot $godot --melee shield
python tools/test_moor_pony_in_game.py --godot $godot --mount-id giant_rat --melee sword
python tools/test_moor_pony_in_game.py --godot $godot --mount-id golden_plains_horse --melee spear
python tools/test_moor_pony_in_game.py --godot $godot --mount-id jadefeather_raptor --melee paired --headless
```

Use `--server-root` if the matching server checkout is elsewhere. Keep it on
the same version of the mounted combat protocol as the client. The server
listens only on loopback. The launcher stores game logs under
`.local/qa/moor-pony-game/` and screenshots under `.local/qa/<mount-id>-game/`.
A windowed melee run saves `melee-<loadout>.png` at contact. Use `--headless`
to skip the window and screenshots. The `--probe` check only tests packets
and runs separately from `--melee`.

The original pony integration and source hashes are recorded in
[the develop integration receipt](qa/mounts/moor-pony-develop-integration.json).
