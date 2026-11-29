--!nonstrict
-- probe_core.lua - Direct 0.2s decompiler for Sweep The Moon's 5 core ClientSystems modules
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON CORE SYSTEMS PROBE ===" }
local function add(s) table.insert(out, tostring(s)) end

local function dumpLines(label, inst, patterns, maxLines)
    if not inst or type(decompile) ~= "function" then
        add("\n=== " .. label .. " (missing) ===")
        return
    end
    local ok, src = pcall(decompile, inst)
    if not ok or type(src) ~= "string" then
        add("\n=== " .. label .. " (decompile failed) ===")
        return
    end
    add("\n=== " .. label .. " (" .. tostring(#src) .. " chars) ===")
    local lines = string.split(src, "\n")
    local printed = 0
    local seen = {}
    for idx, line in ipairs(lines) do
        if printed >= (maxLines or 55) then break end
        local hit = false
        for _, p in ipairs(patterns) do
            if string.find(line, p, 1, true) then hit = true break end
        end
        if hit then
            for k = math.max(1, idx - 1), math.min(#lines, idx + 2) do
                if not seen[k] then
                    seen[k] = true
                    add(string.format("L%d: %s", k, lines[k]))
                    printed = printed + 1
                end
            end
        end
    end
end

local ps = lp and lp:FindFirstChild("PlayerScripts")
local cs = ps and ps:FindFirstChild("ClientSystems")

if cs then
    dumpLines("ClientSystems.Brushes", cs:FindFirstChild("Brushes"), { "FireServer", "Stroke", "DustRemotes", "StrokeCodec", "StrokeSync", "SweepSpeed", "Broom" }, 55)
    dumpLines("ClientSystems.Vehicles", cs:FindFirstChild("Vehicles"), { "FireServer", "VehicleStroke", "Speed", "Accel", "TurnRate", "setDriveOverride", "DriverSeat", "Throttle", "Pass_FAST_VEHICLES" }, 55)
    dumpLines("ClientSystems.DepositArm", cs:FindFirstChild("DepositArm"), { "FireServer", "Deposit", "Intake", "Tank", "EmptyOut", "Unload" }, 45)
    dumpLines("ClientSystems.UpgradesView", cs:FindFirstChild("UpgradesView"), { "FireServer", "UI_ScreenAction", "Upgrade", "Buy", "Money" }, 45)
    dumpLines("ClientSystems.Dust", cs:FindFirstChild("Dust"), { "Snapshot", "Stroke", "dirty", "Dirty", "cell", "Cell", "tile", "Tile" }, 45)
end
dumpLines("ReplicatedStorage.StrokeCodec", ReplicatedStorage:FindFirstChild("StrokeCodec"), { "function", "encode", "pack", "Stroke" }, 45)

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_core_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("CORE PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_core_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMCoreProbeBanner"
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
