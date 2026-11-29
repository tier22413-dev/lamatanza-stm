--!nonstrict
-- 01_scanner.lua - Runtime discovery, telemetry, tile indexer & safe remote spy
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createScanner(Compat, State)
    local S = {}

    local Workspace         = Compat.service("Workspace")
    local Players           = Compat.service("Players")
    local ReplicatedStorage = Compat.service("ReplicatedStorage")

    S.tiles          = {} -- dirty tiles from Workspace.DustClient (or fallback)
    S.deposits       = {} -- foot deposit pads (IntakePad / IntakeZone)
    S.vehicleUploads = {} -- vehicle unload bays (Bay1..4.UnloadZone / VehicleBay.Unload)
    S.docks          = {} -- BasketHeaps / RobotsLocal / Drone docks
    S.shops          = {} -- ToolShelf / Upgrade kiosks
    S.upgradeComputer = nil -- ControlRoom.UpgradeComputer
    S.toolRack        = nil -- ToolShop.ToolRack
    S.bays            = {} -- [1..4] = { standSpot, unloadZone, prompt, click }
    S.gameMenus      = {} -- PlayerGui ScreenGuis
    S.remotes        = {} -- ReplicatedStorage remotes
    S.specials       = {} -- Workspace.ShardDrops + golden tiles
    S.stmRemotes     = {  -- Direct references to verified Sweep The Moon remotes
        stroke        = nil,
        strokes       = nil,
        vehicleStroke = nil,
        snapshot      = nil,
        emptyOutSet   = nil,
        takeDust      = nil,
        moonStatsRead = nil,
        uiOpenScreen  = nil,
        uiScreenAct   = nil,
        passSelling   = nil,
        classStar     = nil,
    }

    local spyHooked = false
    local oldNamecall = nil
    local lastStatsAt = 0
    local isScanningWorkspace = false

    local function lowerName(inst)
        if not inst or not inst.Name then
            return ""
        end
        return string.lower(tostring(inst.Name))
    end

    local function containsAny(haystack, needles)
        for _, n in ipairs(needles) do
            if string.find(haystack, n, 1, true) then
                return true
            end
        end
        return false
    end

    local function parseCompactNumber(raw)
        if type(raw) == "number" then
            return raw
        end
        if type(raw) ~= "string" then
            return nil
        end
        local clean = raw:gsub(",", ""):gsub("%$", ""):gsub("%s+", "")
        local numStr, suffix = clean:match("^([%-]?%d+%.?%d*)([KkMmBbTt]?)$")
        if not numStr then
            return nil
        end
        local val = tonumber(numStr)
        if not val then
            return nil
        end
        local s = string.upper(suffix or "")
        if s == "K" then val = val * 1e3
        elseif s == "M" then val = val * 1e6
        elseif s == "B" then val = val * 1e9
        elseif s == "T" then val = val * 1e12 end
        return val
    end

    local function isPlayerDescendant(inst)
        local lp = Players and Players.LocalPlayer
        if lp and lp.Character and inst:IsDescendantOf(lp.Character) then
            return true
        end
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr.Character and inst:IsDescendantOf(plr.Character) then
                return true
            end
        end
        return false
    end

    function S.getStandingHeight()
        local char, hrp, hum = S.getRootPart()
        if not char or not hrp then return 3.0 end
        local hip = (hum and hum.HipHeight and hum.HipHeight > 0) and hum.HipHeight or 2.0
        local halfRoot = (hrp.Size and hrp.Size.Y) and (hrp.Size.Y * 0.5) or 1.0
        return hip + halfRoot
    end

    function S.getGroundY(x, z, fallbackY)
        if Workspace and type(Workspace.Raycast) == "function" and type(RaycastParams) == "table" and type(RaycastParams.new) == "function" then
            local ok, res = pcall(function()
                local rp = RaycastParams.new()
                local ignore = {}
                local char = select(1, S.getRootPart())
                if char then table.insert(ignore, char) end
                local dc = Workspace:FindFirstChild("DustBackdrop")
                if dc then table.insert(ignore, dc) end
                local bv = Workspace:FindFirstChild("BrushVisuals")
                if bv then table.insert(ignore, bv) end
                local cb = Workspace:FindFirstChild("CentralBuilding")
                if cb then
                    local shell = cb:FindFirstChild("Shell")
                    if shell then
                        local roof = shell:FindFirstChild("Roof")
                        if roof then table.insert(ignore, roof) end
                    end
                end
                for _, d in ipairs(S.deposits) do
                    if d.part and d.part.Parent and string.lower(d.part.Name) == "intakezone" then
                        table.insert(ignore, d.part)
                    end
                end
                for _, v in ipairs(S.vehicleUploads) do
                    if v.part and v.part.Parent then
                        table.insert(ignore, v.part)
                    end
                end
                rp.FilterType = Enum.RaycastFilterType.Exclude
                rp.FilterDescendantsInstances = ignore
                local startY = (fallbackY ~= nil and fallbackY < 15) and (fallbackY + 12) or ((fallbackY or 20) + 45)
                return Workspace:Raycast(Vector3.new(x, startY, z), Vector3.new(0, -140, 0), rp)
            end)
            if ok and res and res.Position then
                return res.Position.Y
            end
        end
        return fallbackY or 0
    end

    function S.getRootPart()
        local lp = Players and Players.LocalPlayer
        local char = lp and lp.Character
        if not char then return nil, nil, nil end
        local hrp = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso") or char:FindFirstChildWhichIsA("BasePart")
        local hum = char:FindFirstChildOfClass("Humanoid")
        return char, hrp, hum
    end

    function S.getCurrentVehicleSeat()
        local _, _, hum = S.getRootPart()
        if hum and hum.SeatPart and (hum.SeatPart:IsA("VehicleSeat") or hum.SeatPart:IsA("Seat")) then
            return hum.SeatPart
        end
        return nil
    end

    function S.getEquippedTool()
        local char = select(1, S.getRootPart())
        if not char then return nil end
        return char:FindFirstChildOfClass("Tool")
    end

    local BRUSH_ATTR_RANK = {
        toothbrush = 10,
        starter    = 20,
        hand       = 30,
        house      = 40,
        wide       = 50,
        extrawide  = 60,
    }

    function S.findBestBrushTool()
        local lp = Players and Players.LocalPlayer
        if not lp then return nil end
        local equipped = S.getEquippedTool()
        local bp = Compat.getBackpack(lp)
        local best = equipped
        local bestScore = -1

        local brushKeys = { "rover", "sweeper", "t%-bar", "tbar", "large", "broom", "dustpan", "scrub", "brush", "mop", "clean", "tooth" }
        local function scoreTool(t)
            if not t or not t:IsA("Tool") then return -1 end
            local okB, bAttr = pcall(function() return t:GetAttribute("Brush") end)
            if okB and type(bAttr) == "string" and #bAttr > 0 then
                local rank = BRUSH_ATTR_RANK[string.lower(tostring(bAttr))]
                if rank then return 200 + rank end
                return 190
            end
            if pcall(function() return t:GetAttribute("BuildTool") end) and t:GetAttribute("BuildTool") == true then
                return 0
            end
            local lname = lowerName(t)
            if containsAny(lname, { "phone", "camera", "map", "radio", "build" }) then
                return 0
            end
            for idx, key in ipairs(brushKeys) do
                if string.find(lname, key) then
                    return 100 - idx
                end
            end
            return 10
        end

        if equipped then
            bestScore = scoreTool(equipped)
        end
        if bp then
            for _, item in ipairs(bp:GetChildren()) do
                if item:IsA("Tool") then
                    local sc = scoreTool(item)
                    if sc > bestScore then
                        bestScore = sc
                        best = item
                    end
                end
            end
        end
        return best
    end

    function S.readStatSheet()
        local out = {}
        local lp = Players and Players.LocalPlayer
        if not lp or not ReplicatedStorage then return out end
        local ss = ReplicatedStorage:FindFirstChild("StatSheets")
        if not ss then return out end
        local sheet = ss:FindFirstChild(tostring(lp.UserId))
        if not sheet then
            for _, ch in ipairs(ss:GetChildren()) do
                sheet = ch
                break
            end
        end
        if not sheet then return out end
        for _, cfg in ipairs(sheet:GetChildren()) do
            local okA, attrs = pcall(function() return cfg:GetAttributes() end)
            if okA and type(attrs) == "table" then
                out[cfg.Name] = {
                    key      = cfg.Name,
                    level    = tonumber(attrs.Level) or 0,
                    maxLevel = tonumber(attrs.MaxLevel) or 0,
                    price    = tonumber(attrs.Price),
                    screen   = tostring(attrs.Screen or "upgradeComputer"),
                    label    = tostring(attrs.Label or cfg.Name),
                }
            end
        end
        return out
    end

    function S.readBayViews()
        local out = {}
        if not ReplicatedStorage then return out end
        local bv = ReplicatedStorage:FindFirstChild("BayViews")
        if not bv then return out end
        for _, ch in ipairs(bv:GetChildren()) do
            local okA, attrs = pcall(function() return ch:GetAttributes() end)
            if okA and type(attrs) == "table" then
                local idx = tonumber(attrs.BayIndex)
                if idx then
                    out[idx] = {
                        index     = idx,
                        tier      = tonumber(attrs.BayTier) or 0,
                        tierKey   = tostring(attrs.BayTierKey or ""),
                        nextKey   = tostring(attrs.BayNextKey or ""),
                        nextLabel = tostring(attrs.BayNextLabel or ""),
                        price     = tonumber(attrs.BayPrice) or 0,
                        remaining = tonumber(attrs.BayRemaining) or 0,
                        maxed     = attrs.BayMaxed == true,
                        vehState  = tostring(attrs.BayVehicleState or ""),
                    }
                end
            end
        end
        return out
    end

    -- Reads ValueObjects + Attributes on a container recursively up to shallow depth
    local function collectNumericSignals(root, depth, outList)
        if not root or depth > 3 then return end
        local okAttrs, attrs = pcall(function() return root:GetAttributes() end)
        if okAttrs and type(attrs) == "table" then
            for k, v in pairs(attrs) do
                if type(v) == "number" or type(v) == "boolean" then
                    table.insert(outList, { name = string.lower(tostring(k)), val = v })
                end
            end
        end
        for _, child in ipairs(root:GetChildren()) do
            if child:IsA("IntValue") or child:IsA("NumberValue") or child:IsA("BoolValue") then
                table.insert(outList, { name = lowerName(child), val = child.Value })
            elseif child:IsA("Folder") or child:IsA("Configuration") then
                collectNumericSignals(child, depth + 1, outList)
            end
        end
    end

    function S.refreshStats(force)
        local now = os.clock()
        if not force and (now - lastStatsAt) < 0.45 then
            return
        end
        lastStatsAt = now
        local lp = Players and Players.LocalPlayer
        if not lp then return end
        local st = State.stats

        -- Direct verified Sweep The Moon LocalPlayer & Vehicle attributes (highest accuracy!)
        local foundCanCur, foundCanMax = nil, nil
        local foundCash, foundShards = false, false
        pcall(function()
            local money = lp:GetAttribute("Money")
            if type(money) == "number" then
                st.cash = money
                foundCash = true
            end
            local persist = lp:GetAttribute("Persist")
            if type(persist) == "number" then
                st.shards = persist
                foundShards = true
            end
            local hudMoon = lp:GetAttribute("HudMoonText")
            if type(hudMoon) == "string" then
                local mp = hudMoon:match("(%d+%.?%d*)%s*%%")
                if mp and tonumber(mp) then
                    st.cleanPct = math.clamp(tonumber(mp), 0, 100)
                end
            end

            -- If seated in a Vehicle, read Vehicle's Kg / MaxKg (or LocalPlayer VehicleKg/VehicleMaxKg)
            local seat = S.getCurrentVehicleSeat()
            local vehModel = seat and seat.Parent
            local infFoot = (lp:GetAttribute("CanisterInfinite") == true) or (lp:GetAttribute("PassOwned_INFINITE_CANISTER") == true)
            local infVeh  = (lp:GetAttribute("VehicleInfinite") == true)
            st.isInfiniteBag = seat and infVeh or infFoot

            if vehModel and vehModel:IsA("Model") and type(vehModel:GetAttribute("MaxKg")) == "number" then
                local vKg = tonumber(vehModel:GetAttribute("Kg")) or tonumber(lp:GetAttribute("VehicleKg")) or 0
                local vMax = tonumber(vehModel:GetAttribute("MaxKg")) or tonumber(lp:GetAttribute("VehicleMaxKg")) or 1
                foundCanCur = vKg
                foundCanMax = infVeh and 0 or vMax
                if not infVeh and vehModel:GetAttribute("VehicleFull") == true then
                    st.canisterPct = 100
                end
            else
                -- Prefer CanisterKg/CanisterMaxKg (matches HUD "0.00 / 100 kg") over scaled Tank/TankCapacity
                local canKg = lp:GetAttribute("CanisterKg")
                local canMaxKg = lp:GetAttribute("CanisterMaxKg")
                if type(canKg) == "number" then
                    foundCanCur = canKg
                    foundCanMax = infFoot and 0 or ((type(canMaxKg) == "number" and canMaxKg > 0) and canMaxKg or 0)
                else
                    local tank = lp:GetAttribute("Tank")
                    local tankCap = lp:GetAttribute("TankCapacity")
                    if type(tank) == "number" and type(tankCap) == "number" and tankCap > 0 then
                        foundCanCur = tank
                        foundCanMax = infFoot and 0 or tankCap
                    end
                end
                if not infFoot and lp:GetAttribute("TankFull") == true then
                    st.canisterPct = 100
                end
            end
        end)

        local signals = {}
        collectNumericSignals(lp, 0, signals)
        local char = lp.Character
        if char then collectNumericSignals(char, 0, signals) end
        local tool = S.getEquippedTool()
        if tool then collectNumericSignals(tool, 0, signals) end

        for _, sig in ipairs(signals) do
            local n, v = sig.name, sig.val
            if type(v) == "number" and v == v and v < 1e15 then
                local isNoise = containsAny(n, { "id", "time", "tick", "seed", "color", "hash", "version", "index", "upgrade", "level", "tier", "width", "height", "size", "radius", "speed", "power" })
                if not isNoise then
                    if not foundCash and containsAny(n, { "cash", "money", "coin", "bucks" }) then
                        st.cash = v
                        foundCash = true
                    elseif not foundShards and containsAny(n, { "shard", "gem" }) then
                        st.shards = v
                        foundShards = true
                    elseif foundCanMax == nil and containsAny(n, { "maxcanister", "canistermax", "maxcapacity", "maxtank", "capacity", "maxdust" }) and v > 0 and v <= 1e9 then
                        foundCanMax = v
                    elseif foundCanCur == nil and (n == "canister" or n == "tank" or n == "dust" or n == "canisterfill" or n == "tankfill" or n == "stored" or n == "cargo") and v >= 0 and v <= 1e9 then
                        foundCanCur = v
                    elseif containsAny(n, { "moonclean", "cleanpercent", "cleanpct" }) then
                        st.cleanPct = math.clamp(v <= 1 and v > 0 and (v * 100) or v, 0, 100)
                    end
                end
            end
        end

        -- Sanity guard: reject mismatched cur/max pairs (skip when isInfiniteBag has foundCanMax == 0)
        if foundCanCur ~= nil and foundCanMax ~= nil and foundCanMax > 0 and foundCanCur > foundCanMax * 1.5 then
            foundCanCur = nil
            foundCanMax = nil
        end

        -- Fallback & supplement: inspect PlayerGui labels ONLY if values weren't found yet
        local pg = Compat.getPlayerGui(lp)
        if pg and (foundCanCur == nil or not foundCash or not foundShards) then
            local scannedLabels = 0
            for _, desc in ipairs(pg:GetDescendants()) do
                if desc:IsA("TextLabel") and desc.Visible and #desc.Text > 0 and #desc.Text < 48 then
                    scannedLabels = scannedLabels + 1
                    if scannedLabels > 180 then break end
                    local txt = desc.Text
                    local ltxt = string.lower(txt)
                    local lname = lowerName(desc)
                    local pname = desc.Parent and lowerName(desc.Parent) or ""
                    local isPriceLabel = containsAny(lname .. " " .. pname .. " " .. ltxt, { "price", "cost", "buy", "upgrade", "shop", "worth" })
                    local curStr, maxStr = txt:match("([%d%.,]+[KkMmBbTt]?)%s*/%s*([%d%.,]+[KkMmBbTt]?)")
                    if curStr and maxStr and foundCanCur == nil and containsAny(lname .. " " .. pname .. " " .. ltxt, { "canister", "tank", "dust", "cap", "bag", "full" }) then
                        local c = parseCompactNumber(curStr)
                        local m = parseCompactNumber(maxStr)
                        if c and m and m > 0 and c <= m * 1.5 then
                            foundCanCur = c
                            foundCanMax = m
                        end
                    end
                    local pctStr = txt:match("(%d+%.?%d*)%s*%%")
                    if pctStr then
                        local pv = tonumber(pctStr)
                        if pv and pv >= 0 and pv <= 100 then
                            if containsAny(lname .. " " .. ltxt, { "moon", "clean", "sweep", "total" }) then
                                st.cleanPct = pv
                            elseif containsAny(lname .. " " .. ltxt, { "canister", "tank", "full" }) and foundCanCur == nil then
                                st.canisterPct = pv
                            end
                        end
                    end
                    if not foundCash and not isPriceLabel and containsAny(lname .. " " .. ltxt, { "cash", "coin", "$" }) and not containsAny(ltxt, { "/" }) then
                        local moneyStr = txt:match("%$?%s*([%d%.,]+[KkMmBbTt]?)")
                        local mv = moneyStr and parseCompactNumber(moneyStr) or nil
                        if mv and mv >= 0 then
                            st.cash = mv
                        end
                    elseif not foundShards and not isPriceLabel and containsAny(lname .. " " .. ltxt, { "shard" }) and not containsAny(ltxt, { "/" }) then
                        local shStr = txt:match("([%d%.,]+[KkMmBbTt]?)")
                        local sv = shStr and parseCompactNumber(shStr) or nil
                        if sv and sv >= 0 then
                            st.shards = sv
                        end
                    end
                end
            end
        end

        if foundCanCur ~= nil then
            st.canisterCur = foundCanCur
            if st.isInfiniteBag then
                st.canisterMax = 0
                st.canisterPct = 0
            elseif foundCanMax and foundCanMax > 0 then
                st.canisterMax = foundCanMax
                st.canisterPct = math.clamp((foundCanCur / foundCanMax) * 100, 0, 100)
            elseif st.canisterMax > 0 then
                st.canisterPct = math.clamp((foundCanCur / st.canisterMax) * 100, 0, 100)
            end
        else
            st.canisterCur = 0
            st.canisterMax = 0
            st.canisterPct = 0
        end
    end

    local function classifyTilePart(part)
        if not part or not part:IsA("BasePart") then return false, false end
        if isPlayerDescendant(part) then return false, false end
        local pname = lowerName(part)
        local parentName = part.Parent and lowerName(part.Parent) or ""
        local gpName = (part.Parent and part.Parent.Parent) and lowerName(part.Parent.Parent) or ""
        local fullLower = gpName .. " " .. parentName .. " " .. pname

        -- Skip obvious structural/base/shop/decoration geometry (including DustBackdrop!)
        if containsAny(fullLower, {
            "baseplate", "spawn", "barrier", "invisiblewall", "deposit", "shop", "upgrade", "kiosk",
            "lobby", "class", "garage", "wheel", "seat", "backdrop", "dustbackdrop", "sign", "board",
            "flap", "duct", "glow", "stilt", "beam", "chevron", "plinth", "conveyor", "belt", "ghost", "stub"
        }) then
            return false, false
        end

        -- Check attributes first (highest confidence)
        local dirtyAttr, dustVal, cleanedVal, goldenVal = nil, nil, nil, false
        local okAttrs, attrs = pcall(function() return part:GetAttributes() end)
        if okAttrs and type(attrs) == "table" then
            for k, v in pairs(attrs) do
                local lk = string.lower(tostring(k))
                if lk == "dirty" or lk == "isdirty" or lk == "hasdust" then
                    dirtyAttr = (v == true or (type(v) == "number" and v > 0))
                elseif lk == "cleaned" or lk == "clean" or lk == "iscleaned" then
                    cleanedVal = (v == true)
                elseif lk == "dust" or lk == "remaining" or lk == "dustleft" or lk == "amount" then
                    if type(v) == "number" then dustVal = v end
                elseif lk == "golden" or lk == "isgolden" or lk == "bonus" then
                    if v == true then goldenVal = true end
                end
            end
        end

        -- Check child ValueObjects on tile or its Model parent
        local valueHolder = (part.Parent and part.Parent:IsA("Model")) and part.Parent or part
        for _, holder in ipairs({ part, valueHolder }) do
            for _, c in ipairs(holder:GetChildren()) do
                local cn = lowerName(c)
                if c:IsA("BoolValue") then
                    if cn == "dirty" or cn == "isdirty" or cn == "hasdust" then
                        dirtyAttr = c.Value
                    elseif cn == "cleaned" or cn == "iscleaned" then
                        cleanedVal = c.Value
                    elseif cn == "golden" or cn == "isgolden" then
                        goldenVal = c.Value
                    end
                elseif (c:IsA("NumberValue") or c:IsA("IntValue")) and containsAny(cn, { "dust", "remaining", "amount", "dirt" }) then
                    dustVal = c.Value
                end
            end
        end

        if cleanedVal == true or dirtyAttr == false or (dustVal ~= nil and dustVal <= 0) then
            return false, false
        end

        local looksLikeTile = containsAny(fullLower, { "tile", "dust", "debris", "dirt", "meteor", "crater", "moonchunk", "quadrant", "sector", "sweep" })
        local hasTouch = part:FindFirstChildOfClass("TouchTransmitter") ~= nil
        local reasonableSize = part.Size.X <= 80 and part.Size.Z <= 80 and part.Size.X >= 0.4 and part.Size.Z >= 0.4

        if (dirtyAttr == true) or (dustVal ~= nil and dustVal > 0) then
            return true, goldenVal
        end
        if looksLikeTile and reasonableSize and (part.Transparency < 0.95 or hasTouch) then
            return true, goldenVal
        end
        return false, false
    end

    local function computeQuadrantKey(part)
        local p = part.Parent
        if p and p ~= Workspace then
            local ln = lowerName(p)
            if containsAny(ln, { "quad", "sector", "zone", "chunk", "area", "crater", "grid" }) then
                return p.Name
            end
            if p.Parent and p.Parent ~= Workspace and containsAny(lowerName(p.Parent), { "quad", "sector", "zone", "chunk", "area", "crater" }) then
                return p.Parent.Name
            end
        end
        local pos = part.Position
        return string.format("Q(%d,%d)", math.floor(pos.X / 48), math.floor(pos.Z / 48))
    end

    local function getPromptWorldPos(prompt)
        if not prompt then return nil end
        local par = prompt.Parent
        if par then
            if par:IsA("Attachment") and par.WorldPosition then
                return par.WorldPosition
            elseif par:IsA("BasePart") then
                return par.Position
            elseif par:IsA("Model") and par.PrimaryPart then
                return par.PrimaryPart.Position
            end
        end
        return nil
    end

    -- Ultra-fast incremental rescan of DustClient only (<10ms) so newly streamed detail cells & cleared Y=-20000 pieces stay fresh!
    function S.rescanDustQuick()
        if not Workspace then return 0 end
        local dustClient = Workspace:FindFirstChild("DustClient")
        if not dustClient then return #S.tiles end
        local _, hrp = S.getRootPart()
        local origin = hrp and hrp.Position or Vector3.new(1040, 0, 1040)
        local dList = dustClient:GetChildren()
        local candidates = {}
        local seenKeys = {}
        for idx = 1, #dList do
            local inst = dList[idx]
            if inst and inst:IsA("BasePart") then
                local nm = inst.Name
                if (nm == "DustWedge" or nm == "DustRect") and inst.Transparency < 0.95 then
                    local pos = inst.Position
                    if pos.Y > -500 then
                        local sz = inst.Size
                        local isWedge = inst:IsA("WedgePart")
                        local sx: number = tonumber(isWedge and sz.Z or sz.X) or 0
                        local sz2: number = tonumber(isWedge and sz.Y or sz.Z) or 0
                        if math.max(sx, sz2) >= 0.7 then
                            local k = string.format("%d_%d", math.floor(pos.X / 4), math.floor(pos.Z / 4))
                            if not seenKeys[k] then
                                seenKeys[k] = true
                                table.insert(candidates, {
                                    part = inst,
                                    pos = pos,
                                    sizeX = math.clamp(sx, 2, 24),
                                    sizeZ = math.clamp(sz2, 2, 24),
                                    topY = pos.Y,
                                    key = k,
                                    quad = computeQuadrantKey(inst),
                                    golden = inst:GetAttribute("Golden") == true,
                                    prompt = nil,
                                    click = nil,
                                    dist = (pos - origin).Magnitude,
                                })
                            end
                        end
                    end
                end
            end
        end
        table.sort(candidates, function(a, b) return a.dist < b.dist end)
        local out = {}
        for i = 1, math.min(#candidates, 1200) do
            out[i] = candidates[i]
        end
        S.tiles = out
        State.stats.dirtyCount = #out
        return #out
    end

    function S.scanWorkspace(yieldSafe)
        if not Workspace or isScanningWorkspace then return end
        isScanningWorkspace = true
        local newTiles = {}
        local newDeposits = {}
        local newVehUploads = {}
        local newDocks = {}
        local newShops = {}
        local newSpecials = {}
        local newBays = {}
        local foundUpgComp = nil
        local foundToolRack = nil

        local _, hrp = S.getRootPart()
        local origin = hrp and hrp.Position or Vector3.new(0, 0, 0)
        local maxTiles = 600

        -- 1) Dedicated Sweep The Moon DustClient:
        --    DustFloor = CLEAN moon floor (IGNORE!)
        --    DustWedge / DustRect with Pos.Y > -500 = REAL ACTIVE DUST! (Cleaned dust is pooled at Y = -20000)
        local dustClient = Workspace:FindFirstChild("DustClient")
        if dustClient then
            local dList = dustClient:GetChildren()
            local total = #dList
            local candidates = {}
            local seenKeys = {}
            for idx = 1, total do
                if yieldSafe and (idx % 2500 == 0) then
                    task.wait()
                    if not State.running then
                        isScanningWorkspace = false
                        return
                    end
                end
                local inst = dList[idx]
                if inst and inst:IsA("BasePart") then
                    local nm = inst.Name
                    if (nm == "DustWedge" or nm == "DustRect") and inst.Transparency < 0.95 then
                        local pos = inst.Position
                        if pos.Y > -500 then
                            local sz = inst.Size
                            local isWedge = inst:IsA("WedgePart")
                            local sx: number = tonumber(isWedge and sz.Z or sz.X) or 0
                            local sz2: number = tonumber(isWedge and sz.Y or sz.Z) or 0
                            if math.max(sx, sz2) >= 0.7 then
                                local k = string.format("%d_%d", math.floor(pos.X / 5), math.floor(pos.Z / 5))
                                if not seenKeys[k] then
                                    seenKeys[k] = true
                                    table.insert(candidates, {
                                        part = inst,
                                        pos = pos,
                                        sizeX = math.clamp(sx, 2, 24),
                                        sizeZ = math.clamp(sz2, 2, 24),
                                        topY = pos.Y,
                                        key = k,
                                        quad = computeQuadrantKey(inst),
                                        golden = inst:GetAttribute("Golden") == true,
                                        prompt = nil,
                                        click = nil,
                                        dist = (pos - origin).Magnitude,
                                    })
                                end
                            end
                        end
                    end
                end
            end
            table.sort(candidates, function(a, b) return a.dist < b.dist end)
            for i = 1, math.min(#candidates, maxTiles) do
                newTiles[i] = candidates[i]
            end
        end

        -- 2) ShardDrops (exact folder from Sweep The Moon)
        local shardDrops = Workspace:FindFirstChild("ShardDrops")
        if shardDrops then
            for _, inst in ipairs(shardDrops:GetDescendants()) do
                if inst:IsA("BasePart") and inst.Transparency < 0.98 then
                    table.insert(newSpecials, {
                        part = inst,
                        pos = inst.Position,
                        name = "Shard:" .. inst.Name,
                        prompt = inst:FindFirstChildOfClass("ProximityPrompt"),
                        click = inst:FindFirstChildOfClass("ClickDetector"),
                        hasTouch = inst:FindFirstChildOfClass("TouchTransmitter") ~= nil,
                        isShard = true,
                    })
                end
            end
        end

        -- 3) BasketHeaps & RobotsLocal (real Sweep The Moon robot/basket containers)
        for _, fName in ipairs({ "BasketHeaps", "RobotsLocal" }) do
            local folder = Workspace:FindFirstChild(fName)
            if folder then
                for _, inst in ipairs(folder:GetDescendants()) do
                    if inst:IsA("BasePart") then
                        local prompt = inst:FindFirstChildOfClass("ProximityPrompt") or (inst.Parent and inst.Parent:FindFirstChildOfClass("ProximityPrompt"))
                        if not prompt then
                            for _, sub in ipairs(inst:GetChildren()) do
                                if sub:IsA("Attachment") then
                                    local sp = sub:FindFirstChildOfClass("ProximityPrompt")
                                    if sp then
                                        prompt = sp
                                        break
                                    end
                                end
                            end
                        end
                        local click = inst:FindFirstChildOfClass("ClickDetector") or (inst.Parent and inst.Parent:FindFirstChildOfClass("ClickDetector"))
                        local hasTouch = inst:FindFirstChildOfClass("TouchTransmitter") ~= nil
                        if prompt or click or hasTouch then
                            table.insert(newDocks, {
                                obj = inst.Parent or inst,
                                part = inst,
                                prompt = prompt,
                                click = click,
                                hasTouch = hasTouch,
                                name = fName .. "." .. (inst.Parent and inst.Parent.Name or inst.Name),
                            })
                        end
                    end
                end
            end
        end

        -- 4) Scan remaining key Workspace roots for IntakePad / UnloadZone / ToolShelf / fallback tiles
        local skipRoots = {
            Terrain = true, Camera = true, DustBackdrop = true, LineStilts = true,
            PowerBeams = true, IntakeMarks = true, IntakeBoards = true, WorldPops = true,
            ConveyorGhost = true, ConveyorStub = true, BrushVisuals = true, BuildToolVisuals = true,
            BuildGroundGrid = true, BackCanisters = true, DustClient = true, ShardDrops = true,
            BasketHeaps = true, RobotsLocal = true,
        }
        local scanned = 0
        for _, top in ipairs(Workspace:GetChildren()) do
            if not skipRoots[top.Name] and not isPlayerDescendant(top) then
                local list = top:GetDescendants()
                table.insert(list, top)
                for _, inst in ipairs(list) do
                    scanned = scanned + 1
                    if yieldSafe and (scanned % 350 == 0) then
                        task.wait()
                        if not State.running then
                            isScanningWorkspace = false
                            return
                        end
                    end
                    if inst:IsA("BasePart") and not isPlayerDescendant(inst) then
                        local ln = lowerName(inst)
                        local pn = inst.Parent and lowerName(inst.Parent) or ""
                        local combo = pn .. " " .. ln
                        local prompt = inst:FindFirstChildOfClass("ProximityPrompt") or (inst.Parent and inst.Parent:FindFirstChildOfClass("ProximityPrompt"))
                        if not prompt then
                            for _, sub in ipairs(inst:GetChildren()) do
                                if sub:IsA("Attachment") then
                                    local sp = sub:FindFirstChildOfClass("ProximityPrompt")
                                    if sp then
                                        prompt = sp
                                        break
                                    end
                                end
                            end
                        end
                        local click = inst:FindFirstChildOfClass("ClickDetector") or (inst.Parent and inst.Parent:FindFirstChildOfClass("ClickDetector"))
                        local hasTouch = inst:FindFirstChildOfClass("TouchTransmitter") ~= nil

                        -- Exact Sweep The Moon foot deposit pads (prefer IntakePad at Y=0.2; fallback to IntakeZone)
                        local isDeco = containsAny(combo, { "sign", "board", "flap", "duct", "flow", "glow", "grate", "static", "roof", "wall", "floor", "mouth" })
                        local isPad = (ln == "intakepad" or containsAny(ln, { "depositring", "depositpad", "sellpad", "sellring" }))
                        local isZoneFallback = (ln == "intakezone" and (not inst.Parent or not inst.Parent:FindFirstChild("IntakePad")))
                        if not isDeco and (isPad or isZoneFallback) then
                            table.insert(newDeposits, {
                                part = inst,
                                prompt = prompt,
                                click = click,
                                hasTouch = hasTouch,
                                name = (inst.Parent and inst.Parent.Name or "") .. "." .. inst.Name,
                            })
                        elseif not isDeco and (ln == "unloadzone" or (containsAny(pn, { "vehiclebay", "bay" }) and containsAny(ln, { "unload" }))) then
                            table.insert(newVehUploads, {
                                part = inst,
                                prompt = prompt,
                                click = click,
                                hasTouch = hasTouch,
                                name = (inst.Parent and inst.Parent.Name or "") .. "." .. inst.Name,
                            })
                            local bayAttr = tonumber(inst:GetAttribute("Bay")) or tonumber(pn:match("bay(%d)"))
                            if bayAttr then
                                newBays[bayAttr] = newBays[bayAttr] or {}
                                newBays[bayAttr].unloadZone = inst
                            end
                        elseif ln == "standspot" then
                            local bayAttr = tonumber(inst:GetAttribute("Bay")) or tonumber(pn:match("bay(%d)"))
                            if bayAttr then
                                newBays[bayAttr] = newBays[bayAttr] or {}
                                newBays[bayAttr].standSpot = inst
                                newBays[bayAttr].prompt = prompt or newBays[bayAttr].prompt
                                newBays[bayAttr].click = click or newBays[bayAttr].click
                            end
                        elseif ln == "upgradecomputer" and (prompt or not foundUpgComp) then
                            local recPrompt = prompt or inst:FindFirstChildWhichIsA("ProximityPrompt", true)
                            if recPrompt or not foundUpgComp then
                                local pPos = getPromptWorldPos(recPrompt) or inst.Position
                                foundUpgComp = { part = inst, pos = pPos, prompt = recPrompt, click = click, name = "UpgradeComputer" }
                                table.insert(newShops, { obj = inst.Parent or inst, part = inst, prompt = recPrompt, click = click, hasTouch = hasTouch, name = "UpgradeComputer" })
                            end
                        elseif ln == "toolrack" and (prompt or not foundToolRack) then
                            local recPrompt = prompt or inst:FindFirstChildWhichIsA("ProximityPrompt", true)
                            if recPrompt or not foundToolRack then
                                local pPos = getPromptWorldPos(recPrompt) or inst.Position
                                foundToolRack = { part = inst, pos = pPos, prompt = recPrompt, click = click, name = "ToolRack" }
                                table.insert(newShops, { obj = inst.Parent or inst, part = inst, prompt = recPrompt, click = click, hasTouch = hasTouch, name = "ToolRack" })
                            end
                        elseif not isDeco and containsAny(combo, { "dock", "drone", "hive", "mite", "robotstation" }) and (prompt or click or hasTouch) then
                            table.insert(newDocks, {
                                obj = inst.Parent or inst,
                                part = inst,
                                prompt = prompt,
                                click = click,
                                hasTouch = hasTouch,
                                name = inst.Parent and inst.Parent.Name or inst.Name,
                            })
                        elseif not isDeco and containsAny(combo, { "toolshelf", "upgrade", "shop", "garage", "class", "roll" }) and (prompt or click or hasTouch or containsAny(ln, { "pad", "kiosk", "shelf", "zone" })) then
                            table.insert(newShops, {
                                obj = inst.Parent or inst,
                                part = inst,
                                prompt = prompt,
                                click = click,
                                hasTouch = hasTouch,
                                name = inst.Parent and inst.Parent.Name or inst.Name,
                            })
                        elseif not dustClient and #newTiles < maxTiles then
                            local isDirty, isGolden = classifyTilePart(inst)
                            if isDirty then
                                local pos = inst.Position
                                table.insert(newTiles, {
                                    part = inst,
                                    pos = pos,
                                    sizeX = math.max(4, inst.Size.X),
                                    sizeZ = math.max(4, inst.Size.Z),
                                    topY = pos.Y + inst.Size.Y * 0.5,
                                    key = string.format("%d_%d", math.floor(pos.X + 0.5), math.floor(pos.Z + 0.5)),
                                    quad = computeQuadrantKey(inst),
                                    golden = isGolden,
                                    prompt = prompt,
                                    click = click,
                                    dist = (pos - origin).Magnitude,
                                })
                            end
                        end
                    end
                end
            end
        end

        -- 5) Exact Sweep The Moon ProximityPrompts inside CentralBuilding (UpgradeComputerPrompt, ToolRackPrompt, Bay1..4BillboardPrompt)
        local cb = Workspace:FindFirstChild("CentralBuilding")
        if cb then
            for _, inst in ipairs(cb:GetDescendants()) do
                if inst:IsA("ProximityPrompt") then
                    local nm = lowerName(inst)
                    local pPos = getPromptWorldPos(inst)
                    if nm == "upgradecomputerprompt" or nm == "upgradecomputerbackprompt" then
                        if not foundUpgComp or not foundUpgComp.prompt or nm == "upgradecomputerprompt" then
                            foundUpgComp = { part = inst.Parent, pos = pPos, prompt = inst, name = inst.Name }
                        end
                    elseif nm == "toolrackprompt" or string.find(nm, "toolrack_", 1, true) then
                        if not foundToolRack or not foundToolRack.prompt or nm == "toolrackprompt" then
                            foundToolRack = { part = inst.Parent, pos = pPos, prompt = inst, name = inst.Name }
                        end
                    else
                        local bNum = nm:match("bay(%d)billboardprompt")
                        if bNum then
                            local idx = tonumber(bNum)
                            if idx then
                                newBays[idx] = newBays[idx] or {}
                                newBays[idx].prompt = inst
                                newBays[idx].promptPos = pPos
                            end
                        end
                    end
                end
            end
        end

        S.tiles           = newTiles
        S.deposits        = newDeposits
        S.vehicleUploads  = newVehUploads
        S.docks           = newDocks
        S.shops           = newShops
        S.specials        = newSpecials
        S.bays            = newBays
        S.upgradeComputer = foundUpgComp
        S.toolRack        = foundToolRack

        State.stats.dirtyCount = #newTiles
        if #newTiles > 0 or #newDeposits > 0 or #newVehUploads > 0 then
            State.context = "Moon"
        elseif #newShops > 0 then
            State.context = "Lobby"
        end
        isScanningWorkspace = false
    end

    function S.scanGameMenus()
        local lp = Players and Players.LocalPlayer
        if not lp then return end
        local pg = Compat.getPlayerGui(lp)
        if not pg then return end
        local list = {}
        for _, gui in ipairs(pg:GetChildren()) do
            if gui:IsA("ScreenGui") and gui.Name ~= "LaMatanzaSTM" then
                local candidate = gui:FindFirstChild("Main") or gui:FindFirstChild("Container") or gui:FindFirstChild("Frame") or gui:FindFirstChildWhichIsA("Frame")
                if candidate or containsAny(lowerName(gui), { "shop", "upgrade", "tool", "brush", "garage", "vehicle", "class", "lobby", "automation", "robot", "inventory", "code", "menu" }) then
                    table.insert(list, {
                        name = gui.Name,
                        gui = gui,
                        frame = candidate,
                    })
                end
            end
        end
        S.gameMenus = list
    end

    function S.classifyRemote(inst)
        local ln = string.lower(inst.Name .. " " .. (inst.Parent and inst.Parent.Name or ""))
        if containsAny(ln, { "sweep", "clean", "brush", "dust", "vacuum", "tile", "scrub" }) then
            return "sweep"
        elseif containsAny(ln, { "sell", "deposit", "unload", "dump", "empty", "cashin" }) then
            return "deposit"
        elseif containsAny(ln, { "upgrade", "buy", "purchase", "shop", "unlock", "tier", "tool", "brush", "canister", "speed" }) then
            return "upgrade"
        elseif containsAny(ln, { "dock", "drone", "hive", "robot", "machine", "place", "collect" }) then
            return "dock"
        elseif containsAny(ln, { "class", "roll", "spin", "shard", "lobby", "moon", "start", "ready" }) then
            return "lobby"
        end
        return "other"
    end

    function S.scanRemotes()
        local found = {}
        local roots = { ReplicatedStorage, Workspace }
        local lp = Players and Players.LocalPlayer
        if lp then table.insert(roots, lp) end
        for _, root in ipairs(roots) do
            if root then
                for _, desc in ipairs(root:GetDescendants()) do
                    if desc:IsA("RemoteEvent") or desc:IsA("RemoteFunction") or desc:IsA("UnreliableRemoteEvent") then
                        local fullPath = desc.Name
                        pcall(function() fullPath = desc:GetFullName() end)
                        table.insert(found, {
                            inst = desc,
                            className = desc.ClassName,
                            name = desc.Name,
                            path = fullPath,
                            role = S.classifyRemote(desc),
                        })
                    end
                end
            end
        end
        S.remotes = found

        -- Wire exact Sweep The Moon remotes directly
        local dr = ReplicatedStorage and ReplicatedStorage:FindFirstChild("DustRemotes")
        local rm = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Remotes")
        S.stmRemotes.stroke        = dr and dr:FindFirstChild("Stroke") or nil
        S.stmRemotes.strokes       = dr and dr:FindFirstChild("Strokes") or nil
        S.stmRemotes.vehicleStroke = dr and dr:FindFirstChild("VehicleStroke") or nil
        S.stmRemotes.snapshot      = dr and dr:FindFirstChild("Snapshot") or nil
        S.stmRemotes.emptyOutSet   = rm and rm:FindFirstChild("EmptyOut_Set") or nil
        S.stmRemotes.takeDust      = rm and rm:FindFirstChild("TakeDust_Take") or nil
        S.stmRemotes.moonStatsRead = rm and rm:FindFirstChild("MoonStats_Read") or nil
        S.stmRemotes.uiOpenScreen  = rm and rm:FindFirstChild("UI_OpenScreen") or nil
        S.stmRemotes.uiScreenAct   = rm and rm:FindFirstChild("UI_ScreenAction") or nil
        S.stmRemotes.passSelling   = rm and rm:FindFirstChild("PassPerks_SetSelling") or nil
        S.stmRemotes.classStar     = rm and rm:FindFirstChild("Class_Star") or nil
    end

    function S.pollMoonStats()
        local ms = S.stmRemotes.moonStatsRead
        if not ms or not ms:IsA("RemoteFunction") then return end
        local ok, res = pcall(function() return ms:InvokeServer() end)
        if not ok or type(res) ~= "table" then return end
        for k, v in pairs(res) do
            if type(v) == "number" then
                local lk = string.lower(tostring(k))
                if containsAny(lk, { "pct", "percent", "clean", "progress" }) then
                    State.stats.cleanPct = math.clamp(v <= 1 and v > 0 and (v * 100) or v, 0, 100)
                elseif containsAny(lk, { "cash", "money", "coin" }) then
                    State.stats.cash = v
                elseif containsAny(lk, { "shard" }) then
                    State.stats.shards = v
                end
            end
        end
    end

    function S.refreshAll()
        S.refreshStats(true)
        S.scanWorkspace(true)
        S.scanGameMenus()
        S.scanRemotes()
    end

    local function serializeArgs(args)
        local out = {}
        for i = 1, #args do
            local v = args[i]
            local tv = typeof and typeof(v) or type(v)
            if tv == "Instance" then
                table.insert(out, tostring(v.ClassName) .. ":" .. tostring(v.Name))
            elseif type(v) == "table" then
                table.insert(out, "{table}")
            else
                table.insert(out, tostring(v))
            end
        end
        return table.concat(out, ", ")
    end

    function S.recordSpyEntry(inst, method, args)
        local lname = lowerName(inst)
        if containsAny(lname, { "chat", "saymessage", "defaultchat", "core", "voice", "analytics", "telemetry" }) then
            return
        end
        local copyArgs = {}
        for i = 1, #args do
            copyArgs[i] = args[i]
        end
        local entry = {
            time = os.clock(),
            inst = inst,
            name = inst.Name,
            method = method,
            args = copyArgs,
            argsText = serializeArgs(args),
        }
        table.insert(State.spyLog, 1, entry)
        if #State.spyLog > 40 then
            table.remove(State.spyLog)
        end

        if State.cfg.auto_learn_remote then
            local role = S.classifyRemote(inst)
            if role == "sweep" and not State.learned.sweepRemote then
                State.learned.sweepRemote = inst
                State.learned.sweepArgs = copyArgs
            elseif role == "deposit" and not State.learned.depositRemote then
                State.learned.depositRemote = inst
                State.learned.depositArgs = copyArgs
            elseif role == "upgrade" and not State.learned.upgradeRemote then
                State.learned.upgradeRemote = inst
                State.learned.upgradeArgs = copyArgs
            elseif role == "dock" and not State.learned.dockRemote then
                State.learned.dockRemote = inst
            elseif role == "lobby" and not State.learned.rollRemote then
                State.learned.rollRemote = inst
            end
        end
    end

    function S.learnEntryAs(role, entry)
        if not entry or not entry.inst then return false end
        if role == "sweep" then
            State.learned.sweepRemote = entry.inst
            State.learned.sweepArgs = entry.args
        elseif role == "deposit" then
            State.learned.depositRemote = entry.inst
            State.learned.depositArgs = entry.args
        elseif role == "upgrade" then
            State.learned.upgradeRemote = entry.inst
            State.learned.upgradeArgs = entry.args
        elseif role == "dock" then
            State.learned.dockRemote = entry.inst
        elseif role == "lobby" then
            State.learned.rollRemote = entry.inst
        end
        return true
    end

    function S.setRemoteSpy(enabled)
        State.cfg.remote_spy = enabled
        if enabled and not spyHooked then
            if type(hookmetamethod) ~= "function" then
                Compat.setStatus(State, "Remote Spy unavailable (no hookmetamethod)")
                return false
            end
            local ok = pcall(function()
                oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
                    local method = type(getnamecallmethod) == "function" and getnamecallmethod() or ""
                    local fromOurScript = type(checkcaller) == "function" and checkcaller() or false
                    if State.running and State.cfg.remote_spy and not fromOurScript
                        and (method == "FireServer" or method == "InvokeServer")
                        and typeof(self) == "Instance"
                        and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction") or self:IsA("UnreliableRemoteEvent")) then
                        local packed = { ... }
                        pcall(S.recordSpyEntry, self, method, packed)
                    end
                    return oldNamecall(self, ...)
                end)
                spyHooked = true
            end)
            if ok and spyHooked then
                Compat.setStatus(State, "Remote Spy armed (capture live calls)")
                return true
            end
        elseif not enabled then
            Compat.setStatus(State, "Remote Spy paused")
        end
        return spyHooked
    end

    function S.generateDumpReport()
        S.refreshAll()
        local lines = {
            "=== LA MATANZA // SWEEP THE MOON DUMP ===",
            string.format("PlaceId: %d | Context: %s | Executor: %s", State.placeId, State.context, Compat.identifyExecutor()),
            string.format("DirtyTiles: %d | Deposits: %d | Docks: %d | Shops: %d | Remotes: %d | Menus: %d",
                #S.tiles, #S.deposits, #S.docks, #S.shops, #S.remotes, #S.gameMenus),
            string.format("Stats -> Cash: %.0f | Shards: %.0f | Canister: %.0f/%.0f (%.1f%%) | Clean: %.1f%%",
                State.stats.cash, State.stats.shards, State.stats.canisterCur, State.stats.canisterMax, State.stats.canisterPct, State.stats.cleanPct),
            "",
            "-- REMOTES --",
        }
        for i = 1, math.min(#S.remotes, 80) do
            local r = S.remotes[i]
            table.insert(lines, string.format("[%s] (%s) %s", r.role, r.className, r.path))
        end
        table.insert(lines, "")
        table.insert(lines, "-- DEPOSITS & DOCKS --")
        for _, d in ipairs(S.deposits) do
            table.insert(lines, "[DEPOSIT] " .. d.name .. (d.prompt and " +Prompt" or "") .. (d.hasTouch and " +Touch" or ""))
        end
        for _, k in ipairs(S.docks) do
            table.insert(lines, "[DOCK] " .. k.name .. (k.prompt and " +Prompt" or "") .. (k.hasTouch and " +Touch" or ""))
        end
        table.insert(lines, "")
        table.insert(lines, "-- WORKSPACE TOP CHILDREN --")
        if Workspace then
            for _, c in ipairs(Workspace:GetChildren()) do
                table.insert(lines, "  " .. c.Name .. " <" .. c.ClassName .. ">")
            end
            local dc = Workspace:FindFirstChild("DustClient")
            if dc then
                local ch = dc:GetChildren()
                table.insert(lines, string.format("\n-- DustClient Sample (%d children) --", #ch))
                for i = 1, math.min(#ch, 5) do
                    local s = ch[i]
                    local extra = s:IsA("BasePart") and string.format(" Size=(%.1f,%.1f,%.1f) Pos=(%.1f,%.1f,%.1f) Trans=%.2f",
                        s.Size.X, s.Size.Y, s.Size.Z, s.Position.X, s.Position.Y, s.Position.Z, s.Transparency) or ""
                    table.insert(lines, "  " .. s.Name .. " <" .. s.ClassName .. ">" .. extra .. " sub=" .. tostring(#s:GetChildren()))
                end
            end
            local veh = Workspace:FindFirstChild("Vehicles")
            if veh then
                local vch = veh:GetChildren()
                table.insert(lines, string.format("\n-- Vehicles Sample (%d children) --", #vch))
                for i = 1, math.min(#vch, 4) do
                    local vm = vch[i]
                    local parts = {}
                    for _, d in ipairs(vm:GetDescendants()) do
                        if d:IsA("Seat") or d:IsA("VehicleSeat") or d:IsA("LinearVelocity") or d:IsA("BodyVelocity") or d:IsA("HingeConstraint") or d:IsA("VectorForce") then
                            table.insert(parts, d.Name .. "<" .. d.ClassName .. ">")
                        end
                    end
                    table.insert(lines, "  " .. vm.Name .. " <" .. vm.ClassName .. "> drives={" .. table.concat(parts, ", ") .. "}")
                end
            end
        end
        if S.stmRemotes.moonStatsRead then
            local okM, resM = pcall(function() return S.stmRemotes.moonStatsRead:InvokeServer() end)
            if okM and type(resM) == "table" then
                local kv = {}
                for k, v in pairs(resM) do table.insert(kv, tostring(k) .. "=" .. tostring(v)) end
                table.insert(lines, "\n-- MoonStats_Read -- " .. table.concat(kv, ", "))
            end
        end
        if type(decompile) == "function" and type(getscripts) == "function" then
            local okS, scripts = pcall(getscripts)
            if okS and type(scripts) == "table" then
                local kws = { "DustRemotes", "EmptyOut_Set", "UI_ScreenAction", "VehicleStroke", "TakeDust_Take" }
                local hits = 0
                table.insert(lines, "\n-- DECOMPILED REMOTE CALLS --")
                for _, sc in ipairs(scripts) do
                    if hits >= 6 then break end
                    if typeof(sc) == "Instance" and (sc:IsA("LocalScript") or sc:IsA("ModuleScript")) then
                        local full = ""
                        pcall(function() full = sc:GetFullName() end)
                        local lf = string.lower(full)
                        if not string.find(lf, "playermodule") and not string.find(lf, "chat") and not string.find(lf, "rbx") then
                            local matchedKw = nil
                            if type(getscriptbytecode) == "function" then
                                local okB, bc = pcall(getscriptbytecode, sc)
                                if okB and type(bc) == "string" then
                                    for _, kw in ipairs(kws) do
                                        if string.find(bc, kw, 1, true) then
                                            matchedKw = kw
                                            break
                                        end
                                    end
                                end
                            end
                            if matchedKw then
                                local okD, src = pcall(decompile, sc)
                                if okD and type(src) == "string" and #src > 0 then
                                    hits = hits + 1
                                    table.insert(lines, "=== [" .. matchedKw .. "] " .. full .. " ===")
                                    local slines = string.split(src, "\n")
                                    local pc = 0
                                    for idx, ln in ipairs(slines) do
                                        if pc >= 35 then break end
                                        if string.find(ln, "FireServer", 1, true) or string.find(ln, "InvokeServer", 1, true) or string.find(ln, matchedKw, 1, true) then
                                            for k = math.max(1, idx - 1), math.min(#slines, idx + 2) do
                                                table.insert(lines, string.format("L%d: %s", k, slines[k]))
                                                pc = pc + 1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        return table.concat(lines, "\n")
    end

    return S
end

return createScanner
