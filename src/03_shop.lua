--!nonstrict
-- 03_shop.lua - Smart Auto Upgrades, Free-First Priority, Brushes & Lobby Class Roll
-- Brand: LA MATANZA // dev h4h4hh4h4hh4

local function createShop(Compat, State, Scanner)
    local Players = Compat.service("Players")
    local Sh = {}

    local priorityTables = {
        ["Balanced"]       = { "payout", "tile", "width", "power", "canister", "speed", "brush" },
        ["Income First"]   = { "payout", "tile", "bonus", "width", "power", "canister", "speed" },
        ["Sweep Speed"]    = { "width", "power", "brush", "speed", "payout", "canister" },
        ["Capacity First"] = { "canister", "capacity", "tank", "payout", "width", "speed" },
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
        if not State.cfg.upgrade_speed and string.find(textLower, "speed", 1, true) then
            return false
        end
        if not State.cfg.auto_buy_brushes and (string.find(textLower, "brush", 1, true) or string.find(textLower, "toothbrush", 1, true) or string.find(textLower, "scrubber", 1, true) or string.find(textLower, "rover", 1, true)) then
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

    function Sh.buyUpgradesStep()
        if not State.running then return 0 end
        Scanner.refreshStats()
        local availableCash = math.max(0, State.stats.cash - (State.cfg.cash_reserve or 0))
        local bought = 0

        -- 1) Try Sweep The Moon's native UpgradeTree nodes (`Node_<key>:<ring>`) + generic shop buttons in PlayerGui
        local lp = Players and Players.LocalPlayer
        local pg = Compat.getPlayerGui(lp)
        if pg then
            local ownGui = pg:FindFirstChild("LaMatanzaSTM")
            local candidates = {}
            local buyButton = nil
            for _, desc in ipairs(pg:GetDescendants()) do
                if desc.Parent and (not ownGui or not desc:IsDescendantOf(ownGui)) then
                    if desc:IsA("TextButton") and string.lower(desc.Name) == "buy" then
                        buyButton = desc
                    end
                    -- Native Sweep The Moon UpgradeTree node (`Node_payout:1`, `Node_headWidth:2`, etc.)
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

        -- 2) Also fire learned or discovered Upgrade Remote safely if cash allows
        local rem = State.learned.upgradeRemote
        if not rem then
            for _, r in ipairs(Scanner.remotes) do
                if r.role == "upgrade" then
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
                        local targetStat = order[1] or "Payout"
                        rem:FireServer(targetStat)
                        bought = bought + 1
                        State.stats.upgradesCount = State.stats.upgradesCount + 1
                    end
                elseif rem:IsA("RemoteFunction") then
                    if State.learned.upgradeArgs and #State.learned.upgradeArgs > 0 then
                        rem:InvokeServer(table.unpack(State.learned.upgradeArgs))
                    else
                        rem:InvokeServer(order[1] or "Payout")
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
