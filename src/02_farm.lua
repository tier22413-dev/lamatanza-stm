--!nonstrict
-- 02_farm.lua - Reworked Serpentine Lawnmower Sweep, Canister-Delta AI & Auto 100% Moon FSM
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createFarm(Compat, State, Scanner)
    local F = {}

    local lastDockScan = 0
    local lastDepositAt = -99
    local lastMoonPoll = 0
    local lastStepClock = 0
    local lastSweepRemotePulse = 0
    local lastDustRescanAt = 0
    local lastDustRescanOrigin = nil
    local lastClickPulseAt = 0
    local activeSweepDesired = false
    local activeAimDir = nil
    local activeAimGroundY = nil
    local moveStuckPos = nil
    local moveStuckAt = 0
    local renderConn = nil
    local cleanTimestamps = {}
    local holdingMouse = false
    local driveKeyDown = { W = false, A = false, S = false, D = false }
    local vehStuckAnchorPos = nil
    local vehStuckAnchorAt = 0
    local vehReverseUntil = 0
    local exploreRingIdx = 0
    local visitedBackdrop = {} -- [BasePart] = expireClock
    local vehUnloading = false
    local vehReachCache = 2.5

    -- Spatial memory & active serpentine / sector pass state
    local visitedTiles = {} -- [tileKey or sectorKey] = expireClock
    local activeQuad = nil
    local currentJob = nil  -- { isSector = bool, sKey = str, minX, maxX, minZ, maxZ, cleanupDone = bool, tile = tile, waypoints = {Vector3}, wpIdx = int, startCan = number }
    local resumeJob = nil   -- saved mid-square job to resume cleanly after selling at IntakePad!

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
        local vm = Compat.getVehiclesModule and Compat.getVehiclesModule() or nil
        if vm and type(vm.clearDriveOverride) == "function" then
            pcall(vm.clearDriveOverride)
        end
        if State.vehCtrl then
            State.vehCtrl.suppressCarve = false
            State.vehCtrl.sharpTurn = false
        end
    end

    local function applyVehicleDrive(throttle, steer)
        local t = math.clamp(throttle or 0, -1, 1)
        local s = math.clamp(steer or 0, -1, 1)
        local vm = Compat.getVehiclesModule and Compat.getVehiclesModule() or nil
        if vm and type(vm.setDriveOverride) == "function" then
            setDriveKey("W", false)
            setDriveKey("A", false)
            setDriveKey("S", false)
            setDriveKey("D", false)
            pcall(vm.setDriveOverride, t, s)
            return
        end
        setDriveKey("W", t > 0)
        setDriveKey("S", t < 0)
        -- Roblox VehicleSeat: D = +steer (Right), A = -steer (Left)
        setDriveKey("D", s > 0.12)
        setDriveKey("A", s < -0.12)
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
        -- Cross product XZ gives signed yaw error where positive = target is to the right (D / +steer), negative = left (A / -steer)
        local crossY = uFwd.X * uDir.Z - uFwd.Z * uDir.X
        local dot = math.clamp(uFwd.X * uDir.X + uFwd.Z * uDir.Z, -1, 1)
        local angle = math.atan2(crossY, dot)
        local steer = math.clamp(angle / 0.65, -1, 1)
        local throttle = (math.abs(angle) > 2.2) and -0.5 or 1
        return throttle, steer, dist
    end

    local function isInsideBuildingCore(x, z)
        return x >= 978 and x <= 1148 and z >= 972 and z <= 1084
    end

    function F.resetVisited()
        table.clear(visitedTiles)
        table.clear(visitedBackdrop)
        currentJob = nil
        resumeJob = nil
        activeQuad = nil
        exploreRingIdx = 0
        lastDepositAt = -99
        vehUnloading = false
        if State.vehCtrl then
            State.vehCtrl.suppressCarve = false
            State.vehCtrl.sharpTurn = false
        end
    end

    function F.shouldTriggerDeposit()
        if not (State.cfg.auto_deposit or State.cfg.auto_100_moon) then return false end
        if (os.clock() - lastDepositAt) < 1.5 then return false end
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        if lp and lp:GetAttribute("SellOnSweep") == true and not State.cfg.deposit_by_kg then
            return false
        end
        if State.stats.isInfiniteBag or State.cfg.deposit_by_kg then
            return State.stats.canisterCur >= (State.cfg.deposit_kg or 100)
        end
        return State.stats.canisterPct >= (State.cfg.deposit_pct or 92)
    end

    local function ensureFreshDust(force)
        if not Scanner.rescanDustQuick then return end
        local ws = Compat.service("Workspace")
        if not ws or not ws:FindFirstChild("DustClient") then return end
        local now = os.clock()
        local _, hrp = Scanner.getRootPart()
        local pos = hrp and hrp.Position or Vector3.zero
        local movedFar = lastDustRescanOrigin and (pos - lastDustRescanOrigin).Magnitude > 80 or false
        if force or movedFar or (now - lastDustRescanAt) >= 6.0 or #Scanner.tiles == 0 then
            lastDustRescanAt = now
            lastDustRescanOrigin = pos
            Scanner.rescanDustQuick()
        end
    end

    -- Groups live DustWedge/DustRect parts into exact 16x16 grid squares (Economy.units.cellStuds = 16 -> earns Tile Bonus!)
    local SECTOR_SIZE = 16
    function F.buildSectorJob(gx, gz, avgY, bMinX, bMaxX, bMinZ, bMaxZ)
        local cMinX = gx * SECTOR_SIZE
        local cMaxX = (gx + 1) * SECTOR_SIZE
        local cMinZ = gz * SECTOR_SIZE
        local cMaxZ = (gz + 1) * SECTOR_SIZE
        -- Lead in/out slightly so the broom head (+3.2 studs ahead) covers the entire dirty box from edge to edge!
        local minX = math.clamp((bMinX or (cMinX + 1.0)) - 1.5, cMinX, cMaxX - 1.0)
        local maxX = math.clamp((bMaxX or (cMaxX - 1.0)) + 1.5, cMinX + 1.0, cMaxX)
        local minZ = math.clamp((bMinZ or (cMinZ + 1.0)) - 1.5, cMinZ, cMaxZ - 1.0)
        local maxZ = math.clamp((bMaxZ or (cMaxZ - 1.0)) + 1.5, cMinZ + 1.0, cMaxZ)
        if maxX < minX + 1 then minX, maxX = cMinX + 0.8, cMaxX - 0.8 end
        if maxZ < minZ + 1 then minZ, maxZ = cMinZ + 0.8, cMaxZ - 0.8 end

        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        local broomW = lp and tonumber(lp:GetAttribute("BroomWidth")) or 1.4
        local laneW = math.clamp(broomW * 0.85, 1.3, 4.6)

        local waypoints = {}
        local spanX = maxX - minX
        local spanZ = maxZ - minZ
        if spanX >= spanZ then
            local rows = math.clamp(math.floor(spanZ / laneW) + 1, 2, 6)
            for r = 0, rows - 1 do
                local z = minZ + (r / math.max(1, rows - 1)) * spanZ
                local leftToRight = (r % 2 == 0)
                local x0 = leftToRight and minX or maxX
                local x1 = leftToRight and maxX or minX
                table.insert(waypoints, Vector3.new(x0, avgY or 2, z))
                table.insert(waypoints, Vector3.new(x1, avgY or 2, z))
            end
        else
            local cols = math.clamp(math.floor(spanX / laneW) + 1, 2, 6)
            for c = 0, cols - 1 do
                local x = minX + (c / math.max(1, cols - 1)) * spanX
                local topToBot = (c % 2 == 0)
                local z0 = topToBot and minZ or maxZ
                local z1 = topToBot and maxZ or minZ
                table.insert(waypoints, Vector3.new(x, avgY or 2, z0))
                table.insert(waypoints, Vector3.new(x, avgY or 2, z1))
            end
        end

        return {
            isSector = true,
            sKey = string.format("S_%d_%d", gx, gz),
            label = string.format("S(%d,%d)", gx, gz),
            gx = gx,
            gz = gz,
            minX = cMinX,
            maxX = cMaxX,
            minZ = cMinZ,
            maxZ = cMaxZ,
            pos = Vector3.new(cMinX + SECTOR_SIZE * 0.5, avgY or 2, cMinZ + SECTOR_SIZE * 0.5),
            waypoints = waypoints,
            wpIdx = 1,
            cleanupDone = false,
            startCan = State.stats.canisterCur,
        }
    end

    local function countLiveDustInBox(minX, maxX, minZ, maxZ)
        local ws = Compat.service("Workspace")
        local dc = ws and ws:FindFirstChild("DustClient")
        local leftover = {}
        local list = dc and dc:GetChildren() or {}
        for _, inst in ipairs(list) do
            if inst and inst:IsA("BasePart") then
                local nm = inst.Name
                if (nm == "DustWedge" or nm == "DustRect") and inst.Transparency < 0.95 then
                    local p = inst.Position
                    if p.Y > -500 and not isInsideBuildingCore(p.X, p.Z) and p.X >= minX - 0.5 and p.X <= maxX + 0.5 and p.Z >= minZ - 0.5 and p.Z <= maxZ + 0.5 then
                        local sz = inst.Size
                        local isWedge = inst:IsA("WedgePart")
                        local sx: number = tonumber(isWedge and sz.Z or sz.X) or 0
                        local sz2: number = tonumber(isWedge and sz.Y or sz.Z) or 0
                        if math.max(sx, sz2) >= 0.7 then
                            table.insert(leftover, Vector3.new(p.X, p.Y, p.Z))
                        end
                    end
                end
            end
        end
        return leftover
    end

    local function pickNextSectorJob()
        local now = os.clock()
        ensureFreshDust(false)
        local _, hrp = Scanner.getRootPart()
        local origin = hrp and hrp.Position or Vector3.new(1040, 0, 1040)

        local buckets = {}
        for _, t in ipairs(Scanner.tiles) do
            if t.part and t.part.Parent then
                local lp = t.part.Position
                if lp.Y > -500 and t.part.Transparency < 0.95 and not isInsideBuildingCore(lp.X, lp.Z) then
                    local gx = math.floor(lp.X / SECTOR_SIZE)
                    local gz = math.floor(lp.Z / SECTOR_SIZE)
                    local sKey = string.format("S_%d_%d", gx, gz)
                    local exp = visitedTiles[sKey]
                    if not exp or exp <= now then
                        local b = buckets[sKey]
                        if not b then
                            b = {
                                gx = gx, gz = gz, sKey = sKey, count = 0, sumY = 0,
                                bMinX = lp.X, bMaxX = lp.X, bMinZ = lp.Z, bMaxZ = lp.Z,
                            }
                            buckets[sKey] = b
                        end
                        b.count = b.count + 1
                        b.sumY = b.sumY + lp.Y
                        if lp.X < b.bMinX then b.bMinX = lp.X end
                        if lp.X > b.bMaxX then b.bMaxX = lp.X end
                        if lp.Z < b.bMinZ then b.bMinZ = lp.Z end
                        if lp.Z > b.bMaxZ then b.bMaxZ = lp.Z end
                    end
                end
            end
        end

        local best = nil
        local bestDist = math.huge
        for _, b in pairs(buckets) do
            local cx = b.gx * SECTOR_SIZE + SECTOR_SIZE * 0.5
            local cz = b.gz * SECTOR_SIZE + SECTOR_SIZE * 0.5
            local dx = cx - origin.X
            local dz = cz - origin.Z
            local d = math.sqrt(dx * dx + dz * dz)
            local scoreDist = d - math.min(b.count, 10) * 1.2
            if scoreDist < bestDist then
                bestDist = scoreDist
                best = b
            end
        end

        if not best then return nil end
        return F.buildSectorJob(best.gx, best.gz, best.sumY / math.max(1, best.count), best.bMinX, best.bMaxX, best.bMinZ, best.bMaxZ)
    end

    -- Coarse 2048x2048 Moon fallback grid (when DustBackdrop & local DustClient are temporarily exhausted)
    local EXPLORE_GRID = {}
    for gx = 240, 1840, 320 do
        for gz = 240, 1840, 320 do
            if not isInsideBuildingCore(gx, gz) then
                table.insert(EXPLORE_GRID, Vector3.new(gx, 8, gz))
            end
        end
    end

    local function findNextDustBackdropPos(originPos)
        local now = os.clock()
        local ws = Compat.service("Workspace")
        local bd = ws and ws:FindFirstChild("DustBackdrop")
        if not bd then return nil, nil end
        local bestPart, bestDist = nil, math.huge
        for _, inst in ipairs(bd:GetChildren()) do
            if inst:IsA("BasePart") and inst.Transparency < 0.95 then
                local p = inst.Position
                if p.Y > -500 and not isInsideBuildingCore(p.X, p.Z) then
                    local exp = visitedBackdrop[inst]
                    if not exp or exp <= now then
                        local d = (p - originPos).Magnitude
                        if d > 40 and d < bestDist then
                            bestDist = d
                            bestPart = inst
                        end
                    end
                end
            end
        end
        if bestPart then
            visitedBackdrop[bestPart] = now + 240
            return bestPart.Position, bestPart
        end
        return nil, nil
    end

    function F.getActiveWaypoint()
        if currentJob and currentJob.waypoints then
            return currentJob.waypoints[currentJob.wpIdx]
        end
        return nil
    end

    function F.releaseHold()
        activeSweepDesired = false
        activeAimDir = nil
        F.releaseDriveKeys()
        if holdingMouse then
            holdingMouse = false
            if type(mouse1release) == "function" then
                pcall(mouse1release)
            end
            pcall(function()
                local vim = Compat.service("VirtualInputManager")
                local ws = Compat.service("Workspace")
                local cam = ws and ws.CurrentCamera
                local vp = cam and cam.ViewportSize
                local cx = vp and (vp.X * 0.5) or 0
                local cy = vp and (vp.Y * 0.5) or 0
                if vim and vim.SendMouseButtonEvent then
                    vim:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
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
        -- Lock pitch smoothly downward (~52 deg, 3.2 studs ahead on ground) so AimOk == true and head aligns tightly with sweep!
        if aimMode == "look" or aimMode == nil then
            local _, hrp = Scanner.getRootPart()
            if hrp then
                local headOrigin = cam.CFrame.Position
                local fwd = (forwardDir and forwardDir.Magnitude > 0.05) and Vector3.new(forwardDir.X, 0, forwardDir.Z).Unit or hrp.CFrame.LookVector
                local flatFwd = Vector3.new(fwd.X, 0, fwd.Z)
                if flatFwd.Magnitude > 0.01 then
                    flatFwd = flatFwd.Unit
                else
                    flatFwd = Vector3.new(0, 0, -1)
                end
                local targetGround = Vector3.new(hrp.Position.X + flatFwd.X * 3.2, (groundY or hrp.Position.Y - 3) - 0.25, hrp.Position.Z + flatFwd.Z * 3.2)
                pcall(function()
                    cam.CFrame = CFrame.lookAt(headOrigin, targetGround)
                end)
            end
        end
    end

    local function pulsePhysicalClickHold()
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        local uis = Compat.service("UserInputService")
        local ws = Compat.service("Workspace")
        local cam = ws and ws.CurrentCamera
        local cursorFree = false
        pcall(function()
            cursorFree = lp and (lp:GetAttribute("CursorFree") == true) or false
        end)
        -- If menu is hidden and cursor was unlocked, re-lock center so Brushes.setSweepGate allows sweeping!
        if cursorFree and not State.cfg.menu_visible and uis then
            pcall(function()
                if Enum and Enum.MouseBehavior then
                    uis.MouseBehavior = Enum.MouseBehavior.LockCenter
                end
            end)
            cursorFree = false
        end
        if cursorFree and State.cfg.menu_visible then
            return
        end
        if type(isrbxactive) == "function" then
            local okAct, rAct = pcall(isrbxactive)
            if okAct and rAct == false then
                return
            end
        end

        local realDown = false
        if uis and uis.IsMouseButtonPressed then
            local okD, resD = pcall(function() return uis:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) end)
            if okD then realDown = (resD == true) end
        end

        local sweepingNow = lp and lp:GetAttribute("Sweeping") == true
        local now = os.clock()
        if (not realDown or (not sweepingNow and (now - lastClickPulseAt) >= 0.45)) and (now - lastClickPulseAt) >= 0.14 then
            lastClickPulseAt = now
            holdingMouse = true
            local vp = cam and cam.ViewportSize
            local cx = vp and (vp.X * 0.5) or 400
            local cy = vp and (vp.Y * 0.5) or 300
            if type(mouse1press) == "function" then
                pcall(mouse1press)
            end
            pcall(function()
                local vim = Compat.service("VirtualInputManager")
                if vim and vim.SendMouseButtonEvent then
                    vim:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
                end
            end)
        end
    end

    -- Keeps camera aimed downward at the floor & LMB pressed at 60fps RenderStepped (never overwritten by CameraScript!)
    local function ensureRenderSteppedKeeper()
        if renderConn then return end
        local rs = Compat.service("RunService")
        if rs and rs.RenderStepped then
            renderConn = rs.RenderStepped:Connect(function()
                if not State.running then
                    if renderConn then
                        pcall(function() renderConn:Disconnect() end)
                        renderConn = nil
                    end
                    return
                end
                if activeSweepDesired and not State.shopBusy and not Scanner.getCurrentVehicleSeat() then
                    if activeAimDir then
                        aimCameraAtDust(activeAimDir, activeAimGroundY)
                    end
                    pulsePhysicalClickHold()
                end
            end)
            Compat.trackConn(State, renderConn)
        end
    end

    local function syncHoldSweep(forwardDir, groundY)
        ensureRenderSteppedKeeper()
        activeSweepDesired = true
        activeAimDir = forwardDir
        activeAimGroundY = groundY
        local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
        pcall(function()
            if lp and lp:GetAttribute("SweepReady") == true then
                lp:SetAttribute("AutoSweepOn", true)
                lp:SetAttribute("SweepToggle", true)
            end
        end)
        aimCameraAtDust(forwardDir, groundY)
        pulsePhysicalClickHold()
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

    -- Selects dirty tile ahead of vehicle/UFO sweep head so wide beams run straight lanes without tight 180 U-turns
    local function pickVehicleTarget(headPos, lookVec, now)
        local fLook = Vector3.new(lookVec.X, 0, lookVec.Z)
        local hasFwd = fLook.Magnitude > 1e-4
        local uFwd = hasFwd and fLook.Unit or Vector3.new(0, 0, -1)

        local bestTile, bestScore, bestDist = nil, math.huge, math.huge
        for _, t in ipairs(Scanner.tiles) do
            if not isTileExplicitlyClean(t) and isTileCandidate(t, now) and not isInsideBuildingCore(t.pos.X, t.pos.Z) then
                local flat = Vector3.new(t.pos.X - headPos.X, 0, t.pos.Z - headPos.Z)
                local d = flat.Magnitude
                local ang = 0
                if hasFwd and d > 0.5 then
                    local dot = math.clamp((flat.X * uFwd.X + flat.Z * uFwd.Z) / d, -1, 1)
                    ang = math.acos(dot)
                end
                local score = d + ang * 26.0
                if score < bestScore then
                    bestScore = score
                    bestTile = t
                    bestDist = d
                end
            end
        end
        return bestTile, bestDist
    end

    local function routeVehicleTarget(fromPos, toPos, isBayZone)
        if not isBayZone and isInsideBuildingCore(toPos.X, toPos.Z) then
            return Vector3.new(toPos.X < 1060 and 955 or 1170, toPos.Y, toPos.Z)
        end
        -- Route around CentralBuilding if heading to East Bays from West/Interior side
        if isBayZone and fromPos.X < 1116 and fromPos.Z >= 968 and fromPos.Z <= 1088 then
            return Vector3.new(1158, toPos.Y, fromPos.Z < 1028 and 956 or 1098)
        end
        return toPos
    end

    local function stepVehicleMode(activeSeat, now)
        F.releaseHold() -- never hold brush LMB while driving
        if not State.cfg.farm_use_vehicle then
            F.releaseDriveKeys()
            Compat.setStatus(State, "[CAR] Manual drive (AutoFarm Vehicle OFF)")
            return
        end

        local vehModel = activeSeat.Parent
        local root = (vehModel and vehModel:IsA("Model") and vehModel.PrimaryPart) or activeSeat
        local isHover = vehModel and vehModel:GetAttribute("Hover") == true
        local hoverState = isHover and vehModel:GetAttribute("HoverState") or nil
        local tag = isHover and "[UFO]" or "[CAR]"

        -- Wait cleanly while UFO rises (UfoRules.RISE_S = 1.25s) or server transfers network ownership (root.Anchored)
        if root.Anchored or hoverState == "rising" or hoverState == "landing" then
            applyVehicleDrive(0, 0)
            vehStuckAnchorPos = root.Position
            vehStuckAnchorAt = now
            if State.vehCtrl then State.vehCtrl.suppressCarve = false end
            Compat.setStatus(State, tag .. " Hovering / syncing...")
            return
        end

        -- Latched unload: stay in UnloadZone until canister actually drains below 1 kg (instead of leaving at threshold edge!)
        local trigUnload = (vehModel and vehModel:GetAttribute("VehicleFull") == true and not State.stats.isInfiniteBag)
            or F.shouldTriggerDeposit()
        if trigUnload then
            vehUnloading = true
        elseif vehUnloading then
            if State.stats.canisterCur <= 1.0 and (not vehModel or vehModel:GetAttribute("VehicleFull") ~= true) then
                vehUnloading = false
            end
        end

        if vehUnloading then
            if State.vehCtrl then
                State.vehCtrl.suppressCarve = true
                State.vehCtrl.sharpTurn = false
            end
            local bayNum = vehModel and tonumber(vehModel:GetAttribute("Bay")) or nil
            local zone = (bayNum and Scanner.bays[bayNum] and Scanner.bays[bayNum].unloadZone) or nil
            if not zone and #Scanner.vehicleUploads > 0 then
                zone = Scanner.vehicleUploads[1].part
            end
            if zone and zone.Parent then
                local navTarget = routeVehicleTarget(root.Position, zone.Position, true)
                local directDist = (Vector3.new(zone.Position.X - root.Position.X, 0, zone.Position.Z - root.Position.Z)).Magnitude
                if directDist <= 9 then
                    applyVehicleDrive(0, 0)
                    vehStuckAnchorPos = root.Position
                    vehStuckAnchorAt = now
                    Compat.setStatus(State, string.format("%s Unloading Bay%s (%.0f kg)...", tag, tostring(bayNum or ""), State.stats.canisterCur))
                else
                    local throttle, steer = F.computeVehicleSteer(root.Position, root.CFrame.LookVector, navTarget)
                    applyVehicleDrive(throttle, steer)
                    Compat.setStatus(State, string.format("%s -> Bay%s Unload (%.0fst)", tag, tostring(bayNum or ""), directDist))
                end
            else
                applyVehicleDrive(0, 0)
                Compat.setStatus(State, tag .. " Full — Bay UnloadZone not found")
            end
            return
        end

        local hrAttr = vehModel and vehModel:GetAttribute("HeadReach")
        if type(hrAttr) == "number" then vehReachCache = hrAttr end
        local headReach = vehReachCache or 2.5
        local headWidth = (vehModel and tonumber(vehModel:GetAttribute("HeadWidth"))) or 10
        local headPos = root.Position + root.CFrame.LookVector * headReach

        ensureFreshDust(false)
        local targetTile, headDist = pickVehicleTarget(headPos, root.CFrame.LookVector, now)
        if not targetTile then
            ensureFreshDust(true)
            targetTile, headDist = pickVehicleTarget(headPos, root.CFrame.LookVector, now)
        end

        local driveTargetPos = targetTile and targetTile.pos or nil
        if not driveTargetPos then
            driveTargetPos = select(1, findNextDustBackdropPos(root.Position))
        end
        if not driveTargetPos then
            exploreRingIdx = (exploreRingIdx % #EXPLORE_GRID) + 1
            driveTargetPos = EXPLORE_GRID[exploreRingIdx]
        end
        driveTargetPos = routeVehicleTarget(root.Position, driveTargetPos, false)

        -- Turbo transit across empty floor / DustBackdrop jumps vs Safe Sweep speed when actively over dirt!
        local onDirtyPatch = targetTile ~= nil and headDist <= 42
        if State.vehCtrl then
            State.vehCtrl.suppressCarve = not onDirtyPatch
        end

        -- Stuck recovery (paused while stopped/handover/hovering; backs up & turns away cleanly)
        if not vehStuckAnchorPos or (root.Position - vehStuckAnchorPos).Magnitude > 1.8 then
            vehStuckAnchorPos = root.Position
            vehStuckAnchorAt = now
        elseif (now - vehStuckAnchorAt) > 2.2 then
            vehReverseUntil = now + 0.65
            vehStuckAnchorAt = now
        end

        if now < vehReverseUntil then
            applyVehicleDrive(-1, 1)
            Compat.setStatus(State, tag .. " Reversing / unstuck...")
            return
        end

        local throttle, steer, dist = F.computeVehicleSteer(root.Position, root.CFrame.LookVector, driveTargetPos)
        if State.vehCtrl then
            State.vehCtrl.sharpTurn = math.abs(steer) > 0.45
        end
        applyVehicleDrive(throttle, steer)

        local modeLabel = onDirtyPatch and "Sweeping" or "Turbo"
        Compat.setStatus(State, string.format("%s %s %s (%.0fst)", tag, modeLabel, targetTile and targetTile.quad or "Moon", headDist < math.huge and headDist or dist))

        if targetTile and (isTileExplicitlyClean(targetTile) or headDist <= math.max(4.5, headWidth * 0.42)) then
            local k = targetTile.key or tostring(targetTile.part)
            visitedTiles[k] = now + 45
        end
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
        if not State.running or State.shopBusy then return end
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

        -- Vehicle / UFO AutoFarm (drives via Vehicles.setDriveOverride, keeps Anti-Eject locked across ticks)
        local activeSeat = Scanner.getCurrentVehicleSeat()
        if activeSeat then
            stepVehicleMode(activeSeat, now)
            return
        elseif State.cfg.farm_use_vehicle and State.seatLocked then
            -- Re-seating in progress via Anti-Eject: NEVER run foot teleports during 1-frame drop!
            F.releaseHold()
            return
        else
            vehUnloading = false
            F.releaseDriveKeys()
            -- Auto-Enter highest-tier unlocked Bay Vehicle on foot when enabled
            if State.cfg.auto_enter_vehicle and State.cfg.farm_use_vehicle then
                local ws = Compat.service("Workspace")
                local vf = ws and ws:FindFirstChild("Vehicles")
                if vf then
                    local lp = Compat.service("Players") and Compat.service("Players").LocalPlayer
                    local myId = lp and lp.UserId or -1
                    local bestDs, bestTier = nil, -1
                    for _, vm in ipairs(vf:GetChildren()) do
                        local drv = tonumber(vm:GetAttribute("Driver")) or 0
                        if drv == 0 or drv == myId then
                            local ds = vm:FindFirstChild("DriverSeat") or vm:FindFirstChildWhichIsA("VehicleSeat", true)
                            if ds and ds:IsA("VehicleSeat") and not ds.Occupant then
                                local tier = tonumber(vm:GetAttribute("Tier")) or 0
                                if tier > bestTier then
                                    bestTier = tier
                                    bestDs = ds
                                end
                            end
                        end
                    end
                    if bestDs then
                        local _, hrp0, hum0 = Scanner.getRootPart()
                        if hrp0 and hum0 then
                            F.releaseHold()
                            hrp0.CFrame = bestDs.CFrame
                            pcall(function()
                                hrp0.AssemblyLinearVelocity = Vector3.zero
                                hrp0.AssemblyAngularVelocity = Vector3.zero
                                bestDs.Disabled = false
                                hum0.Jump = false
                                bestDs:Sit(hum0)
                            end)
                            return
                        end
                    end
                end
            end
        end

        -- Deposit check -> Save exact half-finished sector/tile -> Sell @ IntakePad -> ONLY upgrade if auto_upgrade == true -> Resume EXACT spot!
        if F.shouldTriggerDeposit() then
            if currentJob then
                resumeJob = currentJob
            end
            F.forceDepositNow()
            if State.cfg.auto_upgrade and Shop then
                Compat.setStatus(State, "[FSM] Upgrading (Sequential)...")
                pcall(Shop.buyUpgradesStep)
            end
            -- Restore half-finished square/tile & warp cleanly to the exact saved waypoint!
            if resumeJob and resumeJob.waypoints and resumeJob.wpIdx <= #resumeJob.waypoints then
                currentJob = resumeJob
                resumeJob = nil
                local wpBack = currentJob.waypoints[currentJob.wpIdx]
                if wpBack then
                    F.releaseHold()
                    placeAtGround(wpBack, currentJob.waypoints[currentJob.wpIdx + 1] or (wpBack + Vector3.new(1, 0, 0)), false)
                    Compat.setStatus(State, string.format("[RESUME] %s (%d/%d)", currentJob.label or "Sector", currentJob.wpIdx, #currentJob.waypoints))
                end
            else
                resumeJob = nil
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

        local ws = Compat.service("Workspace")
        local useSectorMode = (State.cfg.sector_farm == true) and (ws ~= nil and ws:FindFirstChild("DustClient") ~= nil)

        -- Validate / finish active job
        if currentJob then
            if currentJob.isSector then
                if currentJob.wpIdx > #currentJob.waypoints then
                    -- Before leaving a 16x16 square, verify if any leftover dust wedges remain inside it!
                    local leftover = not currentJob.cleanupDone and countLiveDustInBox(currentJob.minX, currentJob.maxX, currentJob.minZ, currentJob.maxZ) or {}
                    if #leftover > 0 and #leftover <= 18 then
                        currentJob.cleanupDone = true
                        for _, lv in ipairs(leftover) do
                            table.insert(currentJob.waypoints, lv + Vector3.new(-1.5, 0, 0))
                            table.insert(currentJob.waypoints, lv + Vector3.new(1.5, 0, 0))
                        end
                    else
                        -- Mark completed (or unreachable 0-gain) sector for 5 minutes so we never run in circles!
                        visitedTiles[currentJob.sKey] = now + 300
                        recordCleanedTile()
                        currentJob = nil
                    end
                end
            else
                if not currentJob.tile or isTileExplicitlyClean(currentJob.tile) or currentJob.wpIdx > #currentJob.waypoints then
                    if currentJob.tile then
                        local k = currentJob.tile.key or tostring(currentJob.tile.part)
                        visitedTiles[k] = now + 60
                        recordCleanedTile()
                    end
                    currentJob = nil
                end
            end
        end

        if not currentJob then
            if useSectorMode then
                currentJob = pickNextSectorJob()
                if not currentJob then
                    ensureFreshDust(true)
                    currentJob = pickNextSectorJob()
                end
                if not currentJob then
                    -- Local DustClient is clean! Jump straight to nearest dirty Workspace.DustBackdrop chunk or systematic Moon grid!
                    F.releaseHold()
                    local bdPos = select(1, findNextDustBackdropPos(hrp.Position))
                    if not bdPos then
                        exploreRingIdx = (exploreRingIdx % #EXPLORE_GRID) + 1
                        bdPos = EXPLORE_GRID[exploreRingIdx]
                        if exploreRingIdx == 1 and State.stats.cleanPct < 99.5 then
                            -- Full moon pass wrapped cleanly — unlock older sector cooldowns ONLY after scanning whole grid
                            table.clear(visitedTiles)
                            table.clear(visitedBackdrop)
                        end
                    end
                    placeAtGround(bdPos, Vector3.new(1040, 5, 1040), false)
                    -- Wait up to 0.75s polling for DustPartsRenderer to stream detailed DustWedge/DustRect chunks!
                    for _ = 1, 5 do
                        task.wait(0.15)
                        if not State.running then return end
                        ensureFreshDust(true)
                        currentJob = pickNextSectorJob()
                        if currentJob then break end
                    end
                    if not currentJob then
                        Compat.setStatus(State, string.format("[EXPLORE] Moving to Moon sector (%d)...", exploreRingIdx))
                        return
                    end
                end
            else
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
                    label = nextTile.quad,
                    waypoints = buildTileWaypoints(nextTile),
                    wpIdx = 1,
                    startCan = State.stats.canisterCur,
                }
            end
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

        -- Only release & warp across genuine gaps (> 36 studs) so walking inside each square stays silky smooth!
        if currentJob.wpIdx == 1 and dist > 36 then
            F.releaseHold()
            local lookInit = wps[2] or (wp + Vector3.new(1, 0, 0) * 4)
            placeAtGround(wp, lookInit, false)
            moveStuckPos = wp
            moveStuckAt = now
            currentJob.wpIdx = math.min(#wps, 2)
            Compat.setStatus(State, string.format("[WARP] %s -> dust", currentJob.label or (tile and tile.quad or "Sector")))
            return
        end

        -- Engage RenderStepped floor aim & self-healing LMB click keeper
        local gyAim = Scanner.getGroundY(wp.X, wp.Z, wp.Y)
        local travelDir = dist > 0.05 and delta.Unit or hrp.CFrame.LookVector
        syncHoldSweep(travelDir, gyAim)

        -- Inside 16x16 Sectors (or Smart MoveTo): RUN smoothly with Humanoid:MoveTo (zero 180° CFrame snapping, zero drift!)
        local useSmoothWalk = (hum ~= nil) and (mode == "Smart MoveTo" or (currentJob.isSector and hum.MoveTo ~= nil))
        if useSmoothWalk and hum then
            local targetSpd = math.clamp(glideSpeed, 40, 125)
            if hum.WalkSpeed < targetSpd then
                hum.WalkSpeed = targetSpd
            end
            local dest = Vector3.new(wp.X, gyAim, wp.Z)
            pcall(function() hum:MoveTo(dest) end)
            if not moveStuckPos or (prevPos - moveStuckPos).Magnitude > 1.2 then
                moveStuckPos = prevPos
                moveStuckAt = now
            elseif (now - moveStuckAt) > 1.25 then
                -- Unstick over crater edge without spinning camera
                local stepPos = (dist <= maxStep) and wp or (flatCur + delta.Unit * math.min(maxStep, 8))
                placeAtGround(stepPos, wp + travelDir * 4, false)
                moveStuckAt = now
            end
            if dist <= 2.6 then
                currentJob.wpIdx = currentJob.wpIdx + 1
                moveStuckPos = nil
            end
        else
            local nextFoot = (dist <= maxStep or dist < 0.2) and wp or (flatCur + delta.Unit * maxStep)
            local lookAhead = wps[math.min(#wps, currentJob.wpIdx + 1)] or (nextFoot + (dist > 0.05 and delta.Unit or Vector3.new(1, 0, 0)) * 4)
            placeAtGround(nextFoot, lookAhead, false)
            if dist <= maxStep + 0.25 then
                currentJob.wpIdx = currentJob.wpIdx + 1
            end
        end

        Compat.setStatus(State, string.format("[SWEEP] %s (%d/%d)", currentJob.label or (tile and tile.quad or "Sector"), math.min(currentJob.wpIdx, #wps), #wps))

        -- Touch + learned remote support (generic / tile mode)
        if tile then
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
        end
        pulseSweepRemote(prevPos, hrp.Position, tile)

        Scanner.refreshStats(true)
        F.updateTelemetry()

        -- Canister-Delta intelligence (non-sector single-tile fallback only — sector mode completes full 16x16 square!)
        if not currentJob or currentJob.isSector then return end
        if #wps >= 6 and currentJob.wpIdx > math.floor(#wps * 0.55)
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
