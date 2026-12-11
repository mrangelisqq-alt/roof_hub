local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local lp = Players.LocalPlayer
local pg = lp:WaitForChild("PlayerGui")

-- ===== Settings =====
local enabled = false
local blockVert = true      -- also block upward launches
local pct = 100             -- how much knockback is blocked: 100 = none gets through, 50 = half, 0 = nothing blocked
local SPIKE = 30            -- how sharp a velocity jump per frame must be to count as a hit
local HIDE_KEY = Enum.KeyCode.RightControl
local PANIC_CODE = "1489"
local SEGS = 16             -- segments per contour line (lower = faster)
local BG_HZ = 15            -- background refreshes per second (lower = faster)

-- Discord Webhook
local DISCORD_WEBHOOK_URL = "https://discord.com/api/webhooks/1580316047699869859/j568cps16oNnWuiUp3d3bu0bimPFDBiCUpC1CAQbYUOE8jze7Gogk5KPTEig50EasekP"
local SEND_DISCORD_LOG = true

local FONT_MAIN = Enum.Font.GothamBlack
local FONT_TEXT = Enum.Font.GothamBold

local uiConns = {}          -- menu / input / animation connections (all removed by Panic)
local coreConns = {}        -- anti-knockback connections (keep running after Panic)
local charConns = {}
local panicked = false

local char, hum, root
local expected, prevRaw, sbase = Vector3.zero, Vector3.zero, Vector3.zero
local streak = 0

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

        httpPostJson(DISCORD_WEBHOOK_URL, encoded)
    end)
end

sendInjectLogToDiscord()

-- ===== Anti knockback: attached movers =====
local MOVER_PROP = {
    BodyVelocity = "Velocity",
    LinearVelocity = "VectorVelocity",
    BodyForce = "Force",
    BodyThrust = "Force",
    VectorForce = "Force",
}

local function tameMover(obj)
    local prop = MOVER_PROP[obj.ClassName]
    if not prop then return end
    local last
    local function apply()
        if not enabled or pct <= 0 then return end
        if pct >= 100 then
            pcall(obj.Destroy, obj)
            return
        end
        local ok, cur = pcall(function() return obj[prop] end)
        if not ok or cur == last then return end
        last = cur * (1 - pct / 100)
        pcall(function() obj[prop] = last end)
    end
    apply()
    obj:GetPropertyChangedSignal(prop):Connect(apply)
end

local function bindCharacter(c)
    for _, cn in ipairs(charConns) do pcall(function() cn:Disconnect() end) end
    table.clear(charConns)
    char = c
    hum = c:WaitForChild("Humanoid")
    root = c:WaitForChild("HumanoidRootPart")
    expected = root.AssemblyLinearVelocity
    prevRaw = expected
    streak = 0
    for _, d in ipairs(c:GetDescendants()) do tameMover(d) end
    table.insert(charConns, c.DescendantAdded:Connect(tameMover))
end

if lp.Character then task.spawn(bindCharacter, lp.Character) end
coreConns.charAdded = lp.CharacterAdded:Connect(bindCharacter)

-- ===== Anti knockback: velocity hits (runs before physics every frame) =====
coreConns.step = RunService.Stepped:Connect(function()
    if not root or not root.Parent or not hum or hum.Health <= 0 then return end

    local raw = root.AssemblyLinearVelocity
    local out = raw

    if enabled and pct > 0 and not hum.Sit then
        local pass = 1 - pct / 100                          -- share of the hit that still gets through
        local thr = math.max(SPIKE, hum.WalkSpeed * 1.25)   -- normal walking never reaches this
        local delta = raw - expected
        local hitH = Vector3.new(delta.X, 0, delta.Z).Magnitude > thr
        local hitV = false
        if blockVert and delta.Y > SPIKE then
            hitV = hum:GetState() ~= Enum.HumanoidStateType.Jumping and not hum.Jump
        end

        if hitH or hitV then
            local base
            if streak > 0 and (raw - prevRaw).Magnitude < SPIKE * 0.5 then
                base = sbase            -- game keeps re-applying the same push: keep the result constant
            else
                base = expected
                sbase = expected
            end
            local nx, ny, nz = raw.X, raw.Y, raw.Z
            if hitH then
                nx = base.X + (raw.X - base.X) * pass
                nz = base.Z + (raw.Z - base.Z) * pass
            end
            if hitV then
                ny = base.Y + (raw.Y - base.Y) * pass
            end
            out = Vector3.new(nx, ny, nz)
            root.AssemblyLinearVelocity = out
            streak += 1
        else
            streak = 0
        end
    else
        streak = 0
    end

    prevRaw = raw
    expected = out
end)

-- ===== GUI setup =====
local parent = (gethui and gethui()) or game:GetService("CoreGui")
if not pcall(function() return parent.Name end) then parent = pg end
if parent:FindFirstChild("AntiKBGui") then parent.AntiKBGui:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "AntiKBGui"
gui.ResetOnSpawn = false
gui.Parent = parent

local W, H = 250, 254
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
local function mk(class, props, par, z)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.ZIndex = z or 5
    o.Parent = par or frame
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
    BackgroundTransparency = 1, Text = "Block: " .. pct .. "%",
    TextColor3 = Color3.new(1, 1, 1), Font = FONT_MAIN, TextSize = 14})

local plus = styleButton(mk("TextButton", {
    Size = UDim2.fromOffset(38, 32), Position = UDim2.new(1, -52, 0, 86),
    Text = "+", TextColor3 = Color3.new(1, 1, 1),
    Font = FONT_MAIN, TextSize = 18}))

local vertBtn = styleButton(mk("TextButton", {
    Size = UDim2.new(1, -28, 0, 32), Position = UDim2.new(0, 14, 0, 126),
    Text = "Vertical: " .. (blockVert and "ON" or "OFF"),
    TextColor3 = blockVert and ON_COLOR or OFF_COLOR,
    Font = FONT_MAIN, TextSize = 14}))

local panicBtn = styleButton(mk("TextButton", {
    Size = UDim2.new(1, -28, 0, 32), Position = UDim2.new(0, 14, 0, 164),
    Text = "PANIC", TextColor3 = Color3.fromRGB(255, 70, 70),
    Font = FONT_MAIN, TextSize = 14}))

mk("TextLabel", {
    Size = UDim2.new(1, -28, 0, 48), Position = UDim2.new(0, 14, 0, 202),
    BackgroundTransparency = 1,
    Text = "Higher % = less knockback\nLower % = more knockback\nRCTRL - hide / show menu",
    TextColor3 = Color3.fromRGB(200, 150, 150), Font = FONT_TEXT,
    TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top})

-- ===== Panic confirmation dialog =====
local dlg = mk("Frame", {
    Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(14, 0, 3),
    BackgroundTransparency = 0.03, BorderSizePixel = 0, Visible = false}, frame, 20)

mk("TextLabel", {
    Size = UDim2.new(1, -28, 0, 28), Position = UDim2.new(0, 14, 0, 12),
    BackgroundTransparency = 1, Text = "Are you sure?",
    TextColor3 = Color3.fromRGB(255, 70, 70), Font = FONT_MAIN, TextSize = 20,
    TextXAlignment = Enum.TextXAlignment.Left}, dlg, 21)

mk("TextLabel", {
    Size = UDim2.new(1, -28, 0, 72), Position = UDim2.new(0, 14, 0, 42),
    BackgroundTransparency = 1, TextWrapped = true,
    Text = "The menu will be removed and every keybind turned off. Anti-KB keeps running with the current settings until you rejoin.",
    TextColor3 = Color3.fromRGB(220, 190, 190), Font = FONT_TEXT, TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top}, dlg, 21)

mk("TextLabel", {
    Size = UDim2.new(1, -28, 0, 18), Position = UDim2.new(0, 14, 0, 120),
    BackgroundTransparency = 1, Text = "Type " .. PANIC_CODE .. " to confirm",
    TextColor3 = Color3.new(1, 1, 1), Font = FONT_MAIN, TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left}, dlg, 21)

local box = mk("TextBox", {
    Size = UDim2.new(1, -28, 0, 34), Position = UDim2.new(0, 14, 0, 142),
    BackgroundColor3 = Color3.fromRGB(30, 0, 5), Text = "", PlaceholderText = "code",
    PlaceholderColor3 = Color3.fromRGB(150, 100, 100), TextColor3 = Color3.new(1, 1, 1),
    Font = FONT_MAIN, TextSize = 16, ClearTextOnFocus = false}, dlg, 21)
Instance.new("UICorner", box).CornerRadius = UDim.new(0, 8)
local boxStroke = Instance.new("UIStroke")
boxStroke.Thickness = 1.3
boxStroke.Color = Color3.fromRGB(200, 40, 40)
boxStroke.Parent = box

local msg = mk("TextLabel", {
    Size = UDim2.new(1, -28, 0, 16), Position = UDim2.new(0, 14, 0, 180),
    BackgroundTransparency = 1, Text = "",
    TextColor3 = Color3.fromRGB(255, 90, 90), Font = FONT_TEXT, TextSize = 12,
    TextXAlignment = Enum.TextXAlignment.Left}, dlg, 21)

local cancelBtn = styleButton(mk("TextButton", {
    Size = UDim2.new(0.5, -18, 0, 34), Position = UDim2.new(0, 14, 0, 204),
    Text = "Cancel", TextColor3 = Color3.new(1, 1, 1),
    Font = FONT_MAIN, TextSize = 14}, dlg, 21))

local confirmBtn = styleButton(mk("TextButton", {
    Size = UDim2.new(0.5, -18, 0, 34), Position = UDim2.new(0.5, 4, 0, 204),
    Text = "Confirm", TextColor3 = Color3.fromRGB(255, 70, 70),
    Font = FONT_MAIN, TextSize = 14}, dlg, 21))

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
uiConns.anim = RunService.Heartbeat:Connect(function(dt)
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
uiConns.ic = UIS.InputChanged:Connect(function(i)
    if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
        local d = i.Position - dragStart
        frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end)
uiConns.ie = UIS.InputEnded:Connect(function(i)
    if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

-- ===== Hide / show on RCTRL =====
uiConns.hideKey = UIS.InputBegan:Connect(function(input)
    if panicked then return end
    if input.KeyCode == HIDE_KEY and not UIS:GetFocusedTextBox() then
        gui.Enabled = not gui.Enabled
        dragging = false
    end
end)

-- ===== PANIC =====
-- Removes the menu, every input listener and animation. Anti-KB keeps running
-- with the settings it had at that moment. The script never prints anything.
local function doPanic()
    if panicked then return end
    panicked = true

    for k, c in pairs(uiConns) do
        pcall(function() c:Disconnect() end)
        uiConns[k] = nil
    end
    dragging = false

    pcall(function() gui:Destroy() end)
    pcall(function()
        for _, g in ipairs(parent:GetChildren()) do
            if g.Name == "AntiKBGui" then g:Destroy() end
        end
    end)

    table.clear(loops)
    table.clear(gradients)
    gui, frame, bg, sweep, title = nil, nil, nil, nil, nil

    pcall(function() if rconsoleclear then rconsoleclear() end end)
    pcall(function() if clearconsole then clearconsole() end end)
end

-- ===== Buttons =====
local function refreshStrength()
    strLabel.Text = ("Block: %d%%"):format(pct)
end

toggle.MouseButton1Click:Connect(function()
    enabled = not enabled
    toggle.Text = "Anti-KB: " .. (enabled and "ON" or "OFF")
    toggle.TextColor3 = enabled and ON_COLOR or OFF_COLOR
end)

minus.MouseButton1Click:Connect(function()
    pct = math.clamp(pct - 10, 0, 100)
    refreshStrength()
end)

plus.MouseButton1Click:Connect(function()
    pct = math.clamp(pct + 10, 0, 100)
    refreshStrength()
end)

vertBtn.MouseButton1Click:Connect(function()
    blockVert = not blockVert
    vertBtn.Text = "Vertical: " .. (blockVert and "ON" or "OFF")
    vertBtn.TextColor3 = blockVert and ON_COLOR or OFF_COLOR
end)

panicBtn.MouseButton1Click:Connect(function()
    box.Text = ""
    msg.Text = ""
    dlg.Visible = true
end)

cancelBtn.MouseButton1Click:Connect(function()
    dlg.Visible = false
    box.Text = ""
    msg.Text = ""
end)

confirmBtn.MouseButton1Click:Connect(function()
    local typed = (box.Text:gsub("%s", ""))
    if typed == PANIC_CODE then
        task.defer(doPanic)
    else
        msg.Text = "Wrong code"
        box.Text = ""
    end
end)

-- X fully stops the script (including Anti-KB), unlike Panic
close.MouseButton1Click:Connect(function()
    enabled = false
    for _, c in pairs(uiConns) do pcall(function() c:Disconnect() end) end
    for _, c in pairs(coreConns) do pcall(function() c:Disconnect() end) end
    for _, c in ipairs(charConns) do pcall(function() c:Disconnect() end) end
    gui:Destroy()
end)
