local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local SkillInput = require(ReplicatedStorage.ClientModules.SkillInput)
local BlockInput = require(ReplicatedStorage.ClientModules.BlockInput)

local localPlayer = Players.LocalPlayer
local screenGui = script.Parent

for _, child in screenGui:GetChildren() do
	if child:IsA("GuiObject") then
		child:Destroy()
	end
end

local legacyBars = screenGui:FindFirstChild("BarsContainer", true)
if legacyBars then
	legacyBars:Destroy()
end

local PORTRAIT_SIZE = 78
local PORTRAIT_RING = 4
local BARS_OFFSET_X = PORTRAIT_SIZE + PORTRAIT_RING * 2 + 14
local BAR_MAX_WIDTH = 250
local BAR_HEIGHTS = {
	Health = 10,
	Stamina = 6,
	Mana = 6,
}
local BAR_SPACING = 7
local HUD_MARGIN_X = 16
local HUD_MARGIN_Y = 14
local SKILL_SLOT_SIZE = 48
local SKILL_SLOT_GAP = 16
local SKILL_SLOTS_BETWEEN = 8
local SKILL_SLOT_COUNT = 4
local SKILL_ROW_WIDTH = SKILL_SLOT_SIZE * SKILL_SLOT_COUNT + SKILL_SLOTS_BETWEEN * (SKILL_SLOT_COUNT - 1)

local TWEEN_INFO = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local COLORS = {
	Health = Color3.fromRGB(176, 52, 38),
	HealthBright = Color3.fromRGB(230, 96, 68),
	Stamina = Color3.fromRGB(178, 162, 68),
	StaminaBright = Color3.fromRGB(220, 204, 96),
	Mana = Color3.fromRGB(98, 138, 192),
	ManaBright = Color3.fromRGB(140, 178, 228),
	Track = Color3.fromRGB(28, 26, 24),
	TrackEdge = Color3.fromRGB(58, 52, 44),
	BarOutline = Color3.fromRGB(28, 52, 110),
	Ring = Color3.fromRGB(92, 78, 52),
	RingDark = Color3.fromRGB(36, 30, 22),
	Block = Color3.fromRGB(92, 108, 138),
	BlockBright = Color3.fromRGB(138, 156, 188),
}

local barFills: { [string]: Frame } = {}
local portraitImage: ImageLabel? = nil

local function addGradient(frame: Frame, colorA: Color3, colorB: Color3)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, colorB),
		ColorSequenceKeypoint.new(0.55, colorA),
		ColorSequenceKeypoint.new(1, colorB),
	})
	gradient.Rotation = 90
	gradient.Parent = frame
end

local function createPortrait(parent: Frame): ImageLabel
	local portraitHolder = Instance.new("Frame")
	portraitHolder.Name = "PortraitHolder"
	portraitHolder.BackgroundTransparency = 1
	portraitHolder.Size = UDim2.fromOffset(PORTRAIT_SIZE + PORTRAIT_RING * 2, PORTRAIT_SIZE + PORTRAIT_RING * 2)
	portraitHolder.Position = UDim2.fromOffset(0, 0)
	portraitHolder.Parent = parent

	local outerRing = Instance.new("Frame")
	outerRing.Name = "OuterRing"
	outerRing.AnchorPoint = Vector2.new(0.5, 0.5)
	outerRing.Position = UDim2.fromScale(0.5, 0.5)
	outerRing.Size = UDim2.fromOffset(PORTRAIT_SIZE + PORTRAIT_RING * 2, PORTRAIT_SIZE + PORTRAIT_RING * 2)
	outerRing.BackgroundColor3 = COLORS.RingDark
	outerRing.BorderSizePixel = 0
	outerRing.Parent = portraitHolder

	local outerCorner = Instance.new("UICorner")
	outerCorner.CornerRadius = UDim.new(1, 0)
	outerCorner.Parent = outerRing

	local outerStroke = Instance.new("UIStroke")
	outerStroke.Color = COLORS.Ring
	outerStroke.Thickness = 1.5
	outerStroke.Transparency = 0.15
	outerStroke.Parent = outerRing

	local innerRing = Instance.new("Frame")
	innerRing.Name = "InnerRing"
	innerRing.AnchorPoint = Vector2.new(0.5, 0.5)
	innerRing.Position = UDim2.fromScale(0.5, 0.5)
	innerRing.Size = UDim2.fromOffset(PORTRAIT_SIZE + 6, PORTRAIT_SIZE + 6)
	innerRing.BackgroundColor3 = COLORS.Ring
	innerRing.BackgroundTransparency = 0.35
	innerRing.BorderSizePixel = 0
	innerRing.Parent = portraitHolder

	local innerCorner = Instance.new("UICorner")
	innerCorner.CornerRadius = UDim.new(1, 0)
	innerCorner.Parent = innerRing

	local image = Instance.new("ImageLabel")
	image.Name = "AvatarFace"
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.fromOffset(PORTRAIT_SIZE, PORTRAIT_SIZE)
	image.BackgroundColor3 = Color3.fromRGB(20, 18, 16)
	image.BorderSizePixel = 0
	image.ScaleType = Enum.ScaleType.Crop
	image.Parent = portraitHolder

	local imageCorner = Instance.new("UICorner")
	imageCorner.CornerRadius = UDim.new(1, 0)
	imageCorner.Parent = image

	return image
end

local function createStatLine(parent: Frame, statName: string, layoutOrder: number, barHeight: number, color: Color3, brightColor: Color3)
	local row = Instance.new("Frame")
	row.Name = statName .. "Line"
	row.BackgroundTransparency = 1
	row.Size = UDim2.fromOffset(BAR_MAX_WIDTH, barHeight)
	row.LayoutOrder = layoutOrder
	row.Parent = parent

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.BackgroundColor3 = COLORS.Track
	track.BackgroundTransparency = 0.15
	track.BorderSizePixel = 0
	track.ClipsDescendants = true
	track.Size = UDim2.fromOffset(BAR_MAX_WIDTH, barHeight)
	track.Parent = row

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackCorner.Parent = track

	local trackStroke = Instance.new("UIStroke")
	trackStroke.Color = COLORS.BarOutline
	trackStroke.Thickness = 2
	trackStroke.Transparency = 0.1
	trackStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	trackStroke.Parent = track

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromOffset(BAR_MAX_WIDTH, barHeight)
	fill.Parent = track

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	addGradient(fill, color, brightColor)

	local fillGlow = Instance.new("Frame")
	fillGlow.Name = "Glow"
	fillGlow.BackgroundColor3 = brightColor
	fillGlow.BackgroundTransparency = 0.65
	fillGlow.BorderSizePixel = 0
	fillGlow.Size = UDim2.new(1, 0, 0, 1)
	fillGlow.Position = UDim2.fromScale(0, 0)
	fillGlow.Parent = fill

	barFills[statName] = fill
end

local totalBarsHeight = BAR_HEIGHTS.Health + BAR_HEIGHTS.Stamina + BAR_HEIGHTS.Mana + BAR_SPACING * 2
local portraitBlockHeight = PORTRAIT_SIZE + PORTRAIT_RING * 2

local hudRoot = Instance.new("Frame")
hudRoot.Name = "PlayerStatsHUD"
hudRoot.BackgroundTransparency = 1
hudRoot.AnchorPoint = Vector2.new(0, 0)
hudRoot.Position = UDim2.fromOffset(HUD_MARGIN_X, HUD_MARGIN_Y)
hudRoot.Size = UDim2.fromOffset(
	BARS_OFFSET_X + BAR_MAX_WIDTH + SKILL_SLOT_GAP + SKILL_ROW_WIDTH,
	math.max(portraitBlockHeight, totalBarsHeight, SKILL_SLOT_SIZE)
)
hudRoot.Parent = screenGui

portraitImage = createPortrait(hudRoot)

local barsGroup = Instance.new("Frame")
barsGroup.Name = "BarsGroup"
barsGroup.BackgroundTransparency = 1
barsGroup.AnchorPoint = Vector2.new(0, 0.5)
barsGroup.Position = UDim2.fromOffset(BARS_OFFSET_X, portraitBlockHeight * 0.5)
barsGroup.Size = UDim2.fromOffset(BAR_MAX_WIDTH, totalBarsHeight)
barsGroup.Parent = hudRoot

local barsLayout = Instance.new("UIListLayout")
barsLayout.FillDirection = Enum.FillDirection.Vertical
barsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
barsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
barsLayout.Padding = UDim.new(0, BAR_SPACING)
barsLayout.SortOrder = Enum.SortOrder.LayoutOrder
barsLayout.Parent = barsGroup

createStatLine(barsGroup, "Health", 1, BAR_HEIGHTS.Health, COLORS.Health, COLORS.HealthBright)
createStatLine(barsGroup, "Stamina", 2, BAR_HEIGHTS.Stamina, COLORS.Stamina, COLORS.StaminaBright)
createStatLine(barsGroup, "Mana", 3, BAR_HEIGHTS.Mana, COLORS.Mana, COLORS.ManaBright)

type SkillSlotParts = {
	slot: TextButton,
	cooldownOverlay: Frame,
	cooldownLabel: TextLabel,
}

type SkillSlotOptions = {
	iconColor: Color3?,
	iconBrightColor: Color3?,
	strokeColor: Color3?,
}

local function createSkillSlot(
	parent: Frame,
	slotName: string,
	keyHint: string,
	layoutOrder: number,
	isActive: boolean,
	options: SkillSlotOptions?
): SkillSlotParts
	local iconColor = if options and options.iconColor then options.iconColor else COLORS.Mana
	local iconBrightColor = if options and options.iconBrightColor then options.iconBrightColor else COLORS.ManaBright
	local strokeColor = if options and options.strokeColor then options.strokeColor else COLORS.ManaBright
	local slot = Instance.new("TextButton")
	slot.Name = slotName
	slot.AutoButtonColor = false
	slot.Text = ""
	slot.BackgroundColor3 = Color3.fromRGB(24, 28, 36)
	slot.BorderSizePixel = 0
	slot.Size = UDim2.fromOffset(SKILL_SLOT_SIZE, SKILL_SLOT_SIZE)
	slot.LayoutOrder = layoutOrder
	slot.Active = isActive
	slot.Parent = parent

	if not isActive then
		slot.BackgroundTransparency = 0.45
	end

	local slotCorner = Instance.new("UICorner")
	slotCorner.CornerRadius = UDim.new(0, 6)
	slotCorner.Parent = slot

	local slotStroke = Instance.new("UIStroke")
	slotStroke.Color = if isActive then strokeColor else COLORS.TrackEdge
	slotStroke.Thickness = 1.5
	slotStroke.Transparency = if isActive then 0.2 else 0.5
	slotStroke.Parent = slot

	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.BackgroundColor3 = if isActive then iconColor else COLORS.Track
	icon.BackgroundTransparency = if isActive then 0 else 0.3
	icon.BorderSizePixel = 0
	icon.Size = UDim2.fromOffset(28, 28)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.45)
	icon.Parent = slot

	local iconCorner = Instance.new("UICorner")
	iconCorner.CornerRadius = UDim.new(0, 4)
	iconCorner.Parent = icon

	if isActive then
		addGradient(icon, iconColor, iconBrightColor)
	end

	local keyLabel = Instance.new("TextLabel")
	keyLabel.Name = "KeyHint"
	keyLabel.BackgroundTransparency = 1
	keyLabel.Size = UDim2.fromScale(1, 0.35)
	keyLabel.Position = UDim2.fromScale(0, 0.62)
	keyLabel.Font = Enum.Font.GothamBold
	keyLabel.TextSize = 12
	keyLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
	keyLabel.TextTransparency = if isActive then 0 else 0.35
	keyLabel.Text = keyHint
	keyLabel.Parent = slot

	local cooldownOverlay = Instance.new("Frame")
	cooldownOverlay.Name = "CooldownOverlay"
	cooldownOverlay.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	cooldownOverlay.BackgroundTransparency = 0.45
	cooldownOverlay.BorderSizePixel = 0
	cooldownOverlay.Size = UDim2.fromScale(1, 0)
	cooldownOverlay.AnchorPoint = Vector2.new(0, 0)
	cooldownOverlay.Position = UDim2.fromScale(0, 0)
	cooldownOverlay.Visible = false
	cooldownOverlay.Parent = slot

	local cooldownOverlayCorner = Instance.new("UICorner")
	cooldownOverlayCorner.CornerRadius = UDim.new(0, 6)
	cooldownOverlayCorner.Parent = cooldownOverlay

	local cooldownLabel = Instance.new("TextLabel")
	cooldownLabel.Name = "CooldownLabel"
	cooldownLabel.BackgroundTransparency = 1
	cooldownLabel.Size = UDim2.fromScale(1, 1)
	cooldownLabel.Font = Enum.Font.GothamBold
	cooldownLabel.TextSize = 16
	cooldownLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	cooldownLabel.Text = ""
	cooldownLabel.Parent = slot

	return {
		slot = slot,
		cooldownOverlay = cooldownOverlay,
		cooldownLabel = cooldownLabel,
	}
end

local skillSlotsRow = Instance.new("Frame")
skillSlotsRow.Name = "SkillSlotsRow"
skillSlotsRow.BackgroundTransparency = 1
skillSlotsRow.AnchorPoint = Vector2.new(0, 0.5)
skillSlotsRow.Position = UDim2.fromOffset(BARS_OFFSET_X + BAR_MAX_WIDTH + SKILL_SLOT_GAP, portraitBlockHeight * 0.5)
skillSlotsRow.Size = UDim2.fromOffset(SKILL_ROW_WIDTH, SKILL_SLOT_SIZE)
skillSlotsRow.Parent = hudRoot

local skillSlotsLayout = Instance.new("UIListLayout")
skillSlotsLayout.FillDirection = Enum.FillDirection.Horizontal
skillSlotsLayout.Padding = UDim.new(0, SKILL_SLOTS_BETWEEN)
skillSlotsLayout.SortOrder = Enum.SortOrder.LayoutOrder
skillSlotsLayout.Parent = skillSlotsRow

local blockF = createSkillSlot(skillSlotsRow, "BlockF", "F", 1, true, {
	iconColor = COLORS.Block,
	iconBrightColor = COLORS.BlockBright,
	strokeColor = COLORS.BlockBright,
})
local skillZ = createSkillSlot(skillSlotsRow, "SkillZ", "Z", 2, true)
createSkillSlot(skillSlotsRow, "SkillX", "X", 3, false)
createSkillSlot(skillSlotsRow, "SkillC", "C", 4, false)

type SlotCooldownState = {
	tween: Tween?,
	labelThread: thread?,
}

local slotCooldownStates: { [string]: SlotCooldownState } = {}

local function startSlotCooldown(slotParts: SkillSlotParts, slotKey: string, duration: number)
	local state = slotCooldownStates[slotKey]
	if not state then
		state = {
			tween = nil,
			labelThread = nil,
		}
		slotCooldownStates[slotKey] = state
	end

	if state.tween then
		state.tween:Cancel()
	end
	if state.labelThread then
		task.cancel(state.labelThread)
	end

	local skillSlot = slotParts.slot
	local cooldownOverlay = slotParts.cooldownOverlay
	local cooldownLabel = slotParts.cooldownLabel

	skillSlot.Active = false
	cooldownOverlay.Visible = true
	cooldownOverlay.Size = UDim2.fromScale(1, 1)

	local tweenInfo = TweenInfo.new(duration, Enum.EasingStyle.Linear)
	state.tween = TweenService:Create(cooldownOverlay, tweenInfo, {
		Size = UDim2.fromScale(1, 0),
	})
	state.tween:Play()

	state.labelThread = task.spawn(function()
		local endsAt = os.clock() + duration
		while os.clock() < endsAt do
			cooldownLabel.Text = tostring(math.ceil(endsAt - os.clock()))
			task.wait(0.1)
		end
		cooldownLabel.Text = ""
		cooldownOverlay.Visible = false
		skillSlot.Active = true
	end)
end

blockF.slot.MouseButton1Click:Connect(function()
	BlockInput.fireBlock()
end)

skillZ.slot.MouseButton1Click:Connect(function()
	SkillInput.fireSkill1()
end)

BlockInput.onCooldownStarted(function(duration: number)
	startSlotCooldown(blockF, "BlockF", duration)
end)

SkillInput.onCooldownStarted(function(duration: number)
	startSlotCooldown(skillZ, "SkillZ", duration)
end)

local function updatePortrait()
	if not portraitImage then
		return
	end

	local success, thumbnail = pcall(function()
		return Players:GetUserThumbnailAsync(
			localPlayer.UserId,
			Enum.ThumbnailType.HeadShot,
			Enum.ThumbnailSize.Size150x150
		)
	end)

	if success and thumbnail then
		portraitImage.Image = thumbnail
	end
end

local function tweenBar(statName: string, current: number, maxValue: number)
	local fill = barFills[statName]
	if not fill then
		return
	end

	local ratio = 0
	if maxValue > 0 then
		ratio = math.clamp(current / maxValue, 0, 1)
	end

	local barHeight = BAR_HEIGHTS[statName] or 6
	TweenService:Create(fill, TWEEN_INFO, {
		Size = UDim2.fromOffset(math.max(1, BAR_MAX_WIDTH * ratio), barHeight),
	}):Play()
end

local function updateStatBar(statName: string, maxAttributeName: string)
	local current = localPlayer:GetAttribute(statName) or 0
	local maxValue = localPlayer:GetAttribute(maxAttributeName) or 100
	tweenBar(statName, current, maxValue)
end

local function bindStat(statName: string, maxAttributeName: string)
	updateStatBar(statName, maxAttributeName)
	localPlayer:GetAttributeChangedSignal(statName):Connect(function()
		updateStatBar(statName, maxAttributeName)
	end)
	localPlayer:GetAttributeChangedSignal(maxAttributeName):Connect(function()
		updateStatBar(statName, maxAttributeName)
	end)
end

updatePortrait()
localPlayer.CharacterAdded:Connect(updatePortrait)

bindStat("Health", "MaxHealth")
bindStat("Stamina", "MaxStamina")
bindStat("Mana", "MaxMana")

local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")
local UpdateHUD = RemoteEvents:WaitForChild("UpdateHUD")
local MobDied = RemoteEvents:WaitForChild("MobDied")

UpdateHUD.OnClientEvent:Connect(function(statName: string, current: number, maxValue: number)
	if typeof(statName) == "string" and typeof(current) == "number" and typeof(maxValue) == "number" then
		tweenBar(statName, current, maxValue)
	end
end)

local arenaToast = Instance.new("TextLabel")
arenaToast.Name = "ArenaClearToast"
arenaToast.BackgroundTransparency = 0.25
arenaToast.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
arenaToast.BorderSizePixel = 0
arenaToast.AnchorPoint = Vector2.new(0.5, 0)
arenaToast.Position = UDim2.new(0.5, 0, 0, 80)
arenaToast.Size = UDim2.fromOffset(260, 36)
arenaToast.Font = Enum.Font.GothamBold
arenaToast.TextSize = 18
arenaToast.TextColor3 = Color3.fromRGB(240, 220, 140)
arenaToast.Text = "Arena Clear"
arenaToast.Visible = false
arenaToast.Parent = screenGui

local toastCorner = Instance.new("UICorner")
toastCorner.CornerRadius = UDim.new(0, 8)
toastCorner.Parent = arenaToast

MobDied.OnClientEvent:Connect(function()
	arenaToast.Visible = true
	arenaToast.TextTransparency = 0
	task.delay(3, function()
		local fade = TweenService:Create(arenaToast, TweenInfo.new(0.5), { TextTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		arenaToast.Visible = false
	end)
end)

task.defer(function()
	updateStatBar("Health", "MaxHealth")
	updateStatBar("Stamina", "MaxStamina")
	updateStatBar("Mana", "MaxMana")
end)
