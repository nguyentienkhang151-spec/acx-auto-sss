-- [KHUNG BAT LOI] Hien chu "dang nap" ngay khi script bat dau chay; neu loi se hien tren man hinh + copy vao clipboard
local __function_ok = pcall(function()
	local pgx = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	local g = Instance.new("ScreenGui")
	g.Name = "ACX_LOADING"
	g.ResetOnSpawn = false
	g.DisplayOrder = 999
	local par = pgx
	if type(gethui) == "function" then local ok, h = pcall(gethui); if ok and h then par = h end end
	g.Parent = par
	local l = Instance.new("TextLabel")
	l.Size = UDim2.new(0, 220, 0, 26)
	l.Position = UDim2.new(0, 60, 0, 40)
	l.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextSize = 13
	l.Text = "v6.4 dang nap..."
	l.Parent = g
	task.delay(5, function() pcall(function() g:Destroy() end) end)
end)
local __ok, __err = xpcall(function()
--ĐÂY LÀ MỘT PHẦN MỀM TỰ ĐỘNG HOÁ KO LIÊN QUAN BẤT CỨ J ĐẾN HACK

-- AUTO STAT REROLL & TRANSFER -(Luau)
-- v6.4: GỘP CHẾ ĐỘ ĐƯỜNG DẪN (PathMode, nhẹ FPS) + giữ chế độ quét chữ làm dự phòng
-- Bản tổng hợp v6.2 (FIX QUÉT WORTHINESS ĐA CLONE + TOUCH CONVERT + FALLBACK SACRIFICE):
-- 1. Sửa dò/quét Worthiness (mở rộng getFiltersModalRoot EN/VN & scale nhỏ, quét đa nấc cuộn trong modalRoot, retry 1 lần, debug TextBox)
-- 2. Nút Convert bên tab CHẠY dùng Touch (VirtualInputManager, tự dò TOUCH/MOUSE + alt inset, dự phòng NO-TOUCH nếu thiếu VIM)
-- 3. Sửa dò nút thẻ Damage/SPA/Range bên Sacrifice (nới width/depth, chống ghi đè nil, hỗ trợ InputBegan + Touch fallback)
-- 4. Tab CHUYỂN dùng radio chọn 1 stat SSS duy nhất (DMG / SPA / RNG) -> Filters SACRIFICE chỉ bật đúng 1 ô SSS đó
-- 5. Giữ NO-TOUCH cho Filters/Reroll/Confirm/Transfer/Fuse; Touch riêng cho Collection (Slot #1 & Select), Convert và fallback dòng Sacrifice

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local UI_NAME = "ACX_AutoStatReroll_UI"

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
safeDestroyExisting(uiParent, "ACX_TouchDot")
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
	touchForSelect = true,
	touchForConvert = true, -- Dùng Touch riêng cho nút Convert (tab CHẠY)
	targetDmg = true,
	targetSpa = true,
	targetRng = true,
	-- Radio chọn 1 dòng SSS duy nhất cho tab CHUYỂN & lọc SACRIFICE
	transferDmg = false,
	transferSpa = false,
	transferRng = true,
	requireTradeable = true,
	transferMaxCycles = 90,
	transferStepDelay = 0.45,
	usePathMode = true, -- true: tìm nút theo đường dẫn (nhẹ). false: quét chữ như v6.3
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

local SLOT_EVENTS = {
	"Activated",
	"MouseButton1Click",
	"DOWN_UP",
	"InputBegan",
	"FS_Activated",
	"FS_MouseButton1Click",
}
local SELECT_EVENTS = {
	"Activated",
	"MouseButton1Click",
	"DOWN_UP",
	"InputBegan",
	"FS_Activated",
	"FS_MouseButton1Click",
	"FS_DownUp",
}
local slotEventIdx = 1

local isRunning = false
local isTransferRunning = false
local isCollapsed = false
local rollCount = 0
local switchCount = 0
local transferCount = 0
local currentFilterPhase = 2
local collectionFilteredOnce = false
-- Giữ bộ lọc riêng cho danh sách unit và kho Stat Token qua các vòng Fuse.
local transferUnitFilterApplied = false
local transferTokenFilterApplied = false
local didClearRetry = { KEEP = false, SACRIFICE = false }
local pickingSide = "KEEP" -- "KEEP" hoặc "SACRIFICE"
local detectedToggleEvent = nil
local detectedSelectEvent = nil
local logEntries = {}
local MAX_LOGS = 90
local cleanupConns = {}

local screenGui = nil
local statusLbl = nil
local logLbl = nil
local mainFrame = nil
local fabBtn = nil
local ui = {}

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
		if cur.Name == UI_NAME or cur.Name == "ACX_TouchDot" then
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

local function isHierarchyVisible(obj)
	if not obj or not obj.Parent then return false end
	if isOwnBotGui(obj) then return false end
	local cur = obj
	while cur and cur ~= playerGui and cur ~= CoreGui do
		if cur.Name == UI_NAME or cur.Name == "ACX_TouchDot" then return false end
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
		if obj:IsA("TextLabel") and obj.TextTransparency >= 0.95 then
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
	for _, raw in ipairs(getObjTexts(btn)) do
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
	for _ = 1, 10 do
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

-- Tối ưu FPS: bỏ qua cả nhánh UI đang ẩn (không duyệt con cháu) + dùng lại kết quả quét trong 0.12s.
local scanCache, scanCacheT = nil, 0

local function scanWalk(node, items)
	for _, ch in ipairs(node:GetChildren()) do
		local n = ch.Name
		if n ~= UI_NAME and n ~= "ACX_TouchDot" then
			local skip = false
			if ch:IsA("LayerCollector") then
				skip = not ch.Enabled
			elseif ch:IsA("GuiObject") then
				if not ch.Visible then
					skip = true
				elseif ch:IsA("CanvasGroup") and ch.GroupTransparency >= 0.95 then
					skip = true
				end
			end
			if not skip then
				if (ch:IsA("TextLabel") or ch:IsA("TextButton")) and ch.TextTransparency < 0.95 and isGuiVisible(ch) then
					local texts = getObjTexts(ch)
					if #texts > 0 then
						local pos = ch.AbsolutePosition
						local sz = ch.AbsoluteSize
						table.insert(items, {
							obj = ch,
							texts = texts,
							primary = texts[1],
							x = pos.X + sz.X * 0.5,
							y = pos.Y + sz.Y * 0.5,
						})
					end
				end
				scanWalk(ch, items)
			end
		end
	end
end

local function scanVisibleLabels()
	local now = os.clock()
	if scanCache and (now - scanCacheT) < 0.12 then
		return scanCache
	end
	local items = {}
	scanWalk(playerGui, items)
	scanCache, scanCacheT = items, os.clock()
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

-- ==================== NHẬN DIỆN TRẠNG THÁI NÚT LỌC ====================
local function isColorVisuallyActive(c)
	if typeof(c) ~= "Color3" then return false end
	local mx = math.max(c.R, c.G, c.B)
	local mn = math.min(c.R, c.G, c.B)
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

local function waitUntil(conditionFn, timeoutSec, stepSec)
	local deadline = os.clock() + (timeoutSec or 1.5)
	local interval = stepSec or 0.18
	while os.clock() < deadline do
		local res = conditionFn()
		if res then return res end
		task.wait(interval)
	end
	return conditionFn()
end

-- ==================== CHẾ ĐỘ NO-TOUCH ====================
local function countEventConns(btn, evName)
	if type(getconnections) ~= "function" or not btn then return 0, nil end
	local ok, conns = pcall(function()
		return getconnections(btn[evName])
	end)
	if not ok or type(conns) ~= "table" then return 0, nil end
	local valid = {}
	for _, conn in ipairs(conns) do
		if conn.Enabled ~= false then
			table.insert(valid, conn)
		end
	end
	return #valid, valid
end

local function scoreButtonConnections(btn)
	local score = 0
	if countEventConns(btn, "Activated") > 0 then score = score + 100 end
	if countEventConns(btn, "MouseButton1Click") > 0 then score = score + 80 end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		score = score + 40
	end
	if countEventConns(btn, "InputBegan") > 0 or countEventConns(btn, "InputEnded") > 0 then
		score = score + 20
	end
	return score
end

local function describeButtonConns(btn)
	if not btn then return "0" end
	local parts = {}
	if countEventConns(btn, "Activated") > 0 then table.insert(parts, "Act") end
	if countEventConns(btn, "MouseButton1Click") > 0 then table.insert(parts, "Clk") end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		table.insert(parts, "D/U")
	end
	if countEventConns(btn, "InputBegan") > 0 then table.insert(parts, "IB") end
	if countEventConns(btn, "InputEnded") > 0 then table.insert(parts, "IE") end
	return (#parts > 0) and table.concat(parts, "+") or "0"
end

local function collectButtonCandidates(targetObj, maxW, maxH)
	if not targetObj or not targetObj.Parent then return {} end
	local wLimit = math.max(maxW or 420, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.X + 2) or 0)
	local hLimit = math.max(maxH or 280, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.Y + 2) or 0)
	local targetArea = targetObj:IsA("GuiObject") and (targetObj.AbsoluteSize.X * targetObj.AbsoluteSize.Y) or 0
	local targetIsClose = targetObj:IsA("GuiButton") and isCloseLikeButton(targetObj)
	local candidates = {}
	local seen = {}

	local function isSubActionButtonName(btn)
		local n = string.lower(btn.Name)
		return string.find(n, "lock", 1, true)
			or string.find(n, "fav", 1, true)
			or string.find(n, "sell", 1, true)
			or string.find(n, "delete", 1, true)
			or string.find(n, "info", 1, true)
	end

	local function addCandidate(btn, requireMinRatio)
		if not btn or seen[btn] or (not btn:IsA("GuiButton")) then return end
		if not isHierarchyVisible(btn) then return end
		if (not targetIsClose) and (isCloseLikeButton(btn) or isSubActionButtonName(btn)) then return end
		local sz = btn.AbsoluteSize
		if sz.X < 10 or sz.Y < 10 or sz.X > wLimit or sz.Y > hLimit then return end
		local area = sz.X * sz.Y
		if requireMinRatio and targetArea > 0 and area < targetArea * 0.45 then return end
		seen[btn] = true
		table.insert(candidates, {
			btn = btn,
			score = scoreButtonConnections(btn),
			area = area,
		})
	end

	local cur = targetObj
	for _ = 1, 8 do
		if not cur or cur == playerGui or cur == CoreGui then break end
		if cur:IsA("GuiButton") then
			addCandidate(cur, false)
		end
		cur = cur.Parent
	end

	if targetObj:IsA("GuiObject") then
		for _, d in ipairs(targetObj:GetDescendants()) do
			if d:IsA("GuiButton") and not seen[d] then
				addCandidate(d, true)
			end
		end
	end

	if targetObj:IsA("GuiObject") then
		local pos = targetObj.AbsolutePosition
		local sz = targetObj.AbsoluteSize
		local cx = pos.X + sz.X * 0.5
		local cy = pos.Y + sz.Y * 0.5
		local scope = targetObj.Parent
		for _ = 1, 2 do
			if not scope or scope == playerGui or scope == CoreGui then break end
			if not scope:IsA("ScrollingFrame") then
				for _, d in ipairs(scope:GetDescendants()) do
					if d:IsA("GuiButton") and not seen[d] then
						local dp, ds = d.AbsolutePosition, d.AbsoluteSize
						if cx >= dp.X and cx <= dp.X + ds.X and cy >= dp.Y and cy <= dp.Y + ds.Y then
							addCandidate(d, false)
						end
					end
				end
			end
			scope = scope.Parent
		end
	end

	table.sort(candidates, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		local aFull = targetArea > 0 and (a.area >= targetArea * 0.70)
		local bFull = targetArea > 0 and (b.area >= targetArea * 0.70)
		if aFull ~= bFull then
			return aFull
		end
		return math.abs(a.area - targetArea) < math.abs(b.area - targetArea)
	end)

	local out = {}
	for _, c in ipairs(candidates) do
		table.insert(out, c.btn)
	end
	return out
end

local function findRealButtonNoTouch(targetObj, maxW, maxH)
	local cands = collectButtonCandidates(targetObj, maxW, maxH)
	if #cands > 0 then
		return cands[1]
	end
	return (targetObj and targetObj:IsA("GuiButton")) and targetObal low = string.lower(raw)
		for _, ew in ipairs(exactWords) do
			if low == string.lower(ew) then
				return true, raw
			end
		end
	end
	return false, nil
end

-- Tối ưu FPS: bỏ qua cả nhánh UI đang ẩn (không duyệt con cháu) + dùng lại kết quả quét trong 0.12s.
local scanCache, scanCacheT = nil, 0

local function scanWalk(node, items)
	for _, ch in ipairs(node:GetChildren()) do
		local n = ch.Name
		if n ~= UI_NAME and n ~= "ACX_TouchDot" then
			local skip = false
			if ch:IsA("LayerCollector") then
				skip = not ch.Enabled
			elseif ch:IsA("GuiObject") then
				if not ch.Visible then
					skip = true
				elseif ch:IsA("CanvasGroup") and ch.GroupTransparency >= 0.95 then
					skip = true
				end
			end
			if not skip then
				if (ch:IsA("TextLabel") or ch:IsA("TextButton")) and ch.TextTransparency < 0.95 and isGuiVisible(ch) then
					local texts = getObjTexts(ch)
					if #texts > 0 then
						local pos = ch.AbsolutePosition
						local sz = ch.AbsoluteSize
						table.insert(items, {
							obj = ch,
							texts = texts,
							primary = texts[1],
							x = pos.X + sz.X * 0.5,
							y = pos.Y + sz.Y * 0.5,
						})
					end
				end
				scanWalk(ch, items)
			end
		end
	end
end

local function scanVisibleLabels()
	local now = os.clock()
	if scanCache and (now - scanCacheT) < 0.12 then
		return scanCache
	end
	local items = {}
	scanWalk(playerGui, items)
	scanCache, scanCacheT = items, os.clock()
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

-- ==================== NHẬN DIỆN TRẠNG THÁI NÚT LỌC ====================
local function isColorVisuallyActive(c)
	if typeof(c) ~= "Color3" then return false end
	local mx = math.max(c.R, c.G, c.B)
	local mn = math.min(c.R, c.G, c.B)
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

local function waitUntil(conditionFn, timeoutSec, stepSec)
	local deadline = os.clock() + (timeoutSec or 1.5)
	local interval = stepSec or 0.18
	while os.clock() < deadline do
		local res = conditionFn()
		if res then return res end
		task.wait(interval)
	end
	return conditionFn()
end

-- ==================== CHẾ ĐỘ NO-TOUCH ====================
local function countEventConns(btn, evName)
	if type(getconnections) ~= "function" or not btn then return 0, nil end
	local ok, conns = pcall(function()
		return getconnections(btn[evName])
	end)
	if not ok or type(conns) ~= "table" then return 0, nil end
	local valid = {}
	for _, conn in ipairs(conns) do
		if conn.Enabled ~= false then
			table.insert(valid, conn)
		end
	end
	return #valid, valid
end

local function scoreButtonConnections(btn)
	local score = 0
	if countEventConns(btn, "Activated") > 0 then score = score + 100 end
	if countEventConns(btn, "MouseButton1Click") > 0 then score = score + 80 end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		score = score + 40
	end
	if countEventConns(btn, "InputBegan") > 0 or countEventConns(btn, "InputEnded") > 0 then
		score = score + 20
	end
	return score
end

local function describeButtonConns(btn)
	if not btn then return "0" end
	local parts = {}
	if countEventConns(btn, "Activated") > 0 then table.insert(parts, "Act") end
	if countEventConns(btn, "MouseButton1Click") > 0 then table.insert(parts, "Clk") end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		table.insert(parts, "D/U")
	end
	if countEventConns(btn, "InputBegan") > 0 then table.insert(parts, "IB") end
	if countEventConns(btn, "InputEnded") > 0 then table.insert(parts, "IE") end
	return (#parts > 0) and table.concat(parts, "+") or "0"
end

local function collectButtonCandidates(targetObj, maxW, maxH)
	if not targetObj or not targetObj.Parent then return {} end
	local wLimit = math.max(maxW or 420, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.X + 2) or 0)
	local hLimit = math.max(maxH or 280, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.Y + 2) or 0)
	local targetArea = targetObj:IsA("GuiObject") and (targetObj.AbsoluteSize.X * targetObj.AbsoluteSize.Y) or 0
	local targetIsClose = targetObj:IsA("GuiButton") and isCloseLikeButton(targetObj)
	local candidates = {}
	local seen = {}

	local function isSubActionButtonName(btn)
		local n = string.lower(btn.Name)
		return string.find(n, "lock", 1, true)
			or string.find(n, "fav", 1, true)
			or string.find(n, "sell", 1, true)
			or string.find(n, "delete", 1, true)
			or string.find(n, "info", 1, true)
	end

	local function addCandidate(btn, requireMinRatio)
		if not btn or seen[btn] or (not btn:IsA("GuiButton")) then return end
		if not isHierarchyVisible(btn) then return end
		if (not targetIsClose) and (isCloseLikeButton(btn) or isSubActionButtonName(btn)) then return end
		local sz = btn.AbsoluteSize
		if sz.X < 10 or sz.Y < 10 or sz.X > wLimit or sz.Y > hLimit then return end
		local area = sz.X * sz.Y
		if requireMinRatio and targetArea > 0 and area < targetArea * 0.45 then return end
		seen[btn] = true
		table.insert(candidates, {
			btn = btn,
			score = scoreButtonConnections(btn),
			area = area,
		})
	end

	local cur = targetObj
	for _ = 1, 8 do
		if not cur or cur == playerGui or cur == CoreGui then break end
		if cur:IsA("GuiButton") then
			addCandidate(cur, false)
		end
		cur = cur.Parent
	end

	if targetObj:IsA("GuiObject") then
		for _, d in ipairs(targetObj:GetDescendants()) do
			if d:IsA("GuiButton") and not seen[d] then
				addCandidate(d, true)
			end
		end
	end

	if targetObj:IsA("GuiObject") then
		local pos = targetObj.AbsolutePosition
		local sz = targetObj.AbsoluteSize
		local cx = pos.X + sz.X * 0.5
		local cy = pos.Y + sz.Y * 0.5
		local scope = targetObj.Parent
		for _ = 1, 2 do
			if not scope or scope == playerGui or scope == CoreGui then break end
			if not scope:IsA("ScrollingFrame") then
				for _, d in ipairs(scope:GetDescendants()) do
					if d:IsA("GuiButton") and not seen[d] then
						local dp, ds = d.AbsolutePosition, d.AbsoluteSize
						if cx >= dp.X and cx <= dp.X + ds.X and cy >= dp.Y and cy <= dp.Y + ds.Y then
							addCandidate(d, false)
						end
					end
				end
			end
			scope = scope.Parent
		end
	end

	table.sort(candidates, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		local aFull = targetArea > 0 and (a.area >= targetArea * 0.70)
		local bFull = targetArea > 0 and (b.area >= targetArea * 0.70)
		if aFull ~= bFull then
			return aFull
		end
		return math.abs(a.area - targetArea) < math.abs(b.area - targetArea)
	end)

	local out = {}
	for _, c in ipairs(candidates) do
		table.insert(out, c.btn)
	end
	return out
end

local function findRealButtonNoTouch(targetObj, maxW, maxH)
	local cands = collectButtonCandidates(targetObj, maxW, maxH)
	if #cands > 0 then
		return cands[1]
	end
	return (targetObj and targetObj:IsA("GuiButton")) and targetObal low = string.lower(raw)
		for _, ew in ipairs(exactWords) do
			if low == string.lower(ew) then
				return true, raw
			end
		end
	end
	return false, nil
end

-- Tối ưu FPS: bỏ qua cả nhánh UI đang ẩn (không duyệt con cháu) + dùng lại kết quả quét trong 0.12s.
local scanCache, scanCacheT = nil, 0

local function scanWalk(node, items)
	for _, ch in ipairs(node:GetChildren()) do
		local n = ch.Name
		if n ~= UI_NAME and n ~= "ACX_TouchDot" then
			local skip = false
			if ch:IsA("LayerCollector") then
				skip = not ch.Enabled
			elseif ch:IsA("GuiObject") then
				if not ch.Visible then
					skip = true
				elseif ch:IsA("CanvasGroup") and ch.GroupTransparency >= 0.95 then
					skip = true
				end
			end
			if not skip then
				if (ch:IsA("TextLabel") or ch:IsA("TextButton")) and ch.TextTransparency < 0.95 and isGuiVisible(ch) then
					local texts = getObjTexts(ch)
					if #texts > 0 then
						local pos = ch.AbsolutePosition
						local sz = ch.AbsoluteSize
						table.insert(items, {
							obj = ch,
							texts = texts,
							primary = texts[1],
							x = pos.X + sz.X * 0.5,
							y = pos.Y + sz.Y * 0.5,
						})
					end
				end
				scanWalk(ch, items)
			end
		end
	end
end

local function scanVisibleLabels()
	local now = os.clock()
	if scanCache and (now - scanCacheT) < 0.12 then
		return scanCache
	end
	local items = {}
	scanWalk(playerGui, items)
	scanCache, scanCacheT = items, os.clock()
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

-- ==================== NHẬN DIỆN TRẠNG THÁI NÚT LỌC ====================
local function isColorVisuallyActive(c)
	if typeof(c) ~= "Color3" then return false end
	local mx = math.max(c.R, c.G, c.B)
	local mn = math.min(c.R, c.G, c.B)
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

local function waitUntil(conditionFn, timeoutSec, stepSec)
	local deadline = os.clock() + (timeoutSec or 1.5)
	local interval = stepSec or 0.18
	while os.clock() < deadline do
		local res = conditionFn()
		if res then return res end
		task.wait(interval)
	end
	return conditionFn()
end

-- ==================== CHẾ ĐỘ NO-TOUCH ====================
local function countEventConns(btn, evName)
	if type(getconnections) ~= "function" or not btn then return 0, nil end
	local ok, conns = pcall(function()
		return getconnections(btn[evName])
	end)
	if not ok or type(conns) ~= "table" then return 0, nil end
	local valid = {}
	for _, conn in ipairs(conns) do
		if conn.Enabled ~= false then
			table.insert(valid, conn)
		end
	end
	return #valid, valid
end

local function scoreButtonConnections(btn)
	local score = 0
	if countEventConns(btn, "Activated") > 0 then score = score + 100 end
	if countEventConns(btn, "MouseButton1Click") > 0 then score = score + 80 end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		score = score + 40
	end
	if countEventConns(btn, "InputBegan") > 0 or countEventConns(btn, "InputEnded") > 0 then
		score = score + 20
	end
	return score
end

local function describeButtonConns(btn)
	if not btn then return "0" end
	local parts = {}
	if countEventConns(btn, "Activated") > 0 then table.insert(parts, "Act") end
	if countEventConns(btn, "MouseButton1Click") > 0 then table.insert(parts, "Clk") end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		table.insert(parts, "D/U")
	end
	if countEventConns(btn, "InputBegan") > 0 then table.insert(parts, "IB") end
	if countEventConns(btn, "InputEnded") > 0 then table.insert(parts, "IE") end
	return (#parts > 0) and table.concat(parts, "+") or "0"
end

local function collectButtonCandidates(targetObj, maxW, maxH)
	if not targetObj or not targetObj.Parent then return {} end
	local wLimit = math.max(maxW or 420, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.X + 2) or 0)
	local hLimit = math.max(maxH or 280, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.Y + 2) or 0)
	local targetArea = targetObj:IsA("GuiObject") and (targetObj.AbsoluteSize.X * targetObj.AbsoluteSize.Y) or 0
	local targetIsClose = targetObj:IsA("GuiButton") and isCloseLikeButton(targetObj)
	local candidates = {}
	local seen = {}

	local function isSubActionButtonName(btn)
		local n = string.lower(btn.Name)
		return string.find(n, "lock", 1, true)
			or string.find(n, "fav", 1, true)
			or string.find(n, "sell", 1, true)
			or string.find(n, "delete", 1, true)
			or string.find(n, "info", 1, true)
	end

	local function addCandidate(btn, requireMinRatio)
		if not btn or seen[btn] or (not btn:IsA("GuiButton")) then return end
		if not isHierarchyVisible(btn) then return end
		if (not targetIsClose) and (isCloseLikeButton(btn) or isSubActionButtonName(btn)) then return end
		local sz = btn.AbsoluteSize
		if sz.X < 10 or sz.Y < 10 or sz.X > wLimit or sz.Y > hLimit then return end
		local area = sz.X * sz.Y
		if requireMinRatio and targetArea > 0 and area < targetArea * 0.45 then return end
		seen[btn] = true
		table.insert(candidates, {
			btn = btn,
			score = scoreButtonConnections(btn),
			area = area,
		})
	end

	local cur = targetObj
	for _ = 1, 8 do
		if not cur or cur == playerGui or cur == CoreGui then break end
		if cur:IsA("GuiButton") then
			addCandidate(cur, false)
		end
		cur = cur.Parent
	end

	if targetObj:IsA("GuiObject") then
		for _, d in ipairs(targetObj:GetDescendants()) do
			if d:IsA("GuiButton") and not seen[d] then
				addCandidate(d, true)
			end
		end
	end

	if targetObj:IsA("GuiObject") then
		local pos = targetObj.AbsolutePosition
		local sz = targetObj.AbsoluteSize
		local cx = pos.X + sz.X * 0.5
		local cy = pos.Y + sz.Y * 0.5
		local scope = targetObj.Parent
		for _ = 1, 2 do
			if not scope or scope == playerGui or scope == CoreGui then break end
			if not scope:IsA("ScrollingFrame") then
				for _, d in ipairs(scope:GetDescendants()) do
					if d:IsA("GuiButton") and not seen[d] then
						local dp, ds = d.AbsolutePosition, d.AbsoluteSize
						if cx >= dp.X and cx <= dp.X + ds.X and cy >= dp.Y and cy <= dp.Y + ds.Y then
							addCandidate(d, false)
						end
					end
				end
			end
			scope = scope.Parent
		end
	end

	table.sort(candidates, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		local aFull = targetArea > 0 and (a.area >= targetArea * 0.70)
		local bFull = targetArea > 0 and (b.area >= targetArea * 0.70)
		if aFull ~= bFull then
			return aFull
		end
		return math.abs(a.area - targetArea) < math.abs(b.area - targetArea)
	end)

	local out = {}
	for _, c in ipairs(candidates) do
		table.insert(out, c.btn)
	end
	return out
end

local function findRealButtonNoTouch(targetObj, maxW, maxH)
	local cands = collectButtonCandidates(targetObj, maxW, maxH)
	if #cands > 0 then
		return cands[1]
	end
	return (targetObj and targetObj:IsA("GuiButton")) and targetObal low = string.lower(raw)
		for _, ew in ipairs(exactWords) do
			if low == string.lower(ew) then
				return true, raw
			end
		end
	end
	return false, nil
end

-- Tối ưu FPS: bỏ qua cả nhánh UI đang ẩn (không duyệt con cháu) + dùng lại kết quả quét trong 0.12s.
local scanCache, scanCacheT = nil, 0

local function scanWalk(node, items)
	for _, ch in ipairs(node:GetChildren()) do
		local n = ch.Name
		if n ~= UI_NAME and n ~= "ACX_TouchDot" then
			local skip = false
			if ch:IsA("LayerCollector") then
				skip = not ch.Enabled
			elseif ch:IsA("GuiObject") then
				if not ch.Visible then
					skip = true
				elseif ch:IsA("CanvasGroup") and ch.GroupTransparency >= 0.95 then
					skip = true
				end
			end
			if not skip then
				if (ch:IsA("TextLabel") or ch:IsA("TextButton")) and ch.TextTransparency < 0.95 and isGuiVisible(ch) then
					local texts = getObjTexts(ch)
					if #texts > 0 then
						local pos = ch.AbsolutePosition
						local sz = ch.AbsoluteSize
						table.insert(items, {
							obj = ch,
							texts = texts,
							primary = texts[1],
							x = pos.X + sz.X * 0.5,
							y = pos.Y + sz.Y * 0.5,
						})
					end
				end
				scanWalk(ch, items)
			end
		end
	end
end

local function scanVisibleLabels()
	local now = os.clock()
	if scanCache and (now - scanCacheT) < 0.12 then
		return scanCache
	end
	local items = {}
	scanWalk(playerGui, items)
	scanCache, scanCacheT = items, os.clock()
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

-- ==================== NHẬN DIỆN TRẠNG THÁI NÚT LỌC ====================
local function isColorVisuallyActive(c)
	if typeof(c) ~= "Color3" then return false end
	local mx = math.max(c.R, c.G, c.B)
	local mn = math.min(c.R, c.G, c.B)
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

local function waitUntil(conditionFn, timeoutSec, stepSec)
	local deadline = os.clock() + (timeoutSec or 1.5)
	local interval = stepSec or 0.18
	while os.clock() < deadline do
		local res = conditionFn()
		if res then return res end
		task.wait(interval)
	end
	return conditionFn()
end

-- ==================== CHẾ ĐỘ NO-TOUCH ====================
local function countEventConns(btn, evName)
	if type(getconnections) ~= "function" or not btn then return 0, nil end
	local ok, conns = pcall(function()
		return getconnections(btn[evName])
	end)
	if not ok or type(conns) ~= "table" then return 0, nil end
	local valid = {}
	for _, conn in ipairs(conns) do
		if conn.Enabled ~= false then
			table.insert(valid, conn)
		end
	end
	return #valid, valid
end

local function scoreButtonConnections(btn)
	local score = 0
	if countEventConns(btn, "Activated") > 0 then score = score + 100 end
	if countEventConns(btn, "MouseButton1Click") > 0 then score = score + 80 end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		score = score + 40
	end
	if countEventConns(btn, "InputBegan") > 0 or countEventConns(btn, "InputEnded") > 0 then
		score = score + 20
	end
	return score
end

local function describeButtonConns(btn)
	if not btn then return "0" end
	local parts = {}
	if countEventConns(btn, "Activated") > 0 then table.insert(parts, "Act") end
	if countEventConns(btn, "MouseButton1Click") > 0 then table.insert(parts, "Clk") end
	if countEventConns(btn, "MouseButton1Down") > 0 or countEventConns(btn, "MouseButton1Up") > 0 then
		table.insert(parts, "D/U")
	end
	if countEventConns(btn, "InputBegan") > 0 then table.insert(parts, "IB") end
	if countEventConns(btn, "InputEnded") > 0 then table.insert(parts, "IE") end
	return (#parts > 0) and table.concat(parts, "+") or "0"
end

local function collectButtonCandidates(targetObj, maxW, maxH)
	if not targetObj or not targetObj.Parent then return {} end
	local wLimit = math.max(maxW or 420, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.X + 2) or 0)
	local hLimit = math.max(maxH or 280, (targetObj:IsA("GuiButton") and targetObj.AbsoluteSize.Y + 2) or 0)
	local targetArea = targetObj:IsA("GuiObject") and (targetObj.AbsoluteSize.X * targetObj.AbsoluteSize.Y) or 0
	local targetIsClose = targetObj:IsA("GuiButton") and isCloseLikeButton(targetObj)
	local candidates = {}
	local seen = {}

	local function isSubActionButtonName(btn)
		local n = string.lower(btn.Name)
		return string.find(n, "lock", 1, true)
			or string.find(n, "fav", 1, true)
			or string.find(n, "sell", 1, true)
			or string.find(n, "delete", 1, true)
			or string.find(n, "info", 1, true)
	end

	local function addCandidate(btn, requireMinRatio)
		if not btn or seen[btn] or (not btn:IsA("GuiButton")) then return end
		if not isHierarchyVisible(btn) then return end
		if (not targetIsClose) and (isCloseLikeButton(btn) or isSubActionButtonName(btn)) then return end
		local sz = btn.AbsoluteSize
		if sz.X < 10 or sz.Y < 10 or sz.X > wLimit or sz.Y > hLimit then return end
		local area = sz.X * sz.Y
		if requireMinRatio and targetArea > 0 and area < targetArea * 0.45 then return end
		seen[btn] = true
		table.insert(candidates, {
			btn = btn,
			score = scoreButtonConnections(btn),
			area = area,
		})
	end

	local cur = targetObj
	for _ = 1, 8 do
		if not cur or cur == playerGui or cur == CoreGui then break end
		if cur:IsA("GuiButton") then
			addCandidate(cur, false)
		end
		cur = cur.Parent
	end

	if targetObj:IsA("GuiObject") then
		for _, d in ipairs(targetObj:GetDescendants()) do
			if d:IsA("GuiButton") and not seen[d] then
				addCandidate(d, true)
			end
		end
	end

	if targetObj:IsA("GuiObject") then
		local pos = targetObj.AbsolutePosition
		local sz = targetObj.AbsoluteSize
		local cx = pos.X + sz.X * 0.5
		local cy = pos.Y + sz.Y * 0.5
		local scope = targetObj.Parent
		for _ = 1, 2 do
			if not scope or scope == playerGui or scope == CoreGui then break end
			if not scope:IsA("ScrollingFrame") then
				for _, d in ipairs(scope:GetDescendants()) do
					if d:IsA("GuiButton") and not seen[d] then
						local dp, ds = d.AbsolutePosition, d.AbsoluteSize
						if cx >= dp.X and cx <= dp.X + ds.X and cy >= dp.Y and cy <= dp.Y + ds.Y then
							addCandidate(d, false)
						end
					end
				end
			end
			scope = scope.Parent
		end
	end

	table.sort(candidates, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		local aFull = targetArea > 0 and (a.area >= targetArea * 0.70)
		local bFull = targetArea > 0 and (b.area >= targetArea * 0.70)
		if aFull ~= bFull then
			return aFull
		end
		return math.abs(a.area - targetArea) < math.abs(b.area - targetArea)
	end)

	local out = {}
	for _, c in ipairs(candidates) do
		table.insert(out, c.btn)
	end
	return out
end

local function findRealButtonNoTouch(targetObj, maxW, maxH)
	local cands = collectButtonCandidates(targetObj, maxW, maxH)
	if #cands > 0 then
		return cands[1]
	end
	return (targetObj and targetObj:IsA("GuiButton")) and targetObj or nil
end

local function logSlotStructure(slotObj)
	if not slotObj then return end
	local lines = {}
	table.insert(lines, string.format("Gốc: %s(%s) %dx%d conn=%s",
		slotObj.Name,
		slotObj.ClassName,
		math.floor(slotObj.AbsoluteSize.X),
		math.floor(slotObj.AbsoluteSize.Y),
		describeButtonConns(slotObj)
	))
	local cur = slotObj.Parent
	for _ = 1, 5 do
		if not cur or cur == playerGui or cur == CoreGui then break end
		if cur:IsA("GuiObject") then
			table.insert(lines, string.format("  ^ %s(%s) %dx%d c=%s",
				cur.Name,
				cur.ClassName,
				math.floor(cur.AbsoluteSize.X),
				math.floor(cur.AbsoluteSize.Y),
				describeButtonConns(cur)
			))
		end
		cur = cur.Parent
	end
	addLog(table.concat(lines, " | "))
end

local function fireEventConns(btn, evName, seenFn, extraArg1, extraArg2)
	local n, conns = countEventConns(btn, evName)
	if n == 0 or not conns then return false end
	local fired = false
	for _, conn in ipairs(conns) do
		local fn = conn.Function
		if (not fn) or (not seenFn[fn]) then
			if fn then seenFn[fn] = true end
			task.spawn(function()
				local ok, err
				if extraArg1 ~= nil then
					ok, err = pcall(function() conn:Fire(extraArg1, extraArg2) end)
					if not ok then
						ok, err = pcall(function() conn:Fire() end)
					end
				else
					ok, err = pcall(function() conn:Fire() end)
					if not ok then
						local errStr = string.lower(tostring(err))
						if string.find(errStr, "nil", 1, true) or string.find(errStr, "input", 1, true) then
							local pos = Vector3.new(
								btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5,
								btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5,
								0
							)
							local fakeIn = {
								UserInputType = Enum.UserInputType.MouseButton1,
								UserInputState = Enum.UserInputState.Begin,
								KeyCode = Enum.KeyCode.Unknown,
								Position = pos,
								Delta = Vector3.zero,
							}
							ok, err = pcall(function() conn:Fire(fakeIn, 1) end)
						end
					end
				end
				if not ok and type(fn) == "function" then
					if extraArg1 ~= nil then
						ok, err = pcall(fn, extraArg1, extraArg2)
					else
						ok, err = pcall(fn)
					end
				end
				if not ok and err ~= nil then
					addLog("ERR " .. evName .. "(" .. btn.Name .. "): " .. string.sub(tostring(err), 1, 90))
				end
			end)
			fired = true
		end
	end
	return fired
end

local function fireButtonNoTouch(btn, preferredEvent, skipFiresignal, forceFiresignal)
	local realBtn = findRealButtonNoTouch(btn, 680, 280)
	if not realBtn or not realBtn.Parent then
		return false, "không tìm thấy GuiButton thật"
	end

	local cx = math.floor(realBtn.AbsolutePosition.X + realBtn.AbsoluteSize.X * 0.5)
	local cy = math.floor(realBtn.AbsolutePosition.Y + realBtn.AbsoluteSize.Y * 0.5)
	local seenFn = {}

	if (not forceFiresignal) and type(getconnections) == "function" then
		if preferredEvent then
			if preferredEvent == "DOWN_UP" then
				local okD = fireEventConns(realBtn, "MouseButton1Down", seenFn, cx, cy)
				task.wait(0.03)
				local okU = fireEventConns(realBtn, "MouseButton1Up", seenFn, cx, cy)
				if okD or okU then return true, "Down+Up" end
			else
				if fireEventConns(realBtn, preferredEvent, seenFn) then
					return true, preferredEvent
				end
			end
		else
			if fireEventConns(realBtn, "Activated", seenFn) then
				return true, "Activated"
			end
			if fireEventConns(realBtn, "MouseButton1Click", seenFn) then
				return true, "MouseButton1Click"
			end
			if fireEventConns(realBtn, "MouseButton1Down", seenFn, cx, cy) then
				task.wait(0.03)
				fireEventConns(realBtn, "MouseButton1Up", seenFn, cx, cy)
				return true, "Down+Up"
			end
			if fireEventConns(realBtn, "MouseButton1Up", seenFn, cx, cy) then
				return true, "MouseButton1Up"
			end
		end
	end

	if (not skipFiresignal) and type(firesignal) == "function" then
		local ev = preferredEvent or "Activated"
		if ev == "DOWN_UP" then
			local okD, sigD = pcall(function() return realBtn.MouseButton1Down end)
			local okU, sigU = pcall(function() return realBtn.MouseButton1Up end)
			if (okD and sigD) or (okU and sigU) then
				task.spawn(function()
					if okD and sigD then pcall(function() firesignal(sigD, cx, cy) end) end
					task.wait(0.03)
					if okU and sigU then pcall(function() firesignal(sigU, cx, cy) end) end
				end)
				return true, "firesignal:Down+Up"
			end
		else
			local okSigObj, sigObj = pcall(function() return realBtn[ev] end)
			if okSigObj and sigObj then
				task.spawn(function()
					local okF, errF = pcall(function() firesignal(sigObj) end)
					if not okF and errF ~= nil then
						addLog("ERR FS:" .. ev .. "(" .. realBtn.Name .. "): " .. string.sub(tostring(errF), 1, 90))
					end
				end)
				return true, "firesignal:" .. ev
			end
		end
	end

	return false, "không có listener (getconnections/firesignal)"
end

local function fireInputBeganFallback(obj)
	if type(getconnections) ~= "function" or not obj then return false end
	local pos = Vector3.new(
		obj.AbsolutePosition.X + obj.AbsoluteSize.X * 0.5,
		obj.AbsolutePosition.Y + obj.AbsoluteSize.Y * 0.5,
		0
	)
	local fakeBegin = {
		UserInputType = Enum.UserInputType.MouseButton1,
		UserInputState = Enum.UserInputState.Begin,
		KeyCode = Enum.KeyCode.Unknown,
		Position = pos,
		Delta = Vector3.zero,
	}
	local fakeEnd = {
		UserInputType = Enum.UserInputType.MouseButton1,
		UserInputState = Enum.UserInputState.End,
		KeyCode = Enum.KeyCode.Unknown,
		Position = pos,
		Delta = Vector3.zero,
	}
	local fired = false
	local cur = obj
	for _ = 1, 6 do
		if not cur or cur == playerGui or cur == CoreGui then break end
		local okB, connsB = pcall(function() return getconnections(cur.InputBegan) end)
		if okB and type(connsB) == "table" and #connsB > 0 then
			for _, conn in ipairs(connsB) do
				if conn.Enabled ~= false then
					task.spawn(function()
						local okF, errF = pcall(function() conn:Fire(fakeBegin, false) end)
						if not okF and type(conn.Function) == "function" then
							okF, errF = pcall(conn.Function, fakeBegin, false)
						end
						if not okF and errF ~= nil then
							addLog("ERR IB(" .. cur.Name .. "): " .. string.sub(tostring(errF), 1, 90))
						end
					end)
					fired = true
				end
			end
		end
		if fired then
			task.wait(0.04)
			local okE, connsE = pcall(function() return getconnections(cur.InputEnded) end)
			if okE and type(connsE) == "table" then
				for _, conn in ipairs(connsE) do
					if conn.Enabled ~= false then
						task.spawn(function()
							local okF = pcall(function() conn:Fire(fakeEnd, false) end)
							if not okF and type(conn.Function) == "function" then
								pcall(conn.Function, fakeEnd, false)
							end
						end)
					end
				end
			end
			break
		end
		cur = cur.Parent
	end
	return fired
end

local function clickSlotNoTouch(slotBtn, preferredSlotEv)
	if not slotBtn or not slotBtn.Parent then
		return false, "slot nil"
	end
	local realBtn = findRealButtonNoTouch(slotBtn, 360, 360) or slotBtn
	addLog(string.format("Slot #1 đích: %s | conn=%s | %dx%d",
		realBtn.Name,
		describeButtonConns(realBtn),
		math.floor(realBtn.AbsoluteSize.X),
		math.floor(realBtn.AbsoluteSize.Y)
	))

	local pref = preferredSlotEv or "Activated"

	if pref == "InputBegan" then
		if fireInputBeganFallback(slotBtn) then
			return true, "InputBegan"
		end
	elseif pref == "FS_Activated" then
		local okSig, infoSig = fireButtonNoTouch(realBtn, "Activated", false, true)
		if okSig then return true, infoSig end
	elseif pref == "FS_MouseButton1Click" then
		local okSig, infoSig = fireButtonNoTouch(realBtn, "MouseButton1Click", false, true)
		if okSig then return true, infoSig end
	else
		local okPref, infoPref = fireButtonNoTouch(realBtn, pref, true, false)
		if okPref then return true, infoPref end
	end

	for _, ev in ipairs({ "Activated", "MouseButton1Click", "DOWN_UP" }) do
		if ev ~= pref then
			local ok = fireButtonNoTouch(realBtn, ev, true, false)
			if ok then return true, ev end
		end
	end

	if pref ~= "InputBegan" and fireInputBeganFallback(slotBtn) then
		return true, "InputBegan"
	end

	local okSig, infoSig = fireButtonNoTouch(realBtn, "Activated", false, true)
	return okSig, infoSig
end

local function toggleFilterNoTouch(btn, wantOn, getStateFn)
	if not btn then return false end
	if getStateFn() == wantOn then return true end

	local evOrder = { "Activated", "MouseButton1Click", "DOWN_UP" }
	if detectedToggleEvent then
		local sorted = { detectedToggleEvent }
		for _, e in ipairs(evOrder) do
			if e ~= detectedToggleEvent then
				table.insert(sorted, e)
			end
		end
		evOrder = sorted
	end

	local realBtn = findRealButtonNoTouch(btn)
	if not realBtn then return false end

	if type(getconnections) == "function" then
		for _, ev in ipairs(evOrder) do
			local hasListener = false
			if ev == "DOWN_UP" then
				hasListener = (countEventConns(realBtn, "MouseButton1Down") > 0)
					or (countEventConns(realBtn, "MouseButton1Up") > 0)
			else
				hasListener = (countEventConns(realBtn, ev) > 0)
			end

			if hasListener then
				fireButtonNoTouch(realBtn, ev, true, false)
				local changed = waitUntil(function()
					return getStateFn() == wantOn
				end, 0.28, 0.05)
				if changed then
					detectedToggleEvent = ev
					return true
				end
			end
		end
	end

	if type(firesignal) == "function" then
		for _, ev in ipairs(evOrder) do
			fireButtonNoTouch(realBtn, ev, false, true)
			local changed = waitUntil(function()
				return getStateFn() == wantOn
			end, 0.26, 0.05)
			if changed then
				detectedToggleEvent = ev
				return true
			end
		end
	end

	return getStateFn() == wantOn
end

local function clickNoTouch(btn, preferredEvent)
	local ok, info = fireButtonNoTouch(btn, preferredEvent)
	if not ok then
		addLog("NO-TOUCH lỗi (" .. (btn and btn.Name or "nil") .. "): " .. tostring(info))
	end
	return ok
end

local function clickNoTouchAsync(btn, preferredEvent)
	if not btn or not btn.Parent then return false end
	task.spawn(function()
		clickNoTouch(btn, preferredEvent)
	end)
	return true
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
	local contentH = math.max(sf.AbsoluteCanvasSize.Y, sf.CanvasSize.Y.Offset)
	local maxY = math.max(0, contentH - sf.AbsoluteSize.Y)
	if maxY <= 0 then return end
	pcall(function()
		sf.CanvasPosition = Vector2.new(sf.CanvasPosition.X, math.clamp(sf.CanvasPosition.Y + deltaY, 0, maxY))
	end)
	task.wait(0.16)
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

-- ==================== LOGIC ĐỌC CHỈ SỐ (ĐÃ TỐI ƯU ĐA CLONE) ====================
local function getWorthinessPercent(items)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local maxDy = math.max(120, vp.Y * 0.22)

	local anchorY = nil
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "giá trị xứng đáng", "độ xứng đáng", "xứng đáng", "worthiness" }) then
			anchorY = it.y
			break
		end
	end

	local candidates = {}
	for _, it in ipairs(items) do
		local isChanceLabel = textMatchesAny(it.texts, { "chance", "odds", "rate", "tỉ lệ", "tỷ lệ", "luck" })
		if not isChanceLabel then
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
	end

	if #candidates == 0 then return nil end

	if anchorY then
		local bestVal, minDy = nil, 99999
		for _, c in ipairs(candidates) do
			local dy = math.abs(c.y - anchorY)
			if dy <= maxDy and dy < minDy then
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
		if textMatchesAny(it.texts, { "convert to a stat token" }) then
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

-- ==================== NHẬN DIỆN POPUP FILTERS & MÀN HÌNH (ĐÃ MỞ RỘNG EN/VN) ====================
local function getFiltersModalRoot()
	for _, inst in ipairs(playerGui:GetDescendants()) do
		if (inst:IsA("TextButton") or inst:IsA("TextLabel")) and isGuiVisible(inst) and inst.TextTransparency < 0.95 then
			if textMatchesExact(getObjTexts(inst), { "apply", "áp dụng", "ap dung" }) then
				local p = inst.Parent
				for _ = 1, 12 do
					if not p or p == playerGui or p == CoreGui then break end
					if p:IsA("GuiObject") and p.Visible and p.AbsoluteSize.X >= 200 and p.AbsoluteSize.Y >= 140 then
						if not (p:IsA("CanvasGroup") and p.GroupTransparency >= 0.95) then
							local hasClear, hasSection, hasScroll, hasBox = false, false, false, false
							for _, d in ipairs(p:GetDescendants()) do
								if d:IsA("ScrollingFrame") and d.Visible then
									hasScroll = true
								elseif d:IsA("TextBox") and d.Visible then
									hasBox = true
								elseif (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
									local t = cleanLower(d.Text)
									if t == "clear" or t == "reset" or t == "xóa" or t == "xoá" or t == "đặt lại" then
										hasClear = true
									end
									if string.find(t, "trading", 1, true)
										or string.find(t, "giao dịch", 1, true)
										or string.find(t, "stat grades", 1, true)
										or string.find(t, "hạng chỉ số", 1, true)
										or string.find(t, "cấp chỉ số", 1, true)
										or t == "rarity"
										or string.find(t, "độ hiếm", 1, true)
										or string.find(t, "worthiness", 1, true)
										or string.find(t, "xứng đáng", 1, true)
										or string.find(t, "at least", 1, true)
										or string.find(t, "ít nhất", 1, true)
										or string.find(t, "tối thiểu", 1, true)
										or string.find(t, "stat %", 1, true)
										or string.find(t, "tỉ lệ chỉ số", 1, true)
										or string.find(t, "tỷ lệ chỉ số", 1, true)
										or t == "status"
										or string.find(t, "trạng thái", 1, true) then
										hasSection = true
									end
								end
							end
							if hasClear and (hasSection or (hasScroll and hasBox)) then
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
			if textMatchesExact(it.texts, { "apply", "áp dụng", "ap dung" }) then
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
	return vp.X * 0.50, sacHeader and sacHeader.y or nil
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

	for _, it in ipairs(items) do
		local inSide = isRight and (it.x >= midX) or (it.x < midX)
		local notTopRightClose = not (it.x > vp.X * 0.85 and it.y < vp.Y * 0.30)
		if inSide and notTopRightClose and it.y >= 100 and it.y <= vp.Y * 0.78 and textMatchesExact(it.texts, { "+" }) then
			local btn = findEnclosingButton(it.obj, it.x, it.y, 240, 240)
			if btn and (not isCloseLikeButton(btn)) then
				return btn, true
			end
			return it.obj, true
		end
	end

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
				and sz.X >= 36 and sz.Y >= 36 and sz.X <= 240 and sz.Y <= 240 then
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

	local realBtn = findRealButtonNoTouch(btn, 240, 240)
	if (not realBtn) or isCloseLikeButton(realBtn) then
		addLog("Chặn mở " .. side .. ": không dò được GuiButton an toàn cho '" .. btn.Name .. "'")
		return false
	end

	if (not isExactPlus) and scoreButtonConnections(realBtn) == 0 then
		addLog("Chặn mở " .. side .. ": nút đoán '" .. realBtn.Name .. "' không có listener.")
		return false
	end

	local ok, evUsed = fireButtonNoTouch(realBtn)
	if ok then
		pickingSide = side
		addLog("Đã mở kho " .. side .. " [" .. tostring(evUsed) .. "] (" .. realBtn.Name .. ")")
		return true
	end

	addLog("Chặn mở " .. side .. ": không kích hoạt được '" .. realBtn.Name .. "' (" .. tostring(evUsed) .. ")")
	return false
end

-- Mốc thời gian vừa bấm Transfer; dùng để nhận popup Fuse theo cấu trúc (không cần đọc chữ).
local lastTransferClickAt = 0

-- Tìm cặp 2 nút nằm ngang cạnh nhau, giữa màn hình, cùng cỡ (Fuse bên trái / Cancel bên phải). Trả về nút trái.
local function findFusePairLeftButton()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local list = {}
	for _, b in ipairs(playerGui:GetDescendants()) do
		if b:IsA("GuiButton") and isGuiVisible(b) then
			local sz, pos = b.AbsoluteSize, b.AbsolutePosition
			local cx = pos.X + sz.X * 0.5
			local cy = pos.Y + sz.Y * 0.5
			if sz.X >= 60 and sz.X <= 420 and sz.Y >= 24 and sz.Y <= 130
				and cx >= vp.X * 0.20 and cx <= vp.X * 0.80
				and cy >= vp.Y * 0.25 and cy <= vp.Y * 0.85 then
				table.insert(list, { btn = b, cx = cx, cy = cy, w = sz.X, h = sz.Y })
			end
		end
	end
	local best, bestScore = nil, math.huge
	for _, a in ipairs(list) do
		for _, c in ipairs(list) do
			if c.cx > a.cx and (c.cx - a.cx) <= a.w * 2.6 and (c.cx - a.cx) >= a.w * 0.8
				and math.abs(c.cy - a.cy) <= 12
				and math.abs(c.w - a.w) <= a.w * 0.2 and math.abs(c.h - a.h) <= a.h * 0.2 then
				local score = math.abs((a.cx + c.cx) * 0.5 - vp.X * 0.5)
				if score < bestScore then
					bestScore = score
					best = a.btn
				end
			end
		end
	end
	return best
end

-- Tìm popup Fuse theo cấu trúc của game: NotificationCenter/.../Content/Buttons/Yes (Fuse) + No (Cancel).
-- Tên Prompt_N có thể đổi nên không gắn cứng; xác nhận bằng tiêu đề "...Fusion" trong cùng Content.
local function findFusePrompt()
	local nc = playerGui:FindFirstChild("NotificationCenter")
	if not nc then return nil, nil end
	for _, d in ipairs(nc:GetDescendants()) do
		if d.Name == "Yes" and d:IsA("GuiButton") and d.Parent and d.Parent.Name == "Buttons" and isGuiVisible(d) then
			local content = d.Parent.Parent
			local titleObj = content and content:FindFirstChild("Title", true)
			local ttl = (titleObj and titleObj:IsA("TextLabel")) and cleanLower(titleObj.Text) or ""
			if string.find(ttl, "fusion", 1, true) then
				return d, d.Parent:FindFirstChild("No")
			end
		end
	end
	return nil, nil
end

local function hasConfirmFusionPopup(items)
	if findFusePrompt() then return true end
	if isStatTokenConvertPopup(items) then return false end
	for _, it in ipairs(items) do
		if textMatchesAny(it.texts, { "confirm stat fusion", "transfer these stats", "confirm transfer" }) then
			return true
		end
	end
	if lastTransferClickAt > 0 and (os.clock() - lastTransferClickAt) < 25 and findFusePairLeftButton() then
		return true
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
	end, 1.4, 0.18)
end

-- ==================== MODULE TOUCH RIÊNG CHO COLLECTION, CONVERT & FALLBACK ====================
local Touch = {
	id = 100,
	detected = nil, -- { mode = "MOUSE"|"TOUCH", alt = false }
	needSlotFirst = false,
	slotTryIdx = 1,
	vim = nil,
}

local SLOT_TOUCH_MODES = {
	{ mode = "MOUSE", alt = false },
	{ mode = "TOUCH", alt = false },
	{ mode = "MOUSE", alt = true },
	{ mode = "TOUCH", alt = true },
}

local CONVERT_TOUCH_MODES = {
	{ mode = "TOUCH", alt = false },
	{ mode = "MOUSE", alt = false },
	{ mode = "TOUCH", alt = true },
	{ mode = "MOUSE", alt = true },
}

function Touch.getVim()
	if Touch.vim then return Touch.vim end
	local ok, svc = pcall(function()
		return game:GetService("VirtualInputManager")
	end)
	if ok and svc then
		Touch.vim = svc
		return svc
	end
	return nil
end

function Touch.showDot(x, y, isAlt)
	task.spawn(function()
		local ok, dg = pcall(function()
			local g = Instance.new("ScreenGui")
			g.Name = "ACX_TouchDot"
			g.IgnoreGuiInset = true
			g.DisplayOrder = 999999
			g.ResetOnSpawn = false
			pcall(function() g.ScreenInsets = Enum.ScreenInsets.None end)
			g.Parent = uiParent or playerGui

			local dot = Instance.new("Frame")
			dot.Size = UDim2.new(0, 12, 0, 12)
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.Position = UDim2.new(0, math.floor(x), 0, math.floor(y))
			dot.BackgroundColor3 = isAlt and Color3.fromRGB(250, 204, 21) or Color3.fromRGB(239, 68, 68)
			dot.BorderSizePixel = 0
			dot.Active = false
			dot.Selectable = false
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(1, 0)
			c.Parent = dot
			dot.Parent = g
			return g
		end)
		if ok and dg then
			task.wait(0.45)
			pcall(function() dg:Destroy() end)
		end
	end)
end

function Touch.getCoords(obj)
	if not obj or not obj.Parent then return nil, nil end
	local pos = obj.AbsolutePosition
	local sz = obj.AbsoluteSize
	local rawX = pos.X + sz.X * 0.5
	local rawY = pos.Y + sz.Y * 0.5
	local sg = obj:FindFirstAncestorOfClass("ScreenGui")
	local inset = GuiService:GetGuiInset()
	local ignoreInset = (sg and sg.IgnoreGuiInset) or false
	local primary, alt
	if ignoreInset then
		primary = Vector2.new(rawX, rawY)
		if inset.X > 0 or inset.Y > 0 then
			alt = Vector2.new(rawX + inset.X, rawY + inset.Y)
		end
	else
		primary = Vector2.new(rawX + inset.X, rawY + inset.Y)
		if inset.X > 0 or inset.Y > 0 then
			alt = Vector2.new(rawX, rawY)
		end
	end
	return primary, alt, ignoreInset, inset
end

function Touch.tapAt(x, y, mode, isAlt)
	local vim = Touch.getVim()
	if not vim then
		return false, "thiếu VirtualInputManager"
	end
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local tx = math.clamp(math.floor(x + 0.5), 1, math.max(1, math.floor(vp.X - 1)))
	local ty = math.clamp(math.floor(y + 0.5), 1, math.max(1, math.floor(vp.Y - 1)))

	local myInset = (screenGui and (not screenGui.IgnoreGuiInset)) and GuiService:GetGuiInset() or Vector2.zero
	local gx, gy = tx - myInset.X, ty - myInset.Y
	local hideMain, hideFab = false, false
	if mainFrame and mainFrame.Visible then
		local mp, ms = mainFrame.AbsolutePosition, mainFrame.AbsoluteSize
		if gx >= mp.X - 4 and gx <= mp.X + ms.X + 4 and gy >= mp.Y - 4 and gy <= mp.Y + ms.Y + 4 then
			hideMain = true
			mainFrame.Visible = false
		end
	end
	if fabBtn and fabBtn.Visible then
		local fp, fs = fabBtn.AbsolutePosition, fabBtn.AbsoluteSize
		if gx >= fp.X - 4 and gx <= fp.X + fs.X + 4 and gy >= fp.Y - 4 and gy <= fp.Y + fs.Y + 4 then
			hideFab = true
			fabBtn.Visible = false
		end
	end
	if hideMain or hideFab then
		task.wait(0.06)
	end

	Touch.showDot(tx, ty, isAlt)

	local ok1, ok2, errMsg = false, false, nil
	if mode == "TOUCH" then
		Touch.id = Touch.id + 1
		local tid = Touch.id
		ok1, errMsg = pcall(function() vim:SendTouchEvent(tid, 0, tx, ty) end)
		task.wait(0.06)
		local e2
		ok2, e2 = pcall(function() vim:SendTouchEvent(tid, 2, tx, ty) end)
		if ok1 and (not ok2) then errMsg = e2 end
	else
		pcall(function() vim:SendMouseMoveEvent(tx, ty, game) end)
		task.wait(0.02)
		ok1, errMsg = pcall(function() vim:SendMouseButtonEvent(tx, ty, 0, true, game, 0) end)
		task.wait(0.06)
		local e2
		ok2, e2 = pcall(function() vim:SendMouseButtonEvent(tx, ty, 0, false, game, 0) end)
		if ok1 and (not ok2) then errMsg = e2 end
	end

	if hideMain or hideFab then
		task.wait(0.08)
		if hideMain and mainFrame and mainFrame.Parent and (not isCollapsed) then
			mainFrame.Visible = true
		end
		if hideFab and fabBtn and fabBtn.Parent and isCollapsed then
			fabBtn.Visible = true
		end
	end

	if ok1 and ok2 then
		return true, string.format("%s(%d,%d%s)", mode, tx, ty, isAlt and ",alt" or "")
	end
	return false, string.format("%s lỗi: %s", mode, tostring(errMsg))
end

function Touch.tapSelect(selCands, isClosedOverride)
	if (not selCands) or #selCands == 0 then
		return false, "không tìm thấy nút Select"
	end
	local target = selCands[1]
	local primary, alt, ignoreInset, inset = Touch.getCoords(target)
	if not primary then
		return false, "Select mất Parent"
	end
	addLog(string.format("Touch Select: %s %dx%d | ign=%s | inset=(%d,%d)",
		target.Name,
		math.floor(target.AbsoluteSize.X),
		math.floor(target.AbsoluteSize.Y),
		tostring(ignoreInset),
		math.floor(inset.X),
		math.floor(inset.Y)
	))

	local tries = {}
	if Touch.detected then
		table.insert(tries, Touch.detected)
	end
	for _, entry in ipairs(SLOT_TOUCH_MODES) do
		if (not entry.alt) or alt then
			local dup = false
			for _, t in ipairs(tries) do
				if t.mode == entry.mode and t.alt == entry.alt then
					dup = true
					break
				end
			end
			if not dup then
				table.insert(tries, entry)
			end
		end
	end

	local lastInfo = "no_try"
	for _, entry in ipairs(tries) do
		if (not target.Parent) or (not isHierarchyVisible(target)) then
			return true, lastInfo
		end
		local pt = entry.alt and alt or primary
		if pt then
			local okTap, info = Touch.tapAt(pt.X, pt.Y, entry.mode, entry.alt)
			lastInfo = info
			addLog("  > " .. tostring(info))
			if okTap then
				local closed = waitUntil(function()
					if isClosedOverride then
						return isClosedOverride(target)
					end
					if (not target.Parent) or (not isHierarchyVisible(target)) then
						return true
					end
					return not isCollectionOpen(scanVisibleLabels())
				end, 0.72, 0.22)
				if closed then
					Touch.detected = { mode = entry.mode, alt = entry.alt }
					return true, info
				end
			end
		end
	end

	return false, lastInfo
end

function Touch.tapSlot(slotObj)
	if not slotObj or not slotObj.Parent then
		return false, "slot nil"
	end
	local primary, alt = Touch.getCoords(slotObj)
	if not primary then
		return false, "không lấy được tọa độ Slot"
	end
	local pick = Touch.detected or SLOT_TOUCH_MODES[Touch.slotTryIdx] or SLOT_TOUCH_MODES[1]
	local useAlt = pick.alt and (alt ~= nil)
	local pt = useAlt and alt or primary
	local ok, info = Touch.tapAt(pt.X, pt.Y, pick.mode, useAlt)
	if not ok and pick.mode == "MOUSE" then
		ok, info = Touch.tapAt(pt.X, pt.Y, "TOUCH", useAlt)
	end
	return ok, info
end

function Touch.tapButton(btn, label, verifyFn, preferTouch)
	if not btn or not btn.Parent then
		return false, "nút nil"
	end
	if not Touch.getVim() then
		return false, "thiếu VirtualInputManager"
	end
	local primary, alt, ignoreInset, inset = Touch.getCoords(btn)
	if not primary then
		return false, "không lấy được tọa độ nút"
	end
	addLog(string.format("Touch %s: %s %dx%d | ign=%s | inset=(%d,%d)",
		tostring(label or btn.Name),
		btn.Name,
		math.floor(btn.AbsoluteSize.X),
		math.floor(btn.AbsoluteSize.Y),
		tostring(ignoreInset),
		math.floor(inset.X),
		math.floor(inset.Y)
	))

	local baseModes = preferTouch and CONVERT_TOUCH_MODES or SLOT_TOUCH_MODES
	local tries = {}
	if Touch.detected then
		table.insert(tries, Touch.detected)
	end
	for _, entry in ipairs(baseModes) do
		if (not entry.alt) or alt then
			local dup = false
			for _, t in ipairs(tries) do
				if t.mode == entry.mode and t.alt == entry.alt then
					dup = true
					break
				end
			end
			if not dup then
				table.insert(tries, entry)
			end
		end
	end

	local lastInfo = "no_try"
	for _, entry in ipairs(tries) do
		if (not btn.Parent) or (not isHierarchyVisible(btn)) then
			return true, lastInfo
		end
		if lastInfo ~= "no_try" and verifyFn and verifyFn(btn) then
			return true, lastInfo
		end
		local pt = entry.alt and alt or primary
		if pt then
			local okTap, info = Touch.tapAt(pt.X, pt.Y, entry.mode, entry.alt)
			lastInfo = info
			addLog("  > " .. tostring(info))
			if okTap then
				local okVerify = waitUntil(function()
					if verifyFn then
						return verifyFn(btn)
					end
					return (not btn.Parent) or (not isHierarchyVisible(btn))
				end, 0.72, 0.16)
				if okVerify then
					Touch.detected = { mode = entry.mode, alt = entry.alt }
					return true, info
				end
			end
		end
	end

	return false, lastInfo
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

local function findButtonInRootHierarchy(root, targets)
	if not root then return nil end
	local list = (type(targets) == "table") and targets or { targets }
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("GuiButton") and isHierarchyVisible(d) then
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
			if t == "tradeable" or string.match(t, "^tradeable%s*%d+$") then
				local btn = findRealButtonNoTouch(d, 300, 85)
				if btn and isHierarchyVisible(btn) then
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
			if string.find(t, "stat grades", 1, true) or string.find(t, "hạng chỉ số", 1, true) then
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
				if string.find(t, "stat %", 1, true)
					or string.find(t, "worthiness", 1, true)
					or string.find(t, "xứng đáng", 1, true)
					or t == "status"
					or string.find(t, "trạng thái", 1, true) then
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
				if t == "damage" or t == "dmg" or t == "speed" or t == "spa" or t == "range" or t == "rng" then
					local key = (t == "spa" and "speed") or (t == "dmg" and "damage") or (t == "rng" and "range") or t
					table.insert(rowCandidates[key], {
						x = d.AbsolutePosition.X,
						y = cy,
					})
				elseif VALID_GRADES[t] then
					local btn = findRealButtonNoTouch(d, 95, 75)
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
	task.wait(0.24)
end

local function scrollFiltersToRatio(sf, ratio, waitSec)
	local targetSf = sf
	if (not targetSf) or (not targetSf.Parent) then
		local modalRoot = getFiltersModalRoot()
		targetSf = findFiltersScrollFrame(modalRoot)
	end
	if not targetSf then return false end
	local r = math.clamp(ratio or 1.0, 0, 1)
	local contentH = math.max(targetSf.AbsoluteCanvasSize.Y, targetSf.CanvasSize.Y.Offset)
	local maxY = contentH - targetSf.AbsoluteSize.Y
	pcall(function()
		if maxY > 0 then
			targetSf.CanvasPosition = Vector2.new(0, math.floor(maxY * r + 0.5))
		else
			targetSf.CanvasPosition = Vector2.new(0, math.floor(2500 * r + 0.5))
		end
	end)
	task.wait(waitSec or 0.15)
	return true
end

local function scrollFiltersToBottom(sf)
	return scrollFiltersToRatio(sf, 1.0, 0.22)
end

local function findWorthinessTextBox(_, modalRoot)
	local scope = (modalRoot and modalRoot.Parent) and modalRoot or getFiltersModalRoot()
	if not scope then
		return nil, 0
	end

	local worthAnchors = {}
	local badAnchors = {}
	for _, d in ipairs(scope:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and (not isOwnBotGui(d)) and isHierarchyVisible(d) then
			local texts = getObjTexts(d)
			if #texts > 0 then
				local cy = d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5
				if textMatchesAny(texts, { "worthiness", "at least or exactly", "giá trị xứng đáng", "độ xứng đáng", "xứng đáng", "ít nhất hoặc chính xác" }) then
					table.insert(worthAnchors, cy)
				elseif textMatchesAny(texts, { "stat %", "tỉ lệ chỉ số", "tỷ lệ chỉ số", "stat grades", "hạng chỉ số", "cấp chỉ số", "search", "tìm kiếm" }) then
					table.insert(badAnchors, cy)
				end
			end
		end
	end

	local maxDy = math.max(180, scope.AbsoluteSize.Y * 0.42)
	local boxes = {}
	for _, inst in ipairs(scope:GetDescendants()) do
		if inst:IsA("TextBox") and (not isOwnBotGui(inst)) and isHierarchyVisible(inst) then
			table.insert(boxes, inst)
			local ph = cleanLower(inst.PlaceholderText or "")
			local nm = cleanLower(inst.Name)
			local isOtherBox = string.find(ph, "search", 1, true)
				or string.find(ph, "tìm kiếm", 1, true)
				or string.find(nm, "search", 1, true)
				or string.find(ph, "17.5", 1, true)
				or string.find(ph, "stat %", 1, true)
				or string.find(ph, "tỉ lệ", 1, true)
				or string.find(ph, "tỷ lệ", 1, true)
				or string.find(ph, "tên", 1, true)
				or string.find(ph, "name", 1, true)
			if not isOtherBox then
				if string.find(ph, "150", 1, true)
					or string.find(ph, "0-400", 1, true)
					or string.find(ph, "0–400", 1, true)
					or string.find(ph, "0 - 400", 1, true)
					or (string.find(ph, "e.g.", 1, true) and not string.find(ph, "%", 1, true))
					or (string.find(ph, "ví dụ", 1, true) and not string.find(ph, "%", 1, true))
					or string.find(ph, "worthiness", 1, true)
					or string.find(ph, "xứng đáng", 1, true)
					or string.find(nm, "worth", 1, true) then
					return inst, #boxes
				end
			end
		end
	end

	if #worthAnchors > 0 then
		local bestNear, bestScore = nil, math.huge
		for _, inst in ipairs(boxes) do
			local ph = cleanLower(inst.PlaceholderText or "")
			local nm = cleanLower(inst.Name)
			local isOtherBox = string.find(ph, "search", 1, true)
				or string.find(ph, "tìm kiếm", 1, true)
				or string.find(nm, "search", 1, true)
				or string.find(ph, "17.5", 1, true)
			if not isOtherBox then
				local cy = inst.AbsolutePosition.Y + inst.AbsoluteSize.Y * 0.5
				local minWorthDy = math.huge
				for _, ay in ipairs(worthAnchors) do
					local dy = math.abs(cy - ay)
					if dy < minWorthDy then
						minWorthDy = dy
					end
				end
				local minBadDy = math.huge
				for _, by in ipairs(badAnchors) do
					local dy = math.abs(cy - by)
					if dy < minBadDy then
						minBadDy = dy
					end
				end
				if minWorthDy <= maxDy and minWorthDy <= minBadDy + 6 then
					if minWorthDy < bestScore then
						bestScore = minWorthDy
						bestNear = inst
					end
				end
			end
		end
		if bestNear then
			return bestNear, #boxes
		end
	end

	return nil, #boxes
end

local function dumpWorthinessDebug(modalRoot)
	local scope = (modalRoot and modalRoot.Parent) and modalRoot or playerGui
	local infos = {}
	for _, d in ipairs(scope:GetDescendants()) do
		if d:IsA("TextBox") and (not isOwnBotGui(d)) and isHierarchyVisible(d) then
			table.insert(infos, string.format("%s(ph='%s',txt='%s',y=%d)",
				d.Name,
				string.sub(tostring(d.PlaceholderText or ""), 1, 16),
				string.sub(tostring(d.Text or ""), 1, 10),
				math.floor(d.AbsolutePosition.Y)
			))
			if #infos >= 6 then break end
		end
	end
	addLog("Debug Worthiness [modal=" .. (modalRoot and modalRoot.Name or "NIL") .. "] TextBox(" .. #infos .. "): " .. ((#infos > 0) and table.concat(infos, "; ") or "không thấy"))
end

local function fillTextBoxValue(tb, valueStr)
	if not tb or not tb.Parent then return false end
	local ok = false
	for attempt = 1, 2 do
		ok = pcall(function()
			tb:CaptureFocus()
			task.wait(0.10)
			tb.Text = valueStr
			task.wait(0.10)
			if tb.Text ~= valueStr then
				tb.Text = valueStr
			end
			tb:ReleaseFocus(attempt == 1)
			task.wait(0.10)
			if tb.Text ~= valueStr then
				tb.Text = valueStr
			end
		end)
		if ok and tb.Text == valueStr then
			return true
		end
		task.wait(0.08)
	end
	if tb.Parent and tb.Text ~= valueStr then
		addLog("Lưu ý: ô nhập bị đổi thành '" .. tostring(tb.Text) .. "' (cần '" .. tostring(valueStr) .. "')")
	end
	return ok
end

local function clearStaleSearchBoxes(scopeRoot, alsoClearWorthiness)
	local root = scopeRoot or playerGui
	for _, tb in ipairs(root:GetDescendants()) do
		if tb:IsA("TextBox") and (not isOwnBotGui(tb)) and tb.Visible and tb.Text ~= "" then
			local ph = cleanLower(tb.PlaceholderText or "")
			local nm = cleanLower(tb.Name)
			if string.find(ph, "search", 1, true)
				or string.find(ph, "tìm kiếm", 1, true)
				or string.find(nm, "search", 1, true) then
				local oldTxt = tb.Text
				fillTextBoxValue(tb, "")
				addLog("Đã xóa ô Search cũ: '" .. string.sub(oldTxt, 1, 20) .. "'")
			elseif alsoClearWorthiness and (
				string.find(ph, "150", 1, true)
				or string.find(ph, "0-400", 1, true)
				or string.find(ph, "0–400", 1, true)
				or string.find(ph, "worthiness", 1, true)
				or string.find(ph, "xứng đáng", 1, true)
				or (string.find(ph, "e.g.", 1, true) and not string.find(ph, "%", 1, true))
			) then
				local oldTxt = tb.Text
				fillTextBoxValue(tb, "")
				addLog("Đã xóa Worthiness cũ: '" .. string.sub(oldTxt, 1, 20) .. "'")
			end
		end
	end
end

local function findUnitSlots()
	local slots = {}
	local ownerScroll = nil
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local hotbarLimitY = vp.Y * 0.88
	local maxCardSize = math.max(260, math.min(360, vp.X * 0.45))

	for _, sf in ipairs(playerGui:GetDescendants()) do
		if sf:IsA("ScrollingFrame") and isGuiVisible(sf) and sf.AbsoluteSize.X >= 120 and sf.AbsoluteSize.Y >= 80 then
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
					if sz.X < 30 or sz.Y < 30 or sz.X > maxCardSize or sz.Y > maxCardSize then return end
					if pos.Y >= hotbarLimitY then return end

					local cx = pos.X + sz.X * 0.5
					local cy = pos.Y + sz.Y * 0.5
					if cx < sfPos.X or cx > sfPos.X + sfSz.X or cy < sfPos.Y or cy > sfPos.Y + sfSz.Y then
						return
					end

					local bNameLow = string.lower(btn.Name)
					if string.find(bNameLow, "lock", 1, true)
						or string.find(bNameLow, "fav", 1, true)
						or string.find(bNameLow, "sell", 1, true)
						or string.find(bNameLow, "delete", 1, true) then
						return
					end

					local btnTexts = getObjTexts(btn)
					if textMatchesExact(btnTexts, { "chọn", "select", "equip", "hủy", "cancel", "apply", "clear", "reset" }) then
						return
					end

					local hasCardHint = (btn.Name == "CollectionUnitFrame")
						or (containerObj and containerObj.Name == "CollectionUnitFrame")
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

local function logCollectionScrolls()
	local info = {}
	for _, sf in ipairs(playerGui:GetDescendants()) do
		if sf:IsA("ScrollingFrame") and isGuiVisible(sf) and sf.AbsoluteSize.X >= 80 then
			table.insert(info, string.format("%s(%dx%d,con=%d)",
				sf.Name,
				math.floor(sf.AbsoluteSize.X),
				math.floor(sf.AbsoluteSize.Y),
				#sf:GetChildren()
			))
			if #info >= 4 then break end
		end
	end
	addLog("Scroll đang hiện: " .. ((#info > 0) and table.concat(info, ", ") or "không thấy"))
end

-- ==================== DÒ & BẤM NÚT SELECT ====================
local function collectSelectCandidates(items)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local rowAnchorY = nil
	for _, it in ipairs(items) do
		if textMatchesExact(it.texts, { "cancel", "cosmetics", "hủy" }) and it.y >= vp.Y * 0.45 then
			rowAnchorY = it.y
			break
		end
	end

	local matches = {}
	local excl = { "unequip", "cancel", "no unit", "click to", "stat transfer", "keep", "sacrifice", "sell", "delete", "lock", "fuse", "transfer" }
	for _, it in ipairs(items) do
		local isExact = textMatchesExact(it.texts, { "select", "chọn" })
		local isFallback = false
		if not isExact and (not textMatchesAny(it.texts, excl)) then
			local ok, raw = textMatchesAny(it.texts, { "select unit", "confirm", "pick" })
			if ok and #raw <= 16 then
				isFallback = true
			end
		end
		if isExact or isFallback then
			local inBottomRight = (it.y >= vp.Y * 0.45 and it.x >= vp.X * 0.35)
			local nearRow = (rowAnchorY ~= nil) and (math.abs(it.y - rowAnchorY) <= 75)
			table.insert(matches, {
				it = it,
				isExact = isExact,
				inBottomRight = inBottomRight,
				nearRow = nearRow,
			})
		end
	end

	if #matches == 0 then return {} end

	table.sort(matches, function(a, b)
		if a.isExact ~= b.isExact then return a.isExact end
		if a.nearRow ~= b.nearRow then return a.nearRow end
		if a.inBottomRight ~= b.inBottomRight then return a.inBottomRight end
		return a.it.y > b.it.y
	end)

	local bestObj = matches[1].it.obj
	local cands = {}
	for _, c in ipairs(collectButtonCandidates(bestObj, 340, 140)) do
		if c.AbsoluteSize.X >= 20 and c.AbsoluteSize.Y >= 14 and isOnScreen(c) then
			table.insert(cands, c)
		end
	end
	if bestObj:IsA("GuiButton") then
		local found = false
		for _, c in ipairs(cands) do
			if c == bestObj then found = true; break end
		end
		if not found then
			table.insert(cands, bestObj)
		end
	end
	if #cands == 0 then
		local enc = findEnclosingButton(bestObj, matches[1].it.x, matches[1].it.y, 340, 140)
		if enc then
			table.insert(cands, enc)
		else
			table.insert(cands, bestObj)
		end
	end
	return cands
end

local function clickSelectNoTouch(selCands, isClosedOverride)
	if (not selCands) or #selCands == 0 then
		return false, "không tìm thấy nút Select"
	end

	local evOrder = {}
	if detectedSelectEvent then
		table.insert(evOrder, detectedSelectEvent)
	end
	for _, ev in ipairs(SELECT_EVENTS) do
		if ev ~= detectedSelectEvent then
			table.insert(evOrder, ev)
		end
	end

	local lastTried = "không có listener"
	for idx, btn in ipairs(selCands) do
		if btn and btn.Parent and btn:IsA("GuiButton") then
			addLog(string.format("Select[%d/%d]: %s(%s) c=%s %dx%d",
				idx, #selCands, btn.Name, btn.ClassName,
				describeButtonConns(btn),
				math.floor(btn.AbsoluteSize.X),
				math.floor(btn.AbsoluteSize.Y)
			))

			for _, ev in ipairs(evOrder) do
				local fired, info = false, nil
				if ev == "InputBegan" then
					fired = fireInputBeganFallback(btn)
					info = "InputBegan+Ended"
				elseif ev == "FS_Activated" then
					fired, info = fireButtonNoTouch(btn, "Activated", false, true)
				elseif ev == "FS_MouseButton1Click" then
					fired, info = fireButtonNoTouch(btn, "MouseButton1Click", false, true)
				elseif ev == "FS_DownUp" then
					fired, info = fireButtonNoTouch(btn, "DOWN_UP", false, true)
				else
					fired, info = fireButtonNoTouch(btn, ev, true, false)
				end

				if fired then
					lastTried = tostring(info)
					local closed = waitUntil(function()
						if isClosedOverride then
							return isClosedOverride(btn)
						end
						if (not btn.Parent) or (not isHierarchyVisible(btn)) then
							return true
						end
						return not isCollectionOpen(scanVisibleLabels())
					end, 0.72, 0.22)
					if closed then
						detectedSelectEvent = ev
						return true, lastTried
					end
				end
			end
		end
	end

	return false, lastTried
end

local function clickSelectSmart(selCands, isClosedOverride)
	if cfg.touchForSelect then
		return Touch.tapSelect(selCands, isClosedOverride)
	end
	return clickSelectNoTouch(selCands, isClosedOverride)
end

local function waitVerifySlotStillEmpty(targetSide)
	-- Chờ UI cập nhật (game lag): chỉ coi là "vẫn trống" nếu suốt thời gian chờ ô không hề được lấp.
	local seenTransfer = false
	local filled = waitUntil(function()
		local cur = scanVisibleLabels()
		if not isStatTransferScreen(cur) then
			return false
		end
		seenTransfer = true
		local vState = getTransferSlotState(cur)
		local empty = (targetSide == "KEEP") and vState.keepEmpty or vState.sacrificeEmpty
		return not empty
	end, 1.8, 0.25)
	if not seenTransfer then
		return false
	end
	return not filled
end

-- ==================== LỌC FILTERS (SACRIFICE CHỈ BẬT 1 Ô SSS DUY NHẤT) ====================
local function clickApplyAndWaitClose(modalRoot)
	local targetRoot = (modalRoot and modalRoot.Parent) and modalRoot or getFiltersModalRoot()
	local applyBtn = findButtonExactInRoot(targetRoot, { "apply", "áp dụng", "ap dung" })
	if not applyBtn then
		return false, "Không thấy nút Apply trong Filters"
	end
	task.wait(0.15)
	clickNoTouch(applyBtn)
	local closed = waitUntil(function()
		if (not applyBtn.Parent) or (not isHierarchyVisible(applyBtn)) then return true end
		return not isFiltersModalOpen(scanVisibleLabels())
	end, 1.8, 0.20)

	if not closed and applyBtn.Parent then
		for _, altEv in ipairs({ "MouseButton1Click", "DOWN_UP" }) do
			clickNoTouch(applyBtn, altEv)
			closed = waitUntil(function()
				if (not applyBtn.Parent) or (not isHierarchyVisible(applyBtn)) then return true end
				return not isFiltersModalOpen(scanVisibleLabels())
			end, 1.1, 0.20)
			if closed then break end
		end
	end

	if not closed then
		return false, "Đã bấm Apply nhưng bảng Filters chưa đóng"
	end
	return true, nil
end

local function getActiveTransferKey()
	if cfg.transferRng then return "RNG" end
	if cfg.transferSpa then return "SPA" end
	if cfg.transferDmg then return "DMG" end
	cfg.transferRng = true
	return "RNG"
end

local function keyToFilterRow(statKey)
	if statKey == "DMG" then return "damage" end
	if statKey == "SPA" then return "speed" end
	return "range"
end

local function applyFiltersForSide(side, doClearFirst)
	local modalRoot = getFiltersModalRoot()
	if not modalRoot then
		return false, "Không xác định được popup Filters"
	end

	local sf = findFiltersScrollFrame(modalRoot)

	if doClearFirst then
		if side == "KEEP" then transferUnitFilterApplied = false else transferTokenFilterApplied = false end
		local clearBtn = findButtonExactInRoot(modalRoot, { "clear", "reset", "xóa", "xoá", "đặt lại" })
		if clearBtn then
			addLog("Đã bấm Clear bộ lọc cũ (" .. side .. ")")
			clickNoTouch(clearBtn)
			task.wait(0.30)
		end
	end

	clearStaleSearchBoxes(modalRoot, true)

	if sf then
		scrollFiltersToTop(sf)
	end

	-- Tradeable chỉ áp dụng cho Collection unit bên KEEP; kho Tokens không dùng bộ lọc này.
	if side == "KEEP" and cfg.requireTradeable then
		local tradeBtn = findTradeableButton(modalRoot)
		if tradeBtn then
			ensureVisibleInScroll(sf, tradeBtn)
			local okTrade = toggleFilterNoTouch(tradeBtn, true, function()
				return isFilterOptionActive(tradeBtn)
			end)
			addLog("Tradeable (" .. side .. "): " .. (okTrade and "ĐÃ BẬT" or "CHƯA BẬT ĐƯỢC"))
		else
			addLog("Không tìm thấy nút Tradeable trong Filters (" .. side .. ")")
		end
	end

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

		local activeKey = getActiveTransferKey()
		local wantedRow = keyToFilterRow(activeKey)
		local onBefore, onAfter, toggled, failed = 0, 0, 0, 0

		for _, cell in ipairs(cells) do
			if isFilterOptionActive(cell.btn) then
				onBefore = onBefore + 1
			end
			local wantOn
			if side == "KEEP" then
				wantOn = (cell.grade ~= "sss")
			else
				-- Chỉ bật đúng 1 ô SSS duy nhất khớp stat đang chọn (vd: RNG -> chỉ bật Range SSS)
				wantOn = (cell.grade == "sss") and (cell.row == wantedRow)
			end

			if isFilterOptionActive(cell.btn) ~= wantOn then
				ensureVisibleInScroll(sf, cell.btn)
				local okCell = toggleFilterNoTouch(cell.btn, wantOn, function()
					return isFilterOptionActive(cell.btn)
				end)
				if okCell then
					toggled = toggled + 1
				else
					failed = failed + 1
				end
			end
			if isFilterOptionActive(cell.btn) then
				onAfter = onAfter + 1
			end
		end
		addLog(string.format("Stat Grades (%s%s): quét %d | bật %d->%d | đổi %d%s",
			side,
			(side == "SACRIFICE") and (" - chỉ " .. activeKey .. " SSS") or "",
			#cells, onBefore, onAfter, toggled,
			failed > 0 and (" | lỗi " .. failed) or ""
		))
	end

	local okApply, errApply = clickApplyAndWaitClose(modalRoot)
	if not okApply then
		return false, errApply
	end

	collectionFilteredOnce = true
	if side == "KEEP" then
		transferUnitFilterApplied = true
	else
		transferTokenFilterApplied = true
	end
	addLog("Bước 2/3 (" .. side .. "): Đã Apply & đóng Filters")
	return true, "filtered"
end

local function syncTransferBtnsUI()
	if not ui.btnTrfDmg then return end
	ui.btnTrfDmg.Text = "DMG: " .. (cfg.transferDmg and "CHỌN" or "---")
	ui.btnTrfDmg.BackgroundColor3 = cfg.transferDmg and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	ui.btnTrfSpa.Text = "SPA: " .. (cfg.transferSpa and "CHỌN" or "---")
	ui.btnTrfSpa.BackgroundColor3 = cfg.transferSpa and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	ui.btnTrfRng.Text = "RNG: " .. (cfg.transferRng and "CHỌN" or "---")
	ui.btnTrfRng.BackgroundColor3 = cfg.transferRng and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
end

local function setSingleTransferTarget(statKey)
	cfg.transferDmg = (statKey == "DMG")
	cfg.transferSpa = (statKey == "SPA")
	cfg.transferRng = (statKey == "RNG")
	syncTransferBtnsUI()
	addLog("Stat chuyển & lọc SACRIFICE (chỉ 1): " .. statKey .. " SSS")
end

local function applyFilterPhase(phaseNum)
	local statKey = (phaseNum == 1 and "DMG") or (phaseNum == 2 and "RNG") or "SPA"
	setSingleTransferTarget(statKey)
	local wantedRow = keyToFilterRow(statKey)

	local modalRoot = getFiltersModalRoot()
	if not modalRoot then
		addLog("Pha " .. phaseNum .. " (" .. statKey .. "): Không thấy popup Filters đang mở.")
		setStatus("Mở bảng Filters trước khi bấm Pha " .. phaseNum .. " (" .. statKey .. ")")
		return false
	end

	local sf = findFiltersScrollFrame(modalRoot)
	if sf then
		scrollFiltersToTop(sf)
	end

	if cfg.requireTradeable then
		local tradeBtn = findTradeableButton(modalRoot)
		if tradeBtn then
			ensureVisibleInScroll(sf, tradeBtn)
			local okTrade = toggleFilterNoTouch(tradeBtn, true, function()
				return isFilterOptionActive(tradeBtn)
			end)
			addLog("Tradeable (" .. statKey .. "): " .. (okTrade and "ĐÃ BẬT" or "CHƯA BẬT ĐƯỢC"))
		else
			addLog("Filters chưa có nút Tradeable -> bỏ qua.")
		end
	end

	if sf then
		scrollFiltersToBottom(sf)
	end
	local cells = collectStatGradeButtons(sf)
	if #cells == 0 then
		addLog("Pha " .. phaseNum .. ": Không quét được ô Stat Grades.")
		return false
	end

	local changed = 0
	for _, cell in ipairs(cells) do
		local wantOn = (cell.grade == "sss") and (cell.row == wantedRow)
		if isFilterOptionActive(cell.btn) ~= wantOn then
			ensureVisibleInScroll(sf, cell.btn)
			if toggleFilterNoTouch(cell.btn, wantOn, function()
				return isFilterOptionActive(cell.btn)
			end) then
				changed = changed + 1
			end
		end
	end

	currentFilterPhase = phaseNum

	local okApply, errApply = clickApplyAndWaitClose(modalRoot)
	if okApply then
		addLog(string.format("Đã Apply chỉ %s SSS (đổi %d ô)", statKey, changed))
		setStatus("Đã lọc duy nhất " .. statKey .. " SSS" .. (cfg.requireTradeable and " + Tradeable" or ""))
		return true
	end

	addLog("Lỗi Apply " .. statKey .. ": " .. tostring(errApply))
	return false
end

-- ==================== DÒ & CHỌN THẺ STAT DÒNG SACRIFICE ====================
local function matchStatKeyFromTexts(texts)
	for _, t in ipairs(texts) do
		local low = cleanLower(t)
		if low == "damage" or low == "dmg" or low == "sát thương" then
			return "DMG"
		elseif low == "spa" or low == "speed" then
			return "SPA"
		elseif low == "range" or low == "rng" or low == "phạm vi" then
			return "RNG"
		end
	end
	for _, t in ipairs(texts) do
		local low = cleanLower(t)
		if #low <= 18 then
			for w in string.gmatch(low, "[a-z0-9]+") do
				if w == "damage" or w == "dmg" then return "DMG" end
				if w == "spa" or w == "speed" then return "SPA" end
				if w == "range" or w == "rng" then return "RNG" end
			end
		end
	end
	return nil
end

local function isSingleStatCard(obj, targetKey)
	if not obj then return false end
	local found = {}
	for _, d in ipairs(obj:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local k = matchStatKeyFromTexts(getObjTexts(d))
			if k then
				found[k] = true
			end
		end
	end
	local count = 0
	for _ in pairs(found) do count = count + 1 end
	if count >= 2 then
		return false
	end
	if targetKey and count == 1 and (not found[targetKey]) then
		return false
	end
	return true
end

local function resolveStatCardTarget(row, midX)
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local maxW = math.max(680, vp.X * 0.56)
	local maxH = math.max(190, vp.Y * 0.28)

	local probes = {}
	if row.labelObj then table.insert(probes, row.labelObj) end
	if row.pctObj then table.insert(probes, row.pctObj) end
	for _, sObj in ipairs(row.sssObjs or {}) do
		table.insert(probes, sObj)
	end

	local btnCands, inputCands = {}, {}
	local seenBtn, seenInp = {}, {}

	local function tryAddBtn(btn)
		if (not btn) or seenBtn[btn] or (not btn:IsA("GuiButton")) then return end
		if not isHierarchyVisible(btn) then return end
		if isCloseLikeButton(btn) then return end
		local sz, pos = btn.AbsoluteSize, btn.AbsolutePosition
		if sz.X < 20 or sz.Y < 16 or sz.X > maxW or sz.Y > maxH then return end
		if pos.X + sz.X * 0.5 > midX + 25 then return end
		if not isSingleStatCard(btn, row.key) then return end
		seenBtn[btn] = true
		table.insert(btnCands, {
			btn = btn,
			score = scoreButtonConnections(btn),
			area = sz.X * sz.Y,
		})
	end

	local function tryAddInputFrame(fr)
		if (not fr) or seenInp[fr] or fr:IsA("ScrollingFrame") then return end
		if not (fr:IsA("Frame") or fr:IsA("CanvasGroup") or fr:IsA("ImageLabel")) then return end
		if not isHierarchyVisible(fr) then return end
		local sz, pos = fr.AbsoluteSize, fr.AbsolutePosition
		if sz.X < 40 or sz.Y < 24 or sz.X > maxW or sz.Y > maxH then return end
		if pos.X + sz.X * 0.5 > midX + 25 then return end
		if not isSingleStatCard(fr, row.key) then return end
		local cnt = countEventConns(fr, "InputBegan")
		if cnt > 0 then
			seenInp[fr] = true
			table.insert(inputCands, {
				obj = fr,
				cnt = cnt,
				area = sz.X * sz.Y,
			})
		end
	end

	for _, probe in ipairs(probes) do
		local cur = probe
		for _ = 1, 10 do
			if not cur or cur == playerGui or cur == CoreGui then break end
			if cur:IsA("GuiButton") then
				tryAddBtn(cur)
			elseif cur:IsA("GuiObject") then
				tryAddInputFrame(cur)
				local csz = cur.AbsoluteSize
				if csz.X >= 60 and csz.Y >= 24 and csz.X <= maxW and csz.Y <= maxH and isSingleStatCard(cur, row.key) then
					for _, d in ipairs(cur:GetDescendants()) do
						if d:IsA("GuiButton") and not seenBtn[d] then
							tryAddBtn(d)
						end
					end
				end
			end
			cur = cur.Parent
		end
	end

	if #btnCands == 0 and #probes > 0 then
		local rootGui = probes[1]:FindFirstAncestorOfClass("ScreenGui") or playerGui
		for _, inst in ipairs(rootGui:GetDescendants()) do
			if inst:IsA("GuiButton") and (not seenBtn[inst]) and isGuiVisible(inst) then
				local pos, sz = inst.AbsolutePosition, inst.AbsoluteSize
				if sz.X >= 40 and sz.Y >= 22 and sz.X <= maxW and sz.Y <= maxH then
					for _, probe in ipairs(probes) do
						local px = probe.AbsolutePosition.X + probe.AbsoluteSize.X * 0.5
						local py = probe.AbsolutePosition.Y + probe.AbsoluteSize.Y * 0.5
						if px >= pos.X and px <= pos.X + sz.X and py >= pos.Y and py <= pos.Y + sz.Y then
							tryAddBtn(inst)
							break
						end
					end
				end
			end
		end
	end

	table.sort(btnCands, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		local aCard = a.area >= 4500
		local bCard = b.area >= 4500
		if aCard ~= bCard then return aCard end
		return a.area > b.area
	end)

	table.sort(inputCands, function(a, b)
		if a.cnt ~= b.cnt then return a.cnt > b.cnt end
		return a.area < b.area
	end)

	local bestBtn = btnCands[1] and btnCands[1].btn or nil
	local bestInp = inputCands[1] and inputCands[1].obj or nil
	local tapObj = bestBtn or bestInp or row.pctObj or (row.sssObjs and row.sssObjs[1]) or row.labelObj
	return bestBtn, bestInp, tapObj
end

local function findSacrificeStatButtons(items)
	local midX, headerY = findStatTransferMidX(items)
	local minRowY = headerY and (headerY + 25) or 100

	local rows = {}
	for _, it in ipairs(items) do
		if it.x < midX and it.y > minRowY then
			local key = matchStatKeyFromTexts(it.texts)
			if key and (not rows[key]) then
				rows[key] = {
					key = key,
					y = it.y,
					labelObj = it.obj,
					pctObj = nil,
					pctDy = math.huge,
					sssObjs = {},
					hasSSS = false,
				}
			end
		end
	end

	for _, it in ipairs(items) do
		if it.x < midX and it.y > minRowY then
			local isSSS, isPct = false, false
			for _, t in ipairs(it.texts) do
				if hasExactTokenSSS(t) then isSSS = true end
				if string.find(t, "%+%s*%d+%.?%d*%s*%%") then isPct = true end
			end

			if isSSS or isPct then
				local bestKey, minDy = nil, 99999
				for k, r in pairs(rows) do
					local dy = math.abs(it.y - r.y)
					if dy < minDy then
						minDy = dy
						bestKey = k
					end
				end
				if bestKey and minDy <= 55 then
					local r = rows[bestKey]
					if isSSS then
						r.hasSSS = true
						table.insert(r.sssObjs, it.obj)
					end
					if isPct and minDy < r.pctDy then
						r.pctDy = minDy
						r.pctObj = it.obj
					end
				end
			end
		end
	end

	local activeKey = getActiveTransferKey()
	local row = rows[activeKey]
	if (not row) or (not row.hasSSS) then
		return {}, activeKey, nil
	end

	local bestBtn, bestInp, tapObj = resolveStatCardTarget(row, midX)
	row.btn = bestBtn
	row.inputFrame = bestInp
	row.tapObj = tapObj

	if (not row.btn) and (not row.inputFrame) and (not row.tapObj) then
		addLog("Thấy SSS dòng " .. activeKey .. " nhưng không tìm thấy nút bấm.")
		return {}, activeKey, row
	end

	return { row }, activeKey, row
end

-- Kiểm tra stat tương ứng ở cột KEEP; không chuyển đè lên dòng đã là SSS.
local function keepAlreadyHasSSS(items, targetKey)
	local midX, headerY = findStatTransferMidX(items)
	local minRowY = headerY and (headerY + 25) or 100
	local anchors = {}
	for _, it in ipairs(items) do
		if it.x >= midX and it.y > minRowY then
			local key = matchStatKeyFromTexts(it.texts)
			if key then
				table.insert(anchors, { key = key, y = it.y })
			end
		end
	end
	for _, it in ipairs(items) do
		if it.x >= midX and it.y > minRowY then
			local isSSS = false
			for _, t in ipairs(it.texts) do
				if hasExactTokenSSS(t) then isSSS = true break end
			end
			if isSSS then
				for _, a in ipairs(anchors) do
					if a.key == targetKey and math.abs(it.y - a.y) <= 55 then
						return true
					end
				end
			end
		end
	end
	return false
end

local function clickTransferStatRow(row)
	local btn = row.btn
	local inp = row.inputFrame
	local tapObj = row.tapObj or row.labelObj

	if btn then
		addLog(string.format("Dòng %s đích: %s(%s) %dx%d c=%s",
			row.key, btn.Name, btn.ClassName,
			math.floor(btn.AbsoluteSize.X), math.floor(btn.AbsoluteSize.Y),
			describeButtonConns(btn)
		))
		if scoreButtonConnections(btn) > 0 then
			local ok, info = fireButtonNoTouch(btn, nil, true, false)
			if ok then
				addLog("Chọn " .. row.key .. " [NO-TOUCH:" .. tostring(info) .. "]")
				return true
			end
		end
		if fireInputBeganFallback(btn) then
			addLog("Chọn " .. row.key .. " [InputBegan:" .. btn.Name .. "]")
			return true
		end
	end

	if inp and fireInputBeganFallback(inp) then
		addLog("Chọn " .. row.key .. " [InputBegan:" .. inp.Name .. "]")
		return true
	end

	if cfg.touchForSelect and tapObj then
		local primary, alt = Touch.getCoords(tapObj)
		if primary then
			local pick = Touch.detected or { mode = "MOUSE", alt = false }
			local useAlt = pick.alt and (alt ~= nil)
			local pt = useAlt and alt or primary
			local okT, infoT = Touch.tapAt(pt.X, pt.Y, pick.mode, useAlt)
			if (not okT) and pick.mode == "MOUSE" then
				okT, infoT = Touch.tapAt(pt.X, pt.Y, "TOUCH", useAlt)
			end
			addLog("Chọn " .. row.key .. " [Touch: " .. tostring(infoT) .. "]")
			return okT
		end
	end

	if btn then
		local okFs, infoFs = fireButtonNoTouch(btn, "Activated", false, true)
		if okFs then
			addLog("Chọn " .. row.key .. " [" .. tostring(infoFs) .. "]")
			return true
		end
	end

	if row.labelObj then
		logSlotStructure(row.labelObj)
	end
	return false
end

-- Bắn mọi signal (Activated/Click/Down/Up/InputBegan) lên nút, nút cha (3 cấp) và các nút con.
local function fireAllSignalsOn(btn)
	local targets, seen = {}, {}
	local function add(o)
		if o and not seen[o] then
			seen[o] = true
			table.insert(targets, o)
		end
	end
	add(btn)
	local cur = btn.Parent
	for _ = 1, 3 do
		if cur and cur:IsA("GuiObject") then
			add(cur)
			cur = cur.Parent
		else
			break
		end
	end
	for _, d in ipairs(btn:GetDescendants()) do
		if d:IsA("GuiButton") then add(d) end
	end
	local any = false
	for _, o in ipairs(targets) do
		if o:IsA("GuiButton") then
			if fireButtonNoTouch(o, nil, false, false) then any = true end
			if fireButtonNoTouch(o, "Activated", false, true) then any = true end
		end
		if fireInputBeganFallback(o) then any = true end
	end
	return any
end

-- ==================== CHẾ ĐỘ ĐƯỜNG DẪN (v7 - NHẸ, KHÔNG QUÉT CHỮ) ====================
-- Tìm nút thẳng theo path của game (StatFuse / collection / items / NotificationCenter).
-- Nếu không thấy cấu trúc này (game cập nhật UI) thì tự quay về chế độ quét chữ cũ (Legacy).
local PathMode = {}
do
	local PM = PathMode
	PM.keepKey = nil
	PM.tokKey = nil
	PM.tabDone = false
	PM.repick = 0

	local ROWKEY = {
		StatsDmg = "DMG", potency_stat = "DMG",
		StatsSpa = "SPA", speed_stat = "SPA",
		StatsRange = "RNG", range_stat = "RNG",
	}
	local ROWNAME = { DMG = "Damage", SPA = "SPA", RNG = "Range" }

	local function G(path)
		local cur = playerGui
		for seg in string.gmatch(path, "[^/]+") do
			cur = cur and cur:FindFirstChild(seg)
			if not cur then return nil end
		end
		return cur
	end
	local function sub(root, path)
		local cur = root
		for seg in string.gmatch(path, "[^/]+") do
			cur = cur and cur:FindFirstChild(seg)
			if not cur then return nil end
		end
		return cur
	end
	local function T(o)
		if o and (o:IsA("TextLabel") or o:IsA("TextButton")) then
			return cleanLower(o.Text)
		end
		return ""
	end
	local function TU(o)
		if o and (o:IsA("TextLabel") or o:IsA("TextButton")) then
			return string.upper(stripRichText(o.Text or ""))
		end
		return ""
	end

	local function shown(o) return o ~= nil and isGuiVisible(o) end
	local function fuseOpen() return shown(G("StatFuse/grid")) end
	local function colOpen() return shown(G("collection/grid")) end
	local function itemsOpen() return shown(G("items/ItemsWindow")) end
	local function colFilterOpen() return shown(G("collection/FilterWindow/Window")) end
	local function itemFilterOpen() return shown(G("items/ItemFilters/Window")) end

	function PM.available()
		return G("StatFuse/grid/RerollContent") ~= nil
	end

	local function RC() return G("StatFuse/grid/RerollContent") end

	-- Bấm: signal NO-TOUCH -> bắn mọi signal -> Touch. verify() báo đã thành công.
	local function press(btn, label, verify, t)
		if (not btn) or (not btn.Parent) then return false end
		t = t or 0.9
		fireButtonNoTouch(btn)
		if not verify then return true end
		if waitUntil(verify, t, 0.1) then return true end
		fireAllSignalsOn(btn)
		if waitUntil(verify, t, 0.1) then return true end
		if Touch.getVim() then
			local ok = Touch.tapButton(btn, label or btn.Name, verify, true)
			if ok then return true end
		end
		return verify() and true or false
	end

	local function sideEmpty(side)
		local t = T(side and side:FindFirstChild("UnitName"))
		return t == "" or string.find(t, "no unit", 1, true) ~= nil
	end
	local function gradeOf(side, row)
		return TU(sub(side, row .. "/Card/Content/Grade/Squish/Grade/TextLabel"))
	end
	local function feeText()
		return T(sub(RC(), "Center/Cost/Content/Text"))
	end

	-- Danh sách chip trong bảng lọc: {key=DMG/SPA/RNG, grade="SSS", btn=...}
	local function chips(win)
		local out = {}
		for _, d in ipairs(win:GetDescendants()) do
			if d:IsA("GuiButton") and d.Parent and d.Parent.Name == "Chips" then
				local key = ROWKEY[d.Parent.Parent and d.Parent.Parent.Name or ""]
				if key then table.insert(out, { key = key, grade = string.upper(d.Name), btn = d }) end
			end
		end
		return out
	end

	local function applyFilter(side)
		local win, resetName, label
		if side == "KEEP" then
			win = G("collection/FilterWindow/Window"); resetName = "Clear"; label = "KEEP"
		else
			win = G("items/ItemFilters/Window"); resetName = "Reset"; label = "SACRIFICE"
		end
		if not win then return false, "Không thấy bảng Filters (" .. label .. ")" end
		local key = getActiveTransferKey()

		local reset = sub(win, "Footer/Buttons/" .. resetName)
		if reset then
			addLog("Bấm " .. resetName .. " bộ lọc cũ (" .. label .. ")")
			fireButtonNoTouch(reset)
			task.wait(0.35)
		end

		if side == "KEEP" and cfg.requireTradeable then
			local tb = findTradeableButton(win)
			if tb then
				local ok = toggleFilterNoTouch(tb, true, function() return isFilterOptionActive(tb) end)
				addLog("Tradeable (KEEP): " .. (ok and "ĐÃ BẬT" or "CHƯA BẬT ĐƯỢC"))
			else
				addLog("Không tìm thấy nút Tradeable trong Filters (KEEP)")
			end
		end

		local list = chips(win)
		if #list == 0 then return false, "Không thấy ô Stat Grades (" .. label .. ")" end
		local toggled, failed, onAfter = 0, 0, 0
		for _, c in ipairs(list) do
			local wantOn
			if side == "KEEP" then
				wantOn = (c.grade ~= "SSS")
			else
				wantOn = (c.grade == "SSS" and c.key == key)
			end
			if isFilterOptionActive(c.btn) ~= wantOn then
				local ok = toggleFilterNoTouch(c.btn, wantOn, function() return isFilterOptionActive(c.btn) end)
				if ok then toggled = toggled + 1 else failed = failed + 1 end
			end
			if isFilterOptionActive(c.btn) then onAfter = onAfter + 1 end
		end
		addLog(string.format("Stat Grades (%s%s): %d chip | bật %d | đổi %d%s", label,
			side == "SACRIFICE" and (" - chỉ " .. key .. " SSS") or "", #list, onAfter, toggled,
			failed > 0 and (" | lỗi " .. failed) or ""))

		local apply = sub(win, "Footer/Buttons/Apply")
		if not apply then return false, "Không thấy nút Apply (" .. label .. ")" end
		local closed = press(apply, "Apply", function() return not shown(win) end, 1.6)
		if not closed then return false, "Bấm Apply nhưng bảng lọc chưa đóng (" .. label .. ")" end
		task.wait(0.45)
		collectionFilteredOnce = true
		if side == "KEEP" then
			transferUnitFilterApplied = true
			PM.keepKey = key .. (cfg.requireTradeable and "T" or "")
		else
			transferTokenFilterApplied = true
			PM.tokKey = key
		end
		addLog("Đã Apply & đóng Filters (" .. label .. ")")
		return true, "filtered"
	end

	-- Thẻ đầu tiên (trên->dưới, trái->phải) trong lưới
	local function firstCard(root, pred)
		local cards = {}
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("GuiButton") and pred(d) and isGuiVisible(d) then
				table.insert(cards, d)
			end
		end
		table.sort(cards, function(a, b)
			local ay, by = math.floor(a.AbsolutePosition.Y / 20), math.floor(b.AbsolutePosition.Y / 20)
			if ay ~= by then return ay < by end
			return a.AbsolutePosition.X < b.AbsolutePosition.X
		end)
		return cards[1], #cards
	end

	local function selectCard(card, verify)
		local ok = press(card, "card", verify, 0.9)
		return ok
	end

	local function itemGrade(rowName)
		local right = sub(G("items/ItemsWindow"), "Right")
		if not right then return "" end
		for _, d in ipairs(right:GetDescendants()) do
			if d.Name == rowName and d:IsA("GuiObject") then
				local g = sub(d, "Top/Grade")
				local tl = g and g:FindFirstChildWhichIsA("TextLabel", true)
				if tl then return TU(tl) end
			end
		end
		return ""
	end

	local function stepFuse()
		local yes = findFusePrompt()
		if not yes then return true, "prompt_gone" end
		for attempt = 1, 3 do
			addLog("Confirm Stat Fusion -> Fuse lần " .. attempt .. "/3")
			local ok = press(yes, "Fuse", function() return findFusePrompt() == nil end, 1.4)
			if ok then
				collectionFilteredOnce = false
				didClearRetry = { KEEP = false, SACRIFICE = false }
				pickingSide = "KEEP"
				lastTransferClickAt = 0
				PM.repick = 0
				addLog("Fuse hoàn tất: popup đã đóng")
				return true, "fused"
			end
			yes = findFusePrompt() or yes
			task.wait(0.4)
		end
		return false, "Fuse chưa hoàn tất: popup vẫn còn sau 3 lần thử"
	end

	local function stepItems()
		local win = G("items/ItemsWindow")
		if not PM.tabDone then
			local tab = sub(win, "Tabs/StatTokens/Button")
			if tab then
				fireButtonNoTouch(tab)
				task.wait(0.4)
			end
			PM.tabDone = true
		end
		local key = getActiveTransferKey()
		if (not transferTokenFilterApplied) or PM.tokKey ~= key then
			local fb = sub(win, "Filters/Button")
			if not fb then return false, "Không thấy nút Filters của Items" end
			addLog("Mở bộ lọc Token (SACRIFICE)")
			if not press(fb, "Filters", itemFilterOpen, 1.4) then
				return false, "Bấm Filters (Items) nhưng bảng lọc không mở"
			end
			return true, "opened_token_filter"
		end
		local grid = sub(win, "GridPanel/Clip/Grid")
		if not grid then return false, "Không thấy lưới Items" end
		local card, n = firstCard(grid, function(d) return d.Parent and d.Parent.Name == "Pop" end)
		if not card then
			return false, "Hết Stat Token " .. key .. " SSS (lưới trống)"
		end
		local rowName = ROWNAME[key]
		addLog("Chọn token đầu tiên (" .. n .. " token)")
		local function gradeOk() return itemGrade(rowName) == "SSS" end
		selectCard(card, gradeOk)
		if not gradeOk() then
			waitUntil(gradeOk, 1.0, 0.15)
		end
		if not gradeOk() then
			return false, "Token đầu không có " .. rowName .. " SSS (đọc '" .. itemGrade(rowName) .. "') - kiểm tra bộ lọc token"
		end
		local use = sub(win, "Right/Actions/UseAtStatTransfer/Button")
		if not use then return false, "Không thấy nút Use của token" end
		if not press(use, "Use", function() return not itemsOpen() end, 1.4) then
			return false, "Bấm Use nhưng cửa sổ Items chưa đóng"
		end
		PM.tabDone = false
		return true, "token_selected"
	end

	local function stepCollection()
		local key = getActiveTransferKey()
		local want = key .. (cfg.requireTradeable and "T" or "")
		if (not transferUnitFilterApplied) or PM.keepKey ~= want then
			local fb = G("collection/grid/Top/FilterButton")
			if not fb then return false, "Không thấy nút Filters của Collection" end
			addLog("Mở bộ lọc KEEP")
			if not press(fb, "Filters", colFilterOpen, 1.4) then
				return false, "Bấm Filters (Collection) nhưng bảng lọc không mở"
			end
			return true, "opened_keep_filter"
		end
		local frames = G("collection/grid/Frames")
		if not frames then return false, "Không thấy lưới unit" end
		if frames:IsA("ScrollingFrame") then
			pcall(function() frames.CanvasPosition = Vector2.new(0, 0) end)
			task.wait(0.15)
		end
		local card, n = firstCard(frames, function(d) return d.Name == "CollectionUnitFrame" end)
		if not card then
			return false, "Hết unit KEEP phù hợp bộ lọc"
		end
		addLog("Chọn unit đầu tiên (" .. n .. " unit)")
		local selBtn = function()
			return sub(G("collection/grid"), "OverviewHost/UnitOverview/Column/Buttons/Equip/Button")
		end
		local function ready()
			local b = selBtn()
			return b ~= nil and isGuiVisible(b)
		end
		selectCard(card, ready)
		waitUntil(ready, 0.8, 0.12)
		local sel = selBtn()
		if not sel then return false, "Không thấy nút Select" end
		if not press(sel, "Select", function() return not colOpen() end, 1.4) then
			return false, "Bấm Select nhưng Collection chưa đóng"
		end
		return true, "keep_selected"
	end

	local function openSlot(side, opener, name)
		local hit = sub(side, "Slot/Box/Hit")
		if not hit then return false, "Không thấy ô " .. name end
		if not press(hit, name, opener, 1.6) then
			return false, "Bấm ô " .. name .. " nhưng cửa sổ chọn không mở"
		end
		return true
	end

	local function stepMain()
		local keep = RC() and RC():FindFirstChild("Right")
		local sac = RC() and RC():FindFirstChild("Left")
		if (not keep) or (not sac) then return false, "Không đọc được Left/Right của Stat Transfer" end
		local key = getActiveTransferKey()
		local row = ROWNAME[key]

		if sideEmpty(keep) then
			addLog("KEEP trống -> mở Collection")
			local ok, err = openSlot(keep, colOpen, "KEEP")
			if not ok then return false, err end
			return true, "opened_keep"
		end
		if gradeOf(keep, row) == "SSS" then
			PM.repick = PM.repick + 1
			if PM.repick > 3 then
				return false, "Unit KEEP luôn đã SSS " .. row .. " sau nhiều lần chọn lại - kiểm tra bộ lọc KEEP"
			end
			addLog("Unit KEEP đã SSS " .. row .. " -> chọn unit khác")
			local ok, err = openSlot(keep, colOpen, "KEEP")
			if not ok then return false, err end
			return true, "reopened_keep"
		end
		if sideEmpty(sac) then
			addLog("SACRIFICE trống -> mở Items (Stat Token)")
			local ok, err = openSlot(sac, itemsOpen, "SACRIFICE")
			if not ok then return false, err end
			return true, "opened_sacrifice"
		end
		local sacSub = T(sac:FindFirstChild("Sub"))
		if not string.find(sacSub, "used up", 1, true) then
			return false, "SACRIFICE không phải Stat Token (Sub='" .. sacSub .. "') - dừng để tránh mất unit"
		end
		if gradeOf(sac, row) ~= "SSS" then
			return false, "Token ở SACRIFICE không có " .. row .. " SSS (đọc '" .. gradeOf(sac, row) .. "')"
		end

		PM.repick = 0
		local function feeOn()
			local c = feeText()
			return c ~= "" and c ~= "0"
		end
		if not feeOn() then
			local rowHit = sub(sac, row .. "/Card/Hit")
			if not rowHit then return false, "Không thấy nút dòng " .. row end
			addLog("Chọn dòng " .. row .. " ở SACRIFICE")
			press(rowHit, row, feeOn, 1.4)
		end
		if not feeOn() then
			return false, "Chọn dòng " .. row .. " nhưng phí Transfer vẫn là 0"
		end
		addLog("Phí Transfer: " .. feeText())

		local tbtn = sub(RC(), "Footer/Transfer/Button")
		if not tbtn then return false, "Không thấy nút Transfer" end
		addLog("Bấm Transfer")
		lastTransferClickAt = os.clock()
		local got = press(tbtn, "Transfer", function() return findFusePrompt() ~= nil end, 3.5)
		if not got then
			return false, "Đã bấm Transfer nhưng không xuất hiện Confirm Stat Fusion"
		end
		return true, "confirm_popup"
	end

	function PM.step()
		if findFusePrompt() then return stepFuse() end
		if itemFilterOpen() then return applyFilter("SACRIFICE") end
		if colFilterOpen() then return applyFilter("KEEP") end
		if itemsOpen() then return stepItems() end
		if colOpen() then return stepCollection() end
		if fuseOpen() then return stepMain() end
		return nil
	end
end

local function stepTransferLegacy()
	local items = scanVisibleLabels()

	-- 1) Popup Confirm Stat Fusion: thử Fuse tối đa 3 lần, chỉ xác nhận xong khi popup đóng.
	if hasConfirmFusionPopup(items) then
		for attempt = 1, 3 do
			local popItems = scanVisibleLabels()
			-- Gộp toàn bộ chữ của popup (chữ có thể bị tách nhiều label), bỏ khoảng trắng/dấu để so khớp.
			local parts = {}
			for _, it in ipairs(popItems) do
				for _, t in ipairs(it.texts) do
					table.insert(parts, t)
				end
			end
			local joined = string.gsub(string.lower(table.concat(parts, " ")), "[^%w]", "")
			if not (string.find(joined, "usedup", 1, true) or string.find(joined, "willbeused", 1, true)) then
				addLog("Lưu ý: không thấy dòng cảnh báo 'used up' nhưng popup đúng là Confirm Stat Fusion -> vẫn Fuse")
			end
			local btnFuse = findFusePrompt() or findButtonStrict(popItems, { "fuse", "confirm", "xác nhận" }, { "fuse" }, nil, 15)
			if not btnFuse then
				btnFuse = findFusePairLeftButton()
				if btnFuse then
					addLog("Tìm nút Fuse theo cấu trúc (cặp 2 nút giữa màn hình): " .. btnFuse.Name)
				end
			end
			if not btnFuse then
				return false, "Có popup Confirm Stat Fusion nhưng không tìm thấy nút Fuse"
			end
			addLog("Confirm Stat Fusion -> Fuse lần " .. attempt .. "/3")
			local clicked
			if attempt == 2 then
				addLog("Fuse lần 2 -> bắn mọi signal lên nút + cha + con")
				clicked = fireAllSignalsOn(btnFuse)
			elseif attempt >= 3 and Touch.getVim() then
				addLog("NO-TOUCH Fuse chưa đóng popup -> dùng Touch Fuse")
				clicked = Touch.tapButton(btnFuse, "Fuse", function()
					return not hasConfirmFusionPopup(scanVisibleLabels())
				end, true)
			else
				clicked = clickNoTouch(btnFuse)
			end
			if clicked then
				local closed = waitUntil(function()
					return not hasConfirmFusionPopup(scanVisibleLabels())
				end, 1.6, 0.18)
				if closed then
					collectionFilteredOnce = false
					didClearRetry = { KEEP = false, SACRIFICE = false }
					pickingSide = "KEEP"
					lastTransferClickAt = 0
					addLog("Fuse hoàn tất: popup đã đóng")
					return true, "fused"
				end
			end
			task.wait(0.55 + (attempt * 0.10))
		end
		return false, "Fuse chưa hoàn tất: popup vẫn còn sau 3 lần thử"
	end

	-- 2) Popup Filters (NO-TOUCH)
	if isFiltersModalOpen(items) then
		return applyFiltersForSide(pickingSide, false)
	end

	-- 3) Màn Collection (dùng Touch riêng nếu cfg.touchForSelect = true)
	if isCollectionOpen(items) then
		clearStaleSearchBoxes(playerGui, false)
		local targetSide = pickingSide
		local filterAlreadyApplied = (targetSide == "KEEP") and transferUnitFilterApplied or (targetSide == "SACRIFICE") and transferTokenFilterApplied

		if not filterAlreadyApplied then
			local btnFilter = findButtonStrict(items, { "filters", "bộ lọc" }, { "filters", "bộ lọc" }, nil, 20)
			if not btnFilter then
				return false, "Không thấy nút Filters trong Collection"
			end
			addLog("Bước 1/3 (" .. pickingSide .. "): Mở Filters")
			local opened = false
			for _, ev in ipairs({ "AUTO", "MouseButton1Click", "DOWN_UP" }) do
				clickNoTouch(btnFilter, (ev ~= "AUTO") and ev or nil)
				opened = waitUntil(function()
					return isFiltersModalOpen(scanVisibleLabels())
				end, 1.5, 0.22)
				if opened then break end
			end
			if not opened then
				return false, "Bấm Filters nhưng bảng lọc không mở"
			end
			return true, "opened_filter"
		end

		if not Touch.needSlotFirst then
			local selCands = collectSelectCandidates(items)
			if #selCands > 0 then
				addLog("Bước 3/3 (" .. targetSide .. "): " .. (cfg.touchForSelect and "Touch" or "NO-TOUCH") .. " thẳng Select")
				local closed, evSel = clickSelectSmart(selCands)
				addLog("Kết quả Select: " .. tostring(closed) .. " [" .. tostring(evSel) .. "]")
				if closed then
					if waitVerifySlotStillEmpty(targetSide) then
						Touch.needSlotFirst = true
						addLog("Select đóng nhưng " .. targetSide .. " vẫn trống -> bật chế độ Touch Slot #1 trước rồi Select.")
						return false, targetSide .. " trống sau Select -> sẽ tự chọn Slot #1 trước"
					end
					collectionFilteredOnce = false
					didClearRetry[targetSide] = false
					pickingSide = (targetSide == "KEEP") and "SACRIFICE" or "KEEP"
					return true, "selected_" .. string.lower(targetSide)
				end
				addLog("Select chưa đóng Collection -> thử Slot #1 rồi Select.")
			else
				addLog("Chưa thấy nút Select -> thử chọn Slot #1 trước.")
			end
		end

		local slots, ownerScroll = nil, nil
		waitUntil(function()
			local s, sf = findUnitSlots()
			if #s > 0 then
				slots = s
				ownerScroll = sf
				return true
			end
			return false
		end, 2.0, 0.22)

		if ownerScroll then
			pcall(function() ownerScroll.CanvasPosition = Vector2.new(0, 0) end)
			task.wait(0.22)
			slots = findUnitSlots()
		end

		if (not slots) or #slots == 0 then
			logCollectionScrolls()
			if not didClearRetry[targetSide] then
				didClearRetry[targetSide] = true
				local btnFilter = findButtonStrict(scanVisibleLabels(), { "filters", "bộ lọc" }, { "filters", "bộ lọc" }, nil, 20)
				if btnFilter then
					addLog("Collection trống 0 unit (" .. targetSide .. ") -> mở Filters để Clear & lọc lại")
					clickNoTouch(btnFilter)
					local opened = waitUntil(function()
						return isFiltersModalOpen(scanVisibleLabels())
					end, 1.5, 0.22)
					if opened then
						return applyFiltersForSide(targetSide, true)
					end
				end
			end
			return false, "Không bấm được Select và không thấy Slot #1 (" .. targetSide .. ")"
		end

		local firstSlot = slots[1]
		ensureVisibleInScroll(ownerScroll, firstSlot)
		local okSlot, evSlot
		if cfg.touchForSelect then
			addLog("Bước 3/3 (" .. targetSide .. "): Touch Slot #1 (" .. firstSlot.Name .. ") | thấy " .. #slots .. " unit")
			okSlot, evSlot = Touch.tapSlot(firstSlot)
		else
			local evToTry = SLOT_EVENTS[slotEventIdx] or "Activated"
			addLog("Dự phòng Slot #1 (" .. firstSlot.Name .. ") | thấy " .. #slots .. " unit | thử=" .. evToTry)
			okSlot, evSlot = clickSlotNoTouch(firstSlot, evToTry)
		end
		addLog("Kết quả Slot #1: " .. tostring(okSlot) .. " [" .. tostring(evSlot) .. "]")
		task.wait(0.38)

		local afterPickItems = scanVisibleLabels()
		if not isCollectionOpen(afterPickItems) then
			if waitVerifySlotStillEmpty(targetSide) then
				logSlotStructure(firstSlot)
				if cfg.touchForSelect then
					Touch.slotTryIdx = (Touch.slotTryIdx % #SLOT_TOUCH_MODES) + 1
				else
					slotEventIdx = (slotEventIdx % #SLOT_EVENTS) + 1
				end
				return false, targetSide .. " vẫn trống sau khi chạm Slot #1 (" .. tostring(evSlot) .. ")"
			end
			collectionFilteredOnce = false
			didClearRetry[targetSide] = false
			pickingSide = (targetSide == "KEEP") and "SACRIFICE" or "KEEP"
			return true, "selected_" .. string.lower(targetSide)
		end

		local selAfter = collectSelectCandidates(afterPickItems)
		if #selAfter > 0 then
			local closed, evSel = clickSelectSmart(selAfter)
			addLog("Select sau Slot #1: " .. tostring(closed) .. " [" .. tostring(evSel) .. "]")
			if closed then
				if waitVerifySlotStillEmpty(targetSide) then
					logSlotStructure(firstSlot)
					if cfg.touchForSelect then
						Touch.slotTryIdx = (Touch.slotTryIdx % #SLOT_TOUCH_MODES) + 1
					else
						slotEventIdx = (slotEventIdx % #SLOT_EVENTS) + 1
					end
					return false, targetSide .. " vẫn trống sau Select (" .. tostring(evSel) .. ")"
				end
				collectionFilteredOnce = false
				didClearRetry[targetSide] = false
				pickingSide = (targetSide == "KEEP") and "SACRIFICE" or "KEEP"
				return true, "selected_" .. string.lower(targetSide)
			end
		end

		logSlotStructure(firstSlot)
		if cfg.touchForSelect then
			Touch.slotTryIdx = (Touch.slotTryIdx % #SLOT_TOUCH_MODES) + 1
		else
			slotEventIdx = (slotEventIdx % #SLOT_EVENTS) + 1
		end
		return false, "Đã chạm Select nhưng Collection chưa đóng (" .. targetSide .. ")"
	end

	-- 4) Nền Stat Transfer
	if isStatTransferScreen(items) then
		local slotState = getTransferSlotState(items)

		if slotState.keepEmpty then
			if triggerTransferBoxOpenNoTouch(items, "KEEP") then
				collectionFilteredOnce = false
				local opened = waitUntil(function()
					return isCollectionOpen(scanVisibleLabels()) or isFiltersModalOpen(scanVisibleLabels())
				end, 1.5, 0.22)
				if opened then
					return true, "opened_keep_pool"
				end
				return false, "Đã kích hoạt Keep nhưng Collection không mở"
			end
			return false, "Không mở được Keep an toàn"
		end

		if slotState.sacrificeEmpty then
			if triggerTransferBoxOpenNoTouch(items, "SACRIFICE") then
				collectionFilteredOnce = false
				local opened = waitUntil(function()
					return isCollectionOpen(scanVisibleLabels()) or isFiltersModalOpen(scanVisibleLabels())
				end, 1.5, 0.22)
				if opened then
					return true, "opened_sacrifice_pool"
				end
				return false, "Đã kích hoạt Sacrifice nhưng Collection không mở"
			end
			return false, "Không mở được Sacrifice an toàn"
		end

		local sssRows, activeKey = findSacrificeStatButtons(items)
		if #sssRows == 0 then
			return false, "Không thấy dòng " .. activeKey .. " SSS bên Sacrifice"
		end
		if keepAlreadyHasSSS(items, activeKey) then
			return false, "KEEP đã có " .. activeKey .. " SSS; bỏ qua unit này để tránh chuyển trùng"
		end

		local targetRow = sssRows[1]
		addLog("Chọn dòng SSS duy nhất để chuyển: " .. targetRow.key)
		if not clickTransferStatRow(targetRow) then
			return false, "Không bấm được dòng SSS " .. targetRow.key .. " (xem tab LOG)"
		end
		task.wait(0.32)

		local afterItems = scanVisibleLabels()
		local btnTransfer = findButtonStrict(afterItems, { "transfer" }, { "transfer" }, { "stat transfer" }, 18)
		if not btnTransfer then
			return false, "Không thấy nút Transfer"
		end
		-- Theo tài liệu, phải thấy phí xem trước 25,000 coin trước khi gửi lệnh.
		local hasExpectedFee = false
		for _, it in ipairs(afterItems) do
			for _, t in ipairs(it.texts) do
				local compact = string.gsub(string.lower(t), "%s+", "")
				if string.find(compact, "25,000", 1, true) or string.find(compact, "25000", 1, true) then
					hasExpectedFee = true
					break
				end
			end
			if hasExpectedFee then break end
		end
		if not hasExpectedFee then
			return false, "Không nhận diện được phí xem trước 25,000 coin; chưa bấm Transfer để tránh trừ nhầm"
		end

		addLog("Đã thấy phí xem trước 25,000 coin; bấm Transfer")
		lastTransferClickAt = os.clock()
		local transferClicked = clickNoTouch(btnTransfer)
		if not transferClicked then
			return false, "Không kích hoạt được nút Transfer"
		end

		local gotPopup = waitUntil(function()
			return hasConfirmFusionPopup(scanVisibleLabels())
		end, 4.5, 0.18)
		if not gotPopup then
			return false, "Đã bấm Transfer nhưng không xuất hiện Confirm Stat Fusion; chưa xác nhận đã chuyển"
		end

		-- Để vòng kế tiếp xử lý popup bằng nhánh Fuse có retry và xác minh đóng popup.
		return true, "confirm_popup"
	end

	return false, "Hãy mở Stat Transfer hoặc Collection trước khi chạy"
end

local function stepTransferOnce()
	if cfg.usePathMode ~= false and PathMode.available() then
		local ok, a, b = pcall(PathMode.step)
		if not ok then
			addLog("Path mode lỗi: " .. tostring(a) .. " -> dùng chế độ quét chữ")
			return stepTransferLegacy()
		end
		if a ~= nil then return a, b end
		-- không nhận ra màn hình nào bằng path: thử chế độ quét chữ
	end
	return stepTransferLegacy()
end

-- ==================== TẠO UI NỔI TRONG GAME ====================
screenGui = Instance.new("ScreenGui")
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

do
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(51, 65, 85)
	stroke.Thickness = 1.5
	stroke.Parent = mainFrame

	ui.topBar = Instance.new("Frame")
	ui.topBar.Size = UDim2.new(1, -14, 0, 30)
	ui.topBar.Position = UDim2.new(0, 7, 0, 5)
	ui.topBar.BackgroundTransparency = 1
	ui.topBar.Parent = mainFrame

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Text = "AUTO REROLL & TRANSFER"
	titleLbl.Size = UDim2.new(1, -70, 1, 0)
	titleLbl.BackgroundTransparency = 1
	titleLbl.TextColor3 = Color3.fromRGB(253, 224, 71)
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 13
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Parent = ui.topBar

	ui.btnMin = makeBtn(ui.topBar, "_", Color3.fromRGB(51, 65, 85), UDim2.new(0, 30, 0, 26), UDim2.new(1, -64, 0, 2))
	ui.btnClose = makeBtn(ui.topBar, "X", Color3.fromRGB(185, 28, 28), UDim2.new(0, 30, 0, 26), UDim2.new(1, -30, 0, 2))
end

statusLbl = Instance.new("TextLabel")
statusLbl.Text = "v6.2 sẵn sàng (Fix Worthiness đa clone | Touch Convert) | Roll: 0"
statusLbl.Size = UDim2.new(1, -14, 0, 32)
statusLbl.Position = UDim2.new(0, 7, 0, 38)
statusLbl.BackgroundColor3 = Color3.fromRGB(30, 41, 59)
statusLbl.TextColor3 = Color3.fromRGB(241, 245, 249)
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.Parent = mainFrame
addCorner(statusLbl, 6)

do
	local tabBar = Instance.new("Frame")
	tabBar.Size = UDim2.new(1, -14, 0, 28)
	tabBar.Position = UDim2.new(0, 7, 0, 75)
	tabBar.BackgroundTransparency = 1
	tabBar.Parent = mainFrame

	ui.tabRun = makeBtn(tabBar, "CHẠY", Color3.fromRGB(2, 132, 199), UDim2.new(0.24, 0, 1, 0), UDim2.new(0, 0, 0, 0))
	ui.tabTrf = makeBtn(tabBar, "CHUYỂN", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.253, 0, 0, 0))
	ui.tabCfg = makeBtn(tabBar, "CÀI ĐẶT", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.506, 0, 0, 0))
	ui.tabLog = makeBtn(tabBar, "LOG", Color3.fromRGB(51, 65, 85), UDim2.new(0.24, 0, 1, 0), UDim2.new(0.76, 0, 0, 0))

	local contentFrame = Instance.new("Frame")
	contentFrame.Size = UDim2.new(1, -14, 1, -114)
	contentFrame.Position = UDim2.new(0, 7, 0, 108)
	contentFrame.BackgroundTransparency = 1
	contentFrame.Parent = mainFrame

	ui.pageRun = Instance.new("Frame")
	ui.pageRun.Size = UDim2.new(1, 0, 1, 0)
	ui.pageRun.BackgroundTransparency = 1
	ui.pageRun.Parent = contentFrame

	ui.btnToggleRun = makeBtn(ui.pageRun, "BẮT ĐẦU QUAY", Color3.fromRGB(21, 128, 61), UDim2.new(1, 0, 0, 34), UDim2.new(0, 0, 0, 0))
	ui.btnToggleRun.TextSize = 13

	ui.btnTestRead = makeBtn(ui.pageRun, "ĐỌC THỬ", Color3.fromRGB(109, 40, 217), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 38))
	ui.btnTestSwitch = makeBtn(ui.pageRun, "THỬ SLOT #1", Color3.fromRGB(67, 56, 202), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 38))
	ui.btnTestFilter = makeBtn(ui.pageRun, "THỬ LỌC", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 38))

	ui.btnCheckApi = makeBtn(ui.pageRun, "Check API", Color3.fromRGB(14, 116, 144), UDim2.new(0.48, 0, 0, 26), UDim2.new(0, 0, 0, 68))
	ui.btnAutoSwitch = makeBtn(ui.pageRun, "Đổi Slot #1: BẬT", Color3.fromRGB(124, 58, 237), UDim2.new(0.48, 0, 0, 26), UDim2.new(0.52, 0, 0, 68))

	ui.btnAutoTele = makeBtn(ui.pageRun, "Tự tele bệ Stat: TẮT", Color3.fromRGB(71, 85, 105), UDim2.new(1, 0, 0, 25), UDim2.new(0, 0, 0, 98))
	ui.btnAutoFilter = makeBtn(ui.pageRun, "Lọc đầu tiên (>=100%): BẬT", Color3.fromRGB(15, 118, 110), UDim2.new(1, 0, 0, 25), UDim2.new(0, 0, 0, 126))

	local lblLines = Instance.new("TextLabel")
	lblLines.Text = "Phân biệt dòng săn SSS:"
	lblLines.Size = UDim2.new(1, 0, 0, 16)
	lblLines.Position = UDim2.new(0, 0, 0, 154)
	lblLines.BackgroundTransparency = 1
	lblLines.TextColor3 = Color3.fromRGB(147, 197, 253)
	lblLines.Font = Enum.Font.GothamBold
	lblLines.TextSize = 11
	lblLines.TextXAlignment = Enum.TextXAlignment.Left
	lblLines.Parent = ui.pageRun

	ui.btnDmg = makeBtn(ui.pageRun, "DMG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 172))
	ui.btnSpa = makeBtn(ui.pageRun, "SPA: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 172))
	ui.btnRng = makeBtn(ui.pageRun, "RNG: BẬT", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 172))

	ui.pageTrf = Instance.new("Frame")
	ui.pageTrf.Size = UDim2.new(1, 0, 1, 0)
	ui.pageTrf.BackgroundTransparency = 1
	ui.pageTrf.Visible = false
	ui.pageTrf.Parent = contentFrame

	ui.btnToggleTransfer = makeBtn(ui.pageTrf, "BẮT ĐẦU CHUYỂN STAT", Color3.fromRGB(217, 119, 6), UDim2.new(1, 0, 0, 32), UDim2.new(0, 0, 0, 0))
	ui.btnToggleTransfer.TextSize = 12

	ui.btnStepTransfer = makeBtn(ui.pageTrf, "CHẠY 1 BƯỚC", Color3.fromRGB(37, 99, 235), UDim2.new(0.48, 0, 0, 26), UDim2.new(0, 0, 0, 36))
	ui.btnTradeToggle = makeBtn(ui.pageTrf, "Tradeable: BẬT", Color3.fromRGB(15, 118, 110), UDim2.new(0.48, 0, 0, 26), UDim2.new(0.52, 0, 0, 36))

	local lblPhases = Instance.new("TextLabel")
	lblPhases.Text = "Lọc nhanh Filters (chỉ bật 1 ô SSS):"
	lblPhases.Size = UDim2.new(1, 0, 0, 18)
	lblPhases.Position = UDim2.new(0, 0, 0, 66)
	lblPhases.BackgroundTransparency = 1
	lblPhases.TextColor3 = Color3.fromRGB(147, 197, 253)
	lblPhases.Font = Enum.Font.GothamBold
	lblPhases.TextSize = 11
	lblPhases.TextXAlignment = Enum.TextXAlignment.Left
	lblPhases.Parent = ui.pageTrf

	ui.btnPhase1 = makeBtn(ui.pageTrf, "PHA 1: DMG", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 86))
	ui.btnPhase2 = makeBtn(ui.pageTrf, "PHA 2: RNG", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 86))
	ui.btnPhase3 = makeBtn(ui.pageTrf, "PHA 3: SPA", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 86))
	ui.btnPhase1.TextSize = 10
	ui.btnPhase2.TextSize = 10
	ui.btnPhase3.TextSize = 10

	local lblTrfRows = Instance.new("TextLabel")
	lblTrfRows.Text = "Chọn 1 dòng SSS (lọc & chuyển):"
	lblTrfRows.Size = UDim2.new(1, 0, 0, 18)
	lblTrfRows.Position = UDim2.new(0, 0, 0, 118)
	lblTrfRows.BackgroundTransparency = 1
	lblTrfRows.TextColor3 = Color3.fromRGB(253, 224, 71)
	lblTrfRows.Font = Enum.Font.GothamBold
	lblTrfRows.TextSize = 11
	lblTrfRows.TextXAlignment = Enum.TextXAlignment.Left
	lblTrfRows.Parent = ui.pageTrf

	ui.btnTrfDmg = makeBtn(ui.pageTrf, "DMG: ---", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0, 0, 0, 138))
	ui.btnTrfSpa = makeBtn(ui.pageTrf, "SPA: ---", Color3.fromRGB(71, 85, 105), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.34, 0, 0, 138))
	ui.btnTrfRng = makeBtn(ui.pageTrf, "RNG: CHỌN", Color3.fromRGB(4, 120, 87), UDim2.new(0.32, 0, 0, 26), UDim2.new(0.68, 0, 0, 138))

	ui.btnTestSelect = makeBtn(ui.pageTrf, "TEST SELECT", Color3.fromRGB(21, 128, 61), UDim2.new(0.32, 0, 0, 24), UDim2.new(0, 0, 0, 170))
	ui.btnTouchToggle = makeBtn(ui.pageTrf, "Touch: BẬT", Color3.fromRGB(124, 58, 237), UDim2.new(0.32, 0, 0, 24), UDim2.new(0.34, 0, 0, 170))
	ui.btnTelePadManual = makeBtn(ui.pageTrf, "TELE BỆ", Color3.fromRGB(51, 65, 85), UDim2.new(0.32, 0, 0, 24), UDim2.new(0.68, 0, 0, 170))
	ui.btnTestSelect.TextSize = 10
	ui.btnTouchToggle.TextSize = 10
	ui.btnTelePadManual.TextSize = 10

	ui.pageCfg = Instance.new("ScrollingFrame")
	ui.pageCfg.Size = UDim2.new(1, 0, 1, 0)
	ui.pageCfg.CanvasSize = UDim2.new(0, 0, 0, 225)
	ui.pageCfg.ScrollBarThickness = 3
	ui.pageCfg.BackgroundTransparency = 1
	ui.pageCfg.Visible = false
	ui.pageCfg.Parent = contentFrame

	ui.pageLog = Instance.new("Frame")
	ui.pageLog.Size = UDim2.new(1, 0, 1, 0)
	ui.pageLog.BackgroundTransparency = 1
	ui.pageLog.Visible = false
	ui.pageLog.Parent = contentFrame

	ui.btnScanUI = makeBtn(ui.pageLog, "QUÉT UI", Color3.fromRGB(180, 83, 9), UDim2.new(0.32, 0, 0, 28), UDim2.new(0, 0, 0, 0))
	ui.btnCopyLog = makeBtn(ui.pageLog, "COPY LOG", Color3.fromRGB(29, 78, 216), UDim2.new(0.32, 0, 0, 28), UDim2.new(0.34, 0, 0, 0))
	ui.btnClearLog = makeBtn(ui.pageLog, "XÓA LOG", Color3.fromRGB(153, 27, 27), UDim2.new(0.32, 0, 0, 28), UDim2.new(0.68, 0, 0, 0))

	local logScroll = Instance.new("ScrollingFrame")
	ui.btnDumpBtns = makeBtn(ui.pageLog, "DUMP NÚT (path)", Color3.fromRGB(21, 128, 61), UDim2.new(1, 0, 0, 26), UDim2.new(0, 0, 0, 32))
	logScroll.Size = UDim2.new(1, 0, 1, -64)
	logScroll.Position = UDim2.new(0, 0, 0, 62)
	logScroll.BackgroundColor3 = Color3.fromRGB(15, 23, 42)
	logScroll.ScrollBarThickness = 5
	logScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	logScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	logScroll.Parent = ui.pageLog
	addCorner(logScroll, 6)

	logLbl = Instance.new("TextLabel")
	logLbl.Text = "Sẵn sàng (v6.2: Fix Worthiness đa clone + Touch Convert + Fix thẻ Sacrifice)."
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
end

local function refreshAutoFilterBtn()
	ui.btnAutoFilter.Text = "Lọc đầu tiên (>=" .. tostring(cfg.minPercent) .. "%): " .. (cfg.autoFilter and "BẬT" or "TẮT")
	ui.btnAutoFilter.BackgroundColor3 = cfg.autoFilter and Color3.fromRGB(15, 118, 110) or Color3.fromRGB(71, 85, 105)
end

local function addStepperRow(yPos, labelText, getVal, onDelta)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 32)
	row.Position = UDim2.new(0, 0, 0, yPos)
	row.BackgroundTransparency = 1
	row.Parent = ui.pageCfg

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

makeDraggable(ui.topBar, mainFrame)
makeDraggable(fabBtn, fabBtn, function()
	isCollapsed = false
	fabBtn.Visible = false
	mainFrame.Visible = true
end)

local function switchTab(name)
	ui.pageRun.Visible = (name == "RUN")
	ui.pageTrf.Visible = (name == "TRF")
	ui.pageCfg.Visible = (name == "CFG")
	ui.pageLog.Visible = (name == "LOG")
	ui.tabRun.BackgroundColor3 = (name == "RUN") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
	ui.tabTrf.BackgroundColor3 = (name == "TRF") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
	ui.tabCfg.BackgroundColor3 = (name == "CFG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
	ui.tabLog.BackgroundColor3 = (name == "LOG") and Color3.fromRGB(2, 132, 199) or Color3.fromRGB(51, 65, 85)
end

local function cleanup()
	isRunning = false
	isTransferRunning = false
	for _, conn in ipairs(cleanupConns) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(cleanupConns)
	safeDestroyExisting(uiParent, "ACX_TouchDot")
	if screenGui and screenGui.Parent then
		pcall(function() screenGui:Destroy() end)
	end
end
_G.ACX_AutoStatReroll_Cleanup = cleanup

ui.tabRun.MouseButton1Click:Connect(function() switchTab("RUN") end)
ui.tabTrf.MouseButton1Click:Connect(function() switchTab("TRF") end)
ui.tabCfg.MouseButton1Click:Connect(function() switchTab("CFG") end)
ui.tabLog.MouseButton1Click:Connect(function() switchTab("LOG") end)

ui.btnMin.MouseButton1Click:Connect(function()
	isCollapsed = true
	mainFrame.Visible = false
	fabBtn.Visible = true
end)

ui.btnClose.MouseButton1Click:Connect(cleanup)

ui.btnCheckApi.MouseButton1Click:Connect(function()
	local hasGC = (type(getconnections) == "function")
	local hasFS = (type(firesignal) == "function")
	local hasCB = (type(setclipboard) == "function")
	local hasVim = (Touch.getVim() ~= nil)
	local tDet = Touch.detected and (Touch.detected.mode .. (Touch.detected.alt and "+alt" or "")) or "?"
	local msg = string.format(
		"API | GC:%s | FS:%s | VIM:%s | CB:%s | Touch:%s | Slot1st:%s | ConvT:%s | Stat:%s",
		hasGC and "OK" or "X",
		hasFS and "OK" or "X",
		hasVim and "OK" or "X",
		hasCB and "OK" or "X",
		tDet,
		tostring(Touch.needSlotFirst),
		tostring(cfg.touchForConvert),
		getActiveTransferKey()
	)
	addLog(msg)
	setStatus((hasVim or hasGC or hasFS) and ("VIM:" .. (hasVim and "OK" or "X") .. " | GC:" .. (hasGC and "OK" or "X")) or "Thiếu API!")
end)

ui.btnAutoSwitch.MouseButton1Click:Connect(function()
	cfg.autoSwitch = not cfg.autoSwitch
	ui.btnAutoSwitch.Text = "Đổi Slot #1: " .. (cfg.autoSwitch and "BẬT" or "TẮT")
	ui.btnAutoSwitch.BackgroundColor3 = cfg.autoSwitch and Color3.fromRGB(124, 58, 237) or Color3.fromRGB(71, 85, 105)
end)

ui.btnAutoTele.MouseButton1Click:Connect(function()
	cfg.autoTeleport = not cfg.autoTeleport
	ui.btnAutoTele.Text = "Tự tele bệ Stat: " .. (cfg.autoTeleport and "BẬT" or "TẮT")
	ui.btnAutoTele.BackgroundColor3 = cfg.autoTeleport and Color3.fromRGB(3, 105, 161) or Color3.fromRGB(71, 85, 105)
	addLog("Tự tele bệ Stat: " .. (cfg.autoTeleport and "BẬT" or "TẮT"))
end)

ui.btnAutoFilter.MouseButton1Click:Connect(function()
	cfg.autoFilter = not cfg.autoFilter
	refreshAutoFilterBtn()
	addLog("Lọc đầu tiên: " .. (cfg.autoFilter and "BẬT" or "TẮT"))
end)

ui.btnTradeToggle.MouseButton1Click:Connect(function()
	cfg.requireTradeable = not cfg.requireTradeable
	ui.btnTradeToggle.Text = "Tradeable: " .. (cfg.requireTradeable and "BẬT" or "TẮT")
	ui.btnTradeToggle.BackgroundColor3 = cfg.requireTradeable and Color3.fromRGB(15, 118, 110) or Color3.fromRGB(71, 85, 105)
	addLog("Lọc Tradeable: " .. (cfg.requireTradeable and "BẬT" or "TẮT"))
end)

ui.btnTouchToggle.MouseButton1Click:Connect(function()
	cfg.touchForSelect = not cfg.touchForSelect
	ui.btnTouchToggle.Text = "Touch: " .. (cfg.touchForSelect and "BẬT" or "TẮT")
	ui.btnTouchToggle.BackgroundColor3 = cfg.touchForSelect and Color3.fromRGB(124, 58, 237) or Color3.fromRGB(71, 85, 105)
	addLog("Touch (Collection + fallback Sacrifice): " .. (cfg.touchForSelect and "BẬT" or "TẮT"))
end)

local function refreshTargetBtns()
	ui.btnDmg.Text = "DMG: " .. (cfg.targetDmg and "BẬT" or "TẮT")
	ui.btnDmg.BackgroundColor3 = cfg.targetDmg and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	ui.btnSpa.Text = "SPA: " .. (cfg.targetSpa and "BẬT" or "TẮT")
	ui.btnSpa.BackgroundColor3 = cfg.targetSpa and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	ui.btnRng.Text = "RNG: " .. (cfg.targetRng and "BẬT" or "TẮT")
	ui.btnRng.BackgroundColor3 = cfg.targetRng and Color3.fromRGB(4, 120, 87) or Color3.fromRGB(71, 85, 105)
	syncTransferBtnsUI()
end

ui.btnDmg.MouseButton1Click:Connect(function() cfg.targetDmg = not cfg.targetDmg; refreshTargetBtns() end)
ui.btnSpa.MouseButton1Click:Connect(function() cfg.targetSpa = not cfg.targetSpa; refreshTargetBtns() end)
ui.btnRng.MouseButton1Click:Connect(function() cfg.targetRng = not cfg.targetRng; refreshTargetBtns() end)

-- Radio 1 nút duy nhất cho tab CHUYỂN
ui.btnTrfDmg.MouseButton1Click:Connect(function() setSingleTransferTarget("DMG") end)
ui.btnTrfSpa.MouseButton1Click:Connect(function() setSingleTransferTarget("SPA") end)
ui.btnTrfRng.MouseButton1Click:Connect(function() setSingleTransferTarget("RNG") end)

ui.btnPhase1.MouseButton1Click:Connect(function() task.spawn(function() applyFilterPhase(1) end) end)
ui.btnPhase2.MouseButton1Click:Connect(function() task.spawn(function() applyFilterPhase(2) end) end)
ui.btnPhase3.MouseButton1Click:Connect(function() task.spawn(function() applyFilterPhase(3) end) end)

ui.btnTestSelect.MouseButton1Click:Connect(function()
	task.spawn(function()
		local cands = collectSelectCandidates(scanVisibleLabels())
		if #cands == 0 then
			setStatus("Không tìm thấy nút Select đang hiện!")
			addLog("TEST SELECT: 0 ứng viên (hãy mở màn Collection trước)")
			return
		end
		local label = cfg.touchForSelect and "Touch" or "NO-TOUCH"
		setStatus("Đang " .. label .. " Select...")
		local closed, evUsed = clickSelectSmart(cands)
		if closed then
			local onTrf = waitUntil(function()
				return isStatTransferScreen(scanVisibleLabels())
			end, 0.8, 0.2)
			if onTrf then
				local st = getTransferSlotState(scanVisibleLabels())
				if st.keepEmpty and st.sacrificeEmpty then
					Touch.needSlotFirst = true
					setStatus("Select đóng nhưng KEEP vẫn trống! (đã bật Touch Slot #1 trước)")
					addLog("TEST SELECT: đóng Collection nhưng KEEP vẫn trống -> bật needSlotFirst=true [" .. tostring(evUsed) .. "]")
					return
				end
			end
			setStatus("Select OK [" .. tostring(evUsed) .. "]!")
			addLog("TEST SELECT thành công [" .. tostring(evUsed) .. "]")
		else
			setStatus("Select CHƯA đóng Collection (xem tab LOG)")
			addLog("TEST SELECT thất bại | cuối: " .. tostring(evUsed))
		end
	end)
end)

ui.btnTelePadManual.MouseButton1Click:Connect(function()
	task.spawn(function()
		teleportToStatPad()
	end)
end)

local function stopLoop(reason)
	isRunning = false
	ui.btnToggleRun.Text = "BẮT ĐẦU QUAY"
	ui.btnToggleRun.BackgroundColor3 = Color3.fromRGB(21, 128, 61)
	if reason then
		setStatus(reason)
		addLog(reason)
	end
end

local function stopTransfer(reason)
	isTransferRunning = false
	ui.btnToggleTransfer.Text = "BẮT ĐẦU CHUYỂN STAT"
	ui.btnToggleTransfer.BackgroundColor3 = Color3.fromRGB(217, 119, 6)
	if reason then
		setStatus(reason)
		addLog(reason)
	end
end

ui.btnStepTransfer.MouseButton1Click:Connect(function()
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

ui.btnToggleTransfer.MouseButton1Click:Connect(function()
	if isTransferRunning then
		stopTransfer("Đã dừng chuyển stat | Chuyển: " .. transferCount)
		return
	end
	if isRunning then stopLoop() end
	isTransferRunning = true
	transferCount = 0
	collectionFilteredOnce = false
	transferUnitFilterApplied = false
	transferTokenFilterApplied = false
	didClearRetry = { KEEP = false, SACRIFICE = false }
	pickingSide = "KEEP"
	ui.btnToggleTransfer.Text = "DỪNG CHUYỂN STAT"
	ui.btnToggleTransfer.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
	addLog("Bắt đầu Auto Stat Transfer | KEEP lọc unit 1 lần, SACRIFICE lọc token 1 lần | Mục tiêu: " .. getActiveTransferKey() .. " SSS")

	task.spawn(function()
		local stalls = 0
		local maxStalls = 5
		for cycle = 1, cfg.transferMaxCycles do
			if not isTransferRunning then break end
			local ok, info = stepTransferOnce()
			if not ok then
				stalls = stalls + 1
				setStatus("Chuyển: " .. transferCount .. " | " .. tostring(info))
				addLog("Chuyển dừng/lỗi (" .. stalls .. "/" .. maxStalls .. "): " .. tostring(info))
				if stalls >= maxStalls then
					stopTransfer("Dừng chuyển stat: " .. tostring(info))
					return
				end
				task.wait(0.75)
			else
				stalls = 0
				if info == "fused" then
					transferCount = transferCount + 1
				end
				setStatus("Chuyển (" .. cycle .. "/" .. cfg.transferMaxCycles .. ") | Xong: " .. transferCount .. " | " .. getActiveTransferKey())
				task.wait(cfg.transferStepDelay)
			end
		end
		if isTransferRunning then
			stopTransfer("Hoàn tất lượt chuyển stat | Chuyển: " .. transferCount)
		end
	end)
end)

ui.btnClearLog.MouseButton1Click:Connect(function()
	logEntries = {}
	logLbl.Text = "Đã xóa log."
end)

ui.btnCopyLog.MouseButton1Click:Connect(function()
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

	for attempt, ev in ipairs({ "AUTO", "MouseButton1Click", "DOWN_UP" }) do
		local items = scanVisibleLabels()
		if isCollectionOpen(items) or isFiltersModalOpen(items) then
			return true, nil
		end

		local btnDU = findButtonByKeywords(items, DU_KEYWORDS)
		if not btnDU then
			return false, "Không thấy nút Click to change / Đổi unit"
		end

		addLog("Mở Bộ sưu tập (lần " .. attempt .. " - " .. ev .. ")")
		clickNoTouch(btnDU, (ev ~= "AUTO") and ev or nil)

		local opened = waitUntil(function()
			local nowItems = scanVisibleLabels()
			return isCollectionOpen(nowItems) or isFiltersModalOpen(nowItems)
		end, math.max(1.6, cfg.switchDelay + 0.8), 0.22)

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
		local opened = false
		for _, ev in ipairs({ "AUTO", "MouseButton1Click", "DOWN_UP" }) do
			local curItems = scanVisibleLabels()
			if isFiltersModalOpen(curItems) then
				opened = true
				break
			end

			local btnFilter = findButtonStrict(curItems, { "filters", "bộ lọc" }, { "filters", "bộ lọc" }, nil, 20)
			if not btnFilter then
				return false, "Không thấy nút Filters trong Bộ sưu tập"
			end

			setStatus("Đang mở Filters (" .. ev .. ")...")
			addLog("Bấm nút Filters (" .. ev .. ")")
			clickNoTouch(btnFilter, (ev ~= "AUTO") and ev or nil)

			opened = waitUntil(function()
				return isFiltersModalOpen(scanVisibleLabels())
			end, math.max(2.0, cfg.filterDelay + 1.0), 0.22)

			if opened then break end
		end

		if not opened then
			return false, "Bấm Filters nhưng bảng lọc không mở"
		end
	end

	task.wait(0.28)

	local modalRoot = getFiltersModalRoot()
	local sf = findFiltersScrollFrame(modalRoot)
	local sweepRatios = { 1.0, 0.80, 0.60, 0.40, 0.20, 0.0 }
	local sweepIdx = 1
	local lastBoxCount = 0

	local tbWorth = waitUntil(function()
		if (not modalRoot) or (not modalRoot.Parent) then
			modalRoot = getFiltersModalRoot()
		end
		if modalRoot and ((not sf) or (not sf.Parent)) then
			sf = findFiltersScrollFrame(modalRoot)
		end
		if not modalRoot then
			return nil
		end
		local found, cnt = findWorthinessTextBox(nil, modalRoot)
		lastBoxCount = cnt or 0
		if found then
			return found
		end
		if sf then
			local ratio = sweepRatios[sweepIdx] or 1.0
			sweepIdx = (sweepIdx % #sweepRatios) + 1
			scrollFiltersToRatio(sf, ratio, 0.15)
		end
		return nil
	end, 4.5, 0.16)

	if not tbWorth then
		dumpWorthinessDebug(modalRoot)
		return false, "Không thấy ô nhập Worthiness trong Filters (TextBox=" .. tostring(lastBoxCount) .. ")"
	end

	ensureVisibleInScroll(sf, tbWorth)

	local btnAtLeast = findButtonInRootHierarchy(modalRoot, { "at least", "ít nhất", "tối thiểu" })
	if btnAtLeast then
		ensureVisibleInScroll(sf, btnAtLeast)
		if not isFilterOptionActive(btnAtLeast) then
			addLog("Chọn chế độ At least")
			local okAL = toggleFilterNoTouch(btnAtLeast, true, function()
				return isFilterOptionActive(btnAtLeast)
			end)
			if not okAL then
				addLog("Lưu ý: chưa xác nhận bật At least, tiếp tục điền Worthiness.")
			end
			task.wait(0.14)
		end
	end

	ensureVisibleInScroll(sf, tbWorth)
	setStatus("Đang điền " .. valStr .. " vào ô Worthiness...")
	addLog("Điền " .. valStr .. " vào ô Worthiness (" .. tbWorth.Name .. ")")
	fillTextBoxValue(tbWorth, valStr)
	task.wait(0.24)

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

	clearStaleSearchBoxes(playerGui, false)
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
	end, 3.5, 0.24)

	if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
		return true, nil
	end

	if (not slots) or #slots == 0 then
		logCollectionScrolls()
		return false, "Không còn unit nào ở Slot #1"
	end

	if ownerScroll then
		pcall(function() ownerScroll.CanvasPosition = Vector2.new(0, 0) end)
		task.wait(0.20)
	end

	local pickModes = cfg.touchForSelect and { "TOUCH_SLOT", "AUTO", "MouseButton1Click" } or { "AUTO", "MouseButton1Click", "DOWN_UP", "InputBegan" }
	for attempt, ev in ipairs(pickModes) do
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

		setStatus("Đang chọn Slot #1 (" .. ev .. ")...")
		addLog("Chọn Slot #1 (" .. curSlots[1].Name .. ") [lần " .. attempt .. " - " .. ev .. "]")
		if ev == "TOUCH_SLOT" then
			ensureVisibleInScroll(ownerScroll, curSlots[1])
			local okT, infoT = Touch.tapSlot(curSlots[1])
			addLog("Touch Slot #1 (tab CHẠY): " .. tostring(okT) .. " [" .. tostring(infoT) .. "]")
		elseif ev == "AUTO" then
			clickSlotNoTouch(curSlots[1])
		elseif ev == "InputBegan" then
			clickSlotNoTouch(curSlots[1], "InputBegan")
		else
			clickNoTouch(curSlots[1], ev)
		end

		local loadedUnit = waitUntil(function()
			return hasLoadedUnitOnStatPotential(scanVisibleLabels())
		end, 1.2, 0.22)

		if loadedUnit then
			addLog("Đã chọn xong Slot #1 -> chờ ổn định chỉ số...")
			waitUnitSettleAfterPick()
			return true, nil
		end

		local checkSel = scanVisibleLabels()
		if isCollectionOpen(checkSel) then
			local selCands = collectSelectCandidates(checkSel)
			if #selCands > 0 then
				addLog("Bấm nút Select (" .. ev .. ") vì Collection chưa tự đóng")
				local closed, evSel = clickSelectSmart(selCands, function(b)
					if (not b.Parent) or (not isHierarchyVisible(b)) then return true end
					return hasLoadedUnitOnStatPotential(scanVisibleLabels())
				end)
				if closed then
					addLog("Select (tab CHẠY) thành công [" .. tostring(evSel) .. "]")
					waitUnitSettleAfterPick()
					return true, nil
				end
			end
		end
	end

	if hasLoadedUnitOnStatPotential(scanVisibleLabels()) then
		waitUnitSettleAfterPick()
		return true, nil
	end

	logSlotStructure(slots[1])
	return false, "Đã kích hoạt Slot #1 nhưng chưa vào được bảng chỉ số"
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
		addLog("Quét Worthiness lỗi lần 1 (" .. tostring(errF) .. ") -> chờ 0.55s thử lại...")
		task.wait(0.55)
		local retryItems = scanVisibleLabels()
		if isFiltersModalOpen(retryItems) or isCollectionOpen(retryItems) then
			okF, errF = applyWorthinessFilter(cfg.minPercent)
		end
	end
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
ui.btnScanUI.MouseButton1Click:Connect(function()
	local items = scanVisibleLabels()
	addLog("=== QUÉT UI (" .. #items .. " mục đang hiện) ===")
	local shown = 0
	for _, it in ipairs(items) do
		local btn = findRealButtonNoTouch(it.obj, 680, 280)
		local tag = btn and ("[BTN:" .. btn.Name .. "|" .. describeButtonConns(btn) .. "] ") or "[TXT] "
		addLog(tag .. table.concat(it.texts, " / "))
		shown = shown + 1
		if shown >= 35 then break end
	end
	setStatus("Đã quét " .. #items .. " mục (xem tab LOG).")
end)

ui.btnDumpBtns.MouseButton1Click:Connect(function()
	local lines = {}
	for _, b in ipairs(playerGui:GetDescendants()) do
		if b:IsA("GuiButton") and isGuiVisible(b) then
			local parts, cur = {}, b
			while cur and cur ~= playerGui do
				table.insert(parts, 1, cur.Name)
				cur = cur.Parent
			end
			local txt = ""
			for _, ch in ipairs(b:GetDescendants()) do
				if ch:IsA("TextLabel") and ch.Visible and ch.Text ~= "" then
					txt = stripRichText(ch.Text)
					break
				end
			end
			if txt == "" and b:IsA("TextButton") then txt = stripRichText(b.Text) end
			table.insert(lines, string.format("%s [%d,%d %dx%d] txt='%s' path=%s",
				b.ClassName,
				math.floor(b.AbsolutePosition.X), math.floor(b.AbsolutePosition.Y),
				math.floor(b.AbsoluteSize.X), math.floor(b.AbsoluteSize.Y),
				string.sub(txt, 1, 20),
				table.concat(parts, "/")))
		end
	end
	addLog("=== DUMP NÚT: " .. #lines .. " nút đang hiện ===")
	for i = 1, math.min(#lines, 40) do
		addLog(lines[i])
	end
	if type(setclipboard) == "function" then
		pcall(setclipboard, table.concat(lines, "\n"))
		setStatus("Đã copy " .. #lines .. " nút vào clipboard!")
	else
		setStatus("Dump " .. #lines .. " nút (xem tab LOG)")
	end
end)

ui.btnTestRead.MouseButton1Click:Connect(function()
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

ui.btnTestFilter.MouseButton1Click:Connect(function()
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

ui.btnTestSwitch.MouseButton1Click:Connect(function()
	task.spawn(function()
		local ok, err = switchToFirstSlot("Test", false)
		if ok then
			setStatus("Thử chọn Slot #1 thành công!")
		else
			setStatus("Lỗi đổi unit: " .. tostring(err))
		end
	end)
end)

-- ==================== VÒNG LẶP CHÍNH (TAB CHẠY) ====================
ui.btnToggleRun.MouseButton1Click:Connect(function()
	if isRunning then
		stopLoop("Đã dừng thủ công | Roll: " .. rollCount)
		return
	end

	if isTransferRunning then stopTransfer() end
	isRunning = true
	rollCount = 0
	switchCount = 0
	ui.btnToggleRun.Text = "DỪNG QUAY"
	ui.btnToggleRun.BackgroundColor3 = Color3.fromRGB(185, 28, 28)
	addLog("Bắt đầu chạy v6.2 (Fix Worthiness đa clone + Touch Convert) | Min %: " .. cfg.minPercent .. "%")

	task.spawn(function()
		local rollStall = 0
		local convertStall = 0
		local worthMissCount = 0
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
			worthMissCount = 0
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
			setStatus("Ra SSS [" .. matchedStr .. "] -> Touch Convert...")
			addLog("Ra SSS [" .. matchedStr .. "] -> Convert (" .. (cfg.touchForConvert and "Touch" or "NO-TOUCH") .. ")")

			if cfg.touchForConvert then
				if Touch.getVim() then
					local hadTokenPopupBefore = isStatTokenConvertPopup(items)
					local hadConfirmBefore = (findConfirmButton(items) ~= nil)
					local okTap, tapInfo = Touch.tapButton(btnConv, "Convert", function(b)
						if (not b.Parent) or (not isHierarchyVisible(b)) then
							return true
						end
						local cur = scanVisibleLabels()
						if (not hadTokenPopupBefore and isStatTokenConvertPopup(cur))
							or (not hadConfirmBefore and findConfirmButton(cur) ~= nil) then
							return true
						end
						local curPct = getWorthinessPercent(cur)
						local curSss = detectSSSByStatLine(cur)
						return buildSignature(cur, curPct, curSss.hasTarget) ~= sig
					end, true)
					addLog("Kết quả Touch Convert: " .. tostring(okTap) .. " [" .. tostring(tapInfo) .. "]")
				else
					addLog("Thiếu VirtualInputManager -> dự phòng NO-TOUCH cho Convert")
					clickNoTouchAsync(btnConv)
				end
			else
				clickNoTouchAsync(btnConv)
			end

			if cfg.confirmDelay > 0 then
				task.wait(math.min(cfg.confirmDelay, 0.35))
			end
			if isRunning then
				local btnConfirm = waitUntil(function()
					return findConfirmButton(scanVisibleLabels())
				end, math.max(cfg.confirmDelay + 0.6, 1.3), 0.18)
				if btnConfirm then
					setStatus("Đang Confirm / Xác nhận...")
					addLog("Confirm")
					clickNoTouchAsync(btnConfirm)
				else
					addLog("Chưa thấy nút Confirm sau khi chạm Convert.")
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
			clickNoTouch(btnRoll)
			task.wait(cfg.rollDelay)
			return true
		end

		while isRunning do
			local items = scanVisibleLabels()
			if not isRunning then break end

			if isStatTokenConvertPopup(items) then
				local btnConfirmToken = findConfirmButton(items)
				if btnConfirmToken then
					addLog("Popup Convert to a Stat Token? -> Confirm")
					clickNoTouchAsync(btnConfirmToken)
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
					worthMissCount = worthMissCount + 1
					setStatus("Chờ % Worthiness... (" .. worthMissCount .. ") | Roll: " .. rollCount)
					if worthMissCount == 4 then
						addLog("Chưa đọc được % Worthiness (màn có thể đang tải hoặc khác ngôn ngữ UI). Bấm ĐỌC THỬ để kiểm tra.")
					end
					task.wait(0.8)
				else
					worthMissCount = 0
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

addLog("Đã tải bản chính v6.2 (Fix Worthiness đa clone + Touch Convert + Fix thẻ Sacrifice + lọc SACRIFICE chỉ bật 1 stat SSS).")

end, function(e) return tostring(e) .. "\n" .. tostring(debug.traceback()) end)
if not __ok then
	pcall(function()
		local msg = "LOI v6.4:\n" .. tostring(__err)
		warn(msg)
		print(msg)
		if type(setclipboard) == "function" then pcall(setclipboard, msg) end
		local g = Instance.new("ScreenGui")
		g.Name = "ACX_ERROR"
		g.ResetOnSpawn = false
		g.DisplayOrder = 1000
		local par = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
		if type(gethui) == "function" then local ok, h = pcall(gethui); if ok and h then par = h end end
		g.Parent = par
		local l = Instance.new("TextLabel")
		l.Size = UDim2.new(0, 520, 0, 260)
		l.Position = UDim2.new(0, 60, 0, 40)
		l.BackgroundColor3 = Color3.fromRGB(127, 29, 29)
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextSize = 12
		l.Font = Enum.Font.Code
		l.TextWrapped = true
		l.TextXAlignment = Enum.TextXAlignment.Left
		l.TextYAlignment = Enum.TextYAlignment.Top
		l.Text = msg
		l.Parent = g
	end)
end
