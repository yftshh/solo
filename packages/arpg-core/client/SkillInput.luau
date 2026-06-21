--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

local SkillInput = {}

local lastFireTime = 0
local CLIENT_DEBOUNCE = 0.15

local cooldownEndsAt = 0
local cooldownStartedCallbacks: { (duration: number) -> () } = {}
local skillFiredCallbacks: { () -> () } = {}

local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local UseSkill1 = RemoteEvents:WaitForChild("UseSkill1")

function SkillInput.isOnCooldown(): boolean
	return os.clock() < cooldownEndsAt
end

function SkillInput.onCooldownStarted(callback: (duration: number) -> ())
	table.insert(cooldownStartedCallbacks, callback)
end

function SkillInput.onSkillFired(callback: () -> ())
	table.insert(skillFiredCallbacks, callback)
end

function SkillInput.startCooldown(duration: number)
	cooldownEndsAt = os.clock() + duration
	for _, callback in cooldownStartedCallbacks do
		callback(duration)
	end
end

function SkillInput.fireSkill1()
	local now = os.clock()
	if now - lastFireTime < CLIENT_DEBOUNCE then
		DebugLog.client("Skill", "fireSkill1 blocked: debounce")
		return
	end
	if now < cooldownEndsAt then
		DebugLog.client("Skill", `fireSkill1 blocked: cooldown {math.ceil(cooldownEndsAt - now)}s left`)
		return
	end

	lastFireTime = now
	DebugLog.client("Skill", "fireSkill1 -> FireServer UseSkill1")
	for _, callback in skillFiredCallbacks do
		callback()
	end
	UseSkill1:FireServer()
end

UseSkill1.OnClientEvent:Connect(function(cooldownDuration: number)
	if typeof(cooldownDuration) ~= "number" then
		cooldownDuration = CombatConfig.SKILL1_COOLDOWN
	end
	DebugLog.client("Skill", `Server confirmed cooldown={cooldownDuration}s`)
	SkillInput.startCooldown(cooldownDuration)
end)

return SkillInput
