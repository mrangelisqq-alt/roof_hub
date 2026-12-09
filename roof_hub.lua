local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local lp = Players.LocalPlayer
local pg = lp:WaitForChild("PlayerGui")

-- ===== Settings =====
local enabled = false
local blockVert = false
local strength = 0.7
local SPIKE = 30
local HIDE_KEY = Enum.KeyCode.RightControl
local SEGS = 16           -- segments per contour line (lower = faster)
local BG_HZ = 15          -- background refreshes per second (lower = faster)

-- Discord Webhook
local DISCORD_WEBHOOK_URL = "https://discord.com/api/webhooks/1580316047699869859/j568cps16oNnWuiUp3d3bu0bimPFDBiCUpC1CAQbYUOE8jze7Gogk5KPTEig50EasekP"
local SEND_DISCORD_LOG = true

-- fonts (change these to try other looks)
local FONT_MAIN = Enum.Font.GothamBlack   -- titles and buttons
local FONT_TEXT = Enum.Font.GothamBold    -- small text

local char, hum, root
local prevHoriz = Vector3.zero
local prevY = 0
local conns = {}

-- ===== Discord Logger =====
local function getExecutorName()
    if type(identifyexecutor) == "function" then
        local ok, name, ver = pcall(identifyexecutor)
        if ok and type(name) == "string" and name ~= "" then
            return ver and tostring(ver) ~= "" and (name .. " " .. tostring(ver)) or name
        end
    end
    if type(getexecutorname) == "function" then
        local ok, name = pcall(getexecutorname)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    return "Unknown"
end

local function httpPostJson(url, jsonBody)
    local reqFn = (syn and syn.request)
        or (http and http.request)
        or http_request
        or request

    if type(reqFn) == "function" then
        local ok, res = pcall(reqFn, {
            Url = url,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = jsonBody,
        })
        if ok and res then return true end
    end

    local okHttp = pcall(function()
        HttpService:PostAsync(url, jsonBody, Enum.HttpContentType.ApplicationJson, false)
    end)
    return okHttp
end

local function sendInjectLogToDiscord()
    if not SEND_DISCORD_LOG then return end
    if type(DISCORD_WEBHOOK_URL) ~= "string" or DISCORD_WEBHOOK_URL == "" or not DISCORD_WEBHOOK_URL:find("^https://") then
        warn("[AntiKB] Укажи DISCORD_WEBHOOK_URL в настройках скрипта для отправки логов в Discord.")
        return
    end

    task.spawn(function()
        local executorName = getExecutorName()
        local timeStr = os.date("%Y-%m-%d %H:%M:%S")
        local payload = {
            username = "Script Injector Logger",
            embeds = {
                {
                    title = "Script Injected (Anti-KB)",
                    color = 16724787,
                    fields = {
                        { name = "Player", value = string.format("%s (@%s)", lp.DisplayName, lp.Name), inline = true },
                        { name = "UserId", value = tostring(lp.UserId), inline = true },
                        { name = "Executor", value = tostring(executorName), inline = true },
                        { name = "PlaceId", value = tostring(game.PlaceId), inline = true },
                        { name = "JobId", value = tostring(game.JobId), inline = false },
                        { name = "Time", value = tostring(timeStr), inline = true },
                    },
                },
            },
        }

        local okEncode, encoded = pcall(function()
            return HttpService:JSONEncode(payload)
        end)
        if not okEncode or not encoded then return end

        local sent = httpPostJson(DISCORD_WEBHOOK_URL, encoded)
        if not sent then
            warn("[AntiKB] Не удалось отправить вебхук в Discord (проверь URL или доступность HTTP-функции инжектора).")
        end
    end)
end

sendInjectLogToDiscord()

-- ===== Logic =====
local function scaleMover(obj)
    if not enabled then return end
    task.defer(function()
        pcall(function()
            if obj:IsA("BodyVelocity") then
                obj.Velocity = obj.Velocity * (1 - strength)
            elseif obj:IsA("LinearVelocity") then
                obj.VectorVelocity = obj.VectorVelocity * (1 - strength)
            end
        end)
    end)
end

local function bindCharacter(c)
    char = c
    hum = c:WaitForChild("Humanoid")
    root = c:WaitForChild("HumanoidRootPart")
    prevHoriz = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
    prevY = root.AssemblyLinearVelocity.Y
    if conns.added then conns.added:Disconnect() end
    conns.added = root.ChildAdded:Connect(scaleMover)
end

if lp.Character then task.spawn(bindCharacter, lp.Character) end
conns.charAdded = lp.CharacterAdded:Connect(bindCharacter)

conns.heartbeat = RunService.Heartbeat:Connect(function()
    if not root or not hum or hum.Health <= 0 then return end

    local v = root.AssemblyLinearVelocity
    local horiz = Vector3.new(v.X, 0, v.Z)

    if enabled and not hum.Sit then
        local dv = horiz - prevHoriz
        local newHoriz = horiz
        local newY = v.Y
        local changed = false

        if dv.Magnitude > SPIKE then
            newHoriz = prevHoriz + dv * (1 - strength)
            changed = true
        end

        if blockVert then
            local dy = v.Y - prevY
            if dy > SPIKE and hum:GetState() ~= Enum.HumanoidStateType.Jumping then
                newY = prevY + dy * (1 - strength)
                changed = true
            end
        end

        if changed then
            root.AssemblyLinearVelocity = Vector3.new(newHoriz.X, newY, newHoriz.Z)
            v = root.AssemblyLinearVelocity
            horiz = Vector3.new(v.X, 0, v.Z)
        end
    end

    prevHoriz = horiz
    prevY = v.Y
end)

-- ===== GUI setup =====
local parent = (gethui and gethui()) or game:GetService("CoreGui")
if not pcall(function() return parent.Name end) then parent = pg end
if parent:FindFirstChild("AntiKBGui") then parent.AntiKBGui:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "AntiKBGui"
gui.ResetOnSpawn = false
gui.Parent = parent

local W, H = 250, 232
local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(W, H)
frame.Position = UDim2.new(0, 40, 0.5, 100)
frame.BackgroundColor3 = Color3.new(1, 1, 1)
frame.BorderSizePixel = 0
frame.ClipsDescendants = true
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)

local bgGrad = Instance.new("UIGradient")
bgGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(38, 0, 4)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(8, 0, 1)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(28, 0, 3)),
})
bgGrad.Rotation = 60
bgGrad.Parent = frame

local RED_SHIMMER = ColorSequence.new({
    ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 40, 40)),
    ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 150, 90)),
    ColorSequenceKeypoint.new(0.65, Color3.fromRGB(150, 0, 20)),
    ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 40, 40)),
})
local gradients = {}
local function addShimmer(obj)
    local g = Instance.new("UIGradient")
    g.Color = RED_SHIMMER
    g.Parent = obj
    table.insert(gradients, g)
    return g
end

local border = Instance.new("UIStroke")
border.Thickness = 1.8
border.Color = Color3.new(1, 1, 1)
border.Parent = frame
addShimmer(border)

-- ===== Animated topographic background =====
local bg = Instance.new("Frame")
bg.Size = UDim2.fromScale(1, 1)
bg.BackgroundTransparency = 1
bg.ClipsDescendants = true
bg.ZIndex = 1
bg.Parent = frame

-- precomputed trig (computed once, not every frame)
local COS, SIN, A2, A3, A5 = {}, {}, {}, {}, {}
for k = 0, SEGS do
    local th = (k % SEGS) / SEGS * math.pi * 2
    COS[k], SIN[k] = math.cos(th), math.sin(th)
    A2[k], A3[k], A5[k] = 2 * th, 3 * th, 5 * th
end

local blobs = {
    {x = 0.10, y = 0.20, r = 12, n = 5, step = 15, seed = 0},
    {x = 0.90, y = 0.52, r = 10, n = 5, step = 15, seed = 2},
    {x = 0.30, y = 0.98, r = 14, n = 4, step = 16, seed = 4},
    {x = 0.82, y = 0.00, r = 10, n = 4, step = 14, seed = 6},
}

local loops = {}
for _, b in ipairs(blobs) do
    for i = 1, b.n do
        local segs = table.create(SEGS)
        for k = 1, SEGS do
            local s = Instance.new("Frame")
            s.AnchorPoint = Vector2.new(0.5, 0.5)
            s.BorderSizePixel = 0
            s.BackgroundColor3 = Color3.fromRGB(200, 20, 30)
            s.ZIndex = 1
            s.Parent = bg
            segs[k] = s
        end
        table.insert(loops, {
            b = b, i = i, segs = segs,
            px = table.create(SEGS + 1, 0), py = table.create(SEGS + 1, 0),
            lastWave = -1,
        })
    end
end

-- sweeping light highlight
local sweep = Instance.new("Frame")
sweep.Size = UDim2.fromScale(1.6, 1.6)
sweep.Position = UDim2.fromScale(-0.3, -0.3)
sweep.BackgroundColor3 = Color3.fromRGB(255, 70, 60)
sweep.BorderSizePixel = 0
sweep.ZIndex = 2
sweep.Parent = frame
local sweepGrad = Instance.new("UIGradient")
sweepGrad.Rotation = 30
sweepGrad.Transparency = NumberSequence.new({
    NumberSequenceKeypoint.new(0.00, 1),
    NumberSequenceKeypoint.new(0.42, 1),
    NumberSequenceKeypoint.new(0.50, 0.86),
    NumberSequenceKeypoint.new(0.58, 1),
    NumberSequenceKeypoint.new(1.00, 1),
})
sweepGrad.Parent = sweep

-- ===== UI helpers =====
local function mk(class, props)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.ZIndex = 5
    o.Parent = frame
    return o
end

local function styleButton(b)
    b.AutoButtonColor = false
    b.BackgroundColor3 = Color3.fromRGB(20, 0, 2)
    b.BackgroundTransparency = 0.2
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
    local s = Instance.new("UIStroke")
    s.Thickness = 1.3
    s.Color = Color3.new(1, 1, 1)
    s.Transparency = 0.2
    s.Parent = b
    addShimmer(s)
    b.MouseEnter:Connect(function() b.BackgroundColor3 = Color3.fromRGB(70, 0, 8) end)
    b.MouseLeave:Connect(function() b.BackgroundColor3 = Color3.fromRGB(20, 0, 2) end)
    return b
end

local ON_COLOR, OFF_COLOR = Color3.fromRGB(255, 85, 75), Color3.fromRGB(225, 215, 215)

-- ===== Widgets =====
local title = mk("TextLabel", {
    Size = UDim2.new(1, -40, 0, 30), Position = UDim2.new(0, 14, 0, 2),
    BackgroundTransparency = 1, Text = "Best roof script",
    TextColor3 = Color3.new(1, 1, 1), Font = FONT_MAIN,
    TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left})
addShimmer(title)

local close = styleButton(mk("TextButton", {
    Size = UDim2.fromOffset(24, 24), Position = UDim2.new(1, -32, 0, 5),
    Text = "X", TextColor3 = Color3.new(1, 1, 1),
    Font = FONT_MAIN, TextSize = 13}))

local toggle = styleButton(mk("TextButton", {
    Size = UDim2.new(1, -28, 0, 38), Position = UDim2.new(0, 14, 0, 40),
    Text = "Anti-KB: OFF", TextColor3 = OFF_COLOR,
    Font = FONT_MAIN, TextSize = 16}))

local minus = styleButton(mk("TextButton", {
    Size = UDim2.fromOffset(38, 32), Position = UDim2.new(0, 14, 0, 86),
    Text = "-", TextColor3 = Color3.new(1, 1, 1),
    Font = FONT_MAIN, TextSize = 18}))

local strLabel = mk("TextLabel", {
    Size = UDim2.new(1, -124, 0, 32), Position = UDim2.new(0, 58, 0, 86),
    BackgroundTransparency = 1, Text = "Block: 70%",
    TextColor3 = Color3.new(1, 1, 1), Font = FONT_MAIN, TextSize = 14})

local plus = styleButton(mk("TextButton", {
    Size = UDim2.fromOffset(38, 32), Position = UDim2.new(1, -52, 0, 86),
    Text = "+", TextColor3 = Color3.new(1, 1, 1),
    Font = FONT_MAIN, TextSize = 18}))

local vertBtn = styleButton(mk("TextButton", {
    Size = UDim2.new(1, -28, 0, 32), Position = UDim2.new(0, 14, 0, 126),
    Text = "Vertical: OFF", TextColor3 = OFF_COLOR,
    Font = FONT_MAIN, TextSize = 14}))

mk("TextLabel", {
    Size = UDim2.new(1, -28, 0, 56), Position = UDim2.new(0, 14, 0, 166),
    BackgroundTransparency = 1,
    Text = "Higher % = less knockback\nLower % = more knockback\nRCTRL - hide / show menu",
    TextColor3 = Color3.fromRGB(200, 150, 150), Font = FONT_TEXT,
    TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top})

-- ===== Contour animation =====
local DARK, BRIGHT = Color3.fromRGB(110, 0, 12), Color3.fromRGB(255, 70, 55)
local sin, cos, sqrt, atan2, deg = math.sin, math.cos, math.sqrt, math.atan2, math.deg

local function updateLoop(L, t)
    local b, i = L.b, L.i
    local R = b.r + (i - 1) * b.step
    local cx = b.x * W + sin(t * 0.25 + b.seed) * 10
    local cy = b.y * H + cos(t * 0.21 + b.seed) * 9
    local px, py = L.px, L.py

    local p2 = t * 0.40 + b.seed + i * 0.30
    local p3 = -t * 0.30 + b.seed * 1.7
    local p5 = t * 0.50 + i

    for k = 0, SEGS do
        local wob = 1 + 0.18 * sin(A2[k] + p2) + 0.12 * sin(A3[k] + p3) + 0.07 * sin(A5[k] + p5)
        px[k + 1] = cx + COS[k] * R * wob * 1.25
        py[k + 1] = cy + SIN[k] * R * wob * 0.90
    end

    local wave = 0.5 + 0.5 * sin(t * 1.6 - i * 0.7 + b.seed)
    local recolor = math.abs(wave - L.lastWave) > 0.05
    local col, tr
    if recolor then
        L.lastWave = wave
        col = DARK:Lerp(BRIGHT, wave)
        tr = 0.72 - 0.5 * wave + (i / b.n) * 0.12
    end

    local segs = L.segs
    for k = 1, SEGS do
        local ax, ay, cxp, cyp = px[k], py[k], px[k + 1], py[k + 1]
        local dx, dy = cxp - ax, cyp - ay
        local s = segs[k]
        s.Size = UDim2.fromOffset(sqrt(dx * dx + dy * dy) + 1, 1.3)
        s.Position = UDim2.fromOffset((ax + cxp) * 0.5, (ay + cyp) * 0.5)
        s.Rotation = deg(atan2(dy, dx))
        if recolor then
            s.BackgroundColor3 = col
            s.BackgroundTransparency = tr
        end
    end
end

local t0 = os.clock()
for _, L in ipairs(loops) do updateLoop(L, 0) end

local carry, idx = 0, 1
conns.anim = RunService.Heartbeat:Connect(function(dt)
    if not gui.Enabled then return end
    local t = os.clock() - t0

    local rot = (t * 40) % 360
    for _, g in ipairs(gradients) do g.Rotation = rot end
    sweepGrad.Offset = Vector2.new(((t * 0.22) % 2) - 1, 0)

    carry += #loops * dt * BG_HZ
    local n = math.floor(carry)
    if n < 1 then return end
    carry -= n
    n = math.min(n, #loops)
    for _ = 1, n do
        updateLoop(loops[idx], t)
        idx = idx % #loops + 1
    end
end)

-- ===== Dragging =====
local dragging, dragStart, startPos
title.InputBegan:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
        dragging, dragStart, startPos = true, i.Position, frame.Position
    end
end)
conns.ic = UIS.InputChanged:Connect(function(i)
    if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
        local d = i.Position - dragStart
        frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end)
conns.ie = UIS.InputEnded:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

-- ===== Hide / show on RCTRL =====
conns.hideKey = UIS.InputBegan:Connect(function(input)
    if input.KeyCode == HIDE_KEY and not UIS:GetFocusedTextBox() then
        gui.Enabled = not gui.Enabled
        dragging = false
    end
end)

-- ===== Buttons =====
local function refreshStrength()
    strLabel.Text = ("Block: %d%%"):format(math.floor(strength * 100 + 0.5))
end

toggle.MouseButton1Click:Connect(function()
    enabled = not enabled
    toggle.Text = "Anti-KB: " .. (enabled and "ON" or "OFF")
    toggle.TextColor3 = enabled and ON_COLOR or OFF_COLOR
end)

minus.MouseButton1Click:Connect(function()
    strength = math.max(0, strength - 0.1)
    refreshStrength()
end)

plus.MouseButton1Click:Connect(function()
    strength = math.min(1, strength + 0.1)
    refreshStrength()
end)

vertBtn.MouseButton1Click:Connect(function()
    blockVert = not blockVert
    vertBtn.Text = "Vertical: " .. (blockVert and "ON" or "OFF")
    vertBtn.TextColor3 = blockVert and ON_COLOR or OFF_COLOR
end)

close.MouseButton1Click:Connect(function()
    enabled = false
    for _, c in pairs(conns) do pcall(function() c:Disconnect() end) end
    gui:Destroy()
end)
