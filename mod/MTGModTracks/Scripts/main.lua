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

log("ready")
