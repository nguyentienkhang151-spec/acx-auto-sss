-- AUTO STAT REROLL & TRANSFER - ANIME CRUSADERS X (Luau)
-- Bản tổng hợp đã rà soát toàn bộ lỗi:
-- 1. Tab CHẠY: Lọc Worthiness, chọn Slot #1, quay SSS, Convert + Confirm
-- 2. Tab CHUYỂN: Keep (+ -> Filters[Tradeable + 39 ô không SSS] -> Slot #1/Select)
--              -> Sacrifice (+ -> Filters[Tradeable + SSS mục tiêu] -> Slot #1/Select)
--              -> Chọn SSS + Transfer + Fuse

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local UI_NAME = "ACX_AutoStatReroll_UI"

-- Dọn bản cũ & ngắt các listener toàn cục tránh leak khi reload nhiều lần
if type(_G.ACX_AutoStatReroll_Cleanup) == "function" then
	pcall(_G.ACX_AutoStatReroll_Cleanup)
end

local function getSafeGuiParent()
	if type(gethui) == "function" then
		local ok, h = pcall(gethui)
		if ok and h then
			return h
		end
	end
	local okCG = pcall(function()
		return CoreGui:GetChildren()
	end)
	if okCG then
		return CoreGui
	end
	return playerGui
end

local uiParent = getSafeGuiParent()

local function safeDestroyExisting(parent, name)
	if not parent then return end
	pcall(function()
		local old = parent:FindFirstChild(name)
		if old then old:Destroy() end
	end)
end

safeDestroyExisting(uiParent, UI_NAME)
safeDestroyExisting(CoreGui, UI_NAME)
safeDestroyExisting(playerGui, UI_NAME)

-- ==================== CẤU HÌNH ====================
local cfg = {
	minPercent = 100,
	rollDelay = 0.70,
	confirmDelay = 0.65,
	switchDelay = 0.75,
	filterDelay = 0.65,
	maxStall = 3,
	autoSwitch = true,
	autoFilter = true,
	autoTeleport = false,
	clickMode = "SIGNAL",
	targetDmg = true,
	targetSpa = true,
	targetRng = true,
	transferDmg = true,
	transferSpa = true,
	transferRng = true,
	requireTradeable = true,
	transferMaxCycles = 90,
	transferStepDelay = 0.45,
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

local VALID_GRADES = {
	sss = true, ss = true, ["s+"] = true, s = true, ["s-"] = true,
	["a+"] = true, a = true, ["a-"] = true,
	["b+"] = true, b = true, ["b-"] = true,
	["c+"] = true, c = true, ["c-"] = true,
}

local isRunning = false
local isTransferRunning = false
local isCollapsed = false
local rollCount = 0
local switchCount = 0
local transferCount = 0
local currentFilterPhase = 1
local collectionFilteredOnce = false
local pickingSide = "KEEP" -- "KEEP" hoặc "SACRIFICE"
local logEntries = {}
local MAX_LOGS = 80
local cleanupConns = {}

local statusLbl = nil
local logLbl = nil
local mainFrame = nil
local fabBtn = nil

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

local function getGuiInsetFor(obj)
	local sg = obj and obj:FindFirstAncestorOfClass("ScreenGui")
	if sg and sg.IgnoreGuiInset then
		return Vector2.zero
	end
	return GuiService:GetGuiInset()
end

local function isCenterCoveredByBotUi(btn)
	if not btn or not btn.Parent then return false end
	local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
	local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5
	if mainFrame and mainFrame.Visible then
		local mp, ms = mainFrame.AbsolutePosition, mainFrame.AbsoluteSize
		if cx >= mp.X and cx <= mp.X + ms.X and cy >= mp.Y and cy <= mp.Y + ms.Y then
			return true
		end
	end
	if fabBtn and fabBtn.Visible then
		local fp, fs = fabBtn.AbsolutePosition, fabBtn.AbsoluteSize
		if cx >= fp.X and cx <= fp.X + fs.X and cy >= fp.Y and cy <= fp.Y + fs.Y then
			return true
		end
	end
	return false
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

local function isHierarchyVisible(obj)
	if not obj or not obj.Parent then return false end
	if isOwnBotGui(obj) then return false end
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
	return isHierarchyVisible(obj)
end

local function isCloseLikeButton(btn)
	if not btn then return true end
	local nameLow = string.lower(btn.Name)
	if string.find(nameLow, "close", 1, true)
		or string.find(nameLow, "exit", 1, true)
		or nameLow == "x" then
		return true
	end
	local closeWords = { "x", "close", "exit", "đóng" }
	local ownTexts = getObjTexts(btn)
	for _, raw in ipairs(ownTexts) do
		local low = string.lower(raw)
		for _, w in ipairs(closeWords) do
			if low == w then return true end
		end
	end
	for _, ch in ipairs(btn:GetDescendants()) do
		if ch:IsA("TextLabel") or ch:IsA("TextButton") then
			for _, raw in ipairs(getObjTexts(ch)) do
				local low = string.lower(raw)
				for _, w in ipairs(closeWords) do
					if low == w then return true end
				end
			end
		end
	end
	return false
end

local function findEnclosingButton(obj, cx, cy, maxW, maxH)
	local cur = obj
	for _ = 1, 8 do
		if not cur then break end
		if cur:IsA("GuiButton") and isGuiVisible(cur) then
			if (not maxW or cur.AbsoluteSize.X <= maxW) and (not maxH or cur.AbsoluteSize.Y <= maxH) then
				return cur
			end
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
				local sizeOk = sz.X >= 16 and sz.Y >= 16
					and (not maxW or sz.X <= maxW)
					and (not maxH or sz.Y <= maxH)
				if sizeOk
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

-- ==================== NHẬN DIỆN TRẠNG THÁI NÚT LỌC (BỎ QUA UISTROKE) ====================
local function isColorVisuallyActive(c)
	if typeof(c) ~= "Color3" then return false end
	local mx = math.max(c.R, c.G, c.B)
	local mn = math.min(c.R, c.G, c.B)
	-- Chỉ tính màu nền có độ sáng và sắc độ rõ (xanh lá, cyan, vàng, cam, đỏ); bỏ qua nền tối/xám/viền trắng
	return mx >= 0.36 and (mx - mn) >= 0.16
end

local function isGradientActive(grad)
	if not grad or not grad.Enabled then return false end
	local hasOpaque = false
	if grad.Transparency and #grad.Transparency.Keypoints > 0 then
		for _, kp in ipairs(grad.Transparency.Keypoints) do
			if kp.Value < 0.85 then
				hasOpaque = true
				break
			end
		end
	else
		hasOpaque = true
	end
	if not hasOpaque then return false end

	if grad.Color and #grad.Color.Keypoints > 0 then
		for _, kp in ipairs(grad.Color.Keypoints) do
			if isColorVisuallyActive(kp.Value) then
				return true
			end
		end
	end
	return false
end

local function isFilterOptionActive(btn)
	if not btn then return false end
	if btn:IsA("GuiObject") and btn.BackgroundTransparency < 0.85 then
		if isColorVisuallyActive(btn.BackgroundColor3) then
			return true
		end
		if isGradientActive(btn:FindFirstChildOfClass("UIGradient")) then
			return true
		end
	end

	local bw, bh = btn.AbsoluteSize.X, btn.AbsoluteSize.Y
	local function checkChildBg(parent)
		for _, ch in ipairs(parent:GetChildren()) do
			if (ch:IsA("Frame") or ch:IsA("CanvasGroup")) and ch.Visible and ch.BackgroundTransparency < 0.85 then
				local cw, chh = ch.AbsoluteSize.X, ch.AbsoluteSize.Y
				if cw >= bw * 0.6 and chh >= bh * 0.6 then
					if isColorVisuallyActive(ch.BackgroundColor3) then
						return true
					end
					if isGradientActive(ch:FindFirstChildOfClass("UIGradient")) then
						return true
					end
				end
			end
		end
		return false
	end

	if checkChildBg(btn) then return true end
	for _, ch in ipairs(btn:GetChildren()) do
		if (ch:IsA("Frame") or ch:IsA("CanvasGroup")) and ch.Visible and checkChildBg(ch) then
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
		local inset = getGuiInsetFor(btn)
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

local function clickButtonSmart(btn)
	if not btn or not btn.Parent then return false end
	if isCenterCoveredByBotUi(btn) then
		return clickButtonSignal(btn)
	end
	return clickButtonTouch(btn)
end

local function clickButton(btn, forceMode)
	if not btn or not btn.Parent then return false end
	local mode = forceMode or cfg.clickMode
	if mode == "TOUCH" then
		return clickButtonSmart(btn)
	end
	local ok = clickButtonSignal(btn)
	if not ok then
		return clickButtonSmart(btn)
	end
	return true
end

local function clickButtonConvertAsync(btn)
	if not btn or not btn.Parent then return false end
	task.spawn(function()
		local touched = clickButtonSmart(btn)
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

local function ensureVisibleInScroll(sf, targetObj)
	if not sf or not targetObj or not sf.Parent or not targetObj.Parent then return end
	local sfTop = sf.AbsolutePosition.Y
	local sfBottom = sfTop + sf.AbsoluteSize.Y
	local tCy = targetObj.AbsolutePosition.Y + targetObj.AbsoluteSize.Y * 0.5
	if tCy >= sfTop + 14 and tCy <= sfBottom - 14 then
		return
	end
	local sfCy = sfTop + sf.AbsoluteSize.Y * 0.5
	local deltaY = tCy - sfCy
	local maxY = math.max(0, sf.AbsoluteCanvasSize.Y - sf.AbsoluteSize.Y)
	if maxY <= 0 then return end
	pcall(function()
		sf.CanvasPosition = Vector2.new(sf.CanvasPosition.X, math.clamp(sf.CanvasPosition.Y + deltaY, 0, maxY))
	end)
	task.wait(0.14)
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

-- ==================== NHẬN DIỆN POPUP FILTERS & MÀN HÌNH ====================
local function getFiltersModalRoot()
	for _, inst in ipairs(playerGui:GetDescendants()) do
		if (inst:IsA("TextButton") or inst:IsA("TextLabel")) and isGuiVisible(inst) then
			if textMatchesExact(getObjTexts(inst), { "apply", "áp dụng" }) then
				local p = inst.Parent
				for _ = 1, 9 do
					if not p or p == playerGui or p == CoreGui then break end
					if p:IsA("GuiObject") and p.Visible and p.AbsoluteSize.X >= 340 and p.AbsoluteSize.Y >= 200 then
						if not (p:IsA("CanvasGroup") and p.GroupTransparency >= 0.95) then
							local hasClear, hasSection = false, false
							for _, d in ipairs(p:GetDescendants()) do
								if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
									local t = cleanLower(d.Text)
									if t == "clear" or t == "reset" or t == "xóa" then
										hasClear = true
									end
									if string.find(t, "trading", 1, true)
										or string.find(t, "stat grades", 1, true)
										or t == "rarity"
										or string.find(t, "worthiness", 1, true)
										or string.find(t, "stat %", 1, true)
										or t == "status" then
										hasSection = true
									end
								end
							end
							if hasClear and hasSection then
								return p
							end
						end
					end
					p = p.Parent
				end
			end
		end
	end
	return nil
end

local function isFiltersModalOpen(items)
	if items then
		local hasApply = false
		for _, it in ipairs(items) do
			if textMatchesExact(it.texts, { "apply", "áp dụng" }) then
				hasApply = true
				break
			end
		end
		if not hasApply then return false end
	end
	return getFiltersModalRoot() ~= nil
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
		(findButtonStrict(items, { "chọn", "select" }, nil, nil, 12) ~= nil)
		or (findButtonStrict(items, { "hủy", "cancel" }, nil, nil, 12) ~= nil)
		or (findButtonStrict(items, { "filters", "bộ lọc" }, { "filters", "bộ lọc" }, nil, 20) ~= nil)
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
	if isFiltersModalOpen(items) or isCollectionOpen(items) then
		return false
	end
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

local function findStatTransferMidX(items)
	local sacHeader, keepHeader = nil, nil
	for _, it in ipairs(items) do
		if textMatchesExact(it.texts, { "sacrifice" }) then
			if (not sacHeader) or it.y < sacHeader.y then
				sacHeader = it
			end
		elseif textMatchesExact(it.texts, { "keep" }) then
			if (not keepHeader) or it.y < keepHeader.y then
				keepHeader = it
			end
		end
	end
	if sacHeader and keepHeader and keepHeader.x > sacHeader.x then
		return (sacHeader.x + keepHeader.x) * 0.5, sacHeader.y
	end
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	return vp.X * 0.50, nil
end

local function getTransferSlotState(items)
	local midX = findStatTransferMidX(items)
	local keepEmpty = false
	local sacrificeEmpty = false
	local hasPickKeepFirst = false
	local hasPickSacrificeNow = false
	local keepFilled = false

	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "pick the unit to keep first" }) then
			hasPickKeepFirst = true
		end
		if textMatchesAny(it.texts, { "now pick the unit to sacrifice" }) then
			hasPickSacrificeNow = true
		end
		if textMatchesAny(it.texts, { "gets the stats you move" }) then
			keepFilled = true
		end
		if textMatchesAny(it.texts, { "no unit yet", "click the box to pick it" }) then
			if it.x >= midX then
				keepEmpty = true
			else
				sacrificeEmpty = true
			end
		end
	end

	if hasPickKeepFirst then
		keepEmpty = true
	end
	if hasPickSacrificeNow or keepFilled then
		keepEmpty = false
		if hasPickSacrificeNow then
			sacrificeEmpty = true
		end
	end

	return {
		keepEmpty = keepEmpty,
		sacrificeEmpty = sacrificeEmpty,
		midX = midX,
	}
end

local function findTransferBoxButton(items, side)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local midX = findStatTransferMidX(items)
	local isRight = (side == "KEEP")

	-- Ưu tiên 1: Nút có chữ '+' nằm đúng nửa Keep / Sacrifice
	for _, it in ipairs(items) do
		local inSide = isRight and (it.x >= midX) or (it.x < midX)
		local notTopRightClose = not (it.x > vp.X * 0.85 and it.y < vp.Y * 0.30)
		if inSide and notTopRightClose and it.y >= 100 and it.y <= vp.Y * 0.78 and textMatchesExact(it.texts, { "+" }) then
			local btn = findEnclosingButton(it.obj, it.x, it.y, 220, 220)
			if btn and (not isCloseLikeButton(btn)) then
				return btn, true
			end
		end
	end

	-- Ưu tiên 2 (fallback chỉ log/connection, không bấm touch bừa)
	local targetX = isRight and (midX + vp.X * 0.14) or (midX - vp.X * 0.14)
	local targetY = vp.Y * 0.45
	local bestBtn, bestScore = nil, math.huge

	for _, inst in ipairs(playerGui:GetDescendants()) do
		if inst:IsA("GuiButton") and isGuiVisible(inst) and (not isCloseLikeButton(inst)) then
			local pos = inst.AbsolutePosition
			local sz = inst.AbsoluteSize
			local cx = pos.X + sz.X * 0.5
			local cy = pos.Y + sz.Y * 0.5
			local inSide = isRight and (cx >= midX and cx <= vp.X * 0.82) or (cx >= vp.X * 0.10 and cx < midX)
			if inSide and cy >= vp.Y * 0.25 and cy <= vp.Y * 0.68
				and sz.X >= 36 and sz.Y >= 36 and sz.X <= 220 and sz.Y <= 220 then
				local score = math.abs(cx - targetX) + math.abs(cy - targetY)
				if score < bestScore then
					bestScore = score
					bestBtn = inst
				end
			end
		end
	end

	return bestBtn, false
end

-- ==================== MỞ KEEP / SACRIFICE AN TOÀN ====================
local function triggerTransferBoxOpenNoTouch(items, side)
	local btn, isExactPlus = findTransferBoxButton(items, side)
	if not btn then
		addLog("Chặn mở " .. side .. ": không tìm thấy nút '+' hợp lệ.")
		return false
	end

	if isCloseLikeButton(btn) then
		addLog("Chặn mở " .. side .. ": bỏ qua nút nghi là nút đóng (" .. btn.Name .. ")")
		return false
	end

	if btn:IsA("GuiButton") and type(getconnections) == "function" then
		local fired = false
		for _, evName in ipairs({ "Activated", "MouseButton1Click" }) do
			local ok, conns = pcall(function() return getconnections(btn[evName]) end)
			if ok and type(conns) == "table" then
				for _, conn in ipairs(conns) do
					if conn.Enabled ~= false then
						task.spawn(function()
							local okFire = pcall(function() conn:Fire() end)
							if not okFire and type(conn.Function) == "function" then
								pcall(conn.Function)
							end
						end)
						fired = true
					end
				end
			end
		end
		if fired then
			pickingSide = side
			addLog("Đã mở kho " .. side .. " qua connection (" .. btn.Name .. ")")
			return true
		end
	end

	-- Chỉ cho phép touch trực tiếp nếu xác thực đúng là nút '+' (không chạm bừa nút đoán fallback)
	if isExactPlus then
		pickingSide = side
		addLog("Nút '+' " .. side .. " không có connection -> bấm trực tiếp (" .. btn.Name .. ")")
		clickButtonSmart(btn)
		return true
	end

	addLog("Chặn mở " .. side .. ": nút đoán '" .. btn.Name .. "' (Parent: " .. (btn.Parent and btn.Parent.Name or "nil") .. ") không có connection.")
	return false
end

local function hasConfirmFusionPopup(items)
	if isStatTokenConvertPopup(items) then return false end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "confirm stat fusion", "transfer these stats", "confirm transfer" }) then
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

-- ==================== HELPER CHUNG CHO BẢNG FILTERS ====================
local function findFiltersScrollFrame(modalRoot)
	if not modalRoot then return nil end
	local best, bestArea = nil, 0
	for _, d in ipairs(modalRoot:GetDescendants()) do
		if d:IsA("ScrollingFrame") and d.Visible then
			local area = d.AbsoluteSize.X * d.AbsoluteSize.Y
			if area > bestArea then
				bestArea = area
				best = d
			end
		end
	end
	return best
end

local function findButtonExactInRoot(root, targets)
	if not root then return nil end
	local list = (type(targets) == "table") and targets or { targets }
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("GuiButton") and isGuiVisible(d) then
			if textMatchesExact(getObjTexts(d), list) then
				return d
			end
			for _, child in ipairs(d:GetDescendants()) do
				if (child:IsA("TextLabel") or child:IsA("TextButton")) and child.Visible then
					if textMatchesExact(getObjTexts(child), list) then
						return d
					end
				end
			end
		end
	end
	return nil
end

local function findTradeableButton(modalRoot)
	if not modalRoot then return nil end
	for _, d in ipairs(modalRoot:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local t = cleanLower(d.Text)
			-- Khớp chặt "tradeable" (kể cả dính số lượng), không bắt nhầm "untradeable"
			if t == "tradeable" or string.match(t, "^tradeable%s*%d+$") then
				local btn = d:IsA("GuiButton") and d or d:FindFirstAncestorOfClass("GuiButton")
				if (not btn) or btn.AbsoluteSize.X > 300 or btn.AbsoluteSize.Y > 85 then
					local cx = d.AbsolutePosition.X + d.AbsoluteSize.X * 0.5
					local cy = d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5
					btn = findEnclosingButton(d, cx, cy, 300, 85)
				end
				if btn and btn.Visible then
					return btn
				end
			end
		end
	end
	return nil
end

local function findStatGradesBounds(sf)
	local minY, maxY = -math.huge, math.huge
	local foundHeader = false

	for _, d in ipairs(sf:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local t = cleanLower(d.Text)
			local cy = d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5
			if string.find(t, "stat grades", 1, true) then
				if (not foundHeader) or cy < minY then
					minY = cy
					foundHeader = true
				end
			end
		end
	end

	for _, d in ipairs(sf:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local t = cleanLower(d.Text)
			local cy = d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5
			if cy > minY + 10 then
				-- Dừng trước mục "Stat %", "Worthiness", "Status" để tránh quét nhầm nút Damage/SPA/Range bên dưới
				if string.find(t, "stat %", 1, true)
					or string.find(t, "worthiness", 1, true)
					or t == "status" then
					if cy < maxY then
						maxY = cy
					end
				end
			end
		end
	end

	return minY, maxY
end

local function collectStatGradeButtons(sf)
	if not sf then return {} end
	local minY, maxY = findStatGradesBounds(sf)

	local rowCandidates = { damage = {}, speed = {}, range = {} }
	local gradeButtons = {}
	local seenBtn = {}

	for _, d in ipairs(sf:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local t = cleanLower(d.Text)
			local cy = d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5
			if cy > minY and cy < maxY then
				if t == "damage" or t == "speed" or t == "spa" or t == "range" then
					local key = (t == "spa") and "speed" or t
					table.insert(rowCandidates[key], {
						x = d.AbsolutePosition.X,
						y = cy,
					})
				elseif VALID_GRADES[t] then
					local btn = d:IsA("GuiButton") and d or d:FindFirstAncestorOfClass("GuiButton")
					if btn and btn.Visible and (not seenBtn[btn]) and btn.AbsoluteSize.X <= 95 and btn.AbsoluteSize.Y <= 75 then
						seenBtn[btn] = true
						table.insert(gradeButtons, {
							grade = t,
							btn = btn,
							cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5,
							cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5,
						})
					end
				end
			end
		end
	end

	-- Chọn nhãn bên trái nhất cho mỗi dòng (tránh trùng nếu có label phụ phía phải)
	local rowAnchors = {}
	for key, list in pairs(rowCandidates) do
		local best = nil
		for _, cand in ipairs(list) do
			if (not best) or cand.x < best.x then
				best = cand
			end
		end
		if best then
			rowAnchors[key] = best
		end
	end

	local result = {}
	for _, g in ipairs(gradeButtons) do
		local bestRow, minDy = nil, 28
		for rowKey, anchor in pairs(rowAnchors) do
			local dy = math.abs(g.cy - anchor.y)
			if g.cx > anchor.x and dy < minDy then
				minDy = dy
				bestRow = rowKey
			end
		end
		if bestRow then
			table.insert(result, {
				row = bestRow,
				grade = g.grade,
				btn = g.btn,
			})
		end
	end

	return result
end

local function scrollFiltersToTop(sf)
	if not sf then return end
	pcall(function() sf.CanvasPosition = Vector2.new(0, 0) end)
	task.wait(0.28)
end

local function scrollFiltersToBottom(sf)
	local targetSf = sf
	if not targetSf then
		local modalRoot = getFiltersModalRoot()
		targetSf = findFiltersScrollFrame(modalRoot)
	end
	if not targetSf then return false end
	local maxY = targetSf.AbsoluteCanvasSize.Y - targetSf.AbsoluteSize.Y
	if maxY > 0 then
		pcall(function()
			targetSf.CanvasPosition = Vector2.new(0, maxY)
		end)
	else
		pcall(function()
			targetSf.CanvasPosition = Vector2.new(0, 2500)
		end)
	end
	task.wait(0.32)
	return true
end

local function findWorthinessTextBox(items, modalRoot)
	local anchorY = nil
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "worthiness", "at least or exactly", "giá trị xứng đáng", "ít nhất" }) then
			anchorY = it.y
			break
		end
	end

	local searchScope = modalRoot or playerGui
	local bestNear, minDy = nil, 99999
	for _, inst in ipairs(searchScope:GetDescendants()) do
		if inst:IsA("TextBox") and inst.Visible then
			local ph = cleanLower(inst.PlaceholderText or "")
			local isOtherBox = string.find(ph, "search", 1, true)
				or string.find(ph, "tìm kiếm", 1, true)
				or string.find(ph, "17.5", 1, true)
			if not isOtherBox then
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
					if textMatchesExact(btnTexts, { "chọn", "select", "equip", "hủy", "cancel", "apply", "clear", "reset" }) then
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

-- ==================== LỌC FILTERS CHO KEEP / SACRIFICE & PHA THỦ CÔNG ====================
local function clickApplyAndWaitClose(modalRoot)
	local applyBtn = findButtonExactInRoot(modalRoot, { "apply", "áp dụng" })
	if not applyBtn then
		return false, "Không thấy nút Apply trong Filters"
	end
	task.wait(0.15)
	clickButtonSmart(applyBtn)
	local closed = waitUntil(function()
		return not isFiltersModalOpen(scanVisibleLabels())
	end, 1.3, 0.15)

	if not closed and applyBtn.Parent then
		clickButtonSignal(applyBtn)
		closed = waitUntil(function()
			return not isFiltersModalOpen(scanVisibleLabels())
		end, 1.0, 0.15)
	end

	if not closed then
		return false, "Đã bấm Apply nhưng bảng Filters chưa đóng"
	end
	return true, nil
end

local function applyFiltersForSide(side)
	local modalRoot = getFiltersModalRoot()
	if not modalRoot then
		return false, "Không xác định được popup Filters"
	end

	local sf = findFiltersScrollFrame(modalRoot)

	-- 1) Cuộn lên đầu -> bật Tradeable
	if sf then
		scrollFiltersToTop(sf)
	end

	if cfg.requireTradeable then
		local tradeBtn = findTradeableButton(modalRoot)
		if tradeBtn then
			ensureVisibleInScroll(sf, tradeBtn)
			if not isFilterOptionActive(tradeBtn) then
				clickButtonSmart(tradeBtn)
				task.wait(0.24)
				if not isFilterOptionActive(tradeBtn) then
					clickButtonSignal(tradeBtn)
					task.wait(0.20)
				end
				addLog("Tradeable (" .. side .. "): " .. (isFilterOptionActive(tradeBtn) and "ĐÃ BẬT" or "CHƯA BẬT ĐƯỢC"))
			end
		else
			addLog("Không tìm thấy nút Tradeable trong Filters (" .. side .. ")")
		end
	end

	-- 2) Cuộn xuống cuối -> chỉnh Stat Grades
	if sf then
		scrollFiltersToBottom(sf)
		local cells = collectStatGradeButtons(sf)
		if #cells == 0 then
			task.wait(0.35)
			scrollFiltersToBottom(sf)
			cells = collectStatGradeButtons(sf)
		end

		if #cells == 0 then
			return false, "Không quét được ô Stat Grades trong Filters (" .. side .. ")"
		end

		local toggled = 0
		for _, cell in ipairs(cells) do
			local wantOn
			if side == "KEEP" then
				-- Keep: TẮT 3 ô SSS, BẬT 39 ô còn lại (SS -> C-)
				wantOn = (cell.grade ~= "sss")
			else
				-- Sacrifice: bật SSS theo toggle DMG/SPA/RNG, tắt mọi ô khác
				local isWantedRow =
					(cell.row == "damage" and cfg.transferDmg) or
					(cell.row == "speed" and cfg.transferSpa) or
					(cell.row == "range" and cfg.transferRng)
				wantOn = (cell.grade == "sss") and isWantedRow
			end

			local curOn = isFilterOptionActive(cell.btn)
			if curOn ~= wantOn then
				ensureVisibleInScroll(sf, cell.btn)
				clickButtonSmart(cell.btn)
				task.wait(0.07)
				toggled = toggled + 1
			end
		end
		addLog(string.format("Stat Grades (%s): quét %d ô, đổi %d ô", side, #cells, toggled))
	end

	-- 3) Bấm Apply và chờ bảng Filters đóng hẳn
	local okApply, errApply = clickApplyAndWaitClose(modalRoot)
	if not okApply then
		return false, errApply
	end

	collectionFilteredOnce = true
	addLog("Bước 2/3 (" .. side .. "): Đã Apply & đóng Filters")
	return true, "filtered"
end

local function applyFilterPhase(phaseNum)
	local modalRoot = getFiltersModalRoot()
	if not modalRoot then
		addLog("Pha " .. phaseNum .. ": Không thấy popup Filters đang mở.")
		setStatus("Mở bảng Filters trước khi bấm Pha " .. phaseNum)
		return false
	end

	local sf = findFiltersScrollFrame(modalRoot)
	if sf then
		scrollFiltersToTop(sf)
	end

	local desired = { damage = false, speed = false, range = false }
	if phaseNum == 2 then
		desired.range = true
	elseif phaseNum == 3 then
		desired.speed = true
	end

	if cfg.requireTradeable then
		local tradeBtn = findTradeableButton(modalRoot)
		if tradeBtn then
			ensureVisibleInScroll(sf, tradeBtn)
			if not isFilterOptionActive(tradeBtn) then
				clickButtonSmart(tradeBtn)
				task.wait(0.22)
				addLog("Đã bật Tradeable trong Filters (Pha " .. phaseNum .. ").")
			end
		else
			addLog("Filters chưa có nút Tradeable -> bỏ qua.")
		end
	end

	if sf then
		scrollFiltersToBottom(sf)
	end
	local cells = collectStatGradeButtons(sf)
	local changed = 0
	for _, cell in ipairs(cells) do
		if cell.grade == "sss" then
			local wantOn = desired[cell.row] == true
			if isFilterOptionActive(cell.btn) ~= wantOn then
				ensureVisibleInScroll(sf, cell.btn)
				clickButtonSmart(cell.btn)
				task.wait(0.16)
				changed = changed + 1
				addLog(string.format("Pha %d | %s SSS -> %s", phaseNum, string.upper(cell.row), wantOn and "BẬT" or "TẮT"))
			end
		end
	end

	currentFilterPhase = phaseNum

	local okApply, errApply = clickApplyAndWaitClose(modalRoot)
	if okApply then
		addLog(string.format("Đã Apply Pha %d (đổi %d ô SSS)", phaseNum, changed))
		setStatus("Đã lọc Pha " .. phaseNum .. " (Tradeable + SSS)")
		return true
	end

	addLog("Lỗi Apply Pha " .. phaseNum .. ": " .. tostring(errApply))
	return false
end

-- ==================== LOGIC AUTO STAT TRANSFER ====================
local function findSacrificeStatButtons(items)
	local midX, headerY = findStatTransferMidX(items)
	local minRowY = headerY and (headerY + 25) or 100

	local rows = {}
	local function ensureRow(key, y)
		if not rows[key] then
			rows[key] = { key = key, y = y, hasSSS = false, btn = nil }
		end
	end

	for _, it in ipairs(items) do
		if it.x < midX and it.y > minRowY then
			if textMatchesAny(it.texts, { "damage" }) then
				ensureRow("DMG", it.y)
			elseif textMatchesAny(it.texts, { "spa", "speed" }) then
				ensureRow("SPA", it.y)
			elseif textMatchesAny(it.texts, { "range" }) then
				ensureRow("RNG", it.y)
			end
		end
	end

	for _, it in ipairs(items) do
		if it.x < midX and it.y > minRowY then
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
						rows[bestKey].btn = findEnclosingButton(it.obj, it.x, it.y, 350, 120)
					end
				end
			end
		end
	end

	local out = {}
	local checks = {
		{ enabled = cfg.transferDmg, row = rows.DMG, key = "DMG" },
		{ enabled = cfg.transferSpa, row = rows.SPA, key = "SPA" },
		{ enabled = cfg.transferRng, row = rows.RNG, key = "RNG" },
	}
	for _, item in ipairs(checks) do
		if item.enabled and item.row and item.row.hasSSS then
			if item.row.btn then
				table.insert(out, item.row)
			else
				addLog("Thấy SSS dòng " .. item.key .. " nhưng không tìm thấy nút bấm.")
			end
		end
	end
	return out
end

local function stepTransferOnce()
	local items = scanVisibleLabels()

	-- Thứ tự quét BẮT BUỘC từ lớp modal trên cùng xuống nền dưới:
	-- 1) Popup Confirm Stat Fusion
	if hasConfirmFusionPopup(items) then
		local btnFuse = findButtonStrict(items, { "fuse", "confirm", "xác nhận" }, { "fuse" }, nil, 15)
		if btnFuse then
			addLog("Confirm Stat Fusion -> bấm Fuse")
			clickButtonConvertAsync(btnFuse)
			task.wait(0.65)
			collectionFilteredOnce = false
			pickingSide = "KEEP"
			return true, "fused"
		end
	end

	-- 2) Popup Filters (nằm trên Collection)
	if isFiltersModalOpen(items) then
		return applyFiltersForSide(pickingSide)
	end

	-- 3) Màn Collection (nằm trên Stat Transfer)
	if isCollectionOpen(items) then
		-- Bước 1/3: Mở Filters trước (không tin nhãn "Filters (41)" có sẵn)
		if not collectionFilteredOnce then
			local btnFilter = findButtonStrict(items, { "filters", "bộ lọc" }, { "filters", "bộ lọc" }, nil, 20)
			if not btnFilter then
				return false, "Không thấy nút Filters trong Collection"
			end
			addLog("Bước 1/3 (" .. pickingSide .. "): Mở Filters")
			clickButtonSmart(btnFilter)
			local opened = waitUntil(function()
				return isFiltersModalOpen(scanVisibleLabels())
			end, 1.5, 0.15)
			if not opened then
				clickButtonSignal(btnFilter)
				opened = waitUntil(function()
					return isFiltersModalOpen(scanVisibleLabels())
				end, 1.0, 0.15)
			end
			if not opened then
				return false, "Bấm Filters nhưng bảng lọc không mở"
			end
			return true, "opened_filter"
		end

		-- Bước 3/3: Đã lọc xong -> cuộn về đầu, chọn Slot #1 và bấm Select
		local slots, ownerScroll = findUnitSlots()
		if ownerScroll then
			pcall(function() ownerScroll.CanvasPosition = Vector2.new(0, 0) end)
			task.wait(0.20)
			slots = findUnitSlots()
		end
		if #slots == 0 then
			return false, "Không còn unit nào ở Slot #1 sau khi lọc (" .. pickingSide .. ")"
		end

		local firstSlot = slots[1]
		if isCenterCoveredByBotUi(firstSlot) then
			addLog("Bước 3/3 (" .. pickingSide .. "): Bot UI che Slot #1 -> chọn qua SIGNAL (" .. firstSlot.Name .. ")")
			clickButtonSignal(firstSlot)
		else
			addLog("Bước 3/3 (" .. pickingSide .. "): Chọn Slot #1 (" .. firstSlot.Name .. ")")
			clickButtonTouch(firstSlot)
		end
		task.wait(0.35)

		local afterPickItems = scanVisibleLabels()
		if not isCollectionOpen(afterPickItems) then
			collectionFilteredOnce = false
			return true, "selected_" .. string.lower(pickingSide)
		end

		local btnSelect = findButtonStrict(afterPickItems, { "select", "chọn" }, nil, nil, 12)
		if btnSelect then
			addLog("Chốt " .. pickingSide .. " -> bấm Select")
			clickButtonSmart(btnSelect)
			local closed = waitUntil(function()
				return not isCollectionOpen(scanVisibleLabels())
			end, 1.3, 0.15)

			if not closed and btnSelect.Parent then
				addLog("Collection chưa đóng -> thử SIGNAL vào Slot #1 rồi Select lại")
				clickButtonSignal(firstSlot)
				task.wait(0.20)
				clickButtonSignal(btnSelect)
				closed = waitUntil(function()
					return not isCollectionOpen(scanVisibleLabels())
				end, 1.2, 0.15)
			end

			if closed then
				collectionFilteredOnce = false
				return true, "selected_" .. string.lower(pickingSide)
			end
			return false, "Đã bấm Select nhưng Collection chưa đóng (" .. pickingSide .. ")"
		end

		return false, "Không thấy nút Select sau khi bấm Slot #1"
	end

	-- 4) Nền Stat Transfer
	if isStatTransferScreen(items) then
		local slotState = getTransferSlotState(items)

		if slotState.keepEmpty then
			if triggerTransferBoxOpenNoTouch(items, "KEEP") then
				collectionFilteredOnce = false
				local opened = waitUntil(function()
					return isCollectionOpen(scanVisibleLabels()) or isFiltersModalOpen(scanVisibleLabels())
				end, 1.4, 0.15)
				if opened then
					return true, "opened_keep_pool"
				end
				return false, "Đã kích hoạt Keep nhưng Collection không mở"
			end
			return false, "Không mở được Keep an toàn (dừng để tránh đóng popup)"
		end

		if slotState.sacrificeEmpty then
			if triggerTransferBoxOpenNoTouch(items, "SACRIFICE") then
				collectionFilteredOnce = false
				local opened = waitUntil(function()
					return isCollectionOpen(scanVisibleLabels()) or isFiltersModalOpen(scanVisibleLabels())
				end, 1.4, 0.15)
				if opened then
					return true, "opened_sacrifice_pool"
				end
				return false, "Đã kích hoạt Sacrifice nhưng Collection không mở"
			end
			return false, "Không mở được Sacrifice an toàn"
		end

		local sssRows = findSacrificeStatButtons(items)
		if #sssRows == 0 then
			return false, "Không thấy dòng SSS bên Sacrifice (kiểm tra lại mục tiêu DMG/SPA/RNG)"
		end

		for _, r in ipairs(sssRows) do
			addLog("Chọn dòng SSS để chuyển: " .. r.key)
			clickButtonSmart(r.btn)
			task.wait(0.22)
		end

		local afterItems = scanVisibleLabels()
		local btnTransfer = findButtonStrict(afterItems, { "transfer" }, { "transfer" }, { "stat transfer" }, 18)
		if not btnTransfer then
			return false, "Không thấy nút Transfer"
		end

		addLog("Bấm Transfer")
		clickButtonConvertAsync(btnTransfer)

		local gotPopup = waitUntil(function()
			return hasConfirmFusionPopup(scanVisibleLabels())
		end, 1.8, 0.15)

		if gotPopup then
			local popItems = scanVisibleLabels()
			local btnFuse = findButtonStrict(popItems, { "fuse", "confirm", "xác nhận" }, { "fuse" }, nil, 15)
			if btnFuse then
				addLog("Bấm Fuse")
				clickButtonConvertAsync(btnFuse)
				task.wait(0.65)
				collectionFilteredOnce = false
				pickingSide = "KEEP"
				return true, "fused"
			end
		end
		return true, "transferred"
	end

	return false, "Hãy mở Stat Transfer hoặc Collection trước khi chạy"
end

-- ==================== TẠO UI NỔI TRONG GAME ====================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = UI_NAME
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function mountScreenGui(sg)
	local targets = { uiParent, CoreGui, playerGui }
	for _, target in ipairs(targets) do
		if target then
			local ok = pcall(function()
				sg.Parent = target
			end)
			if ok and sg.Parent == target then
				return target
			end
		end
	end
	sg.Parent = playerGui
	return playerGui
end

mountScreenGui(screenGui)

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

fabBtn = makeBtn(screenGui, "BOT", Color3.fromRGB(109, 40, 217), UDim2.new(0, 48, 0, 48), UDim2.new(0, 12, 0, 80))
addCorner(fabBtn, 24)
fabBtn.Visible = false

mainFrame = Instance.new("Frame")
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

local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -14, 0, 28)
tabBar.Position = UDim2.new(0, 7, 0, 75)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabRun = makeBtn(tabBar, "CHẠY", Color3.fromRGB(2, 132, 199), UDim2.new(0.24, 0, 1, 0), UDim2.new(0, 0, 0, 0))
local tabTrf = makeBtn(tabBar, "CHUYỂN", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.253, 0, 0, 0))
local tabCfg = makeBtn(tabBar, "CÀI ĐẶT", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.506, 0, 0, 0))
local tabLog = makeBtn(tabBar, "LOG", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.76, 0, 0, 0))

local contentFrame = Instance.new("Frame")
contentFrame.Size = UDim2.new(1, -14, 1, -114)
contentFrame.Position = UDim2.new(0, 7, 0, 108)
contentFrame.BackgroundTransparency = 1
contentFrame.Parent = mainFrame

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
addStepperRow(180, "Số bước chuyển max:", function() return cfg.transferMaxCycles end, function(d)
	cfg.transferMaxCycles = math.max(9, cfg.transferMaxCycles + d * 9)
end)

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
logLbl.Text = "Sẵn sàng. Tab CHẠY để quay/lọc; Tab CHUYỂN để chuyển Stat."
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

	table.insert(cleanupConns, handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = input.Position
			startPos = target.Position
		end
	end))
	table.insert(cleanupConns, UserInputService.InputChanged:Connect(function(input)
		if dragging and target and target.Parent and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - dragStart
			if math.abs(delta.X) > 6 or math.abs(delta.Y) > 6 then moved = true end
			local nx, ny = clampPosition(target, startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y)
			target.Position = UDim2.new(0, nx, 0, ny)
		end
	end))
	table.insert(cleanupConns, UserInputService.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			if (not moved) and onTap then onTap() end
		end
	end))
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

local function cleanup()
	isRunning = false
	isTransferRunning = false
	for _, conn in ipairs(cleanupConns) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(cleanupConns)
	if screenGui and screenGui.Parent then
		pcall(function() screenGui:Destroy() end)
	end
end
_G.ACX_AutoStatReroll_Cleanup = cleanup

tabRun.MouseButton1Click:Connect(function() switchTab("RUN") end)
tabTrf.MouseButton1Click:Connect(function() switchTab("TRF") end)
tabCfg.MouseButton1Click:Connect(function() switchTab("CFG") end)
tabLog.MouseButton1Click:Connect(function() switchTab("LOG") end)

btnMin.MouseButton1Click:Connect(function()
	isCollapsed = true
	mainFrame.Visible = false
	fabBtn.Visible = true
end)

btnClose.MouseButton1Click:Connect(cleanup)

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

local function stopLoop(reason)
	isRunning = false
	btnToggleRun.Text = "BẮT ĐẦU QUAY"
	btnToggleRun.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
	if reason then
		setStatus(reason)
		addLog(reason)
	end
end

local function stopTransfer(reason)
	isTransferRunning = false
	btnToggleTransfer.Text = "BẮT ĐẦU CHUYỂN STAT"
	btnToggleTransfer.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
	if reason then
		setStatus(reason)
		addLog(reason)
	end
end

btnStepTransfer.MouseButton1Click:Connect(function()
	task.spawn(function()
		local ok, info = stepTransferOnce()
		if ok then
			if info == "fused" then transferCount = transferCount + 1 end
			setStatus("1 bước: " .. tostring(info) .. " | Chuyển: " .. transferCount)
		else
			setStatus("Lỗi chuyển: " .. tostring(info))
			addLog("Lỗi chuyển: " .. tostring(info))
		end
	end)
end)

btnToggleTransfer.MouseButton1Click:Connect(function()
	if isTransferRunning then
		stopTransfer("Đã dừng chuyển stat | Chuyển: " .. transferCount)
		return
	end
	if isRunning then stopLoop() end
	isTransferRunning = true
	transferCount = 0
	collectionFilteredOnce = false
	pickingSide = "KEEP"
	btnToggleTransfer.Text = "DỪNG CHUYỂN STAT"
	btnToggleTransfer.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
	addLog("Bắt đầu Auto Stat Transfer (Keep -> Sacrifice -> Transfer)")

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
				setStatus("Chuyển (" .. cycle .. "/" .. cfg.transferMaxCycles .. ") | Xong: " .. transferCount)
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

-- ==================== MỞ BỘ SƯU TẬP, LỌC WORTHINESS & CHỌN SLOT #1 (TAB CHẠY) ====================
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

			local btnFilter = findButtonStrict(curItems, { "filters", "bộ lọc" }, { "filters", "bộ lọc" }, nil, 20)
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

	local modalRoot = getFiltersModalRoot()
	local sf = findFiltersScrollFrame(modalRoot)

	local tbWorth = waitUntil(function()
		scrollFiltersToBottom(sf)
		local fItems = scanVisibleLabels()
		return findWorthinessTextBox(fItems, modalRoot)
	end, 2.0, 0.20)

	local filterItems = scanVisibleLabels()
	local btnAtLeast = findButtonExactInRoot(modalRoot, { "at least", "ít nhất", "tối thiểu" })
		or findButtonStrict(filterItems, { "at least", "ít nhất", "tối thiểu" }, { "at least", "ít nhất" }, nil, 16)
	if btnAtLeast and (not isFilterOptionActive(btnAtLeast)) then
		ensureVisibleInScroll(sf, btnAtLeast)
		addLog("Chọn chế độ At least")
		clickButton(btnAtLeast, cfg.clickMode)
		task.wait(0.20)
	end

	if not tbWorth then
		return false, "Không thấy ô nhập Worthiness trong Filters"
	end

	ensureVisibleInScroll(sf, tbWorth)
	setStatus("Đang điền " .. valStr .. " vào ô Worthiness...")
	addLog("Điền " .. valStr .. " vào ô Worthiness")
	fillTextBoxValue(tbWorth, valStr)
	task.wait(0.25)

	local okApply, errApply = clickApplyAndWaitClose(modalRoot)
	if not okApply then
		return false, errApply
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
		pcall(function() ownerScroll.CanvasPosition = Vector2.new(0, 0) end)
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
		if isCenterCoveredByBotUi(curSlots[1]) then
			addLog("Bot UI che Slot #1 -> chọn qua SIGNAL (" .. curSlots[1].Name .. ") [lần " .. attempt .. "]")
			clickButtonSignal(curSlots[1])
		else
			addLog("Bấm thẳng Slot #1 (" .. curSlots[1].Name .. ") [lần " .. attempt .. "]")
			clickButtonTouch(curSlots[1])
		end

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
				local btnSel = findButtonStrict(checkEnd, { "chọn", "select" }, nil, nil, 12)
				if btnSel then
					addLog("Dự phòng: bấm nút Select vì Collection chưa tự đóng")
					clickButtonSmart(btnSel)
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

	if not cfg.autoFilter then
		return true, nil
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
		local wasAuto = cfg.autoFilter
		cfg.autoFilter = true
		local ok, err = runInitialFilterAndPickFirst()
		cfg.autoFilter = wasAuto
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

-- ==================== VÒNG LẶP CHÍNH (TAB CHẠY) ====================
btnToggleRun.MouseButton1Click:Connect(function()
	if isRunning then
		stopLoop("Đã dừng thủ công | Roll: " .. rollCount)
		return
	end

	if isTransferRunning then stopTransfer() end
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
				if cfg.autoFilter then
					filterApplied = true
					addLog("Hoàn tất chuẩn bị -> bắt đầu kiểm tra unit ở Slot #1.")
				end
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

		local function doConvertAction(items, sss, sig)
			local btnConv = findConvertButton(items)
			if not btnConv then
				return handleSwitch("Không thấy nút Convert / Chuyển đổi")
			end
			lastSig = sig
			lastAct = "CONVERT"
			rollStall = 0
			local matchedStr = table.concat(sss.matchedNames, ",")
			setStatus("Ra SSS [" .. matchedStr .. "] -> Bấm Convert...")
			addLog("Ra SSS [" .. matchedStr .. "] -> Bấm Convert")
			clickButtonConvertAsync(btnConv)
			if cfg.confirmDelay > 0 then
				task.wait(math.min(cfg.confirmDelay, 0.35))
			end
			if isRunning then
				local btnConfirm = waitUntil(function()
					return findConfirmButton(scanVisibleLabels())
				end, math.max(cfg.confirmDelay + 0.6, 1.3), 0.12)
				if btnConfirm then
					setStatus("Đang bấm Confirm / Xác nhận...")
					addLog("Bấm Confirm")
					clickButtonConvertAsync(btnConfirm)
				else
					addLog("Chưa thấy nút Confirm sau khi bấm Convert.")
				end
			end
			task.wait(0.45)
			return true
		end

		local function doRollAction(items, pct, sig)
			local btnRoll, itRoll = findRerollButton(items)
			if not btnRoll then
				setStatus("Không tìm thấy nút Reroll / Quay lại!")
				task.wait(0.8)
				return true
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
			return true
		end

		while isRunning do
			local items = scanVisibleLabels()
			if not isRunning then break end

			if isStatTokenConvertPopup(items) then
				local btnConfirmToken = findConfirmButton(items)
				if btnConfirmToken then
					addLog("Popup Convert to a Stat Token? -> Bấm Confirm")
					clickButtonConvertAsync(btnConfirmToken)
					task.wait(0.45)
				else
					task.wait(0.25)
				end
			elseif hasConfirmPopup(items) then
				addLog("Phát hiện popup cảnh báo bộ lọc -> Đổi sang Slot #1.")
				if not handleSwitch("Popup cảnh báo") then break end
			elseif (not hasLoadedUnitOnStatPotential(items)) and hasNoUnitSelected(items) then
				addLog("Chưa có unit nào được chọn -> Mở chọn Slot #1.")
				if not handleSwitch("Chưa chọn unit") then break end
			else
				local pct = getWorthinessPercent(items)
				local sss = detectSSSByStatLine(items)

				if not pct then
					setStatus("Không thấy % Worthiness... | Roll: " .. rollCount)
					task.wait(0.8)
				else
					local sig = buildSignature(items, pct, sss.hasTarget)

					if sss.hasTarget then
						if lastAct == "CONVERT" and sig == lastSig then
							convertStall = convertStall + 1
							addLog("Chuyển đổi không đổi (" .. convertStall .. "/" .. cfg.maxStall .. ")")
							if convertStall >= cfg.maxStall then
								if not handleSwitch("Không chuyển đổi được nữa") then break end
							else
								if not doConvertAction(items, sss, sig) then break end
							end
						else
							if lastAct == "CONVERT" then
								unitActionCount = unitActionCount + 1
							end
							convertStall = 0
							if not doConvertAction(items, sss, sig) then break end
						end
					elseif pct < cfg.minPercent then
						if not handleSwitch(pct .. "% dưới mốc " .. cfg.minPercent .. "%") then break end
					else
						if lastAct == "ROLL" and sig == lastSig then
							rollStall = rollStall + 1
							addLog("Quay không đổi (" .. rollStall .. "/" .. cfg.maxStall .. ") | %: " .. pct .. "%")
							if rollStall >= cfg.maxStall then
								if not handleSwitch("Hết lượt hoặc không quay được nữa") then break end
							else
								if not doRollAction(items, pct, sig) then break end
							end
						else
							rollStall = 0
							if not doRollAction(items, pct, sig) then break end
						end
					end
				end
			end
		end
	end)
end)

addLog("Đã tải bản chính (đã vá Filters + Keep/Sacrifice + dò lỗi toàn bộ).")
