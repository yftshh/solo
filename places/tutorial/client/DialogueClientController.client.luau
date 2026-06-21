--!strict



--[[

	DialogueClientController — cinematic dialogue UI with branching, typewriter text,

	screen fade, and keyboard/mouse navigation.

]]



local ContextActionService = game:GetService("ContextActionService")

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TweenService = game:GetService("TweenService")



local DialogueConfig = require(ReplicatedStorage.Shared.DialogueConfig)

local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

local DialogueState = require(ReplicatedStorage.ClientModules.DialogueState)

local DialogueUI = require(ReplicatedStorage.ClientModules.DialogueUI)



local RemoteEvents = ReplicatedStorage:WaitForChild("RemoteEvents")

local StartDialogue = RemoteEvents:WaitForChild("StartDialogue") :: RemoteEvent

local SubmitDialogueChoice = RemoteEvents:WaitForChild("SubmitDialogueChoice") :: RemoteEvent

local EndDialogue = RemoteEvents:WaitForChild("EndDialogue") :: RemoteEvent



type ChoicePayload = {

	text: string,

	playerResponse: string?,

}



type NodePayload = {

	text: string?,

	speaker: string?,

	choices: { ChoicePayload }?,

}



local localPlayer = Players.LocalPlayer

local playerGui = localPlayer:WaitForChild("PlayerGui")

local screenGui = playerGui:WaitForChild("DialogueUI") :: ScreenGui



local ui = DialogueUI.build(screenGui)

local avatarConstants = DialogueUI.getAvatarConstants()



local JUMP_BLOCK_ACTION = "DialogueBlockJump"

local DIALOGUE_INPUT_ACTION = "DialogueInput"

local INPUT_PRIORITY = 3000

local TYPEWRITER_DELAY = 0.03

local PLAYER_RESPONSE_READ_DELAY = DialogueConfig.PLAYER_RESPONSE_READ_DELAY



local isOpen = false

local isTypewriting = false

local awaitingServer = false

local isPlayerResponsePhase = false

local isWaitingPlayerResponseDelay = false

local pendingChoiceIndex: number? = nil

local currentChoices: { ChoicePayload } = {}

local selectedIndex = 1

local choiceCount = 0



local fadeTween: Tween? = nil

local typewriterThread: thread? = nil

local typewriterCompleteCallback: (() -> ())? = nil

local playerResponseDelayThread: thread? = nil

local gameHud: ScreenGui? = nil



local handleDialogueInput: (string, Enum.UserInputState, InputObject) -> Enum.ContextActionResult



local function getGameHud(): ScreenGui?

	if gameHud and gameHud.Parent then

		return gameHud

	end

	gameHud = playerGui:FindFirstChild("GameHUD") :: ScreenGui?

	return gameHud

end



local function setGameHudVisible(visible: boolean)

	local hud = getGameHud()

	if hud then

		hud.Enabled = visible

	end

end



local function cancelFadeTween()

	if fadeTween then

		fadeTween:Cancel()

		fadeTween = nil

	end

end



local function cancelTypewriter()

	isTypewriting = false

	typewriterCompleteCallback = nil

	if typewriterThread then

		task.cancel(typewriterThread)

		typewriterThread = nil

	end

end



local function cancelPlayerResponseDelay()

	isWaitingPlayerResponseDelay = false

	if playerResponseDelayThread then

		task.cancel(playerResponseDelayThread)

		playerResponseDelayThread = nil

	end

end



local function cancelAllAnimations()

	cancelTypewriter()

	cancelPlayerResponseDelay()

	cancelFadeTween()

	DialogueUI.cancelAvatarTweens(ui.playerAvatar)

	DialogueUI.cancelAvatarTweens(ui.npcAvatar)

	for _, row in ui.choiceRows do

		if row.glowTween then

			row.glowTween:Cancel()

			row.glowTween = nil

		end

	end

end



local function setBothAvatarsInactive()

	DialogueUI.setAvatarActive(ui.playerAvatar, false, true)

	DialogueUI.setAvatarActive(ui.npcAvatar, false, false)

end



local function applySpeaker(speaker: string)

	setBothAvatarsInactive()

	if speaker == "Player" then

		DialogueUI.setAvatarActive(ui.playerAvatar, true, true)

	else

		DialogueUI.setAvatarActive(ui.npcAvatar, true, false)

	end

end



local function hideChoices()

	choiceCount = 0

	currentChoices = {}

	selectedIndex = DialogueUI.updateChoiceLabels(ui.choiceRows, {}, selectedIndex)

	DialogueUI.updateSelectionHighlight(ui.choiceRows, selectedIndex, choiceCount)

end



local function updateSelectionHighlight()

	DialogueUI.updateSelectionHighlight(ui.choiceRows, selectedIndex, choiceCount)

end



local function setSelectedIndex(index: number)

	if choiceCount <= 0 then

		return

	end

	selectedIndex = math.clamp(index, 1, choiceCount)

	updateSelectionHighlight()

end



local function playTypewriter(text: string, onComplete: (() -> ())?)

	cancelTypewriter()

	typewriterCompleteCallback = onComplete

	ui.dialogueText.Text = text

	local graphemeCount = utf8.len(text)

	ui.dialogueText.MaxVisibleGraphemes = 0

	isTypewriting = true



	typewriterThread = task.spawn(function()

		for i = 1, graphemeCount do

			if not isTypewriting then

				return

			end

			ui.dialogueText.MaxVisibleGraphemes = i

			task.wait(TYPEWRITER_DELAY)

		end

		isTypewriting = false

		typewriterThread = nil



		local callback = typewriterCompleteCallback

		typewriterCompleteCallback = nil

		if callback then

			callback()

		end

	end)

end



local function skipTypewriter(): boolean

	if not isTypewriting then

		return false

	end

	isTypewriting = false

	if typewriterThread then

		task.cancel(typewriterThread)

		typewriterThread = nil

	end

	ui.dialogueText.MaxVisibleGraphemes = -1



	local callback = typewriterCompleteCallback

	typewriterCompleteCallback = nil

	if callback then

		callback()

	end

	return true

end



local function submitChoiceToServer(choiceIndex: number)

	awaitingServer = true

	isPlayerResponsePhase = false

	pendingChoiceIndex = nil

	DebugLog.client("Dialogue", `Submitting choice {choiceIndex}`)

	SubmitDialogueChoice:FireServer(choiceIndex)

end



local function finishPlayerResponse()

	if not pendingChoiceIndex or awaitingServer or isWaitingPlayerResponseDelay then

		return

	end



	local index = pendingChoiceIndex

	isWaitingPlayerResponseDelay = true



	playerResponseDelayThread = task.spawn(function()

		task.wait(PLAYER_RESPONSE_READ_DELAY)



		if not isOpen or not isPlayerResponsePhase or pendingChoiceIndex ~= index then

			isWaitingPlayerResponseDelay = false

			playerResponseDelayThread = nil

			return

		end



		isWaitingPlayerResponseDelay = false

		playerResponseDelayThread = nil

		hideChoices()

		submitChoiceToServer(index)

	end)

end



local function showPlayerResponse(responseText: string, choiceIndex: number)

	isPlayerResponsePhase = true

	pendingChoiceIndex = choiceIndex

	hideChoices()

	setBothAvatarsInactive()

	applySpeaker("Player")

	playTypewriter(responseText, finishPlayerResponse)

end



local function showNode(payload: NodePayload)

	awaitingServer = false

	isPlayerResponsePhase = false

	pendingChoiceIndex = nil

	selectedIndex = 1



	currentChoices = if payload.choices then payload.choices else {}

	choiceCount = #currentChoices

	selectedIndex = DialogueUI.updateChoiceLabels(ui.choiceRows, currentChoices, selectedIndex)

	updateSelectionHighlight()



	setBothAvatarsInactive()

	applySpeaker(if payload.speaker then payload.speaker else "NPC")

	playTypewriter(if payload.text then payload.text else "")

end



local function playOpenTransition(onMidpoint: () -> ())

	cancelFadeTween()

	ui.fadeOverlay.BackgroundTransparency = 1

	ui.panel.Visible = false



	local fadeIn = TweenService:Create(ui.fadeOverlay, avatarConstants.fadeTweenInfo, {

		BackgroundTransparency = 0,

	})

	fadeTween = fadeIn

	fadeIn:Play()

	fadeIn.Completed:Wait()



	if not isOpen then

		return

	end



	ui.panel.Visible = true

	onMidpoint()



	if not isOpen then

		return

	end



	local fadeOut = TweenService:Create(ui.fadeOverlay, avatarConstants.fadeTweenInfo, {

		BackgroundTransparency = 1,

	})

	fadeTween = fadeOut

	fadeOut:Play()

	fadeOut.Completed:Wait()

	fadeTween = nil

end



local function disconnectInput()

	ContextActionService:UnbindAction(JUMP_BLOCK_ACTION)

	ContextActionService:UnbindAction(DIALOGUE_INPUT_ACTION)

end



local function bindDialogueInput()

	ContextActionService:BindActionAtPriority(

		JUMP_BLOCK_ACTION,

		function()

			return Enum.ContextActionResult.Sink

		end,

		false,

		INPUT_PRIORITY,

		Enum.PlayerActions.CharacterJump

	)



	ContextActionService:BindActionAtPriority(

		DIALOGUE_INPUT_ACTION,

		handleDialogueInput,

		false,

		INPUT_PRIORITY + 1,

		Enum.KeyCode.One,

		Enum.KeyCode.Two,

		Enum.KeyCode.Three,

		Enum.KeyCode.KeypadOne,

		Enum.KeyCode.KeypadTwo,

		Enum.KeyCode.KeypadThree,

		Enum.KeyCode.Space,

		Enum.KeyCode.Up,

		Enum.KeyCode.Down,

		Enum.KeyCode.W,

		Enum.KeyCode.S

	)

end



local function confirmSelectedChoice()

	if not isOpen or choiceCount <= 0 or awaitingServer or isTypewriting or isPlayerResponsePhase then

		return

	end



	local choice = currentChoices[selectedIndex]

	if choice and choice.playerResponse and choice.playerResponse ~= "" then

		showPlayerResponse(choice.playerResponse, selectedIndex)

		return

	end



	submitChoiceToServer(selectedIndex)

end



local function skipDialogue()

	if not isOpen or awaitingServer then

		return

	end



	DebugLog.client("Dialogue", "Leaving dialogue")

	EndDialogue:FireServer()

end



function handleDialogueInput(_actionName: string, inputState: Enum.UserInputState, inputObject: InputObject)

	if not isOpen or awaitingServer then

		return Enum.ContextActionResult.Pass

	end



	if inputState ~= Enum.UserInputState.Begin then

		return Enum.ContextActionResult.Sink

	end



	local key = inputObject.KeyCode



	if isPlayerResponsePhase then

		if isTypewriting then

			skipTypewriter()

		else

			finishPlayerResponse()

		end

		return Enum.ContextActionResult.Sink

	end



	if isTypewriting then

		skipTypewriter()

		if key == Enum.KeyCode.Space then

			return Enum.ContextActionResult.Sink

		end

		if key == Enum.KeyCode.One or key == Enum.KeyCode.KeypadOne then

			setSelectedIndex(1)

			confirmSelectedChoice()

		elseif key == Enum.KeyCode.Two or key == Enum.KeyCode.KeypadTwo then

			setSelectedIndex(2)

			confirmSelectedChoice()

		elseif key == Enum.KeyCode.Three or key == Enum.KeyCode.KeypadThree then

			setSelectedIndex(3)

			confirmSelectedChoice()

		end

		return Enum.ContextActionResult.Sink

	end



	if key == Enum.KeyCode.Up or key == Enum.KeyCode.W then

		setSelectedIndex(selectedIndex - 1)

	elseif key == Enum.KeyCode.Down or key == Enum.KeyCode.S then

		setSelectedIndex(selectedIndex + 1)

	elseif key == Enum.KeyCode.One or key == Enum.KeyCode.KeypadOne then

		setSelectedIndex(1)

		confirmSelectedChoice()

	elseif key == Enum.KeyCode.Two or key == Enum.KeyCode.KeypadTwo then

		setSelectedIndex(2)

		confirmSelectedChoice()

	elseif key == Enum.KeyCode.Three or key == Enum.KeyCode.KeypadThree then

		setSelectedIndex(3)

		confirmSelectedChoice()

	elseif key == Enum.KeyCode.Space then

		skipDialogue()

	end



	return Enum.ContextActionResult.Sink

end



local function closeDialogue()

	if not isOpen then

		return

	end



	isOpen = false

	awaitingServer = false

	isPlayerResponsePhase = false

	isWaitingPlayerResponseDelay = false

	pendingChoiceIndex = nil

	currentChoices = {}

	disconnectInput()

	cancelAllAnimations()

	DialogueState.setActive(false)

	setGameHudVisible(true)

	ui.panel.Visible = false

	ui.fadeOverlay.BackgroundTransparency = 1

	screenGui.Enabled = false

end



local function beginDialogue(payload: NodePayload)

	if isOpen then

		return

	end



	isOpen = true

	screenGui.Enabled = true

	setGameHudVisible(false)

	DialogueState.setActive(true)

	bindDialogueInput()



	task.spawn(function()

		playOpenTransition(function()

			showNode(payload)

		end)

	end)

end



local function advanceDialogue(payload: NodePayload)

	if not isOpen then

		return

	end

	showNode(payload)

end



local function loadPlayerThumbnail()

	task.spawn(function()

		local success, thumbnail = pcall(function()

			return Players:GetUserThumbnailAsync(

				localPlayer.UserId,

				Enum.ThumbnailType.AvatarBust,

				Enum.ThumbnailSize.Size352x352

			)

		end)



		if success and thumbnail then

			ui.playerAvatar.image.Image = thumbnail

		end

	end)

end



local function loadNpcThumbnail()

	ui.npcAvatar.image.Image =

		`rbxthumb://type=Asset&id={DialogueConfig.NPC_MODEL_ASSET_ID}&w=420&h=420`

end



loadPlayerThumbnail()

loadNpcThumbnail()



for i, row in ui.choiceRows do

	row.button.MouseButton1Click:Connect(function()

		if not isOpen or awaitingServer then

			return

		end

		if isPlayerResponsePhase then

			if isTypewriting then

				skipTypewriter()

			else

				finishPlayerResponse()

			end

			return

		end

		if isTypewriting then

			skipTypewriter()

			return

		end

		setSelectedIndex(i)

		confirmSelectedChoice()

	end)

end



StartDialogue.OnClientEvent:Connect(function(payload: any)

	if typeof(payload) ~= "table" then

		if isOpen then

			advanceDialogue({ text = "", speaker = "NPC", choices = {} })

		else

			beginDialogue({ text = "", speaker = "NPC", choices = {} })

		end

		return

	end



	local typedPayload = payload :: NodePayload

	if isOpen then

		advanceDialogue(typedPayload)

	else

		beginDialogue(typedPayload)

	end

end)



EndDialogue.OnClientEvent:Connect(function()

	closeDialogue()

end)



DebugLog.client("Init", "DialogueClientController ready")


