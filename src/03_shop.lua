--!nonstrict
-- 03_shop.lua - Sequential Progression (Bag/Money Computer Upgrades -> Brushes -> Bay Vehicles)
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createShop(Compat, State, Scanner)
    local Players = Compat.service("Players")
    local Sh = {}

    local priorityTables = {
        ["Balanced"]       = { "payout", "cellbonus", "tile", "canister", "headwidth", "headpower", "brush" },
        ["Income First"]   = { "cellbonus", "payout", "tile", "bonus", "canister", "brush", "headwidth" },
        ["Sweep Speed"]    = { "brush", "headwidth", "headpower", "canister", "payout", "cellbonus" },
        ["Capacity First"] = { "canister", "capacity", "tank", "payout", "cellbonus", "brush", "headwidth" },
    }

    local function extractCostFromContainer(container)
        if not container then return nil end
        local costAttr = nil
        pcall(function()
            costAttr = container:GetAttribute("Cost") or container:GetAttribute("Price") or container:GetAttribute("CashCost")
        end)
        if type(costAttr) == "number" then return costAttr end

        for _, d in ipairs(container:GetDescendants()) do
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                local lt = string.lower(d.Text or "")
                if string.find(lt, "free", 1, true) then
                    return 0
                end
                local num, suf = lt:match("%$?%s*([%d%.,]+)%s*([kmbt]?)")
                if num then
                    local clean = tonumber((num:gsub(",", "")))
                    if clean then
                        if suf == "k" then clean = clean * 1e3
                        elseif suf == "m" then clean = clean * 1e6
                        elseif suf == "b" then clean = clean * 1e9
                        elseif suf == "t" then clean = clean * 1e12 end
                        return clean
                    end
                end
            end
        end
        return nil
    end

    local function isAllowedStat(textLower)
        if not State.cfg.upgrade_canister and (string.find(textLower, "canister", 1, true) or string.find(textLower, "capacity", 1, true) or string.find(textLower, "tank", 1, true)) then
            return false
        end
        if not State.cfg.upgrade_speed and (string.find(textLower, "walkspeed", 1, true) or string.find(textLower, "speed", 1, true)) then
            return false
        end
        if not State.cfg.auto_buy_brushes and (string.find(textLower, "brush", 1, true) or string.find(textLower, "toothbrush", 1, true) or string.find(textLower, "scrubber", 1, true)) then
            return false
        end
        return true
    end

    local function scoreUpgradeText(textLower)
        if not isAllowedStat(textLower) then return -1 end
        local list = priorityTables[State.cfg.upgrade_priority] or priorityTables["Balanced"]
        for i, kw in ipairs(list) do
            if string.find(textLower, kw, 1, true) then
                return 100 - i
            end
        end
        return 1
    end

    local function triggerGuiButton(btn)
        return Compat.activateButton(btn)
    end

    -- Evaluates ReplicatedStorage.StatSheets & BayViews to pick the single smartest next sequential step!
    function Sh.getSequentialCandidates()
        Scanner.refreshStats(false)
        local sheet = Scanner.readStatSheet()
        local bays = Scanner.readBayViews()
        local avail = math.max(0, (State.stats.cash or 0) - (State.cfg.cash_reserve or 0))
        local list = {}

        local brushLv = sheet.brush and sheet.brush.level or 0
        local canLv   = sheet.canister and sheet.canister.level or 0

        for key, info in pairs(sheet) do
            local lk = string.lower(key)
            if info.level < info.maxLevel and type(info.price) == "number" then
                local skip = false
                if lk == "walkspeed" and not State.cfg.upgrade_speed then
                    skip = true
                elseif lk == "canister" and not State.cfg.upgrade_canister then
                    skip = true
                elseif lk == "brush" and not State.cfg.auto_buy_brushes then
                    skip = true
                elseif lk == "headpower" and State.cfg.upgrade_priority ~= "Sweep Speed" and info.price >= 200 and canLv < 4 then
                    -- Focus money & bag first unless user explicitly chose Sweep Speed
                    skip = false
                end

                if not skip then
                    local price = info.price
                    local score = 500
                    if price == 0 and State.cfg.free_upgrades_1st then
                        score = 10000
                    elseif lk == "brush" then
                        -- Sequential: prioritize Scrubber ($1), Dustpan ($30), Broom ($50), Large ($80), T-Bar ($120)
                        score = 920 - price * 0.08
                    elseif lk == "canister" then
                        -- Bag capacity ("mochila"): crucial alongside brushes
                        score = (canLv < 3 and 900 or 860) - price * 0.06
                    elseif lk == "cellbonus" then
                        -- Extra cash per cleaned tile ("dinero")
                        score = 840 - price * 0.04
                    elseif lk == "payout" then
                        -- +10%/lvl cash per kg sold ("dinero")
                        score = 830 - price * 0.03
                    elseif lk == "headwidth" then
                        score = 720 - price * 0.05
                    elseif lk == "headpower" then
                        score = (State.cfg.upgrade_priority == "Sweep Speed") and (870 - price * 0.05) or (620 - price * 0.05)
                    end
                    table.insert(list, {
                        key = key,
                        label = (lk == "brush") and ("Brush: " .. info.label) or (info.label .. " Lv." .. (info.level + 1)),
                        screen = info.screen,
                        price = price,
                        affordable = (price == 0 or price <= avail),
                        level = info.level,
                        maxLevel = info.maxLevel,
                        score = score,
                    })
                end
            end
        end

        -- Sequential Vehicle progression (strictly obeys auto_buy_vehicles toggle!)
        if State.cfg.auto_buy_vehicles and next(bays) ~= nil then
            local bestBay = nil
            for idx = 1, 4 do
                local b = bays[idx]
                if b and not b.maxed and b.remaining > 0 then
                    if not bestBay or b.tier < bestBay.tier or (b.tier == bestBay.tier and b.remaining < bestBay.remaining) then
                        bestBay = b
                    end
                end
            end
            if bestBay then
                -- Unlock Bay 1 after getting at least Dustpan/Broom + Canister Lv2, or whenever T-Bar is owned
                local readyForVeh = (brushLv >= 2 and canLv >= 2) or (brushLv >= 5) or (avail >= bestBay.remaining and not State.cfg.sequential_prog)
                local vehScore = readyForVeh and (850 - bestBay.remaining * 0.02) or 450
                table.insert(list, {
                    key = "bay_" .. bestBay.index,
                    bayIdx = bestBay.index,
                    label = "Bay" .. bestBay.index .. ": " .. (bestBay.nextLabel ~= "" and bestBay.nextLabel or "Vehicle"),
                    screen = "bay",
                    price = bestBay.remaining,
                    affordable = (bestBay.remaining <= avail),
                    level = bestBay.tier,
                    maxLevel = 5,
                    score = vehScore,
                })
            end
        end

        table.sort(list, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            return a.price < b.price
        end)
        return list
    end

    function Sh.getNextPlanText()
        local list = Sh.getSequentialCandidates()
        if #list == 0 then
            return "All key upgrades maxed"
        end
        local top = list[1]
        return string.format("%s ($%d)%s", top.label, top.price, top.affordable and " [BUY!]" or "")
    end

    local function stepToPartAndOpen(targetObj, openAttrName, screenId, guiName)
        if not targetObj or (not targetObj.part and not targetObj.pos) then return false end
        local lp = Players and Players.LocalPlayer
        local pg = Compat.getPlayerGui(lp)
        local _, hrp = Scanner.getRootPart()
        if not hrp or Scanner.getCurrentVehicleSeat() then return false end

        local function isScreenOpen()
            if openAttrName and lp and lp:GetAttribute(openAttrName) == true then return true end
            if guiName and pg then
                local g = pg:FindFirstChild(guiName)
                if g and g:IsA("ScreenGui") and g.Enabled == true then return true end
            end
            return false
        end
        if isScreenOpen() then return true end

        -- Stand within <= 2.5 studs of the exact ProximityPrompt Attachment WorldPosition (MaxActivationDistance = 6.0!)
        local p = targetObj.pos or targetObj.promptPos or (targetObj.part and targetObj.part.Position)
        if not p then return false end
        local floorY = 3.2
        local standPos = Vector3.new(p.X, floorY, p.Z)
        hrp.CFrame = CFrame.new(standPos)
        pcall(function() hrp.AssemblyLinearVelocity = Vector3.zero end)
        task.wait(0.08)

        if targetObj.part then Compat.fireTouch(hrp, targetObj.part) end
        if targetObj.prompt then Compat.firePrompt(targetObj.prompt) end
        if targetObj.click then Compat.fireClick(targetObj.click) end

        local t0 = os.clock()
        local reprompted = false
        while (os.clock() - t0) < 0.85 and State.running do
            if isScreenOpen() then
                return true
            end
            if not reprompted and (os.clock() - t0) >= 0.25 and targetObj.prompt then
                reprompted = true
                Compat.firePrompt(targetObj.prompt)
            end
            task.wait(0.08)
        end
        -- Last-resort open attempt via UI_OpenScreen if server permits
        local openRem = Scanner.stmRemotes and Scanner.stmRemotes.uiOpenScreen
        if not isScreenOpen() and screenId and openRem and openRem:IsA("RemoteEvent") then
            pcall(function() openRem:FireServer(screenId) end)
            task.wait(0.15)
        end
        return isScreenOpen()
    end

    local function fireScreenActionRemote(screenId, action, key)
        local rem = Scanner.stmRemotes and Scanner.stmRemotes.uiScreenAct
        if rem and rem:IsA("RemoteEvent") then
            pcall(function() rem:FireServer(screenId, action, key) end)
            return true
        end
        return false
    end

    local function closeActiveGameScreen(screenId)
        if screenId then
            fireScreenActionRemote(screenId, "close", nil)
        end
        local lp = Players and Players.LocalPlayer
        local pg = Compat.getPlayerGui(lp)
        if not pg then return end
        for _, gui in ipairs(pg:GetChildren()) do
            if gui:IsA("ScreenGui") and gui.Name ~= "LaMatanzaSTM" and gui.Name ~= "AutoSweep" then
                if gui.Enabled then
                    for _, d in ipairs(gui:GetDescendants()) do
                        if d:IsA("TextButton") then
                            local ln = string.lower(d.Name)
                            local lt = string.lower(d.Text or "")
                            if ln == "close" or ln == "closebtn" or lt == "x" or lt == "close" then
                                pcall(triggerGuiButton, d)
                                return
                            end
                        end
                    end
                end
            end
        end
    end

    local function buyViaUpgradesGui(targetKey)
        local lp = Players and Players.LocalPlayer
        local pg = Compat.getPlayerGui(lp)
        if not pg then return false end
        local ownGui = pg:FindFirstChild("LaMatanzaSTM")
        local nodeBtn, buyBtn = nil, nil
        local prefix = "node_" .. string.lower(targetKey) .. ":"
        for _, desc in ipairs(pg:GetDescendants()) do
            if desc.Parent and (not ownGui or not desc:IsDescendantOf(ownGui)) then
                if desc:IsA("Frame") and string.sub(string.lower(desc.Name), 1, #prefix) == prefix then
                    local nextRing = desc:FindFirstChild("NextRing")
                    if not nextRing or nextRing.Visible then
                        nodeBtn = desc:FindFirstChildWhichIsA("TextButton", true) or desc:FindFirstChildWhichIsA("ImageButton", true)
                    end
                elseif desc:IsA("TextButton") and (string.lower(desc.Name) == "buy" or string.lower(desc.Text or "") == "buy") then
                    if desc.Visible then
                        buyBtn = desc
                    end
                end
            end
        end
        if nodeBtn then
            triggerGuiButton(nodeBtn)
            task.wait(0.06)
            if not buyBtn then
                -- Re-scan once in case Buy became visible after selecting node
                for _, desc in ipairs(pg:GetDescendants()) do
                    if desc:IsA("TextButton") and (string.lower(desc.Name) == "buy" or string.lower(desc.Text or "") == "buy") and desc.Visible then
                        buyBtn = desc
                        break
                    end
                end
            end
            if buyBtn then
                return triggerGuiButton(buyBtn)
            end
        end
        return false
    end

    local function buyViaSimpleButtonGui(matchTexts)
        local lp = Players and Players.LocalPlayer
        local pg = Compat.getPlayerGui(lp)
        if not pg then return false end
        local ownGui = pg:FindFirstChild("LaMatanzaSTM")
        for _, desc in ipairs(pg:GetDescendants()) do
            if desc.Parent and desc:IsA("TextButton") and desc.Visible and (not ownGui or not desc:IsDescendantOf(ownGui)) then
                local ln = string.lower(desc.Name or "")
                local lt = string.lower(desc.Text or "")
                for _, m in ipairs(matchTexts) do
                    if ln == m or string.find(lt, m, 1, true) then
                        if triggerGuiButton(desc) then
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    function Sh.openNearestShop()
        if #Scanner.shops == 0 then
            Scanner.scanWorkspace()
        end
        local _, hrp = Scanner.getRootPart()
        if not hrp then return false end
        local best, bestD = nil, math.huge
        for _, s in ipairs(Scanner.shops) do
            if s.part and s.part.Parent then
                local d = (s.part.Position - hrp.Position).Magnitude
                if d < bestD then
                    bestD = d
                    best = s
                end
            end
        end
        if not best then
            Compat.setStatus(State, "No shop kiosk found")
            return false
        end
        local saved = hrp.CFrame
        hrp.CFrame = best.part.CFrame * CFrame.new(0, 3, 0)
        if best.prompt then Compat.firePrompt(best.prompt) end
        if best.click then Compat.fireClick(best.click) end
        Compat.fireTouch(hrp, best.part)
        task.wait(0.05)
        hrp.CFrame = saved
        Compat.setStatus(State, "Interacted: " .. best.name)
        return true
    end

    function Sh.buyNextBrushNow()
        local _, hrp, hum = Scanner.getRootPart()
        if not hrp or Scanner.getCurrentVehicleSeat() then return false end
        if not Scanner.toolRack or not Scanner.toolRack.prompt then Scanner.scanWorkspace(false) end
        local sheet = Scanner.readStatSheet()
        if not sheet.brush or sheet.brush.level >= sheet.brush.maxLevel then return false end
        local avail = math.max(0, (State.stats.cash or 0) - (State.cfg.cash_reserve or 0))
        if (sheet.brush.price or 0) > avail then return false end

        local saved = hrp.CFrame
        local prevLv = sheet.brush.level
        if stepToPartAndOpen(Scanner.toolRack, "ToolShopViewOpen", "toolShop", "ToolShopView") then
            buyViaSimpleButtonGui({ "buy" })
            task.wait(0.14)
            local checkMid = Scanner.readStatSheet()
            if not checkMid.brush or checkMid.brush.level <= prevLv then
                fireScreenActionRemote("toolShop", "buy", "brush")
                task.wait(0.16)
            end
            closeActiveGameScreen("toolShop")
        end
        hrp.CFrame = saved
        local after = Scanner.readStatSheet()
        if after.brush and after.brush.level > prevLv then
            State.stats.upgradesCount = State.stats.upgradesCount + 1
            local bestTool = Scanner.findBestBrushTool()
            if bestTool and hum then pcall(function() hum:EquipTool(bestTool) end) end
            Compat.setStatus(State, "Bought Brush: " .. tostring(sheet.brush.label))
            return true
        end
        return false
    end

    function Sh.buyNextVehicleBayNow(specificBayIdx)
        local _, hrp = Scanner.getRootPart()
        if not hrp or Scanner.getCurrentVehicleSeat() then return false end
        if next(Scanner.bays) == nil then Scanner.scanWorkspace(false) end
        local bays = Scanner.readBayViews()
        local targetBay = specificBayIdx and bays[specificBayIdx] or nil
        if not targetBay then
            for idx = 1, 4 do
                local b = bays[idx]
                if b and not b.maxed and b.remaining > 0 then
                    if not targetBay or b.tier < targetBay.tier then targetBay = b end
                end
            end
        end
        if not targetBay then return false end
        local avail = math.max(0, (State.stats.cash or 0) - (State.cfg.cash_reserve or 0))
        if targetBay.remaining > avail then return false end

        local bayParts = Scanner.bays[targetBay.index]
        local targetObj = bayParts and {
            part = bayParts.standSpot or bayParts.unloadZone,
            pos = bayParts.promptPos or (bayParts.standSpot and bayParts.standSpot.Position),
            prompt = bayParts.prompt,
            click = bayParts.click,
        } or nil
        if not targetObj or not (targetObj.pos or targetObj.part) then return false end

        local saved = hrp.CFrame
        local prevTier = targetBay.tier
        local screenId = "bay" .. tostring(targetBay.index)
        if stepToPartAndOpen(targetObj, nil, screenId, "BayView") then
            task.wait(0.14)
            buyViaSimpleButtonGui({ "pay", "buy", "$" })
            task.wait(0.14)
            local checkMid = Scanner.readBayViews()[targetBay.index]
            if not checkMid or checkMid.tier <= prevTier then
                fireScreenActionRemote(screenId, "pay", "pay")
                task.wait(0.16)
            end
            closeActiveGameScreen(screenId)
        end
        hrp.CFrame = saved
        local after = Scanner.readBayViews()[targetBay.index]
        if after and after.tier > prevTier then
            State.stats.upgradesCount = State.stats.upgradesCount + 1
            Compat.setStatus(State, "Unlocked Vehicle: " .. tostring(targetBay.nextLabel))
            return true
        end
        return false
    end

    function Sh.buyUpgradesStep(isManual)
        if not State.running or State.shopBusy then return 0 end
        if not isManual and not State.cfg.auto_upgrade and not State.cfg.auto_buy_brushes and not State.cfg.auto_buy_vehicles then
            return 0
        end
        State.shopBusy = true
        local okStep, boughtRes = pcall(function()
            Scanner.refreshStats(true)
            local availableCash = math.max(0, State.stats.cash - (State.cfg.cash_reserve or 0))
            local bought = 0
            local lp = Players and Players.LocalPlayer
            local pg = Compat.getPlayerGui(lp)

            -- 1) Live Sweep The Moon Sequential Progression via StatSheets + BayViews
            local sheet = Scanner.readStatSheet()
            if next(sheet) ~= nil then
                local _, hrp = Scanner.getRootPart()
                local savedPos = hrp and hrp.CFrame or nil
                local seated = Scanner.getCurrentVehicleSeat() ~= nil

                if not seated then
                    local plan = Sh.getSequentialCandidates()
                    -- Quick short-circuit in memory: only walk/open shops if at least one candidate is affordable!
                    local hasAffordable = false
                    for _, item in ipairs(plan) do
                        if item.affordable then
                            hasAffordable = true
                            break
                        elseif State.cfg.sequential_prog and (item.key == "brush" or item.key == "canister") then
                            break
                        end
                    end

                    if hasAffordable then
                        local triedComp = false
                        for _, item in ipairs(plan) do
                            if bought >= 5 or not State.running then break end
                            if item.affordable then
                                if item.screen == "toolShop" and (isManual or State.cfg.auto_buy_brushes) then
                                    if Sh.buyNextBrushNow() then
                                        bought = bought + 1
                                    end
                                elseif item.screen == "bay" and (isManual or State.cfg.auto_buy_vehicles) then
                                    if Sh.buyNextVehicleBayNow(item.bayIdx) then
                                        bought = bought + 1
                                    end
                                elseif item.screen == "upgradeComputer" and (isManual or State.cfg.auto_upgrade) then
                                    if not Scanner.upgradeComputer or not Scanner.upgradeComputer.prompt then Scanner.scanWorkspace(false) end
                                    if stepToPartAndOpen(Scanner.upgradeComputer, "UpgradesViewOpen", "upgradeComputer", "UpgradesView") then
                                        triedComp = true
                                        local prevSheet = Scanner.readStatSheet()
                                        local prevLv = prevSheet[item.key] and prevSheet[item.key].level or item.level
                                        buyViaUpgradesGui(item.key)
                                        task.wait(0.12)
                                        local checkMid = Scanner.readStatSheet()
                                        if not checkMid[item.key] or checkMid[item.key].level <= prevLv then
                                            fireScreenActionRemote("upgradeComputer", "buy", item.key)
                                            task.wait(0.16)
                                        end
                                        local newSheet = Scanner.readStatSheet()
                                        local newLv = newSheet[item.key] and newSheet[item.key].level or prevLv
                                        if newLv > prevLv then
                                            bought = bought + 1
                                            State.stats.upgradesCount = State.stats.upgradesCount + 1
                                            Compat.setStatus(State, "Upgraded " .. tostring(item.label))
                                        end
                                    end
                                end
                            elseif State.cfg.sequential_prog then
                                if item.key == "brush" or item.key == "canister" then
                                    break
                                end
                            end
                        end
                        if triedComp then
                            closeActiveGameScreen("upgradeComputer")
                        end
                        if savedPos and hrp and bought > 0 and State.cfg.return_after_sell then
                            hrp.CFrame = savedPos
                        end
                    end
                end
            end

            -- 2) Generic / Mock PlayerGui shop button pass (works for already-open GUIs and offline unit tests!)
            if pg then
                local ownGui = pg:FindFirstChild("LaMatanzaSTM")
                local candidates = {}
                local buyButton = nil
                for _, desc in ipairs(pg:GetDescendants()) do
                    if desc.Parent and (not ownGui or not desc:IsDescendantOf(ownGui)) then
                        if desc:IsA("TextButton") and string.lower(desc.Name) == "buy" then
                            buyButton = desc
                        end
                        if desc:IsA("Frame") and string.sub(desc.Name, 1, 5) == "Node_" then
                            local nextRing = desc:FindFirstChild("NextRing")
                            if not nextRing or nextRing.Visible then
                                local nodeKey = string.lower(desc.Name)
                                local score = scoreUpgradeText(nodeKey)
                                if score > 0 then
                                    local cost = extractCostFromContainer(desc) or 0
                                    local clickBtn = desc:FindFirstChildWhichIsA("TextButton", true) or desc:FindFirstChildWhichIsA("ImageButton", true)
                                    if clickBtn and ((cost == 0 and State.cfg.free_upgrades_1st) or (cost <= availableCash)) then
                                        table.insert(candidates, {
                                            btn = clickBtn,
                                            isTreeNode = true,
                                            cost = cost,
                                            score = (cost == 0 and State.cfg.free_upgrades_1st) and (1000 + score) or (200 + score),
                                            name = nodeKey,
                                        })
                                    end
                                end
                            end
                        elseif desc:IsA("TextButton") then
                            local container = desc.Parent
                            local labelText = string.lower((desc.Name or "") .. " " .. (desc.Text or "") .. " " .. (container.Name or ""))
                            if string.find(labelText, "upgrade", 1, true)
                                or string.find(labelText, "buy", 1, true)
                                or string.find(labelText, "payout", 1, true)
                                or string.find(labelText, "width", 1, true)
                                or string.find(labelText, "power", 1, true)
                                or string.find(labelText, "canister", 1, true)
                                or string.find(labelText, "tile", 1, true)
                                or string.find(labelText, "speed", 1, true)
                                or string.find(labelText, "brush", 1, true) then
                                local score = scoreUpgradeText(labelText)
                                if score > 0 then
                                    local cost = extractCostFromContainer(container) or extractCostFromContainer(desc) or 0
                                    if (cost == 0 and State.cfg.free_upgrades_1st) or (cost <= availableCash) then
                                        table.insert(candidates, {
                                            btn = desc,
                                            cost = cost,
                                            score = (cost == 0 and State.cfg.free_upgrades_1st) and (1000 + score) or score,
                                            name = labelText,
                                        })
                                    end
                                end
                            end
                        end
                    end
                end

                table.sort(candidates, function(a, b)
                    if a.score ~= b.score then return a.score > b.score end
                    return a.cost < b.cost
                end)

                for _, c in ipairs(candidates) do
                    if c.cost == 0 or c.cost <= availableCash then
                        if triggerGuiButton(c.btn) then
                            if c.isTreeNode and buyButton then
                                task.wait(0.05)
                                triggerGuiButton(buyButton)
                            end
                            bought = bought + 1
                            availableCash = math.max(0, availableCash - c.cost)
                            State.stats.upgradesCount = State.stats.upgradesCount + 1
                        end
                    end
                end
            end

            -- 3) Also fire explicitly learned Upgrade Remote safely if cash allows
            local rem = State.learned.upgradeRemote
            if not rem then
                for _, r in ipairs(Scanner.remotes) do
                    if r.role == "upgrade" and not string.find(string.lower(r.name), "ui_", 1, true) then
                        rem = r.inst
                        break
                    end
                end
            end
            if rem and (availableCash > 0 or State.cfg.free_upgrades_1st) then
                local order = priorityTables[State.cfg.upgrade_priority] or priorityTables["Balanced"]
                pcall(function()
                    if rem:IsA("RemoteEvent") then
                        if State.learned.upgradeArgs and #State.learned.upgradeArgs > 0 then
                            rem:FireServer(table.unpack(State.learned.upgradeArgs))
                            bought = bought + 1
                            State.stats.upgradesCount = State.stats.upgradesCount + 1
                        else
                            rem:FireServer(order[1] or "payout")
                            bought = bought + 1
                            State.stats.upgradesCount = State.stats.upgradesCount + 1
                        end
                    elseif rem:IsA("RemoteFunction") then
                        if State.learned.upgradeArgs and #State.learned.upgradeArgs > 0 then
                            rem:InvokeServer(table.unpack(State.learned.upgradeArgs))
                        else
                            rem:InvokeServer(order[1] or "payout")
                        end
                        bought = bought + 1
                        State.stats.upgradesCount = State.stats.upgradesCount + 1
                    end
                end)
            end

            if bought > 0 then
                Compat.setStatus(State, string.format("Upgraded (%d)", bought))
            end
            return bought
        end)
        State.shopBusy = false
        return okStep and boughtRes or 0
    end

    local function currentPlayerClass()
        local lp = Players and Players.LocalPlayer
        if not lp then return nil end
        local ok, cls = pcall(function()
            return lp:GetAttribute("Class") or lp:GetAttribute("CurrentClass") or lp:GetAttribute("Role")
        end)
        if ok and type(cls) == "string" and #cls > 0 then
            return cls
        end
        local cVal = lp:FindFirstChild("Class", true)
        if cVal and cVal:IsA("StringValue") then
            return cVal.Value
        end
        return nil
    end

    function Sh.rollClassOnce()
        Scanner.refreshStats()
        if State.stats.shards < (State.cfg.shard_reserve or 0) then
            Compat.setStatus(State, "Shard reserve reached")
            return false
        end
        local cur = currentPlayerClass()
        local curStr = type(cur) == "string" and cur or ""
        local targetCls = tostring(State.cfg.target_class or "")
        if #curStr > 0 and targetCls ~= "Any Legendary" and string.lower(curStr) == string.lower(targetCls) then
            State.cfg.auto_roll_class = false
            Compat.setStatus(State, "Target class obtained: " .. curStr)
            return false
        end

        local rem = State.learned.rollRemote
        if not rem then
            for _, r in ipairs(Scanner.remotes) do
                if r.role == "lobby" and (string.find(string.lower(r.name), "roll", 1, true) or string.find(string.lower(r.name), "class", 1, true) or string.find(string.lower(r.name), "spin", 1, true)) then
                    rem = r.inst
                    break
                end
            end
        end
        if rem then
            pcall(function()
                if rem:IsA("RemoteEvent") then rem:FireServer(State.cfg.target_class)
                elseif rem:IsA("RemoteFunction") then rem:InvokeServer(State.cfg.target_class) end
            end)
            Compat.setStatus(State, "Rolled class (" .. tostring(State.cfg.target_class) .. ")")
            return true
        end
        Compat.setStatus(State, "No class roll remote found")
        return false
    end

    return Sh
end

return createShop
