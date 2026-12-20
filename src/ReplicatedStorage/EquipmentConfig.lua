-- ModuleScript: ReplicatedStorage > EquipmentConfig  (versione senza testi: i testi sono in Strings)
-- Peso, armature, consumabili, classi preimpostate e funzioni di validazione.
-- Tutti i numeri sono indicativi: vanno bilanciati con test di gameplay.

local EquipmentConfig = {}

-- ===== Movimento e stamina =====
EquipmentConfig.MaxWeight = 40 -- oltre questo peso l'equipaggiamento non è consentito
EquipmentConfig.BaseWalkSpeed = 16
EquipmentConfig.BaseJumpPower = 50
EquipmentConfig.SprintMultiplier = 1.5
EquipmentConfig.MaxStamina = 100
EquipmentConfig.StaminaDrain = 14 -- al secondo durante lo sprint (prima fascia di peso)
EquipmentConfig.StaminaRegen = 10 -- al secondo quando non si corre
EquipmentConfig.MinStaminaToSprint = 15
EquipmentConfig.UseSpeedMultiplier = 0.3 -- velocità mentre si usa un oggetto
EquipmentConfig.ArmorWearPerDamage = 0.45 -- punti di integrità persi per ogni punto di danno subito

-- Fasce di peso (kg). Speed/Jump = moltiplicatori, StaminaCost = costo dello sprint
EquipmentConfig.WeightTiers = {
	{ MaxWeight = 10, Speed = 1.00, Jump = 1.00, StaminaCost = 1.00 },
	{ MaxWeight = 20, Speed = 0.90, Jump = 0.92, StaminaCost = 1.15 },
	{ MaxWeight = 30, Speed = 0.75, Jump = 0.82, StaminaCost = 1.35 },
	{ MaxWeight = 40, Speed = 0.60, Jump = 0.70, StaminaCost = 1.60 },
}

-- ===== Armature =====
-- Protection = riduzione del danno con integrità al 100%, Durability = punti di integrità
-- I nomi mostrati sono in Strings ("armor.<chiave>")
EquipmentConfig.ArmorOrder = { "Nessuna", "Light", "Medium", "Heavy", "Juggernaut" }
EquipmentConfig.Armors = {
	Nessuna = { Protection = 0, Weight = 0, Durability = 100 },
	Light = { Protection = 0.10, Weight = 3, Durability = 100 },
	Medium = { Protection = 0.25, Weight = 7, Durability = 100 },
	Heavy = { Protection = 0.40, Weight = 12, Durability = 100 },
	Juggernaut = { Protection = 0.55, Weight = 18, Durability = 100 },
}

-- ===== Consumabili =====
EquipmentConfig.Food = {
	Weight = 0.3,
	Stamina = 40, -- stamina recuperata
	UseTime = 2.5,
	RegenBoost = 1.5, -- moltiplicatore rigenerazione stamina...
	RegenBoostTime = 20, -- ...per questi secondi
	Max = 6,
}
EquipmentConfig.Medikit = {
	Weight = 0.8,
	Heal = 50,
	UseTime = 4, -- durante l'uso il giocatore è lento e vulnerabile; un colpo subito lo interrompe
	Max = 5,
}
EquipmentConfig.MaxPrimaryMags = 8
EquipmentConfig.MaxSecondaryMags = 4

-- ===== Classi preimpostate (punto di partenza, poi personalizzabili) =====
-- Nome e descrizione sono in Strings ("preset.<chiave>.name" / ".desc")
EquipmentConfig.PresetOrder = { "PlayerKiller", "Tank", "Sniper", "Assault", "Scout" }
EquipmentConfig.Presets = {
	PlayerKiller = {
		Armor = "Light", Primary = "SMG", Secondary = "Pistola", Melee = "Coltello",
		Food = 3, Medikit = 1, PrimaryMags = 2, SecondaryMags = 2,
	},
	Tank = {
		Armor = "Juggernaut", Primary = "LMG", Secondary = "Pistola", Melee = "Coltello",
		Food = 2, Medikit = 3, PrimaryMags = 3, SecondaryMags = 2,
	},
	Sniper = {
		Armor = "Light", Primary = "Cecchino", Secondary = "Pistola", Melee = "Coltello",
		Food = 2, Medikit = 2, PrimaryMags = 3, SecondaryMags = 2,
	},
	Assault = {
		Armor = "Medium", Primary = "Fucile", Secondary = "Pistola", Melee = "Coltello",
		Food = 2, Medikit = 2, PrimaryMags = 3, SecondaryMags = 2,
	},
	Scout = {
		Armor = "Light", Primary = "SMGLeggera", Secondary = "Pistola", Melee = "Coltello",
		Food = 4, Medikit = 1, PrimaryMags = 2, SecondaryMags = 2,
	},
}

-- ===== Funzioni condivise (client per l'anteprima, server per la verifica) =====

function EquipmentConfig.GetTier(weight)
	for _, tier in ipairs(EquipmentConfig.WeightTiers) do
		if weight <= tier.MaxWeight then
			return tier
		end
	end
	return EquipmentConfig.WeightTiers[#EquipmentConfig.WeightTiers]
end

-- Peso totale di un equipaggiamento (le munizioni contano: caricatore inserito + di scorta)
function EquipmentConfig.LoadoutWeight(loadout, weapons)
	local total = EquipmentConfig.Armors[loadout.Armor].Weight
	total += loadout.Food * EquipmentConfig.Food.Weight
	total += loadout.Medikit * EquipmentConfig.Medikit.Weight

	local function addWeapon(name, spareMags)
		local cfg = weapons[name]
		if not cfg then
			return
		end
		total += cfg.Weight
		if not cfg.Infinite then
			total += (spareMags + 1) * cfg.MagWeight
		end
	end

	addWeapon(loadout.Primary, loadout.PrimaryMags)
	addWeapon(loadout.Secondary, loadout.SecondaryMags)
	addWeapon(loadout.Melee, 0)
	return total
end

-- Ricostruisce un equipaggiamento "pulito" da dati ricevuti dal client.
-- Ritorna: clean, nil, peso   oppure   nil, chiaveErrore, [argomenti del testo]
-- (le chiavi d'errore sono in Strings: "err.*")
function EquipmentConfig.CleanLoadout(raw, weapons)
	if type(raw) ~= "table" then
		return nil, "err.invalid_loadout"
	end

	local function integer(value, max)
		if type(value) ~= "number" or value ~= value or value % 1 ~= 0 or value < 0 or value > max then
			return nil
		end
		return value
	end

	local function weaponIn(name, slot)
		if type(name) ~= "string" then
			return nil
		end
		local cfg = weapons[name]
		if cfg and cfg.Slot == slot then
			return name
		end
		return nil
	end

	if type(raw.Armor) ~= "string" or not EquipmentConfig.Armors[raw.Armor] then
		return nil, "err.invalid_armor"
	end
	local primary = weaponIn(raw.Primary, "Primary")
	local secondary = weaponIn(raw.Secondary, "Secondary")
	local melee = weaponIn(raw.Melee, "Melee")
	if not primary then
		return nil, "err.invalid_primary"
	end
	if not secondary then
		return nil, "err.invalid_secondary"
	end
	if not melee then
		return nil, "err.invalid_melee"
	end

	local food = integer(raw.Food, EquipmentConfig.Food.Max)
	local medikit = integer(raw.Medikit, EquipmentConfig.Medikit.Max)
	local primaryMags = integer(raw.PrimaryMags, EquipmentConfig.MaxPrimaryMags)
	local secondaryMags = integer(raw.SecondaryMags, EquipmentConfig.MaxSecondaryMags)
	if not (food and medikit and primaryMags and secondaryMags) then
		return nil, "err.invalid_amounts"
	end

	local clean = {
		Armor = raw.Armor,
		Primary = primary,
		Secondary = secondary,
		Melee = melee,
		Food = food,
		Medikit = medikit,
		PrimaryMags = primaryMags,
		SecondaryMags = secondaryMags,
	}

	local weight = EquipmentConfig.LoadoutWeight(clean, weapons)
	if weight > EquipmentConfig.MaxWeight then
		return nil, "err.too_heavy", weight, EquipmentConfig.MaxWeight
	end
	return clean, nil, weight
end

return EquipmentConfig
