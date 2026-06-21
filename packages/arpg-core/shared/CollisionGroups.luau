local PhysicsService = game:GetService("PhysicsService")

local CollisionGroups = {}

local PLAYERS_GROUP = "ARPG_Players"
local MOBS_GROUP = "ARPG_Mobs"
local initialized = false

function CollisionGroups.setup()
	if initialized then
		return
	end
	initialized = true

	local function register(name: string)
		local ok, err = pcall(function()
			PhysicsService:RegisterCollisionGroup(name)
		end)
		if not ok and not string.find(err, "already exists", 1, true) then
			warn(`[ARPG][CollisionGroups] RegisterCollisionGroup({name}) failed: {err}`)
		end
	end

	register(PLAYERS_GROUP)
	register(MOBS_GROUP)
	PhysicsService:CollisionGroupSetCollidable(PLAYERS_GROUP, MOBS_GROUP, false)
end

local function applyGroupToPart(part: BasePart, groupName: string)
	part.CollisionGroup = groupName
end

function CollisionGroups.applyToCharacter(character: Model)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") then
			applyGroupToPart(descendant, PLAYERS_GROUP)
		end
	end

	character.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("BasePart") then
			applyGroupToPart(descendant, PLAYERS_GROUP)
		end
	end)
end

function CollisionGroups.applyToMob(mob: Model)
	for _, descendant in mob:GetDescendants() do
		if descendant:IsA("BasePart") then
			applyGroupToPart(descendant, MOBS_GROUP)
		end
	end

	mob.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("BasePart") then
			applyGroupToPart(descendant, MOBS_GROUP)
		end
	end)
end

return CollisionGroups
