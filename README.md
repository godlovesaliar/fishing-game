# Fishing Game

A cozy pixel-art fishing game in Godot 4. Explore a lake from above, then drop
into a side view under the water to watch fish react to your lure and fight
them on a tension bar.

This is the **vertical slice**: one New England lake ("Loon Pond") with
largemouth bass, smallmouth bass and black crappie. The full plan is in the
design doc.

![Overworld](docs/screenshots/02_overworld_start.png)
![Bobber with nightcrawlers off the dock](docs/screenshots/05_underwater_bobber.png)
![Fight](docs/screenshots/06_fight.png)

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) (standard build, no .NET needed).
2. Open `project.godot` in Godot and press **F5**.

The window opens at 1440x810 (3x the 480x270 base resolution) and scales in
whole steps so the pixels stay crisp.

## Isometric 3D prototype (branch `iso-3d-prototype`)

This branch tries the new visual direction: the lake drawn as low-poly 3D
from a fixed isometric camera, with soft light, dawn fog and day/night
lighting, and a painterly screen filter over it. When the lure lands, the
camera drops to the waterline and shows the fishing view as a cross-section
of the 3D lake: the real lakebed along your cast, with the same weeds, rocks,
logs and dock, and 3D fish. It still plays as a 2D game (along the cast and
down into the water). The same game runs underneath both views, so you can
switch back to the 2D slice and compare.

| Action | PlayStation controller | Keyboard |
|---|---|---|
| Switch 3D isometric / 2D top-down | L3 (press left stick) | V |
| Switch look: Painterly (chosen) or Plain 3D | R3 (press right stick) | C |
| Camp and bait menu (make camp, sleep, cook, dig, seine, trap) | Touchpad, or hold Create / Select | K |
| Skip ahead 3 hours (testing) | | T |
| Zoom (3D) | Right stick up / down | Mouse wheel |

In 3D the stick moves relative to the screen. `godot -s tests/iso_shots.gd`
saves comparison screenshots of each look at dawn, noon, dusk and night to
`tests/screenshots/`.

### PS5 DualSense extras

With a DualSense (USB or Bluetooth), the game also uses its adaptive triggers
and light bar through a small native extension, `addons/dualsense_fx`:

- **R2 resists your reeling**, harder as line tension rises; it buzzes like a
  clicking spool when the drag slips, shudders when the line is about to
  snap, and goes light while a fish jumps. A bite gives R2 a small tick.
- **Light bar** sits on dark lake blue, glows yellow on a bite, and runs
  green to yellow to red with tension during a fight.
- **Casting**: R2 stiffens as the cast loads up and goes slack as you let go; the
  pad knocks at full power, kicks as the lure leaves, and thumps when it lands.
- **Rumble** goes through the extension too, so the two don't fight over
  the controller.

A PS4 controller, or anything else, gets the normal rumble through Godot.
Close Steam (Steam Input) or DS4Windows if the triggers do nothing: they
can hold the controller. The extension's source is in `native/` (see the
header of `native/SConstruct` to rebuild it).

## Controls

A PlayStation controller is primary; keyboard and mouse work fully. On-screen
prompts switch to whichever device you used last.

| Action | PlayStation controller | Keyboard + mouse |
|---|---|---|
| Walk / steer boat | Left stick | WASD |
| Aim cast | Left stick | Mouse |
| Cast (rod out: hold to charge, release) | R2 | Hold LMB or Space |
| Reel | R2 (analog) | LMB or Space |
| Twitch, set the hook, lower rod on a jump | Cross or flick right stick | RMB or Shift |
| Drag down / up | L1 / R1 | Q / E |
| Get in the truck, bait shop, rod out / stow | Square | F |
| Board a boat, dig, chop, hitch the trailer | Hold Square | Hold F |
| Carry the canoe, launch / winch the boat, load / unload the truck | Hold Cross | Hold E |
| In the boat: step ashore, mark a rock | Hold Square | Hold F |
| Tackle box | Triangle | Tab |
| Fish log | Create | L |
| Back, reel in, cut a snagged line | Circle | Esc |
| Controls help | Options | F1 |
| Menus | D-pad or left stick, Cross to select, Circle to close | Arrows, Enter, Esc |

## What's in the slice

- **Top-down lake** built from an ASCII layout (`data/maps/new_england_lake.txt`):
  shore, sand, a dock, a boat ramp, the bait shop, weed beds, lily pads, a rocky
  point and fallen trees, with four depth bands. Ripples near cover hint at
  where fish are active.
- **Jon boat** you can board at the ramp, steer, and step off at any shore or
  dock. A fast outboard spooks shallow fish near where it ran.
- **Casting** with a power meter. Distance depends on the rod and the lure's
  weight (a baitcaster throws heavy lures far and tiny jigs poorly).
- **Side view** sampled from the map along the cast line: the bottom contour,
  weeds, lily pads, rocks, wood and dock pilings all come from the spot you cast
  to. A cast to the left lands on the left and reels back left to right.
- **Fish AI**: each fish cruises, notices the lure, follows, then strikes, nips
  or loses interest. The decision comes from a bait-fit score (prey type, size,
  speed vs. the fish's mood, color vs. water clarity, depth gap, line
  visibility) and an activity level from time of day, weather and water
  temperature. Pausing a lure or twitching it can trigger strikes.
- **Live bait** under a bobber: nightcrawlers, mumpers and golden shiners.
  Baitfish swim on their leash, tug the bobber around, panic when a predator
  closes in, and tire out. Circle hooks set themselves when you start reeling.
- **Hookset window**: wider for treble hooks and sensitive rods. Pull too early
  and you yank it away from the fish; too late and it spits the bait (or steals it).
- **Snags**: open hooks catch in weeds, wood and rock. Pop it free (risky) or
  cut the line and lose the lure.
- **Fight**: tension bar against line strength, with drag that lets line slip.
  Fish run, head-shake, dive and jump (lower the rod in time or the hook can be
  thrown). Too much tension snaps the line and loses the lure; slack lets the
  fish throw the hook; crappie have paper mouths that tear if you horse them.
- **Economy**: keep fish in your creel (8 max) and sell them at the bait shop,
  or release them for a small conservation credit. Buy lures, live bait, rods
  and line. Lost tackle is the main cost.
- **Fish log** with silhouettes for fish you've seen but not caught, personal
  bests, best lure and bronze/silver/gold size badges.
- **Clock and weather**: a day lasts 12 real minutes; dawn and dusk tint both
  views; weather rolls each day.
- **Saves** automatically to `user://save.json` after a catch, after shopping
  and at the end of each day.

Not in the slice yet (from the design doc): more species, other boats, depth
finder, fish fighting into cover and fraying the line, townsfolk requests,
legendary fish, seasons beyond summer, other maps, audio.

## Project layout

```
autoload/          GameInput, DB, WorldClock, FishLog, GameState (singletons)
data/scripts/      Resource classes: FishSpecies, LureData, RodData, LineData, MapData
data/species/      one .tres per species
data/lures/        one .tres per lure or live bait
data/rods/, data/lines/, data/maps/
scripts/core/      BaitFit and FightLogic: pure logic, unit tested
scripts/overworld/ LakeMap (layout -> depth/cover), Player, Boat, water cues
scripts/underwater/UnderwaterView (retrieve, bites, fight, drawing), FishActor (AI)
scripts/ui/        HUD, shop, tackle box, fish log, catch popup, help
tools/             placeholder art and lake layout generators (Python + Pillow)
tests/             logic tests and a scripted playthrough
```

### Adding content

- **A species**: duplicate a `.tres` in `data/species/`, change its numbers and
  sprite, and add it to the map's `species` list and `spawn_weights` in
  `data/maps/new_england_lake.tres`. No code changes.
- **A lure or bait**: add a `.tres` to `data/lures/`. It appears in the shop
  automatically. Its tags (size, depth zone, action, color, prey, hook) are what
  fish score it on.
- **Map edits**: change characters in `data/maps/new_england_lake.txt`
  (legend at the top of the file).
- **Art**: replace any PNG in `assets/art/` with one of the same size. The tile
  order in `tiles.png` is listed in `tools/gen_placeholder_art.py`.

## Tests

```
godot --headless -s tests/run_tests.gd      # bait fit, activity and fight balance checks
godot --headless -s tests/smoke_test.gd     # scripted playthrough of the whole loop
godot --headless -s tests/boat_nav_test.gd  # drives the boat round the island and to every part of the pond
godot --headless -s tests/camp_test.gd      # camping, sleep, energy, cooking, digging and trapping bait
godot --headless -s tests/store_test.gd     # gear, reels, leaders and bite-offs, camp gear, food, the store

Tests use their own save (user://test_save.json) and never touch yours.
godot -s tests/smoke_test.gd                # same, and saves screenshots to tests/screenshots/
```

Both run on every push through GitHub Actions.
