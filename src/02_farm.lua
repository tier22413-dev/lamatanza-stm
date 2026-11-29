--!nonstrict
-- 02_farm.lua - Reworked Serpentine Lawnmower Sweep, Canister-Delta AI & Auto 100% Moon FSM
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createFarm(Compat, State, Scanner)
    local F = {}

    local lastDockScan = 0
    local lastDepositAt = 0
    local lastMoonPoll = 0
    local lastStepClock = 0
    local lastSweepRemotePulse = 0
    local cleanTimestamps = {}
    local holdingMouse = false

    -- Spatial memory & active serpentine pass state
    local visitedTiles = {} -- [tileKey] = expireClock
    local activeQuad = nil
    local currentJob = nil  -- { tile = tile, waypoints = {Vector3}, wpIdx = int, startCan = number }

    function F.resetVisited()
        table.clear(visitedTiles)
        currentJob = nil
        activeQuad = nil
    end

    function F.getActiveWaypoint()
        if currentJob and currentJob.waypoints then
            return currentJob.waypoints[currentJob.wpIdx]
        end
        return nil
    end

    function F.releaseHold()
        if holdingMouse then
            holdingMouse = false
            if type(mouse1release) == "function" then
                pcall(mouse1release)
            end
        end
        pcall(function()
            local lp = Compat.service("Players").LocalPlayer
            if lp and lp:GetAttribute("AutoSweepOn") == true then
                lp:SetAttribute("AutoSweepOn", false)
                lp:SetAttribute("SweepToggle", false)
            end
        end)
    end

    local function syncHoldSweep()
        -- Engage Sweep The Moon's native AutoSweepOn/SweepToggle attribute when sweeping
        pcall(function()
            local lp = Compat.service("Players").LocalPlayer
            if lp and lp:GetAttribute("SweepReady") == true then
                lp:SetAttribute("AutoSweepOn", true)
                lp:SetAttribute("SweepToggle", true)
            end
        end)
        -- Never hold physical LMB while the LA MATANZA menu is visible (prevents accidental UI drags!)
        if State.cfg.menu_visible then
            if holdingMouse then
                holdingMouse = false
                if type(mouse1release) == "function" then
                    pcall(mouse1release)
                end
            end
            return
        end
        if type(mouse1press) == "function" then
            local active = true
            if type(isrbxactive) == "function" then
                local ok, r = pcall(isrbxactive)
                if ok then active = (r == true) end
            end
            if active and not holdingMouse then
                holdingMouse = true
                pcall(mouse1press)
            elseif not active and holdingMouse then
                holdingMouse = false
                if type(mouse1release) == "function" then
                    pcall(mouse1release)
                end
            end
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

    local function placeAtGround(worldPos, lookTarget)
        local mover, model = getMoverTarget()
        if not mover then return false end
        local standH = Scanner.getCurrentVehicleSeat() and 3.2 or Scanner.getStandingHeight()
        local extraH = State.cfg.hover_height or 0
        local gy = Scanner.getGroundY(worldPos.X, worldPos.Z, worldPos.Y)
        local finalPos = Vector3.new(worldPos.X, gy + standH + extraH, worldPos.Z)

        local cf
        if lookTarget and CFrame.lookAt then
            local flatLook = Vector3.new(lookTarget.X, finalPos.Y, lookTarget.Z)
            if (flatLook - finalPos).Magnitude > 0.05 then
                local okLook, built = pcall(CFrame.lookAt, finalPos, flatLook)
                if okLook and built then cf = built end
            end
        end
        if not cf then
            cf = CFrame.new(finalPos)
        end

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

    local function recordCleanedTile()
        State.stats.cleanedSession = State.stats.cleanedSession + 1
        table.insert(cleanTimestamps, os.clock())
    end

    local function isTileExplicitlyClean(tile)
        if not tile or not tile.part or not tile.part.Parent then
            return true
        end
        local okD, dirtyAttr = pcall(function() return tile.part:GetAttribute("Dirty") end)
        if okD and dirtyAttr == false then return true end
        local okC, cleanedAttr = pcall(function() return tile.part:GetAttribute("Cleaned") end)
        if okC and cleanedAttr == true then return true end
        local okDust, dustAttr = pcall(function() return tile.part:GetAttribute("Dust") end)
        if okDust and type(dustAttr) == "number" and dustAttr <= 0 then return true end
        return tile.part.Transparency >= 0.95
    end

    local function isTileCandidate(tile, now)
        if isTileExplicitlyClean(tile) then
            return false
        end
        local k = tile.key or tostring(tile.part)
        local exp = visitedTiles[k]
        if exp and exp > now then
            return false
        end
        return true
    end

    -- Builds serpentine lawnmower waypoints across a tile's X/Z footprint
    local function buildTileWaypoints(tile)
        local cx, cz = tile.pos.X, tile.pos.Z
        local topY = tile.topY or tile.pos.Y
        local sx = math.clamp(tile.sizeX or 6, 3, 64)
        local sz = math.clamp(tile.sizeZ or 6, 3, 64)
        local laneW = math.max(2.0, State.cfg.lane_width or 4.5)

        local waypoints = {}
        -- Small cell: 2-point sweep stroke through center so brush always translates across it!
        if sx <= laneW * 1.35 and sz <= laneW * 1.35 then
            local halfX = sx * 0.42
            table.insert(waypoints, Vector3.new(cx - halfX, topY, cz))
            table.insert(waypoints, Vector3.new(cx + halfX, topY, cz))
            return waypoints
        end

        local margin = math.min(1.5, laneW * 0.35)
        local minX, maxX = cx - sx * 0.5 + margin, cx + sx * 0.5 - margin
        local minZ, maxZ = cz - sz * 0.5 + margin, cz + sz * 0.5 - margin
        if maxX < minX then minX, maxX = cx, cx end
        if maxZ < minZ then minZ, maxZ = cz, cz end

        local rows = math.max(1, math.floor((maxZ - minZ) / laneW) + 1)
        local segLen = 7.0
        for r = 0, rows - 1 do
            local z = (rows == 1) and cz or (minZ + (r / (rows - 1)) * (maxZ - minZ))
            local leftToRight = (r % 2 == 0)
            local x0 = leftToRight and minX or maxX
            local x1 = leftToRight and maxX or minX
            local distX = math.abs(x1 - x0)
            local steps = math.max(1, math.ceil(distX / segLen))
            for s = 0, steps do
                local alpha = (steps == 0) and 0 or (s / steps)
                local x = x0 + (x1 - x0) * alpha
                table.insert(waypoints, Vector3.new(x, topY, z))
            end
        end
        return waypoints
    end

    local function pickNextTile()
        local now = os.clock()
        local _, hrp = Scanner.getRootPart()
        local pos = hrp and hrp.Position or Vector3.zero

        local live = {}
        local quadBuckets = {}
        local uncleanedTotal = 0

        for _, t in ipairs(Scanner.tiles) do
            if not isTileExplicitlyClean(t) then
                uncleanedTotal = uncleanedTotal + 1
                if isTileCandidate(t, now) then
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
            end
        end

        -- Remove explicitly clean tiles from cache (for TouchInterest/Attribute games)
        if uncleanedTotal == 0 then
            Scanner.tiles = {}
        end
        State.stats.dirtyCount = #live

        -- If every tile in DustClient was visited once, clear visited cache to sweep any missed spots!
        if #live == 0 and uncleanedTotal > 0 and next(visitedTiles) ~= nil then
            table.clear(visitedTiles)
            return nil
        end
        if #live == 0 then
            activeQuad = nil
            return nil
        end

        if State.cfg.quadrant_first then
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

    local function touchTilesNear(centerPos, radius)
        local primaryTouch, secondaryTouch = getTouchOriginPart()
        if not primaryTouch then return 0 end
        local hits = 0
        for _, t in ipairs(Scanner.tiles) do
            if not isTileExplicitlyClean(t) and (t.pos - centerPos).Magnitude <= radius then
                if Compat.fireTouch(primaryTouch, t.part) then
                    hits = hits + 1
                elseif secondaryTouch and secondaryTouch ~= primaryTouch then
                    if Compat.fireTouch(secondaryTouch, t.part) then
                        hits = hits + 1
                    end
                end
                if t.prompt then Compat.firePrompt(t.prompt) end
                if t.click then Compat.fireClick(t.click) end
                if isTileExplicitlyClean(t) then
                    recordCleanedTile()
                end
            end
        end
        return hits
    end

    local function pulseSweepRemote(fromPos, toPos, tile)
        if not State.cfg.use_remote_sweep then return end
        local rem = State.learned.sweepRemote
        if not rem then return end
        local now = os.clock()
        if now - lastSweepRemotePulse < 0.04 then return end
        lastSweepRemotePulse = now
        pcall(function()
            if rem:IsA("RemoteEvent") or rem:IsA("UnreliableRemoteEvent") then
                if State.learned.sweepArgs and #State.learned.sweepArgs > 0 then
                    rem:FireServer(table.unpack(State.learned.sweepArgs))
                elseif fromPos and toPos then
                    rem:FireServer(fromPos, toPos)
                elseif tile and tile.part then
                    rem:FireServer(tile.part)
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
        local savedPos = hrp.Position
        local seated = Scanner.getCurrentVehicleSeat() ~= nil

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

        Compat.setStatus(State, seated and "[DEPOSIT] Vehicle Bay..." or "[DEPOSIT] IntakePad draining...")
        F.releaseHold()

        if best and best.part then
            local padPos = best.part.Position
            placeAtGround(padPos, padPos + Vector3.new(1, 0, 0))
            local touchPart = select(1, getTouchOriginPart()) or hrp
            Compat.fireTouch(touchPart, best.part)
            Compat.fireTouch(hrp, best.part)
            if best.prompt then Compat.firePrompt(best.prompt) end
            if best.click then Compat.fireClick(best.click) end
        end

        local emptyRem = Scanner.stmRemotes.emptyOutSet
        if emptyRem and emptyRem:IsA("RemoteEvent") then
            pcall(function() emptyRem:FireServer(true) end)
        end
        local depRem = State.learned.depositRemote
        if depRem and depRem ~= emptyRem then
            pcall(function()
                if depRem:IsA("RemoteEvent") then
                    if State.learned.depositArgs then
                        depRem:FireServer(table.unpack(State.learned.depositArgs))
                    else
                        depRem:FireServer()
                    end
                end
            end)
        end

        local waitS = math.max(0.08, (State.cfg.deposit_hold_ms or 2400) / 1000)
        local deadline = os.clock() + waitS
        local nudgeToggle = false
        while os.clock() < deadline and State.running do
            Scanner.refreshStats(true)
            if (State.stats.canisterMax > 0 and State.stats.canisterCur <= 1) or State.stats.canisterPct < 2 then
                break
            end
            if best and best.part and best.part.Parent then
                nudgeToggle = not nudgeToggle
                local offset = nudgeToggle and 0.8 or -0.8
                placeAtGround(best.part.Position + Vector3.new(offset, 0, 0), best.part.Position)
                Compat.fireTouch(hrp, best.part)
                if best.prompt then Compat.firePrompt(best.prompt) end
            end
            task.wait(0.1)
        end

        if emptyRem and emptyRem:IsA("RemoteEvent") then
            pcall(function() emptyRem:FireServer(false) end)
        end

        lastDepositAt = os.clock()
        State.stats.depositsCount = State.stats.depositsCount + 1
        if State.cfg.return_after_sell then
            placeAtGround(savedPos, savedPos + Vector3.new(1, 0, 0))
        end
        Compat.setStatus(State, "Returned to sweep")
        return true
    end

    function F.collectShardsNow()
        local _, hrp = Scanner.getRootPart()
        if not hrp then return 0 end
        local collected = 0
        local savedPos = hrp.Position
        for _, sp in ipairs(Scanner.specials) do
            if sp.isShard and sp.part and sp.part.Parent and sp.part.Transparency < 0.98 then
                placeAtGround(sp.part.Position, sp.part.Position + Vector3.new(1, 0, 0))
                Compat.fireTouch(hrp, sp.part)
                if sp.prompt then Compat.firePrompt(sp.prompt) end
                if sp.click then Compat.fireClick(sp.click) end
                collected = collected + 1
            end
        end
        if collected > 0 then
            placeAtGround(savedPos, savedPos + Vector3.new(1, 0, 0))
            Compat.setStatus(State, string.format("Collected %d shard(s)", collected))
        end
        return collected
    end

    function F.forceEmptyDocksNow()
        if #Scanner.docks == 0 then
            Scanner.scanWorkspace(false)
        end
        local _, hrp = Scanner.getRootPart()
        if not hrp then return 0 end
        local savedPos = hrp.Position
        local collected = 0

        for _, dock in ipairs(Scanner.docks) do
            if dock.part and dock.part.Parent then
                local triggered = false
                if dock.prompt then
                    if (dock.part.Position - hrp.Position).Magnitude > 14 then
                        placeAtGround(dock.part.Position, dock.part.Position + Vector3.new(1, 0, 0))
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

        local takeRem = Scanner.stmRemotes.takeDust or State.learned.dockRemote
        if takeRem and takeRem:IsA("RemoteEvent") then
            pcall(function() takeRem:FireServer() end)
        end

        if collected > 0 then
            placeAtGround(savedPos, savedPos + Vector3.new(1, 0, 0))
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

    function F.stepOnce(Shop)
        if not State.running then return end
        local master = State.cfg.auto_100_moon == true
        local now = os.clock()
        local dt = (lastStepClock > 0) and math.clamp(now - lastStepClock, 0.03, 0.25) or 0.05
        lastStepClock = now

        if master and (now - lastMoonPoll) >= 3.0 then
            lastMoonPoll = now
            Scanner.pollMoonStats()
            if State.stats.cleanPct >= 99.95 then
                F.releaseHold()
                State.cfg.auto_100_moon = false
                State.cfg.auto_sweep = false
                Compat.setStatus(State, "[FSM] MOON 100% CLEAN!")
                return
            end
        end

        if (master or State.cfg.auto_sweep) and State.cfg.auto_collect_shards and #Scanner.specials > 0 then
            F.collectShardsNow()
        end

        if (State.cfg.auto_empty_docks or master) and #Scanner.docks > 0 and (now - lastDockScan) >= math.max(2, State.cfg.dock_interval_s) then
            lastDockScan = now
            F.forceEmptyDocksNow()
        end

        if not State.cfg.auto_sweep and not master then
            F.releaseHold()
            currentJob = nil
            return
        end

        Scanner.refreshStats(false)
        F.updateTelemetry()

        -- Deposit check -> Sell @ IntakePad -> Upgrade -> Return
        local shouldDeposit = (State.cfg.auto_deposit or master)
            and State.stats.canisterPct >= (State.cfg.deposit_pct or 92)
            and (os.clock() - lastDepositAt) >= 1.5
        if shouldDeposit then
            F.forceDepositNow()
            if (master or State.cfg.auto_upgrade) and Shop then
                Compat.setStatus(State, "[FSM] Buying Upgrades...")
                pcall(Shop.buyUpgradesStep)
            end
            return
        end

        local _, hrp, hum = Scanner.getRootPart()
        if not hrp then
            Compat.setStatus(State, "Waiting for character...")
            return
        end

        if not Scanner.getCurrentVehicleSeat() then
            local tool = F.ensureBestTool()
            if tool then
                pcall(function() tool:Activate() end)
            end
            syncHoldSweep()
        end

        local mode = State.cfg.sweep_mode
        if mode == "Radius Aura" then
            Compat.setStatus(State, "Aura sweeping nearby dust")
            touchTilesNear(hrp.Position, State.cfg.aura_radius or 36)
            pulseSweepRemote(hrp.Position, hrp.Position + hrp.CFrame.LookVector * 4, nil)
            Scanner.refreshStats(true)
            F.updateTelemetry()
            return
        end

        -- Validate or pick next tile job
        if currentJob and (not currentJob.tile or isTileExplicitlyClean(currentJob.tile) or currentJob.wpIdx > #currentJob.waypoints) then
            if currentJob.tile then
                local k = currentJob.tile.key or tostring(currentJob.tile.part)
                visitedTiles[k] = now + 180
                recordCleanedTile()
            end
            currentJob = nil
        end

        if not currentJob then
            local nextTile = pickNextTile()
            if not nextTile then
                Scanner.scanWorkspace(false)
                nextTile = pickNextTile()
                if not nextTile then
                    if master and State.stats.canisterCur > 0 and (os.clock() - lastDepositAt) >= 3.0 then
                        F.forceDepositNow()
                        if Shop then pcall(Shop.buyUpgradesStep) end
                    else
                        Compat.setStatus(State, "Scanning moon dust...")
                    end
                    return
                end
            end
            currentJob = {
                tile = nextTile,
                waypoints = buildTileWaypoints(nextTile),
                wpIdx = 1,
                startCan = State.stats.canisterCur,
            }
        end

        local tile = currentJob.tile
        local wps = currentJob.waypoints
        local wp = wps[currentJob.wpIdx]
        if not wp then
            currentJob = nil
            return
        end

        local prevPos = hrp.Position
        local flatCur = Vector3.new(prevPos.X, wp.Y, prevPos.Z)
        local delta = wp - flatCur
        local dist = delta.Magnitude
        local glideSpeed = math.max(35, State.cfg.glide_speed or 115)
        local maxStep = glideSpeed * dt

        if mode == "Smart MoveTo" and hum then
            if hum.WalkSpeed < glideSpeed then
                hum.WalkSpeed = math.min(glideSpeed, 140)
            end
            pcall(function() hum:MoveTo(Vector3.new(wp.X, Scanner.getGroundY(wp.X, wp.Z, wp.Y), wp.Z)) end)
            if dist <= 3.5 then
                currentJob.wpIdx = currentJob.wpIdx + 1
            end
        else
            -- Lawnmower Glide: snap instantly across long quadrant gaps (>35 st), then glide smoothly along lanes!
            local snapGap = (currentJob.wpIdx == 1 and dist > 35)
            local nextFoot = (snapGap or dist <= maxStep or dist < 0.2) and wp or (flatCur + delta.Unit * maxStep)
            local lookAhead = wps[math.min(#wps, currentJob.wpIdx + 1)] or (nextFoot + (dist > 0.05 and delta.Unit or Vector3.new(1, 0, 0)) * 4)
            placeAtGround(nextFoot, lookAhead)
            if snapGap or dist <= maxStep + 0.25 then
                currentJob.wpIdx = currentJob.wpIdx + 1
            end
        end

        Compat.setStatus(State, string.format("[SWEEP] %s (%d/%d)", tile.quad, math.min(currentJob.wpIdx, #wps), #wps))

        -- Touch + learned remote support
        if State.cfg.use_touch_aura then
            touchTilesNear(hrp.Position, math.max(10, (State.cfg.aura_radius or 36) * 0.35))
        else
            local touchPart = select(1, getTouchOriginPart()) or hrp
            Compat.fireTouch(touchPart, tile.part)
            if isTileExplicitlyClean(tile) then
                recordCleanedTile()
                currentJob = nil
            end
        end
        pulseSweepRemote(prevPos, hrp.Position, tile)

        Scanner.refreshStats(true)
        F.updateTelemetry()

        -- Canister-Delta intelligence: if >=50% through a multi-lane tile and 0 dust gained (while canister has room), skip empty tile!
        if currentJob and #wps >= 6 and currentJob.wpIdx > math.floor(#wps * 0.55)
            and State.stats.canisterPct < 98
            and State.stats.canisterCur <= currentJob.startCan then
            local k = tile.key or tostring(tile.part)
            visitedTiles[k] = now + 240
            currentJob = nil
        end
    end

    return F
end

return createFarm
