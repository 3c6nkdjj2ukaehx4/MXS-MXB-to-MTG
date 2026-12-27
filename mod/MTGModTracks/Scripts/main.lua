-- MTGModTracks, first test of the two things the track loader depends on:
--   1. a row added to the game's track table shows up in the track menu,
--   2. the bike rides on ground that a mod builds while the game runs (F9 builds a ramp).
-- Every step is written to test.txt before it is tried, so a crash shows where it happened.
--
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

---------------------------------------------------------------- 1. the track menu

local table_path = "/Game/Core/StaticData/Track/DataTables/DT_Tracks_OriginalTracks.DT_Tracks_OriginalTracks"
local row_name, source_row = "mods_test", "swedishmidsummercarnage"

local function add_menu_entry()
    -- A lookup by path, not a search, so it is harmless while something is loading.
    local tracks = StaticFindObject(table_path)
    if not valid(tracks) then return false end
    local existing = tracks:FindRow(row_name)
    if existing and valid(existing) then return true end
    log("track table found, " .. #tracks .. " rows")
    local source = step("reading row " .. source_row, function() return tracks:FindRow(source_row) end)
    if not source then return false end
    step("adding row " .. row_name, function() tracks:AddRow(row_name, source) end)
    step("renaming it", function()
        local row = tracks:FindRow(row_name)
        row.TrackTitle = FText("MOD TEST")
    end)
    log("rows now: " .. #tracks)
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

---------------------------------------------------------------- 2. ground built at run time

-- A wedge 6 m wide that rises 1.5 m over 10 m, starting 6 m ahead of the bike. Unreal units are cm.
local function ramp_geometry(at, ahead)
    local length = math.sqrt(ahead.X * ahead.X + ahead.Y * ahead.Y)
    local fx, fy = ahead.X / length, ahead.Y / length
    local rx, ry = -fy, fx
    local ground = at.Z - 60
    local vertices, normals, uvs, triangles = {}, {}, {}, {}
    local columns, rows = 6, 10
    for row = 0, rows do
        for column = 0, columns do
            local forward = 600 + row * 100
            local across = (column - columns / 2) * 100
            vertices[#vertices + 1] = {
                X = at.X + fx * forward + rx * across,
                Y = at.Y + fy * forward + ry * across,
                Z = ground + 150 * row / rows,
            }
            normals[#normals + 1] = { X = 0, Y = 0, Z = 1 }
            uvs[#uvs + 1] = { X = column, Y = row }
        end
    end
    local function index(row, column) return row * (columns + 1) + column end
    local function add(a, b, c)
        -- both sides, so it cannot be built inside out
        for _, i in ipairs({ a, b, c, a, c, b }) do triangles[#triangles + 1] = i end
    end
    for row = 0, rows - 1 do
        for column = 0, columns - 1 do
            add(index(row, column), index(row + 1, column), index(row, column + 1))
            add(index(row, column + 1), index(row + 1, column), index(row + 1, column + 1))
        end
    end
    return vertices, triangles, normals, uvs
end

local function parameter_names(path)
    local names = {}
    local fn = StaticFindObject(path)
    if valid(fn) then
        fn:ForEachProperty(function(property) names[#names + 1] = property:GetFName():ToString() end)
    end
    return names
end

local function build_ramp()
    local controller = step("finding the player", function() return FindFirstOf("PlayerController") end)
    if not valid(controller) then return end
    local pawn = controller.Pawn
    if not valid(pawn) then
        log("no pawn: press F9 while riding")
        return
    end
    local world = controller:GetWorld()
    local at = step("bike position", function() return pawn:K2_GetActorLocation() end)
    local ahead = step("bike direction", function() return pawn:GetActorForwardVector() end)
    if not at or not ahead then return end
    log(string.format("  at %.0f %.0f %.0f, heading %.2f %.2f", at.X, at.Y, at.Z, ahead.X, ahead.Y))

    local actor = step("spawning an actor", function()
        return world:SpawnActor(StaticFindObject("/Script/Engine.Actor"), { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 })
    end)
    if not valid(actor) then return end
    local mesh = step("adding a mesh component", function()
        local class = StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
        local identity = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 },
                           Scale3D = { X = 1, Y = 1, Z = 1 } }
        return actor:AddComponentByClass(class, false, identity, false)
    end)
    if not valid(mesh) then return end

    step("using the triangles for collision", function() mesh.bUseComplexAsSimpleCollision = true end)
    step("collision profile", function() mesh:SetCollisionProfileName(FName("BlockAll"), true) end)

    local vertices, triangles, normals, uvs = ramp_geometry(at, ahead)
    local names = parameter_names("/Script/ProceduralMeshComponent.ProceduralMeshComponent:CreateMeshSection_LinearColor")
    log("  CreateMeshSection_LinearColor(" .. table.concat(names, ", ") .. ")")
    local values = { SectionIndex = 0, Vertices = vertices, Triangles = triangles, Normals = normals, UV0 = uvs,
                     UV1 = {}, UV2 = {}, UV3 = {}, VertexColors = {}, Tangents = {}, bCreateCollision = true,
                     bSRGBConversion = false }
    local arguments, count = {}, 0
    for _, name in ipairs(names) do
        if values[name] ~= nil then
            count = count + 1
            arguments[count] = values[name]
        end
    end
    step("creating the mesh", function() mesh:CreateMeshSection_LinearColor(table.unpack(arguments, 1, count)) end)
    step("showing it", function() mesh:SetVisibility(true, true) end)
    log("ramp built: " .. #vertices .. " points")
end

RegisterKeyBind(Key.F9, function()
    ExecuteInGameThread(function()
        log("F9 pressed")
        local ok, problem = pcall(build_ramp)
        if not ok then log("ramp error: " .. tostring(problem)) end
        log("F9 done")
    end)
end)

---------------------------------------------------------------- 3. a converted track (F10)

-- <Win64>\CustomTracks, written by mtgconvert. The mod folder is <Win64>\ue4ss\Mods\MTGModTracks.
local tracks_folder = here .. "/../../../CustomTracks"
local CHUNK = 128 -- cells along a side of one mesh section

local function read_file(path, mode)
    local file = io.open(path, mode or "r")
    if not file then return nil end
    local data = file:read("a")
    file:close()
    return data
end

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
    local track = { picture = folder .. "/ground.png" }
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

local function spawn_actor(world)
    return world:SpawnActor(StaticFindObject("/Script/Engine.Actor"), { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 })
end

local function new_mesh(actor)
    local class = StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
    local identity = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 },
                       Scale3D = { X = 1, Y = 1, Z = 1 } }
    local mesh = actor:AddComponentByClass(class, false, identity, false)
    mesh.bUseComplexAsSimpleCollision = true
    return mesh
end

local function add_section(mesh, section, vertices, triangles, normals, uvs, names, collides)
    local values = { SectionIndex = section, Vertices = vertices, Triangles = triangles, Normals = normals, UV0 = uvs,
                     UV1 = {}, UV2 = {}, UV3 = {}, VertexColors = {}, Tangents = {}, bCreateCollision = collides,
                     bSRGBConversion = false }
    local arguments, count = {}, 0
    for _, name in ipairs(names) do
        if values[name] ~= nil then
            count = count + 1
            arguments[count] = values[name]
        end
    end
    mesh:CreateMeshSection_LinearColor(table.unpack(arguments, 1, count))
end

-- Builds the ground with the track's start under the bike, facing the way the bike faces.
local function build_ground(track, world, at, yaw)
    local actor = spawn_actor(world)
    if not valid(actor) then
        log("could not spawn an actor")
        return nil
    end
    local n, cell, heights = track.n, track.cell, track.heights
    local turn = yaw - math.rad(track.startyaw)
    local cos, sin = math.cos(turn), math.sin(turn)
    local start_col = math.max(0, math.min(n - 1, math.floor(track.startx / cell + 0.5)))
    local start_row = math.max(0, math.min(n - 1, math.floor(track.starty / cell + 0.5)))
    local lift = at.Z - 80 - heights[start_row * n + start_col]
    local names = parameter_names("/Script/ProceduralMeshComponent.ProceduralMeshComponent:CreateMeshSection_LinearColor")

    local function height(col, row)
        col = col < 0 and 0 or (col > n - 1 and n - 1 or col)
        row = row < 0 and 0 or (row > n - 1 and n - 1 or row)
        return heights[row * n + col]
    end

    local chunks = math.ceil((n - 1) / CHUNK)
    -- The ground is drawn as one object so that no borders show. Collision is built in separate
    -- pieces, because one object would be cooked again for every section added. They live on a
    -- hidden actor of their own: drawn over the ground they would flicker against it.
    local unseen = spawn_actor(world)
    if not valid(unseen) then
        log("could not spawn an actor")
        return nil
    end
    local shown = new_mesh(actor)
    shown:SetCollisionEnabled(0)
    for chunk_row = 0, chunks - 1 do
        for chunk_col = 0, chunks - 1 do
            local col0, row0 = chunk_col * CHUNK, chunk_row * CHUNK
            local col1, row1 = math.min(col0 + CHUNK, n - 1), math.min(row0 + CHUNK, n - 1)
            local vertices, normals, uvs, triangles = {}, {}, {}, {}
            local v = 0
            for row = row0, row1 do
                local dy = row * cell - track.starty
                for col = col0, col1 do
                    local dx = col * cell - track.startx
                    v = v + 1
                    vertices[v] = { X = at.X + cos * dx - sin * dy, Y = at.Y + sin * dx + cos * dy, Z = lift + height(col, row) }
                    local gx = (height(col + 1, row) - height(col - 1, row)) / (2 * cell)
                    local gy = (height(col, row + 1) - height(col, row - 1)) / (2 * cell)
                    local length = math.sqrt(gx * gx + gy * gy + 1)
                    local nx, ny = -gx / length, -gy / length
                    normals[v] = { X = cos * nx - sin * ny, Y = sin * nx + cos * ny, Z = 1 / length }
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
            log(string.format("  chunk %d of %d", chunk_row * chunks + chunk_col + 1, chunks * chunks))
            local section = chunk_row * chunks + chunk_col
            add_section(shown, section, vertices, triangles, normals, uvs, names, false)
            local solid = new_mesh(unseen)
            solid:SetCollisionProfileName(FName("BlockAll"), true)
            add_section(solid, 0, vertices, triangles, normals, uvs, names, true)
        end
        collectgarbage()
    end
    unseen:SetActorHiddenInGame(true)
    return { actor, unseen }, shown, chunks * chunks
end

-- The original level's ground and dressing. Sky, lights, cameras and the game's own objects stay.
local hidden_classes = { "^Landscape", "^StaticMeshActor$", "^InstancedFoliageActor$", "^BP_ISM", "^BP_SplineBased_Fences",
                         "^BP_OffTrack_PCG", "^BP_TextureBasedMainPCG", "^BP_Tent", "^BP_SM_van", "^BP_Pit",
                         "^BP_StartingGate", "^NiagaraActor$", "^Actor$" }

local function hide_level(ours)
    local keep = {}
    for _, actor in ipairs(ours) do keep[actor:GetFullName()] = true end
    local primitive = StaticFindObject("/Script/Engine.PrimitiveComponent")
    local count = 0
    for _, actor in ipairs(FindAllOf("Actor") or {}) do
        local ok, class = pcall(function() return actor:GetClass():GetFName():ToString() end)
        if ok then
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

local built_in -- the world the track was built in
local ground_mesh, ground_sections, ground_picture, candidates, chosen

-- Materials in the game that take a picture as their colour. F8 tries them on the ground in turn.
local function find_materials()
    local found = {}
    for _, material in ipairs(FindAllOf("MaterialInstanceConstant") or {}) do
        pcall(function()
            local inputs = {}
            material.TextureParameterValues:ForEach(function(_, element)
                local name = element:get().ParameterInfo.Name:ToString()
                -- "CR/CA" is this game's colour picture (roughness or opacity in its alpha).
                if name == "CR/CA" or name == "Albedo" then
                    inputs[#inputs + 1] = name
                end
            end)
            if #inputs > 0 then found[#found + 1] = { material = material, inputs = inputs } end
        end)
    end
    table.sort(found, function(a, b)
        local function rank(entry)
            local name = entry.material:GetFName():ToString():lower()
            -- signs and banners first: they show their picture exactly where the mesh says to
            for i, word in ipairs({ "sign", "banner", "mule", "barrel", "pallet", "bales", "concrete", "stones" }) do
                if name:find(word) then return i end
            end
            return 100
        end
        local x, y = rank(a), rank(b)
        if x ~= y then return x < y end
        return a.material:GetFName():ToString() < b.material:GetFName():ToString()
    end)
    return found
end

-- What actually ended up on the ground, for working out why a picture does not show.
local function report_material(entry)
    pcall(function() log("  on the ground now: " .. ground_mesh:GetMaterial(0):GetFullName()) end)
    pcall(function()
        local value = ground_mesh:GetMaterial(0):K2_GetTextureParameterValue(FName(entry.inputs[1]))
        log("  its " .. entry.inputs[1] .. " picture: " .. value:GetFullName())
    end)
    pcall(function() log("  made from: " .. entry.material.Parent:GetFullName()) end)
    pcall(function()
        local names = {}
        entry.material.ScalarParameterValues:ForEach(function(_, element)
            names[#names + 1] = element:get().ParameterInfo.Name:ToString() .. "=" .. tostring(element:get().ParameterValue)
        end)
        log("  numbers: " .. table.concat(names, ", "))
    end)
end

-- A few of the mesh's picture coordinates, read back from the component.
local function report_coordinates(mesh)
    local ok, problem = pcall(function()
        local section = mesh.ProcMeshSections[1]
        local vertices = section.ProcVertexBuffer
        local count = vertices:GetArrayNum()
        for _, i in ipairs({ 1, 2, 130, count }) do
            local v = vertices[i]
            log(string.format("  vertex %d of %d: picture at %.3f %.3f", i, count, v.UV0.X, v.UV0.Y))
        end
    end)
    if not ok then log("  could not read the coordinates back: " .. tostring(problem)) end
end

local function try_material(index)
    local entry = candidates[index]
    log(string.format("material %d of %d: %s  [%s]", index, #candidates, entry.material:GetFullName(),
                      table.concat(entry.inputs, ", ")))
    local instance = ground_mesh:CreateDynamicMaterialInstance(0, entry.material, FName("None"))
    for _, input in ipairs(entry.inputs) do instance:SetTextureParameterValue(FName(input), ground_picture) end
    for section = 1, ground_sections - 1 do ground_mesh:SetMaterial(section, instance) end
    report_material(entry)
end

local function load_custom_track()
    local controller = FindFirstOf("PlayerController")
    if not valid(controller) or not valid(controller.Pawn) then
        log("no pawn: press F10 while riding")
        return
    end
    local world = controller:GetWorld()
    local address = world:GetAddress()
    if built_in == address then
        log("already built in this level")
        return
    end
    local started = os.clock()
    local track = step("reading the track", load_track)
    if not track then return end
    log(string.format("  %s: %d x %d points over %.0f m", tostring(track.title), track.n, track.n, track.size / 100))
    local at = controller.Pawn:K2_GetActorLocation()
    local ahead = controller.Pawn:GetActorForwardVector()
    local ground
    step("building the ground", function()
        ground, ground_mesh, ground_sections = build_ground(track, world, at, math.atan(ahead.Y, ahead.X))
    end)
    if not ground then return end
    built_in = address
    step("listing materials", function() candidates, chosen = find_materials(), 0 end)
    ground_picture = step("loading the ground picture", function()
        local library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        return library:ImportFileAsTexture2D(world, track.picture)
    end)
    log("  " .. #candidates .. " materials to try with F8, picture " .. tostring(valid(ground_picture)))
    report_coordinates(ground_mesh)
    if #candidates > 0 and valid(ground_picture) then
        step("putting the picture on the ground", function() chosen = 1; try_material(1) end)
    end
    step("hiding the original level", function() hide_level(ground) end)
    log(string.format("track loaded in %.1f s", os.clock() - started))
end

RegisterKeyBind(Key.F10, function()
    ExecuteInGameThread(function()
        log("F10 pressed")
        local ok, problem = pcall(load_custom_track)
        if not ok then log("track error: " .. tostring(problem)) end
        log("F10 done")
    end)
end)

---------------------------------------------------------------- 4. trying materials (F8; F11 is the game's full screen)

RegisterKeyBind(Key.F8, function()
    ExecuteInGameThread(function()
        local ok, problem = pcall(function()
            if not candidates or #candidates == 0 or not valid(ground_picture) or not valid(ground_mesh) then
                log("F8: press F10 first (or there is no picture or no usable material)")
                return
            end
            chosen = chosen % #candidates + 1
            try_material(chosen)
        end)
        if not ok then log("material error: " .. tostring(problem)) end
    end)
end)

log("ready")
