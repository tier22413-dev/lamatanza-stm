--!nonstrict
-- probe_ufo.lua - 0.2s probe for UFO (UfoRules, UfoView), Vehicles [L1-L600], VehicleDepositRules & live Vehicle/Seat state
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON UFO & VEHICLE PROBE ===" }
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
    dumpRange("ClientSystems.Vehicles [L1-L600]", cs:FindFirstChild("Vehicles"), 1, 600)
    dumpRange("ClientSystems.UfoView [FULL]", cs:FindFirstChild("UfoView"), 1, 220)
    dumpRange("ClientSystems.TouchDrive [FULL]", cs:FindFirstChild("TouchDrive"), 1, 180)
end

dumpRange("RS.UfoRules [FULL]", ReplicatedStorage:FindFirstChild("UfoRules"), 1, 220)
dumpRange("RS.VehicleDepositRules [FULL]", ReplicatedStorage:FindFirstChild("VehicleDepositRules"), 1, 220)
dumpRange("RS.VehicleRules [L141-L400]", ReplicatedStorage:FindFirstChild("VehicleRules"), 141, 400)

-- Live Remotes related to Vehicles / UFO / Hover / Seat
add("\n=== Remotes (Vehicle / UFO / Hover / Bay / Stroke) ===")
for _, inst in ipairs(ReplicatedStorage:GetDescendants()) do
    if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") then
        local ln = string.lower(inst:GetFullName())
        if string.find(ln, "veh", 1, true) or string.find(ln, "ufo", 1, true) or string.find(ln, "hover", 1, true)
            or string.find(ln, "seat", 1, true) or string.find(ln, "eject", 1, true) or string.find(ln, "bay", 1, true)
            or string.find(ln, "stroke", 1, true) or string.find(ln, "unload", 1, true) then
            add(string.format("  [%s] %s", inst.ClassName, inst:GetFullName()))
        end
    end
end

-- Live Workspace.Vehicles inspection
add("\n=== Live Workspace.Vehicles ===")
local vf = Workspace:FindFirstChild("Vehicles")
if vf then
    local va = vf:GetAttributes()
    local vks = {}
    for k, v in pairs(va) do table.insert(vks, tostring(k) .. "=" .. tostring(v)) end
    table.sort(vks)
    add("Folder attrs: {" .. table.concat(vks, ", ") .. "}")
    for _, m in ipairs(vf:GetChildren()) do
        local ma = m:GetAttributes()
        local ks = {}
        for k, v in pairs(ma) do table.insert(ks, tostring(k) .. "=" .. tostring(v)) end
        table.sort(ks)
        local seat = m:FindFirstChild("DriverSeat") or m:FindFirstChildWhichIsA("VehicleSeat", true) or m:FindFirstChildWhichIsA("Seat", true)
        local seatInfo = seat and string.format("%s<%s> Disabled=%s Anch=%s Occ=%s", seat.Name, seat.ClassName, tostring(seat.Disabled), tostring(seat.Anchored), tostring(seat.Occupant ~= nil)) or "NO_SEAT"
        local prim = (m:IsA("Model") and m.PrimaryPart) and string.format("%s Anch=%s", m.PrimaryPart.Name, tostring(m.PrimaryPart.Anchored)) or "NO_PRIM"
        add(string.format("  %s<%s> Prim=%s Seat=[%s] attrs={%s}", m.Name, m.ClassName, prim, seatInfo, table.concat(ks, ", ")))
    end
else
    add("  (Workspace.Vehicles missing)")
end

-- Live Character / Seat / LocalPlayer vehicle attrs
add("\n=== Live Player & Seat State ===")
if lp then
    local ch = lp.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    add(string.format("Char=%s Hum=%s SeatPart=%s WalkSpeed=%s Jump=%s Sit=%s",
        tostring(ch ~= nil), tostring(hum ~= nil),
        tostring(hum and hum.SeatPart and hum.SeatPart:GetFullName() or "nil"),
        tostring(hum and hum.WalkSpeed), tostring(hum and hum.Jump), tostring(hum and hum.Sit)))
    local pa = lp:GetAttributes()
    local pks = {}
    for k, v in pairs(pa) do
        local lk = string.lower(k)
        if string.find(lk, "veh", 1, true) or string.find(lk, "ufo", 1, true) or string.find(lk, "hover", 1, true)
            or string.find(lk, "seat", 1, true) or string.find(lk, "speed", 1, true) or string.find(lk, "driv", 1, true)
            or string.find(lk, "bay", 1, true) or string.find(lk, "sweep", 1, true) then
            table.insert(pks, tostring(k) .. "=" .. tostring(v))
        end
    end
    table.sort(pks)
    add("Player vehicle/ufo attrs: {" .. table.concat(pks, ", ") .. "}")
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_ufo_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("UFO PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_ufo_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMUfoProbeBanner"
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
