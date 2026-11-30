--!nonstrict
-- 00_compat.lua - Potassium & Luau compatibility layer + shared state/config
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local M = {}

local function safeCall(fn, ...)
    if type(fn) ~= "function" then
        return false, nil
    end
    return pcall(fn, ...)
end

M.safeCall = safeCall

function M.getEnv()
    if type(getgenv) == "function" then
        local ok, res = pcall(getgenv)
        if ok and type(res) == "table" then
            return res
        end
    end
    return _G
end

function M.cloneref(obj)
    if obj == nil then
        return nil
    end
    if type(cloneref) == "function" then
        local ok, ref = pcall(cloneref, obj)
        if ok and ref ~= nil then
            return ref
        end
    end
    return obj
end

function M.service(name)
    return M.cloneref(game:GetService(name))
end

local cachedVehMod = nil
local lastVehModScan = -99

-- Locates ClientSystems.Vehicles controller table (provides native setDriveOverride / clearDriveOverride / status)
function M.getVehiclesModule()
    if type(cachedVehMod) == "table" and type(rawget(cachedVehMod, "setDriveOverride")) == "function" then
        return cachedVehMod
    end
    local now = os.clock()
    if (now - lastVehModScan) < 2.0 then
        return nil
    end
    lastVehModScan = now
    if type(getgc) == "function" then
        local okG, gc = pcall(getgc, true)
        if okG and type(gc) == "table" then
            for i = 1, #gc do
                local v = gc[i]
                if type(v) == "table" and rawget(v, "name") == "Vehicles" and type(rawget(v, "setDriveOverride")) == "function" then
                    cachedVehMod = v
                    return v
                end
            end
        end
    end
    return nil
end

function M.getUiContainers()
    local list = {}
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h ~= nil then
            table.insert(list, h)
        end
    end
    local okCore, core = pcall(function()
        return M.service("CoreGui")
    end)
    if okCore and core ~= nil then
        table.insert(list, core)
    end
    local players = nil
    pcall(function() players = M.service("Players") end)
    if players and players.LocalPlayer then
        local pg = M.getPlayerGui(players.LocalPlayer)
        if pg ~= nil then
            table.insert(list, pg)
        end
    end
    return list
end

function M.getHui()
    local list = M.getUiContainers()
    return list[1]
end

function M.findExistingGui(name)
    for _, c in ipairs(M.getUiContainers()) do
        local ok, found = pcall(function() return c:FindFirstChild(name) end)
        if ok and found then
            return found
        end
    end
    return nil
end

function M.mountGui(gui)
    if not gui then return nil end
    for _, container in ipairs(M.getUiContainers()) do
        local ok = pcall(function()
            gui.Parent = container
        end)
        -- NOTE: Never compare `gui.Parent == container` because `gethui()` / `cloneref()`
        -- returns a distinct proxy reference where `==` evaluates to false even on success!
        if ok and gui.Parent ~= nil then
            return gui.Parent
        end
    end
    return nil
end

function M.identifyExecutor()
    if type(identifyexecutor) == "function" then
        local ok, name, ver = pcall(identifyexecutor)
        if ok and name then
            return tostring(name) .. (ver and (" " .. tostring(ver)) or "")
        end
    end
    if type(getexecutorname) == "function" then
        local ok, name = pcall(getexecutorname)
        if ok and name then
            return tostring(name)
        end
    end
    if type(DrawingImmediate) == "table" or type(DrawingImmediate) == "userdata" then
        return "Potassium"
    end
    return "Universal Luau"
end

function M.hasFireTouch()
    return type(firetouchinterest) == "function"
end

function M.fireTouch(partA, partB)
    if not partA or not partB then
        return false
    end
    if type(firetouchinterest) == "function" then
        local ok = pcall(function()
            firetouchinterest(partA, partB, 0)
            firetouchinterest(partA, partB, 1)
        end)
        if ok then
            return true
        end
        ok = pcall(function()
            firetouchinterest(partA, partB, true)
            firetouchinterest(partA, partB, false)
        end)
        if ok then
            return true
        end
    end
    return false
end

function M.firePrompt(prompt)
    if not prompt then
        return false
    end
    if type(fireproximityprompt) == "function" then
        local ok = pcall(fireproximityprompt, prompt)
        if ok then
            return true
        end
    end
    local okNative = pcall(function()
        if type(prompt.InputHoldBegin) == "function" then
            prompt:InputHoldBegin()
            task.wait(tonumber(prompt.HoldDuration) or 0)
            prompt:InputHoldEnd()
        end
    end)
    return okNative
end

function M.fireClick(detector)
    if not detector then
        return false
    end
    if type(fireclickdetector) == "function" then
        local ok = pcall(fireclickdetector, detector)
        if ok then
            return true
        end
    end
    return false
end

function M.activateButton(btn)
    if not btn then return false end
    local fired = false
    if type(firesignal) == "function" then
        pcall(function()
            firesignal(btn.MouseButton1Click)
            fired = true
        end)
        pcall(function()
            firesignal(btn.Activated)
            fired = true
        end)
    end
    if type(getconnections) == "function" then
        for _, sig in ipairs({ btn.MouseButton1Click, btn.Activated }) do
            if sig then
                pcall(function()
                    for _, conn in ipairs(getconnections(sig)) do
                        if conn then
                            if type(conn.Fire) == "function" then
                                conn:Fire()
                                fired = true
                            elseif type(conn.Function) == "function" then
                                conn.Function()
                                fired = true
                            end
                        end
                    end
                end)
            end
        end
    end
    if not fired then
        pcall(function()
            local vim = M.service("VirtualInputManager")
            if vim and btn.AbsolutePosition and btn.AbsoluteSize then
                local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
                local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5
                vim:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
                vim:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
                fired = true
            end
        end)
    end
    return fired
end

function M.probeCapabilities()
    local espMode = "Billboard"
    if (type(DrawingImmediate) == "table" or type(DrawingImmediate) == "userdata") and type(DrawingImmediate.GetPaint) == "function" then
        espMode = "DrawingImmediate"
    elseif (type(Drawing) == "table" or type(Drawing) == "userdata") and type(Drawing.new) == "function" then
        espMode = "Drawing"
    end
    return {
        executor   = M.identifyExecutor(),
        espMode    = espMode,
        gethui     = type(gethui) == "function",
        firetouch  = type(firetouchinterest) == "function",
        fireprompt = type(fireproximityprompt) == "function",
        firesignal = type(firesignal) == "function",
        fs         = M.fsSupported(),
        hooks      = type(hookmetamethod) == "function",
    }
end

function M.setClipboard(txt)
    if type(setclipboard) == "function" then
        return pcall(setclipboard, tostring(txt))
    end
    return false
end

function M.fsSupported()
    return type(writefile) == "function" and type(readfile) == "function"
end

function M.ensureFolder(path)
    if type(isfolder) == "function" and type(makefolder) == "function" then
        local ok, exists = pcall(isfolder, path)
        if not ok or not exists then
            pcall(makefolder, path)
        end
    end
end

function M.writeText(path, content)
    if type(writefile) ~= "function" then
        return false
    end
    return pcall(writefile, path, content)
end

function M.readText(path)
    if type(readfile) ~= "function" then
        return nil
    end
    if type(isfile) == "function" then
        local ok, exists = pcall(isfile, path)
        if not ok or not exists then
            return nil
        end
    end
    local ok, data = pcall(readfile, path)
    if ok then
        return data
    end
    return nil
end

function M.writeBytes(path, bytes)
    return M.writeText(path, bytes)
end

function M.getCustomAsset(path)
    if type(getcustomasset) == "function" then
        local ok, asset = pcall(getcustomasset, path)
        if ok and type(asset) == "string" and #asset > 0 then
            return asset
        end
    end
    if type(getsynasset) == "function" then
        local ok, asset = pcall(getsynasset, path)
        if ok and type(asset) == "string" and #asset > 0 then
            return asset
        end
    end
    return nil
end

-- Minimal 4x4 BMP image (24bpp) matching LA MATANZA carbon dotted background (#141414 with #0F0F0F dot at 0,0)
-- Only used when FS + getcustomasset are available; falls back gracefully to solid #141414.
function M.createCarbonPatternAsset()
    if not M.fsSupported() or (type(getcustomasset) ~= "function" and type(getsynasset) ~= "function") then
        return nil
    end
    local ok, asset = pcall(function()
        M.ensureFolder("lamatanza_stm")
        local path = "lamatanza_stm/carbon4x4.bmp"
        local existing = M.readText(path)
        if not existing then
            local function u16(n)
                return string.char(n % 256, math.floor(n / 256) % 256)
            end
            local function u32(n)
                return string.char(
                    n % 256,
                    math.floor(n / 256) % 256,
                    math.floor(n / 65536) % 256,
                    math.floor(n / 16777216) % 256
                )
            end
            -- 4x4 RGB24 BMP: each row = 4*3 = 12 bytes (multiple of 4, zero padding).
            local dot = string.char(15, 15, 15) -- BGR (#0F0F0F)
            local bg  = string.char(20, 20, 20) -- BGR (#141414)
            local pixels = table.concat({
                bg, bg, bg, bg,
                bg, bg, bg, bg,
                bg, bg, dot, bg,
                dot, bg, bg, bg,
            })
            local size = 54 + #pixels
            local hdr = "BM" .. u32(size) .. u16(0) .. u16(0) .. u32(54)
                .. u32(40) .. u32(4) .. u32(4) .. u16(1) .. u16(24) .. u32(0) .. u32(#pixels)
                .. u32(2835) .. u32(2835) .. u32(0) .. u32(0)
            if not M.writeBytes(path, hdr .. pixels) then
                path = "lamatanza_carbon4x4.bmp"
                M.writeBytes(path, hdr .. pixels)
            end
        end
        return M.getCustomAsset(path)
    end)
    if ok then
        return asset
    end
    return nil
end

-- Exact LA MATANZA // dev h4h4hh4h4hh4 palette
M.Palette = {
    Black       = Color3.fromRGB(0, 0, 0),
    Edge        = Color3.fromRGB(60, 60, 60),
    Frame       = Color3.fromRGB(40, 40, 40),
    Border      = Color3.fromRGB(48, 48, 48),
    Bg          = Color3.fromRGB(20, 20, 20),
    Dots        = Color3.fromRGB(15, 15, 15),
    Sidebar     = Color3.fromRGB(16, 16, 16),
    Group       = Color3.fromRGB(23, 23, 23),
    Header      = Color3.fromRGB(26, 26, 26),
    Panel       = Color3.fromRGB(35, 35, 35),
    PanelBottom = Color3.fromRGB(25, 25, 25),
    PanelHover  = Color3.fromRGB(43, 43, 43),
    Off         = Color3.fromRGB(38, 38, 38),
    Text        = Color3.fromRGB(212, 212, 212),
    Muted       = Color3.fromRGB(148, 148, 148),
    Accent      = Color3.fromRGB(123, 194, 21), -- #7BC215 lime
    AccentSoft  = Color3.fromRGB(149, 184, 6),  -- #95B806
    AccentDark  = Color3.fromRGB(62, 86, 24),
    Err         = Color3.fromRGB(235, 82, 88),
    Gold        = Color3.fromRGB(255, 196, 62),
    Cyan        = Color3.fromRGB(59, 175, 222),
    Magenta     = Color3.fromRGB(202, 70, 205),
    LimeTop     = Color3.fromRGB(201, 227, 58),
}

function M.defaultConfig()
    return {
        -- Master Auto 100% Moon Loop (MISC)
        auto_100_moon       = false,
        auto_collect_shards = true,
        sweep_speed_boost   = true,          -- lock fast WalkSpeed even while sweeping with toothbrush/brush
        sweep_speed_val     = 65,            -- speed enforced during active tool sweep

        -- Fast Sweep Engine (Serpentine Lawnmower Rework)
        auto_sweep        = false,
        sector_farm       = true,            -- Farmear por Sectores (cuadro a cuadro 16x16 para cobrar Tile Bonus)
        sweep_mode        = "Lawnmower Glide", -- "Lawnmower Glide" | "Smart MoveTo" | "Radius Aura"
        quadrant_first    = true,
        glide_speed       = 115,             -- studs/sec ground sweep speed (40..320)
        lane_width        = 4.5,             -- studs between serpentine passes on a tile
        sweep_delay_ms    = 35,              -- tick interval ms
        hover_height      = 0.0,             -- extra height offset above ground (0 = natural feet on ground)
        aura_radius       = 36,              -- studs for radius/touch aura
        auto_equip_tool   = true,
        use_touch_aura    = true,
        use_remote_sweep  = true,

        -- Auto Sell / Deposit & Docks
        auto_deposit      = true,
        deposit_pct       = 92,              -- empty canister when >= X%
        deposit_by_kg     = false,           -- trigger sell by exact KG (auto-used for Infinite Canister pass!)
        deposit_kg        = 100,             -- sell threshold in KG for Infinite Bag / manual KG mode
        deposit_hold_ms   = 2400,            -- max wait ms while canister drains at IntakePad
        return_after_sell = true,
        auto_empty_docks  = false,
        dock_interval_s   = 5.0,

        -- Auto Upgrades & Shop (Sequential Logical Progression)
        auto_upgrade      = true,
        free_upgrades_1st = true,
        upgrade_priority  = "Income First",  -- "Balanced" | "Income First" | "Sweep Speed" | "Capacity First"
        upgrade_canister  = true,
        upgrade_speed     = false,           -- Ignore WalkSpeed computer upgrades (script already boosts WalkSpeed)
        auto_buy_brushes  = true,
        auto_buy_vehicles = false,
        sequential_prog   = true,
        farm_use_vehicle  = true,
        auto_enter_vehicle = false,
        cash_reserve      = 0,
        upgrade_interval  = 2.0,

        -- Lobby & Classes
        auto_roll_class   = false,
        target_class      = "Moon Marshal",  -- "Moon Marshal" | "Chief Engineer"
        shard_reserve     = 0,

        -- Visuals / ESP / HUD
        esp_enabled       = false,
        esp_target_tile   = true,
        esp_deposit       = true,
        esp_docks         = true,
        esp_special       = true,            -- golden tiles / meteors / shards
        esp_max_items     = 40,
        watermark         = true,

        -- Player & Vehicle
        speed_enabled     = false,
        walk_speed        = 44,
        jump_power        = 65,
        vehicle_boost     = true,
        vehicle_anti_eject = true,
        vehicle_safe_sweep = true,
        vehicle_speed     = 120,
        vehicle_accel     = 0.12,
        vehicle_turn      = 4.0,
        fly_enabled       = false,
        fly_speed         = 90,
        noclip            = false,
        anti_afk          = true,

        -- Inspector / Remote Spy
        remote_spy        = false,
        auto_learn_remote = false,

        -- UI & Profiles
        menu_visible      = true,
        toggle_key        = "F1",
        language          = "ES",
    }
end

function M.encodeJson(tbl)
    local ok, hs = pcall(M.service, "HttpService")
    if ok and hs and hs.JSONEncode then
        local okEnc, json = pcall(function()
            return hs:JSONEncode(tbl)
        end)
        if okEnc and type(json) == "string" then
            return json
        end
    end
    local parts = { "{" }
    local first = true
    for k, v in pairs(tbl) do
        if type(v) == "boolean" or type(v) == "number" or type(v) == "string" then
            if not first then table.insert(parts, ",") end
            first = false
            local valStr = type(v) == "string" and ('"' .. v:gsub('"', '\\"') .. '"') or tostring(v)
            table.insert(parts, '"' .. tostring(k) .. '":' .. valStr)
        end
    end
    table.insert(parts, "}")
    return table.concat(parts)
end

function M.getPlayerGui(lp)
    if not lp then return nil end
    return lp:FindFirstChildOfClass("PlayerGui") or lp:FindFirstChild("PlayerGui")
end

function M.getBackpack(lp)
    if not lp then return nil end
    return lp:FindFirstChildOfClass("Backpack") or lp:FindFirstChild("Backpack")
end

function M.decodeJson(str)
    if type(str) ~= "string" or #str == 0 then
        return nil
    end
    local ok, hs = pcall(M.service, "HttpService")
    if ok and hs and hs.JSONDecode then
        local okDec, res = pcall(function()
            return hs:JSONDecode(str)
        end)
        if okDec and type(res) == "table" then
            return res
        end
    end
    -- Pure-Luau fallback parser for flat config JSON objects (no Lua regex '|' quirks)
    local out = {}
    local matched = false
    local pos = 1
    local len = #str
    while pos <= len do
        local ks, ke, key = string.find(str, '"([%w_]+)"%s*:%s*', pos)
        if not ks then
            break
        end
        pos = ke + 1
        local ch = string.sub(str, pos, pos)
        if ch == '"' then
            local valStart = pos + 1
            local i = valStart
            local buf = {}
            while i <= len do
                local c = string.sub(str, i, i)
                if c == "\\" and i < len then
                    table.insert(buf, string.sub(str, i + 1, i + 1))
                    i = i + 2
                elseif c == '"' then
                    pos = i + 1
                    break
                else
                    table.insert(buf, c)
                    i = i + 1
                end
            end
            out[key] = table.concat(buf)
            matched = true
        else
            local _, te, tok = string.find(str, "^([%w%.%-]+)", pos)
            if tok == "true" then
                out[key] = true
                matched = true
                pos = te + 1
            elseif tok == "false" then
                out[key] = false
                matched = true
                pos = te + 1
            elseif tok then
                local num = tonumber(tok)
                if num ~= nil then
                    out[key] = num
                    matched = true
                end
                pos = te + 1
            else
                pos = pos + 1
            end
        end
    end
    if matched then
        return out
    end
    return nil
end

function M.saveConfig(profileName, cfg)
    M.ensureFolder("lamatanza_stm")
    local name = (profileName and #profileName > 0) and profileName or "default"
    local json = M.encodeJson(cfg)
    if M.writeText("lamatanza_stm/cfg_" .. name .. ".json", json) then
        return true
    end
    return M.writeText("lamatanza_stm_cfg_" .. name .. ".json", json)
end

function M.loadConfig(profileName, cfg)
    local name = (profileName and #profileName > 0) and profileName or "default"
    local raw = M.readText("lamatanza_stm/cfg_" .. name .. ".json")
        or M.readText("lamatanza_stm_cfg_" .. name .. ".json")
    local parsed = M.decodeJson(raw)
    if type(parsed) ~= "table" then
        return false
    end
    local def = M.defaultConfig()
    for k, v in pairs(parsed) do
        if def[k] ~= nil and type(def[k]) == type(v) then
            cfg[k] = v
        end
    end
    return true
end

function M.createState()
    return {
        placeId = tonumber(game.PlaceId) or 0,
        context = "Unknown", -- "Moon" | "Lobby"
        running = true,
        cfg = M.defaultConfig(),
        stats = {
            cash = 0,
            shards = 0,
            canisterCur = 0,
            canisterMax = 0,
            canisterPct = 0,
            cleanPct = 0,
            dirtyCount = 0,
            cleanedSession = 0,
            tilesPerMin = 0,
            etaText = "--:--",
            depositsCount = 0,
            upgradesCount = 0,
            docksCount = 0,
            isInfiniteBag = false,
            fps = 60,
            actionStatus = "Idle — ready",
        },
        learned = {
            sweepRemote = nil,
            sweepArgs = nil,
            depositRemote = nil,
            depositArgs = nil,
            upgradeRemote = nil,
            upgradeArgs = nil,
            dockRemote = nil,
            rollRemote = nil,
        },
        spyLog = {},
        connections = {},
        cleanupFns = {},
        uiApi = nil,
        seatLocked = false,
        vehCtrl = {
            suppressCarve = false,
            sharpTurn = false,
            lastRefusedCount = 0,
        },
    }
end

function M.trackConn(state, conn)
    if conn then
        table.insert(state.connections, conn)
    end
    return conn
end

function M.trackCleanup(state, fn)
    if type(fn) == "function" then
        table.insert(state.cleanupFns, fn)
    end
end

function M.setStatus(state, msg)
    state.stats.actionStatus = msg
end

return M
