-- LocalScript: StarterPlayer > StarterPlayerScripts > LoadoutMenu
-- Menu equipaggiamento (tasto B): scegli una classe preimpostata e personalizzala.
-- Il peso e la velocità risultanti si vedono in tempo reale; il server ricontrolla tutto.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer

local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local WeaponConfig = require(ReplicatedStorage:WaitForChild("WeaponConfig"))
local Strings = require(ReplicatedStorage:WaitForChild("Strings"))
local remotes = ReplicatedStorage:WaitForChild("LoadoutRemotes")
local setLoadoutRemote = remotes:WaitForChild("SetLoadout")
local resultRemote = remotes:WaitForChild("LoadoutResult")

-- ===== Dati =====
local function weaponNames(slot)
	local list = {}
	for name, cfg in pairs(WeaponConfig) do
		if cfg.Slot == slot then
			table.insert(list, name)
		end
	end
	table.sort(list)
	return list
end

local armorList = EquipmentConfig.ArmorOrder
local primaryList = weaponNames("Primary")
local secondaryList = weaponNames("Secondary")
local meleeList = weaponNames("Melee")

local loadout = table.clone(EquipmentConfig.Presets.Assault)

-- ===== Utilità UI =====
local function create(className, props, parent)
	local instance = Instance.new(className)
	for key, value in pairs(props) do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

local function makeText(parent, text, position, size, textSize, align, color)
	return create("TextLabel", {
		BackgroundTransparency = 1,
		Text = text,
		Position = position,
		Size = size,
		TextSize = textSize,
		Font = Enum.Font.Gotham,
		TextColor3 = color or Color3.new(1, 1, 1),
		TextXAlignment = align or Enum.TextXAlignment.Left,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, parent)
end

local function makeButton(parent, text, position, size, onClick)
	local button = create("TextButton", {
		Text = text,
		Position = position,
		Size = size,
		BackgroundColor3 = Color3.fromRGB(45, 52, 66),
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		AutoButtonColor = true,
	}, parent)
	create("UICorner", { CornerRadius = UDim.new(0, 6) }, button)
	button.Activated:Connect(onClick)
	return button
end

-- ===== Finestra =====
local gui = create("ScreenGui", { Name = "LoadoutMenu", ResetOnSpawn = false, IgnoreGuiInset = true }, player:WaitForChild("PlayerGui"))

local panel = create("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(600, 430),
	BackgroundColor3 = Color3.fromRGB(20, 24, 32),
	BackgroundTransparency = 0.05,
	Visible = false,
}, gui)
create("UICorner", { CornerRadius = UDim.new(0, 10) }, panel)

makeText(panel, Strings.Get("menu.title"), UDim2.fromOffset(16, 12), UDim2.fromOffset(300, 28), 22, nil, Color3.fromRGB(120, 200, 255)).Font = Enum.Font.GothamBold

local descLabel = makeText(panel, "", UDim2.fromOffset(16, 285), UDim2.fromOffset(165, 130), 14, nil, Color3.fromRGB(190, 200, 215))
local weightLabel = makeText(panel, "", UDim2.fromOffset(190, 340), UDim2.fromOffset(400, 24), 16)
local statusText = makeText(panel, "", UDim2.fromOffset(190, 366), UDim2.fromOffset(400, 20), 14, nil, Color3.fromRGB(190, 200, 215))

local refresh -- definita sotto

-- Righe "< valore >"
local rowY = 50
local rowRefreshers = {}

local function addCycleRow(title, list, key, displayOf)
	local y = rowY
	rowY += 40
	makeText(panel, title, UDim2.fromOffset(190, y + 6), UDim2.fromOffset(120, 24), 16)
	local value = makeText(panel, "", UDim2.fromOffset(349, y + 6), UDim2.fromOffset(150, 24), 16, Enum.TextXAlignment.Center)

	local function step(direction)
		local index = table.find(list, loadout[key]) or 1
		index = (index - 1 + direction) % #list + 1
		loadout[key] = list[index]
		refresh()
	end
	makeButton(panel, "<", UDim2.fromOffset(315, y), UDim2.fromOffset(30, 32), function() step(-1) end)
	makeButton(panel, ">", UDim2.fromOffset(503, y), UDim2.fromOffset(30, 32), function() step(1) end)

	table.insert(rowRefreshers, function()
		value.Text = displayOf(loadout[key])
	end)
end

local function addCounterRow(title, key, max)
	local y = rowY
	rowY += 40
	makeText(panel, title, UDim2.fromOffset(190, y + 6), UDim2.fromOffset(120, 24), 16)
	local value = makeText(panel, "", UDim2.fromOffset(349, y + 6), UDim2.fromOffset(150, 24), 16, Enum.TextXAlignment.Center)

	makeButton(panel, "-", UDim2.fromOffset(315, y), UDim2.fromOffset(30, 32), function()
		loadout[key] = math.max(0, loadout[key] - 1)
		refresh()
	end)
	makeButton(panel, "+", UDim2.fromOffset(503, y), UDim2.fromOffset(30, 32), function()
		loadout[key] = math.min(max, loadout[key] + 1)
		refresh()
	end)

	table.insert(rowRefreshers, function()
		value.Text = tostring(loadout[key])
	end)
end

local function armorText(name)
	local armor = EquipmentConfig.Armors[name]
	return ("%s (%d%%, %d kg)"):format(Strings.Get("armor." .. name), math.floor(armor.Protection * 100 + 0.5), armor.Weight)
end

local function weaponText(name)
	return Strings.Get("weapon." .. name)
end

addCycleRow(Strings.Get("menu.armor"), armorList, "Armor", armorText)
addCycleRow(Strings.Get("menu.primary"), primaryList, "Primary", weaponText)
addCycleRow(Strings.Get("menu.secondary"), secondaryList, "Secondary", weaponText)
addCycleRow(Strings.Get("menu.melee"), meleeList, "Melee", weaponText)
addCounterRow(Strings.Get("menu.food"), "Food", EquipmentConfig.Food.Max)
addCounterRow(Strings.Get("menu.medkit"), "Medikit", EquipmentConfig.Medikit.Max)
addCounterRow(Strings.Get("menu.mags"), "PrimaryMags", EquipmentConfig.MaxPrimaryMags)

function refresh()
	for _, update in ipairs(rowRefreshers) do
		update()
	end
	local weight = EquipmentConfig.LoadoutWeight(loadout, WeaponConfig)
	local tier = EquipmentConfig.GetTier(weight)
	local tooHeavy = weight > EquipmentConfig.MaxWeight
	weightLabel.Text = Strings.Get("menu.weight", weight, EquipmentConfig.MaxWeight, math.floor(tier.Speed * 100 + 0.5))
	weightLabel.TextColor3 = tooHeavy and Color3.fromRGB(255, 90, 90) or Color3.new(1, 1, 1)
end

-- Classi preimpostate
for index, key in ipairs(EquipmentConfig.PresetOrder) do
	local preset = EquipmentConfig.Presets[key]
	makeButton(panel, Strings.Get("preset." .. key .. ".name"), UDim2.fromOffset(16, 50 + (index - 1) * 46), UDim2.fromOffset(165, 38), function()
		loadout = table.clone(preset)
		descLabel.Text = Strings.Get("preset." .. key .. ".desc")
		refresh()
	end)
end

makeButton(panel, Strings.Get("menu.confirm"), UDim2.fromOffset(190, 388), UDim2.fromOffset(180, 32), function()
	statusText.Text = ""
	setLoadoutRemote:FireServer(loadout)
end).BackgroundColor3 = Color3.fromRGB(40, 120, 70)

makeButton(panel, Strings.Get("menu.close"), UDim2.fromOffset(380, 388), UDim2.fromOffset(100, 32), function()
	panel.Visible = false
	player:SetAttribute("MenuOpen", false)
end)

resultRemote.OnClientEvent:Connect(function(ok, key, ...)
	statusText.Text = Strings.Get(key, ...)
	statusText.TextColor3 = ok and Color3.fromRGB(110, 220, 130) or Color3.fromRGB(255, 110, 110)
end)

-- ===== Apertura =====
local function toggle()
	panel.Visible = not panel.Visible
	player:SetAttribute("MenuOpen", panel.Visible)
end

makeButton(gui, Strings.Get("menu.open"), UDim2.fromOffset(16, 16), UDim2.fromOffset(190, 34), toggle)

UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.B then
		toggle()
	end
end)

refresh()
