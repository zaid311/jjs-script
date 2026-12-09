-- Synvextia Hub II | Jujutsu Shenanigans

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")
local VirtualInputManager = game:GetService("VirtualInputManager")
local LocalPlayer = Players.LocalPlayer

local ALLOWED_PLACE_IDS = { [9391468976] = true }
if not ALLOWED_PLACE_IDS[game.PlaceId] then
    LocalPlayer:Kick("Synvextia: This script only supports Jujutsu Shenanigans.")
    return
end

local env = (getgenv and getgenv()) or _G
if type(env.SynvextiaJJS) == "table" and type(env.SynvextiaJJS.unload) == "function" then
    pcall(env.SynvextiaJJS.unload)
end
env.SynvextiaJJS = nil

local LIB_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"
local CACHE_FILE = "Synvextia/WindUI-cache.txt"

local function readCache()
    if type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
    local ok, data = pcall(function()
        if not isfile(CACHE_FILE) then return nil end
        return readfile(CACHE_FILE)
    end)
    if ok and type(data) == "string" and #data > 5000 then return data end
    return nil
end

local function writeCache(src)
    if type(writefile) ~= "function" then return end
    pcall(function()
        if type(isfolder) == "function" and not isfolder("Synvextia") then makefolder("Synvextia") end
        writefile(CACHE_FILE, src)
    end)
end

local source = readCache()
if not source then
    local fetched = pcall(function() source = game:HttpGet(LIB_URL) end)
    if not fetched or not source then
        warn("[Synvextia] Could not download WindUI.")
        return
    end
    writeCache(source)
end

local WindUI
do
    local fn = loadstring(source)
    if not fn then warn("[Synvextia] WindUI failed to compile."); return end
    local ok, lib = pcall(fn)
    if ok and lib then WindUI = lib end
    if not WindUI then warn("[Synvextia] WindUI failed to init."); return end
end

local CONFIG_FOLDER = "Synvextia"
local CONFIG_PATH = "Synvextia/JJS-config.json"
local MAX_REACH = 18
local AIM_MAX_DIST = 500
local AIM_HEIGHT = 2
local AIM_SMOOTH = 0.35
local BLACKFLASH_DIST = 4
local BLACKFLASH_BACK_DOT = -0.6
local PARKOUR_COOLDOWN = 0.35
local GREEN = Color3.fromRGB(34, 197, 94)
local SPEED_PRESETS = { {16, 50}, {32, 70}, {60, 90}, {100, 120} }
local STUN_STATES = { Enum.HumanoidStateType.Ragdoll, Enum.HumanoidStateType.FallingDown }
local BOOST_CLASSES = { ParticleEmitter = true, Trail = true, Beam = true }

local Flags, Registry, savedFlags, applied = {}, {}, {}, {}

local S = {
    movementTouched = false, presetIndex = 1,
    hitbox = { ctl = nil, original = nil, active = false, mode = nil },
    lastHitboxSize = nil, hitboxBox = nil,
    targetRing = nil, targetHighlight = nil, targetBox = nil,
    flyAttachment = nil, flyLV = nil, flyAO = nil, flyHumanoid = nil, flyRoot = nil,
    flySavedAutoRotate = nil, flySavedPlatformStand = nil,
    flyAnimateScript = nil, flyAnimateWasEnabled = nil, flyPoseMotors = {},
    shockedGui = nil, attackBusy = false, attackNext = 0,
    flyUp = false, flyDown = false, flyGui = nil, flyButtonsAuto = false,
    noclipChanged = {},
    godMode = { humanoid = nil, states = {}, platformStand = nil },
    parkour = { lastClimb = 0, climbing = false, climbUntil = 0, ledgeY = 0 },
    lastFlashCheck = 0, bannerHideAt = 0, bannerGui = nil, bannerLabel = nil,
    espEntries = {}, espNextUpdate = 0,
    rainbowHL = nil, rainbowHue = 0, rainbowNext = 0,
    fullbrightSaved = nil, fpsSaved = {}, fpsConn = nil, fpsShadow = nil,
    emoteByLabel = {}, emoteTrack = nil, emoteScanning = false, emoteDropdown = nil,
    serverPara = nil, dashPara = nil, targetPara = nil, keyPara = nil,
    serverNext = 0, targetNext = 0, sessionStart = os.clock(),
    gameName = "Unknown", profile = "Default", frameCount = 0, fpsShown = 0,
    theme = "Purple", binds = {}, bindLabelOf = {}, bindIdOf = {},
    pendingRebind = nil, selectedBindId = "Fly", resultsDropdown = nil, searchMap = {},
    playerDropdowns = {}, killSearchMap = {}, killDropdown = nil, themeDropdown = nil,
    fovActive = false, cameraFOVSaved = setmetatable({}, { __mode = "k" }),
    defaultFOV = (workspace.CurrentCamera and workspace.CurrentCamera.FieldOfView) or 70,
    defaultGravity = 196.2, afkConn = nil,
    kills = 0, killPara = nil,
    autoFarmActive = false, autoFarmNext = 0, autoFarmTarget = nil,
    dodgeActive = false,
    counterActive = false, counterNext = 0, counterThreat = nil,
}

local BIND_ACTIONS = {
    { id = "Fly", label = "Fly" },
    { id = "Noclip", label = "Noclip" },
    { id = "InfiniteJump", label = "Infinite Jump" },
    { id = "SpeedPreset", label = "Next Speed Preset" },
    { id = "TPBehind", label = "Teleport Behind Target" },
    { id = "Spectate", label = "Spectate Target" },
}
local DEFAULT_BINDS = { Fly = "F", Noclip = "N", InfiniteJump = "J", SpeedPreset = "H", TPBehind = "T", Spectate = "G" }
for k, v in pairs(DEFAULT_BINDS) do S.binds[k] = v end
for _, a in ipairs(BIND_ACTIONS) do
    S.bindLabelOf[a.id] = a.label
    S.bindIdOf[a.label] = a.id
end

local connections, cleanups = {}, {}
local function track(conn) table.insert(connections, conn) return conn end
local function onUnload(fn) table.insert(cleanups, fn) end

local function guiParent()
    if type(gethui) == "function" then
        local ok, ui = pcall(gethui)
        if ok and ui then return ui end
    end
    local ok, core = pcall(function() return game:GetService("CoreGui") end)
    if ok and core then return core end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local function notify(title, content, duration)
    if not WindUI then return end
    pcall(function() WindUI:Notify({ Title = title, Content = content, Duration = duration or 3 }) end)
end

local function copyText(text, label)
    if pcall(setclipboard, text) then notify("Copied", label .. " copied.", 2)
    else notify("Copy failed", "Clipboard is not available here.", 3) end
end

local stepFailed = {}
local function runStep(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then stepFailed[name] = nil
    elseif not stepFailed[name] then
        stepFailed[name] = true
        warn("[Synvextia] " .. name .. " failed: " .. tostring(err))
    end
end

local descCache = setmetatable({}, { __mode = "k" })
local function setDesc(obj, text)
    if not obj or descCache[obj] == text then return end
    descCache[obj] = text
    pcall(function() obj:SetDesc(text) end)
end

local THEMES = {
    { Name = "Purple",   Accent = Color3.fromRGB(168, 85, 247), Background = Color3.fromRGB(8, 9, 31),   Outline = Color3.fromRGB(113, 54, 201), Text = Color3.fromRGB(245, 239, 255), Placeholder = Color3.fromRGB(167, 139, 250), Button = Color3.fromRGB(84, 36, 154), Icon = Color3.fromRGB(192, 132, 252) },
    { Name = "Ocean",    Accent = Color3.fromRGB(34, 211, 238), Background = Color3.fromRGB(7, 22, 35),   Outline = Color3.fromRGB(14, 116, 144), Text = Color3.fromRGB(224, 247, 250), Placeholder = Color3.fromRGB(103, 232, 249), Button = Color3.fromRGB(14, 80, 105), Icon = Color3.fromRGB(103, 232, 249) },
    { Name = "Rose",     Accent = Color3.fromRGB(244, 114, 182), Background = Color3.fromRGB(35, 12, 27), Outline = Color3.fromRGB(157, 23, 77),  Text = Color3.fromRGB(255, 241, 247), Placeholder = Color3.fromRGB(249, 168, 212), Button = Color3.fromRGB(131, 24, 67),  Icon = Color3.fromRGB(251, 207, 232) },
    { Name = "Ember",    Accent = Color3.fromRGB(251, 146, 60), Background = Color3.fromRGB(30, 14, 8),   Outline = Color3.fromRGB(194, 65, 12),  Text = Color3.fromRGB(255, 244, 232), Placeholder = Color3.fromRGB(253, 186, 116), Button = Color3.fromRGB(154, 52, 18),  Icon = Color3.fromRGB(254, 215, 170) },
    { Name = "Emerald",  Accent = Color3.fromRGB(52, 211, 153), Background = Color3.fromRGB(6, 26, 20),   Outline = Color3.fromRGB(4, 120, 87),   Text = Color3.fromRGB(236, 253, 245), Placeholder = Color3.fromRGB(110, 231, 183), Button = Color3.fromRGB(6, 95, 70),   Icon = Color3.fromRGB(167, 243, 208) },
    { Name = "Midnight", Accent = Color3.fromRGB(148, 163, 184), Background = Color3.fromRGB(9, 9, 11),   Outline = Color3.fromRGB(51, 65, 85),   Text = Color3.fromRGB(241, 245, 249), Placeholder = Color3.fromRGB(148, 163, 184), Button = Color3.fromRGB(30, 41, 59),  Icon = Color3.fromRGB(203, 213, 225) },
    { Name = "Crimson",  Accent = Color3.fromRGB(220, 38, 38),  Background = Color3.fromRGB(30, 5, 5),    Outline = Color3.fromRGB(153, 27, 27),  Text = Color3.fromRGB(255, 255, 255), Placeholder = Color3.fromRGB(248, 113, 113), Button = Color3.fromRGB(127, 29, 29),  Icon = Color3.fromRGB(252, 165, 165) },
    { Name = "Gold",     Accent = Color3.fromRGB(250, 204, 21), Background = Color3.fromRGB(30, 25, 5),   Outline = Color3.fromRGB(202, 138, 4),  Text = Color3.fromRGB(255, 255, 255), Placeholder = Color3.fromRGB(253, 224, 71),  Button = Color3.fromRGB(161, 98, 7),   Icon = Color3.fromRGB(254, 240, 138) },
    { Name = "Toxic",    Accent = Color3.fromRGB(163, 230, 53), Background = Color3.fromRGB(15, 25, 5),   Outline = Color3.fromRGB(101, 163, 13), Text = Color3.fromRGB(255, 255, 255), Placeholder = Color3.fromRGB(190, 242, 100), Button = Color3.fromRGB(77, 124, 15),  Icon = Color3.fromRGB(217, 249, 157) },
    { Name = "Void",     Accent = Color3.fromRGB(139, 92, 246), Background = Color3.fromRGB(5, 5, 5),     Outline = Color3.fromRGB(91, 33, 182),  Text = Color3.fromRGB(255, 255, 255), Placeholder = Color3.fromRGB(167, 139, 250), Button = Color3.fromRGB(46, 16, 101),  Icon = Color3.fromRGB(196, 181, 253) },
    { Name = "Blood",    Accent = Color3.fromRGB(185, 28, 28),  Background = Color3.fromRGB(20, 0, 0),    Outline = Color3.fromRGB(127, 29, 29),  Text = Color3.fromRGB(255, 200, 200), Placeholder = Color3.fromRGB(239, 68, 68),   Button = Color3.fromRGB(69, 10, 10),   Icon = Color3.fromRGB(254, 202, 202) },
    { Name = "Arctic",   Accent = Color3.fromRGB(224, 242, 254), Background = Color3.fromRGB(15, 23, 42), Outline = Color3.fromRGB(56, 189, 248), Text = Color3.fromRGB(240, 249, 255), Placeholder = Color3.fromRGB(186, 230, 253), Button = Color3.fromRGB(12, 74, 110),  Icon = Color3.fromRGB(224, 242, 254) },
    { Name = "Rust",     Accent = Color3.fromRGB(194, 97, 46),  Background = Color3.fromRGB(26, 15, 10),  Outline = Color3.fromRGB(124, 62, 30),  Text = Color3.fromRGB(255, 236, 219), Placeholder = Color3.fromRGB(234, 160, 110), Button = Color3.fromRGB(96, 47, 22),   Icon = Color3.fromRGB(240, 190, 150) },
    { Name = "Sakura",   Accent = Color3.fromRGB(255, 179, 214), Background = Color3.fromRGB(38, 20, 30), Outline = Color3.fromRGB(190, 120, 160), Text = Color3.fromRGB(255, 245, 250), Placeholder = Color3.fromRGB(255, 205, 230), Button = Color3.fromRGB(140, 80, 115), Icon = Color3.fromRGB(255, 214, 235) },
    { Name = "Neon",     Accent = Color3.fromRGB(0, 255, 170),  Background = Color3.fromRGB(4, 8, 10),    Outline = Color3.fromRGB(0, 170, 115),  Text = Color3.fromRGB(230, 255, 246), Placeholder = Color3.fromRGB(120, 255, 205), Button = Color3.fromRGB(0, 110, 78),   Icon = Color3.fromRGB(140, 255, 215) },
    { Name = "Sand",     Accent = Color3.fromRGB(214, 190, 140), Background = Color3.fromRGB(32, 28, 22), Outline = Color3.fromRGB(150, 132, 96), Text = Color3.fromRGB(250, 245, 235), Placeholder = Color3.fromRGB(226, 210, 175), Button = Color3.fromRGB(110, 96, 70),  Icon = Color3.fromRGB(235, 222, 190) },
}

local THEME_NAMES = {}
for _, t in ipairs(THEMES) do
    WindUI:AddTheme(t)
    table.insert(THEME_NAMES, t.Name)
end
WindUI:SetTheme(S.theme)

local Window = WindUI:CreateWindow({
    Title = "Synvextia", Author = "Synvextia | Jujutsu Shenanigans",
    Icon = "crown", Theme = S.theme, Size = UDim2.fromOffset(550, 420),
})
onUnload(function() pcall(function() Window:Destroy() end) end)

local tabOrder = { "Dashboard", "Search", "Main", "Kill", "Fun", "Emotes", "Settings", "Info" }
local tabIcons = { Dashboard = "layout-dashboard", Search = "search", Main = "home", Kill = "skull", Fun = "sparkles", Emotes = "smile", Settings = "settings", Info = "info" }
local tabs, tabNameOf = {}, {}
for _, name in ipairs(tabOrder) do
    local t = Window:Tab({ Title = name, Icon = tabIcons[name] })
    tabs[name] = t; tabNameOf[t] = name
end

local function selectTab(name)
    local idx
    for i, n in ipairs(tabOrder) do if n == name then idx = i end end
    local ok = idx and pcall(function() Window:SelectTab(idx) end)
    if not ok and tabs[name] then pcall(function() tabs[name]:Select() end) end
end

local searchIndex, searchSeen = {}, {}
local function addSearch(title, tab)
    local tabName = tabNameOf[tab] or "Info"
    local key = title .. "|" .. tabName
    if searchSeen[key] then return end
    searchSeen[key] = true
    table.insert(searchIndex, { title = title, tab = tabName })
end

local function apply(o, value)
    if applied[o.name] ~= nil and applied[o.name] == value then Flags[o.name] = value return end
    applied[o.name] = value; Flags[o.name] = value
    if o.onChange then
        local ok, err = pcall(o.onChange, value)
        if not ok then warn("[Synvextia] " .. o.title .. " failed: " .. tostring(err)) end
    end
end

local function addToggle(tab, o)
    Flags[o.name] = o.default
    if o.saved then savedFlags[o.name] = true end
    local obj = tab:Toggle({ Title = o.title, Default = o.default, Callback = function(v) apply(o, v) end })
    Registry[o.name] = { kind = "toggle", set = function(v) if obj then pcall(obj.Set, obj, v) end apply(o, v) end }
    addSearch(o.title, tab)
    return obj
end

local function addSlider(tab, o)
    Flags[o.name] = o.default
    if o.saved then savedFlags[o.name] = true end
    local obj = tab:Slider({ Title = o.title, Value = { Min = o.min, Max = o.max, Default = o.default }, Step = o.step or 1, Callback = function(v) apply(o, v) end })
    Registry[o.name] = { kind = "slider", set = function(v) if obj then pcall(obj.Set, obj, v) end apply(o, v) end }
    addSearch(o.title, tab)
    return obj
end

local function addDropdown(tab, o)
    Flags[o.name] = o.default
    local obj = tab:Dropdown({ Title = o.title, Values = o.values, Value = o.default, Callback = function(v) apply(o, v) end })
    addSearch(o.title, tab)
    return obj
end

local function addButton(tab, title, icon, callback, skipSearch)
    tab:Button({ Title = title, Icon = icon, Callback = function()
        local ok, err = pcall(callback)
        if not ok then warn("[Synvextia] " .. title .. " failed: " .. tostring(err)); notify(title, "This failed. Check F9 for details.", 4) end
    end })
    if not skipSearch then addSearch(title, tab) end
end

local function addParagraph(tab, title, desc) return tab:Paragraph({ Title = title, Desc = desc }) end
local function section(tab, title) tab:Section({ Title = title }) end

local function getLocal()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    return char, hum, root
end

local function getRoot(plr)
    if not plr then return nil end
    local char = plr.Character
    if not char then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if hum and root and hum.Health > 0 then return root end
    return nil
end

local jumpApplied = false
local lastJumpDebounce = 0
local movementOriginal = setmetatable({}, { __mode = "k" })

local function applyMovement()
    local _, hum = getLocal()
    if not hum or hum.Health <= 0 then return end
    if not movementOriginal[hum] then
        movementOriginal[hum] = { WalkSpeed = hum.WalkSpeed, UseJumpPower = hum.UseJumpPower, JumpPower = hum.JumpPower, JumpHeight = hum.JumpHeight }
    end
    hum.WalkSpeed = Flags.WalkSpeed or 16
    if not hum.UseJumpPower then hum.UseJumpPower = true end
    local jumpPower = Flags.JumpPower or 50
    hum.JumpPower = jumpPower
    local gravity = math.max(workspace.Gravity, 1)
    local height = (jumpPower * jumpPower) / (2 * gravity)
    if math.abs(hum.JumpHeight - height) > 0.01 then hum.JumpHeight = height end
end

local function enforceMovement()
    if not S.movementTouched then return end
    local char, hum, root = getLocal()
    if not char or not hum or hum.Health <= 0 then return end
    applyMovement()
    local jumpPower = Flags.JumpPower or 50
    if jumpPower > 0 then
        if hum:GetState() == Enum.HumanoidStateType.Jumping then
            if not jumpApplied and root then
                jumpApplied = true
                local velocity = root.AssemblyLinearVelocity
                root.AssemblyLinearVelocity = Vector3.new(velocity.X, jumpPower, velocity.Z)
            end
        elseif hum.FloorMaterial ~= Enum.Material.Air then
            jumpApplied = false
        end
    end
end

local function setWalkSpeed() S.movementTouched = true; applyMovement() end
local function setJumpPower() S.movementTouched = true; applyMovement() end

local function restoreMovement()
    for hum, original in pairs(movementOriginal) do
        if hum and hum.Parent then
            pcall(function()
                hum.WalkSpeed = original.WalkSpeed
                hum.JumpPower = original.JumpPower
                hum.JumpHeight = original.JumpHeight
                hum.UseJumpPower = original.UseJumpPower
            end)
        end
    end
    movementOriginal = setmetatable({}, { __mode = "k" }); S.movementTouched = false
end

local function nextPreset()
    S.presetIndex = S.presetIndex % #SPEED_PRESETS + 1
    local p = SPEED_PRESETS[S.presetIndex]
    Registry.WalkSpeed.set(p[1]); Registry.JumpPower.set(p[2])
    notify("Speed", "Walk " .. p[1] .. ", jump " .. p[2], 2)
end

local function setGravity(v) workspace.Gravity = v end

local function getPlayerByName(name)
    if name == nil or name == "None" or name == "Nearest" then return nil end
    return Players:FindFirstChild(name)
end

local TARGET_COLORS = {
    Green = Color3.fromRGB(34, 197, 94), Red = Color3.fromRGB(239, 68, 68), Blue = Color3.fromRGB(59, 130, 246), Black = Color3.fromRGB(20, 20, 20),
    White = Color3.fromRGB(255, 255, 255), Yellow = Color3.fromRGB(250, 204, 21), Orange = Color3.fromRGB(249, 115, 22), Purple = Color3.fromRGB(168, 85, 247),
    Pink = Color3.fromRGB(236, 72, 153), Cyan = Color3.fromRGB(34, 211, 238), Magenta = Color3.fromRGB(217, 70, 239), Lime = Color3.fromRGB(132, 204, 22),
    Navy = Color3.fromRGB(30, 58, 138), Teal = Color3.fromRGB(13, 148, 136), Brown = Color3.fromRGB(146, 64, 14), Gray = Color3.fromRGB(156, 163, 175),
}

local function clearTargetMarker()
    if S.targetRing then pcall(function() S.targetRing:Destroy() end); S.targetRing = nil end
    if S.targetHighlight then pcall(function() S.targetHighlight:Destroy() end); S.targetHighlight = nil end
    if S.targetBox then pcall(function() S.targetBox:Destroy() end); S.targetBox = nil end
end

local function updateTargetMarker()
    if not Flags.ShowUsersHitbox then clearTargetMarker(); return end
    local plr = getPlayerByName(Flags.KillTarget)
    local root = getRoot(plr)
    local char = plr and plr.Character
    if not root or not char then clearTargetMarker(); return end
    local color = TARGET_COLORS[Flags.TargetOutlineColor or "Green"] or GREEN
    if not S.targetHighlight or S.targetHighlight.Parent ~= char then
        if S.targetHighlight then pcall(function() S.targetHighlight:Destroy() end) end
        local h = Instance.new("Highlight"); h.Name = "SynvextiaUserHighlight"; h.FillTransparency = 1; h.OutlineTransparency = 0; h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop; h.Adornee = char; h.Parent = guiParent()
        S.targetHighlight = h
    end
    S.targetHighlight.OutlineColor = color
    if not S.targetBox or S.targetBox.Adornee ~= root then
        if S.targetBox then pcall(function() S.targetBox:Destroy() end) end
        local box = Instance.new("BoxHandleAdornment"); box.Name = "SynvextiaUserHitbox"; box.Adornee = root; box.AlwaysOnTop = true; box.ZIndex = 10; box.Transparency = 0.72; box.Parent = guiParent()
        S.targetBox = box
    end
    S.targetBox.Size = root.Size + Vector3.new(0.25, 0.25, 0.25)
    S.targetBox.Color3 = color
    if not S.targetRing then
        local ring = Instance.new("Part"); ring.Name = "SynvextiaTargetCircle"; ring.Shape = Enum.PartType.Cylinder; ring.Size = Vector3.new(0.12, 5.5, 5.5); ring.Anchored = true; ring.CanCollide = false; ring.CanTouch = false; ring.CanQuery = false; ring.CastShadow = false; ring.Material = Enum.Material.Neon; ring.Transparency = 0.18; ring.Parent = workspace
        S.targetRing = ring
    end
    S.targetRing.Color = color
    S.targetRing.CFrame = CFrame.new(root.Position - Vector3.new(0, 2.7, 0)) * CFrame.Angles(0, 0, math.rad(90))
end

local KEY_FALLBACK = { One = 0x31, Two = 0x32, Three = 0x33, Four = 0x34, Five = 0x35, R = 0x52, F = 0x46, E = 0x45, Q = 0x51, Z = 0x5A, X = 0x58 }

local function sendKey(keyCode)
    local ok = pcall(function()
        VirtualInputManager:SendKeyEvent(true, keyCode, false, game)
        task.wait(0.045)
        VirtualInputManager:SendKeyEvent(false, keyCode, false, game)
    end)
    if ok then return end
    local down, up = env.keypress, env.keyrelease
    if type(down) == "function" and type(up) == "function" then
        local code = KEY_FALLBACK[keyCode.Name]
        if code then pcall(down, code); task.wait(0.045); pcall(up, code) end
    else
        warn("[Synvextia] No fallback input for key " .. keyCode.Name)
    end
end

local function sendM1()
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1920, 1080)
    local cx, cy = vp.X / 2, vp.Y / 2
    local ok = pcall(function()
        VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 0)
        task.wait(0.05)
        VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 0)
    end)
    if not ok and type(env.mouse1click) == "function" then pcall(env.mouse1click) end
end

local SKILL_KEYS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five }

local function attackStep()
    if S.attackBusy or not (Flags.AutoSkills or Flags.AutoM1 or Flags.AutoSpecial) then return end
    local now = os.clock()
    if now < S.attackNext then return end
    local target = getPlayerByName(Flags.KillTarget)
    local targetRoot = getRoot(target)
    local _, hum, myRoot = getLocal()
    if not targetRoot or not myRoot or not hum or hum.Health <= 0 then return end
    local delta = targetRoot.Position - myRoot.Position
    if delta.Magnitude > (Flags.AttackRange or 35) then return end
    S.attackBusy = true
    S.attackNext = now + (Flags.AttackDelay or 0.35)
    task.spawn(function()
        if Flags.AutoM1 then sendM1() end
        if Flags.AutoSkills then
            for _, key in ipairs(SKILL_KEYS) do
                if not Flags.AutoSkills then break end
                if not getRoot(getPlayerByName(Flags.KillTarget)) then break end
                sendKey(key); task.wait(0.07)
            end
        end
        if Flags.AutoSpecial then sendKey(Enum.KeyCode.R) end
        S.attackBusy = false
    end)
end

local function findNearest()
    local _, _, root = getLocal()
    if not root then return nil end
    local best, bestDist = nil, AIM_MAX_DIST
    for _, plr in ipairs(Players:GetPlayers()) do
        local r = plr ~= LocalPlayer and getRoot(plr)
        if r then
            local d = (r.Position - root.Position).Magnitude
            if d < bestDist then best, bestDist = plr, d end
        end
    end
    return best
end

local function resolveAimPlayer(name)
    if name == nil or name == "Nearest" then return findNearest() end
    return getPlayerByName(name)
end

local function aimUpdate()
    if not Flags.Aimlock then return end
    local camera = workspace.CurrentCamera
    local plr = resolveAimPlayer(Flags.AimTarget)
    local targetRoot = getRoot(plr)
    if not camera or not targetRoot then return end
    local lead = targetRoot.AssemblyLinearVelocity * 0.1
    local focus = targetRoot.Position + lead + Vector3.new(0, AIM_HEIGHT, 0)
    local offset = camera.CFrame.Position - focus
    if offset.Magnitude < 0.5 then
        local _, _, localRoot = getLocal()
        offset = localRoot and (localRoot.Position - focus) or -camera.CFrame.LookVector
    end
    if offset.Magnitude < 0.5 then offset = Vector3.new(0, 0, 1) end
    local zoom = math.clamp(tonumber(Flags.AimZoom) or 12, 5, 40)
    local desired = CFrame.lookAt(focus + offset.Unit * zoom, focus)
    camera.CFrame = camera.CFrame:Lerp(desired, math.clamp(AIM_SMOOTH, 0.05, 1))
    camera.Focus = CFrame.new(focus)
end

local function refreshPlayerDropdowns()
    local names = {}
    for _, plr in ipairs(Players:GetPlayers()) do if plr ~= LocalPlayer then table.insert(names, plr.Name) end end
    table.sort(names)
    for _, entry in ipairs(S.playerDropdowns) do
        local list = { entry.first }
        for _, n in ipairs(names) do table.insert(list, n) end
        pcall(function() entry.obj:Refresh(list, true) end)
        local current = Flags[entry.name]
        if current ~= entry.first and not table.find(names, current) then current = entry.first end
        Flags[entry.name] = current
        pcall(function() entry.obj:Select(current) end)
    end
end

local function filterPlayers(query)
    local q = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local labels, map = {}, {}
    if q == "" then labels = { "Type a name above" }
    else
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                if plr.Name:lower():find(q, 1, true) or plr.DisplayName:lower():find(q, 1, true) then
                    table.insert(labels, plr.Name); map[plr.Name] = plr.Name
                end
            end
        end
        if #labels == 0 then labels = { "No matches" } end
    end
    return labels, map
end

local function extendHitbox(v)
    local extra = Flags.HitboxSize or 5
    local function axis(a) return math.max(a, math.min(a + extra, MAX_REACH)) end
    return Vector3.new(axis(v.X), axis(v.Y), axis(v.Z))
end

local function removeHitboxBox()
    if S.hitboxBox then pcall(function() S.hitboxBox:Destroy() end); S.hitboxBox = nil end
end

local function buildHitboxBox(char, root)
    local part = Instance.new("Part")
    part.Name = "SynvextiaHitbox"; part.Anchored = false; part.CanCollide = false; part.CanQuery = false; part.CanTouch = false
    part.CastShadow = false; part.Massless = true; part.Material = Enum.Material.ForceField; part.Color = GREEN
    part.Transparency = 0.7; part.Size = Vector3.new(1, 1, 1); part.CFrame = root.CFrame; part.Parent = char
    local weld = Instance.new("WeldConstraint"); weld.Part0 = root; weld.Part1 = part; weld.Parent = part
    local outline = Instance.new("SelectionBox"); outline.Adornee = part; outline.Color3 = GREEN; outline.SurfaceColor3 = GREEN
    outline.SurfaceTransparency = 0.85; outline.LineThickness = 0.03; outline.Parent = part
    return part
end

local function refreshHitboxBox()
    local size = S.lastHitboxSize
    if not S.hitbox.active or not size or Flags.HitboxShow == false then removeHitboxBox(); return end
    local char, _, root = getLocal()
    if not char or not root then return end
    if not S.hitboxBox or S.hitboxBox.Parent ~= char then removeHitboxBox(); S.hitboxBox = buildHitboxBox(char, root) end
    S.hitboxBox.Size = Vector3.new(math.max(size.X, 0.2), math.max(size.Y, 0.2), math.max(size.Z, 0.2))
end

local function makeHitboxWrapper(original)
    return function(...)
        local args = table.pack(...)
        if S.hitbox.active then
            for i = 1, args.n do
                if typeof(args[i]) == "Vector3" then
                    args[i] = extendHitbox(args[i]); S.lastHitboxSize = args[i]; refreshHitboxBox(); break
                end
            end
        end
        return original(table.unpack(args, 1, args.n))
    end
end

local function getHitboxController()
    local knitFolder = ReplicatedStorage:FindFirstChild("Knit")
    local knitModule = knitFolder and knitFolder:FindFirstChild("Knit")
    if not knitModule then return nil end
    local okKnit, Knit = pcall(require, knitModule)
    if not okKnit or type(Knit) ~= "table" then return nil end
    local deadline = os.clock() + 5
    repeat
        local ok, ctl = pcall(Knit.GetController, "HitboxController")
        if ok and ctl then return ctl end
        task.wait(0.25)
    until os.clock() > deadline
    return nil
end

local hitboxGuard = false
local function setHitboxExtender(on)
    local hb = S.hitbox
    if hitboxGuard then return end
    if on then
        if hb.active then return end
        local ctl = getHitboxController()
        if not ctl then
            notify("Hitbox Extender", "Failed to load (Knit/HitboxController not found). Join a match and try again.", 5)
            hitboxGuard = true
            if Registry.HitboxExtender then Registry.HitboxExtender.set(false) end
            hitboxGuard = false
            return
        end
        local original = ctl.SphereHitbox
        local mode
        if type(original) == "function" then mode = "function"
        elseif typeof(original) == "Vector3" then mode = "value" end
        if not mode then
            notify("Hitbox Extender", "This hitbox format is not supported.", 4)
            hitboxGuard = true
            if Registry.HitboxExtender then Registry.HitboxExtender.set(false) end
            hitboxGuard = false
            return
        end
        hb.ctl, hb.original, hb.mode = ctl, original, mode
        if mode == "function" then ctl.SphereHitbox = makeHitboxWrapper(original)
        else ctl.SphereHitbox = extendHitbox(original); S.lastHitboxSize = ctl.SphereHitbox end
        hb.active = true; refreshHitboxBox()
    else
        if not hb.active then return end
        hb.active = false
        if hb.ctl then pcall(function() hb.ctl.SphereHitbox = hb.original end) end
        hb.ctl, hb.original, hb.mode = nil, nil, nil; S.lastHitboxSize = nil; removeHitboxBox()
    end
end

local function onHitboxSizeChange()
    local hb = S.hitbox
    if not hb.active then return end
    if hb.mode == "value" and hb.ctl then
        hb.ctl.SphereHitbox = extendHitbox(hb.original); S.lastHitboxSize = hb.ctl.SphereHitbox
    end
    refreshHitboxBox()
end

local function findFarmTarget(range)
    local _, _, myRoot = getLocal()
    if not myRoot then return nil end
    local best, bestDist = nil, range
    local enemies = workspace:FindFirstChild("Enemies")
    if enemies then
        for _, m in ipairs(enemies:GetChildren()) do
            local hum = m:FindFirstChildOfClass("Humanoid")
            local hrp = m:FindFirstChild("HumanoidRootPart")
            if hum and hrp and hum.Health > 0 then
                local d = (hrp.Position - myRoot.Position).Magnitude
                if d < bestDist then best, bestDist = m, d end
            end
        end
    end
    if not best then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                local r = getRoot(plr)
                if r then
                    local d = (r.Position - myRoot.Position).Magnitude
                    if d < bestDist then best, bestDist = plr.Character, d end
                end
            end
        end
    end
    return best
end

local function autoFarmStep()
    if not Flags.AutoFarm then return end
    local now = os.clock()
    if now < S.autoFarmNext then return end
    S.autoFarmNext = now + (Flags.FarmDelay or 0.25)
    local _, hum, myRoot = getLocal()
    if not hum or hum.Health <= 0 or not myRoot then return end
    local target = findFarmTarget(Flags.FarmRange or 200)
    if not target then return end
    local hrp = target:FindFirstChild("HumanoidRootPart")
    local thum = target:FindFirstChildOfClass("Humanoid")
    if not hrp or not thum or thum.Health <= 0 then return end
    local dist = (hrp.Position - myRoot.Position).Magnitude
    if dist > (Flags.FarmAttackRange or 8) then
        myRoot.CFrame = hrp.CFrame * CFrame.new(0, 0, 3.5)
        myRoot.AssemblyLinearVelocity = Vector3.zero
    else
        myRoot.CFrame = CFrame.lookAt(myRoot.Position, Vector3.new(hrp.Position.X, myRoot.Position.Y, hrp.Position.Z))
        sendM1()
    end
end

local function makeFlyButton(parent, text, order, onHold)
    local b = Instance.new("TextButton"); b.Size = UDim2.fromOffset(76, 54); b.LayoutOrder = order
    b.BackgroundColor3 = Color3.fromRGB(30, 30, 40); b.BackgroundTransparency = 0.18; b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold; b.TextSize = 14; b.Text = text; b.Active = true; b.AutoButtonColor = true; b.Parent = parent
    local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = b
    local heldInput
    b.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        heldInput = input; onHold(true)
        input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End and heldInput == input then heldInput = nil; onHold(false) end end)
    end)
    b.InputEnded:Connect(function(input) if heldInput == input then heldInput = nil; onHold(false) end end)
    b.MouseLeave:Connect(function() if heldInput and heldInput.UserInputType == Enum.UserInputType.MouseButton1 then heldInput = nil; onHold(false) end end)
    return b
end

local function setFlyButtons(on)
    if not on then
        if S.flyGui then pcall(function() S.flyGui:Destroy() end); S.flyGui = nil end
        S.flyUp, S.flyDown = false, false; return
    end
    if S.flyGui then return end
    local gui = Instance.new("ScreenGui"); gui.Name = "SynvextiaFlyButtons"; gui.ResetOnSpawn = false; gui.DisplayOrder = 50; gui.Parent = guiParent()
    local holder = Instance.new("Frame"); holder.Name = "Holder"; holder.BackgroundTransparency = 1; holder.Size = UDim2.fromOffset(76, 124); holder.Position = UDim2.new(1, -90, 0.58, -62); holder.Parent = gui
    local layout = Instance.new("UIListLayout"); layout.Padding = UDim.new(0, 8); layout.SortOrder = Enum.SortOrder.LayoutOrder; layout.Parent = holder
    makeFlyButton(holder, "UP", 1, function(down) S.flyUp = down end)
    makeFlyButton(holder, "DOWN", 2, function(down) S.flyDown = down end)
    S.flyGui = gui
end

local function stopFlyPhysics()
    if S.flyLV then pcall(function() S.flyLV:Destroy() end); S.flyLV = nil end
    if S.flyAO then pcall(function() S.flyAO:Destroy() end); S.flyAO = nil end
    if S.flyAttachment then pcall(function() S.flyAttachment:Destroy() end); S.flyAttachment = nil end
    local hum = S.flyHumanoid
    if hum then
        pcall(function()
            hum.PlatformStand = S.flySavedPlatformStand == true
            if S.flySavedAutoRotate ~= nil then hum.AutoRotate = S.flySavedAutoRotate end
        end)
        if hum.Parent and hum.Health > 0 and hum:GetState() == Enum.HumanoidStateType.Physics then
            pcall(function() hum:ChangeState(Enum.HumanoidStateType.GettingUp) end)
        end
    end
    for _, entry in ipairs(S.flyPoseMotors) do
        local motor = entry.motor
        if motor and motor.Parent then pcall(function() motor.Transform = entry.transform end) end
    end
    S.flyPoseMotors = {}
    if S.flyAnimateScript then pcall(function() S.flyAnimateScript.Disabled = not (S.flyAnimateWasEnabled == true) end) end
    S.flyAnimateScript = nil; S.flyAnimateWasEnabled = nil; S.flyHumanoid, S.flyRoot = nil, nil; S.flyUp, S.flyDown = false, false
end

local function flyStep()
    if not Flags.Fly then return end
    local char, hum, root = getLocal()
    if not char or not hum or not root or hum.Health <= 0 then stopFlyPhysics(); return end
    if not S.flyLV or S.flyLV.Parent ~= root then
        stopFlyPhysics(); S.flyHumanoid, S.flyRoot = hum, root
        S.flySavedAutoRotate = hum.AutoRotate; S.flySavedPlatformStand = hum.PlatformStand
        hum.AutoRotate = false; hum.PlatformStand = true; S.flyPoseMotors = {}
        for _, item in ipairs(char:GetDescendants()) do
            if item:IsA("Motor6D") then table.insert(S.flyPoseMotors, { motor = item, transform = item.Transform }) end
        end
        local animate = char:FindFirstChild("Animate")
        if animate and (animate:IsA("LocalScript") or animate:IsA("Script")) then
            S.flyAnimateScript = animate; S.flyAnimateWasEnabled = not animate.Disabled; animate.Disabled = true
        end
        for _, animTrack in ipairs(hum:GetPlayingAnimationTracks()) do pcall(function() animTrack:Stop(0) end) end
        local attachment = Instance.new("Attachment"); attachment.Name = "SynvextiaFlyAttachment"; attachment.Parent = root; S.flyAttachment = attachment
        local lv = Instance.new("LinearVelocity"); lv.Name = "SynvextiaFlyVelocity"; lv.Attachment0 = attachment; lv.MaxForce = 1e9
        lv.VectorVelocity = Vector3.zero; lv.RelativeTo = Enum.ActuatorRelativeTo.World; lv.Parent = root; S.flyLV = lv
        local ao = Instance.new("AlignOrientation"); ao.Name = "SynvextiaFlyOrientation"; ao.Attachment0 = attachment; ao.MaxTorque = 1e9
        ao.Responsiveness = 40; ao.Mode = Enum.OrientationAlignmentMode.OneAttachment; ao.CFrame = root.CFrame; ao.Parent = root; S.flyAO = ao
    end
    for _, entry in ipairs(S.flyPoseMotors) do
        local motor = entry.motor
        if motor and motor.Parent then pcall(function() motor.Transform = entry.transform end) end
    end
    local camera = workspace.CurrentCamera
    local look = camera and camera.CFrame.LookVector or root.CFrame.LookVector
    local right = camera and camera.CFrame.RightVector or root.CFrame.RightVector
    local forwardFlat = Vector3.new(look.X, 0, look.Z)
    local rightFlat = Vector3.new(right.X, 0, right.Z)
    if forwardFlat.Magnitude > 0.001 then forwardFlat = forwardFlat.Unit end
    if rightFlat.Magnitude > 0.001 then rightFlat = rightFlat.Unit end
    local move = Vector3.zero
    local typing = UserInputService:GetFocusedTextBox() ~= nil
    if not typing then
        if UserInputService:IsKeyDown(Enum.KeyCode.W) then move += forwardFlat end
        if UserInputService:IsKeyDown(Enum.KeyCode.S) then move -= forwardFlat end
        if UserInputService:IsKeyDown(Enum.KeyCode.D) then move += rightFlat end
        if UserInputService:IsKeyDown(Enum.KeyCode.A) then move -= rightFlat end
    end
    if move.Magnitude < 0.05 then
        local md = hum.MoveDirection
        move = Vector3.new(md.X, 0, md.Z)
    end
    if move.Magnitude > 1 then move = move.Unit end
    local up, down = S.flyUp, S.flyDown
    if not typing then
        up = up or UserInputService:IsKeyDown(Enum.KeyCode.Q)
        down = down or UserInputService:IsKeyDown(Enum.KeyCode.E)
    end
    local vertical = (up and 1 or 0) - (down and 1 or 0)
    local speed = math.clamp(tonumber(Flags.FlySpeed) or 50, 10, 300)
    S.flyLV.VectorVelocity = move * speed + Vector3.new(0, vertical * speed, 0)
    local face = Vector3.new(look.X, 0, look.Z)
    if face.Magnitude > 0.01 then
        S.flyAO.CFrame = CFrame.lookAt(root.Position, root.Position + face.Unit)
    end
end

local function setFly(on)
    if on then
        if UserInputService.TouchEnabled and not S.flyGui then S.flyButtonsAuto = true; setFlyButtons(true) end
    else
        stopFlyPhysics()
        if S.flyButtonsAuto then S.flyButtonsAuto = false; setFlyButtons(false) end
    end
end

local function setShocked(on)
    if S.shockedGui then pcall(function() S.shockedGui:Destroy() end); S.shockedGui = nil end
    if not on then return end
    local char = LocalPlayer.Character
    local head = char and char:FindFirstChild("Head")
    if not head then return end
    local gui = Instance.new("BillboardGui"); gui.Name = "SynvextiaShockedEffect"; gui.Adornee = head; gui.AlwaysOnTop = true
    gui.Size = UDim2.fromOffset(92, 92); gui.StudsOffset = Vector3.new(0, 0.15, 0.65); gui.Parent = guiParent()
    local circle = Instance.new("Frame"); circle.AnchorPoint = Vector2.new(0.5, 0.5); circle.Position = UDim2.fromScale(0.5, 0.5)
    circle.Size = UDim2.fromOffset(70, 70); circle.BackgroundColor3 = Color3.fromRGB(255, 214, 10); circle.BorderSizePixel = 0; circle.Parent = gui
    local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(1, 0); corner.Parent = circle
    local function eye(x)
        local e = Instance.new("Frame"); e.AnchorPoint = Vector2.new(0.5, 0.5); e.Position = UDim2.fromScale(x, 0.38)
        e.Size = UDim2.fromOffset(10, 18); e.BackgroundColor3 = Color3.fromRGB(20, 20, 20); e.BorderSizePixel = 0; e.Parent = circle
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = e
    end
    eye(0.32); eye(0.68)
    local mouth = Instance.new("Frame"); mouth.AnchorPoint = Vector2.new(0.5, 0.5); mouth.Position = UDim2.fromScale(0.5, 0.72)
    mouth.Size = UDim2.fromOffset(22, 22); mouth.BackgroundColor3 = Color3.fromRGB(20, 20, 20); mouth.BorderSizePixel = 0; mouth.Parent = circle
    local mc = Instance.new("UICorner"); mc.CornerRadius = UDim.new(1, 0); mc.Parent = mouth
    S.shockedGui = gui
end

local function restoreCollision()
    for p, originalCanCollide in pairs(S.noclipChanged) do
        if p.Parent then pcall(function() p.CanCollide = originalCanCollide end) end
    end
    S.noclipChanged = {}
end

local function noclipStep()
    if not Flags.Noclip then return end
    local char = LocalPlayer.Character
    if not char then return end
    for _, p in ipairs(char:GetDescendants()) do
        if p:IsA("BasePart") and S.noclipChanged[p] == nil then S.noclipChanged[p] = p.CanCollide; p.CanCollide = false end
    end
end

local function setNoclip(on) if not on then restoreCollision() end end

local spinAv = nil
local function setSpin(on)
    if on then
        local _, _, root = getLocal()
        if not root then return end
        if not spinAv then
            spinAv = Instance.new("AngularVelocity")
            spinAv.Name = "SynvextiaSpin"
            spinAv.Attachment0 = Instance.new("Attachment")
            spinAv.Attachment0.Name = "SynvextiaSpinAttach"
            spinAv.Attachment0.Parent = root
            spinAv.MaxTorque = 1e6
            spinAv.AngularVelocity = Vector3.new(0, 0, 0)
            spinAv.RelativeTo = Enum.ActuatorRelativeTo.World
            spinAv.Parent = root
        end
        spinAv.AngularVelocity = Vector3.new(0, Flags.SpinSpeed or 20, 0)
    else
        if spinAv then pcall(function() spinAv:Destroy() end); spinAv = nil end
    end
end

local function stickStep()
    if not Flags.StickBehind or Flags.Fly then return end
    local _, hum, root = getLocal()
    if not hum or not root or hum.Health <= 0 then return end
    local targetRoot = getRoot(getPlayerByName(Flags.KillTarget))
    if not targetRoot then
        root.AssemblyLinearVelocity = Vector3.zero
        return
    end
    local goal = targetRoot.Position - targetRoot.CFrame.LookVector * 3
    local delta = goal - root.Position
    local dist = delta.Magnitude
    if dist > 120 then
        root.AssemblyLinearVelocity = Vector3.zero
        return
    end
    if dist > 0.1 then
        local vel = delta * 12
        if vel.Magnitude > 250 then vel = vel.Unit * 250 end
        root.AssemblyLinearVelocity = vel
    else
        root.AssemblyLinearVelocity = Vector3.zero
    end
    local look = Vector3.new(targetRoot.Position.X, root.Position.Y, targetRoot.Position.Z)
    if (look - root.Position).Magnitude > 0.1 then root.CFrame = CFrame.lookAt(root.Position, look) end
end

local function tpBehindStep()
    if not Flags.TeleportBehind or Flags.Fly then return end
    local _, hum, root = getLocal()
    if not hum or not root or hum.Health <= 0 then return end
    local targetRoot = getRoot(getPlayerByName(Flags.KillTarget))
    if not targetRoot then return end
    root.CFrame = targetRoot.CFrame * CFrame.new(0, 0, 3)
    root.AssemblyLinearVelocity = Vector3.zero
end

local spectating = false
local savedCamSubject = nil
local function setSpectate(on)
    local cam = workspace.CurrentCamera
    if not cam then return end
    if on then
        if spectating then return end
        local plr = getPlayerByName(Flags.KillTarget)
        local char = plr and plr.Character
        local subject = char and (char:FindFirstChildOfClass("Humanoid") or char)
        if not subject then notify("Spectate", "Pick a target first.", 3) return end
        spectating = true
        savedCamSubject = cam.CameraSubject
        cam.CameraSubject = subject
        notify("Spectate", "Locked to " .. plr.Name, 2)
    else
        if not spectating then return end
        spectating = false
        pcall(function() if savedCamSubject and savedCamSubject.Parent then cam.CameraSubject = savedCamSubject end end)
        savedCamSubject = nil
    end
end

local function parkourStep()
    local pk = S.parkour
    if not Flags.Parkour then pk.climbing = false; return end
    local char, hum, root = getLocal()
    if not hum or not root or hum.Health <= 0 then pk.climbing = false; return end
    local now = os.clock()
    if pk.climbing then
        local vel = root.AssemblyLinearVelocity
        if now > pk.climbUntil or root.Position.Y >= pk.ledgeY + 3 then pk.climbing = false
        else
            root.AssemblyLinearVelocity = Vector3.new(vel.X, Flags.ParkourClimb or 45, vel.Z)
            return
        end
    end
    if now - pk.lastClimb < PARKOUR_COOLDOWN then return end
    local move = hum.MoveDirection
    local flatMove = Vector3.new(move.X, 0, move.Z)
    if flatMove.Magnitude < 0.1 then return end
    local flat = flatMove.Unit
    local params = RaycastParams.new(); params.FilterType = Enum.RaycastFilterType.Exclude; params.FilterDescendantsInstances = { char }
    local wall = workspace:Raycast(root.Position, flat * (Flags.ParkourDetect or 3.5), params)
    if not wall then return end
    local maxH = Flags.ParkourHeight or 12
    local ledge = workspace:Raycast(wall.Position + flat * 1.5 + Vector3.new(0, maxH, 0), Vector3.new(0, -(maxH + 2), 0), params)
    if not ledge then return end
    local rise = ledge.Position.Y - root.Position.Y
    if rise < 1 or rise > maxH then return end
    pk.climbing = true; pk.climbUntil = now + 0.5; pk.ledgeY = ledge.Position.Y; pk.lastClimb = now
end

local function restoreGodMode()
    local hum = S.godMode.humanoid
    if hum and hum.Parent then
        for state, wasEnabled in pairs(S.godMode.states) do pcall(function() hum:SetStateEnabled(state, wasEnabled) end) end
        if S.godMode.platformStand ~= nil then pcall(function() hum.PlatformStand = S.godMode.platformStand end) end
    end
    S.godMode.humanoid = nil; S.godMode.states = {}; S.godMode.platformStand = nil
end

local function bindGodMode(hum)
    if S.godMode.humanoid == hum then return end
    restoreGodMode()
    if not hum then return end
    S.godMode.humanoid = hum; S.godMode.platformStand = hum.PlatformStand
    for _, state in ipairs(STUN_STATES) do S.godMode.states[state] = hum:GetStateEnabled(state) end
end

local function setStunStates(hum, enabled)
    if not hum then return end
    if not enabled then bindGodMode(hum) end
    for _, state in ipairs(STUN_STATES) do pcall(function() hum:SetStateEnabled(state, enabled) end) end
end

local function antiStunStep()
    if not Flags.AntiStun then return end
    local _, hum = getLocal()
    if not hum or hum.Health <= 0 then return end
    bindGodMode(hum)
    setStunStates(hum, false)
    if hum.PlatformStand then hum.PlatformStand = false end
    local st = hum:GetState()
    if st == Enum.HumanoidStateType.Ragdoll or st == Enum.HumanoidStateType.FallingDown then
        hum:ChangeState(Enum.HumanoidStateType.GettingUp)
    end
end

local function setAntiStun(on)
    if on then
        local _, hum = getLocal()
        bindGodMode(hum)
        if hum then setStunStates(hum, false) end
    else
        restoreGodMode()
    end
end

local healthConn = nil
local function setGodMode(on)
    if healthConn then pcall(function() healthConn:Disconnect() end); healthConn = nil end
    local char, hum = getLocal()
    if not char or not hum then return end
    if on then
        pcall(function() hum.MaxHealth = math.huge end)
        hum.Health = hum.MaxHealth
        healthConn = hum:GetPropertyChangedSignal("Health"):Connect(function()
            if Flags.GodMode and hum.Parent and hum.Health < hum.MaxHealth then hum.Health = hum.MaxHealth end
        end)
        for _, name in ipairs({ "Stun", "StunHandler", "Ragdoll", "RagdollHandler", "Damage" }) do
            local s = char:FindFirstChild(name, true)
            if s and (s:IsA("LocalScript") or s:IsA("Script")) then pcall(function() s.Disabled = true end) end
        end
    else
        pcall(function()
            hum.MaxHealth = 100
            hum.Health = hum.MaxHealth
        end)
    end
end

local function showBanner()
    if not S.bannerGui then
        local gui = Instance.new("ScreenGui"); gui.Name = "SynvextiaBanner"; gui.ResetOnSpawn = false; gui.DisplayOrder = 60; gui.Parent = guiParent()
        local label = Instance.new("TextLabel"); label.Size = UDim2.fromOffset(320, 44); label.Position = UDim2.new(0.5, -160, 0, 70)
        label.BackgroundColor3 = Color3.fromRGB(20, 12, 28); label.BackgroundTransparency = 0.2; label.TextColor3 = Color3.new(1, 1, 1)
        label.Font = Enum.Font.GothamBold; label.TextSize = 18; label.Text = "Dodging"; label.Visible = false
        local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 10); corner.Parent = label
        label.Parent = gui; S.bannerGui, S.bannerLabel = gui, label
    end
    S.bannerLabel.Visible = true; S.bannerHideAt = os.clock() + 0.85
end

local function blackflashStep()
    local label = S.bannerLabel
    if label and label.Visible and os.clock() > S.bannerHideAt then label.Visible = false end
    if not Flags.Blackflash then return end
    local now = os.clock()
    if now - S.lastFlashCheck < 0.2 then return end
    S.lastFlashCheck = now
    local _, hum, root = getLocal()
    if not hum or not root or hum.Health <= 0 then return end
    for _, plr in ipairs(Players:GetPlayers()) do
        local r = plr ~= LocalPlayer and getRoot(plr)
        if r then
            local sep = r.Position - root.Position
            if sep.Magnitude <= BLACKFLASH_DIST then
                local toMe = Vector3.new(root.Position.X - r.Position.X, 0, root.Position.Z - r.Position.Z)
                local look = Vector3.new(r.CFrame.LookVector.X, 0, r.CFrame.LookVector.Z)
                if toMe.Magnitude > 0.1 and look.Magnitude > 0.1 and look.Unit:Dot(toMe.Unit) < BLACKFLASH_BACK_DOT then
                    showBanner()
                    if Flags.AutoDodge and not S.dodgeActive then
                        S.dodgeActive = true
                        task.spawn(function()
                            for _ = 1, 3 do
                                if not Flags.AutoDodge then break end
                                sendKey(Enum.KeyCode.R)
                                task.wait(0.22)
                            end
                            S.dodgeActive = false
                        end)
                    end
                    return
                end
            end
        end
    end
end

local hookedChars = setmetatable({}, { __mode = "k" })
local function hookKill(plr)
    local char = plr.Character
    if not char or hookedChars[char] then return end
    hookedChars[char] = true
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    hum.Died:Connect(function()
        S.kills += 1
        setDesc(S.killPara, "Session kills: " .. S.kills)
        notify("Kill Counter", "Kills this session: " .. S.kills, 2)
    end)
end

local function clearESP()
    for _, e in pairs(S.espEntries) do if e.gui then pcall(function() e.gui:Destroy() end) end end
    S.espEntries = {}
end

local function removeESPFor(plr)
    local e = S.espEntries[plr]
    if e then if e.gui then pcall(function() e.gui:Destroy() end) end; S.espEntries[plr] = nil end
end

local function ensureESP(plr, head)
    local e = S.espEntries[plr]
    if e and e.gui and e.gui.Parent == head then return e end
    if e and e.gui then pcall(function() e.gui:Destroy() end) end
    local gui = Instance.new("BillboardGui"); gui.Name = "SynvextiaLabel"; gui.AlwaysOnTop = true
    gui.Size = UDim2.fromOffset(220, 40); gui.StudsOffset = Vector3.new(0, 2.5, 0); gui.Adornee = head; gui.Parent = head
    local label = Instance.new("TextLabel"); label.Name = "Text"; label.BackgroundTransparency = 1; label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold; label.TextSize = 14; label.TextColor3 = Color3.new(1, 1, 1); label.TextStrokeTransparency = 0.5; label.Parent = gui
    e = { gui = gui, label = label, text = "" }
    S.espEntries[plr] = e
    return e
end

local function espStep()
    if not Flags.ESP then return end
    local now = os.clock()
    if now < S.espNextUpdate then return end
    S.espNextUpdate = now + 0.1
    local _, _, root = getLocal()
    local maxD = Flags.ESPMax or 1500
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char = plr.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local head = char and char:FindFirstChild("Head")
            local r = char and char:FindFirstChild("HumanoidRootPart")
            local shown = false
            if head and hum and r and root and hum.Health > 0 then
                local dist = (r.Position - root.Position).Magnitude
                if dist <= maxD then
                    shown = true
                    local e = ensureESP(plr, head)
                    e.gui.Enabled = true
                    local parts = {}
                    if Flags.ESPNames then table.insert(parts, plr.DisplayName) end
                    if Flags.ESPHealth then table.insert(parts, string.format("%d HP", math.floor(hum.Health))) end
                    if Flags.ESPDistance then table.insert(parts, string.format("[%d]", math.floor(dist))) end
                    local text = table.concat(parts, " | ")
                    if text ~= e.text then e.text = text; e.label.Text = text end
                end
            end
            if not shown and S.espEntries[plr] then S.espEntries[plr].gui.Enabled = false end
        end
    end
end

local function removeRainbow()
    if S.rainbowHL then pcall(function() S.rainbowHL:Destroy() end); S.rainbowHL = nil end
end
local function setRainbow(on) if not on then removeRainbow() end end

local function rainbowStep()
    if not Flags.Rainbow then return end
    local now = os.clock()
    if now < S.rainbowNext then return end
    S.rainbowNext = now + 0.1
    local char = LocalPlayer.Character
    if not char then return end
    local hl = S.rainbowHL
    if not hl or hl.Parent ~= char then
        removeRainbow()
        hl = Instance.new("Highlight"); hl.Name = "SynvextiaRainbow"; hl.FillTransparency = 0.6; hl.OutlineTransparency = 0; hl.Adornee = char; hl.Parent = char
        S.rainbowHL = hl
    end
    S.rainbowHue = (S.rainbowHue + 0.025) % 1
    local c = Color3.fromHSV(S.rainbowHue, 1, 1)
    hl.FillColor = c; hl.OutlineColor = c
end

local function setFullbright(on)
    if on then
        if S.fullbrightSaved then return end
        S.fullbrightSaved = { Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd, GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient }
        Lighting.Brightness = 2; Lighting.ClockTime = 14; Lighting.FogEnd = 100000; Lighting.GlobalShadows = false
        Lighting.Ambient = Color3.fromRGB(178, 178, 178); Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
    elseif S.fullbrightSaved then
        for k, v in pairs(S.fullbrightSaved) do pcall(function() Lighting[k] = v end) end
        S.fullbrightSaved = nil
    end
end

local function boostInstance(inst)
    if BOOST_CLASSES[inst.ClassName] and S.fpsSaved[inst] == nil then S.fpsSaved[inst] = inst.Enabled; inst.Enabled = false end
end

local function setFPSBoost(on)
    if on then
        if S.fpsConn then return end
        if S.fpsShadow == nil then S.fpsShadow = Lighting.GlobalShadows end
        Lighting.GlobalShadows = false
        S.fpsConn = workspace.DescendantAdded:Connect(function(inst) if Flags.FPSBoost then boostInstance(inst) end end)
        task.spawn(function()
            local list = workspace:GetDescendants()
            for i, inst in ipairs(list) do
                if not Flags.FPSBoost then return end
                boostInstance(inst)
                if i % 400 == 0 then task.wait() end
            end
        end)
    else
        if S.fpsConn then S.fpsConn:Disconnect(); S.fpsConn = nil end
        for inst, enabled in pairs(S.fpsSaved) do pcall(function() inst.Enabled = enabled end) end
        S.fpsSaved = {}
        if S.fpsShadow ~= nil then Lighting.GlobalShadows = S.fpsShadow; S.fpsShadow = nil end
    end
end

local function setFOV(v)
    S.fovActive = true
    local cam = workspace.CurrentCamera
    if cam then
        if S.cameraFOVSaved[cam] == nil then S.cameraFOVSaved[cam] = cam.FieldOfView end
        cam.FieldOfView = v
    end
end

local function restoreFOV()
    S.fovActive = false
    for cam, original in pairs(S.cameraFOVSaved) do if cam then pcall(function() cam.FieldOfView = original end) end end
    S.cameraFOVSaved = setmetatable({}, { __mode = "k" })
end

local Weather = { enabled = false, mode = "Rain", folder = nil, particles = {}, startedAt = 0, nextUpdate = 0, atmosphere = nil, colorCorrection = nil, lightingSaved = nil, intensity = 1, wind = 8 }

local function restoreWeatherLighting()
    if not Weather.lightingSaved then return end
    for property, value in pairs(Weather.lightingSaved) do pcall(function() Lighting[property] = value end) end
    Weather.lightingSaved = nil
end

local function applyMidnightLighting()
    if not Weather.lightingSaved then
        Weather.lightingSaved = { ClockTime = Lighting.ClockTime, Brightness = Lighting.Brightness, ExposureCompensation = Lighting.ExposureCompensation, Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, FogColor = Lighting.FogColor, FogStart = Lighting.FogStart, FogEnd = Lighting.FogEnd, GlobalShadows = Lighting.GlobalShadows }
    end
    Lighting.ClockTime = 0.15; Lighting.Brightness = 1.65; Lighting.ExposureCompensation = -0.08
    Lighting.Ambient = Color3.fromRGB(42, 49, 78); Lighting.OutdoorAmbient = Color3.fromRGB(25, 32, 57)
    Lighting.FogColor = Color3.fromRGB(24, 32, 66); Lighting.FogStart = 0; Lighting.FogEnd = 680; Lighting.GlobalShadows = true
end

local function clearWeatherObjects()
    if Weather.folder then pcall(function() Weather.folder:Destroy() end); Weather.folder = nil end
    Weather.particles = {}
    if Weather.atmosphere then pcall(function() Weather.atmosphere:Destroy() end); Weather.atmosphere = nil end
    if Weather.colorCorrection then pcall(function() Weather.colorCorrection:Destroy() end); Weather.colorCorrection = nil end
    restoreWeatherLighting()
end

local function buildWeatherParticles()
    local mode = Weather.mode
    if mode ~= "Rain" and mode ~= "Snow" then return end
    local folder = Instance.new("Folder"); folder.Name = "SynvextiaLocalWeather"; folder.Parent = workspace
    Weather.folder = folder
    local rng = Random.new()
    local intensity = math.clamp(Weather.intensity, 0.25, 1.5)
    local amount = math.floor((mode == "Rain" and 220 or 145) * intensity)
    for _ = 1, amount do
        local part = Instance.new("Part")
        part.Name = mode == "Rain" and "RainDrop" or "SnowFlake"
        part.Anchored = true; part.CanCollide = false; part.CanTouch = false; part.CanQuery = false; part.CastShadow = false
        part.Material = mode == "Rain" and Enum.Material.Glass or Enum.Material.SmoothPlastic
        part.Color = mode == "Rain" and Color3.fromRGB(175, 205, 235) or Color3.fromRGB(245, 249, 255)
        part.Transparency = mode == "Rain" and 0.38 or 0.12
        local size
        if mode == "Rain" then
            size = rng:NextNumber(0.025, 0.05)
            part.Size = Vector3.new(size, rng:NextNumber(1.15, 2.25), size)
        else
            part.Shape = Enum.PartType.Ball
            size = rng:NextNumber(0.08, 0.21)
            part.Size = Vector3.new(size, size, size)
        end
        part.Parent = folder
        table.insert(Weather.particles, {
            part = part, x = rng:NextNumber(-34, 34), y = rng:NextNumber(-28, 30), z = rng:NextNumber(-34, 18),
            phase = rng:NextNumber(0, 56), drift = rng:NextNumber(0.5, mode == "Rain" and 2.5 or 5),
            speed = rng:NextNumber(mode == "Rain" and 0.8 or 0.65, mode == "Rain" and 1.25 or 1.35),
            spin = rng:NextNumber(-2, 2), size = size,
        })
    end
    Weather.startedAt = os.clock(); Weather.nextUpdate = 0
end

local function applyWeather()
    clearWeatherObjects()
    if not Weather.enabled then return end
    local mode = Weather.mode
    if mode == "Rain" or mode == "Snow" or mode == "Fog" then
        applyMidnightLighting()
        local atmosphere = Instance.new("Atmosphere"); atmosphere.Name = "SynvextiaWeatherAtmosphere"
        atmosphere.Density = mode == "Fog" and 0.36 or 0.23; atmosphere.Offset = 0.08; atmosphere.Haze = mode == "Fog" and 3.8 or 2.3
        atmosphere.Glare = 0.05; atmosphere.Color = Color3.fromRGB(105, 126, 185); atmosphere.Decay = Color3.fromRGB(30, 40, 82); atmosphere.Parent = Lighting
        Weather.atmosphere = atmosphere
        local correction = Instance.new("ColorCorrectionEffect"); correction.Name = "SynvextiaMidnightColor"
        correction.Brightness = -0.025; correction.Contrast = 0.10; correction.Saturation = -0.08; correction.TintColor = Color3.fromRGB(185, 200, 255); correction.Parent = Lighting
        Weather.colorCorrection = correction
        if mode == "Rain" or mode == "Snow" then buildWeatherParticles() end
    elseif mode == "Sunny" then
        local correction = Instance.new("ColorCorrectionEffect"); correction.Name = "SynvextiaWeatherColor"
        correction.Brightness = 0.055; correction.Contrast = 0.035; correction.Saturation = 0.1; correction.TintColor = Color3.fromRGB(255, 246, 225); correction.Parent = Lighting
        Weather.colorCorrection = correction
    end
end

local function setWeatherEnabled(on) Weather.enabled = on == true; applyWeather() end
local function setWeatherMode(mode)
    if mode ~= "Rain" and mode ~= "Snow" and mode ~= "Fog" and mode ~= "Sunny" then return end
    Weather.mode = mode
    if Weather.enabled then applyWeather() end
end
local function setWeatherIntensity(value)
    Weather.intensity = math.clamp(tonumber(value) or 1, 0.25, 1.5)
    if Weather.enabled and (Weather.mode == "Rain" or Weather.mode == "Snow") then applyWeather() end
end
local function setWeatherWind(value) Weather.wind = math.clamp(tonumber(value) or 0, -30, 30) end

local function weatherStep()
    if not Weather.enabled or not Weather.folder then return end
    local now = os.clock()
    if now < Weather.nextUpdate then return end
    Weather.nextUpdate = now + 1 / 30
    local camera = workspace.CurrentCamera
    if not camera then return end
    local elapsed = now - Weather.startedAt
    local rain = Weather.mode == "Rain"
    local speed = (rain and 48 or 10) * Weather.intensity
    local wind = Weather.wind
    for _, item in ipairs(Weather.particles) do
        local part = item.part
        if part and part.Parent then
            local y = 30 - ((elapsed * speed * item.speed + item.phase) % 60)
            local windOffset = elapsed * wind * (rain and 0.12 or 0.055)
            local x = item.x + windOffset + math.sin(elapsed * (rain and 0.65 or 0.9) + item.phase) * item.drift
            x = ((x + 34) % 68) - 34
            local z = item.z + math.cos(elapsed * 0.45 + item.phase) * (rain and 0.15 or 1.1)
            local worldPos = camera.CFrame:PointToWorldSpace(Vector3.new(x, y, z))
            if rain then
                local lean = math.clamp(-wind * 0.7, -25, 25)
                part.CFrame = CFrame.new(worldPos) * CFrame.Angles(math.rad(8), 0, math.rad(lean))
            else
                local rotation = elapsed * item.spin
                part.CFrame = CFrame.new(worldPos) * CFrame.Angles(rotation * 0.25, rotation, rotation * 0.2)
            end
        end
    end
end

local function stopEmote()
    if S.emoteTrack then pcall(function() S.emoteTrack:Stop() end); S.emoteTrack = nil end
end

local function playEmote(entry)
    local char, hum = getLocal()
    if not char or not hum then notify("Emotes", "Wait for your character to load.", 3); return end
    local animator = hum:FindFirstChildOfClass("Animator")
    if not animator then animator = Instance.new("Animator"); animator.Parent = hum end
    stopEmote()
    local anim = Instance.new("Animation"); anim.AnimationId = entry.id
    local ok, track_ = pcall(function() return animator:LoadAnimation(anim) end)
    if not ok or not track_ then notify("Emotes", "Could not load that emote.", 3); return end
    track_.Looped = Flags.LoopEmote == true
    track_.Priority = Enum.AnimationPriority.Action
    track_:Play()
    S.emoteTrack = track_
end

local function playSelectedEmote()
    local entry = S.emoteByLabel[Flags.SelectedEmote or "None"]
    if not entry then notify("Emotes", "Pick an emote first. Use Rescan if the list is empty.", 4); return end
    playEmote(entry)
end

local function rescanEmotes(quiet)
    if S.emoteScanning then return end
    S.emoteScanning = true
    task.spawn(function()
        local found, seen = {}, {}
        local count = 0
        for _, container in ipairs({ ReplicatedStorage, StarterPlayer, ReplicatedFirst }) do
            for _, inst in ipairs(container:GetDescendants()) do
                if inst:IsA("Animation") and inst.AnimationId ~= "" and not seen[inst.AnimationId] then
                    local fullName = inst:GetFullName():lower()
                    if Flags.ShowAllAnims or fullName:find("emote", 1, true) then
                        seen[inst.AnimationId] = true
                        table.insert(found, inst)
                    end
                end
                count += 1
                if count % 800 == 0 then task.wait() end
            end
        end
        table.sort(found, function(a, b) return a.Name < b.Name end)
        local labels, byLabel, counts = { "None" }, {}, {}
        for _, anim in ipairs(found) do
            local base = anim.Name
            counts[base] = (counts[base] or 0) + 1
            local label = base
            if counts[base] > 1 then label = base .. " (" .. counts[base] .. ")" end
            table.insert(labels, label)
            byLabel[label] = { id = anim.AnimationId }
        end
        S.emoteByLabel = byLabel
        if S.emoteDropdown then
            pcall(function() S.emoteDropdown:Refresh(labels, true) end)
            local current = Flags.SelectedEmote
            if not byLabel[current] then current = "None" end
            Flags.SelectedEmote = current
            pcall(function() S.emoteDropdown:Select(current) end)
        end
        S.emoteScanning = false
        if not quiet then notify("Emotes", (#labels - 1) .. " found.", 3) end
    end)
end

local function playerInfoText()
    return string.format("Display name: %s\n@%s\nUser ID: %d\nAccount age: %d days",
        LocalPlayer.DisplayName, LocalPlayer.Name, LocalPlayer.UserId, LocalPlayer.AccountAge)
end

local function serverStep()
    local now = os.clock()
    if now < S.serverNext then return end
    S.serverNext = now + 1
    local ping = "N/A"
    pcall(function() ping = Stats.Network.ServerStatsItem["Data Ping"]:GetValueString() end)
    S.fpsShown = S.frameCount; S.frameCount = 0
    local session = math.floor(now - S.sessionStart)
    setDesc(S.serverPara, string.format("Game: %s\nPlayers: %d / %d\nFPS: %d\nPing: %s\nSession: %02d:%02d",
        S.gameName, #Players:GetPlayers(), Players.MaxPlayers, S.fpsShown, ping, session // 60, session % 60))
    local _, localHumanoid = getLocal()
    local healthText = localHumanoid and string.format("%.0f / %.0f", localHumanoid.Health, localHumanoid.MaxHealth) or "Waiting for character"
    setDesc(S.dashPara, string.format("Session: %02d:%02d\nPlayers: %d / %d\nFPS: %d\nPing: %s",
        session // 60, session % 60, #Players:GetPlayers(), Players.MaxPlayers, S.fpsShown, ping)
        .. "\nHealth: " .. healthText
        .. "\nKills: " .. S.kills
        .. "\nGod Mode: " .. (Flags.GodMode and "On" or "Off"))
end

local function targetInfoStep()
    local now = os.clock()
    if now < S.targetNext then return end
    S.targetNext = now + 0.5
    local plr = getPlayerByName(Flags.KillTarget)
    local _, _, myRoot = getLocal()
    local char = plr and plr.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local text
    if plr and hum and root and myRoot then
        local state = tostring(hum:GetState()):gsub("Enum.HumanoidStateType.", "")
        text = string.format("Name: %s\nHealth: %d / %d\nDistance: %d studs\nState: %s",
            plr.Name, math.floor(hum.Health), math.floor(hum.MaxHealth), math.floor((root.Position - myRoot.Position).Magnitude), state)
    else
        text = "No target selected, or the target has no character."
    end
    setDesc(S.targetPara, text)
end

local function getRequest()
    local synGlobal = (_G.syn)
    if type(synGlobal) == "table" and type(synGlobal.request) == "function" then return synGlobal.request end
    local httpGlobal = (_G.http)
    if type(httpGlobal) == "table" and type(httpGlobal.request) == "function" then return httpGlobal.request end
    if type(_G.http_request) == "function" then return _G.http_request end
    if type(_G.request) == "function" then return _G.request end
    return nil
end

local function rejoin() TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer) end

local function serverHop()
    local req = getRequest()
    if not req then notify("Server Hop", "No request function found in this executor.", 4); return end
    notify("Server Hop", "Looking for a server with fewer players...", 3)
    task.spawn(function()
        local urls = {
            string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100", game.PlaceId),
            string.format("https://apis.roblox.com/games/v1/games/%d/servers?sortOrder=Asc&limit=100", game.PlaceId),
        }
        local data
        for _, url in ipairs(urls) do
            local ok, res = pcall(req, { Url = url, Method = "GET" })
            if ok and res and res.Body then
                local okData, decoded = pcall(function() return HttpService:JSONDecode(res.Body) end)
                if okData and type(decoded) == "table" and type(decoded.data) == "table" then data = decoded break end
            elseif ok and res and res.StatusCode == 429 then
                task.wait(1.5)
            end
        end
        if not data then notify("Server Hop", "Could not reach the server list.", 4); return end
        local best = nil
        for _, s in ipairs(data.data) do
            if s.id ~= game.JobId and type(s.playing) == "number" and type(s.maxPlayers) == "number" and s.playing < s.maxPlayers then
                if not best or s.playing < best.playing then best = s end
            end
        end
        if not best then notify("Server Hop", "No open server was found.", 4); return end
        TeleportService:TeleportToPlaceInstance(game.PlaceId, best.id, LocalPlayer)
    end)
end

local function setAntiAfk(on)
    if on then
        if S.afkConn then return end
        S.afkConn = LocalPlayer.Idled:Connect(function()
            pcall(function() VirtualUser:CaptureController(); VirtualUser:ClickButton2(Vector2.new()) end)
        end)
    elseif S.afkConn then
        S.afkConn:Disconnect(); S.afkConn = nil
    end
end

local searchLabelsSeen = {}
local function runSearch(text)
    local q = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local labels, map = {}, {}
    if q == "" then labels = { "Type a name above" }
    else
        for _, e in ipairs(searchIndex) do
            if #labels >= 15 then break end
            if e.title:lower():find(q, 1, true) then
                local label = e.title .. "  >  " .. e.tab
                if not searchLabelsSeen[label] then table.insert(labels, label); map[label] = e end
            end
        end
        if #labels == 0 then labels = { "No matches" } end
    end
    S.searchMap = map
    if S.resultsDropdown then pcall(function() S.resultsDropdown:Refresh(labels, true) end) end
end

local function pickSearchResult(choice)
    local e = S.searchMap[choice]
    if e then selectTab(e.tab) end
end

local function keysText()
    local lines = {}
    for _, a in ipairs(BIND_ACTIONS) do table.insert(lines, a.label .. ": " .. (S.binds[a.id] or "None")) end
    return table.concat(lines, "\n")
end

local function runBindAction(id)
    if id == "Fly" then Registry.Fly.set(not Flags.Fly)
    elseif id == "Noclip" then Registry.Noclip.set(not Flags.Noclip)
    elseif id == "InfiniteJump" then Registry.InfiniteJump.set(not Flags.InfiniteJump)
    elseif id == "SpeedPreset" then nextPreset()
    elseif id == "TPBehind" then Registry.TeleportBehind.set(not Flags.TeleportBehind)
    elseif id == "Spectate" then Registry.Spectate.set(not Flags.Spectate) end
end

local function startRebind()
    S.pendingRebind = S.selectedBindId
    notify("Keybinds", "Press a key for " .. (S.bindLabelOf[S.selectedBindId] or S.selectedBindId) .. ". Press Esc to cancel.", 4)
    setDesc(S.keyPara, keysText() .. "\n\nWaiting for a key...")
end

local function saveConfig()
    local path = S.profile == "Default" and CONFIG_PATH or (CONFIG_FOLDER .. "/JJS-" .. S.profile .. ".json")
    local flags = {}
    for name in pairs(savedFlags) do flags[name] = Flags[name] end
    flags.AutoLoad = Flags.AutoLoad == true
    for _, a in ipairs(BIND_ACTIONS) do flags["Bind_" .. a.id] = S.binds[a.id] end
    flags.Theme = S.theme
    local ok, err = pcall(function()
        if type(makefolder) == "function" then
            if type(isfolder) ~= "function" or not isfolder(CONFIG_FOLDER) then pcall(makefolder, CONFIG_FOLDER) end
        end
        if type(writefile) ~= "function" then error("File writing is not available") end
        writefile(path, HttpService:JSONEncode({ flags = flags }))
    end)
    if ok then notify("Config", "Saved.", 2) else notify("Config", "Save failed: " .. tostring(err), 4) end
end

local function loadConfig(silent, autoMode)
    local path = S.profile == "Default" and CONFIG_PATH or (CONFIG_FOLDER .. "/JJS-" .. S.profile .. ".json")
    local ok, data = pcall(function()
        if type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
        if not isfile(path) then return nil end
        return HttpService:JSONDecode(readfile(path))
    end)
    if not ok or type(data) ~= "table" then
        if not silent then notify("Config", "No saved config found.", 3) end
        return false
    end
    local flags = type(data.flags) == "table" and data.flags or data
    if autoMode and flags.AutoLoad ~= true then return false end
    for name, value in pairs(flags) do
        if name == "Theme" and type(value) == "string" then
            local valid = false
            for _, tn in ipairs(THEME_NAMES) do if value == tn then valid = true; break end end
            if valid then
                S.theme = value
                pcall(function() WindUI:SetTheme(value) end)
                if S.themeDropdown then pcall(function() S.themeDropdown:Select(value) end) end
            end
        elseif type(name) == "string" and name:sub(1, 5) == "Bind_" then
            local id = name:sub(6)
            if DEFAULT_BINDS[id] ~= nil and type(value) == "string" then
                local okKey, key = pcall(function() return Enum.KeyCode[value] end)
                if okKey and key and key ~= Enum.KeyCode.Unknown then S.binds[id] = value end
            end
        elseif savedFlags[name] and Registry[name] and type(value) == type(Flags[name]) then
            pcall(Registry[name].set, value)
        end
    end
    setDesc(S.keyPara, keysText())
    if not silent then notify("Config", "Loaded.", 2) end
    return true
end

local function paintCredits()
    local ok, root = pcall(guiParent)
    if not ok or not root then return end
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("TextLabel") then
            local t = d.Text:lower()
            if t:find("special thanks", 1, true) or t:find("idea from", 1, true) then
                d.TextColor3 = Color3.new(1, 1, 1)
                local f = d.Parent
                for _ = 1, 6 do
                    if not f then break end
                    if f:IsA("GuiObject") and f:FindFirstChildOfClass("UICorner") then f.BackgroundColor3 = GREEN; break end
                    f = f.Parent
                end
            end
        end
    end
end

local function unloadAll()
    for name, r in pairs(Registry) do
        if r.kind == "toggle" and Flags[name] == true then pcall(r.set, false) end
    end
    for _, conn in ipairs(connections) do pcall(function() conn:Disconnect() end) end
    connections = {}
    for i = #cleanups, 1, -1 do pcall(cleanups[i]) end
    cleanups = {}
    env.SynvextiaJJS = nil
end

local main = tabs.Main
local dashboard = tabs.Dashboard
section(dashboard, "Overview")
S.dashPara = addParagraph(dashboard, "Session Status", "Loading...")
addParagraph(dashboard, "Controls", "Use Search to find a feature, and Settings to choose a theme, save a config, or edit keybinds.")

section(main, "Character")
addSlider(main, { name = "WalkSpeed", title = "WalkSpeed", min = 0, max = 100, step = 1, default = 16, onChange = setWalkSpeed })
addSlider(main, { name = "JumpPower", title = "JumpPower", min = 0, max = 150, step = 1, default = 50, onChange = setJumpPower })
addButton(main, "Next Speed Preset", "zap", nextPreset)
addButton(main, "Reset Character", "user-x", function() local _, hum = getLocal(); if hum then hum.Health = 0 end end)

section(main, "Combat")
addToggle(main, { name = "Aimlock", title = "Aimlock", default = false })
local aimDrop = addDropdown(main, { name = "AimTarget", title = "Lock-On Target", values = { "Nearest" }, default = "Nearest" })
table.insert(S.playerDropdowns, { name = "AimTarget", first = "Nearest", obj = aimDrop })
addSlider(main, { name = "AimZoom", title = "Aim Zoom", min = 5, max = 40, step = 1, default = 12, saved = true })
addButton(main, "Refresh Lock-On Players", "refresh-cw", refreshPlayerDropdowns)
addToggle(main, { name = "Blackflash", title = "Blackflash Notifier", default = false, saved = true })
addToggle(main, { name = "AutoDodge", title = "Auto Dodge On Blackflash", default = false, saved = true })
addToggle(main, { name = "AntiStun", title = "Anti-Stun / No Ragdoll", default = false, saved = true, onChange = setAntiStun })
addToggle(main, { name = "GodMode", title = "God Mode (Health Lock)", default = false, saved = true, onChange = setGodMode })

local kill = tabs.Kill
section(kill, "Target Selection")
Flags.KillTarget = "None"
kill:Input({
    Title = "Search Player",
    Placeholder = "Type a player name",
    Callback = function(text)
        local labels, map = filterPlayers(text)
        S.killSearchMap = map
        if S.killDropdown then pcall(function() S.killDropdown:Refresh(labels, true) end) end
    end,
})
S.killDropdown = kill:Dropdown({
    Title = "Select Target",
    Values = { "None" },
    Value = "None",
    Callback = function(choice)
        if choice == "None" then Flags.KillTarget = "None"
        else Flags.KillTarget = S.killSearchMap[choice] or choice end
        updateTargetMarker()
    end,
})
table.insert(S.playerDropdowns, { name = "KillTarget", first = "None", obj = S.killDropdown })
addButton(kill, "Refresh Players", "refresh-cw", refreshPlayerDropdowns)
addToggle(kill, { name = "ShowUsersHitbox", title = "Show Users Hitbox", default = true, saved = true, onChange = function(on) if not on then clearTargetMarker() end end })
addDropdown(kill, {
    name = "TargetOutlineColor", title = "Hitbox / Outline Color",
    values = { "Green", "Red", "Blue", "Black", "White", "Yellow", "Orange", "Purple", "Pink", "Cyan", "Magenta", "Lime", "Navy", "Teal", "Brown", "Gray" },
    default = "Green", onChange = function() updateTargetMarker() end,
})

section(kill, "Target Info")
S.targetPara = addParagraph(kill, "Target", "No target selected, or the target has no character.")

section(kill, "Engagements")
addToggle(kill, { name = "StickBehind", title = "Stick Behind Target", default = false })
addToggle(kill, { name = "TeleportBehind", title = "Teleport Behind Target", default = false })
addToggle(kill, { name = "Spectate", title = "Spectate Target", default = false, onChange = setSpectate })
addToggle(kill, { name = "AutoM1", title = "Auto M1 Combo", default = false })
addToggle(kill, { name = "AutoSkills", title = "Auto Use Skills 1-5", default = false })
addToggle(kill, { name = "AutoSpecial", title = "Auto Use Special (R)", default = false })
addSlider(kill, { name = "AttackRange", title = "Attack Range", min = 5, max = 100, step = 1, default = 35, saved = true })
addSlider(kill, { name = "AttackDelay", title = "Attack Cycle Delay", min = 0.05, max = 2, step = 0.05, default = 0.2, saved = true })

section(kill, "Hitbox")
addToggle(kill, { name = "HitboxExtender", title = "Hitbox Extender", default = false, onChange = setHitboxExtender })
addSlider(kill, { name = "HitboxSize", title = "Hitbox Extender Size", min = 0, max = 5, step = 0.5, default = 5, saved = true, onChange = onHitboxSizeChange })
addToggle(kill, { name = "HitboxShow", title = "Show Green Hitbox", default = true, saved = true, onChange = refreshHitboxBox })

section(kill, "Auto Farm")
addToggle(kill, { name = "AutoFarm", title = "Auto Farm", default = false })
addSlider(kill, { name = "FarmRange", title = "Farm Search Range", min = 25, max = 1000, step = 25, default = 250, saved = true })
addSlider(kill, { name = "FarmAttackRange", title = "Farm Attack Distance", min = 4, max = 20, step = 1, default = 8, saved = true })
addSlider(kill, { name = "FarmDelay", title = "Farm Tick Delay", min = 0.05, max = 1, step = 0.05, default = 0.25, saved = true })

section(kill, "Counter / Punish")
addToggle(kill, { name = "AutoCounter", title = "Auto Counter", default = false, saved = true })
addSlider(kill, { name = "CounterRange", title = "Counter Detection Range", min = 5, max = 30, step = 1, default = 15, saved = true })
addSlider(kill, { name = "CounterCooldown", title = "Counter Cooldown", min = 0.5, max = 5, step = 0.1, default = 1.5, saved = true })
addToggle(kill, { name = "CounterDodge", title = "Counter: Auto Dodge", default = true, saved = true })
addToggle(kill, { name = "CounterTP", title = "Counter: Teleport Behind", default = false, saved = true })
addToggle(kill, { name = "CounterAttack", title = "Counter: Instant Attack", default = true, saved = true })
addToggle(kill, { name = "CounterNotify", title = "Counter: Show Notification", default = true, saved = true })

section(kill, "Stats")
S.killPara = addParagraph(kill, "Kill Counter", "Session kills: 0")

local fun = tabs.Fun
section(fun, "Fly")
addToggle(fun, { name = "Fly", title = "Fly", default = false, onChange = setFly })
addSlider(fun, { name = "FlySpeed", title = "Fly Speed", min = 10, max = 300, step = 5, default = 50, saved = true })
addToggle(fun, { name = "FlyButtons", title = "Fly Up/Down Buttons", default = false, onChange = setFlyButtons })
addToggle(fun, { name = "ShockedFace", title = "Shocked Face Effect", default = false, onChange = setShocked })

section(fun, "ESP")
addToggle(fun, { name = "ESP", title = "ESP Players", default = false, saved = true, onChange = function(on) if not on then clearESP() end end })
addToggle(fun, { name = "ESPNames", title = "ESP Names", default = true, saved = true })
addToggle(fun, { name = "ESPDistance", title = "ESP Distance", default = true, saved = true })
addToggle(fun, { name = "ESPHealth", title = "ESP Health", default = true, saved = true })
addSlider(fun, { name = "ESPMax", title = "ESP Max Distance", min = 100, max = 5000, step = 50, default = 1500, saved = true })

section(fun, "Movement")
addToggle(fun, { name = "InfiniteJump", title = "Infinite Jump", default = false })
addToggle(fun, { name = "Noclip", title = "Noclip", default = false, onChange = setNoclip })
addToggle(fun, { name = "Spin", title = "Spin", default = false, onChange = setSpin })
addSlider(fun, { name = "SpinSpeed", title = "Spin Speed", min = 1, max = 100, step = 1, default = 20, saved = true, onChange = function() if Flags.Spin then setSpin(true) end end })
addSlider(fun, { name = "Gravity", title = "Gravity", min = 0, max = 300, step = 1, default = S.defaultGravity, saved = true, onChange = setGravity })
addButton(fun, "Reset Gravity", "rotate-ccw", function() Registry.Gravity.set(S.defaultGravity) end)

section(fun, "Auto Parkour")
addToggle(fun, { name = "Parkour", title = "Auto Parkour", default = false })
addSlider(fun, { name = "ParkourHeight", title = "Parkour Max Height", min = 4, max = 40, step = 1, default = 12, saved = true })
addSlider(fun, { name = "ParkourDetect", title = "Parkour Detect Distance", min = 2, max = 8, step = 0.5, default = 3.5, saved = true })
addSlider(fun, { name = "ParkourClimb", title = "Parkour Climb Speed", min = 20, max = 100, step = 1, default = 45, saved = true })

section(fun, "Visuals")
addSlider(fun, { name = "FOV", title = "Field of View", min = 30, max = 120, step = 1, default = 70, saved = true, onChange = setFOV })
addButton(fun, "Reset FOV", "rotate-ccw", function() Registry.FOV.set(S.defaultFOV) end)
addToggle(fun, { name = "Fullbright", title = "Fullbright", default = false, saved = true, onChange = setFullbright })
addToggle(fun, { name = "Rainbow", title = "Rainbow Glow", default = false, onChange = setRainbow })

section(fun, "Weather")
addDropdown(fun, { name = "WeatherMode", title = "Weather Type", values = { "Rain", "Snow", "Fog", "Sunny" }, default = "Rain", onChange = setWeatherMode })
addSlider(fun, { name = "WeatherIntensity", title = "Weather Intensity", min = 0.25, max = 1.5, step = 0.05, default = 1, saved = true, onChange = setWeatherIntensity })
addSlider(fun, { name = "WeatherWind", title = "Wind Strength", min = -30, max = 30, step = 1, default = 8, saved = true, onChange = setWeatherWind })
addToggle(fun, { name = "Weather", title = "Enable Local Weather", default = false, saved = true, onChange = setWeatherEnabled })

local emotes = tabs.Emotes
section(emotes, "Emote Player")
S.emoteDropdown = addDropdown(emotes, { name = "SelectedEmote", title = "Select Emote", values = { "None" }, default = "None" })
addButton(emotes, "Play Emote", "play", playSelectedEmote)
addButton(emotes, "Stop Emote", "square", stopEmote)
addToggle(emotes, { name = "LoopEmote", title = "Loop Emote", default = false, onChange = function(on) if S.emoteTrack then S.emoteTrack.Looped = on end end })
section(emotes, "Scanner")
addButton(emotes, "Rescan Emotes", "refresh-cw", function() rescanEmotes(false) end)
addToggle(emotes, { name = "ShowAllAnims", title = "Show ALL Animations (if emotes missing)", default = false, onChange = function() rescanEmotes(true) end })

local settings = tabs.Settings
section(settings, "Appearance")
S.themeDropdown = addDropdown(settings, {
    name = "Theme", title = "Color Theme", values = THEME_NAMES, default = S.theme,
    onChange = function(value) S.theme = value pcall(function() WindUI:SetTheme(value) end) end,
})
section(settings, "Performance")
addToggle(settings, { name = "AntiAFK", title = "Anti-AFK", default = false, saved = true, onChange = setAntiAfk })
addToggle(settings, { name = "FPSBoost", title = "FPS Boost", default = false, saved = true, onChange = setFPSBoost })
section(settings, "Server")
addButton(settings, "Rejoin Server", "refresh-cw", rejoin)
addButton(settings, "Server Hop (fewest players)", "shuffle", serverHop)
section(settings, "Keybinds")
addToggle(settings, { name = "Keybinds", title = "Keybinds Enabled", default = true, saved = true })
S.keyPara = addParagraph(settings, "Current Keys", keysText())
local bindLabels = {}
for _, a in ipairs(BIND_ACTIONS) do table.insert(bindLabels, a.label) end
addDropdown(settings, { name = "BindAction", title = "Action", values = bindLabels, default = "Fly", onChange = function(v) S.selectedBindId = S.bindIdOf[v] or "Fly" end })
addButton(settings, "Press a Key for Selected Action", "keyboard", startRebind)
addButton(settings, "Reset Keys to Defaults", "rotate-ccw", function()
    for k, v in pairs(DEFAULT_BINDS) do S.binds[k] = v end
    setDesc(S.keyPara, keysText())
    notify("Keybinds", "Keys reset to defaults.", 2)
end)
section(settings, "Config")
addDropdown(settings, { name = "ConfigProfile", title = "Config Profile", values = { "Default", "Combat", "Visual", "Performance" }, default = "Default", onChange = function(value) S.profile = value end })
addButton(settings, "Save Config", "save", saveConfig)
addButton(settings, "Load Config", "folder-open", function() loadConfig(false, false) end)
addToggle(settings, { name = "AutoLoad", title = "Auto-load config on start", default = false, saved = true })
section(settings, "Unload")
addButton(settings, "Unload Synvextia", "power", unloadAll)

local info = tabs.Info
section(info, "About")
addParagraph(info, "Synvextia", "Version 2.3\nMade for Jujutsu Shenanigans")
section(info, "Credits")
addParagraph(info, "Special Thanks", "Special thanks to Gojo, Kuroko, Zaid and the other Development team of Synvextia")
addParagraph(info, "Idea From", "Idea From Cysl and Jay")
section(info, "Player")
addParagraph(info, "Player", playerInfoText())
section(info, "Server")
S.serverPara = addParagraph(info, "Server", "Loading...")
addButton(info, "Copy Place ID", "copy", function() copyText(tostring(game.PlaceId), "Place ID") end, true)
addButton(info, "Copy Server Job ID", "copy", function() copyText(game.JobId, "Server Job ID") end, true)
section(info, "Controls")
addParagraph(info, "Fly", "WASD moves you. Q goes up and E goes down. Touch buttons work by hold.")
addParagraph(info, "Aimlock", "Pick a player in Main > Lock-On Target. Aimlock leads moving targets automatically.")
addParagraph(info, "Hitbox Extender", "Makes your hitbox bigger. The green box shows the size in use.")
addParagraph(info, "Auto Farm", "Targets the closest NPC in workspace.Enemies, or the nearest player if none exist.")
addParagraph(info, "God Mode", "Pins your MaxHealth and refills instantly. Pair with Anti-Stun for full immunity.")
addParagraph(info, "Auto Counter", "Detects when someone is targeting you and reacts automatically. Configure actions in Kill > Counter / Punish.")
addParagraph(info, "Search", "Type a feature name in the Search tab to jump straight to it.")

local search = tabs.Search
section(search, "Find a Feature")
search:Input({ Title = "Search", Placeholder = "e.g. fly, esp, config...", Callback = function(text) runSearch(text) end })
S.resultsDropdown = search:Dropdown({
    Title = "Results", Values = { "Type a name above" }, Value = "Type a name above",
    Callback = function(choice) pickSearchResult(choice) end,
})

S.frameCount = 0
RunService:BindToRenderStep("SynvextiaAim", Enum.RenderPriority.Camera.Value + 1, function()
    runStep("Aimlock", aimUpdate)
end)
onUnload(function() pcall(RunService.UnbindFromRenderStep, RunService, "SynvextiaAim") end)

track(RunService.Heartbeat:Connect(function(dt)
    enforceMovement()
    runStep("Fly", flyStep)
    runStep("Stick Behind", stickStep)
    runStep("Teleport Behind", tpBehindStep)
    runStep("Anti Stun", antiStunStep)
    runStep("Auto Parkour", parkourStep)
    runStep("Blackflash", blackflashStep)
    runStep("ESP", espStep)
    runStep("Rainbow", rainbowStep)
    runStep("Weather", weatherStep)
    runStep("Target Info", targetInfoStep)
    runStep("Target Circle", updateTargetMarker)
    runStep("Auto Attack", attackStep)
    runStep("Auto Farm", autoFarmStep)
    runStep("Server Panel", serverStep)
end))

track(RunService.Stepped:Connect(function()
    enforceMovement()
    runStep("Noclip", noclipStep)
end))

track(RunService.RenderStepped:Connect(function()
    S.frameCount += 1
    if S.fovActive then
        local cam = workspace.CurrentCamera
        if cam then
            if S.cameraFOVSaved[cam] == nil then S.cameraFOVSaved[cam] = cam.FieldOfView end
            cam.FieldOfView = Flags.FOV or 70
        end
    end
end))

track(UserInputService.JumpRequest:Connect(function()
    local now = os.clock()
    if now - lastJumpDebounce < 0.35 then return end
    lastJumpDebounce = now
    local _, hum, root = getLocal()
    if not hum or hum.Health <= 0 then return end
    if Flags.InfiniteJump then
        if root then
            local v = root.AssemblyLinearVelocity
            root.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z)
        end
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    elseif S.movementTouched and (Flags.JumpPower or 50) > 0 and hum.FloorMaterial ~= Enum.Material.Air then
        hum:ChangeState(Enum.HumanoidStateType.Jumping)
    end
end))

track(UserInputService.InputChanged:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseWheel or not Flags.Aimlock then return end
    local zoom = math.clamp((Flags.AimZoom or 12) - input.Position.Z * 2, 5, 40)
    Registry.AimZoom.set(zoom)
end))

track(UserInputService.InputBegan:Connect(function(input, gp)
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if S.pendingRebind then
        if input.KeyCode == Enum.KeyCode.Escape then
            S.pendingRebind = nil
            notify("Keybinds", "Rebind cancelled.", 2)
        else
            local newName = input.KeyCode.Name
            local duplicate
            for id, keyName in pairs(S.binds) do
                if id ~= S.pendingRebind and keyName == newName then duplicate = true; break end
            end
            if duplicate or input.KeyCode == Enum.KeyCode.Unknown then
                notify("Keybinds", "That key is unavailable or already assigned.", 3)
            else
                S.binds[S.pendingRebind] = newName
                notify("Keybinds", "Set to " .. newName .. ".", 2)
                S.pendingRebind = nil
            end
        end
        setDesc(S.keyPara, keysText())
        return
    end
    if gp or not Flags.Keybinds or UserInputService:GetFocusedTextBox() then return end
    local name = input.KeyCode.Name
    for _, action in ipairs(BIND_ACTIONS) do
        if S.binds[action.id] == name then runBindAction(action.id) end
    end
end))

track(LocalPlayer.CharacterAdded:Connect(function(char)
    jumpApplied = false
    restoreCollision()
    stopFlyPhysics()
    removeHitboxBox()
    clearTargetMarker()
    clearESP()
    removeRainbow()
    if healthConn then pcall(function() healthConn:Disconnect() end); healthConn = nil end
    task.wait(0.5)
    if S.movementTouched then applyMovement() end
    if Flags.AntiStun then setAntiStun(true) end
    if Flags.GodMode then setGodMode(true) end
    if S.hitbox.active then refreshHitboxBox() end
    if Flags.ShockedFace then task.wait(0.2); setShocked(true) end
    hookKill(LocalPlayer)
end))

track(Players.PlayerAdded:Connect(function(plr)
    hookKill(plr)
    task.defer(refreshPlayerDropdowns)
end))

track(Players.PlayerRemoving:Connect(function(plr)
    removeESPFor(plr)
    task.defer(refreshPlayerDropdowns)
end))

onUnload(clearESP)
onUnload(function() if S.flyGui then pcall(function() S.flyGui:Destroy() end); S.flyGui = nil end end)
onUnload(function() setShocked(false) end)
onUnload(stopFlyPhysics)
onUnload(function() if S.bannerGui then pcall(function() S.bannerGui:Destroy() end); S.bannerGui, S.bannerLabel = nil, nil end end)
onUnload(removeRainbow)
onUnload(clearWeatherObjects)
onUnload(restoreCollision)
onUnload(stopEmote)
onUnload(removeHitboxBox)
onUnload(clearTargetMarker)
onUnload(function() setSpin(false) end)
onUnload(function() setSpectate(false) end)
onUnload(function() setGravity(S.defaultGravity) end)
onUnload(restoreFOV)
onUnload(function() setHitboxExtender(false) end)
onUnload(function() setFPSBoost(false) end)
onUnload(function() setFullbright(false) end)
onUnload(function() setAntiAfk(false) end)
onUnload(function() setAntiStun(false) end)
onUnload(function() setGodMode(false) end)
onUnload(restoreMovement)

refreshPlayerDropdowns()
hookKill(LocalPlayer)
for _, plr in ipairs(Players:GetPlayers()) do if plr ~= LocalPlayer then hookKill(plr) end end

task.delay(4, function() rescanEmotes(true) end)
task.delay(1, paintCredits)
task.delay(3, paintCredits)

S.defaultGravity = workspace.Gravity
loadConfig(true, true)
env.SynvextiaJJS = { unload = unloadAll }
notify("Synvextia", "Loaded v2.3.", 3)
