-- ModuleScript: ReplicatedStorage > WeaponConfig  (sostituisce la versione precedente)
-- I nomi mostrati sono in Strings ("weapon.<chiave>")
-- Slot = Primary / Secondary / Melee
-- Weight = kg dell'arma, MagWeight = kg di un caricatore pieno, Mobility = moltiplicatore di velocità
-- Infinite = nessuna munizione (arma da mischia)
-- Spread = dispersione in gradi, Pellets = proiettili per colpo

local WeaponConfig = {
	Pistola = {
		Slot = "Secondary",
		Damage = 18, HeadshotMultiplier = 1.8, FireRate = 0.30,
		MagSize = 12, ReloadTime = 1.4, Range = 250, Pellets = 1, Spread = 0.4, Auto = false,
		Weight = 0.8, MagWeight = 0.2, Mobility = 1.0,
	},
	Coltello = {
		Slot = "Melee",
		Damage = 40, HeadshotMultiplier = 1.5, FireRate = 0.6,
		MagSize = 1, ReloadTime = 0, Range = 7, Pellets = 1, Spread = 0, Auto = false,
		Infinite = true,
		Weight = 0.4, MagWeight = 0, Mobility = 1.0,
	},
	SMGLeggera = {
		Slot = "Primary",
		Damage = 9, HeadshotMultiplier = 1.4, FireRate = 0.07,
		MagSize = 25, ReloadTime = 1.6, Range = 150, Pellets = 1, Spread = 2.0, Auto = true,
		Weight = 2.0, MagWeight = 0.35, Mobility = 1.0,
	},
	SMG = {
		Slot = "Primary",
		Damage = 11, HeadshotMultiplier = 1.5, FireRate = 0.08,
		MagSize = 30, ReloadTime = 1.8, Range = 180, Pellets = 1, Spread = 1.6, Auto = true,
		Weight = 2.2, MagWeight = 0.4, Mobility = 1.0,
	},
	Fucile = {
		Slot = "Primary",
		Damage = 20, HeadshotMultiplier = 1.7, FireRate = 0.11,
		MagSize = 30, ReloadTime = 2.2, Range = 400, Pellets = 1, Spread = 0.9, Auto = true,
		Weight = 4.5, MagWeight = 0.8, Mobility = 0.97,
	},
	Pompa = {
		Slot = "Primary",
		Damage = 12, HeadshotMultiplier = 1.3, FireRate = 0.9,
		MagSize = 6, ReloadTime = 2.8, Range = 70, Pellets = 8, Spread = 4, Auto = false,
		Weight = 4.0, MagWeight = 0.5, Mobility = 0.97,
	},
	Cecchino = {
		Slot = "Primary",
		Damage = 85, HeadshotMultiplier = 2.0, FireRate = 1.4,
		MagSize = 5, ReloadTime = 3.0, Range = 1200, Pellets = 1, Spread = 0, Auto = false,
		Weight = 6.0, MagWeight = 0.6, Mobility = 0.9,
	},
	LMG = {
		Slot = "Primary",
		Damage = 16, HeadshotMultiplier = 1.4, FireRate = 0.09,
		MagSize = 100, ReloadTime = 4.5, Range = 350, Pellets = 1, Spread = 1.3, Auto = true,
		Weight = 9.0, MagWeight = 1.2, Mobility = 0.85,
	},
}

return WeaponConfig
