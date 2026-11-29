--!nonstrict
-- probe_final.lua - 0.2s probe for Vehicles L1000-1298 (eject reason), Aim/Brush sweep remote, Upgrades remote, and Intake sell
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON FINAL PROBE ===" }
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

local function dumpMatches(label, inst, patterns, maxLines)
    if not inst or type(decompile) ~= "function" then return end
    local ok, src = pcall(decompile, inst)
    if not ok or type(src) ~= "string" then return end
    add("\n=== " .. label .. " (" .. #src .. " chars) ===")
    local lines = string.split(src, "\n")
    local printed, seen = 0, {}
    for idx, line in ipairs(lines) do
        if printed >= (maxLines or 55) then break end
        local hit = false
        for _, p in ipairs(patterns) do
            if string.find(string.lower(line), string.lower(p), 1, true) then hit = true break end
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
    dumpRange("ClientSystems.Vehicles [L1000-END]", cs:FindFirstChild("Vehicles"), 1000, 1400)
    dumpRange("ClientSystems.Aim [FULL]", cs:FindFirstChild("Aim"), 1, 180)
    dumpMatches("ClientSystems.UpgradesView [Action/Click/Remote]", cs:FindFirstChild("UpgradesView"), {
        "FireServer", "InvokeServer", "UI_ScreenAction", "Activated", "buy", "node", "open", "close"
    }, 65)
    dumpMatches("ClientSystems.BayView [Unload/Action/Remote]", cs:FindFirstChild("BayView"), {
        "FireServer", "InvokeServer", "Unload", "Sell", "Take", "Action", "Sit", "Drive"
    }, 55)
    dumpRange("ClientSystems.NoReset", cs:FindFirstChild("NoReset"), 1, 100)
end

dumpRange("RS.ManualDepositRules [L115-END]", ReplicatedStorage:FindFirstChild("ManualDepositRules"), 115, 320)
dumpMatches("RS.Economy [money/sell/pay]", ReplicatedStorage:FindFirstChild("Economy"), {
    "pay", "sell", "money", "intake", "sand", "crusher", "sifter", "dock", "vehicle"
}, 60)

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_final_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("FINAL PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_final_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMFinalProbeBanner"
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
