-- AUTO WARUNG v5.1 | tanpa ojol, layani TP ke pembeli, pukul maling, beli bahan & isi kulkas per waktu, anti AFK
--   Pukul maling, AFK, beli bahan (timer), isi kulkas (timer) berjalan sejak script dimuat (tidak perlu AUTO).
--   Masak dan layani berjalan di dua loop terpisah (AUTO).
pcall(function() if getgenv().WarungV4Clean then getgenv().WarungV4Clean() end end)

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer
local PlayerGui = lp:WaitForChild("PlayerGui")

local R = RS:WaitForChild("WarungRemotes", 10)
assert(R, "WarungRemotes tidak ketemu")
local rMasak = R:WaitForChild("Masak")
local rUpdate = R:WaitForChild("UpdateState")
local rGangguan = R:FindFirstChild("Gangguan")
local rGKabar = R:FindFirstChild("GangguanKabar")
local rBeli = R:FindFirstChild("BeliBahan")
local rKulkas = R:FindFirstChild("Kulkas")
local rNotify = RS:FindFirstChild("Notify", true)

-- ===== PENGATURAN =====
local TARGET_NAMES = {"maling"}   -- hanya model di Workspace.Gangguan yang namanya mengandung kata ini
local HIT_GAP = 0.5               -- detik antar percobaan pukul
local EVERY = {Bahan = 30, Kulkas = 60}  -- detik antar beli bahan / isi kulkas (bisa diubah di GUI)
local MIN_EVERY = 5               -- batas terendah interval (detik)

local T0 = os.clock()
local conns = {}
local opt = {Masak = true, Layani = true, Maling = true, AFK = true, Bahan = false, Kulkas = false}
local on, run, served, cookedN = false, 0, 0, 0
local alive = true
local nextBahan, nextKulkas = 0, 0   -- waktu (os.clock) jadwal berikutnya; 0 = langsung

-- ===== LOG =====
local Log = {}
local function log(s)
	Log[#Log + 1] = string.format("[%.0f] %s", os.clock() - T0, s)
	if #Log > 260 then table.remove(Log, 1) end
end

-- ===== GUI =====
local gui = Instance.new("ScreenGui")
gui.Name = "WarungV4"
gui.ResetOnSpawn = false
gui.Parent = (gethui and gethui()) or PlayerGui

local f = Instance.new("Frame")
f.Size = UDim2.fromOffset(210, 362)
f.Position = UDim2.fromOffset(10, 70)
f.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
f.Active = true
f.Draggable = true
f.Parent = gui
Instance.new("UICorner", f)

local function mkBtn(text, x, y, w, h, color, size)
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(w, h)
	b.Position = UDim2.fromOffset(x, y)
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.GothamBold
	b.TextSize = size or 12
	b.Text = text
	b.Parent = f
	Instance.new("UICorner", b)
	return b
end

local function mkLbl(y, h)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromOffset(194, h)
	l.Position = UDim2.fromOffset(8, y)
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Font = Enum.Font.Gotham
	l.TextSize = 11
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.Parent = f
	return l
end

local OFFC, ONC, GREY = Color3.fromRGB(170, 50, 50), Color3.fromRGB(50, 150, 80), Color3.fromRGB(90, 90, 100)
local btnOn = mkBtn("AUTO: OFF", 8, 6, 194, 34, OFFC, 13)

local function mkToggle(label, key, x, y, w, onChange)
	local b = mkBtn("", x, y, w, 26, GREY, 11)
	local function r()
		b.Text = label .. (opt[key] and " ON" or " OFF")
		b.BackgroundColor3 = opt[key] and ONC or GREY
	end
	r()
	b.MouseButton1Click:Connect(function()
		opt[key] = not opt[key]
		r()
		if onChange then onChange(opt[key]) end
	end)
end

-- kotak input angka (detik) untuk interval
local function mkInput(label, y, key)
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromOffset(120, 24)
	l.Position = UDim2.fromOffset(8, y)
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Font = Enum.Font.Gotham
	l.TextSize = 11
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = label
	l.Parent = f
	local box = Instance.new("TextBox")
	box.Size = UDim2.fromOffset(72, 24)
	box.Position = UDim2.fromOffset(130, y)
	box.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
	box.TextColor3 = Color3.new(1, 1, 1)
	box.Font = Enum.Font.Gotham
	box.TextSize = 12
	box.ClearTextOnFocus = false
	box.Text = tostring(EVERY[key])
	box.Parent = f
	Instance.new("UICorner", box)
	box.FocusLost:Connect(function()
		local n = tonumber(box.Text)
		if n then EVERY[key] = math.clamp(math.floor(n), MIN_EVERY, 3600) end
		box.Text = tostring(EVERY[key])
	end)
end

mkToggle("Masak", "Masak", 8, 46, 94)
mkToggle("Layani", "Layani", 108, 46, 94)
mkToggle("Pukul", "Maling", 8, 76, 94)
mkToggle("AFK", "AFK", 108, 76, 94)
mkToggle("Bahan", "Bahan", 8, 106, 94, function(v) if v then nextBahan = 0 end end)
local btnBeli = mkBtn("BELI BAHAN", 108, 106, 94, 26, Color3.fromRGB(190, 120, 30), 11)
mkToggle("Kulkas", "Kulkas", 8, 136, 94, function(v) if v then nextKulkas = 0 end end)
local btnKulkas = mkBtn("ISI KULKAS", 108, 136, 94, 26, Color3.fromRGB(30, 130, 190), 11)
mkInput("Bahan tiap (dtk)", 166, "Bahan")
mkInput("Kulkas tiap (dtk)", 194, "Kulkas")

local btnCopy = mkBtn("COPY LOG", 8, 224, 194, 26, Color3.fromRGB(70, 90, 160), 12)
local lblInfo = mkLbl(256, 48)
local lblStatus = mkLbl(306, 52)
lblStatus.Text = "Siap. Pukul maling & AFK aktif. Tekan AUTO untuk masak/layani."
local function setStatus(t) lblStatus.Text = t end

-- ===== UTIL =====
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function norm(s) return (tostring(s or ""):lower():gsub("[^%w]", "")) end
local function stripLead(s) return (tostring(s):gsub("^[^%w]+", "")) end

local function flat(v, d, maxd)
	d = d or 0
	maxd = maxd or 3
	local t = typeof(v)
	if t == "string" then return '"' .. v:sub(1, 40) .. '"' end
	if t ~= "table" then return tostring(v) end
	if d >= maxd then return "{...}" end
	local p, n = {}, 0
	for k, x in pairs(v) do
		n = n + 1
		if n > 14 then p[#p + 1] = "..." break end
		p[#p + 1] = tostring(k) .. "=" .. flat(x, d + 1, maxd)
	end
	return "{" .. table.concat(p, ", ") .. "}"
end

-- ===== MENU (hanya untuk menyamakan nama tampilan dengan id server) =====
local MENU = {
	{name = "Gorengan", ids = {"gorengan"}},
	{name = "Es Teh Manis", ids = {"estehmanis", "esteh"}},
	{name = "Mie Instan Rebus", ids = {"mieinstan"}},
	{name = "Lele Goreng", ids = {"lelegoreng"}},
	{name = "Kopi Hitam", ids = {"kopihitam"}},
	{name = "Mie Goreng Telur", ids = {"miegoreng"}},
	{name = "Es Jeruk", ids = {"esjeruk"}},
	{name = "Pisang Goreng", ids = {"pisgor"}},
	{name = "Nasi Goreng", ids = {"nasigoreng"}},
	{name = "Ayam Geprek", ids = {"ayamgeprek", "geprek"}},
	{name = "Bakso Kuah", ids = {"baksokuah", "bakso"}},
	{name = "Sate Ayam", ids = {"sateayam"}},
	{name = "Pecel Lele", ids = {"pecellele"}},
	{name = "Soto Ayam", ids = {"sotoayam"}},
	{name = "Nasi Uduk Komplit", ids = {"nasiuduk"}},
	{name = "Nastar", ids = {"nastar"}},
	{name = "Es Campur", ids = {"escampur"}},
}
local byKey = {}
for _, e in ipairs(MENU) do
	e.key = norm(e.name)
	byKey[e.key] = e
	for _, id in ipairs(e.ids) do byKey[id] = e end
end
local function keyOf(s)
	local e = byKey[norm(s)]
	return e and e.key or norm(s)
end
local function nameOfKey(k)
	local e = byKey[k]
	return e and e.name or k
end

-- ===== STATE & NOTIFY =====
local S = {}
conns[#conns + 1] = rUpdate.OnClientEvent:Connect(function(st)
	if type(st) ~= "table" then return end
	if st.kapBawa ~= nil then S = st else for k, v in pairs(st) do S[k] = v end end
end)

local cookNotif = {}
local lastNote, lastNoteT = "", -1e9
if rNotify and rNotify.ClassName == "RemoteEvent" then
	conns[#conns + 1] = rNotify.OnClientEvent:Connect(function(d)
		local tx = type(d) == "table" and tostring(d.teks) or tostring(d)
		log("NOTIFY " .. tx)
		lastNote, lastNoteT = tx, os.clock()
		local nm = tx:match("^[^%w]*(.-)%s+mulai dimasak")
		if nm then
			local k = keyOf(nm)
			cookNotif[k] = (cookNotif[k] or 0) + 1
		end
	end)
end

if rGKabar and rGKabar:IsA("RemoteEvent") then
	conns[#conns + 1] = rGKabar.OnClientEvent:Connect(function(...)
		local parts = {}
		for i, v in ipairs({...}) do parts[i] = flat(v, 0, 2) end
		log("GangguanKabar(" .. table.concat(parts, ", ") .. ")")
	end)
end

local function asList(t)
	local out = {}
	if type(t) ~= "table" then return out end
	if #t > 0 then
		for _, v in ipairs(t) do out[#out + 1] = v end
	else
		local keys = {}
		for k in pairs(t) do keys[#keys + 1] = k end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		for _, k in ipairs(keys) do out[#out + 1] = t[k] end
	end
	return out
end

-- isi tas dari state (sama dengan isi hotbar)
local function bagCounts()
	local c, total = {}, 0
	local b = S.bawa
	if type(b) == "table" then
		for k, v in pairs(b) do
			if type(v) == "string" then
				local key = keyOf(v)
				c[key] = (c[key] or 0) + 1
				total = total + 1
			elseif type(v) == "number" and type(k) == "string" then
				local key = keyOf(k)
				c[key] = (c[key] or 0) + v
				total = total + v
			elseif type(v) == "table" then
				local id = v.menuId or v.id
				if type(id) == "string" then
					local n = tonumber(v.n) or 1
					local key = keyOf(id)
					c[key] = (c[key] or 0) + n
					total = total + n
				end
			end
		end
	end
	return c, total
end

-- hanya masakan KITA. Masakan karyawan (olehKaryawan) dibiarkan.
local function masakanList()
	local out = {}
	for _, m in ipairs(asList(S.masakan)) do
		if type(m) == "table" and type(m.menuId) == "string" and not m.olehKaryawan then
			out[#out + 1] = m
		end
	end
	return out
end

-- entri ojol di daftar "ditunggu"
local function isOjolEntry(v, d)
	d = d or 0
	if type(v) == "string" then return v:lower():find("ojol", 1, true) ~= nil end
	if type(v) ~= "table" or d > 3 then return false end
	for k, x in pairs(v) do
		if type(k) == "string" then
			local kl = k:lower()
			if (kl:find("ojol", 1, true) or kl == "nampan" or kl == "pemesan" or kl == "online")
				and x ~= false and x ~= nil then
				return true
			end
		end
		if isOjolEntry(x, d + 1) then return true end
	end
	return false
end

-- return: daftar bukan-ojol, jumlah semua entri (termasuk ojol)
local function daftarList()
	local d = type(S.ditunggu) == "table" and S.ditunggu.daftar
	local out, raw = {}, 0
	for _, e in ipairs(asList(d)) do
		if type(e) == "table" and type(e.menuId) == "string" then
			raw = raw + 1
			if not isOjolEntry(e) then out[#out + 1] = e end
		end
	end
	return out, raw
end

local function hasKoki(e)
	local k = e.koki
	if type(k) == "table" then return next(k) ~= nil end
	return k ~= nil and k ~= false
end

-- ===== GERAK & PROMPT =====
local function hrpOf()
	local ch = lp.Character
	return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function posOf(inst)
	if not inst then return nil end
	if inst:IsA("BasePart") then return inst.Position end
	if inst:IsA("Attachment") then return inst.WorldPosition end
	if inst:IsA("Model") then return inst:GetPivot().Position end
	return posOf(inst.Parent)
end

local function waitFor(verify, t)
	local t0 = os.clock()
	while os.clock() - t0 < t do
		if verify() then return true end
		task.wait(0.05)
	end
	return verify()
end

local function trigger(p, verify)
	pcall(function()
		p.HoldDuration = 0
		p.RequiresLineOfSight = false
	end)
	if fireproximityprompt then
		pcall(fireproximityprompt, p)
		if waitFor(verify, 1.2) then return true end
	end
	pcall(function()
		p:InputHoldBegin()
		task.wait(0.1)
		p:InputHoldEnd()
	end)
	return waitFor(verify, 1.2)
end

-- ===== MALING (PRIORITAS) =====
-- Target HANYA model di Workspace.Gangguan yang namanya mengandung TARGET_NAMES (mis. Maling_5553348621).
-- Tidak ada target = tidak ada gerakan dan tidak ada ayunan sama sekali.
local malingHits, malingKills = 0, 0
local savedCF
local hitsOn = setmetatable({}, {__mode = "k"})
local warnedStuck = setmetatable({}, {__mode = "k"})

local function nameMatches(n)
	n = tostring(n):lower()
	for _, k in ipairs(TARGET_NAMES) do
		if n:find(k, 1, true) then return true end
	end
	return false
end

local function aliveTarget(m)
	if not m.Parent then return false end
	local hum = m:IsA("Model") and m:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health <= 0 then return false end
	return true
end

local function malingTargets()
	local out = {}
	local fol = workspace:FindFirstChild("Gangguan")
	if fol then
		for _, m in ipairs(fol:GetChildren()) do
			if (m:IsA("Model") or m:IsA("BasePart")) and nameMatches(m.Name)
				and (hitsOn[m] or 0) < 14 and aliveTarget(m) then
				out[#out + 1] = m
			end
		end
	end
	return out
end

local function malingActive()
	return opt.Maling and #malingTargets() > 0
end

local function heldTool()
	local ch = lp.Character
	if not ch then return nil end
	for _, t in ipairs(ch:GetChildren()) do
		if t:IsA("Tool") then return t end
	end
end

local function equipBroom()
	local ch = lp.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local bp = lp:FindFirstChildOfClass("Backpack")
	if not (hum and bp) then return end
	local function isBroom(t)
		local n = norm(t.Name)
		return n:find("sapu") or n:find("pukul") or n:find("broom")
	end
	for _, t in ipairs(ch:GetChildren()) do
		if t:IsA("Tool") and isBroom(t) then return end
	end
	for _, t in ipairs(bp:GetChildren()) do
		if t:IsA("Tool") and isBroom(t) then
			hum:EquipTool(t)
			return
		end
	end
end

local function strike(t)
	local hrp = hrpOf()
	local p = posOf(t)
	if not (hrp and p and t.Parent) then return end
	if not savedCF then savedCF = hrp.CFrame end
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.new(p + Vector3.new(0, 1, 1.5))
	task.wait(0.08)
	if not t.Parent then return end
	equipBroom()
	hitsOn[t] = (hitsOn[t] or 0) + 1
	if hitsOn[t] >= 14 and not warnedStuck[t] then
		warnedStuck[t] = true
		log("target tidak hilang setelah 14 percobaan, dilewati: " .. t.Name)
	end
	-- ketuk layar = aktifkan sapu (hanya saat sudah menempel ke maling)
	local tool = heldTool()
	if tool then pcall(function() tool:Activate() end) end
	-- kalau ketukan tidak membuat maling hilang, kirim pukulan langsung
	if not waitFor(function() return not t.Parent end, 0.25) then
		if rGangguan then pcall(function() rGangguan:FireServer("pukul") end) end
		malingHits = malingHits + 1
	end
	if waitFor(function() return not t.Parent end, 0.4) then
		malingKills = malingKills + 1
		log("maling kena pukul: " .. t.Name)
	end
end

task.spawn(function()
	while alive and gui.Parent do
		if opt.Maling then
			local ok, e = pcall(function()
				local ts = malingTargets()
				if #ts > 0 then
					setStatus(("PUKUL: %s (kena %d)"):format(ts[1].Name, malingKills))
					strike(ts[1])
					task.wait(HIT_GAP)
				elseif savedCF then
					local hrp = hrpOf()
					if hrp then
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.CFrame = savedCF
					end
					savedCF = nil
				end
			end)
			if not ok then
				log("ERROR maling " .. tostring(e))
				task.wait(1)
			end
		end
		task.wait(0.15)
	end
end)

-- ===== ANTI AFK =====
pcall(function()
	local VU = game:GetService("VirtualUser")
	conns[#conns + 1] = lp.Idled:Connect(function()
		if not opt.AFK then return end
		pcall(function()
			VU:CaptureController()
			VU:ClickButton2(Vector2.new(0, 0))
		end)
	end)
	task.spawn(function()
		while alive and gui.Parent do
			task.wait(50)
			if opt.AFK then
				pcall(function()
					VU:CaptureController()
					VU:ClickButton2(Vector2.new(0, 0))
				end)
			end
		end
	end)
end)

-- ===== URUSAN KELUAR (beli bahan & isi kulkas) =====
-- Satu kunci `buying` dipakai bersama supaya dua urusan tidak berjalan bersamaan.
-- Caranya: simpan posisi -> TP ke tempatnya -> kirim remote -> kembali ke posisi semula.
local buyN, kulkasN = 0, 0
local buying = false
local shopPrompt, shopScanT = nil, -1e9

local function bahanNow() return tonumber(S.totalBahan) or 0 end

local function findShopPrompt()
	if shopPrompt and shopPrompt.Parent then return shopPrompt end
	if os.clock() - shopScanT < 15 then return nil end
	shopScanT = os.clock()
	local n = 0
	for _, d in ipairs(workspace:GetDescendants()) do
		n = n + 1
		if n % 3000 == 0 then task.wait() end
		if d:IsA("ProximityPrompt") and (d.ActionText or ""):lower():find("beli bahan", 1, true) then
			shopPrompt = d
			log("prompt Beli Bahan ketemu: " .. d:GetFullName())
			return d
		end
	end
	log("prompt Beli Bahan tidak ketemu")
	return nil
end

local function returnTo(back)
	if not back then return end
	local h2 = hrpOf()
	if h2 and not malingActive() then
		h2.AssemblyLinearVelocity = Vector3.zero
		h2.CFrame = back
	end
end

local function tpNear(pr)
	local hrp = hrpOf()
	if not (pr and hrp) then return end
	local pos = posOf(pr)
	if not pos then return end
	if workspace.StreamingEnabled then pcall(function() lp:RequestStreamAroundAsync(pos, 1) end) end
	hrp = hrpOf()
	if hrp then
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
		task.wait(0.25)
	end
end

-- return true = urusan dijalankan (berhasil/gagal tetap dihitung), false = ditunda (sibuk / ada maling)
local function beliBahan()
	if not rBeli then
		log("remote BeliBahan tidak ada")
		return false
	end
	if buying then return false end
	if malingActive() then return false end
	buying = true
	local ok, e = pcall(function()
		local hrp = hrpOf()
		local back = hrp and hrp.CFrame
		local pr = findShopPrompt()
		local before = bahanNow()
		setStatus("Beli bahan...")
		tpNear(pr)
		pcall(function() rBeli:FireServer("__isisemua") end)
		buyN = buyN + 1
		log("beli bahan: __isisemua")
		if not waitFor(function() return bahanNow() > before end, 1.5) and pr then
			-- belum bertambah: buka toko lewat prompt, lalu coba lagi
			pcall(function() pr.HoldDuration = 0 end)
			if fireproximityprompt then pcall(fireproximityprompt, pr) end
			task.wait(0.6)
			pcall(function() rBeli:FireServer("__isisemua") end)
			log("beli bahan: ulang setelah prompt dibuka")
			waitFor(function() return bahanNow() > before end, 1.5)
		end
		local now = bahanNow()
		if now > before then
			log(("bahan naik %d -> %d"):format(before, now))
		else
			log("bahan tidak bertambah (uang kurang / sudah penuh / ada syarat lain)")
		end
		returnTo(back)
	end)
	buying = false
	if not ok then log("ERROR beli " .. tostring(e)) end
	return true
end

-- ===== KULKAS (lapak milik kita dikenali dari atribut NamaWarung) =====
-- Lapak: Workspace.Petak.PetakN (atribut NamaWarung, PusatPetak). Kulkas: Minuman.KotakPendingin*.
local function myPetak()
	local root = workspace:FindFirstChild("Petak")
	if not root then return nil end
	local dn, un = lp.DisplayName:lower(), lp.Name:lower()
	local hrp = hrpOf()
	local best, bestD
	for _, pt in ipairs(root:GetChildren()) do
		local nm = tostring(pt:GetAttribute("NamaWarung") or ""):lower()
		if nm ~= "" and (nm:find(dn, 1, true) or nm:find(un, 1, true)) then return pt end
		local c = pt:GetAttribute("PusatPetak")
		if hrp and typeof(c) == "Vector3" then
			local d = (c - hrp.Position).Magnitude
			if not bestD or d < bestD then best, bestD = pt, d end
		end
	end
	return best
end

-- hanya prompt di dalam model KotakPendingin* milik lapak kita (prompt Ekspansi tidak ikut)
local function myKulkasPrompts()
	local pt = myPetak()
	if not pt then return {}, nil end
	local list = {}
	for _, d in ipairs(pt:GetDescendants()) do
		if d:IsA("ProximityPrompt") then
			local x = d.Parent
			while x and x ~= pt do
				if x.Name:lower():find("kotakpendingin", 1, true) then
					list[#list + 1] = d
					break
				end
				x = x.Parent
			end
		end
	end
	table.sort(list, function(a, b) return a:GetFullName() < b:GetFullName() end)
	return list, pt
end

-- tutup tampilan kulkas (tombol TUTUP merah) hanya jika layar itu memuat tulisan "ISI KULKAS"
local function closeKulkasGui()
	for _, o in ipairs(PlayerGui:GetDescendants()) do
		if o:IsA("TextButton") and o.Visible and o.Text:upper() == "TUTUP" then
			local sg = o:FindFirstAncestorOfClass("ScreenGui")
			local isKulkas = false
			if sg then
				for _, t in ipairs(sg:GetDescendants()) do
					if t:IsA("TextLabel") and t.Text:upper():find("ISI KULKAS", 1, true) then
						isKulkas = true
						break
					end
				end
			end
			if isKulkas then
				pcall(function()
					if getconnections then
						for _, sig in ipairs({"MouseButton1Click", "Activated"}) do
							for _, c in ipairs(getconnections(o[sig])) do pcall(function() c:Fire() end) end
						end
					elseif firesignal then
						firesignal(o.MouseButton1Click)
					end
				end)
				return
			end
		end
	end
end

-- Urutan remote dari Cobalt: "dibuka" -> "isisemua", nil, nil, nil -> "tutup"
local function isiKulkas()
	if not rKulkas then
		log("remote Kulkas tidak ada")
		return false
	end
	if buying or malingActive() then return false end
	buying = true
	local ok, e = pcall(function()
		local hrp = hrpOf()
		local back = hrp and hrp.CFrame
		local list, pt = myKulkasPrompts()
		if #list == 0 then
			log("kulkas tidak ketemu (petak=" .. tostring(pt and pt.Name) .. "). Berdiri di dalam warung.")
			return
		end
		log(("petak %s: %d kulkas"):format(pt.Name, #list))
		for i, pr in ipairs(list) do
			if malingActive() then break end
			setStatus(("Isi kulkas %d/%d"):format(i, #list))
			tpNear(pr)
			pcall(function() pr.HoldDuration = 0 end)
			if fireproximityprompt then pcall(fireproximityprompt, pr) end
			task.wait(0.5)
			pcall(function() rKulkas:FireServer("dibuka") end)
			task.wait(0.3)
			pcall(function() rKulkas:FireServer("isisemua", nil, nil, nil) end)
			task.wait(0.8)
			pcall(function() rKulkas:FireServer("tutup") end)
			task.wait(0.2)
			closeKulkasGui()
			task.wait(0.4)
			kulkasN = kulkasN + 1
			log(("kulkas %d/%d terisi: %s"):format(i, #list, pr.Parent and pr.Parent.Parent and pr.Parent.Parent.Name or "?"))
		end
		returnTo(back)
	end)
	buying = false
	if not ok then log("ERROR kulkas " .. tostring(e)) end
	return true
end

btnBeli.MouseButton1Click:Connect(function()
	task.spawn(beliBahan)
	btnBeli.Text = "DIKIRIM"
	task.wait(1.5)
	btnBeli.Text = "BELI BAHAN"
end)

btnKulkas.MouseButton1Click:Connect(function()
	task.spawn(isiKulkas)
	btnKulkas.Text = "DIKIRIM"
	task.wait(1.5)
	btnKulkas.Text = "ISI KULKAS"
end)

-- Timer: jadwal berikutnya dihitung dari SAAT urusan selesai + interval di GUI.
-- Kalau sedang sibuk / ada maling, dicoba lagi tiap detik tanpa mengubah jadwal.
task.spawn(function()
	while alive and gui.Parent do
		if opt.Bahan and os.clock() >= nextBahan then
			local ran = false
			pcall(function() ran = beliBahan() end)
			if ran then nextBahan = os.clock() + math.max(MIN_EVERY, EVERY.Bahan) end
		end
		if opt.Kulkas and os.clock() >= nextKulkas then
			local ran = false
			pcall(function() ran = isiKulkas() end)
			if ran then nextKulkas = os.clock() + math.max(MIN_EVERY, EVERY.Kulkas) end
		end
		task.wait(1)
	end
end)

-- ===== PELANGGAN (prompt "Layani"), pelanggan ojol dilewati =====
local ojolCache = setmetatable({}, {__mode = "k"})
local function isOjol(model)
	if not model then return false end
	if model.Name:lower():find("ojol", 1, true) then return true end
	local c = ojolCache[model]
	if c and os.clock() - c.t < 5 then return c.v end
	local v = false
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("TextLabel") and tostring(d.Text):lower():find("ojol", 1, true) then
			v = true
			break
		end
	end
	ojolCache[model] = {v = v, t = os.clock()}
	return v
end

local function parseOrder(text)
	local items = {}
	for part in tostring(text or ""):gmatch("[^+]+") do
		local p = stripLead(trim(part))
		local qty = 1
		local q = p:match("^(%d+)%s*[xX]%s")
		if q then
			qty = tonumber(q) or 1
			p = stripLead((p:gsub("^%d+%s*[xX]%s*", "")))
		end
		p = trim(p)
		if p ~= "" then items[#items + 1] = {key = keyOf(p), name = p, qty = qty} end
	end
	return items
end

-- model pembeli = model terdekat di atas prompt yang punya Humanoid (bukan meja)
local function buyerModel(p)
	local x = p.Parent
	while x and x ~= workspace do
		if x:IsA("Model") and x:FindFirstChildOfClass("Humanoid") then return x end
		x = x.Parent
	end
	return p:FindFirstAncestorOfClass("Model")
end

local function buyerPos(c)
	local m = c.model
	if m then
		local root = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
		if root and root:IsA("BasePart") then return root.Position end
		return m:GetPivot().Position
	end
	return posOf(c.p)
end

local function scanCustomers()
	local list = {}
	local folder = workspace:FindFirstChild("Pelanggan")
	if not folder then return list end
	for _, d in ipairs(folder:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.Enabled and (d.ActionText or ""):lower():find("layani", 1, true) then
			local text = d.ObjectText or ""
			local items = parseOrder(text)
			if #items > 0 then
				local model = buyerModel(d)
				if not isOjol(model) then
					list[#list + 1] = {p = d, model = model, dish = trim(stripLead(text)), items = items}
				end
			end
		end
	end
	return list
end

-- ===== LAYANI (dari isi tas) =====
local badCust = setmetatable({}, {__mode = "k"})
local warnedName = {}
local custCache, custT = {}, -1e9

local function customersNow()
	if os.clock() - custT > 0.3 then
		custCache, custT = scanCustomers(), os.clock()
	end
	return custCache
end

local function canFill(items, bag)
	local need = {}
	for _, it in ipairs(items) do need[it.key] = (need[it.key] or 0) + it.qty end
	for k, n in pairs(need) do
		if (bag[k] or 0) < n then return false end
	end
	return true
end

-- teleport tepat ke posisi pembeli, lalu tembak prompt-nya (bukan prompt meja)
local function serveOne(c)
	local beforeTot = tonumber(S.totalDilayani) or 0
	local _, beforeBag = bagCounts()
	local function done()
		local _, nowBag = bagCounts()
		return (tonumber(S.totalDilayani) or 0) > beforeTot
			or nowBag < beforeBag
			or not c.p.Parent or not c.p.Enabled
	end
	local noteBefore = lastNoteT

	local pos = buyerPos(c)
	local hrp = hrpOf()
	if hrp and pos and (hrp.Position - pos).Magnitude > 2.5 then
		if workspace.StreamingEnabled then pcall(function() lp:RequestStreamAroundAsync(pos, 1) end) end
		hrp = hrpOf()
		if not hrp then return false end
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(pos + Vector3.new(0, 1, 0))
		task.wait(0.12)
	end

	if trigger(c.p, done) then return true end
	if lastNoteT > noteBefore then log("respon game: " .. lastNote) end
	return false
end

local function doServe()
	local servedAny = false
	local bag = bagCounts()

	local list = {}
	for _, c in ipairs(customersNow()) do list[#list + 1] = c end
	local hrp = hrpOf()
	local me = hrp and hrp.Position
	if me then
		table.sort(list, function(a, b)
			local pa, pb = buyerPos(a), buyerPos(b)
			if not (pa and pb) then return false end
			return (pa - me).Magnitude < (pb - me).Magnitude
		end)
	end

	for _, c in ipairs(list) do
		if malingActive() or buying then return servedAny end   -- maling & urusan keluar didahulukan
		for _, it in ipairs(c.items) do
			if not byKey[it.key] and not warnedName[it.key] then
				warnedName[it.key] = true
				log("nama menu belum ada di daftar (dicocokkan lewat nama): " .. it.name)
			end
		end
		local skip = badCust[c.p] and os.clock() - badCust[c.p] < 2
		if not skip and c.p.Parent and c.p.Enabled and canFill(c.items, bag) then
			setStatus("Layani " .. c.dish)
			if serveOne(c) then
				served = served + 1
				servedAny = true
				log("layani " .. c.dish)
				for _, it in ipairs(c.items) do
					bag[it.key] = (bag[it.key] or 0) - it.qty
				end
			else
				badCust[c.p] = os.clock()
				log("gagal layani " .. c.dish)
			end
		end
	end
	if servedAny then custT = -1e9 end
	return servedAny
end

-- ===== MASAK =====
local inflight = {}
local failUntil = {}
local warnedCook = {}

local function cookCount(key)
	local n = 0
	for _, m in ipairs(masakanList()) do
		if m.jadi ~= true and keyOf(m.menuId) == key then n = n + 1 end
	end
	return n
end

local function updateInflight()
	local now = os.clock()
	for i = #inflight, 1, -1 do
		local fl = inflight[i]
		if (cookNotif[fl.key] or 0) > fl.base or cookCount(fl.key) > fl.baseCnt then
			table.remove(inflight, i)
		elseif now - fl.t > 2 then
			if rNotify then
				failUntil[fl.key] = now + 3
				log("masak tidak mulai: " .. nameOfKey(fl.key) .. " (bahan habis / kompor penuh?)")
			end
			table.remove(inflight, i)
		end
	end
end

local function computeWants()
	local avail = bagCounts()

	local pool, assigned = {}, {}
	for _, m in ipairs(masakanList()) do
		local k = keyOf(m.menuId)
		pool[k] = (pool[k] or 0) + 1
	end
	for _, fl in ipairs(inflight) do pool[fl.key] = (pool[fl.key] or 0) + 1 end

	local daftar, rawDaftar = daftarList()
	for _, e in ipairs(daftar) do
		if hasKoki(e) then
			local k = keyOf(e.menuId)
			assigned[k] = (assigned[k] or 0) + 1
		end
	end
	for k, n in pairs(pool) do
		local spare = n - (assigned[k] or 0)
		if spare > 0 then avail[k] = (avail[k] or 0) + spare end
	end

	local wants = {}
	local function demand(id, name)
		local key = keyOf(id)
		if (avail[key] or 0) > 0 then
			avail[key] = avail[key] - 1
		else
			wants[#wants + 1] = {id = id, key = key, name = name or nameOfKey(key)}
		end
	end

	if rawDaftar > 0 then
		for _, e in ipairs(daftar) do
			if not hasKoki(e) then
				for _ = 1, (tonumber(e.n) or 1) do demand(e.menuId) end
			end
		end
	else
		for _, c in ipairs(scanCustomers()) do
			for _, it in ipairs(c.items) do
				local e = byKey[it.key]
				if e then
					for _ = 1, it.qty do demand(e.ids[1], e.name) end
				elseif not warnedCook[it.key] then
					warnedCook[it.key] = true
					log("menu tidak dikenal, tidak dimasak: " .. it.name)
				end
			end
		end
	end
	return wants
end

local lastFull = -1e9
local function doCook()
	updateInflight()
	local cap = tonumber(S.kapBawa) or 6
	local slots = tonumber(S.slotMasak) or 2
	local cooking = #inflight
	for _, m in ipairs(masakanList()) do
		if m.jadi ~= true then cooking = cooking + 1 end
	end
	local _, bagTotal = bagCounts()
	local carried = tonumber(S.totalBawa) or bagTotal

	local free = math.min(slots - cooking, cap - carried - cooking)
	if free <= 0 then
		if cap - carried - cooking <= 0 and os.clock() - lastFull > 20 then
			lastFull = os.clock()
			log("tas penuh (" .. carried .. "/" .. cap .. "), menunggu piring dipakai")
		end
		return
	end

	local started = 0
	for _, w in ipairs(computeWants()) do
		if started >= free then break end
		if not (failUntil[w.key] and os.clock() < failUntil[w.key]) then
			local base, baseCnt = cookNotif[w.key] or 0, cookCount(w.key)
			for _, fl in ipairs(inflight) do
				if fl.key == w.key then
					base = base + 1
					baseCnt = baseCnt + 1
				end
			end
			rMasak:FireServer(w.id)
			inflight[#inflight + 1] = {id = w.id, key = w.key, t = os.clock(), base = base, baseCnt = baseCnt}
			started = started + 1
			cookedN = cookedN + 1
			log("masak " .. w.name)
		end
	end
end

-- ===== DIAGNOSA =====
local function stateDump()
	local out, keys = {}, {}
	local skip = {ulasanRinci = true, acara = true, tiket = true, natal = true, pegawai = true, tukangGerobak = true}
	for k in pairs(S) do keys[#keys + 1] = tostring(k) end
	table.sort(keys)
	for _, k in ipairs(keys) do
		if not skip[k] then out[#out + 1] = (k .. " = " .. flat(S[k], 0, 3)):sub(1, 240) end
	end
	return out
end

-- ===== INFO PANEL (selalu diperbarui, tidak tergantung AUTO) =====
local function refreshInfo()
	local _, bagTotal = bagCounts()
	local cooking = #inflight
	for _, m in ipairs(masakanList()) do
		if m.jadi ~= true then cooking = cooking + 1 end
	end
	local now = os.clock()
	local function cd(isOn, nxt)
		if not isOn then return "off" end
		return math.max(0, math.ceil(nxt - now)) .. "d"
	end
	lblInfo.Text = ("Bawa %d/%d | Dimasak %d | Dilayani %d\nMaling: %d | Bahan %s/%s\nBeli bahan: %s | Isi kulkas: %s"):format(
		tonumber(S.totalBawa) or bagTotal, tonumber(S.kapBawa) or 6, cooking, served, malingKills,
		tostring(S.totalBahan or "?"), tostring(S.kapBahan or "?"),
		cd(opt.Bahan, nextBahan), cd(opt.Kulkas, nextKulkas))
end

task.spawn(function()
	while alive and gui.Parent do
		pcall(refreshInfo)
		task.wait(1)
	end
end)

-- ===== LOOP =====
local function actStep()
	local acted = false
	if malingActive() or buying then return false end   -- maling / urusan keluar didahulukan
	if opt.Layani then acted = doServe() end
	if not acted then setStatus("Menunggu pesanan...") end
end

btnOn.MouseButton1Click:Connect(function()
	on = not on
	run = run + 1
	btnOn.Text = on and "AUTO: ON" or "AUTO: OFF"
	btnOn.BackgroundColor3 = on and ONC or OFFC
	if on then
		inflight = {}
		local my = run
		task.spawn(function()
			while on and run == my and gui.Parent do
				if opt.Masak then
					local ok, e = pcall(doCook)
					if not ok then
						log("ERROR masak " .. tostring(e))
						task.wait(1)
					end
				end
				task.wait(0.12)
			end
		end)
		task.spawn(function()
			while on and run == my and gui.Parent do
				local ok, e = pcall(actStep)
				if not ok then
					log("ERROR " .. tostring(e))
					setStatus("Error: " .. tostring(e))
					task.wait(1)
				end
				task.wait(0.1)
			end
		end)
	else
		setStatus("Berhenti (pukul maling, AFK, bahan & kulkas tetap aktif).")
	end
end)

btnCopy.MouseButton1Click:Connect(function()
	local out = {}
	out[#out + 1] = ("kapBawa=%s slotMasak=%s totalBawa=%s totalDilayani=%s total masak dikirim=%d fireproximityprompt=%s"):format(
		tostring(S.kapBawa), tostring(S.slotMasak), tostring(S.totalBawa), tostring(S.totalDilayani), cookedN,
		tostring(fireproximityprompt ~= nil))

	local names, all = {}, {}
	for _, t in ipairs(malingTargets()) do names[#names + 1] = t.Name end
	local fol = workspace:FindFirstChild("Gangguan")
	if fol then
		for _, m in ipairs(fol:GetChildren()) do all[#all + 1] = m.Name .. "(" .. m.ClassName .. ")" end
	end
	local ht = heldTool()
	out[#out + 1] = ("MALING: target=%s dipukul(remote)=%d kena=%d sapuDipegang=%s remoteGangguan=%s"):format(
		table.concat(names, ","), malingHits, malingKills, tostring(ht and ht.Name), tostring(rGangguan ~= nil))
	out[#out + 1] = "ISI FOLDER GANGGUAN: " .. (#all > 0 and table.concat(all, ", ") or "(kosong / folder tidak ada)")
	out[#out + 1] = ("BAHAN: total=%s/%s pembelian=%d remoteBeli=%s timer=%s tiap=%ds promptToko=%s"):format(
		tostring(S.totalBahan), tostring(S.kapBahan), buyN, tostring(rBeli ~= nil), tostring(opt.Bahan),
		EVERY.Bahan, tostring(shopPrompt and shopPrompt:GetFullName()))
	local kl, kp = myKulkasPrompts()
	out[#out + 1] = ("KULKAS: pengisian=%d remoteKulkas=%s timer=%s tiap=%ds petak=%s jumlahKulkas=%d"):format(
		kulkasN, tostring(rKulkas ~= nil), tostring(opt.Kulkas), EVERY.Kulkas,
		tostring(kp and kp.Name), #kl)
	for _, pr in ipairs(kl) do out[#out + 1] = "  kulkas: " .. pr:GetFullName() end
	out[#out + 1] = "BAWA: " .. flat(S.bawa, 0, 3)
	out[#out + 1] = "DITUNGGU: " .. flat(S.ditunggu, 0, 6):sub(1, 900)
	local dl, raw = daftarList()
	out[#out + 1] = ("DAFTAR: total=%d bukan-ojol=%d"):format(raw, #dl)
	out[#out + 1] = "MASAKAN (semua): " .. flat(S.masakan, 0, 6):sub(1, 900)
	local ws = {}
	for _, w in ipairs(computeWants()) do ws[#ws + 1] = w.id end
	out[#out + 1] = "PERLU DIMASAK: " .. table.concat(ws, ", ")
	local fl = {}
	for _, x in ipairs(inflight) do fl[#fl + 1] = x.id end
	out[#out + 1] = "INFLIGHT: " .. table.concat(fl, ", ")
	for _, c in ipairs(scanCustomers()) do
		local its = {}
		for _, it in ipairs(c.items) do its[#its + 1] = it.qty .. "x " .. it.key end
		out[#out + 1] = ("CUSTOMER: %s => %s (model=%s)"):format(
			c.dish, table.concat(its, " + "), tostring(c.model and c.model.Name))
	end
	do
		local need = {}
		for _, c in ipairs(scanCustomers()) do
			for _, it in ipairs(c.items) do need[it.key] = (need[it.key] or 0) + it.qty end
		end
		local bg, left = bagCounts(), {}
		for k, n in pairs(bg) do
			local extra = n - (need[k] or 0)
			if extra > 0 then left[#left + 1] = extra .. "x " .. nameOfKey(k) end
		end
		out[#out + 1] = "TAS TANPA PEMESAN: " .. table.concat(left, ", ")
	end
	out[#out + 1] = "--- STATE ---"
	for _, l in ipairs(stateDump()) do out[#out + 1] = l end
	out[#out + 1] = "--- LOG ---"
	for _, l in ipairs(Log) do out[#out + 1] = l end
	local text = table.concat(out, "\n")
	if setclipboard then setclipboard(text) end
	btnCopy.Text = "Tersalin " .. #text
	task.wait(2)
	btnCopy.Text = "COPY LOG"
end)

getgenv().WarungV4Clean = function()
	alive = false
	on = false
	run = run + 1
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	pcall(function() gui:Destroy() end)
end

log("siap v5.1. Gangguan=" .. tostring(rGangguan ~= nil) .. " BeliBahan=" .. tostring(rBeli ~= nil) .. " Kulkas=" .. tostring(rKulkas ~= nil))
