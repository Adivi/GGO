-- LocalScript: StarterPlayer > StarterPlayerScripts > FootstepClient
-- Rumore dei passi legato al peso: più sei carico, più il passo è forte, basso e si sente da lontano.
-- Chi corre fa ancora più rumore. Vale per i giocatori e per i bot: legge gli attributi "Weight" e
-- "Sprinting" impostati dal server (sul Player o sul modello del bot, che ha il tag "Bot").
--
-- IMPORTANTE: per non avere i passi doppi, crea in StarterPlayerScripts un LocalScript VUOTO
-- chiamato esattamente "RbxCharacterSounds": sostituisce quello predefinito di Roblox.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local STEP_SOUND = "rbxasset://sounds/action_footsteps_plastic.mp3"
local STEP_LENGTH = 4 -- stud percorsi tra un passo e l'altro
local MIN_SPEED = 3

-- [fonte] = { sound, timer }. La fonte è un Player oppure il Model di un bot.
local trackers = {}

local function getTracker(source, root)
	local tracker = trackers[source]
	if tracker and tracker.sound.Parent == root then
		return tracker
	end
	if tracker then
		tracker.sound:Destroy()
	end

	local sound = Instance.new("Sound")
	sound.Name = "Footstep"
	sound.SoundId = STEP_SOUND
	sound.RollOffMode = Enum.RollOffMode.Linear
	sound.RollOffMinDistance = 6
	sound.Parent = root

	tracker = { sound = sound, timer = 0 }
	trackers[source] = tracker
	return tracker
end

-- source: dove stanno gli attributi (Player o Model del bot); character: il personaggio che si muove
local function updateSource(source, character, dt)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (root and humanoid and humanoid.Health > 0) then
		return
	end

	local velocity = root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local grounded = humanoid.FloorMaterial ~= Enum.Material.Air

	if speed > MIN_SPEED and grounded then
		local tracker = getTracker(source, root)
		tracker.timer += dt * speed
		if tracker.timer >= STEP_LENGTH then
			tracker.timer = 0

			local weight = source:GetAttribute("Weight") or 10
			local heaviness = math.clamp(weight / 40, 0, 1)
			local sprinting = source:GetAttribute("Sprinting") == true

			local volume = 0.25 + heaviness * 0.75
			local range = 35 + weight * 2.5
			if sprinting then
				volume *= 1.4
				range += 25
			end
			if source == localPlayer then
				volume *= 0.4 -- i propri passi si sentono meno
			end

			local sound = tracker.sound
			sound.Volume = math.min(volume, 1.5)
			sound.RollOffMaxDistance = range
			sound.PlaybackSpeed = 1.1 - heaviness * 0.35 -- più pesante = suono più grave
			sound.TimePosition = 0
			sound:Play()
		end
	else
		local tracker = trackers[source]
		if tracker then
			tracker.timer = STEP_LENGTH * 0.7 -- il primo passo parte subito
		end
	end
end

RunService.Heartbeat:Connect(function(dt)
	for _, player in ipairs(Players:GetPlayers()) do
		updateSource(player, player.Character, dt)
	end
	for _, bot in ipairs(CollectionService:GetTagged("Bot")) do
		updateSource(bot, bot, dt)
	end

	-- pulizia dei bot che non esistono più
	for source, tracker in pairs(trackers) do
		if typeof(source) == "Instance" and source:IsA("Model") and not source:IsDescendantOf(Workspace) then
			tracker.sound:Destroy()
			trackers[source] = nil
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local tracker = trackers[player]
	if tracker then
		tracker.sound:Destroy()
		trackers[player] = nil
	end
end)
