local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

DebugLog.client("Init", "CharacterClientController loading...")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Constants = require(ReplicatedStorage.Shared.Constants)
DebugLog.client("Init", "Constants loaded")

local SkillInput = require(ReplicatedStorage.ClientModules.SkillInput)
DebugLog.client("Init", "SkillInput loaded")

local BlockInput = require(ReplicatedStorage.ClientModules.BlockInput)
DebugLog.client("Init", "BlockInput loaded")

local AnimationController = require(ReplicatedStorage.ClientModules.AnimationController)
local CombatVFX = require(ReplicatedStorage.Shared.CombatVFX)
DebugLog.client("Init", "AnimationController loaded")

local ClientModules = ReplicatedStorage:WaitForChild("ClientModules")
local dialogueStateModule = ClientModules:FindFirstChild("DialogueState")
local DialogueState = if dialogueStateModule then require(dialogueStateModule) else nil

local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
DebugLog.client("Init", `RemoteEvents found: {RemoteEvents:GetFullName()}`)

local AttackRequest = RemoteEvents:WaitForChild("AttackRequest")
local DodgeRequest = RemoteEvents:WaitForChild("DodgeRequest")
local PlayPlayerSound = RemoteEvents:WaitForChild("PlayPlayerSound")
local BlockState = RemoteEvents:WaitForChild("BlockState")
DebugLog.client("Init", "All remotes resolved")

local SoundsFolder = ReplicatedStorage:WaitForChild("Sounds")

local localPlayer = Players.LocalPlayer
local CAMERA_ZOOM = 12

local DODGE_KEYS = {
	[Enum.KeyCode.Q] = true,
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.RightShift] = true,
}

local function enforceThirdPersonCamera()
	localPlayer.CameraMinZoomDistance = CAMERA_ZOOM
	localPlayer.CameraMaxZoomDistance = CAMERA_ZOOM
end

local function removeLegacyHealthGui(gui: Instance)
	if gui:IsA("ScreenGui") and gui.Name == "Health" then
		DebugLog.client("HUD", "Removing legacy Health ScreenGui")
		gui:Destroy()
	end
end

local function disableLegacyHealthBar()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)

	local playerGui = localPlayer:WaitForChild("PlayerGui")
	for _, child in playerGui:GetChildren() do
		removeLegacyHealthGui(child)
	end
	for _, descendant in playerGui:GetDescendants() do
		if descendant.Name == "BarsContainer" then
			descendant:Destroy()
		end
	end
	playerGui.ChildAdded:Connect(removeLegacyHealthGui)
end

local function configureCharacter(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		local ok, child = pcall(function()
			return character:WaitForChild("Humanoid", 15)
		end)
		if ok and child and child:IsA("Humanoid") then
			humanoid = child
		end
	end

	if humanoid then
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end

	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
			DebugLog.client("Character", `Removed tool (fists only): {child.Name}`)
		end
	end

	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			child:Destroy()
			DebugLog.client("Character", `Removed tool (fists only): {child.Name}`)
		end
	end)
end

local function clearDashVelocity(rootPart: BasePart)
	local existingVelocity = rootPart:FindFirstChild("DashVelocity")
	if existingVelocity then
		existingVelocity:Destroy()
	end

	local existingAttachment = rootPart:FindFirstChild("DashAttachment")
	if existingAttachment then
		existingAttachment:Destroy()
	end
end

local function applyClientDash(direction: Vector3)
	local character = localPlayer.Character
	if not character then
		DebugLog.clientWarn("Dash", "applyClientDash: no character")
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		DebugLog.clientWarn("Dash", "applyClientDash: no HumanoidRootPart")
		return
	end

	local flatDirection = Vector3.new(direction.X, 0, direction.Z)
	if flatDirection.Magnitude < 0.1 then
		DebugLog.clientWarn("Dash", `applyClientDash: direction too small ({direction})`)
		return
	end
	flatDirection = flatDirection.Unit

	clearDashVelocity(rootPart)

	local attachment = Instance.new("Attachment")
	attachment.Name = "DashAttachment"
	attachment.Parent = rootPart

	local linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Name = "DashVelocity"
	linearVelocity.Attachment0 = attachment
	linearVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVelocity.MaxForce = math.huge
	linearVelocity.VectorVelocity = flatDirection * Constants.DASH_SPEED
	linearVelocity.Parent = rootPart

	DebugLog.client("Dash", `Applied dash velocity={flatDirection * Constants.DASH_SPEED}`)

	task.delay(Constants.DASH_DURATION, function()
		clearDashVelocity(rootPart)
	end)
end

local function getDashDirection(): Vector3
	local character = localPlayer.Character
	if not character then
		return Vector3.new(0, 0, -1)
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local camera = workspace.CurrentCamera

	if humanoid and humanoid.MoveDirection.Magnitude > 0.1 then
		return humanoid.MoveDirection
	end

	if camera then
		local look = camera.CFrame.LookVector
		return Vector3.new(look.X, 0, look.Z)
	end

	return Vector3.new(0, 0, -1)
end

local function bindCharacter(character: Model)
	if localPlayer.Character ~= character then
		return
	end

	DebugLog.client("Character", `Binding character {character.Name}`)
	configureCharacter(character)
	AnimationController.bind(character)
	CombatVFX.equipVoidFists(character)
end

enforceThirdPersonCamera()
disableLegacyHealthBar()

localPlayer.CharacterAdded:Connect(function(character)
	DebugLog.client("Character", "CharacterAdded")
	enforceThirdPersonCamera()
	bindCharacter(character)
end)

if localPlayer.Character then
	task.defer(function()
		local character = localPlayer.Character
		if character then
			bindCharacter(character)
		end
	end)
else
	DebugLog.client("Character", "No character on startup yet")
end

SkillInput.onSkillFired(function()
	DebugLog.client("Skill", "SkillInput fired -> Hollow Purple on server")
end)

BlockInput.onBlockFired(function()
	DebugLog.client("Block", "BlockInput callback -> playBlock animation")
	AnimationController.playBlock(true)
end)

local comboStep = 0
local lastAttackTime = 0
local lastDodgeTime = 0
local attackCooldownUntil = 0
local DODGE_CLIENT_COOLDOWN = 0.25

local function advanceCombo(): number
	local now = os.clock()
	if now - lastAttackTime > Constants.COMBO_RESET_TIME then
		comboStep = 1
	else
		comboStep = (comboStep % Constants.COMBO_MAX) + 1
	end
	lastAttackTime = now
	return comboStep
end

local function tryDodge()
	local now = os.clock()
	if now - lastDodgeTime < DODGE_CLIENT_COOLDOWN then
		DebugLog.client("Dash", "Dodge ignored: client cooldown")
		return
	end

	lastDodgeTime = now
	local direction = getDashDirection()
	DebugLog.client("Dash", `FireServer direction={direction}`)
	DodgeRequest:FireServer(direction)
end

local function isDialogueActive(): boolean
	return DialogueState ~= nil and DialogueState.isActive()
end

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if isDialogueActive() then
		return
	end

	if DODGE_KEYS[input.KeyCode] then
		DebugLog.client("Input", `Dodge key {input.KeyCode.Name} gameProcessed={gameProcessed}`)
		tryDodge()
		return
	end

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		local now = os.clock()
		if now < attackCooldownUntil then
			DebugLog.client("Input", "Attack ignored: cooldown")
			return
		end
		attackCooldownUntil = now + CombatConfig.MELEE_ATTACK_COOLDOWN

		local step = advanceCombo()
		DebugLog.client("Input", `Attack LMB combo={step} gameProcessed={gameProcessed}`)
		AnimationController.playAttack(step)
		AttackRequest:FireServer()
		return
	end

	if input.KeyCode == Enum.KeyCode.F then
		DebugLog.client("Input", `Block tap gameProcessed={gameProcessed}`)
		BlockInput.fireBlock()
		return
	end

	if input.KeyCode == Enum.KeyCode.Z then
		DebugLog.client("Input", `Skill Z gameProcessed={gameProcessed}`)
		SkillInput.fireSkill1()
		return
	end

	if gameProcessed then
		return
	end
end)

BlockState.OnClientEvent:Connect(function(payload: any)
	if typeof(payload) ~= "table" then
		return
	end

	local active = payload.active
	local reason = payload.reason

	if active == true then
		AnimationController.playBlock(true)
		return
	end

	AnimationController.playBlock(false)
	DebugLog.client("Block", `Block ended reason={reason}`)
end)

DodgeRequest.OnClientEvent:Connect(function(direction: Vector3)
	if typeof(direction) ~= "Vector3" then
		DebugLog.clientWarn("Dash", `OnClientEvent bad direction type={typeof(direction)}`)
		return
	end

	DebugLog.client("Dash", `Server confirmed direction={direction}`)
	applyClientDash(direction)
	AnimationController.playDodge(direction)
end)

local function playLocalSound(soundKey: string)
	local template = SoundsFolder:FindFirstChild(soundKey)
	if not template or not template:IsA("Sound") then
		DebugLog.clientWarn("Sound", `Missing Sound: {soundKey}`)
		return
	end

	local character = localPlayer.Character
	local parent = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not parent then
		parent = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer
	end

	local sound = template:Clone()
	sound.Parent = parent
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(3, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

PlayPlayerSound.OnClientEvent:Connect(function(soundKey: any)
	if typeof(soundKey) ~= "string" then
		return
	end
	playLocalSound(soundKey)
end)

DebugLog.client("Init", "CharacterClientController ready")
