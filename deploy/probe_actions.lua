--!nonstrict
-- probe_actions.lua - 0.1s lookup for UI_OpenScreen / UI_ScreenAction signatures and StatSheet levels
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer

local out = { "=== SWEEP THE MOON SCREEN ACTION PROBE ===" }
local function add(s) table.insert(out, tostring(s)) end

local function dumpMatches(label, inst, patterns, maxLines)
    if not inst or type(decompile) ~= "function" then return end
    local ok, src = pcall(decompile, inst)
    if not ok or type(src) ~= "string" then return end
    add("\n=== " .. label .. " ===")
    local lines = string.split(src, "\n")
    local printed, seen = 0, {}
    for idx, line in ipairs(lines) do
        if printed >= (maxLines or 50) then break end
        local hit = false
        for _, p in ipairs(patterns) do
            if string.find(string.lower(line), string.lower(p), 1, true) then hit = true break end
        end
        if hit then
            for k = math.max(1, idx - 2), math.min(#lines, idx + 3) do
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
    dumpMatches("PlaceholderUI [UI_OpenScreen / UI_ScreenAction / screenAction]", cs:FindFirstChild("PlaceholderUI"), {
        "ui_openscreen", "ui_screenaction", "screenaction", "openscreen", "closescreen"
    }, 60)
    dumpMatches("UpgradesView [screenAction / buy / u33 / u34]", cs:FindFirstChild("UpgradesView"), {
        "screenaction", "local function u34", "u34 =", "u33 =", "buy("
    }, 55)
    dumpMatches("ToolShopView [openScreen / screen]", cs:FindFirstChild("ToolShopView"), {
        "screen_id", "screenid", "open", "toolrack", "brush"
    }, 35)
    dumpMatches("BayView [openScreen / pay / recall]", cs:FindFirstChild("BayView"), {
        "screen_id", "screenid", "screenaction", "bay_"
    }, 35)
end

-- Dump current player's StatSheets tree
add("\n=== Player StatSheet Tree ===")
local ss = ReplicatedStorage:FindFirstChild("StatSheets")
local mySheet = ss and (ss:FindFirstChild(tostring(lp.UserId)) or ss:GetChildren()[1])
if mySheet then
    local function dumpAttrs(obj, indent)
        local okA, attrs = pcall(function() return obj:GetAttributes() end)
        local ks = {}
        if okA and type(attrs) == "table" then
            for k, v in pairs(attrs) do table.insert(ks, tostring(k) .. "=" .. tostring(v)) end
            table.sort(ks)
        end
        add(indent .. obj.Name .. "<" .. obj.ClassName .. "> {" .. table.concat(ks, ", ") .. "}")
        for _, ch in ipairs(obj:GetChildren()) do
            dumpAttrs(ch, indent .. "  ")
        end
    end
    dumpAttrs(mySheet, "  ")
end

local report = table.concat(out, "\n")
if type(writefile) == "function" then pcall(writefile, "lamatanza_actions_probe.txt", report) end
local okC = type(setclipboard) == "function" and pcall(setclipboard, report) or false
local msg = string.format("ACTIONS PROBE OK (%d bytes) | %s", #report, okC and "COPIADO -> Ctrl+V!" or "Ver lamatanza_actions_probe.txt")
print(msg)

pcall(function()
    local sg = Instance.new("ScreenGui")
    sg.Name = "LMActionsProbeBanner"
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
