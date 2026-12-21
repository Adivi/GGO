-- ModuleScript: ServerScriptService > BotService
-- Bot che completano le squadre incomplete. Sono personaggi creati dal server con una IA semplice:
-- cercano nemici (giocatori e bot di altre squadre), li inseguono, sparano con le stesse armi e
-- regole dei giocatori (armatura, usura, niente fuoco amico), si curano, restano nella zona sicura
-- e, se c'è un giocatore umano nella loro squadra, lo seguono. Alla morte lasciano il loot.
--
-- Uso da MatchManager:
--   local bot = BotService.Spawn({ team = team, position = Vector3, onDied = function(bot) end })
--   BotService.CleanupAll()

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")
local CollectionService = game:GetService("CollectionService")

local WeaponConfig = require(ReplicatedStorage:WaitForChild("WeaponConfig"))
local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local PlayerState = require(script.Parent:WaitForChild("PlayerState"))

local BotService = {}

-- ===== Regolazioni (cambia questi numeri per rendere i bot più facili o più difficili) =====
local CONFIG = {
	Health = 100,
	WalkSpeed = 13, -- in esplorazione
	CombatSpeed = 11, -- durante gli scontri
	DetectRange = 140, -- distanza massima a cui notano un nemico (serve anche la visuale libera)
	ReactionTime = 0.7, -- secondi tra quando vedono un nemico e il primo colpo
	ExtraSpread = 2.5, -- gradi di imprecisione in più rispetto a un giocatore
	DamageMultiplier = 0.7, -- danno rispetto a un giocatore
	FireRateMultiplier = 1.4, -- >1 = sparano più lentamente
	BurstMin = 3, BurstMax = 7, -- colpi per raffica con le armi automatiche
	PauseMin = 0.3, PauseMax = 0.8, -- pausa tra due raffiche
	PrimaryChoices = { "Fucile", "SMG", "SMGLeggera", "Pompa" },
	ArmorChoices = { "Light", "Medium", "Medium", "Heavy" },
	PrimaryMags = 4,
	SecondaryMags = 2,
	Medikits = 1,
	HealBelow = 45, -- si curano sotto questi HP, se nessun nemico li vede
	FollowDistance = 25, -- distanza a cui seguono un compagno umano
	ThinkInterval = 0.2, -- ogni quanto decidono cosa fare
	PathInterval = 2, -- secondi minimi tra due calcoli di percorso
	LoseTargetAfter = 4, -- dopo quanti secondi senza vederlo abbandonano l'inseguimento
	DespawnDelay = 4, -- secondi prima che il corpo sparisca
}
BotService.Config = CONFIG

local AGENT = { AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 6 }

local bots = {} -- [model] = bot (solo quelli vivi)
local allModels = {} -- [model] = true (anche i morti, per la pulizia)
local counter = 0

-- ===== Utilità =====

local function zoneInfo()
	local cx = Workspace:GetAttribute("MapCenterX") or 0
	local cz = Workspace:GetAttribute("MapCenterZ") or 0
	local radius = Workspace:GetAttribute("MapRadius") or 400
	local zone = Workspace:FindFirstChild("SafeZone")
	if zone then
		radius = zone.Size.Y / 2
	end
	return cx, cz, radius
end

local function groundPoint(x, z)
	local result = Workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0))
	if result then
		return result.Position + Vector3.new(0, 3, 0)
	end
	return Vector3.new(x, 5, z)
end

local function flatDistance(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function newSlot(name, mags)
	local cfg = WeaponConfig[name]
	return {
		name = name,
		ammo = cfg.MagSize,
		reserve = cfg.Infinite and 0 or mags * cfg.MagSize,
	}
end

local function activeSlot(bot)
	return bot.state.slots[bot.active]
end

-- ===== Creazione del personaggio =====

local function createRig(color)
	local description = Instance.new("HumanoidDescription")
	description.TorsoColor = color
	description.LeftArmColor = color
	description.RightArmColor = color
	description.LeftLegColor = Color3.fromRGB(40, 44, 52)
	description.RightLegColor = Color3.fromRGB(40, 44, 52)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if ok and model then
		return model
	end
	warn("BotService: impossibile creare il personaggio del bot")
	return nil
end

-- ===== Danni =====

-- Come PlayerState.ApplyDamage, ma per i bot. Ritorna il danno finale dopo l'armatura.
function BotService.ApplyDamage(model, rawDamage)
	local bot = bots[model]
	if not bot then
		return rawDamage
	end
	if os.clock() < bot.healUntil then
		bot.healUntil = 0 -- un colpo interrompe la cura
	end
	local state = bot.state
	local armor = EquipmentConfig.Armors[state.armor]
	if armor.Protection > 0 and state.armorIntegrity > 0 then
		local effective = armor.Protection * (state.armorIntegrity / armor.Durability)
		state.armorIntegrity = math.max(0, state.armorIntegrity - rawDamage * EquipmentConfig.ArmorWearPerDamage)
		return rawDamage * (1 - effective)
	end
	return rawDamage
end

function BotService.IsBot(model)
	return bots[model] ~= nil
end

function BotService.TeamOf(model)
	local bot = bots[model]
	return bot and bot.team or nil
end

local function applyHit(bot, cfg, result)
	local part = result.Instance
	local model = part:FindFirstAncestorOfClass("Model")
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local damage = cfg.Damage * CONFIG.DamageMultiplier
	if part.Name == "Head" then
		damage *= cfg.HeadshotMultiplier
	end

	local victim = Players:GetPlayerFromCharacter(model)
	if victim then
		if victim.Team == bot.team then
			return -- niente fuoco amico
		end
		damage = PlayerState.ApplyDamage(victim, damage)
	else
		local other = bots[model]
		if not other or other.team == bot.team then
			return
		end
		damage = BotService.ApplyDamage(model, damage)
	end

	humanoid:SetAttribute("LastAttacker", nil)
	humanoid:SetAttribute("LastAttackerName", bot.name)
	humanoid:TakeDamage(damage)
end

-- ===== Sparo =====

local function tracer(from, to)
	local length = (to - from).Magnitude
	if length < 1 then
		return
	end
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = Color3.fromRGB(255, 220, 120)
	part.Size = Vector3.new(0.12, 0.12, length)
	part.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -length / 2)
	part.Parent = Workspace
	Debris:AddItem(part, 0.06)
end

local function fire(bot, cfg)
	local head = bot.model:FindFirstChild("Head") or bot.root
	local origin = head.Position
	local toTarget = bot.targetRoot.Position - origin
	if toTarget.Magnitude < 0.1 then
		return
	end
	local baseDirection = toTarget.Unit

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { bot.model }

	local spread = math.rad(cfg.Spread + CONFIG.ExtraSpread)
	for pellet = 1, cfg.Pellets do
		local offset = CFrame.Angles((math.random() - 0.5) * 2 * spread, (math.random() - 0.5) * 2 * spread, 0)
		local direction = (CFrame.lookAt(Vector3.zero, baseDirection) * offset).LookVector
		local result = Workspace:Raycast(origin, direction * cfg.Range, params)
		if pellet == 1 then
			tracer(origin, result and result.Position or origin + direction * cfg.Range)
		end
		if result then
			applyHit(bot, cfg, result)
		end
	end
end

local function tryShoot(bot, now)
	if now < bot.reloadUntil or now < bot.pauseUntil or now < bot.nextShot then
		return
	end
	if now - bot.targetSince < CONFIG.ReactionTime then
		return
	end

	local slot = activeSlot(bot)
	local cfg = WeaponConfig[slot.name]
	local distance = (bot.targetRoot.Position - bot.root.Position).Magnitude
	if distance > cfg.Range * 0.9 then
		return
	end

	if not cfg.Infinite and slot.ammo <= 0 then
		if slot.reserve > 0 then
			-- ricarica: il caricatore si riempie subito, ma non può sparare finché non finisce il tempo
			local moved = math.min(cfg.MagSize, slot.reserve)
			slot.ammo = moved
			slot.reserve -= moved
			bot.reloadUntil = now + cfg.ReloadTime
		elseif bot.active == "Primary" then
			bot.active = "Secondary"
			bot.reloadUntil = now + 0.5
		elseif bot.active == "Secondary" then
			bot.active = "Melee"
			bot.reloadUntil = now + 0.4
		end
		return
	end

	bot.nextShot = now + cfg.FireRate * CONFIG.FireRateMultiplier
	if not cfg.Infinite then
		slot.ammo -= 1
	end
	if cfg.Auto then
		if bot.burstLeft <= 0 then
			bot.burstLeft = math.random(CONFIG.BurstMin, CONFIG.BurstMax)
		end
		bot.burstLeft -= 1
		if bot.burstLeft <= 0 then
			bot.pauseUntil = now + CONFIG.PauseMin + math.random() * (CONFIG.PauseMax - CONFIG.PauseMin)
		end
	end
	fire(bot, cfg)
end

-- ===== Percorsi =====

local function requestPath(bot, goal, now)
	if bot.pathBusy or now < bot.nextPath then
		return
	end
	bot.pathBusy = true
	bot.nextPath = now + CONFIG.PathInterval
	bot.pathGoal = goal
	task.spawn(function()
		local path = PathfindingService:CreatePath(AGENT)
		local ok = pcall(function()
			path:ComputeAsync(bot.root.Position, goal)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			bot.waypoints = path:GetWaypoints()
			bot.wpIndex = 2 -- il primo punto è dove si trova già
		else
			bot.waypoints = nil
			bot.goal = nil -- obiettivo irraggiungibile: ne sceglierà un altro
			bot.pathGoal = nil
		end
		bot.pathBusy = false
	end)
end

local function followPath(bot, goal)
	local humanoid = bot.humanoid
	local waypoints = bot.waypoints
	if waypoints and bot.wpIndex <= #waypoints then
		local waypoint = waypoints[bot.wpIndex]
		if flatDistance(waypoint.Position, bot.root.Position) < 4 then
			bot.wpIndex += 1
			waypoint = waypoints[bot.wpIndex]
		end
		if waypoint then
			if waypoint.Action == Enum.PathWaypointAction.Jump then
				humanoid.Jump = true
			end
			humanoid:MoveTo(waypoint.Position)
			return
		end
	end
	humanoid:MoveTo(goal)
end

-- ===== Decisioni =====

local function nearestHumanMate(bot)
	local best, bestDistance = nil, math.huge
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Team == bot.team and PlayerState.Get(plr) then
			local root = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
			if root then
				local distance = (root.Position - bot.root.Position).Magnitude
				if distance < bestDistance then
					best, bestDistance = root, distance
				end
			end
		end
	end
	return best, bestDistance
end

local function candidates(bot)
	local list = {}
	local myPosition = bot.root.Position

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Team ~= bot.team and PlayerState.Get(plr) then
			local character = plr.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if root and humanoid and humanoid.Health > 0 then
				local distance = (root.Position - myPosition).Magnitude
				if distance <= CONFIG.DetectRange then
					table.insert(list, { model = character, root = root, distance = distance })
				end
			end
		end
	end
	for _, other in pairs(bots) do
		if other ~= bot and other.team ~= bot.team and other.humanoid.Health > 0 then
			local distance = (other.root.Position - myPosition).Magnitude
			if distance <= CONFIG.DetectRange then
				table.insert(list, { model = other.model, root = other.root, distance = distance })
			end
		end
	end

	table.sort(list, function(a, b)
		return a.distance < b.distance
	end)
	return list
end

local function hasLineOfSight(bot, targetModel, targetRoot)
	local head = bot.model:FindFirstChild("Head") or bot.root
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { bot.model }
	local origin = head.Position
	local result = Workspace:Raycast(origin, targetRoot.Position - origin, params)
	return result ~= nil and result.Instance:IsDescendantOf(targetModel)
end

local function roam(bot, now)
	local humanoid = bot.humanoid
	local position = bot.root.Position
	local cx, cz, radius = zoneInfo()
	local goal

	if bot.target and bot.lastKnown and now - bot.lastSeen < CONFIG.LoseTargetAfter then
		goal = bot.lastKnown -- insegue l'ultima posizione vista
	elseif Vector2.new(position.X - cx, position.Z - cz).Magnitude > radius * 0.92 then
		goal = groundPoint(cx, cz) -- fuori dalla zona sicura: torna verso il centro
	else
		local mate, mateDistance = nearestHumanMate(bot)
		if mate then
			if mateDistance <= CONFIG.FollowDistance then
				humanoid:MoveTo(position) -- sta vicino al compagno
				bot.wantsMove = false
				return
			end
			goal = mate.Position
		else
			if not bot.goal or now >= bot.goalUntil or flatDistance(position, bot.goal) < 6 then
				local angle = math.random() * math.pi * 2
				local distance = math.sqrt(math.random()) * radius * 0.8
				bot.goal = groundPoint(cx + math.cos(angle) * distance, cz + math.sin(angle) * distance)
				bot.goalUntil = now + 25
				bot.pathGoal = nil
			end
			goal = bot.goal
		end
	end

	bot.wantsMove = true
	if not bot.pathGoal or (bot.pathGoal - goal).Magnitude > 12 then
		requestPath(bot, goal, now)
	end
	followPath(bot, goal)
end

local function combatMove(bot, now)
	local humanoid = bot.humanoid
	local cfg = WeaponConfig[activeSlot(bot).name]
	local preferred = cfg.Infinite and 3 or math.clamp(cfg.Range * 0.35, 15, 70)

	local toTarget = bot.targetRoot.Position - bot.root.Position
	local flat = Vector3.new(toTarget.X, 0, toTarget.Z)
	if flat.Magnitude < 0.1 then
		return
	end
	local direction = flat.Unit
	local right = direction:Cross(Vector3.yAxis)

	if now >= bot.nextStrafe then
		bot.strafeDir = -bot.strafeDir
		bot.nextStrafe = now + 1 + math.random() * 1.5
	end

	local forward = 0
	if flat.Magnitude > preferred + 10 then
		forward = 1
	elseif flat.Magnitude < preferred - 10 then
		forward = -1
	end
	humanoid:MoveTo(bot.root.Position + direction * forward * 10 + right * bot.strafeDir * 8)
	bot.wantsMove = false
end

local function checkStuck(bot, now)
	if now - bot.lastMoveCheck < 1.5 then
		return
	end
	local position = bot.root.Position
	if bot.wantsMove and (position - bot.lastPos).Magnitude < 1 then
		bot.humanoid.Jump = true
		bot.goal = nil
		bot.waypoints = nil
		bot.pathGoal = nil
	end
	bot.lastPos = position
	bot.lastMoveCheck = now
end

local function think(bot, now)
	-- il peso (che cala man mano che spara) serve ai client per il rumore dei passi
	bot.model:SetAttribute("Weight", math.floor(PlayerState.WeightOf(bot.state) * 10 + 0.5) / 10)

	-- cura in corso
	if bot.healUntil > 0 then
		if now < bot.healUntil then
			return
		end
		bot.healUntil = 0
		bot.state.medikit -= 1
		bot.humanoid.Health = math.min(bot.humanoid.MaxHealth, bot.humanoid.Health + EquipmentConfig.Medikit.Heal)
	end

	checkStuck(bot, now)

	-- cerca un nemico visibile tra i 3 più vicini
	local chosen = nil
	local list = candidates(bot)
	for index = 1, math.min(#list, 3) do
		local candidate = list[index]
		if hasLineOfSight(bot, candidate.model, candidate.root) then
			chosen = candidate
			break
		end
	end

	if chosen then
		if bot.target ~= chosen.model then
			bot.target = chosen.model
			bot.targetSince = now
			bot.burstLeft = 0
		end
		bot.targetRoot = chosen.root
		bot.lastKnown = chosen.root.Position
		bot.lastSeen = now
	elseif bot.target and now - bot.lastSeen > CONFIG.LoseTargetAfter then
		bot.target = nil
		bot.targetRoot = nil
		bot.lastKnown = nil
	end
	bot.visible = chosen ~= nil

	-- cura, se è ferito e nessuno lo vede
	if not bot.visible
		and bot.humanoid.Health < CONFIG.HealBelow
		and bot.state.medikit > 0
		and now - bot.lastSeen > 2
	then
		bot.healUntil = now + EquipmentConfig.Medikit.UseTime
		bot.humanoid:MoveTo(bot.root.Position)
		bot.wantsMove = false
		return
	end

	if bot.visible then
		bot.humanoid.WalkSpeed = CONFIG.CombatSpeed
		combatMove(bot, now)
	else
		bot.humanoid.WalkSpeed = CONFIG.WalkSpeed
		roam(bot, now)
	end
end

-- Ogni frame: si gira verso il bersaglio e spara
local function act(bot, now)
	if now < bot.healUntil then
		return
	end
	if bot.visible and bot.targetRoot and bot.targetRoot.Parent then
		local position = bot.root.Position
		local targetPosition = bot.targetRoot.Position
		bot.humanoid.AutoRotate = false
		local look = CFrame.lookAt(position, Vector3.new(targetPosition.X, position.Y, targetPosition.Z))
		bot.root.CFrame = bot.root.CFrame:Lerp(look, 0.25)
		tryShoot(bot, now)
	else
		bot.humanoid.AutoRotate = true
	end
end

RunService.Heartbeat:Connect(function()
	local now = os.clock()
	for model, bot in pairs(bots) do
		if bot.humanoid.Health > 0 and model.Parent then
			if now >= bot.nextThink then
				bot.nextThink = now + CONFIG.ThinkInterval + math.random() * 0.05
				think(bot, now)
			end
			act(bot, now)
		end
	end
end)

-- ===== Creazione e pulizia =====

-- params = { team = Team, position = Vector3, onDied = function(bot) }
-- Ritorna il bot (con .model, .root, .humanoid, .team, .name) oppure nil se la creazione fallisce.
function BotService.Spawn(params)
	counter += 1
	local team = params.team
	local model = createRig(team.TeamColor.Color)
	if not model then
		return nil
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then
		model:Destroy()
		return nil
	end

	model.Name = "Bot" .. counter
	humanoid.DisplayName = "[BOT] " .. counter
	humanoid.NameDisplayDistance = 40
	humanoid.MaxHealth = CONFIG.Health
	humanoid.Health = CONFIG.Health
	humanoid.WalkSpeed = CONFIG.WalkSpeed
	model:SetAttribute("IsBot", true)
	model.Parent = Workspace
	model:PivotTo(CFrame.new(params.position))
	pcall(function()
		root:SetNetworkOwner(nil) -- il server controlla il bot, nessun giocatore
	end)
	allModels[model] = true

	local primaryName = CONFIG.PrimaryChoices[math.random(#CONFIG.PrimaryChoices)]
	local armorName = CONFIG.ArmorChoices[math.random(#CONFIG.ArmorChoices)]
	-- stessa forma dello stato dei giocatori, così il loot alla morte funziona uguale
	local state = {
		armor = armorName,
		armorIntegrity = EquipmentConfig.Armors[armorName].Durability,
		food = 1,
		medikit = CONFIG.Medikits,
		slots = {
			Primary = newSlot(primaryName, CONFIG.PrimaryMags),
			Secondary = newSlot("Pistola", CONFIG.SecondaryMags),
			Melee = newSlot("Coltello", 0),
		},
	}

	local bot = {
		model = model,
		humanoid = humanoid,
		root = root,
		team = team,
		name = humanoid.DisplayName,
		state = state,
		active = "Primary",
		onDied = params.onDied,
		dead = false,

		nextThink = 0,
		nextShot = 0,
		reloadUntil = 0,
		pauseUntil = 0,
		healUntil = 0,
		burstLeft = 0,

		target = nil,
		targetRoot = nil,
		targetSince = 0,
		lastKnown = nil,
		lastSeen = -math.huge,
		visible = false,

		strafeDir = 1,
		nextStrafe = 0,
		goal = nil,
		goalUntil = 0,
		waypoints = nil,
		wpIndex = 1,
		pathGoal = nil,
		pathBusy = false,
		nextPath = 0,
		wantsMove = false,
		lastPos = root.Position,
		lastMoveCheck = os.clock(),
	}
	bots[model] = bot

	-- tag e attributi letti da FootstepClient per i passi dei bot
	CollectionService:AddTag(model, "Bot")
	model:SetAttribute("Weight", math.floor(PlayerState.WeightOf(state) * 10 + 0.5) / 10)
	model:SetAttribute("Sprinting", false)

	humanoid.Died:Connect(function()
		if bot.dead then
			return
		end
		bot.dead = true
		bots[model] = nil
		PlayerState.NotifyDied(nil, state, root.Position) -- il LootService lascia a terra l'equipaggiamento
		if bot.onDied then
			bot.onDied(bot)
		end
		Debris:AddItem(model, CONFIG.DespawnDelay)
	end)

	return bot
end

function BotService.CleanupAll()
	for model in pairs(allModels) do
		if model.Parent then
			model:Destroy()
		end
	end
	table.clear(allModels)
	table.clear(bots)
end

return BotService
