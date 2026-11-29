--!nonstrict
-- probe_shop.lua - 0.1s lookup of exact Shop/Upgrade/Bay ProximityPrompts & UI_ScreenAction FireServer args
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON SHOP & PROMPT PROBE ===" }
local function add(s) table.insert(out, tostring(s)) end

-- 1) List ALL ProximityPrompts & ClickDetectors in Workspace
add("\n=== Workspace ProximityPrompts & ClickDetectors ===")
for _, inst in ipairs(Workspace:GetDescendants()) do
    if inst:IsA("ProximityPrompt") or inst:IsA("ClickDetector") then
        local par = inst.Parent
        local pos = (par and par:IsA("BasePart")) and par.Position
            or (par and par:IsA("Attachment") and par.WorldPosition)
            or (par and par:IsA("Model") and par.PrimaryPart and par.PrimaryPart.Position)
            or Vector3.new(0, 0, 0)
        local full = inst:GetFullName()
        if inst:IsA("ProximityPrompt") then
            add(string.format("  [Prompt] %s Pos=(%.1f,%.1f,%.1f) Dist=%.1f Hold=%.2f En=%s Action='%s' Obj='%s'",
                full, pos.X, pos.Y, pos.Z, inst.MaxActivationDistance or 0, inst.HoldDuration or 0,
                tostring(inst.Enabled), tostring(inst.ActionText), tostring(inst.ObjectText)))
        else
            add(string.format("  [Click]  %s Pos=(%.1f,%.1f,%.1f) Dist=%.1f",
                full, pos.X, pos.Y, pos.Z, inst.MaxActivationDistance or 0))
        end
    end
end

-- 2) Exact UI_ScreenAction / UI_OpenScreen lines in PlaceholderUI (L2070-2200)
local ps = lp and lp:FindFirstChild("PlayerScripts")
local cs = ps and ps:FindFirstChild("ClientSystems")
local pui = cs and cs:FindFirstChild("PlaceholderUI")
if pui and type(decompile) == "function" then
    local ok, src = pcall(decompile, pui)
    if ok and type(src) == "string" then
        local lines = string.split(src, "\n")
        add(string.format("\n=== PlaceholderUI (L2075-L2165 / %d) ===", #lines))
        for i = 2075, math.min(#lines, 2165) do
            add(string.format("L%d: %s", i, lines[i]))
        end
        add("\n=== PlaceholderUI OpenScreen / FireServer lines ===")
        for idx, line in ipairs(lines) do
            if string.find(line, "FireServer", 1, true) or string.find(line, "UI_Open", 1, true) or string.find(line, "actionRemote", 1, true) then
                add(string.format("L%d: %s", idx, line))
            end
        end
    end
end

-- 3) PlayerGui ScreenGuis
add("\n=== PlayerGui ScreenGuis ===")
local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
if pg then
    for _, ch in ipairs(pg:GetChildren()) do
        if ch:IsA("ScreenGui") then
            add(string.format("  %s (Enabled=%s, kids=%d)", ch.Name, tostring(ch.Enabled), #ch:GetChildren()))
        end
    end
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_shop_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("SHOP PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_shop_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMShopProbeBanner"
    sg.DisplayOrder = 999999
    sg.Parent = (type(gethui) == "function" and gethui()) or pg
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
