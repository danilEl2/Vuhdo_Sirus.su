-- Work log for VuhDo. Off by default.
-- 3.3.5 cannot write arbitrary files; lines live in SavedVariables
-- VUHDO_DEBUG_LOG / VUHDO_DEBUG_LOG_MODE and hit disk on /reload or logout.
-- Modes:
--   0 off
--   1 normal  — lifecycle / cmd / msg / errors (400)
--   2 full    — every OnEvent plus normal (2000)
--   3 absorb  — session banner + absorb/layout decisions (2000)
--   4 trace   — absorb plus a short event whitelist (22500)
-- Decision lines are deltas, not ticks:
--   t=<GetTime> d=<ms since baseline> cat=<enum> key=value
-- Session lines (cat=session) are kept when the ring overwrites them.
-- Do not call VUHDO_debugLog from per-tick paths. Decision helpers no-op
-- unless absorb/trace is on, and they format a string only on a real change.

local MODE_OFF = 0;
local MODE_NORMAL = 1;
local MODE_FULL = 2;
local MODE_ABSORB = 3;
local MODE_TRACE = 4;

local MAX_LINES_NORMAL = 400;
local MAX_LINES_ABSORB = 2000;
local MAX_LINES_FULL = 2000;
local MAX_LINES_TRACE = 22500;
local MAX_CHARS = 240;
local MAX_ERROR_CHARS = 800;
local MAX_EVENT_CHARS = 280;
local MAX_DECISION_CHARS = 480;
local MAX_PINNED = 12;

local sMode = MODE_OFF;
local sReady = false;
local sSuspend = false;
local sErrorHooked = false;
local sSessionReady = false;
local sAbsorbEventNoted = false;
local sT0 = nil;

local sData = { };
local sNext = 1;
local sCount = 0;
local sCap = MAX_LINES_NORMAL;
local sPinned = { };
local sLayout = { };
local sTtlSeen = { };

VUHDO_DEBUG_DECISION = false;
VUHDO_DEBUG_TRACE = false;

local tostring = tostring;
local type = type;
local date = date;
local pcall = pcall;
local strsub = strsub;
local strlen = strlen;
local strtrim = strtrim;
local strlower = strlower;
local strfind = strfind;
local format = string.format;
local gsub = string.gsub;
local pairs = pairs;
local floor = math.floor;
local tinsert = table.insert;
local tremove = table.remove;
local wipe = wipe;
local GetTime = GetTime;
local UnitName = UnitName;
local UnitGUID = UnitGUID;

local TRACE_EVENT = {
	["UNIT_ABSORB_AMOUNT_CHANGED"] = true,
	["UNIT_HEAL_ABSORB_AMOUNT_CHANGED"] = true,
	["UNIT_MAXHEALTH"] = true,
	["UNIT_PET"] = true,
	["RAID_ROSTER_UPDATE"] = true,
	["PARTY_MEMBERS_CHANGED"] = true,
};

-- Same unit event for partyN and raidN lands within one frame. 50 ms keeps
-- both ticks if health actually changes twice, and drops the alias copy.
local DUPLICATE_WINDOW = 0.05;
local sStampSecond;
local sStampOrigin;
local sSeenUnit = { };
local sSeenInserts = 0;

local function VUHDO_debugLogMaxLines()
	if (sMode == MODE_TRACE) then
		return MAX_LINES_TRACE;
	elseif (sMode == MODE_ABSORB) then
		return MAX_LINES_ABSORB;
	elseif (sMode == MODE_FULL) then
		return MAX_LINES_FULL;
	end
	return MAX_LINES_NORMAL;
end

local function VUHDO_debugLogEnsure()
	if (type(VUHDO_DEBUG_LOG) ~= "table") then
		VUHDO_DEBUG_LOG = { };
	end
	return VUHDO_DEBUG_LOG;
end

local function VUHDO_debugLogSanitize(aText, aMaxChars)
	aText = tostring(aText or "");
	aText = gsub(aText, "|c%x%x%x%x%x%x%x%x", "");
	aText = gsub(aText, "|r", "");
	aText = gsub(aText, "|n", " ");
	aText = gsub(aText, "|", "/");
	aText = gsub(aText, "[\r\n]", " ");
	aText = gsub(aText, "[%z\001-\031]", "?");
	if (strlen(aText) > aMaxChars) then
		aText = strsub(aText, 1, aMaxChars) .. "...";
	end
	return aText;
end

local function VUHDO_debugLogToken(aText, aMaxChars)
	aText = VUHDO_debugLogSanitize(aText, aMaxChars or 48);
	aText = gsub(aText, "%s+", "_");
	if (aText == "") then
		return "?";
	end
	return aText;
end

-- 3.3.5 date() has no sub-second field. Milliseconds are the offset from the
-- first line of this wall-clock second, so order inside the second stays stable.
local function VUHDO_debugLogStamp()
	local tWall = date("%Y-%m-%d %H:%M:%S") or "?";
	if (GetTime == nil) then
		return tWall;
	end

	local tNow = GetTime();
	if (type(tNow) ~= "number") then
		return tWall;
	end

	if (tWall ~= sStampSecond or sStampOrigin == nil) then
		sStampSecond = tWall;
		sStampOrigin = tNow;
	end

	local tMs = floor((tNow - sStampOrigin) * 1000);
	if (tMs < 0) then
		tMs = 0;
	elseif (tMs > 999) then
		tMs = 999;
	end
	return format("%s.%03d", tWall, tMs);
end

local function VUHDO_debugLogPruneSeen(aNow)
	local tKey, tWhen;
	for tKey, tWhen in pairs(sSeenUnit) do
		if ((aNow - tWhen) >= DUPLICATE_WINDOW) then
			sSeenUnit[tKey] = nil;
		end
	end
	sSeenInserts = 0;
end

-- True when this UNIT_* line is the party/player alias of a raid token
-- already written a moment ago (or the raid token after the alias).
local function VUHDO_debugLogIsDuplicateUnit(anEvent, aUnit)
	if (type(anEvent) ~= "string" or strsub(anEvent, 1, 5) ~= "UNIT_") then
		return false;
	end
	if (type(aUnit) ~= "string" or aUnit == "" or UnitGUID == nil or GetTime == nil) then
		return false;
	end

	local tGuid = UnitGUID(aUnit);
	if (tGuid == nil or tGuid == "") then
		return false;
	end

	local tNow = GetTime();
	local tKey = anEvent .. "\t" .. tGuid;
	local tPrev = sSeenUnit[tKey];
	if (tPrev ~= nil and (tNow - tPrev) < DUPLICATE_WINDOW) then
		return true;
	end

	sSeenUnit[tKey] = tNow;
	sSeenInserts = sSeenInserts + 1;
	if (sSeenInserts >= 40) then
		VUHDO_debugLogPruneSeen(tNow);
	end
	return false;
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

local function VUHDO_debugLogArgText(anArg)
	if (anArg == nil or anArg == "") then
		return nil;
	end
	local tType = type(anArg);
	if (tType == "string" or tType == "number" or tType == "boolean") then
		return tostring(anArg);
	end
	return "<" .. tType .. ">";
end

local function VUHDO_debugLogModeToken(aMode)
	if (aMode == MODE_TRACE) then
		return "trace";
	elseif (aMode == MODE_ABSORB) then
		return "absorb";
	elseif (aMode == MODE_FULL) then
		return "full";
	elseif (aMode == MODE_NORMAL) then
		return "normal";
	end
	return "off";
end

local function VUHDO_debugLogModeName(aMode)
	if (aMode == MODE_TRACE) then
		return VUHDO_I18N_DEBUG_LOG_STATE_TRACE or "trace";
	elseif (aMode == MODE_ABSORB) then
		return VUHDO_I18N_DEBUG_LOG_STATE_ABSORB or "absorb";
	elseif (aMode == MODE_FULL) then
		return VUHDO_I18N_DEBUG_LOG_STATE_FULL or "full";
	elseif (aMode == MODE_NORMAL) then
		return VUHDO_I18N_DEBUG_LOG_STATE_ON or "on";
	end
	return VUHDO_I18N_DEBUG_LOG_STATE_OFF or "off";
end

local function VUHDO_debugLogParseMode(aValue)
	if (aValue == 4 or aValue == "4" or aValue == "trace" or aValue == "dev") then
		return MODE_TRACE;
	end
	if (aValue == 3 or aValue == "3" or aValue == "absorb" or aValue == "shield") then
		return MODE_ABSORB;
	end
	if (aValue == true or aValue == 1 or aValue == "1" or aValue == "on" or aValue == "normal") then
		return MODE_NORMAL;
	end
	if (aValue == 2 or aValue == "2" or aValue == "full" or aValue == "all" or aValue == "events") then
		return MODE_FULL;
	end
	return MODE_OFF;
end

local function VUHDO_debugLogNow()
	if (GetTime == nil) then
		return 0;
	end
	local tNow = GetTime();
	if (type(tNow) ~= "number") then
		return 0;
	end
	return tNow;
end

local function ringAt(aIndex)
	if (sCount < sCap) then
		return sData[aIndex];
	end
	local tIdx = sNext + aIndex - 1;
	if (tIdx > sCap) then
		tIdx = tIdx - sCap;
	end
	return sData[tIdx];
end

local function VUHDO_debugLogIsSessionLine(aLine)
	if (type(aLine) ~= "string") then
		return false;
	end
	local tAt = strfind(aLine, " cat=session", 1, true);
	if (tAt == nil) then
		return false;
	end
	local tNext = strsub(aLine, tAt + 12, tAt + 12);
	return tNext == "" or tNext == " ";
end

local function VUHDO_debugLogPin(aLine)
	if (not VUHDO_debugLogIsSessionLine(aLine)) then
		return;
	end
	local tIndex;
	for tIndex = 1, #sPinned do
		if (sPinned[tIndex] == aLine) then
			return;
		end
	end
	if (#sPinned >= MAX_PINNED) then
		tremove(sPinned, 1);
	end
	tinsert(sPinned, aLine);
end

local function ringPush(aLine)
	if (aLine == nil or sCap < 1) then
		return;
	end
	if (sCount >= sCap) then
		VUHDO_debugLogPin(sData[sNext]);
	end
	sData[sNext] = aLine;
	sNext = sNext + 1;
	if (sNext > sCap) then
		sNext = 1;
	end
	if (sCount < sCap) then
		sCount = sCount + 1;
	end
end

local function ringToList()
	local tList = { };
	local tIndex;
	for tIndex = 1, sCount do
		tList[tIndex] = ringAt(tIndex);
	end
	return tList;
end

local function ringLoad(aList, aCap)
	sData = { };
	sNext = 1;
	sCount = 0;
	sCap = aCap;
	if (sCap < 1) then
		sCap = 1;
	end
	local tCount = #aList;
	local tStart = 1;
	if (tCount > sCap) then
		tStart = tCount - sCap + 1;
	end
	local tIndex;
	for tIndex = 1, tStart - 1 do
		VUHDO_debugLogPin(aList[tIndex]);
	end
	for tIndex = tStart, tCount do
		ringPush(aList[tIndex]);
	end
end

local function ringEnsureCap(aCap)
	if (aCap < 1) then
		aCap = 1;
	end
	if (aCap == sCap) then
		return;
	end
	ringLoad(ringToList(), aCap);
end

local function VUHDO_debugLogLineCount()
	return #sPinned + sCount;
end

local function VUHDO_debugLogLineAt(aIndex)
	local tPinned = #sPinned;
	if (aIndex <= tPinned) then
		return sPinned[aIndex];
	end
	return ringAt(aIndex - tPinned);
end

function VUHDO_debugLogCompact()
	if (not sReady) then
		return;
	end
	local tOut = { };
	local tIndex;
	local tPinned = #sPinned;
	for tIndex = 1, tPinned do
		tOut[tIndex] = sPinned[tIndex];
	end
	for tIndex = 1, sCount do
		tOut[tPinned + tIndex] = ringAt(tIndex);
	end
	VUHDO_DEBUG_LOG = tOut;
end

function VUHDO_debugLogResetUnits()
	if (wipe ~= nil) then
		wipe(sLayout);
		wipe(sTtlSeen);
	else
		sLayout = { };
		sTtlSeen = { };
	end
	if (VUHDO_absorbDebugReset ~= nil) then
		VUHDO_absorbDebugReset();
	end
end

local function VUHDO_debugLogResetSamples()
	VUHDO_debugLogResetUnits();
	sAbsorbEventNoted = false;
end

function VUHDO_debugLogIsEnabled()
	return sMode > MODE_OFF;
end

function VUHDO_debugLogIsFull()
	return sMode == MODE_FULL;
end

function VUHDO_debugLogIsDecision()
	return sMode == MODE_ABSORB or sMode == MODE_TRACE;
end

function VUHDO_debugLogGetMode()
	return sMode;
end

function VUHDO_debugLogDecision(aCat, aTail)
	if ((sMode ~= MODE_ABSORB and sMode ~= MODE_TRACE) or not sReady or sSuspend) then
		return;
	end
	if (type(aCat) ~= "string" or aCat == "") then
		return;
	end

	local tNow = VUHDO_debugLogNow();
	if (sT0 == nil) then
		sT0 = tNow;
	end
	local tDelta = floor((tNow - sT0) * 1000);
	if (tDelta < 0) then
		tDelta = 0;
	end

	local tMax = MAX_DECISION_CHARS;
	if (aCat == "error") then
		tMax = MAX_ERROR_CHARS;
	end

	local tLine = format("t=%.2f d=%d cat=%s", tNow, tDelta, aCat);
	if (aTail ~= nil and aTail ~= "") then
		tLine = tLine .. " " .. VUHDO_debugLogSanitize(aTail, tMax);
	end
	ringPush(tLine);
end

function VUHDO_debugLogWriteSession()
	if ((sMode ~= MODE_ABSORB and sMode ~= MODE_TRACE) or not sReady or sSuspend) then
		return;
	end

	sAbsorbEventNoted = false;

	local tNow = VUHDO_debugLogNow();
	if (sT0 == nil) then
		sT0 = tNow;
	end

	local tWall = "?";
	if (date ~= nil) then
		tWall = date("%Y-%m-%dT%H:%M:%S") or "?";
	end

	local tVersion = VUHDO_VERSION or "?";
	if (tVersion == "?" and GetAddOnMetadata ~= nil) then
		tVersion = GetAddOnMetadata("VuhDo", "Version") or "?";
	end

	local tToc = "?";
	if (GetBuildInfo ~= nil) then
		local _, _, _, tTocNum = GetBuildInfo();
		if (tTocNum ~= nil) then
			tToc = tostring(tTocNum);
		end
	end

	local tClass = VUHDO_PLAYER_CLASS or "?";
	local tNative = (VUHDO_IS_NATIVE_ABSORBS and 1) or 0;
	local tHealNative = (VUHDO_IS_NATIVE_HEAL_ABSORBS and 1) or 0;
	local tHasEvent = (VUHDO_HAS_ABSORB_EVENT and 1) or 0;
	local tShow = 0;
	local tHealOpt = 0;
	local tTtl = 3000;
	local tProfile = "?";
	local tDemo = 0;

	if (VUHDO_CONFIG ~= nil) then
		if (VUHDO_CONFIG["SHOW_ABSORBS"] ~= false) then
			tShow = 1;
		end
		if (VUHDO_CONFIG["ABSORB_SHOW_HEAL_ABSORB"]) then
			tHealOpt = 1;
		end
		if (VUHDO_CONFIG["CURRENT_PROFILE"] ~= nil and VUHDO_CONFIG["CURRENT_PROFILE"] ~= "") then
			tProfile = VUHDO_CONFIG["CURRENT_PROFILE"];
		end
		if (VUHDO_getAbsorbPollIntervalMs ~= nil) then
			tTtl = VUHDO_getAbsorbPollIntervalMs();
		elseif (VUHDO_CONFIG["ABSORB_REFRESH_MS"] ~= nil) then
			tTtl = VUHDO_CONFIG["ABSORB_REFRESH_MS"];
		end
	end

	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		tDemo = 1;
	end

	local tRaid = 0;
	local tParty = 0;
	if (GetNumRaidMembers ~= nil) then
		tRaid = GetNumRaidMembers() or 0;
	end
	if (GetNumPartyMembers ~= nil) then
		tParty = GetNumPartyMembers() or 0;
	end
	local tMembers = tRaid;
	if (tMembers == 0 and tParty > 0) then
		tMembers = tParty + 1;
	elseif (tMembers == 0) then
		tMembers = 1;
	end

	local tZone = "?";
	if (GetRealZoneText ~= nil) then
		tZone = GetRealZoneText() or tZone;
	end
	if ((tZone == nil or tZone == "?" or tZone == "") and GetZoneText ~= nil) then
		tZone = GetZoneText() or "?";
	end

	local tTail = format(
		"wall=%s player=%s v=%s toc=%s class=%s native=%d healNative=%d hasEvent=%d profile=%s show=%d ttlMs=%d healAbs=%d members=%d zone=%s demo=%d mode=%s",
		VUHDO_debugLogToken(tWall, 32),
		VUHDO_debugLogToken(VUHDO_debugLogPlayerName(), 60),
		VUHDO_debugLogToken(tVersion, 24),
		VUHDO_debugLogToken(tToc, 16),
		VUHDO_debugLogToken(tClass, 24),
		tNative, tHealNative, tHasEvent,
		VUHDO_debugLogToken(tProfile, 48),
		tShow, tonumber(tTtl) or 0, tHealOpt, tMembers,
		VUHDO_debugLogToken(tZone, 48),
		tDemo,
		VUHDO_debugLogModeToken(sMode));

	VUHDO_debugLogDecision("session", tTail);
	sSessionReady = true;
	if (tHasEvent == 1) then
		sAbsorbEventNoted = true;
	end
end

function VUHDO_debugLogNoteAbsorbEvent()
	if (not sSessionReady or sAbsorbEventNoted or (sMode ~= MODE_ABSORB and sMode ~= MODE_TRACE)) then
		return;
	end
	sAbsorbEventNoted = true;
	VUHDO_debugLogDecision("session", "hasEvent=1");
end

function VUHDO_debugLogLayout(aUnit, aLayout, aHealth, aMax, aInc, aRight)
	if ((sMode ~= MODE_ABSORB and sMode ~= MODE_TRACE) or aUnit == nil or aLayout == nil) then
		return;
	end

	local tAbs = floor(aLayout["amountAbs"] or 0);
	local tHeal = floor(aLayout["amountHealAbs"] or 0);
	local tWidth10 = floor(((aLayout["absorbWidthPct"] or 0) * 10) + 0.5);
	local tOver = (aLayout["hasOverAbsorb"] and 1) or 0;
	local tFull = (aLayout["isHealthFull"] and 1) or 0;
	local tRight = 0;
	if (aRight == 1 or aRight == true) then
		tRight = 1;
	end
	local tIncBucket = 0;
	if (aMax ~= nil and aMax > 0) then
		tIncBucket = floor(((aInc or 0) * 20) / aMax);
	end

	local tPrev = sLayout[aUnit];
	if (tPrev == nil) then
		tPrev = { 0, 0, 0, 0, 0, 0, 0 };
		sLayout[aUnit] = tPrev;
	end
	if (tAbs == 0 and tHeal == 0 and tPrev[1] == 0 and tPrev[2] == 0) then
		return;
	end
	if (tPrev[1] == tAbs and tPrev[2] == tHeal and tPrev[3] == tWidth10
			and tPrev[4] == tOver and tPrev[5] == tFull and tPrev[6] == tRight
			and tPrev[7] == tIncBucket) then
		return;
	end

	tPrev[1] = tAbs;
	tPrev[2] = tHeal;
	tPrev[3] = tWidth10;
	tPrev[4] = tOver;
	tPrev[5] = tFull;
	tPrev[6] = tRight;
	tPrev[7] = tIncBucket;

	local tMsg = format(
		"unit=%s hp=%d max=%d abs=%d healAbs=%d inc=%d start=%.1f end=%.1f width=%.1f over=%d full=%d right=%d",
		aUnit,
		floor(aHealth or 0),
		floor(aMax or 0),
		tAbs,
		tHeal,
		floor(aInc or 0),
		aLayout["absorbStartPct"] or 0,
		aLayout["absorbEndPct"] or 0,
		aLayout["absorbWidthPct"] or 0,
		tOver,
		tFull,
		tRight);
	if (tHeal > 0) then
		tMsg = tMsg .. format(" h0=%.1f h1=%.1f", aLayout["healAbsorbStartPct"] or 0, aLayout["healAbsorbEndPct"] or 0);
	end
	VUHDO_debugLogDecision("layout", tMsg);
end

function VUHDO_debugLogAbsorbTtl(aUnit, aCached, aAge)
	if ((sMode ~= MODE_ABSORB and sMode ~= MODE_TRACE) or aUnit == nil or sTtlSeen[aUnit]) then
		return;
	end
	sTtlSeen[aUnit] = true;
	VUHDO_debugLogDecision("absorb.ttl", format("unit=%s cached=%d age=%.2f", aUnit, floor(aCached or 0), aAge or 0));
end

function VUHDO_debugLogAbsorbTtlClear(aUnit)
	if (aUnit ~= nil) then
		sTtlSeen[aUnit] = nil;
	end
end

local function VUHDO_debugLogTraceApi(anEvent, aUnit)
	local tName = nil;
	if (anEvent == "UNIT_ABSORB_AMOUNT_CHANGED") then
		tName = "UnitGetTotalAbsorbs";
	elseif (anEvent == "UNIT_HEAL_ABSORB_AMOUNT_CHANGED") then
		tName = "UnitGetTotalHealAbsorbs";
	else
		return nil;
	end
	local tFn = _G[tName];
	if (type(tFn) ~= "function") then
		return nil;
	end
	local tOk, tVal = pcall(tFn, aUnit);
	if (tOk and type(tVal) == "number") then
		return floor(tVal);
	end
	return nil;
end

function VUHDO_debugLogTraceEvent(anEvent, aUnit)
	if (sMode ~= MODE_TRACE or not sReady or sSuspend) then
		return;
	end
	if (not TRACE_EVENT[anEvent]) then
		return;
	end
	if (VUHDO_debugLogIsDuplicateUnit(anEvent, aUnit)) then
		return;
	end

	local tTail = "name=" .. anEvent;
	if (type(aUnit) == "string" and aUnit ~= "" and strsub(anEvent, 1, 5) == "UNIT_") then
		tTail = tTail .. " unit=" .. aUnit;
		local tApi = VUHDO_debugLogTraceApi(anEvent, aUnit);
		if (tApi ~= nil) then
			tTail = tTail .. " api=" .. tostring(tApi);
		end
	end
	VUHDO_debugLogDecision("event", tTail);
end

function VUHDO_debugLog(aCategory, aMessage)
	if (sMode <= MODE_OFF or not sReady or sSuspend) then
		return;
	end

	if (sMode == MODE_ABSORB or sMode == MODE_TRACE) then
		if (aCategory == "msg" or aCategory == "init" or aCategory == "event") then
			return;
		end
		local tKey = "text";
		if (aCategory == "combat") then
			tKey = "state";
		end
		VUHDO_debugLogDecision(aCategory, tKey .. "=" .. VUHDO_debugLogSanitize(aMessage, MAX_DECISION_CHARS));
		return;
	end

	local tLogMax = MAX_CHARS;
	if (aCategory == "error") then
		tLogMax = MAX_ERROR_CHARS;
	elseif (aCategory == "event") then
		tLogMax = MAX_EVENT_CHARS;
	end

	local tStamp = VUHDO_debugLogStamp();
	local tLine = tStamp
		.. " | " .. VUHDO_debugLogSanitize(VUHDO_debugLogPlayerName(), 60)
		.. " | " .. VUHDO_debugLogSanitize(aCategory, 24)
		.. " | " .. VUHDO_debugLogSanitize(aMessage, tLogMax);
	ringPush(tLine);
end

-- Full mode only: frame events from VUHDO_OnEvent, minus raid-alias duplicates and foreign addon prefixes.
function VUHDO_debugLogEvent(anEvent, anArg1, anArg2, anArg3, anArg4, anArg6, anArg9)
	if (sMode ~= MODE_FULL or not sReady or sSuspend) then
		return;
	end

	-- VuhDo only acts on CTRA and PallyPower. LHC / LFG / other prefixes are noise.
	if (anEvent == "CHAT_MSG_ADDON" and anArg1 ~= "CTRA" and anArg1 ~= "PLPWR") then
		return;
	end
	if (VUHDO_debugLogIsDuplicateUnit(anEvent, anArg1)) then
		return;
	end

	local tParts = tostring(anEvent or "?");
	local tArg;
	local tSep = " ";

	tArg = VUHDO_debugLogArgText(anArg1);
	if (tArg ~= nil) then
		tParts = tParts .. tSep .. "a1=" .. tArg;
	end
	tArg = VUHDO_debugLogArgText(anArg2);
	if (tArg ~= nil) then
		tParts = tParts .. tSep .. "a2=" .. tArg;
	end
	tArg = VUHDO_debugLogArgText(anArg3);
	if (tArg ~= nil) then
		tParts = tParts .. tSep .. "a3=" .. tArg;
	end
	tArg = VUHDO_debugLogArgText(anArg4);
	if (tArg ~= nil) then
		tParts = tParts .. tSep .. "a4=" .. tArg;
	end
	-- CLEU: anArg6 = dest GUID, anArg9 = spell id. Source is anArg3 / anArg4.
	if (anEvent == "COMBAT_LOG_EVENT_UNFILTERED") then
		tArg = VUHDO_debugLogArgText(anArg6);
		if (tArg ~= nil) then
			tParts = tParts .. tSep .. "a6=" .. tArg;
		end
		tArg = VUHDO_debugLogArgText(anArg9);
		if (tArg ~= nil) then
			tParts = tParts .. tSep .. "a9=" .. tArg;
		end
	end

	VUHDO_debugLog("event", tParts);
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
		if (sMode > MODE_OFF and sReady) then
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

local function VUHDO_debugLogPersistMode(aMode)
	sMode = aMode or MODE_OFF;
	VUHDO_DEBUG_LOG_MODE = sMode;
	VUHDO_DEBUG_LOG_ENABLED = (sMode > MODE_OFF);
	VUHDO_DEBUG_DECISION = (sMode == MODE_ABSORB or sMode == MODE_TRACE);
	VUHDO_DEBUG_TRACE = (sMode == MODE_TRACE);
	if (not VUHDO_DEBUG_DECISION) then
		sSessionReady = false;
	end
end

function VUHDO_debugLogRestore()
	if (sReady) then
		return;
	end

	local tLog = VUHDO_debugLogEnsure();
	local tMode = MODE_OFF;
	if (VUHDO_DEBUG_LOG_MODE ~= nil) then
		tMode = VUHDO_debugLogParseMode(VUHDO_DEBUG_LOG_MODE);
	elseif (VUHDO_DEBUG_LOG_ENABLED == true or VUHDO_DEBUG_LOG_ENABLED == 1) then
		tMode = MODE_NORMAL;
	end
	VUHDO_debugLogPersistMode(tMode);

	local tCap = VUHDO_debugLogMaxLines();
	if (tMode == MODE_OFF and #tLog > tCap) then
		tCap = #tLog;
		if (tCap > MAX_LINES_TRACE) then
			tCap = MAX_LINES_TRACE;
		end
	end
	ringLoad(tLog, tCap);
	sReady = true;
	VUHDO_debugLogInstallErrorHook();
end

function VUHDO_debugLogSetMode(aMode)
	aMode = tonumber(aMode) or MODE_OFF;
	if (aMode ~= MODE_OFF and aMode ~= MODE_NORMAL and aMode ~= MODE_FULL
			and aMode ~= MODE_ABSORB and aMode ~= MODE_TRACE) then
		aMode = MODE_OFF;
	end

	if (aMode == sMode) then
		return sMode;
	end

	if (sMode > MODE_OFF and aMode == MODE_OFF) then
		VUHDO_debugLog("log", "disabled");
	end

	VUHDO_debugLogPersistMode(aMode);
	if (aMode ~= MODE_OFF) then
		ringEnsureCap(VUHDO_debugLogMaxLines());
	end
	VUHDO_debugLogResetSamples();

	if (aMode == MODE_ABSORB or aMode == MODE_TRACE) then
		VUHDO_debugLogWriteSession();
	elseif (aMode > MODE_OFF) then
		VUHDO_debugLog("log", "enabled mode=" .. VUHDO_debugLogModeName(aMode)
			.. " v" .. tostring(VUHDO_VERSION or "?")
			.. " maxLines=" .. tostring(VUHDO_debugLogMaxLines()));
	end

	return sMode;
end

-- Backward-compatible boolean toggle (normal on/off).
function VUHDO_debugLogSetEnabled(aEnabled)
	if (aEnabled) then
		return VUHDO_debugLogSetMode(MODE_NORMAL) > MODE_OFF;
	end
	return VUHDO_debugLogSetMode(MODE_OFF) > MODE_OFF;
end

function VUHDO_debugLogClear()
	sData = { };
	sNext = 1;
	sCount = 0;
	if (wipe ~= nil) then
		wipe(sPinned);
	else
		sPinned = { };
	end
	VUHDO_debugLogResetSamples();
	sSessionReady = false;
end

function VUHDO_debugLogCount()
	if (not sReady) then
		if (type(VUHDO_DEBUG_LOG) ~= "table") then
			return 0;
		end
		return #VUHDO_DEBUG_LOG;
	end
	return VUHDO_debugLogLineCount();
end

function VUHDO_debugLogPrint(aCount)
	aCount = tonumber(aCount) or 30;
	if (aCount < 1) then
		aCount = 1;
	elseif (aCount > 100) then
		aCount = 100;
	end

	local tTotal = VUHDO_debugLogCount();
	if (tTotal <= 0) then
		return 0;
	end

	local tStart = tTotal - aCount + 1;
	if (tStart < 1) then
		tStart = 1;
	end

	local tHeader = format(VUHDO_I18N_DEBUG_LOG_HEADER or "Last log lines (%d):", tTotal - tStart + 1);
	DEFAULT_CHAT_FRAME:AddMessage("|cffffe566{VuhDo}|r " .. tHeader, 1, 0.7, 0.2);

	local tIndex;
	local tPrinted = 0;
	for tIndex = tStart, tTotal do
		DEFAULT_CHAT_FRAME:AddMessage("|cffffe566{VuhDo log}|r " .. tostring(VUHDO_debugLogLineAt(tIndex) or ""), 1, 0.7, 0.2);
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
		if (sMode > MODE_OFF) then
			VUHDO_debugLogSetMode(MODE_OFF);
			VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_OFF);
		else
			VUHDO_debugLogSetMode(MODE_NORMAL);
			VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_ON);
		end
	elseif (tCmd == "on" or tCmd == "1" or tCmd == "enable" or tCmd == "normal") then
		VUHDO_debugLogSetMode(MODE_NORMAL);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_ON);
	elseif (tCmd == "absorb" or tCmd == "shield" or tCmd == "3") then
		VUHDO_debugLogSetMode(MODE_ABSORB);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_ABSORB or VUHDO_I18N_DEBUG_LOG_ON);
	elseif (tCmd == "trace" or tCmd == "dev" or tCmd == "4") then
		VUHDO_debugLogSetMode(MODE_TRACE);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_TRACE or VUHDO_I18N_DEBUG_LOG_FULL);
	elseif (tCmd == "full" or tCmd == "all" or tCmd == "events" or tCmd == "2") then
		VUHDO_debugLogSetMode(MODE_FULL);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_FULL);
	elseif (tCmd == "off" or tCmd == "0" or tCmd == "disable") then
		VUHDO_debugLogSetMode(MODE_OFF);
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_OFF);
	elseif (tCmd == "clear" or tCmd == "reset") then
		sSuspend = true;
		VUHDO_debugLogClear();
		sSuspend = false;
		if (sMode == MODE_ABSORB or sMode == MODE_TRACE) then
			VUHDO_debugLogWriteSession();
		end
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_CLEARED);
	elseif (tCmd == "print" or tCmd == "show" or tCmd == "dump") then
		if (VUHDO_debugLogPrint(aArg) == 0) then
			VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_EMPTY);
		end
	elseif (tCmd == "status") then
		VUHDO_Msg(format(VUHDO_I18N_DEBUG_LOG_STATUS, VUHDO_debugLogModeName(sMode), VUHDO_debugLogCount()));
	else
		VUHDO_Msg(VUHDO_I18N_DEBUG_LOG_USAGE, 1, 0.4, 0.4);
	end
end

if (CreateFrame ~= nil) then
	local tLogout = CreateFrame("Frame");
	tLogout:RegisterEvent("PLAYER_LOGOUT");
	tLogout:SetScript("OnEvent", function()
		VUHDO_debugLogCompact();
	end);
end
