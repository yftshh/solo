local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Constants = require(ReplicatedStorage.Shared.Constants)
local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local CombatManager = require(script.Parent.CombatManager)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)
local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")

CollisionGroups.setup()
DebugLog.server("Init", "PlayerStatsServer starting...")

local AttackRequest = RemoteEvents:WaitForChild("AttackRequest")
local ToggleBlock = RemoteEvents:WaitForChild("ToggleBlock")
local DodgeRequest = RemoteEvents:WaitForChild("DodgeRequest")
local UpdateHUD = RemoteEvents:WaitForChild("UpdateHUD")
local BlockState = RemoteEvents:WaitForChild("BlockState")

type PlayerState = {
	lastStaminaActivity: number,
	healthRegenTimer: number,
	comboIndex: number,
	comboLastTime: number,
	baseWalkSpeed: number,
	isDashing: boolean,
	blockCooldownUntil: number,
	blockGeneration: number,
	attackCooldownUntil: number,
}

local playerStates: { [Player]: PlayerState } = {}

local function getState(player: Player): PlayerState
	local state = playerStates[player]
	if not state then
		state = {
			lastStaminaActivity = 0,
			healthRegenTimer = 0,
			comboIndex = 0,
			comboLastTime = 0,
			baseWalkSpeed = Constants.DEFAULT_WALKSPEED,
			isDashing = false,
			blockCooldownUntil = 0,
			blockGeneration = 0,
			attackCooldownUntil = 0,
		}
		playerStates[player] = state
	end
	return state
end

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChildOfClass("Humanoid")
end

local function getRootPart(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function initPlayerAttributes(player: Player)
	player:SetAttribute("MaxHealth", Constants.MAX_HEALTH)
	player:SetAttribute("Health", Constants.MAX_HEALTH)
	player:SetAttribute("MaxStamina", Constants.MAX_STAMINA)
	player:SetAttribute("Stamina", Constants.MAX_STAMINA)
	player:SetAttribute("MaxMana", Constants.MAX_MANA)
	player:SetAttribute("Mana", Constants.MAX_MANA)
	player:SetAttribute("Class", Constants.DEFAULT_CLASS)
	player:SetAttribute("IsBlocking", false)
	player:SetAttribute("IsInvincible", false)
end

local function setMana(player: Player, value: number)
	local maxMana = player:GetAttribute("MaxMana") or Constants.MAX_MANA
	value = math.clamp(value, 0, maxMana)
	player:SetAttribute("Mana", value)
	UpdateHUD:FireClient(player, "Mana", value, maxMana)
end

local function setStamina(player: Player, value: number)
	local maxStamina = player:GetAttribute("MaxStamina") or Constants.MAX_STAMINA
	value = math.clamp(value, 0, maxStamina)
	player:SetAttribute("Stamina", value)
	UpdateHUD:FireClient(player, "Stamina", value, maxStamina)
end

local function setHealth(player: Player, value: number)
	local maxHealth = player:GetAttribute("MaxHealth") or Constants.MAX_HEALTH
	value = math.clamp(value, 0, maxHealth)
	player:SetAttribute("Health", value)
	UpdateHUD:FireClient(player, "Health", value, maxHealth)
end

local function restoreWalkSpeed(player: Player)
	local humanoid = getHumanoid(player)
	if humanoid then
		local state = getState(player)
		humanoid.WalkSpeed = state.baseWalkSpeed
	end
end

local function stripTools(character: Model)
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
		end
	end
end

local function fireBlockState(player: Player, active: boolean, reason: string?)
	local state = getState(player)
	BlockState:FireClient(player, {
		active = active,
		reason = reason,
		cooldownUntil = if active then nil else state.blockCooldownUntil,
	})
end

local function endBlock(player: Player, reason: string)
	if not player:GetAttribute("IsBlocking") then
		return
	end

	local state = getState(player)
	player:SetAttribute("IsBlocking", false)
	player:SetAttribute("BlockStartTime", nil)
	restoreWalkSpeed(player)

	if reason == "expired" then
		state.blockCooldownUntil = os.clock() + Constants.BLOCK_COOLDOWN
	else
		state.blockCooldownUntil = 0
	end

	fireBlockState(player, false, reason)
	DebugLog.server("Block", `{player.Name} block ended reason={reason}`)
end

local function applyBlockSpeed(player: Player)
	local humanoid = getHumanoid(player)
	if humanoid then
		local state = getState(player)
		humanoid.WalkSpeed = state.baseWalkSpeed * Constants.BLOCK_SPEED_MULTIPLIER
	end
end

local function startBlock(player: Player)
	local humanoid = getHumanoid(player)
	if not humanoid then
		return
	end

	local state = getState(player)
	local now = os.clock()

	if player:GetAttribute("IsBlocking") then
		return
	end

	if now < state.blockCooldownUntil then
		DebugLog.server("Block", `{player.Name} rejected: cooldown`)
		return
	end

	player:SetAttribute("IsBlocking", true)
	player:SetAttribute("BlockStartTime", now)
	applyBlockSpeed(player)
	fireBlockState(player, true, "start")

	state.blockGeneration += 1
	local generation = state.blockGeneration

	task.delay(Constants.BLOCK_MAX_DURATION, function()
		if state.blockGeneration ~= generation then
			return
		end
		if player:GetAttribute("IsBlocking") then
			endBlock(player, "expired")
		end
	end)

	DebugLog.server("Block", `{player.Name} block started`)
end

local function onBlockHit(player: Player)
	local state = getState(player)
	state.lastStaminaActivity = os.clock()

	local stamina = player:GetAttribute("Stamina") or 0
	if stamina > 0 then
		setStamina(player, math.max(0, stamina - Constants.BLOCK_DRAIN_PER_SEC))
	end

	DebugLog.server("Block", `{player.Name} deflected hit while blocking`)
end

CombatManager.setPlayerBlockHitCallback(onBlockHit)

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	CollisionGroups.applyToCharacter(character)

	local state = getState(player)
	state.baseWalkSpeed = humanoid.WalkSpeed
	state.healthRegenTimer = 0
	state.isDashing = false

	player:SetAttribute("IsBlocking", false)
	player:SetAttribute("IsInvincible", false)
	player:SetAttribute("BlockStartTime", nil)

	local maxHealth = player:GetAttribute("MaxHealth") or Constants.MAX_HEALTH
	setHealth(player, maxHealth)
	humanoid.MaxHealth = maxHealth
	humanoid.Health = maxHealth

	stripTools(character)
	state.blockCooldownUntil = 0
	state.blockGeneration += 1

	DebugLog.server("Player", `{player.Name} character ready WalkSpeed={humanoid.WalkSpeed} health={maxHealth}`)
end

local function setupPlayer(player: Player)
	initPlayerAttributes(player)
	getState(player)
	DebugLog.server("Player", `{player.Name} attributes initialized`)

	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)

	if player.Character then
		onCharacterAdded(player, player.Character)
	end
end

RunService.Heartbeat:Connect(function(dt: number)
	local now = os.clock()

	for _, player in Players:GetPlayers() do
		local stamina = player:GetAttribute("Stamina") or 0
		local state = getState(player)

		if now - state.lastStaminaActivity >= Constants.STAMINA_REGEN_DELAY then
			local maxStamina = player:GetAttribute("MaxStamina") or Constants.MAX_STAMINA
			if stamina < maxStamina then
				stamina = math.min(maxStamina, stamina + Constants.STAMINA_REGEN_RATE * dt)
				setStamina(player, stamina)
			end
		end

		local mana = player:GetAttribute("Mana") or 0
		local maxMana = player:GetAttribute("MaxMana") or Constants.MAX_MANA
		if mana < maxMana then
			setMana(player, math.min(maxMana, mana + Constants.MANA_REGEN_RATE * dt))
		end

		local health = player:GetAttribute("Health") or 0
		local maxHealth = player:GetAttribute("MaxHealth") or Constants.MAX_HEALTH
		if health > 0 and health < maxHealth then
			state.healthRegenTimer += dt
			if state.healthRegenTimer >= Constants.HEALTH_REGEN_INTERVAL then
				state.healthRegenTimer -= Constants.HEALTH_REGEN_INTERVAL
				setHealth(player, math.min(maxHealth, health + Constants.HEALTH_REGEN_AMOUNT))
			end
		else
			state.healthRegenTimer = 0
		end
	end
end)

AttackRequest.OnServerEvent:Connect(function(player: Player)
	local now = os.clock()
	local state = getState(player)

	if now < state.attackCooldownUntil then
		DebugLog.server("Combat", `{player.Name} AttackRequest rejected: cooldown`)
		return
	end

	state.attackCooldownUntil = now + CombatConfig.MELEE_ATTACK_COOLDOWN

	if now - state.comboLastTime > Constants.COMBO_RESET_TIME then
		state.comboIndex = 1
	else
		state.comboIndex = (state.comboIndex % Constants.COMBO_MAX) + 1
	end

	state.comboLastTime = now
	DebugLog.server("Combat", `{player.Name} AttackRequest combo={state.comboIndex}`)
	CombatManager.processMeleeAttack(player, state.comboIndex)
end)

ToggleBlock.OnServerEvent:Connect(function(player: Player, _isBlocking: boolean?)
	startBlock(player)
end)

DodgeRequest.OnServerEvent:Connect(function(player: Player, direction: Vector3)
	if typeof(direction) ~= "Vector3" then
		DebugLog.serverWarn("Dash", `{player.Name} rejected: direction not Vector3`)
		return
	end

	if direction.Magnitude ~= direction.Magnitude then
		DebugLog.serverWarn("Dash", `{player.Name} rejected: NaN direction`)
		return
	end

	local state = getState(player)
	if state.isDashing then
		DebugLog.server("Dash", `{player.Name} rejected: already dashing`)
		return
	end

	if player:GetAttribute("IsBlocking") then
		DebugLog.server("Dash", `{player.Name} rejected: blocking`)
		return
	end

	local stamina = player:GetAttribute("Stamina") or 0
	if stamina < Constants.DODGE_COST then
		DebugLog.server("Dash", `{player.Name} rejected: stamina={stamina} need={Constants.DODGE_COST}`)
		return
	end

	local humanoid = getHumanoid(player)
	local rootPart = getRootPart(player)
	if not humanoid or not rootPart then
		DebugLog.serverWarn("Dash", `{player.Name} rejected: missing humanoid or root`)
		return
	end

	local dashDirection = direction
	if dashDirection.Magnitude < 0.1 then
		dashDirection = humanoid.MoveDirection
	end
	if dashDirection.Magnitude < 0.1 then
		dashDirection = rootPart.CFrame.LookVector
	end

	dashDirection = Vector3.new(dashDirection.X, 0, dashDirection.Z)
	if dashDirection.Magnitude < 0.1 then
		DebugLog.serverWarn("Dash", `{player.Name} rejected: zero flat direction`)
		return
	end
	dashDirection = dashDirection.Unit

	setStamina(player, stamina - Constants.DODGE_COST)
	state.lastStaminaActivity = os.clock()
	state.isDashing = true
	player:SetAttribute("IsInvincible", true)

	DebugLog.server("Dash", `{player.Name} approved direction={dashDirection} stamina={stamina - Constants.DODGE_COST}`)
	DodgeRequest:FireClient(player, dashDirection)

	task.delay(Constants.DASH_DURATION, function()
		player:SetAttribute("IsInvincible", false)
		state.isDashing = false
	end)
end)

UpdateHUD.OnServerEvent:Connect(function()
end)

Players.PlayerAdded:Connect(setupPlayer)

for _, player in Players:GetPlayers() do
	task.spawn(setupPlayer, player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	playerStates[player] = nil
end)

DebugLog.server("Init", "PlayerStatsServer ready")
