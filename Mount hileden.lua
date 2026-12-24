-- AUTO FISH CEPAT v3 + TURBO | FishingAction / FishingState
-- Alur: Cast -> Landed -> Bite(required) -> Tap(sessionId) x required -> Caught -> End
-- v3: blokir "Cancel" dari game, tangani "Rejected", tanpa perlu lempar manual
-- TURBO: semua tap dikirim sekaligus (tanpa jeda). Jika server menolak, otomatis turun ke INSTAN.

local Players = game:GetService("Players")
local lp = Players.LocalPlayer

local S = {
	Power       = 100,  -- power lemparan (0-100)
	TapDelay    = 0.07,
	AfterEnd    = 0.2,
	CastGap     = 1.2,  -- jarak minimal antar lemparan (detik), naik otomatis kalau ditolak
	CastTimeout = 4,
	BiteTimeout = 25,
	MaxTapTime  = 12,
}

local Action, StateRE
for _, v in ipairs(game:GetDescendants()) do
	if v:IsA("RemoteEvent") then
		if v.Name == "FishingAction" then Action = v
		elseif v.Name == "FishingState" then StateRE = v end
	end
end

local on, count, t0 = false, 0, os.clock()
local tStart = os.clock()
local logs = {}
local cur = {state = "Idle"}
local lastReq, ourReq, gameReq = 0, 0, nil
local reqMode, fails, blocked = 1, 0, 0
local lastCastAt, lastEndAt = -10, -10

local function log(s)
	table.insert(logs, ("[%.2f] %s"):format(os.clock() - tStart, s))
	if #logs > 300 then table.remove(logs, 1) end
end

local function dump(v, d)
	d = d or 0
	local t = typeof(v)
	if t == "string" then return string.format("%q", v) end
	if t == "Vector3" then return ("V3(%.1f,%.1f,%.1f)"):format(v.X, v.Y, v.Z) end
	if t == "table" then
		if d >= 3 then return "{...}" end
		local p = {}
		for k, x in pairs(v) do
			table.insert(p, tostring(k) .. "=" .. dump(x, d + 1))
			if #p >= 14 then break end
		end
		return "{" .. table.concat(p, ", ") .. "}"
	end
	return tostring(v)
end

-- semua panggilan dari script lewat sini (supaya tercatat)
local function send(...)
	local args = table.pack(...)
	if args[1] ~= "Tap" then
		local parts = {}
		for i = 1, args.n do parts[i] = dump(args[i]) end
		log("OUT(script) " .. table.concat(parts, ", "))
	end
	Action:FireServer(...)
end

-- ===== HOOK: blokir Cancel dari game untuk sesi milik script =====
local gTaps = 0
local hookOk, hookErr = pcall(function()
	local wrap = newcclosure or function(f) return f end
	local old
	old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
		if self == Action and getnamecallmethod() == "FireServer" and not (checkcaller and checkcaller()) then
			local a1, a2 = ...
			if a1 == "Cancel" and on
				and (cur.state == "Sent" or (cur.sid ~= nil and a2 == cur.sid and not cur.ended)) then
				blocked = blocked + 1
				task.defer(log, "Cancel dari game DIBLOKIR")
				return
			end
			if a1 == "Cast" then
				local t = select(2, ...)
				if type(t) == "table" and type(t.request) == "number" then gameReq = t.request end
				gTaps = 0
			end
			local snap = table.pack(...)
			task.defer(function()
				if snap[1] == "Tap" then
					gTaps = gTaps + 1
					if gTaps == 1 then log("OUT(game) Tap") end
				else
					local parts = {}
					for i = 1, snap.n do parts[i] = dump(snap[i]) end
					log("OUT(game) " .. table.concat(parts, ", "))
				end
			end)
		end
		return old(self, ...)
	end))
end)

-- ===== status dari server (hanya punyaku) =====
local nProg = 0
if StateRE then
	StateRE.OnClientEvent:Connect(function(state, plr, sid, data)
		if plr ~= lp then return end
		if type(data) ~= "table" then data = {} end
		if state == "Progress" then
			nProg = nProg + 1
			if nProg % 4 == 1 then log("IN Progress " .. dump(data)) end
		else
			log("IN " .. tostring(state) .. " " .. dump(data))
		end
		if type(data.request) == "number" then lastReq = math.max(lastReq, data.request) end

		if state == "Rejected" then
			if cur.state == "Sent" and (data.request == nil or data.request == cur.req) then
				cur.state = "Rejected"
				cur.reason = data.reason
			end
			return
		end

		if state == "Cast" then
			-- hanya sesi yang dimulai script (lemparan manual diabaikan)
			if cur.state == "Sent" and (data.request == nil or data.request == cur.req) then
				cur = {sid = sid, state = "Cast", req = cur.req, clicks = 0, required = 14}
			end
		elseif cur.sid ~= nil and sid == cur.sid then
			cur.state = state
			if state == "Bite" then
				cur.bite = true
				cur.required = data.required or cur.required
				cur.fish = data.fish
			elseif state == "Progress" then
				cur.clicks = data.clicks or cur.clicks
			elseif state == "Caught" then
				cur.caught = data
			elseif state == "End" then
				cur.ended = true
				cur.reason = data.reason
				lastEndAt = os.clock()
			end
		end
	end)
end

-- ===== GUI =====
local parent = (gethui and gethui()) or game:GetService("CoreGui")
pcall(function() parent.AutoFishCepat:Destroy() end)
local gui = Instance.new("ScreenGui")
gui.Name = "AutoFishCepat" gui.ResetOnSpawn = false gui.Parent = parent
local FULL_H = 310
local f = Instance.new("Frame", gui)
f.Size = UDim2.fromOffset(260, FULL_H) f.Position = UDim2.fromOffset(10, 90)
f.BackgroundColor3 = Color3.fromRGB(25, 25, 30) f.Active = true f.Draggable = true
Instance.new("UICorner", f)

local head = Instance.new("TextLabel", f)
head.Size = UDim2.new(1, -56, 0, 26) head.Position = UDim2.fromOffset(8, 0)
head.BackgroundTransparency = 1 head.TextColor3 = Color3.new(1, 1, 1)
head.Font = Enum.Font.GothamBold head.TextSize = 12 head.Text = "Auto Fish Cepat v3"
head.TextXAlignment = Enum.TextXAlignment.Left
local minBtn = Instance.new("TextButton", f)
minBtn.Size = UDim2.fromOffset(40, 20) minBtn.Position = UDim2.new(1, -46, 0, 3)
minBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 72) minBtn.TextColor3 = Color3.new(1, 1, 1)
minBtn.Font = Enum.Font.GothamBold minBtn.TextSize = 14 minBtn.Text = "—"
Instance.new("UICorner", minBtn)

local body = Instance.new("Frame", f)
body.BackgroundTransparency = 1 body.Position = UDim2.fromOffset(0, 28)
body.Size = UDim2.new(1, 0, 1, -28)
minBtn.Activated:Connect(function()
	local hide = body.Visible
	body.Visible = not hide
	f.Size = hide and UDim2.fromOffset(150, 28) or UDim2.fromOffset(260, FULL_H)
	minBtn.Text = hide and "+" or "—"
end)

local function mkBtn(y, h, text)
	local b = Instance.new("TextButton", body)
	b.Size = UDim2.new(1, -12, 0, h) b.Position = UDim2.fromOffset(6, y)
	b.Text = text b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold b.TextSize = 14
	Instance.new("UICorner", b)
	return b
end
local function mkLbl(y, h, size)
	local l = Instance.new("TextLabel", body)
	l.Size = UDim2.new(1, -12, 0, h) l.Position = UDim2.fromOffset(6, y)
	l.BackgroundTransparency = 1 l.TextColor3 = Color3.new(1, 1, 1)
	l.Font = Enum.Font.Gotham l.TextSize = size or 12 l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left l.TextYAlignment = Enum.TextYAlignment.Top
	return l
end

local OFFC, ONC = Color3.fromRGB(170, 50, 50), Color3.fromRGB(50, 150, 80)
local btn = mkBtn(6, 38, "Auto Fish: OFF") btn.BackgroundColor3 = OFFC
local modeBtn = mkBtn(50, 30, "Mode: CEPAT") modeBtn.BackgroundColor3 = Color3.fromRGB(50, 110, 180)
modeBtn.TextSize = 13

do -- kolom power
	local l = mkLbl(88, 20, 11) l.Text = "Power lempar (0-100)"
	l.Size = UDim2.new(0.62, -6, 0, 20)
	local tb = Instance.new("TextBox", body)
	tb.Size = UDim2.new(0.38, -12, 0, 24) tb.Position = UDim2.new(0.62, 0, 0, 84)
	tb.BackgroundColor3 = Color3.fromRGB(45, 45, 55) tb.TextColor3 = Color3.new(1, 1, 1)
	tb.Font = Enum.Font.GothamBold tb.TextSize = 13 tb.ClearTextOnFocus = false
	tb.Text = tostring(S.Power)
	Instance.new("UICorner", tb)
	tb.FocusLost:Connect(function()
		local n = tonumber(tb.Text)
		if n then S.Power = math.clamp(n, 0, 100) end
		tb.Text = tostring(S.Power)
	end)
end

local copyBtn = mkBtn(114, 26, "Salin Log") copyBtn.BackgroundColor3 = Color3.fromRGB(110, 80, 170)
copyBtn.TextSize = 12
local lblInfo = mkLbl(144, 16, 11) lblInfo.Text = "Ikan: 0 | 0.0/menit"
local lblStatus = mkLbl(162, 80, 11) lblStatus.Text = "Siap. Jangan lempar manual saat script ON."
local lblCatch = mkLbl(244, 36, 11) lblCatch.Text = "Tangkapan: -"

local function setStatus(t) lblStatus.Text = t end

-- burst = true: semua tap dikirim sekaligus
local modes = {
	{name = "AMAN", tap = 0.12, after = 0.3},
	{name = "CEPAT", tap = 0.07, after = 0.2},
	{name = "INSTAN", tap = 0.035, after = 0.1},
	{name = "TURBO", tap = 0, after = 0.05, burst = true},
}
local mode = 2
local function applyMode()
	S.TapDelay = modes[mode].tap
	S.AfterEnd = modes[mode].after
	modeBtn.Text = "Mode: " .. modes[mode].name
end
applyMode()
modeBtn.Activated:Connect(function()
	mode = mode % #modes + 1
	applyMode()
end)

local setclip = setclipboard or toclipboard or set_clipboard
copyBtn.Activated:Connect(function()
	local header = ("v3 turbo | mode=%s power=%s tap=%.3f gap=%.2f reqMode=%d diblokir=%d hook=%s %s\n"):format(
		modes[mode].name, tostring(S.Power), S.TapDelay, S.CastGap, reqMode, blocked, tostring(hookOk),
		hookOk and "" or tostring(hookErr))
	local text = header .. table.concat(logs, "\n")
	if setclip and pcall(setclip, text) then
		setStatus("Log tersalin (" .. #logs .. " baris). Tempel di chat.")
	else
		setStatus("setclipboard tidak ada, log tidak bisa disalin.")
	end
end)

-- ===== siklus =====
local function waitUntil(t)
	while on and os.clock() < t do task.wait(0.03) end
	return on
end
local function pause(sec) return waitUntil(os.clock() + sec) end

local function nextReq()
	if reqMode == 2 and (gameReq or lastReq > 0) then
		return gameReq or lastReq -- sama dengan hitungan milik game
	end
	ourReq = math.max(ourReq, lastReq) + 1
	return ourReq
end

local function cycle()
	-- sesi sebelumnya harus sudah selesai
	local tw = os.clock()
	while on and cur.sid and not cur.ended and os.clock() - tw < 4 do task.wait(0.05) end
	if not on then return false end

	-- jeda minimal antar lemparan (hindari "Tunggu sebentar...")
	if not waitUntil(math.max(lastCastAt + S.CastGap, lastEndAt + S.AfterEnd)) then return false end

	-- 1) lempar
	local req = nextReq()
	setStatus("Melempar (request " .. req .. ")...")
	cur = {state = "Sent", req = req}
	send("Cast", {request = req, auto = false, power = S.Power})
	lastCastAt = os.clock()
	local ts = os.clock()
	while on and cur.state == "Sent" and os.clock() - ts < S.CastTimeout do task.wait(0.03) end
	if not on then return false end

	if cur.state == "Rejected" then
		S.CastGap = math.min(S.CastGap + 0.15, 3)
		log("!! Ditolak: " .. tostring(cur.reason) .. " -> jeda lempar " .. S.CastGap)
		setStatus("Ditolak: " .. tostring(cur.reason) .. "\nJeda lempar jadi " .. S.CastGap .. " dtk")
		return pause(0.5)
	end
	if cur.state == "Sent" then
		log("!! Cast tidak dibalas (request=" .. req .. ")")
		setStatus("Cast tidak dibalas server.")
		return pause(1.5)
	end

	-- 2) tunggu ikan menyambar
	setStatus("Menunggu ikan menyambar...")
	local tb = os.clock()
	while on and not cur.bite and not cur.ended and os.clock() - tb < S.BiteTimeout do task.wait(0.03) end
	if not on then return false end
	if not cur.bite then
		fails = fails + 1
		local why = cur.reason or (cur.ended and "sesi berakhir sebelum ikan menyambar" or "timeout menunggu ikan")
		log("!! Tidak ada Bite: " .. tostring(why) .. " (gagal " .. fails .. "x)")
		if fails % 3 == 0 then
			reqMode = reqMode % 2 + 1
			log("ganti cara request -> mode " .. reqMode)
		end
		setStatus("Tidak ada ikan: " .. tostring(why) .. "\nGagal " .. fails .. "x")
		return pause(S.AfterEnd + 0.4)
	end
	fails = 0

	-- 3) tap sampai ketangkap
	local sid, required = cur.sid, cur.required
	local sent, tt = 0, os.clock()
	local fishName = cur.fish and cur.fish.name or "?"
	local burst = modes[mode].burst

	if burst then
		-- TURBO: kirim semua tap yang dibutuhkan sekaligus
		setStatus(("TURBO %s | kirim %s tap sekaligus"):format(tostring(fishName), tostring(required)))
		for _ = 1, (required or 14) do
			send("Tap", sid)
			sent = sent + 1
		end
		local tw2 = os.clock()
		while on and not cur.caught and not cur.ended and os.clock() - tw2 < 0.7 do task.wait(0.03) end
		-- kalau masih kurang, kirim sisanya sesuai klik yang tercatat server
		while on and not cur.caught and not cur.ended and os.clock() - tt < S.MaxTapTime do
			local remain = math.max((required or 14) - (tonumber(cur.clicks) or 0), 1)
			for _ = 1, math.min(remain, 6) do
				send("Tap", sid)
				sent = sent + 1
			end
			setStatus(("TURBO %s | tap %d | klik %s/%s"):format(
				tostring(fishName), sent, tostring(cur.clicks), tostring(required)))
			task.wait(0.05)
		end
	else
		while on and not cur.caught and not cur.ended and os.clock() - tt < S.MaxTapTime do
			send("Tap", sid)
			sent = sent + 1
			setStatus(("Menarik %s | tap %d | klik %s/%s | jeda %.3f"):format(
				tostring(fishName), sent, tostring(cur.clicks), tostring(required), S.TapDelay))
			task.wait(S.TapDelay)
		end
	end
	log(("Tap terkirim: %d (butuh %s)"):format(sent, tostring(required)))
	if not on then return false end

	-- 4) tunggu End
	local te = os.clock()
	while on and not cur.ended and os.clock() - te < 3 do task.wait(0.03) end

	if cur.caught then
		count = count + 1
		local c = cur.caught
		lblCatch.Text = ("Tangkapan: %s | %s kg | %s | %s"):format(
			tostring(c.name), tostring(c.weight), tostring(c.rarity), tostring(c.rateText))
		-- terlalu banyak tap terbuang = server mengabaikan tap secepat ini
		if not burst and sent > (required or 14) * 2 + 2 then
			S.TapDelay = math.min(S.TapDelay * 1.3, 0.25)
			log("jeda tap dinaikkan ke " .. S.TapDelay)
		end
	else
		log("!! Tap selesai tapi tidak Caught. klik=" .. tostring(cur.clicks) .. "/" .. tostring(required))
		setStatus("Tap selesai tapi tidak Caught.")
		if burst then
			-- server menolak tap sekaligus: turun ke INSTAN
			mode = 3
			applyMode()
			log("TURBO ditolak server -> kembali ke INSTAN")
			setStatus("TURBO ditolak server, pindah ke INSTAN.")
		else
			S.TapDelay = math.min(S.TapDelay * 1.3, 0.25)
		end
	end
	return pause(S.AfterEnd)
end

local function loop()
	while on do
		local ok, cont = pcall(cycle)
		if not ok then
			log("!! Error script: " .. tostring(cont))
			setStatus("Error: " .. tostring(cont))
			if not pause(2) then break end
		elseif not cont then
			break
		end
	end
	on = false
end

btn.Activated:Connect(function()
	if on then
		on = false
		setStatus("Berhenti.")
	else
		if not (Action and StateRE) then
			setStatus("Remote FishingAction / FishingState tidak ditemukan.")
			return
		end
		if not hookOk then
			setStatus("Hook gagal: " .. tostring(hookErr) .. "\nCancel dari game tidak bisa diblokir.")
		end
		on = true
		count, t0 = 0, os.clock()
		task.spawn(loop)
	end
	btn.Text = on and "Auto Fish: ON" or "Auto Fish: OFF"
	btn.BackgroundColor3 = on and ONC or OFFC
end)

task.spawn(function()
	while gui.Parent do
		if not on and btn.Text ~= "Auto Fish: OFF" then
			btn.Text = "Auto Fish: OFF" btn.BackgroundColor3 = OFFC
		end
		local m = math.max((os.clock() - t0) / 60, 1 / 60)
		lblInfo.Text = ("Ikan: %d | %.1f/menit | blokir: %d"):format(count, count / m, blocked)
		head.Text = body.Visible and "Auto Fish Cepat v3" or ("Ikan: " .. count)
		task.wait(0.5)
	end
end)
