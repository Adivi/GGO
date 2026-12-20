-- LocalScript: StarterPlayer > StarterPlayerScripts > CommsClient
-- Radio di squadra nell'HUD: T = scrivi, F1-F4 = chiamate rapide.
-- La barra mostra quanto il segnale del team è "esposto": se arriva al massimo, i nemici
-- vedono dove sei sul radar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local Strings = require(ReplicatedStorage:WaitForChild("Strings"))
local CommsConfig = require(ReplicatedStorage:WaitForChild("CommsConfig"))

local remotes = ReplicatedStorage:WaitForChild("CommsRemotes")
local sendRemote = remotes:WaitForChild("Send")
local receiveRemote = remotes:WaitForChild("Receive")
local exposureRemote = remotes:WaitForChild("Exposure")

local LOG_LINES = 6
local LINE_LIFETIME = 20 -- secondi di visibilità di un messaggio

-- ===== UI =====
local gui = Instance.new("ScreenGui")
gui.Name = "CommsHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

-- sopra il pannello di stato del WeaponClient (in basso a sinistra)
local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0, 1)
panel.Position = UDim2.new(0, 24, 1, -120)
panel.Size = UDim2.fromOffset(380, 200)
panel.BackgroundTransparency = 1
panel.Visible = false
panel.Parent = gui

local logLabel = Instance.new("TextLabel")
logLabel.Position = UDim2.fromOffset(0, 0)
logLabel.Size = UDim2.fromOffset(380, 118)
logLabel.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
logLabel.BackgroundTransparency = 0.6
logLabel.TextColor3 = Color3.new(1, 1, 1)
logLabel.Font = Enum.Font.Gotham
logLabel.TextSize = 15
logLabel.TextXAlignment = Enum.TextXAlignment.Left
logLabel.TextYAlignment = Enum.TextYAlignment.Bottom
logLabel.TextWrapped = true
logLabel.RichText = true
logLabel.Text = ""
logLabel.Visible = false
logLabel.Parent = panel

local barBack = Instance.new("Frame")
barBack.Position = UDim2.fromOffset(0, 124)
barBack.Size = UDim2.fromOffset(380, 10)
barBack.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
barBack.BackgroundTransparency = 0.3
barBack.BorderSizePixel = 0
barBack.Parent = panel

local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(0, 1)
barFill.BackgroundColor3 = Color3.fromRGB(90, 220, 110)
barFill.BorderSizePixel = 0
barFill.Parent = barBack

local signalLabel = Instance.new("TextLabel")
signalLabel.Position = UDim2.fromOffset(0, 136)
signalLabel.Size = UDim2.fromOffset(380, 18)
signalLabel.BackgroundTransparency = 1
signalLabel.TextColor3 = Color3.new(1, 1, 1)
signalLabel.Font = Enum.Font.GothamBold
signalLabel.TextSize = 14
signalLabel.TextXAlignment = Enum.TextXAlignment.Left
signalLabel.Text = ""
signalLabel.Parent = panel

local hintLabel = Instance.new("TextLabel")
hintLabel.Position = UDim2.fromOffset(0, 154)
hintLabel.Size = UDim2.fromOffset(380, 16)
hintLabel.BackgroundTransparency = 1
hintLabel.TextColor3 = Color3.fromRGB(190, 200, 215)
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 13
hintLabel.TextXAlignment = Enum.TextXAlignment.Left
hintLabel.Text = Strings.Get("comms.hint")
hintLabel.Parent = panel

local input = Instance.new("TextBox")
input.Position = UDim2.fromOffset(0, 172)
input.Size = UDim2.fromOffset(380, 28)
input.BackgroundColor3 = Color3.fromRGB(30, 36, 48)
input.TextColor3 = Color3.new(1, 1, 1)
input.PlaceholderText = Strings.Get("comms.placeholder")
input.PlaceholderColor3 = Color3.fromRGB(140, 150, 165)
input.Font = Enum.Font.Gotham
input.TextSize = 15
input.TextXAlignment = Enum.TextXAlignment.Left
input.ClearTextOnFocus = false
input.Text = ""
input.Visible = false
input.Parent = panel

-- ===== Esposizione del segnale =====
local exposure = 0

local function updateBar()
	local ratio = math.clamp(exposure / CommsConfig.MaxExposure, 0, 1)
	barFill.Size = UDim2.fromScale(ratio, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(90, 220, 110):Lerp(Color3.fromRGB(255, 70, 70), ratio)

	local text = Strings.Get("comms.signal", exposure)
	local risky = exposure >= CommsConfig.WarnThreshold
	if risky then
		text ..= "   " .. Strings.Get("comms.risk")
	end
	signalLabel.Text = text
	signalLabel.TextColor3 = risky and Color3.fromRGB(255, 120, 120) or Color3.new(1, 1, 1)
end

exposureRemote.OnClientEvent:Connect(function(value)
	exposure = value
	updateBar()
end)
updateBar()

-- ===== Messaggi =====
local lines = {}

local function escape(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function refreshLog()
	local now = os.clock()
	local parts = {}
	for _, line in ipairs(lines) do
		if now - line.time < LINE_LIFETIME then
			table.insert(parts, ('<font color="#8fd3ff">[%s]</font> %s'):format(escape(line.name), escape(line.text)))
		end
	end
	logLabel.Text = table.concat(parts, "\n")
	logLabel.Visible = #parts > 0
end

receiveRemote.OnClientEvent:Connect(function(senderName, kind, content)
	local text = (kind == "quick") and Strings.Get("comms.quick." .. content) or content
	table.insert(lines, { name = senderName, text = text, time = os.clock() })
	while #lines > LOG_LINES do
		table.remove(lines, 1)
	end
	refreshLog()
end)

task.spawn(function()
	while true do
		task.wait(1)
		refreshLog()
	end
end)

-- ===== Input =====
local function openInput()
	input.Visible = true
	input:CaptureFocus()
	task.wait() -- toglie la "t" che ha aperto la casella
	input.Text = ""
end

input.FocusLost:Connect(function(enterPressed)
	local text = input.Text:match("^%s*(.-)%s*$")
	input.Text = ""
	input.Visible = false
	if enterPressed and #text > 0 then
		local length = utf8.len(text)
		if length and length > CommsConfig.MaxMessageLength then
			local cut = utf8.offset(text, CommsConfig.MaxMessageLength + 1)
			text = text:sub(1, cut - 1)
		end
		sendRemote:FireServer("text", text)
	end
end)

local quickKeys = {
	[Enum.KeyCode.F1] = 1,
	[Enum.KeyCode.F2] = 2,
	[Enum.KeyCode.F3] = 3,
	[Enum.KeyCode.F4] = 4,
}

UserInputService.InputBegan:Connect(function(inputObject, processed)
	if processed or not panel.Visible then
		return
	end
	if inputObject.KeyCode == Enum.KeyCode.T then
		task.spawn(openInput)
	else
		local index = quickKeys[inputObject.KeyCode]
		if index and CommsConfig.QuickCalls[index] then
			sendRemote:FireServer("quick", CommsConfig.QuickCalls[index])
		end
	end
end)

-- il pannello compare solo in partita e solo se si ha una squadra
RunService.RenderStepped:Connect(function()
	local visible = Workspace:GetAttribute("MatchState") == "InMatch" and player.Team ~= nil
	panel.Visible = visible
	if not visible then
		input.Visible = false
		if exposure ~= 0 then
			exposure = 0
			updateBar()
		end
	end
end)
