-- AUTO STAT REROLL & TRANSFER - ANIME CRUSADERS X (Luau)
-- Tích hợp:
-- 1. Tab CHẠY: Tự lọc Worthiness, chọn Slot #1, quay SSS, Convert + Confirm không bị đơ
-- 2. Tab CHUYỂN: Mở Keep không cần Touch (Signal/Connections/GetGuiObjectsAtPosition) -> Lọc Pha (Tradeable + đảo 3 ô SSS) -> Auto Transfer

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
	minPercent = 100,        -- Mốc Worthiness điền vào Filters và điều kiện quay (>= mốc này)
	rollDelay = 0.70,        -- Nghỉ giữa mỗi lượt quay (giây)
	confirmDelay = 0.65,     -- Thời gian chờ tối thiểu sau khi bấm Chuyển đổi trước khi bấm Xác nhận (giây)
	switchDelay = 0.75,      -- Chờ giữa các bước đổi unit (giây)
	filterDelay = 0.65,      -- Chờ giữa các bước mở Filters -> điền 100 -> Apply (giây)
	maxStall = 3,            -- Số lần màn hình không đổi liên tiếp trước khi đổi unit
	autoSwitch = true,       -- Tự đổi sang Slot #1 khi không quay / chuyển đổi được nữa
	autoFilter = true,       -- Chạy lọc Worthiness đầu tiên khi bắt đầu
	autoTeleport = false,    -- Mặc định tắt tele để tránh kẹt đầu luồng; bật lại nếu cần
	clickMode = "SIGNAL",    -- "SIGNAL" hoặc "TOUCH" (riêng thẻ Slot #1, Convert & Confirm luôn dùng TOUCH)
	targetDmg = true,        -- Săn SSS ở dòng Damage
	targetSpa = true,        -- Săn SSS ở dòng SPA
	targetRng = true,        -- Săn SSS ở dòng Range
	transferDmg = true,      -- Auto Transfer: chuyển dòng Damage nếu đạt SSS
	transferSpa = true,      -- Auto Transfer: chuyển dòng SPA nếu đạt SSS
	transferRng = true,      -- Auto Transfer: chuyển dòng Range nếu đạt SSS
	requireTradeable = true, -- Lọc pha: ưu tiên unit tradeable (bật nút Tradeable nếu có / bỏ qua Locked & Equipped)
	transferMaxCycles = 20,  -- Số lượt chuyển tối đa mỗi lần bấm AUTO CHUYỂN
	transferStepDelay = 0.45,-- Nghỉ giữa các bước chuyển stat
}

local STAT_PAD_POS = Vector3.new(1878.8, 463.7, -198.2)
local STAT_PAD_TARGET = CFrame.new(1878.8, 466.5, -198.2)

local DU_KEYWORDS = {
	"click to choose",
	"choose a unit",
	"click to change",
	"change unit",
	"nhấp để chọn một đơn vị",
	"nhấp để chọn",
	"nhấp để thay đổi",
	"thay đổi đơn vị",
}

local isRunning = false
local isTransferRunning = false
local isCollapsed = false
local rollCount = 0
local switchCount = 0
local transferCount = 0
local currentFilterPhase = 1
local logEntries = {}
local MAX_LOGS = 60

local statusLbl = nil
local logLbl = nil

local function addLog(msg)
	local t = os.date("%H:%M:%S")
	table.insert(logEntries, 1, "[" .. t .. "] " .. tostring(msg))
	if #logEntries > MAX_LOGS then
		table.remove(logEntries)
	end
	if logLbl then
		logLbl.Text = table.concat(logEntries, "\n")
	end
end

local function setStatus(msg)
	if statusLbl then
		statusLbl.Text = tostring(msg)
	end
end

-- ==================== TIỆN ÍCH XỬ LÝ UI ====================
local function stripRichText(s)
	if type(s) ~= "string" then return "" end
	local cleaned = string.gsub(s, "<[^>]+>", "")
	cleaned = string.gsub(cleaned, "%s+", " ")
	return string.match(cleaned, "^%s*(.-)%s*$") or ""
end

local function cleanLower(s)
	return string.lower(stripRichText(s))
end

local function isOwnBotGui(obj)
	local cur = obj
	while cur do
		if cur.Name == UI_NAME then
			return true
		end
		cur = cur.Parent
	end
	return false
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

local function isOnScreen(obj)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local pos = obj.AbsolutePosition
	local sz = obj.AbsoluteSize
	if sz.X < 2 or sz.Y < 2 then return false end
	if pos.X + sz.X <= 2 or pos.Y + sz.Y <= 2 then return false end
	if pos.X >= vp.X - 2 or pos.Y >= vp.Y - 2 then return false end
	return true
end

local function isGuiVisible(obj)
	if not obj or not obj.Parent then return false end
	if isOwnBotGui(obj) then return false end
	if obj:IsA("GuiObject") then
		if not obj.Visible then return false end
		if not isOnScreen(obj) then return false end
		if (obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox")) and obj.TextTransparency >= 0.95 then
			return false
		end
	end

	local cur = obj
	while cur and cur ~= playerGui and cur ~= CoreGui do
		if cur.Name == UI_NAME then return false end
		if cur:IsA("LayerCollector") then
			if not cur.Enabled then return false end
			return true
		elseif cur:IsA("CanvasGroup") then
			if (not cur.Visible) or cur.GroupTransparency >= 0.95 then return false end
		elseif cur:IsA("GuiObject") then
			if not cur.Visible then return false end
		end
		cur = cur.Parent
	end
	return true
end

local function findEnclosingButton(obj, cx, cy)
	local cur = obj
	for _ = 1, 8 do
		if not cur then break end
		if cur:IsA("GuiButton") and isGuiVisible(cur) then
			return cur
		end
		cur = cur.Parent
	end

	if cx and cy then
		local rootGui = obj:FindFirstAncestorOfClass("ScreenGui") or playerGui
		local bestBtn, bestArea = nil, math.huge
		for _, inst in ipairs(rootGui:GetDescendants()) do
			if inst:IsA("GuiButton") and isGuiVisible(inst) then
				local pos = inst.AbsolutePosition
				local sz = inst.AbsoluteSize
				if sz.X >= 16 and sz.Y >= 16
					and cx >= pos.X and cx <= pos.X + sz.X
					and cy >= pos.Y and cy <= pos.Y + sz.Y then
					local area = sz.X * sz.Y
					if area < bestArea then
						bestArea = area
						bestBtn = inst
					end
				end
			end
		end
		return bestBtn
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

local function textMatchesExact(textList, exactWords)
	for _, raw in ipairs(textList) do
		local low = string.lower(raw)
		for _, ew in ipairs(exactWords) do
			if low == string.lower(ew) then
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

local function findButtonStrict(items, exactWords, fallbackKeywords, excludeWords, maxLen)
	if exactWords and #exactWords > 0 then
		for _, it in ipairs(items) do
			if textMatchesExact(it.texts, exactWords) then
				local btn = findEnclosingButton(it.obj, it.x, it.y)
				if btn then return btn, it end
			end
		end
	end

	if fallbackKeywords and #fallbackKeywords > 0 then
		for _, it in ipairs(items) do
			local blocked = excludeWords and textMatchesAny(it.texts, excludeWords)
			if not blocked then
				local ok, matchedRaw = textMatchesAny(it.texts, fallbackKeywords)
				if ok and ((not maxLen) or (#matchedRaw <= maxLen)) then
					local btn = findEnclosingButton(it.obj, it.x, it.y)
					if btn then return btn, it end
				end
			end
		end
	end

	return nil, nil
end

local function findButtonByKeywords(items, keywords)
	return findButtonStrict(items, nil, keywords, nil, nil)
end

local function findRerollButton(items)
	return findButtonStrict(
		items,
		{ "reroll", "quay lại" },
		{ "reroll", "quay lại" },
		{ "chance", "cube", "odds", "next", "tỉ lệ", "tỷ lệ", "khối", "auto" },
		20
	)
end

local function findConvertButton(items)
	return findButtonStrict(
		items,
		{ "convert", "chuyển đổi", "transfer" },
		{ "convert", "chuyển đổi", "transfer" },
		{ "chance", "tỉ lệ", "tỷ lệ", "stat token" },
		20
	)
end

local function findConfirmButton(items)
	return findButtonStrict(
		items,
		{ "confirm", "xác nhận", "yes", "đồng ý" },
		{ "confirm", "xác nhận" },
		{ "bạn có chắc", "are you sure", "convert to a stat token" },
		18
	)
end

local function isButtonGreenActive(btn)
	if not btn then return false end
	local ok, c = pcall(function() return btn.BackgroundColor3 end)
	if ok and typeof(c) == "Color3" then
		if c.G > 0.45 and c.G > c.R + 0.12 and c.G > c.B + 0.12 then
			return true
		end
	end
	return false
end

local function isGradeSelected(btn)
	if not btn then return false end
	local okS, stroke = pcall(function() return btn:FindFirstChildOfClass("UIStroke") end)
	if okS and stroke and stroke.Enabled then
		local c = stroke.Color
		if (c.R + c.G + c.B) > 1.6 then return true end
	end
	local okC, bg = pcall(function() return btn.BackgroundColor3 end)
	if okC and typeof(bg) == "Color3" and btn.BackgroundTransparency < 0.65 then
		if bg.R > 0.55 or bg.G > 0.55 then
			return true
		end
	end
	return false
end

local function fireConnAsync(conn)
	task.spawn(function()
		local ok = pcall(function()
			conn:Fire()
		end)
		if not ok and type(conn.Function) == "function" then
			pcall(conn.Function)
		end
	end)
end

local function clickButtonTouch(btn)
	if not btn or not btn.Parent then return false end
	local ok = pcall(function()
		local inset = GuiService:GetGuiInset()
		local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5 + inset.X
		local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5 + inset.Y
		pcall(function()
			VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
		end)
		task.wait(0.03)
		VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
		task.wait(0.05)
		VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
	end)
	return ok
end

local function clickButtonSignal(btn)
	if not btn or not btn.Parent then return false end
	local fired = false
	local seenFn = {}

	if type(getconnections) == "function" then
		local events = { "Activated", "MouseButton1Click" }
		for _, evName in ipairs(events) do
			local okConns, conns = pcall(function()
				return getconnections(btn[evName])
			end)
			if okConns and type(conns) == "table" then
				for _, conn in ipairs(conns) do
					if conn.Enabled ~= false then
						local fn = conn.Function
						if (not fn) or (not seenFn[fn]) then
							if fn then seenFn[fn] = true end
							fireConnAsync(conn)
							fired = true
						end
					end
				end
			end
		end
	end

	if (not fired) and type(firesignal) == "function" then
		task.spawn(function()
			pcall(function() firesignal(btn.Activated) end)
		end)
		fired = true
	end

	return fired
end

local function clickButton(btn, forceMode)
	if not btn or not btn.Parent then return false end
	local mode = forceMode or cfg.clickMode
	if mode == "TOUCH" then
		return clickButtonTouch(btn)
	end
	local ok = clickButtonSignal(btn)
	if not ok then
		return clickButtonTouch(btn)
	end
	return true
end

local function clickButtonConvertAsync(btn)
	if not btn or not btn.Parent then return false end
	task.spawn(function()
		local touched = clickButtonTouch(btn)
		if not touched then
			clickButtonSignal(btn)
		end
	end)
	return true
end

local function waitUntil(conditionFn, timeoutSec, stepSec)
	local deadline = os.clock() + (timeoutSec or 1.5)
	local interval = stepSec or 0.15
	while os.clock() < deadline do
		local res = conditionFn()
		if res then return res end
		task.wait(interval)
	end
	return conditionFn()
end

-- ==================== TỰ TELE TỚI VÙNG TRÒN STAT CUBE ====================
local function getStatPadCFrame()
	local bestPart = nil
	local bestDist = math.huge
	for _, inst in ipairs(workspace:GetDescendants()) do
		if inst:IsA("BasePart") and (inst.Name == "Ring" or inst.Name == "PadEmitter" or inst.Name == "area") then
			local d = (inst.Position - STAT_PAD_POS).Magnitude
			if d <= 8 and d < bestDist then
				bestDist = d
				bestPart = inst
			end
		end
	end
	if bestPart then
		return CFrame.new(bestPart.Position.X, bestPart.Position.Y + 2.8, bestPart.Position.Z)
	end
	return STAT_PAD_TARGET
end

local function teleportToStatPad()
	local char = player.Character or player.CharacterAdded:Wait()
	local root = char:FindFirstChild("HumanoidRootPart") or char:WaitForChild("HumanoidRootPart", 3)
	if not root then
		addLog("Tele bỏ qua: không tìm thấy HumanoidRootPart")
		return false, "Không tìm thấy HumanoidRootPart"
	end

	local targetCf = getStatPadCFrame()
	if (root.Position - targetCf.Position).Magnitude <= 4.0 then
		return true, nil
	end

	setStatus("Đang tele tới bệ Stat Cube...")
	addLog("Đang tele tới bệ Stat Cube...")

	for _ = 1, 2 do
		pcall(function()
			root.CFrame = targetCf
			if char.PivotTo then
				char:PivotTo(targetCf)
			end
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end)
		task.wait(0.25)
		if root.Parent and (root.Position - targetCf.Position).Magnitude <= 7.0 then
			addLog("Đã tới bệ Stat Cube, chờ UI bật...")
			task.wait(0.45)
			return true, nil
		end
	end

	task.wait(0.45)
	return true, nil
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

local function hasStatBonusText(items)
	for _, it in ipairs(items) do
		for _, txt in ipairs(it.texts) do
			if string.find(txt, "%+%s*%d+%.?%d*%s*%%") then
				return true
			end
		end
	end
	return false
end

local function isStatTokenConvertPopup(items)
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "convert to a stat token", "stat token" }) then
			return true
		end
	end
	return false
end

local function hasConfirmPopup(items)
	if isStatTokenConvertPopup(items) then
		return false
	end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "bạn có chắc", "ban co chac", "are you sure" }) then
			return true
		end
	end
	return false
end

local function hasExactTokenSSS(txt)
	local upper = string.upper(txt)
	for token in string.gmatch(upper, "[A-Z0-9!%+%-]+") do
		local clean = string.gsub(token, "[!%+%-]+$", "")
		if clean == "SSS" then
			return true
		end
	end
	return false
end

local function detectSSSByStatLine(items)
	local anchors = {}
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "sát thương", "sat thuong", "damage", "dmg" }) then
			table.insert(anchors, { key = "DMG", name = "Damage", y = it.y })
		elseif textMatchesAny(it.texts, { "phạm vi", "pham vi", "range", "rng" }) then
			table.insert(anchors, { key = "RNG", name = "Range", y = it.y })
		elseif textMatchesAny(it.texts, { "speed" }) then
			table.insert(anchors, { key = "SPA", name = "SPA", y = it.y })
		else
			for _, t in ipairs(it.texts) do
				for w in string.gmatch(string.lower(t), "[a-z0-9]+") do
					if w == "spa" then
						table.insert(anchors, { key = "SPA", name = "SPA", y = it.y })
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
		if string.find(p, "%%") or hasExactTokenSSS(p) or string.match(p, "^[A-DS][%+%-!]?$") then
			table.insert(parts, p)
		end
	end
	table.sort(parts)
	return tostring(pct or "NA") .. "#" .. (hasTarget and "1" or "0") .. "#" .. table.concat(parts, "|")
end

-- ==================== NHẬN DIỆN MÀN HÌNH & LỌC WORTHINESS ====================
local function isFiltersModalOpen(items)
	local hasApply = findButtonStrict(items, { "apply", "áp dụng" }, nil, nil, 15) ~= nil
	if not hasApply then return false end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "worthiness", "stat grades", "at least", "clear", "stat %" }) then
			return true
		end
	end
	return false
end

local function isCollectionOpen(items)
	if isFiltersModalOpen(items) then return false end
	local hasCollectionHeader = false
	for _, it in ipairs(items) do
		if textMatchesExact(it.texts, { "collection", "bộ sưu tập", "items" }) then
			hasCollectionHeader = true
			break
		end
	end
	if not hasCollectionHeader then return false end

	local hasCollectionControl =
		(findButtonStrict(items, { "chọn", "select" }, nil, nil, 10) ~= nil)
		or (findButtonStrict(items, { "hủy", "cancel" }, nil, nil, 10) ~= nil)
		or (findButtonStrict(items, { "filters" }, { "filters" }, nil, 16) ~= nil)
	return hasCollectionControl
end

local function isStatPotentialScreen(items)
	if isFiltersModalOpen(items) or isCollectionOpen(items) then
		return false
	end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "stat potential", "tiềm năng chỉ số" }) then
			return true
		end
	end
	return (findButtonByKeywords(items, DU_KEYWORDS) ~= nil) or (findRerollButton(items) ~= nil)
end

local function isStatTransferScreen(items)
	local hasSacrifice, hasKeep = false, false
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "stat transfer" }) then
			return true
		end
		if textMatchesExact(it.texts, { "sacrifice" }) then hasSacrifice = true end
		if textMatchesExact(it.texts, { "keep" }) then hasKeep = true end
	end
	return hasSacrifice and hasKeep
end

local function hasKeepNoUnit(items)
	forsolutePosition.X + btn.AbsoluteSize.X * 0.5 + inset.X
		local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5 + inset.Y
		pcall(function()
			VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
		end)
		task.wait(0.03)
		VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
		task.wait(0.05)
		VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
	end)
	return ok
end

local function clickButtonSignal(btn)
	if not btn or not btn.Parent then return false end
	local fired = false
	local seenFn = {}

	if type(getconnections) == "function" then
		local events = { "Activated", "MouseButton1Click" }
		for _, evName in ipairs(events) do
			local okConns, conns = pcall(function()
				return getconnections(btn[evName])
			end)
			if okConns and type(conns) == "table" then
				for _, conn in ipairs(conns) do
					if conn.Enabled ~= false then
						local fn = conn.Function
						if (not fn) or (not seenFn[fn]) then
							if fn then seenFn[fn] = true end
							fireConnAsync(conn)
							fired = true
						end
					end
				end
			end
		end
	end

	if (not fired) and type(firesignal) == "function" then
		task.spawn(function()
			pcall(function() firesignal(btn.Activated) end)
		end)
		fired = true
	end

	return fired
end

local function clickButton(btn, forceMode)
	if not btn or not btn.Parent then return false end
	local mode = forceMode or cfg.clickMode
	if mode == "TOUCH" then
		return clickButtonTouch(btn)
	end
	local ok = clickButtonSignal(btn)
	if not ok then
		return clickButtonTouch(btn)
	end
	return true
end

local function clickButtonConvertAsync(btn)
	if not btn or not btn.Parent then return false end
	task.spawn(function()
		local touched = clickButtonTouch(btn)
		if not touched then
			clickButtonSignal(btn)
		end
	end)
	return true
end

local function waitUntil(conditionFn, timeoutSec, stepSec)
	local deadline = os.clock() + (timeoutSec or 1.5)
	local interval = stepSec or 0.15
	while os.clock() < deadline do
		local res = conditionFn()
		if res then return res end
		task.wait(interval)
	end
	return conditionFn()
end

-- ==================== TỰ TELE TỚI VÙNG TRÒN STAT CUBE ====================
local function getStatPadCFrame()
	local bestPart = nil
	local bestDist = math.huge
	for _, inst in ipairs(workspace:GetDescendants()) do
		if inst:IsA("BasePart") and (inst.Name == "Ring" or inst.Name == "PadEmitter" or inst.Name == "area") then
			local d = (inst.Position - STAT_PAD_POS).Magnitude
			if d <= 8 and d < bestDist then
				bestDist = d
				bestPart = inst
			end
		end
	end
	if bestPart then
		return CFrame.new(bestPart.Position.X, bestPart.Position.Y + 2.8, bestPart.Position.Z)
	end
	return STAT_PAD_TARGET
end

local function teleportToStatPad()
	local char = player.Character or player.CharacterAdded:Wait()
	local root = char:FindFirstChild("HumanoidRootPart") or char:WaitForChild("HumanoidRootPart", 3)
	if not root then
		addLog("Tele bỏ qua: không tìm thấy HumanoidRootPart")
		return false, "Không tìm thấy HumanoidRootPart"
	end

	local targetCf = getStatPadCFrame()
	if (root.Position - targetCf.Position).Magnitude <= 4.0 then
		return true, nil
	end

	setStatus("Đang tele tới bệ Stat Cube...")
	addLog("Đang tele tới bệ Stat Cube...")

	for _ = 1, 2 do
		pcall(function()
			root.CFrame = targetCf
			if char.PivotTo then
				char:PivotTo(targetCf)
			end
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end)
		task.wait(0.25)
		if root.Parent and (root.Position - targetCf.Position).Magnitude <= 7.0 then
			addLog("Đã tới bệ Stat Cube, chờ UI bật...")
			task.wait(0.45)
			return true, nil
		end
	end

	task.wait(0.45)
	return true, nil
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

local function hasStatBonusText(items)
	for _, it in ipairs(items) do
		for _, txt in ipairs(it.texts) do
			if string.find(txt, "%+%s*%d+%.?%d*%s*%%") then
				return true
			end
		end
	end
	return false
end

local function isStatTokenConvertPopup(items)
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "convert to a stat token", "stat token" }) then
			return true
		end
	end
	return false
end

local function hasConfirmPopup(items)
	if isStatTokenConvertPopup(items) then
		return false
	end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "bạn có chắc", "ban co chac", "are you sure" }) then
			return true
		end
	end
	return false
end

local function hasExactTokenSSS(txt)
	local upper = string.upper(txt)
	for token in string.gmatch(upper, "[A-Z0-9!%+%-]+") do
		local clean = string.gsub(token, "[!%+%-]+$", "")
		if clean == "SSS" then
			return true
		end
	end
	return false
end

local function detectSSSByStatLine(items)
	local anchors = {}
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "sát thương", "sat thuong", "damage", "dmg" }) then
			table.insert(anchors, { key = "DMG", name = "Damage", y = it.y })
		elseif textMatchesAny(it.texts, { "phạm vi", "pham vi", "range", "rng" }) then
			table.insert(anchors, { key = "RNG", name = "Range", y = it.y })
		elseif textMatchesAny(it.texts, { "speed" }) then
			table.insert(anchors, { key = "SPA", name = "SPA", y = it.y })
		else
			for _, t in ipairs(it.texts) do
				for w in string.gmatch(string.lower(t), "[a-z0-9]+") do
					if w == "spa" then
						table.insert(anchors, { key = "SPA", name = "SPA", y = it.y })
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
		if string.find(p, "%%") or hasExactTokenSSS(p) or string.match(p, "^[A-DS][%+%-!]?$") then
			table.insert(parts, p)
		end
	end
	table.sort(parts)
	return tostring(pct or "NA") .. "#" .. (hasTarget and "1" or "0") .. "#" .. table.concat(parts, "|")
end

-- ==================== NHẬN DIỆN MÀN HÌNH & LỌC WORTHINESS ====================
local function isFiltersModalOpen(items)
	local hasApply = findButtonStrict(items, { "apply", "áp dụng" }, nil, nil, 15) ~= nil
	if not hasApply then return false end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "worthiness", "stat grades", "at least", "clear", "stat %" }) then
			return true
		end
	end
	return false
end

local function isCollectionOpen(items)
	if isFiltersModalOpen(items) then return false end
	local hasCollectionHeader = false
	for _, it in ipairs(items) do
		if textMatchesExact(it.texts, { "collection", "bộ sưu tập", "items" }) then
			hasCollectionHeader = true
			break
		end
	end
	if not hasCollectionHeader then return false end

	local hasCollectionControl =
		(findButtonStrict(items, { "chọn", "select" }, nil, nil, 10) ~= nil)
		or (findButtonStrict(items, { "hủy", "cancel" }, nil, nil, 10) ~= nil)
		or (findButtonStrict(items, { "filters" }, { "filters" }, nil, 16) ~= nil)
	return hasCollectionControl
end

local function isStatPotentialScreen(items)
	if isFiltersModalOpen(items) or isCollectionOpen(items) then
		return false
	end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "stat potential", "tiềm năng chỉ số" }) then
			return true
		end
	end
	return (findButtonByKeywords(items, DU_KEYWORDS) ~= nil) or (findRerollButton(items) ~= nil)
end

local function isStatTransferScreen(items)
	local hasSacrifice, hasKeep = false, false
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "stat transfer" }) then
			return true
		end
		if textMatchesExact(it.texts, { "sacrifice" }) then hasSacrifice = true end
		if textMatchesExact(it.texts, { "keep" }) then hasKeep = true end
	end
	return hasSacrifice and hasKeep
end

local function hasKeepNoUnit(items)
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "click the box to pick it", "no unit yet" }) then
			return true
		end
	end
	return false
end

local function findKeepPlusButton(items)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local midX = vp.X * 0.50

	local keepAnchor = nil
	for _, it in ipairs(items) do
		if it.x >= midX and textMatchesExact(it.texts, { "keep" }) then
			keepAnchor = it
			break
		end
	end

	-- Tìm nút '+' hoặc TextLabel '+' nằm phía bên phải (khung Keep)
	for _, it in ipairs(items) do
		if it.x >= midX and textMatchesExact(it.texts, { "+" }) then
			local btn = findEnclosingButton(it.obj, it.x, it.y)
			if btn then return btn end
		end
	end

	if keepAnchor then
		local bestBtn, bestDist = nil, 260
		for _, inst in ipairs(playerGui:GetDescendants()) do
			if inst:IsA("GuiButton") and isGuiVisible(inst) then
				local pos = inst.AbsolutePosition
				local sz = inst.AbsoluteSize
				local cx = pos.X + sz.X * 0.5
				local cy = pos.Y + sz.Y * 0.5
				if cx >= midX and sz.X >= 45 and sz.Y >= 45 and sz.X <= 260 and sz.Y <= 220 then
					local d = math.abs(cy - (keepAnchor.y + 55))
					if d < bestDist then
						bestDist = d
						bestBtn = inst
					end
				end
			end
		end
		if bestBtn then return bestBtn end
	end

	return nil
end

local function hasConfirmFusionPopup(items)
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "confirm stat fusion", "transfer these stats" }) then
			return true
		end
	end
	return false
end

local function hasNoUnitSelected(items)
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, {
			"no unit selected",
			"pick a unit",
			"click to choose a unit",
			"click to select a unit",
			"chưa chọn đơn vị",
			"chọn một đơn vị",
			"nhấp để chọn một đơn vị",
		}) then
			return true
		end
	end
	return false
end

local function hasLoadedUnitOnStatPotential(items)
	if not isStatPotentialScreen(items) then return false end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "click to change", "nhấp để thay đổi", "thay đổi đơn vị" }) then
			return true
		end
	end
	if hasStatBonusText(items) and (not hasNoUnitSelected(items)) then
		return true
	end
	if getWorthinessPercent(items) ~= nil and (not hasNoUnitSelected(items)) then
		return true
	end
	return false
end

local function waitUnitSettleAfterPick()
	task.wait(math.max(0.25, math.min(cfg.switchDelay * 0.5, 0.45)))
	waitUntil(function()
		local cur = scanVisibleLabels()
		return hasLoadedUnitOnStatPotential(cur) and (getWorthinessPercent(cur) ~= nil)
	end, 1.2, 0.12)
end

local function scrollFiltersToBottom()
	for _, sf in ipairs(playerGui:GetDescendants()) do
		if sf:IsA("ScrollingFrame") and isGuiVisible(sf) then
			local hasWorthiness = false
			for _, d in ipairs(sf:GetDescendants()) do
				if d:IsA("TextLabel") or d:IsA("TextButton") then
					local low = cleanLower(d.Text)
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
			local ph = cleanLower(inst.PlaceholderText or "")
			local isSearch = string.find(ph, "search", 1, true) or string.find(ph, "tìm kiếm", 1, true)
			if not isSearch then
				if string.find(ph, "150", 1, true)
					or string.find(ph, "0-400", 1, true)
					or string.find(ph, "e.g.", 1, true)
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

local function findUnitSlots()
	local slots = {}
	local ownerScroll = nil
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local hotbarLimitY = vp.Y * 0.80

	for _, sf in ipairs(playerGui:GetDescendants()) do
		if sf:IsA("ScrollingFrame") and isGuiVisible(sf) and sf.AbsoluteSize.X >= 140 and sf.AbsoluteSize.Y >= 90 then
			local isFilterList = false
			for _, d in ipairs(sf:GetDescendants()) do
				if d:IsA("TextLabel") then
					local low = cleanLower(d.Text)
					if string.find(low, "stat grades", 1, true) or string.find(low, "at least or exactly", 1, true) then
						isFilterList = true
						break
					end
				end
			end

			if not isFilterList then
				local sfPos = sf.AbsolutePosition
				local sfSz = sf.AbsoluteSize
				local localCards = {}
				local seenBtn = {}

				local function tryAddCardButton(btn, containerObj)
					if (not btn) or seenBtn[btn] or (not isGuiVisible(btn)) then return end
					local sz = btn.AbsoluteSize
					local pos = btn.AbsolutePosition
					if sz.X < 40 or sz.Y < 40 or sz.X > 230 or sz.Y > 230 then return end
					if pos.Y >= hotbarLimitY then return end

					local cx = pos.X + sz.X * 0.5
					local cy = pos.Y + sz.Y * 0.5
					if cx < sfPos.X or cx > sfPos.X + sfSz.X or cy < sfPos.Y or cy > sfPos.Y + sfSz.Y then
						return
					end

					local btnTexts = getObjTexts(btn)
					if textMatchesExact(btnTexts, { "chọn", "select", "equip", "hủy", "cancel", "apply", "clear" }) then
						return
					end

					local hasCardHint = (btn.Name == "CollectionUnitFrame")
					if not hasCardHint then
						for _, child in ipairs(containerObj:GetDescendants()) do
							if child:IsA("TextLabel") then
								local low = cleanLower(child.Text)
								if string.find(low, "lvl", 1, true) or string.find(low, "lv", 1, true) then
									hasCardHint = true
									break
								end
							elseif child:IsA("ViewportFrame") or child:IsA("ImageLabel") then
								hasCardHint = true
							end
						end
					end

					if hasCardHint then
						seenBtn[btn] = true
						table.insert(localCards, btn)
					end
				end

				for _, child in ipairs(sf:GetChildren()) do
					if child:IsA("GuiButton") then
						tryAddCardButton(child, child)
					elseif child:IsA("GuiObject") and isGuiVisible(child) then
						local bestInnerBtn, bestArea = nil, 0
						for _, desc in ipairs(child:GetDescendants()) do
							if desc:IsA("GuiButton") and isGuiVisible(desc) then
								local area = desc.AbsoluteSize.X * desc.AbsoluteSize.Y
								if area > bestArea then
									bestArea = area
									bestInnerBtn = desc
								end
							end
						end
						if bestInnerBtn then
							tryAddCardButton(bestInnerBtn, child)
						end
					end
				end

				if #localCards == 0 then
					for _, desc in ipairs(sf:GetDescendants()) do
						if desc:IsA("GuiButton") then
							tryAddCardButton(desc, desc.Parent or desc)
						end
					end
				end

				if #localCards > #slots then
					slots = localCards
					ownerScroll = sf
				end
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

	return slots, ownerScroll
end

-- ==================== LỌC PHA: TRADEABLE + ĐẢO 3 Ô SSS ====================
local function getFiltersRoot()
	for _, g in ipairs(playerGui:GetDescendants()) do
		if (g:IsA("TextLabel") or g:IsA("TextButton")) and isGuiVisible(g) then
			if cleanLower(g.Text) == "filters" or cleanLower(g.Text) == "filter settings" then
				local p = g.Parent
				for _ = 1, 6 do
					if not p then break end
					if p:IsA("GuiObject") and p.AbsoluteSize.X >= 350 and p.AbsoluteSize.Y >= 220 then
						return p
					end
					p = p.Parent
				end
			end
		end
	end
	return nil
end

local function findSssGradeButtonsInRoot(root)
	local rowY = {}
	local labels = {}

	for _, d in ipairs(root:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and isGuiVisible(d) then
			local t = cleanLower(d.Text)
			local cy = d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5
			if t == "damage" then rowY.Damage = cy end
			if t == "speed" or t == "spa" then rowY.Speed = cy end
			if t == "range" then rowY.Range = cy end
			if t == "sss" then
				table.insert(labels, { obj = d, y = cy })
			end
		end
	end

	local found = {}
	for _, item in ipairs(labels) do
		local bestRow, bestDist = nil, 45
		for rowName, y in pairs(rowY) do
			local dist = math.abs(item.y - y)
			if dist < bestDist then
				bestDist = dist
				bestRow = rowName
			end
		end
		if bestRow then
			local btn = item.obj:IsA("GuiButton") and item.obj or item.obj:FindFirstAncestorOfClass("GuiButton")
			found[bestRow] = btn or item.obj
		end
	end
	return found
end

local function findButtonExactInRoot(root, targetText)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("GuiButton") and isGuiVisible(d) then
			if cleanLower(d.Text) == targetText then
				return d
			end
			for _, child in ipairs(d:GetDescendants()) do
				if child:IsA("TextLabel") and cleanLower(child.Text) == targetText then
					return d
				end
			end
		end
	end
	return nil
end

local function applyFilterPhase(phaseNum)
	local root = getFiltersRoot()
	if not root then
		addLog("Pha " .. phaseNum .. ": Không thấy bảng Filters đang mở.")
		setStatus("Mở bảng Filters trước khi bấm Pha " .. phaseNum)
		return false
	end

	local desired = { Damage = false, Speed = false, Range = false }
	if phaseNum == 2 then
		desired.Range = true
	elseif phaseNum == 3 then
		desired.Speed = true
	end

	if cfg.requireTradeable then
		local tradeBtn = findButtonExactInRoot(root, "tradeable")
		if tradeBtn then
			if not isGradeSelected(tradeBtn) then
				clickButtonTouch(tradeBtn)
				task.wait(0.15)
				addLog("Đã bật nút Tradeable trong Filters.")
			end
		else
			addLog("Filters chưa có nút Tradeable -> ưu tiên loại trừ Locked/Equipped.")
		end
	end

	local sssBtns = findSssGradeButtonsInRoot(root)
	for _, rowName in ipairs({ "Damage", "Speed", "Range" }) do
		local wantOn = desired[rowName]
		local btn = sssBtns[rowName]
		if btn then
			local curOn = isGradeSelected(btn)
			if curOn ~= wantOn then
				clickButtonTouch(btn)
				task.wait(0.18)
				addLog(string.format("Pha %d | %s SSS -> %s", phaseNum, rowName, wantOn and "BẬT" or "TẮT"))
			end
		else
			addLog("Không thấy ô SSS dòng " .. rowName)
		end
	end

	currentFilterPhase = phaseNum

	local applyBtn = findButtonExactInRoot(root, "apply")
	if applyBtn then
		task.wait(0.15)
		clickButtonTouch(applyBtn)
		addLog("Đã bấm Apply cho Pha " .. phaseNum)
		setStatus("Đã lọc Pha " .. phaseNum .. " (Tradeable + SSS)")
		return true
	end

	addLog("Không thấy nút Apply trong Filters.")
	return false
end

-- ==================== LOGIC AUTO STAT TRANSFER ====================
local function findGradeSSSButtonsInFilter(items)
	local rowAnchors = {}
	for _, it in ipairs(items) do
		if textMatchesExact(it.texts, { "damage" }) then
			table.insert(rowAnchors, { key = "DMG", y = it.y })
		elseif textMatchesExact(it.texts, { "spa", "speed" }) then
			table.insert(rowAnchors, { key = "SPA", y = it.y })
		elseif textMatchesExact(it.texts, { "range" }) then
			table.insert(rowAnchors, { key = "RNG", y = it.y })
		end
	end

	local targets = {}
	for _, it in ipairs(items) do
		local isSSS = false
		for _, t in ipairs(it.texts) do
			if string.upper(t) == "SSS" then
				isSSS = true
				break
			end
		end
		if isSSS then
			local bestKey, minDy = nil, 99999
			for _, a in ipairs(rowAnchors) do
				local dy = math.abs(it.y - a.y)
				if dy < minDy then
					minDy = dy
					bestKey = a.key
				end
			end
			if bestKey and minDy <= 42 then
				local enabled =
					(bestKey == "DMG" and cfg.transferDmg) or
					(bestKey == "SPA" and cfg.transferSpa) or
					(bestKey == "RNG" and cfg.transferRng)
				if enabled then
					local btn = findEnclosingButton(it.obj, it.x, it.y)
					if btn then
						table.insert(targets, { key = bestKey, btn = btn, y = it.y })
					end
				end
			end
		end
	end
	return targets
end

local function findSacrificeStatButtons(items)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local midX = vp.X * 0.50

	local rows = {}
	local function ensureRow(key, y)
		if not rows[key] then
			rows[key] = { key = key, y = y, hasSSS = false, btn = nil }
		end
	end

	for _, it in ipairs(items) do
		if it.x < midX then
			if textMatchesAny(it.texts, { "damage" }) then
				ensureRow("DMG", it.y)
			elseif textMatchesAny(it.texts, { "spa" }) then
				ensureRow("SPA", it.y)
			elseif textMatchesAny(it.texts, { "range" }) then
				ensureRow("RNG", it.y)
			end
		end
	end

	for _, it in ipairs(items) do
		if it.x < midX then
			for _, t in ipairs(it.texts) do
				if hasExactTokenSSS(t) then
					local bestKey, minDy = nil, 99999
					for k, r in pairs(rows) do
						local dy = math.abs(it.y - r.y)
						if dy < minDy then
							minDy = dy
							bestKey = k
						end
					end
					if bestKey and minDy <= 48 then
						rows[bestKey].hasSSS = true
						rows[bestKey].btn = findEnclosingButton(it.obj, it.x, it.y)
					end
				end
			end
		end
	end

	local out = {}
	if cfg.transferDmg and rows.DMG and rows.DMG.hasSSS and rows.DMG.btn then
		table.insert(out, rows.DMG)
	end
	if cfg.transferSpa and rows.SPA and rows.SPA.hasSSS and rows.SPA.btn then
		table.insert(out, rows.SPA)
	end
	if cfg.transferRng and rows.RNG and rows.RNG.hasSSS and rows.RNG.btn then
		table.insert(out, rows.RNG)
	end
	return out
end

local function stepTransferOnce()
	local items = scanVisibleLabels()

	if hasConfirmFusionPopup(items) then
		local btnFuse = findButtonStrict(items, { "fuse" }, { "fuse" }, nil, 15)
		if btnFuse then
			addLog("Confirm Stat Fusion -> bấm Fuse (TOUCH)")
			clickButtonConvertAsync(btnFuse)
			task.wait(0.65)
			return true, "fused"
		end
	end

	if isStatTransferScreen(items) then
		if hasKeepNoUnit(items) then
			local plusBtn = findKeepPlusButton(items)
			if plusBtn then
				addLog("Keep chưa có unit -> bấm dấu '+' mở kho unit")
				clickButtonTouch(plusBtn)
				task.wait(0.55)
				return true, "opened_keep_pool"
			end
			return false, "Không tìm thấy nút '+' của Keep"
		end

		local sssRows = findSacrificeStatButtons(items)
		if #sssRows == 0 then
			return false, "Không thấy dòng SSS bên Sacrifice (kiểm tra lại mục tiêu DMG/SPA/RNG)"
		end

		for _, r in ipairs(sssRows) do
			addLog("Chọn dòng SSS để chuyển: " .. r.key)
			clickButtonTouch(r.btn)
			task.wait(0.22)
		end

		local afterItems = scanVisibleLabels()
		local btnTransfer = findButtonStrict(afterItems, { "transfer" }, { "transfer" }, { "stat transfer" }, 18)
		if not btnTransfer then
			return false, "Không thấy nút Transfer"
		end

		addLog("Bấm Transfer (TOUCH)")
		clickButtonConvertAsync(btnTransfer)

		local gotPopup = waitUntil(function()
			return hasConfirmFusionPopup(scanVisibleLabels())
		end, 1.8, 0.15)

		if gotPopup then
			local popItems = scanVisibleLabels()
			local btnFuse = findButtonStrict(popItems, { "fuse" }, { "fuse" }, nil, 15)
			if btnFuse then
				addLog("Bấm Fuse (TOUCH)")
				clickButtonConvertAsync(btnFuse)
				task.wait(0.65)
			end
		end
		return true, "transferred"
	end

	if isFiltersModalOpen(items) then
		local gradeBtns = findGradeSSSButtonsInFilter(items)
		if #gradeBtns == 0 then
			return false, "Không tìm thấy ô SSS tương ứng trong Filter Settings"
		end
		for _, g in ipairs(gradeBtns) do
			addLog("Lọc Token SSS: " .. g.key)
			clickButtonTouch(g.btn)
			task.wait(0.18)
		end
		local btnApply = findButtonStrict(scanVisibleLabels(), { "apply" }, nil, nil, 15)
		if not btnApply then
			return false, "Không thấy nút Apply trong Filter Settings"
		end
		addLog("Bấm Apply bộ lọc Token SSS")
		clickButtonTouch(btnApply)
		task.wait(0.45)
		return true, "filtered"
	end

	if isCollectionOpen(items) then
		local btnSelect = findButtonStrict(items, { "select" }, nil, nil, 12)
		local hasFilterActive = false
		for _, it in ipairs(items) do
			if textMatchesAny(it.texts, { "filters (" }) then
				hasFilterActive = true
				break
			end
		end

		if hasFilterActive then
			local slots = findUnitSlots()
			if #slots > 0 then
				addLog("Chọn Slot đầu tiên")
				clickButtonTouch(slots[1])
				task.wait(0.35)
			end
			if btnSelect then
				addLog("Bấm Select")
				clickButtonTouch(btnSelect)
				task.wait(0.55)
				return true, "selected"
			end
		end

		local btnFilter = findButtonStrict(items, { "filters" }, { "filters" }, nil, 16)
		if btnFilter then
			addLog("Mở Filters")
			clickButtonTouch(btnFilter)
			task.wait(0.45)
			return true, "opened_filter"
		end
	end

	return false, "Hãy mở Stat Transfer hoặc Items > Tokens trước khi chạy"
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
	b.TextSize = 12
	b.AutoButtonColor = true
	b.BorderSizePixel = 0
	if size then b.Size = size end
	if pos then b.Position = pos end
	addCorner(b, 6)
	b.Parent = parent
	return b
end

-- Nút BOT thu gọn
local fabBtn = makeBtn(screenGui, "BOT", Color3.fromRGB(109, 40, 217), UDim2.new(0, 48, 0, 48), UDim2.new(0, 12, 0, 80))
addCorner(fabBtn, 24)
fabBtn.Visible = false

-- Khung chính
local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 316, 0, 336)
mainFrame.Position = UDim2.new(0, 12, 0, 16)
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
topBar.Size = UDim2.new(1, -14, 0, 30)
topBar.Position = UDim2.new(0, 7, 0, 5)
topBar.BackgroundTransparency = 1
topBar.Parent = mainFrame

local titleLbl = Instance.new("TextLabel")
titleLbl.Text = "AUTO REROLL & TRANSFER"
titleLbl.Size = UDim2.new(1, -70, 1, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.TextColor3 = Color3.fromRGB(253, 224, 71)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 13
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local btnMin = makeBtn(topBar, "_", Color3.fromRGB(51, 65, 85), UDim2.new(0, 30, 0, 26), UDim2.new(1, -64, 0, 2))
local btnClose = makeBtn(topBar, "X", Color3.fromRGB(185, 28, 28), UDim2.new(0, 30, 0, 26), UDim2.new(1, -30, 0, 2))

-- Thanh trạng thái
statusLbl = Instance.new("TextLabel")
statusLbl.Text = "Trạng thái: Chờ | %: -- | Roll: 0 | Chuyển: 0"
statusLbl.Size = UDim2.new(1, -14, 0, 32)
statusLbl.Position = UDim2.new(0, 7, 0, 38)
statusLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
statusLbl.TextColor3 = Color3.fromRGB(241, 245, 249)
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.Parent = mainFrame
addCorner(statusLbl, 6)

-- Thanh tab
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -14, 0, 28)
tabBar.Position = UDim2.new(0, 7, 0, 75)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabRun = makeBtn(tabBar, "CHẠY", Color3.fromRGB(2, 132, 199), UDim2.new(0.24, 0, 1, 0), UDim2.new(0, 0, 0, 0))
local tabTrf = makeBtn(tabBar, "CHUYỂN", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.253, 0, 0, 0))
local tabCfg = makeBtn(tabBar, "CÀI ĐẶT", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.506, 0, 0, 0))
local tabLog = makeBtn(tabBar, "LOG", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.76, 0, 0, 0))

-- Khung nội dung tab
local contentFrame = Instance.new("Frame")
contentFrame.Size = UDim2.new(1, -14, 1, -114)
contentFrame.Position = UDim2.new(0, 7, 0, 108)
contentFrame.BackgroundTransparency = 1
contentFrame.Parent = mainFrame

-- === TAB 1: CHẠY ===
local pageRun = Instance.new("Frame")
pageRun.Size = UDim2.new(1, 0, 1, 0)
pageRun.BackgroundTransparency = 1
pageRun.Parent = contentFrame

local btnToggleRun = makeBtn(pageRun, "BẮT ĐẦU QUAY", Color3.fromRGB(21, 128, 61), UDim2.new(1, 0, 0, 34), UDim2.new(0, 0, 0, 0))
btnToggleRun.TextSize = 13

local btnTestRead = makeBtn(pageRun, "ĐỌC THỬ", Color3.fromRGB(109, 40, 217), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 38))
local btnTestSwitch = makeBtn(pageRun, "THỬ SLOT #1", Color3.fromRGB(67, 56, 202), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 38))
local btnTestFilter = makeBtn(pageRun, "THỬ LỌC", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 38))

local btnClickMode = makeBtn(pageRun, "Kiểu bấm: SIGNAL", Color3.fromRGB(14, 116, 144), UDim2.new(0.48, 0, 0, 26), UDim2.new(0, 0, 0, 68))
local btnAutoSwitch = makeBtn(pageRun, "Đổi Slot #1: BẬT", Color3.fromRGB(124, 58, 237), UDim2.new(0.48, 0, 0, 26), UDim2.new(0.52, 0, 0, 68))

local btnAutoTele = makeBtn(pageRun, "Tự tele bệ Stat: TẮT", Color3.fromRGB(71, 85, 105), UDim2.new(1, 0, 0, 25), UDim2.new(0, 0, 0, 98))
local btnAutoFilter = makeBtn(pageRun, "Lọc đầu tiên (>=100%): BẬT", Color3.fromRGB(15, 118, 110), UDim2.new(1, 0, 0, 25), UDim2.new(0, 0, 0, 126))

local lblLines = Instance.new("TextLabel")
lblLines.Text = "Phân biệt dòng săn SSS:"
lblLines.Size = UDim2.new(1, 0, 0, 16)
lblLines.Position = UDim2.new(0, 0, 0, 154)
lblLines.BackgroundTransparency = 1
lblLines.TextColor3 = Color3.fromRGB(147, 197, 253)
lblLines.Font = Enum.Font.GothamBold
lblLines.TextSize = 11
lblLines.TextXAlignment = Enum.TextXAlignment.Left
lblLines.Parent = pageRun

local btnDmg = makeBtn(pageRun, "DMG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 172))
local btnSpa = makeBtn(pageRun, "SPA: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 172))
local btnRng = makeBtn(pageRun, "RNG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 172))

-- === TAB 2: CHUYỂN STAT (CÓ LỌC PHA) ===
local pageTrf = Instance.new("Frame")
pageTrf.Size = UDim2.new(1, 0, 1, 0)
pageTrf.BackgroundTransparency = 1
pageTrf.Visible = false
pageTrf.Parent = contentFrame

local btnToggleTransfer = makeBtn(pageTrf, "BẮT ĐẦU CHUYỂN STAT", Color3.fromRGB(217, 119, 6), UDim2.new(1, 0, 0, 32), UDim2.new(0, 0, 0, 0))
btnToggleTransfer.TextSize = 12

local btnStepTransfer = makeBtn(pageTrf, "CHẠY 1 BƯỚC", Color3.fromRGB(37, 99, 235), UDim2.new(0.48, 0, 0, 26), UDim2.new(0, 0, 0, 36))
local btnTradeToggle = makeBtn(pageTrf, "Tradeable: BẬT", Color3.fromRGB(15, 118, 110), UDim2.new(0.48, 0, 0, 26), UDim2.new(0.52, 0, 0, 36))

local lblPhases = Instance.new("TextLabel")
lblPhases.Text = "Lọc Pha Filters (đảo 3 ô SSS):"
lblPhases.Size = UDim2.new(1, 0, 0, 18)
lblPhases.Position = UDim2.new(0, 0, 0, 66)
lblPhases.BackgroundTransparency = 1
lblPhases.TextColor3 = Color3.fromRGB(147, 197, 253)
lblPhases.Font = Enum.Font.GothamBold
lblPhases.TextSize = 11
lblPhases.TextXAlignment = Enum.TextXAlignment.Left
lblPhases.Parent = pageTrf

local btnPhase1 = makeBtn(pageTrf, "PHA 1: TẮT 3", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 86))
local btnPhase2 = makeBtn(pageTrf, "PHA 2: RNG", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 86))
local btnPhase3 = makeBtn(pageTrf, "PHA 3: SPD", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 86))
btnPhase1.TextSize = 10
btnPhase2.TextSize = 10
btnPhase3.TextSize = 10

local lblTrfRows = Instance.new("TextLabel")
lblTrfRows.Text = "Dòng SSS cần chuyển (Sacrifice -> Keep):"
lblTrfRows.Size = UDim2.new(1, 0, 0, 18)
lblTrfRows.Position = UDim2.new(0, 0, 0, 118)
lblTrfRows.BackgroundTransparency = 1
lblTrfRows.TextColor3 = Color3.fromRGB(253, 224, 71)
lblTrfRows.Font = Enum.Font.GothamBold
lblTrfRows.TextSize = 11
lblTrfRows.TextXAlignment = Enum.TextXAlignment.Left
lblTrfRows.Parent = pageTrf

local btnTrfDmg = makeBtn(pageTrf, "DMG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 138))
local btnTrfSpa = makeBtn(pageTrf, "SPA: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 138))
local btnTrfRng = makeBtn(pageTrf, "RNG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 138))

local btnTelePadManual = makeBtn(pageTrf, "TELE BỆ STAT", Color3.fromRGB(51, 65, 85), UDim2.new(1, 0, 0, 24), UDim2.new(0, 0, 0, 170))
btnTelePadManual.TextSize = 11

-- === TAB 3: CÀI ĐẶT ===
local pageCfg = Instance.new("ScrollingFrame")
pageCfg.Size = UDim2.new(1, 0, 1, 0)
pageCfg.CanvasSize = UDim2.new(0, 0, 0, 225)
pageCfg.ScrollBarThickness = 3
pageCfg.BackgroundTransparency = 1
pageCfg.Visible = false
pageCfg.Parent = contentFrame

local function refreshAutoFilterBtn()
	btnAutoFilter.Text = "Lọc đầu tiên (>=" .. tostring(cfg.minPercent) .. "%): " .. (cfg.autoFilter and "BẬT" or "TẮT")
	btnAutoFilter.BackgroundColor3 = cfg.autoFilter and Color3.fromRGB(15, 118, 110) or Color3.fromRGB(71, 85, 105)
end

local function addStepperRow(yPos, labelText, getVal, onDelta)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 32)
	row.Position = UDim2.new(0, 0, 0, yPos)
	row.BackgroundTransparency = 1
	row.Parent = pageCfg

	local lbl = Instance.new("TextLabel")
	lbl.Text = labelText
	lbl.Size = UDim2.new(0.44, 0, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = Color3.fromRGB(226, 232, 240)
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = 11
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = row

	local minus = makeBtn(row, "-", Color3.fromRGB(51, 65, 85), UDim2.new(0, 28, 0, 26), UDim2.new(0.46, 0, 0, 3))
	local valLbl = Instance.new("TextLabel")
	valLbl.Text = tostring(getVal())
	valLbl.Size = UDim2.new(0, 52, 0, 26)
	valLbl.Position = UDim2.new(0.46, 31, 0, 3)
	valLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
	valLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
	valLbl.Font = Enum.Font.GothamBold
	valLbl.TextSize = 11
	valLbl.Parent = row
	addCorner(valLbl, 6)

	local plus = makeBtn(row, "+", Color3.fromRGB(51, 65, 85), UDim2.new(0, 28, 0, 26), UDim2.new(0.46, 86, 0, 3))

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
addStepperRow(36, "Delay quay (s):", function() return string.format("%.2f", cfg.rollDelay) end, function(d)
	cfg.rollDelay = math.max(0.25, math.floor((cfg.rollDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(72, "Chờ Xác nhận (s):", function() return string.format("%.2f", cfg.confirmDelay) end, function(d)
	cfg.confirmDelay = math.max(0.25, math.floor((cfg.confirmDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(108, "Chờ đổi unit (s):", function() return string.format("%.2f", cfg.switchDelay) end, function(d)
	cfg.switchDelay = math.max(0.3, math.floor((cfg.switchDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(144, "Chờ bước lọc (s):", function() return string.format("%.2f", cfg.filterDelay) end, function(d)
	cfg.filterDelay = math.max(0.25, math.floor((cfg.filterDelay + d * 0.1) * 100 + 0.5) / 100)
end)
addStepperRow(180, "Lượt chuyển max:", function() return cfg.transferMaxCycles end, function(d)
	cfg.transferMaxCycles = math.max(1, cfg.transferMaxCycles + d * 5)
end)

-- === TAB 4: LOG ===
local pageLog = Instance.new("Frame")
pageLog.Size = UDim2.new(1, 0, 1, 0)
pageLog.BackgroundTransparency = 1
pageLog.Visible = false
pageLog.Parent = contentFrame

local btnScanUI = makeBtn(pageLog, "QUÉT UI", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 28), UDim2.new(0, 0, 0, 0))
local btnCopyLog = makeBtn(pageLog, "COPY LOG", Color3.fromRGB(29, 78, 216), UDim2.new(0.32, 0, 0, 28), UDim2.new(0.34, 0, 0, 0))
local btnClearLog = makeBtn(pageLog, "XÓA LOG", Color3.fromRGB(153, 27, 27), UDim2.new(0.32, 0, 0, 28), UDim2.new(0.68, 0, 0, 0))

local logScroll = Instance.new("ScrollingFrame")
logScroll.Size = UDim2.new(1, 0, 1, -34)
logScroll.Position = UDim2.new(0, 0, 0, 34)
logScroll.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
logScroll.ScrollBarThickness = 5
logScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
logScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
logScroll.Parent = pageLog
addCorner(logScroll, 6)

logLbl = Instance.new("TextLabel")
logLbl.Text = "Sẵn sàng. Tab CHẠY để quay/lọc; Tab CHUYỂN để lọc Pha & chuyển Stat."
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
local function clampPosition(target, xOff, yOff)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local inset = GuiService:GetGuiInset()
	local usableW = vp.X - inset.X
	local usableH = vp.Y - inset.Y
	local maxX = math.max(8, usableW - target.AbsoluteSize.X - 8)
	local maxY = math.max(8, usableH - target.AbsoluteSize.Y - 12)
	return math.clamp(xOff, 8, maxX), math.clamp(yOff, 8, maxY)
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
			local nx, ny = clampPosition(target, startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y)
			target.Position = UDim2.new(0, nx, 0, ny)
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
	pageTrf.Visible = (name == "TRF")
	pageCfg.Visible = (name == "CFG")
	pageLog.Visible = (name == "LOG")
	tabRun.BackgroundColor3 = (name == "RUN") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
	tabTrf.BackgroundColor3 = (name == "TRF") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
	tabCfg.BackgroundColor3 = (name == "CFG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
	tabLog.BackgroundColor3 = (name == "LOG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
end

tabRun.MouseButton1Click:Connect(function() switchTab("RUN") end)
tabTrf.MouseButton1Click:Connect(function() switchTab("TRF") end)
tabCfg.MouseButton1Click:Connect(function() switchTab("CFG") end)
tabLog.MouseButton1Click:Connect(function() switchTab("LOG") end)

btnMin.MouseButton1Click:Connect(function()
	isCollapsed = true
	mainFrame.Visible = false
	fabBtn.Visible = true
end)

btnClose.MouseButton1Click:Connect(function()
	isRunning = false
	isTransferRunning = false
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

btnAutoTele.MouseButton1Click:Connect(function()
	cfg.autoTeleport = not cfg.autoTeleport
	btnAutoTele.Text = "Tự tele bệ Stat: " .. (cfg.autoTeleport and "BẬT" or "TẮT")
	btnAutoTele.BackgroundColor3 = cfg.autoTeleport and Color3.fromRGB(3, 105, 161) or Color3.fromRGB(71, 85, 105)
	addLog("Tự tele bệ Stat: " .. (cfg.autoTeleport and "BẬT" or "TẮT"))
end)

btnAutoFilter.MouseButton1Click:Connect(function()
	cfg.autoFilter = not cfg.autoFilter
	refreshAutoFilterBtn()
	addLog("Lọc đầu tiên: " .. (cfg.autoFilter and "BẬT" or "TẮT"))
end)

btnTradeToggle.MouseButton1Click:Connect(function()
	cfg.requireTradeable = not cfg.requireTradeable
	btnTradeToggle.Text = "Tradeable: " .. (cfg.requireTradeable and "BẬT" or "TẮT")
	btnTradeToggle.BackgroundColor3 = cfg.requireTradeable and Color3.fromRGB(15, 118, 110) or Color3.fromRGB(71, 85, 105)
	addLog("Lọc Tradeable: " .. (cfg.requireTradeable and "BẬT" or "TẮT"))
end)

local function refreshTargetBtns()
	btnDmg.Text = "DMG: " .. (cfg.targetDmg and "BẬT" or "TẮT")
	btnDmg.BackgroundColor3 = cfg.targetDmg and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	btnSpa.Text = "SPA: " .. (cfg.targetSpa and "BẬT" or "TẮT")
	btnSpa.BackgroundColor3 = cfg.targetSpa and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	btnRng.Text = "RNG: " .. (cfg.targetRng and "BẬT" or "TẮT")
	btnRng.BackgroundColor3 = cfg.targetRng and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)

	btnTrfDmg.Text = "DMG: " .. (cfg.transferDmg and "BẬT" or "TẮT")
	btnTrfDmg.BackgroundColor3 = cfg.transferDmg and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	btnTrfSpa.Text = "SPA: " .. (cfg.transferSpa and "BẬT" or "TẮT")
	btnTrfSpa.BackgroundColor3 = cfg.transferSpa and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	btnTrfRng.Text = "RNG: " .. (cfg.transferRng and "BẬT" or "TẮT")
	btnTrfRng.BackgroundColor3 = cfg.transferRng and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
end

btnDmg.MouseButton1Click:Connect(function() cfg.targetDmg = not cfg.targetDmg; refreshTargetBtns() end)
btnSpa.MouseButton1Click:Connect(function() cfg.targetSpa = not cfg.targetSpa; refreshTargetBtns() end)
btnRng.MouseButton1Click:Connect(function() cfg.targetRng = not cfg.targetRng; refreshTargetBtns() end)

btnTrfDmg.MouseButton1Click:Connect(function() cfg.transferDmg = not cfg.transferDmg; refreshTargetBtns() end)
btnTrfSpa.MouseButton1Click:Connect(function() cfg.transferSpa = not cfg.transferSpa; refreshTargetBtns() end)
btnTrfRng.MouseButton1Click:Connect(function() cfg.transferRng = not cfg.transferRng; refreshTargetBtns() end)

btnPhase1.MouseButton1Click:Connect(function() task.spawn(function() applyFilterPhase(1) end) end)
btnPhase2.MouseButton1Click:Connect(function() task.spawn(function() applyFilterPhase(2) end) end)
btnPhase3.MouseButton1Click:Connect(function() task.spawn(function() applyFilterPhase(3) end) end)

btnTelePadManual.MouseButton1Click:Connect(function()
	task.spawn(function()
		teleportToStatPad()
	end)
end)

btnStepTransfer.MouseButton1Click:Connect(function()
	task.spawn(function()
		local ok, info = stepTransferOnce()
		if ok then
			if info == "fused" then transferCount = transferCount + 1 end
			setStatus("Chuyển 1 bước: " .. tostring(info) .. " | Chuyển: " .. transferCount)
		else
			setStatus("Lỗi chuyển: " .. tostring(info))
			addLog("Lỗi chuyển: " .. tostring(info))
		end
	end)
end)

local function stopTransfer(reason)
	isTransferRunning = false
	btnToggleTransfer.Text = "BẮT ĐẦU CHUYỂN STAT"
	btnToggleTransfer.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
	if reason then
		setStatus(reason)
		addLog(reason)
	end
end

btnToggleTransfer.MouseButton1Click:Connect(function()
	if isTransferRunning then
		stopTransfer("Đã dừng chuyển stat | Chuyển: " .. transferCount)
		return
	end
	isRunning = false
	isTransferRunning = true
	transferCount = 0
	btnToggleTransfer.Text = "DỪNG CHUYỂN STAT"
	btnToggleTransfer.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
	addLog("Bắt đầu Auto Stat Transfer")

	task.spawn(function()
		local stalls = 0
		for cycle = 1, cfg.transferMaxCycles do
			if not isTransferRunning then break end
			local ok, info = stepTransferOnce()
			if not ok then
				stalls = stalls + 1
				setStatus("Chuyển: " .. transferCount .. " | " .. tostring(info))
				addLog("Chuyển dừng/lỗi (" .. stalls .. "/3): " .. tostring(info))
				if stalls >= 3 then
					stopTransfer("Dừng chuyển stat: " .. tostring(info))
					return
				end
				task.wait(0.8)
			else
				stalls = 0
				if info == "fused" then
					transferCount = transferCount + 1
				end
				setStatus("Đang chuyển (" .. cycle .. "/" .. cfg.transferMaxCycles .. ") | Chuyển: " .. transferCount)
				task.wait(cfg.transferStepDelay)
			end
		end
		stopTransfer("Hoàn tất lượt chuyển stat | Chuyển: " .. transferCount)
	end)
end)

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

-- ==================== MỞ BỘ SƯU TẬP, LỌC WORTHINESS & BẤM THẲNG SLOT #1 ====================
local function openCollectionFromStatScreen()
	task.wait(0.30)

	local tryModes = (cfg.clickMode == "SIGNAL") and { "SIGNAL", "TOUCH", "TOUCH" } or { "TOUCH", "SIGNAL", "TOUCH" }
	for attempt, mode in ipairs(tryModes) do
		local items = scanVisibleLabels()
		if isCollectionOpen(items) or isFiltersModalOpen(items) then
			return true, nil
		end

		local btnDU = findButtonByKeywords(items, DU_KEYWORDS)
		if not btnDU then
			return false, "Không thấy nút Click to change / Đổi unit"
		end

		addLog("Mở Bộ sưu tập (lần " .. attempt .. " - " .. mode .. ")")
		clickButton(btnDU, mode)

		local opened = waitUntil(function()
			local nowItems = scanVisibleLabels()
			return isCollectionOpen(nowItems) or isFiltersModalOpen(nowItems)
		end, math.max(1.4, cfg.switchDelay + 0.6), 0.15)

		if opened then
			return true, nil
		end
	end

	return false, "Bấm Đổi unit nhưng Bộ sưu tập không mở"
end

local function applyWorthinessFilter(targetVal)
	local valStr = tostring(targetVal or cfg.minPercent or 100)
	local items = scanVisibleLabels()

	if not isFiltersModalOpen(items) then
		local tryModes = (cfg.clickMode == "SIGNAL") and { "SIGNAL", "TOUCH" } or { "TOUCH", "SIGNAL" }
		local opened = false

		for _, mode in ipairs(tryModes) do
			local curItems = scanVisibleLabels()
			if isFiltersModalOpen(curItems) then
				opened = true
				break
			end

			local btnFilter = findButtonStrict(curItems, { "filters" }, { "filters" }, nil, 16)
			if (not btnFilter) and isCollectionOpen(curItems) then
				btnFilter = findButtonStrict(curItems, { "filter", "bộ lọc" }, { "bộ lọc" }, nil, 16)
			end
			if not btnFilter then
				return false, "Không thấy nút Filters trong Bộ sưu tập"
			end

			setStatus("Đang mở Filters (" .. mode .. ")...")
			addLog("Bấm nút Filters (" .. mode .. ")")
			clickButton(btnFilter, mode)

			opened = waitUntil(function()
				return isFiltersModalOpen(scanVisibleLabels())
			end, math.max(1.5, cfg.filterDelay + 0.8), 0.15)

			if opened then break end
		end

		if not opened then
			return false, "Bấm Filters nhưng bảng lọc không mở"
		end
	end

	task.wait(0.25)

	local tbWorth = waitUntil(function()
		scrollFiltersToBottom()
		local fItems = scanVisibleLabels()
		return findWorthinessTextBox(fItems)
	end, 2.0, 0.20)

	local filterItems = scanVisibleLabels()
	local btnAtLeast = findButtonStrict(filterItems, { "at least", "ít nhất", "tối thiểu" }, { "at least", "ít nhất" }, nil, 16)
	if btnAtLeast and (not isButtonGreenActive(btnAtLeast)) then
		addLog("Chọn chế độ At least")
		clickButton(btnAtLeast, cfg.clickMode)
		task.wait(0.2)
	end

	if not tbWorth then
		return false, "Không thấy ô nhập Worthiness trong Filters"
	end

	setStatus("Đang điền " .. valStr .. " vào ô Worthiness...")
	addLog("Điền " .. valStr .. " vào ô Worthiness")
	fillTextBoxValue(tbWorth, valStr)
	task.wait(0.25)

	local applyModes = (cfg.clickMode == "SIGNAL") and { "SIGNAL", "TOUCH" } or { "TOUCH", "SIGNAL" }
	local closed = false
	for _, mode in ipairs(applyModes) do
		local afterItems = scanVisibleLabels()
		if not isFiltersModalOpen(afterItems) then
			closed = true
			break
		end
		local btnApply = findButtonStrict(afterItems, { "apply", "áp dụng" }, nil, nil, 15)
		if not btnApply then
			return false, "Không thấy nút Apply sau khi điền Worthiness"
		end
		addLog("Bấm Apply bộ lọc >= " .. valStr .. "% (" .. mode .. ")")
		clickButton(btnApply, mode)

		closed = waitUntil(function()
			return not isFiltersModalOpen(scanVisibleLabels())
		end, math.max(1.5, cfg.filterDelay + 0.8), 0.15)

		if closed then break end
	end

	return true, nil
end

local function pickFirstSlotInCollection()
	if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
		return true, nil
	end

	setStatus("Đang chờ danh sách Slot #1 tải...")

	local slots, ownerScroll = nil, nil
	waitUntil(function()
		if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
			return true
		end
		local s, sf = findUnitSlots()
		if #s > 0 then
			slots = s
			ownerScroll = sf
			return true
		end
		return false
	end, 3.5, 0.20)

	if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
		return true, nil
	end

	if (not slots) or #slots == 0 then
		return false, "Không còn unit nào ở Slot #1"
	end

	if ownerScroll then
		pcall(function()
			ownerScroll.CanvasPosition = Vector2.new(0, 0)
		end)
		task.wait(0.20)
	end

	for attempt = 1, 2 do
		if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
			addLog("Đã vào bảng chỉ số với unit mới.")
			waitUnitSettleAfterPick()
			return true, nil
		end

		local curSlots = findUnitSlots()
		if #curSlots == 0 then
			if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
				waitUnitSettleAfterPick()
				return true, nil
			end
			return false, "Không còn unit nào ở Slot #1"
		end

		setStatus("Đang bấm Slot #1 (lần " .. attempt .. ")...")
		addLog("Bấm thẳng Slot #1 (" .. curSlots[1].Name .. ") [lần " .. attempt .. "]")
		clickButtonTouch(curSlots[1])

		local loadedUnit = waitUntil(function()
			return hasLoadedUnitOnStatPotential(scanVisibleLabels())
		end, 1.5, 0.15)

		if loadedUnit then
			addLog("Đã chọn xong Slot #1 -> chờ ổn định chỉ số...")
			waitUnitSettleAfterPick()
			return true, nil
		end

		local stillItems = scanVisibleLabels()
		if isCollectionOpen(stillItems) and curSlots[1] and curSlots[1].Parent then
			addLog("Collection vẫn mở -> thử bắn thêm SIGNAL vào Slot #1")
			clickButtonSignal(curSlots[1])
			local loadedAfterSignal = waitUntil(function()
				return hasLoadedUnitOnStatPotential(scanVisibleLabels())
			end, 1.1, 0.15)
			if loadedAfterSignal then
				waitUnitSettleAfterPick()
				return true, nil
			end
		end

		if attempt == 2 then
			local checkEnd = scanVisibleLabels()
			if hasLoadedUnitOnStatPotential(checkEnd) then
				waitUnitSettleAfterPick()
				return true, nil
			end
			if isCollectionOpen(checkEnd) then
				local btnSel = findButtonStrict(checkEnd, { "chọn", "select" }, nil, nil, 10)
				if btnSel then
					addLog("Dự phòng: bấm nút Select vì Collection chưa tự đóng")
					clickButtonTouch(btnSel)
					local loadedAfterSel = waitUntil(function()
						return hasLoadedUnitOnStatPotential(scanVisibleLabels())
					end, 1.2, 0.15)
					if loadedAfterSel then
						waitUnitSettleAfterPick()
						return true, nil
					end
				end
			end
		end
	end

	if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
		waitUnitSettleAfterPick()
		return true, nil
	end

	return false, "Đã bấm Slot #1 nhưng chưa vào được bảng chỉ số"
end

local function runInitialFilterAndPickFirst()
	if cfg.autoTeleport then
		teleportToStatPad()
		if not isRunning then return false, "Đã dừng" end
	end

	local items = scanVisibleLabels()

	if isFiltersModalOpen(items) then
		addLog("Đang ở bảng Filters -> tiến hành lọc đầu tiên.")
	elseif isCollectionOpen(items) then
		addLog("Đang ở Bộ sưu tập -> tiến hành mở Filters.")
	else
		setStatus("Mở Bộ sưu tập để lọc Worthiness đầu tiên...")
		local okOpen, errOpen = openCollectionFromStatScreen()
		if not okOpen then
			return false, errOpen
		end
	end

	local okF, errF = applyWorthinessFilter(cfg.minPercent)
	if not okF then
		return false, errF
	end

	local okP, errP = pickFirstSlotInCollection()
	if not okP then
		return false, errP
	end

	return true, nil
end

local function switchToFirstSlot(reason, shouldApplyFilter)
	local items = scanVisibleLabels()
	setStatus("Đổi unit (" .. reason .. ") -> mở Bộ sưu tập...")
	addLog("Đổi unit (" .. reason .. ")")

	if not isCollectionOpen(items) and (not isFiltersModalOpen(items)) then
		local okOpen, errOpen = openCollectionFromStatScreen()
		if not okOpen then
			return false, errOpen, false
		end
	end

	local filterDone = false
	if cfg.autoFilter and shouldApplyFilter then
		local okF, errF = applyWorthinessFilter(cfg.minPercent)
		if okF then
			filterDone = true
		else
			addLog("Bỏ qua lọc (" .. tostring(errF) .. "), tiếp tục chọn Slot #1.")
		end
	end

	local okP, errP = pickFirstSlotInCollection()
	return okP, errP, filterDone
end

-- ==================== QUÉT UI, ĐỌC THỬ & TEST LỌC ====================
btnScanUI.MouseButton1Click:Connect(function()
	local items = scanVisibleLabels()
	addLog("=== QUÉT UI (" .. #items .. " mục đang hiện) ===")
	local shown = 0
	for _, it in ipairs(items) do
		local btn = findEnclosingButton(it.obj, it.x, it.y)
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
	local btnRoll, itRoll = findRerollButton(items)
	local btnConv = findConvertButton(items)
	local btnDU = findButtonByKeywords(items, DU_KEYWORDS)

	local sssStr = (#sss.allNames > 0) and table.concat(sss.allNames, ",") or "Không"
	local rollTxt = itRoll and itRoll.primary or "X"
	local msg = string.format("Test | %%: %s | SSS: %s | Q:%s C:%s DU:%s",
		pct and (tostring(pct) .. "%") or "--",
		sssStr,
		btnRoll and "OK" or "X",
		btnConv and "OK" or "X",
		btnDU and "OK" or "X"
	)
	setStatus(msg)
	addLog(msg .. " | Nút quay: " .. rollTxt .. " | UnitLoaded: " .. tostring(hasLoadedUnitOnStatPotential(items)))
end)

btnTestFilter.MouseButton1Click:Connect(function()
	task.spawn(function()
		local ok, err = runInitialFilterAndPickFirst()
		if ok then
			setStatus("Đã chạy lọc >=" .. cfg.minPercent .. "% và chọn Slot #1!")
		else
			setStatus("Lỗi lọc: " .. tostring(err))
		end
	end)
end)

btnTestSwitch.MouseButton1Click:Connect(function()
	task.spawn(function()
		local ok, err = switchToFirstSlot("Test", false)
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

	isTransferRunning = false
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
		local unitActionCount = 0
		local filterApplied = false
		local lastSig = nil
		local lastAct = nil

		if cfg.autoFilter or cfg.autoTeleport then
			local okInit, errInit = runInitialFilterAndPickFirst()
			if not isRunning then return end
			if okInit then
				filterApplied = true
				addLog("Hoàn tất chuẩn bị -> bắt đầu kiểm tra unit ở Slot #1.")
			else
				stopLoop("Dừng ở bước chuẩn bị đầu tiên: " .. tostring(errInit))
				return
			end
		end

		local function handleSwitch(reason)
			if not cfg.autoSwitch then
				stopLoop("Dừng: " .. reason .. " | Roll: " .. rollCount)
				return false
			end

			if unitActionCount > 0 then
				emptySwitchStreak = 0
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
			unitActionCount = 0
			rollStall = 0
			convertStall = 0
			lastSig = nil
			lastAct = nil
			return true
		end

		while isRunning do
			local items = scanVisibleLabels()
			if not isRunning then break end

			if isStatTokenConvertPopup(items) then
				local btnConfirmToken = findConfirmButton(items)
				if btnConfirmToken then
					addLog("Popup Convert to a Stat Token? -> Bấm Confirm (TOUCH)")
					clickButtonConvertAsync(btnConfirmToken)
					task.wait(0.45)
				else
					task.wait(0.25)
				end
				continue
			end

			if hasConfirmPopup(items) then
				addLog("Phát hiện popup cảnh báo bộ lọc -> Đổi sang Slot #1.")
				if not handleSwitch("Popup cảnh báo") then break end
				continue
			end

			if (not hasLoadedUnitOnStatPotential(items)) and hasNoUnitSelected(items) then
				addLog("Chưa có unit nào được chọn -> Mở chọn Slot #1.")
				if not handleSwitch("Chưa chọn unit") then break end
				continue
			end

			local pct = getWorthinessPercent(items)
			local sss = detectSSSByStatLine(items)

			if not pct then
				setStatus("Không thấy % Worthiness... | Roll: " .. rollCount)
				task.wait(0.8)
				continue
			end

			local sig = buildSignature(items, pct, sss.hasTarget)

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
						unitActionCount = unitActionCount + 1
					end
					convertStall = 0
				end

				local btnConv = findConvertButton(items)
				if not btnConv then
					if not handleSwitch("Không thấy nút Convert / Chuyển đổi") then break end
					continue
				end

				lastSig = sig
				lastAct = "CONVERT"
				rollStall = 0

				local matchedStr = table.concat(sss.matchedNames, ",")
				setStatus("Ra SSS [" .. matchedStr .. "] -> Bấm Convert (TOUCH)...")
				addLog("Ra SSS [" .. matchedStr .. "] -> Bấm Convert (TOUCH)")
				clickButtonConvertAsync(btnConv)

				if cfg.confirmDelay > 0 then
					task.wait(math.min(cfg.confirmDelay, 0.35))
				end
				if not isRunning then break end

				local btnConfirm = waitUntil(function()
					local popItems = scanVisibleLabels()
					return findConfirmButton(popItems)
				end, math.max(cfg.confirmDelay + 0.6, 1.3), 0.12)

				if btnConfirm then
					setStatus("Đang bấm Confirm / Xác nhận (TOUCH)...")
					addLog("Bấm Confirm (TOUCH)")
					clickButtonConvertAsync(btnConfirm)
				else
					addLog("Chưa thấy nút Confirm sau khi bấm Convert.")
				end

				task.wait(0.45)
				continue
			end

			if pct < cfg.minPercent then
				if not handleSwitch(pct .. "% dưới mốc " .. cfg.minPercent .. "%") then break end
				continue
			end

			if lastAct == "ROLL" and sig == lastSig then
				rollStall = rollStall + 1
				addLog("Quay không đổi (" .. rollStall .. "/" .. cfg.maxStall .. ") | %: " .. pct .. "%")
				if rollStall >= cfg.maxStall then
					if not handleSwitch("Hết lượt hoặc không quay được nữa") then break end
					continue
				end
			else
				rollStall = 0
			end

			local btnRoll, itRoll = findRerollButton(items)
			if not btnRoll then
				setStatus("Không tìm thấy nút Reroll / Quay lại!")
				task.wait(0.8)
				continue
			end

			lastSig = sig
			lastAct = "ROLL"
			convertStall = 0

			rollCount = rollCount + 1
			unitActionCount = unitActionCount + 1
			setStatus("Chạy | %: " .. pct .. "% | Đổi: " .. switchCount .. " | Roll: " .. rollCount)
			addLog("Quay #" .. rollCount .. " [" .. (itRoll and itRoll.primary or "Reroll") .. "] | %: " .. pct .. "%")
			clickButton(btnRoll, cfg.clickMode)
			task.wait(cfg.rollDelay)
		end
	end)
end)
