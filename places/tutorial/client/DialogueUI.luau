--!strict

--[[
	DialogueUI — builds the cinematic full-width dialogue ScreenGui tree.
]]

local TweenService = game:GetService("TweenService")

local DIALOGUE_FONT = Enum.Font.GothamMedium
local CHOICE_FONT = Enum.Font.GothamMedium
local CHOICE_TEXT_SIZE = 17

local COLORS = {
	PanelBg = Color3.fromRGB(10, 20, 30),
	StrokeCyan = Color3.fromRGB(110, 185, 230),
	TextPrimary = Color3.fromRGB(245, 245, 245),
	TextMuted = Color3.fromRGB(160, 180, 200),
	ChoiceGlow = Color3.fromRGB(40, 70, 95),
	ChoiceGlowActive = Color3.fromRGB(110, 185, 230),
}

local INACTIVE_COLOR = Color3.fromRGB(80, 80, 80)
local ACTIVE_COLOR = Color3.fromRGB(255, 255, 255)
local INACTIVE_SCALE = 0.85
local ACTIVE_SCALE = 1.05
local PLAYER_ACTIVE_SCALE = 1.22
local AVATAR_TWEEN_INFO = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local GLOW_TWEEN_INFO = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FADE_TWEEN_INFO = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

export type AvatarRefs = {
	image: ImageLabel,
	scale: UIScale,
	colorTween: Tween?,
	scaleTween: Tween?,
}

export type ChoiceRow = {
	frame: Frame,
	glow: Frame,
	numberLabel: TextLabel,
	label: TextLabel,
	button: TextButton,
	glowTween: Tween?,
}

export type DialogueUIRefs = {
	panel: Frame,
	fadeOverlay: Frame,
	dialogueText: TextLabel,
	playerAvatar: AvatarRefs,
	npcAvatar: AvatarRefs,
	choiceRows: { ChoiceRow },
}

local DialogueUI = {}

function DialogueUI.getColors()
	return COLORS
end

function DialogueUI.getAvatarConstants()
	return {
		inactiveColor = INACTIVE_COLOR,
		activeColor = ACTIVE_COLOR,
		inactiveScale = INACTIVE_SCALE,
		activeScale = ACTIVE_SCALE,
		playerActiveScale = PLAYER_ACTIVE_SCALE,
		avatarTweenInfo = AVATAR_TWEEN_INFO,
		glowTweenInfo = GLOW_TWEEN_INFO,
		fadeTweenInfo = FADE_TWEEN_INFO,
	}
end

local function applyCyanNeonGlow(label: TextLabel, bright: boolean)
	local existing = label:FindFirstChildOfClass("UIStroke")
	local stroke: UIStroke
	if existing then
		stroke = existing
	else
		stroke = Instance.new("UIStroke")
		stroke.Color = COLORS.StrokeCyan
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		stroke.Parent = label
	end

	if bright then
		label.TextColor3 = Color3.fromRGB(230, 248, 255)
		stroke.Thickness = 1.5
		stroke.Transparency = 0.2
	else
		label.TextColor3 = COLORS.TextMuted
		stroke.Thickness = 1
		stroke.Transparency = 0.55
	end
end

local function createAvatar(parent: Frame, name: string, anchorX: number): AvatarRefs
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.AnchorPoint = Vector2.new(anchorX, 0.5)
	image.Position = UDim2.new(if anchorX < 0.5 then 0.02 else 0.98, 0, 0.5, 0)
	image.Size = UDim2.new(0, 130, 0, 210)
	image.ImageColor3 = INACTIVE_COLOR
	image.ScaleType = Enum.ScaleType.Fit
	image.Parent = parent

	local scale = Instance.new("UIScale")
	scale.Scale = INACTIVE_SCALE
	scale.Parent = image

	return {
		image = image,
		scale = scale,
		colorTween = nil,
		scaleTween = nil,
	}
end

local function createChoiceRow(parent: Frame, index: number, text: string): ChoiceRow
	local row = Instance.new("Frame")
	row.Name = `Choice{index}`
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, 0)
	row.AutomaticSize = Enum.AutomaticSize.Y
	row.LayoutOrder = index
	row.Parent = parent

	local glow = Instance.new("Frame")
	glow.Name = "Glow"
	glow.BackgroundColor3 = COLORS.ChoiceGlow
	glow.BackgroundTransparency = 1
	glow.BorderSizePixel = 0
	glow.Size = UDim2.new(1, -4, 1, 0)
	glow.Position = UDim2.fromOffset(2, 0)
	glow.Parent = row

	local button = Instance.new("TextButton")
	button.Name = "HitArea"
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromScale(1, 1)
	button.Text = ""
	button.Parent = row

	local numberLabel = Instance.new("TextLabel")
	numberLabel.Name = "Number"
	numberLabel.BackgroundTransparency = 1
	numberLabel.Size = UDim2.fromOffset(28, 30)
	numberLabel.Font = CHOICE_FONT
	numberLabel.TextSize = CHOICE_TEXT_SIZE
	numberLabel.TextXAlignment = Enum.TextXAlignment.Left
	numberLabel.Text = `{index}.`
	numberLabel.Parent = row
	applyCyanNeonGlow(numberLabel, false)

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -32, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.Position = UDim2.fromOffset(32, 5)
	label.Font = CHOICE_FONT
	label.TextSize = CHOICE_TEXT_SIZE
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextWrapped = true
	label.Text = text
	label.Parent = row
	applyCyanNeonGlow(label, false)

	return {
		frame = row,
		glow = glow,
		numberLabel = numberLabel,
		label = label,
		button = button,
		glowTween = nil,
	}
end

function DialogueUI.build(screenGui: ScreenGui): DialogueUIRefs
	for _, child in screenGui:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local fadeOverlay = Instance.new("Frame")
	fadeOverlay.Name = "FadeOverlay"
	fadeOverlay.BackgroundColor3 = Color3.new(0, 0, 0)
	fadeOverlay.BackgroundTransparency = 1
	fadeOverlay.BorderSizePixel = 0
	fadeOverlay.Size = UDim2.new(1, 0, 1, 0)
	fadeOverlay.Position = UDim2.fromScale(0, 0)
	fadeOverlay.ZIndex = 10
	fadeOverlay.Parent = screenGui

	local panel = Instance.new("Frame")
	panel.Name = "DialoguePanel"
	panel.BackgroundColor3 = COLORS.PanelBg
	panel.BackgroundTransparency = 0.35
	panel.BorderSizePixel = 0
	panel.ClipsDescendants = false
	panel.AnchorPoint = Vector2.new(0, 1)
	panel.Size = UDim2.new(1, 0, 0.52, 0)
	panel.Position = UDim2.new(0, 0, 1, 0)
	panel.Visible = false
	panel.Parent = screenGui

	local panelStroke = Instance.new("UIStroke")
	panelStroke.Thickness = 1
	panelStroke.Color = COLORS.StrokeCyan
	panelStroke.LineJoinMode = Enum.LineJoinMode.Miter
	panelStroke.Parent = panel

	local playerAvatar = createAvatar(panel, "PlayerAvatar", 0)
	local npcAvatar = createAvatar(panel, "NPCAvatar", 1)

	local contentColumn = Instance.new("Frame")
	contentColumn.Name = "ContentColumn"
	contentColumn.BackgroundTransparency = 1
	contentColumn.ClipsDescendants = false
	contentColumn.AnchorPoint = Vector2.new(0.5, 0)
	contentColumn.Position = UDim2.new(0.5, 0, 0.05, 0)
	contentColumn.Size = UDim2.new(0.47, 0, 0.92, 0)
	contentColumn.Parent = panel

	local text = Instance.new("TextLabel")
	text.Name = "DialogueText"
	text.BackgroundTransparency = 1
	text.Size = UDim2.new(1, 0, 0, 42)
	text.Font = DIALOGUE_FONT
	text.TextSize = 18
	text.TextWrapped = true
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Text = ""
	text.Parent = contentColumn
	applyCyanNeonGlow(text, true)

	local divider = Instance.new("Frame")
	divider.Name = "DividerLine"
	divider.BackgroundColor3 = COLORS.StrokeCyan
	divider.BackgroundTransparency = 0.5
	divider.BorderSizePixel = 0
	divider.Size = UDim2.new(1, 0, 0, 1)
	divider.Position = UDim2.new(0, 0, 0, 48)
	divider.Parent = contentColumn

	local choicesList = Instance.new("Frame")
	choicesList.Name = "ChoicesList"
	choicesList.BackgroundTransparency = 1
	choicesList.ClipsDescendants = false
	choicesList.Position = UDim2.new(0, 0, 0, 54)
	choicesList.Size = UDim2.new(1, 0, 1, -60)
	choicesList.Parent = contentColumn

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	listLayout.Padding = UDim.new(0, 5)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = choicesList

	local choiceRows: { ChoiceRow } = {}
	for i = 1, 3 do
		table.insert(choiceRows, createChoiceRow(choicesList, i, ""))
	end

	local leavePrompt = Instance.new("TextLabel")
	leavePrompt.Name = "LeavePrompt"
	leavePrompt.BackgroundTransparency = 1
	leavePrompt.AnchorPoint = Vector2.new(1, 1)
	leavePrompt.Position = UDim2.new(0.98, 0, 0.95, 0)
	leavePrompt.Size = UDim2.new(0, 160, 0, 22)
	leavePrompt.Font = DIALOGUE_FONT
	leavePrompt.TextSize = 16
	leavePrompt.TextXAlignment = Enum.TextXAlignment.Right
	leavePrompt.Text = "[Space] Leave"
	leavePrompt.Parent = panel
	applyCyanNeonGlow(leavePrompt, false)

	return {
		panel = panel,
		fadeOverlay = fadeOverlay,
		dialogueText = text,
		playerAvatar = playerAvatar,
		npcAvatar = npcAvatar,
		choiceRows = choiceRows,
	}
end

function DialogueUI.cancelAvatarTweens(avatar: AvatarRefs)
	if avatar.colorTween then
		avatar.colorTween:Cancel()
		avatar.colorTween = nil
	end
	if avatar.scaleTween then
		avatar.scaleTween:Cancel()
		avatar.scaleTween = nil
	end
end

function DialogueUI.setAvatarActive(avatar: AvatarRefs, active: boolean, isPlayer: boolean?)
	DialogueUI.cancelAvatarTweens(avatar)

	local targetColor = if active then ACTIVE_COLOR else INACTIVE_COLOR
	local targetScale = if active
		then (if isPlayer then PLAYER_ACTIVE_SCALE else ACTIVE_SCALE)
		else INACTIVE_SCALE

	avatar.colorTween = TweenService:Create(avatar.image, AVATAR_TWEEN_INFO, { ImageColor3 = targetColor })
	avatar.scaleTween = TweenService:Create(avatar.scale, AVATAR_TWEEN_INFO, { Scale = targetScale })
	local colorTween = avatar.colorTween
	local scaleTween = avatar.scaleTween
	if colorTween then
		colorTween:Play()
	end
	if scaleTween then
		scaleTween:Play()
	end
end

function DialogueUI.updateChoiceLabels(
	choiceRows: { ChoiceRow },
	choices: { { text: string, playerResponse: string? } },
	selectedIndex: number
): number
	local choiceCount = math.min(#choices, #choiceRows)
	for i, row in choiceRows do
		local choice = choices[i]
		if choice then
			row.frame.Visible = true
			row.numberLabel.Text = `{i}.`
			row.label.Text = choice.text
		else
			row.frame.Visible = false
		end
	end

	if selectedIndex > choiceCount then
		return choiceCount
	end
	return selectedIndex
end

function DialogueUI.updateSelectionHighlight(choiceRows: { ChoiceRow }, selectedIndex: number, choiceCount: number)
	for i, row in choiceRows do
		if row.glowTween then
			row.glowTween:Cancel()
			row.glowTween = nil
		end

		local isSelected = i == selectedIndex and row.frame.Visible
		local targetTransparency = if isSelected then 0.35 else 1
		local targetColor = if isSelected then COLORS.ChoiceGlowActive else COLORS.ChoiceGlow

		row.glowTween = TweenService:Create(row.glow, GLOW_TWEEN_INFO, {
			BackgroundTransparency = targetTransparency,
			BackgroundColor3 = targetColor,
		})
		local glowTween = row.glowTween
		if glowTween then
			glowTween:Play()
		end

		applyCyanNeonGlow(row.label, isSelected)
		applyCyanNeonGlow(row.numberLabel, isSelected)
	end
end

return DialogueUI
