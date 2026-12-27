-- MTGModTracks: loads a converted MX Bikes or MX Simulator track into a Motocross The Game level.
--
--   F7   try other lighting on trees     F8  another ground material     F9  another tree material
--   F10  build the track by hand, if it did not happen by itself
--
-- The main menu gets a "Mods" event category listing every track in the project's Mods folder. A track
-- picked there is built by itself as soon as the rider appears.
--
-- Every step is written to test.txt before it is tried, so a crash shows where it happened.
-- This runs only when the game is started without Easy Anti-Cheat, and does not touch it.

local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]Scripts[/\\][^/\\]+$") or "."
local log_path = here .. "/test.txt"
local function log(line)
    local file = io.open(log_path, "a")
    if file then
        file:write(line, "\n")
        file:close()
    end
end

do
    local file = io.open(log_path, "w")
    if file then
        file:write("MTGModTracks " .. os.date() .. "\n")
        file:close()
    end
end

local function valid(object)
    if object == nil then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result
end

local function try(fn, fallback)
    local ok, result = pcall(fn)
    if ok then return result end
    return fallback
end

local function step(what, fn)
    log(what .. " ...")
    local ok, result = pcall(fn)
    if not ok then
        log("  failed: " .. tostring(result))
        return nil
    end
    log("  ok")
    return result
end

local function read_file(path, mode)
    local file = io.open(path, mode or "r")
    if not file then return nil end
    local data = file:read("a")
    file:close()
    return data
end

local function on_key(key, name, fn)
    RegisterKeyBind(key, function()
        ExecuteInGameThread(function()
            log(name .. " pressed")
            local ok, problem = pcall(fn)
            if not ok then log(name .. " error: " .. tostring(problem)) end
            log(name .. " done")
        end)
    end)
end

---------------------------------------------------------------- the game's data

local function properties(struct)
    local list = {}
    pcall(function()
        struct:ForEachProperty(function(property)
            list[#list + 1] = { name = property:GetFName():ToString(), kind = property:GetClass():GetFName():ToString(),
                                property = property }
        end)
    end)
    return list
end

-- Calls visit(path, entry, container) for every value an object holds, going into structures.
local function walk(object, visit)
    local function look(container, struct, path, depth)
        for _, p in ipairs(properties(struct)) do
            local at = path .. p.name
            if p.kind == "StructProperty" then
                local inner = depth < 3 and try(function() return p.property:GetStruct() end)
                local value = inner and try(function() return container[p.name] end)
                if value then look(value, inner, at .. ".", depth + 1) end
            else
                visit(at, p, container)
            end
        end
    end
    local class = try(function() return object:GetClass() end)
    local seen = 0
    while class and valid(class) and seen < 6 do
        look(object, class, "", 0)
        class = try(function() return class:GetSuperStruct() end)
        seen = seen + 1
    end
end

---------------------------------------------------------------- the Mods folder

-- install.ps1 writes the folder's path beside the mod.
local mods_folder = (read_file(here .. "/mods_dir.txt") or ""):match("^%s*(.-)%s*$")
if mods_folder == "" then mods_folder = here .. "/../../../Mods" end

local function track_details(folder)
    local text = read_file(folder .. "/track.txt")
    if not text then return nil end
    local function value(key) return text:match("%f[%a]" .. key .. "=([^\r\n]*)") or "" end
    local title = value("title")
    if title == "" then return nil end
    local preview = folder .. "/preview.png"
    if not read_file(preview, "rb") then preview = folder .. "/ground.png" end
    return { title = title, location = value("location"), description = value("description"), preview = preview }
end

local function find_tracks()
    local found = {}
    local function add(name)
        local folder = mods_folder .. "/" .. name
        local track = track_details(folder)
        if track then
            track.name, track.folder = name, folder
            track.row = "mod_" .. name:lower():gsub("[^%w]", "_")
            found[#found + 1] = track
        end
    end
    local ok, list = pcall(io.popen, 'dir /b /ad "' .. mods_folder:gsub("/", "\\") .. '" 2>nul')
    if ok and list then
        for name in list:lines() do add(name) end
        list:close()
    else
        log("the Mods folder cannot be listed; only the last converted track is offered")
        local current = read_file(mods_folder .. "/current.txt")
        if current then add(current:match("^%s*(.-)%s*$")) end
    end
    return found
end

local tracks = find_tracks()
log(#tracks .. " tracks in " .. mods_folder)

---------------------------------------------------------------- the "Mods" category in the main menu

-- The menu is made of MTGMenuEntryData objects. An event category either leads to further entries
-- (Motocross, then Original Tracks) or shows the rows of a data table straight away. "Mods" is the
-- second kind: a copy of a track list, pointed at a table of our own.
local menu = "/Game/Core/UI/Menu/_Datas/Events/"
local lists = { -- the menu that holds the categories, and the track list to copy
    { "Casual/DA_Casual_SingleRace", "Casual/Tracks/DA_Casual_OriginalTracks" },
    { "Training/DA_Events_Training", "Training/Tracks/DA_Training_OriginalTracks" },
    { "Private/DA_Events_Private", "Private/Tracks/DA_Private_OriginalTracks" },
}
local table_path = "/Game/Core/StaticData/Track/DataTables/DT_Tracks_OriginalTracks.DT_Tracks_OriginalTracks"
local source_row = "swedishmidsummercarnage" -- the level a mod track is built in

local function asset(path)
    local name = path:match("[^/]+$")
    local object = StaticFindObject(menu .. path .. "." .. name)
    return valid(object) and object or nil
end

local made = 0
local function copy_of(template, name)
    made = made + 1
    local object = StaticConstructObject(template:GetClass(), template:GetOuter(), FName(name .. "_" .. made),
        0, 0, false, false, template)
    assert(valid(object), "could not create " .. name)
    return object
end

-- What the menu and the loading screen say about a track.
local function describe_row(row, track)
    row.TrackTitle = FText(track.title)
    pcall(function() row.Location = FText(track.location) end)
    pcall(function() row.Description = FText(track.description) end)
    pcall(function() row.country = FText("Mods") end)
end

local function new_track_table()
    local source = StaticFindObject(table_path)
    assert(valid(source), "the game's track table is not loaded")
    local first = source:FindRow(source_row)
    assert(first, "the track to copy is missing")
    local data = copy_of(source, "DT_Tracks_Mods")
    -- A new object comes back as a plain one; looked up by its path, it has the functions of a table.
    data = StaticFindObject((data:GetFullName():match("^%S+%s+(.+)$")))
    assert(valid(data), "the new track table cannot be found")
    if not valid(data.RowStruct) then data.RowStruct = source.RowStruct end
    for _, track in ipairs(tracks) do
        -- The slug stays the copied track's, so the game loads that level as usual.
        data:AddRow(track.row, first)
        describe_row(data:FindRow(track.row), track)
    end
    return data
end

local function array_list(array)
    local list = {}
    array:ForEach(function(_, element) list[#list + 1] = element:get() end)
    return list
end

-- Sets an array of objects, and checks that it took.
local function set_array(owner, field, values)
    pcall(function() owner[field] = values end)
    if owner[field]:GetArrayNum() ~= #values then
        for i, value in ipairs(values) do owner[field][i] = value end
    end
    assert(owner[field]:GetArrayNum() == #values, "the menu list could not be changed")
end

local function add_category(parent_path, list_path)
    local parent, list = asset(parent_path), asset(list_path)
    if not (parent and list) then return end
    local entries = array_list(parent.LinkedDataAssets)
    for _, entry in ipairs(entries) do
        if valid(entry) and entry:GetFullName():find("DA_Mods") then return end
    end

    local ours = copy_of(list, "DA_Mods")
    ours.EntryId = FName("Mods")
    ours.PrimaryLabel = FText("Mods")
    ours.LinkedDataTable = new_track_table()

    entries[#entries + 1] = ours
    set_array(parent, "LinkedDataAssets", entries)
    log("Mods category added to " .. parent_path)
end

local problems = {}
if #tracks > 0 then
    -- Looked at again every few seconds, because returning to the menu can load it afresh. These are
    -- lookups by path, not searches, so they are harmless while something is loading.
    LoopInGameThreadWithDelay(2000, function()
        for _, paths in ipairs(lists) do
            local ok, problem = pcall(add_category, paths[1], paths[2])
            if not ok and not problems[tostring(problem)] then
                problems[tostring(problem)] = true
                log("menu error: " .. tostring(problem))
            end
        end
        return false
    end)
end

-- What the game's loading screen holds, written to loading.txt: to see where its picture and texts
-- come from. Each value is read by its declared type, because asking an empty reference for anything
-- crashes the game.
local records = 0
local function record_loading(when)
    if records >= 12 then return end
    records = records + 1
    local out = io.open(here .. "/loading.txt", records == 1 and "w" or "a")
    if not out then return end
    local function write(line)
        out:write(line, "\n")
        out:flush()
    end
    local function describe(object)
        if not valid(object) then return "none" end
        local class = try(function() return object:GetClass():GetFName():ToString() end, "?")
        local text = class .. " " .. try(function() return object:GetFullName() end, "?")
        if class:find("TextBlock") then
            text = text .. " text=" .. tostring(try(function() return object:GetText():ToString() end))
        elseif class == "Image" then
            text = text .. " shows=" .. try(function()
                local resource = object.Brush.ResourceObject
                return valid(resource) and resource:GetFullName() or "nothing"
            end, "?")
        end
        return text
    end
    write("== " .. when)
    for _, class in ipairs({ "MTGLoadingScreenSystem", "MTGLoadingScreenWidget" }) do
        local object = FindFirstOf(class)
        write(class .. ": " .. describe(object))
        if valid(object) then
            walk(object, function(path, p, container)
                write("  ." .. path .. " (" .. p.kind .. ") ...")
                if p.kind == "ObjectProperty" or p.kind == "ClassProperty" then
                    write("      " .. describe(try(function() return container[p.name] end)))
                elseif p.kind == "TextProperty" or p.kind == "NameProperty" or p.kind == "StrProperty" then
                    write("      " .. tostring(try(function() return container[p.name]:ToString() end)))
                elseif p.kind == "ArrayProperty" then
                    write("      entries: " .. tostring(try(function() return container[p.name]:GetArrayNum() end)))
                end
            end)
        end
    end
    out:close()
    log("  loading screen recorded (" .. when .. ")")
end

-- The loading screen describes the level being loaded, which is Swedish Midsummer's. While a mod
-- track is chosen, that entry of the game's table is made to describe it, and is put back afterwards.
local KEEP = 0x40000000 -- the engine's flag for objects it must not throw away
local backup, holder, dressed
local previews = {}

local function kept(class_path, name)
    local class = StaticFindObject(class_path)
    local object = StaticConstructObject(class, StaticFindObject("/Engine/Transient"), FName(name), 0, KEEP)
    assert(valid(object), "could not create " .. name)
    return object
end

local function original_copy()
    if backup and valid(backup) then return backup end
    local source = StaticFindObject(table_path)
    local object = StaticConstructObject(source:GetClass(), StaticFindObject("/Engine/Transient"),
        FName("DT_Mods_Backup"), 0, KEEP, false, false, source)
    object = StaticFindObject((object:GetFullName():match("^%S+%s+(.+)$")))
    if not valid(object.RowStruct) then object.RowStruct = source.RowStruct end
    object:AddRow("original", source:FindRow(source_row))
    backup = object
    return backup
end

local function show_preview(row, track)
    local controller = FindFirstOf("PlayerController")
    local rendering = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local system = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local picture = previews[track.preview]
    if not (picture and valid(picture)) then
        picture = rendering:ImportFileAsTexture2D(controller:GetWorld(), track.preview)
        assert(valid(picture), "the preview picture did not load")
        previews[track.preview] = picture
    end
    -- Something has to hold on to the picture, or it is discarded while the level loads.
    holder = holder or {}
    if not (holder[track.preview] and valid(holder[track.preview])) then
        local asset = kept("/Script/Engine.SlateBrushAsset", "MTGPreview" .. track.row)
        asset.Brush.ResourceObject = picture
        holder[track.preview] = asset
    end
    local count = row.LoadingScreenTextures:GetArrayNum()
    log("  loading screen pictures to replace: " .. count)
    local reference = system:Conv_ObjectToSoftObjectReference(picture)
    if count == 0 then
        row.LoadingScreenTextures = { reference }
    else
        for i = 1, count do row.LoadingScreenTextures[i] = reference end
    end
    log("  loading screen pictures now: " .. row.LoadingScreenTextures:GetArrayNum())
end

local function dress(track)
    step("describing the track on the loading screen", function()
        local data = StaticFindObject(table_path)
        local copy = original_copy()
        data:AddRow(source_row, copy:FindRow("original"))
        dressed = true
        describe_row(data:FindRow(source_row), track)
    end)
    step("putting its picture on the loading screen", function()
        show_preview(StaticFindObject(table_path):FindRow(source_row), track)
    end)
end

local function undress()
    if not dressed then return end
    dressed = false
    step("putting Swedish Midsummer's own details back", function()
        StaticFindObject(table_path):AddRow(source_row, original_copy():FindRow("original"))
    end)
end

-- Which mod track was clicked. The level loads the same for all of them, so this is how they differ.
local picked
local loaded -- the track in the current level
local function note_choice(object)
    local title = try(function() return object.LevelDatas.TrackTitle:ToString() end)
    if not title or title == "" then
        -- going back to the game's own lists
        local id = try(function() return object.EntryId:ToString() end)
        if id == "OriginalTracks" or id == "Motocross" then undress() end
        return
    end
    picked, loaded = nil, nil
    for _, track in ipairs(tracks) do
        if track.title == title then picked = track end
    end
    log("picked in the menu: " .. title .. (picked and " (a mod track)" or ""))
    if picked then
        dress(picked)
        step("looking at the loading screen", function() record_loading("after picking") end)
    else
        undress()
    end
end

for _, name in ipairs({ "/Script/MotocrossTheGame.MTGMenuEntryData:Activate",
                        "/Script/MotocrossTheGame.MTGMenuEntryAction:Execute" }) do
    local ok = pcall(RegisterHook, name, function(context, first)
        pcall(function()
            note_choice(context:get())
            if first then note_choice(first:get()) end
        end)
    end)
    log((ok and "watching " or "cannot watch ") .. name)
end

---------------------------------------------------------------- track files

local function load_track()
    local folder = picked and picked.folder
    if not folder then
        local current = read_file(mods_folder .. "/current.txt")
        if not current then
            log("no converted track: run mtgconvert first (looked in " .. mods_folder .. ")")
            return nil
        end
        folder = mods_folder .. "/" .. current:match("^%s*(.-)%s*$")
        log("  no mod track was picked in the menu: loading the last converted one")
    end
    local text = read_file(folder .. "/track.txt")
    local data = read_file(folder .. "/heights.bin", "rb")
    if not text or not data then
        log("track files missing in " .. folder)
        return nil
    end
    local track = { folder = folder }
    for key, value in text:gmatch("([%a]+)=([^\r\n]*)") do track[key] = tonumber(value) or value end
    local n = track.samples
    if type(n) ~= "number" or n < 2 or n > 2049 or #data ~= n * n * 4 then
        log("track files are damaged")
        return nil
    end
    local heights, unpack = {}, string.unpack
    for i = 0, n * n - 1 do heights[i] = unpack("<f", data, i * 4 + 1) end
    track.heights, track.n, track.cell = heights, n, track.size / (n - 1)
    return track
end

local function ground_height(track, col, row)
    local n = track.n
    col = col < 0 and 0 or (col > n - 1 and n - 1 or col)
    row = row < 0 and 0 or (row > n - 1 and n - 1 or row)
    return track.heights[row * n + col]
end

local function height_at(track, x, y)
    return ground_height(track, math.floor(x / track.cell + 0.5), math.floor(y / track.cell + 0.5))
end

-- Track coordinates (east, south, up) to the level's, so that the track's start lies on `anchor`.
local function placement(track, anchor, yaw)
    local turn = yaw - math.rad(track.startyaw)
    local cos, sin = math.cos(turn), math.sin(turn)
    local lift = anchor.Z - 5 - height_at(track, track.startx, track.starty)
    return {
        cos = cos, sin = sin,
        point = function(x, y, z)
            local dx, dy = x - track.startx, y - track.starty
            return { X = anchor.X + cos * dx - sin * dy, Y = anchor.Y + sin * dx + cos * dy, Z = lift + z }
        end,
    }
end

---------------------------------------------------------------- meshes

local function spawn_actor(world)
    local actor = world:SpawnActor(StaticFindObject("/Script/Engine.Actor"), { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 })
    assert(valid(actor), "could not spawn an actor")
    return actor
end

local function new_mesh(actor)
    local class = StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
    local identity = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 },
                       Scale3D = { X = 1, Y = 1, Z = 1 } }
    local mesh = actor:AddComponentByClass(class, false, identity, false)
    mesh.bUseComplexAsSimpleCollision = true
    return mesh
end

local section_parameters

local function add_section(mesh, section, vertices, triangles, normals, uvs, collides)
    if not section_parameters then
        section_parameters = {}
        local fn = StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent:CreateMeshSection_LinearColor")
        fn:ForEachProperty(function(property)
            section_parameters[#section_parameters + 1] = property:GetFName():ToString()
        end)
    end
    local values = { SectionIndex = section, Vertices = vertices, Triangles = triangles, Normals = normals, UV0 = uvs,
                     UV1 = {}, UV2 = {}, UV3 = {}, VertexColors = {}, Tangents = {}, bCreateCollision = collides,
                     bSRGBConversion = false }
    local arguments, count = {}, 0
    for _, name in ipairs(section_parameters) do
        if values[name] ~= nil then
            count = count + 1
            arguments[count] = values[name]
        end
    end
    mesh:CreateMeshSection_LinearColor(table.unpack(arguments, 1, count))
end

local function import_picture(world, path)
    local library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    local picture = library:ImportFileAsTexture2D(world, path)
    return valid(picture) and picture or nil
end

---------------------------------------------------------------- materials

-- Materials of the game that have the picture input `input`, the likeliest to suit first.
local function find_materials(input, preferred)
    local found = {}
    for _, material in ipairs(FindAllOf("MaterialInstanceConstant") or {}) do
        pcall(function()
            local has, virtual = false, false
            material.TextureParameterValues:ForEach(function(_, element)
                local name = element:get().ParameterInfo.Name:ToString()
                if name == input then has = true end
                if name == input .. "_VT" then virtual = true end
            end)
            if has then
                local name = material:GetFName():ToString():lower()
                local rank = virtual and 200 or 100
                for i, word in ipairs(preferred) do
                    if name:find(word) then rank = i + (virtual and 50 or 0) break end
                end
                found[#found + 1] = { material = material, name = name, rank = rank }
            end
        end)
    end
    table.sort(found, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.name < b.name
    end)
    return found
end

-- A borrowed material brings its own surface-detail maps (a leaf's veins, a sign's relief), which show
-- through on another picture. They are replaced by a flat one.
local flat_detail
-- For leaves: the flat map in two kinds (F7), or false for the material's own map.
local leaf_details, leaf_choice = { false }, 1
local detail_inputs = { "NRM", "N", "NAO" }

local function painted(mesh, section, material, input, picture, detail)
    local instance = mesh:CreateDynamicMaterialInstance(section, material, FName("None"))
    instance:SetTextureParameterValue(FName(input), picture)
    if detail then
        for _, name in ipairs(detail_inputs) do instance:SetTextureParameterValue(FName(name), detail) end
    end
    return instance
end

-- "CR/CA" is this game's colour picture with roughness in alpha; "C/CA" with cut-out opacity.
local opaque, cutout = { input = "CR/CA" }, { input = "C/CA" }

local function paint_ground()
    local entry = opaque.list[opaque.chosen]
    log(string.format("ground material %d of %d: %s", opaque.chosen, #opaque.list, entry.material:GetFullName()))
    local instance = painted(loaded.ground, 0, entry.material, opaque.input, loaded.ground_picture, flat_detail)
    for section = 1, loaded.sections - 1 do loaded.ground:SetMaterial(section, instance) end
end

local function paint_cutouts()
    local entry = cutout.list[cutout.chosen]
    log(string.format("see-through material %d of %d: %s", cutout.chosen, #cutout.list, entry.material:GetFullName()))
    for _, object in ipairs(loaded.cutouts) do
        painted(object.mesh, 0, entry.material, cutout.input, object.picture, leaf_details[leaf_choice] or nil)
    end
end

---------------------------------------------------------------- building

local CHUNK = 128 -- cells along a side of one ground section

local function build_ground(track, world, place)
    local n, cell = track.n, track.cell
    local actor = spawn_actor(world)
    -- Collision is built in separate pieces, because one object would be cooked again for every
    -- section added. They live on a hidden actor: drawn over the ground they would flicker against it.
    local unseen = spawn_actor(world)
    local shown = new_mesh(actor)
    shown:SetCollisionEnabled(0)
    -- The ground shading itself leaves stray dark triangles; its slopes are still shaded by the sun.
    pcall(function() shown:SetCastShadow(false) end)
    local chunks = math.ceil((n - 1) / CHUNK)
    for chunk_row = 0, chunks - 1 do
        for chunk_col = 0, chunks - 1 do
            local col0, row0 = chunk_col * CHUNK, chunk_row * CHUNK
            local col1, row1 = math.min(col0 + CHUNK, n - 1), math.min(row0 + CHUNK, n - 1)
            local vertices, normals, uvs, triangles = {}, {}, {}, {}
            local v = 0
            for row = row0, row1 do
                for col = col0, col1 do
                    v = v + 1
                    vertices[v] = place.point(col * cell, row * cell, ground_height(track, col, row))
                    local gx = (ground_height(track, col + 1, row) - ground_height(track, col - 1, row)) / (2 * cell)
                    local gy = (ground_height(track, col, row + 1) - ground_height(track, col, row - 1)) / (2 * cell)
                    local length = math.sqrt(gx * gx + gy * gy + 1)
                    local nx, ny = -gx / length, -gy / length
                    normals[v] = { X = place.cos * nx - place.sin * ny, Y = place.sin * nx + place.cos * ny, Z = 1 / length }
                    uvs[v] = { X = col / (n - 1), Y = row / (n - 1) }
                end
            end
            local width, t = col1 - col0 + 1, 0
            for row = 0, row1 - row0 - 1 do
                for col = 0, col1 - col0 - 1 do
                    local a = row * width + col
                    local b, c, d = a + width, a + 1, a + width + 1
                    local i, j = col0 + col, row0 + row
                    if math.abs(ground_height(track, i, j) - ground_height(track, i + 1, j + 1))
                        < math.abs(ground_height(track, i + 1, j) - ground_height(track, i, j + 1)) then
                        triangles[t + 1], triangles[t + 2], triangles[t + 3] = a, b, d
                        triangles[t + 4], triangles[t + 5], triangles[t + 6] = a, d, c
                    else
                        triangles[t + 1], triangles[t + 2], triangles[t + 3] = a, b, c
                        triangles[t + 4], triangles[t + 5], triangles[t + 6] = c, b, d
                    end
                    t = t + 6
                end
            end
            log(string.format("  ground piece %d of %d", chunk_row * chunks + chunk_col + 1, chunks * chunks))
            add_section(shown, chunk_row * chunks + chunk_col, vertices, triangles, normals, uvs, false)
            local solid = new_mesh(unseen)
            solid:SetCollisionProfileName(FName("BlockAll"), true)
            pcall(function() solid:SetCastShadow(false) end)
            add_section(solid, 0, vertices, triangles, normals, uvs, true)
        end
        collectgarbage()
    end
    unseen:SetActorHiddenInGame(true)
    return { actor, unseen }, shown, chunks * chunks
end

-- Leaves and fences are seen from both sides. Two faces in the very same place fight each other, and
-- the one turned away is shaded as unlit. So each face gets one copy per side, a little apart, and all
-- are lit from above, like the ground under them.
local function two_sided(vertices, uvs, triangles)
    local count = #vertices
    local seen, faces, out_of = {}, {}, {}
    for i = 1, #triangles, 3 do
        local a, b, c = triangles[i], triangles[i + 1], triangles[i + 2]
        local low, high = math.min(a, b, c), math.max(a, b, c)
        local key = low + (a + b + c - low - high) * 0x100000 + high * 0x10000000000
        if not seen[key] then
            seen[key] = true
            faces[#faces + 1] = a
            faces[#faces + 1] = b
            faces[#faces + 1] = c
            local p, q, r = vertices[a + 1], vertices[b + 1], vertices[c + 1]
            local ux, uy, uz = q.X - p.X, q.Y - p.Y, q.Z - p.Z
            local vx, vy, vz = r.X - p.X, r.Y - p.Y, r.Z - p.Z
            -- the engine's front is the side this points to
            local x, y, z = uz * vy - uy * vz, ux * vz - uz * vx, uy * vx - ux * vy
            for _, index in ipairs({ a, b, c }) do
                local sum = out_of[index] or { 0, 0, 0 }
                sum[1], sum[2], sum[3] = sum[1] + x, sum[2] + y, sum[3] + z
                out_of[index] = sum
            end
        end
    end
    local positions, normals, coordinates, indices = {}, {}, {}, {}
    local up = { X = 0, Y = 0, Z = 1 }
    for i = 1, count do
        local v, d = vertices[i], out_of[i - 1] or { 0, 0, 0 }
        local length = math.sqrt(d[1] * d[1] + d[2] * d[2] + d[3] * d[3])
        local step_out = length > 0 and 0.5 / length or 0
        local x, y, z = d[1] * step_out, d[2] * step_out, d[3] * step_out
        positions[i] = { X = v.X + x, Y = v.Y + y, Z = v.Z + z }
        positions[i + count] = { X = v.X - x, Y = v.Y - y, Z = v.Z - z }
        normals[i], normals[i + count] = up, up
        coordinates[i], coordinates[i + count] = uvs[i], uvs[i]
    end
    local n = 0
    for i = 1, #faces, 3 do
        local a, b, c = faces[i], faces[i + 1], faces[i + 2]
        indices[n + 1], indices[n + 2], indices[n + 3] = a, b, c
        indices[n + 4], indices[n + 5], indices[n + 6] = a + count, c + count, b + count
        n = n + 6
    end
    return positions, normals, coordinates, indices
end

-- The objects: one mesh per file in the track's assets folder. They have no collision.
local function build_objects(track, world, place)
    local folder = track.folder .. "/assets/"
    local list = read_file(folder .. "parts.txt")
    if not list then
        log("  the track has no objects")
        return nil, {}
    end
    local parts = {}
    for file, picture, see_through in list:gmatch("(%S+) (%S+) (%d)") do
        parts[#parts + 1] = { file = file, picture = picture, see_through = see_through == "1" }
    end
    local actor = spawn_actor(world)
    local pictures, cutouts, unpack = {}, {}, string.unpack
    for index, part in ipairs(parts) do
        local data = read_file(folder .. part.file, "rb")
        local vertex_count, index_count = unpack("<I4I4", data)
        assert(#data == 8 + vertex_count * 32 + index_count * 4, "damaged file " .. part.file)
        local vertices, normals, uvs, triangles = {}, {}, {}, {}
        local at = 9
        for i = 1, vertex_count do
            local x, y, z, nx, ny, nz, u, v = unpack("<ffffffff", data, at)
            at = at + 32
            vertices[i] = place.point(x, y, z)
            normals[i] = { X = place.cos * nx - place.sin * ny, Y = place.sin * nx + place.cos * ny, Z = nz }
            uvs[i] = { X = u, Y = v }
        end
        for i = 1, index_count do
            triangles[i] = unpack("<I4", data, at)
            at = at + 4
        end
        if part.see_through then vertices, normals, uvs, triangles = two_sided(vertices, uvs, triangles) end
        local mesh = new_mesh(actor)
        mesh:SetCollisionEnabled(0)
        add_section(mesh, 0, vertices, triangles, normals, uvs, false)

        local picture = pictures[part.picture]
        if picture == nil then
            picture = import_picture(world, folder .. part.picture) or false
            pictures[part.picture] = picture
        end
        if picture then
            local kind = part.see_through and cutout or opaque
            if #kind.list > 0 then
                local detail = flat_detail
                if part.see_through then detail = leaf_details[leaf_choice] or nil end
                painted(mesh, 0, kind.list[kind.chosen].material, kind.input, picture, detail)
                if part.see_through then cutouts[#cutouts + 1] = { mesh = mesh, picture = picture } end
            end
        end
        if index % 10 == 0 or index == #parts then log(string.format("  objects %d of %d", index, #parts)) end
        collectgarbage("step")
    end
    return actor, cutouts
end

-- The original level's ground and dressing. Sky, lights, cameras, the start gate and the game's own
-- objects stay.
-- A list of an actor's components arrives as a Lua table or as an engine array.
local function each_component(actor, class, fn)
    local list = actor:K2_GetComponentsByClass(class)
    local function visit(element)
        local component = try(function() return element:get() end) or element
        pcall(fn, component)
    end
    if type(list) == "table" then
        for _, element in pairs(list) do visit(element) end
    else
        list:ForEach(function(_, element) visit(element) end)
    end
end

local hidden_classes = { "^Landscape", "^StaticMeshActor$", "^InstancedFoliageActor$", "^BP_ISM", "^BP_SplineBased_Fences",
                         "^BP_OffTrack_PCG", "^BP_TextureBasedMainPCG", "^BP_Tent", "^BP_SM_van", "^BP_Pit",
                         "^NiagaraActor$", "^Actor$" }

local function hide_level(ours)
    local keep = {}
    for _, actor in ipairs(ours) do keep[actor:GetFullName()] = true end
    local primitive = StaticFindObject("/Script/Engine.PrimitiveComponent")
    local count = 0
    for _, actor in ipairs(FindAllOf("Actor") or {}) do
        local class = try(function() return actor:GetClass():GetFName():ToString() end, "")
        for _, pattern in ipairs(hidden_classes) do
            if class:find(pattern) then
                pcall(function()
                    if not keep[actor:GetFullName()] then
                        actor:SetActorHiddenInGame(true)
                        actor:SetActorEnableCollision(false)
                        count = count + 1
                        each_component(actor, primitive, function(component) component:SetCollisionEnabled(0) end)
                    end
                end)
                break
            end
        end
    end
    log("  hidden " .. count .. " actors of the original level")
    -- The original ground's collision pieces stay solid when merely switched off, so they are removed.
    -- They come back the next time the level is loaded.
    local removed = 0
    for _, component in ipairs(FindAllOf("LandscapeHeightfieldCollisionComponent") or {}) do
        if pcall(function()
                component:SetCollisionEnabled(0)
                component:K2_DestroyComponent(component)
            end) then
            removed = removed + 1
        end
    end
    log("  removed " .. removed .. " pieces of the original ground's collision")
end

---------------------------------------------------------------- F10: load the track

-- Every "session type" value the game state holds, with the path it was found at.
local function session_types()
    local found = {}
    local game_state = FindFirstOf("MTGGameStateRaceBase")
    if not valid(game_state) then return found end
    walk(game_state, function(path, p, container)
        if p.kind ~= "EnumProperty" and p.kind ~= "ByteProperty" then return end
        local enum = try(function() return p.property:GetEnum() end)
        if enum and try(function() return enum:GetFullName():find("EMTGGameModeSessionType") end) then
            local name = try(function() return enum:GetNameByValue(container[p.name]):ToString() end)
            if name then found[#found + 1] = { path = path, name = name } end
        end
    end)
    return found
end

-- Whether this is a race, which starts from the gate. "near" (the bike is by the gate) decides only
-- when the game does not say.
local function is_race(near)
    local answer
    for _, entry in ipairs(session_types()) do
        log("    " .. entry.path .. " = " .. entry.name)
        local current = entry.path:find("SessionInfo") and not entry.path:find("Completed") and not entry.path:find("Plan")
        if current and not entry.name:find("Undefined") and not entry.name:find("Transition") then
            answer = entry.name:find("RaceMotocross") ~= nil or entry.name:find("GateSelection") ~= nil
        end
    end
    if answer == nil then
        log("    the game does not say which session this is")
        return near
    end
    return answer
end

local function load_custom_track()
    local controller = FindFirstOf("PlayerController")
    if not valid(controller) or not valid(controller.Pawn) then
        log("no pawn: press F10 while riding")
        return
    end
    local pawn = controller.Pawn
    local world = controller:GetWorld()
    local address = world:GetAddress()
    if loaded and loaded.address == address and valid(loaded.ground) then
        log("already built in this level")
        return
    end
    local started = os.clock()
    local track = step("reading the track", load_track)
    if not track then return end
    log(string.format("  %s: %d x %d points over %.0f m", tostring(track.title), track.n, track.n, track.size / 100))

    local at, forward = pawn:K2_GetActorLocation(), pawn:GetActorForwardVector()
    local anchor, yaw = { X = at.X, Y = at.Y, Z = at.Z - 75 }, math.atan(forward.Y, forward.X)
    -- In a race the game has put the rider at its own start gate, so the track is built with its start
    -- there and neither the gate nor the bike is moved. Otherwise the track starts under the bike.
    local gate = FindFirstOf("MTGStartingGate")
    local race = false
    if valid(gate) then
        step("asking which session this is", function()
            local g, facing = gate:K2_GetActorLocation(), gate:GetActorForwardVector()
            local near = (g.X - at.X) ^ 2 + (g.Y - at.Y) ^ 2 < 3000 ^ 2
            log(string.format("  gate at %.0f %.0f %.0f facing %.2f %.2f, bike at %.0f %.0f %.0f facing %.2f %.2f",
                g.X, g.Y, g.Z, facing.X, facing.Y, at.X, at.Y, at.Z, forward.X, forward.Y))
            race = is_race(near)
            if race then
                anchor = { X = g.X, Y = g.Y, Z = near and at.Z - 75 or g.Z }
                if not near then yaw = math.atan(facing.Y, facing.X) end
            end
            log(race and "  race: the track starts at the start gate" or "  not a race: the track starts at the bike")
        end)
    else
        log("  this level has no start gate")
    end
    local place = placement(track, anchor, yaw)
    local state = { address = address, track = track, place = place, anchor = anchor, yaw = yaw }

    local ours
    step("building the ground", function() ours, state.ground, state.sections = build_ground(track, world, place) end)
    if not ours then return end
    loaded = state
    state.ours = ours

    step("listing materials", function()
        opaque.list = find_materials(opaque.input, { "sign", "banner", "mule", "barrel", "pallet", "bales" })
        cutout.list = find_materials(cutout.input, { "broadleaf_leaves", "birch_leaves", "grass_02", "tussocks", "ferns" })
        opaque.chosen, cutout.chosen = 1, 1
        log(string.format("  %d solid and %d see-through materials", #opaque.list, #cutout.list))
    end)
    step("loading the flat detail map", function()
        flat_detail = import_picture(world, here .. "/Scripts/flat_normal.png")
        assert(flat_detail, "it did not load")
        local leaf = import_picture(world, here .. "/Scripts/flat_leaf.png")
        leaf_details, leaf_choice = { leaf or flat_detail, flat_detail, false }, 1
    end)
    step("painting the ground", function()
        state.ground_picture = import_picture(world, track.folder .. "/ground.png")
        assert(state.ground_picture, "the ground picture did not load")
        paint_ground()
    end)
    state.cutouts = {}
    step("building the objects", function()
        local actor, cutouts = build_objects(track, world, place)
        if actor then ours[#ours + 1] = actor end
        state.cutouts = cutouts
    end)
    step("hiding the original level", function() hide_level(ours) end)

    if valid(gate) then
        step(race and "showing the start gate" or "putting the start gate away", function()
            gate:SetActorHiddenInGame(not race)
            if not race then gate:SetActorEnableCollision(false) end
        end)
    end
    log(string.format("track loaded in %.1f s", os.clock() - started))
    return true
end

---------------------------------------------------------------- the race line

local function load_line(track)
    local text = read_file(track.folder .. "/line.txt")
    if not text then return nil end
    local line = { width = tonumber(text:match("width (%S+)")) or 1000, lap = {}, start = {} }
    for key, x, y in text:gmatch("(%a+) (%-?[%d%.]+) (%-?[%d%.]+)") do
        if line[key] then line[key][#line[key] + 1] = { x = tonumber(x), y = tonumber(y) } end
    end
    return line
end

local function set_spline(component, points, closed)
    component:ClearSplinePoints(false)
    for _, point in ipairs(points) do component:AddSplinePoint(point, 1, false) end
    component:SetClosedLoop(closed, false)
    component:UpdateSpline()
end

-- The line and its two edges, in the level's coordinates.
local function spline_points(track, place, source, width, closed)
    local centre, left, right = {}, {}, {}
    local count = #source
    for i, p in ipairs(source) do
        local before = source[i > 1 and i - 1 or (closed and count or i)]
        local after = source[i < count and i + 1 or (closed and 1 or i)]
        local dx, dy = after.x - before.x, after.y - before.y
        local length = math.sqrt(dx * dx + dy * dy)
        if length < 1 then dx, dy, length = 1, 0, 1 end
        local rx, ry = -dy / length * width / 2, dx / length * width / 2
        local function on_ground(x, y) return place.point(x, y, height_at(track, x, y) + 20) end
        centre[i] = on_ground(p.x, p.y)
        left[i] = on_ground(p.x - rx, p.y - ry)
        right[i] = on_ground(p.x + rx, p.y + ry)
    end
    return centre, left, right
end

local function replace_line()
    if not loaded then
        log("press F10 first")
        return
    end
    local track, place = loaded.track, loaded.place
    local line = load_line(track)
    local spline = FindFirstOf("MTGTrackSpline")
    if not line or #line.lap < 3 or not valid(spline) then
        log("no race line in the track, or none in the level")
        return
    end
    local function change(main, left_border, right_border, source, closed, what)
        if #source < 2 then return end
        step("replacing the " .. what, function()
            if not valid(spline[main]) then
                log("  this level has no " .. what)
                return
            end
            local centre, left, right = spline_points(track, place, source, line.width, closed)
            log(string.format("  length before %.0f", spline[main]:GetSplineLength()))
            set_spline(spline[main], centre, closed)
            log(string.format("  length now %.0f", spline[main]:GetSplineLength()))
            if valid(spline[left_border]) then set_spline(spline[left_border], left, closed) end
            if valid(spline[right_border]) then set_spline(spline[right_border], right, closed) end
        end)
    end
    change("MainSpline", "MainSplineLeftBorder", "MainSplineRightBorder", line.lap, true, "lap line")
    change("StartingSpline", "StartingSplineLeftBorder", "StartingSplineRightBorder", line.start, false, "start line")

    step("recalculating the line's data", function() spline:CalculateMetadata() end)
    step("remaking the first lap line", function() spline:GenerateFirstLapSpline() end)
end

local function build_everything()
    if load_custom_track() then replace_line() end
end

on_key(Key.F10, "F10", build_everything)

---------------------------------------------------------------- loading by itself

local waited -- seconds since the rider appeared, while there is something left to do
local hide_again

local faded
local function screen(black, controller)
    if not black and not faded then return end
    local ok = pcall(function()
        controller = controller or FindFirstOf("PlayerController")
        if black then
            controller.PlayerCameraManager:SetManualCameraFade(1, { R = 0, G = 0, B = 0, A = 1 }, false)
        else
            controller.PlayerCameraManager:StopCameraFade()
        end
    end)
    faded = black
    if not ok then log("the screen could not be " .. (black and "covered" or "uncovered")) end
end

local hooked = pcall(RegisterHook, "/Script/Engine.PlayerController:ClientRestart", function(context)
    if picked and not (loaded and valid(loaded.ground)) then
        waited, hide_again = 0, nil
        screen(true, context:get()) -- the level is not shown until the track has replaced it
        pcall(record_loading, "as the rider appears")
    end
end)
log(hooked and "watching for the rider" or "cannot watch for the rider: press F10")

local noticed = pcall(NotifyOnNewObject, "/Script/MotocrossTheGame.MTGLoadingScreenWidget", function()
    if not picked then return end
    -- looked at a moment later, once its parts are filled in
    pcall(ExecuteWithDelay, 500, function()
        ExecuteInGameThread(function() pcall(record_loading, "a new loading screen") end)
    end)
end)
log(noticed and "watching for the loading screen" or "cannot watch for the loading screen")

LoopInGameThreadWithDelay(1000, function()
    -- the level with the track has gone: the menu should show the game's own details again
    if not waited and loaded and not valid(loaded.ground) then
        loaded = nil
        undress()
    end
    if not waited then
        screen(false)
        return false
    end
    waited = waited + 1
    if waited < 2 then return false end -- let the level finish appearing
    local ok, problem = pcall(function()
        if hide_again then
            -- parts of the level can arrive after the rider does
            if waited >= hide_again then
                step("hiding what arrived late", function() hide_level(loaded.ours) end)
                waited, hide_again = nil, nil
            end
            return
        end
        local controller = FindFirstOf("PlayerController")
        if valid(controller) and valid(controller.Pawn) and valid(FindFirstOf("MTGTrackSpline")) then
            log("the rider is here: building " .. picked.title)
            build_everything()
            screen(false)
            if loaded then hide_again = waited + 6 else waited = nil end
        elseif waited > 10 then
            screen(false) -- never leave the player looking at black
        end
        if not loaded and waited and waited > 90 then
            waited = nil
        end
    end)
    if not ok then
        log("automatic loading failed: " .. tostring(problem))
        screen(false)
        waited, hide_again = nil, nil
    end
    return false
end)

---------------------------------------------------------------- F8, F9: other materials (F11 is the game's full screen)

local function next_material(kind, paint)
    if not loaded or not kind.list or #kind.list == 0 then
        log("press F10 first (or there is no usable material)")
        return
    end
    kind.chosen = kind.chosen % #kind.list + 1
    paint()
end

on_key(Key.F7, "F7", function()
    if not loaded then return end
    leaf_choice = leaf_choice % #leaf_details + 1
    log("tree lighting " .. leaf_choice .. " of " .. #leaf_details)
    paint_cutouts()
end)
on_key(Key.F8, "F8", function() next_material(opaque, paint_ground) end)
on_key(Key.F9, "F9", function() next_material(cutout, paint_cutouts) end)

log("ready")
