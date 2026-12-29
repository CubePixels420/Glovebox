# Glovebox mods

Every mod for the `new-test` branch. Glovebox installs them from here.

| Mod | What it does |
| --- | --- |
| [FPS boost](mods/fps-boost) | Makes the most expensive drawing cheaper where you won't notice, with its own settings page. |
| [Interiors](mods/interiors) | Gloveboxes open and hold your things, windows roll to any height, and minivan rear seats come out. |
| [Crash damage](mods/crash) | Hit something hard and doors, bumpers and wheels come off. Hit it harder and there is blood. Uses the old version's rules. |
| [Fast engine and grip wheels](mods/fast-parts) | A very fast engine that fits any car, and high-grip wheels. Spawn them from Mods in the pause menu. |
| [Mirrors and visors](mods/mirrors) | The rear-view mirror turns to the passenger, and sun visors stay where you put them. |
| [Driver bot](mods/driver-bot) | A robot for the driver seat. It drives along the road, stops at buildings and only goes with someone on board. |
| [RV](mods/rv) | A 1970s camper to drive and live in. Everything in it opens. |
| [Hose Mod](mods/hose-mod) | Tap the pee key to toggle a tan hose that curves up above your lap and avoids solid obstacles. |
| [Punching switch](mods/punching) | A setting that turns punching off. |
| [Low gravity](mods/low-gravity) | A setting that makes cars and loose things fall slowly. Off until you turn it on. Also a small example for modders. |

## Add your own

1. Fork this repo and make a folder in `mods/`. [AGENTS.md](../AGENTS.md) explains what goes in it, for you or for Codex.
2. Run `python3 tools/publish.py`.
3. Open a pull request.
