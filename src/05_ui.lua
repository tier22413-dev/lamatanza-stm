--!nonstrict
-- 05_ui.lua - LA MATANZA // dev h4h4hh4h4hh4 GameSense-style UI for Potassium
-- Palette: #141414 / #0F0F0F carbon, #7BC215 lime, cyan->magenta->lime rainbow strip

local function createUI(Compat, State, Actions)
    local UIS = Compat.service("UserInputService")
    local P   = Compat.Palette
    local ui  = {
        gui = nil,
        main = nil,
        watermark = nil,
        toastLabel = nil,
        syncCallbacks = {},
        dynamicLabels = {},
        activeTab = 1,
        tabs = {},
        menuListContainer = nil,
        spyListContainer = nil,
    }

    local function newInst(className, props, parent)
        local obj = Instance.new(className)
        if props then
            for k, v in pairs(props) do
                local okProp, errProp = pcall(function()
                    obj[k] = v
                end)
                if not okProp then
                    warn("[LA MATANZA] prop skip", className, k, errProp)
                end
            end
        end
        if parent then
            obj.Parent = parent
        end
        return obj
    end

    local function stroke(parent, color, thickness)
        return newInst("UIStroke", {
            Color = color or P.Border,
            Thickness = thickness or 1,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        }, parent)
    end

    function ui.toast(msg, isErr)
        if not ui.toastLabel then return end
        ui.toastLabel.Text = tostring(msg)
        ui.toastLabel.TextColor3 = isErr and P.Err or P.Accent
    end

    function ui.syncAll()
        for _, fn in ipairs(ui.syncCallbacks) do
            pcall(fn)
        end
    end

    function ui.setVisible(vis)
        State.cfg.menu_visible = vis
        if ui.main then
            ui.main.Visible = vis
        end
    end

    function ui.toggle()
        ui.setVisible(not State.cfg.menu_visible)
    end

    local function makeGroupbox(parentCol, titleText, layoutOrder)
        local wrap = newInst("Frame", {
            Name = "Group_" .. titleText,
            Size = UDim2.new(1, 0, 0, 20),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = P.Group,
            BorderSizePixel = 0,
            LayoutOrder = layoutOrder or 1,
        }, parentCol)
        stroke(wrap, P.Border, 1)

        -- Subtle top accent bar
        newInst("Frame", {
            Size = UDim2.new(1, 0, 0, 2),
            BackgroundColor3 = P.Header,
            BorderSizePixel = 0,
        }, wrap)

        newInst("TextLabel", {
            Name = "GroupTitle",
            Size = UDim2.new(1, -16, 0, 20),
            Position = UDim2.fromOffset(8, 3),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = titleText,
            TextColor3 = P.Text,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, wrap)

        newInst("Frame", {
            Size = UDim2.new(1, -16, 0, 1),
            Position = UDim2.fromOffset(8, 24),
            BackgroundColor3 = P.Border,
            BorderSizePixel = 0,
        }, wrap)

        local body = newInst("Frame", {
            Name = "Body",
            Size = UDim2.new(1, -16, 0, 0),
            Position = UDim2.fromOffset(8, 30),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
        }, wrap)

        newInst("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 6),
        }, body)
        newInst("UIPadding", { PaddingBottom = UDim.new(0, 10) }, body)

        return body
    end

    local function addToggle(parent, label, cfgKey, onChange)
        local row = newInst("TextButton", {
            Name = "Toggle_" .. cfgKey,
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
        }, parent)

        local box = newInst("Frame", {
            Name = "Box",
            Size = UDim2.fromOffset(12, 12),
            Position = UDim2.new(0, 0, 0.5, -6),
            BackgroundColor3 = State.cfg[cfgKey] and P.Accent or P.Off,
            BorderSizePixel = 0,
        }, row)
        local boxStroke = stroke(box, P.Edge, 1)

        local txt = newInst("TextLabel", {
            Size = UDim2.new(1, -18, 1, 0),
            Position = UDim2.fromOffset(18, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.SourceSans,
            Text = label,
            TextColor3 = State.cfg[cfgKey] and P.Text or P.Muted,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, row)

        local function sync()
            local on = State.cfg[cfgKey] == true
            box.BackgroundColor3 = on and P.Accent or P.Off
            boxStroke.Color = on and P.AccentDark or P.Edge
            txt.TextColor3 = on and P.Text or P.Muted
        end
        table.insert(ui.syncCallbacks, sync)

        Compat.trackConn(State, row.MouseButton1Click:Connect(function()
            State.cfg[cfgKey] = not State.cfg[cfgKey]
            sync()
            if onChange then pcall(onChange, State.cfg[cfgKey]) end
        end))
        Compat.trackConn(State, row.MouseEnter:Connect(function()
            boxStroke.Color = P.Accent
        end))
        Compat.trackConn(State, row.MouseLeave:Connect(function()
            sync()
        end))
        return row
    end

    local function addSlider(parent, label, cfgKey, minV, maxV, step, suffix, onChange)
        local holder = newInst("Frame", {
            Name = "Slider_" .. cfgKey,
            Size = UDim2.new(1, 0, 0, 30),
            BackgroundTransparency = 1,
        }, parent)

        newInst("TextLabel", {
            Size = UDim2.new(0.68, 0, 0, 14),
            BackgroundTransparency = 1,
            Font = Enum.Font.SourceSans,
            Text = label,
            TextColor3 = P.Muted,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, holder)

        local valLbl = newInst("TextLabel", {
            Name = "Value",
            Size = UDim2.new(0.32, 0, 0, 14),
            Position = UDim2.new(0.68, 0, 0, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "",
            TextColor3 = P.Accent,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Right,
        }, holder)

        local track = newInst("TextButton", {
            Name = "Track",
            Size = UDim2.new(1, 0, 0, 8),
            Position = UDim2.fromOffset(0, 18),
            BackgroundColor3 = P.Off,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
        }, holder)
        stroke(track, P.Border, 1)

        local fill = newInst("Frame", {
            Name = "Fill",
            Size = UDim2.new(0, 0, 1, 0),
            BackgroundColor3 = P.Accent,
            BorderSizePixel = 0,
        }, track)

        local function formatVal(v)
            if step and step < 0.1 then
                return string.format("%.2f%s", v, suffix or "")
            elseif step and step < 1 then
                return string.format("%.1f%s", v, suffix or "")
            end
            return string.format("%d%s", math.floor(v + 0.5), suffix or "")
        end

        local function sync()
            local cur = tonumber(State.cfg[cfgKey]) or minV
            cur = math.clamp(cur, minV, maxV)
            State.cfg[cfgKey] = cur
            local alpha = (maxV > minV) and ((cur - minV) / (maxV - minV)) or 0
            fill.Size = UDim2.new(math.clamp(alpha, 0, 1), 0, 1, 0)
            valLbl.Text = formatVal(cur)
        end
        table.insert(ui.syncCallbacks, sync)
        sync()

        local dragging = false
        local function applyMouseX(mx)
            local absPos = track.AbsolutePosition
            local absSize = track.AbsoluteSize
            if not absPos or not absSize or absSize.X <= 1 then return end
            local alpha = math.clamp((mx - absPos.X) / absSize.X, 0, 1)
            local raw = minV + alpha * (maxV - minV)
            local stp = step or 1
            local snapped = math.floor((raw / stp) + 0.5) * stp
            snapped = math.clamp(snapped, minV, maxV)
            State.cfg[cfgKey] = snapped
            sync()
            if onChange then pcall(onChange, snapped) end
        end

        Compat.trackConn(State, track.InputBegan:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                applyMouseX(inp.Position.X)
            end
        end))
        Compat.trackConn(State, track.MouseButton1Click:Connect(function()
            if UIS and UIS.GetMouseLocation then
                local pos = UIS:GetMouseLocation()
                applyMouseX(pos.X)
            end
        end))
        Compat.trackConn(State, UIS.InputChanged:Connect(function(inp)
            if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
                applyMouseX(inp.Position.X)
            end
        end))
        Compat.trackConn(State, UIS.InputEnded:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end))
        return holder
    end

    local function addDropdown(parent, label, cfgKey, options, onChange)
        local holder = newInst("Frame", {
            Name = "Select_" .. cfgKey,
            Size = UDim2.new(1, 0, 0, 38),
            BackgroundTransparency = 1,
        }, parent)

        newInst("TextLabel", {
            Size = UDim2.new(1, 0, 0, 14),
            BackgroundTransparency = 1,
            Font = Enum.Font.SourceSans,
            Text = label,
            TextColor3 = P.Muted,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, holder)

        local btn = newInst("TextButton", {
            Size = UDim2.new(1, 0, 0, 21),
            Position = UDim2.fromOffset(0, 16),
            BackgroundColor3 = P.Panel,
            BorderSizePixel = 0,
            Font = Enum.Font.Code,
            TextColor3 = P.Accent,
            TextSize = 12,
            Text = "",
            AutoButtonColor = false,
        }, holder)
        local st = stroke(btn, P.Border, 1)
        Compat.trackConn(State, btn.MouseEnter:Connect(function()
            btn.BackgroundColor3 = P.PanelHover
            st.Color = P.Accent
        end))
        Compat.trackConn(State, btn.MouseLeave:Connect(function()
            btn.BackgroundColor3 = P.Panel
            st.Color = P.Border
        end))

        local function sync()
            btn.Text = tostring(State.cfg[cfgKey] or options[1]) .. "  ▾"
        end
        table.insert(ui.syncCallbacks, sync)
        sync()

        Compat.trackConn(State, btn.MouseButton1Click:Connect(function()
            local cur = State.cfg[cfgKey]
            local nextIdx = 1
            for i, opt in ipairs(options) do
                if opt == cur then
                    nextIdx = (i % #options) + 1
                    break
                end
            end
            State.cfg[cfgKey] = options[nextIdx]
            sync()
            if onChange then pcall(onChange, State.cfg[cfgKey]) end
        end))
        return holder
    end

    local function addButton(parent, label, primary, callback)
        local btn = newInst("TextButton", {
            Name = "Btn_" .. label,
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundColor3 = P.Panel,
            BorderSizePixel = 0,
            Font = Enum.Font.Code,
            Text = label,
            TextColor3 = primary and P.Accent or P.Text,
            TextSize = 12,
            AutoButtonColor = false,
        }, parent)
        local st = stroke(btn, primary and P.AccentDark or P.Border, 1)

        if primary then
            newInst("Frame", {
                Size = UDim2.new(0, 2, 1, -4),
                Position = UDim2.fromOffset(2, 2),
                BackgroundColor3 = P.Accent,
                BorderSizePixel = 0,
            }, btn)
        end

        Compat.trackConn(State, btn.MouseEnter:Connect(function()
            btn.BackgroundColor3 = P.PanelHover
            st.Color = P.Accent
        end))
        Compat.trackConn(State, btn.MouseLeave:Connect(function()
            btn.BackgroundColor3 = P.Panel
            st.Color = primary and P.AccentDark or P.Border
        end))
        Compat.trackConn(State, btn.MouseButton1Click:Connect(function()
            if callback then pcall(callback) end
        end))
        return btn
    end

    local function addLiveLabel(parent, getter, isAccent)
        local lbl = newInst("TextLabel", {
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = tostring(getter()),
            TextColor3 = isAccent and P.Accent or P.Text,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, parent)
        table.insert(ui.dynamicLabels, { label = lbl, getter = getter })
        return lbl
    end

    local function makeTabPage(container, idx)
        local page = newInst("ScrollingFrame", {
            Name = "TabPage_" .. tostring(idx),
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 4,
            ScrollBarImageColor3 = P.Accent,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Visible = (idx == 1),
        }, container)

        local left = newInst("Frame", {
            Name = "LeftCol",
            Size = UDim2.new(0.5, -10, 0, 0),
            Position = UDim2.fromOffset(6, 6),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
        }, page)
        newInst("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, left)

        local right = newInst("Frame", {
            Name = "RightCol",
            Size = UDim2.new(0.5, -10, 0, 0),
            Position = UDim2.new(0.5, 4, 0, 6),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
        }, page)
        newInst("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, right)

        return page, left, right
    end

    local function buildTabFarm(left, right)
        local gSweep = makeGroupbox(left, "Serpentine Sweep Engine", 1)
        addToggle(gSweep, "Auto Sweep (Lawnmower Fast)", "auto_sweep")
        addToggle(gSweep, "Por Sectores (Cuadro a Cuadro)", "sector_farm", function() ui.syncAll() end)
        addDropdown(gSweep, "Sweep Mode", "sweep_mode", { "Lawnmower Glide", "Smart MoveTo", "Radius Aura" })
        addToggle(gSweep, "Quadrant First (Tile Bonus)", "quadrant_first")
        addSlider(gSweep, "Glide Speed", "glide_speed", 35, 300, 5, " st/s")
        addSlider(gSweep, "Brush Lane Width", "lane_width", 2, 16, 0.5, " st")
        addSlider(gSweep, "Sweep Tick Delay", "sweep_delay_ms", 15, 250, 5, " ms")
        addSlider(gSweep, "Ground Height Offset", "hover_height", -1, 5, 0.5, " st")
        addSlider(gSweep, "Touch / Aura Radius", "aura_radius", 10, 100, 2, " st")
        addToggle(gSweep, "Auto Equip Best Brush", "auto_equip_tool")
        addToggle(gSweep, "AutoFarm With Vehicle (if seated)", "farm_use_vehicle")
        addToggle(gSweep, "Auto-Enter Bay Vehicle (if free)", "auto_enter_vehicle")
        addToggle(gSweep, "Fire TouchInterest Aura", "use_touch_aura")
        addButton(gSweep, "Reset Visited Tiles Cache", false, function() Actions.resetVisited() end)

        local gDep = makeGroupbox(right, "Auto Deposit & Docks", 1)
        addToggle(gDep, "Auto Deposit When Full", "auto_deposit")
        addSlider(gDep, "Deposit Threshold", "deposit_pct", 25, 100, 5, "%")
        addToggle(gDep, "Sell by Exact KG (Inf Bag)", "deposit_by_kg")
        addSlider(gDep, "Sell Threshold (KG)", "deposit_kg", 10, 2000, 10, " kg")
        addSlider(gDep, "Max Drain Wait @ IntakePad", "deposit_hold_ms", 300, 5000, 100, " ms")
        addToggle(gDep, "Return to Last Tile After Sell", "return_after_sell")
        addButton(gDep, "Deposit Canister Now", true, function() Actions.forceDepositNow() end)

        local gDock = makeGroupbox(right, "Robot Docks / Hives / Drones", 2)
        addToggle(gDock, "Auto Empty Docks & Drones", "auto_empty_docks")
        addSlider(gDock, "Dock Check Interval", "dock_interval_s", 1, 15, 1, " s")
        addButton(gDock, "Empty All Docks Now", false, function() Actions.forceEmptyDocksNow() end)

        local gLive = makeGroupbox(left, "Live Farm Telemetry", 2)
        addLiveLabel(gLive, function()
            return string.format("Rate: %.1f tiles/min | Clean: %.1f%%", State.stats.tilesPerMin, State.stats.cleanPct)
        end, true)
        addLiveLabel(gLive, function()
            return string.format("Dirty Tiles: %d | Session: %d", State.stats.dirtyCount, State.stats.cleanedSession)
        end, false)
        addLiveLabel(gLive, function()
            if State.stats.isInfiniteBag or State.cfg.deposit_by_kg then
                return string.format("Bag: %.1f kg (Sell @ %.0f kg)", State.stats.canisterCur, State.cfg.deposit_kg or 100)
            end
            return string.format("Canister: %.0f / %.0f (%.0f%%)", State.stats.canisterCur, State.stats.canisterMax, State.stats.canisterPct)
        end, false)
        addLiveLabel(gLive, function()
            return "ETA 100%: " .. tostring(State.stats.etaText)
        end, false)
    end

    local function buildTabUpgrades(left, right)
        local gUpg = makeGroupbox(left, "Sequential Upgrades & Progression", 1)
        addLiveLabel(gUpg, function()
            return "Next: " .. (Actions.getNextPlanText and tostring(Actions.getNextPlanText()) or "--")
        end, true)
        addToggle(gUpg, "Auto Upgrade (Bag + Money)", "auto_upgrade")
        addToggle(gUpg, "Sequential Mode (Wait Next Key Tier)", "sequential_prog")
        addToggle(gUpg, "Free Upgrades First", "free_upgrades_1st")
        addDropdown(gUpg, "Upgrade Priority", "upgrade_priority", { "Income First", "Balanced", "Sweep Speed", "Capacity First" })
        addToggle(gUpg, "Upgrade Canister (Bag)", "upgrade_canister")
        addToggle(gUpg, "Include WalkSpeed (OFF=Save Cash)", "upgrade_speed")
        addToggle(gUpg, "Auto Buy Brushes (ToolShop)", "auto_buy_brushes")
        addToggle(gUpg, "Auto Buy Vehicles (Bay 1..4)", "auto_buy_vehicles")
        addSlider(gUpg, "Upgrade Check Interval", "upgrade_interval", 1, 15, 1, " s")
        addSlider(gUpg, "Cash Reserve ($)", "cash_reserve", 0, 50000, 500, "")
        addButton(gUpg, "Run Sequential Upgrade Pass Now", true, function() Actions.runUpgradePassNow() end)
        addButton(gUpg, "Buy Next Brush Now (Manual)", false, function() Actions.buyNextBrushNow() end)
        addButton(gUpg, "Pay Next Vehicle Bay Now (Manual)", false, function() Actions.buyNextVehicleBayNow() end)

        local gLob = makeGroupbox(right, "Lobby, Shards & Classes", 1)
        addLiveLabel(gLob, function()
            return string.format("Cash: $%.0f | Shards: %.0f", State.stats.cash, State.stats.shards)
        end, true)
        addToggle(gLob, "Auto Roll Class (Lobby)", "auto_roll_class")
        addDropdown(gLob, "Target Class", "target_class", { "Moon Marshal", "Chief Engineer", "Any Legendary" })
        addSlider(gLob, "Shard Reserve", "shard_reserve", 0, 2000, 50, "")
        addButton(gLob, "Trigger Class Roll Once", false, function() Actions.rollClassOnce() end)
        addButton(gLob, "Interact Nearest Upgrade Kiosk", false, function() Actions.openNearestShop() end)
    end

    local function buildTabVisuals(left, right)
        local gEsp = makeGroupbox(left, "DrawingImmediate ESP", 1)
        addToggle(gEsp, "Enable Overlay ESP", "esp_enabled")
        addToggle(gEsp, "Show Target & Dirty Tiles", "esp_target_tile")
        addToggle(gEsp, "Show Base Deposit Ring", "esp_deposit")
        addToggle(gEsp, "Show Robot Docks / Hives", "esp_docks")
        addToggle(gEsp, "Show Golden / Meteors / Shards", "esp_special")
        addSlider(gEsp, "Max ESP Objects", "esp_max_items", 5, 100, 5, "")

        local gHud = makeGroupbox(right, "LA MATANZA HUD & Theme", 1)
        addToggle(gHud, "Show Top Watermark Bar", "watermark", function(v)
            if ui.watermark then ui.watermark.Visible = v end
        end)
        addLiveLabel(gHud, function()
            return "Renderer: " .. Compat.probeCapabilities().espMode
        end, true)
        addLiveLabel(gHud, function()
            return string.format("FPS: %d | Context: %s", math.floor(State.stats.fps + 0.5), State.context)
        end, false)
    end

    local function buildTabPlayer(left, right)
        local gAuto = makeGroupbox(left, "Auto 100% Moon (Full Loop)", 1)
        addToggle(gAuto, "AUTO 100% MOON (Farm->Sell->Upg)", "auto_100_moon", function(on)
            ui.toast(on and "Auto 100% Moon STARTED" or "Auto 100% Moon stopped", false)
        end)
        addToggle(gAuto, "Por Sectores (Cuadro a Cuadro)", "sector_farm", function(on)
            ui.syncAll()
            ui.toast(on and "Modo Sectores: cuadro a cuadro ON" or "Modo libre ON", false)
        end)
        addToggle(gAuto, "Auto Collect ShardDrops", "auto_collect_shards")
        addButton(gAuto, "Collect ShardDrops Now", true, function() Actions.collectShardsNow() end)
        addLiveLabel(gAuto, function()
            return "FSM: " .. tostring(State.stats.actionStatus)
        end, true)

        local gMov = makeGroupbox(left, "Tool, Movement & Rover Speed", 2)
        addToggle(gMov, "Fast Speed While Sweeping (Tool)", "sweep_speed_boost")
        addSlider(gMov, "Sweep Tool Speed", "sweep_speed_val", 16, 180, 2, "")
        addToggle(gMov, "Custom WalkSpeed & Jump", "speed_enabled")
        addSlider(gMov, "WalkSpeed", "walk_speed", 16, 200, 2, "")
        addSlider(gMov, "JumpPower", "jump_power", 30, 180, 5, "")
        addToggle(gMov, "Vehicle Anti-Eject (Stay Seated)", "vehicle_anti_eject")
        addToggle(gMov, "Vehicle / UFO Boost", "vehicle_boost")
        addToggle(gMov, "Safe Sweep Speed (0 Refused)", "vehicle_safe_sweep")
        addSlider(gMov, "Vehicle MaxSpeed (Transit)", "vehicle_speed", 20, 300, 5, " st/s")
        addSlider(gMov, "Vehicle Accel Time (low=fast)", "vehicle_accel", 0.04, 1.5, 0.04, "s")
        addSlider(gMov, "Vehicle TurnRate", "vehicle_turn", 0.6, 8.0, 0.2, " rad")
        addToggle(gMov, "Fly (WASD + Space/Ctrl)", "fly_enabled")
        addSlider(gMov, "Fly Speed", "fly_speed", 20, 250, 5, "")
        addToggle(gMov, "Noclip", "noclip")
        addToggle(gMov, "Anti-AFK Protection", "anti_afk")

        local gTp = makeGroupbox(right, "Instant Teleports & Game UI", 1)
        addButton(gTp, "TP -> Deposit / Base Ring", true, function() Actions.teleportTo("deposit") end)
        addButton(gTp, "TP -> Nearest Dirty Tile", false, function() Actions.teleportTo("tile") end)
        addButton(gTp, "TP -> Nearest Upgrade Kiosk", false, function() Actions.teleportTo("shop") end)
        addButton(gTp, "TP -> Nearest Robot Dock", false, function() Actions.teleportTo("dock") end)
        addButton(gTp, "Refresh Game Menus List", false, function() ui.refreshMenusList() end)

        local gMenus = makeGroupbox(right, "Detected Game Menus", 2)
        ui.menuListContainer = gMenus
    end

    local function buildTabScanner(left, right)
        local gScan = makeGroupbox(left, "Live Discovery & Diagnostics", 1)
        addButton(gScan, "Rescan Game World & Remotes", true, function()
            Actions.rescanWorld()
            ui.refreshSpyList()
            ui.refreshMenusList()
        end)
        addButton(gScan, "Copy Full Game Dump (Clipboard)", false, function() Actions.copyDumpReport() end)
        addLiveLabel(gScan, function()
            return string.format("Deposits: %d | Docks: %d | Shops: %d", Actions.counts().deposits, Actions.counts().docks, Actions.counts().shops)
        end, false)
        addLiveLabel(gScan, function()
            return "Remotes found: " .. tostring(Actions.counts().remotes)
        end, false)
        addLiveLabel(gScan, function()
            return "Learned Sweep: " .. (State.learned.sweepRemote and State.learned.sweepRemote.Name or "auto/physical")
        end, true)
        addLiveLabel(gScan, function()
            return "Learned Deposit: " .. (State.learned.depositRemote and State.learned.depositRemote.Name or "auto/physical")
        end, false)

        local gSpy = makeGroupbox(right, "Safe Remote Spy & Learner", 1)
        addToggle(gSpy, "Enable Remote Spy Hook", "remote_spy", function(on) Actions.setRemoteSpy(on) end)
        addToggle(gSpy, "Auto-Learn Matching Remotes", "auto_learn_remote")
        addButton(gSpy, "Refresh Captured Calls", false, function() ui.refreshSpyList() end)
        addButton(gSpy, "Clear Captured & Learned", false, function()
            table.clear(State.spyLog)
            State.learned.sweepRemote = nil
            State.learned.depositRemote = nil
            State.learned.upgradeRemote = nil
            ui.refreshSpyList()
        end)
        ui.spyListContainer = makeGroupbox(right, "Last Captured Remotes", 2)
    end

    local function buildTabConfig(left, right)
        local gCfg = makeGroupbox(left, "Profile Persistence", 1)
        addButton(gCfg, "Save Config (default)", true, function()
            local ok = Compat.saveConfig("default", State.cfg)
            ui.toast(ok and "Config saved!" or "Save failed (no writefile)", not ok)
        end)
        addButton(gCfg, "Load Config (default)", false, function()
            local ok = Compat.loadConfig("default", State.cfg)
            ui.syncAll()
            ui.toast(ok and "Config loaded!" or "No saved config found", not ok)
        end)
        addButton(gCfg, "Reset Defaults", false, function()
            local vis = State.cfg.menu_visible
            State.cfg = Compat.defaultConfig()
            State.cfg.menu_visible = vis
            ui.syncAll()
            ui.toast("Defaults restored", false)
        end)

        local gSys = makeGroupbox(right, "Session & Brand", 1)
        addDropdown(gSys, "Menu Toggle Key", "toggle_key", { "F1", "RightShift", "Insert", "F4", "RightControl" })
        addLiveLabel(gSys, function() return "LA MATANZA // dev h4h4hh4h4hh4" end, true)
        addLiveLabel(gSys, function() return "Executor: " .. Compat.identifyExecutor() end, false)
        addLiveLabel(gSys, function()
            local c = Compat.probeCapabilities()
            return string.format("APIs: %s | Touch:%s | FS:%s", c.espMode, c.firetouch and "OK" or "Phys", c.fs and "OK" or "Mem")
        end, false)
        addLiveLabel(gSys, function() return "PlaceId: " .. tostring(State.placeId) end, false)
        addButton(gSys, "UNLOAD SCRIPT COMPLETELY", true, function() Actions.unload() end)
    end

    function ui.refreshMenusList()
        if not ui.menuListContainer then return end
        for _, ch in ipairs(ui.menuListContainer:GetChildren()) do
            if ch:IsA("GuiObject") then ch:Destroy() end
        end
        local menus = Actions.getMenus()
        if #menus == 0 then
            addLiveLabel(ui.menuListContainer, function() return "No extra ScreenGuis found yet." end, false)
            return
        end
        for i = 1, math.min(#menus, 10) do
            local m = menus[i]
            addButton(ui.menuListContainer, "Toggle: " .. m.name, false, function()
                Actions.toggleGameMenu(m)
            end)
        end
    end

    function ui.refreshSpyList()
        if not ui.spyListContainer then return end
        for _, ch in ipairs(ui.spyListContainer:GetChildren()) do
            if ch:IsA("GuiObject") then ch:Destroy() end
        end
        if #State.spyLog == 0 then
            addLiveLabel(ui.spyListContainer, function() return "No remote calls captured yet." end, false)
            return
        end
        for i = 1, math.min(#State.spyLog, 6) do
            local entry = State.spyLog[i]
            addButton(ui.spyListContainer, string.format("%s(%s)", entry.name, entry.argsText:sub(1, 22)), false, function()
                local role = Actions.learnSpyEntry(entry)
                ui.toast("Learned " .. entry.name .. " as " .. role, false)
            end)
        end
    end

    function ui.build()
        local old = Compat.findExistingGui("LaMatanzaSTM")
        if old then pcall(function() old:Destroy() end) end

        local gui = newInst("ScreenGui", {
            Name = "LaMatanzaSTM",
            Enabled = true,
            ResetOnSpawn = false,
            ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
            IgnoreGuiInset = true,
            DisplayOrder = 999999,
        })
        local mounted = Compat.mountGui(gui)
        if not mounted then
            warn("[LA MATANZA] Failed to mount ScreenGui in any container")
            pcall(function() gui:Destroy() end)
            return nil
        end
        print("[LA MATANZA] UI mounted in:", tostring(mounted.Name))
        ui.gui = gui

        -- Top Watermark
        local wm = newInst("Frame", {
            Name = "Watermark",
            Size = UDim2.fromOffset(520, 24),
            Position = UDim2.fromOffset(14, 10),
            BackgroundColor3 = P.Bg,
            BorderSizePixel = 0,
            Visible = State.cfg.watermark,
        }, gui)
        stroke(wm, P.Border, 1)
        newInst("Frame", {
            Size = UDim2.new(1, 0, 0, 2),
            BackgroundColor3 = P.Accent,
            BorderSizePixel = 0,
        }, wm)
        local wmText = newInst("TextLabel", {
            Size = UDim2.new(1, -14, 1, -2),
            Position = UDim2.fromOffset(7, 2),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            TextColor3 = P.Text,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            Text = "LA MATANZA  |  dev h4h4hh4h4hh4  |  Sweep The Moon [FAST]",
        }, wm)
        table.insert(ui.dynamicLabels, {
            label = wmText,
            getter = function()
                local canTxt = (State.stats.isInfiniteBag or State.cfg.deposit_by_kg)
                    and string.format("%.0fkg", State.stats.canisterCur)
                    or string.format("%.0f%%", State.stats.canisterPct)
                return string.format("LA MATANZA  |  dev h4h4hh4h4hh4  |  %d fps  |  %.1f/m  |  Can %s  |  %s",
                    math.floor(State.stats.fps + 0.5),
                    State.stats.tilesPerMin,
                    canTxt,
                    State.stats.actionStatus)
            end,
        })
        ui.watermark = wm

        -- Floating quick-toggle pill (mobile & hotkey-free reopen support)
        local pill = newInst("TextButton", {
            Name = "TogglePill",
            Size = UDim2.fromOffset(96, 24),
            Position = UDim2.fromOffset(14, 40),
            BackgroundColor3 = P.Panel,
            BorderSizePixel = 0,
            Font = Enum.Font.Code,
            Text = "[LM] MENU",
            TextColor3 = P.Accent,
            TextSize = 11,
            AutoButtonColor = false,
            Active = true,
        }, gui)
        stroke(pill, P.Border, 1)
        newInst("Frame", {
            Size = UDim2.new(0, 2, 1, -4),
            Position = UDim2.fromOffset(2, 2),
            BackgroundColor3 = P.Accent,
            BorderSizePixel = 0,
        }, pill)
        Compat.trackConn(State, pill.MouseButton1Click:Connect(function()
            ui.toggle()
        end))

        -- Responsive viewport clamp for PC / Laptop / Mobile viewports
        local winW, winH = 740, 500
        pcall(function()
            local ws = Compat.service("Workspace")
            local cam = ws and ws.CurrentCamera
            local vp = cam and cam.ViewportSize
            if vp and vp.X > 200 and vp.Y > 200 then
                winW = math.clamp(math.floor(vp.X - 24), 460, 740)
                winH = math.clamp(math.floor(vp.Y - 40), 340, 500)
            end
        end)

        -- 4-Layer GameSense Outer Window Frame
        local main = newInst("Frame", {
            Name = "MainWindow",
            Size = UDim2.fromOffset(winW, winH),
            Position = UDim2.new(0.5, -math.floor(winW * 0.5), 0.5, -math.floor(winH * 0.5)),
            BackgroundColor3 = P.Black,
            BorderSizePixel = 0,
            Visible = State.cfg.menu_visible,
            Active = true,
        }, gui)
        ui.main = main

        local l1 = newInst("Frame", { Size = UDim2.new(1, -2, 1, -2), Position = UDim2.fromOffset(1, 1), BackgroundColor3 = P.Edge, BorderSizePixel = 0 }, main)
        local l2 = newInst("Frame", { Size = UDim2.new(1, -2, 1, -2), Position = UDim2.fromOffset(1, 1), BackgroundColor3 = P.Frame, BorderSizePixel = 0 }, l1)
        local l3 = newInst("Frame", { Size = UDim2.new(1, -6, 1, -6), Position = UDim2.fromOffset(3, 3), BackgroundColor3 = P.Border, BorderSizePixel = 0 }, l2)
        local body = newInst("Frame", {
            Name = "CarbonBody",
            Size = UDim2.new(1, -2, 1, -2),
            Position = UDim2.fromOffset(1, 1),
            BackgroundColor3 = P.Bg,
            BorderSizePixel = 0,
            ClipsDescendants = true,
        }, l3)

        -- Carbon 4x4 dotted tile background (optional customasset, graceful fallback)
        local carbonAsset = Compat.createCarbonPatternAsset()
        if carbonAsset then
            newInst("ImageLabel", {
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Image = carbonAsset,
                ScaleType = Enum.ScaleType.Tile,
                TileSize = UDim2.fromOffset(4, 4),
                ZIndex = 0,
            }, body)
        end

        -- 2px Top Rainbow Strip (Cyan -> Magenta -> Lime)
        local rainbow = newInst("Frame", {
            Name = "RainbowStrip",
            Size = UDim2.new(1, 0, 0, 2),
            BackgroundColor3 = Color3.new(1, 1, 1),
            BorderSizePixel = 0,
            ZIndex = 3,
        }, body)
        newInst("UIGradient", {
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0.0, P.Cyan),
                ColorSequenceKeypoint.new(0.5, P.Magenta),
                ColorSequenceKeypoint.new(1.0, P.LimeTop),
            }),
        }, rainbow)

        -- Header Bar (draggable — Active=true so Mouse/Touch capture always works)
        local header = newInst("Frame", {
            Name = "Header",
            Size = UDim2.new(1, 0, 0, 32),
            Position = UDim2.fromOffset(0, 2),
            BackgroundColor3 = P.Sidebar,
            BorderSizePixel = 0,
            ZIndex = 4,
            Active = true,
        }, body)
        newInst("Frame", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1), BackgroundColor3 = P.Border, BorderSizePixel = 0 }, header)
        newInst("Frame", { Size = UDim2.fromOffset(3, 18), Position = UDim2.fromOffset(10, 7), BackgroundColor3 = P.Accent, BorderSizePixel = 0 }, header)

        newInst("TextLabel", {
            Size = UDim2.fromOffset(105, 30),
            Position = UDim2.fromOffset(20, 1),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "LA MATANZA",
            TextColor3 = P.Text,
            TextSize = 15,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, header)
        newInst("TextLabel", {
            Size = UDim2.fromOffset(260, 30),
            Position = UDim2.fromOffset(122, 1),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "// dev h4h4hh4h4hh4  ·  SWEEP THE MOON [FAST]",
            TextColor3 = P.Accent,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, header)

        local closeBtn = newInst("TextButton", {
            Size = UDim2.fromOffset(24, 20),
            Position = UDim2.new(1, -32, 0, 6),
            BackgroundColor3 = P.Panel,
            BorderSizePixel = 0,
            Font = Enum.Font.Code,
            Text = "_",
            TextColor3 = P.Muted,
            TextSize = 13,
            AutoButtonColor = false,
        }, header)
        stroke(closeBtn, P.Border, 1)
        Compat.trackConn(State, closeBtn.MouseButton1Click:Connect(function()
            ui.setVisible(false)
        end))

        -- Window dragging on Header (Mouse + Touch)
        local dragging, dragStart, startPos = false, nil, nil
        Compat.trackConn(State, header.InputBegan:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                dragStart = inp.Position
                startPos = main.Position
            end
        end))
        Compat.trackConn(State, UIS.InputChanged:Connect(function(inp)
            if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) and dragStart and startPos then
                local delta = inp.Position - dragStart
                main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
            end
        end))
        Compat.trackConn(State, UIS.InputEnded:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end))

        -- Sidebar (96px wide)
        local sidebar = newInst("Frame", {
            Name = "Sidebar",
            Size = UDim2.new(0, 96, 1, -56),
            Position = UDim2.fromOffset(0, 34),
            BackgroundColor3 = P.Sidebar,
            BorderSizePixel = 0,
        }, body)
        newInst("Frame", { Size = UDim2.new(0, 1, 1, 0), Position = UDim2.new(1, -1, 0, 0), BackgroundColor3 = P.Border, BorderSizePixel = 0 }, sidebar)

        local contentArea = newInst("Frame", {
            Name = "ContentArea",
            Size = UDim2.new(1, -98, 1, -56),
            Position = UDim2.fromOffset(98, 34),
            BackgroundTransparency = 1,
        }, body)

        -- Bottom Status Bar
        local footer = newInst("Frame", {
            Name = "Footer",
            Size = UDim2.new(1, 0, 0, 22),
            Position = UDim2.new(0, 0, 1, -22),
            BackgroundColor3 = P.Sidebar,
            BorderSizePixel = 0,
        }, body)
        newInst("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = P.Border, BorderSizePixel = 0 }, footer)
        ui.toastLabel = newInst("TextLabel", {
            Size = UDim2.new(0.65, -10, 1, 0),
            Position = UDim2.fromOffset(10, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "Ready — LA MATANZA // dev h4h4hh4h4hh4",
            TextColor3 = P.Accent,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, footer)
        newInst("TextLabel", {
            Size = UDim2.new(0.35, -10, 1, 0),
            Position = UDim2.new(0.65, 0, 0, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "lamatanza · F1 hide",
            TextColor3 = P.Muted,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Right,
        }, footer)

        local tabDefs = {
            { name = "FARM",     build = buildTabFarm },
            { name = "UPGRADES", build = buildTabUpgrades },
            { name = "VISUALS",  build = buildTabVisuals },
            { name = "MISC",     build = buildTabPlayer },
            { name = "SCANNER",  build = buildTabScanner },
            { name = "CONFIG",   build = buildTabConfig },
        }

        local tabBtns = {}
        local function selectTab(idx)
            ui.activeTab = idx
            for i, p in ipairs(ui.tabs) do
                p.Visible = (i == idx)
            end
            for i, b in ipairs(tabBtns) do
                local active = (i == idx)
                b.btn.BackgroundColor3 = active and P.Group or P.Sidebar
                b.bar.Visible = active
                b.txt.TextColor3 = active and P.Accent or P.Muted
            end
        end

        for i, def in ipairs(tabDefs) do
            local btn = newInst("TextButton", {
                Size = UDim2.new(1, -1, 0, 36),
                Position = UDim2.fromOffset(0, 8 + (i - 1) * 38),
                BackgroundColor3 = (i == 1) and P.Group or P.Sidebar,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
            }, sidebar)
            local bar = newInst("Frame", {
                Size = UDim2.new(0, 2, 1, -4),
                Position = UDim2.fromOffset(1, 2),
                BackgroundColor3 = P.Accent,
                BorderSizePixel = 0,
                Visible = (i == 1),
            }, btn)
            local txt = newInst("TextLabel", {
                Size = UDim2.new(1, -12, 1, 0),
                Position = UDim2.fromOffset(10, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.Code,
                Text = def.name,
                TextColor3 = (i == 1) and P.Accent or P.Muted,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, btn)
            tabBtns[i] = { btn = btn, bar = bar, txt = txt }
            local page, left, right = makeTabPage(contentArea, i)
            ui.tabs[i] = page
            def.build(left, right)
            Compat.trackConn(State, btn.MouseButton1Click:Connect(function()
                selectTab(i)
            end))
        end

        -- Brand mark at bottom of sidebar
        newInst("TextLabel", {
            Size = UDim2.new(1, -8, 0, 14),
            Position = UDim2.new(0, 4, 1, -30),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "lamatanza",
            TextColor3 = P.Accent,
            TextSize = 11,
        }, sidebar)
        newInst("TextLabel", {
            Size = UDim2.new(1, -8, 0, 14),
            Position = UDim2.new(0, 4, 1, -16),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "dev h4h4hh4h4hh4",
            TextColor3 = P.Muted,
            TextSize = 10,
        }, sidebar)

        ui.refreshMenusList()
        ui.refreshSpyList()
        ui.syncAll()
        return gui
    end

    function ui.updateDynamicLabels()
        for _, item in ipairs(ui.dynamicLabels) do
            if item.label and item.label.Parent then
                local ok, txt = pcall(item.getter)
                if ok and txt ~= nil then
                    item.label.Text = tostring(txt)
                end
            end
        end
    end

    return ui
end

return createUI
