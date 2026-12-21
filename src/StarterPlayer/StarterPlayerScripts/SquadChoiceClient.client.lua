-- LocalScript: StarterPlayer > StarterPlayerScripts > SquadChoiceClient
-- Durante il timer della lobby, se la tua squadra è incompleta compare questo pannello:
-- scegli se riempire i posti vuoti con dei bot oppure prendere un bonus di salute.
-- Vince la maggioranza della squadra; in parità o senza voti si usano i bot.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local Strings = require(ReplicatedStorage:WaitForChild("Strings"))
local remotes = ReplicatedStorage:WaitForChild("SquadRemotes")
local infoRemote = remotes:WaitForChild("SquadInfo")
local voteRemote = remotes:WaitForChild("SquadVote")

local COLOR_IDLE = Color3.fromRGB(45, 52, 66)
local COLOR_SELECTED = Color3.fromRGB(40, 120, 70)

-- ===== UI =====
local gui = Instance.new("ScreenGui")
gui.Name = "SquadChoice"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0)
panel.Position = UDim2.new(0.5, 0, 0, 120)
panel.Size = UDim2.fromOffset(440, 210)
panel.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
panel.BackgroundTransparency = 0.05
panel.Visible = false
panel.Parent = gui
Instance.new("UICorner").Parent = panel

local function makeLabel(text, y, height, size, color, bold)
	local label = Instance.new("TextLabel")
	label.Position = UDim2.fromOffset(16, y)
	label.Size = UDim2.fromOffset(408, height)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
	label.TextSize = size
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Parent = panel
	return label
end

local function makeButton(x)
	local button = Instance.new("TextButton")
	button.Position = UDim2.fromOffset(x, 92)
	button.Size = UDim2.fromOffset(198, 44)
	button.BackgroundColor3 = COLOR_IDLE
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Font = Enum.Font.GothamBold
	button.TextSize = 15
	button.TextWrapped = true
	button.Parent = panel
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = button
	return button
end

local titleLabel = makeLabel("", 12, 24, 20, Color3.fromRGB(120, 200, 255), true)
local missingLabel = makeLabel("", 42, 44, 15, Color3.new(1, 1, 1), false)
local botsButton = makeButton(16)
local healthButton = makeButton(226)
local votesLabel = makeLabel("", 146, 20, 14, Color3.fromRGB(190, 200, 215), false)
local membersLabel = makeLabel("", 170, 34, 14, Color3.fromRGB(190, 200, 215), false)

-- ===== Stato =====
local info = nil

local function refresh()
	local visible = info ~= nil
		and info.missing > 0
		and Workspace:GetAttribute("MatchState") == "Lobby"
	panel.Visible = visible
	if not visible then
		return
	end

	titleLabel.Text = Strings.Get("squad.title")
	missingLabel.Text = Strings.Get("squad.missing", info.missing)
	botsButton.Text = Strings.Get("squad.opt_bots", info.missing)
	healthButton.Text = Strings.Get("squad.opt_health", info.bonus)
	botsButton.BackgroundColor3 = info.mine == "bots" and COLOR_SELECTED or COLOR_IDLE
	healthButton.BackgroundColor3 = info.mine == "health" and COLOR_SELECTED or COLOR_IDLE
	votesLabel.Text = Strings.Get("squad.votes", info.botVotes, info.healthVotes)
	membersLabel.Text = Strings.Get("squad.members", table.concat(info.members, ", "))
end

local function vote(choice)
	if not info then
		return
	end
	info.mine = choice -- risposta immediata; il server poi manda i conteggi aggiornati
	refresh()
	voteRemote:FireServer(choice)
end

botsButton.Activated:Connect(function()
	vote("bots")
end)
healthButton.Activated:Connect(function()
	vote("health")
end)

infoRemote.OnClientEvent:Connect(function(newInfo)
	info = newInfo
	refresh()
end)

Workspace:GetAttributeChangedSignal("MatchState"):Connect(refresh)
refresh()
