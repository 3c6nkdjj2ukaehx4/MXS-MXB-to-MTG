# MXS/MXB to MTG

Play **MX Simulator** and **MX Bikes** tracks in **Motocross The Game**.

## Set up (once)

Close the game. Right-click this folder, choose **Open in Terminal**, and run:

```
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

## Add a track

Copy the track's folder, just as MX Bikes or MX Simulator has it, into the `Mods` folder here. Then
restart the game. That is all.

The track is converted the first time you load it, which can take a few minutes. A console window
shows while that happens. Later loads are quick.

Only unpacked folders work (not `.pkz` or `.zip`). For faster loading, make a file `Mods\quality.txt`
containing `medium` or `low`.

## Play it

1. Start Steam, then run `MotocrossTheGameSteam-Win64-Shipping.exe` in the game's
   `MotocrossTheGame\Binaries\Win64` folder.
2. In Single Race, Training or Private, choose **Mods**, then your track.
3. The screen stays black while the track is built. If nothing happens, press **F10** on the bike.

## Before playing online

The game uses Easy Anti-Cheat. Mods are for offline play without it, and can get you banned online.
Switch them off first:

```
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Off
```

Use `-On` to switch them back, or `-Uninstall` to remove them.

## If something is wrong

- **Black triangles on the ground:** press **F6** slowly, up to four times, and note which press removes
  them. Restart the game to undo it.
- **Trees too dark:** press **F7** to try other lighting. Wrong tree or fence look: **F9**.
- **Wrong ground colours:** press **F8**.
- **Anything else:** the log is `ue4ss\Mods\MTGModTracks\test.txt` in the game's `Win64` folder.

Not working yet: timing gates, skies, and collision on objects.

Only convert tracks you have permission to use. Locked or protected tracks are not supported.

---

To build the converter: Visual Studio 2022 and CMake, then `cmake -S converter -B converter/build` and
`cmake --build converter/build --config Release`. The mod loader is
[UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (MIT licence), downloaded by the install script.
