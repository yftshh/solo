--!strict

local Players = game:GetService("Players")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local MobConfig = require(script.Parent.MobConfig)
local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)
local DialogueService = require(script.Parent.DialogueService)
local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local CombatManager = require(script.Parent.CombatManager)

CollisionGroups.setup()

local SpawnPhase2Mobs = RemoteEvents:WaitForChild("SpawnPhase2Mobs")
local MobDied = RemoteEvents:WaitForChild("MobDied")

local MOB_FOLDER_NAME = "Phase2Mobs"
local MOB_TEMPLATE_NAME = "MobTemplate"

type MobAIState = {
	connections: { RBXScriptConnection },
	attackThread: thread?,
	alive: boolean,
	activeTelegraph: Part?,
}

local aliveMobCount = 0
local spawnInProgress = false
local mobStates: { [Model]: MobAIState } = {}
local mobTemplate: Model? = nil

local function getCharacterModels(model: Model): { Model }
	local results: { Model } = {}
	local seen: { [Model]: boolean } = {}

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("Humanoid") then
			local characterModel = descendant.Parent
			if characterModel and characterModel:IsA("Model") and not seen[characterModel] then
				seen[characterModel] = true
				table.insert(results, characterModel)
			end
		end
	end

	return results
end

local function getPrimaryCharacterModel(model: Model): Model?
	if model:FindFirstChildOfClass("Humanoid") then
		return model
	end

	local characters = getCharacterModels(model)
	if #characters == 0 then
		return nil
	end

	for _, character in characters do
		if character:FindFirstChild("HumanoidRootPart") then
			return character
		end
	end

	return characters[1]
end

local function removeUnconnectedParts(mob: Model)
	local root = mob:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		root = mob.PrimaryPart
	end
	if not root then
		return
	end

	local connected: { [BasePart]: boolean } = {}
	local function visit(part: BasePart)
		if connected[part] then
			return
		end
		connected[part] = true

		for _, joint in part:GetJoints() do
			local otherPart = if joint.Part0 == part then joint.Part1 else joint.Part0
			if otherPart and otherPart:IsA("BasePart") then
				visit(otherPart)
			end
		end
	end

	visit(root)

	for _, descendant in mob:GetDescendants() do
		if descendant:IsA("BasePart") and not connected[descendant] then
			descendant:Destroy()
		end
	end
end

local function normalizeToSingleMob(model: Model): Model
	local primary = getPrimaryCharacterModel(model)
	if not primary then
		return model
	end

	if primary ~= model then
		local extracted = primary:Clone()
		model:Destroy()
		model = extracted
	else
		for _, child in model:GetChildren() do
			if child:IsA("Model") and child:FindFirstChildWhichIsA("BasePart", true) then
				child:Destroy()
			end
		end
	end

	local characters = getCharacterModels(model)
	for index = 2, #characters do
		characters[index]:Destroy()
	end

	removeUnconnectedParts(model)

	if #characters > 1 then
		DebugLog.server("Mobs", `Normalized mob template: removed {#characters - 1} extra rigs`)
	end

	return model
end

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

local function findStoredMobTemplate(): Model?
	for _, container in { ServerStorage, ReplicatedStorage } do
		local stored = container:FindFirstChild(MOB_TEMPLATE_NAME)
		if stored and stored:IsA("Model") then
			return stored
		end
	end
	return nil
end

local function loadMobTemplate(): Model
	if mobTemplate then
		return mobTemplate
	end

	local stored = findStoredMobTemplate()
	if stored then
		local template = stored:Clone()
		template.Name = MOB_TEMPLATE_NAME
		template.Parent = nil
		mobTemplate = normalizeToSingleMob(template)
		print(`[TutorialMobSpawner] Using MobTemplate from {stored.Parent and stored.Parent.Name or "Storage"}`)
		DebugLog.server("Mobs", "Using stored MobTemplate")
		return mobTemplate
	end

	local assetId = MobConfig.MODEL_ASSET_ID

	local ok, result = pcall(function()
		local asset = InsertService:LoadAsset(assetId)
		local source = extractModelFromAsset(asset, assetId)
		local template = source:Clone()
		asset:Destroy()
		return template
	end)

	if not ok then
		warn(`[TutorialMobSpawner] InsertService failed for {assetId}: {result}`)
		error(
			`[TutorialMobSpawner] Could not load mob model {assetId}. `
				.. `Put the model in ServerStorage as "{MOB_TEMPLATE_NAME}" or enable LoadAsset in Game Settings > Security. `
				.. `Error: {result}`
		)
	end

	local template = result :: Model
	template.Name = MOB_TEMPLATE_NAME
	template.Parent = nil
	mobTemplate = normalizeToSingleMob(template)
	print(`[TutorialMobSpawner] Loaded mob template from asset {assetId}`)
	DebugLog.server("Mobs", `Loaded mob template from asset {assetId}`)
	return mobTemplate
end

local function prepareMobModel(mob: Model, position: Vector3)
	local humanoid = mob:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		humanoid = Instance.new("Humanoid")
		humanoid.Parent = mob
	end

	local root = mob:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		root = mob.PrimaryPart
		if not root then
			root = mob:FindFirstChildWhichIsA("BasePart", true)
		end
		if root then
			root.Name = "HumanoidRootPart"
		end
	end

	if root then
		mob.PrimaryPart = root
		mob:PivotTo(CFrame.new(position))
	else
		mob:MoveTo(position)
	end

	CollisionGroups.applyToMob(mob)
end

local function findGroundPosition(target: Vector3): Vector3
	local origin = target + Vector3.new(0, 50, 0)
	local result = Workspace:Raycast(origin, Vector3.new(0, -200, 0))
	if result then
		return result.Position + Vector3.new(0, 3, 0)
	end
	return target
end

local function getPlayerRoot(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function getNearestPlayer(position: Vector3): Player?
	local nearestPlayer: Player? = nil
	local nearestDistance = math.huge

	for _, player in Players:GetPlayers() do
		local character = player.Character
		if not character then
			continue
		end

		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			continue
		end

		local distance = (root.Position - position).Magnitude
		if distance < nearestDistance then
			nearestDistance = distance
			nearestPlayer = player
		end
	end

	return nearestPlayer
end

local function getChaseDestination(mobPosition: Vector3, targetPosition: Vector3): Vector3?
	local offset = mobPosition - targetPosition
	local flatOffset = Vector3.new(offset.X, 0, offset.Z)
	local distance = flatOffset.Magnitude

	if distance <= MobConfig.MIN_PLAYER_DISTANCE then
		return nil
	end

	local direction = flatOffset.Unit
	local stopPoint = targetPosition + direction * MobConfig.MIN_PLAYER_DISTANCE
	return Vector3.new(stopPoint.X, targetPosition.Y, stopPoint.Z)
end

local function attachMobHealthBar(mob: Model)
	local root = mob:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "MobHealthBar"
	billboard.AlwaysOnTop = true
	billboard.Size = UDim2.fromOffset(80, 10)
	billboard.StudsOffset = Vector3.new(0, 3, 0)
	billboard.Parent = root

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	track.BackgroundTransparency = 0.2
	track.BorderSizePixel = 0
	track.Size = UDim2.fromScale(1, 1)
	track.Parent = billboard

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 3)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = Color3.fromRGB(200, 50, 45)
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = track

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 3)
	fillCorner.Parent = fill

	local function updateBar()
		local health = mob:GetAttribute("Health")
		local maxHealth = mob:GetAttribute("MaxHealth")
		if typeof(health) ~= "number" or typeof(maxHealth) ~= "number" or maxHealth <= 0 then
			return
		end

		local ratio = math.clamp(health / maxHealth, 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)

		if health <= 0 then
			billboard.Enabled = false
		end
	end

	updateBar()
	mob:GetAttributeChangedSignal("Health"):Connect(updateBar)
end

local function createMob(position: Vector3, index: number): Model
	local template = loadMobTemplate()
	local mob = normalizeToSingleMob(template:Clone())
	mob.Name = `Mob_{index}`

	prepareMobModel(mob, position)

	mob:SetAttribute("MaxHealth", MobConfig.FOOTMAN_MAX_HEALTH)
	mob:SetAttribute("Health", MobConfig.FOOTMAN_MAX_HEALTH)
	mob:SetAttribute("ComboLock", true)

	local humanoid = mob:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.MaxHealth = MobConfig.FOOTMAN_MAX_HEALTH
	humanoid.Health = MobConfig.FOOTMAN_MAX_HEALTH
	humanoid.WalkSpeed = MobConfig.FOOTMAN_WALKSPEED

	attachMobHealthBar(mob)
	return mob
end

local function destroyTelegraph(state: MobAIState)
	if state.activeTelegraph and state.activeTelegraph.Parent then
		state.activeTelegraph:Destroy()
	end
	state.activeTelegraph = nil
end

local function cleanupMobAI(mob: Model)
	local state = mobStates[mob]
	if not state then
		return
	end

	state.alive = false
	destroyTelegraph(state)
	for _, connection in state.connections do
		connection:Disconnect()
	end
	if state.attackThread then
		task.cancel(state.attackThread)
	end
	mobStates[mob] = nil
end

local function onMobKilled(_mob: Model)
	aliveMobCount -= 1
	if aliveMobCount <= 0 then
		print("Phase 2 Complete: Arena Clear")
		MobDied:FireAllClients()
		DialogueService.notifyArenaCleared()
	end
end

local function isPlayerInTelegraphZone(player: Player, zoneCFrame: CFrame, zoneSize: Vector3): boolean
	local character = player.Character
	if not character then
		return false
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end

	local localPos = zoneCFrame:PointToObjectSpace(root.Position)
	local halfSize = zoneSize * 0.5
	return math.abs(localPos.X) <= halfSize.X
		and math.abs(localPos.Z) <= halfSize.Z
		and math.abs(localPos.Y) <= halfSize.Y + 3
end

local function runFootmanAttackLoop(mob: Model, humanoid: Humanoid, root: BasePart)
	local state = mobStates[mob]
	if not state then
		return
	end

	while state.alive and mob.Parent do
		task.wait(MobConfig.FOOTMAN_ATTACK_INTERVAL)

		if not state.alive or not mob.Parent then
			break
		end

		local health = mob:GetAttribute("Health")
		if typeof(health) ~= "number" or health <= 0 then
			break
		end

		humanoid:MoveTo(root.Position)
		task.wait(0.1)

		local lookVector = root.CFrame.LookVector
		local flatLook = Vector3.new(lookVector.X, 0, lookVector.Z)
		if flatLook.Magnitude < 0.1 then
			flatLook = Vector3.new(0, 0, -1)
		else
			flatLook = flatLook.Unit
		end

		local zoneCenter = root.Position + flatLook * (MobConfig.FOOTMAN_TELEGRAPH_LENGTH * 0.5)
		local zoneCFrame = CFrame.lookAt(zoneCenter, zoneCenter + flatLook)

		local telegraph = Instance.new("Part")
		telegraph.Name = "DangerZone"
		telegraph.Anchored = true
		telegraph.CanCollide = false
		telegraph.Material = Enum.Material.Neon
		telegraph.Color = Color3.fromRGB(220, 40, 40)
		telegraph.Transparency = 0.25
		telegraph.Size = Vector3.new(
			MobConfig.FOOTMAN_TELEGRAPH_WIDTH,
			0.4,
			MobConfig.FOOTMAN_TELEGRAPH_LENGTH
		)
		telegraph.CFrame = zoneCFrame
		telegraph.Parent = Workspace
		state.activeTelegraph = telegraph

		local zoneSize = telegraph.Size

		task.wait(MobConfig.FOOTMAN_TELEGRAPH_TIME)

		destroyTelegraph(state)

		if not state.alive or not mob.Parent then
			break
		end

		for _, player in Players:GetPlayers() do
			if isPlayerInTelegraphZone(player, zoneCFrame, zoneSize) then
				CombatManager.applyPlayerDamage(player, MobConfig.FOOTMAN_ATTACK_DAMAGE)
			end
		end
	end
end

local function startFootmanAI(mob: Model)
	local humanoid = mob:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = mob:FindFirstChild("HumanoidRootPart") :: BasePart

	local state: MobAIState = {
		connections = {},
		attackThread = nil,
		alive = true,
	}
	mobStates[mob] = state

	local chaseConnection = RunService.Heartbeat:Connect(function()
		if not state.alive or not mob.Parent then
			return
		end

		local health = mob:GetAttribute("Health")
		if typeof(health) ~= "number" or health <= 0 then
			return
		end

		local targetPlayer = getNearestPlayer(root.Position)
		if not targetPlayer or not targetPlayer.Character then
			return
		end

		local targetRoot = targetPlayer.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if targetRoot then
			local destination = getChaseDestination(root.Position, targetRoot.Position)
			if destination then
				humanoid:MoveTo(destination)
			else
				humanoid:MoveTo(root.Position)
			end
		end
	end)
	table.insert(state.connections, chaseConnection)

	state.attackThread = task.spawn(runFootmanAttackLoop, mob, humanoid, root)
end

local function clearExistingMobs()
	for _, child in Workspace:GetChildren() do
		if child.Name ~= MOB_FOLDER_NAME then
			continue
		end

		for _, mob in child:GetChildren() do
			if mob:IsA("Model") then
				cleanupMobAI(mob)
			end
		end
		child:Destroy()
	end
	aliveMobCount = 0
end

local function spawnMobs(referencePlayer: Player)
	if spawnInProgress then
		DebugLog.server("Mobs", "spawnMobs skipped: already in progress")
		return
	end

	local root = getPlayerRoot(referencePlayer)
	if not root then
		DebugLog.serverWarn("Mobs", `{referencePlayer.Name} spawn skipped: no HumanoidRootPart`)
		return
	end

	spawnInProgress = true

	local ok, err = pcall(function()
		clearExistingMobs()

		local folder = Instance.new("Folder")
		folder.Name = MOB_FOLDER_NAME
		folder.Parent = Workspace

		local center = root.Position
		local radius = MobConfig.SPAWN_RADIUS
		local spawnCount = MobConfig.SPAWN_COUNT

		for i = 1, spawnCount do
			local angle = (i - 1) * (math.pi * 2 / spawnCount)
			local offset = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			local spawnPosition = findGroundPosition(center + offset)
			local mob = createMob(spawnPosition, i)
			mob.Parent = folder
			startFootmanAI(mob)
			aliveMobCount += 1

			mob.Destroying:Once(function()
				cleanupMobAI(mob)
			end)
		end

		DebugLog.server(
			"Mobs",
			`Spawned {spawnCount} mobs around {referencePlayer.Name} (player={root.Position}, center={center})`
		)
	end)

	spawnInProgress = false

	if not ok then
		warn(`[TutorialMobSpawner] spawnMobs failed: {err}`)
		DebugLog.serverWarn("Mobs", `spawnMobs failed: {err}`)
		return
	end
end

CombatManager.setMobKilledCallback(function(mob: Model)
	cleanupMobAI(mob)
	onMobKilled(mob)
end)

SpawnPhase2Mobs.OnServerEvent:Connect(function(player: Player)
	spawnMobs(player)
end)

Players.PlayerAdded:Connect(function(player: Player)
	player.Chatted:Connect(function(message: string)
		if message:lower() == ":spawnmobs" then
			spawnMobs(player)
		end
	end)
end)

for _, player in Players:GetPlayers() do
	player.Chatted:Connect(function(message: string)
		if message:lower() == ":spawnmobs" then
			spawnMobs(player)
		end
	end)
end

DebugLog.server("Init", "TutorialMobSpawner ready")
