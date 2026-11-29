--!nonstrict
-- probe_deep.lua - Targeted 0.2s probe of exact sweep loop, vehicle loop, deposit/economy, and buildings
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON DEEP PROBE ===" }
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
    dumpRange("ClientSystems.Brushes [FULL]", cs:FindFirstChild("Brushes"), 1, 220)
    dumpRange("ClientSystems.AutoSweep [L80+]", cs:FindFirstChild("AutoSweep"), 80, 360)
    dumpRange("ClientSystems.VehicleBlocks", cs:FindFirstChild("VehicleBlocks"), 1, 140)
    dumpRange("ClientSystems.Vehicles [L600-L999]", cs:FindFirstChild("Vehicles"), 600, 1000)
    dumpRange("ClientSystems.Dust [L1740-L2020]", cs:FindFirstChild("Dust"), 1740, 2020)
end

dumpRange("RS.StrokeCodec [FULL]", ReplicatedStorage:FindFirstChild("StrokeCodec"), 1, 200)
dumpRange("RS.VehicleRules [HEAD]", ReplicatedStorage:FindFirstChild("VehicleRules"), 1, 140)
dumpRange("RS.EmptyOutRules [FULL]", ReplicatedStorage:FindFirstChild("EmptyOutRules"), 1, 120)
dumpRange("RS.Economy [L1-L160]", ReplicatedStorage:FindFirstChild("Economy"), 1, 160)

-- Check Workspace buildings / machines / Intake attributes
add("\n=== Workspace Top & Machine/Intake Attrs ===")
for _, child in ipairs(Workspace:GetChildren()) do
    local okA, attrs = pcall(function() return child:GetAttributes() end)
    local attrStr = ""
    if okA and type(attrs) == "table" and next(attrs) ~= nil then
        local ks = {}
        for k, v in pairs(attrs) do table.insert(ks, tostring(k) .. "=" .. tostring(v)) end
        attrStr = " attrs={" .. table.concat(ks, ", ") .. "}"
    end
    local ln = string.lower(child.Name)
    if string.find(ln, "intake") or string.find(ln, "bay") or string.find(ln, "veh") or string.find(ln, "build") or string.find(ln, "belt") or string.find(ln, "port") or string.find(ln, "chamber") or string.find(ln, "silo") or attrStr ~= "" then
        add(string.format("  %s<%s>%s (kids=%d)", child.Name, child.ClassName, attrStr, #child:GetChildren()))
        for _, d in ipairs(child:GetDescendants()) do
            if d:IsA("Model") or d:IsA("BasePart") then
                local okD, dAttrs = pcall(function() return d:GetAttributes() end)
                if okD and type(dAttrs) == "table" and next(dAttrs) ~= nil then
                    local dk = {}
                    for k, v in pairs(dAttrs) do table.insert(dk, tostring(k) .. "=" .. tostring(v)) end
                    table.sort(dk)
                    if #dk > 0 and #dk <= 20 then
                        add(string.format("    %s<%s> {%s}", d:GetFullName(), d.ClassName, table.concat(dk, ", ")))
                    end
                end
            end
        end
    end
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_deep_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("DEEP PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_deep_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMDeepProbeBanner"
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
