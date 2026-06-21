-- Asset names match children copied from GojoSkills Script into ReplicatedStorage.Effects.HollowPurple

local HollowPurpleConfig = {
	ASSETS_FOLDER = "HollowPurple",

	CHARGE_ANCHOR_TIME = 0.5,
	MERGE_TWEEN_TIME = 0.7,
	COMPRESS_TWEEN_TIME = 0.3,
	CHARGE_HOLD_TIME = 2,

	ORB_OFFSET_LEFT = CFrame.new(-5, 0, -8),
	ORB_OFFSET_RIGHT = CFrame.new(5, 0, -8),
	ORB_START_SIZE = Vector3.new(1.5, 1.5, 1.5),
	ORB_MERGE_SIZE = Vector3.new(5, 3, 3),
	ORB_COMPRESS_SIZE = Vector3.new(1, 4, 4),

	PROJECTILE_SIZE = Vector3.new(20, 20, 20),
	PROJECTILE_SPEED = 120,
	PROJECTILE_LIFETIME = 5,
	PROJECTILE_SPAWN_OFFSET = CFrame.new(0, 0, -2),

	SCREEN_SHAKE_SIZE = 5,
	SCREEN_SHAKE_DURATION = 20,
	SCREEN_SHAKE_RADIUS = 100,

	ROCK_LINE_COUNT = 200,
	ROCK_LINE_SIDE_OFFSET = 8,
	ROCK_LINE_STEP = 1.5,

	SOUND_RED_BLUE = "rbxassetid://245520987",
	SOUND_CHARGE = "rbxassetid://134695555415457",
	SOUND_LAUNCH = "rbxassetid://129449531093909",
}

return HollowPurpleConfig
