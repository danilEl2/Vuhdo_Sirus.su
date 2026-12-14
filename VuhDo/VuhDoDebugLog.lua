-- Work log for VuhDo. Off by default.
-- 3.3.5 cannot write arbitrary files; lines live in SavedVariables
-- VUHDO_DEBUG_LOG / VUHDO_DEBUG_LOG_ENABLED and hit disk on /reload or logout.
-- Do not call VUHDO_debugLog from per-tick paths (health, aura, absorb refresh).

local MAX_LINES = 400;
local MAX_CHARS = 240;
local MAX_ERROR_CHARS = 800;

local sEnabled = false;
local sReady = false;
local sSuspend = false;
local sErrorHooked = false;

local tostring = tostring;
local type = type;
local date = date;
local pcall = pcall;
local strsub = strsub;
local strlen = strlen;
local strtrim = strtrim;
local strlower = strlower;
local format = string.format;
local gsub = string.gsub;
local tinsert = table.insert;
local tremove = table.remove;
local wipe = wipe;
local UnitName = UnitName;

local function VUHDO_debugLogEnsure()
	if (type(VUHDO_DEBUG_LOG) ~= "table") then
		VUHDO_DEBUG_LOG = { };
	end
	return VUHDO_DEBUG_LOG;
end

local function VUHDO_debugLogTrim(aLog)
	local tCount = #aLog;
	if (tCount <= MAX_LINES) then
		return;
	end

	local tDrop = tCount - MAX_LINES;
	local tIndex;
	for tIndex = 1, MAX_LINES do
		aLog[tIndex] = aLog[tIndex + tDrop];
	end
	for tIndex = MAX_LINES + 1, tCount do
		aLog[tIndex] = nil;
	end
end

local function VUHDO_debugLogSanitize(aText, aMaxChars)
	aText = tostring(aText or "");
	aText = gsub(aText, "|c%x%x%x%x%x%x%x%x", "");
	aText = gsub(aText, "|r", "");
	aText = gsub(aText, "|n", " ");
	aText = gsub(aText, "|", "/");
	aText = gsub(aText, "[\r\n]", " ");
	if (strlen(aText) > aMaxChars) then
		aText = strsub(aText, 1, aMaxChars) .. "...";
	end
	return aText;
end

local function VUHDO_debugLogPlayerName()
	local tName, tRealm = UnitName("player");
	if (tName == nil or tName == "") then
		tName = "?";
	end
	if (tRealm ~= nil and tRealm ~= "") then
		tName = tName .. "-" .. tRealm;
	end
	return tName;
end

function VUHDO_debugLogIsEnabled()
	return sEnabled;
end

function VUHDO_debugLog(aCategory, aMessage)
	if (not sEnabled or not sReady or sSuspend) then
		return;
	end

	local tLog = VUHDO_debugLogEnsure();
	local tMax = MAX_CHARS;
	if (aCategory == "error") then
		tMax = MAX_ERROR_CHARS;
	end

	local tStamp = date("%Y-%m-%d %H:%M:%S") or "?";
	local tLine = tStamp
		.. " | " .. VUHDO_debugLogSanitize(VUHDO_debugLogPlayerName(), 60)
		.. " | " .. VUHDO_debugLogSanitize(aCategory, 24)
		.. " | " .. VUHDO_debugLogSanitize(aMessage, tMax);

	if (#tLog >= MAX_LINES) then
		tremove(tLog, 1);
	end
	tinsert(tLog, tLine);
end

local function VUHDO_debugLogInstallErrorHook()
	if (sErrorHooked) then
		return;
	end
	if (type(geterrorhandler) ~= "function" or type(seterrorhandler) ~= "function") then
		return;
	end

	local tPrev = geterrorhandler();
	local tOk = pcall(seterrorhandler, function(aMsg)
		if (sEnabled and sReady) then
			pcall(VUHDO_debugLog, "error", aMsg);
		end
		if (type(tPrev) == "function") then
			return tPrev(aMsg);
		end
	end);

	if (tOk) then
		sErrorHooked = true;
	end
end

function VUHDO_debugLogRestore()
	local tLog = VUHDO_debugLogEnsure();
	VUHDO_debugLogTrim(tLog);
	sEnabled = (VUHDO_DEBUG_LOG_ENABLED == true or VUHDO_DEBUG_LOG_ENABLED == 1);
	sReady = true;
	VUHDO_debugLogInstallErrorHook();
end

function VUHDO_debugLogSetEnabled(aEnabled)
	aEnabled = (aEnabled == true);
	if (aEnabled == sEnabled) then
		return sEnabled;
	end

	if (sEnabled and (not aEnabled)) then
		VUHDO_debugLog("log", "disabled");
	end

	sEnabled = aEnabled;
	VUHDO_DEBUG_LOG_ENABLED = aEnabled;

	if (aEnabled) then
		VUHDO_debugLogEnsure();
		VUHDO_debugLog("log", "enabled v" .. tostring(VUHDO_VERSION or "?"));
	end

	return sEnabled;
end

function VUHDO_debugLogClear()
	local tLog = VUHDO_debugLogEnsure();
	if (wipe ~= nil) then
		wipe(tLog);
	else
		local tIndex;
		for tIndex = #tLog, 1, -1 do
			tLog[tIndex] = nil;
		end
	end
end

function VUHDO_debugLogCount()
	if (type(VUHDO_DEBUG_LOG) ~= "table") then
		return 0;
	end
	return #VUHDO_DEBUG_LOG;
end

function VUHDO_debugLogPrint(aCount)
	aCount = tonumber(aCount) or 30;
	if (aCount < 1) then
		aCount = 1;
	elseif (aCount > 100) then
		aCount = 100;
	end

	local tLog = VUHDO_DEBUG_LOG;
	if (type(tLog) ~= "table" or #tLog == 0) then
		return 0;
	end

	local tStart = #tLog - aCount + 1;
	if (tStart < 1) then
		tStart = 1;
	end

	local tHeader = format(VUHDO_I18N_DEBUG_LOG_HEADER or "Last log lines (%d):", #tLog - tStart + 1);
	DEFAULT_CHAT_FRAME:AddMessage("|cffffe566{VuhDo}|r " .. tHeader, 1, 0.7, 0.2);

	local tIndex;
	local tPrinted = 0;
	for tIndex = tStart, #tLog do
		DEFAULT_CHAT_FRAME:AddMessage("|cffffe566{VuhDo log}|r " .. tostring(tLog[tIndex] or ""), 1, 0.7, 0.2);
		tPrinted = tPrinted + 1;
	end
	return tPrinted;
end

function VUHDO_debugLogSlash(aSub, aArg)
	local tCmd = "";
	if (aSub ~= nil) then
		tCmd = strlower(strtrim(tostring(aSub)));
	end

	if (tCmd == "" or tCmd == "toggle") then
		if (VUHDO_debugLogSetEnabled(not sEnabled)) then
			VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_ON);
		else
			VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_OFF);
		end
	elseif (tCmd == "on" or tCmd == "1" or tCmd == "enable") then
		VUHDO_debugLogSetEnabled(true);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_ON);
	elseif (tCmd == "off" or tCmd == "0" or tCmd == "disable") then
		VUHDO_debugLogSetEnabled(false);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_OFF);
	elseif (tCmd == "clear" or tCmd == "reset") then
		sSuspend = true;
		VUHDO_debugLogClear();
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_CLEARED);
		sSuspend = false;
	elseif (tCmd == "print" or tCmd == "show" or tCmd == "dump") then
		if (VUHDO_debugLogPrint(aArg) == 0) then
			VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_EMPTY);
		end
	elseif (tCmd == "status") then
		local tState = VUHDO_I18N_DEBUG_LOG_STATE_OFF;
		if (sEnabled) then
			tState = VUHDO_I18N_DEBUG_LOG_STATE_ON;
		end
		VUHDO_Msg(format(VUHDO_I18N_DEBUG_LOG_STATUS, tState, VUHDO_debugLogCount()));
	else
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_USAGE, 1, 0.4, 0.4);
	end
end
