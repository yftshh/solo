--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

local CombatVFX = {}

local PERSISTENT_FOLDER_NAME = "CombatVFX"

local HAND_LIMB_ALIASES = {
	Right = { "RightHand", "Right Arm" },
	Left = { "LeftHand", "Left Arm" },
}

local LIMB_WAIT_TIMEOUT = 12

local function logWarn(tag: string, message: string)
	if RunService:IsServer() then
		DebugLog.serverWarn(tag, message)
	else
		DebugLog.clientWarn(tag, message)
	end
end

local TEMPLATE_ALIASES: { [string]: { string } } = {
	VoidFists = { "VoidFists", "Void Fists" },
	HollowPurpleVFX = { "HollowPurpleVFX", "HollowPurple VFX" },
}

local function getEffectsFolder(): Folder?
	local effects = ReplicatedStorage:FindFirstChild("Effects")
	if effects and effects:IsA("Folder") then
		return effects
	end
	return nil
end

local function findTemplate(templateName: string): Instance?
	local effectsFolder = getEffectsFolder()
	if not effectsFolder then
		logWarn("VFX", "Missing ReplicatedStorage.Effects folder")
		return nil
	end

	local aliases = TEMPLATE_ALIASES[templateName]
	if aliases then
		for _, alias in aliases do
			local found = effectsFolder:FindFirstChild(alias)
			if found then
				return found
			end
		end
	end

	return effectsFolder:FindFirstChild(templateName)
end

local function findLimbPart(character: Model, aliases: { string }): BasePart?
	for _, alias in aliases do
		local part = character:FindFirstChild(alias)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return nil
end

local function waitForLimbPart(character: Model, aliases: { string }, timeout: number): BasePart?
	local deadline = os.clock() + timeout
	while character.Parent and os.clock() < deadline do
		local part = findLimbPart(character, aliases)
		if part then
			return part
		end
		task.wait(0.05)
	end
	return findLimbPart(character, aliases)
end

local function waitForHumanoid(character: Model, timeout: number): Humanoid?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		return humanoid
	end

	local found = character:WaitForChild("Humanoid", timeout)
	if found and found:IsA("Humanoid") then
		return found
	end

	return character:FindFirstChildOfClass("Humanoid")
end

local function getHandAliases(humanoid: Humanoid, side: "Right" | "Left"): { string }
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		if side == "Right" then
			return { "Right Arm" }
		end
		return { "Left Arm" }
	end

	if side == "Right" then
		return HAND_LIMB_ALIASES.Right
	end
	return HAND_LIMB_ALIASES.Left
end

local function enableEmitters(root: Instance)
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = true
			local emitCount = descendant:GetAttribute("EmitCount")
			if typeof(emitCount) == "number" and emitCount > 0 then
				descendant:Emit(emitCount)
			end
		elseif descendant:IsA("Beam") then
			descendant.Enabled = true
		elseif descendant:IsA("Trail") then
			descendant.Enabled = true
		end
	end
end

local function weldPartToAnchor(part: BasePart, anchor: BasePart)
	if part == anchor then
		return
	end

	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = anchor
	weld.Part1 = part
	weld.Parent = part
end

local function weldAllPartsToAnchor(root: Instance, anchor: BasePart)
	if root:IsA("BasePart") then
		weldPartToAnchor(root, anchor)
	end

	for _, descendant in root:GetDescendants() do
		if descendant:IsA("BasePart") then
			weldPartToAnchor(descendant, anchor)
		end
	end
end

local function alignToPart(instance: Instance, anchor: BasePart)
	if instance:IsA("Model") then
		local model = instance :: Model
		if not model.PrimaryPart then
			model.PrimaryPart = model:FindFirstChildWhichIsA("BasePart", true)
		end
		if model.PrimaryPart then
			model:PivotTo(anchor.CFrame)
		end
		return
	end

	if instance:IsA("BasePart") then
		(instance :: BasePart).CFrame = anchor.CFrame
		return
	end

	if instance:IsA("Attachment") then
		(instance :: Attachment).WorldCFrame = anchor.CFrame
	end
end

local function scaleNumberSequence(sequence: NumberSequence, scale: number): NumberSequence
	local keypoints = table.create(#sequence.Keypoints)
	for index, keypoint in sequence.Keypoints do
		keypoints[index] = NumberSequenceKeypoint.new(keypoint.Time, keypoint.Value * scale, keypoint.Envelope * scale)
	end
	return NumberSequence.new(keypoints)
end

local function scaleParticleEmitter(emitter: ParticleEmitter, scale: number)
	emitter.Size = scaleNumberSequence(emitter.Size, scale)
	emitter.Speed = NumberRange.new(emitter.Speed.Min * scale, emitter.Speed.Max * scale)
	emitter.Acceleration = emitter.Acceleration * scale
end

local function applyScale(instance: Instance, scale: number, anchor: BasePart)
	if scale >= 0.999 then
		return
	end

	if instance:IsA("Model") then
		local model = instance :: Model
		alignToPart(model, anchor)
		model:ScaleTo(scale)
		return
	end

	if instance:IsA("BasePart") then
		local part = instance :: BasePart
		part.Size = part.Size * scale
	end

	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Size = descendant.Size * scale
		elseif descendant:IsA("Attachment") then
			descendant.Position = descendant.Position * scale
		elseif descendant:IsA("ParticleEmitter") then
			scaleParticleEmitter(descendant, scale)
		elseif descendant:IsA("Beam") then
			descendant.Width0 = descendant.Width0 * scale
			descendant.Width1 = descendant.Width1 * scale
		elseif descendant:IsA("Trail") then
			descendant.WidthScale = scaleNumberSequence(descendant.WidthScale, scale)
		end
	end
end

function CombatVFX.attachWeldedToPart(templateName: string, anchor: BasePart, duration: number?, scale: number?): Instance?
	local template = findTemplate(templateName)
	if not template then
		logWarn("VFX", `Missing effect template: {templateName}`)
		return nil
	end

	local clone = template:Clone()
	clone.Name = templateName .. "_Active"
	clone.Parent = anchor
	alignToPart(clone, anchor)
	if scale then
		applyScale(clone, scale, anchor)
		alignToPart(clone, anchor)
	end
	weldAllPartsToAnchor(clone, anchor)
	enableEmitters(clone)

	if duration then
		task.delay(duration, function()
			if clone.Parent then
				clone:Destroy()
			end
		end)
	end

	return clone
end

function CombatVFX.attachToPart(templateName: string, parentPart: BasePart, scale: number?): Instance?
	return CombatVFX.attachWeldedToPart(templateName, parentPart, nil, scale)
end

function CombatVFX.clearPersistent(character: Model)
	local folder = character:FindFirstChild(PERSISTENT_FOLDER_NAME)
	if not folder then
		return
	end

	for _, child in folder:GetChildren() do
		if child:IsA("ObjectValue") and child.Value then
			(child.Value :: Instance):Destroy()
		end
	end
	folder:Destroy()
end

function CombatVFX.attachPersistentToLimbs(
	character: Model,
	templateName: string,
	limbAliasesList: { { id: string, aliases: { string } } },
	scale: number?
)
	CombatVFX.clearPersistent(character)

	if not character.Parent then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = PERSISTENT_FOLDER_NAME
	folder.Parent = character

	for _, limbConfig in limbAliasesList do
		local limb = waitForLimbPart(character, limbConfig.aliases, LIMB_WAIT_TIMEOUT)
		if not limb then
			logWarn("VFX", `Missing limb {limbConfig.id} on {character.Name} (tried: {table.concat(limbConfig.aliases, ", ")})`)
			continue
		end

		local active = CombatVFX.attachWeldedToPart(templateName, limb, nil, scale)
		if active then
			local marker = Instance.new("ObjectValue")
			marker.Name = limbConfig.id
			marker.Value = active
			marker.Parent = folder
		end
	end
end

function CombatVFX.equipVoidFists(character: Model)
	task.spawn(function()
		if not character:IsDescendantOf(game) then
			character.AncestryChanged:Wait()
		end
		if not character.Parent then
			return
		end

		local humanoid = waitForHumanoid(character, LIMB_WAIT_TIMEOUT)
		if not humanoid then
			logWarn("VFX", `No Humanoid on {character.Name}, skipping Void Fists`)
			return
		end

		CombatVFX.attachPersistentToLimbs(character, "VoidFists", {
			{ id = "RightHand", aliases = getHandAliases(humanoid, "Right") },
			{ id = "LeftHand", aliases = getHandAliases(humanoid, "Left") },
		}, CombatConfig.VOID_FISTS_SCALE)
	end)
end

return CombatVFX
