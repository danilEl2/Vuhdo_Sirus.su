VUHDO_COMBO_MAX_ENTRIES = 10000;

local floor = floor;
local mod = mod;
local tonumber = tonumber;
local strlen = strlen;
local strsub = strsub;
local GetLocale = GetLocale;
local InCombatLockdown = InCombatLockdown;
local sIsNotInChina = GetLocale() ~= "zhCN" and GetLocale() ~= "zhTW" and GetLocale() ~= "koKR";
local sIsManaBar;

-----------------------------------------------------------------------
local VUHDO_getNumbersFromString;

local VUHDO_CONFIG = {};
local VUHDO_PANEL_SETUP = {};
local VUHDO_USER_CLASS_COLORS = {};
function VUHDO_guiToolboxInitBurst()
	VUHDO_getNumbersFromString = VUHDO_GLOBAL["VUHDO_getNumbersFromString"];

	VUHDO_CONFIG = VUHDO_GLOBAL["VUHDO_CONFIG"];
	VUHDO_PANEL_SETUP = VUHDO_GLOBAL["VUHDO_PANEL_SETUP"];
	VUHDO_USER_CLASS_COLORS = VUHDO_GLOBAL["VUHDO_USER_CLASS_COLORS"];

	sIsManaBar = VUHDO_INDICATOR_CONFIG["BOUQUETS"]["MANA_BAR"] ~= "";
end
------------------------------------------------------------------------

--
function VUHDO_mayMoveHealPanels()
	return VUHDO_IS_PANEL_CONFIG or not VUHDO_CONFIG["LOCK_PANELS"];
end

--
function VUHDO_isConfigPanelShowing()
	return VUHDO_IS_PANEL_CONFIG and not VUHDO_CONFIG_SHOW_RAID;
end

--
function VUHDO_getComponentPanelNum(aComponent)
	return VUHDO_getNumbersFromString(aComponent:GetName(), 1)[1];
end

--
local tX, tY;
function VUHDO_getAnchorCoords(aPanel, anOrientation, aScaleDiff)

	if (anOrientation == "TOP") then
		tX = (aPanel:GetRight() + aPanel:GetLeft()) * 0.5;
		tY = aPanel:GetTop();
	elseif (anOrientation == "BOTTOM") then
		tX = (aPanel:GetRight() + aPanel:GetLeft()) * 0.5;
		tY = aPanel:GetBottom();
	elseif (anOrientation == "LEFT") then
		tX = aPanel:GetLeft();
		tY = (aPanel:GetBottom() + aPanel:GetTop()) * 0.5;
	elseif (anOrientation == "RIGHT") then
		tX = aPanel:GetRight();
		tY = (aPanel:GetBottom() + aPanel:GetTop()) * 0.5;
	elseif (anOrientation == "TOPRIGHT") then
		tX = aPanel:GetRight();
		tY = aPanel:GetTop();
	elseif (anOrientation == "BOTTOMLEFT") then
		tX = aPanel:GetLeft();
		tY = aPanel:GetBottom();
	elseif (anOrientation == "BOTTOMRIGHT") then
		tX = aPanel:GetRight();
		tY = aPanel:GetBottom();
	else -- TOPLEFT
		tX = aPanel:GetLeft();
		tY = aPanel:GetTop();
	end

	return (tX or 0) / aScaleDiff, (tY or 0) / aScaleDiff;
end

--
function VUHDO_isLooseOrderingShowing(aPanelNum)
	return VUHDO_PANEL_SETUP[aPanelNum]["MODEL"]["ordering"] ~= 0 -- VUHDO_ORDERING_STRICT
	and (not VUHDO_IS_PANEL_CONFIG or VUHDO_CONFIG_SHOW_RAID);
end
local VUHDO_isLooseOrderingShowing = VUHDO_isLooseOrderingShowing;

--
function VUHDO_isTableHeadersShowing(aPanelNum)
	return not VUHDO_isLooseOrderingShowing(aPanelNum) and VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["showHeaders"] and
	not VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["alignBottom"];
end

--
function VUHDO_isTableFootersShowing(aPanelNum)
	return not VUHDO_isLooseOrderingShowing(aPanelNum) and VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["showHeaders"] and
	VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["alignBottom"];
end

--
function VUHDO_isTableHeaderOrFooter(aPanelNum)
	return not VUHDO_isLooseOrderingShowing(aPanelNum) and VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["showHeaders"];
end

---
function VUHDO_toggleMenu(aPanel)
	if (aPanel:IsShown()) then
		aPanel:Hide();
	else
		aPanel:Show();
	end
end

--
local tPanelName;
function VUHDO_getPanelNum(aPanel)
	tPanelName = aPanel:GetName();
	return tonumber(strsub(tPanelName, -2)) or tonumber(strsub(tPanelName, -1)) or 1;
end

--
function VUHDO_getClassColor(anInfo)
	-- Nil-safe for Sirus classes (e.g. Demon Hunter) / unknown race tokens (#33).
	if (anInfo == nil) then
		return VUHDO_USER_CLASS_COLORS[VUHDO_ID_PETS];
	end
	return VUHDO_USER_CLASS_COLORS[anInfo["classId"]] or VUHDO_USER_CLASS_COLORS[VUHDO_ID_PETS];
end

--
function VUHDO_getClassColorByModelId(aModelId)
	return VUHDO_USER_CLASS_COLORS[aModelId] or VUHDO_USER_CLASS_COLORS[VUHDO_ID_PETS];
end

--
function VUHDO_getManaBarHeight(aPanelNum)
	if (sIsManaBar) then
		return VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["manaBarHeight"];
	else
		return 0;
	end
end
local VUHDO_getManaBarHeight = VUHDO_getManaBarHeight;

--
function VUHDO_getHealthBarHeight(aPanelNum)
	return VUHDO_PANEL_SETUP[aPanelNum]["SCALING"]["barHeight"] - VUHDO_getManaBarHeight(aPanelNum);
end

--
function VUHDO_getDiffColor(aBaseColor, aModColor)
	if (aModColor["useText"]) then
		aBaseColor["useText"] = true;
		aBaseColor["TR"], aBaseColor["TG"], aBaseColor["TB"], aBaseColor["TO"] = aModColor["TR"], aModColor["TG"],
			aModColor["TB"], aModColor["TO"];
	end

	if (aModColor["useBackground"]) then
		aBaseColor["useBackground"] = true;
		aBaseColor["R"], aBaseColor["G"], aBaseColor["B"] = aModColor["R"], aModColor["G"], aModColor["B"];
	end

	if (aModColor["useOpacity"]) then
		aBaseColor["useOpacity"] = true;
		aBaseColor["O"], aBaseColor["TO"] = aModColor["O"], aModColor["TO"];
	end

	return aBaseColor;
end

--
function VUHDO_brightenTextColor(aColor, aSummand)
	aColor["TR"], aColor["TG"], aColor["TB"] = aColor["TR"] + aSummand, aColor["TG"] + aSummand, aColor["TB"] + aSummand;
	return aColor;
end

-- Bitmap ist 256*256 pixel mit 16 (4*4) Icons (je 64*64 pixel)
local tLeft, tTop;
function VUHDO_setRaidTargetIconTexture(aTexture, anIndex)
	anIndex = anIndex - 1;
	tLeft = mod(anIndex, 4) * 0.25;
	tTop = floor(anIndex / 4) * 0.25;
	aTexture:SetTexCoord(tLeft, tLeft + 0.25, tTop, tTop + 0.25);
end

--
local tMX, tMY;
function VUHDO_getMouseCoords()
	tMX, tMY = GetCursorPosition();
	return tMX / UIParent:GetEffectiveScale(), tMY / UIParent:GetEffectiveScale();
end

-- Liefert sicheren Fontnamen. Falls in LSM nicht (mehr) vorhanden oder
-- in asiatischem Land den Standard-Font zur�ckliefern. Genauso wenn als Argument nil geliefert wurde
local tFontInfo;
function VUHDO_getFont(aFont)
	if (strlen(aFont or "") > 0 and sIsNotInChina) then
		for _, tFontInfo in pairs(VUHDO_FONTS) do
			if (aFont == tFontInfo[1]) then
				return aFont;
			end
		end
	end

	return GameFontNormal:GetFont();
end

-- Safe Blizzard-frame hide (#30 / HealBot parity): reparent under a hidden
-- frame instead of UnregisterAllEvents. Sirus party/player/target frames can
-- break when stripped of events; ShowPartyFrame may also be missing.
local sBlizzHideParent = CreateFrame("Frame");
sBlizzHideParent:Hide();
local sBlizzOrigParents = {};
local sShowPartyFrameHooked = false;
VUHDO_BLIZZ_FRAMES_PENDING = false;

local function VUHDO_captureBlizzParent(aFrame)
	if (aFrame ~= nil and sBlizzOrigParents[aFrame] == nil) then
		sBlizzOrigParents[aFrame] = aFrame:GetParent();
	end
end

local function VUHDO_safeHideBlizzFrame(aFrame)
	if (aFrame == nil) then
		return;
	end
	VUHDO_captureBlizzParent(aFrame);
	aFrame:SetParent(sBlizzHideParent);
	aFrame:Hide();
end

local function VUHDO_safeShowBlizzFrame(aFrame, anDoShow)
	if (aFrame == nil) then
		return;
	end
	local tParent = sBlizzOrigParents[aFrame];
	if (tParent ~= nil) then
		aFrame:SetParent(tParent);
	end
	if (anDoShow ~= false) then
		aFrame:Show();
	end
end

--
local function VUHDO_hidePartyFrame()
	local tCnt;
	HIDE_PARTY_INTERFACE = "1";

	if ((not sShowPartyFrameHooked) and type(ShowPartyFrame) == "function") then
		sShowPartyFrameHooked = true;
		hooksecurefunc("ShowPartyFrame", function()
			if (VUHDO_CONFIG == nil or not VUHDO_CONFIG["BLIZZ_UI_HIDE_PARTY"]) then
				return;
			end
			if (not InCombatLockdown()) then
				for tCnt = 1, 4 do
					VUHDO_safeHideBlizzFrame(VUHDO_GLOBAL["PartyMemberFrame" .. tCnt]);
				end
			end
		end);
	end

	for tCnt = 1, 4 do
		VUHDO_safeHideBlizzFrame(VUHDO_GLOBAL["PartyMemberFrame" .. tCnt]);
	end
end

--
local function VUHDO_showPartyFrame()
	local tCnt;
	HIDE_PARTY_INTERFACE = "0";

	for tCnt = 1, 4 do
		local tPartyFrame = VUHDO_GLOBAL["PartyMemberFrame" .. tCnt];
		VUHDO_safeShowBlizzFrame(tPartyFrame, GetPartyMember(tCnt) ~= nil);
	end
end

--
local function VUHDO_hidePlayerFrame()
	VUHDO_safeHideBlizzFrame(PlayerFrame);
end

--
local function VUHDO_showPlayerFrame()
	VUHDO_safeShowBlizzFrame(PlayerFrame, true);
end

--
local function VUHDO_hidePetFrame()
	VUHDO_safeHideBlizzFrame(PetFrame);
end

--
local function VUHDO_showPetFrame()
	VUHDO_safeShowBlizzFrame(PetFrame, true);
end

--
local function VUHDO_hideFocusFrame()
	VUHDO_safeHideBlizzFrame(FocusFrame);
end

--
local function VUHDO_showFocusFrame()
	VUHDO_safeShowBlizzFrame(FocusFrame, true);
end

--
local function VUHDO_hideTargetFrame()
	VUHDO_safeHideBlizzFrame(TargetFrame);
	VUHDO_safeHideBlizzFrame(TargetFrameToT);
	VUHDO_safeHideBlizzFrame(FocusFrameToT);
	if (ComboFrame ~= nil) then
		ComboFrame:ClearAllPoints();
	end
end

--
local function VUHDO_showTargetFrame()
	VUHDO_safeShowBlizzFrame(TargetFrame, true);
	VUHDO_safeShowBlizzFrame(TargetFrameToT, true);
	VUHDO_safeShowBlizzFrame(FocusFrameToT, true);
	if (ComboFrame ~= nil) then
		ComboFrame:SetPoint("TOPRIGHT", "TargetFrame", "TOPRIGHT", -44, -9);
	end
end

--
local function VUHDO_hideBlizzParty()
	VUHDO_hidePartyFrame();
end

--
local function VUHDO_showBlizzParty()
	VUHDO_showPartyFrame();
end

--
local function VUHDO_hideBlizzPlayer()
	VUHDO_hidePlayerFrame();
end

--
local function VUHDO_showBlizzPlayer()
	VUHDO_showPlayerFrame();
end

--
local function VUHDO_hideBlizzTarget()
	VUHDO_hideTargetFrame();
end

--
local function VUHDO_showBlizzTarget()
	VUHDO_showTargetFrame();
end

--
local function VUHDO_hideBlizzPet()
	VUHDO_hidePetFrame();
end

--
local function VUHDO_showBlizzPet()
	VUHDO_showPetFrame();
end

--
local function VUHDO_hideBlizzFocus()
	VUHDO_hideFocusFrame();
end

--
local function VUHDO_showBlizzFocus()
	VUHDO_showFocusFrame();
end

--
function VUHDO_initBlizzFrames()
	if (InCombatLockdown()) then
		VUHDO_BLIZZ_FRAMES_PENDING = true;
		return;
	end
	VUHDO_BLIZZ_FRAMES_PENDING = false;

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_PARTY"]) then
		VUHDO_hideBlizzParty();
	else
		VUHDO_showBlizzParty();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_PLAYER"]) then
		VUHDO_hideBlizzPlayer();
	else
		VUHDO_showBlizzPlayer();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_TARGET"]) then
		VUHDO_hideBlizzTarget();
	else
		VUHDO_showBlizzTarget();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_PET"]) then
		VUHDO_hideBlizzPet();
	else
		VUHDO_showBlizzPet();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_FOCUS"]) then
		VUHDO_hideBlizzFocus();
	else
		VUHDO_showBlizzFocus();
	end
end

--
function VUHDO_initHideBlizzFrames()
	if (InCombatLockdown()) then
		VUHDO_BLIZZ_FRAMES_PENDING = true;
		return;
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_PARTY"]) then
		VUHDO_hideBlizzParty();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_PLAYER"]) then
		VUHDO_hideBlizzPlayer();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_TARGET"]) then
		VUHDO_hideBlizzTarget();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_PET"]) then
		VUHDO_hideBlizzPet();
	end

	if (VUHDO_CONFIG["BLIZZ_UI_HIDE_FOCUS"]) then
		VUHDO_hideBlizzFocus();
	end
end

--
local tOldX, tOldY;
function VUHDO_isDifferentButtonPoint(aRegion, aPointX, aPointY)
	_, _, _, tOldX, tOldY = aRegion:GetPoint();
	if (tOldX ~= nil) then
		tOldX = floor(tOldX + 0.5);
		tOldY = floor(tOldY + 0.5);
	end
	return aPointX ~= tOldX or aPointY ~= tOldY;
end

--
local tFontHeight;
function VUHDO_lnfPatchFont(aComponent, aLabelName)
	if (not sIsNotInChina) then
		VUHDO_GLOBAL[aComponent:GetName() .. aLabelName]:SetFont(VUHDO_OPTIONS_FONT_NAME, 12);
	end
end

--
function VUHDO_isConfigDemoUsers()
	return VUHDO_IS_PANEL_CONFIG and VUHDO_CONFIG_SHOW_RAID and VUHDO_CONFIG_TEST_USERS > 0;
end

--
local tFile;
function VUHDO_setLlcStatusBarTexture(aStatusBar, aTextureName)
	tFile = VUHDO_LibSharedMedia:Fetch('statusbar', aTextureName);
	if (tFile ~= nil) then
		aStatusBar:SetStatusBarTexture(tFile);
	end
end
