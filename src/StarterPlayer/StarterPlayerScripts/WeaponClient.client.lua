-- LocalScript: StarterPlayer > StarterPlayerScripts > WeaponClient  (sostituisce la versione precedente)
-- Comandi: clic = spara | R = ricarica | 1/2/3 = primaria/secondaria/mischia
--          Shift = sprint | F = cibo | G = medikit | B = menu equipaggiamento (LoadoutMenu)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local Config = require(ReplicatedStorage:WaitForChild("WeaponConfig"))
local Strings = require(ReplicatedStorage:WaitForChild("Strings"))

local weaponRemotes = ReplicatedStorage:WaitForChild("WeaponRemotes")
local fireRemote = weaponRemotes:WaitForChild("Fire")
local reloadRemote = weaponRemotes:WaitForChild("Reload")
local switchRemote = weaponRemotes:WaitForChild("Switch")
local syncRemote = weaponRemotes:WaitForChild("Sync")
local ammoRemote = weaponRemotes:WaitForChild("AmmoUpdate")
local hitRemote = weaponRemotes:WaitForChild("HitMarker")

local loadoutRemotes = ReplicatedStorage:WaitForChild("LoadoutRemotes")
local sprintRemote = loadoutRemotes:WaitForChild("Sprint")
local useItemRemote = loadoutRemotes:WaitForChild("UseItem")

local announceRemote = ReplicatedStorage:WaitForChild("MatchRemotes"):WaitForChild("Announce")

local currentName = nil
local ammo, reserve, reloading = 0, 0, false
local holding = false
local lastShot = 0

-- ===== HUD =====
local gui = Instance.new("ScreenGui")
gui.Name = "CombatHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local function makeLabel(size, position, anchor, textSize, alignment)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = anchor
	label.Position = position
	label.Size = size
	label.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
	label.BackgroundTransparency = 0.5
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = textSize
	label.TextXAlignment = alignment
	label.Text = ""
	label.Parent = gui
	return label
end

local ammoLabel = makeLabel(UDim2.fromOffset(300, 64), UDim2.new(1, -24, 1, -24), Vector2.new(1, 1), 22, Enum.TextXAlignment.Center)
local statusLabel = makeLabel(UDim2.fromOffset(380, 84), UDim2.new(0, 24, 1, -24), Vector2.new(0, 1), 17, Enum.TextXAlignment.Left)

local crosshair = Instance.new("Frame")
crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
crosshair.Position = UDim2.fromScale(0.5, 0.5)
crosshair.Size = UDim2.fromOffset(6, 6)
crosshair.BackgroundColor3 = Color3.new(1, 1, 1)
crosshair.BorderSizePixel = 0
crosshair.Parent = gui

local announceLabel = Instance.new("TextLabel")
announceLabel.AnchorPoint = Vector2.new(0.5, 0)
announceLabel.Position = UDim2.new(0.5, 0, 0, 80)
announceLabel.Size = UDim2.fromOffset(700, 50)
announceLabel.BackgroundTransparency = 1
announceLabel.TextColor3 = Color3.new(1, 1, 1)
announceLabel.TextStrokeTransparency = 0.4
announceLabel.Font = Enum.Font.GothamBold
announceLabel.TextSize = 28
announceLabel.Text = ""
announceLabel.Parent = gui

local function refreshAmmo()
	if not currentName then
		ammoLabel.Text = ""
		return
	end
	local cfg = Config[currentName]
	local hint = Strings.Get("hud.slots_hint")
	local weaponName = Strings.Get("weapon." .. currentName)
	if cfg.Infinite then
		ammoLabel.Text = weaponName .. "\n" .. hint
	elseif reloading then
		ammoLabel.Text = Strings.Get("hud.reloading", weaponName) .. "\n" .. hint
	else
		ammoLabel.Text = Strings.Get("hud.ammo", weaponName, ammo, reserve) .. "\n" .. hint
	end
end

local function refreshStatus()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hp = humanoid and math.floor(humanoid.Health + 0.5) or 0
	local armorKey = player:GetAttribute("ArmorName") or "Nessuna"
	local armorName = Strings.Get("armor." .. armorKey)

	statusLabel.Text = table.concat({
		Strings.Get("hud.hp_stamina", hp, player:GetAttribute("Stamina") or 0),
		Strings.Get("hud.armor", armorName, player:GetAttribute("ArmorIntegrity") or 0),
		Strings.Get("hud.weight", player:GetAttribute("Weight") or 0, player:GetAttribute("SpeedPercent") or 100),
		Strings.Get("hud.supplies", player:GetAttribute("Food") or 0, player:GetAttribute("Medikit") or 0),
	}, "\n")
end

ammoRemote.OnClientEvent:Connect(function(_, weaponName, newAmmo, newReserve, isReloading)
	currentName, ammo, reserve, reloading = weaponName, newAmmo, newReserve, isReloading
	refreshAmmo()
end)

hitRemote.OnClientEvent:Connect(function(isHead)
	crosshair.BackgroundColor3 = isHead and Color3.fromRGB(255, 200, 0) or Color3.fromRGB(255, 60, 60)
	task.delay(0.12, function()
		crosshair.BackgroundColor3 = Color3.new(1, 1, 1)
	end)
end)

local announceId = 0
-- il server manda una chiave di Strings (+ argomenti): qui diventa testo
announceRemote.OnClientEvent:Connect(function(key, ...)
	announceId += 1
	local myId = announceId
	announceLabel.Text = Strings.Get(key, ...)
	task.delay(4, function()
		if announceId == myId then
			announceLabel.Text = ""
		end
	end)
end)

-- ===== Sparo =====
local function getTarget()
	local mouse = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character }
	local result = workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
	if result then
		return result.Position
	end
	return ray.Origin + ray.Direction * 2000
end

local function tryFire()
	if not currentName or reloading or player:GetAttribute("MenuOpen") then
		return
	end
	local cfg = Config[currentName]
	if not cfg.Infinite and ammo <= 0 then
		return
	end
	local now = os.clock()
	if now - lastShot < cfg.FireRate then
		return
	end
	lastShot = now
	fireRemote:FireServer(getTarget()) -- munizioni e danni li gestisce il server
end

-- ===== Comandi =====
local slotKeys = {
	[Enum.KeyCode.One] = "Primary",
	[Enum.KeyCode.Two] = "Secondary",
	[Enum.KeyCode.Three] = "Melee",
}

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		holding = true
		tryFire()
	elseif input.KeyCode == Enum.KeyCode.R then
		reloadRemote:FireServer()
	elseif slotKeys[input.KeyCode] then
		switchRemote:FireServer(slotKeys[input.KeyCode])
	elseif input.KeyCode == Enum.KeyCode.LeftShift then
		sprintRemote:FireServer(true)
	elseif input.KeyCode == Enum.KeyCode.F then
		useItemRemote:FireServer("Food")
	elseif input.KeyCode == Enum.KeyCode.G then
		useItemRemote:FireServer("Medikit")
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		holding = false
	elseif input.KeyCode == Enum.KeyCode.LeftShift then
		sprintRemote:FireServer(false)
	end
end)

RunService.RenderStepped:Connect(function()
	refreshStatus()
	if holding and currentName and Config[currentName].Auto then
		tryFire()
	end
end)

-- chiede al server lo stato delle munizioni all'avvio e ad ogni respawn
syncRemote:FireServer()
player.CharacterAdded:Connect(function()
	task.wait(0.5)
	syncRemote:FireServer()
end)
