-- ModuleScript: ServerScriptService > PlayerState
-- Stato di combattimento di ogni giocatore, solo lato server:
-- armatura, munizioni, cibo, medikit, stamina, peso e velocità.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local WeaponConfig = require(ReplicatedStorage:WaitForChild("WeaponConfig"))

local PlayerState = {}

local DEFAULT_PRESET = "Assault"

local states = {} -- [player] = stato di combattimento (esiste solo se il giocatore è vivo)
local chosenLoadouts = {} -- [player] = equipaggiamento scelto nel menu

local spawnedEvent = Instance.new("BindableEvent")
PlayerState.OnSpawned = spawnedEvent.Event -- anche usato per chiedere a WeaponService di rinviare le munizioni

local diedEvent = Instance.new("BindableEvent")
PlayerState.OnDied = diedEvent.Event -- (player, state, position)

local function humanoidOf(player)
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function currentWeight(state)
	local total = EquipmentConfig.Armors[state.armor].Weight
	total += state.food * EquipmentConfig.Food.Weight
	total += state.medikit * EquipmentConfig.Medikit.Weight
	for _, slot in pairs(state.slots) do
		local cfg = WeaponConfig[slot.name]
		total += cfg.Weight
		if not cfg.Infinite then
			-- il peso delle munizioni cala mentre si spara
			total += (slot.ammo + slot.reserve) * cfg.MagWeight / cfg.MagSize
		end
	end
	return total
end

local function applyMovement(player, state)
	local humanoid = humanoidOf(player)
	if not humanoid then
		return
	end
	local activeCfg = WeaponConfig[state.slots[state.active].name]
	local speed = EquipmentConfig.BaseWalkSpeed * state.tier.Speed * (activeCfg.Mobility or 1)
	if state.sprinting then
		speed *= EquipmentConfig.SprintMultiplier
	end
	if state.busy then
		speed *= EquipmentConfig.UseSpeedMultiplier
	end
	humanoid.WalkSpeed = speed
	humanoid.UseJumpPower = true
	humanoid.JumpPower = EquipmentConfig.BaseJumpPower * state.tier.Jump
	player:SetAttribute("Sprinting", state.sprinting) -- letto dai client per il rumore dei passi
end

function PlayerState.Get(player)
	return states[player]
end

function PlayerState.All()
	return states
end

function PlayerState.Clear(player, forgetChoice)
	states[player] = nil
	if forgetChoice then
		chosenLoadouts[player] = nil
	end
end

function PlayerState.SetChosenLoadout(player, loadout)
	local clean, err, a, b = EquipmentConfig.CleanLoadout(loadout, WeaponConfig)
	if not clean then
		return false, err, a, b -- err è una chiave di Strings, a/b i suoi argomenti
	end
	chosenLoadouts[player] = clean
	return true
end

local function getChosen(player)
	return chosenLoadouts[player] or (EquipmentConfig.CleanLoadout(EquipmentConfig.Presets[DEFAULT_PRESET], WeaponConfig))
end

-- Ricalcola peso, fascia di velocità e aggiorna gli attributi letti dall'HUD
function PlayerState.Refresh(player)
	local state = states[player]
	if not state then
		return
	end
	state.weight = currentWeight(state)
	state.tier = EquipmentConfig.GetTier(state.weight)

	player:SetAttribute("Weight", math.floor(state.weight * 10 + 0.5) / 10)
	player:SetAttribute("SpeedPercent", math.floor(state.tier.Speed * 100 + 0.5))
	player:SetAttribute("ArmorName", state.armor)
	player:SetAttribute("ArmorIntegrity", math.floor(state.armorIntegrity + 0.5))
	player:SetAttribute("Food", state.food)
	player:SetAttribute("Medikit", state.medikit)
	player:SetAttribute("ActiveSlot", state.active)

	applyMovement(player, state)
end

-- Crea lo stato iniziale dall'equipaggiamento scelto (da chiamare ad ogni spawn)
function PlayerState.Spawn(player)
	local loadout = getChosen(player)

	local function makeSlot(name, spareMags)
		local cfg = WeaponConfig[name]
		return {
			name = name,
			ammo = cfg.MagSize,
			reserve = cfg.Infinite and 0 or spareMags * cfg.MagSize,
		}
	end

	local state = {
		armor = loadout.Armor,
		armorIntegrity = EquipmentConfig.Armors[loadout.Armor].Durability,
		food = loadout.Food,
		medikit = loadout.Medikit,
		stamina = EquipmentConfig.MaxStamina,
		active = "Primary",
		slots = {
			Primary = makeSlot(loadout.Primary, loadout.PrimaryMags),
			Secondary = makeSlot(loadout.Secondary, loadout.SecondaryMags),
			Melee = makeSlot(loadout.Melee, 0),
		},
		lastShot = 0,
		drawUntil = 0,
		reloading = false,
		reloadId = 0,
		busy = false, -- sta usando cibo o medikit
		useId = 0,
		sprinting = false,
		regenBoostUntil = 0,
	}
	states[player] = state

	PlayerState.Refresh(player)
	player:SetAttribute("Stamina", state.stamina)
	spawnedEvent:Fire(player)
	return state
end

-- Interrompe l'uso di cibo/medikit (chiamato quando si subisce un colpo)
function PlayerState.InterruptUse(player)
	local state = states[player]
	if state and state.busy then
		state.busy = false
		state.useId += 1
		applyMovement(player, state)
	end
end

function PlayerState.SetSprint(player, wanted)
	local state = states[player]
	if not state then
		return
	end
	if wanted and (state.stamina < EquipmentConfig.MinStaminaToSprint or state.busy) then
		return
	end
	if state.sprinting ~= wanted then
		state.sprinting = wanted
		applyMovement(player, state)
	end
end

-- Applica l'armatura a un danno in arrivo e la consuma. Ritorna il danno finale.
function PlayerState.ApplyDamage(player, rawDamage)
	local state = states[player]
	if not state then
		return rawDamage
	end
	PlayerState.InterruptUse(player)

	local armor = EquipmentConfig.Armors[state.armor]
	if armor.Protection > 0 and state.armorIntegrity > 0 then
		-- la protezione cala insieme all'integrità: il Tank diventa via via più vulnerabile
		local effective = armor.Protection * (state.armorIntegrity / armor.Durability)
		state.armorIntegrity = math.max(0, state.armorIntegrity - rawDamage * EquipmentConfig.ArmorWearPerDamage)
		player:SetAttribute("ArmorIntegrity", math.floor(state.armorIntegrity + 0.5))
		return rawDamage * (1 - effective)
	end
	return rawDamage
end

function PlayerState.WeightOf(state)
	return currentWeight(state)
end

function PlayerState.RequestAmmoSync(player)
	spawnedEvent:Fire(player)
end

function PlayerState.NotifyDied(player, state, position)
	diedEvent:Fire(player, state, position)
end

return PlayerState
