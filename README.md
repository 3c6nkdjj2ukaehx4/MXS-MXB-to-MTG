# MXS/MXB to MTG

Loads **MX Simulator** and **MX Bikes** tracks into **Motocross The Game**.

## Where it stands

**Early work: only the ground of a converted track, with its colours, loads so far.** Motocross The Game has no custom track
support, so a mod has to be written first.

| Step | State |
|---|---|
| 1. Get a mod running inside the game | Done |
| 2. Record how tracks, splines and levels are put together | Done |
| 3. Add an entry to the in-game track list | Done |
| 4. Ride on ground the mod builds | Done |
| 5. Load the ground of a converted MX Bikes or MX Simulator track | Being tested |
| 6. Ground colours | Being tested |
| 7. Objects and sky | Not started |
| 8. Race line, start gate and laps | Not started |
| 9. Pick a custom track from the menu | Not started |

## Online play and anti-cheat

The game uses Easy Anti-Cheat. This mod only works when the game is started **without** it, by running
`MotocrossTheGameSteam-Win64-Shipping.exe` directly, offline. It does not bypass or imitate the
anti-cheat. **Switch mods off before playing online** (`.\install.ps1 -Off`), or you risk a ban.

## Try a track

1. Close the game and install the mod: `powershell -ExecutionPolicy Bypass -File .\install.ps1`
2. Run `mtgconvert.exe` and drag your MX Bikes or MX Simulator track folder onto it. The first time, it
   asks for the game's `Binaries\Win64` folder.
3. Start Steam, then run `MotocrossTheGameSteam-Win64-Shipping.exe` from that folder.
4. Load any track. Once you are riding, press **F10** and wait; the game freezes while the ground is built.

F11 tries the ground picture on other materials from the game, if it looks wrong. The converted track replaces the ground of the level you loaded, with its start under your bike. The log
is in `Binaries\Win64\ue4ss\Mods\MTGModTracks\test.txt`.

Build the converter with Visual Studio 2022 and CMake:

```
cmake -S converter -B converter/build
cmake --build converter/build --config Release
```

The mod loader is [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (MIT licence), downloaded from its
official release by the install script.

Only convert tracks you have permission to use. Locked or protected tracks are not supported.
