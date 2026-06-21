--!strict

local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local DebugLog = require(ReplicatedStorage.Shared.DebugLog)
local HollowPurpleConfig = require(script.Parent.HollowPurpleConfig)

export type CastContext = {
	damageMob: (mob: Model) -> (),
	getMobsInBox: (center: CFrame, halfSize: Vector3) -> { Model },
}

local HollowPurpleSkill = {}

local function getAssetsFolder(): Folder?
	local effects = ReplicatedStorage:FindFirstChild("Effects")
	if not effects then
		return nil
	end
	local folder = effects:FindFirstChild(HollowPurpleConfig.ASSETS_FOLDER)
	if folder and folder:IsA("Folder") then
		return folder
	end
	return nil
end

local function findAsset(name: string): Instance?
	local folder = getAssetsFolder()
	if not folder then
		return nil
	end
	return folder:FindFirstChild(name)
end

local function getHumanoid(character: Model): Humanoid?
	return character:FindFirstChildOfClass("Humanoid")
end

local function getRootPart(character: Model): BasePart?
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function getChestPart(character: Model): BasePart?
	local part = character:FindFirstChild("UpperTorso")
		or character:FindFirstChild("Torso")
		or character:FindFirstChild("HumanoidRootPart")
	if part and part:IsA("BasePart") then
		return part
	end
	return nil
end

local function getLeftArmPart(character: Model): BasePart?
	local part = character:FindFirstChild("LeftUpperArm")
		or character:FindFirstChild("Left Arm")
		or character:FindFirstChild("LeftHand")
	if part and part:IsA("BasePart") then
		return part
	end
	return nil
end

local function getHeadPart(character: Model): BasePart?
	return character:FindFirstChild("Head") :: BasePart?
end

local function playSoundId(parent: BasePart, soundId: string, volume: number?)
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.Volume = volume or 1
	sound.Parent = parent
	sound.PlayOnRemove = true
	sound:Destroy()
end

local function playAssetSound(parent: BasePart, assetName: string, fallbackId: string, volume: number?)
	local template = findAsset(assetName)
	if template and template:IsA("Sound") then
		local sound = template:Clone()
		sound.Parent = parent
		sound:Play()
		Debris:AddItem(sound, math.max(sound.TimeLength, 1) + 0.5)
		return
	end
	playSoundId(parent, fallbackId, volume)
end

local function enableParticleEmitters(root: Instance)
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = true
		end
	end
end

local function shakeCamera(origin: Vector3, size: number, duration: number, radius: number)
	local shakeTemplate = findAsset("ScreenShake")
	if not shakeTemplate or not shakeTemplate:IsA("LocalScript") then
		return
	end

	for _, child in Players:GetPlayers() do
		local character = child.Character
		local root = if character then getRootPart(character) else nil
		if not root or (root.Position - origin).Magnitude >= radius then
			continue
		end

		local shake = shakeTemplate:Clone()
		shake.Parent = child:FindFirstChildOfClass("PlayerGui") or child

		local durationValue = shake:FindFirstChild("Duration")
		if durationValue and durationValue:IsA("NumberValue") then
			durationValue.Value = duration
		end
		local sizeValue = shake:FindFirstChild("Size")
		if sizeValue and sizeValue:IsA("NumberValue") then
			sizeValue.Value = size
		end

		shake.Disabled = false
	end
end

local function spawnChargeOrb(
	character: Model,
	root: BasePart,
	color: BrickColor,
	particleName: string,
	offset: CFrame
): Part
	local orb = Instance.new("Part")
	orb.Name = "HollowPurpleCharge"
	orb.BrickColor = color
	orb.Material = Enum.Material.Neon
	orb.Size = HollowPurpleConfig.ORB_START_SIZE
	orb.Shape = Enum.PartType.Ball
	orb.Anchored = true
	orb.CanCollide = false
	orb.CastShadow = false
	orb.CFrame = root.CFrame * offset
	orb.Parent = Workspace

	local particles = findAsset(particleName)
	if particles then
		local clone = particles:Clone()
		clone.Parent = orb
		if clone:IsA("ParticleEmitter") then
			clone.Enabled = true
		else
			enableParticleEmitters(clone)
		end
	end

	TweenService:Create(orb, TweenInfo.new(1), { Transparency = 0 }):Play()
	return orb
end

local function spawnRockLines(character: Model, hitDebounce: { boolean })
	local root = getRootPart(character)
	if not root then
		return
	end

	task.spawn(function()
		local baseCFrame = root.CFrame
		for i = 1, HollowPurpleConfig.ROCK_LINE_COUNT do
			if hitDebounce[1] then
				break
			end

			for _, side in { HollowPurpleConfig.ROCK_LINE_SIDE_OFFSET, -HollowPurpleConfig.ROCK_LINE_SIDE_OFFSET } do
				local rock = Instance.new("Part")
				rock.Size = Vector3.new(2.5, 2.5, 2.5)
				rock.CFrame = baseCFrame * CFrame.new(side, 0, -7.5 + (i * -HollowPurpleConfig.ROCK_LINE_STEP))
				rock.CanCollide = false
				rock.Anchored = true
				rock.Name = "RockLine"

				local rayResult = Workspace:Raycast(rock.Position, Vector3.new(0, -4, 0))
				if rayResult then
					rock.Position = rayResult.Position
					rock.Material = rayResult.Material
					rock.Color = rayResult.Instance.Color
					rock.Rotation = Vector3.new(math.random(0, 180), math.random(0, 180), math.random(0, 180))
					rock.Parent = Workspace
					Debris:AddItem(rock, 4)
				end
			end

			task.wait()
		end
	end)
end

local function trackProjectileDamage(projectile: BasePart, character: Model, context: CastContext)
	local halfSize = HollowPurpleConfig.PROJECTILE_SIZE * 0.5
	local hitMobs: { [Model]: boolean } = {}
	local endTime = os.clock() + HollowPurpleConfig.PROJECTILE_LIFETIME
	local connection: RBXScriptConnection? = nil

	connection = RunService.Heartbeat:Connect(function()
		if not projectile.Parent then
			if connection then
				connection:Disconnect()
			end
			return
		end

		if os.clock() >= endTime then
			if connection then
				connection:Disconnect()
			end
			projectile:Destroy()
			return
		end

		local targets = context.getMobsInBox(projectile.CFrame, halfSize)
		for _, mob in targets do
			if mob ~= character and not hitMobs[mob] then
				hitMobs[mob] = true
				context.damageMob(mob)
			end
		end
	end)
end

function HollowPurpleSkill.cast(player: Player, context: CastContext): boolean
	local character = player.Character
	if not character then
		return false
	end

	local humanoid = getHumanoid(character)
	local root = getRootPart(character)
	local chest = getChestPart(character)
	local leftArm = getLeftArmPart(character)
	local head = getHeadPart(character)
	if not humanoid or not root or not chest or not leftArm or not head then
		DebugLog.serverWarn("HollowPurple", `{player.Name}: missing character parts`)
		return false
	end

	if not getAssetsFolder() then
		DebugLog.serverWarn(
			"HollowPurple",
			`Missing ReplicatedStorage.Effects.{HollowPurpleConfig.ASSETS_FOLDER} — copy assets from GojoSkills Script`
		)
		return false
	end

	task.spawn(function()
		if not character.Parent or humanoid.Health <= 0 then
			return
		end

		root.Anchored = true

		local bodyPosition = Instance.new("BodyPosition")
		bodyPosition.MaxForce = Vector3.new(900000, 900000, 900000)
		bodyPosition.P = 7000
		bodyPosition.D = 500
		bodyPosition.Position = root.Position
		bodyPosition.Parent = root

		playAssetSound(chest, "RedAndBlue", HollowPurpleConfig.SOUND_RED_BLUE, 1)

		local blueOrb = spawnChargeOrb(character, root, BrickColor.new("Cyan"), "Blue", HollowPurpleConfig.ORB_OFFSET_LEFT)
		local redOrb = spawnChargeOrb(character, root, BrickColor.new("Really red"), "Red", HollowPurpleConfig.ORB_OFFSET_RIGHT)

		local animTemplate = findAsset("HollowPurpleAnim")
		local animTrack: AnimationTrack? = nil
		if animTemplate and animTemplate:IsA("Animation") then
			local animator = humanoid:FindFirstChildOfClass("Animator")
			if animator then
				local track = animator:LoadAnimation(animTemplate)
				if track then
					animTrack = track
					track:Play(0.1, 1, 1.5)
				end
			end
		end

		task.wait(HollowPurpleConfig.CHARGE_ANCHOR_TIME)

		playAssetSound(chest, "Charge", HollowPurpleConfig.SOUND_CHARGE, 0.5)

		TweenService
			:Create(
				redOrb,
				TweenInfo.new(HollowPurpleConfig.MERGE_TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
				{ CFrame = redOrb.CFrame * CFrame.new(-5, 0, 0), Size = HollowPurpleConfig.ORB_MERGE_SIZE }
			)
			:Play()
		TweenService
			:Create(
				blueOrb,
				TweenInfo.new(HollowPurpleConfig.MERGE_TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.In),
				{ CFrame = blueOrb.CFrame * CFrame.new(5, 0, 0), Size = HollowPurpleConfig.ORB_MERGE_SIZE }
			)
			:Play()
		task.wait(HollowPurpleConfig.MERGE_TWEEN_TIME)

		TweenService
			:Create(
				redOrb,
				TweenInfo.new(HollowPurpleConfig.COMPRESS_TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
				{ Size = HollowPurpleConfig.ORB_COMPRESS_SIZE }
			)
			:Play()
		TweenService
			:Create(
				blueOrb,
				TweenInfo.new(HollowPurpleConfig.COMPRESS_TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
				{ Size = HollowPurpleConfig.ORB_COMPRESS_SIZE }
			)
			:Play()
		task.wait(HollowPurpleConfig.COMPRESS_TWEEN_TIME)

		local effectsFolder = findAsset("HollowPurpleEffects")
		local chargeEffects: Attachment? = nil
		if effectsFolder then
			local armAttachment = effectsFolder:FindFirstChild("RightArmAttachment")
			if armAttachment and armAttachment:IsA("Attachment") then
				local cloned = armAttachment:Clone()
				cloned.Parent = leftArm
				cloned.Position = Vector3.new(0, -1, 0)
				chargeEffects = cloned
				enableParticleEmitters(cloned)
			end
		end

		redOrb:Destroy()
		blueOrb:Destroy()
		root.Anchored = false

		playAssetSound(head, "Murasaki", HollowPurpleConfig.SOUND_LAUNCH, 1)

		task.wait(HollowPurpleConfig.CHARGE_HOLD_TIME)

		if chargeEffects then
			chargeEffects:Destroy()
		end

		local blackClone = findAsset("Black")
		if blackClone then
			local clone = blackClone:Clone()
			clone.Parent = Lighting
			Debris:AddItem(clone, 0.1)
		end

		local whiteClone = findAsset("White")
		if whiteClone then
			local clone = whiteClone:Clone()
			clone.Parent = character
			Debris:AddItem(clone, 0.1)
		end

		bodyPosition:Destroy()
		shakeCamera(
			root.Position,
			HollowPurpleConfig.SCREEN_SHAKE_SIZE,
			HollowPurpleConfig.SCREEN_SHAKE_DURATION,
			HollowPurpleConfig.SCREEN_SHAKE_RADIUS
		)

		if animTrack then
			animTrack:Stop()
		end

		playAssetSound(chest, "HollowPurpleSound", HollowPurpleConfig.SOUND_LAUNCH, 3)

		local purple = Instance.new("Part")
		purple.Name = "HollowPurple"
		purple.BrickColor = BrickColor.new("Royal purple")
		purple.Material = Enum.Material.Neon
		purple.Size = HollowPurpleConfig.PROJECTILE_SIZE
		purple.Transparency = 1
		purple.Shape = Enum.PartType.Ball
		purple.Anchored = false
		purple.CanCollide = false
		purple.CFrame = chest.CFrame * HollowPurpleConfig.PROJECTILE_SPAWN_OFFSET
		purple.Parent = Workspace
		Debris:AddItem(purple, HollowPurpleConfig.PROJECTILE_LIFETIME)

		local soundTemplate = findAsset("HollowPurpleSound")
		if soundTemplate and soundTemplate:IsA("Sound") then
			local launchSound = soundTemplate:Clone()
			launchSound.Parent = purple
			launchSound:Play()
		end

		local lightTemplate = findAsset("PurpleLight")
		if lightTemplate then
			local light = lightTemplate:Clone()
			light.Parent = purple
			if light:IsA("PointLight") then
				light.Enabled = true
			end
		end

		if effectsFolder then
			local hollowAttachment = effectsFolder:FindFirstChild("HollowAttachment")
			if hollowAttachment then
				local trailEffects = hollowAttachment:Clone()
				trailEffects.Parent = purple
				enableParticleEmitters(trailEffects)
			end
		end

		local bodyVelocity = Instance.new("BodyVelocity")
		bodyVelocity.Parent = purple
		bodyVelocity.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
		bodyVelocity.Velocity = root.CFrame.LookVector * HollowPurpleConfig.PROJECTILE_SPEED

		local hitDebounce = { false }
		spawnRockLines(character, hitDebounce)
		trackProjectileDamage(purple, character, context)

		DebugLog.server("HollowPurple", `{player.Name} cast complete`)
	end)

	return true
end

return HollowPurpleSkill
