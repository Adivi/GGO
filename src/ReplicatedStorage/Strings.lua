-- ModuleScript: ReplicatedStorage > Strings
-- File di risorse: TUTTI i testi visibili al giocatore stanno qui.
-- Uso:  Strings.Get("hud.ammo", "Pistol", 12, 36)   (i segnaposto sono quelli di string.format)
-- Per aggiungere una lingua: Strings.AddLanguage("it", { ["hud.ammo"] = "...", ... })
-- e poi impostare Strings.Language = "it". Le chiavi mancanti ricadono sull'inglese.
--
-- I server mandano ai client la CHIAVE (non il testo): ogni client la traduce da sé.

local Strings = {}

Strings.Language = "en"
Strings.Fallback = "en"

local tables = {}

tables.en = {
	-- ===== Weapons =====
	["weapon.Pistola"] = "Pistol",
	["weapon.Coltello"] = "Combat knife",
	["weapon.SMGLeggera"] = "Light SMG",
	["weapon.SMG"] = "SMG",
	["weapon.Fucile"] = "Assault rifle",
	["weapon.Pompa"] = "Shotgun",
	["weapon.Cecchino"] = "Sniper rifle",
	["weapon.LMG"] = "Light machine gun",

	-- ===== Armor =====
	["armor.Nessuna"] = "None",
	["armor.Light"] = "Light",
	["armor.Medium"] = "Medium",
	["armor.Heavy"] = "Heavy",
	["armor.Juggernaut"] = "Juggernaut",

	-- ===== Classes =====
	["preset.PlayerKiller.name"] = "Player Killer",
	["preset.PlayerKiller.desc"] = "Fast, aggressive assault. Quick and mobile, but lightly protected and weak at long range.",
	["preset.Tank.name"] = "Tank",
	["preset.Tank.desc"] = "Durability and area control. Soaks up damage, but slow, loud and tires quickly.",
	["preset.Sniper.name"] = "Sniper",
	["preset.Sniper.desc"] = "Long-range precision. Huge damage, but vulnerable up close.",
	["preset.Assault.name"] = "Assault",
	["preset.Assault.desc"] = "Versatile fighter. Balanced in everything, with no extreme specialty.",
	["preset.Scout.name"] = "Scout",
	["preset.Scout.desc"] = "Exploration and mobility. Great endurance on the move, but low firepower and protection.",

	-- ===== Combat HUD =====
	["hud.slots_hint"] = "[1] Primary  [2] Secondary  [3] Melee",
	["hud.reloading"] = "%s  |  Reloading...",
	["hud.ammo"] = "%s  |  %d / %d",
	["hud.hp_stamina"] = "HP %d    Stamina %d",
	["hud.armor"] = "Armor: %s %d%%",
	["hud.weight"] = "Weight %.1f kg  (speed %d%%)",
	["hud.supplies"] = "Food [F] x%d    Medkit [G] x%d",

	-- ===== Loadout menu =====
	["menu.open"] = "Loadout [B]",
	["menu.title"] = "LOADOUT",
	["menu.armor"] = "Armor",
	["menu.primary"] = "Primary",
	["menu.secondary"] = "Secondary",
	["menu.melee"] = "Melee",
	["menu.food"] = "Food",
	["menu.medkit"] = "Medkit",
	["menu.mags"] = "Magazines",
	["menu.weight"] = "Weight: %.1f / %d kg   |   Speed %d%%",
	["menu.confirm"] = "CONFIRM",
	["menu.close"] = "Close",
	["loadout.confirmed"] = "Loadout confirmed",
	["loadout.only_in_lobby"] = "You can only change your loadout in the lobby",
	["err.invalid_loadout"] = "Invalid loadout",
	["err.invalid_armor"] = "Invalid armor",
	["err.invalid_primary"] = "Invalid primary weapon",
	["err.invalid_secondary"] = "Invalid secondary weapon",
	["err.invalid_melee"] = "Invalid melee weapon",
	["err.invalid_amounts"] = "Invalid quantities",
	["err.too_heavy"] = "Too heavy: %.1f kg (max %d kg)",

	-- ===== Loot =====
	["loot.pickup_action"] = "Pick up",
	["loot.picked_up"] = "Picked up: %s",
	["loot.too_heavy"] = "Too heavy: drop something (X) to pick this up",
	["loot.no_compatible"] = "You have no compatible weapon",
	["loot.rounds"] = "%d rounds",
	["loot.armor_label"] = "%s armor (%d%%)",
	["loot.food"] = "Food x%d",
	["loot.medkit"] = "Medkit x%d",
	["loot.ammo"] = "%s ammo x%d",
	["drop.title"] = "DROP ITEMS  [X]",
	["drop.armor"] = "Armor",
	["drop.food"] = "One food",
	["drop.medkit"] = "One medkit",
	["drop.ammo"] = "Spare magazine",

	-- ===== Match announcements =====
	["match.countdown"] = "The match starts in %d...",
	["match.started"] = "The match has begun! Last squad standing wins",
	["match.zone_in"] = "The safe zone shrinks in %d seconds",
	["match.zone_shrinking"] = "The safe zone is shrinking!",
	["match.radar_pulse"] = "Radar pulse: squad positions revealed",
	["match.kill"] = "%s eliminated %s",
	["match.zone_kill"] = "%s was eliminated by the zone",
	["match.winner"] = "%s wins the tournament!",
	["match.draw"] = "Draw: no squad survived",
	["match.in_progress"] = "Match in progress: you will join the next one",
	["match.bots_added"] = "%d bots joined to complete the squads",
	["match.humans_out"] = "All players are out: round over",
	["match.squad_bots"] = "Your squad was completed with %d bot(s)",
	["match.squad_health"] = "Your squad took the health bonus: +%d max HP",

	-- ===== Squad choice (incomplete squads) =====
	["squad.title"] = "YOUR SQUAD IS INCOMPLETE",
	["squad.missing"] = "%d slot(s) open. Choose how to fill the gap before the timer ends:",
	["squad.opt_bots"] = "Fill with %d bot(s)",
	["squad.opt_health"] = "+%d max HP bonus",
	["squad.votes"] = "Votes: bots %d | health %d (tie = bots)",
	["squad.members"] = "Squad: %s",

	-- ===== Team radio =====
	["comms.signal"] = "Team radio: %d%%",
	["comms.risk"] = "RISK OF DETECTION",
	["comms.hint"] = "[T] Type   [F1-F4] Quick calls",
	["comms.placeholder"] = "Team message (Enter to send)",
	["comms.quick.enemy"] = "Enemy spotted!",
	["comms.quick.help"] = "Need help!",
	["comms.quick.moving"] = "Moving out",
	["comms.quick.hold"] = "Hold position",
	["comms.trace_warning"] = "Your radio traffic was traced! Enemies have your position",
	["comms.trace_detected"] = "Enemy radio traced: %s marked on your radar",
}

function Strings.AddLanguage(code, strings)
	tables[code] = strings
end

function Strings.Get(key, ...)
	local current = tables[Strings.Language] or tables[Strings.Fallback]
	local text = current[key] or tables[Strings.Fallback][key]
	if not text then
		return key -- chiave mancante: la mostriamo così si nota subito
	end
	if select("#", ...) > 0 then
		local ok, result = pcall(string.format, text, ...)
		if ok then
			return result
		end
	end
	return text
end

return Strings
