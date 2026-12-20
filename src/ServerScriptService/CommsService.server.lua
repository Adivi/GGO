-- Script: ServerScriptService > CommsService
-- Radio privata di squadra. Solo i compagni vedono i messaggi (filtrati da Roblox).
-- Ogni trasmissione aumenta l'esposizione del segnale del team: se è troppa,
-- la posizione di chi ha trasmesso viene segnata sul radar dei nemici.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")

local CommsConfig = require(ReplicatedStorage:WaitForChild("CommsConfig"))
local PlayerState = require(script.Parent:WaitForChild("PlayerState"))

local announceRemote = ReplicatedStorage:WaitForChild("MatchRemotes"):WaitForChild("Announce")

local remotes = Instance.new("Folder")
remotes.Name = "CommsRemotes"
remotes.Parent = ReplicatedStorage

local function newRemote(name)
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotes
	return remote
end

local sendRemote = newRemote("Send") -- client -> server: ("text", testo) oppure ("quick", id)
local receiveRemote = newRemote("Receive") -- server -> compagni: (nomeMittente, tipo, contenuto)
local exposureRemote = newRemote("Exposure") -- server -> compagni: valore 0..100
local traceRemote = newRemote("TraceMark") -- server -> nemici: { Name, Color, Position }

local quickSet = {}
for _, id in ipairs(CommsConfig.QuickCalls) do
	quickSet[id] = true
end

local teamData = {} -- [Team] = { exposure, lastTransmit, lastTrace, lastSent }
local lastMessage = {} -- [player] = os.clock()

local function getData(team)
	local data = teamData[team]
	if not data then
		data = { exposure = 0, lastTransmit = 0, lastTrace = -math.huge, lastSent = -1 }
		teamData[team] = data
	end
	return data
end

local function teamMembers(team)
	local list = {}
	for _, member in ipairs(Players:GetPlayers()) do
		if member.Team == team then
			table.insert(list, member)
		end
	end
	return list
end

local function sendExposure(team, data)
	local value = math.floor(data.exposure + 0.5)
	if value == data.lastSent then
		return
	end
	data.lastSent = value
	for _, member in ipairs(teamMembers(team)) do
		exposureRemote:FireClient(member, value)
	end
end

-- Rivela (in modo approssimato) dove si trova chi ha trasmesso
local function triggerTrace(sender, team, data)
	local root = sender.Character and sender.Character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end

	local angle = math.random() * math.pi * 2
	local offset = math.random() * CommsConfig.TraceInaccuracy
	local position = root.Position + Vector3.new(math.cos(angle) * offset, 0, math.sin(angle) * offset)
	local mark = { Name = team.Name, Color = team.TeamColor.Color, Position = position }

	for _, other in ipairs(Players:GetPlayers()) do
		if other.Team == team then
			announceRemote:FireClient(other, "comms.trace_warning")
		elseif other.Team ~= nil and PlayerState.Get(other) then -- solo nemici ancora in vita
			traceRemote:FireClient(other, mark)
			announceRemote:FireClient(other, "comms.trace_detected", team.Name)
		end
	end

	data.lastTrace = os.clock()
	data.exposure = CommsConfig.PostTraceExposure
end

local function deliver(sender, team, kind, payload, filterResult)
	for _, member in ipairs(teamMembers(team)) do
		if kind == "quick" then
			receiveRemote:FireClient(member, sender.Name, "quick", payload)
		else
			local ok, chat = pcall(filterResult.GetChatForUserAsync, filterResult, member.UserId)
			if ok then
				receiveRemote:FireClient(member, sender.Name, "text", chat)
			end
		end
	end
end

sendRemote.OnServerEvent:Connect(function(player, kind, payload)
	if Workspace:GetAttribute("MatchState") ~= "InMatch" then
		return
	end
	local team = player.Team
	if not team or not PlayerState.Get(player) then
		return -- solo chi è vivo può trasmettere
	end
	if type(payload) ~= "string" then
		return
	end

	local now = os.clock()
	if now - (lastMessage[player] or 0) < CommsConfig.MessageCooldown then
		return
	end

	local cost
	local text
	if kind == "quick" then
		if not quickSet[payload] then
			return
		end
		cost = CommsConfig.QuickCost
	elseif kind == "text" then
		text = payload:match("^%s*(.-)%s*$")
		local length = utf8.len(text)
		if not length or length < 1 or length > CommsConfig.MaxMessageLength then
			return
		end
		cost = CommsConfig.TextBaseCost + length * CommsConfig.TextCostPerChar
	else
		return
	end
	lastMessage[player] = now

	-- esposizione: si aggiorna subito, anche se il filtro del testo richiede tempo
	local data = getData(team)
	data.exposure = math.min(CommsConfig.MaxExposure, data.exposure + cost)
	data.lastTransmit = now
	if data.exposure >= CommsConfig.TraceThreshold and now - data.lastTrace >= CommsConfig.TraceCooldown then
		triggerTrace(player, team, data)
	end
	sendExposure(team, data)

	-- consegna ai compagni
	if kind == "quick" then
		deliver(player, team, "quick", payload)
	else
		task.spawn(function()
			local ok, filterResult = pcall(TextService.FilterStringAsync, TextService, text, player.UserId)
			if ok then
				deliver(player, team, "text", text, filterResult)
			end
		end)
	end
end)

-- Cala l'esposizione col silenzio e pulisce i team finiti
task.spawn(function()
	while true do
		task.wait(1)
		local now = os.clock()
		for team, data in pairs(teamData) do
			if not team.Parent then
				teamData[team] = nil
			else
				if data.exposure > 0 and now - data.lastTransmit > CommsConfig.DecayDelay then
					data.exposure = math.max(0, data.exposure - CommsConfig.DecayPerSecond)
				end
				sendExposure(team, data)
			end
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	lastMessage[player] = nil
end)
