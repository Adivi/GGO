-- Script: ServerScriptService > WeaponService  (sostituisce la versione precedente)
-- Il server decide tutto: cadenza di fuoco, munizioni, raycast, armatura e danni.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("WeaponConfig"))
local PlayerState = require(script.Parent:WaitForChild("PlayerState"))
local BotService = require(script.Parent:WaitForChild("BotService"))

local DRAW_TIME = 0.35 -- tempo per estrarre un'arma dopo il cambio

local remotes = Instance.new("Folder")
remotes.Name = "WeaponRemotes"
remotes.Parent = ReplicatedStorage

local function newRemote(name)
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotes
	return remote
end

local fireRemote = newRemote("Fire")
local reloadRemote = newRemote("Reload")
local switchRemote = newRemote("Switch")
local syncRemote = newRemote("Sync")
local ammoRemote = newRemote("AmmoUpdate")
local hitRemote = newRemote("HitMarker")

local function sendAmmo(player)
	local state = PlayerState.Get(player)
	if not state then
		return
	end
	local slot = state.slots[state.active]
	ammoRemote:FireClient(player, state.active, slot.name, slot.ammo, slot.reserve, state.reloading)
end

PlayerState.OnSpawned:Connect(sendAmmo)
syncRemote.OnServerEvent:Connect(sendAmmo)

-- ===== Ricarica =====
local function startReload(player)
	local state = PlayerState.Get(player)
	if not state or state.reloading or state.busy then
		return
	end
	local slot = state.slots[state.active]
	local cfg = Config[slot.name]
	if cfg.Infinite or slot.ammo >= cfg.MagSize or slot.reserve <= 0 then
		return
	end

	state.reloading = true
	state.reloadId += 1
	local myId = state.reloadId
	sendAmmo(player)

	task.delay(cfg.ReloadTime, function()
		-- annullata se il giocatore è morto o ha cambiato arma
		if PlayerState.Get(player) ~= state or state.reloadId ~= myId then
			return
		end
		local moved = math.min(cfg.MagSize - slot.ammo, slot.reserve)
		slot.ammo += moved
		slot.reserve -= moved
		state.reloading = false
		sendAmmo(player)
	end)
end

reloadRemote.OnServerEvent:Connect(startReload)

-- ===== Cambio arma =====
switchRemote.OnServerEvent:Connect(function(player, slotName)
	local state = PlayerState.Get(player)
	if not state or state.busy then
		return
	end
	if slotName ~= "Primary" and slotName ~= "Secondary" and slotName ~= "Melee" then
		return
	end
	if state.active == slotName then
		return
	end
	state.reloadId += 1 -- annulla un'eventuale ricarica
	state.reloading = false
	state.active = slotName
	state.drawUntil = os.clock() + DRAW_TIME
	PlayerState.Refresh(player) -- ogni arma ha la sua mobilità
	sendAmmo(player)
end)

-- ===== Colpi =====
local function applyHit(shooter, cfg, result)
	local hitPart = result.Instance
	local model = hitPart:FindFirstAncestorOfClass("Model")
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local victim = Players:GetPlayerFromCharacter(model)
	if victim then
		if victim == shooter then
			return
		end
		-- niente fuoco amico
		if victim.Team ~= nil and victim.Team == shooter.Team then
			return
		end
	elseif BotService.IsBot(model) then
		-- niente fuoco amico nemmeno sui bot della propria squadra
		if shooter.Team ~= nil and BotService.TeamOf(model) == shooter.Team then
			return
		end
	end

	local isHead = hitPart.Name == "Head"
	local damage = cfg.Damage
	if isHead then
		damage *= cfg.HeadshotMultiplier
	end
	if victim then
		damage = PlayerState.ApplyDamage(victim, damage) -- armatura e usura
	elseif BotService.IsBot(model) then
		damage = BotService.ApplyDamage(model, damage)
	end

	humanoid:SetAttribute("LastAttacker", shooter.UserId)
	humanoid:SetAttribute("LastAttackerName", shooter.Name) -- per il kill feed
	humanoid:TakeDamage(damage)
	hitRemote:FireClient(shooter, isHead)
end

fireRemote.OnServerEvent:Connect(function(player, targetPos)
	if typeof(targetPos) ~= "Vector3" then
		return
	end

	local state = PlayerState.Get(player)
	if not state or state.reloading or state.busy then
		return
	end
	local now = os.clock()
	if now < state.drawUntil then
		return
	end

	local slot = state.slots[state.active]
	local cfg = Config[slot.name]
	if not cfg.Infinite and slot.ammo <= 0 then
		return
	end
	if now - state.lastShot < cfg.FireRate * 0.9 then
		return
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local head = character and character:FindFirstChild("Head")
	if not humanoid or humanoid.Health <= 0 or not head then
		return
	end

	local origin = head.Position
	local toTarget = targetPos - origin
	local distance = toTarget.Magnitude
	if distance ~= distance or distance < 0.1 then
		return
	end
	local baseDirection = toTarget.Unit

	state.lastShot = now
	if not cfg.Infinite then
		slot.ammo -= 1
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }

	for _ = 1, cfg.Pellets do
		local direction = baseDirection
		if cfg.Spread > 0 then
			local spread = math.rad(cfg.Spread)
			local offset = CFrame.Angles((math.random() - 0.5) * 2 * spread, (math.random() - 0.5) * 2 * spread, 0)
			direction = (CFrame.lookAt(Vector3.zero, baseDirection) * offset).LookVector
		end
		local result = Workspace:Raycast(origin, direction * cfg.Range, params)
		if result then
			applyHit(player, cfg, result)
		end
	end

	PlayerState.Refresh(player) -- sparando il peso cala, quindi si diventa più veloci
	sendAmmo(player)
	if not cfg.Infinite and slot.ammo == 0 then
		startReload(player) -- ricarica automatica se ci sono caricatori di scorta
	end
end)
