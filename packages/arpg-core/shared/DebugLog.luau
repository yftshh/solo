local DebugLog = {}

DebugLog.ENABLED = true

local function formatMessage(side: string, tag: string, message: string): string
	return `[ARPG][{side}/{tag}] {message}`
end

function DebugLog.client(tag: string, message: string)
	if DebugLog.ENABLED then
		print(formatMessage("Client", tag, message))
	end
end

function DebugLog.server(tag: string, message: string)
	if DebugLog.ENABLED then
		print(formatMessage("Server", tag, message))
	end
end

function DebugLog.clientWarn(tag: string, message: string)
	warn(formatMessage("Client", tag, message))
end

function DebugLog.serverWarn(tag: string, message: string)
	warn(formatMessage("Server", tag, message))
end

return DebugLog
