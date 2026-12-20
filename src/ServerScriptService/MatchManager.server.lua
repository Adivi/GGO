-- Script: ServerScriptService > MatchManager
-- Torneo a squadre: lobby, formazione squadre, lancio sulla mappa, zona sicura
-- che si restringe, "impulso radar" periodico, ultima squadra in piedi vince.

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local CONFIG = {
	MinPlayers = 2, -- per i test; sul gioco vero alzalo (es. 6)
	SquadSize = 3,
	LobbyCountdown = 20,
	EndScreenTime = 8,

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

local remotes = Instance.new("Folder")
remotes.Name = "MatchRemotes"
remotes.Parent = ReplicatedStorage

local announceRemote = Instance.new("RemoteEvent")
announceRemote.Name = "Announce"
announceRemote.Parent = remotes

-- Dati del radar: lista di { Name, Color, Position } per ogni squadra viva.
-- Il client può usarli per disegnare i punti sulla mappa (prossimo passo).
local radarRemote = Instance.new("RemoteEvent")
radarRemote.Name = "RadarPulse"
radarRemote.Parent = remotes

Players.CharacterAutoLoads = false

local matchActive = false
local participants = {} -- [player] = true finché è vivo
local squads = {}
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
	return count
end

-- ===== Squadre =====

local function buildSquads(playerList)
	for i = #playerList, 2, -1 do
		local j = math.random(i)
		playerList[i], playerList[j] = playerList[j], playerList[i]
	end

	local count = math.max(1, math.ceil(#playerList / CONFIG.SquadSize))
	local result = {}
	for i = 1, count do
		local team = Instance.new("Team")
		team.Name = "Squad " .. i
		team.TeamColor = BrickColor.palette(i * 5 % 128)
		team.AutoAssignable = false
		team.Parent = Teams
		result[i] = { team = team, members = {} }
	end

	for index, plr in ipairs(playerList) do
		local squad = result[(index - 1) % count + 1]
		plr.Team = squad.team
		table.insert(squad.members, plr)
	end
	return result
end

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
					humanoid:TakeDamage(zoneDamage)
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

local function hookDeath(plr, humanoid)
	humanoid.Died:Connect(function()
		if not participants[plr] then
			return
		end
		participants[plr] = nil

		local killerId = humanoid:GetAttribute("LastAttacker")
		local killer = killerId and Players:GetPlayerByUserId(killerId)
		if killer then
			say("match.kill", killer.Name, plr.Name)
		else
			say("match.zone_kill", plr.Name)
		end
	end)
end

Players.PlayerRemoving:Connect(function(plr)
	participants[plr] = nil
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
	Workspace:SetAttribute("MatchState", "InMatch")
	-- il radar sul client usa questi valori per disegnare la mappa
	Workspace:SetAttribute("MapCenterX", CONFIG.MapCenter.X)
	Workspace:SetAttribute("MapCenterZ", CONFIG.MapCenter.Z)
	Workspace:SetAttribute("MapRadius", CONFIG.MapRadius)
	table.clear(participants)

	squads = buildSquads(Players:GetPlayers())
	createZone()
	zoneDamage = 1

	for _, squad in ipairs(squads) do
		local cx, cz = randomPointInMap(CONFIG.MapRadius * 0.85)
		for i, plr in ipairs(squad.members) do
			participants[plr] = true
			task.spawn(function()
				plr:LoadCharacter()
				local character = plr.Character
				if not character then
					return
				end
				local angle = (i / #squad.members) * math.pi * 2
				character:PivotTo(CFrame.new(groundPosition(cx + math.cos(angle) * 6, cz + math.sin(angle) * 6)))
				local humanoid = character:WaitForChild("Humanoid")
				hookDeath(plr, humanoid)
			end)
		end
	end

	task.wait(2)
	say("match.started")
	task.spawn(runZone)
	task.spawn(zoneDamageLoop)
	task.spawn(radarLoop)

	while matchActive do
		task.wait(1)
		if aliveSquadCount() <= 1 then
			matchActive = false
		end
	end

	local winner = nil
	for plr in pairs(participants) do
		winner = plr.Team
		break
	end
	if winner then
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
			if t <= 5 or t % 5 == 0 then
				say("match.countdown", t)
			end
			task.wait(1)
		end
	end

	runMatch()
end
