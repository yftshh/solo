--!strict

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

local AnimationController = {}

type TrackSet = {
	attack1: AnimationTrack?,
	attack2: AnimationTrack?,
	attack3: AnimationTrack?,
	block: AnimationTrack?,
	walk: AnimationTrack?,
	run: AnimationTrack?,
	jump: AnimationTrack?,
	dodge: AnimationTrack?,
	skill1: AnimationTrack?,
}

local currentCharacter: Model? = nil
local tracks: TrackSet = {}
local stateConnection: RBXScriptConnection? = nil
local runningConnection: RBXScriptConnection? = nil
local activeLocomotion: AnimationTrack? = nil
local bindGeneration = 0

local function getAnimator(humanoid: Humanoid): Animator
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	return animator
end

local function getAnimationsRoot(): Instance?
	return ReplicatedStorage:FindFirstChild("Animations")
end

local function buildAnimationCatalog(root: Instance): { [string]: Instance }
	local catalog: { [string]: Instance } = {}
	for _, desc in root:GetDescendants() do
		if desc:IsA("KeyframeSequence") or desc:IsA("Animation") then
			catalog[desc.Name] = desc
		end
	end
	return catalog
end

local function findAnimationSource(name: string): Instance?
	local animationsRoot = getAnimationsRoot()
	if not animationsRoot then
		return nil
	end

	local catalog = buildAnimationCatalog(animationsRoot)
	return catalog[name]
end

local function findBlockAnimationSource(): Instance?
	local animationsRoot = getAnimationsRoot()
	if not animationsRoot then
		return nil
	end

	local blockContainer = animationsRoot:FindFirstChild("Block")
	if blockContainer then
		local keyframe = blockContainer:FindFirstChildWhichIsA("KeyframeSequence", true)
		if keyframe then
			return keyframe
		end

		local animation = blockContainer:FindFirstChildWhichIsA("Animation", true)
		if animation then
			return animation
		end
	end

	return findAnimationSource(Constants.ANIM_BLOCK) or findAnimationSource("BLOCK")
end

local function loadTrackFromAssetId(animator: Animator, animationId: string, priority: Enum.AnimationPriority): AnimationTrack?
	local ok, track = pcall(function()
		local animation = Instance.new("Animation")
		animation.AnimationId = animationId
		local loadedTrack = animator:LoadAnimation(animation)
		loadedTrack.Priority = priority
		return loadedTrack
	end)

	if not ok then
		DebugLog.clientWarn("Anim", `Failed to load {animationId}: {track}`)
		return nil
	end

	return track
end

local function loadTrackFromKeyframeSequence(
	animator: Animator,
	keyframeSequence: KeyframeSequence,
	priority: Enum.AnimationPriority
): AnimationTrack?
	local ok, track = pcall(function()
		local assetId = KeyframeSequenceProvider:RegisterKeyframeSequence(keyframeSequence)
		if not assetId or assetId == "" then
			assetId = KeyframeSequenceProvider:RegisterActiveKeyframeSequence(keyframeSequence)
		end
		local animation = Instance.new("Animation")
		animation.AnimationId = assetId
		local loadedTrack = animator:LoadAnimation(animation)
		loadedTrack.Priority = priority
		return loadedTrack
	end)

	if not ok then
		DebugLog.clientWarn("Anim", `Failed to register {keyframeSequence.Name}: {track}`)
		return nil
	end

	return track
end

local function loadTrackFromInstance(animator: Animator, source: Instance, priority: Enum.AnimationPriority): AnimationTrack?
	if source:IsA("Animation") and source.AnimationId ~= "" then
		return loadTrackFromAssetId(animator, source.AnimationId, priority)
	end

	if source:IsA("KeyframeSequence") then
		return loadTrackFromKeyframeSequence(animator, source, priority)
	end

	if source:IsA("Animation") then
		local animationsRoot = getAnimationsRoot()
		if animationsRoot then
			for _, desc in animationsRoot:GetDescendants() do
				if desc:IsA("KeyframeSequence") and desc.Name == source.Name then
					return loadTrackFromKeyframeSequence(animator, desc, priority)
				end
			end
		end
	end

	return nil
end

local function loadTrackByName(
	animator: Animator,
	name: string,
	fallbackAssetId: string?,
	priority: Enum.AnimationPriority
): AnimationTrack?
	local source = findAnimationSource(name)
	if source then
		local track = loadTrackFromInstance(animator, source, priority)
		if track then
			return track
		end
	end

	if fallbackAssetId then
		return loadTrackFromAssetId(animator, fallbackAssetId, priority)
	end

	DebugLog.clientWarn("Anim", `Missing animation "{name}"`)
	return nil
end

local function stopLocomotion()
	if activeLocomotion and activeLocomotion.IsPlaying then
		activeLocomotion:Stop(0.15)
	end
	activeLocomotion = nil
end

local function resetTracks()
	tracks = {
		attack1 = nil,
		attack2 = nil,
		attack3 = nil,
		block = nil,
		walk = nil,
		run = nil,
		jump = nil,
		dodge = nil,
		skill1 = nil,
	}
	activeLocomotion = nil
end

local function disableDefaultAnimate(character: Model)
	local animate = character:FindFirstChild("Animate")
	if animate and animate:IsA("LocalScript") then
		animate.Disabled = true
		DebugLog.client("Anim", "Disabled default Animate script")
	end
end

local function updateLocomotion(humanoid: Humanoid, speed: number)
	if humanoid:GetState() == Enum.HumanoidStateType.Jumping or humanoid:GetState() == Enum.HumanoidStateType.Freefall then
		stopLocomotion()
		return
	end

	local blockTrack = tracks.block
	if blockTrack and blockTrack.IsPlaying then
		stopLocomotion()
		return
	end

	for _, attackTrack in { tracks.attack1, tracks.attack2, tracks.attack3 } do
		if attackTrack and attackTrack.IsPlaying then
			stopLocomotion()
			return
		end
	end

	local targetTrack: AnimationTrack?
	if speed < 0.25 then
		stopLocomotion()
		return
	elseif speed >= Constants.RUN_SPEED_THRESHOLD then
		targetTrack = tracks.run or tracks.walk
	else
		targetTrack = tracks.walk
	end

	if not targetTrack then
		stopLocomotion()
		return
	end

	if activeLocomotion == targetTrack and targetTrack.IsPlaying then
		return
	end

	stopLocomotion()
	activeLocomotion = targetTrack
	targetTrack:Play(0.2, 1, 1)
end

local function waitForHumanoid(character: Model): Humanoid?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		return humanoid
	end

	local ok, child = pcall(function()
		return character:WaitForChild("Humanoid", 15)
	end)

	if ok and child and child:IsA("Humanoid") then
		return child
	end

	return nil
end

local function setupTracks(character: Model, humanoid: Humanoid)
	currentCharacter = character
	resetTracks()
	disableDefaultAnimate(character)

	local animationsRoot = getAnimationsRoot()
	if animationsRoot then
		local names: { string } = {}
		for name, _ in buildAnimationCatalog(animationsRoot) do
			table.insert(names, name)
		end
		table.sort(names)
		DebugLog.client("Anim", `catalog: {table.concat(names, ", ")}`)
	end

	DebugLog.client("Anim", `bind: loading tracks for {character.Name}`)
	local animator = getAnimator(humanoid)
	local actionPriority = Enum.AnimationPriority.Action
	local movePriority = Enum.AnimationPriority.Movement

	tracks.attack1 = loadTrackByName(animator, Constants.ANIM_ATTACK_1, nil, actionPriority)
	tracks.attack2 = loadTrackByName(animator, Constants.ANIM_ATTACK_2, nil, actionPriority)
	tracks.attack3 = loadTrackByName(animator, Constants.ANIM_ATTACK_3, nil, actionPriority)
	tracks.block = (function()
		local source = findBlockAnimationSource()
		if source then
			local track = loadTrackFromInstance(animator, source, actionPriority)
			if track then
				return track
			end
		end
		return loadTrackByName(animator, Constants.ANIM_BLOCK, nil, actionPriority)
	end)()
	tracks.walk = loadTrackByName(animator, Constants.ANIM_WALK, nil, movePriority)
	tracks.run = loadTrackByName(animator, Constants.ANIM_RUN, nil, movePriority)
	tracks.dodge = loadTrackByName(animator, "Backwards dodge", nil, actionPriority)
	tracks.jump = loadTrackByName(animator, "Jump", nil, actionPriority)
	tracks.skill1 = loadTrackByName(animator, "Skill1", nil, actionPriority)

	if tracks.walk then
		tracks.walk.Looped = true
	end
	if tracks.run then
		tracks.run.Looped = true
	end

	local loadedCount = 0
	for _, track in tracks do
		if track then
			loadedCount += 1
		end
	end
	DebugLog.client("Anim", `bind: {loadedCount}/9 tracks loaded`)

	stateConnection = humanoid.StateChanged:Connect(function(_oldState, newState)
		if newState == Enum.HumanoidStateType.Jumping and tracks.jump then
			stopLocomotion()
			if tracks.jump.IsPlaying then
				tracks.jump:Stop(0.05)
			end
			tracks.jump:Play(0.1, 1, 1)
		end
	end)

	runningConnection = humanoid.Running:Connect(function(speed)
		updateLocomotion(humanoid, speed)
	end)
end

function AnimationController.bind(character: Model)
	bindGeneration += 1
	local generation = bindGeneration

	if stateConnection then
		stateConnection:Disconnect()
		stateConnection = nil
	end
	if runningConnection then
		runningConnection:Disconnect()
		runningConnection = nil
	end

	task.spawn(function()
		if generation ~= bindGeneration then
			return
		end

		if not character:IsDescendantOf(game) then
			DebugLog.clientWarn("Anim", `bind: character {character.Name} not in game`)
			return
		end

		local humanoid = waitForHumanoid(character)
		if generation ~= bindGeneration then
			return
		end

		if not humanoid then
			DebugLog.clientWarn("Anim", `bind: no Humanoid on {character.Name}, retrying...`)
			task.wait(0.5)
			if generation ~= bindGeneration or not character:IsDescendantOf(game) then
				return
			end
			humanoid = waitForHumanoid(character)
		end

		if generation ~= bindGeneration then
			return
		end

		if not humanoid then
			DebugLog.clientWarn("Anim", `bind: gave up waiting for Humanoid on {character.Name}`)
			return
		end

		setupTracks(character, humanoid)
	end)
end

local function playTrack(track: AnimationTrack?, speed: number?)
	if not track then
		return
	end
	stopLocomotion()
	if track.IsPlaying then
		track:Stop(0.05)
	end
	track:Play(0.08, 1, speed or 1.1)
end

function AnimationController.playAttack(comboIndex: number)
	DebugLog.client("Anim", `playAttack combo={comboIndex}`)
	if comboIndex == 1 then
		playTrack(tracks.attack1)
	elseif comboIndex == 2 then
		playTrack(tracks.attack2)
	else
		playTrack(tracks.attack3)
	end
end

function AnimationController.playBlock(isBlocking: boolean)
	local blockTrack = tracks.block
	if not blockTrack then
		return
	end

	if isBlocking then
		stopLocomotion()
		blockTrack.Looped = true
		if blockTrack.IsPlaying then
			blockTrack:Stop(0.05)
		end
		blockTrack:Play(0.1, 1, 1)
	else
		blockTrack:Stop(0.12)
	end
end

function AnimationController.playDodge(direction: Vector3)
	local character = currentCharacter
	if not character then
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if rootPart then
		local flatDirection = Vector3.new(direction.X, 0, direction.Z)
		if flatDirection.Magnitude > 0.1 then
			rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + flatDirection.Unit)
		end
	end

	playTrack(tracks.dodge)
end

function AnimationController.playSkill1()
	playTrack(tracks.skill1)
end

function AnimationController.unbind()
	bindGeneration += 1

	if stateConnection then
		stateConnection:Disconnect()
		stateConnection = nil
	end
	if runningConnection then
		runningConnection:Disconnect()
		runningConnection = nil
	end
	currentCharacter = nil
	resetTracks()
end

return AnimationController
