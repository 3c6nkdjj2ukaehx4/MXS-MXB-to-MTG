# MXS/MXB to MTG

Loads **MX Simulator** and **MX Bikes** tracks into **Motocross The Game**.

## Where it stands

**Work in progress.** Motocross The Game has no custom track support, so this is a mod built from
scratch.

| Part | State |
|---|---|
| Entry per track in the track list, ground you can ride, ground colours | Working |
| Objects and their textures | Being tested |
| Race mode: track built with its start at the game's start gate | Being tested |
| Race line replaced by the track's | Lap line working; start line not on every level |
| Timing gates moved onto the track | Not done: they keep the level's distances |
| A "Mods" category in the main menu | Not done: needs the menu's layout (F6) |
| Sky | Not started |

## Online play and anti-cheat

The game uses Easy Anti-Cheat. This mod only works when the game is started **without** it, by running
`MotocrossTheGameSteam-Win64-Shipping.exe` directly, offline. It does not bypass or imitate the
anti-cheat. **Switch mods off before playing online** (`.\install.ps1 -Off`), or you risk a ban.

## Try a track

1. Close the game and install the mod: `powershell -ExecutionPolicy Bypass -File .\install.ps1`
2. Run `mtgconvert.exe` and drag your MX Bikes or MX Simulator track folder onto it, then pick a
   quality; Enter is original. The result goes into this project's `Mods` folder.
3. Start Steam, then run `MotocrossTheGameSteam-Win64-Shipping.exe` from the game's `Binaries\Win64`.
4. Every track in `Mods` is in the track list under its own name. Load one. For a race, press **F10**
   while at the start gate; in freeride, stop the bike first. The game freezes while the track is built.

| Key | What it does |
|---|---|
| F10 | Builds the track (race: starting at the gate; freeride: under your bike), sets its race line and hides the level |
| F6 | In the main menu: records how the menu is put together (`menu.txt`) |
| F8 | Tries another material on the ground, if its colours look wrong |
| F9 | The same for see-through objects (trees, fences) |

The log is in `Binaries\Win64\ue4ss\Mods\MTGModTracks\test.txt`. Objects have no collision.

Build the converter with Visual Studio 2022 and CMake:

```
cmake -S converter -B converter/build
cmake --build converter/build --config Release
```

The mod loader is [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (MIT licence), downloaded from its
official release by the install script.

Only convert tracks you have permission to use. Locked or protected tracks are not supported.
