--!strict

--[[
	DialogueServerController — spawns the dialogue NPC (when available), places a custom ring
	trigger from ServerStorage (DialogueTriggerTemplate), wires remotes, delegates to DialogueService.
]]

local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local DialogueConfig = require(ReplicatedStorage.Shared.DialogueConfig)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)
local DialogueService = require(script.Parent.DialogueService)

local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local StartDialogue = RemoteEvents:WaitForChild("StartDialogue") :: RemoteEvent
local SubmitDialogueChoice = RemoteEvents:WaitForChild("SubmitDialogueChoice") :: RemoteEvent
local EndDialogue = RemoteEvents:WaitForChild("EndDialogue") :: RemoteEvent

local TRIGGER_NAME = "DialogueTriggerZone"
local NPC_TEMPLATE_NAME = "DialogueNPCTemplate"
local TRIGGER_TEMPLATE_NAME = DialogueConfig.TRIGGER_TEMPLATE_NAME

local npcLoadWarned = false
local triggerWarned = false
local triggerModel: Instance? = nil

-- Block re-trigger while the player remains inside the ring zone.
local consumedWhileInside: { [Player]: boolean } = {}

local function extractModelFromAsset(root: Instance, assetId: number): Model
	if root:IsA("Model") and root:FindFirstChildWhichIsA("BasePart", true) then
		return root
	end

	local nested = root:FindFirstChildWhichIsA("Model", true)
	if nested then
		return nested
	end

	error(`Asset {assetId} ({root.ClassName}) contains no usable Model`)
end

local function findStoredTriggerTemplate(): Model?
	for _, container in { ServerStorage, ReplicatedStorage } do
		local stored = container:FindFirstChild(TRIGGER_TEMPLATE_NAME)
		if stored and stored:IsA("Model") then
			return stored
		end
	end
	return nil
end

local function findExistingTrigger(npc: Model?): Instance?
	if npc then
		local onNpc = npc:FindFirstChild(TRIGGER_NAME, true)
		if onNpc and (onNpc:IsA("Model") or onNpc:IsA("BasePart")) then
			return onNpc
		end
	end

	local inWorkspace = Workspace:FindFirstChild(TRIGGER_NAME, true)
	if inWorkspace and (inWorkspace:IsA("Model") or inWorkspace:IsA("BasePart")) then
		return inWorkspace
	end

	return nil
end

local function resolveDialogueNpc(trigger: Instance?, spawnedNpc: Model?): Model?
	local byName = Workspace:FindFirstChild(DialogueConfig.NPC_NAME)
	if byName and byName:IsA("Model") then
		return byName
	end

	if trigger then
		local parent = trigger.Parent
		if parent and parent:IsA("Model") and parent:FindFirstChildOfClass("Humanoid") then
			return parent
		end
	end

	return spawnedNpc
end

local function warnTriggerUnavailable()
	if triggerWarned then
		return
	end
	triggerWarned = true
	warn(
		`[DialogueServerController] Dialogue trigger missing. `
			.. `Add your ring model to ServerStorage as "{TRIGGER_TEMPLATE_NAME}" `
			.. `or place it under "{DialogueConfig.NPC_NAME}" as "{TRIGGER_NAME}".`
	)
end

local function findStoredNpcTemplate(): Model?
	for _, container in { ServerStorage, ReplicatedStorage } do
		local stored = container:FindFirstChild(NPC_TEMPLATE_NAME)
		if stored and stored:IsA("Model") then
			return stored
		end
	end
	return nil
end

local function raycastGround(target: Vector3, yOffset: number, exclude: { Instance }?): Vector3
	local origin = target + Vector3.new(0, 50, 0)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude or {}

	local result = Workspace:Raycast(origin, Vector3.new(0, -200, 0), params)
	if result then
		return result.Position + Vector3.new(0, yOffset, 0)
	end
	return target + Vector3.new(0, yOffset, 0)
end

local function prepareNpcModel(npc: Model, position: Vector3)
	for _, descendant in npc:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = true
		end
	end

	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
	end

	if npc.PrimaryPart then
		npc:PivotTo(CFrame.new(position))
	else
		npc:MoveTo(position)
	end
end

local function warnNpcUnavailable()
	if npcLoadWarned then
		return
	end
	npcLoadWarned = true
	warn(
		`[DialogueServerController] NPC model unavailable. Add model to ServerStorage as "{NPC_TEMPLATE_NAME}" `
			.. `or place "{DialogueConfig.NPC_NAME}" in Workspace. `
			.. `Thumbnail UI will still use asset {DialogueConfig.NPC_MODEL_ASSET_ID}.`
	)
end

local function loadNpcTemplate(): Model?
	local stored = findStoredNpcTemplate()
	if stored then
		local template = stored:Clone()
		template.Name = NPC_TEMPLATE_NAME
		template.Parent = nil
		DebugLog.server("Dialogue", `Using {NPC_TEMPLATE_NAME} from storage`)
		return template
	end

	local assetId = DialogueConfig.NPC_MODEL_ASSET_ID
	local ok, result = pcall(function()
		local asset = InsertService:LoadAsset(assetId)
		local source = extractModelFromAsset(asset, assetId)
		local template = source:Clone()
		asset:Destroy()
		return template
	end)

	if not ok then
		warn(`[DialogueServerController] InsertService failed for {assetId}: {result}`)
		warnNpcUnavailable()
		return nil
	end

	local template = result :: Model
	template.Name = NPC_TEMPLATE_NAME
	template.Parent = nil
	DebugLog.server("Dialogue", `Loaded NPC template from asset {assetId}`)
	return template
end

local function ensureDialogueNpc(): Model?
	local existing = Workspace:FindFirstChild(DialogueConfig.NPC_NAME)
	if existing and existing:IsA("Model") then
		return existing
	end

	local template = loadNpcTemplate()
	if not template then
		return nil
	end

	local clone = template:Clone()
	clone.Name = DialogueConfig.NPC_NAME

	local spawnPosition = raycastGround(DialogueConfig.NPC_SPAWN_POSITION, 3)
	prepareNpcModel(clone, spawnPosition)
	clone.Parent = Workspace

	DebugLog.server("Dialogue", `Spawned {DialogueConfig.NPC_NAME} at {DialogueConfig.NPC_SPAWN_POSITION}`)
	return clone
end

local function getNpcRoot(npc: Model): BasePart?
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		return root
	end
	if npc.PrimaryPart then
		return npc.PrimaryPart
	end
	return npc:FindFirstChildWhichIsA("BasePart", true)
end

local function raycastFloorY(x: number, z: number, exclude: { Instance }): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude

	local origin = Vector3.new(x, 512, z)
	local result = Workspace:Raycast(origin, Vector3.new(0, -1024, 0), params)
	if result then
		return result.Position.Y
	end

	return nil
end

local function partHalfThickness(part: BasePart): number
	local size = part.Size
	return math.min(size.X, size.Y, size.Z) / 2
end

local function findLargestFlatPart(trigger: Model): BasePart?
	local best: BasePart? = nil
	local bestArea = -1
	for _, descendant in trigger:GetDescendants() do
		if descendant:IsA("BasePart") then
			local area = descendant.Size.X * descendant.Size.Z
			if area > bestArea then
				bestArea = area
				best = descendant
			end
		end
	end
	return best
end

local function ensureTriggerPrimaryPart(trigger: Model)
	if trigger.PrimaryPart then
		return
	end
	local best = findLargestFlatPart(trigger)
	if best then
		trigger.PrimaryPart = best
	end
end

local function getTriggerThickness(trigger: Instance): number
	if trigger:IsA("BasePart") then
		return partHalfThickness(trigger)
	end

	if trigger:IsA("Model") then
		local primary = trigger.PrimaryPart or findLargestFlatPart(trigger)
		if primary then
			return partHalfThickness(primary)
		end
	end

	return DialogueConfig.TRIGGER_HALF_THICKNESS
end

local function computeRingCFrame(trigger: Instance, npc: Model, exclude: { Instance }): (CFrame, number, number, number)
	local root = getNpcRoot(npc)
	if not root then
		return CFrame.new(), 0, 0, 0
	end

	local lookVector = root.CFrame.LookVector
	local flatLook = Vector3.new(lookVector.X, 0, lookVector.Z)
	if flatLook.Magnitude < 0.01 then
		flatLook = Vector3.new(0, 0, -1)
	else
		flatLook = flatLook.Unit
	end

	local targetX = root.Position.X + flatLook.X * DialogueConfig.TRIGGER_OFFSET
	local targetZ = root.Position.Z + flatLook.Z * DialogueConfig.TRIGGER_OFFSET
	local flatRotation = CFrame.Angles(
		DialogueConfig.TRIGGER_FLAT_PITCH,
		DialogueConfig.TRIGGER_YAW_OFFSET,
		0
	)

	local raycastSurfaceY = raycastFloorY(targetX, targetZ, exclude)
	local surfaceY: number
	if raycastSurfaceY then
		surfaceY = raycastSurfaceY
	else
		local humanoid = npc:FindFirstChildOfClass("Humanoid")
		local hipHeight = if humanoid then humanoid.HipHeight else 3
		surfaceY = root.Position.Y - hipHeight
	end

	local thickness = getTriggerThickness(trigger)
	local centerY = surfaceY + DialogueConfig.TRIGGER_HEIGHT + thickness

	return CFrame.new(targetX, centerY, targetZ) * flatRotation, surfaceY, thickness, centerY
end

local function getPlayerFromHit(hit: BasePart): Player?
	local character = hit:FindFirstAncestorOfClass("Model")
	if not character then
		return nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	return Players:GetPlayerFromCharacter(character)
end

local function getRingCenter(): Vector3?
	if triggerModel and triggerModel.Parent then
		if triggerModel:IsA("BasePart") then
			return triggerModel.Position
		end
		if triggerModel:IsA("Model") then
			return triggerModel:GetPivot().Position
		end
	end
	return nil
end

local function isPlayerInsideRingZone(player: Player): boolean
	local character = player.Character
	if not character then
		return false
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local center = getRingCenter()
	if not root or not center then
		return false
	end

	local delta = root.Position - center
	local flatDistance = Vector3.new(delta.X, 0, delta.Z).Magnitude
	return flatDistance <= DialogueConfig.TRIGGER_OUTER_RADIUS + 0.75
end

local function tryActivateTrigger(player: Player)
	if consumedWhileInside[player] then
		return
	end

	if DialogueService.isPlayerInDialogue(player) then
		return
	end

	if DialogueService.tryStartDialogue(player, "trigger") then
		consumedWhileInside[player] = true
	end
end

local function onTriggerTouched(hit: BasePart)
	local player = getPlayerFromHit(hit)
	if not player then
		return
	end

	tryActivateTrigger(player)
end

local function monitorPlayersInRing()
	for _, player in Players:GetPlayers() do
		local inside = isPlayerInsideRingZone(player)

		if DialogueService.isPlayerInDialogue(player) and not inside then
			DialogueService.handleEnd(player)
		end

		if consumedWhileInside[player] and not inside then
			consumedWhileInside[player] = nil
		end
	end
end

local function prepareTriggerModel(model: Instance)
	if model:IsA("BasePart") then
		model.Anchored = false
		model.CanCollide = false
		model.Massless = true
		return
	end

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.Massless = true
		end
	end
end

local function bindTriggerSignals(trigger: Instance)
	local parts: { BasePart } = {}
	if trigger:IsA("BasePart") then
		table.insert(parts, trigger)
	elseif trigger:IsA("Model") then
		for _, descendant in trigger:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(parts, descendant)
			end
		end
	end

	for _, part in parts do
		if part:GetAttribute("DialogueTriggerBound") ~= true then
			part:SetAttribute("DialogueTriggerBound", true)
			part.Touched:Connect(onTriggerTouched)
		end
	end
end

local function anchorTriggerAt(trigger: Instance, ringCFrame: CFrame)
	if trigger:IsA("BasePart") then
		trigger.Anchored = true
		trigger.CanCollide = false
		trigger.Massless = true
		trigger.CFrame = ringCFrame
		return
	end

	if trigger:IsA("Model") then
		trigger.Parent = Workspace
		trigger:PivotTo(ringCFrame)

		for _, descendant in trigger:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanCollide = false
				descendant.Massless = true
			end
		end

		local existingWeld = trigger:FindFirstChild("NpcAttach", true)
		if existingWeld and existingWeld:IsA("WeldConstraint") then
			existingWeld:Destroy()
		end
	end
end

local function placeRingOnGround(trigger: Instance, npc: Model?)
	local exclude: { Instance } = {}
	table.insert(exclude, trigger)
	if trigger:IsA("Model") then
		for _, descendant in trigger:GetDescendants() do
			table.insert(exclude, descendant)
		end
	elseif trigger:IsA("BasePart") then
		table.insert(exclude, trigger)
	end
	if npc then
		table.insert(exclude, npc)
		for _, descendant in npc:GetDescendants() do
			table.insert(exclude, descendant)
		end
	end

	if not npc then
		return
	end

	if trigger:IsA("Model") then
		ensureTriggerPrimaryPart(trigger)
	end

	local ringCFrame, surfaceY, thickness, centerY = computeRingCFrame(trigger, npc, exclude)
	anchorTriggerAt(trigger, ringCFrame)

	local root = getNpcRoot(npc)
	local rootPos = if root then root.Position else Vector3.zero
	DebugLog.server(
		"Dialogue",
		`Placed {TRIGGER_NAME}: surfaceY={surfaceY}, thickness={thickness}, centerY={centerY}, `
			.. `center={ringCFrame.Position}, npcRoot={rootPos}`
	)
end

local function createTriggerRing(npc: Model?)
	local existing = findExistingTrigger(npc)
	local resolvedNpc = resolveDialogueNpc(existing, npc)

	if existing then
		triggerModel = existing
		if existing:IsA("Model") then
			ensureTriggerPrimaryPart(existing)
		end
		prepareTriggerModel(existing)
		if resolvedNpc then
			placeRingOnGround(existing, resolvedNpc)
		end
		bindTriggerSignals(existing)
		DebugLog.server("Dialogue", `Using existing {TRIGGER_NAME}`)
		return
	end

	local template = findStoredTriggerTemplate()
	if not template then
		warnTriggerUnavailable()
		return
	end

	local clone = template:Clone()
	clone.Name = TRIGGER_NAME
	if clone:IsA("Model") then
		ensureTriggerPrimaryPart(clone)
	end
	prepareTriggerModel(clone)
	if resolvedNpc then
		placeRingOnGround(clone, resolvedNpc)
	end
	bindTriggerSignals(clone)
	triggerModel = clone
	DebugLog.server("Dialogue", `Spawned {TRIGGER_NAME} from {TRIGGER_TEMPLATE_NAME}`)
end

Players.PlayerRemoving:Connect(function(player: Player)
	consumedWhileInside[player] = nil
end)

RunService.Heartbeat:Connect(monitorPlayersInRing)

local function setupDialogueWorld()
	local npc = ensureDialogueNpc()
	createTriggerRing(npc)
end

DialogueService.init(StartDialogue, SubmitDialogueChoice, EndDialogue)
setupDialogueWorld()

DebugLog.server("Init", "DialogueServerController ready")
