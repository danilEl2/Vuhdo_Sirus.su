-- Sirus healer skin presets (Disc / Holy Pala / Resto).
-- Seeded into VUHDO_PROFILES and applicable in-place to the current setup.
-- Plan: HEALBOT_TRANSFER_TO_VUHDO.md P1 + Plan update Vuhdo.md §14–15.

VUHDO_SIRUS_PRESET_VERSION = 1;

local tinsert = table.insert;
local ipairs = ipairs;
local strlen = strlen;

local function VUHDO_sirusAbsorbColorTurquoise()
	return {
		["R"] = 0.66,
		["G"] = 0.93,
		["B"] = 1,
		["O"] = 0.78,
		["TR"] = 1,
		["TG"] = 1,
		["TB"] = 1,
		["TO"] = 1,
		["useText"] = false,
		["useBackground"] = true,
		["useOpacity"] = true
	};
end

local function VUHDO_sirusAbsorbColorFull()
	return {
		["R"] = 0.36,
		["G"] = 0.72,
		["B"] = 0.83,
		["O"] = 0.42,
		["TR"] = 1,
		["TG"] = 1,
		["TB"] = 1,
		["TO"] = 1,
		["useText"] = false,
		["useBackground"] = true,
		["useOpacity"] = true
	};
end

local function VUHDO_sirusAbsorbColorOver()
	return {
		["R"] = 0.2,
		["G"] = 1,
		["B"] = 1,
		["O"] = 0.92,
		["TR"] = 1,
		["TG"] = 1,
		["TB"] = 1,
		["TO"] = 1,
		["useText"] = false,
		["useBackground"] = true,
		["useOpacity"] = true
	};
end

-- Build SLOTS array + SLOTCFG for up to 9 HoT icons.
local function VUHDO_sirusMakeHotSlots(aSpellList)
	local tSlots = {};
	local tCfg = {};
	local tCnt, tSpell;

	for tCnt = 1, 9 do
		tSpell = aSpellList[tCnt];
		if (tSpell ~= nil and strlen(tSpell) > 0) then
			tSlots[tCnt] = tSpell;
			tCfg["" .. tCnt] = {
				["mine"] = true,
				["others"] = VUHDO_EXCLUSIVE_HOTS[tSpell] ~= nil
			};
		else
			tCfg["" .. tCnt] = {
				["mine"] = true,
				["others"] = false
			};
		end
	end

	return tSlots, tCfg;
end

-- Preset definitions (stable English profile names).
local function VUHDO_sirusPresetDefs()
	return {
		{
			["name"] = "Disc Priest Sirus",
			["class"] = "PRIEST",
			["showShieldAbsorb"] = true,
			["hots"] = {
				VUHDO_SPELL_ID_POWERWORD_SHIELD,
				VUHDO_SPELL_ID_RENEW,
				VUHDO_SPELL_ID_PRAYER_OF_MENDING,
				VUHDO_SPELL_ID_GRACE,
				VUHDO_SPELL_ID_DIVINE_AEGIS,
				VUHDO_SPELL_ID_PAIN_SUPPRESSION,
				VUHDO_SPELL_ID_GUARDIAN_SPIRIT
			}
		},
		{
			["name"] = "Holy Pala Sirus",
			["class"] = "PALADIN",
			["showShieldAbsorb"] = false,
			["hots"] = {
				VUHDO_SPELL_ID_BUFF_BEACON_OF_LIGHT,
				VUHDO_SPELL_ID_SACRED_SHIELD,
				VUHDO_SPELL_ID_FLASH_OF_LIGHT,
				VUHDO_SPELL_ID_HAND_OF_GOD,
				VUHDO_SPELL_ID_GODS_GRACE,
				VUHDO_SPELL_ID_RESIDUAL_SHINE,
				VUHDO_SPELL_ID_COVER_OF_LIGHT,
				VUHDO_SPELL_ID_AURA_MASTERY,
				VUHDO_SPELL_ID_DIVINE_GUARDIAN
			}
		},
		{
			["name"] = "Resto Druid Sirus",
			["class"] = "DRUID",
			["showShieldAbsorb"] = false,
			["hots"] = {
				VUHDO_SPELL_ID_REJUVENATION,
				VUHDO_SPELL_ID_REGROWTH,
				VUHDO_SPELL_ID_LIFEBLOOM,
				VUHDO_SPELL_ID_WILD_GROWTH,
				VUHDO_SPELL_ID_THE_GIFT_OF_ISERA,
				VUHDO_SPELL_ID_FLOWERING_PERIOD,
				VUHDO_SPELL_ID_BLOSSOMING,
				VUHDO_SPELL_ID_RENEWAL_SIRUS
			}
		},
		{
			["name"] = "Resto Shaman Sirus",
			["class"] = "SHAMAN",
			["showShieldAbsorb"] = false,
			["hots"] = {
				VUHDO_SPELL_ID_RIPTIDE,
				VUHDO_SPELL_ID_EARTHLIVING,
				VUHDO_SPELL_ID_BUFF_EARTH_SHIELD,
				VUHDO_SPELL_ID_HEALING_RAIN_SIRUS,
				VUHDO_SPELL_ID_PRIMEVAL_MOISTURE,
				VUHDO_SPELL_ID_ANCESTRAL_HEALING
			}
		}
	};
end

-- Patch CONFIG + PANEL_SETUP with preset deltas (mutates arguments).
local function VUHDO_sirusPatchSetup(aConfig, aPanelSetup, aDef)
	local tSlots, tCfg;
	local tColors;

	if (aConfig == nil or aPanelSetup == nil or aDef == nil) then
		return;
	end

	aConfig["SHOW_ABSORBS"] = true;
	aConfig["SHOW_INCOMING"] = true;
	aConfig["SHOW_OWN_INCOMING"] = true;

	if (aPanelSetup["BAR_COLORS"] == nil) then
		aPanelSetup["BAR_COLORS"] = {};
	end
	tColors = aPanelSetup["BAR_COLORS"];
	tColors["ABSORBS"] = VUHDO_sirusAbsorbColorTurquoise();
	tColors["ABSORBS_FULL"] = VUHDO_sirusAbsorbColorFull();
	tColors["ABSORBS_OVER"] = VUHDO_sirusAbsorbColorOver();

	if (aPanelSetup["HOTS"] == nil) then
		aPanelSetup["HOTS"] = {};
	end
	aPanelSetup["HOTS"]["showShieldAbsorb"] = aDef["showShieldAbsorb"] and true or false;

	tSlots, tCfg = VUHDO_sirusMakeHotSlots(aDef["hots"]);
	aPanelSetup["HOTS"]["SLOTS"] = tSlots;
	aPanelSetup["HOTS"]["SLOTCFG"] = tCfg;
end

local function VUHDO_sirusBuildProfileFromLive(aDef)
	local tProfile = {
		["NAME"] = aDef["name"],
		["LOCKED"] = false,
		["IS_SIRUS_FACTORY"] = true,
		["SIRUS_PRESET_VERSION"] = VUHDO_SIRUS_PRESET_VERSION,
		["ORIGINATOR_CLASS"] = aDef["class"],
		["ORIGINATOR_TOON"] = "*SirusPreset*",
		["CONFIG"] = VUHDO_deepCopyTable(VUHDO_CONFIG),
		["PANEL_SETUP"] = VUHDO_deepCopyTable(VUHDO_PANEL_SETUP),
		["POWER_TYPE_COLORS"] = VUHDO_deepCopyTable(VUHDO_POWER_TYPE_COLORS),
		["INDICATOR_CONFIG"] = VUHDO_deepCopyTable(VUHDO_INDICATOR_CONFIG)
	};

	VUHDO_sirusPatchSetup(tProfile["CONFIG"], tProfile["PANEL_SETUP"], aDef);
	return tProfile;
end

local function VUHDO_sirusRefreshFactoryProfile(aProfile, aDef)
	if (aProfile["CONFIG"] == nil) then
		aProfile["CONFIG"] = VUHDO_deepCopyTable(VUHDO_CONFIG);
	end
	if (aProfile["PANEL_SETUP"] == nil) then
		aProfile["PANEL_SETUP"] = VUHDO_deepCopyTable(VUHDO_PANEL_SETUP);
	end

	VUHDO_sirusPatchSetup(aProfile["CONFIG"], aProfile["PANEL_SETUP"], aDef);
	aProfile["IS_SIRUS_FACTORY"] = true;
	aProfile["SIRUS_PRESET_VERSION"] = VUHDO_SIRUS_PRESET_VERSION;
	aProfile["ORIGINATOR_CLASS"] = aDef["class"];
	aProfile["ORIGINATOR_TOON"] = "*SirusPreset*";
end

-- Install / update factory profiles in VUHDO_PROFILES (SavedVariables).
-- aForce: recreate factory profiles from live + deltas even if version matches.
function VUHDO_seedSirusPresets(aForce)
	local tDefs, tDef, tIndex, tExisting;
	local tAdded = 0;
	local tUpdated = 0;

	if (VUHDO_CONFIG == nil or VUHDO_PANEL_SETUP == nil) then
		return 0, 0;
	end

	if (VUHDO_PROFILES == nil) then
		VUHDO_PROFILES = {};
	end

	tDefs = VUHDO_sirusPresetDefs();
	for _, tDef in ipairs(tDefs) do
		tIndex, tExisting = VUHDO_getProfileNamed(tDef["name"]);
		if (tExisting == nil) then
			tinsert(VUHDO_PROFILES, VUHDO_sirusBuildProfileFromLive(tDef));
			tAdded = tAdded + 1;
		elseif (tExisting["IS_SIRUS_FACTORY"]) then
			if (aForce or (tExisting["SIRUS_PRESET_VERSION"] or 0) < VUHDO_SIRUS_PRESET_VERSION) then
				if (aForce) then
					VUHDO_PROFILES[tIndex] = VUHDO_sirusBuildProfileFromLive(tDef);
				else
					VUHDO_sirusRefreshFactoryProfile(tExisting, tDef);
				end
				tUpdated = tUpdated + 1;
			end
		end
	end

	return tAdded, tUpdated;
end

local function VUHDO_sirusFindDefForClass(aClass)
	local tDefs, tDef;
	tDefs = VUHDO_sirusPresetDefs();
	for _, tDef in ipairs(tDefs) do
		if (tDef["class"] == aClass) then
			return tDef;
		end
	end
	return nil;
end

-- Apply healer preset deltas to the current character setup (no full profile swap).
function VUHDO_applySirusPresetForClass(aClass)
	local tDef = VUHDO_sirusFindDefForClass(aClass or VUHDO_PLAYER_CLASS);
	if (tDef == nil) then
		VUHDO_Msg(VUHDO_I18N_SIRUS_PRESET_NO_CLASS or "No Sirus healer preset for this class.", 1, 0.4, 0.4);
		return false;
	end

	VUHDO_sirusPatchSetup(VUHDO_CONFIG, VUHDO_PANEL_SETUP, tDef);
	VUHDO_fixHotSettings();
	VUHDO_initFromSpellbook();

	if (VUHDO_setAbsorbEnabled ~= nil) then
		VUHDO_setAbsorbEnabled();
	end
	if (VUHDO_healCommAdapterInitBurst ~= nil) then
		VUHDO_healCommAdapterInitBurst();
	end
	if (VUHDO_setLhcEnabled ~= nil) then
		VUHDO_setLhcEnabled();
	end

	VUHDO_reloadUI();
	VUHDO_Msg((VUHDO_I18N_SIRUS_PRESET_APPLIED or "Applied Sirus preset: ") .. tDef["name"]);
	return true;
end

function VUHDO_getSirusPresetNameForClass(aClass)
	local tDef = VUHDO_sirusFindDefForClass(aClass or VUHDO_PLAYER_CLASS);
	if (tDef == nil) then
		return nil;
	end
	return tDef["name"];
end
