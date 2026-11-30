# gangU

Explore the first-person overworld, start near Sunbound Sanctum, or enter the Forest
Raptor arena from the menu. Step onto the Sanctum seal to start its two-phase fight
in the overworld. Walk into the Forest Raptor clearing to start that fight.
The 2D overworld and its gates are available through their original scene.

Design decisions and their code locations: [ARCHITECTURE.md](ARCHITECTURE.md).
Contributor working agreements: [INSTINCT.md](INSTINCT.md). Agent notes: [CLAUDE.md](CLAUDE.md).

## Tech

- **Godot 4.5.1-stable** (exact version pinned - use this one) + **GDScript**
- Targets all non-mobile desktop platforms and **must run in the browser** (Web/HTML5 export)

## Repo layout

- `project.godot` - project config and the shared input actions.
- `export_presets.cfg` - Web export preset (see "Web export" below).
- `game/first_person/launch_menu.tscn` opens the first-person fight chooser.
- `game/first_person/arena.tscn` runs the Forest Raptor fight.
- `game/first_person/overworld.tscn` contains the two-phase Sunbound Sanctum fight.
- `game/core/main.tscn` is the original 2D main scene (Player + FollowCamera). `game/core/main.gd` mounts every
  run service in code (#512: `AreaLoader` mounts and swaps areas, `TravelService` owns
  fast/map travel, `MusicDirector` owns all music): overworld with outdoor hub services
  (`game/world/overworld.tscn`) <-> dungeons (`game/world/dungeon_*.tscn`).
- `game/` - production scripts grouped by feature, with their scenes alongside them.
- `tests/<feature>/` - existing core harnesses; `tests/support/` holds shared fixtures.
- `data/` - data: spells, enemies, rewards, terrain maps and palettes, gate offering.
- `assets/` - art and audio.
- `tools/showcase/` - scripted gameplay recordings; `tools/sprites/` - sprite packing tools.
- `.github/workflows/` - web build/deploy, the test gate and the Claude agent jobs (ARCHITECTURE.md D20).
- `build/` - local export output, git-ignored.

## Default first-person controls

| Input | Action |
| --- | --- |
| Click or Enter | Start, resume, retry, or continue exploring after a Sanctum victory |
| Mouse | Look and aim |
| WASD | Move |
| Left mouse button | Spell slot 1, Fire Ball by default |
| Right mouse button | Spell slot 2, Mana Shot by default |
| Q | Spell slot 3, Water Shot by default. Press again while the shot is flying to redirect it once. |
| E and R | Spell slots 4 and 5 in the overworld |
| Space | Repeat the last selected spell |
| Shift | Dash |
| Ctrl | Use a spell's alternate cast in the overworld |
| Tab | Open or close the Spell Directory in the overworld |
| F | Interact at a hub counter |
| Esc | Open or close Settings and release the mouse |
| M, **Fight menu**, or **Overworld** | Return to fight selection from the pause or result screen. If you entered an arena from the overworld, you return there. During overworld play, M also opens fight selection. |

Land a spell hit while a charging raptor is cyan to counter its bite.
A counter against the boss triggers a roar and a sequence of close-range attacks.

Open **Settings** to change keybindings, adjust **Master volume**, or show the FPS counter.
The pause menu also has a **Mute** button.
**Unmute** restores the previous volume, even after a restart.

**Web export contract:**

- Preset name: `Web`, output: `build/web/index.html`
- **Thread support OFF** (`variant/thread_support=false`) so the build runs on plain static
  hosting (e.g. GitHub Pages) without COOP/COEP headers. Keep it off unless hosting changes.
- Renderer: `gl_compatibility` (required for broad WebGL2 browser support).

## Setup

1. Install Godot 4.5.1-stable (standard, not .NET): https://godotengine.org/download/archive/4.5.1-stable/
2. Install the matching export templates: in the editor, Editor > Manage Export Templates > Download and Install.
3. Open the project: Project > Import, select this repo's `project.godot`.

## Run (editor)

Press F5 to open the fight menu. Click an option or select it with the arrow keys and press Enter.
Open `game/core/main.tscn` and press F6 to play the original 2D overworld.

## Web export (headless/CI)

```bash
godot --headless --path . --import
mkdir -p build/web
godot --headless --path . --export-release "Web" build/web/index.html
```

Every push to `main` builds and deploys this to GitHub Pages (`.github/workflows/deploy.yml`);
pull requests get a build-only run.

## Web export (editor)

Project > Export > select the `Web` preset > Export Project to `build/web/index.html`.

## Test the browser build locally

```bash
cd build/web && python3 -m http.server 8123
# open http://localhost:8123/
```

The build opens the fight menu. Pick an option, then click inside the game to capture the cursor.

## Testing

Harnesses are `tests/<feature>/test*.gd` scripts that `extend SceneTree`. The suite is deliberately small:
core contracts only (runner/uid hygiene, run state, collision layers, spawn and dungeon data, damage and
on-hit, stats, enemies, spells and progression, shop/currency/relics/rewards, boot and area travel,
death reset, objectives, terrain generation/motion/pathing, save compatibility). Extend the harness that
owns a system instead of adding a per-issue one. A harness passes when its process exits 0 with no script diagnostics.

Run them with the runner. It runs each harness in its own `--headless --fixed-fps 60` process, in
parallel, with a per-test timeout, then prints a summary. It exits 1 if any harness fails, times out
or reports a script error or fails to load:

```bash
godot --headless --path . --script res://tools/run_tests.gd -- terrain mustache   # name filters (substring, any match)
godot --headless --path . --script res://tools/run_tests.gd -- test348 -j 4 --timeout 120
godot --headless --path . --script res://tools/run_tests.gd -- --list            # show what would run
```

Every `.gd` script needs its `.gd.uid` committed next to it (generate it with Godot 4.5.1, e.g.
`godot --headless --path . --import`). `tests/unit/test519_uid_files.gd` fails on a tracked `.gd`
without a tracked `.uid`, or on an orphan `.uid`.

- While iterating locally, pass a filter for the area you changed. The `Tests` workflow
  (`.github/workflows/tests.yml`) runs the whole suite on every pull request and on every push to `main`.
- One harness by hand: `godot --headless --fixed-fps 60 --path . --script res://tests/<feature>/testNNN_topic.gd`.
