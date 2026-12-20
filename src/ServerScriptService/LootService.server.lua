-- Script: ServerScriptService > LootService
-- Loot a terra: chi muore lascia armi, armatura, cibo, medikit e munizioni.
-- Si raccoglie con il tasto del ProximityPrompt (E). Il peso massimo vale sempre:
-- se sei troppo carico devi lasciare qualcosa (tasto X) o rinunciare all'oggetto.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("WeaponConfig"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local Strings = require(ReplicatedStorage:WaitForChild("Strings"))
local PlayerState = require(script.Parent:WaitForChild("PlayerState"))

local announceRemote = ReplicatedStorage:WaitForChild("MatchRemotes"):WaitForChild("Announce")

local LOOT_LIFETIME = 300 -- secondi prima che un oggetto sparisca
local EPS = 1e-6

local remotes = Instance.new("Folder")
remotes.Name = "LootRemotes"
remotes.Parent = ReplicatedStorage

local dropRemote = Instance.new("RemoteEvent")
dropRemote.Name = "DropItem"
dropRemote.Parent = remotes

local lootFolder = Instance.new("Folder")
lootFolder.Name = "LootItems"
lootFolder.Parent = Workspace

local ITEM_COLORS = {
	Weapon = Color3.fromRGB(255, 150, 40),
	Armor = Color3.fromRGB(80, 150, 255),
	Food = Color3.fromRGB(90, 220, 110),
	Medikit = Color3.fromRGB(255, 80, 80),
	Ammo = Color3.fromRGB(255, 220, 70),
}

-- Oggetti: { type = "Weapon", name, ammo } | { type = "Armor", name, integrity }
--          { type = "Food", count } | { type = "Medikit", count } | { type = "Ammo", weapon, rounds }

local function roundWeight(cfg)
	if cfg.Infinite or cfg.MagSize <= 0 then
		return 0
	end
	return cfg.MagWeight / cfg.MagSize
end

local function itemLabel(item)
	if item.type == "Weapon" then
		return Strings.Get("weapon." .. item.name)
	elseif item.type == "Armor" then
		return Strings.Get("loot.armor_label", Strings.Get("armor." .. item.name), item.integrity)
	elseif item.type == "Food" then
		return Strings.Get("loot.food", item.count)
	elseif item.type == "Medikit" then
		return Strings.Get("loot.medkit", item.count)
	end
	return Strings.Get("loot.ammo", Strings.Get("weapon." .. item.weapon), item.rounds)
end

-- manda al client una chiave di Strings (+ argomenti): il client la traduce
local function notify(player, key, ...)
	announceRemote:FireClient(player, key, ...)
end

local function groundPoint(position)
	local origin = position + Vector3.new(0, 3, 0)
	local result = Workspace:Raycast(origin, Vector3.new(0, -40, 0))
	if result then
		return result.Position + Vector3.new(0, 0.7, 0)
	end
	return position
end

local tryPickup -- definita sotto

local function spawnItem(position, item)
	local angle = math.random() * math.pi * 2
	local distance = 1.5 + math.random() * 2
	local target = groundPoint(position + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance))

	local part = Instance.new("Part")
	part.Name = "Loot"
	part.Size = Vector3.new(1.2, 1.2, 1.2)
	part.Anchored = true
	part.CanCollide = false
	part.Material = Enum.Material.Neon
	part.Color = ITEM_COLORS[item.type]
	part.CFrame = CFrame.new(target) * CFrame.Angles(0, angle, 0)

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(190, 24)
	billboard.StudsOffset = Vector3.new(0, 1.6, 0)
	billboard.MaxDistance = 60
	billboard.AlwaysOnTop = true
	billboard.Parent = part

	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.TextColor3 = ITEM_COLORS[item.type]
	text.TextStrokeTransparency = 0.3
	text.Font = Enum.Font.GothamBold
	text.TextSize = 14
	text.Text = itemLabel(item)
	text.Parent = billboard

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = Strings.Get("loot.pickup_action")
	prompt.ObjectText = itemLabel(item)
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	prompt.Triggered:Connect(function(player)
		tryPickup(player, part, item, text, prompt)
	end)

	part.Parent = lootFolder
	Debris:AddItem(part, LOOT_LIFETIME)
	return part
end

-- Aggiunge munizioni di scorta rispettando peso e limite di caricatori. Ritorna i colpi aggiunti.
local function addAmmo(state, weaponName, rounds)
	local cfg = Config[weaponName]
	if not cfg or cfg.Infinite then
		return 0
	end
	local slot = state.slots[cfg.Slot]
	if slot.name ~= weaponName then
		return 0
	end
	local rw = roundWeight(cfg)
	local maxMags = (cfg.Slot == "Primary") and EquipmentConfig.MaxPrimaryMags or EquipmentConfig.MaxSecondaryMags
	local byCap = maxMags * cfg.MagSize - slot.reserve
	local byWeight = math.floor((EquipmentConfig.MaxWeight - PlayerState.WeightOf(state)) / rw + EPS)
	local n = math.min(rounds, byCap, byWeight)
	if n <= 0 then
		return 0
	end
	slot.reserve += n
	return n
end

local function finishPickup(player, part, label)
	PlayerState.Refresh(player)
	PlayerState.RequestAmmoSync(player)
	notify(player, "loot.picked_up", label)
	if part and part.Parent and not part:GetAttribute("Keep") then
		part:Destroy()
	end
end

function tryPickup(player, part, item, textLabel, prompt)
	if not part.Parent then
		return
	end
	local state = PlayerState.Get(player)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not state or state.busy or not root then
		return
	end

	local weight = PlayerState.WeightOf(state)
	local max = EquipmentConfig.MaxWeight
	local tooHeavy = "loot.too_heavy" -- chiave di Strings
	local label = itemLabel(item)

	if item.type == "Weapon" then
		local cfg = Config[item.name]
		local slot = state.slots[cfg.Slot]

		if slot.name == item.name then
			-- stessa arma: i colpi nel caricatore diventano munizioni di scorta
			local taken = addAmmo(state, item.name, item.ammo)
			if taken == 0 then
				notify(player, tooHeavy)
				return
			end
			part:SetAttribute("Keep", true)
			item.ammo -= taken
			if item.ammo <= 0 then
				part:SetAttribute("Keep", nil)
			else
				-- resta a terra con meno colpi
				textLabel.Text = itemLabel(item)
				prompt.ObjectText = itemLabel(item)
			end
			finishPickup(player, part, Strings.Get("loot.rounds", taken))
			return
		end

		local oldCfg = Config[slot.name]
		local oldWeight = oldCfg.Weight + (slot.ammo + slot.reserve) * roundWeight(oldCfg)
		local newWeight = cfg.Weight + item.ammo * roundWeight(cfg)
		if weight - oldWeight + newWeight > max + EPS then
			notify(player, tooHeavy)
			return
		end

		-- l'arma sostituita (con le sue munizioni) cade a terra
		local position = root.Position
		spawnItem(position, { type = "Weapon", name = slot.name, ammo = slot.ammo })
		if slot.reserve > 0 then
			spawnItem(position, { type = "Ammo", weapon = slot.name, rounds = slot.reserve })
		end
		slot.name = item.name
		slot.ammo = item.ammo
		slot.reserve = 0
		state.reloadId += 1 -- annulla una ricarica in corso
		state.reloading = false
		finishPickup(player, part, label)

	elseif item.type == "Armor" then
		local newArmor = EquipmentConfig.Armors[item.name]
		local oldArmor = EquipmentConfig.Armors[state.armor]
		if weight - oldArmor.Weight + newArmor.Weight > max + EPS then
			notify(player, tooHeavy)
			return
		end
		if state.armor ~= "Nessuna" and state.armorIntegrity > 0 then
			spawnItem(root.Position, {
				type = "Armor",
				name = state.armor,
				integrity = math.floor(state.armorIntegrity + 0.5),
			})
		end
		state.armor = item.name
		state.armorIntegrity = item.integrity
		finishPickup(player, part, label)

	elseif item.type == "Food" or item.type == "Medikit" then
		local spec = (item.type == "Food") and EquipmentConfig.Food or EquipmentConfig.Medikit
		local field = (item.type == "Food") and "food" or "medikit"
		local byWeight = math.floor((max - weight) / spec.Weight + EPS)
		local n = math.min(item.count, byWeight, spec.Max - state[field])
		if n <= 0 then
			notify(player, tooHeavy)
			return
		end
		state[field] += n
		item.count -= n
		if item.count > 0 then
			part:SetAttribute("Keep", true)
			textLabel.Text = itemLabel(item)
			prompt.ObjectText = itemLabel(item)
		else
			part:SetAttribute("Keep", nil)
		end
		finishPickup(player, part, itemLabel({ type = item.type, count = n }))

	elseif item.type == "Ammo" then
		local taken = addAmmo(state, item.weapon, item.rounds)
		if taken == 0 then
			local cfg = Config[item.weapon]
			if state.slots[cfg.Slot].name ~= item.weapon then
				notify(player, "loot.no_compatible")
			else
				notify(player, tooHeavy)
			end
			return
		end
		item.rounds -= taken
		if item.rounds > 0 then
			part:SetAttribute("Keep", true)
			textLabel.Text = itemLabel(item)
			prompt.ObjectText = itemLabel(item)
		else
			part:SetAttribute("Keep", nil)
		end
		finishPickup(player, part, Strings.Get("loot.rounds", taken))
	end
end

-- ===== Loot alla morte =====
PlayerState.OnDied:Connect(function(_, state, position)
	if Workspace:GetAttribute("MatchState") ~= "InMatch" or not position then
		return
	end

	for _, slot in pairs(state.slots) do
		local cfg = Config[slot.name]
		if not cfg.Infinite then -- il coltello resta a chi lo possiede
			spawnItem(position, { type = "Weapon", name = slot.name, ammo = slot.ammo })
			if slot.reserve > 0 then
				spawnItem(position, { type = "Ammo", weapon = slot.name, rounds = slot.reserve })
			end
		end
	end
	if state.armor ~= "Nessuna" and state.armorIntegrity > 0 then
		spawnItem(position, {
			type = "Armor",
			name = state.armor,
			integrity = math.floor(state.armorIntegrity + 0.5),
		})
	end
	if state.food > 0 then
		spawnItem(position, { type = "Food", count = state.food })
	end
	if state.medikit > 0 then
		spawnItem(position, { type = "Medikit", count = state.medikit })
	end
end)

-- ===== Lasciare oggetti volontariamente =====
dropRemote.OnServerEvent:Connect(function(player, what)
	local state = PlayerState.Get(player)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not state or state.busy or not root then
		return
	end
	local position = root.Position

	if what == "Armor" then
		if state.armor == "Nessuna" then
			return
		end
		if state.armorIntegrity > 0 then
			spawnItem(position, {
				type = "Armor",
				name = state.armor,
				integrity = math.floor(state.armorIntegrity + 0.5),
			})
		end
		state.armor = "Nessuna"
		state.armorIntegrity = 0
	elseif what == "Food" then
		if state.food <= 0 then
			return
		end
		state.food -= 1
		spawnItem(position, { type = "Food", count = 1 })
	elseif what == "Medikit" then
		if state.medikit <= 0 then
			return
		end
		state.medikit -= 1
		spawnItem(position, { type = "Medikit", count = 1 })
	elseif what == "Ammo" then
		-- lascia un caricatore di scorta dell'arma in mano
		local slot = state.slots[state.active]
		local cfg = Config[slot.name]
		if cfg.Infinite or slot.reserve <= 0 then
			return
		end
		local rounds = math.min(cfg.MagSize, slot.reserve)
		slot.reserve -= rounds
		spawnItem(position, { type = "Ammo", weapon = slot.name, rounds = rounds })
	else
		return
	end

	PlayerState.Refresh(player)
	PlayerState.RequestAmmoSync(player)
end)
