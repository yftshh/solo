--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

local BlockInput = {}

local cooldownEndsAt = 0
local cooldownStartedCallbacks: { (duration: number) -> () } = {}
local blockFiredCallbacks: { () -> () } = {}

local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local ToggleBlock = RemoteEvents:WaitForChild("ToggleBlock")
local BlockState = RemoteEvents:WaitForChild("BlockState")

function BlockInput.isOnCooldown(): boolean
	return os.clock() < cooldownEndsAt
end

function BlockInput.onCooldownStarted(callback: (duration: number) -> ())
	table.insert(cooldownStartedCallbacks, callback)
end

function BlockInput.onBlockFired(callback: () -> ())
	table.insert(blockFiredCallbacks, callback)
end

function BlockInput.startCooldown(duration: number)
	if duration <= 0 then
		return
	end

	cooldownEndsAt = os.clock() + duration
	for _, callback in cooldownStartedCallbacks do
		callback(duration)
	end
end

function BlockInput.fireBlock()
	if os.clock() < cooldownEndsAt then
		DebugLog.client("Block", `fireBlock blocked: cooldown {math.ceil(cooldownEndsAt - os.clock())}s left`)
		return
	end

	DebugLog.client("Block", "fireBlock -> FireServer ToggleBlock")
	for _, callback in blockFiredCallbacks do
		callback()
	end
	ToggleBlock:FireServer()
end

BlockState.OnClientEvent:Connect(function(payload: any)
	if typeof(payload) ~= "table" then
		return
	end

	if payload.active == true then
		return
	end

	local cooldownUntil = payload.cooldownUntil
	if typeof(cooldownUntil) == "number" and cooldownUntil > os.clock() then
		local duration = cooldownUntil - os.clock()
		DebugLog.client("Block", `Server cooldown={duration}s`)
		BlockInput.startCooldown(duration)
	end
end)

return BlockInput
