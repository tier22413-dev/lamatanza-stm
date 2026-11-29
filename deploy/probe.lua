--!nonstrict
-- probe.lua - Instant Zero-Yield Sweep The Moon Inspector (NO InvokeServer hangs!)
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = {}
local function add(s)
    table.insert(out, tostring(s))
end

local function showBanner(msg)
    pcall(function()
        local sg = Instance.new("ScreenGui")
        sg.Name = "LMProbeBanner"
        sg.DisplayOrder = 999999
        sg.ResetOnSpawn = false
        local okH, h = pcall(function() return gethui and gethui() end)
        if okH and h then
            sg.Parent = h
        else
            sg.Parent = lp:FindFirstChildOfClass("PlayerGui")
        end
        local f = Instance.new("Frame")
        f.Size = UDim2.fromOffset(480, 34)
        f.Position = UDim2.new(0.5, -240, 0, 18)
        f.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
        f.BorderSizePixel = 1
        f.BorderColor3 = Color3.fromRGB(123, 194, 21)
        f.Parent = sg
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -16, 1, 0)
        lbl.Position = UDim2.fromOffset(8, 0)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.Code
        lbl.TextSize = 13
        lbl.TextColor3 = Color3.fromRGB(123, 194, 21)
        lbl.Text = msg
        lbl.Parent = f
        task.delay(6, function() pcall(function() sg:Destroy() end) end)
    end)
end

local function attrsStr(inst)
    local ok, attrs = pcall(function() return inst:GetAttributes() end)
    if not ok or type(attrs) ~= "table" then return "{}" end
    local parts = {}
    for k, v in pairs(attrs) do
        table.insert(parts, tostring(k) .. "=" .. tostring(v))
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

add("=== SWEEP THE MOON FAST PROBE (ZERO-YIELD) ===")
add("PlaceId=" .. tostring(game.PlaceId))

-- 1) Vehicles physics & seat structure
local veh = Workspace:FindFirstChild("Vehicles")
if veh then
    local ch = veh:GetChildren()
    add("\n-- Workspace.Vehicles (" .. tostring(#ch) .. ") --")
    for i = 1, math.min(#ch, 5) do
        local vm = ch[i]
        local items = {}
        for _, d in ipairs(vm:GetDescendants()) do
            if d:IsA("Seat") or d:IsA("VehicleSeat") or d:IsA("LinearVelocity") or d:IsA("BodyVelocity")
                or d:IsA("HingeConstraint") or d:IsA("VectorForce") or d:IsA("AlignOrientation") or d:IsA("AlignPosition") then
                table.insert(items, d.Name .. "<" .. d.ClassName .. ">" .. attrsStr(d))
            end
        end
        add("  " .. vm.Name .. " <" .. vm.ClassName .. "> attrs=" .. attrsStr(vm) .. " drives=[" .. table.concat(items, "; ") .. "]")
    end
end

-- 2) Current seated vehicle (if sitting right now)
local char = lp and lp.Character
local hum = char and char:FindFirstChildOfClass("Humanoid")
if hum and hum.SeatPart then
    local sp = hum.SeatPart
    add("\n-- CURRENT SEAT: " .. sp:GetFullName() .. " <" .. sp.ClassName .. "> attrs=" .. attrsStr(sp))
end

-- 3) DustClient sample
local dc = Workspace:FindFirstChild("DustClient")
if dc then
    local ch = dc:GetChildren()
    add("\n-- Workspace.DustClient (" .. tostring(#ch) .. ") --")
    for i = 1, math.min(#ch, 5) do
        local c = ch[i]
        local info = c:IsA("BasePart") and string.format(" Size=(%.1f,%.1f,%.1f) Pos=(%.1f,%.1f,%.1f) Trans=%.2f",
            c.Size.X, c.Size.Y, c.Size.Z, c.Position.X, c.Position.Y, c.Position.Z, c.Transparency) or ""
        add("  " .. c.Name .. " <" .. c.ClassName .. ">" .. info .. " attrs=" .. attrsStr(c) .. " kids=" .. tostring(#c:GetChildren()))
    end
end

-- 4) LocalPlayer attributes
if lp then
    add("\n-- LocalPlayer Attrs -- " .. attrsStr(lp))
end

-- 5) Fast bytecode pre-filtered decompile of ONLY scripts touching DustRemotes / Vehicles / EmptyOut / UI_ScreenAction
local keywords = { "DustRemotes", "VehicleStroke", "EmptyOut_Set", "UI_ScreenAction", "TakeDust_Take", "Vehicles" }
if type(decompile) == "function" then
    local scripts = {}
    if type(getscripts) == "function" then
        local okS, res = pcall(getscripts)
        if okS and type(res) == "table" then scripts = res end
    end
    add("\n-- DECOMPILE (scripts scanned=" .. tostring(#scripts) .. ") --")
    local matched = 0
    for _, s in ipairs(scripts) do
        if matched >= 8 then break end
        if typeof(s) == "Instance" and (s:IsA("LocalScript") or s:IsA("ModuleScript")) then
            local full = ""
            pcall(function() full = s:GetFullName() end)
            local lf = string.lower(full)
            if not string.find(lf, "playermodule") and not string.find(lf, "chat") and not string.find(lf, "rbx") then
                local hitKw = nil
                if type(getscriptbytecode) == "function" then
                    local okB, bc = pcall(getscriptbytecode, s)
                    if okB and type(bc) == "string" then
                        for _, kw in ipairs(keywords) do
                            if string.find(bc, kw, 1, true) then
                                hitKw = kw
                                break
                            end
                        end
                    end
                end
                if hitKw then
                    local okD, src = pcall(decompile, s)
                    if okD and type(src) == "string" and #src > 0 then
                        matched = matched + 1
                        add("\n=== [" .. hitKw .. "] " .. full .. " ===")
                        local slines = string.split(src, "\n")
                        local printed = 0
                        for idx, ln in ipairs(slines) do
                            if printed >= 45 then break end
                            if string.find(ln, "FireServer", 1, true) or string.find(ln, "InvokeServer", 1, true)
                                or string.find(ln, "DustRemotes", 1, true) or string.find(ln, "EmptyOut", 1, true)
                                or string.find(ln, "UI_Screen", 1, true) or string.find(ln, "MaxSpeed", 1, true)
                                or string.find(ln, "Throttle", 1, true) or string.find(ln, "LinearVelocity", 1, true)
                                or string.find(ln, "Vehicle", 1, true) or string.find(ln, "Stroke", 1, true) then
                                for k = math.max(1, idx - 1), math.min(#slines, idx + 2) do
                                    add(string.format("L%d: %s", k, slines[k]))
                                    printed = printed + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    add("Matched=" .. tostring(matched))
else
    add("decompile() unavailable")
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then
    pcall(writefile, "lamatanza_stm_probe.txt", report)
end
local okClip = false
if type(setclipboard) == "function" then
    okClip = pcall(setclipboard, report)
end
local msg = string.format("LA MATANZA PROBE OK (%d bytes) | %s", #report, okClip and "COPIADO -> Ctrl+V!" or "Ver lamatanza_stm_probe.txt")
print(msg)
showBanner(msg)
