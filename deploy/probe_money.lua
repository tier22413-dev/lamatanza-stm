--!nonstrict
-- probe_money.lua - Fast 0.2s probe for Money/Sell/Intake, AutoSweep/Brushes, Upgrades, and Vehicle Eject
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON MONEY & LOGIC PROBE ===" }
local function add(s) table.insert(out, tostring(s)) end

-- 1) List ALL Remotes in ReplicatedStorage (exact paths & classes)
add("\n=== ReplicatedStorage Remotes ===")
for _, inst in ipairs(ReplicatedStorage:GetDescendants()) do
    if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") then
        local ok, p = pcall(function() return inst:GetFullName() end)
        add(string.format("  [%s] %s", inst.ClassName, ok and p or inst.Name))
    end
end

-- 2) List ReplicatedStorage ModuleScripts related to Money/Sell/Deposit/Brush/Vehicle/Dust/Upgrade
add("\n=== ReplicatedStorage Modules ===")
local modNames = {}
for _, inst in ipairs(ReplicatedStorage:GetChildren()) do
    if inst:IsA("ModuleScript") then
        table.insert(modNames, inst.Name)
    end
end
add("Top Modules (" .. #modNames .. "): " .. table.concat(modNames, ", "))

local function dumpFullOrHead(label, inst, maxLines)
    if not inst or type(decompile) ~= "function" then return end
    local ok, src = pcall(decompile, inst)
    if not ok or type(src) ~= "string" then
        add("\n=== " .. label .. " (decompile failed) ===")
        return
    end
    add("\n=== " .. label .. " (" .. #src .. " chars) ===")
    local lines = string.split(src, "\n")
    for i = 1, math.min(#lines, maxLines or 110) do
        add(string.format("L%d: %s", i, lines[i]))
    end
end

local function dumpMatches(label, inst, patterns, maxLines)
    if not inst or type(decompile) ~= "function" then return end
    local ok, src = pcall(decompile, inst)
    if not ok or type(src) ~= "string" then
        add("\n=== " .. label .. " (decompile failed) ===")
        return
    end
    add("\n=== " .. label .. " (" .. #src .. " chars) ===")
    local lines = string.split(src, "\n")
    local printed, seen = 0, {}
    for idx, line in ipairs(lines) do
        if printed >= (maxLines or 70) then break end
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
    -- A) AutoSweep & Brushes (exact brush activation + auto-sweep triggers)
    dumpFullOrHead("ClientSystems.AutoSweep", cs:FindFirstChild("AutoSweep"), 90)
    dumpMatches("ClientSystems.Brushes", cs:FindFirstChild("Brushes"), {
        "FireServer", "InvokeServer", "stroke", "sweep", "activate", "down", "hold", "auto", "button", "tool", "equipped", "tank"
    }, 85)

    -- B) UpgradesView & ToolShopView & AutomationScreens & BayView (Money / Sell / Buy remotes)
    dumpMatches("ClientSystems.UpgradesView", cs:FindFirstChild("UpgradesView"), {
        "FireServer", "InvokeServer", "money", "buy", "node", "upgrade", "action", "remote"
    }, 70)
    dumpMatches("ClientSystems.AutomationScreens", cs:FindFirstChild("AutomationScreens"), {
        "FireServer", "InvokeServer", "empty", "take", "sell", "money", "remote", "action"
    }, 70)
    dumpMatches("ClientSystems.BayView", cs:FindFirstChild("BayView"), {
        "FireServer", "InvokeServer", "unload", "sell", "empty", "bay", "vehicle", "deposit"
    }, 60)

    -- C) Dust cell / Stroke / Deposit / Pay logic
    dumpMatches("ClientSystems.Dust [Stroke/Pay/Intake/Cell]", cs:FindFirstChild("Dust"), {
        "FireServer", "InvokeServer", "stroke", "intake", "sell", "deposit", "money", "paid", "collect", "autohold", "sweepgate", "aim", "dirty", "radius"
    }, 95)

    -- D) Vehicles eject / jump / sit / velocity / flip / TouchDrive
    dumpMatches("ClientSystems.Vehicles [Sit/Jump/Flip/Vel/Seat]", cs:FindFirstChild("Vehicles"), {
        "Jump", "Sit", "Seat", "Occupant", "stop(", "begin(", "Assembly", "LinearVelocity", "Pivot", "CFrame", "WalkSpeed", "MaxSpeed", "TurnRate", "Accel", "HalfTurn", "lean"
    }, 85)
    dumpFullOrHead("ClientSystems.TouchDrive", cs:FindFirstChild("TouchDrive"), 65)
end

-- E) ReplicatedStorage rules for StrokeCodec / Sell / Money / Intake / VehicleDeposit / Dust
for _, mod in ipairs(ReplicatedStorage:GetChildren()) do
    if mod:IsA("ModuleScript") then
        local ln = string.lower(mod.Name)
        if string.find(ln, "sell") or string.find(ln, "intake") or string.find(ln, "money") or string.find(ln, "deposit") or string.find(ln, "strokecodec") or string.find(ln, "economy") or string.find(ln, "payout") or string.find(ln, "dust") or string.find(ln, "sweep") then
            dumpMatches("RS." .. mod.Name, mod, {
                "function", "return", "encode", "encode", "rate", "money", "cash", "pay", "sell", "intake", "unload", "radius", "cap"
            }, 50)
        end
    end
end

-- F) LocalPlayer Attributes snapshot (full list so we see Money, Tank, Sweep, Vehicle flags)
add("\n=== LocalPlayer Attributes ===")
if lp then
    local okA, attrs = pcall(function() return lp:GetAttributes() end)
    if okA and type(attrs) == "table" then
        local ks = {}
        for k, v in pairs(attrs) do
            table.insert(ks, tostring(k) .. "=" .. tostring(v))
        end
        table.sort(ks)
        add(table.concat(ks, " | "))
    end
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_money_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("MONEY PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_money_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMMoneyProbeBanner"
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
