--!nonstrict
-- probe_fix.lua - 0.2s targeted probe for Vehicle Eject, Deposit/Sell, and Real Dirty Dust
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON FIX PROBE ===" }
local function add(s) table.insert(out, tostring(s)) end

local ps = lp and lp:FindFirstChild("PlayerScripts")
local cs = ps and ps:FindFirstChild("ClientSystems")

-- 1) List all ClientSystems modules
if cs then
    local names = {}
    for _, ch in ipairs(cs:GetChildren()) do
        table.insert(names, ch.Name .. "<" .. ch.ClassName .. ">")
    end
    add("ClientSystems (" .. #names .. "): " .. table.concat(names, ", "))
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
        if printed >= (maxLines or 60) then break end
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

if cs then
    -- A) Why Vehicle ejects/dismounts driver
    dumpMatches("Vehicles [Eject/Seat/Unload]", cs:FindFirstChild("Vehicles"), {
        "Sit", "Jump", "Exit", "Leave", "Eject", "Dismount", "SeatPart", "Occupant",
        "VehicleFull", "Unload", "HalfTurn", "Tilt", "Flip", "MaxSpeed", "spec.speed", "NavPos"
    }, 85)

    -- B) How Deposit / Sell works (check DepositArm + any Intake/Sell/Tank module)
    for _, ch in ipairs(cs:GetChildren()) do
        local ln = string.lower(ch.Name)
        if string.find(ln, "deposit") or string.find(ln, "intake") or string.find(ln, "sell") or string.find(ln, "tank") or string.find(ln, "canister") or string.find(ln, "base") then
            dumpMatches("ClientSystems." .. ch.Name, ch, {
                "FireServer", "InvokeServer", "Intake", "Deposit", "Sell", "Tank", "Canister", "Money", "Unload", "Pad", "Zone", "Empty", "Hold"
            }, 65)
        end
    end

    -- C) How Dust tracks dirty vs clean cells (exports / grid / mesh)
    dumpMatches("ClientSystems.Dust [Grid/Clean/Dirty]", cs:FindFirstChild("Dust"), {
        "function", "DustClient", "DustFloor", "return", "cell", "Cell", "grid", "Grid",
        "height", "Height", "dirty", "Dirty", "clean", "Clean", "Transparency", "Destroy", "Parent"
    }, 80)
end

-- D) Sample 6 DustClient parts near player (dist, Size, Color, Transparency, Name)
local dc = Workspace:FindFirstChild("DustClient")
local hrp = lp and lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
if dc then
    local kids = dc:GetChildren()
    add("\n=== DustClient sample (" .. #kids .. " total) ===")
    local step = math.max(1, math.floor(#kids / 8))
    for i = 1, #kids, step do
        local p = kids[i]
        if p and p:IsA("BasePart") then
            local d = hrp and (p.Position - hrp.Position).Magnitude or -1
            add(string.format("  [%d] %s<%s> d=%.1f Pos=(%.1f,%.1f,%.1f) Sz=(%.2f,%.2f,%.2f) Tr=%.2f Col=(%.2f,%.2f,%.2f)",
                i, p.Name, p.ClassName, d, p.Position.X, p.Position.Y, p.Position.Z,
                p.Size.X, p.Size.Y, p.Size.Z, p.Transparency, p.Color.R, p.Color.G, p.Color.B))
        end
    end
end

-- E) List IntakePad / IntakeZone parts and their ProximityPrompts / TouchTransmitters / Attributes
add("\n=== Intake / Sell Parts ===")
for _, inst in ipairs(Workspace:GetDescendants()) do
    if inst:IsA("BasePart") then
        local ln = string.lower(inst.Name)
        if ln == "intakepad" or ln == "intakezone" or ln == "unloadzone" then
            local pr = inst:FindFirstChildOfClass("ProximityPrompt")
            local tt = inst:FindFirstChildOfClass("TouchTransmitter")
            local pName = inst.Parent and inst.Parent.Name or ""
            add(string.format("  %s.%s Pos=(%.1f,%.1f,%.1f) Sz=(%.1f,%.1f,%.1f) Prompt=%s Touch=%s",
                pName, inst.Name, inst.Position.X, inst.Position.Y, inst.Position.Z,
                inst.Size.X, inst.Size.Y, inst.Size.Z, tostring(pr ~= nil), tostring(tt ~= nil)))
        end
    end
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_fix_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("FIX PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_fix_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMFixProbeBanner"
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
