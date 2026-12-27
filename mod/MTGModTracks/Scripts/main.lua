-- MTGModTracks: loads a converted MX Bikes or MX Simulator track into a Motocross The Game level.
--
--   F10  build the track under the bike (ground, picture, objects), bring the start gate, hide the level
--   F7   put the track's race line in place of the level's, and record how timing gates are stored
--   F8   try another material for the ground picture      F9  the same for see-through objects
--
-- Every step is written to test.txt before it is tried, so a crash shows where it happened.
-- This runs only when the game is started without Easy Anti-Cheat, and does not touch it.

local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]Scripts[/\\][^/\\]+$") or "."
local log_path = here .. "/test.txt"
-- <Win64>\CustomTracks, written by mtgconvert. The mod folder is <Win64>\ue4ss\Mods\MTGModTracks.
local tracks_folder = here .. "/../../../CustomTracks"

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

---------------------------------------------------------------- the track menu

local table_path = "/Game/Core/StaticData/Track/DataTables/DT_Tracks_OriginalTracks.DT_Tracks_OriginalTracks"
local row_name, source_row = "mods_test", "swedishmidsummercarnage"

local function add_menu_entry()
    -- A lookup by path, not a search, so it is harmless while something is loading.
    local tracks = StaticFindObject(table_path)
    if not valid(tracks) then return false end
    local existing = tracks:FindRow(row_name)
    if existing and valid(existing) then return true end
    local source = tracks:FindRow(source_row)
    if not source then return false end
    tracks:AddRow(row_name, source)
    tracks:FindRow(row_name).TrackTitle = FText("MOD TEST")
    log("menu entry added, " .. #tracks .. " rows")
    return true
end

LoopInGameThreadWithDelay(3000, function()
    local ok, done = pcall(add_menu_entry)
    if not ok then
        log("menu entry error: " .. tostring(done))
        return true
    end
    return done
end)

---------------------------------------------------------------- track files

local function load_track()
    local current = read_file(tracks_folder .. "/current.txt")
    if not current then
        log("no converted track: run mtgconvert first (looked in " .. tracks_folder .. ")")
        return nil
    end
    local folder = tracks_folder .. "/" .. current:match("^%s*(.-)%s*$")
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

local function painted(mesh, section, material, input, picture)
    local instance = mesh:CreateDynamicMaterialInstance(section, material, FName("None"))
    instance:SetTextureParameterValue(FName(input), picture)
    return instance
end

-- "CR/CA" is this game's colour picture with roughness in alpha; "C/CA" with cut-out opacity.
local opaque, cutout = { input = "CR/CA" }, { input = "C/CA" }
local loaded -- the track in the current level

local function paint_ground()
    local entry = opaque.list[opaque.chosen]
    log(string.format("ground material %d of %d: %s", opaque.chosen, #opaque.list, entry.material:GetFullName()))
    local instance = painted(loaded.ground, 0, entry.material, opaque.input, loaded.ground_picture)
    for section = 1, loaded.sections - 1 do loaded.ground:SetMaterial(section, instance) end
end

local function paint_cutouts()
    local entry = cutout.list[cutout.chosen]
    log(string.format("see-through material %d of %d: %s", cutout.chosen, #cutout.list, entry.material:GetFullName()))
    for _, object in ipairs(loaded.cutouts) do
        painted(object.mesh, 0, entry.material, cutout.input, object.picture)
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
                    triangles[t + 1], triangles[t + 2], triangles[t + 3] = a, b, c
                    triangles[t + 4], triangles[t + 5], triangles[t + 6] = c, b, d
                    t = t + 6
                end
            end
            log(string.format("  ground piece %d of %d", chunk_row * chunks + chunk_col + 1, chunks * chunks))
            add_section(shown, chunk_row * chunks + chunk_col, vertices, triangles, normals, uvs, false)
            local solid = new_mesh(unseen)
            solid:SetCollisionProfileName(FName("BlockAll"), true)
            add_section(solid, 0, vertices, triangles, normals, uvs, true)
        end
        collectgarbage()
    end
    unseen:SetActorHiddenInGame(true)
    return { actor, unseen }, shown, chunks * chunks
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
                painted(mesh, 0, kind.list[kind.chosen].material, kind.input, picture)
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
                        actor:K2_GetComponentsByClass(primitive):ForEach(function(_, element)
                            pcall(function() element:get():SetCollisionEnabled(0) end)
                        end)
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

local function describe_vector(v)
    return try(function() return string.format("%.0f %.0f %.0f", v.X, v.Y, v.Z) end, "?")
end

-- The bike is never moved: it runs on its own physics, and placing it from outside throws the rider
-- off. The track is built under it, and the start gate is brought to it instead.
local function move_gate(anchor, yaw)
    local gate = FindFirstOf("MTGStartingGate")
    if not valid(gate) then
        log("  this level has no start gate")
        return
    end
    local from, facing = gate:K2_GetActorLocation(), gate:GetActorForwardVector()
    log(string.format("  the gate was at %.0f %.0f %.0f facing %.2f %.2f", from.X, from.Y, from.Z, facing.X, facing.Y))
    gate:SetActorEnableCollision(false) -- so that it cannot knock the rider over
    local scene = StaticFindObject("/Script/Engine.SceneComponent")
    gate:K2_GetComponentsByClass(scene):ForEach(function(_, element)
        pcall(function() element:get():SetMobility(2) end) -- movable
    end)
    local to = { X = anchor.X + math.cos(yaw) * 200, Y = anchor.Y + math.sin(yaw) * 200, Z = anchor.Z }
    log("  gate moved: " .. tostring(gate:K2_TeleportTo(to, { Pitch = 0, Yaw = math.deg(yaw), Roll = 0 })))
    return gate
end

-- The names of the game's functions for putting a rider somewhere, for a later version to use.
local function record_functions(object)
    local class, seen = object:GetClass(), 0
    while valid(class) and seen < 8 do
        local name = class:GetFName():ToString()
        if name == "Pawn" or name == "Controller" or name == "Actor" or name == "Object" then break end
        class:ForEachFunction(function(fn)
            local f = fn:GetFName():ToString()
            local lower = f:lower()
            for _, word in ipairs({ "reset", "respawn", "teleport", "restart", "spawn", "gate", "crash", "mount", "stance" }) do
                if lower:find(word) then
                    local inputs = {}
                    pcall(function() fn:ForEachProperty(function(p) inputs[#inputs + 1] = p:GetFName():ToString() end) end)
                    log("    " .. name .. "." .. f .. "(" .. table.concat(inputs, ", ") .. ")")
                    break
                end
            end
        end)
        class = class:GetSuperStruct()
        seen = seen + 1
    end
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
    if loaded and loaded.address == address then
        log("already built in this level")
        return
    end
    local started = os.clock()
    local track = step("reading the track", load_track)
    if not track then return end
    log(string.format("  %s: %d x %d points over %.0f m", tostring(track.title), track.n, track.n, track.size / 100))

    local at, forward = pawn:K2_GetActorLocation(), pawn:GetActorForwardVector()
    local anchor, yaw = { X = at.X, Y = at.Y, Z = at.Z - 75 }, math.atan(forward.Y, forward.X)
    local place = placement(track, anchor, yaw)
    local state = { address = address, track = track, place = place, anchor = anchor, yaw = yaw }

    local ours
    step("building the ground", function() ours, state.ground, state.sections = build_ground(track, world, place) end)
    if not ours then return end
    loaded = state

    step("listing materials", function()
        opaque.list = find_materials(opaque.input, { "sign", "banner", "mule", "barrel", "pallet", "bales" })
        cutout.list = find_materials(cutout.input, { "broadleaf_leaves", "birch_leaves", "grass_02", "tussocks", "ferns" })
        opaque.chosen, cutout.chosen = 1, 1
        log(string.format("  %d solid and %d see-through materials", #opaque.list, #cutout.list))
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

    step("bringing the start gate to the bike", function()
        local gate = move_gate(anchor, yaw)
        if gate then gate:SetActorHiddenInGame(false) end
    end)
    step("recording the bike's functions", function() record_functions(pawn) end)
    step("recording the controller's functions", function() record_functions(controller) end)
    log(string.format("track loaded in %.1f s", os.clock() - started))
end

on_key(Key.F10, "F10", load_custom_track)

---------------------------------------------------------------- F7: the race line and timing gates

local function properties(struct)
    local list = {}
    pcall(function()
        struct:ForEachProperty(function(property)
            local entry = { name = property:GetFName():ToString(), kind = property:GetClass():GetFName():ToString(), property = property }
            if entry.kind == "StructProperty" then entry.struct = try(function() return property:GetStruct() end) end
            list[#list + 1] = entry
        end)
    end)
    return list
end

local function describe(value, entry, depth)
    local kind = type(value)
    if kind == "number" or kind == "boolean" then return tostring(value) end
    if kind == "string" then return value end
    if value == nil then return "nil" end
    if entry and entry.kind == "StructProperty" and entry.struct and depth < 4 then
        local parts = {}
        for _, member in ipairs(properties(entry.struct)) do
            parts[#parts + 1] = member.name .. "=" .. describe(try(function() return value[member.name] end), member, depth + 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return try(function() return value:ToString() end) or try(function() return value:GetFullName() end) or tostring(value)
end

local function record_gates(spline, label)
    log("  timing gates " .. label)
    local info = StaticFindObject("/Script/MotocrossTheGame.MTGTrackSplineGateInfo")
    local fields = properties(info)
    for _, name in ipairs({ "StartingSplineGates", "MainSplineGates" }) do
        local gates = try(function() return spline[name] end)
        if gates then
            for _, which in ipairs({ "StartGate", "FinishGate" }) do
                local parts = {}
                for _, field in ipairs(fields) do
                    log("    reading " .. name .. "." .. which .. "." .. field.name)
                    parts[#parts + 1] = field.name .. "=" .. describe(try(function() return gates[which][field.name] end), field, 1)
                end
                log("    " .. name .. "." .. which .. ": " .. table.concat(parts, ", "))
            end
            pcall(function()
                log("    " .. name .. " has " .. gates.SplitGates:GetArrayNum() .. " split gates")
                gates.SplitGates:ForEach(function(index, element)
                    local parts = {}
                    for _, field in ipairs(fields) do
                        parts[#parts + 1] = field.name .. "=" .. describe(try(function() return element:get()[field.name] end), field, 1)
                    end
                    log("      split " .. index .. ": " .. table.concat(parts, ", "))
                end)
            end)
        end
    end
end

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
    step("recording the level's timing gates", function() record_gates(spline, "before") end)

    local function change(main, left_border, right_border, source, closed, what)
        if #source < 2 then return end
        step("replacing the " .. what, function()
            local centre, left, right = spline_points(track, place, source, line.width, closed)
            log(string.format("  length before %.0f", spline[main]:GetSplineLength()))
            set_spline(spline[main], centre, closed)
            log(string.format("  length now %.0f", spline[main]:GetSplineLength()))
            set_spline(spline[left_border], left, closed)
            set_spline(spline[right_border], right, closed)
        end)
    end
    change("MainSpline", "MainSplineLeftBorder", "MainSplineRightBorder", line.lap, true, "lap line")
    change("StartingSpline", "StartingSplineLeftBorder", "StartingSplineRightBorder", line.start, false, "start line")

    step("recalculating the line's data", function() spline:CalculateMetadata() end)
    step("remaking the first lap line", function() spline:GenerateFirstLapSpline() end)
    step("recording the timing gates again", function() record_gates(spline, "after") end)
end

on_key(Key.F7, "F7", replace_line)

---------------------------------------------------------------- F8, F9: other materials (F11 is the game's full screen)

local function next_material(kind, paint)
    if not loaded or not kind.list or #kind.list == 0 then
        log("press F10 first (or there is no usable material)")
        return
    end
    kind.chosen = kind.chosen % #kind.list + 1
    paint()
end

on_key(Key.F8, "F8", function() next_material(opaque, paint_ground) end)
on_key(Key.F9, "F9", function() next_material(cutout, paint_cutouts) end)

log("ready")
