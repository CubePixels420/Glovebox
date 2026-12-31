# Making mods in this repo

Read this first if you're an AI coding agent (Codex, Claude Code and others) or a person making a mod.

## What this is

Mods for The Long Drive on Steam's `new-test` branch. The game runs on Godot 4.8 and its scripts are GDScript. A mod is a folder in `workshop/mods/`. The Glovebox app reads `workshop/index.txt` from the `main` branch and installs mods from it, so whatever is on `main` is what players get.

## A mod

```
workshop/mods/my-mod/
  mod.txt     name=, version=, author=, about=   (all four are needed; `part=yes` is only for Glovebox's own features)
  mod.gd      extends Node
```

```gdscript
extends Node

var glovebox: Node            # filled in before _ready

func _ready() -> void:
	glovebox.add_switch("my_switch", "Label", "Tooltip", true, func(on: bool) -> void: print(on))
	glovebox.add_item("Old bicycle", "res://addons/tld_items/tld_bike.tscn", "Shown when you hover over the button")

func car_added(car: Node) -> void:   # every car, once it's ready
	glovebox.say("A car: " + str(car.name))
```

- `glovebox.add_switch(key, label, about, default, changed)`: a switch on the Glovebox page of the game's settings. `changed` runs at the start and on every flip.
- `glovebox.add_item(label, what, about, group, settings, first)`: something to spawn from the Glovebox page in the pause menu. It's always under Modded; `group` (`"Vehicle parts"`, `"Vehicles"`, `"Weapons"`, `"NPC"`) also puts it there. `settings` names a panel and gives the item a settings icon that opens it. `what` is a scene, a scene path, `{ scene, data }`, or a function that returns one of those. Only `label` and `what` are needed.
- Everything added with `add_item` can also be found out in the world. `glovebox.items[-1]["found"] = { chance = 1.0, big = false, garage = true, with = ["Another item"] }` right after it says how: `chance = 0.0` keeps it in the menu, `big` puts it outside a building instead of on a shelf, `garage` is for cars, `with` lays more things next to it.
- `glovebox.add_panel(make, title)`: a panel of your own controls. `make` returns a new Control. `glovebox.keep(key, value)` and `glovebox.kept(key, default)` remember things between games.
- `glovebox.add_choice(key, label, about, ["Off", "Low", "High"], default, changed, page)`: a setting with several choices. `changed` gets the number. `page` is optional and makes a heading of its own.
- `glovebox.add_tool(label, function, about)`: a button on the Tools tab of the Glovebox page that runs a function.
- `glovebox.say(text)`: writes to `glovebox/log.txt` in the game folder. `glovebox.once(key, text)` writes it only the first time.
- `workshop/mods/low-gravity` is the smallest working example. `fast-parts` adds spawnable parts.

In the game, the folder ends up at `res://glovebox/mods/my-mod/`. Load your own files with `preload("other.gd")`.

## The game's own code

It isn't in this repo and must not be added to it. `tools/peek/Peek.cs` copies the scripts out of your own installed game so you can read them on your computer. Useful places:

- `res://addons/alapok_vehicle/`: cars. `vehicle.gd`, `vehicle_mount.gd` (parts that come off), `vehicle_opening.gd` (doors and lids)
- `res://addons/tld_items/`: this game's cars, engines, items, weather and world
- `res://addons/alapok_net/`: multiplayer. `alapok_menu/`: menus. `alapok_core/`: settings

## Rules

- Don't copy the game's scripts, models, textures or sounds into a mod. Load them from `res://` instead.
- Only add models or sounds whose licence allows it, and name the maker in `mod.txt` or a `CREDITS.txt`.
- Mod files can be `.gd .txt .cfg .md .glb .png .jpg .ogg .wav .json`. No programs.
- Don't use `OS.execute`, `OS.shell_open`, networking of your own, or files outside `res://glovebox/mods/<your mod>/`. Mods run with the player's full rights, so a pull request that does this is turned down.
- Check that a node or property exists before using it. The game updates often.
- Multiplayer: only the owner of a car may change its physics (`NetEntity.owner_peer`), and only the host spawns or removes things. Use the game's own openings, mounts and `net_sync` group, because those are already shared between players.
- Extra mods are shared with players who join: the host's game sends their names, and Glovebox gets missing ones from this folder. So nothing from the host's computer may be needed to run your mod.
- Static typing, tabs, short comments that say why.

## Before you commit

1. Raise `version=` in the `mod.txt` of every mod you changed.
2. Add a line to the top section of `CHANGELOG.md`. If the idea came from a player and not from the owner, end the line with `(suggested by Name)`.
3. If players have to do something to use it, add or change its part in `HOWTO.md`: short steps, with the keys.
4. Run `python3 tools/publish.py`. It checks the mods and rewrites `workshop/index.txt` and the zip in `download/`.
5. Try it in the game: copy `workshop/mods/my-mod` to `The Long Drive/glovebox/mods/`, start the game, and read `glovebox/log.txt`.
6. Commit all of it together.
7. After pushing, run `python3 tools/pack.py --put`. It updates the version for TLD Workshop, on the branch `tldworkshop`.
8. Commit under the owner's name, not your own: `git config user.name "CubePixels420"` and `git config user.email "CubePixels420@users.noreply.github.com"`, with no `Co-authored-by` lines.

The history was rewritten on December 31, 2026. If your copy of the repo is older than that, don't merge or push it: move your uncommitted changes aside, make a fresh clone and put them back in there.
