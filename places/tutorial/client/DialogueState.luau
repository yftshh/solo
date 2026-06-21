--!strict

--[[
	DialogueState — shared client flag so combat/movement input can be suppressed during dialogue.
]]

local DialogueState = {}

local active = false

function DialogueState.setActive(value: boolean)
	active = value
end

function DialogueState.isActive(): boolean
	return active
end

return DialogueState
