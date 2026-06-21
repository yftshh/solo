local CombatManager = require(script.Parent.CombatManager)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DebugLog = require(ReplicatedStorage.Shared.DebugLog)

DebugLog.server("Init", "CombatManagerInit running")
CombatManager.init()
DebugLog.server("Init", "CombatManagerInit done")
