-- Smooth health bar animation (lerp SetValue), similar to ElvUI Smoothie.
-- Scale is VuhDo's 0..100 custom status bars.
--
-- Driver is a plain Frame that stays shown: VuhDo's main frame is SecureFrameTemplate
-- (XML OnUpdate elapsed is unreliable on 3.3.5), and Hide()+Show() on a 0-size
-- frame often never starts OnUpdate on this client.

local pairs = pairs;
local abs = abs;
local next = next;
local floor = floor;
local GetTime = GetTime;

-- 1 Slow / 2 Medium / 3 Fast. ~90% travel at 60 FPS: 170 / 115 / 80 ms.
local VUHDO_SMOOTH_SPEED_AMOUNTS = {
	[1] = 0.20,
	[2] = 0.28,
	[3] = 0.38,
};
local VUHDO_SMOOTH_SPEED_DEFAULT = 2;
local VUHDO_SMOOTH_TARGET_FPS = 60;
local VUHDO_SMOOTH_MAX_STEP = 0.38;
local VUHDO_SMOOTH_CLOSE_EPS = 0.12;

local sActiveBars = {};
local sActiveAbsorbs = {};
local sLastTime = GetTime();
local sDriver = CreateFrame("Frame");
local VUHDO_barSetSmoothedValue;



local function VUHDO_smoothClampValue(aValue)
	if ((aValue or -1) < 0) then
		return 0;
	elseif (aValue > 100) then
		return 100;
	end
	return aValue;
end



local function VUHDO_barGetDisplayed(aBar)
	if (aBar["vuhdoSmoothCur"] ~= nil) then
		return aBar["vuhdoSmoothCur"];
	end
	return aBar["value"] or 0;
end



local function VUHDO_barGetScaling(aBar)
	local tPanel = aBar["vuhdoSmoothPanel"];
	if (tPanel == nil or VUHDO_PANEL_SETUP == nil) then
		return nil;
	end
	local tSetup = VUHDO_PANEL_SETUP[tPanel];
	return tSetup and tSetup["SCALING"];
end



local function VUHDO_barIsSmoothEnabled(aBar)
	local tScaling = VUHDO_barGetScaling(aBar);
	return tScaling ~= nil and tScaling["isSmooth"];
end



local function VUHDO_barGetSmoothAmount(aBar)
	local tScaling = VUHDO_barGetScaling(aBar);
	local tSpeed = tScaling and tScaling["smoothSpeed"];
	if (tSpeed ~= nil) then
		tSpeed = floor(tSpeed + 0.5);
	else
		tSpeed = VUHDO_SMOOTH_SPEED_DEFAULT;
	end
	return VUHDO_SMOOTH_SPEED_AMOUNTS[tSpeed] or VUHDO_SMOOTH_SPEED_AMOUNTS[VUHDO_SMOOTH_SPEED_DEFAULT];
end



local function VUHDO_smoothStepAmount(aBar, aDelta)
	local tAmount = VUHDO_barGetSmoothAmount(aBar) * aDelta * VUHDO_SMOOTH_TARGET_FPS;
	if (tAmount > VUHDO_SMOOTH_MAX_STEP) then
		return VUHDO_SMOOTH_MAX_STEP;
	elseif (tAmount < 0) then
		return 0;
	end
	return tAmount;
end



local function VUHDO_barPaintInstant(aBar, aValue)
	aValue = VUHDO_smoothClampValue(aValue);
	aBar["vuhdoSmoothCur"] = aValue;
	aBar["vuhdoSmoothTarget"] = aValue;
	sActiveBars[aBar] = nil;
	if (aBar["SetValueInstant"] ~= nil) then
		aBar["SetValueInstant"](aBar, aValue);
	end
end



VUHDO_barSetSmoothedValue = function(self, aValue)
	aValue = VUHDO_smoothClampValue(aValue);

	if (not VUHDO_barIsSmoothEnabled(self)) then
		VUHDO_barPaintInstant(self, aValue);
		return;
	end

	if (self["vuhdoSmoothCur"] == nil) then
		self["vuhdoSmoothCur"] = self["value"] or 0;
	end
	self["vuhdoSmoothTarget"] = aValue;
	sActiveBars[self] = true;
end



local function VUHDO_smoothPaintAbsorb(aHlBar)
	if (VUHDO_paintAbsorbFromDisplayed ~= nil) then
		VUHDO_paintAbsorbFromDisplayed(aHlBar);
	end
end



--
function VUHDO_updateSmoothBars(aTimeDelta)
	if (not next(sActiveBars) and not next(sActiveAbsorbs)) then
		sLastTime = GetTime();
		return;
	end

	local tNow = GetTime();
	local tDelta = aTimeDelta;
	if (tDelta == nil or tDelta <= 0) then
		tDelta = tNow - sLastTime;
	end
	sLastTime = tNow;

	if (tDelta > 0.08) then
		tDelta = 0.08;
	end

	local tBar, tTarget, tCur, tNew, tAmount;

	for tBar, _ in pairs(sActiveBars) do
		tTarget = tBar["vuhdoSmoothTarget"];
		if (tTarget == nil or not VUHDO_barIsSmoothEnabled(tBar)) then
			if (tTarget ~= nil) then
				VUHDO_barPaintInstant(tBar, tTarget);
			else
				sActiveBars[tBar] = nil;
			end
		else
			tAmount = VUHDO_smoothStepAmount(tBar, tDelta);
			tCur = VUHDO_barGetDisplayed(tBar);
			tNew = (1 - tAmount) * tCur + tAmount * tTarget;

			if (abs(tNew - tTarget) <= VUHDO_SMOOTH_CLOSE_EPS) then
				tNew = tTarget;
				sActiveBars[tBar] = nil;
			end

			tBar["vuhdoSmoothCur"] = tNew;

			if (tBar["SetValueInstant"] ~= nil) then
				tBar["SetValueInstant"](tBar, tNew);
			end
		end

		if (tBar["vuhdoOnSmoothStep"] ~= nil) then
			tBar["vuhdoOnSmoothStep"](tBar);
		end
	end

	for tBar, _ in pairs(sActiveAbsorbs) do
		local tWidthDone = true;
		local tMultDone = true;
		local tMultTarget = tBar["vuhdoAbsorbMultTarget"];
		local tMultCur;
		local tMultNew;
		local tMultEps;
		local tSmoothOn = VUHDO_barIsSmoothEnabled(tBar);

		tTarget = tBar["vuhdoAbsorbWidthTarget"];
		if (tTarget == nil) then
			sActiveAbsorbs[tBar] = nil;
		elseif (not tSmoothOn) then
			tBar["vuhdoAbsorbWidthCur"] = tTarget;
			if (tMultTarget ~= nil) then
				tBar["vuhdoAbsorbMultCur"] = tMultTarget;
			end
			sActiveAbsorbs[tBar] = nil;
			VUHDO_smoothPaintAbsorb(tBar);
		else
			tAmount = VUHDO_smoothStepAmount(tBar, tDelta);

			tCur = tBar["vuhdoAbsorbWidthCur"];
			if (tCur == nil) then
				tCur = tTarget;
			end
			tNew = (1 - tAmount) * tCur + tAmount * tTarget;
			if (abs(tNew - tTarget) <= VUHDO_SMOOTH_CLOSE_EPS) then
				tNew = tTarget;
			else
				tWidthDone = false;
			end
			tBar["vuhdoAbsorbWidthCur"] = tNew;

			-- Lerp absorb/max so each 1× lap re-fills 0→100% with changing color.
			-- Scale step to ~same duration as a 0..100 width travel across 0..5×.
			if (tMultTarget ~= nil) then
				tMultCur = tBar["vuhdoAbsorbMultCur"];
				if (tMultCur == nil) then
					tMultCur = tMultTarget;
				end
				tMultNew = (1 - tAmount) * tMultCur + tAmount * tMultTarget;
				tMultEps = VUHDO_SMOOTH_CLOSE_EPS * 0.05;
				if (abs(tMultNew - tMultTarget) <= tMultEps) then
					tMultNew = tMultTarget;
				else
					tMultDone = false;
				end
				tBar["vuhdoAbsorbMultCur"] = tMultNew;
			end

			if (tWidthDone and tMultDone) then
				sActiveAbsorbs[tBar] = nil;
			end
			VUHDO_smoothPaintAbsorb(tBar);
		end
	end
end



sDriver:SetScript("OnUpdate", function(_, aElapsed)
	VUHDO_updateSmoothBars(aElapsed);
end);



--
function VUHDO_setAbsorbMultInstant(aHlBar, aMult)
	if (aHlBar == nil or aHlBar == VuhDoDummyStatusBar) then
		return;
	end

	if ((aMult or 0) < 0) then
		aMult = 0;
	end
	aHlBar["vuhdoAbsorbMultCur"] = aMult;
	aHlBar["vuhdoAbsorbMultTarget"] = aMult;
end



-- Smooth absorb/max so lap frame (frac of each 1×) and ladder color animate past 2×.
function VUHDO_setAbsorbMultSmoothed(aHlBar, aMult)
	local tEps;

	if (aHlBar == nil or aHlBar == VuhDoDummyStatusBar) then
		return;
	end

	if ((aMult or 0) < 0) then
		aMult = 0;
	end

	if (not VUHDO_barIsSmoothEnabled(aHlBar)) then
		VUHDO_setAbsorbMultInstant(aHlBar, aMult);
		return;
	end

	tEps = VUHDO_SMOOTH_CLOSE_EPS * 0.05;
	if (aHlBar["vuhdoAbsorbMultCur"] == nil) then
		aHlBar["vuhdoAbsorbMultCur"] = aMult;
		aHlBar["vuhdoAbsorbMultTarget"] = aMult;
		return;
	end

	aHlBar["vuhdoAbsorbMultTarget"] = aMult;
	if (abs(aHlBar["vuhdoAbsorbMultCur"] - aMult) <= tEps) then
		aHlBar["vuhdoAbsorbMultCur"] = aMult;
		return;
	end

	-- Keep OnUpdate alive when ≤1× width is already capped at 100%.
	sActiveAbsorbs[aHlBar] = true;
end



--
function VUHDO_setAbsorbWidthInstant(aHlBar, aWidthPct)
	if (aHlBar == nil or aHlBar == VuhDoDummyStatusBar) then
		return;
	end

	aWidthPct = VUHDO_smoothClampValue(aWidthPct);
	sActiveAbsorbs[aHlBar] = nil;
	aHlBar["vuhdoAbsorbWidthCur"] = aWidthPct;
	aHlBar["vuhdoAbsorbWidthTarget"] = aWidthPct;
	if (aWidthPct <= 0) then
		VUHDO_setAbsorbMultInstant(aHlBar, 0);
	end
	VUHDO_smoothPaintAbsorb(aHlBar);
end



--
function VUHDO_setAbsorbWidthSmoothed(aHlBar, aWidthPct)
	local tMultEps;

	if (aHlBar == nil or aHlBar == VuhDoDummyStatusBar) then
		return;
	end

	aWidthPct = VUHDO_smoothClampValue(aWidthPct);

	if (not VUHDO_barIsSmoothEnabled(aHlBar)) then
		VUHDO_setAbsorbWidthInstant(aHlBar, aWidthPct);
		return;
	end

	tMultEps = VUHDO_SMOOTH_CLOSE_EPS * 0.05;
	if (aHlBar["vuhdoAbsorbWidthCur"] == nil) then
		aHlBar["vuhdoAbsorbWidthCur"] = aWidthPct;
		aHlBar["vuhdoAbsorbWidthTarget"] = aWidthPct;
		if (aHlBar["vuhdoAbsorbMultTarget"] == nil
				or abs((aHlBar["vuhdoAbsorbMultCur"] or 0) - aHlBar["vuhdoAbsorbMultTarget"])
					<= tMultEps) then
			sActiveAbsorbs[aHlBar] = nil;
		end
		return;
	end

	aHlBar["vuhdoAbsorbWidthTarget"] = aWidthPct;
	if (abs(aHlBar["vuhdoAbsorbWidthCur"] - aWidthPct) <= VUHDO_SMOOTH_CLOSE_EPS) then
		aHlBar["vuhdoAbsorbWidthCur"] = aWidthPct;
		if (aHlBar["vuhdoAbsorbMultTarget"] == nil
				or abs((aHlBar["vuhdoAbsorbMultCur"] or 0) - aHlBar["vuhdoAbsorbMultTarget"])
					<= tMultEps) then
			sActiveAbsorbs[aHlBar] = nil;
		end
		return;
	end

	sActiveAbsorbs[aHlBar] = true;
end



--
function VUHDO_setHealthBarValueInstant(aBar, aValue)
	if (aBar == nil or aBar == VuhDoDummyStatusBar) then
		return;
	end

	aValue = VUHDO_smoothClampValue(aValue);
	sActiveBars[aBar] = nil;
	aBar["vuhdoSmoothCur"] = aValue;
	aBar["vuhdoSmoothTarget"] = aValue;

	VUHDO_setAbsorbWidthInstant(aBar, 0);

	aBar["vuhdoOverlay"] = nil;
	aBar["vuhdoOnSmoothStep"] = nil;

	if (aBar["SetValueInstant"] ~= nil) then
		aBar["SetValueInstant"](aBar, aValue);
	else
		aBar["SetValue"](aBar, aValue);
	end
end



-- Always wrap HP SetValue. Live-read SCALING.isSmooth (aPanelNum from redraw).
function VUHDO_setHealthBarSmooth(aBar, aPanelNum)
	if (aBar == nil or aBar == VuhDoDummyStatusBar) then
		return;
	end

	aBar["vuhdoSmoothPanel"] = aPanelNum;
	aBar["vuhdoOverlay"] = nil;
	aBar["vuhdoOnSmoothStep"] = nil;
	sActiveAbsorbs[aBar] = nil;
	aBar["vuhdoAbsorbWidthCur"] = nil;
	aBar["vuhdoAbsorbWidthTarget"] = nil;
	aBar["vuhdoAbsorbMultCur"] = nil;
	aBar["vuhdoAbsorbMultTarget"] = nil;

	if (aBar["SetValue"] ~= VUHDO_barSetSmoothedValue) then
		if (aBar["SetValueInstant"] == nil) then
			aBar["SetValueInstant"] = aBar["SetValue"];
		end
		aBar["SetValue"] = VUHDO_barSetSmoothedValue;
	end

	if (aBar["vuhdoSmoothCur"] == nil) then
		aBar["vuhdoSmoothCur"] = aBar["value"] or 0;
		aBar["vuhdoSmoothTarget"] = aBar["vuhdoSmoothCur"];
	end
end
