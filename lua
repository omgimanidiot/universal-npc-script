-- ================================================
--   ROBLOX ESP | Player + NPC
--   UI: Rayfield Library + Custom Key GUI
--   Key saved locally after first successful entry
-- ================================================

-- ─── Early services ───────────────────────────────────
local Players       = game:GetService("Players")
local TweenService  = game:GetService("TweenService")
local LocalPlayer   = Players.LocalPlayer

-- ─── Key config ───────────────────────────────────────
local KEY_CONFIG = {
    RealKey   = "PkaoqIqpIoqllmswpp",
    KeyLink   = "https://link-hub.net/4473711/Bf9IS5TAP8W5",
    Note      = "This is lifetime key once you get it you never get it again",
    SaveFile  = "ESPHub_Key.txt",   -- saved in executor workspace folder
    Whitelist = {"Yelluwshtt2"},
}

-- ─── Whitelist check ──────────────────────────────────
local function isWhitelisted()
    for _, name in ipairs(KEY_CONFIG.Whitelist) do
        if LocalPlayer.Name:lower() == name:lower() then return true end
    end
    return false
end

-- ─── Save / Load key ──────────────────────────────────
local function saveKey(key)
    pcall(function()
        writefile(KEY_CONFIG.SaveFile, key)
    end)
end

local function loadSavedKey()
    local ok, result = pcall(function()
        return readfile(KEY_CONFIG.SaveFile)
    end)
    if ok and result and result ~= "" then
        return result:gsub("%s+", "")  -- strip whitespace
    end
    return nil
end

-- ─── Clean old GUIs ───────────────────────────────────
for _, gui in pairs(LocalPlayer.PlayerGui:GetChildren()) do
    if gui.Name:find("Rayfield") or gui.Name == "ESPKeyGui" then
        gui:Destroy()
    end
end
task.wait(0.15)

-- ─── Shared Rayfield reference ────────────────────────
local Rayfield = nil

-- ─── Services (used by ESP — declared here so they are
--     always in scope regardless of key path) ──────────
local RunService    = game:GetService("RunService")
local Workspace     = game:GetService("Workspace")
local Camera        = Workspace.CurrentCamera

-- ═══════════════════════════════════════════════════════
--  SETTINGS
-- ═══════════════════════════════════════════════════════
local S = {
    -- Player ESP
    PlayerESP        = false,
    PlayerBox        = true,
    PlayerName       = true,
    PlayerHealth     = true,
    PlayerDistance   = true,
    PlayerTracer     = false,
    PlayerTeamCheck  = false,
    PlayerMaxDist    = 1000,
    PlayerBoxColor   = Color3.fromRGB(255, 50, 50),
    PlayerNameColor  = Color3.fromRGB(255, 255, 255),
    PlayerHealthColor= Color3.fromRGB(50, 255, 50),

    -- NPC ESP
    NpcESP           = false,
    NpcBox           = true,
    NpcName          = true,
    NpcHealth        = true,
    NpcDistance      = true,
    NpcTracer        = false,
    NpcMaxDist       = 500,
    NpcBoxColor      = Color3.fromRGB(255, 165, 0),
    NpcNameColor     = Color3.fromRGB(255, 255, 255),
    NpcHealthColor   = Color3.fromRGB(50, 255, 50),
}

-- ═══════════════════════════════════════════════════════
--  DRAWING POOL
-- ═══════════════════════════════════════════════════════

-- Each target gets a set of drawings
local function newDrawingSet()
    return {
        -- Box (4 lines)
        boxTop    = Drawing.new("Line"),
        boxBottom = Drawing.new("Line"),
        boxLeft   = Drawing.new("Line"),
        boxRight  = Drawing.new("Line"),
        -- Name
        name      = Drawing.new("Text"),
        -- Health bar background
        hpBg      = Drawing.new("Line"),
        -- Health bar fill
        hpFill    = Drawing.new("Line"),
        -- Health text
        hpText    = Drawing.new("Text"),
        -- Distance
        dist      = Drawing.new("Text"),
        -- Tracer
        tracer    = Drawing.new("Line"),
    }
end

local function hideSet(set)
    for _, d in pairs(set) do
        pcall(function() d.Visible = false end)
    end
end

local function removeSet(set)
    for _, d in pairs(set) do
        pcall(function() d:Remove() end)
    end
end

local function setupDrawings(set)
    -- Box lines
    for _, key in ipairs({"boxTop","boxBottom","boxLeft","boxRight"}) do
        set[key].Thickness = 1.5
        set[key].Visible   = false
    end
    -- Name
    set.name.Size             = 13
    set.name.Center           = true
    set.name.Outline          = true
    set.name.OutlineColor     = Color3.fromRGB(0,0,0)
    set.name.Visible          = false
    -- HP bg (grey line behind fill)
    set.hpBg.Thickness        = 4
    set.hpBg.Color            = Color3.fromRGB(30,30,30)
    set.hpBg.Visible          = false
    -- HP fill
    set.hpFill.Thickness      = 4
    set.hpFill.Visible        = false
    -- HP text
    set.hpText.Size           = 11
    set.hpText.Center         = true
    set.hpText.Outline        = true
    set.hpText.OutlineColor   = Color3.fromRGB(0,0,0)
    set.hpText.Visible        = false
    -- Distance
    set.dist.Size             = 11
    set.dist.Center           = true
    set.dist.Outline          = true
    set.dist.OutlineColor     = Color3.fromRGB(0,0,0)
    set.dist.Color            = Color3.fromRGB(200,200,200)
    set.dist.Visible          = false
    -- Tracer
    set.tracer.Thickness      = 1
    set.tracer.Visible        = false
end

-- ═══════════════════════════════════════════════════════
--  CORE UPDATE FUNCTION
-- ═══════════════════════════════════════════════════════

local function getHRP()
    local c = LocalPlayer.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

-- Health → color gradient green→yellow→red
local function hpColor(pct)
    pct = math.clamp(pct, 0, 1)
    if pct > 0.5 then
        local t = (pct - 0.5) * 2
        return Color3.fromRGB(
            math.floor((1-t)*255),
            255,
            0
        )
    else
        local t = pct * 2
        return Color3.fromRGB(
            255,
            math.floor(t*255),
            0
        )
    end
end

-- World → Screen with on-screen check
local function w2s(pos)
    local screen, inView = Camera:WorldToViewportPoint(pos)
    return Vector2.new(screen.X, screen.Y), inView, screen.Z
end

-- Get 2D bounding box — uses HRP + estimated character height
-- Much more reliable than scanning all parts (works on any NPC rig)
local function getCharBounds(char)
    -- Find HRP or any root part
    local hrp = char:FindFirstChild("HumanoidRootPart")
           or char:FindFirstChild("HRP")
           or char:FindFirstChild("Root")
           or char:FindFirstChild("Torso")
           or char:FindFirstChild("UpperTorso")

    if not hrp then
        -- Last resort: find any BasePart
        for _, p in pairs(char:GetDescendants()) do
            if p:IsA("BasePart") then hrp = p; break end
        end
    end
    if not hrp then return nil end

    -- Calculate actual vertical span from all parts
    local minY3D, maxY3D = hrp.Position.Y, hrp.Position.Y
    local minX3D, maxX3D = hrp.Position.X, hrp.Position.X
    local minZ3D, maxZ3D = hrp.Position.Z, hrp.Position.Z

    for _, part in pairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            local pos  = part.Position
            local half = part.Size * 0.5
            minY3D = math.min(minY3D, pos.Y - half.Y)
            maxY3D = math.max(maxY3D, pos.Y + half.Y)
            minX3D = math.min(minX3D, pos.X - half.X)
            maxX3D = math.max(maxX3D, pos.X + half.X)
            minZ3D = math.min(minZ3D, pos.Z - half.Z)
            maxZ3D = math.max(maxZ3D, pos.Z + half.Z)
        end
    end

    -- Project top and bottom centers to screen
    local cx = (minX3D + maxX3D) / 2
    local cz = (minZ3D + maxZ3D) / 2

    local topScreen,    topIn    = Camera:WorldToViewportPoint(Vector3.new(cx, maxY3D, cz))
    local bottomScreen, bottomIn = Camera:WorldToViewportPoint(Vector3.new(cx, minY3D, cz))

    if not (topIn or bottomIn) then return nil end
    if topScreen.Z < 0         then return nil end  -- behind camera

    -- Height in pixels
    local screenH = math.abs(bottomScreen.Y - topScreen.Y)
    if screenH < 5 then return nil end  -- too small to draw

    local screenW = screenH * 0.5  -- approximate width as half of height

    local midX = topScreen.X
    local minX = midX - screenW / 2
    local maxX = midX + screenW / 2
    local minY = topScreen.Y
    local maxY = bottomScreen.Y

    -- Ensure minY < maxY
    if minY > maxY then minY, maxY = maxY, minY end

    return minX, minY, maxX, maxY
end

-- Draw a box using 4 line drawings
local function drawBox(set, minX, minY, maxX, maxY, color)
    local tl = Vector2.new(minX, minY)
    local tr = Vector2.new(maxX, minY)
    local bl = Vector2.new(minX, maxY)
    local br = Vector2.new(maxX, maxY)

    set.boxTop.From    = tl; set.boxTop.To    = tr; set.boxTop.Color    = color; set.boxTop.Visible    = true
    set.boxBottom.From = bl; set.boxBottom.To = br; set.boxBottom.Color = color; set.boxBottom.Visible = true
    set.boxLeft.From   = tl; set.boxLeft.To   = bl; set.boxLeft.Color   = color; set.boxLeft.Visible   = true
    set.boxRight.From  = tr; set.boxRight.To  = br; set.boxRight.Color  = color; set.boxRight.Visible  = true
end

-- Main render function for any target (player or NPC)
local function renderTarget(set, char, hrpPos, label, hp, maxHp, dist, cfg)
    local myHRP = getHRP()
    local myPos = myHRP and myHRP.Position or Vector3.zero

    -- Distance gate
    if dist > cfg.maxDist then
        hideSet(set)
        return
    end

    -- Bounding box
    local minX, minY, maxX, maxY = getCharBounds(char)
    if not minX then
        hideSet(set)
        return
    end

    local w    = maxX - minX
    local h    = maxY - minY
    local midX = (minX + maxX) / 2
    local hpPct = hp / math.max(maxHp, 1)

    -- ── Box ───────────────────────────────────────────
    if cfg.box then
        drawBox(set, minX, minY, maxX, maxY, cfg.boxColor)
    else
        set.boxTop.Visible    = false
        set.boxBottom.Visible = false
        set.boxLeft.Visible   = false
        set.boxRight.Visible  = false
    end

    -- ── Name ──────────────────────────────────────────
    if cfg.name then
        set.name.Text     = label
        set.name.Color    = cfg.nameColor
        set.name.Position = Vector2.new(midX, minY - 16)
        set.name.Visible  = true
    else
        set.name.Visible = false
    end

    -- ── Health bar ────────────────────────────────────
    if cfg.health then
        local barX   = minX - 6
        local barTop = Vector2.new(barX, minY)
        local barBot = Vector2.new(barX, maxY)
        local fillBot = Vector2.new(barX, minY + h * (1 - hpPct))

        set.hpBg.From    = barTop
        set.hpBg.To      = barBot
        set.hpBg.Visible = true

        set.hpFill.From    = fillBot
        set.hpFill.To      = barBot
        set.hpFill.Color   = hpColor(hpPct)
        set.hpFill.Visible = true

        -- HP text
        set.hpText.Text     = math.floor(hp) .. "/" .. math.floor(maxHp)
        set.hpText.Color    = hpColor(hpPct)
        set.hpText.Position = Vector2.new(barX - 2, minY + h/2 - 6)
        set.hpText.Visible  = true
    else
        set.hpBg.Visible   = false
        set.hpFill.Visible = false
        set.hpText.Visible = false
    end

    -- ── Distance ──────────────────────────────────────
    if cfg.distance then
        set.dist.Text     = math.floor(dist) .. "m"
        set.dist.Position = Vector2.new(midX, maxY + 2)
        set.dist.Visible  = true
    else
        set.dist.Visible = false
    end

    -- ── Tracer ────────────────────────────────────────
    if cfg.tracer then
        set.tracer.From    = Vector2.new(Camera.ViewportSize.X/2, Camera.ViewportSize.Y)
        set.tracer.To      = Vector2.new(midX, maxY)
        set.tracer.Color   = cfg.boxColor
        set.tracer.Visible = true
    else
        set.tracer.Visible = false
    end
end

-- ═══════════════════════════════════════════════════════
--  PLAYER ESP
-- ═══════════════════════════════════════════════════════
local playerSets = {}  -- [player] = drawingSet

local function cleanPlayerESP()
    for player, set in pairs(playerSets) do
        removeSet(set)
    end
    playerSets = {}
end

Players.PlayerRemoving:Connect(function(player)
    if playerSets[player] then
        removeSet(playerSets[player])
        playerSets[player] = nil
    end
end)

-- ═══════════════════════════════════════════════════════
--  NPC ESP
-- ═══════════════════════════════════════════════════════
local npcSets = {}  -- [model] = drawingSet

local function cleanNpcESP()
    for model, set in pairs(npcSets) do
        removeSet(set)
    end
    npcSets = {}
end

-- Build a fast lookup of all player characters so we can skip them
local function getPlayerChars()
    local chars = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then chars[p.Character] = true end
    end
    return chars
end

-- Recursively scan any Instance for Models that have a Humanoid
-- This handles NPCs nested inside sub-folders at any depth
local function findAllNPCs(root, playerChars, results, depth)
    depth = depth or 0
    if depth > 6 then return end  -- safety cap
    for _, child in ipairs(root:GetChildren()) do
        if child:IsA("Model") then
            if not playerChars[child] then
                local hum = child:FindFirstChildWhichIsA("Humanoid")
                local hrp = child:FindFirstChild("HumanoidRootPart")
                         or child:FindFirstChild("HRP")
                         or child:FindFirstChild("Root")
                         or child:FindFirstChild("Torso")
                if hum and hrp and hum.Health > 0 then
                    results[child] = {hum = hum, hrp = hrp}
                end
            end
        end
        -- Recurse into Folders and Models to find nested NPCs
        if child:IsA("Folder") or child:IsA("Model") then
            findAllNPCs(child, playerChars, results, depth + 1)
        end
    end
end

-- ═══════════════════════════════════════════════════════
--  RENDER LOOP
-- ═══════════════════════════════════════════════════════
RunService.RenderStepped:Connect(function()
    local myHRP = getHRP()
    local myPos = myHRP and myHRP.Position or Vector3.zero

    -- ────────────────────────────────────────
    --  PLAYER ESP
    -- ────────────────────────────────────────
    if S.PlayerESP then
        for _, player in ipairs(Players:GetPlayers()) do
            if player == LocalPlayer then continue end

            local char = player.Character
            local hrp  = char and char:FindFirstChild("HumanoidRootPart")
            local hum  = char and char:FindFirstChildWhichIsA("Humanoid")

            -- Team check
            if S.PlayerTeamCheck and player.Team == LocalPlayer.Team then
                if playerSets[player] then hideSet(playerSets[player]) end
                continue
            end

            if not (char and hrp and hum) or hum.Health <= 0 then
                if playerSets[player] then hideSet(playerSets[player]) end
                continue
            end

            -- Create set if missing
            if not playerSets[player] then
                playerSets[player] = newDrawingSet()
                setupDrawings(playerSets[player])
            end

            local dist = (hrp.Position - myPos).Magnitude

            renderTarget(
                playerSets[player],
                char,
                hrp.Position,
                player.DisplayName ~= "" and player.DisplayName or player.Name,
                hum.Health,
                hum.MaxHealth,
                dist,
                {
                    maxDist  = S.PlayerMaxDist,
                    box      = S.PlayerBox,
                    name     = S.PlayerName,
                    health   = S.PlayerHealth,
                    distance = S.PlayerDistance,
                    tracer   = S.PlayerTracer,
                    boxColor  = S.PlayerBoxColor,
                    nameColor = S.PlayerNameColor,
                }
            )
        end

        -- Hide sets for players that left / died
        for player, set in pairs(playerSets) do
            if not Players:FindFirstChild(player.Name) then
                removeSet(set)
                playerSets[player] = nil
            end
        end
    else
        -- ESP disabled — hide all
        for _, set in pairs(playerSets) do hideSet(set) end
    end

    -- ────────────────────────────────────────
    --  NPC ESP
    -- ────────────────────────────────────────
    if S.NpcESP then
        local playerChars = getPlayerChars()
        local foundNPCs   = {}

        -- Deep scan entire workspace for any Model with a Humanoid
        findAllNPCs(Workspace, playerChars, foundNPCs)

        for model, data in pairs(foundNPCs) do
            local hum = data.hum
            local hrp = data.hrp

            -- Safety: verify still valid this frame
            if not (model and model.Parent) then continue end
            if not (hum and hum.Parent)     then continue end
            if hum.Health <= 0              then continue end

            local dist = (hrp.Position - myPos).Magnitude

            -- Create drawing set on first sight
            if not npcSets[model] then
                npcSets[model] = newDrawingSet()
                setupDrawings(npcSets[model])
            end

            renderTarget(
                npcSets[model],
                model,
                hrp.Position,
                model.Name,
                hum.Health,
                hum.MaxHealth,
                dist,
                {
                    maxDist   = S.NpcMaxDist,
                    box       = S.NpcBox,
                    name      = S.NpcName,
                    health    = S.NpcHealth,
                    distance  = S.NpcDistance,
                    tracer    = S.NpcTracer,
                    boxColor  = S.NpcBoxColor,
                    nameColor = S.NpcNameColor,
                }
            )
        end

        -- Clean up sets for NPCs no longer found / dead / removed
        for model, set in pairs(npcSets) do
            if not foundNPCs[model] then
                -- Either dead, removed, or became a player char
                local hum = model and model:FindFirstChildWhichIsA("Humanoid")
                if not model or not model.Parent or not hum or hum.Health <= 0 then
                    removeSet(set)
                    npcSets[model] = nil
                else
                    hideSet(set)
                end
            end
        end
    else
        for _, set in pairs(npcSets) do hideSet(set) end
    end
end)


-- ═══════════════════════════════════════════════════════
--  LOAD ESP  (called after key is verified)
-- ═══════════════════════════════════════════════════════
function loadESP()
    -- Clean any leftover Rayfield GUIs
    for _, gui in pairs(LocalPlayer.PlayerGui:GetChildren()) do
        if gui.Name:find("Rayfield") then gui:Destroy() end
    end
    task.wait(0.1)

    Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

    -- Refresh camera ref
    Camera = game:GetService("Workspace").CurrentCamera

-- ═══════════════════════════════════════════════════════
--  RAYFIELD UI
-- ═══════════════════════════════════════════════════════
local Window = Rayfield:CreateWindow({
    Name            = "ESP Hub | Roblox",
    Icon            = 0,
    LoadingTitle    = "ESP Hub",
    LoadingSubtitle = "Player + NPC ESP loading...",
    Theme           = "Default",
    ConfigurationSaving = { Enabled = false },
    KeySystem       = false,
})

-- ══════════════════════════════════════
--  TAB 1 — PLAYER ESP
-- ══════════════════════════════════════
local PlayerTab = Window:CreateTab("Player ESP", "users")

PlayerTab:CreateSection("Master Switch")

PlayerTab:CreateToggle({
    Name = "Enable Player ESP",
    CurrentValue = false, Flag = "PlayerESP",
    Callback = function(v)
        S.PlayerESP = v
        if not v then
            for _, set in pairs(playerSets) do hideSet(set) end
        end
        Rayfield:Notify({
            Title   = v and "👁 Player ESP ON" or "👁 Player ESP OFF",
            Content = v and "Rendering all players." or "Player ESP hidden.",
            Duration = 2,
        })
    end,
})

PlayerTab:CreateSection("Render Options")

PlayerTab:CreateToggle({
    Name = "Box ESP", CurrentValue = true, Flag = "PBox",
    Callback = function(v) S.PlayerBox = v end,
})

PlayerTab:CreateToggle({
    Name = "Name ESP", CurrentValue = true, Flag = "PName",
    Callback = function(v) S.PlayerName = v end,
})

PlayerTab:CreateToggle({
    Name = "Health Bar", CurrentValue = true, Flag = "PHealth",
    Callback = function(v) S.PlayerHealth = v end,
})

PlayerTab:CreateToggle({
    Name = "Distance", CurrentValue = true, Flag = "PDist",
    Callback = function(v) S.PlayerDistance = v end,
})

PlayerTab:CreateToggle({
    Name = "Tracer Line", CurrentValue = false, Flag = "PTracer",
    Callback = function(v) S.PlayerTracer = v end,
})

PlayerTab:CreateToggle({
    Name = "Team Check (skip teammates)", CurrentValue = false, Flag = "PTeam",
    Callback = function(v) S.PlayerTeamCheck = v end,
})

PlayerTab:CreateSection("Distance")

PlayerTab:CreateSlider({
    Name = "Max Render Distance",
    Range = {50, 2000}, Increment = 50, Suffix = "m",
    CurrentValue = 1000, Flag = "PMaxDist",
    Callback = function(v) S.PlayerMaxDist = v end,
})

PlayerTab:CreateSection("Colors")

PlayerTab:CreateColorPicker({
    Name = "Box Color",
    Color = Color3.fromRGB(255, 50, 50),
    Flag  = "PBoxColor",
    Callback = function(v) S.PlayerBoxColor = v end,
})

PlayerTab:CreateColorPicker({
    Name = "Name Color",
    Color = Color3.fromRGB(255, 255, 255),
    Flag  = "PNameColor",
    Callback = function(v) S.PlayerNameColor = v end,
})

-- ══════════════════════════════════════
--  TAB 2 — NPC ESP
-- ══════════════════════════════════════
local NpcTab = Window:CreateTab("NPC ESP", "cpu")

NpcTab:CreateSection("Master Switch")

NpcTab:CreateToggle({
    Name = "Enable NPC ESP",
    CurrentValue = false, Flag = "NpcESP",
    Callback = function(v)
        S.NpcESP = v
        if not v then
            for _, set in pairs(npcSets) do hideSet(set) end
        end
        Rayfield:Notify({
            Title   = v and "👁 NPC ESP ON" or "👁 NPC ESP OFF",
            Content = v and "Rendering all NPCs in workspace." or "NPC ESP hidden.",
            Duration = 2,
        })
    end,
})

NpcTab:CreateSection("Render Options")

NpcTab:CreateToggle({
    Name = "Box ESP", CurrentValue = true, Flag = "NBox",
    Callback = function(v) S.NpcBox = v end,
})

NpcTab:CreateToggle({
    Name = "Name ESP", CurrentValue = true, Flag = "NName",
    Callback = function(v) S.NpcName = v end,
})

NpcTab:CreateToggle({
    Name = "Health Bar", CurrentValue = true, Flag = "NHealth",
    Callback = function(v) S.NpcHealth = v end,
})

NpcTab:CreateToggle({
    Name = "Distance", CurrentValue = true, Flag = "NDist",
    Callback = function(v) S.NpcDistance = v end,
})

NpcTab:CreateToggle({
    Name = "Tracer Line", CurrentValue = false, Flag = "NTracer",
    Callback = function(v) S.NpcTracer = v end,
})

NpcTab:CreateSection("Distance")

NpcTab:CreateSlider({
    Name = "Max Render Distance",
    Range = {50, 2000}, Increment = 50, Suffix = "m",
    CurrentValue = 500, Flag = "NMaxDist",
    Callback = function(v) S.NpcMaxDist = v end,
})

NpcTab:CreateSection("Colors")

NpcTab:CreateColorPicker({
    Name = "Box Color",
    Color = Color3.fromRGB(255, 165, 0),
    Flag  = "NBoxColor",
    Callback = function(v) S.NpcBoxColor = v end,
})

NpcTab:CreateColorPicker({
    Name = "Name Color",
    Color = Color3.fromRGB(255, 255, 255),
    Flag  = "NNameColor",
    Callback = function(v) S.NpcNameColor = v end,
})

-- ══════════════════════════════════════
--  TAB 3 — SETTINGS
-- ══════════════════════════════════════
local SettingsTab = Window:CreateTab("Settings", "settings")

SettingsTab:CreateSection("Quick Toggle")

SettingsTab:CreateButton({
    Name = "Enable ALL ESP",
    Callback = function()
        S.PlayerESP = true; S.NpcESP = true
        Rayfield:Notify({Title="✅ All ESP ON",Content="Player + NPC ESP enabled.",Duration=3})
    end,
})

SettingsTab:CreateButton({
    Name = "Disable ALL ESP",
    Callback = function()
        S.PlayerESP = false; S.NpcESP = false
        for _, set in pairs(playerSets) do hideSet(set) end
        for _, set in pairs(npcSets)   do hideSet(set) end
        Rayfield:Notify({Title="❌ All ESP OFF",Content="All ESP disabled.",Duration=3})
    end,
})

SettingsTab:CreateButton({
    Name = "Clear All Drawings",
    Callback = function()
        cleanPlayerESP()
        cleanNpcESP()
        Rayfield:Notify({Title="🗑 Cleared",Content="All ESP drawings removed.",Duration=3})
    end,
})

SettingsTab:CreateSection("Box Style")

SettingsTab:CreateSlider({
    Name = "Box Line Thickness",
    Range = {1, 5}, Increment = 1, Suffix = "px",
    CurrentValue = 2, Flag = "BoxThick",
    Callback = function(v)
        -- Update all existing drawing sets
        for _, set in pairs(playerSets) do
            for _, key in ipairs({"boxTop","boxBottom","boxLeft","boxRight"}) do
                set[key].Thickness = v
            end
        end
        for _, set in pairs(npcSets) do
            for _, key in ipairs({"boxTop","boxBottom","boxLeft","boxRight"}) do
                set[key].Thickness = v
            end
        end
    end,
})

SettingsTab:CreateSection("Info")

SettingsTab:CreateButton({
    Name = "Print ESP Stats (Console)",
    Callback = function()
        local pCount = 0; for _ in pairs(playerSets) do pCount = pCount + 1 end
        local nCount = 0; for _ in pairs(npcSets)    do nCount = nCount + 1 end
        local msg = "Player sets: "..pCount.." | NPC sets: "..nCount
        print("[ESP Hub] "..msg)
        Rayfield:Notify({Title="ESP Stats",Content=msg,Duration=4})
    end,
})

-- ─── Done ─────────────────────────────────────────────
Rayfield:Notify({
    Title   = "👁 ESP Hub Loaded!",
    Content = "Go to Player ESP or NPC ESP tab to enable.",
    Duration = 5,
    Image   = 4483362458,
})

print("[ESP Hub] Loaded. Player ESP + NPC ESP ready.")
end -- END loadESP()


-- ═══════════════════════════════════════════════════════
--  KEY GUI
-- ═══════════════════════════════════════════════════════
local function buildKeyGui()
    local sg = Instance.new("ScreenGui")
    sg.Name           = "ESPKeyGui"
    sg.ResetOnSpawn   = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.IgnoreGuiInset = true
    sg.Parent         = LocalPlayer.PlayerGui

    -- Blur
    local blur = Instance.new("BlurEffect")
    blur.Size   = 20
    blur.Parent = game:GetService("Lighting")

    -- Backdrop
    local Backdrop = Instance.new("Frame", sg)
    Backdrop.Size  = UDim2.new(1,0,1,0)
    Backdrop.BackgroundColor3 = Color3.fromRGB(0,0,0)
    Backdrop.BackgroundTransparency = 0.5
    Backdrop.BorderSizePixel = 0

    -- Main frame (starts off-screen top)
    local Frame = Instance.new("Frame", sg)
    Frame.Size             = UDim2.new(0, 460, 0, 330)
    Frame.Position         = UDim2.new(0.5, -230, -0.6, 0)
    Frame.BackgroundColor3 = Color3.fromRGB(10, 10, 15)
    Frame.BorderSizePixel  = 0
    Instance.new("UICorner", Frame).CornerRadius = UDim.new(0, 14)

    local mainStroke = Instance.new("UIStroke", Frame)
    mainStroke.Color     = Color3.fromRGB(100, 60, 220)
    mainStroke.Thickness = 1.8

    -- Title bar
    local TBar = Instance.new("Frame", Frame)
    TBar.Size             = UDim2.new(1,0,0,54)
    TBar.BackgroundColor3 = Color3.fromRGB(18,18,28)
    TBar.BorderSizePixel  = 0
    Instance.new("UICorner", TBar).CornerRadius = UDim.new(0,14)
    local tfix = Instance.new("Frame", TBar)
    tfix.Size             = UDim2.new(1,0,0,14)
    tfix.Position         = UDim2.new(0,0,1,-14)
    tfix.BackgroundColor3 = Color3.fromRGB(18,18,28)
    tfix.BorderSizePixel  = 0

    local TitleLbl = Instance.new("TextLabel", TBar)
    TitleLbl.Size                = UDim2.new(1,0,1,0)
    TitleLbl.BackgroundTransparency = 1
    TitleLbl.Text                = "👁  ESP Hub  —  Key Required"
    TitleLbl.TextColor3          = Color3.fromRGB(255,255,255)
    TitleLbl.Font                = Enum.Font.GothamBold
    TitleLbl.TextSize            = 17

    -- Subtitle
    local Sub = Instance.new("TextLabel", Frame)
    Sub.Size     = UDim2.new(1,-40,0,20)
    Sub.Position = UDim2.new(0,20,0,62)
    Sub.BackgroundTransparency = 1
    Sub.Text      = "Enter your key to access the ESP script."
    Sub.TextColor3 = Color3.fromRGB(150,150,175)
    Sub.Font      = Enum.Font.Gotham
    Sub.TextSize  = 13
    Sub.TextXAlignment = Enum.TextXAlignment.Left

    -- Note (lifetime key warning)
    local NoteLbl = Instance.new("TextLabel", Frame)
    NoteLbl.Size     = UDim2.new(1,-40,0,20)
    NoteLbl.Position = UDim2.new(0,20,0,85)
    NoteLbl.BackgroundTransparency = 1
    NoteLbl.Text      = "⚠️  " .. KEY_CONFIG.Note
    NoteLbl.TextColor3 = Color3.fromRGB(255,200,50)
    NoteLbl.Font      = Enum.Font.GothamBold
    NoteLbl.TextSize  = 12
    NoteLbl.TextXAlignment = Enum.TextXAlignment.Left

    -- Divider
    local div = Instance.new("Frame", Frame)
    div.Size             = UDim2.new(1,-40,0,1)
    div.Position         = UDim2.new(0,20,0,114)
    div.BackgroundColor3 = Color3.fromRGB(40,40,60)
    div.BorderSizePixel  = 0

    -- Textbox background
    local BoxBg = Instance.new("Frame", Frame)
    BoxBg.Size             = UDim2.new(1,-40,0,46)
    BoxBg.Position         = UDim2.new(0,20,0,124)
    BoxBg.BackgroundColor3 = Color3.fromRGB(18,18,28)
    BoxBg.BorderSizePixel  = 0
    Instance.new("UICorner", BoxBg).CornerRadius = UDim.new(0,8)
    local boxStroke = Instance.new("UIStroke", BoxBg)
    boxStroke.Color     = Color3.fromRGB(55,55,80)
    boxStroke.Thickness = 1

    local TextBox = Instance.new("TextBox", BoxBg)
    TextBox.Size               = UDim2.new(1,-20,1,0)
    TextBox.Position           = UDim2.new(0,10,0,0)
    TextBox.BackgroundTransparency = 1
    TextBox.PlaceholderText    = "Paste your key here..."
    TextBox.PlaceholderColor3  = Color3.fromRGB(80,80,105)
    TextBox.Text               = ""
    TextBox.TextColor3         = Color3.fromRGB(255,255,255)
    TextBox.Font               = Enum.Font.GothamBold
    TextBox.TextSize           = 14
    TextBox.ClearTextOnFocus   = false
    TextBox.TextXAlignment     = Enum.TextXAlignment.Left

    -- Status label
    local StatusLbl = Instance.new("TextLabel", Frame)
    StatusLbl.Size     = UDim2.new(1,-40,0,22)
    StatusLbl.Position = UDim2.new(0,20,0,178)
    StatusLbl.BackgroundTransparency = 1
    StatusLbl.Text     = ""
    StatusLbl.TextColor3 = Color3.fromRGB(255,60,60)
    StatusLbl.Font     = Enum.Font.GothamBold
    StatusLbl.TextSize = 13
    StatusLbl.TextXAlignment = Enum.TextXAlignment.Left

    -- GET KEY button
    local GetKeyBtn = Instance.new("TextButton", Frame)
    GetKeyBtn.Size             = UDim2.new(0,190,0,46)
    GetKeyBtn.Position         = UDim2.new(0,20,0,210)
    GetKeyBtn.BackgroundColor3 = Color3.fromRGB(25,25,40)
    GetKeyBtn.Text             = "🔗   Get Key"
    GetKeyBtn.TextColor3       = Color3.fromRGB(255,255,255)
    GetKeyBtn.Font             = Enum.Font.GothamBold
    GetKeyBtn.TextSize         = 14
    GetKeyBtn.BorderSizePixel  = 0
    Instance.new("UICorner", GetKeyBtn).CornerRadius = UDim.new(0,8)
    local gkStroke = Instance.new("UIStroke", GetKeyBtn)
    gkStroke.Color     = Color3.fromRGB(100,60,220)
    gkStroke.Thickness = 1.2

    -- SUBMIT button
    local SubmitBtn = Instance.new("TextButton", Frame)
    SubmitBtn.Size             = UDim2.new(0,190,0,46)
    SubmitBtn.Position         = UDim2.new(0,240,0,210)
    SubmitBtn.BackgroundColor3 = Color3.fromRGB(100,40,200)
    SubmitBtn.Text             = "✅   Submit Key"
    SubmitBtn.TextColor3       = Color3.fromRGB(255,255,255)
    SubmitBtn.Font             = Enum.Font.GothamBold
    SubmitBtn.TextSize         = 14
    SubmitBtn.BorderSizePixel  = 0
    Instance.new("UICorner", SubmitBtn).CornerRadius = UDim.new(0,8)

    -- Footer
    local Footer = Instance.new("TextLabel", Frame)
    Footer.Size     = UDim2.new(1,-40,0,20)
    Footer.Position = UDim2.new(0,20,0,272)
    Footer.BackgroundTransparency = 1
    Footer.Text     = "ESP Hub  •  Key is saved after first entry"
    Footer.TextColor3 = Color3.fromRGB(50,50,70)
    Footer.Font     = Enum.Font.Gotham
    Footer.TextSize = 11
    Footer.TextXAlignment = Enum.TextXAlignment.Center

    -- ── Hover effects ──────────────────────────────────
    GetKeyBtn.MouseEnter:Connect(function()
        TweenService:Create(GetKeyBtn,TweenInfo.new(0.12),
            {BackgroundColor3=Color3.fromRGB(40,40,62)}):Play()
    end)
    GetKeyBtn.MouseLeave:Connect(function()
        TweenService:Create(GetKeyBtn,TweenInfo.new(0.12),
            {BackgroundColor3=Color3.fromRGB(25,25,40)}):Play()
    end)
    SubmitBtn.MouseEnter:Connect(function()
        TweenService:Create(SubmitBtn,TweenInfo.new(0.12),
            {BackgroundColor3=Color3.fromRGB(120,55,230)}):Play()
    end)
    SubmitBtn.MouseLeave:Connect(function()
        TweenService:Create(SubmitBtn,TweenInfo.new(0.12),
            {BackgroundColor3=Color3.fromRGB(100,40,200)}):Play()
    end)

    -- ── GET KEY — copy link to clipboard ───────────────
    GetKeyBtn.MouseButton1Click:Connect(function()
        setclipboard(KEY_CONFIG.KeyLink)
        StatusLbl.TextColor3 = Color3.fromRGB(255,200,50)
        StatusLbl.Text       = "✅ Link copied! Open it in your browser to get the key."
        TweenService:Create(GetKeyBtn,TweenInfo.new(0.08),
            {BackgroundColor3=Color3.fromRGB(55,50,20)}):Play()
        task.wait(0.12)
        TweenService:Create(GetKeyBtn,TweenInfo.new(0.15),
            {BackgroundColor3=Color3.fromRGB(25,25,40)}):Play()
    end)

    -- ── SUBMIT — validate key ──────────────────────────
    SubmitBtn.MouseButton1Click:Connect(function()
        local entered = TextBox.Text:gsub("%s+","")

        if entered == KEY_CONFIG.RealKey then
            -- ✅ CORRECT KEY
            StatusLbl.TextColor3 = Color3.fromRGB(50,230,100)
            StatusLbl.Text       = "✅ Key accepted! Saving & loading ESP..."
            SubmitBtn.Text       = "Loading..."
            TweenService:Create(SubmitBtn,TweenInfo.new(0.2),
                {BackgroundColor3=Color3.fromRGB(25,140,55)}):Play()
            mainStroke.Color = Color3.fromRGB(50,230,100)

            -- Save key so player never needs to enter it again
            saveKey(entered)

            -- Animate frame out
            TweenService:Create(Frame,
                TweenInfo.new(0.4,Enum.EasingStyle.Quad,Enum.EasingDirection.In),
                {Position=UDim2.new(0.5,-230,1.6,0)}):Play()
            task.wait(0.45)
            blur:Destroy()
            sg:Destroy()
            task.wait(0.1)
            loadESP()

        else
            -- ❌ WRONG KEY
            StatusLbl.TextColor3 = Color3.fromRGB(255,60,60)
            StatusLbl.Text       = "❌ Invalid key! Get the correct key from the link."

            -- Shake frame
            local offsets = {-10,10,-8,8,-5,5,0}
            for _, ox in ipairs(offsets) do
                TweenService:Create(Frame,TweenInfo.new(0.04),
                    {Position=UDim2.new(0.5,-230+ox,0.5,-165)}):Play()
                task.wait(0.045)
            end

            -- Flash textbox border red
            TweenService:Create(boxStroke,TweenInfo.new(0.1),
                {Color=Color3.fromRGB(255,60,60)}):Play()
            task.wait(0.6)
            TweenService:Create(boxStroke,TweenInfo.new(0.3),
                {Color=Color3.fromRGB(55,55,80)}):Play()
        end
    end)

    -- ── Slide in ───────────────────────────────────────
    TweenService:Create(Frame,
        TweenInfo.new(0.5,Enum.EasingStyle.Back,Enum.EasingDirection.Out),
        {Position=UDim2.new(0.5,-230,0.5,-165)}):Play()
end

-- ═══════════════════════════════════════════════════════
--  ENTRY POINT
-- ═══════════════════════════════════════════════════════
local saved = loadSavedKey()

if isWhitelisted() then
    -- Whitelisted players skip key entirely
    print("[ESP Hub] Welcome " .. LocalPlayer.Name .. "! Whitelisted.")
    loadESP()

elseif saved == KEY_CONFIG.RealKey then
    -- Key already saved and correct — skip GUI
    print("[ESP Hub] Saved key verified. Loading ESP...")
    loadESP()

else
    -- Show key GUI
    buildKeyGui()
end
