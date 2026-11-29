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
    local driveKeyDown = { W = false, A = false, S = false, D = false }
    local vehStuckAnchorPos = nil
    local vehStuckAnchorAt = 0
    local vehReverseUntil = 0

    -- Spatial memory & active serpentine pass state
    local visitedTiles = {} -- [tileKey] = expireClock
    local activeQuad = nil
    local currentJob = nil  -- { tile = tile, waypoints = {Vector3}, wpIdx = int, startCan = number }

    local VK_MAP = { W = 0x57, A = 0x41, S = 0x53, D = 0x44 }
    local function setDriveKey(letter, down)
        if driveKeyDown[letter] == down then return end
        driveKeyDown[letter] = down
        local vk = VK_MAP[letter]
        local env = Compat.getEnv()
        local kp = env and env.keypress or nil
        local kr = env and env.keyrelease or nil
        if down and type(kp) == "function" and vk then
            pcall(kp, vk)
        elseif not down and type(kr) == "function" and vk then
            pcall(kr, vk)
        else
            pcall(function()
                local vim = Compat.service("VirtualInputManager")
                local kc = Enum and Enum.KeyCode and Enum.KeyCode[letter]
                if vim and vim.SendKeyEvent and kc then
                    vim:SendKeyEvent(down, kc, false, game)
                end
            end)
        end
    end

    function F.releaseDriveKeys()
        setDriveKey("W", false)
        setDriveKey("A", false)
        setDriveKey("S", false)
        setDriveKey("D", false)
    end

    -- Pure math helper: computes (throttle, steer) from vehicle pos/lookVector -> targetPos
    function F.computeVehicleSteer(rootPos, lookVec, targetPos)
        local flatTo = Vector3.new(targetPos.X - rootPos.X, 0, targetPos.Z - rootPos.Z)
        local dist = flatTo.Magnitude
        if dist < 2.0 then
            return 0, 0, dist
        end
        local fLook = Vector3.new(lookVec.X, 0, lookVec.Z)
        if fLook.Magnitude < 1e-4 then
            return 1, 0, dist
        end
        local uDir = flatTo.Unit
        local uFwd = fLook.Unit
        -- Right-handed yaw error: cross.Y = fwd.Z * target.X - fwd.X * target.Z (positive = steer left / A, negative = steer right / D; Roblox LookVector uses -Z forward)
        local crossY = uFwd.X * uDir.Z - uFwd.Z * uDir.X
        local dot = math.clamp(uFwd.X * uDir.X + uFwd.Z * uDir.Z, -1, 1)
        local angle = math.atan2(crossY, dot)
        local steer = math.clamp(angle / 0.65, -1, 1)
        local throttle = (math.abs(angle) > 2.2) and -0.5 or 1
        return throttle, steer, dist
    end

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
        F.releaseDriveKeys()
        if holdingMouse then
            holdingMouse = false
            if type(mouse1release) == "function" then
                pcall(mouse1release)
            end
            pcall(function()
                local vim = Compat.service("VirtualInputManager")
                if vim and vim.SendMouseButtonEvent then
                    vim:SendMouseButtonEvent(0, 0, 0, false, game, 0)
                end
            end)
        end
        pcall(function()
            local lp = Compat.service("Players").LocalPlayer
            if lp and lp:GetAttribute("AutoSweepOn") == true then
                lp:SetAttribute("AutoSweepOn", false)
                lp:SetAttribute("SweepToggle", false)
            end
        end)
    end

    local function aimCameraAtDust(forwardDir, groundY)
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        local ws = Compat.service("Workspace")
        local cam = ws and ws.CurrentCamera
        if not cam or not CFrame.lookAt then return end
        local aimMode = lp and lp:GetAttribute("AimMode")
        -- ClientSystems.Dust L1806 blocks sweeping whenever AimMode == "look" and AimOk == false!
        -- Aim steadily 5.5 studs ahead on the ground (~40 deg pitch) so ALL brush sizes get AimOk=true without -89 deg flipping!
        if aimMode == "look" or aimMode == nil then
            local _, hrp = Scanner.getRootPart()
            if hrp then
                local headOrigin = cam.CFrame.Position
                local fwd = (forwardDir and forwardDir.Magnitude > 0.05) and Vector3.new(forwardDir.X, 0, forwardDir.Z).Unit or Vector3.new(0, 0, -1)
                local targetGround = Vector3.new(hrp.Position.X + fwd.X * 5.5, (groundY or hrp.Position.Y - 3) - 0.1, hrp.Position.Z + fwd.Z * 5.5)
                pcall(function()
                    cam.CFrame = CFrame.lookAt(headOrigin, targetGround)
                end)
            end
        end
    end

    local function syncHoldSweep(forwardDir, groundY)
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        pcall(function()
            if lp and lp:GetAttribute("SweepReady") == true then
                lp:SetAttribute("AutoSweepOn", true)
                lp:SetAttribute("SweepToggle", true)
            end
        end)
        if forwardDir then
            aimCameraAtDust(forwardDir, groundY)
        end
        local cursorFree = false
        pcall(function()
            cursorFree = lp and (lp:GetAttribute("CursorFree") == true) or false
        end)
        if cursorFree and State.cfg.menu_visible then
            if holdingMouse then
                F.releaseHold()
            end
            return
        end
        local active = true
        if type(isrbxactive) == "function" then
            local ok, r = pcall(isrbxactive)
            if ok then active = (r == true) end
        end
        if active and not holdingMouse then
            holdingMouse = true
            if type(mouse1press) == "function" then
                pcall(mouse1press)
            else
                pcall(function()
                    local vim = Compat.service("VirtualInputManager")
                    if vim and vim.SendMouseButtonEvent then
                        vim:SendMouseButtonEvent(0, 0, 0, true, game, 0)
                    end
                end)
            end
        elseif not active and holdingMouse then
            holdingMouse = false
            if type(mouse1release) == "function" then
                pcall(mouse1release)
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

    local function placeAtGround(worldPos, lookTarget, exactY)
        local mover = getMoverTarget()
        if not mover then return false end
        local standH = Scanner.getCurrentVehicleSeat() and 3.2 or Scanner.getStandingHeight()
        local extraH = exactY and 0 or (State.cfg.hover_height or 0)
        local gy = exactY and worldPos.Y or Scanner.getGroundY(worldPos.X, worldPos.Z, worldPos.Y)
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

        -- Never call model:PivotTo on a Sweep The Moon vehicle because driven wheels are anchored by ClientSystems.Vehicles!
        if not Scanner.getCurrentVehicleSeat() then
            mover.CFrame = cf
            pcall(function()
                mover.AssemblyLinearVelocity = Vector3.zero
                mover.AssemblyAngularVelocity = Vector3.zero
            end)
        end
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
        -- DustPartsRenderer parks cleaned DustWedge/DustRect pieces at Y = -20000!
        local py = tile.part.Position and tile.part.Position.Y or 0
        if py < -500 then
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

    -- Builds serpentine lawnmower waypoints across a tile's X/Z footprint, scaled to active Brush Width
    local function buildTileWaypoints(tile)
        local cx, cz = tile.pos.X, tile.pos.Z
        local topY = tile.topY or tile.pos.Y
        local sx = math.clamp(tile.sizeX or 6, 3, 64)
        local sz = math.clamp(tile.sizeZ or 6, 3, 64)
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        local broomW = lp and tonumber(lp:GetAttribute("BroomWidth")) or nil
        local laneW = broomW and math.clamp(broomW * 0.85, 1.8, 5.2) or math.max(2.0, State.cfg.lane_width or 4.5)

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
        if #Scanner.deposits == 0 and #Scanner.vehicleUploads == 0 and not State.learned.depositRemote then
            Scanner.scanWorkspace(false)
        end
        local _, hrp = Scanner.getRootPart()
        if not hrp then return false end
        local savedPos = hrp.Position
        local seated = Scanner.getCurrentVehicleSeat() ~= nil
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer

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

        Compat.setStatus(State, seated and "[DEPOSIT] Drive into Bay UnloadZone..." or "[DEPOSIT] Selling @ IntakePad...")
        -- Always release sweep before warping so Dust never triggers StrokeRefused_drift!
        F.releaseHold()
        Scanner.refreshStats(true)
        local startCan = State.stats.canisterCur
        local startMoney = State.stats.cash
        local startDeposits = lp and tonumber(lp:GetAttribute("Deposits")) or 0

        if not seated and best and best.part then
            local padPos = best.part.Position
            -- Look straight into CentralBuilding centre (1040, 1040) so character stands squarely inside IntakeZone
            local centerLook = Vector3.new(1040, padPos.Y, 1040)
            local dirToCenter = (centerLook - Vector3.new(padPos.X, padPos.Y, padPos.Z))
            local inward = dirToCenter.Magnitude > 0.1 and dirToCenter.Unit or Vector3.new(0, 0, 1)
            -- Stand cleanly on IntakePad Y (or floor level 0.2) — NEVER raycast onto roof!
            local standTarget = Vector3.new(padPos.X, padPos.Y, padPos.Z) + inward * 0.6
            placeAtGround(standTarget, centerLook, true)

            local touchPart = select(1, getTouchOriginPart()) or hrp
            Compat.fireTouch(touchPart, best.part)
            Compat.fireTouch(hrp, best.part)
            local siblingZone = best.part.Parent and best.part.Parent:FindFirstChild("IntakeZone")
            if siblingZone and siblingZone:IsA("BasePart") then
                Compat.fireTouch(hrp, siblingZone)
            end
            if best.prompt then Compat.firePrompt(best.prompt) end
            if best.click then Compat.fireClick(best.click) end
        end

        local depRem = State.learned.depositRemote
        if depRem and depRem ~= Scanner.stmRemotes.emptyOutSet then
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

        -- RS.Economy.payInSeconds = 4.0s! Wait calmly on pad until canister drains cleanly (do NOT bounce every 0.1s!)
        local waitS = math.max(0.1, math.max(State.cfg.deposit_hold_ms or 2400, 5200) / 1000)
        -- In fast mock tests (< 500ms configured), respect short test wait
        if (State.cfg.deposit_hold_ms or 2400) < 500 then
            waitS = State.cfg.deposit_hold_ms / 1000
        end
        local deadline = os.clock() + waitS
        local stepIdx = 0
        while os.clock() < deadline and State.running do
            Scanner.refreshStats(true)
            local curDep = lp and tonumber(lp:GetAttribute("Deposits")) or 0
            if (State.stats.canisterMax > 0 and State.stats.canisterCur <= 0.1)
                or State.stats.canisterPct < 1
                or (startCan > 0 and curDep > startDeposits and State.stats.canisterCur <= 0.5) then
                break
            end
            stepIdx = stepIdx + 1
            -- Gentle nudge inward only if still stuck after ~1.2s
            if not seated and best and best.part and best.part.Parent and (stepIdx % 6 == 0) then
                local padPos = best.part.Position
                local centerLook = Vector3.new(1040, padPos.Y, 1040)
                local dirToCenter = (centerLook - Vector3.new(padPos.X, padPos.Y, padPos.Z))
                local inward = dirToCenter.Magnitude > 0.1 and dirToCenter.Unit or Vector3.new(0, 0, 1)
                local alt = (stepIdx % 12 == 0) and 0.2 or 1.4
                placeAtGround(Vector3.new(padPos.X, padPos.Y, padPos.Z) + inward * alt, centerLook, true)
                Compat.fireTouch(hrp, best.part)
            end
            task.wait(0.18)
        end

        Scanner.refreshStats(true)
        local soldAny = (State.stats.canisterCur < startCan) or (State.stats.cash > startMoney)
            or ((lp and tonumber(lp:GetAttribute("Deposits")) or 0) > startDeposits)
        lastDepositAt = os.clock()
        if soldAny or startCan <= 0 then
            State.stats.depositsCount = State.stats.depositsCount + 1
        end
        if State.cfg.return_after_sell and not seated then
            placeAtGround(savedPos, savedPos + Vector3.new(1, 0, 0), false)
        end
        Compat.setStatus(State, soldAny and "Sold dust cleanly!" or "Returned from pad")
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

        if (master or State.cfg.auto_sweep) and State.cfg.auto_collect_shards and #Scanner.specials > 0 and not Scanner.getCurrentVehicleSeat() then
            F.collectShardsNow()
        end

        if (State.cfg.auto_empty_docks or master) and #Scanner.docks > 0 and (now - lastDockScan) >= math.max(2, State.cfg.dock_interval_s) and not Scanner.getCurrentVehicleSeat() then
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

        -- Vehicle AutoFarm (drives autonomously with calibrated speed/accel/turn, unloads at Bay, 0 ejects!)
        local activeSeat = Scanner.getCurrentVehicleSeat()
        if activeSeat then
            F.releaseHold() -- never hold LMB while driving
            if not State.cfg.farm_use_vehicle then
                F.releaseDriveKeys()
                Compat.setStatus(State, "[CAR] Manual drive (AutoFarm Vehicle OFF)")
                return
            end
            local vehModel = activeSeat.Parent
            local root = (vehModel and vehModel:IsA("Model") and vehModel.PrimaryPart) or activeSeat
            local needUnload = (State.cfg.auto_deposit or master) and (
                (vehModel and vehModel:GetAttribute("VehicleFull") == true)
                or State.stats.canisterPct >= (State.cfg.deposit_pct or 92)
            )
            local bayNum = vehModel and tonumber(vehModel:GetAttribute("Bay")) or nil

            if needUnload then
                local zone = (bayNum and Scanner.bays[bayNum] and Scanner.bays[bayNum].unloadZone) or nil
                if not zone and #Scanner.vehicleUploads > 0 then
                    zone = Scanner.vehicleUploads[1].part
                end
                if zone and zone.Parent then
                    local throttle, steer, dist = F.computeVehicleSteer(root.Position, root.CFrame.LookVector, zone.Position)
                    if dist <= 10 then
                        F.releaseDriveKeys()
                        Compat.setStatus(State, string.format("[CAR] Unloading Bay%s (%.0f%%)...", tostring(bayNum or ""), State.stats.canisterPct))
                    else
                        setDriveKey("W", throttle > 0)
                        setDriveKey("S", throttle < 0)
                        setDriveKey("A", steer > 0.14)
                        setDriveKey("D", steer < -0.14)
                        Compat.setStatus(State, string.format("[CAR] Driving -> Bay%s Unload (%.0fst)", tostring(bayNum or ""), dist))
                    end
                else
                    F.releaseDriveKeys()
                    Compat.setStatus(State, "[CAR] Full — Bay UnloadZone not found")
                end
                return
            end

            -- Auto-drive toward nearest active DustWedge/DustRect target
            local targetTile = pickNextTile()
            if not targetTile then
                Scanner.scanWorkspace(false)
                targetTile = pickNextTile()
            end
            if not targetTile then
                F.releaseDriveKeys()
                Compat.setStatus(State, "[CAR] Scanning active dust...")
                return
            end

            -- Check stuck recovery (if < 1.5 studs moved in 2.2s while driving)
            if not vehStuckAnchorPos or (root.Position - vehStuckAnchorPos).Magnitude > 1.8 then
                vehStuckAnchorPos = root.Position
                vehStuckAnchorAt = now
            elseif (now - vehStuckAnchorAt) > 2.2 then
                vehReverseUntil = now + 0.65
                vehStuckAnchorAt = now
            end

            if now < vehReverseUntil then
                setDriveKey("W", false)
                setDriveKey("S", true)
                setDriveKey("A", true)
                setDriveKey("D", false)
                Compat.setStatus(State, "[CAR] Reversing / unstuck...")
                return
            end

            local throttle, steer, dist = F.computeVehicleSteer(root.Position, root.CFrame.LookVector, targetTile.pos)
            setDriveKey("W", throttle > 0)
            setDriveKey("S", throttle < 0)
            setDriveKey("A", steer > 0.14)
            setDriveKey("D", steer < -0.14)
            Compat.setStatus(State, string.format("[CAR] Sweeping %s (%.0fst)", targetTile.quad, dist))
            if dist <= 12 then
                local k = targetTile.key or tostring(targetTile.part)
                visitedTiles[k] = now + 10
            end
            return
        else
            F.releaseDriveKeys()
            -- Optional Auto-Enter unlocked Bay Vehicle on foot when farm_use_vehicle & auto_enter_vehicle are ON
            if (State.cfg.auto_enter_vehicle) and State.cfg.farm_use_vehicle then
                local ws = Compat.service("Workspace")
                local vf = ws and ws:FindFirstChild("Vehicles")
                if vf then
                    for _, vm in ipairs(vf:GetChildren()) do
                        local ds = vm:FindFirstChild("DriverSeat")
                        if ds and ds:IsA("VehicleSeat") and not ds.Occupant then
                            local _, hrp0, hum0 = Scanner.getRootPart()
                            if hrp0 and hum0 then
                                F.releaseHold()
                                hrp0.CFrame = ds.CFrame * CFrame.new(0, 2, 0)
                                pcall(function() ds:Sit(hum0) end)
                                return
                            end
                        end
                    end
                end
            end
        end

        -- Deposit check -> Sell @ IntakePad -> Sequential Upgrade -> Return
        local shouldDeposit = (State.cfg.auto_deposit or master)
            and State.stats.canisterPct >= (State.cfg.deposit_pct or 92)
            and (os.clock() - lastDepositAt) >= 1.5
        if shouldDeposit then
            F.forceDepositNow()
            if (master or State.cfg.auto_upgrade) and Shop then
                Compat.setStatus(State, "[FSM] Upgrading (Sequential)...")
                pcall(Shop.buyUpgradesStep)
            end
            return
        end

        local _, hrp, hum = Scanner.getRootPart()
        if not hrp then
            Compat.setStatus(State, "Waiting for character...")
            return
        end

        local tool = F.ensureBestTool()
        if tool then
            pcall(function() tool:Activate() end)
        end

        local mode = State.cfg.sweep_mode
        if mode == "Radius Aura" then
            syncHoldSweep(hrp.CFrame.LookVector, hrp.Position.Y - 3)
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
                visitedTiles[k] = now + 15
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
        -- Keep per-frame step within STROKE_MAX_SEGMENT so server never fires StrokeRefused_drift!
        local glideSpeed = math.max(35, State.cfg.glide_speed or 115)
        local maxStep = math.min(glideSpeed * dt, 10)

        -- Only release & warp across genuine gaps (> 45 studs) so Brush stays held smoothly across neighboring wedges!
        if currentJob.wpIdx == 1 and dist > 45 then
            F.releaseHold()
            local lookInit = wps[2] or (wp + Vector3.new(1, 0, 0) * 4)
            placeAtGround(wp, lookInit, false)
            currentJob.wpIdx = math.min(#wps, 2)
            Compat.setStatus(State, string.format("[WARP] %s -> dust", tile.quad))
            return
        end

        -- Engage brush & aim 5.5 studs ahead along movement direction (works smoothly for ALL brushes 0.3..5.7w!)
        local gyAim = Scanner.getGroundY(wp.X, wp.Z, wp.Y)
        local travelDir = dist > 0.05 and delta.Unit or hrp.CFrame.LookVector
        syncHoldSweep(travelDir, gyAim)

        if mode == "Smart MoveTo" and hum then
            if hum.WalkSpeed < glideSpeed then
                hum.WalkSpeed = math.min(glideSpeed, 140)
            end
            pcall(function() hum:MoveTo(Vector3.new(wp.X, gyAim, wp.Z)) end)
            if dist <= 3.5 then
                currentJob.wpIdx = currentJob.wpIdx + 1
            end
        else
            local nextFoot = (dist <= maxStep or dist < 0.2) and wp or (flatCur + delta.Unit * maxStep)
            local lookAhead = wps[math.min(#wps, currentJob.wpIdx + 1)] or (nextFoot + (dist > 0.05 and delta.Unit or Vector3.new(1, 0, 0)) * 4)
            placeAtGround(nextFoot, lookAhead, false)
            if dist <= maxStep + 0.25 then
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
            visitedTiles[k] = now + 20
            currentJob = nil
        end
    end

    return F
end

return createFarm
