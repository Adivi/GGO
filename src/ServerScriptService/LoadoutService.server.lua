-- Script: ServerScriptService > LoadoutService
-- Scelta dell'equipaggiamento (solo in lobby), stato allo spawn, sprint con stamina,
-- uso di cibo e medikit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local EquipmentConfig = require(ReplicatedStorage:WaitForChild("EquipmentConfig"))
local PlayerState = require(script.Parent:WaitForChild("PlayerState"))

local remotes = Instance.new("Folder")
remotes.Name = "LoadoutRemotes"
remotes.Parent = ReplicatedStorage

local function newRemote(name)
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotes
	return remote
end

local setLoadoutRemote = newRemote("SetLoadout")
local resultRemote = newRemote("LoadoutResult")
local sprintRemote = newRemote("Sprint")
local useItemRemote = newRemote("UseItem")

local function humanoidOf(player)
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

-- ===== Scelta equipaggiamento =====
setLoadoutRemote.OnServerEvent:Connect(function(player, loadout)
	if Workspace:GetAttribute("MatchState") == "InMatch" then
		resultRemote:FireClient(player, false, "loadout.only_in_lobby")
		return
	end

	local ok, err, a, b = PlayerState.SetChosenLoadout(player, loadout)
	if not ok then
		resultRemote:FireClient(player, false, err, a, b)
		return
	end

	-- in lobby lo applichiamo subito, così si può provare
	local humanoid = humanoidOf(player)
	if humanoid and humanoid.Health > 0 then
		PlayerState.Spawn(player)
	end
	resultRemote:FireClient(player, true, "loadout.confirmed")
end)

-- ===== Sprint =====
sprintRemote.OnServerEvent:Connect(function(player, wanted)
	if type(wanted) ~= "boolean" then
		return
	end
	PlayerState.SetSprint(player, wanted)
end)

-- ===== Cibo e medikit =====
useItemRemote.OnServerEvent:Connect(function(player, item)
	local state = PlayerState.Get(player)
	local humanoid = humanoidOf(player)
	if not state or not humanoid or humanoid.Health <= 0 then
		return
	end
	if state.busy or state.reloading then
		return
	end

	local spec
	if item == "Food" then
		if state.food <= 0 or state.stamina >= EquipmentConfig.MaxStamina - 1 then
			return
		end
		spec = EquipmentConfig.Food
	elseif item == "Medikit" then
		-- regola: i medikit non si usano durante lo sprint
		if state.medikit <= 0 or state.sprinting or humanoid.Health >= humanoid.MaxHealth then
			return
		end
		spec = EquipmentConfig.Medikit
	else
		return
	end

	state.sprinting = false
	state.busy = true
	state.useId += 1
	local myUseId = state.useId
	PlayerState.Refresh(player) -- applica il rallentamento

	task.delay(spec.UseTime, function()
		-- annullato se il giocatore è morto, ha ricevuto un colpo o è rinato
		if PlayerState.Get(player) ~= state or state.useId ~= myUseId or not state.busy then
			return
		end
		state.busy = false

		local hum = humanoidOf(player)
		if hum and hum.Health > 0 then
			if item == "Food" then
				state.food -= 1
				state.stamina = math.min(EquipmentConfig.MaxStamina, state.stamina + spec.Stamina)
				state.regenBoostUntil = os.clock() + spec.RegenBoostTime
			else
				state.medikit -= 1
				hum.Health = math.min(hum.MaxHealth, hum.Health + spec.Heal)
			end
		end
		PlayerState.Refresh(player)
		player:SetAttribute("Stamina", math.floor(state.stamina + 0.5))
	end)
end)

-- ===== Stamina =====
task.spawn(function()
	local last = os.clock()
	while true do
		task.wait(0.2)
		local now = os.clock()
		local dt = now - last
		last = now

		for player, state in pairs(PlayerState.All()) do
			local humanoid = humanoidOf(player)
			if humanoid and humanoid.Health > 0 then
				if state.sprinting then
					if humanoid.MoveDirection.Magnitude > 0.1 then
						state.stamina -= EquipmentConfig.StaminaDrain * state.tier.StaminaCost * dt
						if state.stamina <= 0 then
							state.stamina = 0
							PlayerState.SetSprint(player, false)
						end
					end
				else
					local boost = (now < state.regenBoostUntil) and EquipmentConfig.Food.RegenBoost or 1
					state.stamina = math.min(EquipmentConfig.MaxStamina, state.stamina + EquipmentConfig.StaminaRegen * boost * dt)
				end
				player:SetAttribute("Stamina", math.floor(state.stamina + 0.5))
			end
		end
	end
end)

-- ===== Spawn e morte =====
local function onCharacterAdded(player, character)
	local humanoid = character:WaitForChild("Humanoid")
	local state = PlayerState.Spawn(player)
	humanoid.Died:Connect(function()
		if PlayerState.Get(player) == state then
			local root = character:FindFirstChild("HumanoidRootPart")
			PlayerState.NotifyDied(player, state, root and root.Position) -- per il loot a terra
			PlayerState.Clear(player)
		end
	end)
end

local function setupPlayer(player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

Players.PlayerAdded:Connect(setupPlayer)
for _, player in ipairs(Players:GetPlayers()) do
	setupPlayer(player)
end

Players.PlayerRemoving:Connect(function(player)
	PlayerState.Clear(player, true)
end)
