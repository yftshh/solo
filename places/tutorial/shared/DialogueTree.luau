export type DialogueChoice = {
	Text: string,
	PlayerResponse: string,
	NextNode: string,
}

export type DialogueNode = {
	Speaker: string,
	Text: string,
	Choices: { DialogueChoice },
}

local DialogueTree: { [string]: DialogueNode } = {
	["Start"] = {
		Speaker = "NPC",
		Text = "Greetings, traveler. Dark omens surround the ancient temple. What brings you here?",
		Choices = {
			{
				Text = "Tell me about this place.",
				PlayerResponse = "This temple intrigues me. Tell me what happened here and why it fell to ruin.",
				NextNode = "AboutPlace",
			},
			{
				Text = "I am seeking the source of power.",
				PlayerResponse = "I did not come by chance. Somewhere in this temple lies a power I must find.",
				NextNode = "PowerSource",
			},
			{
				Text = "Just passing through.",
				PlayerResponse = "Forgive the intrusion. I am only passing through — I will not linger.",
				NextNode = "Exit",
			},
		},
	},
	["AboutPlace"] = {
		Speaker = "NPC",
		Text = "This was once a sacred sanctuary, now overridden by stone phantoms. We must cleanse them.",
		Choices = {
			{
				Text = "How do I break their defensive shields?",
				PlayerResponse = "Their shields held against my strikes. What must I do to break through their defenses?",
				NextNode = "ShieldMechanic",
			},
			{
				Text = "I am ready to fight them now.",
				PlayerResponse = "I have heard enough. Point me to the phantoms — I will end this myself.",
				NextNode = "Exit",
			},
		},
	},
	["PowerSource"] = {
		Speaker = "NPC",
		Text = "The power belongs to the Monarch, sealed deep within the vault room.",
		Choices = {
			{
				Text = "How can I unlock the seal?",
				PlayerResponse = "A seal upon the vault... Tell me what must be done to open it.",
				NextNode = "SealUnlock",
			},
			{
				Text = "I understand. Let me prepare.",
				PlayerResponse = "Then I will prepare myself before I descend into the vault.",
				NextNode = "Exit",
			},
		},
	},
	["ShieldMechanic"] = {
		Speaker = "NPC",
		Text = "Use your active class abilities! Regular strikes bounce off. Now, make your choice.",
		Choices = {
			{
				Text = "Enter the battlefield.",
				PlayerResponse = "Understood. I will use my abilities and face them on the battlefield.",
				NextNode = "Exit",
			},
		},
	},
	["SealUnlock"] = {
		Speaker = "NPC",
		Text = "You must defeat the Stone Commander holding the anchor keys. Go forth!",
		Choices = {
			{
				Text = "I will strike him down.",
				PlayerResponse = "The Stone Commander will fall. I will take the anchor keys and break the seal.",
				NextNode = "Exit",
			},
		},
	},
}

return {
	START_NODE = "Start",
	EXIT_NODE = "Exit",
	Tree = DialogueTree,
}
