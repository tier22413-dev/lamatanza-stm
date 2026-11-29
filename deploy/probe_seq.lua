--!nonstrict
-- probe_seq.lua - 0.2s probe for UI_ScreenAction/OpenScreen args, StatSheets, UpgradeTreeRules.canBuy, and BrushFootprint
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON SEQUENTIAL PROBE ===" }
local function add(s) table.insert(out, tostring(s)) end

local function dumpRange(label, inst, sLine, eLine)
    if not inst or type(decompile) ~= "function" then
        add("\n=== " .. label .. " (missing) ===")
        return
    end
    local ok, src = pcall(decompile, inst)
    if not ok or type(src) ~= "string" then
        add("\n=== " .. label .. " (decompile failed) ===")
        return
    end
    local lines = string.split(src, "\n")
    local s = math.max(1, sLine or 1)
    local e = math.min(#lines, eLine or #lines)
    add(string.format("\n=== %s (L%d-L%d / %d) ===", label, s, e, #lines))
    for i = s, e do
        add(string.format("L%d: %s", i, lines[i]))
    end
end

local ps = lp and lp:FindFirstChild("PlayerScripts")
local cs = ps and ps:FindFirstChild("ClientSystems")

if cs then
    -- Exact buy / screenAction function inside UpgradesView (where u33, u34 are defined!)
    dumpRange("UpgradesView [L520-L790 u33/u34/screenAction]", cs:FindFirstChild("UpgradesView"), 520, 790)
    -- Where u2.screenAction is sent (PlaceholderUI / SystemBoot)
    dumpRange("SystemBoot [screenAction/remote]", ReplicatedStorage:FindFirstChild("SystemBoot"), 1, 140)
    dumpRange("PlaceholderUI [screenAction]", cs:FindFirstChild("PlaceholderUI"), 1, 120)
end

-- StatSheets + BayViews + BrushFootprint + AimRules
add("\n=== ReplicatedStorage.StatSheets ===")
local ss = ReplicatedStorage:FindFirstChild("StatSheets")
if ss then
    for _, ch in ipairs(ss:GetChildren()) do
        local okA, attrs = pcall(function() return ch:GetAttributes() end)
        local ks = {}
        if okA and type(attrs) == "table" then
            for k, v in pairs(attrs) do table.insert(ks, tostring(k) .. "=" .. tostring(v)) end
            table.sort(ks)
        end
        add("  StatSheet." .. ch.Name .. " {" .. table.concat(ks, ", ") .. "}")
    end
end

add("\n=== ReplicatedStorage.BayViews ===")
local bv = ReplicatedStorage:FindFirstChild("BayViews")
if bv then
    for _, ch in ipairs(bv:GetChildren()) do
        local okA, attrs = pcall(function() return ch:GetAttributes() end)
        local ks = {}
        if okA and type(attrs) == "table" then
            for k, v in pairs(attrs) do table.insert(ks, tostring(k) .. "=" .. tostring(v)) end
            table.sort(ks)
        end
        add("  BayView." .. ch.Name .. " {" .. table.concat(ks, ", ") .. "}")
    end
end

dumpRange("RS.BrushFootprint [FULL]", ReplicatedStorage:FindFirstChild("BrushFootprint"), 1, 80)
dumpRange("RS.AimRules [HEAD]", ReplicatedStorage:FindFirstChild("AimRules"), 1, 80)

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_seq_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("SEQ PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_seq_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMSeqProbeBanner"
    sg.DisplayOrder = 999999
    sg.Parent = (type(gethui) == "function" and gethui()) or lp:FindFirstChildOfClass("PlayerGui")
    local f = Instance.new("Frame")
    f.Size = UDim2.fromOffset(480, 34)
    f.Position = UDim2.new(0.5, -240, 0, 18)
    f.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
    f.BorderColor3 = Color3.fromRGB(123, 194, 21)
    f.Parent = sg
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -16, 1, 0)
    l.Position = UDim2.fromOffset(8, 0)
    l.BackgroundTransparency = 1
    l.Font = Enum.Font.Code
    l.TextSize = 13
    l.TextColor3 = Color3.fromRGB(123, 194, 21)
    l.Text = msg
    l.Parent = f
    task.delay(6, function() pcall(function() sg:Destroy() end) end)
end)
