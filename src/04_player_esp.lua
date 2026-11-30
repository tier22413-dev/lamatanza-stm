--!nonstrict
-- 04_player_esp.lua - Movement, Rover Boost, Anti-AFK, Teleports & DrawingImmediate ESP
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createPlayerEsp(Compat, State, Scanner)
    local Workspace    = Compat.service("Workspace")
    local Players      = Compat.service("Players")
    local UIS          = Compat.service("UserInputService")
    local VirtualUser  = nil
    pcall(function() VirtualUser = Compat.service("VirtualUser") end)

    local PE = {}
    local noclipModified = {}
    local paintConn = nil
    local fallbackDrawings = {}
    local billboardPool = {}
    local espGui = nil
    local boundHumanoid = nil
    local speedSignalConn = nil
    local settingSpeedGuard = false
    local lastSeat = nil
    local intentionalExitUntil = 0
    local spaceHeldSince = nil
    local debtBackoffUntil = 0
    local seatNoclipParts = {}
    local boundSeatHum = nil
    local seatJumpConn = nil
    local seatSeatedConn = nil
    local vehicleOrigAttrs = {} -- [Model] = { Speed = num, Accel = num, TurnRate = num, Reverse = num, HeadReach = num }

    local function setSeatedCharNoclip(char, active)
        if active and char then
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA("BasePart") and p.CanCollide then
                    seatNoclipParts[p] = true
                    pcall(function() p.CanCollide = false end)
                end
            end
        elseif next(seatNoclipParts) ~= nil then
            for p, _ in pairs(seatNoclipParts) do
                if p and p.Parent then
                    pcall(function() p.CanCollide = true end)
                end
            end
            table.clear(seatNoclipParts)
        end
    end

    local function setJumpStatesLocked(hum, locked)
        if not hum then return end
        pcall(function()
            if Enum and Enum.HumanoidStateType then
                local st = Enum.HumanoidStateType
                hum:SetStateEnabled(st.Jumping, not locked)
                hum:SetStateEnabled(st.FallingDown, not locked)
                hum:SetStateEnabled(st.Ragdoll, not locked)
                hum:SetStateEnabled(st.GettingUp, not locked)
                hum:SetStateEnabled(st.PlatformStanding, not locked)
            end
            if locked then
                hum.Jump = false
            end
        end)
    end

    local function forceReseat(hrp, hum, seat)
        if not hrp or not hum or not seat or not seat.Parent then return false end
        setJumpStatesLocked(hum, true)
        pcall(function()
            seat.Disabled = false
            hrp.CFrame = seat.CFrame
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
            hum.Jump = false
            seat:Sit(hum)
        end)
        return true
    end

    local function ensureSeatHooks(hum)
        if hum == boundSeatHum then return end
        if seatJumpConn then
            pcall(function() seatJumpConn:Disconnect() end)
            seatJumpConn = nil
        end
        if seatSeatedConn then
            pcall(function() seatSeatedConn:Disconnect() end)
            seatSeatedConn = nil
        end
        boundSeatHum = hum
        if hum and type(hum.GetPropertyChangedSignal) == "function" then
            local okJ, sigJ = pcall(function() return hum:GetPropertyChangedSignal("Jump") end)
            if okJ and sigJ then
                seatJumpConn = sigJ:Connect(function()
                    if not State.running or not State.cfg.vehicle_anti_eject then return end
                    if lastSeat and os.clock() > intentionalExitUntil and not spaceHeldSince and hum.Jump then
                        setJumpStatesLocked(hum, true)
                    end
                end)
                Compat.trackConn(State, seatJumpConn)
            end
        end
        if hum and hum.Seated then
            seatSeatedConn = hum.Seated:Connect(function(active)
                if active or not State.running or not State.cfg.vehicle_anti_eject then return end
                if not lastSeat or not lastSeat.Parent or not lastSeat.Parent.Parent then return end
                if os.clock() <= intentionalExitUntil then return end
                if spaceHeldSince and (os.clock() - spaceHeldSince) >= 0.55 then return end
                local _, r = Scanner.getRootPart()
                if r then
                    forceReseat(r, hum, lastSeat)
                    task.defer(function()
                        if State.running and State.cfg.vehicle_anti_eject and lastSeat and lastSeat.Parent and os.clock() > intentionalExitUntil then
                            if not Scanner.getCurrentVehicleSeat() then
                                local _, r2, h2 = Scanner.getRootPart()
                                if r2 and h2 then forceReseat(r2, h2, lastSeat) end
                            end
                        end
                    end)
                end
            end)
            Compat.trackConn(State, seatSeatedConn)
        end
    end

    function PE.allowIntentionalExit(dur)
        intentionalExitUntil = os.clock() + (dur or 1.8)
        lastSeat = nil
        State.seatLocked = false
        local _, _, hum = Scanner.getRootPart()
        if hum then setJumpStatesLocked(hum, false) end
        setSeatedCharNoclip(nil, false)
    end

    local function applyVehicleModelBoost(vehModel, enable, isSeated)
        if not vehModel or not vehModel:IsA("Model") then return end
        if enable then
            if not vehicleOrigAttrs[vehModel] then
                vehicleOrigAttrs[vehModel] = {
                    Speed     = vehModel:GetAttribute("Speed"),
                    Accel     = vehModel:GetAttribute("Accel"),
                    TurnRate  = vehModel:GetAttribute("TurnRate"),
                    Reverse   = vehModel:GetAttribute("Reverse"),
                    HeadReach = vehModel:GetAttribute("HeadReach"),
                }
            end
            local orig = vehicleOrigAttrs[vehModel]
            local cfgSpd     = math.clamp(tonumber(State.cfg.vehicle_speed) or 120, 16, 300)
            local targetAcc  = math.clamp(tonumber(State.cfg.vehicle_accel) or 0.12, 0.04, 1.5)
            local targetTurn = math.clamp(tonumber(State.cfg.vehicle_turn) or 4.0, 0.6, 8.0)

            local targetSpd = cfgSpd
            local desiredHeadReach = orig.HeadReach

            if isSeated then
                if State.vehCtrl and State.vehCtrl.suppressCarve then
                    -- Suppress HeadReach while rocketing across empty ground/Bay so 0 server credit/BudgetDebt is wasted
                    desiredHeadReach = nil
                    targetSpd = cfgSpd
                elseif State.cfg.vehicle_safe_sweep then
                    local lp = Players and Players.LocalPlayer
                    local origSpd = tonumber(orig.Speed) or 24
                    local passMult = (lp and lp:GetAttribute("Pass_FAST_VEHICLES") == true) and 1.5 or 1.0
                    local safeMax = math.max(origSpd * passMult, 18)
                    local debt = tonumber(vehModel:GetAttribute("BudgetDebt")) or 0
                    local refused = tonumber(vehModel:GetAttribute("StrokesRefused")) or 0
                    if debt > 0.2 or refused > (State.vehCtrl and State.vehCtrl.lastRefusedCount or 0) then
                        if State.vehCtrl then State.vehCtrl.lastRefusedCount = refused end
                        debtBackoffUntil = os.clock() + 0.85
                    end
                    if os.clock() < debtBackoffUntil or debt > 0.05 then
                        targetSpd = math.max(16, safeMax * 0.90)
                    else
                        local sharp = State.vehCtrl and State.vehCtrl.sharpTurn
                        targetSpd = math.min(cfgSpd, sharp and (safeMax * 0.90) or (safeMax * 1.32))
                    end
                end
            end

            pcall(function()
                if vehModel:GetAttribute("Speed") ~= targetSpd then
                    vehModel:SetAttribute("Speed", targetSpd)
                end
                if vehModel:GetAttribute("Accel") ~= targetAcc then
                    vehModel:SetAttribute("Accel", targetAcc)
                end
                if vehModel:GetAttribute("TurnRate") ~= targetTurn then
                    vehModel:SetAttribute("TurnRate", targetTurn)
                end
                if (tonumber(vehModel:GetAttribute("Reverse")) or 0) < 0.85 then
                    vehModel:SetAttribute("Reverse", 0.85)
                end
                if isSeated and orig.HeadReach ~= nil and vehModel:GetAttribute("HeadReach") ~= desiredHeadReach then
                    vehModel:SetAttribute("HeadReach", desiredHeadReach)
                end
            end)
        elseif vehicleOrigAttrs[vehModel] then
            local orig = vehicleOrigAttrs[vehModel]
            pcall(function()
                if orig.Speed ~= nil then vehModel:SetAttribute("Speed", orig.Speed) end
                if orig.Accel ~= nil then vehModel:SetAttribute("Accel", orig.Accel) end
                if orig.TurnRate ~= nil then vehModel:SetAttribute("TurnRate", orig.TurnRate) end
                if orig.Reverse ~= nil then vehModel:SetAttribute("Reverse", orig.Reverse) end
                if orig.HeadReach ~= nil then vehModel:SetAttribute("HeadReach", orig.HeadReach) end
            end)
            vehicleOrigAttrs[vehModel] = nil
        end
    end

    local function restoreAllVehicles()
        for m, _ in pairs(vehicleOrigAttrs) do
            if m and m.Parent then
                applyVehicleModelBoost(m, false, false)
            end
        end
        table.clear(vehicleOrigAttrs)
    end

    local function desiredWalkSpeed()
        if State.cfg.fly_enabled then return nil end
        if State.cfg.speed_enabled then
            return State.cfg.walk_speed or 44
        end
        if State.cfg.auto_sweep or State.cfg.auto_100_moon then
            return math.max(State.cfg.sweep_speed_val or 65, math.min(State.cfg.glide_speed or 115, 125))
        end
        if State.cfg.sweep_speed_boost then
            local holdingTool = Scanner.getEquippedTool() ~= nil
            if holdingTool then
                return State.cfg.sweep_speed_val or 65
            end
        end
        return nil
    end

    local function ensureSpeedPropertyLock(hum)
        if hum == boundHumanoid then return end
        if speedSignalConn then
            pcall(function() speedSignalConn:Disconnect() end)
            speedSignalConn = nil
        end
        boundHumanoid = hum
        if hum and type(hum.GetPropertyChangedSignal) == "function" then
            local ok, sig = pcall(function() return hum:GetPropertyChangedSignal("WalkSpeed") end)
            if ok and sig then
                speedSignalConn = sig:Connect(function()
                    if settingSpeedGuard or not State.running then return end
                    local want = desiredWalkSpeed()
                    if want and hum.WalkSpeed < want then
                        settingSpeedGuard = true
                        pcall(function() hum.WalkSpeed = want end)
                        settingSpeedGuard = false
                    end
                end)
                Compat.trackConn(State, speedSignalConn)
            end
        end
    end

    local function clearFallbackDrawings()
        for _, d in ipairs(fallbackDrawings) do
            pcall(function()
                if d.circle then d.circle:Remove() end
                if d.text then d.text:Remove() end
                if d.Remove then d:Remove()
                elseif d.Destroy then d:Destroy() end
            end)
        end
        table.clear(fallbackDrawings)
    end

    local function clearBillboardEsp()
        for _, b in ipairs(billboardPool) do
            pcall(function() b:Destroy() end)
        end
        table.clear(billboardPool)
        if espGui then
            pcall(function() espGui:Destroy() end)
            espGui = nil
        end
    end

    function PE.teleportTo(kind)
        local _, hrp = Scanner.getRootPart()
        if not hrp then
            Compat.setStatus(State, "No character root")
            return false
        end
        Scanner.scanWorkspace()
        local targetPart = nil
        local bestDist = math.huge
        local list = (kind == "deposit" and Scanner.deposits)
            or (kind == "shop" and Scanner.shops)
            or (kind == "dock" and Scanner.docks)
            or Scanner.tiles

        for _, item in ipairs(list) do
            local p = item.part
            if p and p.Parent then
                local d = (p.Position - hrp.Position).Magnitude
                if d < bestDist then
                    bestDist = d
                    targetPart = p
                end
            end
        end
        if not targetPart then
            Compat.setStatus(State, "No " .. tostring(kind) .. " found")
            return false
        end
        PE.allowIntentionalExit(1.8)
        hrp.CFrame = targetPart.CFrame * CFrame.new(0, 4, 0)
        pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero end)
        Compat.setStatus(State, "TP -> " .. targetPart.Name)
        return true
    end

    function PE.toggleGameMenu(menuEntry)
        if not menuEntry then return false end
        if menuEntry.frame and menuEntry.frame:IsA("GuiObject") then
            menuEntry.frame.Visible = not menuEntry.frame.Visible
            return true
        end
        if menuEntry.gui and menuEntry.gui:IsA("ScreenGui") then
            menuEntry.gui.Enabled = not menuEntry.gui.Enabled
            return true
        end
        return false
    end

    function PE.stepMovement(dt)
        local char, hrp, hum = Scanner.getRootPart()
        if not char or not hrp or not hum then return end

        ensureSeatHooks(hum)

        -- Only holding Space >= 0.55s counts as intentional vehicle exit; brief taps/physics never eject you!
        local spaceDown = false
        if UIS and UIS.IsKeyDown then
            local okSp, rSp = pcall(function() return UIS:IsKeyDown(Enum.KeyCode.Space) end)
            if okSp and rSp then spaceDown = true end
        end
        if spaceDown then
            if not spaceHeldSince then spaceHeldSince = os.clock() end
            if (os.clock() - spaceHeldSince) >= 0.55 then
                PE.allowIntentionalExit(1.8)
            end
        else
            spaceHeldSince = nil
        end

        local seat = Scanner.getCurrentVehicleSeat()

        -- If unexpectedly ejected without deliberate Space-hold exit, immediately snap back & re-seat from ANY distance!
        if not seat and lastSeat and State.cfg.vehicle_anti_eject then
            if os.clock() > intentionalExitUntil and lastSeat.Parent and lastSeat.Parent.Parent then
                State.seatLocked = true
                forceReseat(hrp, hum, lastSeat)
                seat = Scanner.getCurrentVehicleSeat() or lastSeat
            else
                State.seatLocked = false
                lastSeat = nil
                setJumpStatesLocked(hum, false)
                setSeatedCharNoclip(char, false)
            end
        end

        -- Vehicle / UFO Boost (uses native attributes + suppresses HeadReach cleanly on turbo transit)
        if seat then
            lastSeat = seat
            State.seatLocked = State.cfg.vehicle_anti_eject == true
            local vehModel = seat.Parent
            if State.cfg.vehicle_boost or State.cfg.auto_100_moon then
                if vehModel and vehModel:IsA("Model") then
                    applyVehicleModelBoost(vehModel, true, true)
                end
            elseif vehModel and vehModel:IsA("Model") then
                applyVehicleModelBoost(vehModel, false, true)
            end
            if State.cfg.vehicle_anti_eject and os.clock() > intentionalExitUntil then
                setSeatedCharNoclip(char, true)
                setJumpStatesLocked(hum, true)
            else
                setSeatedCharNoclip(char, false)
                setJumpStatesLocked(hum, false)
            end
            -- Never touch WalkSpeed, JumpPower, Fly, Noclip, or hrp.CFrame while seated!
            return
        else
            State.seatLocked = false
            setSeatedCharNoclip(char, false)
            setJumpStatesLocked(hum, false)
            if next(vehicleOrigAttrs) ~= nil and not State.cfg.vehicle_boost and not State.cfg.auto_100_moon then
                restoreAllVehicles()
            end
        end

        -- Boost parked Sweep The Moon vehicles' TurnRate/Accel/Speed preemptively so specOf() picks them up on sit!
        if State.cfg.vehicle_boost and Workspace then
            local vehFolder = Workspace:FindFirstChild("Vehicles")
            if vehFolder then
                for _, vm in ipairs(vehFolder:GetChildren()) do
                    if vm:IsA("Model") and vm:GetAttribute("Speed") ~= nil then
                        applyVehicleModelBoost(vm, true, false)
                    end
                end
            end
        end

        ensureSpeedPropertyLock(hum)

        -- Enforce fast WalkSpeed & native SweepSpeed/WalkSpeedStat attributes (ClientSystems.Brushes L164-165)
        local wantSpd = desiredWalkSpeed()
        if wantSpd then
            local lp = Players and Players.LocalPlayer
            if lp then
                pcall(function()
                    if lp:GetAttribute("SweepSpeed") ~= nil and lp:GetAttribute("SweepSpeed") ~= wantSpd then
                        lp:SetAttribute("SweepSpeed", wantSpd)
                    end
                    if lp:GetAttribute("WalkSpeedStat") ~= nil and lp:GetAttribute("WalkSpeedStat") ~= wantSpd then
                        lp:SetAttribute("WalkSpeedStat", wantSpd)
                    end
                end)
            end
            if hum.WalkSpeed < wantSpd or State.cfg.speed_enabled then
                settingSpeedGuard = true
                hum.WalkSpeed = wantSpd
                settingSpeedGuard = false
            end
            if State.cfg.speed_enabled then
                pcall(function()
                    hum.UseJumpPower = true
                    hum.JumpPower = State.cfg.jump_power
                end)
            end
        end

        -- Fly (WASD + Space/Ctrl)
        if State.cfg.fly_enabled and UIS then
            local cam = Workspace and Workspace.CurrentCamera
            if cam then
                local moveVec = Vector3.zero
                if UIS:IsKeyDown(Enum.KeyCode.W) then moveVec = moveVec + cam.CFrame.LookVector end
                if UIS:IsKeyDown(Enum.KeyCode.S) then moveVec = moveVec - cam.CFrame.LookVector end
                if UIS:IsKeyDown(Enum.KeyCode.D) then moveVec = moveVec + cam.CFrame.RightVector end
                if UIS:IsKeyDown(Enum.KeyCode.A) then moveVec = moveVec - cam.CFrame.RightVector end
                if UIS:IsKeyDown(Enum.KeyCode.Space) then moveVec = moveVec + Vector3.new(0, 1, 0) end
                if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then moveVec = moveVec - Vector3.new(0, 1, 0) end

                if moveVec.Magnitude > 0 then
                    hrp.CFrame = hrp.CFrame + (moveVec.Unit * State.cfg.fly_speed * math.clamp(dt, 0.001, 0.1))
                end
                pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero end)
            end
        end

        -- Noclip
        if State.cfg.noclip then
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA("BasePart") and p.CanCollide then
                    noclipModified[p] = true
                    p.CanCollide = false
                end
            end
        elseif next(noclipModified) ~= nil then
            PE.restoreNoclip()
        end
    end

    function PE.restoreNoclip()
        for part, _ in pairs(noclipModified) do
            if part and part.Parent then
                pcall(function() part.CanCollide = true end)
            end
        end
        table.clear(noclipModified)
    end

    function PE.setupAntiAfk()
        local lp = Players and Players.LocalPlayer
        if not lp or not lp.Idled then return end
        Compat.trackConn(State, lp.Idled:Connect(function()
            if State.running and State.cfg.anti_afk and VirtualUser then
                pcall(function()
                    VirtualUser:CaptureController()
                    VirtualUser:ClickButton2(Vector2.new(0, 0))
                end)
            end
        end))
    end

    local function drawMarkerImmediate(cam, worldPos, labelText, color, drawLineFromCenter)
        local screenPos, onScreen = cam:WorldToViewportPoint(worldPos)
        if not onScreen or screenPos.Z <= 0 then return end
        local vp = cam.ViewportSize
        local pt = Vector2.new(screenPos.X, screenPos.Y)
        DrawingImmediate.Circle(pt, 6, color, 0.95, 18, 1.8)
        if drawLineFromCenter and vp then
            DrawingImmediate.Line(Vector2.new(vp.X * 0.5, vp.Y * 0.85), pt, color, 0.65, 1.2)
        end
        if DrawingImmediate.OutlinedText then
            DrawingImmediate.OutlinedText(Vector2.new(pt.X, pt.Y - 16), 12, color, 1.0, labelText, true, Color3.new(0, 0, 0), 1.0)
        end
    end

    local function collectEspTargets(limit)
        local targets = {}
        local P = Compat.Palette
        if State.cfg.esp_target_tile then
            for i = 1, math.min(#Scanner.tiles, math.floor(limit * 0.5)) do
                local t = Scanner.tiles[i]
                if t and t.part and t.part.Parent then
                    table.insert(targets, {
                        part = t.part,
                        pos = t.pos,
                        label = i == 1 and ("TARGET [" .. t.quad .. "]") or "Dust",
                        color = t.golden and P.Gold or P.Accent,
                        tracer = (i == 1),
                    })
                end
            end
        end
        if State.cfg.esp_deposit then
            for _, d in ipairs(Scanner.deposits) do
                if #targets >= limit then break end
                if d.part and d.part.Parent then
                    table.insert(targets, { part = d.part, pos = d.part.Position, label = "DEPOSIT", color = P.Cyan, tracer = false })
                end
            end
        end
        if State.cfg.esp_docks then
            for _, k in ipairs(Scanner.docks) do
                if #targets >= limit then break end
                if k.part and k.part.Parent then
                    table.insert(targets, { part = k.part, pos = k.part.Position, label = "DOCK: " .. k.name, color = P.AccentSoft, tracer = false })
                end
            end
        end
        if State.cfg.esp_special then
            for _, sp in ipairs(Scanner.specials) do
                if #targets >= limit then break end
                if sp.part and sp.part.Parent then
                    table.insert(targets, { part = sp.part, pos = sp.pos, label = sp.name, color = P.Gold, tracer = false })
                end
            end
        end
        return targets
    end

    function PE.renderEspFallback()
        local cam = Workspace and Workspace.CurrentCamera
        if not cam then return end
        local limit = State.cfg.esp_max_items or 40

        if (type(Drawing) == "table" or type(Drawing) == "userdata") and type(Drawing.new) == "function" then
            if not State.cfg.esp_enabled then
                for _, item in ipairs(fallbackDrawings) do
                    item.circle.Visible = false
                    item.text.Visible = false
                end
                return
            end
            local targets = collectEspTargets(limit)
            for idx, tgt in ipairs(targets) do
                local slot = fallbackDrawings[idx]
                if not slot then
                    local okNew, c, tx = pcall(function()
                        local circ = Drawing.new("Circle")
                        circ.Radius = 6
                        circ.Thickness = 1.6
                        circ.Filled = false
                        local lbl = Drawing.new("Text")
                        lbl.Size = 13
                        lbl.Center = true
                        lbl.Outline = true
                        return circ, lbl
                    end)
                    if okNew and c and tx then
                        slot = { circle = c, text = tx }
                        fallbackDrawings[idx] = slot
                    end
                end
                if slot then
                    local screenPos, onScreen = cam:WorldToViewportPoint(tgt.pos)
                    if onScreen and screenPos.Z > 0 then
                        slot.circle.Position = Vector2.new(screenPos.X, screenPos.Y)
                        slot.circle.Color = tgt.color
                        slot.circle.Visible = true
                        slot.text.Position = Vector2.new(screenPos.X, screenPos.Y - 16)
                        slot.text.Color = tgt.color
                        slot.text.Text = tgt.label
                        slot.text.Visible = true
                    else
                        slot.circle.Visible = false
                        slot.text.Visible = false
                    end
                end
            end
            for idx = #targets + 1, #fallbackDrawings do
                local slot = fallbackDrawings[idx]
                if slot then
                    slot.circle.Visible = false
                    slot.text.Visible = false
                end
            end
            return
        end

        -- Tier 3: Pure Roblox BillboardGui fallback (works even with zero Drawing API)
        if not espGui then
            local okG, g = pcall(function()
                local sg = Instance.new("ScreenGui")
                sg.Name = "LaMatanzaESP"
                sg.ResetOnSpawn = false
                Compat.mountGui(sg)
                return sg
            end)
            if okG then espGui = g end
        end
        if not espGui or not espGui.Parent then return end

        local targets = State.cfg.esp_enabled and collectEspTargets(math.min(limit, 20)) or {}
        for idx, tgt in ipairs(targets) do
            local bb = billboardPool[idx]
            if not bb then
                local okB, created = pcall(function()
                    local guiObj = Instance.new("BillboardGui")
                    guiObj.AlwaysOnTop = true
                    guiObj.Size = UDim2.fromOffset(120, 22)
                    local lbl = Instance.new("TextLabel")
                    lbl.Name = "Lbl"
                    lbl.Size = UDim2.new(1, 0, 1, 0)
                    lbl.BackgroundTransparency = 1
                    lbl.Font = Enum.Font.Code
                    lbl.TextSize = 12
                    lbl.Parent = guiObj
                    guiObj.Parent = espGui
                    return guiObj
                end)
                if okB and created then
                    bb = created
                    billboardPool[idx] = bb
                end
            end
            if bb then
                bb.Adornee = tgt.part
                bb.Enabled = true
                local lbl = bb:FindFirstChild("Lbl")
                if lbl then
                    lbl.Text = "● " .. tgt.label
                    lbl.TextColor3 = tgt.color
                end
            end
        end
        for idx = #targets + 1, #billboardPool do
            local bb = billboardPool[idx]
            if bb then
                bb.Enabled = false
                bb.Adornee = nil
            end
        end
    end

    function PE.setupESP()
        if (type(DrawingImmediate) == "table" or type(DrawingImmediate) == "userdata") and type(DrawingImmediate.GetPaint) == "function" then
            local ok, sig = pcall(DrawingImmediate.GetPaint, 2)
            if ok and sig then
                paintConn = sig:Connect(function()
                    if not State.running or not State.cfg.esp_enabled then return end
                    local cam = Workspace and Workspace.CurrentCamera
                    if not cam then return end
                    local targets = collectEspTargets(State.cfg.esp_max_items or 40)
                    for _, tgt in ipairs(targets) do
                        drawMarkerImmediate(cam, tgt.pos, tgt.label, tgt.color, tgt.tracer)
                    end
                end)
                Compat.trackConn(State, paintConn)
                return
            end
        end
        local rs = Compat.service("RunService")
        if rs and rs.Heartbeat then
            paintConn = rs.Heartbeat:Connect(function()
                if State.running then
                    pcall(PE.renderEspFallback)
                end
            end)
            Compat.trackConn(State, paintConn)
        end
    end

    function PE.cleanup()
        PE.allowIntentionalExit(1.0)
        PE.restoreNoclip()
        restoreAllVehicles()
        clearFallbackDrawings()
        clearBillboardEsp()
        if paintConn then
            pcall(function() paintConn:Disconnect() end)
            paintConn = nil
        end
    end

    return PE
end

return createPlayerEsp
