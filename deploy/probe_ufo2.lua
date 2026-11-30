--!nonstrict
-- probe_ufo2.lua - 0.2s probe for UFO speed/credit budget (Economy, MoonConfig, VehicleSweep, StrokeSync, UfoView)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON UFO & BUDGET PROBE ===" }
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

dumpRange("RS.Economy [L147-L225 Vehicles]", ReplicatedStorage:FindFirstChild("Economy"), 147, 225)
dumpRange("RS.MoonConfig [FULL]", ReplicatedStorage:FindFirstChild("MoonConfig"), 1, 200)
dumpRange("RS.VehicleSweep [FULL]", ReplicatedStorage:FindFirstChild("VehicleSweep"), 1, 260)
dumpRange("RS.StrokeSync [FULL]", ReplicatedStorage:FindFirstChild("StrokeSync"), 1, 260)
dumpRange("RS.UfoRules [L221-END]", ReplicatedStorage:FindFirstChild("UfoRules"), 221, 700)

local ps = lp and lp:FindFirstChild("PlayerScripts")
local cs = ps and ps:FindFirstChild("ClientSystems")
if cs then
    dumpRange("ClientSystems.UfoView [L650-END]", cs:FindFirstChild("UfoView"), 650, 1050)
end

-- Check if Vehicles module table is accessible via filtergc / getgc
local gcVehOk = false
if type(getgc) == "function" then
    local okG, gc = pcall(getgc, true)
    if okG and type(gc) == "table" then
        for _, v in ipairs(gc) do
            if type(v) == "table" and rawget(v, "name") == "Vehicles" and type(rawget(v, "setDriveOverride")) == "function" then
                gcVehOk = true
                break
            end
        end
    end
end
add("\nGC Vehicles.setDriveOverride found = " .. tostring(gcVehOk))

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_ufo2_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("UFO2 PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_ufo2_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMUfo2ProbeBanner"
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
