--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local CombatFeedback = RemoteEvents:WaitForChild("CombatFeedback")

local FLOAT_FONT = Enum.Font.FredokaOne
local FLOAT_DURATION = 0.8

local STYLES = {
	damage = { text = nil, color = Color3.fromRGB(255, 245, 200) },
	crit = { text = nil, color = Color3.fromRGB(255, 170, 60) },
	zero = { text = "—", color = Color3.fromRGB(160, 160, 160) },
	deflect = { text = "CLANK", color = Color3.fromRGB(180, 180, 190) },
	shieldBreak = { text = "SHIELD BREAK", color = Color3.fromRGB(100, 200, 255) },
}

local function spawnFloatingText(position: Vector3, text: string, color: Color3)
	local anchor = Instance.new("Part")
	anchor.Name = "DamageNumberAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(position + Vector3.new(0, 2.5, 0))
	anchor.Parent = workspace

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "DamageNumber"
	billboard.AlwaysOnTop = true
	billboard.Size = UDim2.fromOffset(120, 48)
	billboard.StudsOffset = Vector3.new(0, 0, 0)
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = FLOAT_FONT
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = color
	label.Parent = billboard

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(10, 10, 10)
	stroke.Parent = label

	local riseTween = TweenService:Create(anchor, TweenInfo.new(FLOAT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = anchor.CFrame + Vector3.new(0, 2, 0),
	})
	local fadeTween = TweenService:Create(label, TweenInfo.new(FLOAT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		TextTransparency = 1,
	})
	local strokeFade = TweenService:Create(stroke, TweenInfo.new(FLOAT_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Transparency = 1,
	})

	riseTween:Play()
	fadeTween:Play()
	strokeFade:Play()

	task.delay(FLOAT_DURATION + 0.05, function()
		anchor:Destroy()
	end)
end

CombatFeedback.OnClientEvent:Connect(function(payload: any)
	if typeof(payload) ~= "table" then
		return
	end

	local kind = payload.kind
	local amount = payload.amount
	local position = payload.position

	if typeof(kind) ~= "string" or typeof(position) ~= "Vector3" then
		return
	end

	local style = STYLES[kind]
	if not style then
		return
	end

	local text = style.text
	if text == nil then
		if typeof(amount) ~= "number" then
			return
		end
		text = tostring(math.floor(amount + 0.5))
	end

	spawnFloatingText(position, text, style.color)
end)
