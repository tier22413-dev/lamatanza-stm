--!nonstrict
-- probe.lua - Lightweight Sweep The Moon Live Inspector (Potassium + Universal)
-- Inspects Workspace structure, Remotes, Player stats, HUDs, and client scripts via decompile()

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = {}
local function add(s)
    table.insert(out, tostring(s))
end

local function attrsStr(inst)
    local ok, attrs = pcall(function() return inst:GetAttributes() end)
    if not ok or type(attrs) ~= "table" then return "" end
    local parts = {}
    for k, v in pairs(attrs) do
        table.insert(parts, tostring(k) .. "=" .. tostring(v))
    end
    return #parts > 0 and (" [" .. table.concat(parts, ", ") .. "]") or ""
end

add("=== LA MATANZA // SWEEP THE MOON LIVE PROBE ===")
add(string.format("PlaceId=%s JobId=%s Player=%s", tostring(game.PlaceId), tostring(game.JobId), lp and lp.Name or "?"))
if type(identifyexecutor) == "function" then
    local ok, n, v = pcall(identifyexecutor)
    if ok then add("Executor=" .. tostring(n) .. " " .. tostring(v)) end
end

if lp then
    local pg = lp:FindFirstChildOfClass("PlayerGui") or lp:FindFirstChild("PlayerGui")
    add("\n-- LOCALPLAYER VALUES & ATTRS --" .. attrsStr(lp))
    for _, d in ipairs(lp:GetDescendants()) do
        if d:IsA("ValueBase") and (not pg or not d:IsDescendantOf(pg)) then
            add("  " .. d:GetFullName() .. " = " .. tostring(d.Value))
        end
    end
    if pg then
        add("\n-- PLAYERGUI SCREENS & HUD LABELS --")
        for _, g in ipairs(pg:GetChildren()) do
            add("  Screen: " .. g.Name .. " <" .. g.ClassName .. "> Enabled=" .. tostring(g.Enabled))
        end
        local hudCount = 0
        for _, d in ipairs(pg:GetDescendants()) do
            if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible and #d.Text > 0 and #d.Text < 60 then
                hudCount = hudCount + 1
                if hudCount <= 60 then
                    add("  UI: " .. d:GetFullName() .. " => \"" .. d.Text .. "\"")
                end
            end
        end
    end
end

add("\n-- WORKSPACE TREE (DEPTH 2 + SAMPLE CHILDREN) --")
for _, top in ipairs(Workspace:GetChildren()) do
    if not (Players:GetPlayerFromCharacter(top)) and top.Name ~= "Terrain" and top.Name ~= "Camera" then
        local ch = top:GetChildren()
        add(string.format("  %s <%s> (%d children)%s", top.Name, top.ClassName, #ch, attrsStr(top)))
        for i = 1, math.min(#ch, 8) do
            local sub = ch[i]
            local subCh = sub:GetChildren()
            add(string.format("    .%s <%s> (%d)%s", sub.Name, sub.ClassName, #subCh, attrsStr(sub)))
            if #subCh > 0 and #subCh <= 8 then
                for j = 1, math.min(#subCh, 4) do
                    local leaf = subCh[j]
                    local extra = ""
                    if leaf:IsA("BasePart") then
                        extra = string.format(" Size=(%.1f,%.1f,%.1f) Trans=%.2f Touch=%s Prompt=%s",
                            leaf.Size.X, leaf.Size.Y, leaf.Size.Z, leaf.Transparency,
                            tostring(leaf:FindFirstChildOfClass("TouchTransmitter") ~= nil),
                            tostring(leaf:FindFirstChildOfClass("ProximityPrompt") ~= nil))
                    end
                    add(string.format("      .%s <%s>%s%s", leaf.Name, leaf.ClassName, attrsStr(leaf), extra))
                end
            end
        end
    end
end

add("\n-- REPLICATEDSTORAGE REMOTES & MODULES --")
for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
    if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
        add("  [REMOTE] " .. d.ClassName .. ": " .. d:GetFullName())
    elseif d:IsA("ModuleScript") and (d.Parent == ReplicatedStorage or (d.Parent and d.Parent.Parent == ReplicatedStorage)) then
        add("  [MODULE] " .. d:GetFullName())
    end
end

if type(decompile) == "function" then
    add("\n-- KEY CLIENT SCRIPT EXCERPTS (DECOMPILE) --")
    local scripts = {}
    if type(getscripts) == "function" then
        local okS, res = pcall(getscripts)
        if okS and type(res) == "table" then scripts = res end
    end
    local hits = 0
    for _, s in ipairs(scripts) do
        if hits >= 6 then break end
        if typeof(s) == "Instance" and (s:IsA("LocalScript") or s:IsA("ModuleScript")) then
            local ln = string.lower(s:GetFullName())
            if string.find(ln, "sweep") or string.find(ln, "dust") or string.find(ln, "tile")
                or string.find(ln, "deposit") or string.find(ln, "sell") or string.find(ln, "upgrade")
                or string.find(ln, "canister") or string.find(ln, "brush") or string.find(ln, "class") then
                local okD, src = pcall(decompile, s)
                if okD and type(src) == "string" and #src > 0 then
                    hits = hits + 1
                    add("=== SCRIPT: " .. s:GetFullName() .. " ===")
                    add(string.sub(src, 1, 1800))
                end
            end
        end
    end
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then
    pcall(writefile, "lamatanza_stm_probe.txt", report)
end
if type(setclipboard) == "function" then
    pcall(setclipboard, report)
end
print("LA MATANZA PROBE COMPLETE (" .. tostring(#report) .. " bytes) -> Copied to clipboard & saved to lamatanza_stm_probe.txt")
