--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatVFX = require(ReplicatedStorage.Shared.CombatVFX)
local Constants = require(ReplicatedStorage.Shared.Constants)
local HollowPurpleSkill = require(script.Parent.HollowPurpleSkill)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)
local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local WeaponsFolder = ReplicatedStorage:WaitForChild("Weapons")

local UseSkill1 = RemoteEvents:WaitForChild("UseSkill1")
local UpdateHUD = RemoteEvents:WaitForChild("UpdateHUD")
local CombatFeedback = RemoteEvents:WaitForChild("CombatFeedback")
local PlayPlayerSound = RemoteEvents:WaitForChild("PlayPlayerSound")

type MobKilledCallback = (mob: Model) -> ()
type PlayerBlockHitCallback = (player: Player) -> ()

local skill1Cooldowns: { [Player]: number } = {}
local mobKilledCallback: MobKilledCallback? = nil
local playerBlockHitCallback: PlayerBlockHitCallback? = nil
local initialized = false

local CombatManager = {}

function CombatManager.setMobKilledCallback(callback: MobKilledCallback)
	mobKilledCallback = callback
end

function CombatManager.setPlayerBlockHitCallback(callback: PlayerBlockHitCallback)
	playerBlockHitCallback = callback
end

local function getHumanoidRoot(character: Model): BasePart?
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function getHumanoid(character: Model): Humanoid?
	return character:FindFirstChildOfClass("Humanoid")
end

local function setMana(player: Player, value: number)
	local maxMana = player:GetAttribute("MaxMana") or Constants.MAX_MANA
	value = math.clamp(value, 0, maxMana)
	player:SetAttribute("Mana", value)
	UpdateHUD:FireClient(player, "Mana", value, maxMana)
end

local function getFeedbackPosition(mob: Model): Vector3
	local root = getHumanoidRoot(mob)
	if root then
		return root.Position + Vector3.new(0, 2, 0)
	end
	return mob:GetPivot().Position
end

local function fireCombatFeedback(kind: string, mob: Model, amount: number)
	CombatFeedback:FireAllClients({
		kind = kind,
		mob = mob,
		amount = amount,
		position = getFeedbackPosition(mob),
	})
end

local function playPlayerSound(player: Player, soundKey: string)
	PlayPlayerSound:FireClient(player, soundKey)
end

local function getMeleeDamage(comboIndex: number): number
	if comboIndex == 1 then
		return CombatConfig.MELEE_HIT_1_DAMAGE
	elseif comboIndex == 2 then
		return CombatConfig.MELEE_HIT_2_DAMAGE
	end
	return CombatConfig.MELEE_HIT_3_DAMAGE
end

local function getMobFolder(): Folder?
	return Workspace:FindFirstChild(CombatConfig.MOB_TARGET_FOLDER) :: Folder?
end

local function getTargetsInArc(
	origin: Vector3,
	lookVector: Vector3,
	range: number,
	halfAngleDegrees: number
): { Model }
	local targets: { Model } = {}
	local mobFolder = getMobFolder()
	if not mobFolder then
		return targets
	end

	local flatLook = Vector3.new(lookVector.X, 0, lookVector.Z)
	if flatLook.Magnitude < 0.1 then
		return targets
	end
	flatLook = flatLook.Unit

	local cosThreshold = math.cos(math.rad(halfAngleDegrees))

	for _, child in mobFolder:GetChildren() do
		if not child:IsA("Model") then
			continue
		end

		local humanoid = getHumanoid(child)
		local root = getHumanoidRoot(child)
		if not humanoid or not root or humanoid.Health <= 0 then
			continue
		end

		local health = child:GetAttribute("Health")
		if typeof(health) == "number" and health <= 0 then
			continue
		end

		local offset = root.Position - origin
		local flatOffset = Vector3.new(offset.X, 0, offset.Z)
		local distance = flatOffset.Magnitude
		if distance > range + CombatConfig.MELEE_HIT_TOLERANCE then
			continue
		end

		if distance > 0.1 then
			local dot = flatLook:Dot(flatOffset.Unit)
			if dot < cosThreshold then
				continue
			end
		end

		table.insert(targets, child)
	end

	return targets
end

local function staggerShieldbearer(mob: Model)
	local humanoid = getHumanoid(mob)
	if not humanoid then
		return
	end

	local previousSpeed = humanoid.WalkSpeed
	humanoid.WalkSpeed = 0
	task.delay(CombatConfig.SHIELDBEARER_STAGGER_TIME, function()
		local health = mob:GetAttribute("Health")
		if humanoid.Parent and typeof(health) == "number" and health > 0 then
			humanoid.WalkSpeed = previousSpeed > 0 and previousSpeed or CombatConfig.SHIELDBEARER_WALKSPEED
		end
	end)
end

local function breakShield(mob: Model)
	if mob:GetAttribute("HasShield") ~= true then
		return
	end

	mob:SetAttribute("HasShield", false)

	local shield = mob:FindFirstChild("Shield")
	if shield then
		shield:Destroy()
	end

	staggerShieldbearer(mob)
	fireCombatFeedback("shieldBreak", mob, 0)
	print(`[CombatManager] Shield broken on {mob.Name}`)
end

local function killMob(mob: Model)
	local humanoid = getHumanoid(mob)
	if humanoid then
		humanoid.Health = 0
	end

	mob:SetAttribute("Health", 0)

	if mobKilledCallback then
		mobKilledCallback(mob)
	end

	mob:Destroy()
end

local function applyDamageToMob(mob: Model, damage: number, comboIndex: number, isSkill: boolean)
	if damage <= 0 then
		return
	end

	local currentHealth = mob:GetAttribute("Health")
	if typeof(currentHealth) ~= "number" or currentHealth <= 0 then
		return
	end

	local hasShield = mob:GetAttribute("HasShield") == true
	local comboLock = mob:GetAttribute("ComboLock") == true

	if hasShield and not isSkill then
		fireCombatFeedback("deflect", mob, 0)
		return
	end

	if comboLock and not isSkill and comboIndex ~= Constants.COMBO_MAX then
		DebugLog.server("Combat", `{mob.Name} combo-locked hit blocked (need combo 3, got {comboIndex})`)
		fireCombatFeedback("zero", mob, 0)
		return
	end

	if isSkill and hasShield then
		breakShield(mob)
	end

	local newHealth = math.max(0, currentHealth - damage)
	mob:SetAttribute("Health", newHealth)

	local humanoid = getHumanoid(mob)
	if humanoid then
		humanoid.Health = newHealth
	end

	print(`[CombatManager] {mob.Name} took {damage} damage ({newHealth}/{mob:GetAttribute("MaxHealth")})`)
	DebugLog.server("Combat", `{mob.Name} took {damage} ({newHealth} HP) combo={comboIndex} skill={isSkill}`)

	local feedbackKind = "damage"
	if not isSkill and comboIndex == Constants.COMBO_MAX then
		feedbackKind = "crit"
	end
	fireCombatFeedback(feedbackKind, mob, damage)

	if newHealth <= 0 then
		killMob(mob)
	end
end

function CombatManager.applyPlayerDamage(player: Player, amount: number)
	if amount <= 0 then
		return
	end

	if player:GetAttribute("IsInvincible") == true then
		return
	end

	if player:GetAttribute("IsBlocking") == true then
		playPlayerSound(player, Constants.SOUND_DEFLECT)
		DebugLog.server("Combat", `{player.Name} deflected attack`)
		if playerBlockHitCallback then
			playerBlockHitCallback(player)
		end
		return
	end

	local currentHealth = player:GetAttribute("Health") or Constants.MAX_HEALTH
	local newHealth = math.max(0, currentHealth - amount)
	player:SetAttribute("Health", newHealth)
	UpdateHUD:FireClient(player, "Health", newHealth, player:GetAttribute("MaxHealth") or Constants.MAX_HEALTH)

	local character = player.Character
	if character then
		local humanoid = getHumanoid(character)
		if humanoid then
			humanoid.Health = newHealth
		end
	end
end

local function getMobsInBox(center: CFrame, halfSize: Vector3): { Model }
	local targets: { Model } = {}
	local mobFolder = getMobFolder()
	if not mobFolder then
		return targets
	end

	for _, child in mobFolder:GetChildren() do
		if not child:IsA("Model") then
			continue
		end

		local humanoid = getHumanoid(child)
		local root = getHumanoidRoot(child)
		if not humanoid or not root or humanoid.Health <= 0 then
			continue
		end

		local health = child:GetAttribute("Health")
		if typeof(health) == "number" and health <= 0 then
			continue
		end

		local localPoint = center:PointToObjectSpace(root.Position)
		if math.abs(localPoint.X) <= halfSize.X
			and math.abs(localPoint.Y) <= halfSize.Y
			and math.abs(localPoint.Z) <= halfSize.Z
		then
			table.insert(targets, child)
		end
	end

	return targets
end

local function launchSkill1Projectile(origin: Vector3, lookVector: Vector3)
	local flatLook = Vector3.new(lookVector.X, 0, lookVector.Z)
	if flatLook.Magnitude < 0.1 then
		return
	end
	flatLook = flatLook.Unit

	local projectileSize = CombatConfig.SKILL1_PROJECTILE_SIZE
	local halfSize = projectileSize * 0.5
	local speed = CombatConfig.SKILL1_PROJECTILE_SPEED
	local duration = CombatConfig.SKILL1_PROJECTILE_DURATION
	local spawnOffset = CombatConfig.SKILL1_SPAWN_OFFSET

	local projectileGroup = Instance.new("Model")
	projectileGroup.Name = "Skill1Projectile"

	local projectile = Instance.new("Part")
	projectile.Name = "Core"
	projectile.Shape = Enum.PartType.Ball
	projectile.Size = projectileSize
	projectile.Anchored = true
	projectile.CanCollide = false
	projectile.CanQuery = false
	projectile.CanTouch = false
	projectile.Material = Enum.Material.Neon
	projectile.Color = Color3.fromRGB(120, 80, 220)
	projectile.Transparency = 0.85
	projectile.Parent = projectileGroup
	projectileGroup.PrimaryPart = projectile

	local startCFrame = CFrame.lookAt(origin + flatLook * spawnOffset, origin + flatLook * (spawnOffset + 1))
	projectile.CFrame = startCFrame
	projectileGroup.Parent = Workspace

	CombatVFX.attachWeldedToPart("HollowPurpleVFX", projectile, duration)

	local hitMobs: { [Model]: boolean } = {}
	local position = origin + flatLook * spawnOffset
	local endTime = os.clock() + duration
	local connection: RBXScriptConnection? = nil

	connection = RunService.Heartbeat:Connect(function(dt: number)
		if not projectileGroup.Parent then
			if connection then
				connection:Disconnect()
			end
			return
		end

		if os.clock() >= endTime then
			if connection then
				connection:Disconnect()
			end
			projectileGroup:Destroy()
			return
		end

		position += flatLook * speed * dt
		projectileGroup:PivotTo(CFrame.lookAt(position, position + flatLook))

		local targets = getMobsInBox(projectile.CFrame, halfSize)
		for _, mob in targets do
			if not hitMobs[mob] then
				hitMobs[mob] = true
				applyDamageToMob(mob, CombatConfig.SKILL1_DAMAGE, Constants.COMBO_MAX, true)
			end
		end
	end)
end

function CombatManager.processMeleeAttack(player: Player, comboIndex: number)
	local character = player.Character
	if not character then
		DebugLog.serverWarn("Combat", `{player.Name} melee: no character`)
		return
	end

	local root = getHumanoidRoot(character)
	if not root then
		DebugLog.serverWarn("Combat", `{player.Name} melee: no HumanoidRootPart`)
		return
	end

	local damage = getMeleeDamage(comboIndex)
	local targets = getTargetsInArc(
		root.Position,
		root.CFrame.LookVector,
		CombatConfig.MELEE_RANGE,
		CombatConfig.MELEE_ARC_HALF_ANGLE
	)

	DebugLog.server("Combat", `{player.Name} melee combo={comboIndex} damage={damage} targets={#targets} pos={root.Position}`)

	if #targets == 0 then
		local mobFolder = getMobFolder()
		local mobCount = if mobFolder then #mobFolder:GetChildren() else 0
		DebugLog.server("Combat", `{player.Name} melee: no targets in arc (mobs in folder={mobCount})`)
	end

	for _, mob in targets do
		local mobRoot = getHumanoidRoot(mob)
		if mobRoot then
			local distance = (mobRoot.Position - root.Position).Magnitude
			if distance <= CombatConfig.MELEE_RANGE + CombatConfig.MELEE_HIT_TOLERANCE then
				applyDamageToMob(mob, damage, comboIndex, false)
			end
		end
	end
end

local function processSkill1(player: Player)
	local now = os.clock()
	local lastUse = skill1Cooldowns[player] or 0
	if now - lastUse < CombatConfig.SKILL1_COOLDOWN then
		DebugLog.server("Skill", `{player.Name} rejected: cooldown`)
		return
	end

	local mana = player:GetAttribute("Mana") or 0
	if mana < CombatConfig.SKILL1_MANA_COST then
		DebugLog.server("Skill", `{player.Name} rejected: mana={mana} need={CombatConfig.SKILL1_MANA_COST}`)
		return
	end

	local character = player.Character
	if not character then
		DebugLog.serverWarn("Skill", `{player.Name} rejected: no character`)
		return
	end

	local root = getHumanoidRoot(character)
	if not root then
		DebugLog.serverWarn("Skill", `{player.Name} rejected: no HumanoidRootPart`)
		return
	end

	setMana(player, mana - CombatConfig.SKILL1_MANA_COST)
	skill1Cooldowns[player] = now

	local castContext = {
		damageMob = function(mob: Model)
			applyDamageToMob(mob, CombatConfig.SKILL1_DAMAGE, Constants.COMBO_MAX, true)
		end,
		getMobsInBox = getMobsInBox,
	}

	local cast = HollowPurpleSkill.cast(player, castContext)
	if not cast then
		launchSkill1Projectile(root.Position, root.CFrame.LookVector)
		DebugLog.server("Skill", `{player.Name} Skill1 fallback projectile`)
	else
		DebugLog.server("Skill", `{player.Name} Skill1 Hollow Purple`)
	end

	UseSkill1:FireClient(player, CombatConfig.SKILL1_COOLDOWN)
end

function CombatManager.equipWeaponForPlayer(player: Player)
	if not Constants.ENABLE_WEAPONS then
		return
	end

	local className = player:GetAttribute("Class") or Constants.DEFAULT_CLASS
	local weaponName = Constants.CLASS_WEAPONS[className] or Constants.CLASS_WEAPONS[Constants.DEFAULT_CLASS]
	local template = WeaponsFolder:FindFirstChild(weaponName)
	if not template or not template:IsA("Tool") then
		DebugLog.serverWarn("Weapon", `Missing weapon template: {weaponName}`)
		return
	end

	local character = player.Character
	if not character then
		return
	end

	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end

	for _, child in backpack:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
		end
	end

	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
		end
	end

	local weapon = template:Clone()
	weapon.ManualActivationOnly = true
	weapon.CanBeDropped = false
	weapon.Parent = backpack

	local humanoid = getHumanoid(character)
	if humanoid then
		humanoid:EquipTool(weapon)
	end

	DebugLog.server("Weapon", `{player.Name} equipped {weaponName}`)
end

local function onPlayerAdded(player: Player)
	if player:GetAttribute("Class") == nil then
		player:SetAttribute("Class", Constants.DEFAULT_CLASS)
	end

	player.CharacterAdded:Connect(function()
		task.defer(function()
			CombatManager.equipWeaponForPlayer(player)
		end)
	end)

	if player.Character then
		task.defer(function()
			CombatManager.equipWeaponForPlayer(player)
		end)
	end
end

function CombatManager.init()
	if initialized then
		return
	end
	initialized = true

	DebugLog.server("Init", "CombatManager.init()")

	UseSkill1.OnServerEvent:Connect(function(player: Player)
		DebugLog.server("Skill", `{player.Name} UseSkill1 received`)
		processSkill1(player)
	end)

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		skill1Cooldowns[player] = nil
	end)

	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

CombatManager.init()

return CombatManager
