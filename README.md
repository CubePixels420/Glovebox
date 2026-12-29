# Glovebox

A simple mod loader for the Unity versions of The Long Drive, made for Steam's `beta` branch.

![The Play page](art/play.png)

- Sets up BepInEx, your mods and save backups, then starts the game through Steam
- In-game menu to spawn items, fly and fix cars (host only, from the pause menu or F7)
- One-click install of TLD RevaMP, which replaces the game's multiplayer
- Friend codes that show which mods or game files don't match
- Optional lag fixes
- Updates itself

## Install

1. In Steam, right-click The Long Drive, choose **Properties**, then **Game Versions & Betas**, and pick **beta**.
2. Download `Glovebox.exe` from the [latest release](https://github.com/CubePixels420/Glovebox/releases/latest) and open it. It isn't signed, so Windows may warn you: choose **More info**, then **Run anyway**.
3. Click **Set up mods**, then **Play**.

You need your own copy of the game on Steam.

## Optional mod • Hot Dog

[Download Glovebox.HotDog.dll](https://github.com/CubePixels420/Glovebox/raw/refs/heads/main/plugin/Glovebox.HotDog.dll) and select it in **Mods → Add mods** with the game closed. Requires the Unity beta and Glovebox's BepInEx setup.

Start peeing in a world and turn the camera to swing a mustard-covered hot dog. It disappears when you stop. The prop is local and cosmetic. Disable it from the Mods page like any other plugin.

To rebuild it separately, use the same M and B paths as in build.sh and run this from the repository root.

```sh
mcs -target:library -optimize+ -out:plugin/Glovebox.HotDog.dll plugin/HotDog.cs "-r:$B/BepInEx.dll" "-r:$M/UnityEngine.dll" "-r:$M/UnityEngine.CoreModule.dll" "-r:$M/UnityEngine.PhysicsModule.dll" -r:/usr/lib/mono/4.5/Facades/netstandard.dll
```

## Playing with friends

Everyone needs the same Glovebox version, the same mods and the multiplayer fix from the Mods page. Press F11 in a world to host or join.

## Code

- `src/`: the app
- `menu/`: the in-game menu
- `plugin/`: the lag fixes
- `test/`: tests

`build.sh` builds with Mono's `mcs`. Edit the paths at the top: `M` is the game's `TheLongDrive_Data/Managed` folder and `B` is BepInEx's `core` folder.

### Putting out a new version

1. Raise the version in `src/Program.cs` and `src/app.rc`, then run `build.sh`.
2. Make a GitHub release tagged `v` plus the version, such as `v1.4`.
3. Attach `out/Glovebox.exe` and `out/version.txt`, keeping those names.

## Credits

This is a fan-made tool, not from the game's developers. The Long Drive is made by Genesz, and none of its files are included here. BepInEx and Mono.Cecil are under the MIT license, and the Barlow font is under the SIL Open Font License. Their licenses are in `assets/NOTICES.txt`. TLD RevaMP is by its own authors under GPL-3.0 and is downloaded from its own GitHub page.
