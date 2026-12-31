# Glovebox in the TLD Workshop

You can play with Glovebox in two ways. Pick one:

| | Glovebox app | TLD Workshop |
|---|---|---|
| **What you get** | Glovebox and all of its mods | the same in one file, without the Hose Mod |
| **Updates** | by themselves | you download the new file |
| **Mods by other people** | no | yes, next to Glovebox |
| **How** | [Play with mods](README.md#play-with-mods) | this page |

People with either one can play together.

**[Download CubePixels420-Glovebox.zip](https://github.com/CubePixels420/Glovebox/raw/tldworkshop/CubePixels420-Glovebox.zip)** (21 MB). Don't unzip it.

This way is new, so tell us in the [issues](https://github.com/CubePixels420/Glovebox/issues) when something doesn't work.

## Setting it up

1. **Get the right version of the game.** In Steam, right-click The Long Drive, choose **Properties**, then **Game Versions & Betas**, and pick **new-test**. Start the game once and close it again.
2. **Get TLD Workshop** from [tldworkshop.com/Download](https://tldworkshop.com/Download) and open it.
3. **Install the loader.** Open **Game** in TLD Workshop and press **Install mod loader**. It should say *Ready*.
4. **Add Glovebox.** Drag `CubePixels420-Glovebox.zip` onto the TLD Workshop window, the whole zip. Or open **Installed**, press **Open mods folder** and put it in there yourself.
5. **Play.** Start the game from Steam. Press **Esc** in a world and open **Glovebox**. At the bottom it says *made by CubePixels420* and the version.

## What you have to set

Nothing, it works right away. These are worth a look:

- **You had the Glovebox app before?** Then its version is still in the game, and that one runs. To use the one from this page, close Glovebox, go to the game's folder (in Steam: right-click the game, **Manage**, **Browse local files**) and rename `override.cfg` to `override.cfg.off`. Rename it back to return to the app's version. Don't start the game with the Glovebox app in between.
- **You're the host?** Under **Glovebox > Players** you choose who may spawn things, use tools and more. Without that, only you can.
- **Playing with others:** everybody needs Glovebox, from here or from the app, and best the same version. Who doesn't have it can join, but doesn't see the mods. When you join, Glovebox also names the other mods from TLD Workshop that the host has and you don't.
- **My settings** has a switch for nearly every mod, in case you don't want one of them.

## Updating

Download the file again and replace the old one in the mods folder while the game is closed. Don't keep two of them in there. Your saves, cars and settings stay.

After an update of the game, TLD Workshop may ask you to patch again: press **Patch the game again** under **Game**.

## Where your things are

Press **Windows + R** and open `%APPDATA%\TLD\glovebox`. The mods folder is next to it, in `%APPDATA%\TLD\mods`.


- `cars`: the cars you saved. To take along cars from the Glovebox app, copy them from `glovebox\mods\garage\cars` in the game's folder.
- `music`: put your own mp3, ogg or wav files here for the radio.
- `log.txt`: what happened. Send this one when you report a problem.

## It doesn't work

- **No Glovebox in the menu:** look in TLD Workshop under **Game** whether it says *Ready*, and under **Installed** whether Glovebox is there. The file has to end in `.zip` and be right in the mods folder, not in a folder inside it.
- **"The game is running" when you install:** the game is still open in the background. End `TheLongDrive` in the Task Manager under **Details**, or restart the PC.
- **The version in the menu isn't the one you downloaded:** the Glovebox app's version is running. See *What you have to set*.
- **Anything else:** take the other mods out of the mods folder and try again. If it works then, tell us which mod it was.

## Taking it out

Delete the zip from the mods folder. Save your game without Glovebox's cars and things in it first, because they're gone without Glovebox.

---

Glovebox is made by CubePixels420. TLD Workshop and its mod loader are made by other people of the community ([TLDModding](https://github.com/TLDModding)). Every file in the zip is listed with its SHA-256 in [fingerprints.txt](https://github.com/CubePixels420/Glovebox/raw/tldworkshop/fingerprints.txt).
