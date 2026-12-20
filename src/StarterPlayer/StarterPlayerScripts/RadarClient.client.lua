-- LocalScript: StarterPlayer > StarterPlayerScripts > RadarClient
-- Minimappa tattica: tu e i compagni in tempo reale, gli avversari solo quando arriva
-- l'impulso radar (poi il punto sbiadisce), più il bordo della zona sicura. Tasto M = ingrandisci.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local radarRemote = ReplicatedStorage:WaitForChild("MatchRemotes"):WaitForChild("RadarPulse")
local traceRemote = ReplicatedStorage:WaitForChild("CommsRemotes"):WaitForChild("TraceMark")

local SIZE_SMALL = 220
local SIZE_BIG = 460
local FADE_TIME = 25 -- secondi perché un punto avversario sbiadisca quasi del tutto

local gui = Instance.new("ScreenGui")
gui.Name = "RadarHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local map = Instance.new("Frame")
map.AnchorPoint = Vector2.new(1, 0)
map.Position = UDim2.new(1, -16, 0, 16)
map.Size = UDim2.fromOffset(SIZE_SMALL, SIZE_SMALL)
map.BackgroundColor3 = Color3.fromRGB(10, 18, 24)
map.BackgroundTransparency = 0.15
map.ClipsDescendants = true
map.Visible = false
map.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0.5, 0)
corner.Parent = map

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(70, 180, 220)
stroke.Thickness = 2
stroke.Parent = map

-- cerchi di riferimento
for _, scale in ipairs({ 0.33, 0.66 }) do
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(scale, scale)
	ring.BackgroundTransparency = 1
	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = UDim.new(0.5, 0)
	ringCorner.Parent = ring
	local ringStroke = Instance.new("UIStroke")
	ringStroke.Color = Color3.fromRGB(40, 90, 110)
	ringStroke.Thickness = 1
	ringStroke.Parent = ring
	ring.Parent = map
end

-- bordo della zona sicura
local zoneRing = Instance.new("Frame")
zoneRing.AnchorPoint = Vector2.new(0.5, 0.5)
zoneRing.Position = UDim2.fromScale(0.5, 0.5)
zoneRing.Size = UDim2.fromScale(1, 1)
zoneRing.BackgroundTransparency = 1
local zoneCorner = Instance.new("UICorner")
zoneCorner.CornerRadius = UDim.new(0.5, 0)
zoneCorner.Parent = zoneRing
local zoneStroke = Instance.new("UIStroke")
zoneStroke.Color = Color3.fromRGB(80, 170, 255)
zoneStroke.Thickness = 3
zoneStroke.Parent = zoneRing
zoneRing.Parent = map

-- punti riutilizzabili
local dots = {}
local function getDot(index)
	local dot = dots[index]
	if not dot then
		dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.BorderSizePixel = 0
		local dotCorner = Instance.new("UICorner")
		dotCorner.CornerRadius = UDim.new(0.5, 0)
		dotCorner.Parent = dot
		dot.Parent = map
		dots[index] = dot
	end
	return dot
end

local pulses = {} -- lista di { Name, Color, Position, received }
radarRemote.OnClientEvent:Connect(function(data)
	local now = os.clock()
	pulses = {}
	for _, entry in ipairs(data) do
		table.insert(pulses, {
			Name = entry.Name,
			Color = entry.Color,
			Position = entry.Position,
			received = now,
		})
	end
end)

-- Segnali radio intercettati: rivelano (con un po' di errore) dove ha trasmesso una squadra nemica
local TRACE_COLOR = Color3.fromRGB(255, 150, 40)
local TRACE_FADE = 15
local traces = {}
traceRemote.OnClientEvent:Connect(function(mark)
	table.insert(traces, { Position = mark.Position, received = os.clock() })
end)

UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.M then
		local big = map.Size.X.Offset == SIZE_SMALL
		local size = big and SIZE_BIG or SIZE_SMALL
		map.Size = UDim2.fromOffset(size, size)
		map.AnchorPoint = big and Vector2.new(0.5, 0.5) or Vector2.new(1, 0)
		map.Position = big and UDim2.fromScale(0.5, 0.5) or UDim2.new(1, -16, 0, 16)
	end
end)

RunService.RenderStepped:Connect(function()
	local inMatch = Workspace:GetAttribute("MatchState") == "InMatch"
	map.Visible = inMatch
	if not inMatch then
		pulses = {}
		traces = {}
		return
	end

	local centerX = Workspace:GetAttribute("MapCenterX") or 0
	local centerZ = Workspace:GetAttribute("MapCenterZ") or 0
	local radius = Workspace:GetAttribute("MapRadius") or 400

	local function toMap(position)
		local nx = math.clamp((position.X - centerX) / radius, -1, 1)
		local nz = math.clamp((position.Z - centerZ) / radius, -1, 1)
		return UDim2.fromScale(0.5 + nx * 0.5, 0.5 + nz * 0.5)
	end

	local used = 0
	local function drawDot(position, color, size, transparency)
		used += 1
		local dot = getDot(used)
		dot.Visible = true
		dot.Position = toMap(position)
		dot.Size = UDim2.fromOffset(size, size)
		dot.BackgroundColor3 = color
		dot.BackgroundTransparency = transparency
	end

	-- zona sicura
	local zone = Workspace:FindFirstChild("SafeZone")
	if zone then
		local ratio = math.clamp((zone.Size.Y / 2) / radius, 0, 1.5)
		zoneRing.Size = UDim2.fromScale(ratio, ratio)
		zoneRing.Visible = true
	else
		zoneRing.Visible = false
	end

	-- avversari: solo dagli impulsi radar, sbiadiscono col tempo
	local now = os.clock()
	local ownTeamName = player.Team and player.Team.Name
	for _, pulse in ipairs(pulses) do
		if pulse.Name ~= ownTeamName then
			local age = math.clamp((now - pulse.received) / FADE_TIME, 0, 1)
			drawDot(pulse.Position, pulse.Color, 12, 0.1 + age * 0.75)
		end
	end

	-- segnali radio intercettati (più grandi, sbiadiscono in fretta)
	for index = #traces, 1, -1 do
		local age = (now - traces[index].received) / TRACE_FADE
		if age >= 1 then
			table.remove(traces, index)
		else
			drawDot(traces[index].Position, TRACE_COLOR, 16, 0.1 + age * 0.85)
		end
	end

	-- compagni di squadra in tempo reale
	if player.Team then
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= player and other.Team == player.Team then
				local root = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
				local humanoid = other.Character and other.Character:FindFirstChildOfClass("Humanoid")
				if root and humanoid and humanoid.Health > 0 then
					drawDot(root.Position, Color3.fromRGB(90, 230, 120), 10, 0)
				end
			end
		end
	end

	-- tu
	local ownRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if ownRoot then
		drawDot(ownRoot.Position, Color3.new(1, 1, 1), 12, 0)
	end

	for index = used + 1, #dots do
		dots[index].Visible = false
	end
end)
