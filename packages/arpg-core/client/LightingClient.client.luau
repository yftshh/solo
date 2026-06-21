--!strict

local Lighting = game:GetService("Lighting")

local function applyClientLighting()
	Lighting.Ambient = Color3.fromRGB(95, 115, 175)
	Lighting.OutdoorAmbient = Color3.fromRGB(75, 95, 155)
	Lighting.Brightness = 2.3
	Lighting.ClockTime = 20
	Lighting.ColorShift_Top = Color3.fromRGB(70, 95, 170)
	Lighting.ColorShift_Bottom = Color3.fromRGB(45, 55, 105)

	pcall(function()
		Lighting.ExposureCompensation = 0.18
	end)

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		atmosphere.Density = 0.12
		atmosphere.Haze = 0.08
		atmosphere.Color = Color3.fromRGB(85, 110, 175)
	end

	local brighten = Lighting:FindFirstChild("GameplayBrighten")
	if brighten and brighten:IsA("ColorCorrectionEffect") then
		brighten.Enabled = true
		brighten.Brightness = 0.03
		brighten.Contrast = 0.06
		brighten.TintColor = Color3.fromRGB(195, 210, 255)
	end
end

applyClientLighting()
task.defer(applyClientLighting)
task.delay(2, applyClientLighting)
