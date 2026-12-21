-- Script: ServerScriptService > MatchManager
-- Torneo a squadre: lobby, formazione squadre, scelta delle squadre incomplete (bot oppure bonus salute),
-- lancio sulla mappa, zona sicura che si restringe, "impulso radar" periodico, ultima squadra in piedi vince.
--
-- Le squadre si formano quando parte il timer della lobby. Se una squadra è incompleta, i suoi membri
-- votano: "bots" (i posti vuoti vengono riempiti da bot) oppure "health" (ogni membro ha più HP massimi).
-- Vince la maggioranza; in parità o senza voti si usano i bot. Le squadre mancanti per arrivare a
-- MinSquads sono sempre fatte solo di bot.

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local BotService = require(script.Parent:WaitForChild("BotService"))

local CONFIG = {
	MinPlayers = 1, -- giocatori umani minimi per far partire il timer (i bot riempiono il resto)
	SquadSize = 3,
	LobbyCountdown = 20,
	EndScreenTime = 8,

	FillWithBots = true, -- false = niente bot e niente scelta: le squadre restano incomplete
	MinSquads = 2, -- squadre minime in partita: le mancanti sono fatte solo di bot
	HealthBonusPerMissing = 30, -- HP massimi in più per ogni posto vuoto, se la squadra sceglie il bonus

	MapCenter = Vector3.new(0, 0, 0),
	MapRadius = 400, -- raggio iniziale della zona sicura
	DropHeight = 500, -- altezza da cui parte il raycast verso il suolo

	-- Wait = secondi prima che la zona si restringa, Shrink = durata del restringimento
	ZonePhases = {
		{ Wait = 60, Shrink = 40, Radius = 250, Damage = 2 },
		{ Wait = 45, Shrink = 30, Radius = 140, Damage = 4 },
		{ Wait = 30, Shrink = 25, Radius = 60, Damage = 8 },
		{ Wait = 20, Shrink = 20, Radius = 15, Damage = 15 },
	},

	RadarInterval = 45, -- ogni quanti secondi si rivela la posizione delle squadre
}

-- ===== Remotes =====
local remotes = Instance.new("Folder")
remotes.Name = "MatchRemotes"
remotes.Parent = ReplicatedStorage

local announceRemote = Instance.new("RemoteEvent")
announceRemote.Name = "Announce"
announceRemote.Parent = remotes

-- Dati del radar: lista di { Name, Color, Position } per ogni squadra viva.
local radarRemote = Instance.new("RemoteEvent")
radarRemote.Name = "RadarPulse"
radarRemote.Parent = remotes

local squadRemotes = Instance.new("Folder")
squadRemotes.Name = "SquadRemotes"
squadRemotes.Parent = ReplicatedStorage

-- server -> client: { missing, bonus, members, botVotes, healthVotes, mine }
local squadInfoRemote = Instance.new("RemoteEvent")
squadInfoRemote.Name = "SquadInfo"
squadInfoRemote.Parent = squadRemotes

-- client -> server: "bots" oppure "health"
local squadVoteRemote = Instance.new("RemoteEvent")
squadVoteRemote.Name = "SquadVote"
squadVoteRemote.Parent = squadRemotes

Players.CharacterAutoLoads = false

-- ===== Stato =====
local matchActive = false
local participants = {} -- [player] = true finché è vivo
local botParticipants = {} -- [bot] = true finché è vivo
local squads = {} -- squadre della partita in corso
local lobbySquads = {} -- squadre formate durante il timer
local lobbySignature = nil -- chi c'era in lobby quando sono state formate
local squadVotes = {} -- [player] = "bots" | "health"
local zonePart = nil
local zoneDamage = 1

-- manda a tutti una chiave di Strings (+ argomenti): ogni client la traduce
local function say(key, ...)
	announceRemote:FireAllClients(key, ...)
end

local function waitWhileActive(seconds)
	local elapsed = 0
	while elapsed < seconds and matchActive do
		task.wait(1)
		elapsed += 1
	end
end

-- ===== Utilità =====

local function groundPosition(x, z)
	local result = Workspace:Raycast(Vector3.new(x, CONFIG.DropHeight, z), Vector3.new(0, -CONFIG.DropHeight * 2, 0))
	local y = result and result.Position.Y or 5
	return Vector3.new(x, y + 4, z)
end

local function randomPointInMap(radius)
	local angle = math.random() * math.pi * 2
	local dist = math.sqrt(math.random()) * radius
	return CONFIG.MapCenter.X + math.cos(angle) * dist, CONFIG.MapCenter.Z + math.sin(angle) * dist
end

local function aliveSquadCount()
	local seen, count = {}, 0
	for plr in pairs(participants) do
		if plr.Team and not seen[plr.Team] then
			seen[plr.Team] = true
			count += 1
		end
	end
	for bot in pairs(botParticipants) do
		if not seen[bot.team] then
			seen[bot.team] = true
			count += 1
		end
	end
	return count
end

-- ===== Squadre =====

-- Crea le squadre (con i loro Team) e vi distribuisce i giocatori. Le squadre oltre quelle
-- necessarie ai giocatori, fino a MinSquads, restano senza membri: le riempiranno i bot.
local function buildSquads(playerList)
	for i = #playerList, 2, -1 do
		local j = math.random(i)
		playerList[i], playerList[j] = playerList[j], playerList[i]
	end

	local humanCount = math.max(1, math.ceil(#playerList / CONFIG.SquadSize))
	local count = humanCount
	if CONFIG.FillWithBots then
		count = math.max(count, CONFIG.MinSquads)
	end

	local result = {}
	for i = 1, count do
		local team = Instance.new("Team")
		team.Name = "Squad " .. i
		team.TeamColor = BrickColor.palette(i * 5 % 128)
		team.AutoAssignable = false
		team.Parent = Teams
		result[i] = { team = team, members = {}, bots = {}, botCount = 0, healthBonus = 0 }
	end

	for index, plr in ipairs(playerList) do
		local squad = result[(index - 1) % humanCount + 1]
		plr.Team = squad.team
		table.insert(squad.members, plr)
	end
	return result
end

local function missingSlots(squad)
	return math.max(0, CONFIG.SquadSize - #squad.members)
end

local function voteCounts(squad)
	local health, bots = 0, 0
	for _, plr in ipairs(squad.members) do
		if squadVotes[plr] == "health" then
			health += 1
		else
			bots += 1 -- chi non ha votato conta come "bots"
		end
	end
	return health, bots
end

-- Dice a ogni membro lo stato della sua squadra (posti vuoti, voti, scelta personale)
local function sendSquadInfo(squad)
	local missing = 0
	if CONFIG.FillWithBots and #squad.members > 0 then
		missing = missingSlots(squad)
	end

	local names = {}
	for _, plr in ipairs(squad.members) do
		table.insert(names, plr.DisplayName)
	end
	local health, bots = voteCounts(squad)

	for _, plr in ipairs(squad.members) do
		squadInfoRemote:FireClient(plr, {
			missing = missing,
			bonus = CONFIG.HealthBonusPerMissing * missing,
			members = names,
			botVotes = bots,
			healthVotes = health,
			mine = squadVotes[plr] or "bots",
		})
	end
end

-- Decide come completare la squadra: bot, bonus salute, oppure squadra tutta di bot
local function decideFill(squad)
	squad.botCount = 0
	squad.healthBonus = 0
	if not CONFIG.FillWithBots then
		return
	end

	if #squad.members == 0 then
		squad.botCount = CONFIG.SquadSize
		return
	end

	local missing = missingSlots(squad)
	if missing > 0 then
		local health, bots = voteCounts(squad)
		if health > bots then
			squad.healthBonus = CONFIG.HealthBonusPerMissing * missing
		else
			squad.botCount = missing
		end
	end
end

-- ===== Squadre della lobby (formate quando parte il timer) =====

local function playerSignature()
	local ids = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		table.insert(ids, plr.UserId)
	end
	table.sort(ids)
	return table.concat(ids, ",")
end

local function destroyLobbySquads()
	for _, squad in ipairs(lobbySquads) do
		squad.team:Destroy()
	end
	lobbySquads = {}
	lobbySignature = nil
end

-- Forma le squadre; le rifà solo se qualcuno è entrato o uscito (i voti restano ai giocatori)
local function refreshLobbySquads()
	local signature = playerSignature()
	if signature == lobbySignature then
		return
	end
	for _, squad in ipairs(lobbySquads) do
		squad.team:Destroy()
	end
	lobbySquads = buildSquads(Players:GetPlayers())
	lobbySignature = signature
	for _, squad in ipairs(lobbySquads) do
		sendSquadInfo(squad)
	end
end

squadVoteRemote.OnServerEvent:Connect(function(plr, choice)
	if choice ~= "bots" and choice ~= "health" then
		return
	end
	if Workspace:GetAttribute("MatchState") ~= "Lobby" then
		return -- dopo l'inizio della partita la scelta è bloccata
	end
	squadVotes[plr] = choice
	for _, squad in ipairs(lobbySquads) do
		if table.find(squad.members, plr) then
			sendSquadInfo(squad)
			break
		end
	end
end)

-- ===== Zona sicura =====

local function createZone()
	local height = 800
	zonePart = Instance.new("Part")
	zonePart.Name = "SafeZone"
	zonePart.Shape = Enum.PartType.Cylinder
	zonePart.Anchored = true
	zonePart.CanCollide = false
	zonePart.CanQuery = false
	zonePart.CanTouch = false
	zonePart.CastShadow = false
	zonePart.Material = Enum.Material.ForceField
	zonePart.Color = Color3.fromRGB(80, 170, 255)
	zonePart.Transparency = 0.6
	-- il cilindro ha l'asse lungo X: lo giriamo per metterlo in verticale
	zonePart.Size = Vector3.new(height, CONFIG.MapRadius * 2, CONFIG.MapRadius * 2)
	zonePart.CFrame = CFrame.new(CONFIG.MapCenter) * CFrame.Angles(0, 0, math.pi / 2)
	zonePart.Parent = Workspace
end

local function runZone()
	for _, phase in ipairs(CONFIG.ZonePhases) do
		say("match.zone_in", phase.Wait)
		waitWhileActive(phase.Wait)
		if not matchActive then
			return
		end
		zoneDamage = phase.Damage
		say("match.zone_shrinking")
		local diameter = phase.Radius * 2
		TweenService:Create(zonePart, TweenInfo.new(phase.Shrink, Enum.EasingStyle.Linear), {
			Size = Vector3.new(zonePart.Size.X, diameter, diameter),
		}):Play()
		waitWhileActive(phase.Shrink)
	end
end

local function zoneDamageLoop()
	while matchActive do
		task.wait(1)
		if not zonePart then
			return
		end
		local radius = zonePart.Size.Y / 2

		for plr in pairs(participants) do
			local character = plr.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if humanoid and root and humanoid.Health > 0 then
				local flat = Vector2.new(root.Position.X - CONFIG.MapCenter.X, root.Position.Z - CONFIG.MapCenter.Z)
				if flat.Magnitude > radius then
					humanoid:SetAttribute("LastAttacker", nil)
					humanoid:SetAttribute("LastAttackerName", nil)
					humanoid:TakeDamage(zoneDamage)
				end
			end
		end

		for bot in pairs(botParticipants) do
			local root = bot.root
			if root.Parent and bot.humanoid.Health > 0 then
				local flat = Vector2.new(root.Position.X - CONFIG.MapCenter.X, root.Position.Z - CONFIG.MapCenter.Z)
				if flat.Magnitude > radius then
					bot.humanoid:SetAttribute("LastAttackerName", nil)
					bot.humanoid:TakeDamage(zoneDamage)
				end
			end
		end
	end
end

-- ===== Radar =====

local function radarLoop()
	while matchActive do
		waitWhileActive(CONFIG.RadarInterval)
		if not matchActive then
			return
		end
		local data = {}
		for _, squad in ipairs(squads) do
			local sum, n = Vector3.zero, 0
			for _, plr in ipairs(squad.members) do
				local root = participants[plr] and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
				if root then
					sum += root.Position
					n += 1
				end
			end
			for _, bot in ipairs(squad.bots) do
				if botParticipants[bot] and bot.root.Parent then
					sum += bot.root.Position
					n += 1
				end
			end
			if n > 0 then
				table.insert(data, {
					Name = squad.team.Name,
					Color = squad.team.TeamColor.Color,
					Position = sum / n,
				})
			end
		end
		radarRemote:FireAllClients(data)
		say("match.radar_pulse")
	end
end

-- ===== Eliminazioni =====

local function announceKill(victimName, humanoid)
	local killerName = humanoid:GetAttribute("LastAttackerName")
	if killerName then
		say("match.kill", killerName, victimName)
	else
		say("match.zone_kill", victimName)
	end
end

local function hookDeath(plr, humanoid)
	humanoid.Died:Connect(function()
		if not participants[plr] then
			return
		end
		participants[plr] = nil
		announceKill(plr.Name, humanoid)
	end)
end

local function onBotDied(bot)
	if not botParticipants[bot] then
		return
	end
	botParticipants[bot] = nil
	announceKill(bot.name, bot.humanoid)
end

Players.PlayerRemoving:Connect(function(plr)
	participants[plr] = nil
	squadVotes[plr] = nil
end)

-- ===== Flusso della partita =====

local function loadLobbyCharacters()
	for _, plr in ipairs(Players:GetPlayers()) do
		plr.Team = nil
		task.spawn(function()
			plr:LoadCharacter()
		end)
	end
end

local function runMatch()
	matchActive = true
	Workspace:SetAttribute("MatchState", "InMatch") -- da qui i voti sono bloccati
	-- il radar sul client usa questi valori per disegnare la mappa
	Workspace:SetAttribute("MapCenterX", CONFIG.MapCenter.X)
	Workspace:SetAttribute("MapCenterZ", CONFIG.MapCenter.Z)
	Workspace:SetAttribute("MapRadius", CONFIG.MapRadius)
	table.clear(participants)
	table.clear(botParticipants)

	-- squadre formate in lobby (rifatte solo se qualcuno è entrato o uscito all'ultimo istante)
	refreshLobbySquads()
	squads = lobbySquads
	lobbySquads = {}
	lobbySignature = nil
	for _, squad in ipairs(squads) do
		decideFill(squad)
	end

	createZone()
	zoneDamage = 1

	local pendingBots = 0
	for _, squad in ipairs(squads) do
		local cx, cz = randomPointInMap(CONFIG.MapRadius * 0.85)
		local total = #squad.members + squad.botCount

		for i, plr in ipairs(squad.members) do
			participants[plr] = true
			task.spawn(function()
				plr:LoadCharacter()
				local character = plr.Character
				if not character then
					return
				end
				local angle = (i / total) * math.pi * 2
				character:PivotTo(CFrame.new(groundPosition(cx + math.cos(angle) * 6, cz + math.sin(angle) * 6)))
				local humanoid = character:WaitForChild("Humanoid")
				if squad.healthBonus > 0 then
					humanoid.MaxHealth += squad.healthBonus
					humanoid.Health = humanoid.MaxHealth
				end
				hookDeath(plr, humanoid)
			end)
		end

		-- i bot completano la squadra
		for b = 1, squad.botCount do
			pendingBots += 1
			task.spawn(function()
				local angle = ((#squad.members + b) / total) * math.pi * 2
				local bot = BotService.Spawn({
					team = squad.team,
					position = groundPosition(cx + math.cos(angle) * 6, cz + math.sin(angle) * 6),
					onDied = onBotDied,
				})
				if bot then
					botParticipants[bot] = true
					table.insert(squad.bots, bot)
				end
				pendingBots -= 1
			end)
		end
	end

	-- aspetta che i bot siano stati creati (al massimo 15 secondi)
	local waited = 0
	while pendingBots > 0 and waited < 15 do
		task.wait(0.25)
		waited += 0.25
	end

	-- avvisa le squadre di come sono state completate
	local totalBots = 0
	for _, squad in ipairs(squads) do
		totalBots += #squad.bots
		for _, plr in ipairs(squad.members) do
			if #squad.bots > 0 then
				announceRemote:FireClient(plr, "match.squad_bots", #squad.bots)
			elseif squad.healthBonus > 0 then
				announceRemote:FireClient(plr, "match.squad_health", squad.healthBonus)
			end
		end
	end
	if totalBots > 0 then
		say("match.bots_added", totalBots)
	end

	task.wait(2)
	say("match.started")
	task.spawn(runZone)
	task.spawn(zoneDamageLoop)
	task.spawn(radarLoop)

	local humansOut = false
	while matchActive do
		task.wait(1)
		if aliveSquadCount() <= 1 then
			matchActive = false
		elseif CONFIG.FillWithBots and next(participants) == nil then
			matchActive = false -- tutti i giocatori sono fuori: la partita finisce
			humansOut = true
		end
	end

	local winner = nil
	for plr in pairs(participants) do
		winner = plr.Team
		break
	end
	if not winner then
		for bot in pairs(botParticipants) do
			winner = bot.team
			break
		end
	end
	if humansOut then
		say("match.humans_out")
	elseif winner then
		say("match.winner", winner.Name)
	else
		say("match.draw")
	end

	task.wait(CONFIG.EndScreenTime)

	if zonePart then
		zonePart:Destroy()
		zonePart = nil
	end
	table.clear(participants)
	table.clear(botParticipants)
	BotService.CleanupAll()
	for _, squad in ipairs(squads) do
		squad.team:Destroy()
	end
	squads = {}

	-- ripulisce il loot rimasto a terra
	local loot = Workspace:FindFirstChild("LootItems")
	if loot then
		loot:ClearAllChildren()
	end
end

Players.PlayerAdded:Connect(function(plr)
	if not matchActive then
		plr:LoadCharacter()
	else
		-- chi entra a partita in corso aspetta la prossima
		task.delay(3, function()
			announceRemote:FireClient(plr, "match.in_progress")
		end)
	end
end)

-- ===== Ciclo principale =====
while true do
	Workspace:SetAttribute("MatchState", "Lobby")
	destroyLobbySquads()
	loadLobbyCharacters()

	local ready = false
	while not ready do
		while #Players:GetPlayers() < CONFIG.MinPlayers do
			task.wait(1)
		end
		ready = true
		for t = CONFIG.LobbyCountdown, 1, -1 do
			if #Players:GetPlayers() < CONFIG.MinPlayers then
				ready = false
				break
			end
			refreshLobbySquads() -- all'inizio del timer le squadre si formano e quelle incomplete possono scegliere
			if t <= 5 or t % 5 == 0 then
				say("match.countdown", t)
			end
			task.wait(1)
		end
	end

	runMatch()
end
