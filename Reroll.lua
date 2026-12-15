-- AUTO STAT REROLL - ANIME CRUSADERS X (Luau)
-- Đọc trực tiếp từ PlayerGui | Đổi unit luôn bấm Slot đầu tiên (Slot #1)

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local UI_NAME = "ACX_AutoStatReroll_UI"
local uiParent = (type(gethui) == "function" and gethui()) or CoreGui
pcall(function()
    local old = uiParent:FindFirstChild(UI_NAME)
    if old then old:Destroy() end
end)
pcall(function()
    local old2 = playerGui:FindFirstChild(UI_NAME)
    if old2 then old2:Destroy() end
end)

-- ==================== CẤU HÌNH ====================
local cfg = {
    minPercent = 100,        -- Chỉ quay khi Giá trị xứng đáng >= mốc này
    rollDelay = 0.65,        -- Nghỉ giữa mỗi lượt quay (giây)
    confirmDelay = 0.65,     -- Chờ sau khi bấm Chuyển đổi rồi mới bấm Xác nhận (giây)
    switchDelay = 0.75,      -- Chờ giữa các bước đổi unit (giây)
    maxStall = 3,            -- Số lần màn hình không đổi liên tiếp trước khi đổi unit
    autoSwitch = true,       -- Tự đổi unit sang Slot #1 khi không quay / chuyển đổi được nữa
    useSelectBtn = true,     -- Bấm thêm nút Chọn (Select) sau khi bấm Slot #1
    clickMode = "SIGNAL",    -- "SIGNAL" (getconnections/firesignal) hoặc "TOUCH" (VirtualInputManager)
    targetDmg = true,        -- Săn SSS ở dòng Sát thương
    targetSpa = true,        -- Săn SSS ở dòng Spa
    targetRng = true,        -- Săn SSS ở dòng Phạm vi
}

local isRunning = false
local isCollapsed = false
local rollCount = 0
local switchCount = 0
local logEntries = {}
local MAX_LOGS = 60

-- ==================== TIỆN ÍCH XỬ LÝ UI ====================
local function stripRichText(s)
    if type(s) ~= "string" then return "" end
    local cleaned = string.gsub(s, "<[^>]+>", "")
    cleaned = string.gsub(cleaned, "%s+", " ")
    return string.match(cleaned, "^%s*(.-)%s*$") or ""
end

local function getObjTexts(obj)
    local out = {}
    if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
        local ok1, t1 = pcall(function() return obj.Text end)
        if ok1 and type(t1) == "string" and t1 ~= "" then
            table.insert(out, stripRichText(t1))
        end
        local ok2, t2 = pcall(function() return obj.ContentText end)
        if ok2 and type(t2) == "string" and t2 ~= "" and t2 ~= t1 then
            table.insert(out, stripRichText(t2))
        end
    end
    return out
end

local function isGuiVisible(obj)
    if not obj or not obj.Parent then return false end
    if obj:IsA("GuiObject") then
        if not obj.Visible then return false end
        if obj.AbsoluteSize.X < 2 or obj.AbsoluteSize.Y < 2 then return false end
    end
    local cur = obj
    while cur and cur ~= playerGui and cur ~= CoreGui do
        if cur.Name == UI_NAME then return false end
        if cur:IsA("LayerCollector") then
            if not cur.Enabled then return false end
            return true
        elseif cur:IsA("GuiObject") then
            if not cur.Visible then return false end
        end
        cur = cur.Parent
    end
    return true
end

local function findEnclosingButton(obj)
    local cur = obj
    for _ = 1, 5 do
        if not cur then break end
        if cur:IsA("GuiButton") and isGuiVisible(cur) then
            return cur
        end
        cur = cur.Parent
    end
    return nil
end

local function textMatchesAny(textList, keywords)
    for _, raw in ipairs(textList) do
        local low = string.lower(raw)
        for _, kw in ipairs(keywords) do
            if string.find(low, string.lower(kw), 1, true) then
                return true, raw
            end
        end
    end
    return false, nil
end

local function scanVisibleLabels()
    local items = {}
    for _, inst in ipairs(playerGui:GetDescendants()) do
        if (inst:IsA("TextLabel") or inst:IsA("TextButton")) and isGuiVisible(inst) then
            local texts = getObjTexts(inst)
            if #texts > 0 then
                local pos = inst.AbsolutePosition
                local sz = inst.AbsoluteSize
                table.insert(items, {
                    obj = inst,
                    texts = texts,
                    primary = texts[1],
                    x = pos.X + sz.X * 0.5,
                    y = pos.Y + sz.Y * 0.5,
                })
            end
        end
    end
    return items
end

local function findButtonByKeywords(items, keywords)
    for _, it in ipairs(items) do
        local ok = textMatchesAny(it.texts, keywords)
        if ok then
            local btn = findEnclosingButton(it.obj)
            if btn then return btn, it end
        end
    end
    return nil, nil
end

local function clickButton(btn)
    if not btn or not btn.Parent then return false end
    local fired = false

    if cfg.clickMode == "SIGNAL" then
        if type(getconnections) == "function" then
            local events = { "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }
            for _, evName in ipairs(events) do
                pcall(function()
                    local conns = getconnections(btn[evName])
                    for _, conn in ipairs(conns) do
                        if conn.Function or conn.Fire then
                            pcall(function() conn:Fire() end)
                            fired = true
                        end
                    end
                end)
            end
        end
        if (not fired) and type(firesignal) == "function" then
            pcall(function()
                firesignal(btn.Activated)
                firesignal(btn.MouseButton1Click)
                fired = true
            end)
        end
    end

    if (not fired) or cfg.clickMode == "TOUCH" then
        pcall(function()
            local inset = GuiService:GetGuiInset()
            local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5 + inset.X
            local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5 + inset.Y
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
            task.wait(0.05)
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
            fired = true
        end)
    end

    return fired
end

-- ==================== LOGIC ĐỌC CHỈ SỐ ====================
local function getWorthinessPercent(items)
    local anchorY = nil
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "giá trị xứng đáng", "xứng đáng", "worthiness" }) then
            anchorY = it.y
            break
        end
    end

    local candidates = {}
    for _, it in ipairs(items) do
        for _, txt in ipairs(it.texts) do
            if not string.find(txt, "%+%s*%d") then
                local numStr = string.match(txt, "(%d+%.?%d*)%s*%%")
                if numStr then
                    local val = tonumber(numStr)
                    if val then
                        table.insert(candidates, { val = val, y = it.y })
                    end
                end
            end
        end
    end

    if #candidates == 0 then return nil end

    if anchorY then
        local bestVal, minDy = nil, 99999
        for _, c in ipairs(candidates) do
            local dy = math.abs(c.y - anchorY)
            if dy <= 110 and dy < minDy then
                minDy = dy
                bestVal = c.val
            end
        end
        if bestVal then return bestVal end
    end

    local maxVal = candidates[1].val
    for _, c in ipairs(candidates) do
        if c.val > maxVal then maxVal = c.val end
    end
    return maxVal
end

local function hasConfirmPopup(items)
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "bạn có chắc", "ban co chac", "are you sure" }) then
            return true
        end
    end
    return false
end

local function hasExactTokenSSS(txt)
    local upper = string.upper(txt)
    for token in string.gmatch(upper, "[A-Z0-9%+]+") do
        if token == "SSS" then
            return true
        end
    end
    return false
end

local function detectSSSByStatLine(items)
    local anchors = {}
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "sát thương", "sat thuong", "damage", "dmg" }) then
            table.insert(anchors, { key = "DMG", name = "Sát thương", y = it.y })
        elseif textMatchesAny(it.texts, { "phạm vi", "pham vi", "range", "rng" }) then
            table.insert(anchors, { key = "RNG", name = "Phạm vi", y = it.y })
        else
            for _, t in ipairs(it.texts) do
                for w in string.gmatch(string.lower(t), "[a-z0-9]+") do
                    if w == "spa" then
                        table.insert(anchors, { key = "SPA", name = "Spa", y = it.y })
                        break
                    end
                end
            end
        end
    end

    local seen = {}
    local allNames = {}
    local matchedNames = {}

    for _, it in ipairs(items) do
        local isSSS = false
        for _, t in ipairs(it.texts) do
            if hasExactTokenSSS(t) then
                isSSS = true
                break
            end
        end
        if isSSS then
            local lineKey, lineName = "ANY", "Chưa rõ dòng"
            local bestAnchor, minDy = nil, 99999
            for _, a in ipairs(anchors) do
                local dy = math.abs(it.y - a.y)
                if dy < minDy then
                    minDy = dy
                    bestAnchor = a
                end
            end
            if bestAnchor and minDy <= 75 then
                lineKey = bestAnchor.key
                lineName = bestAnchor.name
            end

            if not seen[lineKey] then
                seen[lineKey] = true
                table.insert(allNames, lineName)

                local isWanted =
                    (lineKey == "DMG" and cfg.targetDmg) or
                    (lineKey == "SPA" and cfg.targetSpa) or
                    (lineKey == "RNG" and cfg.targetRng) or
                    (lineKey == "ANY" and (cfg.targetDmg or cfg.targetSpa or cfg.targetRng))

                if isWanted then
                    table.insert(matchedNames, lineName)
                end
            end
        end
    end

    return {
        allNames = allNames,
        matchedNames = matchedNames,
        hasAnySSS = #allNames > 0,
        hasTarget = #matchedNames > 0,
    }
end

local function buildSignature(items, pct, hasTarget)
    local parts = {}
    for _, it in ipairs(items) do
        local p = it.primary
        if string.find(p, "%%") or hasExactTokenSSS(p) or string.match(p, "^[A-DS][%+%-]?$") then
            table.insert(parts, p)
        end
    end
    table.sort(parts)
    return tostring(pct or "NA") .. "#" .. (hasTarget and "1" or "0") .. "#" .. table.concat(parts, "|")
end

-- Tìm danh sách ô unit (slot) trong bảng Bộ sưu tập / Collection (sắp xếp từ trên xuống, trái sang phải)
local function findUnitSlots()
    local slots = {}
    local seenBtn = {}

    for _, sf in ipairs(playerGui:GetDescendants()) do
        if sf:IsA("ScrollingFrame") and isGuiVisible(sf) and sf.AbsoluteSize.X >= 140 and sf.AbsoluteSize.Y >= 100 then
            local localCards = {}
            for _, desc in ipairs(sf:GetDescendants()) do
                if desc:IsA("GuiButton") and isGuiVisible(desc) and not seenBtn[desc] then
                    local sz = desc.AbsoluteSize
                    if sz.X >= 45 and sz.Y >= 45 and sz.X <= 220 and sz.Y <= 220 then
                        local hasCardHint = false
                        for _, child in ipairs(desc:GetDescendants()) do
                            if child:IsA("TextLabel") then
                                local low = string.lower(stripRichText(child.Text))
                                if string.find(low, "lvl") or string.find(low, "lv") then
                                    hasCardHint = true
                                    break
                                end
                            elseif child:IsA("ViewportFrame") or child:IsA("ImageLabel") then
                                hasCardHint = true
                            end
                        end
                        if hasCardHint then
                            seenBtn[desc] = true
                            table.insert(localCards, desc)
                        end
                    end
                end
            end
            if #localCards > #slots then
                slots = localCards
            end
        end
    end

    table.sort(slots, function(a, b)
        local rowA = math.floor(a.AbsolutePosition.Y / 25)
        local rowB = math.floor(b.AbsolutePosition.Y / 25)
        if rowA ~= rowB then
            return rowA < rowB
        end
        return a.AbsolutePosition.X < b.AbsolutePosition.X
    end)

    return slots
end

-- ==================== TẠO UI NỔI TRONG GAME ====================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = UI_NAME
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local okParent = pcall(function() screenGui.Parent = uiParent end)
if not okParent then
    screenGui.Parent = playerGui
end

local function addCorner(obj, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 6)
    c.Parent = obj
end

local function makeBtn(parent, text, bgColor, size, pos)
    local b = Instance.new("TextButton")
    b.Text = text
    b.BackgroundColor3 = bgColor
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 13
    b.AutoButtonColor = true
    b.BorderSizePixel = 0
    if size then b.Size = size end
    if pos then b.Position = pos end
    addCorner(b, 6)
    b.Parent = parent
    return b
end

-- Nút BOT thu gọn
local fabBtn = makeBtn(screenGui, "BOT", Color3.fromRGB(109, 40, 217), UDim2.new(0, 52, 0, 52), UDim2.new(0, 18, 0, 110))
addCorner(fabBtn, 26)
fabBtn.Visible = false

-- Khung chính
local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 340, 0, 330)
mainFrame.Position = UDim2.new(0, 18, 0, 22)
mainFrame.BackgroundColor3 = Color3.fromRGB(17, 24, 39)
mainFrame.BackgroundTransparency = 0.06
mainFrame.BorderSizePixel = 0
mainFrame.Parent = screenGui
addCorner(mainFrame, 10)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(51, 65, 85)
stroke.Thickness = 1.5
stroke.Parent = mainFrame

-- Thanh tiêu đề
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, -16, 0, 34)
topBar.Position = UDim2.new(0, 8, 0, 6)
topBar.BackgroundTransparency = 1
topBar.Parent = mainFrame

local titleLbl = Instance.new("TextLabel")
titleLbl.Text = "AUTO REROLL (LUAU)"
titleLbl.Size = UDim2.new(1, -76, 1, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(253, 224, 71)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 15
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local btnMin = makeBtn(topBar, "_", Color3.fromRGB(51, 65, 85), UDim2.new(0, 32, 0, 30), UDim2.new(1, -70, 0, 2))
local btnClose = makeBtn(topBar, "X", Color3.fromRGB(185, 28, 28), UDim2.new(0, 32, 0, 30), UDim2.new(1, -32, 0, 2))

-- Thanh trạng thái
local statusLbl = Instance.new("TextLabel")
statusLbl.Text = "Trạng thái: Chờ | %: -- | Roll: 0"
statusLbl.Size = UDim2.new(1, -16, 0, 34)
statusLbl.Position = UDim2.new(0, 8, 0, 44)
statusLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
statusLbl.TextColor3 = Color3.fromRGB(241, 245, 249)
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 12
statusLbl.TextWrapped = true
statusLbl.Parent = mainFrame
addCorner(statusLbl, 6)

-- Thanh tab
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -16, 0, 32)
tabBar.Position = UDim2.new(0, 8, 0, 84)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabRun = makeBtn(tabBar, "CHẠY", Color3.fromRGB(2, 132, 199), UDim2.new(0.32, 0, 1, 0), UDim2.new(0, 0, 0, 0))
local tabCfg = makeBtn(tabBar, "CÀI ĐẶT", Color3.fromRGB(51, 65, 85), UDim2.new(0.32, 0, 1, 0), UDim2.new(0.34, 0, 0, 0))
local tabLog = makeBtn(tabBar, "LOG / QUÉT", Color3.fromRGB(51, 65, 85), UDim2.new(0.32, 0, 1, 0), UDim2.new(0.68, 0, 0, 0))

-- Khung nội dung tab
local contentFrame = Instance.new("Frame")
contentFrame.Size = UDim2.new(1, -16, 1, -128)
contentFrame.Position = UDim2.new(0, 8, 0, 122)
contentFrame.BackgroundTransparency = 1
contentFrame.Parent = mainFrame

-- === TAB 1: CHẠY ===
local pageRun = Instance.new("Frame")
pageRun.Size = UDim2.new(1, 0, 1, 0)
pageRun.BackgroundTransparency = 1
pageRun.Parent = contentFrame

local btnToggleRun = makeBtn(pageRun, "BẮT ĐẦU QUAY", Color3.fromRGB(21, 128, 61), UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 0, 0))
btnToggleRun.TextSize = 14

local btnTestRead = makeBtn(pageRun, "ĐỌC THỬ UI", Color3.fromRGB(109, 40, 217), UDim2.new(0.48, 0, 0, 34), UDim2.new(0, 0, 0, 44))
local btnTestSwitch = makeBtn(pageRun, "THỬ SLOT #1", Color3.fromRGB(67, 56, 202), UDim2.new(0.48, 0, 0, 34), UDim2.new(0.52, 0, 0, 44))

local btnClickMode = makeBtn(pageRun, "Kiểu bấm: SIGNAL", Color3.fromRGB(14, 116, 144), UDim2.new(0.48, 0, 0, 34), UDim2.new(0, 0, 0, 84))
local btnAutoSwitch = makeBtn(pageRun, "Tự đổi Slot #1: BẬT", Color3.fromRGB(124, 58, 237), UDim2.new(0.48, 0, 0, 34), UDim2.new(0.52, 0, 0, 84))

local lblLines = Instance.new("TextLabel")
lblLines.Text = "Phân biệt dòng săn SSS:"
lblLines.Size = UDim2.new(1, 0, 0, 22)
lblLines.Position = UDim2.new(0, 0, 0, 124)
lblLines.BackgroundTransparency = 1
lblLines.TextColor3 = Color3.fromRGB(147, 197, 253)
lblLines.Font = Enum.Font.GothamBold
lblLines.TextSize = 12
lblLines.TextXAlignment = Enum.TextXAlignment.Left
lblLines.Parent = pageRun

local btnDmg = makeBtn(pageRun, "DMG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 34), UDim2.new(0, 0, 0, 150))
local btnSpa = makeBtn(pageRun, "SPA: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 34), UDim2.new(0.34, 0, 0, 150))
local btnRng = makeBtn(pageRun, "RNG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 34), UDim2.new(0.68, 0, 0, 150))

-- === TAB 2: CÀI ĐẶT ===
local pageCfg = Instance.new("ScrollingFrame")
pageCfg.Size = UDim2.new(1, 0, 1, 0)
pageCfg.CanvasSize = UDim2.new(0, 0, 0, 210)
pageCfg.ScrollBarThickness = 4
pageCfg.BackgroundTransparency = 1
pageCfg.Visible = false
pageCfg.Parent = contentFrame

local function addStepperRow(yPos, labelText, getVal, onDelta)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 34)
    row.Position = UDim2.new(0, 0, 0, yPos)
    row.BackgroundTransparency = 1
    row.Parent = pageCfg

    local lbl = Instance.new("TextLabel")
    lbl.Text = labelText
    lbl.Size = UDim2.new(0.52, 0, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.TextColor3 = Color3.fromRGB(226, 232, 240)
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 13
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local minus = makeBtn(row, "-", Color3.fromRGB(51, 65, 85), UDim2.new(0, 34, 0, 30), UDim2.new(0.54, 0, 0, 2))
    local valLbl = Instance.new("TextLabel")
    valLbl.Text = tostring(getVal())
    valLbl.Size = UDim2.new(0, 62, 0, 30)
    valLbl.Position = UDim2.new(0.54, 38, 0, 2)
    valLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
    valLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    valLbl.Font = Enum.Font.GothamBold
    valLbl.TextSize = 13
    valLbl.Parent = row
    addCorner(valLbl, 6)

    local plus = makeBtn(row, "+", Color3.fromRGB(51, 65, 85), UDim2.new(0, 34, 0, 30), UDim2.new(0.54, 104, 0, 2))

    minus.MouseButton1Click:Connect(function()
        onDelta(-1)
        valLbl.Text = tostring(getVal())
    end)
    plus.MouseButton1Click:Connect(function()
        onDelta(1)
        valLbl.Text = tostring(getVal())
    end)
end

addStepperRow(0, "Min % quay:", function() return cfg.minPercent end, function(d)
    cfg.minPercent = math.max(0, cfg.minPercent + d * 10)
end)
addStepperRow(40, "Delay quay (s):", function() return string.format("%.2f", cfg.rollDelay) end, function(d)
    cfg.rollDelay = math.max(0.25, math.floor((cfg.rollDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(80, "Chờ Xác nhận (s):", function() return string.format("%.2f", cfg.confirmDelay) end, function(d)
    cfg.confirmDelay = math.max(0.25, math.floor((cfg.confirmDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(120, "Chờ đổi unit (s):", function() return string.format("%.2f", cfg.switchDelay) end, function(d)
    cfg.switchDelay = math.max(0.3, math.floor((cfg.switchDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(160, "Kẹt tối đa:", function() return cfg.maxStall end, function(d)
    cfg.maxStall = math.max(1, cfg.maxStall + d)
end)

-- === TAB 3: LOG / QUÉT UI ===
local pageLog = Instance.new("Frame")
pageLog.Size = UDim2.new(1, 0, 1, 0)
pageLog.BackgroundTransparency = 1
pageLog.Visible = false
pageLog.Parent = contentFrame

local btnScanUI = makeBtn(pageLog, "QUÉT UI", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 32), UDim2.new(0, 0, 0, 0))
local btnCopyLog = makeBtn(pageLog, "COPY LOG", Color3.fromRGB(29, 78, 216), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.34, 0, 0, 0))
local btnClearLog = makeBtn(pageLog, "XÓA LOG", Color3.fromRGB(153, 27, 27), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.68, 0, 0, 0))

local logScroll = Instance.new("ScrollingFrame")
logScroll.Size = UDim2.new(1, 0, 1, -38)
logScroll.Position = UDim2.new(0, 0, 0, 38)
logScroll.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
logScroll.ScrollBarThickness = 5
logScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
logScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
logScroll.Parent = pageLog
addCorner(logScroll, 6)

local logLbl = Instance.new("TextLabel")
logLbl.Text = "Sẵn sàng. Bấm ĐỌC THỬ UI trước khi chạy."
logLbl.Size = UDim2.new(1, -10, 0, 0)
logLbl.Position = UDim2.new(0, 5, 0, 5)
logLbl.AutomaticSize = Enum.AutomaticSize.Y
logLbl.BackgroundTransparency = 1
logLbl.TextColor3 = Color3.fromRGB(226, 232, 240)
logLbl.Font = Enum.Font.Code
logLbl.TextSize = 11
logLbl.TextWrapped = true
logLbl.TextXAlignment = Enum.TextXAlignment.Left
logLbl.TextYAlignment = Enum.TextYAlignment.Top
logLbl.Parent = logScroll

-- ==================== HÀM CẬP NHẬT UI & KÉO THẢ ====================
local function addLog(msg)
    local t = os.date("%H:%M:%S")
    table.insert(logEntries, 1, "[" .. t .. "] " .. tostring(msg))
    if #logEntries > MAX_LOGS then
        table.remove(logEntries)
    end
    logLbl.Text = table.concat(logEntries, "\n")
end

local function setStatus(msg)
    statusLbl.Text = tostring(msg)
end

local function makeDraggable(handle, target, onTap)
    local dragging, moved = false, false
    local dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            dragStart = input.Position
            startPos = target.Position
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            if math.abs(delta.X) > 6 or math.abs(delta.Y) > 6 then moved = true end
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            if (not moved) and onTap then onTap() end
        end
    end)
end

makeDraggable(topBar, mainFrame)
makeDraggable(fabBtn, fabBtn, function()
    isCollapsed = false
    fabBtn.Visible = false
    mainFrame.Visible = true
end)

local function switchTab(name)
    pageRun.Visible = (name == "RUN")
    pageCfg.Visible = (name == "CFG")
    pageLog.Visible = (name == "LOG")
    tabRun.BackgroundColor3 = (name == "RUN") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
    tabCfg.BackgroundColor3 = (name == "CFG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
    tabLog.BackgroundColor3 = (name == "LOG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
end

tabRun.MouseButton1Click:Connect(function() switchTab("RUN") end)
tabCfg.MouseButton1Click:Connect(function() switchTab("CFG") end)
tabLog.MouseButton1Click:Connect(function() switchTab("LOG") end)

btnMin.MouseButton1Click:Connect(function()
    isCollapsed = true
    mainFrame.Visible = false
    fabBtn.Visible = true
end)

btnClose.MouseButton1Click:Connect(function()
    isRunning = false
    screenGui:Destroy()
end)

btnClickMode.MouseButton1Click:Connect(function()
    cfg.clickMode = (cfg.clickMode == "SIGNAL") and "TOUCH" or "SIGNAL"
    btnClickMode.Text = "Kiểu bấm: " .. cfg.clickMode
    addLog("Đổi kiểu bấm sang " .. cfg.clickMode)
end)

btnAutoSwitch.MouseButton1Click:Connect(function()
    cfg.autoSwitch = not cfg.autoSwitch
    btnAutoSwitch.Text = "Tự đổi Slot #1: " .. (cfg.autoSwitch and "BẬT" or "TẮT")
    btnAutoSwitch.BackgroundColor3 = cfg.autoSwitch and Color3.fromRGB(124, 58, 237) or Color3.fromRGB(71, 85, 105)
end)

local function refreshTargetBtns()
    btnDmg.Text = "DMG: " .. (cfg.targetDmg and "BẬT" or "TẮT")
    btnDmg.BackgroundColor3 = cfg.targetDmg and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
    btnSpa.Text = "SPA: " .. (cfg.targetSpa and "BẬT" or "TẮT")
    btnSpa.BackgroundColor3 = cfg.targetSpa and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
    btnRng.Text = "RNG: " .. (cfg.targetRng and "BẬT" or "TẮT")
    btnRng.BackgroundColor3 = cfg.targetRng and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
end

btnDmg.MouseButton1Click:Connect(function() cfg.targetDmg = not cfg.targetDmg; refreshTargetBtns() end)
btnSpa.MouseButton1Click:Connect(function() cfg.targetSpa = not cfg.targetSpa; refreshTargetBtns() end)
btnRng.MouseButton1Click:Connect(function() cfg.targetRng = not cfg.targetRng; refreshTargetBtns() end)

btnClearLog.MouseButton1Click:Connect(function()
    logEntries = {}
    logLbl.Text = "Đã xóa log."
end)

btnCopyLog.MouseButton1Click:Connect(function()
    if type(setclipboard) == "function" then
        setclipboard(table.concat(logEntries, "\n"))
        setStatus("Đã copy log vào clipboard!")
    else
        setStatus("Executor không hỗ trợ setclipboard.")
    end
end)

-- ==================== QUÉT UI & ĐỌC THỬ ====================
btnScanUI.MouseButton1Click:Connect(function()
    local items = scanVisibleLabels()
    addLog("=== QUÉT UI (" .. #items .. " mục đang hiện) ===")
    local shown = 0
    for _, it in ipairs(items) do
        local btn = findEnclosingButton(it.obj)
        local tag = btn and "[BTN:" .. btn.Name .. "] " or "[TXT] "
        addLog(tag .. table.concat(it.texts, " / "))
        shown = shown + 1
        if shown >= 35 then break end
    end
    setStatus("Đã quét " .. #items .. " mục (xem tab LOG).")
end)

btnTestRead.MouseButton1Click:Connect(function()
    local items = scanVisibleLabels()
    local pct = getWorthinessPercent(items)
    local sss = detectSSSByStatLine(items)
    local btnRoll = findButtonByKeywords(items, { "quay lại", "reroll", "roll" })
    local btnConv = findButtonByKeywords(items, { "chuyển đổi", "transfer", "convert" })
    local btnDU = findButtonByKeywords(items, { "nhấp để thay đổi", "thay đổi đơn vị", "change unit", "click to change" })

    local sssStr = (#sss.allNames > 0) and table.concat(sss.allNames, ",") or "Không"
    local msg = string.format("Test | %%: %s | SSS: %s | Q:%s C:%s DU:%s",
        pct and (tostring(pct) .. "%") or "--",
        sssStr,
        btnRoll and "OK" or "X",
        btnConv and "OK" or "X",
        btnDU and "OK" or "X"
    )
    setStatus(msg)
    addLog(msg)
end)

-- ==================== HÀM ĐỔI UNIT (CHỈ BẤM SLOT ĐẦU TIÊN) ====================
local function switchToFirstSlot(reason)
    local items = scanVisibleLabels()
    local btnDU = findButtonByKeywords(items, { "nhấp để thay đổi", "thay đổi đơn vị", "change unit", "click to change" })
    if not btnDU then
        addLog("Không thấy nút Đổi unit (DU).")
        return false, "Không thấy nút Đổi unit"
    end

    setStatus("Đổi unit (" .. reason .. ") -> bấm Slot #1...")
    addLog("Bấm Đổi unit -> chọn Slot #1")
    clickButton(btnDU)
    task.wait(cfg.switchDelay)

    local slots = findUnitSlots()
    if #slots == 0 then
        return false, "Không còn unit nào ở Slot #1"
    end

    clickButton(slots[1])
    task.wait(cfg.switchDelay)

    if cfg.useSelectBtn then
        local invItems = scanVisibleLabels()
        local btnSel = findButtonByKeywords(invItems, { "chọn", "select", "equip" })
        if btnSel then
            clickButton(btnSel)
            task.wait(cfg.switchDelay)
        end
    end

    return true, nil
end

btnTestSwitch.MouseButton1Click:Connect(function()
    task.spawn(function()
        local ok, err = switchToFirstSlot("Test")
        if ok then
            setStatus("Thử bấm Slot #1 thành công!")
        else
            setStatus("Lỗi đổi unit: " .. tostring(err))
        end
    end)
end)

-- ==================== VÒNG LẶP CHÍNH ====================
local function stopLoop(reason)
    isRunning = false
    btnToggleRun.Text = "BẮT ĐẦU QUAY"
    btnToggleRun.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
    if reason then
        setStatus(reason)
        addLog(reason)
    end
end

btnToggleRun.MouseButton1Click:Connect(function()
    if isRunning then
        stopLoop("Đã dừng thủ công | Roll: " .. rollCount)
        return
    end

    isRunning = true
    rollCount = 0
    switchCount = 0
    btnToggleRun.Text = "DỪNG QUAY"
    btnToggleRun.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
    addLog("Bắt đầu chạy | Min %: " .. cfg.minPercent .. "% | Kiểu bấm: " .. cfg.clickMode)

    task.spawn(function()
        local rollStall = 0
        local convertStall = 0
        local emptySwitchStreak = 0
        local didProgressOnUnit = false
        local lastSig = nil
        local lastAct = nil

        local function handleSwitch(reason)
            if not cfg.autoSwitch then
                stopLoop("Dừng: " .. reason .. " | Roll: " .. rollCount)
                return false
            end

            if didProgressOnUnit then
                emptySwitchStreak = 1
            else
                emptySwitchStreak = emptySwitchStreak + 1
            end

            if emptySwitchStreak >= 2 then
                stopLoop("Dừng: Slot #1 không còn unit đủ điều kiện (" .. reason .. ") | Roll: " .. rollCount)
                return false
            end

            local ok, err = switchToFirstSlot(reason)
            if not ok then
                stopLoop("Dừng: " .. tostring(err) .. " (" .. reason .. ") | Roll: " .. rollCount)
                return false
            end

            switchCount = switchCount + 1
            didProgressOnUnit = false
            rollStall = 0
            convertStall = 0
            lastSig = nil
            lastAct = nil
            return true
        end

        while isRunning do
            local items = scanVisibleLabels()
            if not isRunning then break end

            if hasConfirmPopup(items) then
                addLog("Phát hiện popup cảnh báo bộ lọc -> Đổi sang Slot #1.")
                if not handleSwitch("Popup cảnh báo") then break end
                continue
            end

            local pct = getWorthinessPercent(items)
            local sss = detectSSSByStatLine(items)

            if not pct then
                setStatus("Không thấy % Giá trị xứng đáng... | Roll: " .. rollCount)
                task.wait(0.8)
                continue
            end

            local sig = buildSignature(items, pct, sss.hasTarget)

            -- 1. Có SSS ở dòng đã bật -> Chuyển đổi + Xác nhận
            if sss.hasTarget then
                if lastAct == "CONVERT" and sig == lastSig then
                    convertStall = convertStall + 1
                    addLog("Chuyển đổi không đổi (" .. convertStall .. "/" .. cfg.maxStall .. ")")
                    if convertStall >= cfg.maxStall then
                        if not handleSwitch("Không chuyển đổi được nữa") then break end
                        continue
                    end
                else
                    if lastAct == "CONVERT" then
                        didProgressOnUnit = true
                        emptySwitchStreak = 0
                    end
                    convertStall = 0
                end

                local btnConv = findButtonByKeywords(items, { "chuyển đổi", "transfer", "convert" })
                if not btnConv then
                    if not handleSwitch("Không thấy nút Chuyển đổi") then break end
                    continue
                end

                lastSig = sig
                lastAct = "CONVERT"
                rollStall = 0

                local matchedStr = table.concat(sss.matchedNames, ",")
                setStatus("Ra SSS [" .. matchedStr .. "] -> Bấm Chuyển đổi...")
                addLog("Ra SSS [" .. matchedStr .. "] -> Bấm Chuyển đổi")
                clickButton(btnConv)
                task.wait(cfg.confirmDelay)
                if not isRunning then break end

                local popItems = scanVisibleLabels()
                local btnConfirm = findButtonByKeywords(popItems, { "xác nhận", "confirm", "yes", "đồng ý" })
                if btnConfirm then
                    setStatus("Đang bấm Xác nhận...")
                    addLog("Bấm Xác nhận")
                    clickButton(btnConfirm)
                else
                    addLog("Chưa thấy nút Xác nhận sau Chuyển đổi.")
                end
                task.wait(0.6)
                continue
            end

            -- 2. % dưới mốc quay -> Đổi sang Slot #1
            if pct < cfg.minPercent then
                if not handleSwitch(pct .. "% dưới mốc " .. cfg.minPercent .. "%") then break end
                continue
            end

            -- 3. Kiểm tra kẹt / hết Khối chỉ số
            if lastAct == "ROLL" and sig == lastSig then
                rollStall = rollStall + 1
                addLog("Quay không đổi (" .. rollStall .. "/" .. cfg.maxStall .. ") | %: " .. pct .. "%")
                if rollStall >= cfg.maxStall then
                    if not handleSwitch("Hết lượt hoặc không quay được nữa") then break end
                    continue
                end
            else
                if lastAct == "ROLL" then
                    didProgressOnUnit = true
                    -- AUTO STAT REROLL - ANIME CRUSADERS X (Luau)
-- Đọc trực tiếp từ PlayerGui | Tự lọc Worthiness >= 100% | Đổi unit luôn bấm Slot #1

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local UI_NAME = "ACX_AutoStatReroll_UI"
local uiParent = (type(gethui) == "function" and gethui()) or CoreGui
pcall(function()
    local old = uiParent:FindFirstChild(UI_NAME)
    if old then old:Destroy() end
end)
pcall(function()
    local old2 = playerGui:FindFirstChild(UI_NAME)
    if old2 then old2:Destroy() end
end)

-- ==================== CẤU HÌNH ====================
local cfg = {
    minPercent = 100,        -- Chỉ quay khi Giá trị xứng đáng >= mốc này (cũng là số điền vào ô Worthiness)
    rollDelay = 0.65,        -- Nghỉ giữa mỗi lượt quay (giây)
    confirmDelay = 0.65,     -- Chờ sau khi bấm Chuyển đổi rồi mới bấm Xác nhận (giây)
    switchDelay = 0.75,      -- Chờ giữa các bước đổi unit (giây)
    filterDelay = 0.55,      -- Chờ giữa các bước mở Filters -> điền 100 -> Apply (giây)
    maxStall = 3,            -- Số lần màn hình không đổi liên tiếp trước khi đổi unit
    autoSwitch = true,       -- Tự đổi unit sang Slot #1 khi không quay / chuyển đổi được nữa
    autoFilter = true,       -- Tự bấm Filters và điền mốc % vào ô Worthiness khi mở Bộ sưu tập
    useSelectBtn = true,     -- Bấm thêm nút Chọn (Select) sau khi bấm Slot #1
    clickMode = "SIGNAL",    -- "SIGNAL" (getconnections/firesignal) hoặc "TOUCH" (VirtualInputManager)
    targetDmg = true,        -- Săn SSS ở dòng Sát thương / Damage
    targetSpa = true,        -- Săn SSS ở dòng Spa / Speed
    targetRng = true,        -- Săn SSS ở dòng Phạm vi / Range
}

local isRunning = false
local isCollapsed = false
local rollCount = 0
local switchCount = 0
local logEntries = {}
local MAX_LOGS = 60

-- ==================== TIỆN ÍCH XỬ LÝ UI ====================
local function stripRichText(s)
    if type(s) ~= "string" then return "" end
    local cleaned = string.gsub(s, "<[^>]+>", "")
    cleaned = string.gsub(cleaned, "%s+", " ")
    return string.match(cleaned, "^%s*(.-)%s*$") or ""
end

local function getObjTexts(obj)
    local out = {}
    if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
        local ok1, t1 = pcall(function() return obj.Text end)
        if ok1 and type(t1) == "string" and t1 ~= "" then
            table.insert(out, stripRichText(t1))
        end
        local ok2, t2 = pcall(function() return obj.ContentText end)
        if ok2 and type(t2) == "string" and t2 ~= "" and t2 ~= t1 then
            table.insert(out, stripRichText(t2))
        end
    end
    return out
end

local function isGuiVisible(obj)
    if not obj or not obj.Parent then return false end
    if obj:IsA("GuiObject") then
        if not obj.Visible then return false end
        if obj.AbsoluteSize.X < 2 or obj.AbsoluteSize.Y < 2 then return false end
    end
    local cur = obj
    while cur and cur ~= playerGui and cur ~= CoreGui do
        if cur.Name == UI_NAME then return false end
        if cur:IsA("LayerCollector") then
            if not cur.Enabled then return false end
            return true
        elseif cur:IsA("GuiObject") then
            if not cur.Visible then return false end
        end
        cur = cur.Parent
    end
    return true
end

local function findEnclosingButton(obj)
    local cur = obj
    for _ = 1, 5 do
        if not cur then break end
        if cur:IsA("GuiButton") and isGuiVisible(cur) then
            return cur
        end
        cur = cur.Parent
    end
    return nil
end

local function textMatchesAny(textList, keywords)
    for _, raw in ipairs(textList) do
        local low = string.lower(raw)
        for _, kw in ipairs(keywords) do
            if string.find(low, string.lower(kw), 1, true) then
                return true, raw
            end
        end
    end
    return false, nil
end

local function scanVisibleLabels()
    local items = {}
    for _, inst in ipairs(playerGui:GetDescendants()) do
        if (inst:IsA("TextLabel") or inst:IsA("TextButton")) and isGuiVisible(inst) then
            local texts = getObjTexts(inst)
            if #texts > 0 then
                local pos = inst.AbsolutePosition
                local sz = inst.AbsoluteSize
                table.insert(items, {
                    obj = inst,
                    texts = texts,
                    primary = texts[1],
                    x = pos.X + sz.X * 0.5,
                    y = pos.Y + sz.Y * 0.5,
                })
            end
        end
    end
    return items
end

local function findButtonByKeywords(items, keywords)
    for _, it in ipairs(items) do
        local ok = textMatchesAny(it.texts, keywords)
        if ok then
            local btn = findEnclosingButton(it.obj)
            if btn then return btn, it end
        end
    end
    return nil, nil
end

local function clickButton(btn)
    if not btn or not btn.Parent then return false end
    local fired = false

    if cfg.clickMode == "SIGNAL" then
        if type(getconnections) == "function" then
            local events = { "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }
            for _, evName in ipairs(events) do
                pcall(function()
                    local conns = getconnections(btn[evName])
                    for _, conn in ipairs(conns) do
                        if conn.Function or conn.Fire then
                            pcall(function() conn:Fire() end)
                            fired = true
                        end
                    end
                end)
            end
        end
        if (not fired) and type(firesignal) == "function" then
            pcall(function()
                firesignal(btn.Activated)
                firesignal(btn.MouseButton1Click)
                fired = true
            end)
        end
    end

    if (not fired) or cfg.clickMode == "TOUCH" then
        pcall(function()
            local inset = GuiService:GetGuiInset()
            local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5 + inset.X
            local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5 + inset.Y
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
            task.wait(0.05)
            VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
            fired = true
        end)
    end

    return fired
end

-- ==================== LOGIC LỌC WORTHINESS TRONG FILTERS ====================
local function scrollFiltersToBottom()
    for _, sf in ipairs(playerGui:GetDescendants()) do
        if sf:IsA("ScrollingFrame") and isGuiVisible(sf) then
            local hasWorthiness = false
            for _, d in ipairs(sf:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    local low = string.lower(stripRichText(d.Text))
                    if string.find(low, "worthiness", 1, true)
                        or string.find(low, "stat grades", 1, true)
                        or string.find(low, "xứng đáng", 1, true) then
                        hasWorthiness = true
                        break
                    end
                end
            end
            if hasWorthiness then
                pcall(function()
                    local maxY = math.max(sf.AbsoluteCanvasSize.Y, 2000)
                    sf.CanvasPosition = Vector2.new(0, maxY)
                end)
                return true
            end
        end
    end
    return false
end

local function findWorthinessTextBox(items)
    local anchorY = nil
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "worthiness", "at least or exactly", "giá trị xứng đáng", "ít nhất" }) then
            anchorY = it.y
            break
        end
    end

    local bestNear, minDy = nil, 99999
    for _, inst in ipairs(playerGui:GetDescendants()) do
        if inst:IsA("TextBox") and isGuiVisible(inst) then
            local ph = string.lower(stripRichText(inst.PlaceholderText or ""))
            local isSearch = string.find(ph, "search", 1, true) or string.find(ph, "tìm kiếm", 1, true)
            if not isSearch then
                -- Ưu tiên đúng ô có chữ gợi ý "e.g. 150" hoặc "0-400"
                if string.find(ph, "150", 1, true)
                    or string.find(ph, "0-400", 1, true)
                    or string.find(ph, "worthiness", 1, true) then
                    return inst
                end
                if anchorY then
                    local cy = inst.AbsolutePosition.Y + inst.AbsoluteSize.Y * 0.5
                    local dy = math.abs(cy - anchorY)
                    if dy <= 130 and dy < minDy then
                        minDy = dy
                        bestNear = inst
                    end
                end
            end
        end
    end

    return bestNear
end

local function fillTextBoxValue(tb, valueStr)
    if not tb or not tb.Parent then return false end
    local ok = pcall(function()
        tb:CaptureFocus()
        task.wait(0.08)
        tb.Text = valueStr
        task.wait(0.08)
        tb:ReleaseFocus(true)
        task.wait(0.05)
        if tb.Text ~= valueStr then
            tb.Text = valueStr
        end
    end)
    return ok
end

-- ==================== LOGIC ĐỌC CHỈ SỐ ====================
local function getWorthinessPercent(items)
    local anchorY = nil
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "giá trị xứng đáng", "xứng đáng", "worthiness" }) then
            anchorY = it.y
            break
        end
    end

    local candidates = {}
    for _, it in ipairs(items) do
        for _, txt in ipairs(it.texts) do
            if not string.find(txt, "%+%s*%d") then
                local numStr = string.match(txt, "(%d+%.?%d*)%s*%%")
                if numStr then
                    local val = tonumber(numStr)
                    if val then
                        table.insert(candidates, { val = val, y = it.y })
                    end
                end
            end
        end
    end

    if #candidates == 0 then return nil end

    if anchorY then
        local bestVal, minDy = nil, 99999
        for _, c in ipairs(candidates) do
            local dy = math.abs(c.y - anchorY)
            if dy <= 110 and dy < minDy then
                minDy = dy
                bestVal = c.val
            end
        end
        if bestVal then return bestVal end
    end

    local maxVal = candidates[1].val
    for _, c in ipairs(candidates) do
        if c.val > maxVal then maxVal = c.val end
    end
    return maxVal
end

local function hasConfirmPopup(items)
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "bạn có chắc", "ban co chac", "are you sure" }) then
            return true
        end
    end
    return false
end

local function hasExactTokenSSS(txt)
    local upper = string.upper(txt)
    for token in string.gmatch(upper, "[A-Z0-9%+]+") do
        if token == "SSS" then
            return true
        end
    end
    return false
end

local function detectSSSByStatLine(items)
    local anchors = {}
    for _, it in ipairs(items) do
        if textMatchesAny(it.texts, { "sát thương", "sat thuong", "damage", "dmg" }) then
            table.insert(anchors, { key = "DMG", name = "Sát thương", y = it.y })
        elseif textMatchesAny(it.texts, { "phạm vi", "pham vi", "range", "rng" }) then
            table.insert(anchors, { key = "RNG", name = "Phạm vi", y = it.y })
        elseif textMatchesAny(it.texts, { "speed" }) then
            table.insert(anchors, { key = "SPA", name = "Spa", y = it.y })
        else
            for _, t in ipairs(it.texts) do
                for w in string.gmatch(string.lower(t), "[a-z0-9]+") do
                    if w == "spa" then
                        table.insert(anchors, { key = "SPA", name = "Spa", y = it.y })
                        break
                    end
                end
            end
        end
    end

    local seen = {}
    local allNames = {}
    local matchedNames = {}

    for _, it in ipairs(items) do
        local isSSS = false
        for _, t in ipairs(it.texts) do
            if hasExactTokenSSS(t) then
                isSSS = true
                break
            end
        end
        if isSSS then
            local lineKey, lineName = "ANY", "Chưa rõ dòng"
            local bestAnchor, minDy = nil, 99999
            for _, a in ipairs(anchors) do
                local dy = math.abs(it.y - a.y)
                if dy < minDy then
                    minDy = dy
                    bestAnchor = a
                end
            end
            if bestAnchor and minDy <= 75 then
                lineKey = bestAnchor.key
                lineName = bestAnchor.name
            end

            if not seen[lineKey] then
                seen[lineKey] = true
                table.insert(allNames, lineName)

                local isWanted =
                    (lineKey == "DMG" and cfg.targetDmg) or
                    (lineKey == "SPA" and cfg.targetSpa) or
                    (lineKey == "RNG" and cfg.targetRng) or
                    (lineKey == "ANY" and (cfg.targetDmg or cfg.targetSpa or cfg.targetRng))

                if isWanted then
                    table.insert(matchedNames, lineName)
                end
            end
        end
    end

    return {
        allNames = allNames,
        matchedNames = matchedNames,
        hasAnySSS = #allNames > 0,
        hasTarget = #matchedNames > 0,
    }
end

local function buildSignature(items, pct, hasTarget)
    local parts = {}
    for _, it in ipairs(items) do
        local p = it.primary
        if string.find(p, "%%") or hasExactTokenSSS(p) or string.match(p, "^[A-DS][%+%-]?$") then
            table.insert(parts, p)
        end
    end
    table.sort(parts)
    return tostring(pct or "NA") .. "#" .. (hasTarget and "1" or "0") .. "#" .. table.concat(parts, "|")
end

-- Tìm danh sách ô unit (slot) trong bảng Bộ sưu tập / Collection (sắp xếp từ trên xuống, trái sang phải)
local function findUnitSlots()
    local slots = {}
    local seenBtn = {}

    for _, sf in ipairs(playerGui:GetDescendants()) do
        if sf:IsA("ScrollingFrame") and isGuiVisible(sf) and sf.AbsoluteSize.X >= 140 and sf.AbsoluteSize.Y >= 100 then
            local localCards = {}
            for _, desc in ipairs(sf:GetDescendants()) do
                if desc:IsA("GuiButton") and isGuiVisible(desc) and not seenBtn[desc] then
                    local sz = desc.AbsoluteSize
                    if sz.X >= 45 and sz.Y >= 45 and sz.X <= 220 and sz.Y <= 220 then
                        local hasCardHint = false
                        for _, child in ipairs(desc:GetDescendants()) do
                            if child:IsA("TextLabel") then
                                local low = string.lower(stripRichText(child.Text))
                                if string.find(low, "lvl") or string.find(low, "lv") then
                                    hasCardHint = true
                                    break
                                end
                            elseif child:IsA("ViewportFrame") or child:IsA("ImageLabel") then
                                hasCardHint = true
                            end
                        end
                        if hasCardHint then
                            seenBtn[desc] = true
                            table.insert(localCards, desc)
                        end
                    end
                end
            end
            if #localCards > #slots then
                slots = localCards
            end
        end
    end

    table.sort(slots, function(a, b)
        local rowA = math.floor(a.AbsolutePosition.Y / 25)
        local rowB = math.floor(b.AbsolutePosition.Y / 25)
        if rowA ~= rowB then
            return rowA < rowB
        end
        return a.AbsolutePosition.X < b.AbsolutePosition.X
    end)

    return slots
end

-- ==================== TẠO UI NỔI TRONG GAME ====================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = UI_NAME
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local okParent = pcall(function() screenGui.Parent = uiParent end)
if not okParent then
    screenGui.Parent = playerGui
end

local function addCorner(obj, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 6)
    c.Parent = obj
end

local function makeBtn(parent, text, bgColor, size, pos)
    local b = Instance.new("TextButton")
    b.Text = text
    b.BackgroundColor3 = bgColor
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 13
    b.AutoButtonColor = true
    b.BorderSizePixel = 0
    if size then b.Size = size end
    if pos then b.Position = pos end
    addCorner(b, 6)
    b.Parent = parent
    return b
end

-- Nút BOT thu gọn
local fabBtn = makeBtn(screenGui, "BOT", Color3.fromRGB(109, 40, 217), UDim2.new(0, 52, 0, 52), UDim2.new(0, 18, 0, 110))
addCorner(fabBtn, 26)
fabBtn.Visible = false

-- Khung chính
local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 345, 0, 355)
mainFrame.Position = UDim2.new(0, 18, 0, 22)
mainFrame.BackgroundColor3 = Color3.fromRGB(17, 24, 39)
mainFrame.BackgroundTransparency = 0.06
mainFrame.BorderSizePixel = 0
mainFrame.Parent = screenGui
addCorner(mainFrame, 10)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(51, 65, 85)
stroke.Thickness = 1.5
stroke.Parent = mainFrame

-- Thanh tiêu đề
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, -16, 0, 34)
topBar.Position = UDim2.new(0, 8, 0, 6)
topBar.BackgroundTransparency = 1
topBar.Parent = mainFrame

local titleLbl = Instance.new("TextLabel")
titleLbl.Text = "AUTO REROLL (LUAU)"
titleLbl.Size = UDim2.new(1, -76, 1, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(253, 224, 71)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 15
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local btnMin = makeBtn(topBar, "_", Color3.fromRGB(51, 65, 85), UDim2.new(0, 32, 0, 30), UDim2.new(1, -70, 0, 2))
local btnClose = makeBtn(topBar, "X", Color3.fromRGB(185, 28, 28), UDim2.new(0, 32, 0, 30), UDim2.new(1, -32, 0, 2))

-- Thanh trạng thái
local statusLbl = Instance.new("TextLabel")
statusLbl.Text = "Trạng thái: Chờ | %: -- | Roll: 0"
statusLbl.Size = UDim2.new(1, -16, 0, 34)
statusLbl.Position = UDim2.new(0, 8, 0, 44)
statusLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
statusLbl.TextColor3 = Color3.fromRGB(241, 245, 249)
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 12
statusLbl.TextWrapped = true
statusLbl.Parent = mainFrame
addCorner(statusLbl, 6)

-- Thanh tab
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -16, 0, 32)
tabBar.Position = UDim2.new(0, 8, 0, 84)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabRun = makeBtn(tabBar, "CHẠY", Color3.fromRGB(2, 132, 199), UDim2.new(0.32, 0, 1, 0), UDim2.new(0, 0, 0, 0))
local tabCfg = makeBtn(tabBar, "CÀI ĐẶT", Color3.fromRGB(51, 65, 85), UDim2.new(0.32, 0, 1, 0), UDim2.new(0.34, 0, 0, 0))
local tabLog = makeBtn(tabBar, "LOG / QUÉT", Color3.fromRGB(51, 65, 85), UDim2.new(0.32, 0, 1, 0), UDim2.new(0.68, 0, 0, 0))

-- Khung nội dung tab
local contentFrame = Instance.new("Frame")
contentFrame.Size = UDim2.new(1, -16, 1, -128)
contentFrame.Position = UDim2.new(0, 8, 0, 122)
contentFrame.BackgroundTransparency = 1
contentFrame.Parent = mainFrame

-- === TAB 1: CHẠY ===
local pageRun = Instance.new("Frame")
pageRun.Size = UDim2.new(1, 0, 1, 0)
pageRun.BackgroundTransparency = 1
pageRun.Parent = contentFrame

local btnToggleRun = makeBtn(pageRun, "BẮT ĐẦU QUAY", Color3.fromRGB(21, 128, 61), UDim2.new(1, 0, 0, 36), UDim2.new(0, 0, 0, 0))
btnToggleRun.TextSize = 14

local btnTestRead = makeBtn(pageRun, "ĐỌC THỬ", Color3.fromRGB(109, 40, 217), UDim2.new(0.32, 0, 0, 32), UDim2.new(0, 0, 0, 42))
local btnTestSwitch = makeBtn(pageRun, "THỬ SLOT #1", Color3.fromRGB(67, 56, 202), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.34, 0, 0, 42))
local btnTestFilter = makeBtn(pageRun, "THỬ LỌC", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.68, 0, 0, 42))

local btnClickMode = makeBtn(pageRun, "Kiểu bấm: SIGNAL", Color3.fromRGB(14, 116, 144), UDim2.new(0.48, 0, 0, 32), UDim2.new(0, 0, 0, 80))
local btnAutoSwitch = makeBtn(pageRun, "Đổi Slot #1: BẬT", Color3.fromRGB(124, 58, 237), UDim2.new(0.48, 0, 0, 32), UDim2.new(0.52, 0, 0, 80))

local btnAutoFilter = makeBtn(pageRun, "Tự lọc Worthiness (>=100%): BẬT", Color3.fromRGB(15, 118, 110), UDim2.new(1, 0, 0, 32), UDim2.new(0, 0, 0, 118))

local lblLines = Instance.new("TextLabel")
lblLines.Text = "Phân biệt dòng săn SSS:"
lblLines.Size = UDim2.new(1, 0, 0, 20)
lblLines.Position = UDim2.new(0, 0, 0, 156)
lblLines.BackgroundTransparency = 1
lblLines.TextColor3 = Color3.fromRGB(147, 197, 253)
lblLines.Font = Enum.Font.GothamBold
lblLines.TextSize = 12
lblLines.TextXAlignment = Enum.TextXAlignment.Left
lblLines.Parent = pageRun

local btnDmg = makeBtn(pageRun, "DMG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 32), UDim2.new(0, 0, 0, 180))
local btnSpa = makeBtn(pageRun, "SPA: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.34, 0, 0, 180))
local btnRng = makeBtn(pageRun, "RNG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.68, 0, 0, 180))

-- === TAB 2: CÀI ĐẶT ===
local pageCfg = Instance.new("ScrollingFrame")
pageCfg.Size = UDim2.new(1, 0, 1, 0)
pageCfg.CanvasSize = UDim2.new(0, 0, 0, 250)
pageCfg.ScrollBarThickness = 4
pageCfg.BackgroundTransparency = 1
pageCfg.Visible = false
pageCfg.Parent = contentFrame

local function refreshAutoFilterBtn()
    btnAutoFilter.Text = "Tự lọc Worthiness (>=" .. tostring(cfg.minPercent) .. "%): " .. (cfg.autoFilter and "BẬT" or "TẮT")
    btnAutoFilter.BackgroundColor3 = cfg.autoFilter and Color3.fromRGB(15, 118, 110) or Color3.fromRGB(71, 85, 105)
end

local function addStepperRow(yPos, labelText, getVal, onDelta)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -6, 0, 34)
    row.Position = UDim2.new(0, 0, 0, yPos)
    row.BackgroundTransparency = 1
    row.Parent = pageCfg

    local lbl = Instance.new("TextLabel")
    lbl.Text = labelText
    lbl.Size = UDim2.new(0.52, 0, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.TextColor3 = Color3.fromRGB(226, 232, 240)
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 13
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local minus = makeBtn(row, "-", Color3.fromRGB(51, 65, 85), UDim2.new(0, 34, 0, 30), UDim2.new(0.54, 0, 0, 2))
    local valLbl = Instance.new("TextLabel")
    valLbl.Text = tostring(getVal())
    valLbl.Size = UDim2.new(0, 62, 0, 30)
    valLbl.Position = UDim2.new(0.54, 38, 0, 2)
    valLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
    valLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    valLbl.Font = Enum.Font.GothamBold
    valLbl.TextSize = 13
    valLbl.Parent = row
    addCorner(valLbl, 6)

    local plus = makeBtn(row, "+", Color3.fromRGB(51, 65, 85), UDim2.new(0, 34, 0, 30), UDim2.new(0.54, 104, 0, 2))

    minus.MouseButton1Click:Connect(function()
        onDelta(-1)
        valLbl.Text = tostring(getVal())
    end)
    plus.MouseButton1Click:Connect(function()
        onDelta(1)
        valLbl.Text = tostring(getVal())
    end)
end

addStepperRow(0, "Min % quay / lọc:", function() return cfg.minPercent end, function(d)
    cfg.minPercent = math.max(0, math.min(400, cfg.minPercent + d * 10))
    refreshAutoFilterBtn()
end)
addStepperRow(40, "Delay quay (s):", function() return string.format("%.2f", cfg.rollDelay) end, function(d)
    cfg.rollDelay = math.max(0.25, math.floor((cfg.rollDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(80, "Chờ Xác nhận (s):", function() return string.format("%.2f", cfg.confirmDelay) end, function(d)
    cfg.confirmDelay = math.max(0.25, math.floor((cfg.confirmDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(120, "Chờ đổi unit (s):", function() return string.format("%.2f", cfg.switchDelay) end, function(d)
    cfg.switchDelay = math.max(0.3, math.floor((cfg.switchDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(160, "Chờ bước lọc (s):", function() return string.format("%.2f", cfg.filterDelay) end, function(d)
    cfg.filterDelay = math.max(0.25, math.floor((cfg.filterDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(200, "Kẹt tối đa:", function() return cfg.maxStall end, function(d)
    cfg.maxStall = math.max(1, cfg.maxStall + d)
end)

-- === TAB 3: LOG / QUÉT UI ===
local pageLog = Instance.new("Frame")
pageLog.Size = UDim2.new(1, 0, 1, 0)
pageLog.BackgroundTransparency = 1
pageLog.Visible = false
pageLog.Parent = contentFrame

local btnScanUI = makeBtn(pageLog, "QUÉT UI", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 32), UDim2.new(0, 0, 0, 0))
local btnCopyLog = makeBtn(pageLog, "COPY LOG", Color3.fromRGB(29, 78, 216), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.34, 0, 0, 0))
local btnClearLog = makeBtn(pageLog, "XÓA LOG", Color3.fromRGB(153, 27, 27), UDim2.new(0.32, 0, 0, 32), UDim2.new(0.68, 0, 0, 0))

local logScroll = Instance.new("ScrollingFrame")
logScroll.Size = UDim2.new(1, 0, 1, -38)
logScroll.Position = UDim2.new(0, 0, 0, 38)
logScroll.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
logScroll.ScrollBarThickness = 5
logScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
logScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
logScroll.Parent = pageLog
addCorner(logScroll, 6)

local logLbl = Instance.new("TextLabel")
logLbl.Text = "Sẵn sàng. Bấm ĐỌC THỬ hoặc THỬ LỌC trước khi chạy."
logLbl.Size = UDim2.new(1, -10, 0, 0)
logLbl.Position = UDim2.new(0, 5, 0, 5)
logLbl.AutomaticSize = Enum.AutomaticSize.Y
logLbl.BackgroundTransparency = 1
logLbl.TextColor3 = Color3.fromRGB(226, 232, 240)
logLbl.Font = Enum.Font.Code
logLbl.TextSize = 11
logLbl.TextWrapped = true
logLbl.TextXAlignment = Enum.TextXAlignment.Left
logLbl.TextYAlignment = Enum.TextYAlignment.Top
logLbl.Parent = logScroll

-- ==================== HÀM CẬP NHẬT UI & KÉO THẢ ====================
local function addLog(msg)
    local t = os.date("%H:%M:%S")
    table.insert(logEntries, 1, "[" .. t .. "] " .. tostring(msg))
    if #logEntries > MAX_LOGS then
        table.remove(logEntries)
    end
    logLbl.Text = table.concat(logEntries, "\n")
end

local function setStatus(msg)
    statusLbl.Text = tostring(msg)
end

local function makeDraggable(handle, target, onTap)
    local dragging, moved = false, false
    local dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            dragStart = input.Position
            startPos = target.Position
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            if math.abs(delta.X) > 6 or math.abs(delta.Y) > 6 then moved = true end
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            if (not moved) and onTap then onTap() end
        end
    end)
end

makeDraggable(topBar, mainFrame)
makeDraggable(fabBtn, fabBtn, function()
    isCollapsed = false
    fabBtn.Visible = false
    mainFrame.Visible = true
end)

local function switchTab(name)
    pageRun.Visible = (name == "RUN")
    pageCfg.Visible = (name == "CFG")
    pageLog.Visible = (name == "LOG")
    tabRun.BackgroundColor3 = (name == "RUN") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
    tabCfg.BackgroundColor3 = (name == "CFG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
    tabLog.BackgroundColor3 = (name == "LOG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
end

tabRun.MouseButton1Click:Connect(function() switchTab("RUN") end)
tabCfg.MouseButton1Click:Connect(function() switchTab("CFG") end)
tabLog.MouseButton1Click:Connect(function() switchTab("LOG") end)

btnMin.MouseButton1Click:Connect(function()
    isCollapsed = true
    mainFrame.Visible = false
    fabBtn.Visible = true
end)

btnClose.MouseButton1Click:Connect(function()
    isRunning = false
    screenGui:Destroy()
end)

btnClickMode.MouseButton1Click:Connect(function()
    cfg.clickMode = (cfg.clickMode == "SIGNAL") and "TOUCH" or "SIGNAL"
    btnClickMode.Text = "Kiểu bấm: " .. cfg.clickMode
    addLog("Đổi kiểu bấm sang " .. cfg.clickMode)
end)

btnAutoSwitch.MouseButton1Click:Connect(function()
    cfg.autoSwitch = not cfg.autoSwitch
    btnAutoSwitch.Text = "Đổi Slot #1: " .. (cfg.autoSwitch and "BẬT" or "TẮT")
    btnAutoSwitch.BackgroundColor3 = cfg.autoSwitch and Color3.fromRGB(124, 58, 237) or Color3.fromRGB(71, 85, 105)
end)

btnAutoFilter.MouseButton1Click:Connect(function()
    cfg.autoFilter = not cfg.autoFilter
    refreshAutoFilterBtn()
    addLog("Tự lọc Worthiness: " .. (cfg.autoFilter and "BẬT" or "TẮT"))
end)

local function refreshTargetBtns()
    btnDmg.Text = "DMG: " .. (cfg.targetDmg and "BẬT" or "TẮT")
    btnDmg.BackgroundColor3 = cfg.targetDmg and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
    btnSpa.Text = "SPA: " .. (cfg.targetSpa and "BẬT" or "TẮT")
    btnSpa.BackgroundColor3 = cfg.targetSpa and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
    btnRng.Text = "RNG: " .. (cfg.targetRng and "BẬT" or "TẮT")
    btnRng.BackgroundColor3 = cfg.targetRng and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
end

btnDmg.MouseButton1Click:Connect(function() cfg.targetDmg = not cfg.targetDmg; refreshTargetBtns() end)
btnSpa.MouseButton1Click:Connect(function() cfg.targetSpa = not cfg.targetSpa; refreshTargetBtns() end)
btnRng.MouseButton1Click:Connect(function() cfg.targetRng = not cfg.targetRng; refreshTargetBtns() end)

btnClearLog.MouseButton1Click:Connect(function()
    logEntries = {}
    logLbl.Text = "Đã xóa log."
end)

btnCopyLog.MouseButton1Click:Connect(function()
    if type(setclipboard) == "function" then
        setclipboard(table.concat(logEntries, "\n"))
        setStatus("Đã copy log vào clipboard!")
    else
        setStatus("Executor không hỗ trợ setclipboard.")
    end
end)

-- ==================== HÀM BẤM FILTERS & ĐIỀN WORTHINESS ====================
local function applyWorthinessFilter(targetVal)
    local valStr = tostring(targetVal or cfg.minPercent or 100)
    local items = scanVisibleLabels()

    -- Kiểm tra xem bảng Filters đã mở sẵn chưa (có nút Apply / At least)
    local btnApplyNow = findButtonByKeywords(items, { "apply", "áp dụng" })
    if not btnApplyNow then
        local btnFilter = findButtonByKeywords(items, { "filters", "filter", "bộ lọc" })
        if not btnFilter then
            addLog("Không tìm thấy nút Filters trong Bộ sưu tập.")
            return false, "Không thấy nút Filters"
        end
        setStatus("Đang mở Filters để lọc Worthiness >= " .. valStr .. "%...")
        addLog("Bấm nút Filters")
        clickButton(btnFilter)
        task.wait(cfg.filterDelay)
    end

    -- Cuộn bảng Filters xuống cuối để lộ mục Worthiness
    scrollFiltersToBottom()
    task.wait(0.2)

    local filterItems = scanVisibleLabels()

    -- Chọn chế độ "At least" (Ít nhất)
    local btnAtLeast = findButtonByKeywords(filterItems, { "at least", "ít nhất", "tối thiểu" })
    if btnAtLeast then
        clickButton(btnAtLeast)
        task.wait(0.2)
    end

    -- Tìm ô nhập Worthiness (e.g. 150) và điền số 100
    local tbWorth = findWorthinessTextBox(filterItems)
    if not tbWorth then
        addLog("Không tìm thấy ô nhập Worthiness trong Filters.")
        return false, "Không thấy ô nhập Worthiness"
    end

    setStatus("Đang điền " .. valStr .. " vào ô Worthiness...")
    addLog("Điền " .. valStr .. " vào ô Worthiness")
    fillTextBoxValue(tbWorth, valStr)
    task.wait(0.25)

    -- Bấm Apply để áp dụng bộ lọc
    local afterItems = scanVisibleLabels()
    local btnApply = findButtonByKeywords(afterItems, { "apply", "áp dụng" })
    if not btnApply then
        addLog("Không thấy nút Apply sau khi điền Worthiness.")
        return false, "Không thấy nút Apply"
    end

    addLog("Bấm Apply bộ lọc Worthiness >= " .. valStr .. "%")
    clickButton(btnApply)
    task.wait(cfg.filterDelay)
    return true, nil
end

-- ==================== QUÉT UI, ĐỌC THỬ & TEST LỌC ====================
btnScanUI.MouseButton1Click:Connect(function()
    local items = scanVisibleLabels()
    addLog("=== QUÉT UI (" .. #items .. " mục đang hiện) ===")
    local shown = 0
    for _, it in ipairs(items) do
        local btn = findEnclosingButton(it.obj)
        local tag = btn and "[BTN:" .. btn.Name .. "] " or "[TXT] "
        addLog(tag .. table.concat(it.texts, " / "))
        shown = shown + 1
        if shown >= 35 then break end
    end
    setStatus("Đã quét " .. #items .. " mục (xem tab LOG).")
end)

btnTestRead.MouseButton1Click:Connect(function()
    local items = scanVisibleLabels()
    local pct = getWorthinessPercent(items)
    local sss = detectSSSByStatLine(items)
    local btnRoll = findButtonByKeywords(items, { "quay lại", "reroll", "roll" })
    local btnConv = findButtonByKeywords(items, { "chuyển đổi", "transfer", "convert" })
    local btnDU = findButtonByKeywords(items, { "nhấp để thay đổi", "thay đổi đơn vị", "change unit", "click to change" })

    local sssStr = (#sss.allNames > 0) and table.concat(sss.allNames, ",") or "Không"
    local msg = string.format("Test | %%: %s | SSS: %s | Q:%s C:%s DU:%s",
        pct and (tostring(pct) .. "%") or "--",
        sssStr,
        btnRoll and "OK" or "X",
        btnConv and "OK" or "X",
        btnDU and "OK" or "X"
    )
    setStatus(msg)
    addLog(msg)
end)

btnTestFilter.MouseButton1Click:Connect(function()
    task.spawn(function()
        local ok, err = applyWorthinessFilter(cfg.minPercent)
        if ok then
            setStatus("Đã lọc Worthiness >= " .. cfg.minPercent .. "% thành công!")
        else
            setStatus("Lỗi lọc: " .. tostring(err))
        end
    end)
end)

-- ==================== HÀM ĐỔI UNIT (LỌC WORTHINESS + BẤM SLOT #1) ====================
local function switchToFirstSlot(reason, shouldApplyFilter)
    local items = scanVisibleLabels()
    local btnDU = findButtonByKeywords(items, { "nhấp để thay đổi", "thay đổi đơn vị", "change unit", "click to change" })
    if not btnDU then
        addLog("Không thấy nút Đổi unit (DU).")
        return false, "Không thấy nút Đổi unit", false
    end

    setStatus("Đổi unit (" .. reason .. ") -> mở Bộ sưu tập...")
    addLog("Bấm Đổi unit")
    clickButton(btnDU)
    task.wait(cfg.switchDelay)

    local filterDone = false
    if cfg.autoFilter and shouldApplyFilter then
        local okF, errF = applyWorthinessFilter(cfg.minPercent)
        if okF then
            filterDone = true
        else
            addLog("Bỏ qua lọc (" .. tostring(errF) .. "), tiếp tục chọn Slot #1.")
        end
    end

    setStatus("Đang bấm Slot #1...")
    addLog("Chọn Slot #1")
    local slots = findUnitSlots()
    if #slots == 0 then
        return false, "Không còn unit nào ở Slot #1", filterDone
    end

    clickButton(slots[1])
    task.wait(cfg.switchDelay)

    if cfg.useSelectBtn then
        local invItems = scanVisibleLabels()
        local btnSel = findButtonByKeywords(invItems, { "chọn", "select", "equip" })
        if btnSel then
            clickButton(btnSel)
            task.wait(cfg.switchDelay)
        end
    end

    return true, nil, filterDone
end

btnTestSwitch.MouseButton1Click:Connect(function()
    task.spawn(function()
        local ok, err = switchToFirstSlot("Test", cfg.autoFilter)
        if ok then
            setStatus("Thử lọc và bấm Slot #1 thành công!")
        else
            setStatus("Lỗi đổi unit: " .. tostring(err))
        end
    end)
end)

-- ==================== VÒNG LẶP CHÍNH ====================
local function stopLoop(reason)
    isRunning = false
    btnToggleRun.Text = "BẮT ĐẦU QUAY"
    btnToggleRun.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
    if reason then
        setStatus(reason)
        addLog(reason)
    end
end

btnToggleRun.MouseButton1Click:Connect(function()
    if isRunning then
        stopLoop("Đã dừng thủ công | Roll: " .. rollCount)
        return
    end

    isRunning = true
    rollCount = 0
    switchCount = 0
    btnToggleRun.Text = "DỪNG QUAY"
    btnToggleRun.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
    addLog("Bắt đầu chạy | Min %: " .. cfg.minPercent .. "% | Tự lọc: " .. (cfg.autoFilter and "BẬT" or "TẮT"))

    task.spawn(function()
        local rollStall = 0
        local convertStall = 0
        local emptySwitchStreak = 0
        local didProgressOnUnit = false
        local filterApplied = false
        local lastSig = nil
        local lastAct = nil

        local function handleSwitch(reason)
            if not cfg.autoSwitch then
                stopLoop("Dừng: " .. reason .. " | Roll: " .. rollCount)
                return false
            end

            if didProgressOnUnit then
                emptySwitchStreak = 1
            else
                emptySwitchStreak = emptySwitchStreak + 1
            end

            if emptySwitchStreak >= 2 then
                stopLoop("Dừng: Slot #1 không còn unit đủ điều kiện (" .. reason .. ") | Roll: " .. rollCount)
                return false
            end

            local ok, err, didFilter = switchToFirstSlot(reason, not filterApplied)
            if didFilter then
                filterApplied = true
            end
            if not ok then
                stopLoop("Dừng: " .. tostring(err) .. " (" .. reason .. ") | Roll: " .. rollCount)
                return false
            end

            switchCount = switchCount + 1
            didProgressOnUnit = false
            rollStall = 0
            convertStall = 0
            lastSig = nil
            lastAct = nil
            return true
        end

        while isRunning do
            local items = scanVisibleLabels()
            if not isRunning then break end

            if hasConfirmPopup(items) then
                addLog("Phát hiện popup cảnh báo bộ lọc -> Đổi sang Slot #1.")
                if not handleSwitch("Popup cảnh báo") then break end
                continue
            end

            local pct = getWorthinessPercent(items)
            local sss = detectSSSByStatLine(items)

            if not pct then
                setStatus("Không thấy % Giá trị xứng đáng... | Roll: " .. rollCount)
                task.wait(0.8)
                continue
            end

            local sig = buildSignature(items, pct, sss.hasTarget)

            -- 1. Có SSS ở dòng đã bật -> Chuyển đổi + Xác nhận
            if sss.hasTarget then
                if lastAct == "CONVERT" and sig == lastSig then
                    convertStall = convertStall + 1
                    addLog("Chuyển đổi không đổi (" .. convertStall .. "/" .. cfg.maxStall .. ")")
                    if convertStall >= cfg.maxStall then
                        if not handleSwitch("Không chuyển đổi được nữa") then break end
                        continue
                    end
                else
                    if lastAct == "CONVERT" then
                        didProgressOnUnit = true
                        emptySwitchStreak = 0
                    end
                    convertStall = 0
                end

                local btnConv = findButtonByKeywords(items, { "chuyển đổi", "transfer", "convert" })
                if not btnConv then
                    if not handleSwitch("Không thấy nút Chuyển đổi") then break end
                    continue
                end

                lastSig = sig
                lastAct = "CONVERT"
                rollStall = 0

                local matchedStr = table.concat(sss.matchedNames, ",")
                setStatus("Ra SSS [" .. matchedStr .. "] -> Bấm Chuyển đổi...")
                addLog("Ra SSS [" .. matchedStr .. "] -> Bấm Chuyển đổi")
                clickButton(btnConv)
                task.wait(cfg.confirmDelay)
                if not isRunning then break end

                local popItems = scanVisibleLabels()
                local btnConfirm = findButtonByKeywords(popItems, { "xác nhận", "confirm", "yes", "đồng ý" })
                if btnConfirm then
                    setStatus("Đang bấm Xác nhận...")
                    addLog("Bấm Xác nhận")
                    clickButton(btnConfirm)
                else
                    addLog("Chưa thấy nút Xác nhận sau Chuyển đổi.")
                end
                task.wait(0.6)
                continue
            end

            -- 2. % dưới mốc quay -> Đổi sang Slot #1
            if pct < cfg.minPercent then
                if not handleSwitch(pct .. "% dưới mốc " .. cfg.minPercent .. "%") then break end
                continue
            end

            -- 3. Kiểm tra kẹt / hết Khối chỉ số
            if lastAct == "ROLL" and sig == lastSig then
                rollStall = rollStall + 1
                addLog("Quay không đổi (" .. rollStall .. "/" .. cfg.maxStall .. ") | %: " .. pct .. "%")
                if rollStall >= cfg.maxStall then
                    if not handleSwitch("Hết lượt hoặc không quay được nữa") then break end
                    continue
                end
            else
                if lastAct == "ROLL" then
                    didProgressOnUnit = true
                    emptySwitchStreak = 0
                end
                rollStall = 0
            end

            -- 4. Tiếp tục quay
            local btnRoll = findButtonByKeywords(items, { "quay lại", "reroll", "roll" })
            if not btnRoll then
                setStatus("Không tìm thấy nút Quay lại!")
                task.wait(0.8)
                continue
            end

            lastSig = sig
            lastAct = "ROLL"
            convertStall = 0

            clickButton(btnRoll)
            rollCount = rollCount + 1
            setStatus("Chạy | %: " .. pct .. "% | Đổi: " .. switchCount .. " | Roll: " .. rollCount)
            task.wait(cfg.rollDelay)
        end
    end)
end)
 = 0
                end
                rollStall = 0
            end

            -- 4. Tiếp tục quay
            local btnRoll = findButtonByKeywords(items, { "quay lại", "reroll", "roll" })
            if not btnRoll then
                setStatus("Không tìm thấy nút Quay lại!")
                task.wait(0.8)
                continue
            end

            lastSig = sig
            lastAct = "ROLL"
            convertStall = 0

            clickButton(btnRoll)
            rollCount = rollCount + 1
            setStatus("Chạy | %: " .. pct .. "% | Đổi: " .. switchCount .. " | Roll: " .. rollCount)
            task.wait(cfg.rollDelay)
        end
    end)
end)
