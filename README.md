# MXS/MXB to MTG

Loads **MX Simulator** and **MX Bikes** tracks into **Motocross The Game**.

## Where it stands

**Early work: it does not load tracks yet.** Motocross The Game has no custom track support, so a mod has
to be written first. What exists now is a probe that records how the game defines its tracks.

| Step | State |
|---|---|
| 1. Get a mod running inside the game | Ready to test |
| 2. Record how tracks, splines and levels are put together | Ready to test |
| 3. Add an entry to the in-game track list | Not started |
| 4. Build the ground and objects of a converted track in the game | Not started |
| 5. Race line, start gate and laps | Not started |
| 6. Converter for MX Bikes and MX Simulator tracks | Not started |

## Online play and anti-cheat

The game uses Easy Anti-Cheat. This mod only works when the game is started **without** it, by running
`MotocrossTheGameSteam-Win64-Shipping.exe` directly, offline. It does not bypass or imitate the
anti-cheat. **Switch mods off before playing online** (`.\install.ps1 -Off`), or you risk a ban.

## Run the probe

1. Close the game.
2. In PowerShell, in this folder: `powershell -ExecutionPolicy Bypass -File .\install.ps1`
3. Start Steam, then run `MotocrossTheGameSteam-Win64-Shipping.exe` from the game's `Binaries\Win64` folder.
4. Wait a few seconds in the main menu, open the track selection, then load any track and wait until you
   are on it for about half a minute.
5. Quit. The report is in `Binaries\Win64\ue4ss\Mods\MTGTrackProbe\probe.txt`.

The mod loader is [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (MIT licence), downloaded from its
official release by the install script.

Only convert tracks you have permission to use. Locked or protected tracks are not supported.
