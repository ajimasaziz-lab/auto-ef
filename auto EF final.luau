--[[
	ENCHAN FOREST - AUTO HUNT (versi lengkap + skill 5 + kabur sambil menyerang + heal respawn + jeda setelah skill 3
	                           + deteksi lingkaran bidik / anti terhalang objek)
	Fitur:
	  - Floating window (draggable): cooldown skill, lama tahan "E", skill 5, heal, jeda setelah skill 3, counter kill, Start/Stop
	  - Popup pilih monster target & monster yang dihindari (otomatis kebalikan target)
	  - Jalan pakai WASD (VirtualInputManager) + kamera mengikuti arah jalan
	  - Anti tersangkut & anti dinding (bump kecil/miring tidak dihindari, bump sedang dilompati)
	  - Auto respawn (tunggu timer selesai -> klik tombol "Respawn")
	  - SETELAH RESPAWN: tekan "Q" dulu, lalu SKILL HEAL: tekan "2" sekali lalu tahan "E" (default 3 detik)
	    lalu lepas, supaya HP cepat terisi. Setelah itu lanjut persiapan: 3, skill 5, lalu ke titik patroli.
	  - Setelah PELEPASAN SKILL 3 (tombol E dilepas di akhir serangan), karakter DIAM di tempat
	    (default 5 detik) baru lanjut hunting / ambil drop. Lamanya bisa diatur di menu (0 = nonaktif).
	    Tidak berlaku saat kabur dari nama merah, dan dibatalkan jika nama merah muncul.
	  - SKILL 5: tekan "5" sekali lalu tahan "E" (default 3 detik). Dipakai saat mulai (setelah "3")
	    dan diulang tiap interval (default 90 detik). Interval & lama tahan bisa diatur di menu.
	  - Patroli pola ping-pong 1..20..1
	  - Deteksi nama merah -> kabur mengikuti rute patroli, TETAP MENYERANG sambil kabur
	    (bisa dimatikan lewat CFG.FleeAttack = false)
	  - Scan monster radius 50 studs, ulang tiap 10 detik (hijau = target, kuning = hindari)
	  - Counter kill = jumlah skill 3 yang KENA (HP monster turun setelah E dilepas)
	  - Anti-AFK
	  - Minimize tetap menampilkan Start/Stop, jumlah kill, dan status
	  - Tunggu drop item di lokasi monster mati (durasi bisa diatur di menu)
	  - LINGKARAN BIDIK (crosshair di tengah layar): skill hanya ditembak jika lingkaran
	    berwarna OK (default MERAH = kena, PUTIH = terhalang). Jika terhalang objek, karakter
	    mencari posisi lain di sekitar monster sampai lingkaran berubah OK. Saat tombol E ditahan,
	    tombol baru dilepas setelah lingkaran OK (maks CFG.AimWait detik).
	    Mode bisa diganti lewat tombol di menu: Merah / Putih / cek garis pandang saja.
	    Jika lingkaran tidak ditemukan otomatis, dipakai raycast garis pandang sebagai cadangan.
	  - Isi floating window bisa di-scroll (tinggi window diperpendek).
	  - [PERBAIKAN] Tombol E TIDAK PERNAH dilepas selama lingkaran masih putih. Selama E ditahan,
	    karakter terus mencari posisi lain sampai lingkaran MERAH. Jika sampai batas waktu
	    (CFG.AimWait) tidak juga merah, skill DIBATALKAN (lihat CFG.FailAction), bukan ditembak.
	  - [BARU] Batas percobaan skill 3 per monster (CFG.MaxMiss, default 1). Setelah skill dilepas,
	    script cek apakah HP monster turun. Jika tidak kena / dibatalkan -> monster itu di-skip
	    selama CFG.MissBlacklist detik dan langsung ganti ke monster lain.
	  - Counter kill sekarang hanya bertambah jika skill benar-benar kena.
	  - [PERBAIKAN DROP] Lokasi drop dicatat langsung saat skill 3 KENA (tidak lagi bergantung pada
	    event Humanoid.Died yang sering tidak terpicu). Deteksi drop pakai 2 cara: part baru yang
	    muncul + perbandingan part di sekitar monster sebelum & sesudah mati. Drop diambil dengan
	    jalan ke drop + ProximityPrompt + sentuh (firetouchinterest jika ada).
	    Mode drop bisa diganti di menu: AUTO / KELILING (alternatif tanpa deteksi) / MATI.
	  - [BARU] HEAL SAAT PATROLI: jika HP di bawah CFG.PatrolHealHP (default 300), TIDAK ada monster
	    yang sedang ditargetkan, dan TIDAK sedang kabur dari nama merah -> karakter berhenti, tekan "2",
	    tahan "E" (CFG.HealHold detik), lalu tekan "3" lagi supaya skill serangan kembali terpasang.
	    Ada jeda antar heal (CFG.PatrolHealCD) supaya tidak spam. Heal dibatalkan jika nama merah muncul.

  - [RESET JEDA SKILL 3] Setelah E skill 3 dilepas, selama CFG.PostKillWait detik (default 5)
	    SEMUA ketentuan & larangan diabaikan (kabur nama merah, skill 5, heal patroli, anti tersangkut,
	    pilih target, mengejar, menyerang). Karakter benar-benar diam. Berlaku juga saat kabur.
	    Sambil diam, drop yang terdeteksi dalam CFG.PickupDist dicoba diambil tanpa berjalan.
	    Setelah jeda habis, semua ketentuan kembali normal lalu lanjut ambil drop / hunting.

	Dibutuhkan: executor yang mendukung VirtualInputManager.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local VU = game:GetService("VirtualUser")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer
local PlayerGui = LP:WaitForChild("PlayerGui")

if getgenv and getgenv().EF_AutoHunt then
	pcall(getgenv().EF_AutoHunt.Unload)
end

-------------------------------------------------------------------------------
-- KONFIGURASI
-------------------------------------------------------------------------------
local CFG = {
	SkillCooldown = 15,   -- detik (bisa diubah dari menu)
	HoldE = 1.5,          -- detik tahan "E" (bisa diubah dari menu)
	LootWait = 0.5,       -- detik minimum menunggu drop muncul setelah monster mati (bisa diubah dari menu)
	LootMax = 10,         -- batas maksimum detik menunggu semua drop terambil (bisa diubah dari menu)
	LootMode = "auto",    -- "auto" = deteksi drop + ambil | "sweep" = keliling di lokasi monster mati (tanpa deteksi) | "off"
	PickupDist = 8,       -- jarak mulai mencoba ambil drop (ProximityPrompt / sentuh)
	SweepRadius = 4,      -- radius keliling di lokasi monster mati
	DropRadius = 35,      -- drop dalam radius ini dari lokasi monster mati dianggap drop monster tsb
	BuffInterval = 90,    -- detik jeda pemakaian skill 5 (1 menit 30 detik) (bisa diubah dari menu)
	BuffHold = 4,         -- detik tahan "E" untuk skill 5 (bisa diubah dari menu)
	ReturnSlot = true,    -- setelah skill 5, tekan "3" lagi supaya skill serangan kembali terpasang
	HealOnRespawn = true, -- pakai skill heal (tekan "2" + tahan "E") setelah respawn
	HealHold = 3,         -- detik tahan "E" untuk skill heal (bisa diubah dari menu, 0 = nonaktif)
	PatrolHealHP = 300,   -- heal saat patroli jika HP di bawah angka ini (bisa diubah dari menu, 0 = nonaktif)
	PatrolHealCD = 15,    -- detik jeda minimum antar heal saat patroli (bisa diubah dari menu)
	PostKillWait = 5,     -- detik diam di tempat setelah pelepasan skill 3 (bisa diubah dari menu, 0 = nonaktif)
	FleeAttack = true,    -- tetap menyerang saat kabur dari nama merah
	XhMode = "red",       -- "red" = skill kena saat lingkaran MERAH | "white" = saat PUTIH | "off" = cek garis pandang saja
	AimWait = 6,          -- detik maksimum menahan E sambil mencari posisi sampai lingkaran OK (bisa diubah dari menu)
	FailAction = "slot3", -- jika lingkaran tidak juga OK: "slot3" = tekan 3 untuk batal | "rmb" = klik kanan untuk batal | "release" = tetap lepas E
	MaxMiss = 1,          -- batas skill 3 tidak kena per monster sebelum ganti monster lain (bisa diubah dari menu)
	MissBlacklist = 60,   -- detik monster yang tidak kena di-skip
	HitCheck = 2,         -- detik menunggu HP monster turun setelah E dilepas (untuk cek kena / tidak)
	CastRange = 30,       -- jarak maksimum skill (studs)
	CastMargin = 2,       -- mendekat sampai (CastRange - margin)
	ScanRadius = 50,      -- radius scan monster
	AvoidRadius = 50,     -- radius menghindari monster "hindari"
	TargetSafeDist = 25,  -- target diabaikan jika ada monster "hindari" sedekat ini dari target
	RedRadius = 70,       -- radius deteksi nama merah
	ScanInterval = 10,    -- scan ulang (detik)
	WPRadius = 6,         -- radius dianggap sampai di titik patroli
	WPTimeout = 45,       -- lewati titik patroli jika terlalu lama
	HuntTimeout = 40,     -- batas waktu mengejar 1 target sebelum menyerah
	MaxStray = 130,       -- jarak maksimum dari rute patroli saat berburu
	StuckTime = 1.2,      -- cek tersangkut tiap sekian detik
	StuckMinMove = 1.5,   -- gerak minimal (studs) dalam StuckTime
	CamDist = 10,         -- jarak kamera di belakang karakter
}

local ALL_TARGETS = { "Brittlecap", "Rootlash", "Glasscap", "Inklash", "Sagefrog", "Bellrope", "Spigot", "Lilac", "Anemone" }
local AVOID_OPTIONS = { "Rootlash", "Glasscap", "Inklash", "Sagefrog", "Bellrope", "Spigot", "Lilac", "Anemone" }
local AVOID_SET = {}
for _, n in ipairs(AVOID_OPTIONS) do AVOID_SET[n] = true end

local selected = { Brittlecap = true, Rootlash = true, Glasscap = true, Inklash = true } -- target terpilih (default Brittlecap, Rootlash, Glasscap, Inklash)

local PATROL = {
	Vector3.new(662.73, -278.75, -244.01),
	Vector3.new(611.95, -286.31, -252.21),
	Vector3.new(562.30, -295.81, -252.80),
	Vector3.new(508.21, -306.97, -273.51),
	Vector3.new(424.63, -320.60, -299.01),
	Vector3.new(349.04, -320.96, -338.23),
	Vector3.new(302.41, -320.43, -355.18),
	Vector3.new(271.66, -320.87, -351.07),
	Vector3.new(226.25, -320.00, -322.66),
	Vector3.new(202.20, -320.87, -295.96),
	Vector3.new(174.83, -305.39, -226.40),
	Vector3.new(150.74, -293.12, -180.47),
	Vector3.new(113.27, -289.42, -119.02),
	Vector3.new(94.68, -292.20, -84.31),
	Vector3.new(99.46, -289.65, -19.89),
	Vector3.new(97.74, -293.06, 36.68),
	Vector3.new(94.69, -289.43, -16.30),
	Vector3.new(93.70, -291.92, -85.97),
	Vector3.new(117.48, -289.68, -127.04),
	Vector3.new(147.99, -293.12, -178.47),
	Vector3.new(171.53, -304.17, -218.65),
	Vector3.new(176.43, -319.29, -262.46),
	Vector3.new(138.46, -321.10, -271.40),
	Vector3.new(66.44, -320.23, -270.70),
	Vector3.new(-6.84, -320.84, -313.80),
	Vector3.new(-50.46, -321.09, -373.37),
	Vector3.new(-98.35, -321.07, -442.95),
	Vector3.new(-133.36, -320.99, -471.85),
	Vector3.new(-167.90, -321.05, -536.78),
	Vector3.new(-232.99, -319.68, -547.24),
}

local COL_GREEN = Color3.fromRGB(60, 255, 100)
local COL_YELLOW = Color3.fromRGB(255, 220, 40)
local KC = Enum.KeyCode

-------------------------------------------------------------------------------
-- STATE
-------------------------------------------------------------------------------
local alive, active = true, false
local conns = {}
local function on(sig, fn) local c = sig:Connect(fn); conns[#conns + 1] = c; return c end

local state = "patrol"       -- patrol | hunt | flee | loot | dead
local needStartup = true
local needFullHP = false -- true setelah respawn: heal + tunggu HP penuh dulu sebelum beraksi
local forceScan = true
local lastScan, lastFilter = -1e9, 0
local lastCast = -1e9
local lastBuff = -1e9
local lastPatrolHeal = -1e9 -- kapan terakhir heal saat patroli
local postKillUntil = -1e9 -- sampai kapan karakter diam setelah pelepasan skill 3
local kills = 0
local counted, watching = {}, {}
local pendingLoot = nil -- {pos, t0, arrived, waitStart}

local char, hum, hrp
local gui_root
local lastDeathCheck = 0
local desiredPoint, aimFn, steerDir, overrideDir = nil, nil, nil, nil
local casting, abortCast = false, false
local recovering = false
local target, huntStart = nil, 0
local blacklist = {}
local misses = {} -- [model] = jumlah skill 3 tidak kena / batal
local castNeedRepos = false -- true saat E ditahan tapi lingkaran masih putih -> cari posisi lain
local idx, patrolDir, wpStart = 1, 1, 0
local stuckCount, stuckT, stuckPos, lastStuck = 0, 0, Vector3.zero, 0
local lastThreat, fleeCheckT = 0, 0
local respawnedAt = -1e9
local nearAvoid = {}
local curLook = Vector3.new(0, 0, -1)
local curFeetY = 0
local lastSide, avoidOff, avoidUntil, lastJump = 1, 0, 0, 0
local repos = nil -- state pencarian posisi bebas halangan: {e, t0, tries, bad, spot, pickT}

local statusLbl, killsLbl, hlFolder, xhLbl
local lastStatus = ""
local function setStatus(s)
	if s ~= lastStatus and statusLbl then
		lastStatus = s
		statusLbl.Text = "Status: " .. s
	end
end
local function refreshKills()
	if killsLbl then killsLbl.Text = "☠ Monster terbunuh: " .. kills end
end

-------------------------------------------------------------------------------
-- INPUT KEYBOARD / MOUSE
-------------------------------------------------------------------------------
local held = {}
local function setKey(k, down)
	if (held[k] == true) == down then return end
	held[k] = down or nil
	pcall(function() VIM:SendKeyEvent(down, k, false, game) end)
end
local function releaseAll()
	local ks = {}
	for k in pairs(held) do ks[#ks + 1] = k end
	for _, k in ipairs(ks) do setKey(k, false) end
end
local function tap(k, t)
	setKey(k, true)
	task.wait(t or 0.08)
	setKey(k, false)
end
local function centerMouse()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	pcall(function() VIM:SendMouseMoveEvent(vp.X / 2, vp.Y / 2, game) end)
end

local function bindChar(c)
	if not c then return false end
	local h = c:WaitForChild("Humanoid", 5)
	local r = c:WaitForChild("HumanoidRootPart", 5)
	if h and r then
		char, hum, hrp = c, h, r
		return true
	end
	return false
end

-------------------------------------------------------------------------------
-- UTILITAS GUI (deteksi "You Died" & tombol "Respawn")
-------------------------------------------------------------------------------
local function isOurs(d)
	return gui_root ~= nil and d:IsDescendantOf(gui_root)
end

local function guiVisible(d)
	local p = d
	while p and p ~= PlayerGui do
		if p:IsA("GuiObject") and not p.Visible then return false end
		if p:IsA("ScreenGui") and not p.Enabled then return false end
		p = p.Parent
	end
	return p == PlayerGui
end

local function findYouDied()
	for _, d in ipairs(PlayerGui:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text ~= "" and not isOurs(d) then
			if d.Text:lower():find("you died", 1, true) and guiVisible(d) then return true end
		end
	end
	return false
end

-- return tombol, siapKlik
local function scanRespawn()
	local btn, timerSeen
	for _, d in ipairs(PlayerGui:GetDescendants()) do
		if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Text ~= "" and not isOurs(d) then
			local t = d.Text:lower()
			if t:find("respawn", 1, true) and guiVisible(d) then
				if t:find("%d") or t:find("wait", 1, true) or t:find(" in ", 1, true) then
					timerSeen = true -- masih ada hitung mundur
				elseif not btn or (d:IsA("TextButton") and not btn:IsA("TextButton")) then
					btn = d
				end
			end
		end
	end
	local ready = btn ~= nil and not timerSeen
	if ready and btn:IsA("GuiButton") and (not btn.Active or btn.TextTransparency >= 0.5) then ready = false end
	return btn, ready
end

local function clickGui(obj)
	local pos = obj.AbsolutePosition + obj.AbsoluteSize / 2
	local sg = obj:FindFirstAncestorOfClass("ScreenGui")
	local inset = GuiService:GetGuiInset()
	local x, y = pos.X, pos.Y + ((sg and sg.IgnoreGuiInset) and 0 or inset.Y)
	pcall(function()
		VIM:SendMouseMoveEvent(x, y, game)
		task.wait(0.05)
		VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
		task.wait(0.06)
		VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
	end)
end

local function fallbackClick(obj)
	pcall(function()
		local b = obj
		if not b:IsA("GuiButton") then b = obj:FindFirstAncestorWhichIsA("GuiButton") end
		if b and getconnections then
			for _, c in ipairs(getconnections(b.MouseButton1Click)) do c:Fire() end
			for _, c in ipairs(getconnections(b.Activated)) do c:Fire() end
		end
	end)
end

-------------------------------------------------------------------------------
-- DATA MONSTER
-------------------------------------------------------------------------------
local monsters = {} -- [model] = entry
local highlights = {}

local function matchName(s)
	if not s or s == "" then return nil end
	s = s:lower()
	for _, n in ipairs(ALL_TARGETS) do
		if s:find(n:lower(), 1, true) then return n end
	end
	return nil
end

local function register(h)
	if not h or not h.Parent then return end
	local m = h.Parent
	if not m:IsA("Model") or monsters[m] then return end
	if Players:GetPlayerFromCharacter(m) or m == char then return end
	monsters[m] = { model = m, hum = h }
end

local function getRoot(e)
	local r = e.root
	if r and r.Parent then return r end
	local m = e.model
	r = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
	e.root = r
	return r
end

local function refreshLabels(e)
	local t = {}
	for _, d in ipairs(e.model:GetDescendants()) do
		if d:IsA("TextLabel") then t[#t + 1] = d end
	end
	e.labels, e.labelsT = t, os.clock()
end

local function resolveName(e)
	e.name = matchName(e.model.Name) or matchName(e.hum.DisplayName)
	if not e.name then
		for _, l in ipairs(e.labels or {}) do
			local n = matchName(l.Text)
			if n then e.name = n break end
		end
	end
	if not e.name and e.extra then
		for _, l in ipairs(e.extra) do
			local n = matchName(l.Text)
			if n then e.name = n break end
		end
	end
	e.resolved = true
end

local function colorIsRed(c)
	return c.R > 0.65 and c.G < 0.4 and c.B < 0.4 and (c.R - math.max(c.G, c.B)) > 0.35
end

local function textHasRedMarkup(t)
	for r, g, b in t:gmatch("#(%x%x)(%x%x)(%x%x)") do
		if colorIsRed(Color3.fromRGB(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16))) then return true end
	end
	for r, g, b in t:gmatch("rgb%((%d+),%s*(%d+),%s*(%d+)%)") do
		if colorIsRed(Color3.fromRGB(tonumber(r), tonumber(g), tonumber(b))) then return true end
	end
	return false
end

local function labelRed(l)
	if not l.Parent or not l.Visible or l.Text == "" then return false end
	local t = l.Text
	if not t:find("%a") or t:find("%d+%s*/%s*%d+") then return false end -- abaikan teks HP "100/100"
	local bb = l:FindFirstAncestorOfClass("BillboardGui")
	if bb and not bb.Enabled then return false end
	if l.TextTransparency > 0.8 then return false end
	if colorIsRed(l.TextColor3) then return true end
	if l.RichText and textHasRedMarkup(t) then return true end
	return false
end

local function isRed(e)
	local now = os.clock()
	if now - (e.redT or 0) < 0.3 then return e.red end
	e.redT = now
	if not e.labels or now - (e.labelsT or 0) > 3 then refreshLabels(e) end
	local red = false
	for _, l in ipairs(e.labels) do
		if labelRed(l) then red = true break end
	end
	if not red and e.extra then
		for _, l in ipairs(e.extra) do
			if labelRed(l) then red = true break end
		end
	end
	e.red = red
	return red
end

local function roleOf(e)
	local n = e.name
	if not n then return "other" end
	if selected[n] then return "target" end
	if AVOID_SET[n] then return "avoid" end
	return "other"
end

local function getNearby(radius)
	local out = {}
	if not hrp then return out end
	local p = hrp.Position
	for m, e in pairs(monsters) do
		if m.Parent and e.hum.Parent and e.hum.Health > 0 then
			local r = getRoot(e)
			if r then
				local d = (r.Position - p).Magnitude
				if d <= radius then
					if not e.resolved then
						refreshLabels(e)
						resolveName(e)
					end
					e.dist, e.pos = d, r.Position
					out[#out + 1] = e
				end
			end
		end
	end
	return out
end

local function redNearby()
	for _, e in ipairs(getNearby(CFG.RedRadius)) do
		if isRed(e) then return true end
	end
	return false
end

local function updateHighlights()
	local want = {}
	if hrp and hlFolder then
		local n = 0
		for _, e in ipairs(getNearby(CFG.ScanRadius)) do
			local role = roleOf(e)
			if (role == "target" or role == "avoid") and n < 28 then
				want[e.model] = (role == "target") and COL_GREEN or COL_YELLOW
				n += 1
			end
		end
	end
	for m, h in pairs(highlights) do
		if not want[m] then h:Destroy() highlights[m] = nil end
	end
	for m, col in pairs(want) do
		local h = highlights[m]
		if not h or not h.Parent then
			h = Instance.new("Highlight")
			h.Adornee = m
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			h.FillTransparency = 0.55
			h.OutlineTransparency = 0
			h.Parent = hlFolder
			highlights[m] = h
		end
		h.FillColor, h.OutlineColor = col, col
	end
end

local function fullScan()
	lastScan, forceScan = os.clock(), false
	for _, d in ipairs(Workspace:GetDescendants()) do
		if d:IsA("Humanoid") then register(d) end
	end
	for m in pairs(monsters) do
		if not m:IsDescendantOf(Workspace) then monsters[m] = nil end
	end
	-- label nama yang menempel lewat BillboardGui di PlayerGui (Adornee)
	local extra = {}
	for _, d in ipairs(PlayerGui:GetDescendants()) do
		if d:IsA("BillboardGui") and d.Adornee then
			local m = d.Adornee
			while m and not monsters[m] do m = m.Parent end
			if m then
				local list = extra[m] or {}
				for _, l in ipairs(d:GetDescendants()) do
					if l:IsA("TextLabel") then list[#list + 1] = l end
				end
				extra[m] = list
			end
		end
	end
	for m, e in pairs(monsters) do
		e.extra = extra[m]
		e.resolved = false
	end
	updateHighlights()
end

-------------------------------------------------------------------------------
-- RAYCAST / ANTI DINDING
-------------------------------------------------------------------------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
rayParams.IgnoreWater = true

local function updateRayFilter()
	local list = {}
	if char then list[#list + 1] = char end
	for m in pairs(monsters) do list[#list + 1] = m end
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl.Character then list[#list + 1] = pl.Character end
	end
	rayParams.FilterDescendantsInstances = list
end

local function ray(origin, dir, len)
	return Workspace:Raycast(origin, dir * len, rayParams)
end

local function updateFeetY()
	local hit = ray(hrp.Position, Vector3.new(0, -1, 0), 10)
	if hit then
		curFeetY = hit.Position.Y
	else
		local off = (hum.RigType == Enum.HumanoidRigType.R15) and (hum.HipHeight + hrp.Size.Y / 2) or 3
		curFeetY = hrp.Position.Y - off
	end
end

local function steep(h) return h and h.Normal.Y < 0.5 end

-- "free" | "jump" | "blocked"
local function probe(dir)
	local fy = curFeetY
	local px, pz = hrp.Position.X, hrp.Position.Z
	local h1 = ray(Vector3.new(px, fy + 0.8, pz), dir, 4.5)
	local h2 = ray(Vector3.new(px, fy + 3, pz), dir, 4.5)
	local h3 = ray(Vector3.new(px, fy + 6.5, pz), dir, 4.5)
	if not (steep(h1) or steep(h2) or steep(h3)) then return "free" end -- tidak ada tembok (lereng landai diabaikan)
	if steep(h3) then return "blocked" end
	local d = (steep(h1) and h1.Distance) or h2.Distance
	local topO = Vector3.new(px + dir.X * (d + 0.7), fy + 9, pz + dir.Z * (d + 0.7))
	local top = ray(topO, Vector3.new(0, -1, 0), 12)
	if not top then return "blocked" end
	local step = top.Position.Y - fy
	if step <= 2.0 then return "free" end   -- gundukan kecil: lewati saja
	if step <= 6.0 then return "jump" end   -- masih bisa dilompati
	return "blocked"
end

local function rot(v, a) return CFrame.Angles(0, a, 0):VectorToWorldSpace(v) end

local function pickFree(dir)
	local now = os.clock()
	local keep = avoidOff ~= 0 and now < avoidUntil
	local first = probe(dir)
	if first ~= "blocked" and not keep then
		avoidOff = 0
		return dir, first
	end
	local order = {}
	if keep then order[#order + 1] = avoidOff end
	for _, off in ipairs({ 30, 60, 90, 130, 170 }) do
		order[#order + 1] = off * lastSide
		order[#order + 1] = -off * lastSide
	end
	for _, off in ipairs(order) do
		local d = rot(dir, math.rad(off))
		local st = probe(d)
		if st ~= "blocked" then
			avoidOff, avoidUntil = off, now + 0.7
			lastSide = off > 0 and 1 or -1
			return d, st
		end
	end
	return dir, "blocked"
end

local function doJump()
	if os.clock() - lastJump > 0.8 and hum then
		lastJump = os.clock()
		hum.Jump = true
	end
end

local function computeSteer()
	if not desiredPoint or not hrp then steerDir = nil return end
	updateFeetY()
	local p = hrp.Position
	local want = Vector3.new(desiredPoint.X - p.X, 0, desiredPoint.Z - p.Z)
	if want.Magnitude < 0.1 then steerDir = nil return end
	want = want.Unit
	local rep = Vector3.zero
	for _, e in ipairs(nearAvoid) do
		local away = Vector3.new(p.X - e.pos.X, 0, p.Z - e.pos.Z)
		local dd = away.Magnitude
		if dd < CFG.AvoidRadius and dd > 0.1 then
			rep += away.Unit * (((CFG.AvoidRadius - dd) / CFG.AvoidRadius) ^ 2 * 2)
		end
	end
	local dir = want + rep
	if dir.Magnitude < 0.2 then dir = want end
	dir = dir.Unit
	local d, st = pickFree(dir)
	steerDir = d
	if st == "jump" then doJump() end
end

-------------------------------------------------------------------------------
-- PATROLI
-------------------------------------------------------------------------------
local function nearestWP(p)
	local best, bd = 1, math.huge
	for i, w in ipairs(PATROL) do
		local d = (w - p).Magnitude
		if d < bd then best, bd = i, d end
	end
	return best, bd
end

local function advanceWP()
	idx += patrolDir
	if idx > #PATROL then patrolDir = -1; idx = #PATROL - 1
	elseif idx < 1 then patrolDir = 1; idx = 2 end
	wpStart = os.clock()
end

local function snapToWP()
	local n = nearestWP(hrp.Position)
	idx = n
	if n == #PATROL then patrolDir = -1 elseif n == 1 then patrolDir = 1 end
	wpStart = os.clock()
end

local function followPatrol()
	local p = hrp.Position
	local wp = PATROL[idx]
	local dxz = Vector3.new(wp.X - p.X, 0, wp.Z - p.Z).Magnitude
	if dxz <= CFG.WPRadius or os.clock() - wpStart > CFG.WPTimeout then
		advanceWP()
		wp = PATROL[idx]
	end
	desiredPoint = wp
	if not casting then aimFn = nil end -- saat menyerang sambil jalan, bidikan tetap dipertahankan
end

local function chooseFleeDir(tpos)
	local n = nearestWP(hrp.Position)
	local N = #PATROL
	local fwd, bwd = math.min(n + 1, N), math.max(n - 1, 1)
	local goFwd
	if n == N then goFwd = false
	elseif n == 1 then goFwd = true
	else goFwd = (PATROL[fwd] - tpos).Magnitude >= (PATROL[bwd] - tpos).Magnitude end
	if goFwd then patrolDir, idx = 1, fwd else patrolDir, idx = -1, bwd end
	wpStart = os.clock()
end

local function reEvalFlee(tpos)
	local p = hrp.Position
	if (PATROL[idx] - tpos).Magnitude < (p - tpos).Magnitude - 5 then
		local newIdx = math.clamp(idx - patrolDir, 1, #PATROL)
		patrolDir = -patrolDir
		idx = newIdx
		wpStart = os.clock()
	end
end

-------------------------------------------------------------------------------
-- LINGKARAN BIDIK (crosshair tengah layar) + CEK GARIS PANDANG
-------------------------------------------------------------------------------
local XH = { objs = {}, scanT = -1e9 }

local function isWhite(c) return math.min(c.R, c.G, c.B) > 0.78 end

local function objColors(o)
	local cols = {}
	if (o:IsA("ImageLabel") or o:IsA("ImageButton")) and o.Image ~= "" and o.ImageTransparency < 0.9 then
		cols[#cols + 1] = o.ImageColor3
	end
	if o.BackgroundTransparency < 0.9 then cols[#cols + 1] = o.BackgroundColor3 end
	for _, ch in ipairs(o:GetChildren()) do
		if ch:IsA("UIStroke") and ch.Enabled and ch.Transparency < 0.9 then cols[#cols + 1] = ch.Color end
	end
	if o:IsA("TextLabel") and o.Text ~= "" and o.TextTransparency < 0.9 then cols[#cols + 1] = o.TextColor3 end
	return cols
end

-- cari elemen GUI kecil & kira-kira bulat tepat di tengah layar
local function scanCrosshair()
	XH.scanT = os.clock()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local cx, cy = vp.X / 2, vp.Y / 2
	local inset = GuiService:GetGuiInset()
	local list = {}
	for _, d in ipairs(PlayerGui:GetDescendants()) do
		if d:IsA("GuiObject") and not d:IsA("ScrollingFrame") and not isOurs(d) then
			local s = d.AbsoluteSize
			if s.X >= 4 and s.X <= 160 and s.Y >= 4 and s.Y <= 160 and s.X / s.Y > 0.6 and s.X / s.Y < 1.67 then
				local sg = d:FindFirstAncestorOfClass("ScreenGui")
				local c = d.AbsolutePosition + s / 2
				local y = c.Y + ((sg and sg.IgnoreGuiInset) and 0 or inset.Y)
				if math.abs(c.X - cx) <= 24 and math.abs(y - cy) <= 24
					and #objColors(d) > 0 and guiVisible(d) then
					list[#list + 1] = d
				end
			end
		end
	end
	XH.objs = list
end

-- "red" | "white" | "other" | nil (tidak ditemukan)
local function xhEval()
	local anyRed, anyWhite, found = false, false, false
	for _, o in ipairs(XH.objs) do
		if o.Parent and guiVisible(o) then
			for _, c in ipairs(objColors(o)) do
				found = true
				if colorIsRed(c) then anyRed = true elseif isWhite(c) then anyWhite = true end
			end
		end
	end
	if not found then return nil end
	return anyRed and "red" or (anyWhite and "white" or "other")
end

local function xhState()
	local now = os.clock()
	-- saat E ditahan lingkaran bisa baru muncul / dibuat ulang -> scan lebih sering
	local every = casting and 0.3 or 2
	if now - XH.scanT > 10 then scanCrosshair() end
	local st = xhEval()
	if st == nil and now - XH.scanT > every then
		scanCrosshair()
		st = xhEval()
	end
	return st
end

local function camAimedAt(e)
	local r, cam = getRoot(e), Workspace.CurrentCamera
	if not r or not cam then return false end
	local v = r.Position - cam.CFrame.Position
	return v.Magnitude < 0.1 or cam.CFrame.LookVector:Dot(v.Unit) > 0.995
end

-- cadangan jika lingkaran tidak ditemukan: raycast dari kamera & dari badan ke target
local function losClear(e)
	local r, cam = getRoot(e), Workspace.CurrentCamera
	if not r or not cam or not hrp then return true end
	local from = cam.CFrame.Position
	if Workspace:Raycast(from, r.Position - from, rayParams) then return false end
	local eye = hrp.Position + Vector3.new(0, 2, 0)
	return Workspace:Raycast(eye, r.Position - eye, rayParams) == nil
end

-- "ok" = siap tembak | "blocked" = terhalang | "aim" = kamera belum mengarah / belum stabil
-- strict = true (dipakai saat E ditahan): jika lingkaran ditemukan, HANYA warna OK yang diterima
-- (putih / warna lain = terhalang). Raycast garis pandang hanya dipakai jika lingkaran tidak ditemukan.
local okSince = nil
local function aimState(e, strict)
	if not camAimedAt(e) then okSince = nil return "aim" end
	local st = xhState()
	local good
	if CFG.XhMode ~= "off" and (st == "red" or st == "white" or (strict and st == "other")) then
		good = (st == CFG.XhMode)
	else
		good = losClear(e)
	end
	if not good then okSince = nil return "blocked" end
	okSince = okSince or os.clock()
	return (os.clock() - okSince >= (strict and 0.15 or 0.1)) and "ok" or "aim"
end

local lastXhUi = 0
local function updateXhLabel()
	local now = os.clock()
	if not xhLbl or now - lastXhUi < 0.3 then return end
	lastXhUi = now
	local st = xhState()
	xhLbl.Text = "Lingkaran bidik: " .. (st == nil and "tidak ditemukan (pakai LOS)"
		or st == "red" and "MERAH" or st == "white" and "PUTIH" or "warna lain")
end

-------------------------------------------------------------------------------
-- AKSI: SERANG, SKILL 5, HEAL, TERSANGKUT, STARTUP, MATI
-------------------------------------------------------------------------------
-- Deteksi drop (2 cara sekaligus):
--   1) part baru yang muncul (DescendantAdded) di dekat lokasi monster mati
--   2) "foto sebelum-sesudah": part di sekitar monster dicatat saat skill dilepas, lalu
--      part yang BARU ada setelah monster mati dianggap drop (GetPartBoundsInRadius)
-- Drop dianggap "terambil" jika part-nya hilang / jadi transparan / masuk ke karakter.
-- Pengambilan: jalan ke drop + ProximityPrompt (fireproximityprompt / tahan tombolnya) + firetouchinterest.
local recentAdds = {}
local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude

local function partsNear(pos, rad)
	overlapParams.FilterDescendantsInstances = rayParams.FilterDescendantsInstances
	local ok, list = pcall(function() return Workspace:GetPartBoundsInRadius(pos, rad, overlapParams) end)
	return (ok and list) or {}
end

local function snapshotNear(pos)
	local s = {}
	for _, part in ipairs(partsNear(pos, CFG.DropRadius)) do s[part] = true end
	return s
end

local function findPrompt(part)
	local pr = part:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not pr then
		local m = part:FindFirstAncestorOfClass("Model")
		if m and m ~= Workspace then pr = m:FindFirstChildWhichIsA("ProximityPrompt", true) end
	end
	return pr
end

local function isDropCandidate(d)
	if not d.Parent or not d:IsDescendantOf(Workspace) then return false end
	local m = d:FindFirstAncestorOfClass("Model")
	while m do
		if m:FindFirstChildOfClass("Humanoid") then return false end -- bagian karakter/monster, bukan drop
		m = m:FindFirstAncestorOfClass("Model")
	end
	return true
end

-- masih ada & belum terambil?
local function dropAlive(part)
	if not isDropCandidate(part) then return false end
	if part.Transparency >= 0.99 and not findPrompt(part) then
		-- part transparan: cek apakah masih ada isi yang terlihat (mesh/decal di dalamnya)
		for _, c in ipairs(part:GetChildren()) do
			if c:IsA("BasePart") and c.Transparency < 0.99 then return true end
		end
		return false
	end
	return true
end

local function noteAdded(d)
	if not d:IsA("BasePart") or d.Size.Magnitude > 15 then return end
	recentAdds[#recentAdds + 1] = { part = d, t = os.clock() }
	if #recentAdds > 300 then table.remove(recentAdds, 1) end
end

local function trackDrop(d)
	local L = pendingLoot
	if not L or not d:IsA("BasePart") or L.drops[d] or (L.base and L.base[d]) then return end
	if d.Size.Magnitude > 15 or d:IsA("Terrain") then return end
	if (d.Position - L.pos).Magnitude > CFG.DropRadius or not isDropCandidate(d) then return end
	if d.Transparency >= 0.95 and not findPrompt(d) then return end -- efek tak terlihat, bukan drop
	L.drops[d] = true
end

local function newLoot(pos, baseline)
	if CFG.LootMode == "off" then return end
	local P = pendingLoot
	if P and (P.pos - pos).Magnitude < 12 and os.clock() - P.t0 < 10 then return end -- sudah tercatat
	local L = { pos = pos, t0 = os.clock(), drops = {}, base = baseline or snapshotNear(pos), scanT = 0 }
	pendingLoot = L
	-- masukkan drop yang muncul sesaat sebelum loot tercatat
	for _, a in ipairs(recentAdds) do
		if L.t0 - a.t <= 3 then trackDrop(a.part) end
	end
end

local lastPick = setmetatable({}, { __mode = "k" })
local function tryPickup(part)
	local now = os.clock()
	if now - (lastPick[part] or 0) < 0.8 then return end
	lastPick[part] = now
	local pr = findPrompt(part)
	if pr and pr.Enabled then
		if fireproximityprompt then
			pcall(fireproximityprompt, pr)
		else
			task.spawn(function()
				local k = pr.KeyboardKeyCode
				setKey(k, true)
				task.wait((pr.HoldDuration or 0) + 0.15)
				setKey(k, false)
			end)
		end
	end
	if firetouchinterest and hrp then
		pcall(function()
			firetouchinterest(hrp, part, 0)
			task.wait()
			firetouchinterest(hrp, part, 1)
		end)
	end
end

local function watchKill(e)
	if watching[e.model] then return end
	watching[e.model] = true
	e.hum.Died:Connect(function()
		if not counted[e.model] then
			counted[e.model] = true
			-- cadangan: jika monster mati dan event Died terbaca, catat lokasi drop
			local r = getRoot(e)
			local pos = (r and r.Parent and r.Position) or e.pos
			if active and state ~= "flee" and pos and hrp and (pos - hrp.Position).Magnitude <= CFG.ScanRadius then
				newLoot(pos)
			end
		end
	end)
end


-- mulai jeda diam setelah pelepasan skill 3: langsung berhenti total (dipanggil TEPAT saat E dilepas)
local function startPostWait()
	if CFG.PostKillWait <= 0 then return end
	postKillUntil = os.clock() + CFG.PostKillWait
	desiredPoint, steerDir, overrideDir = nil, nil, nil
	setKey(KC.W, false)
	setKey(KC.S, false)
	setKey(KC.A, false)
	setKey(KC.D, false)
end

-- membatalkan skill yang sedang ditahan (lingkaran tidak juga OK)
local function cancelHold(allowRed)
	if CFG.FailAction == "slot3" then
		tap(KC.Three, 0.08)
		task.wait(0.15)
	elseif CFG.FailAction == "rmb" then
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
		pcall(function()
			VIM:SendMouseButtonEvent(vp.X / 2, vp.Y / 2, 1, true, game, 0)
			task.wait(0.08)
			VIM:SendMouseButtonEvent(vp.X / 2, vp.Y / 2, 1, false, game, 0)
		end)
		task.wait(0.15)
	end
	setKey(KC.E, false)
	if CFG.FailAction == "release" then
		lastCast = os.clock() -- skill tetap keluar -> cooldown jalan
		startPostWait()
	end
end

-- Dijalankan lewat task.spawn supaya karakter tetap bisa berjalan/kabur saat menyerang.
-- allowRed = true -> tetap menyerang meski target bernama merah (dipakai saat kabur).
-- Tombol E HANYA dilepas jika lingkaran bidik OK. Selama masih putih, karakter mencari posisi lain
-- (lihat huntStep / castNeedRepos). Jika tidak juga OK -> skill dibatalkan.
-- Setelah dilepas, dicek apakah HP monster turun. Tidak kena / batal = 1 kali gagal di monster itu.
local function castSkill(e, allowRed)
	if casting then return end
	casting, abortCast, castNeedRepos = true, false, false
	local lootPos, lootBase = nil, nil
	local function bad() return (not allowRed) and isRed(e) end
	local function tAlive() return e.model.Parent ~= nil and e.hum.Parent ~= nil and e.hum.Health > 0 end
	local function canGo() return active and not abortCast and not bad() and tAlive() and hrp and hum and hum.Health > 0 end
	setStatus("Menyerang " .. (e.name or e.model.Name))
	local function ap()
		local r = getRoot(e)
		return r and r.Position
	end
	aimFn = ap
	watchKill(e)
	local t0 = os.clock()
	while active and not abortCast and not bad() and os.clock() - t0 < 1.5 do
		local p = ap()
		local cam = Workspace.CurrentCamera
		if not p or not cam then break end
		local v = p - cam.CFrame.Position
		if v.Magnitude > 0.1 and cam.CFrame.LookVector:Dot(v.Unit) > 0.998 then break end
		task.wait(0.03)
	end

	-- pastikan lingkaran bidik OK (tidak terhalang objek) sebelum menekan E
	local clear = false
	if canGo() then
		local tc = os.clock()
		while canGo() and os.clock() - tc < 0.6 do
			if aimState(e) == "ok" then clear = true break end
			task.wait(0.05)
		end
	end

	local result = nil -- "hit" | "miss" | "cancel"
	if clear and canGo() then
		local p = ap()
		if p then hrp.CFrame = CFrame.lookAt(hrp.Position, Vector3.new(p.X, hrp.Position.Y, p.Z)) end
		centerMouse()
		task.wait(0.1)
		local hp0 = e.hum.Health
		setKey(KC.E, true)
		XH.scanT = -1e9 -- lingkaran bisa baru muncul / berubah saat E ditahan -> scan ulang
		local t1 = os.clock()
		while canGo() and os.clock() - t1 < CFG.HoldE do task.wait(0.03) end

		-- tahan E terus sampai lingkaran benar-benar OK. Jika masih putih -> cari posisi lain sambil menahan E.
		local ok = false
		local t2 = os.clock()
		while canGo() and os.clock() - t2 < CFG.AimWait do
			local st = aimState(e, true)
			if st == "ok" then ok = true break end
			castNeedRepos = (st == "blocked")
			setStatus(string.format("%s (tahan E, %.0fs)",
				st == "blocked" and "Lingkaran belum merah, cari posisi lain" or "Membidik",
				math.max(0, CFG.AimWait - (os.clock() - t2))))
			task.wait(0.03)
		end
		castNeedRepos = false

		-- cek terakhir tepat sebelum melepas E
		if ok and canGo() and aimState(e, true) ~= "blocked" then
			-- catat part di sekitar monster SEBELUM mati (untuk deteksi drop "sebelum-sesudah")
			local p0 = ap()
			if p0 then lootPos, lootBase = p0, snapshotNear(p0) end
			setKey(KC.E, false)
			lastCast = os.clock()
			-- BERHENTI TOTAL tepat saat E dilepas (kena atau tidak), juga saat kabur dari nama merah
			startPostWait()
			setStatus("Skill 3 dilepas, cek kena...")
			result = "miss"
			local th = os.clock()
			while os.clock() - th < CFG.HitCheck do
				local pp = ap()
				if pp and tAlive() then lootPos = pp end -- lokasi terakhir monster
				if not tAlive() or e.hum.Health < hp0 - 0.01 then result = "hit" break end
				task.wait(0.05)
			end
		elseif not active or not (hum and hum.Health > 0) then
			setKey(KC.E, false) -- bot dimatikan / karakter mati
		else
			-- lingkaran tidak pernah OK (atau target hilang / merah) -> JANGAN tembak, batalkan
			setStatus("Lingkaran tidak merah, skill dibatalkan")
			cancelHold(allowRed)
			if tAlive() then result = "cancel" end
		end
	end
	setKey(KC.E, false)

	if result == "hit" then
		kills += 1 -- hanya dihitung jika skill benar-benar kena
		refreshKills()
		misses[e.model] = nil
		-- skill kena = 1 kill -> langsung catat lokasi drop (tidak bergantung pada event Died,
		-- karena di banyak game monster langsung dihapus tanpa memicu Died)
		if active and not allowRed and lootPos and CFG.LootMode ~= "off" then
			newLoot(lootPos, lootBase)
		end
		if not allowRed and target == e then state, target = "patrol", nil end
	elseif result == "miss" or result == "cancel" then
		local n = (misses[e.model] or 0) + 1
		misses[e.model] = n
		if n >= CFG.MaxMiss then
			misses[e.model] = nil
			blacklist[e.model] = os.clock() + CFG.MissBlacklist
			if target == e then state, target = "patrol", nil end
			repos = nil
			setStatus(string.format("Skill 3 %s -> ganti monster lain", result == "miss" and "tidak kena" or "batal"))
		end
	end
	casting, aimFn = false, nil
end

-- Skill 5: tekan "5" sekali, lalu tahan "E" selama CFG.BuffHold detik.
local function useBuff(startup)
	setStatus("Skill 5: persiapan...")
	releaseAll()
	desiredPoint, aimFn, steerDir, overrideDir = nil, nil, nil, nil
	task.wait(0.2)
	if not active then return end
	tap(KC.Five)
	task.wait(0.5)
	local interrupted = false
	if active and hum and hum.Health > 0 then
		centerMouse()
		setKey(KC.E, true)
		local t0, lastChk = os.clock(), os.clock()
		while active and hum.Health > 0 and os.clock() - t0 < CFG.BuffHold do
			setStatus(string.format("Skill 5: tahan E (%.0fs)", math.max(0, CFG.BuffHold - (os.clock() - t0))))
			if not startup and os.clock() - lastChk >= 0.25 then
				lastChk = os.clock()
				if redNearby() then interrupted = true break end -- ada nama merah -> batalkan, coba lagi sebentar lagi
			end
			task.wait(0.03)
		end
		setKey(KC.E, false)
	end
	task.wait(0.2)
	if active and CFG.ReturnSlot then
		tap(KC.Three)
		task.wait(0.3)
	end
	lastBuff = interrupted and (os.clock() - CFG.BuffInterval + 10) or os.clock()
end

-- Skill heal: tekan "2" sekali, lalu tahan "E" selama CFG.HealHold detik, lalu lepas.
-- Dipakai setelah respawn (dan setelah tombol Q) supaya HP cepat terisi.
-- patrol = true -> dipakai di tengah patroli: dibatalkan jika nama merah muncul, dan setelahnya
-- tekan "3" supaya skill serangan kembali terpasang. Return true jika terganggu nama merah.
local function useHeal(patrol)
	setStatus(patrol and "Heal patroli: HP rendah..." or "Skill 2: memulihkan HP...")
	releaseAll()
	desiredPoint, aimFn, steerDir, overrideDir = nil, nil, nil, nil
	task.wait(0.2)
	if not active then return false end
	if patrol and redNearby() then return true end
	tap(KC.Two)
	task.wait(0.5)
	local interrupted = false
	if active and hum and hum.Health > 0 then
		centerMouse()
		setKey(KC.E, true)
		local t0, lastChk = os.clock(), os.clock()
		while active and hum.Health > 0 and os.clock() - t0 < CFG.HealHold do
			setStatus(string.format("%s: tahan E (%.0fs)", patrol and "Heal patroli" or "Skill 2",
				math.max(0, CFG.HealHold - (os.clock() - t0))))
			if patrol and os.clock() - lastChk >= 0.25 then
				lastChk = os.clock()
				if redNearby() then interrupted = true break end -- nama merah -> hentikan heal, kabur
			end
			task.wait(0.03)
		end
		setKey(KC.E, false) -- lepas tombol E
	end
	setKey(KC.E, false)
	task.wait(0.3)
	if patrol and active then
		tap(KC.Three) -- kembalikan skill serangan
		task.wait(0.3)
	end
	return interrupted
end

local function recoverStuck()
	setStatus("Tersangkut, memulihkan...")
	recovering = true
	setKey(KC.W, false)
	setKey(KC.A, false)
	setKey(KC.D, false)
	setKey(KC.S, true)
	local tS = os.clock()
	while os.clock() - tS < 0.45 and os.clock() >= postKillUntil do task.wait(0.03) end
	setKey(KC.S, false)
	recovering = false
	if os.clock() < postKillUntil then return end -- skill 3 baru dilepas: jangan bergerak
	local side = (math.random(1, 2) == 1) and 1 or -1
	local base = Vector3.new(curLook.X, 0, curLook.Z)
	if base.Magnitude < 0.01 then base = Vector3.new(0, 0, -1) end
	overrideDir = rot(base.Unit, math.rad(90 * side))
	if hum then hum.Jump = true end
	local tO = os.clock()
	while os.clock() - tO < 1.4 and os.clock() >= postKillUntil do task.wait(0.03) end
	overrideDir = nil
end

local function checkStuck(now)
	local moving = held[KC.W] or held[KC.S] or held[KC.A] or held[KC.D]
	if moving then
		if now - stuckT >= CFG.StuckTime then
			local p = hrp.Position
			local moved = Vector3.new(p.X - stuckPos.X, 0, p.Z - stuckPos.Z).Magnitude
			stuckT, stuckPos = now, p
			if moved < CFG.StuckMinMove then
				stuckCount += 1
				lastStuck = now
				recoverStuck()
			end
		end
	else
		stuckT, stuckPos = now, hrp.Position
	end
	if now - lastStuck > 12 then stuckCount = 0 end
end

local function doStartup()
	setStatus("Persiapan...")
	releaseAll()
	desiredPoint, aimFn, steerDir, overrideDir = nil, nil, nil, nil
	postKillUntil = -1e9
	repos = nil
	task.wait(1.0)
	if not active then return end
	setStatus("Persiapan (Q)...")
	tap(KC.Q) task.wait(0.5)
	if not active then return end
	if needFullHP then
		-- baru respawn: setelah Q, pakai skill heal (2 + tahan E) supaya HP cepat terisi
		if CFG.HealOnRespawn and CFG.HealHold > 0 and hum and hum.Health > 0 then
			useHeal()
			if not active then return end
		end
		local t0 = os.clock()
		while active and alive and hum and hum.Parent and hum.Health > 0
			and hum.Health < hum.MaxHealth - 0.5 and os.clock() - t0 < 180 do
			setStatus(string.format("Menunggu HP penuh (%.0f/%.0f)", hum.Health, hum.MaxHealth))
			task.wait(0.3)
		end
		if not active then return end
		if not hum or hum.Health <= 0 then return end -- mati lagi, ditangani botStep
		needFullHP = false
	end
	setStatus("Persiapan (3)...")
	tap(KC.Three) task.wait(0.5)
	if not active then return end
	useBuff(true) -- skill 5 setelah "3"
	if not active then return end
	updateRayFilter()
	fullScan()
	snapToWP()
	state, target, stuckCount = "patrol", nil, 0
	needStartup = false
end

local function handleDeath()
	state = "dead"
	pendingLoot = nil
	postKillUntil = -1e9
	repos = nil
	setStatus("Mati - menunggu respawn")
	releaseAll()
	abortCast = true
	desiredPoint, aimFn, steerDir, overrideDir = nil, nil, nil, nil
	local deadChar = char
	local tries = 0
	while active and alive do
		local nc = LP.Character
		if nc and nc ~= deadChar then
			local h = nc:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 and nc:FindFirstChild("HumanoidRootPart") then break end
		elseif deadChar then
			local h = deadChar:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 and not findYouDied() then break end -- revive di karakter yang sama
		end
		local btn, ready = scanRespawn()
		if btn then
			if ready then
				setStatus("Klik Respawn...")
				clickGui(btn)
				tries += 1
				if tries >= 3 then fallbackClick(btn) end
				task.wait(1.5)
			else
				setStatus("Menunggu timer respawn...")
			end
		end
		task.wait(0.3)
	end
	if not (active and alive) then return end
	task.wait(2)
	bindChar(LP.Character)
	respawnedAt = os.clock()
	needStartup = true
	needFullHP = true
end

-------------------------------------------------------------------------------
-- LOGIKA BERBURU
-------------------------------------------------------------------------------
local function avoiderNear(pos, dist, list)
	for _, e in ipairs(list) do
		if roleOf(e) == "avoid" and (e.pos - pos).Magnitude <= dist then return true end
	end
	return false
end

local function clearLine(from, to)
	return Workspace:Raycast(from, to - from, rayParams) == nil
end

-- cari titik di sekitar target yang garis pandang kamera & badan ke target-nya bebas
local function findSpot(tpos, p, near, bad)
	local best, bs
	for _, rad in ipairs({ CFG.CastRange - 5, CFG.CastRange - 12, 14 }) do
		for k = 0, 15 do
			local a = k * math.pi / 8
			local bx, bz = tpos.X + math.cos(a) * rad, tpos.Z + math.sin(a) * rad
			local g = Workspace:Raycast(Vector3.new(bx, tpos.Y + 40, bz), Vector3.new(0, -90, 0), rayParams)
			if g and g.Normal.Y > 0.6 and math.abs(g.Position.Y - curFeetY) < 30 then
				local c = g.Position + Vector3.new(0, 3, 0)
				local skip = false
				for _, b in ipairs(bad) do
					if (b - c).Magnitude < 6 then skip = true break end
				end
				if not skip and not avoiderNear(c, CFG.TargetSafeDist, near) then
					local dirT = Vector3.new(tpos.X - c.X, 0, tpos.Z - c.Z)
					if dirT.Magnitude > 0.1 then
						dirT = dirT.Unit
						local eye = c + Vector3.new(0, 2.2, 0)
						local camP = eye - dirT * CFG.CamDist + Vector3.new(0, 3, 0)
						if clearLine(eye, tpos) and clearLine(camP, tpos) then
							local s = (c - p).Magnitude + (rad < 20 and 6 or 0)
							if not bs or s < bs then best, bs = c, s end
						end
					end
				end
			end
		end
	end
	return best
end

-- Terhalang objek: bergerak ke posisi yang garis pandangnya bebas.
-- return false jika sudah menyerah (terlalu lama / semua posisi gagal)
local function repositionStep(e, now, p, tpos, near)
	if not repos or repos.e ~= e then
		-- posisi sekarang sudah terbukti terhalang -> jangan dipilih lagi
		repos = { e = e, t0 = now, tries = 0, bad = { Vector3.new(p.X, curFeetY + 3, p.Z) } }
	end
	local R = repos
	if now - R.t0 > 12 then return false end
	local needPick = (R.spot == nil) or (now - (R.pickT or 0) > 2.5)
	if R.spot then
		local dxz = Vector3.new(R.spot.X - p.X, 0, R.spot.Z - p.Z).Magnitude
		if dxz <= 3 then -- sudah sampai tapi masih terhalang -> tandai posisi ini buruk
			R.bad[#R.bad + 1] = R.spot
			R.spot, R.tries, needPick = nil, R.tries + 1, true
		end
	end
	if R.tries >= 5 then return false end
	if needPick then
		R.spot = findSpot(tpos, p, near, R.bad)
		R.pickT = now
		if not R.spot then
			R.tries += 1
			if R.tries >= 3 then return false end
		end
	end
	desiredPoint = R.spot
	setStatus(string.format("Terhalang objek, mencari posisi (%d)", R.tries + 1))
	return true
end

local function pickTarget(list, now)
	local best, bd
	for _, e in ipairs(list) do
		local role = roleOf(e)
		if role == "target" then watchKill(e) end -- pantau kematian target (untuk drop)
		if e.dist <= CFG.ScanRadius and role == "target" and not isRed(e)
			and not (blacklist[e.model] and blacklist[e.model] > now)
			and not avoiderNear(e.pos, CFG.TargetSafeDist, list) then
			if not bd or e.dist < bd then best, bd = e, e.dist end
		end
	end
	return best
end

local function giveUp(reason, now)
	if target then blacklist[target.model] = now + 20 end
	if casting then abortCast = true end
	state, target = "patrol", nil
	if not casting then aimFn = nil end
	stuckCount = 0
	repos = nil
	snapToWP()
	setStatus("Kembali ke patroli (" .. reason .. ")")
end

local function huntStep(now, near)
	local e = target
	local r = e and e.hum.Parent and e.hum.Health > 0 and getRoot(e)
	if not r then
		state, target = "patrol", nil
		if not casting then aimFn = nil end
		snapToWP()
		return
	end
	local p = hrp.Position
	local d = (r.Position - p).Magnitude
	local _, routeDist = nearestWP(p)
	if now - huntStart > CFG.HuntTimeout then giveUp("timeout", now) return end
	if routeDist > CFG.MaxStray then giveUp("tersasar", now) return end
	if stuckCount >= 3 then giveUp("tersangkut", now) return end
	if d > CFG.ScanRadius + 25 then giveUp("target lepas", now) return end
	if isRed(e) then giveUp("target merah", now) return end
	if avoiderNear(r.Position, CFG.TargetSafeDist, near) then giveUp("dekat monster hindari", now) return end

	if d <= CFG.CastRange - CFG.CastMargin then
		aimFn = function() local rr = getRoot(e) return rr and rr.Position end
		if casting then
			if castNeedRepos then
				-- E sedang ditahan tapi lingkaran masih putih: pindah posisi sambil tetap menahan E
				if not repositionStep(e, now, p, r.Position, near) then desiredPoint = nil end
			else
				desiredPoint = nil
			end
		else
			local remain = CFG.SkillCooldown - (now - lastCast)
			local st = aimState(e)
			if st == "ok" then
				repos, desiredPoint = nil, nil
				if remain <= 0 then
					task.spawn(castSkill, e, false)
				else
					setStatus(string.format("Menunggu cooldown skill (%.0fs)", remain))
				end
			elseif st == "aim" then
				desiredPoint = nil
				setStatus("Membidik target...")
			else -- terhalang: cari posisi supaya lingkaran bidik jadi OK
				if not repositionStep(e, now, p, r.Position, near) then giveUp("terhalang", now) return end
			end
		end
	else
		if not casting then aimFn = nil end
		desiredPoint = r.Position
		if not casting then repos = nil end
		if not casting then setStatus("Mengejar " .. (e.name or e.model.Name)) end
	end
end

-- titik keliling kecil di sekitar lokasi monster mati (supaya drop yang harus disentuh ikut terambil)
local function sweepPoint(L, now)
	local ang = (now - (L.waitStart or now)) * 1.4
	local r = CFG.SweepRadius
	return L.pos + Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r)
end

local function lootStep(now)
	local L = pendingLoot
	local p = hrp.Position
	if not casting then aimFn = nil end
	if not L.arrived then
		local dxz = Vector3.new(L.pos.X - p.X, 0, L.pos.Z - p.Z).Magnitude
		if dxz <= 4 or now - L.t0 > 12 then
			L.arrived, L.waitStart = true, now
		else
			desiredPoint = L.pos
			setStatus("Menuju lokasi drop item")
			return
		end
	end
	local waited = now - L.waitStart
	local done = false

	if CFG.LootMode == "sweep" then
		-- ALTERNATIF: tanpa deteksi drop, cukup keliling di lokasi monster mati selama LootWait detik
		if waited >= math.max(CFG.LootWait, 0.5) then
			done = true
		else
			desiredPoint = sweepPoint(L, now)
			setStatus(string.format("Keliling ambil drop (%.0fs)", CFG.LootWait - waited))
		end
	else
		-- AUTO: scan part baru di sekitar lokasi tiap 0.5 detik
		if now - L.scanT >= 0.5 then
			L.scanT = now
			for _, part in ipairs(partsNear(L.pos, CFG.DropRadius)) do
				if not L.base[part] then trackDrop(part) end
			end
		end
		-- hitung drop yang masih ada & cari yang terdekat
		local n, nearest, nd = 0, nil, nil
		for part in pairs(L.drops) do
			if dropAlive(part) then
				n += 1
				local d = (part.Position - p).Magnitude
				if not nd or d < nd then nearest, nd = part, d end
			else
				L.drops[part] = nil
			end
		end

		if n > 0 then
			if waited >= CFG.LootMax then
				done = true -- terlalu lama, lanjut hunting
			else
				local dxz = Vector3.new(nearest.Position.X - p.X, 0, nearest.Position.Z - p.Z).Magnitude
				desiredPoint = (dxz > 1) and nearest.Position or nil
				if nd <= CFG.PickupDist then tryPickup(nearest) end
				setStatus(string.format("Ambil drop (%d tersisa, %.0fs)", n, math.max(0, CFG.LootMax - waited)))
			end
		else
			if waited >= CFG.LootWait then
				done = true -- semua drop sudah terambil (atau tidak ada drop)
			else
				desiredPoint = sweepPoint(L, now) -- sambil menunggu, keliling kecil
				setStatus(string.format("Menunggu drop muncul (%.0fs)", CFG.LootWait - waited))
			end
		end
	end

	if done then
		pendingLoot = nil
		desiredPoint = nil
		state = "patrol"
		snapToWP()
	end
end


local function botStep()
	if LP.Character ~= char or not hum or not hum.Parent then
		if not LP.Character then task.wait(0.3) return end
		bindChar(LP.Character)
		needStartup = true
		needFullHP = true
		return
	end
	local now = os.clock()
	local deadUi = false
	if now - respawnedAt > 6 and now - lastDeathCheck >= 1 then
		lastDeathCheck = now
		deadUi = findYouDied()
	end
	if hum.Health <= 0 or deadUi then handleDeath() return end
	if needStartup then doStartup() return end

	if forceScan or now - lastScan >= CFG.ScanInterval then fullScan() end
	if now - lastFilter >= 1 then updateRayFilter() lastFilter = now end
	updateXhLabel()

	-- ========================================================================
	-- [RESET] JEDA MUTLAK SETELAH SKILL 3
	-- Selama CFG.PostKillWait detik setelah E dilepas, SEMUA ketentuan & larangan diabaikan:
	-- tidak kabur dari nama merah, tidak skill 5, tidak heal, tidak cek tersangkut,
	-- tidak pilih target, tidak mengejar, tidak menyerang. Karakter hanya DIAM.
	-- Sambil diam, drop yang sudah terdeteksi & terjangkau dicoba diambil (tanpa berjalan).
	-- Setelah jeda habis, semua ketentuan kembali normal (kode di bawah blok ini).
	-- (Hanya kematian karakter yang tetap ditangani, karena dicek sebelum blok ini.)
	-- ========================================================================
	if now < postKillUntil then
		desiredPoint, steerDir, overrideDir = nil, nil, nil
		if not casting then aimFn = nil end
		setKey(KC.W, false)
		setKey(KC.S, false)
		setKey(KC.A, false)
		setKey(KC.D, false)
		local L = pendingLoot
		if L and CFG.LootMode == "auto" then
			if now - L.scanT >= 0.5 then
				L.scanT = now
				for _, part in ipairs(partsNear(L.pos, CFG.DropRadius)) do
					if not L.base[part] then trackDrop(part) end
				end
			end
			local p = hrp.Position
			for part in pairs(L.drops) do
				if dropAlive(part) then
					if (part.Position - p).Magnitude <= CFG.PickupDist then tryPickup(part) end
				else
					L.drops[part] = nil
				end
			end
		end
		setStatus(string.format("Diam setelah skill 3 (%.1fs) - semua aturan diabaikan", postKillUntil - now))
		return
	end

	local near = getNearby(CFG.RedRadius)
	local avoiders, red = {}, nil
	for _, e in ipairs(near) do
		if roleOf(e) == "avoid" and e.dist <= CFG.AvoidRadius then avoiders[#avoiders + 1] = e end
		if isRed(e) and (not red or e.dist < red.dist) then red = e end
	end
	nearAvoid = avoiders

	-- Skill 5 berkala (tiap CFG.BuffInterval detik), tidak dipakai saat kabur / sedang menyerang
	if not red and not casting and state ~= "flee" and now - lastBuff >= CFG.BuffInterval then
		useBuff(false)
		return
	end

	-- Nama merah -> kabur mengikuti rute patroli (tetap menyerang sambil kabur)
	if red then
		lastThreat = now
		if state ~= "flee" then
			state, target = "flee", nil
			repos = nil
			if not CFG.FleeAttack then aimFn, abortCast = nil, true end
			pendingLoot = nil
			chooseFleeDir(red.pos)
			fleeCheckT = now
		elseif now - fleeCheckT > 1 then
			fleeCheckT = now
			reEvalFlee(red.pos)
		end

		-- serang monster target terdekat yang ada dalam jangkauan sambil kabur
		if CFG.FleeAttack and not casting and CFG.SkillCooldown - (now - lastCast) <= 0 then
			local v
			for _, e in ipairs(near) do
				if roleOf(e) == "target" and e.dist <= CFG.CastRange - CFG.CastMargin and (not v or e.dist < v.dist) then
					v = e
				end
			end
			if v then task.spawn(castSkill, v, true) end
		end

		if casting then
			setStatus("Kabur sambil menyerang (" .. (red.name or red.model.Name) .. ")")
		else
			setStatus("Kabur dari nama merah (" .. (red.name or red.model.Name) .. ")")
		end
		followPatrol()
		computeSteer()
		checkStuck(now)
		return
	elseif state == "flee" then
		if now - lastThreat < 1.5 then
			followPatrol()
			computeSteer()
			return
		end
		state = "patrol"
		snapToWP()
	end

	-- Heal di tengah patroli: HP < CFG.PatrolHealHP, tidak ada target, tidak kabur (red = nil di sini),
	-- tidak sedang menyerang / ambil drop, dan sudah lewat jeda antar heal
	if CFG.PatrolHealHP > 0 and CFG.HealHold > 0
		and state == "patrol" and target == nil and not red and not casting and not pendingLoot
		and hum.Health > 0 and hum.Health < CFG.PatrolHealHP and hum.Health < hum.MaxHealth - 0.5
		and now - lastPatrolHeal >= CFG.PatrolHealCD then
		local interrupted = useHeal(true)
		-- jika terganggu nama merah, coba lagi sebentar lagi (3 detik), bukan menunggu jeda penuh
		lastPatrolHeal = interrupted and (os.clock() - CFG.PatrolHealCD + 3) or os.clock()
		return
	end

	if pendingLoot and CFG.LootMode == "off" then pendingLoot = nil end
	if pendingLoot and not casting then state, target = "loot", nil end
	if state == "loot" then
		if pendingLoot then lootStep(now) else state = "patrol"; snapToWP() end
	end

	-- jangan pilih target baru selama skill masih berjalan
	if state == "patrol" and not casting then
		local t = pickTarget(near, now)
		if t then state, target, huntStart, stuckCount = "hunt", t, now, 0 end
	end

	if state == "hunt" then
		huntStep(now, near)
	end
	if state == "patrol" then
		if casting then
			desiredPoint = nil -- masih menembak: jangan jalan
		else
			setStatus("Patroli → titik " .. idx)
			followPatrol()
		end
		if stuckCount >= 3 then
			advanceWP()
			stuckCount = 0
		end
	end
	computeSteer()
	checkStuck(now)
end

-------------------------------------------------------------------------------
-- KAMERA + GERAK (RenderStepped)
-------------------------------------------------------------------------------
local function onRender(dt)
	if not active or not hrp or not hum or hum.Health <= 0 then return end
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local focus = hrp.Position + Vector3.new(0, 2.2, 0)
	local flat = Vector3.new(curLook.X, 0, curLook.Z)
	flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
	local camPos = focus - flat * CFG.CamDist + Vector3.new(0, 3, 0)

	local ap = aimFn and aimFn()
	local moveDir = overrideDir or steerDir
	local wantLook = curLook
	if ap and (ap - camPos).Magnitude > 0.5 then
		wantLook = (ap - camPos).Unit
	elseif moveDir then
		local sway = math.noise(os.clock() * 0.7, 3.1) * 0.06 -- sedikit goyang biar natural
		wantLook = CFrame.Angles(0, sway, 0):VectorToWorldSpace(Vector3.new(moveDir.X, -0.12, moveDir.Z).Unit)
	end

	local a = 1 - math.exp(-dt * (ap and 9 or 5))
	local c0 = CFrame.lookAt(Vector3.zero, curLook)
	local c1 = CFrame.lookAt(Vector3.zero, wantLook)
	curLook = c0:Lerp(c1, a).LookVector
	cam.CFrame = CFrame.lookAt(camPos, camPos + curLook)

	-- jeda setelah skill 3: semua tombol jalan dipaksa lepas, apa pun yang terjadi
	if os.clock() < postKillUntil then
		setKey(KC.W, false)
		setKey(KC.S, false)
		setKey(KC.A, false)
		setKey(KC.D, false)
		return
	end
	if recovering then return end -- recoverStuck mengatur tombol sendiri

	local kW, kS, kA, kD = false, false, false, false
	if moveDir then
		local f = Vector3.new(curLook.X, 0, curLook.Z)
		if f.Magnitude > 0.01 then
			f = f.Unit
			local right = Vector3.new(-f.Z, 0, f.X)
			local fd, rd = f:Dot(moveDir), right:Dot(moveDir)
			if ap then
				-- kamera mengunci musuh (sedang menyerang): bergerak miring/mundur (strafe) ke arah tujuan
				kW, kS = fd > 0.4, fd < -0.4
				kD, kA = rd > 0.4, rd < -0.4
			else
				kW = fd > math.cos(math.rad(55))
			end
		end
	end
	setKey(KC.W, kW)
	setKey(KC.S, kS)
	setKey(KC.A, kA)
	setKey(KC.D, kD)
end

-------------------------------------------------------------------------------
-- UI
-------------------------------------------------------------------------------
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	if parent then o.Parent = parent end
	return o
end

local function guiParent()
	if gethui then
		local ok, h = pcall(gethui)
		if ok and h then return h end
	end
	local ok = pcall(function() return CoreGui.Name end)
	if ok then return CoreGui end
	return PlayerGui
end

local setActive, unload
local refreshSummary

local function buildUI()
	local C = {
		bg = Color3.fromRGB(24, 26, 32), title = Color3.fromRGB(34, 38, 48),
		field = Color3.fromRGB(40, 44, 56), text = Color3.fromRGB(230, 232, 238),
		dim = Color3.fromRGB(150, 155, 170), accent = Color3.fromRGB(70, 170, 110),
		red = Color3.fromRGB(200, 70, 70), blue = Color3.fromRGB(70, 120, 200),
	}
	gui_root = new("ScreenGui", { Name = "EFAutoHunt", ResetOnSpawn = false, IgnoreGuiInset = true,
		DisplayOrder = 999, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
	gui_root.Parent = guiParent()
	hlFolder = new("Folder", { Name = "Marks" }, gui_root)

	local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end
	local function label(parent, text, size, color, h)
		return new("TextLabel", { Size = UDim2.new(1, 0, 0, h or 20), BackgroundTransparency = 1, Text = text,
			TextColor3 = color or C.text, Font = Enum.Font.Gotham, TextSize = size or 13,
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true }, parent)
	end
	local function button(parent, text, color, h)
		local b = new("TextButton", { Size = UDim2.new(1, 0, 0, h or 28), BackgroundColor3 = color, Text = text,
			TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 13, BorderSizePixel = 0,
			AutoButtonColor = true }, parent)
		corner(b)
		return b
	end

	-- Window
	local WIN_H = 400
	local MINI_H = 140
	local win = new("Frame", { Size = UDim2.fromOffset(280, WIN_H), Position = UDim2.fromOffset(20, 80),
		BackgroundColor3 = C.bg, BorderSizePixel = 0, Active = true, ClipsDescendants = true }, gui_root)
	corner(win, 8)
	local title = new("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = C.title, BorderSizePixel = 0 }, win)
	corner(title, 8)
	new("TextLabel", { Size = UDim2.new(1, -70, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1,
		Text = "🌲 Enchan Forest • Auto Hunt", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left }, title)
	local minBtn = new("TextButton", { Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -60, 0, 4),
		BackgroundColor3 = C.field, Text = "—", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 13, BorderSizePixel = 0 }, title)
	corner(minBtn, 4)
	local closeBtn = new("TextButton", { Size = UDim2.fromOffset(26, 22), Position = UDim2.new(1, -30, 0, 4),
		BackgroundColor3 = C.red, Text = "X", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 13, BorderSizePixel = 0 }, title)
	corner(closeBtn, 4)

	-- isi window dibuat bisa di-scroll (mouse wheel / geser sentuh / tarik scrollbar)
	local body = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 1, -30),
		BackgroundTransparency = 1, BorderSizePixel = 0, Active = true,
		ScrollingDirection = Enum.ScrollingDirection.Y, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 5,
		ScrollBarImageColor3 = Color3.fromRGB(110, 115, 135), ScrollBarImageTransparency = 0.2,
		ElasticBehavior = Enum.ElasticBehavior.Never }, win)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, body)
	new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 10), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 14) }, body)

	local order = 0
	local function nextOrder() order += 1 return order end

	statusLbl = label(body, "Status: Idle", 12, C.dim, 22); statusLbl.LayoutOrder = nextOrder()
	killsLbl = label(body, "☠ Monster terbunuh: 0", 15, Color3.fromRGB(255, 200, 90), 26)
	killsLbl.Font = Enum.Font.GothamBold; killsLbl.LayoutOrder = nextOrder()

	local startBtn = button(body, "▶ Start", C.accent, 32); startBtn.LayoutOrder = nextOrder()
	local hideables = {}

	local function inputRow(text, getter, lo, hi, setter)
		local r = new("Frame", { Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = nextOrder() }, body)
		hideables[#hideables + 1] = r
		new("TextLabel", { Size = UDim2.new(0.62, 0, 1, 0), BackgroundTransparency = 1, Text = text, TextColor3 = C.text,
			Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left }, r)
		local tb = new("TextBox", { Size = UDim2.new(0.36, 0, 1, 0), Position = UDim2.new(0.64, 0, 0, 0), BackgroundColor3 = C.field,
			Text = tostring(getter()), TextColor3 = C.text, Font = Enum.Font.Gotham, TextSize = 13, ClearTextOnFocus = false,
			BorderSizePixel = 0 }, r)
		corner(tb, 4)
		tb.FocusLost:Connect(function()
			local v = tonumber(tb.Text)
			if v then setter(math.clamp(v, lo, hi)) end
			tb.Text = tostring(getter())
		end)
	end
	inputRow("Cooldown skill (detik)", function() return CFG.SkillCooldown end, 1, 300, function(v) CFG.SkillCooldown = v end)
	inputRow("Tahan tombol E (detik)", function() return CFG.HoldE end, 0.1, 10, function(v) CFG.HoldE = v end)
	inputRow("Min. tunggu drop (detik)", function() return CFG.LootWait end, 0, 60, function(v) CFG.LootWait = v end)
	inputRow("Maks tunggu drop (detik)", function() return CFG.LootMax end, 0, 120, function(v) CFG.LootMax = v end)
	-- mode ambil drop
	local lootBtn = button(body, "", C.blue, 28); lootBtn.LayoutOrder = nextOrder()
	hideables[#hideables + 1] = lootBtn
	local LM_TXT = { auto = "Drop: AUTO (deteksi + ambil)", sweep = "Drop: KELILING lokasi (tanpa deteksi)", off = "Drop: MATI (langsung lanjut)" }
	local LM_NEXT = { auto = "sweep", sweep = "off", off = "auto" }
	lootBtn.Text = LM_TXT[CFG.LootMode]
	lootBtn.MouseButton1Click:Connect(function()
		CFG.LootMode = LM_NEXT[CFG.LootMode]
		lootBtn.Text = LM_TXT[CFG.LootMode]
	end)
	inputRow("Ulang skill 5 tiap (detik)", function() return CFG.BuffInterval end, 10, 3600, function(v) CFG.BuffInterval = v end)
	inputRow("Tahan E skill 5 (detik)", function() return CFG.BuffHold end, 0.5, 20, function(v) CFG.BuffHold = v end)
	inputRow("Tahan E heal skill 2 (detik)", function() return CFG.HealHold end, 0, 20, function(v) CFG.HealHold = v end)
	inputRow("Heal patroli jika HP <", function() return CFG.PatrolHealHP end, 0, 100000, function(v) CFG.PatrolHealHP = v end)
	inputRow("Jeda heal patroli (detik)", function() return CFG.PatrolHealCD end, 1, 600, function(v) CFG.PatrolHealCD = v end)
	inputRow("Diam setelah skill 3 (detik)", function() return CFG.PostKillWait end, 0, 30, function(v) CFG.PostKillWait = v end)
	inputRow("Maks tahan E cari merah (dtk)", function() return CFG.AimWait end, 0, 20, function(v) CFG.AimWait = v end)
	inputRow("Batas gagal skill 3/monster", function() return CFG.MaxMiss end, 1, 10, function(v) CFG.MaxMiss = math.floor(v) end)
	inputRow("Skip monster gagal (detik)", function() return CFG.MissBlacklist end, 5, 600, function(v) CFG.MissBlacklist = v end)

	-- Lingkaran bidik: status + tombol mode
	xhLbl = label(body, "Lingkaran bidik: -", 12, C.dim, 20); xhLbl.LayoutOrder = nextOrder()
	local xhBtn = button(body, "", C.blue, 28); xhBtn.LayoutOrder = nextOrder()
	hideables[#hideables + 1] = xhLbl
	hideables[#hideables + 1] = xhBtn
	local XH_TXT = { red = "Bidikan OK saat: MERAH", white = "Bidikan OK saat: PUTIH", off = "Bidikan: cek garis pandang saja" }
	local XH_NEXT = { red = "white", white = "off", off = "red" }
	xhBtn.Text = XH_TXT[CFG.XhMode]
	xhBtn.MouseButton1Click:Connect(function()
		CFG.XhMode = XH_NEXT[CFG.XhMode]
		xhBtn.Text = XH_TXT[CFG.XhMode]
	end)

	-- aksi jika lingkaran tidak juga OK selama E ditahan
	local failBtn = button(body, "", C.blue, 28); failBtn.LayoutOrder = nextOrder()
	hideables[#hideables + 1] = failBtn
	local FA_TXT = { slot3 = "Gagal bidik: batal (tekan 3)", rmb = "Gagal bidik: batal (klik kanan)", release = "Gagal bidik: tetap lepas E" }
	local FA_NEXT = { slot3 = "rmb", rmb = "release", release = "slot3" }
	failBtn.Text = FA_TXT[CFG.FailAction]
	failBtn.MouseButton1Click:Connect(function()
		CFG.FailAction = FA_NEXT[CFG.FailAction]
		failBtn.Text = FA_TXT[CFG.FailAction]
	end)

	local targetLbl = label(body, "", 12, COL_GREEN, 32); targetLbl.LayoutOrder = nextOrder()
	local avoidLbl = label(body, "", 12, COL_YELLOW, 32); avoidLbl.LayoutOrder = nextOrder()
	local popBtn = button(body, "Pilih Monster ▸", C.blue, 28); popBtn.LayoutOrder = nextOrder()
	hideables[#hideables + 1] = targetLbl
	hideables[#hideables + 1] = avoidLbl
	hideables[#hideables + 1] = popBtn

	-- Popup pilih monster
	local pop = new("Frame", { Size = UDim2.fromOffset(340, 385), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), BackgroundColor3 = C.bg, BorderSizePixel = 0, Visible = false, Active = true }, gui_root)
	corner(pop, 8)
	local ptitle = new("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = C.title, BorderSizePixel = 0 }, pop)
	corner(ptitle, 8)
	new("TextLabel", { Size = UDim2.new(1, -20, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1,
		Text = "Pilih Monster", TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left }, ptitle)
	local function header(text, x, color)
		new("TextLabel", { Size = UDim2.fromOffset(150, 34), Position = UDim2.fromOffset(x, 36), BackgroundTransparency = 1,
			Text = text, TextColor3 = color, Font = Enum.Font.GothamBold, TextSize = 12, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left }, pop)
	end
	header("🎯 Target (hijau)", 10, COL_GREEN)
	header("⚠ Hindari ≤50 studs (kuning) — otomatis", 175, COL_YELLOW)

	local tBtns, aLbls = {}, {}
	for i, n in ipairs(ALL_TARGETS) do
		local b = new("TextButton", { Size = UDim2.fromOffset(150, 26), Position = UDim2.fromOffset(10, 72 + (i - 1) * 28),
			BackgroundColor3 = C.field, Text = "", TextColor3 = C.text, Font = Enum.Font.Gotham, TextSize = 13, BorderSizePixel = 0 }, pop)
		corner(b, 4)
		tBtns[n] = b
		b.MouseButton1Click:Connect(function()
			if selected[n] then
				local c = 0
				for _ in pairs(selected) do c += 1 end
				if c <= 1 then return end -- minimal 1 target
				selected[n] = nil
			else
				selected[n] = true
			end
			refreshSummary()
			forceScan = true
		end)
	end
	for i, n in ipairs(AVOID_OPTIONS) do
		aLbls[n] = new("TextLabel", { Size = UDim2.fromOffset(150, 26), Position = UDim2.fromOffset(175, 72 + (i - 1) * 28),
			BackgroundColor3 = C.field, Text = "", TextColor3 = COL_YELLOW, Font = Enum.Font.Gotham, TextSize = 13,
			BorderSizePixel = 0 }, pop)
		corner(aLbls[n], 4)
	end
	local popClose = new("TextButton", { Size = UDim2.fromOffset(150, 28), Position = UDim2.new(0.5, -75, 1, -36),
		BackgroundColor3 = C.accent, Text = "Tutup", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold,
		TextSize = 13, BorderSizePixel = 0 }, pop)
	corner(popClose)

	refreshSummary = function()
		local t, a = {}, {}
		for _, n in ipairs(ALL_TARGETS) do
			local on_ = selected[n]
			tBtns[n].Text = (on_ and "☑ " or "☐ ") .. n
			tBtns[n].BackgroundColor3 = on_ and Color3.fromRGB(34, 80, 50) or C.field
			if on_ then t[#t + 1] = n end
		end
		for _, n in ipairs(AVOID_OPTIONS) do
			if selected[n] then
				aLbls[n].Text = "— " .. n .. " (target)"
				aLbls[n].TextColor3 = C.dim
			else
				aLbls[n].Text = "⚠ " .. n
				aLbls[n].TextColor3 = COL_YELLOW
				a[#a + 1] = n
			end
		end
		targetLbl.Text = "🎯 Target: " .. table.concat(t, ", ")
		avoidLbl.Text = "⚠ Hindari: " .. (#a > 0 and table.concat(a, ", ") or "-")
	end
	refreshSummary()

	popBtn.MouseButton1Click:Connect(function() pop.Visible = not pop.Visible end)
	popClose.MouseButton1Click:Connect(function() pop.Visible = false end)

	local minimized = false
	minBtn.MouseButton1Click:Connect(function()
		minimized = not minimized
		win.Size = UDim2.fromOffset(280, minimized and MINI_H or WIN_H)
		for _, o in ipairs(hideables) do o.Visible = not minimized end
		if minimized then pop.Visible = false end
	end)
	closeBtn.MouseButton1Click:Connect(function() unload() end)
	startBtn.MouseButton1Click:Connect(function()
		setActive(not active)
		startBtn.Text = active and "■ Stop" or "▶ Start"
		startBtn.BackgroundColor3 = active and C.red or C.accent
	end)

	-- Drag window & popup
	local function makeDraggable(frame, handle)
		local dragging, dragStart, startPos
		handle.InputBegan:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				dragging, dragStart, startPos = true, i.Position, frame.Position
				i.Changed:Connect(function()
					if i.UserInputState == Enum.UserInputState.End then dragging = false end
				end)
			end
		end)
		on(UIS.InputChanged, function(i)
			if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
				local d = i.Position - dragStart
				frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end)
	end
	makeDraggable(win, title)
	makeDraggable(pop, ptitle)
end

-------------------------------------------------------------------------------
-- START / STOP / UNLOAD
-------------------------------------------------------------------------------
setActive = function(v)
	if v == active then return end
	active = v
	if v then
		local cam = Workspace.CurrentCamera
		curLook = cam.CFrame.LookVector
		cam.CameraType = Enum.CameraType.Scriptable
		bindChar(LP.Character)
		needStartup, state, target = true, "patrol", nil
		pendingLoot = nil
		postKillUntil = -1e9
		repos = nil
		misses, castNeedRepos = {}, false
		stuckCount, abortCast, recovering = 0, false, false
		setStatus("Mulai...")
	else
		abortCast = true
		recovering = false
		releaseAll()
		desiredPoint, aimFn, steerDir, overrideDir = nil, nil, nil, nil
		local cam = Workspace.CurrentCamera
		if cam then
			cam.CameraType = Enum.CameraType.Custom
			if hum then cam.CameraSubject = hum end
		end
		setStatus("Idle")
	end
end

unload = function()
	alive = false
	setActive(false)
	pcall(function() RunService:UnbindFromRenderStep("EF_AutoHunt") end)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	for _, h in pairs(highlights) do pcall(function() h:Destroy() end) end
	if gui_root then gui_root:Destroy() end
	if getgenv then getgenv().EF_AutoHunt = nil end
end

-------------------------------------------------------------------------------
-- INIT
-------------------------------------------------------------------------------
buildUI()
if getgenv then getgenv().EF_AutoHunt = { Unload = unload } end

bindChar(LP.Character)
for _, d in ipairs(Workspace:GetDescendants()) do
	if d:IsA("Humanoid") then register(d) end
end
on(Workspace.DescendantAdded, function(d)
	if d:IsA("Humanoid") then task.delay(0.5, register, d) end
	if d:IsA("BasePart") then
		noteAdded(d)
		trackDrop(d)
	end
end)


-- Anti-AFK
on(LP.Idled, function()
	pcall(function()
		VU:CaptureController()
		VU:ClickButton2(Vector2.new())
	end)
end)

RunService:BindToRenderStep("EF_AutoHunt", Enum.RenderPriority.Camera.Value + 1, onRender)

task.spawn(function()
	while alive do
		if active then
			local ok, err = pcall(botStep)
			if not ok then
				warn("[EF AutoHunt] " .. tostring(err))
				task.wait(0.5)
			end
		else
			task.wait(0.2)
		end
		task.wait(0.1)
	end
end)

setStatus("Idle — tekan Start")
