-- LocalScript: StarterPlayer > StarterPlayerScripts > FootstepClient
-- Rumore dei passi legato al peso: più sei carico, più il passo è forte, basso e si sente da lontano.
-- Chi corre fa ancora più rumore. Legge gli attributi "Weight" e "Sprinting" impostati dal server.
--
-- IMPORTANTE: per non avere i passi doppi, crea in StarterPlayerScripts un LocalScript VUOTO
-- chiamato esattamente "RbxCharacterSounds": sostituisce quello predefinito di Roblox.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer

local STEP_SOUND = "rbxasset://sounds/action_footsteps_plastic.mp3"
local STEP_LENGTH = 4 -- stud percorsi tra un passo e l'altro
local MIN_SPEED = 3

local trackers = {} -- [player] = { sound, timer }

local function getTracker(player, root)
	local tracker = trackers[player]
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
	trackers[player] = tracker
	return tracker
end

RunService.Heartbeat:Connect(function(dt)
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 then
			local velocity = root.AssemblyLinearVelocity
			local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			local grounded = humanoid.FloorMaterial ~= Enum.Material.Air

			if speed > MIN_SPEED and grounded then
				local tracker = getTracker(player, root)
				tracker.timer += dt * speed
				if tracker.timer >= STEP_LENGTH then
					tracker.timer = 0

					local weight = player:GetAttribute("Weight") or 10
					local heaviness = math.clamp(weight / 40, 0, 1)
					local sprinting = player:GetAttribute("Sprinting") == true

					local volume = 0.25 + heaviness * 0.75
					local range = 35 + weight * 2.5
					if sprinting then
						volume *= 1.4
						range += 25
					end
					if player == localPlayer then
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
				local tracker = trackers[player]
				if tracker then
					tracker.timer = STEP_LENGTH * 0.7 -- il primo passo parte subito
				end
			end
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
