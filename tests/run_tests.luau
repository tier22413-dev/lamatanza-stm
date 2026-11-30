--!nonstrict
-- tests/run_tests.luau - End-to-end automated verification of LaMatanza_SweepTheMoon.lua

local Mock = require("./mock_roblox")

return function(bundleSource, probeSource)
    local world = Mock.install()
    local Enum = world.env.Enum
    local passed = 0
    local failed = 0

    local function check(name, cond, detail)
        if cond then
            passed = passed + 1
            print("[PASS] " .. name)
        else
            failed = failed + 1
            print("[FAIL] " .. name .. (detail and (" -> " .. tostring(detail)) or ""))
        end
    end

    -- 1. Execute the bundled single-file script inside our Potassium+Roblox sandbox env
    local chunk, loadErr = loadstring(bundleSource, "LaMatanza_SweepTheMoon.lua")
    check("Bundle parses cleanly", chunk ~= nil, loadErr)
    if not chunk then error(tostring(loadErr)) end

    setfenv(chunk, world.env)
    local okRun, api = pcall(chunk)
    check("Bundle executes cleanly", okRun and type(api) == "table", okRun and "missing table" or api)
    if not okRun or type(api) ~= "table" then error(tostring(api)) end

-- 2. Verify UI & exact LA MATANZA theme
local gui = world.hui:FindFirstChild("LaMatanzaSTM")
check("ScreenGui created inside gethui()", gui ~= nil)
local mainWin = gui and gui:FindFirstChild("MainWindow")
check("MainWindow created & visible", mainWin ~= nil and mainWin.Visible == true)
check("4x4 carbon asset generated", world.getVfs()["lamatanza_stm/carbon4x4.bmp"] ~= nil)

local wm = gui and gui:FindFirstChild("Watermark")
check("Watermark visible", wm ~= nil and wm.Visible == true)
check("Lime accent #7BC215 matches", api.Compat.Palette.Accent.R > 0.48 and api.Compat.Palette.Accent.G > 0.75)

-- 3. Verify Scanner discovery
check("Context detected as Moon", api.State.context == "Moon", api.State.context)
check("Found all 7 dirty tiles (baseplate ignored)", #api.Scanner.tiles == 7, "tiles=" .. #api.Scanner.tiles)
check("Found DepositRing", #api.Scanner.deposits == 1, "dep=" .. #api.Scanner.deposits)
check("Found RobotDock_1", #api.Scanner.docks == 1, "docks=" .. #api.Scanner.docks)
check("Found UpgradeKiosk", #api.Scanner.shops == 1, "shops=" .. #api.Scanner.shops)
check("Found Remotes", #api.Scanner.remotes >= 2, "remotes=" .. #api.Scanner.remotes)
check("Found Game Menu (UpgradeShop)", #api.Scanner.gameMenus >= 1, "menus=" .. #api.Scanner.gameMenus)

-- 4. Verify Fast Sweep & Quadrant-First + Auto Deposit
api.State.cfg.auto_sweep = true
api.State.cfg.quadrant_first = true
api.State.cfg.use_touch_aura = false -- test deterministic tile-by-tile clearing + canister fill
api.State.cfg.deposit_pct = 90
api.State.cfg.return_after_sell = true

-- Sweep 4 tiles (10 dust each = 40/40 canister -> 100%)
for _ = 1, 4 do
    api.Farm.stepOnce()
end
check("Best brush auto-equipped (TBarBrush)", api.Scanner.getEquippedTool().Name == "TBarBrush")
check("Canister filled to 40/40 (100%)", api.State.stats.canisterPct >= 99.9, "pct=" .. api.State.stats.canisterPct)

-- Next step must auto-deposit at DepositRing -> +400 cash & empty canister -> return!
api.Farm.stepOnce()
check("Auto Deposit emptied canister & added $400", world.canCur.Value == 0 and world.cashVal.Value == 600, "cash=" .. world.cashVal.Value)
check("Deposits counter incremented", api.State.stats.depositsCount == 1)

-- Sweep remaining 3 tiles in QuadrantB (allows smooth zero-drift steps + warp frame)
for _ = 1, 10 do
    api.Farm.stepOnce()
end
api.Scanner.scanWorkspace()
check("All 7 tiles cleared across both quadrants", #api.Scanner.tiles == 0, "left=" .. #api.Scanner.tiles)

-- 5. Verify Dock Emptying
api.Farm.forceEmptyDocksNow()
check("Robot Dock triggered cleanly", world.dockPrompt._triggeredCount >= 1)

-- 6. Verify Auto Upgrades (Free-First + Cash Reserve)
api.State.cfg.cash_reserve = 500 -- available cash = 600 - 500 = $100 (can buy Free + $50 Payout, must NOT buy $150 Canister or $500 Speed!)
local bought = api.Shop.buyUpgradesStep()
check("Upgrades bought free + $50 while obeying $500 reserve", bought >= 2 and world.btnFree._bought == 1 and world.btnPayout._bought == 1 and world.btnCan._bought == 0 and world.btnSpeed._bought == 0,
    string.format("cash=%d free=%d pay=%d can=%d spd=%d", world.cashVal.Value, world.btnFree._bought, world.btnPayout._bought, world.btnCan._bought, world.btnSpeed._bought))

-- 7. Verify Lobby Class Roll
api.Shop.rollClassOnce()
check("Class Roll remote fired", world.remRoll._calls == 1)

-- 8. Verify Player Movement, Tool Sweep Speed Lock, DrawingImmediate ESP, Anti-AFK, UI Toggle Key
api.State.cfg.auto_sweep = false
api.State.cfg.auto_100_moon = false
api.State.cfg.speed_enabled = false
api.State.cfg.sweep_speed_boost = true
api.State.cfg.sweep_speed_val = 65
api.PlayerEsp.stepMovement(0.016)
world.hum.WalkSpeed = 8 -- Simulate game trying to slow player down while sweeping with toothbrush!
check("Tool Sweep Speed Lock overrides game slowdown (8 -> 65)", world.hum.WalkSpeed == 65, "spd=" .. tostring(world.hum.WalkSpeed))

api.State.cfg.speed_enabled = true
api.State.cfg.walk_speed = 64
api.State.cfg.esp_enabled = true
api.PlayerEsp.stepMovement(0.016)
check("WalkSpeed applied", world.hum.WalkSpeed == 64)

-- Test native Sweep The Moon Vehicle Model attribute boost (Speed/Accel/TurnRate) without ejecting driver!
local mockCar = world.env.Instance.new("Model")
mockCar.Name = "Bay2Vehicle"
mockCar.Parent = world.Workspace
mockCar:SetAttribute("Speed", 22)
mockCar:SetAttribute("Accel", 0.6)
mockCar:SetAttribute("TurnRate", 1.05)
mockCar:SetAttribute("Reverse", 0.4)
mockCar:SetAttribute("HeadReach", 2.5)
mockCar:SetAttribute("Hover", true)
mockCar:SetAttribute("HoverState", "hover")
local mockSeat = world.env.Instance.new("VehicleSeat")
mockSeat.Name = "DriverSeat"
mockSeat.Parent = mockCar
mockSeat.CFrame = world.env.CFrame.new(0, 3, 0)
world.hrp.CFrame = world.env.CFrame.new(0, 3, 0)
world.hum.SeatPart = mockSeat
api.State.cfg.vehicle_boost = true
api.State.cfg.vehicle_anti_eject = true
api.State.cfg.vehicle_safe_sweep = false
api.State.cfg.vehicle_speed = 150
api.State.cfg.vehicle_accel = 0.25
api.State.cfg.vehicle_turn = 1.8
api.PlayerEsp.stepMovement(0.05)
check("Native Vehicle Speed/Accel/TurnRate calibrated without ejecting",
    mockCar:GetAttribute("Speed") == 150 and math.abs((mockCar:GetAttribute("Accel") or 0) - 0.25) < 0.01 and math.abs((mockCar:GetAttribute("TurnRate") or 0) - 1.8) < 0.01 and world.hum.SeatPart == mockSeat,
    "spd=" .. tostring(mockCar:GetAttribute("Speed")))
-- Test Safe Sweep (0 Refused) & Turbo Transit HeadReach guard
api.State.cfg.vehicle_safe_sweep = true
api.State.vehCtrl.suppressCarve = true
api.PlayerEsp.stepMovement(0.05)
local turboSpd = mockCar:GetAttribute("Speed")
local turboReach = mockCar:GetAttribute("HeadReach")
api.State.vehCtrl.suppressCarve = false
mockCar:SetAttribute("BudgetDebt", 3.5)
api.PlayerEsp.stepMovement(0.05)
local safeSpd = mockCar:GetAttribute("Speed")
local safeReach = mockCar:GetAttribute("HeadReach")
check("UFO Turbo Transit vs Safe Sweep 0-Refused guard works",
    turboSpd == 150 and turboReach == nil and safeSpd < 30 and safeReach == 2.5,
    string.format("tSpd=%s tReach=%s sSpd=%s sReach=%s", tostring(turboSpd), tostring(turboReach), tostring(safeSpd), tostring(safeReach)))
-- Test unexpected dismount from > 28 studs away (e.g. 120 studs): must snap back and re-seat!
world.hum.SeatPart = nil
world.hrp.CFrame = world.env.CFrame.new(120, 25, 120)
api.PlayerEsp.stepMovement(0.05)
check("Vehicle Anti-Eject re-seats driver even >100 studs away",
    world.hum.SeatPart == mockSeat and (mockSeat.Position - world.hrp.Position).Magnitude < 1,
    string.format("seat=%s dist=%.1f",
        tostring(world.hum.SeatPart), (mockSeat.Position - world.hrp.Position).Magnitude))
api.State.cfg.vehicle_anti_eject = false
api.PlayerEsp.allowIntentionalExit(0.1)
world.hum.SeatPart = nil
-- Test native Sweep The Moon StatSheets sequential priority (ignores walkSpeed, prioritizes Brush/Bag/Money) & Vehicle Steering
local ReplicatedStorage = world.env.game:GetService("ReplicatedStorage")
local ss = world.env.Instance.new("Folder"); ss.Name = "StatSheets"; ss.Parent = ReplicatedStorage
local mySheet = world.env.Instance.new("Folder"); mySheet.Name = tostring(world.lp.UserId); mySheet.Parent = ss
local function addStat(name, lv, maxLv, price, screen)
    local c = world.env.Instance.new("Configuration"); c.Name = name; c.Parent = mySheet
    c:SetAttribute("Level", lv); c:SetAttribute("MaxLevel", maxLv); c:SetAttribute("Price", price); c:SetAttribute("Screen", screen); c:SetAttribute("Label", name)
end
addStat("brush", 1, 5, 30, "toolShop")
addStat("canister", 1, 6, 20, "upgradeComputer")
addStat("walkSpeed", 0, 3, 80, "upgradeComputer")
addStat("payout", 0, 3, 300, "upgradeComputer")
api.State.cfg.upgrade_speed = false
api.State.cfg.auto_buy_brushes = true
local seqPlan = api.Shop.getSequentialCandidates()
local hasWalkSpeed = false
for _, item in ipairs(seqPlan) do
    if item.key == "walkSpeed" then hasWalkSpeed = true end
end
check("Sequential plan excludes walkSpeed when upgrade_speed=false", not hasWalkSpeed and #seqPlan >= 3 and seqPlan[1].key == "brush")
ss:Destroy()

local thr, str = api.Farm.computeVehicleSteer(world.env.Vector3.new(0, 0, 0), world.env.Vector3.new(0, 0, -1), world.env.Vector3.new(20, 0, -20))
check("Vehicle AutoFarm steering produces valid forward+steer", thr > 0 and math.abs(str) > 0.1)

local secJob = api.Farm.buildSectorJob(64, 64, 2)
check("Sector 16x16 square builder covers full cell with serpentine passes",
    secJob.isSector and secJob.minX == 1024 and secJob.maxX == 1040 and #secJob.waypoints >= 4)

-- Test CentralBuilding Attachment Prompt discovery (UpgradeComputerPrompt & ToolRackPrompt)
local mockCb = world.env.Instance.new("Folder"); mockCb.Name = "CentralBuilding"; mockCb.Parent = world.Workspace
local mockAtt = world.env.Instance.new("Attachment"); mockAtt.Parent = mockCb
local mockUp = world.env.Instance.new("ProximityPrompt"); mockUp.Name = "UpgradeComputerPrompt"; mockUp.Parent = mockAtt
local mockTr = world.env.Instance.new("ProximityPrompt"); mockTr.Name = "ToolRackPrompt"; mockTr.Parent = mockAtt
api.Scanner.scanWorkspace(false)
check("Scanner discovers CentralBuilding Attachment Prompts",
    api.Scanner.upgradeComputer ~= nil and api.Scanner.upgradeComputer.prompt == mockUp and api.Scanner.toolRack ~= nil and api.Scanner.toolRack.prompt == mockTr)
mockCb:Destroy()

-- 11. Verify auto_upgrade / auto_buy_brushes / auto_buy_vehicles off-switch respected vs manual
local prevUp, prevBr, prevVeh = api.State.cfg.auto_upgrade, api.State.cfg.auto_buy_brushes, api.State.cfg.auto_buy_vehicles
local prevCash = world.cashVal.Value
api.State.cfg.auto_upgrade = false
api.State.cfg.auto_buy_brushes = false
api.State.cfg.auto_buy_vehicles = false
api.State.cfg.cash_reserve = 0
world.cashVal.Value = 5000
api.Scanner.refreshStats(true)
local autoOffBought = api.Shop.buyUpgradesStep(false)
check("Shop.buyUpgradesStep(false) buys nothing when all auto toggles are off", autoOffBought == 0)
local manualBought = api.Shop.buyUpgradesStep(true)
api.State.cfg.auto_upgrade = prevUp
api.State.cfg.auto_buy_brushes = prevBr
api.State.cfg.auto_buy_vehicles = prevVeh
world.cashVal.Value = prevCash
check("Shop.buyUpgradesStep(true) still runs manually", manualBought ~= nil and manualBought >= 1)

-- 12. Verify Infinite Canister detection & KG sell threshold
api.Farm.resetVisited()
world.lp:SetAttribute("CanisterInfinite", true)
world.lp:SetAttribute("CanisterKg", 150)
world.lp:SetAttribute("CanisterMaxKg", 0)
api.Scanner.refreshStats(true)
check("Scanner detects CanisterInfinite and preserves canisterCur", api.State.stats.isInfiniteBag == true and api.State.stats.canisterCur == 150)
api.State.cfg.deposit_kg = 100
local shouldSellLow = api.Farm.shouldTriggerDeposit()
api.State.cfg.deposit_kg = 200
local shouldSellHigh = api.Farm.shouldTriggerDeposit()
check("Infinite Bag KG threshold triggers deposit at >= deposit_kg", shouldSellLow == true and shouldSellHigh == false)
world.lp:SetAttribute("CanisterInfinite", nil)
world.lp:SetAttribute("CanisterKg", nil)
world.lp:SetAttribute("CanisterMaxKg", nil)
api.Scanner.refreshStats(true)

-- 13. Verify Vehicle AutoFarm steering signs (Right = +steer -> D, Left = -steer -> A)
local thrR, strR = api.Farm.computeVehicleSteer(world.env.Vector3.new(0, 0, 0), world.env.Vector3.new(0, 0, -1), world.env.Vector3.new(20, 0, -20))
local thrL, strL = api.Farm.computeVehicleSteer(world.env.Vector3.new(0, 0, 0), world.env.Vector3.new(0, 0, -1), world.env.Vector3.new(-20, 0, -20))
check("Vehicle steer sign matches Roblox A(-)/D(+)", thrR > 0 and strR > 0.12 and thrL > 0 and strL < -0.12)

world.paintSig:Fire()
check("DrawingImmediate ESP painted markers", world.getPaintDraws() > 0, "draws=" .. world.getPaintDraws())
world.lp.Idled:Fire()
check("Anti-AFK VirtualUser triggered", world.VirtualUser._captures == 1 and world.VirtualUser._clicks == 1)

world.UIS.InputBegan:Fire({ KeyCode = Enum.KeyCode.F1 }, false)
check("F1 toggles Menu visibility OFF", mainWin.Visible == false)
world.UIS.InputBegan:Fire({ KeyCode = Enum.KeyCode.F1 }, false)
check("F1 toggles Menu visibility ON", mainWin.Visible == true)

-- 9. Config Save / Load Round-Trip
api.State.cfg.walk_speed = 88
api.Compat.saveConfig("default", api.State.cfg)
api.State.cfg.walk_speed = 16
local loaded = api.Compat.loadConfig("default", api.State.cfg)
check("Config JSON save/load preserves walk_speed=88", loaded and api.State.cfg.walk_speed == 88)

-- 10. Interactive UI Widgets, Tabs & Remote Spy Learner
local toggleSweep = gui:FindFirstChild("Toggle_auto_sweep", true)
check("UI Toggle_auto_sweep exists", toggleSweep ~= nil)
if toggleSweep then
    local before = api.State.cfg.auto_sweep
    toggleSweep.MouseButton1Click:Fire()
    check("UI Toggle click flips State.cfg.auto_sweep", api.State.cfg.auto_sweep == (not before))
end

local dropMode = gui:FindFirstChild("Select_sweep_mode", true)
local dropBtn = dropMode and dropMode:FindFirstChildOfClass("TextButton")
if dropBtn then
    local prevMode = api.State.cfg.sweep_mode
    dropBtn.MouseButton1Click:Fire()
    check("UI Dropdown click cycles sweep_mode", api.State.cfg.sweep_mode ~= prevMode)
end

local sliderDelay = gui:FindFirstChild("Slider_sweep_delay_ms", true)
local sliderTrack = sliderDelay and sliderDelay:FindFirstChild("Track")
if sliderTrack then
    sliderTrack.InputBegan:Fire({ UserInputType = Enum.UserInputType.MouseButton1, Position = world.env.Vector2.new(50, 0) })
    check("UI Slider drag updates sweep_delay_ms", api.State.cfg.sweep_delay_ms == 135, "val=" .. tostring(api.State.cfg.sweep_delay_ms))
end

local dummySweep = world.env.Instance.new("RemoteEvent")
dummySweep.Name = "CustomSweepDust"
api.Scanner.recordSpyEntry(dummySweep, "FireServer", { "fast" })
check("Remote Spy captures call", #api.State.spyLog == 1)
local learnedRole = api.Actions.learnSpyEntry(api.State.spyLog[1])
check("Remote Learner maps CustomSweepDust as sweep", learnedRole == "sweep" and api.State.learned.sweepRemote == dummySweep)

-- 11. Full Dump Report, Re-exec Clean Replace & Clean Unload
api.Actions.copyDumpReport()
check("Full Dump Report copied", type(world.getClipboard()) == "string" and string.find(world.getClipboard(), "SWEEP THE MOON", 1, true) ~= nil)

local chunk2 = loadstring(bundleSource, "LaMatanza_SweepTheMoon.lua")
if chunk2 then setfenv(chunk2, world.env) end
local okRun2, api2 = pcall(chunk2)
check("Double execution cleanly replaces previous instance", okRun2 and type(api2) == "table" and api.State.running == false and api2.State.running == true)
api = api2

api.Unload()
check("Unload destroys ScreenGui & clears getgenv().LaMatanzaSTM", world.hui:FindFirstChild("LaMatanzaSTM") == nil and world.env.getgenv().LaMatanzaSTM == nil)

-- 12. Mid-tier executor profile (no gethui, CoreGui throws, Drawing.new fallback, Touch drag)
local midWorld = Mock.install({ profile = "midtier", viewW = 1024, viewH = 600 })
local midChunk = loadstring(bundleSource, "LaMatanza_SweepTheMoon.lua")
if midChunk then setfenv(midChunk, midWorld.env) end
local okMid, midApi = pcall(midChunk)
check("Mid-tier profile executes cleanly without gethui/DrawingImmediate", okMid and type(midApi) == "table", okMid and "missing table" or midApi)
if okMid and type(midApi) == "table" then
    check("Mid-tier mounts safely in PlayerGui when CoreGui denies Parent", midWorld.playerGui:FindFirstChild("LaMatanzaSTM") ~= nil)
    check("Mid-tier selects Drawing ESP renderer", midApi.Compat.probeCapabilities().espMode == "Drawing")
    midApi.State.cfg.esp_enabled = true
    midWorld.RunService.Heartbeat:Fire(0.016)
    check("Drawing.new fallback creates ESP primitives", midWorld.getDrawingObjs() > 0, "objs=" .. midWorld.getDrawingObjs())

    local pill = midWorld.playerGui:FindFirstChild("TogglePill", true)
    check("Floating TogglePill present for touch/no-keybind", pill ~= nil)
    if pill then
        pill.MouseButton1Click:Fire()
        check("TogglePill click hides menu", midApi.UI.main.Visible == false)
        pill.MouseButton1Click:Fire()
        check("TogglePill click shows menu", midApi.UI.main.Visible == true)
    end
    midApi.Unload()
    check("Mid-tier Unload removes PlayerGui ScreenGui", midWorld.playerGui:FindFirstChild("LaMatanzaSTM") == nil)
end

-- 13. Minimal Low-UNC + Mobile viewport (720x400, zero exploit functions, BillboardGui ESP)
local minWorld = Mock.install({ profile = "minimal", viewW = 720, viewH = 400 })
local minChunk = loadstring(bundleSource, "LaMatanza_SweepTheMoon.lua")
if minChunk then setfenv(minChunk, minWorld.env) end
local okMin, minApi = pcall(minChunk)
check("Minimal zero-UNC profile loads & runs without errors", okMin and type(minApi) == "table", okMin and "missing table" or minApi)
if okMin and type(minApi) == "table" then
    check("Minimal selects Billboard ESP fallback", minApi.Compat.probeCapabilities().espMode == "Billboard")
    check("Mobile viewport clamps MainWindow width & height", minApi.UI.main.Size.X.Offset <= 696 and minApi.UI.main.Size.Y.Offset <= 360)
    minApi.State.cfg.esp_enabled = true
    minWorld.RunService.Heartbeat:Fire(0.016)
    check("BillboardGui ESP container mounted", minWorld.playerGui:FindFirstChild("LaMatanzaESP") ~= nil)
    minApi.State.cfg.auto_sweep = true
    minApi.Farm.stepOnce()
    check("Minimal physical sweep warps cleanly without firetouchinterest", minWorld.hrp.Position.Magnitude > 0)
    minApi.Unload()
    check("Minimal Unload cleans both Menu & BillboardGui ESP", minWorld.playerGui:FindFirstChild("LaMatanzaSTM") == nil and minWorld.playerGui:FindFirstChild("LaMatanzaESP") == nil)
end

-- 14. Verify deploy/probe.lua deep inspector runs cleanly & produces complete report
if probeSource then
    local pWorld = Mock.install({ profile = "potassium" })
    local pChunk, pErr = loadstring(probeSource, "probe.lua")
    check("probe.lua parses cleanly", pChunk ~= nil, pErr)
    if pChunk then
        setfenv(pChunk, pWorld.env)
        local okP, errP = pcall(pChunk)
        check("probe.lua executes cleanly", okP, errP)
        local rep = pWorld.getVfs()["lamatanza_stm_probe.txt"]
        check("probe.lua writes lamatanza_stm_probe.txt & copies clipboard", type(rep) == "string" and rep == pWorld.getClipboard() and string.find(rep, "FAST PROBE", 1, true) ~= nil)
    end
end

print(string.format("\nTEST_SUMMARY: %d passed, %d failed", passed, failed))
if failed > 0 then
    error("Test suite failed!")
end
end
