-- MTGTrackProbe: records how Motocross The Game describes its tracks and builds a level.
-- It only reads. The report goes to probe.txt in the mod's folder.
--
-- Online safety: this is loaded by UE4SS, which only works when the game is started without
-- Easy Anti-Cheat. Nothing here touches the anti-cheat.

local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]Scripts[/\\][^/\\]+$") or "."
local report_path = here .. "/probe.txt"

local function write(line)
    local file = io.open(report_path, "a")
    if file then
        file:write(line, "\n")
        file:close()
    end
end

do
    local file = io.open(report_path, "w")
    if file then
        file:write("MTGTrackProbe " .. os.date() .. "\n")
        file:close()
    end
end

local function try(fn, fallback)
    local ok, result = pcall(fn)
    if ok then return result end
    return fallback
end

local function name_of(object)
    return try(function() return object:GetFName():ToString() end, "?")
end

local function full_name(object)
    return try(function() return object:GetFullName() end, "?")
end

local function valid(object)
    return object ~= nil and try(function() return object:IsValid() end, false)
end

local function kind_of(property)
    return try(function() return property:GetClass():GetFName():ToString() end, "?")
end

-- The properties declared by a struct or class, with the type each refers to.
local function properties(struct)
    local list = {}
    pcall(function()
        struct:ForEachProperty(function(property)
            local entry = { name = name_of(property), kind = kind_of(property), property = property }
            if entry.kind == "StructProperty" then
                entry.struct = try(function() return property:GetStruct() end)
                entry.detail = full_name(entry.struct)
            elseif entry.kind == "ArrayProperty" then
                local inner = try(function() return property:GetInner() end)
                if inner then
                    entry.inner = { kind = kind_of(inner), property = inner }
                    if entry.inner.kind == "StructProperty" then
                        entry.inner.struct = try(function() return inner:GetStruct() end)
                        entry.detail = "of " .. full_name(entry.inner.struct)
                    else
                        entry.detail = "of " .. entry.inner.kind
                    end
                end
            elseif entry.kind == "ObjectProperty" then
                entry.detail = try(function() return property:GetPropertyClass():GetFName():ToString() end)
            end
            list[#list + 1] = entry
        end)
    end)
    return list
end

-- A value as text. Structs and arrays are expanded a few levels deep.
local function describe(value, entry, depth)
    local kind = type(value)
    if kind == "number" or kind == "boolean" then return tostring(value) end
    if kind == "string" then return '"' .. value .. '"' end
    if value == nil then return "nil" end

    if entry and entry.kind == "StructProperty" and entry.struct and depth < 4 then
        local parts = {}
        for _, member in ipairs(properties(entry.struct)) do
            local inner = try(function() return value[member.name] end)
            parts[#parts + 1] = member.name .. "=" .. describe(inner, member, depth + 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    if entry and entry.kind == "ArrayProperty" and depth < 4 then
        local parts = {}
        local count = try(function() return value:GetArrayNum() end, 0)
        pcall(function()
            value:ForEach(function(index, element)
                if index > 6 then return true end
                parts[#parts + 1] = describe(try(function() return element:get() end), entry.inner, depth + 1)
            end)
        end)
        return "[" .. count .. ": " .. table.concat(parts, "; ") .. "]"
    end
    local text = try(function() return value:ToString() end)
    if type(text) == "string" then return '"' .. text .. '"' end
    local object = try(function() return value:GetFullName() end)
    if type(object) == "string" then return object end
    return "<" .. tostring(value) .. ">"
end

local function dump_struct_layout(title, struct)
    write("")
    write("== " .. title .. "  " .. full_name(struct))
    local current, guard = struct, 0
    while valid(current) and guard < 6 do
        local own = properties(current)
        if #own > 0 then write("  -- from " .. name_of(current)) end
        for _, entry in ipairs(own) do
            write("  " .. entry.kind .. " " .. entry.name .. (entry.detail and ("  " .. entry.detail) or ""))
        end
        pcall(function()
            current:ForEachFunction(function(f) write("  function " .. name_of(f)) end)
        end)
        current = try(function() return current:GetSuperStruct() end)
        guard = guard + 1
        local parent = valid(current) and name_of(current) or ""
        if parent == "Object" or parent == "Actor" or parent == "ActorComponent" or parent == "" then break end
    end
end

local dumped_tables = {}

local function dump_tables()
    local found = 0
    for _, data_table in ipairs(FindAllOf("DataTable") or {}) do
        local row_struct = try(function() return data_table:GetRowStruct() end)
        local struct_name = valid(row_struct) and name_of(row_struct) or ""
        if struct_name:find("MTG") and not dumped_tables[full_name(data_table)] then
            local count = try(function() return #data_table end, 0)
            if count > 0 then
                dumped_tables[full_name(data_table)] = true
                found = found + 1
                write("")
                write("######## table " .. full_name(data_table) .. "  rows=" .. count)
                local layout = try(function() return StaticFindObject("/Script/MotocrossTheGame." .. struct_name) end)
                if not valid(layout) then layout = row_struct end
                dump_struct_layout("row struct", layout)
                local columns = properties(layout)
                local rows = 0
                pcall(function()
                    data_table:ForEachRow(function(row_name, row)
                        rows = rows + 1
                        if rows > 40 then return true end
                        write("  row " .. tostring(try(function() return row_name:ToString() end, row_name)))
                        for _, column in ipairs(columns) do
                            local value = try(function() return row[column.name] end)
                            write("    " .. column.name .. " = " .. describe(value, column, 0))
                        end
                    end)
                end)
            end
        end
    end
    return found
end

local dumped_classes = false

local function dump_classes()
    if dumped_classes then return end
    dumped_classes = true
    for _, path in ipairs({
        "/Script/MotocrossTheGame.MTGTrackSpline",
        "/Script/MotocrossTheGame.MTGTrackSplineComponent",
        "/Script/MotocrossTheGame.MTGTrackSplineMetadata",
        "/Script/MotocrossTheGame.MTGTrackData",
        "/Script/MotocrossTheGame.MTGStartingGate",
        "/Script/MotocrossTheGame.MTGEnvironmentSystem",
        "/Script/MotocrossTheGame.MTGStaticDataCollectionSystem",
        "/Script/MotocrossTheGame.MTGMenuEntryAction_TrackList",
        "/Script/ProceduralMeshComponent.ProceduralMeshComponent",
        "/Script/MotocrossTheGame.MTGTrackMapData",
        "/Script/MotocrossTheGame.MTGTrackSplineGates",
        "/Script/MotocrossTheGame.MTGStartingGateSlot",
        "/Script/MotocrossTheGame.MTGTerrainSurfaceData",
        "/Script/MotocrossTheGame.MTGGameModeRaceDefinition",
        "/Script/MotocrossTheGame.MTGWorldSettings",
    }) do
        local class = try(function() return StaticFindObject(path) end)
        if valid(class) then dump_struct_layout("class", class) else write("not found: " .. path) end
    end
end

-- What the loaded level is made of.
local dumped_worlds = {}

local function dump_world()
    local world = try(function() return FindFirstOf("World") end)
    local controller = try(function() return FindFirstOf("PlayerController") end)
    if valid(controller) then world = try(function() return controller:GetWorld() end, world) end
    if not valid(world) then return end
    local key = full_name(world)
    if dumped_worlds[key] then return end

    local actors = FindAllOf("Actor") or {}
    if #actors < 20 then return end
    dumped_worlds[key] = true
    write("")
    write("######## world " .. key .. "  actors=" .. #actors)

    local counts, examples = {}, {}
    for _, actor in ipairs(actors) do
        local class = try(function() return actor:GetClass():GetFName():ToString() end, "?")
        counts[class] = (counts[class] or 0) + 1
        examples[class] = examples[class] or actor
    end
    local classes = {}
    for class in pairs(counts) do classes[#classes + 1] = class end
    table.sort(classes)
    for _, class in ipairs(classes) do
        write(string.format("  %5d  %s   e.g. %s", counts[class], class, full_name(examples[class])))
    end

    for _, short in ipairs({ "LandscapeComponent", "LandscapeHeightfieldCollisionComponent",
                             "ProceduralMeshComponent", "DynamicMeshComponent", "SplineMeshComponent",
                             "InstancedStaticMeshComponent", "HierarchicalInstancedStaticMeshComponent",
                             "MTGTrackSplineComponent", "RuntimeVirtualTextureVolume" }) do
        local found = FindAllOf(short) or {}
        write(string.format("  component %-42s %d", short, #found))
    end
    for _, spline in ipairs(FindAllOf("MTGTrackSpline") or {}) do
        write("  track spline " .. full_name(spline))
        for _, entry in ipairs(properties(try(function() return spline:GetClass() end))) do
            write("    reading " .. entry.name)
            write("    " .. entry.name .. " = " .. describe(try(function() return spline[entry.name] end), entry, 1))
        end
    end
end

-- The menu's tables are read once, shortly after start, and then the probe stops looking by itself:
-- searching the game while a level is loading can crash it. A level is only examined on F8.
local passes, finished = 0, false
LoopInGameThreadWithDelay(5000, function()
    if finished then return true end
    passes = passes + 1
    local ok, problem = pcall(function()
        if passes >= 3 then
            if dump_tables() > 0 or passes >= 12 then
                dump_classes()
                finished = true
                write("")
                write("menu data recorded; press F8 on a track")
            end
        end
    end)
    if not ok then write("probe error: " .. tostring(problem)) end
    return finished
end)

RegisterKeyBind(Key.F8, function()
    ExecuteInGameThread(function()
        write("F8 pressed")
        dumped_worlds = {}
        local ok, problem = pcall(function()
            dump_tables()
            dump_world()
        end)
        if not ok then write("probe error: " .. tostring(problem)) end
        write("F8 done")
    end)
end)

write("probe started")
