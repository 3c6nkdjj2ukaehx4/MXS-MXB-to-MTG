# MXS/MXB to MTG

Play **MX Simulator** and **MX Bikes** tracks in **Motocross The Game**.

## Set up (once)

Close the game. Right-click this folder, choose **Open in Terminal**, and run:

```
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

## Add a track

1. Run `converter\build\Release\mtgconvert.exe`.
2. Drag the track's folder onto the window and press **Enter**.
3. Press **Enter** again for original quality.

The result is written to the `Mods` folder for you, so don't copy tracks in there yourself. Restart the game if it is open.

## Play it

1. Start Steam, then run `MotocrossTheGameSteam-Win64-Shipping.exe` in the game's
   `MotocrossTheGame\Binaries\Win64` folder.
2. In Single Race, Training or Private, choose **Mods**, then your track.
3. The track builds by itself. The screen stays black and the game freezes for a few seconds while it
   does. If nothing happens, press **F10**.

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
