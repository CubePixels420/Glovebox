# Glovebox, a mod loader for The Long Drive

A free mod loader and mod manager for The Long Drive (TLD), with 50+ mods that work in multiplayer: helicopters, police, NOS, superchargers, trailers, new maps and more. For the new Godot version on Steam's `new-test` branch.

**Clips and news on TikTok: [@glovebox.tld](https://www.tiktok.com/@glovebox.tld)**

![Flying the helicopter with a friend in multiplayer](art/helicopter.webp)

*The helicopter mod, in multiplayer*

![Glovebox](art/play.png)

## Play with mods

1. In Steam, right-click The Long Drive, choose **Properties**, then **Game Versions & Betas**, and pick **new-test**.
2. Download `Glovebox.exe` from the [latest release](https://github.com/CubePixels420/Glovebox/releases/latest) and open it. It isn't signed, so Windows may warn you: choose **More info**, then **Run anyway**.
3. Press **Install mods**, then **Play**.
4. Not sure how something works? **[How to use the mods](HOWTO.md)**

Everyone you play with should have the same mods. Mods update by themselves each time you open Glovebox, and it tells you when a new Glovebox is out.

You need your own copy of the game on Steam.

### With TLD Workshop

Glovebox can also run mods from TLD Workshop: [how to import them](HOWTO.md#mods-from-tld-workshop).

You already use [TLD Workshop](https://tldworkshop.com), or want mods from other people too? All of Glovebox also comes as one mod for it: **[download the zip](https://github.com/CubePixels420/Glovebox/raw/tldworkshop/CubePixels420-Glovebox.zip)** and follow **[the steps](TLDWORKSHOP.md)**.

### Without the app

Download [Glovebox-new-test.zip](https://github.com/CubePixels420/Glovebox/raw/main/download/Glovebox-new-test.zip). In Steam, right-click the game and choose **Manage**, then **Browse local files**. Unzip everything into that folder, so `override.cfg` is next to `TheLongDrive.exe`. To take the mods out, delete `override.cfg` and the `glovebox` folder.

## The mods

![The Mods page](art/mods.png)

**[How to use them](HOWTO.md)**: every mod, step by step. **[See them all](workshop/)** or **[make your own](AGENTS.md)**, by hand or with Codex. [What's new](CHANGELOG.md)

In the game, there's a **Glovebox** page in the settings. Open **Glovebox** in the pause menu to change **My settings** on any server. Guests can browse installed mod items in **Catalog**. The host can grant **Spawn** and **Tools** access under **Players**.

## The older `beta` version

Glovebox also sets up mods for Steam's `beta` branch: BepInEx, an in-game menu, optional lag fixes, save backups and TLD RevaMP, which replaces that version's multiplayer. It switches over by itself when you change the version in Steam.

## Code

- `src/`: the app
- `menu/`: the in-game menu
- `plugin/`: the lag fixes
- `test/`: tests
- `workshop/`: the mods for `new-test`
- `tools/`: `publish.py` checks the mods and lists them; `peek/` reads the game's scripts from your own copy

`build.sh` builds with Mono's `mcs`. Edit the paths at the top: `M` is the game's `TheLongDrive_Data/Managed` folder and `B` is BepInEx's `core` folder.

### Putting out changes

**Mods:** follow the last section of [AGENTS.md](AGENTS.md). Players get them as soon as they're on `main`.

**For the TLD mod loader:** after publishing mods, `python3 tools/pack.py --put` packs everything into one mod and puts it where [TLDWORKSHOP.md](TLDWORKSHOP.md) links to.

**The app:** raise the version in `src/Program.cs` and `src/app.rc`, add it to `CHANGELOG.md`, and run `build.sh`. Then make a GitHub release tagged `v` plus the version, such as `v1.5`, and attach `out/Glovebox.exe` and `out/version.txt` with those names.

## Credits

This is a fan-made tool, not from the game's developers. The Long Drive is made by Genesz, and none of its files are included here. BepInEx is under the MIT license, and the Barlow and Liberation Sans fonts are under the SIL Open Font License. Their licenses are in `assets/NOTICES.txt`. TLD RevaMP is by its own authors under GPL-3.0 and is downloaded from its own GitHub page.
