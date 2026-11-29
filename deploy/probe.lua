--!nonstrict
-- probe.lua - Targeted Sweep The Moon (PlaceId 104013333584382) Decompiler & API Probe
-- Extracts exact call signatures for DustRemotes, EmptyOut_Set, TakeDust_Take, UI_ScreenAction, MoonStats_Read, ShardDrops

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = {}
local function add(s)
    table.insert(out, tostring(s))
end

local function dumpVal(v, depth)
    depth = depth or 0
    if depth > 2 then return tostring(v) end
    if type(v) == "table" then
        local parts = {}
        local n = 0
        for k, val in pairs(v) do
            n = n + 1
            if n > 12 then table.insert(parts, "...") break end
            table.insert(parts, tostring(k) .. "=" .. dumpVal(val, depth + 1))
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return tostring(v)
end

add("=== SWEEP THE MOON TARGETED PROBE ===")
add("PlaceId=" .. tostring(game.PlaceId))

-- 1) Read-only MoonStats_Read & DustRemotes.Snapshot sample
local remotes = ReplicatedStorage:FindFirstChild("Remotes")
if remotes then
    local ms = remotes:FindFirstChild("MoonStats_Read")
    if ms and ms:IsA("RemoteFunction") then
        local ok, res = pcall(function() return ms:InvokeServer() end)
        add("MoonStats_Read() -> ok=" .. tostring(ok) .. " res=" .. dumpVal(res, 0))
    end
end

local dustRem = ReplicatedStorage:FindFirstChild("DustRemotes")
if dustRem then
    local snap = dustRem:FindFirstChild("Snapshot")
    if snap and snap:IsA("RemoteFunction") then
        local ok, res = pcall(function() return snap:InvokeServer() end)
        add("DustRemotes.Snapshot() -> ok=" .. tostring(ok) .. " type=" .. type(res) .. " sample=" .. dumpVal(res, 0))
    end
end

-- 2) Inspect DustClient, ShardDrops, CentralBuilding intake/bays, LocalPlayer attrs
local function sampleFolder(name)
    local f = Workspace:FindFirstChild(name)
    if not f then return end
    local ch = f:GetChildren()
    add(string.format("\n-- Workspace.%s (%d children) --", name, #ch))
    for i = 1, math.min(#ch, 6) do
        local c = ch[i]
        local okA, attrs = pcall(function() return c:GetAttributes() end)
        add(string.format("  %s <%s> attrs=%s", c.Name, c.ClassName, okA and dumpVal(attrs, 1) or "{}"))
    end
end

sampleFolder("DustClient")
sampleFolder("ShardDrops")
sampleFolder("BasketHeaps")
sampleFolder("RobotsLocal")
sampleFolder("ToolShelf")
sampleFolder("Vehicles")

if lp then
    local okA, attrs = pcall(function() return lp:GetAttributes() end)
    add("\n-- LocalPlayer Attrs -- " .. (okA and dumpVal(attrs, 1) or "{}"))
end

-- 3) Search & decompile ONLY the client scripts that reference our key remotes & vehicles
local keywords = {
    "DustRemotes",
    "Strokes",
    "Stroke",
    "VehicleStroke",
    "EmptyOut_Set",
    "TakeDust_Take",
    "UI_ScreenAction",
    "UI_OpenScreen",
    "ShardDrops",
    "Vehicles",
    "MaxSpeed",
}

if type(decompile) == "function" then
    add("\n-- DECOMPILED REMOTE CALL SITES --")
    local scripts = {}
    if type(getscripts) == "function" then
        local okS, res = pcall(getscripts)
        if okS and type(res) == "table" then scripts = res end
    end
    local matched = 0
    for _, s in ipairs(scripts) do
        if matched >= 12 then break end
        if typeof(s) == "Instance" and (s:IsA("LocalScript") or s:IsA("ModuleScript")) then
            local full = ""
            pcall(function() full = s:GetFullName() end)
            local lfull = string.lower(full)
            -- Skip Roblox core/chat/camera scripts
            if not string.find(lfull, "playermodule") and not string.find(lfull, "chat") and not string.find(lfull, "rbx") then
                -- Fast bytecode pre-filter (<0.1ms) so we ONLY decompile scripts that actually touch our remotes!
                local hitKw = nil
                if type(getscriptbytecode) == "function" then
                    local okBc, bc = pcall(getscriptbytecode, s)
                    if okBc and type(bc) == "string" then
                        for _, kw in ipairs(keywords) do
                            if string.find(bc, kw, 1, true) then
                                hitKw = kw
                                break
                            end
                        end
                    end
                else
                    hitKw = "scan"
                end
                if hitKw then
                    local okD, src = pcall(decompile, s)
                    if okD and type(src) == "string" and #src > 0 then
                        if hitKw == "scan" then
                            hitKw = nil
                            for _, kw in ipairs(keywords) do
                                if string.find(src, kw, 1, true) then
                                    hitKw = kw
                                    break
                                end
                            end
                        end
                        if hitKw then
                            matched = matched + 1
                            add("\n=== SCRIPT [" .. hitKw .. "]: " .. full .. " ===")
                            local lines = string.split(src, "\n")
                            local printed = 0
                            for idx, line in ipairs(lines) do
                                if printed >= 75 then break end
                                local keep = string.find(line, "FireServer", 1, true)
                                    or string.find(line, "InvokeServer", 1, true)
                                    or string.find(line, "DustRemotes", 1, true)
                                    or string.find(line, "EmptyOut", 1, true)
                                    or string.find(line, "TakeDust", 1, true)
                                    or string.find(line, "UI_Screen", 1, true)
                                    or string.find(line, "Shard", 1, true)
                                    or string.find(line, "Stroke", 1, true)
                                    or string.find(line, "Canister", 1, true)
                                if keep then
                                    local sIdx = math.max(1, idx - 2)
                                    local eIdx = math.min(#lines, idx + 3)
                                    for k = sIdx, eIdx do
                                        add(string.format("L%d: %s", k, lines[k]))
                                        printed = printed + 1
                                    end
                                    add("---")
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    add("Matched scripts: " .. tostring(matched))
else
    add("decompile() not available on this executor")
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then
    pcall(writefile, "lamatanza_stm_probe.txt", report)
end
if type(setclipboard) == "function" then
    pcall(setclipboard, report)
end
print("[LA MATANZA PROBE] Done (" .. tostring(#report) .. " bytes) -> Copied to clipboard & saved to lamatanza_stm_probe.txt")
