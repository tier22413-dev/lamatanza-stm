--!nonstrict
-- tests/mock_roblox.luau - Complete Roblox + Potassium + Sweep The Moon simulator

local Mock = {}

local function makeVec2()
    local V2 = {}
    V2.__index = V2
    function V2.new(x, y)
        return setmetatable({ X = x or 0, Y = y or 0 }, V2)
    end
    function V2.__sub(a, b) return V2.new(a.X - b.X, a.Y - b.Y) end
    function V2.__add(a, b) return V2.new(a.X + b.X, a.Y + b.Y) end
    return V2
end

local function makeVec3()
    local V3 = {}
    V3.__index = V3
    function V3.new(x, y, z)
        local dx, dy, dz = x or 0, y or 0, z or 0
        return setmetatable({
            X = dx, Y = dy, Z = dz,
            Magnitude = math.sqrt(dx * dx + dy * dy + dz * dz),
        }, V3)
    end
    V3.zero = V3.new(0, 0, 0)
    function V3.__add(a, b) return V3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
    function V3.__sub(a, b) return V3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
    function V3.__mul(a, s)
        if type(a) == "number" then return V3.new(b_or(s.X * a)) end
        return V3.new(a.X * s, a.Y * s, a.Z * s)
    end
    function V3.__index(self, k)
        if k == "Unit" then
            local m = self.Magnitude
            if m <= 1e-6 then return V3.zero end
            return V3.new(self.X / m, self.Y / m, self.Z / m)
        end
        return V3[k]
    end
    return V3
end

local Vector2Class = makeVec2()
local Vector3Class = makeVec3()

local CFrameClass = {}
CFrameClass.__index = CFrameClass
function CFrameClass.new(x, y, z)
    if type(x) == "table" then
        local cf = setmetatable({ Position = x }, CFrameClass)
        cf.LookVector = Vector3Class.new(0, 0, -1)
        cf.RightVector = Vector3Class.new(1, 0, 0)
        return cf
    end
    local pos = Vector3Class.new(x or 0, y or 0, z or 0)
    local cf = setmetatable({ Position = pos }, CFrameClass)
    cf.LookVector = Vector3Class.new(0, 0, -1)
    cf.RightVector = Vector3Class.new(1, 0, 0)
    return cf
end
function CFrameClass.lookAt(fromPos, toPos)
    local cf = CFrameClass.new(fromPos)
    local d = toPos - fromPos
    cf.LookVector = d.Magnitude > 1e-5 and d.Unit or Vector3Class.new(0, 0, -1)
    return cf
end
function CFrameClass.__mul(a, b)
    if type(b) == "table" and b.Position then
        return CFrameClass.new(a.Position + b.Position)
    end
    return a
end
function CFrameClass.__add(a, v)
    return CFrameClass.new(a.Position + v)
end

local Color3Class = {}
Color3Class.__index = Color3Class
function Color3Class.new(r, g, b) return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3Class) end
function Color3Class.fromRGB(r, g, b) return Color3Class.new((r or 0) / 255, (g or 0) / 255, (b or 0) / 255) end

local UDimClass = {}
function UDimClass.new(s, o) return { Scale = s or 0, Offset = o or 0 } end

local UDim2Class = {}
function UDim2Class.new(xs, xo, ys, yo) return { X = { Scale = xs or 0, Offset = xo or 0 }, Y = { Scale = ys or 0, Offset = yo or 0 } } end
function UDim2Class.fromOffset(x, y) return UDim2Class.new(0, x, 0, y) end

local Signal = {}
Signal.__index = Signal
function Signal.new()
    return setmetatable({ _conns = {} }, Signal)
end
function Signal:Connect(fn)
    local c = { Function = fn, Connected = true }
    function c:Disconnect()
        self.Connected = false
    end
    table.insert(self._conns, c)
    return c
end
function Signal:Fire(...)
    for _, c in ipairs(self._conns) do
        if c.Connected and c.Function then
            c.Function(...)
        end
    end
end

local classInherit = {
    Part = { BasePart = true },
    WedgePart = { BasePart = true },
    VehicleSeat = { BasePart = true, Seat = true },
    Seat = { BasePart = true },
    Frame = { GuiObject = true },
    TextLabel = { GuiObject = true },
    TextButton = { GuiObject = true },
    ImageLabel = { GuiObject = true },
    ScrollingFrame = { GuiObject = true },
    RemoteEvent = { BaseRemoteEvent = true },
    UnreliableRemoteEvent = { BaseRemoteEvent = true },
    IntValue = { ValueBase = true },
    NumberValue = { ValueBase = true },
    BoolValue = { ValueBase = true },
    StringValue = { ValueBase = true },
}

local Inst = {}
local function makeInstance(className, name, parent)
    local obj = {
        ClassName = className,
        Name = name or className,
        _children = {},
        _attrs = {},
        _props = {},
        _propSignals = {},
        _parent = nil,
        Transparency = 0,
        Visible = true,
        Enabled = true,
        Text = "",
        CanCollide = true,
        Size = Vector3Class.new(4, 1, 4),
        CFrame = CFrameClass.new(0, 0, 0),
        AbsolutePosition = Vector2Class.new(0, 0),
        AbsoluteSize = Vector2Class.new(100, 10),
        AssemblyLinearVelocity = Vector3Class.zero,
        AssemblyAngularVelocity = Vector3Class.zero,
        MouseButton1Click = Signal.new(),
        MouseEnter = Signal.new(),
        MouseLeave = Signal.new(),
        InputBegan = Signal.new(),
        Activated = Signal.new(),
        Triggered = Signal.new(),
        Touched = Signal.new(),
    }

    local mt = {
        __index = function(t, k)
            if k == "Parent" then return rawget(t, "_parent") end
            if k == "WalkSpeed" then return rawget(t, "_props").WalkSpeed end
            if k == "Position" then
                local cf = rawget(t, "CFrame")
                return cf and cf.Position or Vector3Class.zero
            end
            return Inst[k]
        end,
        __newindex = function(t, k, v)
            if k == "Parent" then
                if type(v) == "table" and rawget(v, "__clonedTarget") then
                    v = rawget(v, "__clonedTarget")
                end
                if v and rawget(v, "_denyParent") then
                    error("Lacking capability to set Parent")
                end
                local old = rawget(t, "_parent")
                if old and old._children then
                    for i, ch in ipairs(old._children) do
                        if ch == t then table.remove(old._children, i) break end
                    end
                end
                rawset(t, "_parent", v)
                if v and v._children then
                    table.insert(v._children, t)
                end
            elseif k == "Position" and rawget(t, "ClassName") == "Part" then
                rawset(t, "CFrame", CFrameClass.new(v))
            elseif k == "WalkSpeed" then
                rawget(t, "_props").WalkSpeed = v
                local sigs = rawget(t, "_propSignals")
                if sigs and sigs.WalkSpeed then
                    sigs.WalkSpeed:Fire()
                end
            else
                rawset(t, k, v)
            end
        end,
    }
    setmetatable(obj, mt)
    if parent then obj.Parent = parent end
    return obj
end

function Inst:GetPropertyChangedSignal(prop)
    if not self._propSignals[prop] then
        self._propSignals[prop] = Signal.new()
    end
    return self._propSignals[prop]
end

function Inst:IsA(cn)
    if self.ClassName == cn then return true end
    local m = classInherit[self.ClassName]
    return m ~= nil and m[cn] == true
end

function Inst:GetChildren()
    local copy = {}
    for i, v in ipairs(self._children) do copy[i] = v end
    return copy
end

function Inst:GetDescendants()
    local out = {}
    local function walk(node)
        for _, ch in ipairs(node._children) do
            table.insert(out, ch)
            walk(ch)
        end
    end
    walk(self)
    return out
end

function Inst:FindFirstChild(name, recursive)
    for _, ch in ipairs(self._children) do
        if ch.Name == name then return ch end
        if recursive then
            local found = ch:FindFirstChild(name, true)
            if found then return found end
        end
    end
    return nil
end

function Inst:FindFirstChildOfClass(cn)
    for _, ch in ipairs(self._children) do
        if ch.ClassName == cn then return ch end
    end
    return nil
end

function Inst:FindFirstChildWhichIsA(cn, recursive)
    for _, ch in ipairs(self._children) do
        if ch:IsA(cn) then return ch end
        if recursive then
            local found = ch:FindFirstChildWhichIsA(cn, true)
            if found then return found end
        end
    end
    return nil
end

function Inst:IsDescendantOf(anc)
    local cur = self.Parent
    while cur do
        if cur == anc then return true end
        cur = cur.Parent
    end
    return false
end

function Inst:SetAttribute(k, v) self._attrs[k] = v end
function Inst:GetAttribute(k) return self._attrs[k] end
function Inst:GetAttributes()
    local c = {}
    for k, v in pairs(self._attrs) do c[k] = v end
    return c
end

function Inst:GetFullName()
    local parts = { self.Name }
    local cur = self.Parent
    while cur do
        table.insert(parts, 1, cur.Name)
        cur = cur.Parent
    end
    return table.concat(parts, ".")
end

function Inst:Destroy()
    self.Parent = nil
    for _, ch in ipairs(self:GetChildren()) do
        ch:Destroy()
    end
end

function Inst:PivotTo(cf)
    if self.PrimaryPart then self.PrimaryPart.CFrame = cf end
end

function Inst:EquipTool(tool)
    if self.Parent and tool then
        local plr = self._backpackTarget
        if plr then
            local bp = plr:FindFirstChildOfClass("Backpack")
            for _, ch in ipairs(self.Parent:GetChildren()) do
                if ch:IsA("Tool") and ch ~= tool then
                    ch.Parent = bp
                end
            end
        end
        tool.Parent = self.Parent
    end
end

function Inst:Activate() end
function Inst:SetStateEnabled() end
function Inst:Sit(hum)
    if hum then
        hum.SeatPart = self
        self.Occupant = hum
    end
end

function Inst:FireServer(...)
    if self._onServer then self._onServer(...) end
end

function Inst:InvokeServer(...)
    if self._onInvoke then return self._onInvoke(...) end
    return nil
end

function Mock.install(opts)
    opts = opts or {}
    local profile = opts.profile or "potassium"
    local vfs = {}
    local folders = {}
    local envStore = {}
    local paintDraws = 0
    local drawingObjs = 0

    local CoreGui = makeInstance("Folder", "CoreGui")
    local Workspace = makeInstance("Folder", "Workspace")
    local ReplicatedStorage = makeInstance("Folder", "ReplicatedStorage")
    local Players = makeInstance("Folder", "Players")
    local RunService = makeInstance("Folder", "RunService")
    RunService.Heartbeat = Signal.new()
    RunService.RenderStepped = Signal.new()

    local UIS = makeInstance("Folder", "UserInputService")
    UIS.InputBegan = Signal.new()
    UIS.InputChanged = Signal.new()
    UIS.InputEnded = Signal.new()
    function UIS:IsKeyDown() return false end
    function UIS:IsMouseButtonPressed() return false end
    function UIS:GetMouseLocation() return Vector2Class.new(400, 300) end

    local TweenService = makeInstance("Folder", "TweenService")
    function TweenService:Create(obj, _info, props)
        return {
            Play = function()
                for k, v in pairs(props) do obj[k] = v end
            end,
            Cancel = function() end,
        }
    end

    local VirtualUser = makeInstance("Folder", "VirtualUser")
    VirtualUser._captures = 0
    function VirtualUser:CaptureController() self._captures = self._captures + 1 end
    function VirtualUser:ClickButton2() self._clicks = (self._clicks or 0) + 1 end

    -- Camera for DrawingImmediate / responsive viewport test
    local cam = makeInstance("Folder", "CurrentCamera", Workspace)
    cam.ViewportSize = Vector2Class.new(opts.viewW or 1920, opts.viewH or 1080)
    function cam:WorldToViewportPoint(pos)
        return Vector3Class.new(400 + pos.X, 300 + pos.Z, 15), true
    end
    Workspace.CurrentCamera = cam

    -- LocalPlayer + Stats
    local lp = makeInstance("Folder", "Player", Players)
    lp.Idled = Signal.new()
    local backpack = makeInstance("Backpack", "Backpack", lp)
    local playerGui = makeInstance("PlayerGui", "PlayerGui", lp)
    Players.LocalPlayer = lp
    function Players:GetPlayers()
        return { lp }
    end
    function Players:GetPlayerFromCharacter(m)
        return m == lp.Character and lp or nil
    end

    local leaderstats = makeInstance("Folder", "leaderstats", lp)
    local cashVal = makeInstance("IntValue", "Cash", leaderstats); cashVal.Value = 200
    local shardVal = makeInstance("IntValue", "Shards", leaderstats); shardVal.Value = 150
    local canCur = makeInstance("IntValue", "Canister", lp); canCur.Value = 0
    local canMax = makeInstance("IntValue", "MaxCanister", lp); canMax.Value = 40

    local char = makeInstance("Model", "Character", Workspace)
    local hrp = makeInstance("Part", "HumanoidRootPart", char)
    hrp.CFrame = CFrameClass.new(0, 3, 0)
    local hum = makeInstance("Humanoid", "Humanoid", char)
    hum.WalkSpeed = 16
    hum.JumpPower = 50
    hum._backpackTarget = lp
    lp.Character = char

    -- Brushes (Starter Toothbrush in hand, better TBarBrush in Backpack)
    local starter = makeInstance("Tool", "Toothbrush", char)
    local stHandle = makeInstance("Part", "Handle", starter)
    local tbar = makeInstance("Tool", "TBarBrush", backpack)
    local tbHandle = makeInstance("Part", "Handle", tbar)
    local _unused = stHandle; local _unused2 = tbHandle

    -- Terrain / Baseplate (must NOT be misclassified as dust!)
    local baseplate = makeInstance("Part", "Baseplate", Workspace)
    baseplate.Size = Vector3Class.new(400, 2, 400)
    baseplate.CFrame = CFrameClass.new(0, -1, 0)

    -- Quadrants of Dirty Tiles
    local tilesFolder = makeInstance("Folder", "Tiles", Workspace)
    local quadA = makeInstance("Folder", "QuadrantA", tilesFolder)
    local quadB = makeInstance("Folder", "QuadrantB", tilesFolder)

    local function makeDustTile(parent, name, x, z, golden)
        local p = makeInstance("Part", name, parent)
        p.CFrame = CFrameClass.new(x, 0, z)
        p:SetAttribute("Dirty", true)
        p:SetAttribute("Dust", 10)
        if golden then p:SetAttribute("Golden", true) end
        makeInstance("TouchTransmitter", "TouchInterest", p)
        return p
    end

    for i = 1, 4 do
        makeDustTile(quadA, "TileA_" .. i, i * 6, 10, i == 2)
    end
    for i = 1, 3 do
        makeDustTile(quadB, "TileB_" .. i, 120 + i * 6, 80, false)
    end

    -- Base Deposit Ring
    local baseModel = makeInstance("Model", "Base", Workspace)
    local depositPad = makeInstance("Part", "DepositRing", baseModel)
    depositPad.CFrame = CFrameClass.new(-20, 0, -20)
    makeInstance("TouchTransmitter", "TouchInterest", depositPad)

    -- Robot Dock
    local dockModel = makeInstance("Model", "RobotDock_1", Workspace)
    local dockPad = makeInstance("Part", "CollectPad", dockModel)
    dockPad.CFrame = CFrameClass.new(-35, 0, 15)
    local dockPrompt = makeInstance("ProximityPrompt", "Prompt", dockPad)
    dockPrompt._triggeredCount = 0

    -- Upgrade Kiosk & Shop ScreenGui
    local shopPad = makeInstance("Part", "UpgradeKiosk", Workspace)
    shopPad.CFrame = CFrameClass.new(-10, 0, -35)
    makeInstance("ProximityPrompt", "Prompt", shopPad)

    local shopGui = makeInstance("ScreenGui", "UpgradeShop", playerGui)
    local upgList = makeInstance("Frame", "Container", shopGui)

    local function makeUpgradeRow(rowName, costText)
        local row = makeInstance("Frame", rowName, upgList)
        local lbl = makeInstance("TextLabel", "Price", row); lbl.Text = costText
        local btn = makeInstance("TextButton", "Buy_" .. rowName, row); btn.Text = "Buy " .. rowName
        btn._bought = 0
        btn.MouseButton1Click:Connect(function()
            if costText == "Free" then
                btn._bought = btn._bought + 1
            else
                local c = tonumber(costText:match("%d+")) or 0
                if cashVal.Value >= c then
                    cashVal.Value = cashVal.Value - c
                    btn._bought = btn._bought + 1
                end
            end
        end)
        return btn
    end
    local btnFree   = makeUpgradeRow("TileBonus", "Free")
    local btnPayout = makeUpgradeRow("Payout", "$50")
    local btnCan    = makeUpgradeRow("Canister", "$150")
    local btnSpeed  = makeUpgradeRow("WalkSpeed", "$500")

    -- Remotes
    local remFolder = makeInstance("Folder", "Remotes", ReplicatedStorage)
    local remUpgrade = makeInstance("RemoteEvent", "PurchaseUpgrade", remFolder)
    remUpgrade._calls = 0
    remUpgrade._onServer = function() remUpgrade._calls = remUpgrade._calls + 1 end
    local remRoll = makeInstance("RemoteEvent", "RollClass", remFolder)
    remRoll._calls = 0
    remRoll._onServer = function() remRoll._calls = remRoll._calls + 1 end

    -- Game & Potassium globals placed in a writable sandbox env (Luau _G is frozen)
    local hui = makeInstance("Folder", "HiddenUI", CoreGui)
    if profile ~= "potassium" then
        CoreGui._denyParent = true
    end
    local paintSig = Signal.new()
    local env = {}
    setmetatable(env, { __index = _G })

    env.Vector2 = Vector2Class
    env.Vector3 = Vector3Class
    env.CFrame  = CFrameClass
    env.Color3  = Color3Class
    env.UDim    = UDimClass
    env.UDim2   = UDim2Class
    env.ColorSequenceKeypoint = { new = function(t, c) return { Time = t, Value = c } end }
    env.ColorSequence = { new = function(k) return k end }
    env.TweenInfo = { new = function(t, s) return { Time = t, Style = s } end }
    env.Enum = {
        Font = { Code = "Code", SourceSans = "SourceSans" },
        TextXAlignment = { Left = "Left", Right = "Right" },
        TextTruncate = { AtEnd = "AtEnd" },
        AutomaticSize = { Y = "Y" },
        SortOrder = { LayoutOrder = "LayoutOrder" },
        UIStroke = {},
        ApplyStrokeMode = { Border = "Border" },
        ZIndexBehavior = { Sibling = "Sibling" },
        ScaleType = { Tile = "Tile" },
        UserInputType = { MouseButton1 = "MouseButton1", MouseMovement = "MouseMovement", Touch = "Touch" },
        EasingStyle = { Linear = "Linear" },
        KeyCode = { F1 = "F1", RightShift = "RightShift", Insert = "Insert", F4 = "F4", RightControl = "RightControl", W = "W", A = "A", S = "S", D = "D", Space = "Space", LeftControl = "LeftControl" },
    }
    env.typeof = function(v)
        if type(v) == "table" and rawget(v, "ClassName") ~= nil then return "Instance" end
        return type(v)
    end
    env.Instance = { new = function(cn) return makeInstance(cn, cn) end }

    local scheduledLoops = 0
    env.task = {
        wait = function() end,
        delay = function(_, fn) if fn then fn() end end,
        spawn = function(fn)
            scheduledLoops = scheduledLoops + 1
            local _ = fn
        end,
    }

    local services = {
        Workspace = Workspace,
        Players = Players,
        ReplicatedStorage = ReplicatedStorage,
        RunService = RunService,
        UserInputService = UIS,
        TweenService = TweenService,
        VirtualUser = VirtualUser,
        CoreGui = CoreGui,
    }
    env.game = {
        PlaceId = 109576450376407,
        GetService = function(_, name) return services[name] end,
    }

    -- Profile-conditional executor APIs (potassium | midtier | minimal)
    env.warn = print
    env.getgenv = function() return envStore end
    if profile == "potassium" then
        local function makeCloneRef(o)
            if type(o) ~= "table" then return o end
            local target = rawget(o, "__clonedTarget") or o
            return setmetatable({ __clonedTarget = target }, {
                __index = function(_, key)
                    local val = target[key]
                    if type(val) == "function" then
                        return function(_, ...) return val(target, ...) end
                    end
                    return val
                end,
                __newindex = function(_, key, val)
                    target[key] = val
                end,
            })
        end
        env.gethui = function() return makeCloneRef(hui) end
        env.cloneref = makeCloneRef
        env.identifyexecutor = function() return "Potassium", "v1.0.0-sim" end
        env.writefile = function(p, c) vfs[p] = c end
        env.readfile = function(p) return vfs[p] end
        env.isfile = function(p) return vfs[p] ~= nil end
        env.isfolder = function(p) return folders[p] == true end
        env.makefolder = function(p) folders[p] = true end
        env.getcustomasset = function(p) return vfs[p] and ("rbxasset://custom/" .. p) or nil end
        env.setclipboard = function(s) envStore.__clipboard = s end
        env.firesignal = function(sig, ...) if sig and sig.Fire then sig:Fire(...) end end
        env.fireproximityprompt = function(p)
            if p == dockPrompt then
                p._triggeredCount = p._triggeredCount + 1
            end
        end
        env.firetouchinterest = function(_src, target, state)
            if state == 0 or state == true then
                if target == depositPad and canCur.Value > 0 then
                    cashVal.Value = cashVal.Value + canCur.Value * 10
                    canCur.Value = 0
                elseif target and target:GetAttribute("Dirty") == true then
                    local dust = target:GetAttribute("Dust") or 10
                    local room = canMax.Value - canCur.Value
                    local taken = math.min(dust, room)
                    if taken > 0 then
                        canCur.Value = canCur.Value + taken
                        target:SetAttribute("Dirty", false)
                        target:SetAttribute("Dust", 0)
                        target.Transparency = 1
                    end
                end
            end
        end
        env.DrawingImmediate = {
            GetPaint = function(_z) return paintSig end,
            Circle = function() paintDraws = paintDraws + 1 end,
            Line = function() paintDraws = paintDraws + 1 end,
            OutlinedText = function() paintDraws = paintDraws + 1 end,
        }
    elseif profile == "midtier" then
        env.identifyexecutor = function() return "Solara-MidTier", "1.0" end
        env.Drawing = {
            new = function(_kind)
                drawingObjs = drawingObjs + 1
                local d = { Visible = false, Removed = false }
                function d:Remove() self.Removed = true end
                return d
            end,
        }
    end

    return {
        env = env,
        Workspace = Workspace,
        hui = hui,
        playerGui = playerGui,
        lp = lp,
        hrp = hrp,
        hum = hum,
        cashVal = cashVal,
        shardVal = shardVal,
        canCur = canCur,
        canMax = canMax,
        dockPrompt = dockPrompt,
        btnFree = btnFree,
        btnPayout = btnPayout,
        btnCan = btnCan,
        btnSpeed = btnSpeed,
        remRoll = remRoll,
        UIS = UIS,
        RunService = RunService,
        VirtualUser = VirtualUser,
        paintSig = paintSig,
        getPaintDraws = function() return paintDraws end,
        getDrawingObjs = function() return drawingObjs end,
        getClipboard = function() return envStore.__clipboard end,
        getVfs = function() return vfs end,
    }
end

return Mock
