local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- === 状態管理 ===
local isRunning = true
local isManualActive = false
local isOverwriting = false
local isSpeedActive = false
local lastHealth = 100
local friendIndex = 1

-- 幽霊状態（死後操作）
local isGhostMode = false
local ghostStartTime = 0
local GHOST_DURATION = 3600 -- 60分 (秒単位)

-- === 効果音再生 ===
local function playSfx(id)
    local s = Instance.new("Sound")
    s.SoundId = "rbxassetid://" .. id
    s.Volume = 2
    s.Parent = game:GetService("SoundService")
    s:Play()
    s.Ended:Connect(function() s:Destroy() end)
end

-- === 演出 ===
local function playBriefEffect()
    local cc = Lighting:FindFirstChild("KC_CC") or Instance.new("ColorCorrectionEffect", Lighting)
    cc.Name = "KC_CC"
    local blur = Lighting:FindFirstChild("KC_Blur") or Instance.new("BlurEffect", Lighting)
    blur.Name = "KC_Blur"
    
    TweenService:Create(cc, TweenInfo.new(0.1), {Saturation = -2, Contrast = 2}):Play()
    TweenService:Create(blur, TweenInfo.new(0.1), {Size = 20}):Play()
    task.delay(0.2, function()
        TweenService:Create(cc, TweenInfo.new(0.3), {Saturation = 0, Contrast = 0}):Play()
        TweenService:Create(blur, TweenInfo.new(0.3), {Size = 0}):Play()
    end)
end

-- === 安全テレポート ===
local function safeForwardTeleport(distance)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local origin = root.Position
    local direction = root.CFrame.LookVector * distance
    local rayParams = RaycastParams.new()
    rayParams.FilterDescendantsInstances = {char}
    rayParams.FilterType = Enum.RaycastFilterType.Exclude

    local result = Workspace:Raycast(origin, direction, rayParams)
    playSfx("130113322")
    playBriefEffect()

    if result then
        local safePos = result.Position - (root.CFrame.LookVector * 2)
        root.CFrame = CFrame.new(safePos, safePos + root.CFrame.LookVector)
    else
        root.CFrame = root.CFrame * CFrame.new(0, 0, -distance)
    end
end

-- === GUI構築 ===
local MainGui = Instance.new("ScreenGui", PlayerGui)
MainGui.Name = "KC_Ghost_UI"
MainGui.ResetOnSpawn = false

local Container = Instance.new("Frame", MainGui)
Container.Size = UDim2.new(0, 180, 0, 280)
Container.Position = UDim2.new(0.02, 0, 0.4, 0)
Container.BackgroundColor3 = Color3.new(0, 0, 0)
Container.BackgroundTransparency = 0.4
Container.Active = true
Container.Draggable = true
Instance.new("UICorner", Container)

local RestoreBtn = Instance.new("TextButton", MainGui)
RestoreBtn.Size = UDim2.new(0, 40, 0, 40)
RestoreBtn.Position = UDim2.new(0.02, 0, 0.1, 0)
RestoreBtn.Text = "開"
RestoreBtn.BackgroundColor3 = Color3.fromRGB(150, 0, 0)
RestoreBtn.TextColor3 = Color3.new(1, 1, 1)
RestoreBtn.Font = Enum.Font.GothamBold
RestoreBtn.Visible = false
Instance.new("UICorner", RestoreBtn)

local MinimizeBtn = Instance.new("TextButton", Container)
MinimizeBtn.Size = UDim2.new(0, 25, 0, 25)
MinimizeBtn.Position = UDim2.new(0, 5, 0, 2)
MinimizeBtn.Text = "－"
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
MinimizeBtn.TextColor3 = Color3.new(1, 1, 1)
MinimizeBtn.Font = Enum.Font.GothamBold
Instance.new("UICorner", MinimizeBtn)

local Content = Instance.new("Frame", Container)
Content.Size = UDim2.new(1, 0, 1, -35)
Content.Position = UDim2.new(0, 0, 0, 35)
Content.BackgroundTransparency = 1

local Epitaph = Instance.new("TextLabel", MainGui)
Epitaph.Size = UDim2.new(0, 250, 0, 45)
Epitaph.Position = UDim2.new(0.5, -125, 0.02, 0)
Epitaph.BackgroundColor3 = Color3.new(0, 0, 0)
Epitaph.BackgroundTransparency = 0.5
Epitaph.TextColor3 = Color3.new(1, 1, 1)
Epitaph.Text = "運命を監視中..."
Epitaph.Font = Enum.Font.GothamBold
Epitaph.TextWrapped = true
Instance.new("UICorner", Epitaph)

local function createBtn(text, order, color)
    local b = Instance.new("TextButton", Content)
    b.Size = UDim2.new(0.9, 0, 0, 30)
    b.Position = UDim2.new(0.05, 0, 0, (order * 35))
    b.Text = text
    b.BackgroundColor3 = color
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 11
    Instance.new("UICorner", b)
    return b
end

local ManualBtn = createBtn("時飛ばし: OFF", 0, Color3.fromRGB(100, 0, 0))
local ForwardBtn = createBtn("瞬間移動 (75s)", 1, Color3.fromRGB(0, 80, 150))
local SpeedBtn = createBtn("神速＋跳躍: OFF", 2, Color3.fromRGB(200, 100, 0))
local SkyBtn = createBtn("上空(800s)", 3, Color3.fromRGB(0, 120, 120))
local FriendBtn = createBtn("フレンド移動", 4, Color3.fromRGB(0, 120, 0))
local ExitBtn = createBtn("スクリプト終了", 5, Color3.fromRGB(50, 50, 50))

-- === 死後移動ロジック ===
local function getMoveDirection()
    local dir = Vector3.new(0, 0, 0)
    if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + Workspace.CurrentCamera.CFrame.LookVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - Workspace.CurrentCamera.CFrame.LookVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - Workspace.CurrentCamera.CFrame.RightVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + Workspace.CurrentCamera.CFrame.RightVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
    if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then dir = dir - Vector3.new(0, 1, 0) end
    return dir.Unit
end

-- === メインロジック ===
RunService.Heartbeat:Connect(function()
    if not isRunning then return end
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChild("Humanoid")
    if not root or not hum then return end

    -- 1. 死の判定と幽霊モードへの移行
    if hum.Health <= 0 then
        if not isGhostMode then
            isGhostMode = true
            ghostStartTime = tick()
            playSfx("130113322")
            playBriefEffect()
            -- キャラクターがバラバラになるのを防ぐ
            for _, v in pairs(char:GetDescendants()) do
                if v:IsA("Motor6D") then v.Enabled = true end
                if v:IsA("BasePart") then v.CanCollide = false end
            end
        end
    else
        isGhostMode = false -- 生きているなら解除
    end

    -- 2. 幽霊モード中の処理
    if isGhostMode then
        local elapsed = tick() - ghostStartTime
        local remaining = math.max(0, GHOST_DURATION - elapsed)
        
        if remaining > 0 then
            Epitaph.Text = string.format("死後活動中\n残り: %d分 %d秒", math.floor(remaining/60), remaining%60)
            Epitaph.TextColor3 = Color3.new(1, 0.5, 0.5)
            
            -- 移動入力を座標に反映
            local moveDir = getMoveDirection()
            if moveDir.Magnitude > 0 then
                local speed = isSpeedActive and 2 or 0.5
                root.CFrame = root.CFrame + (moveDir * speed)
            end
            root.Velocity = Vector3.zero
            
            -- キャラクターを透明に維持
            for _, v in pairs(char:GetDescendants()) do
                if v:IsA("BasePart") then v.Transparency = 0.6 end
            end
        else
            isRunning = false
            MainGui:Destroy() -- 60分経過で消滅
        end
        return -- 幽霊モード中は以下の通常処理をスキップ
    end

    -- === 通常時の処理 ===
    hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
    
    if isSpeedActive then
        hum.WalkSpeed = 80
        hum.JumpPower = 150
        hum.UseJumpPower = true
    else
        hum.WalkSpeed = 16
        hum.JumpPower = 50
    end

    local active = isManualActive or isOverwriting
    
    for _, v in pairs(char:GetDescendants()) do
        if v:IsA("BasePart") then
            v.Transparency = active and 0.7 or (v.Name == "HumanoidRootPart" and 1 or 0)
            v.CanCollide = not active
        end
    end

    -- 虚空回避
    if root.Position.Y < (Workspace.FallenPartsDestroyHeight + 40) then
        root.CFrame = CFrame.new(0, 100, 0)
        root.Velocity = Vector3.zero
        playSfx("130113322")
    end

    -- ダメージ回避（その場からの離脱）
    if hum.Health < lastHealth or hum.Health <= 15 then
        if not active then
            isOverwriting = true
            playSfx("130113322")
            playBriefEffect()
            root.CFrame = root.CFrame * CFrame.new(math.random(-20, 20), 15, math.random(-20, 20))
            task.delay(2, function() isOverwriting = false end)
        end
    end
    lastHealth = hum.Health

    -- 予知（検知機能を追加）
    local foundThreat = false
    local checkRadius = 50
    local params = OverlapParams.new()
    params.FilterDescendantsInstances = {char}
    params.FilterType = Enum.RaycastFilterType.Exclude

    local results = Workspace:GetPartBoundsInRadius(root.Position, checkRadius, params)
    for _, part in pairs(results) do
        local velocity = part.AssemblyLinearVelocity
        local relativePos = part.Position - root.Position
        
        -- 速度が自分に向かっているか判定
        if velocity.Magnitude > 10 and velocity.Unit:Dot(relativePos.Unit) < -0.5 then
            local model = part:FindFirstAncestorOfClass("Model")
            local p = model and Players:GetPlayerFromCharacter(model)
            local hasTouch = part:FindFirstChildOfClass("TouchTransmitter")
            
            local name = p and ("プレイヤー: "..p.DisplayName) or ("障害物: "..part.Name)
            local danger = hasTouch and "(ダメージあり)" or "(ダメージなし)"
            
            Epitaph.Text = string.format("あなたに接近中: %s %s", name, danger)
            Epitaph.TextColor3 = Color3.new(1, 0.3, 0.3)
            foundThreat = true
            break
        end
    end

    if not foundThreat then
        Epitaph.Text = "運命を監視中..."
        Epitaph.TextColor3 = Color3.new(1, 1, 1)
    end
end)

-- === UIイベント ===
MinimizeBtn.MouseButton1Click:Connect(function() Container.Visible = false RestoreBtn.Visible = true end)
RestoreBtn.MouseButton1Click:Connect(function() RestoreBtn.Visible = false Container.Visible = true end)

ManualBtn.MouseButton1Click:Connect(function()
    isManualActive = not isManualActive
    playBriefEffect()
    playSfx(isManualActive and "130113322" or "155355026")
    ManualBtn.Text = "時飛ばし: " .. (isManualActive and "ON" or "OFF")
    ManualBtn.BackgroundColor3 = isManualActive and Color3.fromRGB(0, 150, 0) or Color3.fromRGB(100, 0, 0)
end)

ForwardBtn.MouseButton1Click:Connect(function() safeForwardTeleport(75) end)

SpeedBtn.MouseButton1Click:Connect(function()
    isSpeedActive = not isSpeedActive
    playSfx("130113322")
    SpeedBtn.Text = "神速＋跳躍: " .. (isSpeedActive and "ON" or "OFF")
    SpeedBtn.BackgroundColor3 = isSpeedActive and Color3.fromRGB(255, 140, 0) or Color3.fromRGB(200, 100, 0)
end)

SkyBtn.MouseButton1Click:Connect(function()
    local root = LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if root then playSfx("130113322") root.CFrame += Vector3.new(0, 800, 0) end
end)

FriendBtn.MouseButton1Click:Connect(function()
    local fl = {}
    for _, p in pairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and LocalPlayer:IsFriendsWith(p.UserId) and p.Character then table.insert(fl, p) end
    end
    if #fl > 0 then
        if friendIndex > #fl then friendIndex = 1 end
        local target = fl[friendIndex].Character:FindFirstChild("HumanoidRootPart")
        if target then
            playSfx("130113322") playBriefEffect()
            LocalPlayer.Character.HumanoidRootPart.CFrame = target.CFrame * CFrame.new(0, 0, 3)
            friendIndex = friendIndex + 1
        end
    end
end)

ExitBtn.MouseButton1Click:Connect(function() isRunning = false MainGui:Destroy() end)
