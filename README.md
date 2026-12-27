# MXS/MXB to MTG

Play MX Simulator and MX Bikes tracks in Motocross The Game.

1. Install once, with the game closed: `powershell -ExecutionPolicy Bypass -File .\install.ps1`
2. Drop tracks (folder, `.zip` or `.pkz`) into `Mods`.
3. Run `MotocrossTheGameSteam-Win64-Shipping.exe` and pick your track under **Mods**.

Offline only. Before playing online run `.\install.ps1 -Off`, or you risk a ban.

The converter comes built. To rebuild it: `cmake -S converter -B converter/build; cmake --build converter/build --config Release`

Only use tracks you have permission to use.
