-- LocalScript: StarterPlayer > StarterPlayerScripts > DropMenu
-- Tasto X: piccolo menu per lasciare a terra parte dell'equipaggiamento e alleggerirti.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Strings = require(ReplicatedStorage:WaitForChild("Strings"))
local dropRemote = ReplicatedStorage:WaitForChild("LootRemotes"):WaitForChild("DropItem")

local gui = Instance.new("ScreenGui")
gui.Name = "DropMenu"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0, 0.5)
panel.Position = UDim2.new(0, 24, 0.5, 0)
panel.Size = UDim2.fromOffset(220, 230)
panel.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
panel.BackgroundTransparency = 0.1
panel.Visible = false
panel.Parent = gui
Instance.new("UICorner").Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 34)
title.BackgroundTransparency = 1
title.Text = Strings.Get("drop.title")
title.TextColor3 = Color3.fromRGB(120, 200, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.Parent = panel

-- { chiave testo in Strings, oggetto da lasciare }
local entries = {
	{ "drop.armor", "Armor" },
	{ "drop.food", "Food" },
	{ "drop.medkit", "Medikit" },
	{ "drop.ammo", "Ammo" },
}

for index, entry in ipairs(entries) do
	local button = Instance.new("TextButton")
	button.Position = UDim2.fromOffset(12, 40 + (index - 1) * 44)
	button.Size = UDim2.new(1, -24, 0, 36)
	button.BackgroundColor3 = Color3.fromRGB(45, 52, 66)
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Font = Enum.Font.GothamBold
	button.TextSize = 15
	button.Text = Strings.Get(entry[1])
	button.Parent = panel
	Instance.new("UICorner").Parent = button
	button.Activated:Connect(function()
		dropRemote:FireServer(entry[2])
	end)
end

UserInputService.InputBegan:Connect(function(input, processed)
	if not processed and input.KeyCode == Enum.KeyCode.X then
		panel.Visible = not panel.Visible
	end
end)
