# What is known about Motocross The Game

From its executable and UE4SS's log (the running game reports Unreal Engine 5.8). Not yet confirmed by the probe.

- Track list: built by `UMTGMenuEntryAction_TrackList::BuildEntriesFromLinkedTable` from `TrackMapDataTable`
  (row struct `FMTGTrackMapData`), filled from JSON static data by `UMTGStaticDataCollectionSystem`.
- Tracks are Unreal levels. Each has an ID, circuits, a category (motocross, supercross, freeride,
  compound, sandbox) and a surface type.
- Race line: `AMTGTrackSpline` (starting, first lap and main splines; it has an `ImportCsv` function),
  chosen by `UMTGEnvironmentSystem`.
- Start gate: `AMTGStartingGate`.
- `ProceduralMeshComponent` and `GeometryFramework` are compiled in, so meshes with collision can be
  built while the game runs.
- Easy Anti-Cheat through Epic Online Services; the game logs when it was not started through it.

## Seen in the running game

- `DT_Tracks_OriginalTracks` (6 rows) and `DT_Tracks_FreerideTracks` (1) under `/Game/Core/StaticData/Track/DataTables`.
  Row: `Slug, Map, TrackTitle, country, Location, Description, FlagTexture, Latitude, Longitude, Surface,
  Category, Availability, Circuits, LoadingScreenTextures`.
- A track is a level with sub-levels `...Gameplay`, `...Props`, `...PCG`, `...Lighting`, `...VFX`. The ground is
  a Landscape (256 components); the race line a `BP_TrackSpline_C` in Gameplay; a 22-slot starting gate;
  Ultra Dynamic Sky and Weather.
- UE4SS needs `signatures/FName_Constructor.lua`. Searching all objects while a level loads crashed the game.

- A row added to the table at run time appears in the track menu and loads.
- A `ProceduralMeshComponent` added with `AddComponentByClass`, using its triangles for collision, can be
  ridden on.

- Objects use the game's materials: `CR/CA` inputs (roughness in alpha) for solid ones, `C/CA` (cut-out in
  alpha) for see-through ones.

## Open questions

- Is the original ground gone for good once its heightfield collision components are destroyed?
- What surface type does the bike physics assume on a built mesh?
- What does `FMTGTrackSplineGateInfo` hold, and do laps and resets follow a replaced race line?
