--!strict

--[[
	DialogueService — server-side dialogue state, tree navigation, and validation.
	Shared between DialogueServerController (trigger/remotes) and TutorialMobSpawner (Phase 2 hook).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DialogueTree = require(ReplicatedStorage.Shared.DialogueTree)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

export type DialogueChoicePayload = {
	text: string,
	playerResponse: string,
}

export type DialoguePayload = {
	text: string,
	speaker: string,
	choices: { DialogueChoicePayload },
}

type PlayerDialogueState = {
	active: boolean,
	currentNodeId: string,
}

local DialogueService = {}

local playerStates: { [Player]: PlayerDialogueState } = {}
local startRemote: RemoteEvent? = nil
local endRemote: RemoteEvent? = nil

local function getNode(nodeId: string): DialogueTree.DialogueNode?
	return DialogueTree.Tree[nodeId]
end

local function buildPayloadFromNode(nodeId: string): DialoguePayload?
	local node = getNode(nodeId)
	if not node then
		return nil
	end

	local choicePayloads: { DialogueChoicePayload } = {}
	for _, choice in node.Choices do
		table.insert(choicePayloads, {
			text = choice.Text,
			playerResponse = choice.PlayerResponse,
		})
	end

	return {
		text = node.Text,
		speaker = node.Speaker,
		choices = choicePayloads,
	}
end

local function getOrCreateState(player: Player): PlayerDialogueState
	local state = playerStates[player]
	if not state then
		state = { active = false, currentNodeId = DialogueTree.START_NODE }
		playerStates[player] = state
	end
	return state
end

local function finishDialogue(player: Player, reason: string)
	local state = playerStates[player]
	if not state or not state.active then
		return
	end

	state.active = false
	state.currentNodeId = DialogueTree.START_NODE
	if endRemote then
		endRemote:FireClient(player, reason)
	end
	DebugLog.server("Dialogue", `{player.Name} dialogue ended ({reason})`)
end

local function sendNodeToPlayer(player: Player, nodeId: string): boolean
	local payload = buildPayloadFromNode(nodeId)
	if not payload or not startRemote then
		return false
	end

	startRemote:FireClient(player, payload)
	return true
end

function DialogueService.isPlayerInDialogue(player: Player): boolean
	local state = playerStates[player]
	return state ~= nil and state.active
end

function DialogueService.init(
	startDialogueRemote: RemoteEvent,
	submitChoiceRemote: RemoteEvent,
	endDialogueRemote: RemoteEvent
)
	startRemote = startDialogueRemote
	endRemote = endDialogueRemote

	submitChoiceRemote.OnServerEvent:Connect(function(player: Player, choiceIndex: any)
		if typeof(choiceIndex) ~= "number" then
			return
		end
		DialogueService.handleChoice(player, choiceIndex)
	end)

	endDialogueRemote.OnServerEvent:Connect(function(player: Player)
		DialogueService.handleEnd(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		playerStates[player] = nil
	end)

	DebugLog.server("Init", "DialogueService ready")
end

function DialogueService.tryStartDialogue(player: Player, source: string): boolean
	local state = getOrCreateState(player)

	if state.active then
		DebugLog.server("Dialogue", `{player.Name} start skipped ({source}): already active`)
		return false
	end

	if not startRemote then
		warn("[DialogueService] tryStartDialogue called before init")
		return false
	end

	local startNodeId = DialogueTree.START_NODE
	local payload = buildPayloadFromNode(startNodeId)
	if not payload then
		warn(`[DialogueService] Missing start node "{startNodeId}"`)
		return false
	end

	state.active = true
	state.currentNodeId = startNodeId
	startRemote:FireClient(player, payload)
	DebugLog.server("Dialogue", `{player.Name} dialogue started via {source}`)
	return true
end

function DialogueService.notifyArenaCleared()
	for _, player in Players:GetPlayers() do
		DialogueService.tryStartDialogue(player, "phase2")
	end
end

function DialogueService.handleChoice(player: Player, choiceIndex: number)
	local state = playerStates[player]
	if not state or not state.active then
		DebugLog.serverWarn("Dialogue", `{player.Name} choice rejected: not in dialogue`)
		return
	end

	local currentNode = getNode(state.currentNodeId)
	if not currentNode then
		DebugLog.serverWarn("Dialogue", `{player.Name} choice rejected: invalid node {state.currentNodeId}`)
		finishDialogue(player, "invalid_node")
		return
	end

	if choiceIndex < 1 or choiceIndex > #currentNode.Choices then
		DebugLog.serverWarn("Dialogue", `{player.Name} choice rejected: invalid index {choiceIndex}`)
		return
	end

	local nextId = currentNode.Choices[choiceIndex].NextNode
	DebugLog.server("Dialogue", `{player.Name} chose option {choiceIndex} -> {nextId}`)

	if nextId == DialogueTree.EXIT_NODE or not getNode(nextId) then
		finishDialogue(player, "exit")
		return
	end

	state.currentNodeId = nextId
	if not sendNodeToPlayer(player, nextId) then
		finishDialogue(player, "missing_node")
	end
end

function DialogueService.handleEnd(player: Player)
	local state = playerStates[player]
	if not state or not state.active then
		DebugLog.serverWarn("Dialogue", `{player.Name} end rejected: not in dialogue`)
		return
	end

	finishDialogue(player, "skip")
end

return DialogueService
