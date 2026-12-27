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

## Open questions

- Is the ground an Unreal Landscape, and can it be hidden and replaced by a built mesh?
- Does the bike physics work on an ordinary mesh, and how does it decide the surface type?
- Can a row added to `TrackMapDataTable` at run time be selected in the menu?
