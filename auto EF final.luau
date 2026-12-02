--// Monster Hunt Auto Farm v27 (dari v26)
--// Perubahan v27:
--//  * BARU: deteksi halangan (raycast) antara karakter & target. Bila terhalang, bot mencari posisi tembak
--//    (di jarak min..maks dari target) yang tidak terhalang lalu pindah ke sana.
--//  * BARU: Skill 4: tekan "4" 1x -> tahan E (mengarah ke musuh) -> lepas -> tekan "1" -> lanjut spam E. Cooldown 14 dtk.
--//  * BARU: tombol ON/OFF untuk Skill 1 (spam E), Skill 4, dan Cari posisi tembak.
--//  * BARU: kolom "Tahan E skill 4 (dtk)" dan "Cooldown skill 4 (dtk)".
--// Riwayat v26 (perbaikan dari v25):
--// Perubahan v26:
--//  * BARU: sistem "Lepas tersangkut" bertingkat (geser+lompat -> mundur -> arah acak -> pathfinding -> teleport darurat ke titik aman).
--//  * BARU: menu "Tahan E (dtk)" untuk mengatur berapa lama tombol E ditahan.
--//  * BARU: menu bisa di-scroll (ScrollingFrame), header + tombol START/STOP tetap terlihat.
--//  * BARU: saat di-minimize, tombol START/STOP dan status tetap tampil.
--//  * BARU: 4 area terlarang tambahan (552,107,-177), (769,109,8), (833,111,4), (734, 97, -9).
--//  * Perbaikan: tombol E ikut dilepas saat STOP / respawn / tutup, koneksi event dibersihkan saat GUI ditutup.

local Players = game:GetService("Players")
local VIM = game:GetService("VirtualInputManager")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")
local lp = Players.LocalPlayer

pcall(function()
    for _, p in ipairs({ (gethui and gethui()) or game:GetService("CoreGui"), lp:WaitForChild("PlayerGui") }) do
        local old = p:FindFirstChild("PatchHoundBot")
        if old then old:Destroy() end
    end
end)
pcall(function() RunService:UnbindFromRenderStep("PHCamLock") end)

----------------------------------------------------------------
-- KONFIGURASI
----------------------------------------------------------------
local SAFE_POS = Vector3.new(518, 125, -82)
local FARM_POINTS = {
    Vector3.new(668, 100, -23),
    Vector3.new(527, 113, -119),
    Vector3.new(839, 111, 39),
}
local patrolIdx = 1

local TARGETS = {
    { name = "Critter Goblin",     on = true },
    { name = "Buckethead Goblin",  on = true },
    { name = "Scarecrow Goblin",   on = true },
}
local function targetKeys()
    local t = {}
    for _, x in ipairs(TARGETS) do
        if x.on then table.insert(t, x.name:lower()) end
    end
    return t
end

local AVOID = { "barrel champion" }
local AVOID_ON = true
local EXCLUDE = { "biker cow" } -- dianggap tidak ada (pet dll)

local FORBIDDEN = {
    Vector3.new(835, 110, -6),
    Vector3.new(777, 110, -3),
    Vector3.new(715, 125, -159),
    -- tambahan v26
    Vector3.new(552, 107, -177),
    Vector3.new(769, 109, 8),
    Vector3.new(833, 111, 4),
}

local DEFAULTS = {
    range = 500,    -- jarak maks pencarian monster
    eint = 3,       -- jarak waktu antar klik E (detik)
    ehold = 2.5,   -- lama tombol E ditahan (detik)
    kmin = 30,      -- lebih dekat dari ini -> mundur
    kmax = 55,      -- lebih jauh dari ini -> mendekat
    avoid = 40,     -- jarak aman dari Barrel Champion
    hplow = 400, hpok = 800,
    mpstop = 42, mpfull = 100,
    maxy = 129,     -- monster di atas Y ini tidak ditargetkan
    tall = 8,       -- monster lebih tinggi dari player sebanyak ini = tak terjangkau
    ban = 35,       -- radius area larangan (0 = nonaktif)
    wall = 5, turn = 0.8,
    esc = 3,        -- diam (padahal ingin bergerak) selama ini -> lepas tersangkut (detik)
    hold4 = 0.5,    -- lama tombol E ditahan untuk skill 4 (detik)
    cd4 = 9,        -- cooldown skill 4 (detik)
}

----------------------------------------------------------------
-- STATE
----------------------------------------------------------------
local running, session, recovering = false, 0, false
local held = {}
local boxes = {}
local statusLabel, hpLabel, mpLabel
local gui
local conns = {}
local camFocus, aimPart = nil, nil
local skill1Char = nil
local lastE = -1e9
local lastEHp = nil
local mode = 1 -- 1 VIM, 2 KEYPRESS, 3 MOVETO
local MODE_NAMES = { "VIM", "KEYPRESS", "MOVETO" }
local hpSrc = 1 -- 1 AUTO, 2 HUMANOID, 3 GUI, 4 ATTR
local SRC_NAMES = { "AUTO", "HUMANOID", "GUI", "ATTR" }
local curHp, curMax = nil, nil
local curMp, curMpMax = nil, nil
local mpLow, mpName = false, ""
local detour = { ang = 0, untilT = 0 }
local lastPos, lastPosT = nil, 0
local stuckCount, jumpUntil = 0, 0
local pathState = { wps = nil, idx = 1, untilT = 0 }
local lastPathT = 0
local sideBias = 1
local progT, progD = 0, nil
local backoffUntil = 0
local ignored = {}
local curTarget = nil
local castFails = 0
local approachT = nil
local faceDir, faceT = nil, 0
local camLook = nil
local charAddedT = os.clock() - 10
local hl = nil

-- lepas tersangkut
local ESC_ON, ESC_TP = true, true
local esc = { level = 0, untilT = 0, lastT = -1e9, act = nil, dir = nil, jump = false, target = nil }
local wdPos, wdT = nil, 0
local moveIntentT = 0
local lastDriveDir = nil

-- skill & posisi tembak
local SKILL1_ON, SKILL4_ON, LOS_ON = true, true, true
local lastS4 = -1e9
local losSpot, losSpotUntil, losBlockedT, losNextSearch = nil, 0, nil, 0
local losChk = { t = 0, ok = true, m = nil }

local VK = {
    [Enum.KeyCode.W] = 0x57, [Enum.KeyCode.A] = 0x41,
    [Enum.KeyCode.S] = 0x53, [Enum.KeyCode.D] = 0x44,
    [Enum.KeyCode.One] = 0x31, [Enum.KeyCode.Four] = 0x34, [Enum.KeyCode.E] = 0x45, [Enum.KeyCode.Space] = 0x20,
}

local function num(k)
    local b = boxes[k]
    local v = b and tonumber(b.Text)
    return (v and v >= 0) and v or DEFAULTS[k]
end

local function setStatus(t)
    if statusLabel then statusLabel.Text = "Status: " .. t end
end

local function setFace(dir) faceDir, faceT = dir, os.clock() end

----------------------------------------------------------------
-- BACA HP
----------------------------------------------------------------
local guiLabel, lastGuiScan = nil, 0

local function parseHP(text)
    text = text:gsub("<[^>]+>", ""):gsub(",", "")
    local a, b = text:match("(%d+%.?%d*)%s*/%s*(%d+%.?%d*)")
    if a then return tonumber(a), tonumber(b) end
end

local function readGui()
    if guiLabel and guiLabel.Parent then
        local a, b = parseHP(guiLabel.Text)
        if a then return a, b end
    end
    guiLabel = nil
    if os.clock() - lastGuiScan < 2 then return end
    lastGuiScan = os.clock()
    local pg = lp:FindFirstChild("PlayerGui")
    if not pg then return end
    local best, bestScore
    for _, o in ipairs(pg:GetDescendants()) do
        if (o:IsA("TextLabel") or o:IsA("TextButton")) and o.Visible and o.Text ~= ""
            and not (gui and o:IsDescendantOf(gui)) then
            local pos = o.AbsolutePosition
            if pos.X < 500 and pos.Y < 300 then
                local a, b = parseHP(o.Text)
                if a and b and b > 0 and a <= b then
                    local score = pos.X + pos.Y
                    local n = (o.Name .. (o.Parent and o.Parent.Name or "")):lower()
                    if n:find("health") or n:find("hp") then score -= 1000 end
                    if not bestScore or score < bestScore then best, bestScore = o, score end
                end
            end
        end
    end
    if best then
        guiLabel = best
        return parseHP(best.Text)
    end
end

local HP_NAMES = { "Health", "HP", "CurrentHealth", "hp", "health", "Hp" }
local MAX_NAMES = { "MaxHealth", "MaxHP", "maxHealth", "MaxHp", "maxHp", "maxhp" }

local function getNum(h, n)
    local v = h:GetAttribute(n)
    if type(v) ~= "number" then
        local ch = h:FindFirstChild(n)
        if ch and (ch:IsA("NumberValue") or ch:IsA("IntValue")) then v = ch.Value end
    end
    return type(v) == "number" and v or nil
end

local function holders()
    local c = lp.Character
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    return { c, hum, lp, lp:FindFirstChild("leaderstats"), lp:FindFirstChild("Data") }
end

local function readAttr()
    for _, h in ipairs(holders()) do
        if h then
            for _, n in ipairs(HP_NAMES) do
                local v = getNum(h, n)
                if v then
                    local mx
                    for _, mn in ipairs(MAX_NAMES) do
                        mx = getNum(h, mn)
                        if mx then break end
                    end
                    return v, mx
                end
            end
        end
    end
end

local function readHum()
    local c = lp.Character
    local h = c and c:FindFirstChildOfClass("Humanoid")
    if h then return h.Health, h.MaxHealth end
end

local function readHP()
    if hpSrc == 2 then return readHum() end
    if hpSrc == 3 then return readGui() end
    if hpSrc == 4 then return readAttr() end
    local a, b = readGui()
    if a then return a, b end
    a, b = readAttr()
    if a then return a, b end
    return readHum()
end

local function lowHp()
    local low = num("hplow")
    return curHp ~= nil and curHp < low and (curMax == nil or curMax > low)
end

local function okTarget()
    local t = math.max(num("hpok"), num("hplow") + 1)
    if curMax and curMax < t then t = curMax end
    return t
end

----------------------------------------------------------------
-- BACA MP
----------------------------------------------------------------
local mpObj, lastMpScan = nil, 0
local MP_ATTR = { "MP", "Mana", "Energy", "CurrentMana", "CurrentMP", "mp", "mana", "energy", "Mp" }
local MPMAX_ATTR = { "MaxMP", "MaxMana", "MaxEnergy", "maxMp", "maxMP", "maxMana", "maxmp" }

local function mpHint(o)
    local n = o.Name:lower()
    local p = o.Parent
    if p then
        n = n .. " " .. p.Name:lower()
        if p.Parent then n = n .. " " .. p.Parent.Name:lower() end
    end
    return n:find("mp", 1, true) or n:find("mana", 1, true) or n:find("energy", 1, true)
end

local function parseMP(o)
    local a, b = parseHP(o.Text)
    if a then return a, b end
    local clean = o.Text:gsub("<[^>]+>", ""):gsub(",", "")
    local n = clean:match("^%s*(%d+%.?%d*)%s*$")
    if n and mpHint(o) then return tonumber(n), nil end
end

local function readMpGui()
    if mpObj and mpObj.Parent then
        local a, b = parseMP(mpObj)
        if a then return a, b end
    end
    mpObj = nil
    if os.clock() - lastMpScan < 2 then return end
    lastMpScan = os.clock()
    local pg = lp:FindFirstChild("PlayerGui")
    if not pg then return end
    local bestHint, bestHintScore, bestOther, bestOtherScore
    for _, o in ipairs(pg:GetDescendants()) do
        if (o:IsA("TextLabel") or o:IsA("TextButton")) and o.Visible and o.Text ~= ""
            and o ~= guiLabel and not (gui and o:IsDescendantOf(gui)) then
            local pos = o.AbsolutePosition
            if pos.X < 500 and pos.Y < 300 then
                local a, b = parseMP(o)
                if a then
                    local score = pos.X + pos.Y
                    if mpHint(o) then
                        if not bestHintScore or score < bestHintScore then bestHint, bestHintScore = o, score end
                    elseif b and b > 0 and a <= b then
                        if not bestOtherScore or score < bestOtherScore then bestOther, bestOtherScore = o, score end
                    end
                end
            end
        end
    end
    local best = bestHint or bestOther
    if best then
        mpObj = best
        mpName = best.Name
        return parseMP(best)
    end
end

local function readMpAttr()
    for _, h in ipairs(holders()) do
        if h then
            for _, n in ipairs(MP_ATTR) do
                local v = getNum(h, n)
                if v then
                    local mx
                    for _, mn in ipairs(MPMAX_ATTR) do
                        mx = getNum(h, mn)
                        if mx then break end
                    end
                    mpName = n
                    return v, mx
                end
            end
        end
    end
end

local function readMP()
    local a, b = readMpGui()
    if a then return a, b end
    return readMpAttr()
end

task.spawn(function()
    while true do
        if gui and not gui.Parent then break end
        pcall(function()
            local hp, mx = readHP()
            if hp then
                curHp, curMax = hp, mx
                if running and lowHp() then recovering = true end
                if hpLabel then
                    local txt = string.format("HP %d%s [%s]", hp, mx and ("/" .. math.floor(mx)) or "", SRC_NAMES[hpSrc])
                    if mx and mx <= num("hplow") then txt = txt .. " (MaxHP<=batas!)" end
                    hpLabel.Text = txt
                end
            else
                curHp, curMax = nil, nil
                if hpLabel then hpLabel.Text = "HP tidak terbaca [" .. SRC_NAMES[hpSrc] .. "]" end
            end

            local mp, mmx = readMP()
            if mp then
                curMp, curMpMax = mp, mmx
                local resume = num("mpfull")
                if mmx and mmx < resume then resume = mmx end
                if mp < num("mpstop") then
                    mpLow = true
                elseif mpLow and mp >= resume - 0.5 then
                    mpLow = false
                end
                if mpLabel then
                    mpLabel.Text = string.format("MP %d%s [%s]%s", mp, mmx and ("/" .. math.floor(mmx)) or "",
                        mpName, mpLow and " pulih (skill off)" or "")
                end
            else
                curMp, curMpMax = nil, nil
                mpLow = false
                if mpLabel then mpLabel.Text = "MP tidak terbaca (batas MP nonaktif)" end
            end
        end)
        task.wait(0.1)
    end
end)

----------------------------------------------------------------
-- INPUT
----------------------------------------------------------------
local function press(key, state)
    if mode == 2 and keypress and keyrelease and VK[key] then
        if state then keypress(VK[key]) else keyrelease(VK[key]) end
    else
        VIM:SendKeyEvent(state, key, false, game)
    end
end

local function screenCenter()
    local cam = workspace.CurrentCamera
    local v = cam and cam.ViewportSize or Vector2.new(960, 540)
    return v.X / 2, v.Y / 2
end

local function moveMouseCenter()
    local x, y = screenCenter()
    if mode == 2 and mousemoveabs then
        pcall(mousemoveabs, x, y)
    else
        VIM:SendMouseMoveEvent(x, y, game)
    end
end

local function setKey(key, state)
    if held[key] == state then return end
    held[key] = state
    press(key, state)
end

local function releaseOne()
    -- pengaman: pastikan tombol 1 / E tidak tersangkut
    press(Enum.KeyCode.One, false)
    press(Enum.KeyCode.Four, false)
    press(Enum.KeyCode.E, false)
end

local function releaseMove()
    for _, k in ipairs({ Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Space }) do
        if held[k] then setKey(k, false) end
    end
    local c = lp.Character
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if hum and mode == 3 then hum:Move(Vector3.zero) end
end

local function resetEsc()
    esc.act, esc.untilT, esc.level = nil, 0, 0
    wdPos = nil
end

local function releaseAll()
    camFocus, aimPart, faceDir = nil, nil, nil
    releaseMove()
    lastPos = nil
    detour.untilT = 0
    wdPos = nil
    esc.act, esc.untilT = nil, 0
    losSpot, losBlockedT = nil, nil
end

----------------------------------------------------------------
-- KARAKTER
----------------------------------------------------------------
local function getChar()
    local c = lp.Character
    if not c then return end
    local h = c:FindFirstChildOfClass("Humanoid")
    local r = c:FindFirstChild("HumanoidRootPart")
    if h and r and h.Health > 0 then return c, h, r end
end

----------------------------------------------------------------
-- DETEKSI MONSTER
----------------------------------------------------------------
local function mobPart(m)
    return m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
end

local function nameMatches(m, list)
    local n = m.Name:lower()
    local h = m:FindFirstChildOfClass("Humanoid")
    local dn = h and h.DisplayName:lower() or ""
    for _, key in ipairs(list) do
        if n:find(key, 1, true) or dn:find(key, 1, true) then return true end
    end
    return false
end

local cache = { t = 0, hounds = {}, avoid = {}, excluded = {} }

local function inExcluded(inst)
    local cur = inst
    while cur and cur ~= workspace and cur ~= game do
        if cur:IsA("Model") and nameMatches(cur, EXCLUDE) then return true end
        cur = cur.Parent
    end
    return false
end

local function scan(age)
    age = age or 0.5
    if os.clock() - cache.t < age then return cache end
    cache.t = os.clock()
    local hounds, avoid, seen, excluded, exSeen = {}, {}, {}, {}, {}
    local keys = targetKeys()

    local function addEx(m)
        if m and not exSeen[m] then
            exSeen[m] = true
            table.insert(excluded, m)
        end
    end

    local function add(list, m)
        if seen[m] then return end
        if inExcluded(m) then addEx(m) return end
        local h = m:FindFirstChildOfClass("Humanoid")
        local p = mobPart(m)
        if p and (not h or h.Health > 0) then
            seen[m] = true
            table.insert(list, { m = m, p = p })
        end
    end

    for _, o in ipairs(workspace:GetDescendants()) do
        if o:IsA("Model") then
            if not Players:GetPlayerFromCharacter(o) then
                if nameMatches(o, EXCLUDE) then
                    addEx(o)
                elseif nameMatches(o, keys) then
                    add(hounds, o)
                elseif AVOID_ON and nameMatches(o, AVOID) then
                    add(avoid, o)
                end
            end
        elseif o:IsA("TextLabel") and o.Text ~= "" then
            local t = o.Text:lower()
            local isEx = false
            for _, key in ipairs(EXCLUDE) do
                if t:find(key, 1, true) then isEx = true break end
            end
            if isEx then
                addEx(o:FindFirstAncestorOfClass("Model"))
            else
                local list
                for _, key in ipairs(keys) do
                    if t:find(key, 1, true) then list = hounds break end
                end
                if not list and AVOID_ON then
                    for _, key in ipairs(AVOID) do
                        if t:find(key, 1, true) then list = avoid break end
                    end
                end
                if list then
                    local m = o:FindFirstAncestorOfClass("Model")
                    if m and m:FindFirstChildOfClass("Humanoid") and not Players:GetPlayerFromCharacter(m) then
                        add(list, m)
                    end
                end
            end
        end
    end

    cache.hounds, cache.avoid, cache.excluded = hounds, avoid, excluded
    return cache
end

local function nearest(list, pos)
    local best, bestD
    for _, e in ipairs(list) do
        if e.p and e.p.Parent then
            local d = (e.p.Position - pos).Magnitude
            if not bestD or d < bestD then best, bestD = e, d end
        end
    end
    return best, bestD
end

local function flatDist(a, b)
    return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function flatUnit(v)
    local f = Vector3.new(v.X, 0, v.Z)
    return f.Magnitude > 0.01 and f.Unit or nil
end

----------------------------------------------------------------
-- AREA LARANGAN
----------------------------------------------------------------
local function inForbidden(pos, extra)
    if num("ban") <= 0 then return false end
    local r = num("ban") + (extra or 0)
    for _, z in ipairs(FORBIDDEN) do
        if flatDist(pos, z) < r then return true end
    end
    return false
end

local function applyZone(root, dir)
    local r = num("ban")
    if r <= 0 then return dir end
    local pos = root.Position
    for _ = 1, 2 do
        for _, z in ipairs(FORBIDDEN) do
            local off = Vector3.new(pos.X - z.X, 0, pos.Z - z.Z)
            local d = off.Magnitude
            local buf = r + 10
            if d < buf then
                local out = d > 0.1 and off / d or Vector3.new(1, 0, 0)
                if dir:Dot(out) < 0.3 then
                    local tan = Vector3.new(-out.Z, 0, out.X)
                    if tan:Dot(dir) < 0 then tan = -tan end
                    local k = math.clamp((buf - d) / 10, 0, 1) * 1.5
                    if d < r then k = 2 end
                    local nd = tan + out * k
                    if nd.Magnitude > 0.01 then dir = nd.Unit end
                end
            end
        end
    end
    return dir
end

----------------------------------------------------------------
-- PEMILIHAN TARGET (HANYA 1)
----------------------------------------------------------------
local function mobAlive(m)
    if not (m and m.Parent) then return false end
    local h = m:FindFirstChildOfClass("Humanoid")
    return not h or h.Health > 0
end

local function mobBlocked(m, p, root)
    local t = ignored[m]
    if t and t > os.clock() then return true end
    if inForbidden(p.Position, 8) then return true end
    if p.Position.Y > num("maxy") then return true end
    return p.Position.Y - root.Position.Y > num("tall")
end

local function candList(root)
    local c = scan()
    local list = {}
    local rangeMax = num("range")
    for _, e in ipairs(c.hounds) do
        if e.p.Parent and mobAlive(e.m) and not mobBlocked(e.m, e.p, root) then
            local d = (e.p.Position - root.Position).Magnitude
            if d < rangeMax then
                local safe = true
                for _, a in ipairs(c.avoid) do
                    if a.p.Parent and (a.p.Position - e.p.Position).Magnitude < num("avoid") then
                        safe = false
                        break
                    end
                end
                if safe then table.insert(list, { m = e.m, p = e.p, d = d }) end
            end
        end
    end
    table.sort(list, function(x, y) return x.d < y.d end)
    return list
end

local function setHighlight(m)
    if hl and hl.Adornee == m then return end
    if hl then pcall(function() hl:Destroy() end) hl = nil end
    if m and gui then
        pcall(function()
            hl = Instance.new("Highlight")
            hl.Adornee = m
            hl.FillColor = Color3.fromRGB(255, 0, 0)
            hl.OutlineColor = Color3.fromRGB(255, 70, 70)
            hl.FillTransparency = 0.45
            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            hl.Parent = gui
        end)
    end
end

local function ignoreMob(m, secs)
    if not m then return end
    ignored[m] = os.clock() + (secs or 25)
    if curTarget == m then curTarget = nil end
    losSpot, losBlockedT = nil, nil
    setHighlight(nil)
end

-- target lama dipertahankan sampai MATI / diabaikan; baru cari yang terdekat setelah itu
local function pickTarget(root)
    local now = os.clock()
    for m, t in pairs(ignored) do
        if t <= now or not m.Parent then ignored[m] = nil end
    end
    if curTarget then
        local p = mobAlive(curTarget) and mobPart(curTarget)
        if p and not mobBlocked(curTarget, p, root) then
            return curTarget
        end
        curTarget = nil
        setHighlight(nil)
    end
    local list = candList(root)
    if list[1] then
        curTarget = list[1].m
        castFails, approachT, lastEHp = 0, nil, nil
        losSpot, losBlockedT = nil, nil
        setHighlight(curTarget)
    end
    return curTarget
end

local function threatened(root)
    if not AVOID_ON then return nil end
    local a, d = nearest(scan().avoid, root.Position)
    if a and d < num("avoid") then return a end
end

----------------------------------------------------------------
-- KAMERA
----------------------------------------------------------------
RunService:BindToRenderStep("PHCamLock", Enum.RenderPriority.Camera.Value + 1, function()
    local cam = workspace.CurrentCamera
    if not cam then return end
    if running and not recovering then
        if aimPart and aimPart.Parent then
            cam.CFrame = CFrame.lookAt(cam.CFrame.Position, aimPart.Position)
            camLook = flatUnit(cam.CFrame.LookVector)
            return
        end
        if camFocus and camFocus.Parent then
            cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, camFocus.Position), 0.3)
            camLook = flatUnit(cam.CFrame.LookVector)
            return
        end
    end
    if running and faceDir and os.clock() - faceT < 0.3 then
        local tgt = flatUnit(faceDir)
        if tgt then
            local lv = cam.CFrame.LookVector
            camLook = camLook or flatUnit(lv) or tgt
            local nl = camLook:Lerp(tgt, 0.2)
            camLook = nl.Magnitude > 0.05 and nl.Unit or tgt
            local y = lv.Y
            local hor = math.sqrt(math.max(0, 1 - y * y))
            local pos = cam.CFrame.Position
            cam.CFrame = CFrame.lookAt(pos, pos + camLook * hor + Vector3.new(0, y, 0))
            return
        end
    end
    camLook = nil
end)

----------------------------------------------------------------
-- NAVIGASI
----------------------------------------------------------------
local function rotY(v, deg)
    local r = math.rad(deg)
    local c, s = math.cos(r), math.sin(r)
    return Vector3.new(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
end

local function rayParams()
    local ignore = {}
    if lp.Character then table.insert(ignore, lp.Character) end
    for _, pl in ipairs(Players:GetPlayers()) do
        if pl.Character then table.insert(ignore, pl.Character) end
    end
    local c = scan()
    for _, e in ipairs(c.hounds) do table.insert(ignore, e.m) end
    for _, e in ipairs(c.avoid) do table.insert(ignore, e.m) end
    for _, m in ipairs(c.excluded) do table.insert(ignore, m) end
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances = ignore
    return rp
end

local function solid(inst)
    return inst:IsA("Terrain") or inst.CanCollide
end

local function blocked(root, dir, rp)
    local dist = num("wall")
    for _, h in ipairs({ 0, -1.5 }) do
        local origin = root.Position + Vector3.new(0, h, 0)
        local res = workspace:Raycast(origin, dir * dist, rp)
        local n = 0
        while res and not solid(res.Instance) and n < 4 do
            local f = rp.FilterDescendantsInstances
            table.insert(f, res.Instance)
            rp.FilterDescendantsInstances = f
            res = workspace:Raycast(origin, dir * dist, rp)
            n += 1
        end
        if res and solid(res.Instance) then return true end
    end
    return false
end

local function navDir(root, desired)
    local now = os.clock()
    local rp = rayParams()
    local commit = math.max(num("turn"), 1.2)

    if now < detour.untilT then
        local d = rotY(desired, detour.ang)
        if not blocked(root, d, rp) then return d, true end
        detour.untilT = 0
    end
    if not blocked(root, desired, rp) then return desired, false end

    local sb = sideBias
    for _, a in ipairs({ 45 * sb, -45 * sb, 90 * sb, -90 * sb, 135 * sb, -135 * sb, 180 }) do
        local d = rotY(desired, a)
        if not blocked(root, d, rp) then
            detour.ang = a
            detour.untilT = now + commit
            return d, true
        end
    end
    detour.ang, detour.untilT = 180, now + commit
    return rotY(desired, 180), true
end

local function checkStuck(root, hum)
    local now = os.clock()
    local flatPos = Vector3.new(root.Position.X, 0, root.Position.Z)
    if not lastPos then
        lastPos, lastPosT = flatPos, now
    elseif now - lastPosT >= 0.5 then
        if (flatPos - lastPos).Magnitude < 0.7 then
            stuckCount += 1
            if stuckCount % 2 == 0 then sideBias = -sideBias end
            detour.ang = 90 * sideBias
            detour.untilT = now + math.max(num("turn"), 1.2)
            jumpUntil = now + 1.0
        end
        lastPos, lastPosT = flatPos, now
    end
    if hum and now < jumpUntil then hum.Jump = true end
end

local function resetNav()
    stuckCount, jumpUntil = 0, 0
    progD, backoffUntil = nil, 0
    pathState.wps = nil
    lastPos = nil
    detour.untilT = 0
end

local function computePath(root, target)
    lastPathT = os.clock()
    local ok, path = pcall(function()
        local p = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
        p:ComputeAsync(root.Position, target)
        return p
    end)
    if ok and path and path.Status == Enum.PathStatus.Success then
        pathState.wps = path:GetWaypoints()
        pathState.idx = 2
        pathState.untilT = os.clock() + 8
        return true
    end
    return false
end

----------------------------------------------------------------
-- GERAK
----------------------------------------------------------------
local function steer(dir, noFace)
    if not noFace then setFace(dir) end
    local cf = workspace.CurrentCamera.CFrame
    local look = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
    local right = Vector3.new(cf.RightVector.X, 0, cf.RightVector.Z)
    look = look.Magnitude > 0 and look.Unit or Vector3.new(0, 0, -1)
    right = right.Magnitude > 0 and right.Unit or Vector3.new(1, 0, 0)
    local f, r = dir:Dot(look), dir:Dot(right)
    local function axis(key, v)
        local on = held[key]
        setKey(key, (on and v > 0.18) or (not on and v > 0.4))
    end
    axis(Enum.KeyCode.W, f)
    axis(Enum.KeyCode.S, -f)
    axis(Enum.KeyCode.D, r)
    axis(Enum.KeyCode.A, -r)
end

-- jalankan arah (sudah final) sesuai mode input
local function drive(hum, root, d, noFace)
    lastDriveDir = d
    moveIntentT = os.clock()
    if mode == 3 then
        if not noFace then setFace(d) end
        hum:MoveTo(root.Position + d * 12)
    else
        steer(d, noFace)
    end
end

local function moveDir(hum, root, dir, noFace)
    checkStuck(root, hum)
    local d = navDir(root, dir)
    d = applyZone(root, d)
    drive(hum, root, d, noFace)
end

local function moveAway(hum, root, fromPos, noFace)
    local away = Vector3.new(root.Position.X - fromPos.X, 0, root.Position.Z - fromPos.Z)
    away = away.Magnitude > 0.1 and away.Unit or Vector3.new(1, 0, 0)
    moveDir(hum, root, away, noFace)
end

-- satu langkah menuju target (hindari tembok, lompat, pathfinding cadangan)
local function stepToward(hum, root, target, noFace)
    local diff = target - root.Position
    local flat = Vector3.new(diff.X, 0, diff.Z)
    if flat.Magnitude < 0.01 then return false end
    local now = os.clock()

    checkStuck(root, hum)

    local dNow = flat.Magnitude
    if not progD or now - progT >= 1.5 then
        if progD and progD - dNow < 3 then
            stuckCount += 1
            jumpUntil = now + 1.0
            detour.untilT = 0
            if stuckCount % 2 == 0 then sideBias = -sideBias end
            local pathOk = false
            if now - lastPathT > 2 then pathOk = computePath(root, target) end
            if not pathOk and stuckCount >= 3 then
                backoffUntil = now + 0.7
            end
        end
        progD, progT = dNow, now
    end

    if now < backoffUntil then
        local bd = applyZone(root, rotY(-flat.Unit, 50 * sideBias))
        hum.Jump = true
        drive(hum, root, bd, true)
        return true
    end

    local dir, turning
    if pathState.wps and now < pathState.untilT then
        local wp = pathState.wps[pathState.idx]
        while wp and flatDist(wp.Position, root.Position) < 4 do
            pathState.idx += 1
            wp = pathState.wps[pathState.idx]
        end
        if wp then
            if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
            dir = flatUnit(wp.Position - root.Position)
            turning = true
        else
            pathState.wps = nil
        end
    else
        pathState.wps = nil
    end

    if dir then
        drive(hum, root, applyZone(root, dir), noFace)
    else
        dir = flat.Unit
        local d, t = navDir(root, dir)
        turning = t
        drive(hum, root, applyZone(root, d), noFace)
    end
    return turning or false
end

----------------------------------------------------------------
-- POSISI TEMBAK: deteksi halangan antara karakter dan target
-- Halangan = Terrain atau part CanCollide dengan ukuran >= 3 studs (part kecil diabaikan).
----------------------------------------------------------------
local function blocksShot(inst)
    if inst:IsA("Terrain") then return true end
    return inst.CanCollide and inst.Size.Magnitude >= 3
end

-- true bila garis from -> to tidak terhalang
local function rayClear(from, to, rp)
    local diff = to - from
    local dist = diff.Magnitude
    if dist < 3 then return true end
    local vec = diff.Unit * (dist - 1.5)
    local res = workspace:Raycast(from, vec, rp)
    local n = 0
    while res and not blocksShot(res.Instance) and n < 8 do
        local f = rp.FilterDescendantsInstances
        table.insert(f, res.Instance)
        rp.FilterDescendantsInstances = f
        res = workspace:Raycast(from, vec, rp)
        n += 1
    end
    return not (res and blocksShot(res.Instance))
end

local function hasClearShot(root, p)
    if not LOS_ON then return true end
    local now = os.clock()
    if losChk.m == p and now - losChk.t < 0.2 then return losChk.ok end
    local ok = rayClear(root.Position, p.Position, rayParams())
    losChk.t, losChk.ok, losChk.m = now, ok, p
    return ok
end

-- cari titik di sekeliling target (jarak antara "Jarak min" dan "Jarak maks") yang punya garis tembak bebas
local function findShotSpot(root, p)
    local rp = rayParams()
    local tpos = p.Position
    local kmin, kmax = num("kmin"), num("kmax")
    local radii = { (kmin + kmax) / 2 }
    if kmax - kmin >= 8 then
        table.insert(radii, kmin + 3)
        table.insert(radii, kmax - 3)
    end
    local c = scan()
    local best, bestD
    for _, r in ipairs(radii) do
        for i = 0, 15 do
            local a = i * (math.pi / 8)
            local x, z = tpos.X + math.cos(a) * r, tpos.Z + math.sin(a) * r
            if not inForbidden(Vector3.new(x, 0, z), 6) then
                local g = workspace:Raycast(Vector3.new(x, root.Position.Y + 15, z), Vector3.new(0, -60, 0), rp)
                if g and blocksShot(g.Instance) then
                    local pos = g.Position + Vector3.new(0, 3, 0)
                    local safe = math.abs(pos.Y - root.Position.Y) < 25
                    if safe and AVOID_ON then
                        for _, av in ipairs(c.avoid) do
                            if av.p.Parent and (av.p.Position - pos).Magnitude < num("avoid") then
                                safe = false
                                break
                            end
                        end
                    end
                    if safe and rayClear(pos, tpos, rp) then
                        local d = flatDist(pos, root.Position)
                        if not bestD or d < bestD then best, bestD = pos, d end
                    end
                end
            end
        end
    end
    return best
end

----------------------------------------------------------------
-- LEPAS TERSANGKUT (bertingkat)
-- Dipicu bila bot ingin bergerak tapi hampir tidak berpindah selama "Lepas tersangkut (dtk)".
-- Level 1: geser samping + lompat
-- Level 2: mundur + lompat
-- Level 3: arah acak + lompat
-- Level 4: pathfinding ke titik patroli
-- Level 5: teleport darurat ke titik aman (jika diaktifkan) lalu ulang dari level 1
----------------------------------------------------------------
local function startEscape(hum, root, now)
    esc.level += 1
    esc.lastT = now
    wdPos = nil
    releaseMove()
    resetNav()
    aimPart = nil

    local base = flatUnit(lastDriveDir or root.CFrame.LookVector) or Vector3.new(0, 0, -1)
    local side = (esc.level % 2 == 0) and -1 or 1
    local lvl = esc.level

    if lvl == 1 then
        esc.act, esc.dir, esc.jump = "dir", rotY(base, 90 * side), true
        esc.untilT = now + 1.2
        setStatus("tersangkut: geser + lompat")
    elseif lvl == 2 then
        esc.act, esc.dir, esc.jump = "dir", rotY(base, 180), true
        esc.untilT = now + 1.5
        setStatus("tersangkut: mundur + lompat")
    elseif lvl == 3 then
        esc.act, esc.dir, esc.jump = "dir", rotY(base, math.random(120, 240)), true
        esc.untilT = now + 2
        setStatus("tersangkut: arah acak")
    elseif lvl == 4 then
        esc.act = "path"
        esc.target = FARM_POINTS[patrolIdx]
        computePath(root, esc.target)
        esc.untilT = now + 4
        setStatus("tersangkut: cari jalur lain")
    else
        if curTarget then ignoreMob(curTarget, 30) end
        if ESC_TP then
            pcall(function()
                root.AssemblyLinearVelocity = Vector3.zero
                root.CFrame = CFrame.new(SAFE_POS + Vector3.new(0, 5, 0))
            end)
            esc.act, esc.untilT = "wait", now + 0.6
            esc.level = 0
            setStatus("tersangkut: teleport ke titik aman")
        else
            esc.act, esc.dir, esc.jump = "dir", rotY(base, math.random(90, 270)), true
            esc.untilT = now + 3
            esc.level = 2
            setStatus("tersangkut: arah acak (lama)")
        end
    end
end

local function escapeStep(hum, root)
    local now = os.clock()

    if now < esc.untilT then
        aimPart = nil
        if esc.act == "path" then
            if esc.target then stepToward(hum, root, esc.target, true) end
        elseif esc.act == "dir" and esc.dir then
            if esc.jump then hum.Jump = true end
            drive(hum, root, applyZone(root, esc.dir), true)
        else
            releaseMove()
        end
        return true
    end

    if esc.act then -- aksi lepas baru selesai
        esc.act = nil
        wdPos = nil
        releaseMove()
        resetNav()
    end

    if not ESC_ON or now - moveIntentT > 0.4 then
        wdPos = nil
        if now - esc.lastT > 10 then esc.level = 0 end
        return false
    end

    local fp = Vector3.new(root.Position.X, 0, root.Position.Z)
    if not wdPos then wdPos, wdT = fp, now return false end
    if (fp - wdPos).Magnitude > 2.5 then wdPos, wdT = fp, now return false end
    if now - wdT < math.max(num("esc"), 1) then return false end

    startEscape(hum, root, now)
    return true
end

----------------------------------------------------------------
-- SKILL: "1" sekali per karakter, lalu klik/tahan E tiap "Jeda E" detik
----------------------------------------------------------------
local function tapKey(key)
    press(key, true)
    task.wait(0.06)
    press(key, false)
end

local function releaseFocus()
    for _, b in pairs(boxes) do pcall(function() b:ReleaseFocus() end) end
end

local function castE(mob)
    local p = mobPart(mob)
    if not p then return false end
    releaseMove()
    camFocus = nil
    aimPart = p
    moveMouseCenter()
    task.wait(0.12) -- beri waktu kamera menghadap monster
    if not running or not mobAlive(mob) then return false end
    moveMouseCenter()

    local hold = math.clamp(num("ehold"), 0.03, 15)
    press(Enum.KeyCode.E, true)
    local t0 = os.clock()
    while running and os.clock() - t0 < hold do
        task.wait(0.03)
    end
    press(Enum.KeyCode.E, false)

    lastE = os.clock()
    lastPos = nil
    return true
end

-- Skill 4: tekan "4" 1x -> tahan E (membidik musuh) selama "Tahan E skill 4" -> lepas -> tekan "1" (ganti skill)
local function castSkill4(mob)
    local p = mobPart(mob)
    if not p then return false end
    releaseMove()
    camFocus = nil
    aimPart = p
    moveMouseCenter()
    task.wait(0.12) -- kamera menghadap monster
    if not running then return false end

    tapKey(Enum.KeyCode.Four)
    lastS4 = os.clock()
    task.wait(0.25)

    if running and mobAlive(mob) then
        moveMouseCenter()
        local hold = math.clamp(num("hold4"), 0.05, 15)
        press(Enum.KeyCode.E, true)
        local t0 = os.clock()
        while running and os.clock() - t0 < hold do
            task.wait(0.03)
        end
        press(Enum.KeyCode.E, false) -- lepas = skill 4 dilepaskan
        lastS4 = os.clock()          -- cooldown dihitung dari saat dilepas
    end

    task.wait(0.3)
    if running and SKILL1_ON then
        tapKey(Enum.KeyCode.One)     -- kembali ke skill 1
        task.wait(0.25)
    end
    lastPos = nil
    return true
end

----------------------------------------------------------------
-- LOOP UTAMA
----------------------------------------------------------------
local function mainStep()
    local char, hum, root = getChar()
    if not root then
        releaseAll()
        resetNav()
        curTarget = nil
        setHighlight(nil)
        setStatus("menunggu karakter...")
        return
    end
    if os.clock() - charAddedT < 1.5 then return end

    -- klik "1" SEKALI per karakter (saat START dan setelah respawn)
    if skill1Char ~= char then
        releaseFocus()
        releaseMove()
        if SKILL1_ON then
            setStatus("klik 1 (aktifkan skill)")
            tapKey(Enum.KeyCode.One)
            skill1Char = char
            task.wait(0.4)
        else
            skill1Char = char
        end
        return
    end

    -- lepas tersangkut
    if escapeStep(hum, root) then return end

    -- pemulihan HP
    if lowHp() then recovering = true end
    if recovering then
        if not curHp or curHp >= okTarget() then
            recovering = false
            resetNav()
        else
            camFocus, aimPart = nil, nil
            setStatus("HP rendah, pulih di titik aman")
            if flatDist(root.Position, SAFE_POS) > 6 then
                stepToward(hum, root, SAFE_POS)
            else
                releaseMove()
            end
            return
        end
    end

    -- hindari Barrel Champion
    local th = threatened(root)
    if th then
        local tp = mobPart(th)
        if tp then
            camFocus, aimPart = nil, nil
            setStatus("menghindari Barrel Champion")
            moveAway(hum, root, tp.Position)
            return
        end
    end

    local mob = pickTarget(root)
    if mob then
        local p = mobPart(mob)
        if not p then ignoreMob(mob, 25) return end
        local d = flatDist(p.Position, root.Position)
        camFocus = p

        -- sedang menuju posisi tembak yang tidak terhalang
        if losSpot then
            if os.clock() > losSpotUntil or flatDist(losSpot, root.Position) < 4 then
                losSpot = nil
            else
                aimPart = nil
                setStatus("pindah ke posisi tembak")
                stepToward(hum, root, losSpot, true)
                return
            end
        end

        if d < num("kmin") then
            approachT = nil
            aimPart = nil
            setStatus(string.format("jaga jarak (%.0f)", d))
            moveAway(hum, root, p.Position, true)
        elseif d > num("kmax") then
            aimPart = nil
            approachT = approachT or os.clock()
            if os.clock() - approachT > 15 then
                ignoreMob(mob, 25) -- tak terjangkau
                approachT = nil
                resetNav()
                return
            end
            setStatus(string.format("mendekat (%.0f)", d))
            stepToward(hum, root, p.Position, true)
        else
            approachT = nil
            if mpLow then
                aimPart = nil
                releaseMove()
                setStatus("MP pulih, tunggu...")
            else
                -- deteksi halangan: skill tidak akan kena bila ada tembok/objek di antara
                if not hasClearShot(root, p) then
                    aimPart = nil
                    releaseMove()
                    local now = os.clock()
                    losBlockedT = losBlockedT or now
                    if now - losBlockedT > 15 then
                        ignoreMob(mob, 25) -- terlalu lama terhalang
                        return
                    end
                    if now >= losNextSearch then
                        local spot = findShotSpot(root, p)
                        if spot then
                            losSpot, losSpotUntil = spot, now + 6
                            setStatus("terhalang, pindah posisi tembak")
                        else
                            losNextSearch = now + 1
                            setStatus("terhalang, belum ada posisi tembak")
                        end
                    else
                        setStatus("terhalang, mencari posisi...")
                    end
                    return
                end
                losBlockedT = nil

                aimPart = p -- tengah layar tetap menghadap monster
                releaseMove()
                local nowT = os.clock()
                if SKILL4_ON and nowT - lastS4 >= num("cd4") then
                    setStatus("skill 4: tahan E")
                    castSkill4(mob)
                elseif SKILL1_ON then
                    local wait_ = num("eint") - (nowT - lastE)
                    if wait_ > 0 then
                        setStatus(string.format("klik E lagi %.1f dtk", wait_))
                    else
                        setStatus("klik E (skill 1)")
                        local h = mob:FindFirstChildOfClass("Humanoid")
                        if h and lastEHp then
                            if h.Health >= lastEHp - 0.5 then
                                castFails += 1
                                if castFails >= 4 then ignoreMob(mob, 25) return end
                            else
                                castFails = 0
                            end
                        end
                        lastEHp = h and h.Health or nil
                        castE(mob)
                    end
                elseif SKILL4_ON then
                    setStatus(string.format("skill 4 cooldown %.0f dtk", num("cd4") - (nowT - lastS4)))
                else
                    setStatus("semua skill OFF")
                end
            end
        end
        return
    end

    -- tidak ada target: patroli
    camFocus, aimPart = nil, nil
    local fp = FARM_POINTS[patrolIdx]
    if flatDist(fp, root.Position) < 12 then
        patrolIdx = patrolIdx % #FARM_POINTS + 1
        fp = FARM_POINTS[patrolIdx]
        resetNav()
    end
    setStatus("patroli titik " .. patrolIdx)
    stepToward(hum, root, fp)
end

task.spawn(function()
    while true do
        if gui and not gui.Parent then break end
        task.wait(0.05)
        if running then
            local ok, err = pcall(mainStep)
            if not ok then
                warn("[MonsterHunt] " .. tostring(err))
                releaseAll()
                task.wait(0.5)
            end
        end
    end
    releaseAll()
    releaseOne()
end)

----------------------------------------------------------------
-- RESPAWN
----------------------------------------------------------------
table.insert(conns, lp.CharacterAdded:Connect(function()
    charAddedT = os.clock()
    releaseAll()
    releaseOne()
    resetNav()
    resetEsc()
    curTarget = nil
    recovering = false
    castFails, approachT = 0, nil
    setHighlight(nil)
    table.clear(held)
end))

----------------------------------------------------------------
-- GUI
----------------------------------------------------------------
local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end

gui = Instance.new("ScreenGui")
gui.Name = "PatchHoundBot"
gui.ResetOnSpawn = false
pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = lp:WaitForChild("PlayerGui") end

local HEADER_H = 80   -- tinggi bagian tetap (judul + START/STOP + status)
local BODY_H = 330    -- tinggi area scroll

local frame = mk("Frame", {
    Size = UDim2.new(0, 250, 0, HEADER_H + BODY_H + 6), Position = UDim2.new(0, 20, 0, 80),
    BackgroundColor3 = Color3.fromRGB(25, 25, 30), BorderSizePixel = 0, Active = true,
    ClipsDescendants = true,
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, frame)

local title = mk("TextLabel", {
    Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = Color3.fromRGB(45, 45, 55), BorderSizePixel = 0,
    Text = "  Monster Hunt v27", TextColor3 = Color3.new(1, 1, 1),
    Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
}, frame)
mk("UICorner", { CornerRadius = UDim.new(0, 8) }, title)

-- drag
do
    local dragging, dragStart, startPos
    table.insert(conns, title.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging, dragStart, startPos = true, i.Position, frame.Position
        end
    end))
    table.insert(conns, UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end))
    table.insert(conns, UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

-- area scroll
local body = mk("ScrollingFrame", {
    Size = UDim2.new(1, 0, 0, BODY_H), Position = UDim2.new(0, 0, 0, HEADER_H),
    BackgroundTransparency = 1, BorderSizePixel = 0,
    ScrollBarThickness = 5, ScrollBarImageColor3 = Color3.fromRGB(120, 120, 140),
    ScrollingDirection = Enum.ScrollingDirection.Y,
    CanvasSize = UDim2.new(0, 0, 0, 600),
}, frame)

local function label(y, txt, parent)
    return mk("TextLabel", {
        Size = UDim2.new(1, -18, 0, 16), Position = UDim2.new(0, 6, 0, y), BackgroundTransparency = 1,
        Text = txt, TextColor3 = Color3.fromRGB(220, 220, 220), Font = Enum.Font.Gotham, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent or body)
end

local function button(y, txt, x, w, color, parent)
    return mk("TextButton", {
        Size = UDim2.new(0, w, 0, 24), Position = UDim2.new(0, x, 0, y),
        BackgroundColor3 = color or Color3.fromRGB(60, 60, 75), BorderSizePixel = 0,
        Text = txt, TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 12,
    }, parent or body)
end

-- bagian tetap: START/STOP + status (tetap terlihat saat minimize)
local startBtn = button(30, "START", 6, 238, Color3.fromRGB(40, 150, 70), frame)
statusLabel = label(58, "Status: berhenti", frame)
statusLabel.Size = UDim2.new(1, -12, 0, 16)

-- isi area scroll
hpLabel = label(2, "HP -")
mpLabel = label(18, "MP -")

startBtn.MouseButton1Click:Connect(function()
    running = not running
    session += 1
    releaseFocus()
    if running then
        startBtn.Text = "STOP"
        startBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
        recovering = false
        skill1Char = nil -- klik "1" sekali saat START
        lastE = -1e9
        lastS4 = -1e9
        losSpot, losBlockedT, losNextSearch = nil, nil, 0
        resetNav()
        resetEsc()
        castFails, approachT, lastEHp = 0, nil, nil
        setStatus("berjalan")
    else
        startBtn.Text = "START"
        startBtn.BackgroundColor3 = Color3.fromRGB(40, 150, 70)
        releaseAll()
        releaseOne()
        setHighlight(nil)
        curTarget = nil
        setStatus("berhenti")
    end
end)

local ty = 42

-- toggle target
for _, t in ipairs(TARGETS) do
    local b = button(ty, "", 6, 232)
    local function refresh()
        b.Text = (t.on and "[ON]  " or "[OFF] ") .. t.name
        b.BackgroundColor3 = t.on and Color3.fromRGB(50, 90, 140) or Color3.fromRGB(70, 70, 80)
    end
    refresh()
    b.MouseButton1Click:Connect(function()
        t.on = not t.on
        cache.t = 0
        curTarget = nil
        refresh()
    end)
    ty += 27
end

local function toggleBtn(text, get, set)
    local b = button(ty, "", 6, 232)
    local function refresh()
        local on = get()
        b.Text = (on and "[ON]  " or "[OFF] ") .. text
        b.BackgroundColor3 = on and Color3.fromRGB(50, 90, 140) or Color3.fromRGB(70, 70, 80)
    end
    refresh()
    b.MouseButton1Click:Connect(function()
        set(not get())
        cache.t = 0
        refresh()
    end)
    ty += 27
    return b
end

toggleBtn("Hindari Barrel Champion", function() return AVOID_ON end, function(v) AVOID_ON = v end)
toggleBtn("Lepas tersangkut", function() return ESC_ON end, function(v) ESC_ON = v resetEsc() end)
toggleBtn("Teleport darurat (lv.5)", function() return ESC_TP end, function(v) ESC_TP = v end)
toggleBtn("Skill 1 (spam E)", function() return SKILL1_ON end, function(v)
    SKILL1_ON = v
    if v then skill1Char = nil end -- tekan "1" lagi saat diaktifkan
end)
toggleBtn("Skill 4 (tahan E)", function() return SKILL4_ON end, function(v) SKILL4_ON = v end)
toggleBtn("Cari posisi tembak (halangan)", function() return LOS_ON end, function(v)
    LOS_ON = v
    losSpot, losBlockedT = nil, nil
end)

local modeBtn = button(ty, "Input: VIM", 6, 112)
modeBtn.MouseButton1Click:Connect(function()
    releaseAll()
    mode = mode % 3 + 1
    modeBtn.Text = "Input: " .. MODE_NAMES[mode]
end)
local srcBtn = button(ty, "HP: AUTO", 126, 112)
srcBtn.MouseButton1Click:Connect(function()
    hpSrc = hpSrc % 4 + 1
    guiLabel, lastGuiScan = nil, 0
    srcBtn.Text = "HP: " .. SRC_NAMES[hpSrc]
end)
ty += 30

-- kolom angka (2 per baris)
local FIELDS = {
    { "eint", "Jeda klik E (dtk)" }, { "ehold", "Tahan E (dtk)" },
    { "esc", "Lepas tersangkut (dtk)" }, { "hold4", "Tahan E skill 4 (dtk)" },
    { "cd4", "Cooldown skill 4 (dtk)" }, { "range", "Jarak cari" },
    { "kmin", "Jarak min" }, { "kmax", "Jarak maks" },
    { "avoid", "Jarak hindari" }, { "wall", "Jarak tembok" },
    { "hplow", "HP rendah" }, { "hpok", "HP pulih" },
    { "mpstop", "MP stop" }, { "mpfull", "MP lanjut" },
    { "maxy", "Y maks" }, { "tall", "Tinggi maks" },
    { "ban", "R. larang" },
}
for i, f in ipairs(FIELDS) do
    local col = (i - 1) % 2
    local x = 6 + col * 118
    mk("TextLabel", {
        Size = UDim2.new(0, 116, 0, 13), Position = UDim2.new(0, x, 0, ty), BackgroundTransparency = 1,
        Text = f[2], TextColor3 = Color3.fromRGB(180, 180, 190), Font = Enum.Font.Gotham, TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, body)
    local tb = mk("TextBox", {
        Size = UDim2.new(0, 110, 0, 20), Position = UDim2.new(0, x, 0, ty + 13),
        BackgroundColor3 = Color3.fromRGB(40, 40, 50), BorderSizePixel = 0,
        Text = tostring(DEFAULTS[f[1]]), TextColor3 = Color3.new(1, 1, 1),
        Font = Enum.Font.Gotham, TextSize = 12, ClearTextOnFocus = false,
    }, body)
    boxes[f[1]] = tb
    if col == 1 then ty += 36 end
end
if #FIELDS % 2 == 1 then ty += 36 end
body.CanvasSize = UDim2.new(0, 0, 0, ty + 8)

setStatus("berhenti")

local closeBtn = mk("TextButton", {
    Size = UDim2.new(0, 22, 0, 20), Position = UDim2.new(1, -26, 0, 3),
    BackgroundColor3 = Color3.fromRGB(190, 50, 50), BorderSizePixel = 0,
    Text = "X", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 12,
}, frame)
mk("UICorner", { CornerRadius = UDim.new(0, 5) }, closeBtn)
local minBtn = mk("TextButton", {
    Size = UDim2.new(0, 22, 0, 20), Position = UDim2.new(1, -52, 0, 3),
    BackgroundColor3 = Color3.fromRGB(90, 90, 110), BorderSizePixel = 0,
    Text = "-", TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 14,
}, frame)
mk("UICorner", { CornerRadius = UDim.new(0, 5) }, minBtn)

-- minimize: hanya sembunyikan area scroll; START/STOP + status tetap tampil
local minimized = false
minBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    body.Visible = not minimized
    frame.Size = minimized and UDim2.new(0, 250, 0, HEADER_H) or UDim2.new(0, 250, 0, HEADER_H + BODY_H + 6)
    minBtn.Text = minimized and "+" or "-"
end)

closeBtn.MouseButton1Click:Connect(function()
    running = false
    session += 1
    releaseAll()
    releaseOne()
    setHighlight(nil)
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    pcall(function() RunService:UnbindFromRenderStep("PHCamLock") end)
    gui:Destroy()
end)
