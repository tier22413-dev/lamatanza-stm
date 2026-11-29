--!nonstrict
-- 06_main.lua - Entrypoint & runtime orchestrator for LA MATANZA // Sweep The Moon
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function bootstrap(Modules)
    local Compat    = type(Modules["00_compat"]) == "function" and Modules["00_compat"]() or Modules["00_compat"]
    local env       = Compat.getEnv()

    if type(env.LaMatanzaSTM) == "table" and type(env.LaMatanzaSTM.Unload) == "function" then
        pcall(env.LaMatanzaSTM.Unload)
    end

    local RunService = Compat.service("RunService")
    local UIS        = Compat.service("UserInputService")

    local State     = Compat.createState()
    local Scanner   = Modules["01_scanner"](Compat, State)
    local Farm      = Modules["02_farm"](Compat, State, Scanner)
    local Shop      = Modules["03_shop"](Compat, State, Scanner)
    local PlayerEsp = Modules["04_player_esp"](Compat, State, Scanner)

    Compat.loadConfig("default", State.cfg)
    State.cfg.menu_visible = true
    State.cfg.remote_spy   = false -- keep spy off until user arms it in SCANNER tab

    local ui = nil

    local function unloadAll()
        if not State.running then return end
        State.running = false
        State.cfg.auto_sweep = false
        State.cfg.auto_upgrade = false
        State.cfg.auto_roll_class = false
        State.cfg.remote_spy = false

        pcall(PlayerEsp.cleanup)
        for _, conn in ipairs(State.connections) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(State.connections)

        for _, fn in ipairs(State.cleanupFns) do
            pcall(fn)
        end
        table.clear(State.cleanupFns)

        if ui and ui.gui then
            pcall(function() ui.gui:Destroy() end)
        end
        if env.LaMatanzaSTM and env.LaMatanzaSTM.State == State then
            env.LaMatanzaSTM = nil
        end
    end

    local Actions = {
        unload = unloadAll,
        forceDepositNow = function()
            task.spawn(function() Farm.forceDepositNow() end)
        end,
        forceEmptyDocksNow = function()
            task.spawn(function()
                local n = Farm.forceEmptyDocksNow()
                if ui then ui.toast("Emptied " .. tostring(n) .. " dock(s)", false) end
            end)
        end,
        runUpgradePassNow = function()
            task.spawn(function()
                local n = Shop.buyUpgradesStep()
                if ui then ui.toast("Upgrades executed: " .. tostring(n), false) end
            end)
        end,
        rollClassOnce = function()
            task.spawn(function() Shop.rollClassOnce() end)
        end,
        openNearestShop = function()
            task.spawn(function() Shop.openNearestShop() end)
        end,
        teleportTo = function(kind)
            local ok = PlayerEsp.teleportTo(kind)
            if ui then ui.toast(ok and ("Teleported -> " .. kind) or ("Not found: " .. kind), not ok) end
        end,
        rescanWorld = function()
            Scanner.refreshAll()
            if ui then
                ui.toast(string.format("Found %d tiles, %d deposits, %d remotes", #Scanner.tiles, #Scanner.deposits, #Scanner.remotes), false)
            end
        end,
        copyDumpReport = function()
            local rep = Scanner.generateDumpReport()
            local ok = Compat.setClipboard(rep)
            if ui then
                ui.toast(ok and "Full dump copied to clipboard!" or "Dump built (clipboard unavailable)", not ok)
            end
        end,
        setRemoteSpy = function(enabled)
            local ok = Scanner.setRemoteSpy(enabled)
            if ui then
                ui.toast(enabled and (ok and "Remote Spy armed" or "Hook unavailable") or "Remote Spy paused", enabled and not ok)
            end
        end,
        learnSpyEntry = function(entry)
            local role = Scanner.classifyRemote(entry.inst)
            if role == "other" then role = "sweep" end
            Scanner.learnEntryAs(role, entry)
            return role
        end,
        toggleGameMenu = function(menuObj)
            PlayerEsp.toggleGameMenu(menuObj)
        end,
        getMenus = function()
            return Scanner.gameMenus
        end,
        counts = function()
            return {
                tiles = #Scanner.tiles,
                deposits = #Scanner.deposits,
                docks = #Scanner.docks,
                shops = #Scanner.shops,
                remotes = #Scanner.remotes,
            }
        end,
    }

    ui = Modules["05_ui"](Compat, State, Actions)
    State.uiApi = ui
    local okUi, uiErr = pcall(ui.build)
    if not okUi then
        warn("[LA MATANZA] UI build error:", uiErr)
    end

    pcall(Scanner.refreshAll)
    if ui then
        pcall(ui.refreshMenusList)
        pcall(ui.updateDynamicLabels)
    end

    pcall(PlayerEsp.setupAntiAfk)
    pcall(PlayerEsp.setupESP)

    -- Toggle key listener
    if UIS then
        Compat.trackConn(State, UIS.InputBegan:Connect(function(inp, gameProcessed)
            if gameProcessed then return end
            local targetKey = Enum.KeyCode[State.cfg.toggle_key] or Enum.KeyCode.RightShift
            if inp.KeyCode == targetKey then
                ui.toggle()
            end
        end))
    end

    -- Render / Movement / Telemetry Heartbeat
    local lastUiTick = 0
    if RunService then
        Compat.trackConn(State, RunService.Heartbeat:Connect(function(dt)
            if not State.running then return end
            if dt and dt > 0.0001 then
                local instFps = 1 / dt
                State.stats.fps = State.stats.fps * 0.9 + instFps * 0.1
            end
            pcall(PlayerEsp.stepMovement, dt)

            local now = os.clock()
            if now - lastUiTick >= 0.15 then
                lastUiTick = now
                pcall(ui.updateDynamicLabels)
            end
        end))
    end

    -- Fast Sweep Loop
    task.spawn(function()
        while State.running do
            local ok, err = pcall(Farm.stepOnce)
            if not ok then
                Compat.setStatus(State, "Sweep err: " .. tostring(err):sub(1, 36))
            end
            local waitS = math.max(0.015, (State.cfg.sweep_delay_ms or 45) / 1000)
            task.wait(waitS)
        end
    end)

    -- Upgrades & Class Roll Loop
    task.spawn(function()
        while State.running do
            if State.cfg.auto_upgrade then
                pcall(Shop.buyUpgradesStep)
            end
            if State.cfg.auto_roll_class then
                pcall(Shop.rollClassOnce)
            end
            task.wait(math.max(0.4, State.cfg.upgrade_interval or 2.0))
        end
    end)

    -- Light Periodic Rescan Loop
    task.spawn(function()
        while State.running do
            task.wait(5)
            if not State.running then break end
            pcall(Scanner.scanWorkspace)
        end
    end)

    local api = {
        State     = State,
        Compat    = Compat,
        Scanner   = Scanner,
        Farm      = Farm,
        Shop      = Shop,
        PlayerEsp = PlayerEsp,
        UI        = ui,
        Actions   = Actions,
        Unload    = unloadAll,
    }
    env.LaMatanzaSTM = api
    return api
end

return bootstrap
