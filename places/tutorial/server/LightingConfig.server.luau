local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AMBIENT = Color3.fromRGB(95, 115, 175)
local OUTDOOR_AMBIENT = Color3.fromRGB(75, 95, 155)
local COLOR_SHIFT_TOP = Color3.fromRGB(70, 95, 170)
local COLOR_SHIFT_BOTTOM = Color3.fromRGB(45, 55, 105)
local ATMOSPHERE_COLOR = Color3.fromRGB(85, 110, 175)

local BRIGHTNESS = 2.3
local CLOCK_TIME = 20
local EXPOSURE = 0.18

local function disableConflictingScripts()
	for _, inst in ReplicatedStorage:GetDescendants() do
		if inst.Name == "LightConfig" and inst:IsA("Script") then
			inst.Disabled = true
		end
	end
end

local function applyLighting()
	disableConflictingScripts()

	Lighting.Ambient = AMBIENT
	Lighting.OutdoorAmbient = OUTDOOR_AMBIENT
	Lighting.Brightness = BRIGHTNESS
	Lighting.ClockTime = CLOCK_TIME
	Lighting.ColorShift_Top = COLOR_SHIFT_TOP
	Lighting.ColorShift_Bottom = COLOR_SHIFT_BOTTOM
	Lighting.EnvironmentDiffuseScale = 0.9
	Lighting.EnvironmentSpecularScale = 0.75
	Lighting.GlobalShadows = true

	pcall(function()
		Lighting.ExposureCompensation = EXPOSURE
	end)

	pcall(function()
		Lighting.Technology = Enum.Technology.ShadowMap
	end)

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmosphere then
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Parent = Lighting
	end

	atmosphere.Density = 0.12
	atmosphere.Haze = 0.08
	atmosphere.Glare = 0
	atmosphere.Offset = 0
	atmosphere.Color = ATMOSPHERE_COLOR

	local brighten = Lighting:FindFirstChild("GameplayBrighten")
	if not brighten then
		brighten = Instance.new("ColorCorrectionEffect")
		brighten.Name = "GameplayBrighten"
		brighten.Parent = Lighting
	end

	brighten.Enabled = true
	brighten.Brightness = 0.03
	brighten.Contrast = 0.06
	brighten.Saturation = -0.05
	brighten.TintColor = Color3.fromRGB(195, 210, 255)
end

applyLighting()
task.defer(applyLighting)
task.delay(2, applyLighting)
