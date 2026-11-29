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
    local vehicleOrigAttrs = {} -- [Model] = { Speed = num, Accel = num, TurnRate = num, Reverse = num }

    local function applyVehicleModelBoost(vehModel, enable)
        if not vehModel or not vehModel:IsA("Model") then return end
        if enable then
            if not vehicleOrigAttrs[vehModel] then
                vehicleOrigAttrs[vehModel] = {
                    Speed    = vehModel:GetAttribute("Speed"),
                    Accel    = vehModel:GetAttribute("Accel"),
                    TurnRate = vehModel:GetAttribute("TurnRate"),
                    Reverse  = vehModel:GetAttribute("Reverse"),
                }
            end
            local targetSpd  = math.clamp(tonumber(State.cfg.vehicle_speed) or 65, 16, 300)
            local targetAcc  = math.clamp(tonumber(State.cfg.vehicle_accel) or 0.25, 0.05, 2.0)
            local targetTurn = math.clamp(tonumber(State.cfg.vehicle_turn) or 1.8, 0.4, 5.0)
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
                if (tonumber(vehModel:GetAttribute("Reverse")) or 0) < 0.7 then
                    vehModel:SetAttribute("Reverse", 0.7)
                end
            end)
        elseif vehicleOrigAttrs[vehModel] then
            local orig = vehicleOrigAttrs[vehModel]
            pcall(function()
                if orig.Speed ~= nil then vehModel:SetAttribute("Speed", orig.Speed) end
                if orig.Accel ~= nil then vehModel:SetAttribute("Accel", orig.Accel) end
                if orig.TurnRate ~= nil then vehModel:SetAttribute("TurnRate", orig.TurnRate) end
                if orig.Reverse ~= nil then vehModel:SetAttribute("Reverse", orig.Reverse) end
            end)
            vehicleOrigAttrs[vehModel] = nil
        end
    end

    local function restoreAllVehicles()
        for m, _ in pairs(vehicleOrigAttrs) do
            if m and m.Parent then
                applyVehicleModelBoost(m, false)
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

        -- Track deliberate Spacebar exit so Anti-Eject never traps the user when they want to get out
        if UIS and UIS.IsKeyDown then
            local okSp, spaceDown = pcall(function() return UIS:IsKeyDown(Enum.KeyCode.Space) end)
            if okSp and spaceDown then
                intentionalExitUntil = os.clock() + 1.5
            end
        end

        local seat = Scanner.getCurrentVehicleSeat()

        -- If unexpectedly ejected from vehicle without pressing Spacebar, immediately re-seat!
        if not seat and lastSeat and State.cfg.vehicle_anti_eject then
            if os.clock() > intentionalExitUntil and lastSeat.Parent and lastSeat.Parent.Parent then
                local seatDist = (lastSeat.Position - hrp.Position).Magnitude
                if seatDist <= 28 then
                    pcall(function()
                        hum.Jump = false
                        lastSeat:Sit(hum)
                    end)
                    seat = Scanner.getCurrentVehicleSeat() or lastSeat
                else
                    lastSeat = nil
                end
            elseif os.clock() <= intentionalExitUntil then
                lastSeat = nil
            end
        end

        -- Vehicle / Sweeper / Rover Boost (ONLY modify Model attributes that ClientSystems.Vehicles reads — NEVER write VehicleSeat Torque/MaxSpeed or touch SeatWeld!)
        if seat then
            lastSeat = seat
            local vehModel = seat.Parent
            if State.cfg.vehicle_boost or State.cfg.auto_100_moon then
                if vehModel and vehModel:IsA("Model") then
                    applyVehicleModelBoost(vehModel, true)
                end
            elseif vehModel and vehModel:IsA("Model") then
                applyVehicleModelBoost(vehModel, false)
            end
            if State.cfg.vehicle_anti_eject then
                pcall(function()
                    if Enum and Enum.HumanoidStateType then
                        hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                        hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
                    end
                    hum.Jump = false
                end)
            end
            -- Never touch WalkSpeed, JumpPower, Fly, Noclip, or hrp.CFrame while seated!
            return
        elseif next(vehicleOrigAttrs) ~= nil and not State.cfg.vehicle_boost and not State.cfg.auto_100_moon then
            restoreAllVehicles()
        end

        -- Also boost parked Sweep The Moon vehicles' Speed attributes preemptively when Vehicle Boost is ON
        if State.cfg.vehicle_boost and Workspace then
            local vehFolder = Workspace:FindFirstChild("Vehicles")
            if vehFolder then
                for _, vm in ipairs(vehFolder:GetChildren()) do
                    if vm:IsA("Model") and vm:GetAttribute("Speed") ~= nil then
                        applyVehicleModelBoost(vm, true)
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
