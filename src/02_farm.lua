--!nonstrict
-- 02_farm.lua - Fast Quadrant Sweep, Touch Aura, Auto Deposit & Auto Docks
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createFarm(Compat, State, Scanner)
    local TweenService = Compat.service("TweenService")
    local F = {}

    local activeTween = nil
    local lastDockScan = 0
    local lastDepositAt = 0
    local cleanTimestamps = {}
    local activeQuad = nil
    local lastSweepRemotePulse = 0
    local holdingMouse = false
    local tileAttempts = {} -- [Instance] = { count = number, skipUntil = number }

    function F.releaseHold()
        if holdingMouse then
            holdingMouse = false
            if type(mouse1release) == "function" then
                pcall(mouse1release)
            end
        end
    end

    local function ensureHoldSweep()
        if type(mouse1press) == "function" then
            local active = true
            if type(isrbxactive) == "function" then
                local ok, r = pcall(isrbxactive)
                if ok then active = (r == true) end
            end
            if active and not holdingMouse then
                holdingMouse = true
                pcall(mouse1press)
            end
        end
    end

    local function cancelTween()
        if activeTween then
            pcall(function() activeTween:Cancel() end)
            activeTween = nil
        end
    end

    local function getMoverTarget()
        local char, hrp, hum = Scanner.getRootPart()
        if not hrp then return nil, nil, nil end
        local seat = Scanner.getCurrentVehicleSeat()
        if seat and seat.Parent and seat.Parent:IsA("Model") and seat.Parent.PrimaryPart then
            return seat.Parent.PrimaryPart, seat.Parent, hum
        elseif seat then
            return seat, nil, hum
        end
        return hrp, char, hum
    end

    local function warpToCFrame(cf)
        local mover, model = getMoverTarget()
        if not mover then return false end
        if model and model:IsA("Model") and model.PrimaryPart and model ~= select(1, Scanner.getRootPart()) then
            pcall(function() model:PivotTo(cf) end)
        else
            mover.CFrame = cf
        end
        pcall(function()
            mover.AssemblyLinearVelocity = Vector3.zero
            mover.AssemblyAngularVelocity = Vector3.zero
        end)
        return true
    end

    function F.ensureBestTool()
        if not State.cfg.auto_equip_tool then return Scanner.getEquippedTool() end
        local char, _, hum = Scanner.getRootPart()
        if not char or not hum then return nil end
        local current = char:FindFirstChildOfClass("Tool")
        local best = Scanner.findBestBrushTool()
        if best and best ~= current then
            pcall(function() hum:EquipTool(best) end)
            return best
        end
        return current
    end

    local function getTouchOriginPart()
        local _, hrp = Scanner.getRootPart()
        local seat = Scanner.getCurrentVehicleSeat()
        if seat then
            return seat, hrp
        end
        local tool = Scanner.getEquippedTool()
        if tool then
            local handle = tool:FindFirstChild("Handle") or tool:FindFirstChildWhichIsA("BasePart")
            if handle then
                return handle, hrp
            end
        end
        return hrp, hrp
    end

    local function recordCleanedTile(tile)
        State.stats.cleanedSession = State.stats.cleanedSession + 1
        table.insert(cleanTimestamps, os.clock())
    end

    local function isTileStillDirty(tile)
        if not tile or not tile.part or not tile.part.Parent then
            return false
        end
        local okD, dirtyAttr = pcall(function() return tile.part:GetAttribute("Dirty") end)
        if okD and dirtyAttr == false then return false end
        local okC, cleanedAttr = pcall(function() return tile.part:GetAttribute("Cleaned") end)
        if okC and cleanedAttr == true then return false end
        local okDust, dustAttr = pcall(function() return tile.part:GetAttribute("Dust") end)
        if okDust and type(dustAttr) == "number" and dustAttr <= 0 then return false end
        return tile.part.Transparency < 0.95
    end

    local function pickNextTile()
        if #Scanner.tiles == 0 then
            return nil
        end
        local _, hrp = Scanner.getRootPart()
        local pos = hrp and hrp.Position or Vector3.zero

        -- Filter live dirty tiles (excluding temporarily stuck/locked tiles)
        local now = os.clock()
        local live = {}
        local quadBuckets = {}
        for _, t in ipairs(Scanner.tiles) do
            if isTileStillDirty(t) then
                local st = tileAttempts[t.part]
                if not st or st.skipUntil <= now then
                    t.dist = (t.pos - pos).Magnitude
                    table.insert(live, t)
                    local b = quadBuckets[t.quad]
                    if not b then
                        b = { count = 0, minDist = math.huge, tiles = {} }
                        quadBuckets[t.quad] = b
                    end
                    b.count = b.count + 1
                    if t.dist < b.minDist then b.minDist = t.dist end
                    table.insert(b.tiles, t)
                end
            else
                tileAttempts[t.part] = nil
            end
        end
        Scanner.tiles = live
        State.stats.dirtyCount = #live
        if #live == 0 then
            activeQuad = nil
            return nil
        end

        if State.cfg.quadrant_first then
            -- Keep finishing active quadrant until empty; otherwise pick nearest quadrant
            if not activeQuad or not quadBuckets[activeQuad] then
                local bestQ, bestD = nil, math.huge
                for qName, info in pairs(quadBuckets) do
                    if info.minDist < bestD then
                        bestD = info.minDist
                        bestQ = qName
                    end
                end
                activeQuad = bestQ
            end
            local bucket = quadBuckets[activeQuad]
            if bucket and #bucket.tiles > 0 then
                table.sort(bucket.tiles, function(a, b)
                    if a.golden ~= b.golden then return a.golden end
                    return a.dist < b.dist
                end)
                return bucket.tiles[1]
            end
        end

        table.sort(live, function(a, b)
            return a.dist < b.dist
        end)
        return live[1]
    end

    local function touchTilesInRadius(centerPos, radius)
        local primaryTouch, secondaryTouch = getTouchOriginPart()
        if not primaryTouch then return 0 end
        local hits = 0
        for _, t in ipairs(Scanner.tiles) do
            if isTileStillDirty(t) and (t.pos - centerPos).Magnitude <= radius then
                if Compat.fireTouch(primaryTouch, t.part) then
                    hits = hits + 1
                elseif secondaryTouch and secondaryTouch ~= primaryTouch then
                    if Compat.fireTouch(secondaryTouch, t.part) then
                        hits = hits + 1
                    end
                end
                if t.prompt then Compat.firePrompt(t.prompt) end
                if t.click then Compat.fireClick(t.click) end
                if not isTileStillDirty(t) then
                    recordCleanedTile(t)
                end
            end
        end
        return hits
    end

    local function pulseSweepRemote(tile)
        if not State.cfg.use_remote_sweep then return end
        local rem = State.learned.sweepRemote
        if not rem then
            for _, r in ipairs(Scanner.remotes) do
                if r.role == "sweep" then
                    rem = r.inst
                    break
                end
            end
        end
        if not rem then return end
        local now = os.clock()
        if now - lastSweepRemotePulse < 0.04 then return end
        lastSweepRemotePulse = now
        pcall(function()
            if rem:IsA("RemoteEvent") or rem:IsA("UnreliableRemoteEvent") then
                if State.learned.sweepArgs and #State.learned.sweepArgs > 0 then
                    rem:FireServer(table.unpack(State.learned.sweepArgs))
                elseif tile and tile.part then
                    rem:FireServer(tile.part)
                else
                    rem:FireServer()
                end
            elseif rem:IsA("RemoteFunction") then
                if State.learned.sweepArgs and #State.learned.sweepArgs > 0 then
                    rem:InvokeServer(table.unpack(State.learned.sweepArgs))
                elseif tile and tile.part then
                    rem:InvokeServer(tile.part)
                end
            end
        end)
    end

    function F.forceDepositNow()
        if #Scanner.deposits == 0 and #Scanner.vehicleUploads == 0 and not State.learned.depositRemote and not Scanner.stmRemotes.emptyOutSet then
            Scanner.scanWorkspace(false)
        end
        local _, hrp = Scanner.getRootPart()
        if not hrp then return false end
        local savedCF = hrp.CFrame
        local seated = Scanner.getCurrentVehicleSeat() ~= nil

        -- Pick exact foot IntakePad or Vehicle UnloadZone
        local pool = (seated and #Scanner.vehicleUploads > 0) and Scanner.vehicleUploads
            or (#Scanner.deposits > 0 and Scanner.deposits or Scanner.vehicleUploads)
        local best = nil
        local bestDist = math.huge
        for _, d in ipairs(pool) do
            if d.part and d.part.Parent then
                local dist = (d.part.Position - hrp.Position).Magnitude
                if dist < bestDist then
                    bestDist = dist
                    best = d
                end
            end
        end

        Compat.setStatus(State, seated and "[FSM] Vehicle Unload..." or "[FSM] Depositing @ IntakePad...")
        F.releaseHold()
        cancelTween()

        if best then
            warpToCFrame(best.part.CFrame * CFrame.new(0, seated and 4 or 3, 0))
            local touchPart = select(1, getTouchOriginPart()) or hrp
            Compat.fireTouch(touchPart, best.part)
            Compat.fireTouch(hrp, best.part)
            if best.prompt then Compat.firePrompt(best.prompt) end
            if best.click then Compat.fireClick(best.click) end
        end

        -- Trigger native Sweep The Moon EmptyOut_Set(true) or learned deposit remote
        local emptyRem = Scanner.stmRemotes.emptyOutSet
        if emptyRem and emptyRem:IsA("RemoteEvent") then
            pcall(function() emptyRem:FireServer(true) end)
        end
        local depRem = State.learned.depositRemote
        if not depRem then
            for _, r in ipairs(Scanner.remotes) do
                if r.role == "deposit" and r.inst ~= emptyRem then
                    depRem = r.inst
                    break
                end
            end
        end
        if depRem then
            pcall(function()
                if depRem:IsA("RemoteEvent") then
                    if State.learned.depositArgs then
                        depRem:FireServer(table.unpack(State.learned.depositArgs))
                    else
                        depRem:FireServer()
                    end
                elseif depRem:IsA("RemoteFunction") then
                    depRem:InvokeServer()
                end
            end)
        end

        local waitS = math.max(0.05, (State.cfg.deposit_hold_ms or 450) / 1000)
        local deadline = os.clock() + waitS
        while os.clock() < deadline and State.running do
            Scanner.refreshStats(true)
            if (State.stats.canisterMax > 0 and State.stats.canisterCur <= 0) or State.stats.canisterPct < 5 then
                break
            end
            if best and best.part and best.part.Parent then
                Compat.fireTouch(hrp, best.part)
                if best.prompt then Compat.firePrompt(best.prompt) end
            end
            task.wait(0.08)
        end

        if emptyRem and emptyRem:IsA("RemoteEvent") then
            pcall(function() emptyRem:FireServer(false) end)
        end

        lastDepositAt = os.clock()
        State.stats.depositsCount = State.stats.depositsCount + 1
        if State.cfg.return_after_sell then
            warpToCFrame(savedCF)
        end
        Compat.setStatus(State, "Returned to sweep")
        return true
    end

    function F.collectShardsNow()
        local _, hrp = Scanner.getRootPart()
        if not hrp then return 0 end
        local collected = 0
        local savedCF = hrp.CFrame
        for _, sp in ipairs(Scanner.specials) do
            if sp.isShard and sp.part and sp.part.Parent and sp.part.Transparency < 0.98 then
                if not Compat.fireTouch(hrp, sp.part) then
                    warpToCFrame(sp.part.CFrame * CFrame.new(0, 2, 0))
                    Compat.fireTouch(hrp, sp.part)
                end
                if sp.prompt then Compat.firePrompt(sp.prompt) end
                if sp.click then Compat.fireClick(sp.click) end
                collected = collected + 1
            end
        end
        if collected > 0 then
            warpToCFrame(savedCF)
            Compat.setStatus(State, string.format("Collected %d shard(s)", collected))
        end
        return collected
    end

    function F.forceEmptyDocksNow()
        if #Scanner.docks == 0 then
            Scanner.scanWorkspace()
        end
        local _, hrp = Scanner.getRootPart()
        if not hrp then return 0 end
        local savedCF = hrp.CFrame
        local collected = 0

        for _, dock in ipairs(Scanner.docks) do
            if dock.part and dock.part.Parent then
                local triggered = false
                if dock.prompt then
                    if (dock.part.Position - hrp.Position).Magnitude > 14 then
                        warpToCFrame(dock.part.CFrame * CFrame.new(0, 3, 0))
                    end
                    triggered = Compat.firePrompt(dock.prompt) or triggered
                end
                if dock.click then
                    triggered = Compat.fireClick(dock.click) or triggered
                end
                if dock.hasTouch then
                    triggered = Compat.fireTouch(hrp, dock.part) or triggered
                end
                if triggered then
                    collected = collected + 1
                end
            end
        end

        if State.learned.dockRemote then
            pcall(function()
                if State.learned.dockRemote:IsA("RemoteEvent") then
                    State.learned.dockRemote:FireServer()
                end
            end)
        end

        if collected > 0 then
            warpToCFrame(savedCF)
            State.stats.docksCount = State.stats.docksCount + collected
            Compat.setStatus(State, string.format("Emptied %d dock(s)", collected))
        end
        return collected
    end

    function F.updateTelemetry()
        local now = os.clock()
        local fresh = {}
        for _, ts in ipairs(cleanTimestamps) do
            if now - ts <= 30 then
                table.insert(fresh, ts)
            end
        end
        cleanTimestamps = fresh
        local ratePerMin = (#fresh / 30) * 60
        State.stats.tilesPerMin = ratePerMin

        if ratePerMin > 1 and State.stats.dirtyCount > 0 then
            local remMin = State.stats.dirtyCount / ratePerMin
            local mins = math.floor(remMin)
            local secs = math.floor((remMin - mins) * 60)
            State.stats.etaText = string.format("%02dm %02ds", mins, secs)
        else
            State.stats.etaText = "--:--"
        end
    end

    local lastMoonPoll = 0

    function F.stepOnce(Shop)
        if not State.running then return end
        local master = State.cfg.auto_100_moon == true
        local now = os.clock()

        -- In Auto 100% Moon mode, periodically read authoritative Clean % from MoonStats_Read
        if master and (now - lastMoonPoll) >= 3.0 then
            lastMoonPoll = now
            Scanner.pollMoonStats()
            if State.stats.cleanPct >= 99.95 then
                F.releaseHold()
                cancelTween()
                State.cfg.auto_100_moon = false
                State.cfg.auto_sweep = false
                Compat.setStatus(State, "[FSM] MOON 100% CLEAN!")
                return
            end
        end

        -- Collect ShardDrops automatically when enabled
        if (master or State.cfg.auto_sweep) and State.cfg.auto_collect_shards and #Scanner.specials > 0 then
            F.collectShardsNow()
        end

        -- Periodic dock/basket maintenance when enabled
        if (State.cfg.auto_empty_docks or master) and #Scanner.docks > 0 and (now - lastDockScan) >= math.max(2, State.cfg.dock_interval_s) then
            lastDockScan = now
            F.forceEmptyDocksNow()
        end

        if not State.cfg.auto_sweep and not master then
            F.releaseHold()
            cancelTween()
            return
        end

        Scanner.refreshStats(false)
        F.updateTelemetry()

        -- Check canister threshold -> Deposit -> Auto Upgrade -> Return to sweep!
        local shouldDeposit = (State.cfg.auto_deposit or master)
            and State.stats.canisterPct >= (State.cfg.deposit_pct or 95)
            and (os.clock() - lastDepositAt) >= 1.5
        if shouldDeposit then
            F.forceDepositNow()
            if master and Shop then
                Compat.setStatus(State, "[FSM] Auto Upgrading...")
                pcall(Shop.buyUpgradesStep)
                Compat.setStatus(State, "[FSM] Returning to sweep")
            end
            return
        end

        if not Scanner.getCurrentVehicleSeat() then
            local tool = F.ensureBestTool()
            if tool then
                pcall(function() tool:Activate() end)
            end
            ensureHoldSweep()
        end

        local _, hrp = Scanner.getRootPart()
        if not hrp then
            Compat.setStatus(State, "Waiting for character...")
            return
        end

        local mode = State.cfg.sweep_mode
        if mode == "Radius Aura" then
            Compat.setStatus(State, "Aura cleaning nearby dust")
            touchTilesInRadius(hrp.Position, State.cfg.aura_radius)
            pulseSweepRemote(nil)
            return
        end

        local tile = pickNextTile()
        if not tile then
            Scanner.scanWorkspace()
            tile = pickNextTile()
            if not tile then
                Compat.setStatus(State, "Scanning for dirty tiles...")
                return
            end
        end

        local hoverY = Compat.hasFireTouch() and (State.cfg.hover_height or 3.5) or math.min(1.5, State.cfg.hover_height or 1.5)
        local targetCF = CFrame.new(tile.pos + Vector3.new(0, hoverY, 0))
        if mode == "Smooth Tween" and TweenService then
            local dist = (tile.pos - hrp.Position).Magnitude
            local duration = math.clamp(dist / math.max(20, State.cfg.walk_speed * 1.6), 0.08, 1.5)
            cancelTween()
            activeTween = TweenService:Create(hrp, TweenInfo.new(duration, Enum.EasingStyle.Linear), { CFrame = targetCF })
            activeTween:Play()
            Compat.setStatus(State, "Tween -> " .. tile.quad)
        else
            warpToCFrame(targetCF)
            Compat.setStatus(State, "Fast sweep -> " .. tile.quad)
        end

        if State.cfg.use_touch_aura then
            touchTilesInRadius(tile.pos, math.max(14, State.cfg.aura_radius * 0.45))
        else
            local touchPart = select(1, getTouchOriginPart()) or hrp
            Compat.fireTouch(touchPart, tile.part)
            if tile.prompt then Compat.firePrompt(tile.prompt) end
            if tile.click then Compat.fireClick(tile.click) end
            if not isTileStillDirty(tile) then
                recordCleanedTile(tile)
            end
        end
        if isTileStillDirty(tile) then
            local rec = tileAttempts[tile.part] or { count = 0, skipUntil = 0 }
            rec.count = rec.count + 1
            if rec.count >= 12 then
                rec.count = 0
                rec.skipUntil = os.clock() + 5.0
            end
            tileAttempts[tile.part] = rec
        else
            tileAttempts[tile.part] = nil
        end
        pulseSweepRemote(tile)
        Scanner.refreshStats(true)
        F.updateTelemetry()
    end

    return F
end

return createFarm
