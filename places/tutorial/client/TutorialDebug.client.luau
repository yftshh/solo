local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local DebugLog = require(ReplicatedStorage.Shared.DebugLog)
local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local SpawnPhase2Mobs = RemoteEvents:WaitForChild("SpawnPhase2Mobs")

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end

	if input.KeyCode == Enum.KeyCode.P then
		DebugLog.client("Input", "Spawn mobs P")
		SpawnPhase2Mobs:FireServer()
	end
end)
