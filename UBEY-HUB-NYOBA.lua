-- ==============================================================================
-- UBEY HUB | AUTO FISHING (CastReplication -> JVRollFish -> FishGiver)
-- Key: Supabase Edge Function (verify-key) + token sesi + heartbeat
-- Tab: Fishing (hanya on/off, kecepatan Maks, rod otomatis), Player, TP Player,
--      Summit (Mount Relapse), Settings, Credits
-- ==============================================================================

-- ====== CEGAH LOOP DOBEL JIKA DI-EXECUTE ULANG ======
if getgenv().UbeyHubCleanup then pcall(getgenv().UbeyHubCleanup) end
local RunId = {}
getgenv().UbeyHubRunId = RunId
local function Alive() return getgenv().UbeyHubRunId == RunId end

local Conns = {}
local function Track(c) Conns[#Conns + 1] = c return c end

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")
local Stats = game:GetService("Stats")
local RbxAnalyticsService = game:GetService("RbxAnalyticsService")
local Workspace = game:GetService("Workspace")
local VirtualUser = game:GetService("VirtualUser")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- ====== PENGATURAN ======
local HUB_TITLE = "UBEY HUB"
local HUB_SUBTITLE = "PREMIUM"
local HUB_DISCORD = "discord.gg/YXuYeEpnXE"
local DISCORD_LINK = "https://discord.gg/YXuYeEpnXE"
local LOGO_ASSET = "rbxassetid://90770802417381"
local WIN_W, WIN_H = 580, 360
local KEY_FILE = "UbeyHub_SavedKey.txt"

-- ====== SERVER VERIFIKASI ======
local FUNCTION_URL = "https://vwwxvemxeztfiyuurhro.supabase.co/functions/v1/verify-key"
local SUPABASE_ANON_KEY = "sb_publishable_rMWL7Qrjw9iG0c29vGZ0bw_O3swXT6n"
local HEARTBEAT_INTERVAL = 120

-- ====== SESI KEY ======
local Session = {token = nil, key = nil, expiresAt = 0}

local function IsVerified()
	return Session.token ~= nil and os.time() < Session.expiresAt
end

local function GetHWID()
	local hwid = nil
	pcall(function()
		if gethwid then hwid = gethwid()
		elseif RbxAnalyticsService then hwid = RbxAnalyticsService:GetClientId() end
	end)
	return tostring(hwid or ("UNKNOWN_DEVICE_" .. tostring(LocalPlayer.UserId)))
end
local CurrentHWID = GetHWID()

local function GetRequestFunc()
	return (syn and syn.request) or (http and http.request) or request or http_request or (fluxus and fluxus.request)
end

local function CallServer(body)
	local req = GetRequestFunc()
	if not req then return nil, "Executor tidak mendukung request HTTP." end
	local ok, res = pcall(req, {
		Url = FUNCTION_URL, Method = "POST",
		Headers = {
			["Content-Type"] = "application/json",
			["apikey"] = SUPABASE_ANON_KEY,
			["Authorization"] = "Bearer " .. SUPABASE_ANON_KEY
		},
		Body = HttpService:JSONEncode(body)
	})
	if not ok or not res then return nil, "Gagal terhubung ke server verifikasi." end
	local ok2, data = pcall(function() return HttpService:JSONDecode(res.Body or "") end)
	if ok2 and type(data) == "table" then return data end
	local code = tonumber(res.StatusCode)
	if code and (code < 200 or code >= 300) then
		return nil, "Server error (" .. tostring(code) .. "), coba lagi nanti."
	end
	return nil, "Respon server tidak valid."
end

local State = {Running = false, Count = 0, StartTime = os.time()}
local TgFish
local Gui, BlackScreenGui
local SetStatus = function() end

getgenv().AntiAFKRunning = false
getgenv().WalkSpeedValue = nil

local function StopAll()
	State.Running = false
	getgenv().AntiAFKRunning = false
	if TgFish then TgFish.Set(false) end
end

-- ====== AUTO RECONNECT ======
task.spawn(function()
	pcall(function()
		local gui = CoreGui:WaitForChild("RobloxPromptGui", 30)
		local overlay = gui and gui:WaitForChild("promptOverlay", 30)
		if not overlay then return end
		Track(overlay.ChildAdded:Connect(function(child)
			if child.Name == "ErrorPrompt" then
				task.wait(2)
				pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end)
			end
		end))
	end)
end)

-- ====== ANTI-AFK ======
Track(LocalPlayer.Idled:Connect(function()
	if getgenv().AntiAFKRunning and IsVerified() then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new(0, 0))
		end)
	end
end))

-- ====== WALKSPEED (diterapkan ulang setiap respawn + dijaga dari reset game) ======
local function ApplyWalkSpeed()
	local v = getgenv().WalkSpeedValue
	if not v or not IsVerified() then return end
	pcall(function()
		local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		if not hum then return end
		hum.WalkSpeed = v
		if not hum:GetAttribute("UbeyWS") then
			hum:SetAttribute("UbeyWS", true)
			Track(hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
				local v2 = getgenv().WalkSpeedValue
				if v2 and IsVerified() and hum.WalkSpeed ~= v2 then hum.WalkSpeed = v2 end
			end))
		end
	end)
end

Track(LocalPlayer.CharacterAdded:Connect(function(char)
	pcall(function() char:WaitForChild("Humanoid", 10) end)
	task.wait(0.5)
	ApplyWalkSpeed()
end))

-- ====== FISHING (CastReplication -> JVRollFish -> FishGiver -> CleanupCast) ======
-- Kecepatan dikunci di mode Maks: tanpa jeda tambahan, hasil dicek tiap 0.02 detik.
local VISUAL = true          -- animasi + tali + pelampung ala mancing manual
local CAST_DISTANCE = 7.5
local MAX_WAIT = 13          -- batas tunggu ikan menggigit (detik)
local POLL = 0.02

local FS = ReplicatedStorage:WaitForChild("FishingSystem", 10)

local function FindRemote(name)
	if FS then
		local r = FS:FindFirstChild(name)
		if r then return r end
	end
	for _, v in ipairs(game:GetDescendants()) do
		if v.Name == name and (v:IsA("RemoteEvent") or v:IsA("RemoteFunction")) then return v end
	end
end

local Cast, Roll, Giver, Cleanup, GetData
local RemotesReady = false
local function LoadRemotes()
	if RemotesReady then return true end
	Cast, Roll = FindRemote("CastReplication"), FindRemote("JVRollFish")
	Giver, Cleanup = FindRemote("FishGiver"), FindRemote("CleanupCast")
	GetData = FindRemote("Inventory_GetData")
	RemotesReady = (Cast and Roll and Giver and Cleanup) and true or false
	return RemotesReady
end
LoadRemotes()

local FishConfig
pcall(function() FishConfig = require(FS:WaitForChild("FishingConfig", 5)) end)

-- hookName, beamColor, beamWidth dari FishingConfig.RodConfig
local function RodInfo(rod)
	local ok, c = pcall(function() return FishConfig.GetRodConfig(rod) end)
	if ok and type(c) == "table" then return c end
	return {hookName = "BasicHook", beamColor = Color3.new(1, 1, 1), beamWidth = 0.04}
end

local function SafeCall(r, ...)
	local args = table.pack(...)
	local done, ok, res = false, false, nil
	task.spawn(function()
		ok, res = pcall(function()
			if r:IsA("RemoteFunction") then return r:InvokeServer(table.unpack(args, 1, args.n)) end
			r:FireServer(table.unpack(args, 1, args.n))
			return true
		end)
		done = true
	end)
	local t = 0
	while not done and t < 5 do task.wait(0.1) t = t + 0.1 end
	return done and ok, res
end

local function CancelCast()
	if Cleanup then pcall(function() Cleanup:FireServer() end) end
end

-- ====== ROD OTOMATIS (rod yang sedang dipegang, tidak ganti-ganti sendiri) ======
local function KnownRod(name)
	local ok, r = pcall(function() return FishConfig.RodConfig[name] end)
	return ok and r ~= nil
end

local function IsRodTool(t)
	return t:IsA("Tool") and (KnownRod(t.Name) or string.find(string.lower(t.Name), "rod") ~= nil)
end

local currentRod = "Basic Rod"
local function RefreshRod()
	local found
	local char = LocalPlayer.Character
	if char then
		for _, t in ipairs(char:GetChildren()) do
			if IsRodTool(t) then found = t.Name break end
		end
	end
	if not found and GetData and GetData:IsA("RemoteFunction") then
		local ok, data = SafeCall(GetData)
		if ok and type(data) == "table" and type(data.LastRod) == "string" and data.LastRod ~= "" then
			found = data.LastRod
		end
	end
	if not found then
		local bp = LocalPlayer:FindFirstChild("Backpack")
		if bp then
			for _, t in ipairs(bp:GetChildren()) do
				if IsRodTool(t) then found = t.Name break end
			end
		end
	end
	if found then currentRod = found end
	return currentRod
end

-- rod di tangan; hanya pasang rod yang namanya sama dengan rod terdeteksi
local function HeldRod()
	local char = LocalPlayer.Character
	if not char then return nil end
	for _, t in ipairs(char:GetChildren()) do
		if IsRodTool(t) then return t end
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local bp = LocalPlayer:FindFirstChild("Backpack")
	local t = bp and bp:FindFirstChild(currentRod)
	if hum and t and t:IsA("Tool") then
		pcall(function() hum:EquipTool(t) end)
		task.wait(0.15)
		return t
	end
end

-- ====== ANIMASI ======
local animObj, tracks = {}, {}
local function FindAnim(name)
	if animObj[name] then return animObj[name] end
	for _, v in ipairs((FS or ReplicatedStorage):GetDescendants()) do
		if v:IsA("Animation") and v.Name == name then animObj[name] = v return v end
	end
end

local function StopAnims(except)
	for n, c in pairs(tracks) do
		if n ~= except then pcall(function() c.track:Stop(0.1) end) end
	end
end

local function PlayAnim(name)
	if not VISUAL then return end
	pcall(function()
		local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		local animator = hum and hum:FindFirstChildOfClass("Animator")
		if not animator then return end
		StopAnims(name)
		local c = tracks[name]
		if not c or c.animator ~= animator then
			local a = FindAnim(name)
			if not a then return end
			local t = animator:LoadAnimation(a)
			t.Priority = Enum.AnimationPriority.Action
			c = {animator = animator, track = t}
			tracks[name] = c
		end
		c.track.Looped = true
		if not c.track.IsPlaying then c.track:Play(0.1) end
	end)
end

-- ====== TALI + PELAMPUNG ======
local Bobber, TipAtt

local function ClearLine()
	if Bobber then pcall(function() Bobber:Destroy() end) Bobber = nil end
	if TipAtt then pcall(function() TipAtt:Destroy() end) TipAtt = nil end
end

local function FindTip(tool, hrp)
	for _, d in ipairs(tool:GetDescendants()) do
		if d:IsA("Attachment") then
			local n = string.lower(d.Name)
			if string.find(n, "tip") or string.find(n, "line") or string.find(n, "rope")
				or string.find(n, "string") or string.find(n, "hook") then
				return d, false
			end
		end
	end
	local best, bd = nil, -1
	for _, d in ipairs(tool:GetDescendants()) do
		if d:IsA("BasePart") then
			local dist = (d.Position - hrp.Position).Magnitude
			if dist > bd then best, bd = d, dist end
		end
	end
	if best then
		local a = Instance.new("Attachment")
		a.Name = "UbeyTip"
		a.Parent = best
		return a, true
	end
end

local function MakeBobber(info)
	local template
	pcall(function() template = FS.Assets.Hook:FindFirstChild(info.hookName) end)
	local obj
	if template then
		obj = template:Clone()
	else
		obj = Instance.new("Part")
		obj.Shape = Enum.PartType.Ball
		obj.Size = Vector3.new(0.8, 0.8, 0.8)
		obj.Color = Color3.fromRGB(255, 70, 70)
	end
	local main
	if obj:IsA("BasePart") then
		main = obj
	else
		main = obj:IsA("Model") and (obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true))
			or obj:FindFirstChildWhichIsA("BasePart", true)
	end
	if not main then obj:Destroy() return nil end
	for _, p in ipairs(obj:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
		end
	end
	if obj:IsA("BasePart") then obj.Anchored, obj.CanCollide, obj.CanQuery, obj.CanTouch = true, false, false, false end
	return obj, main
end

local function Place(obj, cf)
	if obj:IsA("Model") then obj:PivotTo(cf) else obj.CFrame = cf end
end

local function ShowLine(land, tool)
	if not VISUAL then return end
	pcall(function()
		ClearLine()
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if not (hrp and tool) then return end
		local tip, created = FindTip(tool, hrp)
		if not tip then return end
		local info = RodInfo(currentRod)
		local obj, main = MakeBobber(info)
		if not obj then return end
		Place(obj, CFrame.new(tip.WorldPosition))
		obj.Parent = Workspace

		local a1 = Instance.new("Attachment")
		a1.Parent = main
		local beam = Instance.new("Beam")
		beam.Attachment0, beam.Attachment1 = tip, a1
		beam.Width0, beam.Width1 = info.beamWidth or 0.04, info.beamWidth or 0.04
		beam.Color = ColorSequence.new(info.beamColor or Color3.new(1, 1, 1))
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Parent = main

		Bobber, TipAtt = obj, created and tip or nil

		-- pelampung terbang ke air (~0.5 detik)
		local from = tip.WorldPosition
		for i = 1, 10 do
			if Bobber ~= obj then return end
			local t = i / 10
			Place(obj, CFrame.new(from:Lerp(land, t) + Vector3.new(0, math.sin(t * math.pi) * 3, 0)))
			task.wait(0.05)
		end
	end)
end

-- ====== POSISI LEMPAR & HASIL JVRollFish ======
local function LandPos(origin, look)
	local base = origin + Vector3.new(look.X, 0, look.Z) * CAST_DISTANCE
	local ok, hit = pcall(function()
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = {LocalPlayer.Character}
		rp.IgnoreWater = false
		return Workspace:Raycast(base + Vector3.new(0, 10, 0), Vector3.new(0, -60, 0), rp)
	end)
	if ok and hit then return hit.Position end
	return base + Vector3.new(0, -7.1, 0)
end

local function Field(t, ...)
	for _, k in ipairs({...}) do
		if t[k] ~= nil then return t[k] end
	end
end

-- baca hasil JVRollFish (tabel, nilai terpisah, atau dibungkus boolean)
local function ParseFish(a, b, c, land)
	local name, rarity, weight, hook
	if type(a) == "table" then
		local f = a
		for _, k in ipairs({"fish", "Fish", "data", "Data", "result", "Result"}) do
			if type(a[k]) == "table" then f = a[k] break end
		end
		name = Field(f, "name", "Name", "fishName", "FishName", "fish")
		rarity = Field(f, "rarity", "Rarity")
		weight = Field(f, "weight", "Weight", "kg", "Kg")
		hook = Field(f, "hookPosition") or Field(a, "hookPosition")
	elseif type(a) == "string" then
		name, rarity, weight = a, b, c
	end
	if type(name) ~= "string" then return nil end

	local entry
	pcall(function()
		for _, f in ipairs(FishConfig.FishTable) do
			if f.name == name then entry = f break end
		end
	end)
	if type(a) == "string" and FishConfig and not entry then return nil end
	if type(rarity) ~= "string" then rarity = entry and entry.rarity or "Common" end
	weight = tonumber(weight)
	if not weight then
		local lo = entry and entry.minKg or 1
		local hi = entry and entry.maxKg or 10
		weight = math.floor((lo + math.random() * (hi - lo)) * 10) / 10
	end
	return {hookPosition = hook or land, name = name, rarity = rarity, weight = weight}
end

local function ParseAll(pk, land)
	for i = 2, pk.n do
		local f = ParseFish(pk[i], pk[i + 1], pk[i + 2], land)
		if f then return f end
	end
end

local function Dump(v, d)
	d = d or 0
	if type(v) ~= "table" then return tostring(v) end
	if d >= 3 then return "{...}" end
	local parts = {}
	for k, x in pairs(v) do table.insert(parts, tostring(k) .. "=" .. Dump(x, d + 1)) end
	return "{" .. table.concat(parts, ", ") .. "}"
end

local function DumpAll(pk)
	if pk.n < 2 then return "(kosong)" end
	local out = {}
	for i = 2, pk.n do table.insert(out, Dump(pk[i])) end
	return table.concat(out, " | ")
end

-- ====== NOTIF IKAN GAGAL ======
local FailLog, lastNotif = {}, 0

local function ReportFail(stage, rar, detail)
	local line = string.format("[%s] %s | rod=%s | %s", os.date("%H:%M:%S"), stage, tostring(rar), tostring(detail))
	FailLog[#FailLog + 1] = line
	if #FailLog > 30 then table.remove(FailLog, 1) end
	SetStatus("Gagal: " .. stage)
	pcall(function() if setclipboard then setclipboard(table.concat(FailLog, "\n")) end end)
	if os.clock() - lastNotif >= 3 then
		lastNotif = os.clock()
		pcall(function()
			StarterGui:SetCore("SendNotification", {
				Title = "Ikan gagal diambil",
				Text = stage,
				Duration = 4
			})
		end)
	end
end

local fishCycleN = 0
local FishDirty = false

local function FishCycle()
	local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not hrp then
		SetStatus("Karakter tidak ada")
		task.wait(1)
		return
	end
	FishDirty = true
	fishCycleN = fishCycleN + 1
	if fishCycleN % 10 == 1 then RefreshRod() end

	local look = hrp.CFrame.LookVector
	local origin = hrp.Position
	local dir = Vector3.new(look.X * 25, 5, look.Z * 25)
	local land = LandPos(origin, look)

	SetStatus("Rod: " .. currentRod .. " | Melempar...")
	local tool = HeldRod()
	Cast:FireServer(origin, dir, currentRod, math.random(95, 100))
	PlayAnim("WaitingAnimation")
	task.spawn(ShowLine, land, tool)

	-- cek JVRollFish terus sampai server memberi ikan (nil = belum menggigit)
	local t0 = os.clock()
	local pk, payload
	while State.Running and os.clock() - t0 < MAX_WAIT do
		pk = table.pack(pcall(function() return Roll:InvokeServer(1, land) end))
		payload = pk[1] and ParseAll(pk, land)
		if payload or not pk[1] then break end
		task.wait(POLL)
	end
	if not State.Running then return end

	if not payload then
		ReportFail("JVRollFish tidak memberi ikan", currentRod, "ok=" .. tostring(pk and pk[1]) .. " hasil=" .. DumpAll(pk))
		CancelCast()
		ClearLine()
		PlayAnim("EquippedAnimation")
		RefreshRod()
		task.wait(2)
		return
	end

	PlayAnim("PullingAnimation")
	Giver:FireServer(payload)
	Cleanup:FireServer()
	ClearLine()
	PlayAnim("EquippedAnimation")
	State.Count = State.Count + 1
	SetStatus(string.format("%s (%s) %.1fkg\nTotal: %d", payload.name, payload.rarity, payload.weight, State.Count))
end

task.spawn(function()
	while Alive() do
		if State.Running then
			if not IsVerified() then
				StopAll()
				task.wait(0.5)
			else
				local ok, err = pcall(FishCycle)
				if not ok then
					SetStatus("Error: " .. tostring(err))
					task.wait(1)
				else
					task.wait()
				end
			end
		else
			if FishDirty then
				FishDirty = false
				StopAnims()
				ClearLine()
			end
			task.wait(0.3)
		end
	end
end)

-- ====== GUI ======
local function GetGuiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	return PlayerGui
end
local GuiParent = GetGuiParent()

pcall(function()
	for _, p in ipairs({GuiParent, PlayerGui}) do
		for _, n in ipairs({"UbeyHub", "UbeyBlackScreen"}) do
			local old = p:FindFirstChild(n)
			if old then old:Destroy() end
		end
	end
end)

Gui = Instance.new("ScreenGui")
Gui.Name = "UbeyHub"
Gui.ResetOnSpawn = false
Gui.DisplayOrder = 100
Gui.Parent = GuiParent

getgenv().UbeyHubCleanup = function()
	State.Running = false
	getgenv().AntiAFKRunning = false
	getgenv().UbeyHubRunId = nil
	for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
	pcall(ClearLine)
	pcall(StopAnims)
	if Gui then pcall(function() Gui:Destroy() end) end
	if BlackScreenGui then pcall(function() BlackScreenGui:Destroy() end) end
end

local C = {
	bg = Color3.fromRGB(9, 12, 26), card = Color3.fromRGB(15, 21, 44), line = Color3.fromRGB(30, 42, 90),
	accent = Color3.fromRGB(45, 95, 255), off = Color3.fromRGB(32, 44, 105),
	text = Color3.fromRGB(240, 243, 255), sub = Color3.fromRGB(150, 160, 195),
	good = Color3.fromRGB(0, 230, 150), bad = Color3.fromRGB(255, 80, 80), warn = Color3.fromRGB(255, 200, 0)
}

local function New(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function Round(o, r) return New("UICorner", {CornerRadius = UDim.new(0, r or 8)}, o) end
local function Label(parent, text, size, color, font, pos, sz, align)
	return New("TextLabel", {
		BackgroundTransparency = 1, Text = text, TextSize = size, TextColor3 = color,
		Font = font, Position = pos or UDim2.new(), Size = sz or UDim2.new(1, 0, 1, 0),
		TextXAlignment = align or Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd
	}, parent)
end
local function MakeDraggable(obj, handle)
	handle = handle or obj
	local dragging, dragInput, dragStart, startPos, moved
	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, moved = true, false
			dragStart, startPos = input.Position, obj.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then dragging = false end
			end)
		end
	end)
	handle.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			dragInput = input
		end
	end)
	Track(UIS.InputChanged:Connect(function(input)
		if input == dragInput and dragging then
			local d = input.Position - dragStart
			if d.Magnitude > 12 then moved = true end
			if moved then
				obj.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end
	end))
	return function() return moved end
end

-- ====== KEY PAGE ======
local KeyFrame = New("Frame", {
	Size = UDim2.new(0, 400, 0, 262), Position = UDim2.new(0.5, -200, 0.5, -131),
	BackgroundColor3 = C.bg, Visible = false, Active = true
}, Gui)
Round(KeyFrame, 14)
New("UIStroke", {Color = C.line, Thickness = 1.5}, KeyFrame)
MakeDraggable(KeyFrame)

Label(KeyFrame, HUB_TITLE, 16, C.text, Enum.Font.GothamBold, UDim2.new(0, 20, 0, 12), UDim2.new(1, -40, 0, 22))
Label(KeyFrame, HUB_SUBTITLE, 10, C.warn, Enum.Font.GothamBold, UDim2.new(0, 20, 0, 32), UDim2.new(1, -40, 0, 14))
Label(KeyFrame, "Masukkan key untuk melanjutkan.", 12, C.sub, Enum.Font.Gotham, UDim2.new(0, 20, 0, 62), UDim2.new(1, -40, 0, 18))

local KeyBox = New("TextBox", {
	Size = UDim2.new(1, -40, 0, 40), Position = UDim2.new(0, 20, 0, 88),
	BackgroundColor3 = C.card, PlaceholderText = "Paste key di sini...", PlaceholderColor3 = C.sub,
	Text = "", TextColor3 = C.text, Font = Enum.Font.Gotham, TextSize = 13, ClearTextOnFocus = false
}, KeyFrame)
Round(KeyBox, 10)
New("UIStroke", {Color = C.line}, KeyBox)

local SubmitKeyBtn = New("TextButton", {
	Size = UDim2.new(0.5, -26, 0, 38), Position = UDim2.new(0, 20, 0, 140),
	BackgroundColor3 = C.accent, Text = "Verifikasi Key", TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold, TextSize = 13
}, KeyFrame)
Round(SubmitKeyBtn, 10)

local GetKeyBtn = New("TextButton", {
	Size = UDim2.new(0.5, -26, 0, 38), Position = UDim2.new(0.5, 6, 0, 140),
	BackgroundColor3 = Color3.fromRGB(88, 101, 242), Text = "Get Key (Discord)", TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold, TextSize = 13
}, KeyFrame)
Round(GetKeyBtn, 10)

local StatusKey = Label(KeyFrame, "", 11, C.bad, Enum.Font.Gotham, UDim2.new(0, 20, 0, 188), UDim2.new(1, -40, 0, 22), Enum.TextXAlignment.Center)

local Disclosure = Label(KeyFrame, "Saat verifikasi, username Roblox & ID perangkat (HWID) dikirim ke server untuk mengikat key ke akunmu.",
	10, C.sub, Enum.Font.Gotham, UDim2.new(0, 20, 0, 214), UDim2.new(1, -40, 0, 36), Enum.TextXAlignment.Center)
Disclosure.TextWrapped = true
Disclosure.TextTruncate = Enum.TextTruncate.None

-- ====== MAIN WINDOW ======
local Main = New("Frame", {
	Size = UDim2.new(0, WIN_W, 0, WIN_H), Position = UDim2.new(0.5, -WIN_W / 2, 0.5, -WIN_H / 2),
	BackgroundColor3 = C.bg, Visible = false, ClipsDescendants = true, Active = true
}, Gui)
Round(Main, 14)
New("UIStroke", {Color = C.line, Thickness = 1.5}, Main)

local Header = New("Frame", {Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1}, Main)
MakeDraggable(Main, Header)
Label(Header, HUB_TITLE, 15, C.text, Enum.Font.GothamBold, UDim2.new(0, 16, 0, 5), UDim2.new(0, 110, 0, 20))
Label(Header, HUB_SUBTITLE, 10, C.warn, Enum.Font.GothamBold, UDim2.new(0, 16, 0, 23), UDim2.new(0, 110, 0, 14))

local StatLabel = Label(Header, "📊 Fish: 0  |  ⏱️ 00s", 11, C.accent, Enum.Font.GothamBold, UDim2.new(0, 130, 0, 0), UDim2.new(0, 260, 1, 0))
local PingLabel = Label(Header, "📡 -- ms", 11, C.good, Enum.Font.GothamBold, UDim2.new(0, 380, 0, 0), UDim2.new(1, -470, 1, 0), Enum.TextXAlignment.Right)

local MinimizeBtn = New("TextButton", {
	Size = UDim2.new(0, 34, 0, 34), Position = UDim2.new(1, -80, 0, 4), BackgroundTransparency = 1,
	Text = "-", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 20
}, Header)
local CloseBtn = New("TextButton", {
	Size = UDim2.new(0, 34, 0, 34), Position = UDim2.new(1, -44, 0, 4), BackgroundTransparency = 1,
	Text = "X", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 16
}, Header)

local Body = New("Frame", {Size = UDim2.new(1, 0, 1, -42), Position = UDim2.new(0, 0, 0, 42), BackgroundTransparency = 1}, Main)

local Sidebar = New("Frame", {
	Size = UDim2.new(0, 150, 1, -10), Position = UDim2.new(0, 8, 0, 0), BackgroundTransparency = 1
}, Body)
New("UIListLayout", {Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder}, Sidebar)

New("Frame", {Size = UDim2.new(0, 2, 1, -24), Position = UDim2.new(0, 166, 0, 4), BackgroundColor3 = C.accent, BorderSizePixel = 0}, Body)

local Content = New("Frame", {Size = UDim2.new(1, -186, 1, 0), Position = UDim2.new(0, 178, 0, 0), BackgroundTransparency = 1}, Body)
local TitleLabel = Label(Content, "Fishing", 19, C.text, Enum.Font.GothamBold, UDim2.new(0, 2, 0, 0), UDim2.new(1, 0, 0, 30))

-- ====== SISTEM TAB ======
local Tabs = {}
local CurrentPage

local function SelectTab(tab)
	for _, t in ipairs(Tabs) do
		local on = t == tab
		t.page.Visible = on
		t.bar.Visible = on
		t.btn.BackgroundTransparency = on and 0 or 1
	end
	TitleLabel.Text = tab.name
end

local function AddTab(icon, name)
	local btn = New("TextButton", {
		Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = C.card, AutoButtonColor = false, Text = "",
		LayoutOrder = #Tabs + 1
	}, Sidebar)
	Round(btn, 10)
	local bar = New("Frame", {Size = UDim2.new(0, 3, 0, 18), Position = UDim2.new(0, 2, 0.5, -9), BackgroundColor3 = C.accent, BorderSizePixel = 0}, btn)
	Round(bar, 2)
	Label(btn, icon, 15, C.text, Enum.Font.Gotham, UDim2.new(0, 12, 0, 0), UDim2.new(0, 24, 1, 0), Enum.TextXAlignment.Center)
	Label(btn, name, 12, C.text, Enum.Font.GothamMedium, UDim2.new(0, 42, 0, 0), UDim2.new(1, -46, 1, 0))

	local page = New("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -44), Position = UDim2.new(0, 0, 0, 38), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.accent,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false
	}, Content)
	New("UIListLayout", {Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder}, page)
	New("UIPadding", {PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 8)}, page)

	local tab = {btn = btn, bar = bar, page = page, name = name}
	Tabs[#Tabs + 1] = tab
	btn.MouseButton1Click:Connect(function() SelectTab(tab) end)
	return tab
end

local FishTab = AddTab("🎣", "Fishing")
local PlayerTab = AddTab("⚡", "Player")
local TpTab = AddTab("👥", "TP Player")
local SummitTab = AddTab("🏔️", "Summit")
local SettingsTab = AddTab("⚙️", "Settings")
local CreditsTab = AddTab("💎", "Credits")
SelectTab(FishTab)

local isMinimized = false
MinimizeBtn.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	Body.Visible = not isMinimized
	TweenService:Create(Main, TweenInfo.new(0.2, Enum.EasingStyle.Quart), {
		Size = UDim2.new(0, WIN_W, 0, isMinimized and 42 or WIN_H)
	}):Play()
end)
CloseBtn.MouseButton1Click:Connect(function() Main.Visible = false end)

-- ====== KOMPONEN ======
local function Card(h)
	local f = New("Frame", {Size = UDim2.new(1, -4, 0, h or 54), BackgroundColor3 = C.card}, CurrentPage)
	Round(f, 10)
	New("UIStroke", {Color = C.line, Thickness = 1}, f)
	return f
end

local function CardText(card, title, desc, rightPad)
	Label(card, title, 13, C.text, Enum.Font.GothamMedium, UDim2.new(0, 12, 0, 8), UDim2.new(1, -rightPad, 0, 18))
	if desc and desc ~= "" then
		Label(card, desc, 11, C.sub, Enum.Font.Gotham, UDim2.new(0, 12, 0, 27), UDim2.new(1, -rightPad, 0, 18))
	end
end

local function Section(text, color)
	return Label(CurrentPage, text, 12, color or C.accent, Enum.Font.GothamBold, nil, UDim2.new(1, -4, 0, 22))
end

local function Toggle(title, desc, cb)
	local card = Card(54)
	CardText(card, title, desc, 90)
	local sw = New("TextButton", {
		Text = "", AutoButtonColor = false, Size = UDim2.new(0, 52, 0, 26),
		Position = UDim2.new(1, -64, 0.5, -13), BackgroundColor3 = C.off
	}, card)
	Round(sw, 13)
	local knob = New("Frame", {Size = UDim2.new(0, 20, 0, 20), Position = UDim2.new(0, 3, 0.5, -10), BackgroundColor3 = C.accent}, sw)
	Round(knob, 10)
	local state = false
	local function render()
		local ti = TweenInfo.new(0.15)
		TweenService:Create(knob, ti, {
			Position = state and UDim2.new(1, -23, 0.5, -10) or UDim2.new(0, 3, 0.5, -10),
			BackgroundColor3 = state and Color3.new(1, 1, 1) or C.accent
		}):Play()
		TweenService:Create(sw, ti, {BackgroundColor3 = state and C.accent or C.off}):Play()
	end
	render()
	sw.MouseButton1Click:Connect(function()
		if not IsVerified() then
			state = false
			render()
			return
		end
		state = not state
		render()
		task.spawn(cb, state)
	end)
	return {Set = function(v) state = v and true or false; render() end}
end

local function Button(title, desc, btnText, cb, color)
	local card = Card(54)
	CardText(card, title, desc, 130)
	local b = New("TextButton", {
		Size = UDim2.new(0, 104, 0, 34), Position = UDim2.new(1, -116, 0.5, -17),
		BackgroundColor3 = color or C.accent, Text = btnText, TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold, TextSize = 12, TextTruncate = Enum.TextTruncate.AtEnd
	}, card)
	Round(b, 8)
	b.MouseButton1Click:Connect(function()
		if not IsVerified() then return end
		task.spawn(cb, b)
	end)
	return b
end

local function Input(title, desc, default, placeholder, cb)
	local card = Card(54)
	CardText(card, title, desc, 140)
	local box = New("TextBox", {
		Size = UDim2.new(0, 112, 0, 34), Position = UDim2.new(1, -124, 0.5, -17),
		BackgroundColor3 = C.bg, Text = tostring(default or ""), PlaceholderText = placeholder or "",
		PlaceholderColor3 = C.sub, TextColor3 = C.text, Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false
	}, card)
	Round(box, 8)
	New("UIStroke", {Color = C.line}, box)
	box.FocusLost:Connect(function() cb(box.Text, box) end)
	return box
end

local function Flash(btn, text, ok)
	local old = btn.Text
	local oldColor = btn.BackgroundColor3
	btn.Text = text
	btn.BackgroundColor3 = ok and C.good or C.bad
	task.wait(1.8)
	btn.Text = old
	btn.BackgroundColor3 = oldColor
end

local function StatusCard(initial)
	local card = Card(64)
	local lbl = Label(card, initial, 11, C.text, Enum.Font.Gotham, UDim2.new(0, 12, 0, 8), UDim2.new(1, -24, 1, -16))
	lbl.TextWrapped = true
	lbl.TextTruncate = Enum.TextTruncate.None
	lbl.TextYAlignment = Enum.TextYAlignment.Top
	return function(t) lbl.Text = t end
end

-- Input angka dengan batas min/max (dipakai tab Summit)
local function NumInput(title, desc, min, max, apply)
	Input(title, desc, min, tostring(min), function(t, box)
		if not IsVerified() then return end
		local num = tonumber(t) or min
		num = math.clamp(num, min, max)
		num = math.floor(num * 100 + 0.5) / 100
		box.Text = tostring(num)
		apply(num)
	end)
end

-- ====== KUNCI ULANG ======
local function Lock(msg)
	Session.token, Session.key, Session.expiresAt = nil, nil, 0
	StopAll()
	pcall(function()
		Main.Visible = false
		KeyFrame.Visible = true
		StatusKey.TextColor3 = C.bad
		StatusKey.Text = msg or ""
	end)
end

-- Anti-tamper: kalau KeyFrame dihapus, cabut sesi dan matikan semua fitur
task.spawn(function()
	while Alive() do
		task.wait(2)
		if not KeyFrame or not KeyFrame.Parent then
			Session.token, Session.key, Session.expiresAt = nil, nil, 0
			State.Running = false
			getgenv().AntiAFKRunning = false
			if Main and Main.Parent then Main:Destroy() end
			break
		end
	end
end)

-- Heartbeat: server bisa mencabut key kapan saja
task.spawn(function()
	while Alive() do
		task.wait(HEARTBEAT_INTERVAL)
		if Alive() and Session.token then
			local data = CallServer({
				action = "heartbeat", key = Session.key, token = Session.token,
				hwid = CurrentHWID, username = LocalPlayer.Name
			})
			if data and data.ok then
				Session.token = data.token or Session.token
				Session.expiresAt = os.time() + (tonumber(data.ttl) or 300) + 60
			elseif data and data.ok == false then
				Lock(data.reason or "Sesi key dicabut oleh server.")
			end
			if Session.token and os.time() >= Session.expiresAt then
				Lock("Sesi kedaluwarsa, verifikasi ulang.")
			end
		end
	end
end)

-- ====== TAB 1: FISHING (hanya on/off, kecepatan Maks, rod otomatis) ======
CurrentPage = FishTab.page

TgFish = Toggle("Auto Fishing", "Kecepatan Maks. Rod yang dipegang terdeteksi otomatis.", function(v)
	if v and not LoadRemotes() then
		SetStatus("Remote fishing tidak ditemukan di game ini.")
		StopAll()
		return
	end
	State.Running = v
	if v then
		RefreshRod()
		SetStatus("Berjalan... Rod: " .. currentRod)
		PlayAnim("EquippedAnimation")
	else
		SetStatus("Berhenti.")
		CancelCast()
	end
end)

SetStatus = StatusCard("Siap. Pegang rod, hadapkan karakter ke air, lalu nyalakan.")

-- ====== TAB 2: PLAYER ======
CurrentPage = PlayerTab.page
Section("PLAYER SETTINGS")

Input("WalkSpeed", "Kecepatan jalan (tetap setelah respawn)", "", "50", function(t, box)
	local num = tonumber(t)
	if not (num and IsVerified()) then return end
	num = math.clamp(num, 1, 200)
	box.Text = tostring(num)
	getgenv().WalkSpeedValue = num
	ApplyWalkSpeed()
end)

Toggle("Anti-AFK", "Cegah kick karena idle.", function(v)
	getgenv().AntiAFKRunning = v
end)

-- ====== TAB 3: TP PLAYER ======
CurrentPage = TpTab.page

local RefreshPlayerBtn = New("TextButton", {
	Size = UDim2.new(1, -4, 0, 38), BackgroundColor3 = Color3.fromRGB(0, 100, 180),
	Text = "🔄 Refresh / Scan Pemain", TextColor3 = Color3.new(1, 1, 1),
	Font = Enum.Font.GothamBold, TextSize = 12, LayoutOrder = 0
}, TpTab.page)
Round(RefreshPlayerBtn, 8)

local PlayerListContainer = New("Frame", {
	Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1, LayoutOrder = 1
}, TpTab.page)
New("UIListLayout", {Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder}, PlayerListContainer)

local function ScanAndDisplayPlayers()
	if not Alive() then return end
	for _, child in ipairs(PlayerListContainer:GetChildren()) do
		if child:IsA("TextButton") then child:Destroy() end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			local pBtn = New("TextButton", {
				Size = UDim2.new(1, 0, 0, 38), BackgroundColor3 = C.card,
				Text = "👤 " .. plr.Name .. " (" .. plr.DisplayName .. ")",
				TextColor3 = C.text, Font = Enum.Font.GothamMedium, TextSize = 11,
				TextTruncate = Enum.TextTruncate.AtEnd
			}, PlayerListContainer)
			Round(pBtn, 8)
			New("UIStroke", {Color = C.line, Thickness = 1}, pBtn)
			pBtn.MouseButton1Click:Connect(function()
				if not IsVerified() then return end
				pcall(function()
					local hrpTarget = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
					local myHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
					if hrpTarget and myHrp then
						myHrp.AssemblyLinearVelocity = Vector3.zero
						myHrp.CFrame = hrpTarget.CFrame + Vector3.new(0, 5, 0)
					end
				end)
			end)
		end
	end
end

RefreshPlayerBtn.MouseButton1Click:Connect(function()
	if not IsVerified() then return end
	ScanAndDisplayPlayers()
end)
Track(Players.PlayerAdded:Connect(function() task.wait(1) ScanAndDisplayPlayers() end))
Track(Players.PlayerRemoving:Connect(function() task.wait(0.2) ScanAndDisplayPlayers() end))
task.spawn(function() task.wait(2) ScanAndDisplayPlayers() end)

-- ====== TAB: AUTO SUMMIT (Mount Relapse: JaleMaps.Checkpoints -> Summit -> SummitPlus -> ResetCheckpoint) ======
CurrentPage = SummitTab.page
Section("AUTO SUMMIT")

local SUMMIT_DELAY = 0.6
local SummitToken = 0
local TgSummit
local IncludePlus = true
local SetSummitStatus

local function CheckpointFolder()
	local maps = Workspace:FindFirstChild("JaleMaps")
	return maps and maps:FindFirstChild("Checkpoints")
end

local MAX_CP = 25

-- cari CP berdasarkan nomor (CP1 / CP01 sama saja)
local function FindCP(n)
	local f = CheckpointFolder()
	if not f then return nil end
	for _, c in ipairs(f:GetChildren()) do
		if c:IsA("PVInstance") and tonumber(string.match(c.Name, "^CP0*(%d+)$")) == n then
			return c
		end
	end
end

local function Named(name)
	local f = CheckpointFolder()
	return f and f:FindFirstChild(name)
end

local function GoTo(inst)
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hrp and inst and inst:IsA("PVInstance")) then return false end
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = inst:GetPivot() + Vector3.new(0, 4, 0)
	if firetouchinterest then
		local parts = {}
		if inst:IsA("BasePart") then parts[1] = inst end
		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("BasePart") and #parts < 12 then parts[#parts + 1] = d end
		end
		for _, part in ipairs(parts) do
			pcall(function()
				firetouchinterest(hrp, part, 0)
				firetouchinterest(hrp, part, 1)
			end)
		end
	end
	return true
end

local function Active(token)
	return Alive() and SummitToken == token and IsVerified()
end

-- tunggu objek ter-render; timeout (detik) opsional, nil = tunggu terus
local function WaitFor(token, getter, label, timeout)
	local t0, lastReq = os.clock(), 0
	while Active(token) do
		local inst = getter()
		if inst then return inst end
		if timeout and os.clock() - t0 >= timeout then return nil end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp and os.clock() - lastReq > 2 then
			lastReq = os.clock()
			pcall(function() LocalPlayer:RequestStreamingAround(hrp.Position) end)
		end
		SetSummitStatus(string.format("Menunggu %s render... (%ds)", label, math.floor(os.clock() - t0)))
		task.wait(0.25)
	end
	return nil
end

local function FlatDir(v)
	local h = v and Vector3.new(v.X, 0, v.Z) or Vector3.new(0, 0, -1)
	if h.Magnitude < 0.01 then h = Vector3.new(0, 0, -1) end
	return h.Unit
end

-- Tahap 1: minta server me-load area di titik kandidat (mulai dari arah CP sebelumnya)
local function Discover(token, getter, label, fromPos, heading, budget)
	local inst = getter()
	if inst then return inst end
	local h = FlatDir(heading)
	local angles = {0, 30, -30, 60, -60, 90, -90, 135, -135, 180}
	local t0 = os.clock()
	for r = 40, 800, 40 do
		for _, deg in ipairs(angles) do
			if not Active(token) or os.clock() - t0 > budget then return nil end
			local rad = math.rad(deg)
			local dir = Vector3.new(
				h.X * math.cos(rad) - h.Z * math.sin(rad), 0,
				h.X * math.sin(rad) + h.Z * math.cos(rad)
			)
			local pos = fromPos + dir * r + Vector3.new(0, r * 0.2, 0)
			SetSummitStatus(string.format("Mencari %s... (jarak %d)", label, r))
			pcall(function() LocalPlayer:RequestStreamingAround(pos, 0.4) end)
			inst = getter()
			if inst then return inst end
		end
	end
	return nil
end

-- Tahap 2: karakter terbang (noclip) ke arah CP berikutnya sampai objeknya muncul
local FLY_SPEED = 70
local function FlySearch(token, getter, label, heading, budget)
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then return nil end

	local flat = FlatDir(heading)
	local hm = heading and Vector3.new(heading.X, 0, heading.Z).Magnitude or 0
	local slope = hm > 1 and math.clamp(heading.Y / hm, -0.3, 0.6) or 0.2
	local dir = (flat + Vector3.new(0, slope, 0)).Unit

	-- noclip + anchor selama terbang
	local saved = {}
	for _, p in ipairs(char:GetDescendants()) do
		if p:IsA("BasePart") and p.CanCollide then
			saved[#saved + 1] = p
			p.CanCollide = false
		end
	end
	hrp.Anchored = true
	hrp.CFrame = hrp.CFrame + Vector3.new(0, 25, 0)

	local found
	local t0, lastReq = os.clock(), 0
	while Active(token) and os.clock() - t0 < budget do
		local dt = task.wait()
		if not hrp.Parent then break end
		hrp.CFrame = hrp.CFrame + dir * FLY_SPEED * dt
		if os.clock() - lastReq > 0.4 then
			lastReq = os.clock()
			task.spawn(function()
				pcall(function() LocalPlayer:RequestStreamingAround(hrp.Position, 0.2) end)
			end)
			SetSummitStatus("Terbang mencari " .. label .. "...")
		end
		found = getter()
		if found then break end
	end

	pcall(function()
		hrp.Anchored = false
		hrp.AssemblyLinearVelocity = Vector3.zero
		for _, p in ipairs(saved) do p.CanCollide = true end
	end)
	return found
end

local function Find(token, getter, label, fromPos, heading, limit)
	local inst = getter()
	if inst then return inst end
	limit = limit or 40
	inst = Discover(token, getter, label, fromPos or Vector3.zero, heading, limit * 0.6)
	if inst or not Active(token) then return inst end
	return FlySearch(token, getter, label, heading, limit * 0.4)
end

local function TeleportTo(token, inst, text)
	while Active(token) and not GoTo(inst) do
		SetSummitStatus("Menunggu karakter siap...")
		task.wait(0.3)
	end
	if not Active(token) then return false end
	SetSummitStatus(text)
	task.wait(SUMMIT_DELAY)
	return true
end

-- Reset checkpoint lewat remote Knit (hasil Cobalt)
local ResetRF
local function ResetCheckpoint()
	if not (ResetRF and ResetRF.Parent) then
		ResetRF = nil
		pcall(function()
			ResetRF = ReplicatedStorage.Shared.Packages._Index["sleitnick_knit@1.7.0"].knit
				.Services.CheckpointService.RF.ResetCheckpoint
		end)
		if not ResetRF then
			for _, v in ipairs(ReplicatedStorage:GetDescendants()) do
				if v.Name == "ResetCheckpoint" and v:IsA("RemoteFunction") then ResetRF = v break end
			end
		end
	end
	if not ResetRF then return false end
	local ok = pcall(function() ResetRF:InvokeServer() end)
	return ok
end

-- kembali ke spawn setelah reset (fallback: respawn karakter)
local function ReturnToSpawn(token)
	local spawn
	pcall(function()
		local sp = Workspace.JaleMaps.Spawns
		for _, d in ipairs(sp:GetDescendants()) do
			if d:IsA("BasePart") then spawn = d break end
		end
	end)
	if spawn then
		GoTo(spawn)
	else
		pcall(function()
			local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
			if hum then hum.Health = 0 end
		end)
		task.wait(3)
	end
	task.wait(SUMMIT_DELAY)
end

local function SummitLoop(token)
	local round = 0
	while Active(token) do
		round += 1

		-- 1) CP1 sampai MAX_CP berurutan; tiap CP ditunggu sampai ter-render (maks 12 detik)
		local lastPos, heading
		do
			local hrp0 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			lastPos = hrp0 and hrp0.Position
			heading = hrp0 and hrp0.CFrame.LookVector
		end
		for n = 1, MAX_CP do
			if not Active(token) then return end
			local cp = Find(token, function() return FindCP(n) end, "CP" .. n, lastPos, heading, 40)
			if cp then
				local p = cp:GetPivot().Position
				if lastPos and (p - lastPos).Magnitude > 1 then heading = p - lastPos end
				lastPos = p
				if not TeleportTo(token, cp, "Putaran " .. round .. ": CP" .. n) then return end
			else
				SetSummitStatus("CP" .. n .. " tidak ditemukan, dilewati.")
				task.wait(0.5)
			end
		end
		if not Active(token) then return end

		-- 2) Summit
		local summit = Find(token, function() return Named("Summit") end, "Summit", lastPos, heading, 40)
		if summit then
			local p = summit:GetPivot().Position
			if lastPos and (p - lastPos).Magnitude > 1 then heading = p - lastPos end
			lastPos = p
			if not TeleportTo(token, summit, "Putaran " .. round .. ": Summit") then return end
		end

		-- 3) SummitPlus (opsional)
		if IncludePlus then
			local plus = Find(token, function() return Named("SummitPlus") end, "SummitPlus", lastPos, heading, 15)
			if plus and not TeleportTo(token, plus, "Putaran " .. round .. ": SummitPlus") then return end
		end

		-- 4) reset checkpoint lalu ulang
		if not Active(token) then return end
		SetSummitStatus("Putaran " .. round .. ": Reset checkpoint...")
		if not ResetCheckpoint() then
			SetSummitStatus("Remote ResetCheckpoint tidak ditemukan. Berhenti.")
			break
		end
		task.wait(SUMMIT_DELAY)
		ReturnToSpawn(token)
	end
	if SummitToken == token and TgSummit then TgSummit.Set(false) end
end

TgSummit = Toggle("Auto Summit", "CP berurutan, Summit, SummitPlus, Reset, diulang.", function(v)
	SummitToken += 1
	if v then
		if State.Running then
			State.Running = false
			if TgFish then TgFish.Set(false) end
			CancelCast()
		end
		local t = SummitToken
		task.spawn(SummitLoop, t)
	else
		SetSummitStatus("Berhenti.")
	end
end)

local TgPlus = Toggle("Sertakan SummitPlus", "Ikut ke SummitPlus setelah Summit.", function(v)
	IncludePlus = v
end)
TgPlus.Set(true)

Input("Jumlah CP", "Banyak checkpoint sebelum Summit (default 25).", MAX_CP, "25", function(t, box)
	if not IsVerified() then return end
	local num = math.clamp(math.floor(tonumber(t) or MAX_CP), 1, 100)
	box.Text = tostring(num)
	MAX_CP = num
end)

NumInput("Jeda per Titik (detik)", "Min 0.3, naikkan jika ada checkpoint tidak tercatat.", 0.3, 3, function(v) SUMMIT_DELAY = v end)

SetSummitStatus = StatusCard("Siap. Matikan Auto Fishing saat Summit jalan.")

-- ====== TAB 4: SETTINGS ======
CurrentPage = SettingsTab.page
Section("SETTINGS & PERFORMANCE")

Button("Anti-Lag", "Matikan bayangan & partikel untuk naikkan FPS.", "Aktifkan", function(btn)
	pcall(function()
		Lighting.GlobalShadows = false
		Lighting.FogEnd = 999999
		for _, v in ipairs(Workspace:GetDescendants()) do
			if v:IsA("ParticleEmitter") or v:IsA("Trail") or v:IsA("Beam") then
				-- jangan matikan tali buatan UBEY HUB
				if not (Bobber and v:IsDescendantOf(Bobber)) then v.Enabled = false end
			end
		end
	end)
	Flash(btn, "Aktif ✓", true)
end)

local bsToggle
bsToggle = Toggle("Black Screen (Battery Saver)", "Layar hitam hemat baterai. Sentuh layar untuk kembali.", function(v)
	if v then
		if not BlackScreenGui then
			BlackScreenGui = New("ScreenGui", {Name = "UbeyBlackScreen", DisplayOrder = 999999, IgnoreGuiInset = true, ResetOnSpawn = false}, GuiParent)
			local frame = New("Frame", {Size = UDim2.new(1, 0, 1, 0), BackgroundColor3 = Color3.fromRGB(2, 2, 5), Active = true}, BlackScreenGui)
			local lbl = Label(frame, "🌙 " .. HUB_TITLE .. " - BATTERY SAVER AKTIF\n(Sentuh layar untuk kembali)", 13, C.accent, Enum.Font.GothamBold,
				UDim2.new(0, 0, 0.45, 0), UDim2.new(1, 0, 0, 60), Enum.TextXAlignment.Center)
			lbl.TextWrapped = true
			frame.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					BlackScreenGui.Enabled = false
					bsToggle.Set(false)
				end
			end)
		else
			BlackScreenGui.Enabled = true
		end
	elseif BlackScreenGui then
		BlackScreenGui.Enabled = false
	end
end)

-- ====== TAB 5: CREDITS ======
CurrentPage = CreditsTab.page
Section("CREDITS")

Button("Created By UBEY", "Terima kasih sudah memakai " .. HUB_TITLE .. ".", "Discord", function(btn)
	pcall(function() if setclipboard then setclipboard(DISCORD_LINK) end end)
	Flash(btn, "Link disalin ✓", true)
end, Color3.fromRGB(88, 101, 242))

-- Header: jumlah ikan, waktu main, ping
task.spawn(function()
	while Alive() do
		pcall(function()
			local ping = math.floor(Stats.Network.ServerStatsItem["Data Ping"]:GetValue())
			local elapsed = os.time() - State.StartTime
			local h, m, s = math.floor(elapsed / 3600), math.floor((elapsed % 3600) / 60), elapsed % 60
			local t = h > 0 and string.format("%dh %02dm", h, m) or string.format("%02dm %02ds", m, s)
			StatLabel.Text = string.format("📊 Fish: %d  |  ⏱️ %s", State.Count, t)
			PingLabel.Text = "📡 " .. ping .. " ms"
		end)
		task.wait(1)
	end
end)

-- ====== KEY VALIDATION (via Edge Function) ======
local validating = false
local function ValidateKey(enteredKey, isAutoLogin)
	enteredKey = tostring(enteredKey or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if validating then return end
	if enteredKey == "" then
		if not isAutoLogin then
			StatusKey.TextColor3 = C.bad
			StatusKey.Text = "Masukkan Key terlebih dahulu!"
		end
		KeyFrame.Visible = true
		return
	end
	validating = true
	StatusKey.TextColor3 = C.warn
	StatusKey.Text = "Memeriksa validasi akun & key..."

	task.spawn(function()
		local data, err = CallServer({
			action = "verify", key = enteredKey, hwid = CurrentHWID,
			username = LocalPlayer.Name, userId = LocalPlayer.UserId, placeId = game.PlaceId
		})
		validating = false

		if not data then
			StatusKey.TextColor3 = C.bad
			StatusKey.Text = err or "Gagal verifikasi."
			KeyFrame.Visible = true
			return
		end
		if not data.ok or type(data.token) ~= "string" then
			StatusKey.TextColor3 = C.bad
			StatusKey.Text = tostring(data.reason or "Key tidak valid!")
			KeyFrame.Visible = true
			return
		end

		Session.token = data.token
		Session.key = enteredKey
		Session.expiresAt = os.time() + (tonumber(data.ttl) or 300) + 60

		pcall(function() if writefile then writefile(KEY_FILE, enteredKey) end end)
		StatusKey.Text = ""
		KeyFrame.Visible = false
		Main.Visible = true
		ApplyWalkSpeed()
	end)
end

SubmitKeyBtn.MouseButton1Click:Connect(function() ValidateKey(KeyBox.Text, false) end)
GetKeyBtn.MouseButton1Click:Connect(function()
	local ok = pcall(function() setclipboard(DISCORD_LINK) end)
	StatusKey.TextColor3 = ok and C.accent or C.bad
	StatusKey.Text = ok and "Link Discord disalin!" or ("Buka manual: " .. DISCORD_LINK)
end)

-- ====== FLOATING LOGO ======
local Float = New("ImageButton", {
	Size = UDim2.new(0, 60, 0, 60), Position = UDim2.new(0, 20, 0, 120),
	Image = LOGO_ASSET, BackgroundColor3 = C.bg, AutoButtonColor = false, ZIndex = 50
}, Gui)
Round(Float, 30)
New("UIStroke", {Color = C.accent, Thickness = 2}, Float)
local floatMoved = MakeDraggable(Float)

Float.MouseButton1Click:Connect(function()
	if floatMoved() then return end
	if not IsVerified() then
		KeyFrame.Visible = not KeyFrame.Visible
		Main.Visible = false
	else
		Main.Visible = not Main.Visible
		KeyFrame.Visible = false
	end
end)

-- ====== AUTO LOGIN ======
task.spawn(function()
	if readfile and isfile and isfile(KEY_FILE) then
		local savedKey = readfile(KEY_FILE)
		if savedKey and savedKey ~= "" then
			KeyBox.Text = savedKey
			ValidateKey(savedKey, true)
			return
		end
	end
	KeyFrame.Visible = true
end)
