# MXS/MXB to MTG

Loads **MX Simulator** and **MX Bikes** tracks into **Motocross The Game**.

## Where it stands

**Early work: it does not load custom tracks yet.** Motocross The Game has no custom track support, so a
mod has to be written first.

| Step | State |
|---|---|
| 1. Get a mod running inside the game | Done |
| 2. Record how tracks, splines and levels are put together | Done |
| 3. Add an entry to the in-game track list | Being tested |
| 4. Ride on ground the mod builds | Being tested |
| 5. Build a converted track's ground and objects | Not started |
| 6. Race line, start gate and laps | Not started |
| 7. Converter for MX Bikes and MX Simulator tracks | Not started |

## Online play and anti-cheat

The game uses Easy Anti-Cheat. This mod only works when the game is started **without** it, by running
`MotocrossTheGameSteam-Win64-Shipping.exe` directly, offline. It does not bypass or imitate the
anti-cheat. **Switch mods off before playing online** (`.\install.ps1 -Off`), or you risk a ban.

## Run the current test

1. Close the game.
2. In PowerShell, in this folder: `powershell -ExecutionPolicy Bypass -File .\install.ps1`
3. Start Steam, then run `MotocrossTheGameSteam-Win64-Shipping.exe` from the game's `Binaries\Win64` folder.
4. Open the track list and look for **MOD TEST**.
5. Load any track. While riding on flat ground, press **F9**: a ramp should appear a few metres ahead.

The log is in `Binaries\Win64\ue4ss\Mods\MTGModTracks\test.txt`. `tools\MTGTrackProbe` is the earlier
probe that recorded how the game is put together.

The mod loader is [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (MIT licence), downloaded from its
official release by the install script.

Only convert tracks you have permission to use. Locked or protected tracks are not supported.
