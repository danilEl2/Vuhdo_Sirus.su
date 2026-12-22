VuhDoAbsorbComms = {};

local select = select;
local UnitExists = UnitExists;
local UnitGUID = UnitGUID;
local GetTime = GetTime;
local pairs = pairs;
local wipe = table.wipe;
local format = string.format;

local LibAbsorb = LibStub("SpecializedAbsorbs-1.0", true);

local VUHDO_CONFIG;
local VUHDO_RAID;
local VUHDO_RAID_GUIDS;
local VUHDO_TIMERS;
local VUHDO_updateHealthBarsFor;
local VUHDO_updateAllRaidBars;

local VUHDO_ABSORB_CACHE = {};
-- GetTime() when a positive cache value was last written (for sticky TTL).
local VUHDO_ABSORB_CACHE_TIME = {};
-- Display read returned 0 because the cache was past the watchdog.
-- The next positive refresh must redraw: an unchanged poll used to refresh
-- the timestamp and leave the bar hidden until some later layout.
local VUHDO_ABSORB_TTL_BLANKED = {};
-- Heal-absorb is a separate read (#19). Display never calls the native;
-- refresh on health / aura / UNIT_HEAL_ABSORB_AMOUNT_CHANGED / poll owns it.
local VUHDO_HEAL_ABSORB_CACHE = {};
-- Soft-zero confirm: count + GetTime of first soft zero in the streak.
-- Second soft zero counts only after ZERO_CONFIRM_SEC (avoids UNIT_MAXHEALTH+UNIT_HEALTH same-tick wipe).
local VUHDO_ABSORB_ZERO_STREAK = {};
local VUHDO_ABSORB_ZERO_STREAK_AT = {};
local VUHDO_ABSORB_ZERO_CONFIRM_SEC = 0.25;
-- Dirty units awaiting a single coalesced VUHDO_UPDATE_INC redraw.
local VUHDO_ABSORB_DIRTY = {};
local VUHDO_ABSORB_DIRTY_PENDING = false;
local VUHDO_ABSORB_DIRTY_FLUSH = {};
-- One-shot delayed re-read after UNIT_ABSORB_AMOUNT_CHANGED when the first
-- read did not change the cache (API lag, #24/#25). Soft path only: a 0 is
-- not written until ZERO_CONFIRM_SEC, same as health/aura (#26). The due
-- time is not moved if a slot for this unit is already queued.
local VUHDO_ABSORB_AUTH_REREAD = {};
local VUHDO_ABSORB_AUTH_REREAD_PENDING = false;
local VUHDO_ABSORB_AUTH_REREAD_SEC = 0.08;
-- Poll-skip lines are once per streak. The poll summary still counts every cycle.
local sPollSkipOnce = { };
local sPollN = 0;
local sPollWrote = 0;
local sPollSkip = 0;

function VUHDO_absorbDebugReset()
	wipe(sPollSkipOnce);
	sPollN = 0;
	sPollWrote = 0;
	sPollSkip = 0;
end

function VUHDO_absorbAdapterInitBurst()
	VUHDO_CONFIG = VUHDO_GLOBAL["VUHDO_CONFIG"];
	VUHDO_RAID = VUHDO_GLOBAL["VUHDO_RAID"];
	VUHDO_RAID_GUIDS = VUHDO_GLOBAL["VUHDO_RAID_GUIDS"];
	VUHDO_TIMERS = VUHDO_GLOBAL["VUHDO_TIMERS"];
	VUHDO_updateHealthBarsFor = VUHDO_GLOBAL["VUHDO_updateHealthBarsFor"];
	VUHDO_updateAllRaidBars = VUHDO_GLOBAL["VUHDO_updateAllRaidBars"];
end

--
local function VUHDO_isAbsorbsNative()
	return VUHDO_IS_NATIVE_ABSORBS;
end

--
function VUHDO_getAbsorbPollIntervalMs()
	if (VUHDO_CONFIG == nil) then
		return 3000;
	end
	return VUHDO_CONFIG["ABSORB_REFRESH_MS"] or 3000;
end

--
-- Local wrapper only — never publish to _G (other addons must not see a fake native API).
local VUHDO_unitGetTotalAbsorbs;
do
	local tNativeAbsorbs = _G["UnitGetTotalAbsorbs"];

	if (tNativeAbsorbs ~= nil and VUHDO_isAbsorbsNative()) then
		VUHDO_unitGetTotalAbsorbs = tNativeAbsorbs;
	else
		VUHDO_unitGetTotalAbsorbs = function(aUnit)
			if not aUnit or not UnitExists(aUnit) then
				return 0;
			end

			if LibAbsorb then
				return LibAbsorb.UnitTotal(UnitGUID(aUnit)) or 0;
			end

			return 0;
		end;
	end
end

--
-- Also used by HealComm for coalesced mode-9 redraws (same dirty queue).
function VUHDO_markAbsorbDirty(aUnit)
	if (aUnit == nil) then
		return;
	end

	VUHDO_ABSORB_DIRTY[aUnit] = true;
	VUHDO_ABSORB_DIRTY_PENDING = true;
end

-- Drop one unit from the dirty set after a synchronous mode-9 paint (auth absorb).
function VUHDO_clearAbsorbDirtyUnit(aUnit)
	if (aUnit == nil) then
		return;
	end

	VUHDO_ABSORB_DIRTY[aUnit] = nil;
end

-- Queue a one-shot ~80 ms soft re-read if the auth event saw no cache change.
-- A later event in the same burst does not push an existing deadline (#26).
function VUHDO_scheduleAbsorbAuthReread(aUnit)
	if (aUnit == nil) then
		return;
	end

	if (VUHDO_ABSORB_AUTH_REREAD[aUnit] == nil) then
		VUHDO_ABSORB_AUTH_REREAD[aUnit] = GetTime() + VUHDO_ABSORB_AUTH_REREAD_SEC;
		if (VUHDO_DEBUG_DECISION) then
			VUHDO_debugLogDecision("absorb.reread", format("unit=%s op=queued in=%.2f", aUnit, VUHDO_ABSORB_AUTH_REREAD_SEC));
		end
	elseif (VUHDO_DEBUG_DECISION) then
		VUHDO_debugLogDecision("absorb.reread", format("unit=%s op=kept", aUnit));
	end
	VUHDO_ABSORB_AUTH_REREAD_PENDING = true;
end

function VUHDO_flushAbsorbAuthReread()
	if (not VUHDO_ABSORB_AUTH_REREAD_PENDING) then
		return;
	end

	local tNow = GetTime();
	local tAnyLeft = false;
	local tUnit;
	local tDue;
	local tChanged;
	for tUnit, tDue in pairs(VUHDO_ABSORB_AUTH_REREAD) do
		if (tNow >= tDue) then
			VUHDO_ABSORB_AUTH_REREAD[tUnit] = nil;
			if (VUHDO_RAID ~= nil and VUHDO_RAID[tUnit] ~= nil
					and VUHDO_CONFIG ~= nil and VUHDO_CONFIG["SHOW_ABSORBS"] ~= false) then
				-- "reread" keeps the soft zero rules. Authoritative true would write
				-- live 0 at once and skip the 0.25 s confirm health/aura/poll use (#26).
				tChanged = VUHDO_refreshAbsorbOnUnit(tUnit, "reread");
				if (tChanged) then
					VUHDO_clearAbsorbDirtyUnit(tUnit);
					if (VUHDO_updateHealthBarsFor ~= nil) then
						if (VUHDO_DEBUG_DECISION) then
							VUHDO_debugLogDecision("absorb.paint", format("unit=%s src=reread changed=1", tUnit));
						end
						VUHDO_updateHealthBarsFor(tUnit, 9); -- VUHDO_UPDATE_INC
					end
				end
				if (VUHDO_DEBUG_DECISION) then
					VUHDO_debugLogDecision("absorb.reread", format("unit=%s op=fire changed=%d", tUnit, tChanged and 1 or 0));
				end
			end
		else
			tAnyLeft = true;
		end
	end
	VUHDO_ABSORB_AUTH_REREAD_PENDING = tAnyLeft;
end

--
-- Flush coalesced absorb/inc redraws (call from OnUpdate; not synchronously from poll).
function VUHDO_flushAbsorbDirty()
	if (not VUHDO_ABSORB_DIRTY_PENDING) then
		return;
	end

	VUHDO_ABSORB_DIRTY_PENDING = false;

	-- Swap so markAbsorbDirty during flush cannot mutate the set being iterated.
	local tFlush = VUHDO_ABSORB_DIRTY;
	VUHDO_ABSORB_DIRTY = VUHDO_ABSORB_DIRTY_FLUSH;
	VUHDO_ABSORB_DIRTY_FLUSH = tFlush;

	if (VUHDO_updateHealthBarsFor == nil) then
		wipe(tFlush);
		return;
	end

	local tUnit;
	if (VUHDO_DEBUG_DECISION) then
		local tList = { };
		local tN = 0;
		local tShown = 0;
		for tUnit in pairs(tFlush) do
			tN = tN + 1;
			if (tShown < 40) then
				tShown = tShown + 1;
				tList[tShown] = tUnit;
			end
		end
		if (tN > 0) then
			local tUnits = table.concat(tList, "+");
			if (tN > 40) then
				tUnits = tUnits .. "+";
			end
			VUHDO_debugLogDecision("absorb.flush", format("n=%d units=%s", tN, tUnits));
		end
	end
	for tUnit in pairs(tFlush) do
		VUHDO_updateHealthBarsFor(tUnit, 9); -- VUHDO_UPDATE_INC
	end
	wipe(tFlush);
end

--
-- Display read: cache only (#16). Native UnitGetTotalAbsorbs runs in
-- refreshAbsorbOnUnit (events, poll, explicit dirty). Must NOT write CACHE
-- or reset soft-zero streak — zero is owned by refresh.
function VUHDO_getAbsorbOnUnit(aUnit)
	if (VUHDO_CONFIG == nil or VUHDO_CONFIG["SHOW_ABSORBS"] == false) then
		return 0;
	end

	-- Options demo reuses raidN tokens; never paint live shields onto fake bars (#13).
	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		return 0;
	end

	local tCached = VUHDO_ABSORB_CACHE[aUnit] or 0;
	if (tCached <= 0) then
		return 0;
	end

	local tCachedAt = VUHDO_ABSORB_CACHE_TIME[aUnit];
	local tTtl = VUHDO_getAbsorbPollIntervalMs() * 0.001;
	if (tTtl < 0.25) then
		tTtl = 0.25;
	end
	-- Poll commits on the 50 ms OnUpdate bucket, so age is already past one
	-- interval when the next layout runs (Karazhan log: age 0.50–0.55 at
	-- ttlMs=500, then poll 10 ms later with wrote=0). Expiring on that tick
	-- paints absorb 0 and the unchanged poll does not redraw — the bar stays
	-- gone until the next health/absorb event (~0.5 s). Watchdog is two
	-- polls plus a hitch, not the poll period itself.
	tTtl = (tTtl * 2) + 0.25;
	if (tCachedAt ~= nil and (GetTime() - tCachedAt) > tTtl) then
		VUHDO_ABSORB_TTL_BLANKED[aUnit] = true;
		if (VUHDO_DEBUG_DECISION) then
			VUHDO_debugLogAbsorbTtl(aUnit, tCached, GetTime() - tCachedAt);
		end
		return 0;
	end

	return tCached;
end

--
local tUnit;
local tCnt;
local function VUHDO_absorbUpdateGUIDs(...)
	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		return;
	end

	for tCnt = 1, select("#", ...) do
		tUnit = VUHDO_RAID_GUIDS[select(tCnt, ...)];
		if (tUnit ~= nil) then
			local tLive = VUHDO_unitGetTotalAbsorbs(tUnit) or 0;
			-- Same -1 glitch as the native path: do not replace a live shield.
			if (tLive >= 0) then
				local tOld = VUHDO_ABSORB_CACHE[tUnit] or 0;
				if (VUHDO_DEBUG_DECISION and tLive ~= tOld) then
					VUHDO_debugLogDecision("absorb.refresh", format("unit=%s old=%d new=%d src=lib streak=0", tUnit, tOld, tLive));
					if (VUHDO_debugLogAbsorbTtlClear ~= nil) then
						VUHDO_debugLogAbsorbTtlClear(tUnit);
					end
				end
				VUHDO_ABSORB_CACHE[tUnit] = tLive;
				VUHDO_ABSORB_CACHE_TIME[tUnit] = GetTime();
				VUHDO_ABSORB_ZERO_STREAK[tUnit] = 0;
				VUHDO_ABSORB_ZERO_STREAK_AT[tUnit] = nil;
				VUHDO_ABSORB_TTL_BLANKED[tUnit] = nil;
				VUHDO_markAbsorbDirty(tUnit);
			end
		end
	end
end

--
function VUHDO_clearAbsorbCache()
	for tUnit in pairs(VUHDO_ABSORB_CACHE) do
		VUHDO_ABSORB_CACHE[tUnit] = nil;
	end
	wipe(VUHDO_ABSORB_CACHE_TIME);
	wipe(VUHDO_ABSORB_TTL_BLANKED);
	wipe(VUHDO_ABSORB_ZERO_STREAK);
	wipe(VUHDO_ABSORB_ZERO_STREAK_AT);
	wipe(VUHDO_ABSORB_DIRTY);
	wipe(VUHDO_ABSORB_DIRTY_FLUSH);
	wipe(VUHDO_ABSORB_AUTH_REREAD);
	wipe(VUHDO_HEAL_ABSORB_CACHE);
	VUHDO_ABSORB_DIRTY_PENDING = false;
	VUHDO_ABSORB_AUTH_REREAD_PENDING = false;
	if (VUHDO_DEBUG_DECISION and VUHDO_debugLogResetUnits ~= nil) then
		VUHDO_debugLogResetUnits();
	end
end

--
-- anIsAuthoritative:
--   true     — UNIT_ABSORB_AMOUNT_CHANGED: trust live 0 immediately
--   "poll"   — periodic refresh: live 0 is NOT trusted while CACHE_TIME is inside
--              ZERO_CONFIRM_SEC (avoids accepting an API flicker on the poll tick)
--   "reread" — delayed soft re-read. Same zero rules as health/aura.
--   false    — soft (health/max/aura): streak + confirm; soft-hold refreshes
--              CACHE_TIME so TTL / poll do not wipe during the confirm window
function VUHDO_refreshAbsorbOnUnit(aUnit, anIsAuthoritative)
	if (VUHDO_CONFIG == nil or VUHDO_CONFIG["SHOW_ABSORBS"] == false or aUnit == nil) then
		return false;
	end

	-- Demo / Options test users: skip live API so poll cannot fill cache (#13).
	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		return false;
	end

	local tLive = VUHDO_unitGetTotalAbsorbs(aUnit) or 0;
	local tCached = VUHDO_ABSORB_CACHE[aUnit] or 0;
	local tNow = GetTime();
	local tIsPoll = (anIsAuthoritative == "poll");
	local tIsAuth = (anIsAuthoritative == true) or tIsPoll;
	local tSrc = "soft";
	local tHoldAge = nil;
	local tLogStreak = VUHDO_ABSORB_ZERO_STREAK[aUnit] or 0;
	if (anIsAuthoritative == true) then
		tSrc = "auth";
	elseif (tIsPoll) then
		tSrc = "poll";
	elseif (anIsAuthoritative == "reread") then
		tSrc = "reread";
	end

	-- Sirus UNIT_ABSORB_AMOUNT_CHANGED sometimes reports -1 while the shield
	-- is unchanged (raid3: 2323 → -1 → 2323, bar width 0 for 0.14–0.88 s).
	-- Keep the last good cache. A later 0/positive read still applies.
	-- CACHE_TIME is left alone so the display watchdog can drop a stuck value.
	if (tLive < 0) then
		if (VUHDO_DEBUG_DECISION) then
			VUHDO_debugLogDecision("absorb.refresh", format("unit=%s old=%d new=%d src=%s streak=%d ignored=1", aUnit, tCached, tLive, tSrc, tLogStreak));
		end
		return false;
	end

	if (tLive == 0 and tCached > 0) then
		if (tIsPoll) then
			local tCachedAt = VUHDO_ABSORB_CACHE_TIME[aUnit];
			if (tCachedAt ~= nil and (tNow - tCachedAt) < VUHDO_ABSORB_ZERO_CONFIRM_SEC) then
				-- Fresh positive / soft-hold: poll zero may be flicker.
				if (VUHDO_DEBUG_DECISION) then
					sPollSkip = sPollSkip + 1;
					if (not sPollSkipOnce[aUnit]) then
						sPollSkipOnce[aUnit] = true;
						VUHDO_debugLogDecision("absorb.pollSkip", format("unit=%s old=%d age=%.2f", aUnit, tCached, tNow - tCachedAt));
					end
				end
				return false;
			end
			VUHDO_ABSORB_ZERO_STREAK[aUnit] = 0;
			VUHDO_ABSORB_ZERO_STREAK_AT[aUnit] = nil;
		elseif (tIsAuth) then
			-- Native absorb event: shield really changed.
			VUHDO_ABSORB_ZERO_STREAK[aUnit] = 0;
			VUHDO_ABSORB_ZERO_STREAK_AT[aUnit] = nil;
		else
			local tStreak = VUHDO_ABSORB_ZERO_STREAK[aUnit] or 0;
			local tFirstAt = VUHDO_ABSORB_ZERO_STREAK_AT[aUnit];

			if (tStreak < 1 or tFirstAt == nil) then
				VUHDO_ABSORB_ZERO_STREAK[aUnit] = 1;
				VUHDO_ABSORB_ZERO_STREAK_AT[aUnit] = tNow;
				VUHDO_ABSORB_CACHE_TIME[aUnit] = tNow;
				if (VUHDO_DEBUG_DECISION) then
					VUHDO_debugLogDecision("absorb.hold", format("unit=%s old=%d src=%s streak=1", aUnit, tCached, tSrc));
				end
				return false;
			end

			if ((tNow - tFirstAt) < VUHDO_ABSORB_ZERO_CONFIRM_SEC) then
				-- Still inside the confirm window (e.g. paired MAXHEALTH+HEALTH).
				VUHDO_ABSORB_CACHE_TIME[aUnit] = tNow;
				return false;
			end

			tHoldAge = tNow - tFirstAt;
			VUHDO_ABSORB_ZERO_STREAK[aUnit] = 0;
			VUHDO_ABSORB_ZERO_STREAK_AT[aUnit] = nil;
			tIsAuth = true;
		end
	else
		VUHDO_ABSORB_ZERO_STREAK[aUnit] = 0;
		VUHDO_ABSORB_ZERO_STREAK_AT[aUnit] = nil;
	end

	if (tLive ~= tCached) then
		if (VUHDO_DEBUG_DECISION) then
			local tMsg = format("unit=%s old=%d new=%d src=%s streak=%d", aUnit, tCached, tLive, tSrc, tLogStreak);
			if (tHoldAge ~= nil) then
				tMsg = tMsg .. format(" held=1 age=%.2f", tHoldAge);
			end
			VUHDO_debugLogDecision("absorb.refresh", tMsg);
			if (VUHDO_debugLogAbsorbTtlClear ~= nil) then
				VUHDO_debugLogAbsorbTtlClear(aUnit);
			end
			if (tIsPoll) then
				sPollWrote = sPollWrote + 1;
				sPollSkipOnce[aUnit] = nil;
			end
		end
		VUHDO_ABSORB_CACHE[aUnit] = tLive;
		VUHDO_ABSORB_TTL_BLANKED[aUnit] = nil;
		if (tLive > 0) then
			VUHDO_ABSORB_CACHE_TIME[aUnit] = tNow;
		else
			VUHDO_ABSORB_CACHE_TIME[aUnit] = nil;
		end
		VUHDO_markAbsorbDirty(aUnit);
		return true;
	end

	-- Keep TTL fresh while the shield is stable (no value change, no redraw).
	if (tLive > 0) then
		VUHDO_ABSORB_CACHE_TIME[aUnit] = tNow;
		if (VUHDO_DEBUG_DECISION and VUHDO_debugLogAbsorbTtlClear ~= nil) then
			VUHDO_debugLogAbsorbTtlClear(aUnit);
		end
		-- getAbsorb already painted 0 for this unit. Value did not change,
		-- but the bar will stay hidden unless something queues a layout.
		if (VUHDO_ABSORB_TTL_BLANKED[aUnit]) then
			VUHDO_ABSORB_TTL_BLANKED[aUnit] = nil;
			VUHDO_markAbsorbDirty(aUnit);
			if (VUHDO_DEBUG_DECISION) then
				VUHDO_debugLogDecision("absorb.ttl", format("unit=%s op=restore cached=%d", aUnit, tLive));
			end
		end
	end
	if (tIsPoll and VUHDO_DEBUG_DECISION) then
		sPollSkipOnce[aUnit] = nil;
	end

	return false;
end

--
local tInfo;
function VUHDO_refreshAllAbsorbs()
	if (VUHDO_CONFIG == nil or VUHDO_CONFIG["SHOW_ABSORBS"] == false or VUHDO_RAID == nil) then
		return;
	end

	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		return;
	end

	if (VUHDO_DEBUG_DECISION) then
		sPollN = 0;
		sPollWrote = 0;
		sPollSkip = 0;
	end

	for tUnit, tInfo in pairs(VUHDO_RAID) do
		if (tInfo["connected"] and not tInfo["dead"]) then
			if (VUHDO_DEBUG_DECISION) then
				sPollN = sPollN + 1;
			end
			VUHDO_refreshAbsorbOnUnit(tUnit, "poll");
			VUHDO_refreshHealAbsorbOnUnit(tUnit);
		else
			-- Dead / offline: drop sticky cache and queue overlay wipe (weekly P3).
			local tHadAbsorb = (VUHDO_ABSORB_CACHE[tUnit] or 0) > 0;
			VUHDO_ABSORB_CACHE[tUnit] = 0;
			VUHDO_ABSORB_CACHE_TIME[tUnit] = nil;
			VUHDO_ABSORB_TTL_BLANKED[tUnit] = nil;
			VUHDO_ABSORB_ZERO_STREAK[tUnit] = 0;
			VUHDO_ABSORB_ZERO_STREAK_AT[tUnit] = nil;
			VUHDO_HEAL_ABSORB_CACHE[tUnit] = nil;
			if (tHadAbsorb) then
				VUHDO_markAbsorbDirty(tUnit);
				if (VUHDO_DEBUG_DECISION) then
					local tReason = "dead";
					if (not tInfo["connected"]) then
						tReason = "offline";
					end
					VUHDO_debugLogDecision("absorb.drop", format("unit=%s reason=%s", tUnit, tReason));
				end
			end
		end
	end

	if (VUHDO_DEBUG_DECISION and sPollN > 0) then
		local tSame = sPollN - sPollWrote - sPollSkip;
		if (tSame < 0) then
			tSame = 0;
		end
		if (VUHDO_DEBUG_TRACE or sPollWrote > 0 or sPollSkip > 0) then
			VUHDO_debugLogDecision("absorb.poll", format("n=%d wrote=%d skip=%d same=%d", sPollN, sPollWrote, sPollSkip, tSame));
		end
	end

	-- Flush is deferred to OnUpdate (≤50 ms) to avoid a same-frame poll spike.
end

--
local function VUHDO_setAbsorbRefreshTimer(anIsEnabled)
	if (VUHDO_TIMERS == nil) then
		return;
	end

	if (anIsEnabled) then
		VUHDO_TIMERS["UPDATE_ABSORBS"] = 0.5;
	else
		VUHDO_TIMERS["UPDATE_ABSORBS"] = -1;
		VUHDO_clearAbsorbCache();
	end
end

--
function VuhDoAbsorbComms:EffectApplied(_, _, _, aDstGUID)
	VUHDO_absorbUpdateGUIDs(aDstGUID);
end

--
function VuhDoAbsorbComms:EffectUpdated(_, aGUID)
	VUHDO_absorbUpdateGUIDs(aGUID);
end

--
function VuhDoAbsorbComms:EffectRemoved(_, aGUID)
	VUHDO_absorbUpdateGUIDs(aGUID);
end

--
function VuhDoAbsorbComms:AreaCreated()
	VUHDO_updateAllRaidBars();
end

--
function VuhDoAbsorbComms:AreaCleared()
	VUHDO_updateAllRaidBars();
end

--
function VuhDoAbsorbComms:UnitUpdated(_, aGUID)
	VUHDO_absorbUpdateGUIDs(aGUID);
end

--
function VuhDoAbsorbComms:UnitCleared(_, aGUID)
	VUHDO_absorbUpdateGUIDs(aGUID);
end

--
function VuhDoAbsorbComms:UnitAbsorbed(_, aGUID)
	VUHDO_absorbUpdateGUIDs(aGUID);
end

--
function VUHDO_setAbsorbEnabled()
	if (VUHDO_CONFIG == nil) then
		return;
	end

	if (VUHDO_debugLog ~= nil and VUHDO_debugLogIsEnabled ~= nil and VUHDO_debugLogIsEnabled()) then
		local tShowAbs = 0;
		local tNativeAbs = 0;
		local tHealOpt = 0;
		local tTtl = VUHDO_getAbsorbPollIntervalMs();
		if (VUHDO_CONFIG["SHOW_ABSORBS"] ~= false) then
			tShowAbs = 1;
		end
		if (VUHDO_isAbsorbsNative ~= nil and VUHDO_isAbsorbsNative()) then
			tNativeAbs = 1;
		end
		if (VUHDO_CONFIG["ABSORB_SHOW_HEAL_ABSORB"]) then
			tHealOpt = 1;
		end
		if (VUHDO_DEBUG_DECISION) then
			VUHDO_debugLogDecision("config", format("show=%d native=%d ttlMs=%d healAbs=%d", tShowAbs, tNativeAbs, tTtl or 0, tHealOpt));
		else
			VUHDO_debugLog("absorb", "show=" .. tShowAbs .. " native=" .. tNativeAbs);
		end
	end

	if (LibAbsorb == nil or VUHDO_isAbsorbsNative()) then
		if (VUHDO_CONFIG["SHOW_ABSORBS"] ~= false) then
			VUHDO_setAbsorbRefreshTimer(true);
			VUHDO_refreshAllAbsorbs();
		else
			VUHDO_setAbsorbRefreshTimer(false);
			if (VUHDO_updateAllRaidBars ~= nil) then
				VUHDO_updateAllRaidBars();
			end
		end
		return;
	end

	if (VUHDO_CONFIG["SHOW_ABSORBS"] ~= false) then
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "EffectApplied", "EffectApplied");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "EffectUpdated", "EffectUpdated");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "EffectRemoved", "EffectRemoved");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "AreaCreated", "AreaCreated");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "AreaCleared", "AreaCleared");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "UnitUpdated", "UnitUpdated");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "UnitCleared", "UnitCleared");
		LibAbsorb.RegisterCallback(VuhDoAbsorbComms, "UnitAbsorbed", "UnitAbsorbed");
		VUHDO_setAbsorbRefreshTimer(true);
		VUHDO_refreshAllAbsorbs();
	else
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "EffectApplied");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "EffectUpdated");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "EffectRemoved");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "AreaCreated");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "AreaCleared");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "UnitUpdated");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "UnitCleared");
		LibAbsorb.UnregisterCallback(VuhDoAbsorbComms, "UnitAbsorbed");
		VUHDO_setAbsorbRefreshTimer(false);
		if (VUHDO_updateAllRaidBars ~= nil) then
			VUHDO_updateAllRaidBars();
		end
	end
end

--
-- Register the event only. VUHDO_HAS_ABSORB_EVENT is set on first delivery
-- (see VuhDoEventHandler). UNIT_AURA soft-refresh stays on even after that:
-- Sirus may omit UNIT_ABSORB_AMOUNT_CHANGED for non-DC shields (#25).
function VUHDO_registerAbsorbEvents(anInstance)
	if (VUHDO_IS_NATIVE_ABSORBS and anInstance ~= nil) then
		anInstance:RegisterEvent("UNIT_ABSORB_AMOUNT_CHANGED");
	end
end

--
-- Native heal-absorb write (#19). Display-read must not call the API (#16).
-- Option off or demo: leave the cache alone and let get return 0.
function VUHDO_refreshHealAbsorbOnUnit(aUnit)
	if (not VUHDO_IS_NATIVE_HEAL_ABSORBS or aUnit == nil) then
		return;
	end
	if (VUHDO_CONFIG == nil or not VUHDO_CONFIG["ABSORB_SHOW_HEAL_ABSORB"]) then
		return;
	end
	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		return;
	end

	local tOld = VUHDO_HEAL_ABSORB_CACHE[aUnit] or 0;
	local tFn = _G["UnitGetTotalHealAbsorbs"];
	local tNew = 0;
	if (type(tFn) == "function") then
		tNew = tFn(aUnit) or 0;
	end
	if (VUHDO_DEBUG_DECISION and tNew ~= tOld) then
		VUHDO_debugLogDecision("healAbs", format("unit=%s old=%d new=%d", aUnit, tOld, tNew));
	end
	VUHDO_HEAL_ABSORB_CACHE[aUnit] = tNew;
end

--
-- Thin heal-absorb read (#19). Cache only. No-op when API missing or option off.
-- Does not touch the damage-absorb cache / soft-zero path.
function VUHDO_getHealAbsorbOnUnit(aUnit)
	if (not VUHDO_IS_NATIVE_HEAL_ABSORBS) then
		return 0;
	end
	if (VUHDO_CONFIG == nil or not VUHDO_CONFIG["ABSORB_SHOW_HEAL_ABSORB"]) then
		return 0;
	end
	if (aUnit == nil) then
		return 0;
	end
	if (VUHDO_isConfigDemoUsers ~= nil and VUHDO_isConfigDemoUsers()) then
		return 0;
	end

	return VUHDO_HEAL_ABSORB_CACHE[aUnit] or 0;
end

--
function VUHDO_registerHealAbsorbEvents(anInstance)
	if (VUHDO_IS_NATIVE_HEAL_ABSORBS and anInstance ~= nil) then
		pcall(function()
			anInstance:RegisterEvent("UNIT_HEAL_ABSORB_AMOUNT_CHANGED");
		end);
	end
end
