-- ------------------------------------------------------------ --
-- Addon: GreyOnCooldown                                        --
--                                                              --
-- Version: 2.0.3                                               --
-- WoW Game Version: 1.60.1                                     --
-- Author: Millán - Sanguino                                    --
--                                                              --
-- License: GNU GENERAL PUBLIC LICENSE, Version 3, 29 June 2007 --
-- ------------------------------------------------------------ --

GreyOnCooldown = LibStub("AceAddon-3.0"):NewAddon("GreyOnCooldown", "AceConsole-3.0")

local AceConfig = LibStub("AceConfig-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")
local AceDB = LibStub("AceDB-3.0")
local AceDBOptions = LibStub("AceDBOptions-3.0")

GreyOnCooldown.frame = GreyOnCooldown.frame or CreateFrame("Frame", "GreyOnCooldownFrame")

function GreyOnCooldown:OnEvent(event, ...) -- functions created in "object:method"-style have an implicit first parameter of "self", which points to object
	GreyOnCooldown[event](GreyOnCooldown, ...) -- route event parameters to GreyOnCooldown:event methods
end
GreyOnCooldown.frame:SetScript("OnEvent", GreyOnCooldown.OnEvent)

local L = LibStub("AceLocale-3.0"):GetLocale("GreyOnCooldown")

local _G = _G
local _
local STANDARD_EPSILON = 0.001
local type = type
local pairs = pairs
local ipairs = ipairs
local next = next
local InCombatLockdown = InCombatLockdown
local GetActionInfo = GetActionInfo
local GetPetActionInfo = GetPetActionInfo
local GetPetActionSlotUsable = GetPetActionSlotUsable
local GetPetActionCooldown = GetPetActionCooldown
local C_ActionBar_IsUsableAction = C_ActionBar.IsUsableAction
local C_ActionBar_GetActionCooldown = C_ActionBar.GetActionCooldown
local C_ActionBar_GetActionCooldownDuration = C_ActionBar.GetActionCooldownDuration
local C_Item_GetItemCooldown = C_Item.GetItemCooldown
local C_Spell_IsSpellUsable = C_Spell.IsSpellUsable
local C_Spell_GetSpellCooldown = C_Spell.GetSpellCooldown
local C_Spell_GetSpellCooldownDuration = C_Spell.GetSpellCooldownDuration
local C_Spell_IsAutoRepeatSpell = C_Spell.IsAutoRepeatSpell

-- Default settings
GreyOnCooldown.defaults = {
	profile = {
		enabled = true,
		disabledConsoleStatusMessages = false,
		disabledAddonCompartmentIntegration = false,
		desaturateUnusableActions = true,
		desaturateActionsWithoutResources = false,
		desaturatePetActionButtons = true
	}
}

-- Global variables
GreyOnCooldown.VERSION = "2.0.3"
GreyOnCooldown.GCD = 2.00
GreyOnCooldown.NUM_ACTIONBAR_BUTTONS = NUM_ACTIONBAR_BUTTONS or 12
GreyOnCooldown.NUM_PET_ACTION_SLOTS = NUM_PET_ACTION_SLOTS or 10
GreyOnCooldown.WandSpellId = 5019
GreyOnCooldown.IsWandShooting = false
GreyOnCooldown.WandShootingMinGrace = 0.75
GreyOnCooldown.WandShootingRefreshWindow = 0.50
GreyOnCooldown.WandShootingCheckTime = 10
GreyOnCooldown.LastWandShot = GetTime() - GreyOnCooldown.GCD - 1
GreyOnCooldown.RelatedActionSpells = {}
GreyOnCooldown.RegisteredActionSpells = {}
GreyOnCooldown.CheckAddonsWindowTime = 90
GreyOnCooldown.CheckAddonsTickTime = 4
GreyOnCooldown.CheckAddonsTicker = nil
GreyOnCooldown.AddonLABIsPresent = nil
GreyOnCooldown.AddonBT4IsPresent = nil
GreyOnCooldown.AddonDominosIsPresent = nil
GreyOnCooldown.AddonConsolePortIsPresent = nil
GreyOnCooldown.LABButtonsTable = {}
GreyOnCooldown.LABMethodHooks = {}
GreyOnCooldown.LABPendingButtonUpdates = {}
GreyOnCooldown.LABButtonUpdateScheduled = false
GreyOnCooldown.ConsolePortPetRings = {}
GreyOnCooldown.GamepadUIIsActive = false
GreyOnCooldown.GamepadButtonsTable = {}
GreyOnCooldown.GamepadActionBarKeys = { "topBar", "leftBar", "rightBar", "bottomBar", "stanceBar" }
GreyOnCooldown.GOCLoadTimestamp = nil
GreyOnCooldown.ACIaddonData = {
	text = "GreyOnCooldown",
	icon = "Interface\\Addons\\GreyOnCooldown\\micon",
	notCheckable = true,
	func = function()
		GreyOnCooldown:ShowConfig(0)
	end
}

-- Sets up a frame and flags to defer protected functions until combat ends
local fclFrame = CreateFrame("Frame")
local delayFunc_GOC_ShowConfig = { false, 0 }
fclFrame:SetScript("OnEvent", function(self, event)
	if event=="PLAYER_REGEN_ENABLED" then
		fclFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
		if (delayFunc_GOC_ShowConfig[1]) then
			delayFunc_GOC_ShowConfig[1] = false
			GreyOnCooldown:ShowConfig(delayFunc_GOC_ShowConfig[2])
		end
	end
end)

-- First function fired
function GreyOnCooldown:OnInitialize()
	self.GOCLoadTimestamp = GetTime()
	self.db = AceDB:New("GreyOnCooldown_DB", self.defaults, true)

	self.optionsTable.args.profiles = AceDBOptions:GetOptionsTable(self.db)

	AceConfig:RegisterOptionsTable("GreyOnCooldown", self.optionsTable)

	self.db.RegisterCallback(self, "OnProfileChanged", "RefreshConfig")
	self.db.RegisterCallback(self, "OnProfileCopied", "RefreshConfig")
	self.db.RegisterCallback(self, "OnProfileReset", "RefreshConfig")

	self.optionsFramesCatId = {}
	self.optionsFrames = {}
	self.optionsFrames.general, self.optionsFramesCatId.general = AceConfigDialog:AddToBlizOptions("GreyOnCooldown", nil, nil, "general")
	self.optionsFrames.profiles, self.optionsFramesCatId.profiles = AceConfigDialog:AddToBlizOptions("GreyOnCooldown", L["Profiles"], "GreyOnCooldown", "profiles")

	self:RegisterChatCommand("GreyOnCooldown", "SlashCommand")
	self:RegisterChatCommand("GOC", "SlashCommand")

	if NUM_ACTIONBAR_BUTTONS ~= nil then
		GreyOnCooldown.NUM_ACTIONBAR_BUTTONS = NUM_ACTIONBAR_BUTTONS
	end
	if NUM_PET_ACTION_SLOTS ~= nil then
		GreyOnCooldown.NUM_PET_ACTION_SLOTS = NUM_PET_ACTION_SLOTS
	end

	if (not(self.db.profile.disabledAddonCompartmentIntegration)) then
		self:AddonCompartmentIntegration(true)
	end

	-- Start GreyOnCooldown Core
	if (self.db.profile.enabled) then
		self:Enable()
		self:MainFunction()
	else
		self:Disable()
	end
end

-- Executed after modifying, resetting or changing profiles from the profile configuration menu
function GreyOnCooldown:RefreshConfig()
	if (self:IsEnabled()) then
		if (not self.db.profile.enabled) then
			self:Disable()
			ReloadUI()
		else
			self:Enable()
			self:MainFunction()
			if (GREYONCOOLDOWN_HOOKED == self) then
				self:HookGOCPetActionButtons()
				if (self:CheckAddonBT4()) then
					self:HookGOCBT4PetActionButtons()
				end
				if (self:CheckAddonConsolePort()) then
					self:HookGOCConsolePortPetActionButtons()
				end
				self:UpdateAllActionButtons()
			end
		end
	else
		if (self.db.profile.enabled) then
			self:Enable()
			self:MainFunction()
		else
			self:Disable()
		end
	end
	self:AddonCompartmentIntegration(not self.db.profile.disabledAddonCompartmentIntegration)
end

-- Function to control the slash commands
function GreyOnCooldown:SlashCommand(str)
	local cmd, arg1 = GreyOnCooldown:GetArgs(str, 2, 1)
	cmd = strlower(cmd or "")
	arg1 = strlower(arg1 or "")
	if (cmd == "enable") or (cmd == "on") then
		if (not GreyOnCooldown:IsEnabled()) then
			GreyOnCooldown.db.profile.enabled = true
			GreyOnCooldown:Enable()
			GreyOnCooldown:MainFunction()
		end
	elseif (cmd == "disable") or (cmd == "off") then
		if (GreyOnCooldown:IsEnabled()) then
			GreyOnCooldown.db.profile.enabled = false
			GreyOnCooldown:Disable()
			ReloadUI()
		end
	elseif (cmd == "disableconsolestatusmessages") or (cmd == "disablecsm") or (cmd == "dcsm") then
		local newValue
		if (arg1 == "") or (arg1 == "toggle") then
			newValue = not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages)
		elseif (arg1 == "default") then
			newValue = GreyOnCooldown.db.defaults.profile.disabledConsoleStatusMessages
		elseif (arg1 == "on") or (arg1 == "enable") or (arg1 == "1") then
			newValue = true
		elseif (arg1 == "off") or (arg1 == "disable") or (arg1 == "0") or (arg1 == "-1") then
			newValue = false
		end
		if (newValue ~= nil) then
			if (GreyOnCooldown.db.profile.disabledConsoleStatusMessages ~= newValue) then
				GreyOnCooldown.db.profile.disabledConsoleStatusMessages = newValue
			end
			if not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) then
				GreyOnCooldown:Print("|cffd2a679" .. L['GreyOnCooldown'] .. '->disabledConsoleStatusMessages = ' .. tostring(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) .. "|r")
			end
		end
	elseif (cmd == "desaturateunusableactions") or (cmd == "desaturateua") or (cmd == "dua") then
		local newValue
		if (arg1 == "") or (arg1 == "toggle") then
			newValue = not(GreyOnCooldown.db.profile.desaturateUnusableActions)
		elseif (arg1 == "default") then
			newValue = GreyOnCooldown.db.defaults.profile.desaturateUnusableActions
		elseif (arg1 == "on") or (arg1 == "enable") or (arg1 == "1") then
			newValue = true
		elseif (arg1 == "off") or (arg1 == "disable") or (arg1 == "0") or (arg1 == "-1") then
			newValue = false
		end
		if (newValue ~= nil) then
			if (GreyOnCooldown.db.profile.desaturateUnusableActions ~= newValue) then
				GreyOnCooldown.db.profile.desaturateUnusableActions = newValue
				if (GreyOnCooldown:IsEnabled()) then
					if (GREYONCOOLDOWN_HOOKED == GreyOnCooldown) then
						GreyOnCooldown:UpdateAllActionButtons()
					end
				end
			end
			if not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) then
				GreyOnCooldown:Print("|cffd2a679" .. L['GreyOnCooldown'] .. '->desaturateUnusableActions = ' .. tostring(GreyOnCooldown.db.profile.desaturateUnusableActions) .. "|r")
			end
		end
	elseif (cmd == "desaturateactionswithoutresources") or (cmd == "desaturateawr") or (cmd == "dawr") then
		local newValue
		if (arg1 == "") or (arg1 == "toggle") then
			newValue = not(GreyOnCooldown.db.profile.desaturateActionsWithoutResources)
		elseif (arg1 == "default") then
			newValue = GreyOnCooldown.db.defaults.profile.desaturateActionsWithoutResources
		elseif (arg1 == "on") or (arg1 == "enable") or (arg1 == "1") then
			newValue = true
		elseif (arg1 == "off") or (arg1 == "disable") or (arg1 == "0") or (arg1 == "-1") then
			newValue = false
		end
		if (newValue ~= nil) then
			if (GreyOnCooldown.db.profile.desaturateActionsWithoutResources ~= newValue) then
				GreyOnCooldown.db.profile.desaturateActionsWithoutResources = newValue
				if (GreyOnCooldown:IsEnabled()) then
					if (GREYONCOOLDOWN_HOOKED == GreyOnCooldown) then
						GreyOnCooldown:UpdateAllActionButtons()
					end
				end
			end
			if not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) then
				GreyOnCooldown:Print("|cffd2a679" .. L['GreyOnCooldown'] .. '->desaturateActionsWithoutResources = ' .. tostring(GreyOnCooldown.db.profile.desaturateActionsWithoutResources) .. "|r")
			end
		end
	elseif (cmd == "desaturatepetactionbuttons") or (cmd == "desaturatepab") or (cmd == "dpab") then
		local newValue
		if (arg1 == "") or (arg1 == "toggle") then
			newValue = not(GreyOnCooldown.db.profile.desaturatePetActionButtons)
		elseif (arg1 == "default") then
			newValue = GreyOnCooldown.db.defaults.profile.desaturatePetActionButtons
		elseif (arg1 == "on") or (arg1 == "enable") or (arg1 == "1") then
			newValue = true
		elseif (arg1 == "off") or (arg1 == "disable") or (arg1 == "0") or (arg1 == "-1") then
			newValue = false
		end
		if (newValue ~= nil) then
			if (GreyOnCooldown.db.profile.desaturatePetActionButtons ~= newValue) then
				GreyOnCooldown.db.profile.desaturatePetActionButtons = newValue
				if (GreyOnCooldown:IsEnabled()) then
					if (GREYONCOOLDOWN_HOOKED == GreyOnCooldown) then
						GreyOnCooldown:HookGOCPetActionButtons()
						if (GreyOnCooldown:CheckAddonBT4()) then
							GreyOnCooldown:HookGOCBT4PetActionButtons()
						end
						if (GreyOnCooldown:CheckAddonConsolePort()) then
							GreyOnCooldown:HookGOCConsolePortPetActionButtons()
						end
					end
				end
			end
			if not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) then
				GreyOnCooldown:Print("|cffd2a679" .. L['GreyOnCooldown'] .. '->desaturatePetActionButtons = ' .. tostring(GreyOnCooldown.db.profile.desaturatePetActionButtons) .. "|r")
			end
		end
	elseif (cmd == "profiles") then
		GreyOnCooldown:ShowConfig(1)
	elseif (cmd == "help") then
		GreyOnCooldown:ShowHelp()
	else
		GreyOnCooldown:ShowConfig()
	end
end

-- Function to register/unregister the addon integration in the Blizzard AddonCompartment dropdown menu
function GreyOnCooldown:AddonCompartmentIntegration(registerState)
	if (registerState) then
		if (AddonCompartmentFrame ~= nil and self.ACIaddonData ~= nil and AddonCompartmentFrame.registeredAddons ~= nil) then
			local aciIndex
			for k, v in pairs(AddonCompartmentFrame.registeredAddons) do
				if (v == self.ACIaddonData) then
					aciIndex = k
					break
				end
			end
			if not(aciIndex) then
				AddonCompartmentFrame:RegisterAddon(self.ACIaddonData)
			end
		end
	else
		if (AddonCompartmentFrame ~= nil and self.ACIaddonData ~= nil and AddonCompartmentFrame.registeredAddons ~= nil) then
			local aciIndex
			for k, v in pairs(AddonCompartmentFrame.registeredAddons) do
				if (v == self.ACIaddonData) then
					aciIndex = k
					break
				end
			end
			if (aciIndex ~= nil) then
				table.remove(AddonCompartmentFrame.registeredAddons, aciIndex)
				AddonCompartmentFrame:UpdateDisplay()
			end
		end
	end
end

-- Print the help
function GreyOnCooldown:ShowHelp()
	GreyOnCooldown:Print('|cffd78900' .. L['GreyOnCooldown'] .. ' v' .. GreyOnCooldown.VERSION .. '|r')
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE1'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE2'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE3'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE4'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE5'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE6'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE7'] .. "|r")
	GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_HELP_LINE8'] .. "|r")
end

-- Function loaded when GreyOnCooldown is Enabled
function GreyOnCooldown:OnEnable()
	if not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) then
		DEFAULT_CHAT_FRAME:AddMessage('|cffd78900' .. L['GreyOnCooldown'] .. ' v' .. GreyOnCooldown.VERSION .. '|r ' .. L['enabled'])
	end
end

-- Function loaded when GreyOnCooldown is Disabled
function GreyOnCooldown:OnDisable()
	if not(GreyOnCooldown.db.profile.disabledConsoleStatusMessages) then
		DEFAULT_CHAT_FRAME:AddMessage('|cffd78900' .. L['GreyOnCooldown'] .. ' v' .. GreyOnCooldown.VERSION .. '|r ' .. L['disabled'])
	end
end

-- Show Options Menu
function GreyOnCooldown:ShowConfig(category)
	if InCombatLockdown() then
		delayFunc_GOC_ShowConfig[1] = true
		delayFunc_GOC_ShowConfig[2] = category
		if (not fclFrame:IsEventRegistered("PLAYER_REGEN_ENABLED")) then
			fclFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		end
		GreyOnCooldown:Print("|cffd2a679" .. L['GREYONCOOLDOWN_OPENPANEL_AFTERCOMBAT'] .. "|r")
		return
	end
	if (category ~= nil) then
		if (category == 0) then
			Settings.OpenToCategory(self.optionsFramesCatId.general)
		elseif (category == 1) then
			Settings.OpenToCategory(self.optionsFramesCatId.profiles)
		end
	else
		Settings.OpenToCategory(self.optionsFramesCatId.general)
	end
end

-- Function to call the GOCUpdateCheck() for all action buttons
function GreyOnCooldown:UpdateAllActionButtons()
	for i = 1, GreyOnCooldown.NUM_ACTIONBAR_BUTTONS do
		local actionButton
		actionButton = _G["ExtraActionButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["ActionButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBarBottomLeftButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBarBottomRightButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBarLeftButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBarRightButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBar5Button"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBar6Button"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["MultiBar7Button"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["StanceButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["PossessButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
		actionButton = _G["OverrideActionBarButton"..i]
		if (actionButton and actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
	end
	for _, actionButton in ipairs(SpellFlyout.buttons) do
		if (actionButton.GOCUpdateCheck) then
			actionButton:GOCUpdateCheck()
		end
	end
	if (GreyOnCooldown.db.profile.desaturatePetActionButtons) then
		for i = 1, GreyOnCooldown.NUM_PET_ACTION_SLOTS do
			local actionButton = _G["PetActionButton"..i]
			if (actionButton and actionButton.GOCUpdateCheck) then
				actionButton:GOCUpdateCheck()
			end
		end
		if (GreyOnCooldown:CheckAddonBT4()) then
			local petBarModule = Bartender4 ~= nil and Bartender4.GetModule ~= nil and Bartender4:GetModule("PetBar")
			if (petBarModule) then
				if (petBarModule.bar and petBarModule.bar.buttons) then
					for _, petActionButton in ipairs(petBarModule.bar.buttons) do
						if (petActionButton.GOCUpdateCheck) then
							petActionButton:GOCUpdateCheck()
						end
					end
				end
			end
		end
		if (GreyOnCooldown:CheckAddonConsolePort()) then
			for petRing in pairs(GreyOnCooldown.ConsolePortPetRings) do
				for _, petActionButton in ipairs(petRing.Buttons) do
					if (petActionButton.GOCUpdateCheck) then
						petActionButton:GOCUpdateCheck()
					end
				end
			end
		end
	end
	if (GreyOnCooldown:CheckAddonLAB()) then
		local LibActionButton = LibStub:GetLibrary("LibActionButton-1.0", true)
		if LibActionButton then
			for actionButton in next, LibActionButton.buttonRegistry do
				if (actionButton.GOCUpdateCheck) then
					actionButton:GOCUpdateCheck()
				end
			end
		end
	end
	if (GreyOnCooldown:CheckAddonDominos()) then
		if (Dominos ~= nil and Dominos.ActionButtons ~= nil and Dominos.ActionButtons.buttons ~= nil) then
			for button in next, Dominos.ActionButtons.buttons do
				GreyOnCooldown:HookGOCActionButtonUpdate(button)
			end
		end
	end
	if (GreyOnCooldown.GamepadUIIsActive) then
		for actionButton in pairs(GreyOnCooldown.GamepadButtonsTable) do
			if (actionButton.GOCUpdateCheck) then
				actionButton:GOCUpdateCheck()
			end
		end
	end
end

-- Function to update the RegisteredActionSpells table (ActionButtons)
GreyOnCooldown.UpdateActionButtonAction = function(button)
	if not(button.GOCUpdateCheck) then return end
	local action = button.action
	if GreyOnCooldown.AddonLABIsPresent then
		if (button._state_type == "action") then
			action = button._state_action
		elseif (button._state_type ~= nil) then
			action = nil
		end
	end
	if (action and action ~= 0) then
		local actionInfoType, actionInfoID, actionInfoSubType = GetActionInfo(action)
		if (actionInfoType == "spell" or actionInfoSubType == "spell" or actionInfoSubType == "pet") then
			if (actionInfoID ~= button._actionSpellId) then
				if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
					GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
				end
				if (GreyOnCooldown.RegisteredActionSpells[actionInfoID] == nil) then
					GreyOnCooldown.RegisteredActionSpells[actionInfoID] = { }
				end
				GreyOnCooldown.RegisteredActionSpells[actionInfoID][button] = true
				button._actionSpellId = actionInfoID
			end
		else
			if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
				GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
			end
			button._actionSpellId = nil
		end
	else
		if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
			GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
		end
		button._actionSpellId = nil
	end
	button:GOCUpdateCheck()
end

-- Function to update the RegisteredActionSpells table (PetActionButtons)
GreyOnCooldown.UpdatePetActionButtonAction = function(button)
	local index = button.index or button.id or button.petActionID or (type(button.GetID)=="function" and button:GetID())
	if (index) then
		local _, _, _, _, _, _, spellID = GetPetActionInfo(index)
		if (spellID ~= nil) then
			if (spellID ~= button._actionSpellId) then
				if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
					GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
				end
				if (GreyOnCooldown.RegisteredActionSpells[spellID] == nil) then
					GreyOnCooldown.RegisteredActionSpells[spellID] = { }
				end
				GreyOnCooldown.RegisteredActionSpells[spellID][button] = true
				button._actionSpellId = spellID
			end
		else
			if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
				GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
			end
			button._actionSpellId = nil
		end
	else
		if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
			GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
		end
		button._actionSpellId = nil
	end
	if (button.GOCUpdateCheck) then
		button:GOCUpdateCheck()
	end
end

-- Main GOC ActionButton Update function to desaturate the entire action icon when the spell is on cooldown or unusable
GreyOnCooldown.GOCActionButtonUpdateCheck = function(self, isOnGCD)
	if not(self.icon) then return end
	if (self.offSpec) then return end
	local duration
	local useGCDCurve = false
	local isActive = false
	local action = self.action
	local spellID = self.spellID
	if GreyOnCooldown.AddonLABIsPresent then
		if (self._state_type == "action") then
			action = self._state_action
			spellID = nil
		elseif (self._state_type == "spell") then
			spellID = self._state_action
			action = nil
		elseif (self._state_type ~= nil) then
			action = nil
			spellID = nil
		end
	end
	if (spellID or action == 0) then
		action = nil
	end
	if (action) then
		if (GreyOnCooldown.db.profile.desaturateUnusableActions or GreyOnCooldown.db.profile.desaturateActionsWithoutResources) then
			local isUsable, notEnoughMana = C_ActionBar_IsUsableAction(action)
			if isUsable == nil then
				self.icon:SetDesaturation(0)
				return
			end
			if (GreyOnCooldown.db.profile.desaturateUnusableActions and not(isUsable or notEnoughMana)) then
				self.icon:SetDesaturation(1)
				return
			end
			if (GreyOnCooldown.db.profile.desaturateActionsWithoutResources and (not(isUsable) and notEnoughMana)) then
				self.icon:SetDesaturation(1)
				return
			end
		end
		duration = C_ActionBar_GetActionCooldownDuration(action, true)
		if not duration then
			self.icon:SetDesaturation(0)
			return
		end
		if duration:HasSecretValues() then
			local actionInfoType, actionInfoID, actionInfoSubType = GetActionInfo(action)
			if actionInfoType == "item" then
				local _, durationSeconds, enableCooldownTimer = C_Item_GetItemCooldown(actionInfoID)
				if (isOnGCD == nil) then
					isOnGCD = (enableCooldownTimer and durationSeconds > 0 and durationSeconds <= GreyOnCooldown.GCD) or false
				end
				if not(isOnGCD) then
					duration = durationSeconds
				else
					duration = nil
				end
			else
				if (isOnGCD == nil or (GreyOnCooldown.IsWandShooting and not isOnGCD)) then
					local actionCooldownInfo = C_ActionBar_GetActionCooldown(action)
					if actionCooldownInfo then
						if (isOnGCD == nil) then
							isOnGCD = actionCooldownInfo.isOnGCD or false
						end
						if not(isOnGCD) then
							if (GreyOnCooldown.IsWandShooting or (actionInfoType ~= "spell" and actionInfoSubType ~= "spell" and actionInfoSubType ~= "pet")) then
								useGCDCurve = true
								isActive = actionCooldownInfo.isActive
							end
						end
					end
				end
				if isOnGCD then
					duration = nil
				end
			end
		else
			if not(isOnGCD) then
				local actionCooldownInfo = C_ActionBar_GetActionCooldown(action)
				if actionCooldownInfo then
					isOnGCD = actionCooldownInfo.isOnGCD or false
					if not(isOnGCD) then
						local actionInfoType, _, actionInfoSubType = GetActionInfo(action)
						if actionInfoType ~= "spell" and actionInfoSubType~="spell" and actionInfoSubType~="pet" then
							isOnGCD = (actionCooldownInfo.isEnabled and duration:GetRemainingDuration() > 0 and duration:GetTotalDuration() <= GreyOnCooldown.GCD) or false
						end
					end
				end
			end
			if isOnGCD then
				duration = nil
			end
		end
	elseif (spellID) then
		if (GreyOnCooldown.db.profile.desaturateUnusableActions or GreyOnCooldown.db.profile.desaturateActionsWithoutResources) then
			local isUsable, notEnoughMana = C_Spell_IsSpellUsable(spellID)
			if (GreyOnCooldown.db.profile.desaturateUnusableActions and not(isUsable or notEnoughMana)) then
				self.icon:SetDesaturation(1)
				return
			end
			if (GreyOnCooldown.db.profile.desaturateActionsWithoutResources and (not(isUsable) and notEnoughMana)) then
				self.icon:SetDesaturation(1)
				return
			end
		end
		local spellCooldownInfo
		if (isOnGCD == nil) then
			spellCooldownInfo = C_Spell_GetSpellCooldown(spellID)
			if spellCooldownInfo then
				isOnGCD = spellCooldownInfo.isOnGCD or false
			end
		end
		if not(isOnGCD) then
			duration = C_Spell_GetSpellCooldownDuration(spellID, true)
			if GreyOnCooldown.IsWandShooting and duration and duration:HasSecretValues() then
				spellCooldownInfo = spellCooldownInfo or C_Spell_GetSpellCooldown(spellID)
				if spellCooldownInfo then
					useGCDCurve = true
					isActive = spellCooldownInfo.isActive
				end
			end
		end
	end
	if duration then
		if type(duration)=="number" then
			if (duration > 0) then
				self.icon:SetDesaturation(1)
			else
				self.icon:SetDesaturation(0)
			end
		else
			if duration:HasSecretValues() then
				if not(useGCDCurve) then
					self.icon:SetDesaturation(duration:EvaluateRemainingDuration(GreyOnCooldown.DesaturationCurve))
				else
					if isActive then
						self.icon:SetDesaturation(duration:EvaluateTotalDuration(GreyOnCooldown.DesaturationCurveGCD))
					else
						self.icon:SetDesaturation(0)
					end
				end
			else
				if (duration:GetRemainingDuration() > 0 and (not GreyOnCooldown.IsWandShooting or duration:GetTotalDuration() > GreyOnCooldown.GCD)) then
					self.icon:SetDesaturation(1)
				else
					self.icon:SetDesaturation(0)
				end
			end
		end
	else
		self.icon:SetDesaturation(0)
	end
end

-- Main GOC PetActionButton Update function to desaturate the entire action icon when the spell is on cooldown or unusable
GreyOnCooldown.GOCPetActionButtonUpdateCheck = function(self)
	local index = self.index or self.id or self.petActionID or (type(self.GetID)=="function" and self:GetID())
	if not(self.icon and index and GetPetActionInfo(index)) then return end
	if (GreyOnCooldown.db.profile.desaturatePetActionButtons) then
		if (GreyOnCooldown.db.profile.desaturateUnusableActions) then
			if not(GetPetActionSlotUsable(index)) then
				self.icon:SetDesaturation(1)
				return
			end
		end
		local _, duration, enable = GetPetActionCooldown(index)
		if (enable and duration and duration > 0 and duration > GreyOnCooldown.GCD) then
			self.icon:SetDesaturation(1)
		else
			self.icon:SetDesaturation(0)
		end
	else
		self.icon:SetDesaturation(0)
	end
end

-- GOC Update function for the button that opens GamepadPetSpellFlyout (it only represents a pet action when the pet has a single spell)
GreyOnCooldown.GOCGamepadPetSpellButtonUpdateCheck = function(self)
	if (self.petActionID) then
		GreyOnCooldown.GOCPetActionButtonUpdateCheck(self)
	else
		self.icon:SetDesaturation(0)
	end
end

-- Hook function to update the ActionButton (self)
GreyOnCooldown.ButtonUpdateHookFunc = function(self)
	if (self.GOCUpdateCheck) then
		self:GOCUpdateCheck()
	end
end

-- Hook function to update the ActionButton (self:GetParent())
GreyOnCooldown.ButtonParentUpdateHookFunc = function(self)
	if (self:GetParent().GOCUpdateCheck) then
		self:GetParent():GOCUpdateCheck()
	end
end

-- Function that establishes the needed GOC hooks for an ActionButton
function GreyOnCooldown:HookGOCActionButtonUpdate(button)
	-- Establish the main GOC ActionButton Update function
	if (GREYONCOOLDOWN_UPDATECHECK_SET_AB == nil) then
		GREYONCOOLDOWN_UPDATECHECK_SET_AB = {}
	end
	if not(GREYONCOOLDOWN_UPDATECHECK_SET_AB[button]) then
		button.GOCUpdateCheck = ActionButton_GreyOnCooldown_UpdateCheck
		GREYONCOOLDOWN_UPDATECHECK_SET_AB[button] = true
	end
	-- ActionButton essentials GOC hooks (AB hooks: OnCooldownDone, Update, UpdateUsable)
	-- OnShow and OnHide handlers can prevent the cooldown frame from accepting secret durations
	if button.cooldown then
		if (GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC == nil) then
			GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC = {}
		end
		if not(GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC[button]) then
			button.cooldown:HookScript("OnCooldownDone", GreyOnCooldown.ButtonParentUpdateHookFunc)
			GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC[button] = true
		end
	end
	if type(button.Update)=="function" then
		if (GREYONCOOLDOWN_UPDATE_HOOKED_AB == nil) then
			GREYONCOOLDOWN_UPDATE_HOOKED_AB = {}
		end
		if not(GREYONCOOLDOWN_UPDATE_HOOKED_AB[button]) then
			hooksecurefunc(button, "Update", GreyOnCooldown.ButtonUpdateHookFunc)
			GREYONCOOLDOWN_UPDATE_HOOKED_AB[button] = true
		end
	end
	if type(button.UpdateUsable)=="function" then
		if (GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB == nil) then
			GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB = {}
		end
		if not(GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB[button]) then
			hooksecurefunc(button, "UpdateUsable", GreyOnCooldown.ButtonUpdateHookFunc)
			GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB[button] = true
		end
	end
	-- ActionButton GOC hooks to update the RegisteredActionSpells when needed (AB hooks: UpdateAction)
	if type(button.UpdateAction) == "function" then
		if (GREYONCOOLDOWN_UPDATEACTION_HOOKED_AB == nil) then
			GREYONCOOLDOWN_UPDATEACTION_HOOKED_AB = {}
		end
		if not(GREYONCOOLDOWN_UPDATEACTION_HOOKED_AB[button]) then
			hooksecurefunc(button, "UpdateAction", GreyOnCooldown.UpdateActionButtonAction)
			GREYONCOOLDOWN_UPDATEACTION_HOOKED_AB[button] = true
		end
	end
	GreyOnCooldown.UpdateActionButtonAction(button)
end

-- Function that establishes the needed GOC hooks for an PetActionButton
function GreyOnCooldown:HookGOCPetActionButtonUpdate(button, independentUpdates, updateCheck)
	-- Establish the main GOC PetActionButton Update function
	if (GREYONCOOLDOWN_UPDATECHECK_SET_AB == nil) then
		GREYONCOOLDOWN_UPDATECHECK_SET_AB = {}
	end
	if not(GREYONCOOLDOWN_UPDATECHECK_SET_AB[button]) then
		button.GOCUpdateCheck = updateCheck or PetActionButton_GreyOnCooldown_UpdateCheck
		GREYONCOOLDOWN_UPDATECHECK_SET_AB[button] = true
	end
	-- PetActionButton essentials GOC hooks (AB hooks: OnCooldownDone, UpdateCooldown or Update)
	-- OnShow and OnHide handlers can prevent the cooldown frame from accepting secret durations
	if button.cooldown then
		if (GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC == nil) then
			GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC = {}
		end
		if not(GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC[button]) then
			button.cooldown:HookScript("OnCooldownDone", GreyOnCooldown.ButtonParentUpdateHookFunc)
			GREYONCOOLDOWN_ONCOOLDOWNDONE_HOOKED_ABC[button] = true
		end
	end
	-- Some addons (like Bartender4) can call UpdateCooldown from both Update and PET_BAR_UPDATE_COOLDOWN
	local updateMethod = type(button.UpdateCooldown) == "function" and "UpdateCooldown" or "Update"
	if type(button[updateMethod])=="function" then
		if (GREYONCOOLDOWN_UPDATE_HOOKED_AB == nil) then
			GREYONCOOLDOWN_UPDATE_HOOKED_AB = {}
		end
		if not(GREYONCOOLDOWN_UPDATE_HOOKED_AB[button]) then
			hooksecurefunc(button, updateMethod, GreyOnCooldown.ButtonUpdateHookFunc)
			GREYONCOOLDOWN_UPDATE_HOOKED_AB[button] = true
		end
	end
	if (independentUpdates) then
		-- Gamepad pet flyouts and ConsolePort PetRings handle their own updates and can be reused for different pet actions
		if type(button.UpdateUsable)=="function" then
			if (GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB == nil) then
				GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB = {}
			end
			if not(GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB[button]) then
				hooksecurefunc(button, "UpdateUsable", GreyOnCooldown.ButtonUpdateHookFunc)
				GREYONCOOLDOWN_UPDATEUSABLE_HOOKED_AB[button] = true
			end
		end
		button:GOCUpdateCheck()
	else
		-- Blizzard updates its pet buttons through PetActionBar:UpdateCooldowns()
		if not(GREYONCOOLDOWN_UPDATECOOLDOWNS_HOOKED_PAB) then
			if (PetActionBar ~= nil and type(PetActionBar.UpdateCooldowns) == "function") then
				hooksecurefunc(PetActionBar, "UpdateCooldowns", function(self)
					for i = 1, GreyOnCooldown.NUM_PET_ACTION_SLOTS do
						local butt = self.actionButtons[i]
						if butt then
							GreyOnCooldown.UpdatePetActionButtonAction(butt)
						end
					end
				end)
				GREYONCOOLDOWN_UPDATECOOLDOWNS_HOOKED_PAB = true
			end
		end
		GreyOnCooldown.UpdatePetActionButtonAction(button)
	end
end

-- Function to handle the SPELL_UPDATE_COOLDOWN event
function GreyOnCooldown:SPELL_UPDATE_COOLDOWN(spellID, baseSpellID)
	if (spellID ~= nil) then
		if spellID == GreyOnCooldown.WandSpellId then
			GreyOnCooldown.LastWandShot = GetTime()
		end
		if (GreyOnCooldown.RegisteredActionSpells[spellID]) then
			local spellCooldownInfo = C_Spell_GetSpellCooldown(spellID)
			if (spellCooldownInfo) then
				for k, _ in pairs(GreyOnCooldown.RegisteredActionSpells[spellID]) do
					if (k.GOCUpdateCheck) then
						k:GOCUpdateCheck(spellCooldownInfo.isOnGCD or false)
					end
				end
			else
				for k, _ in pairs(GreyOnCooldown.RegisteredActionSpells[spellID]) do
					if (k.GOCUpdateCheck) then
						k:GOCUpdateCheck()
					end
				end
			end
		end
		if (GreyOnCooldown.RelatedActionSpells[spellID] ~= nil) then
			for _, relatedSpellID in pairs(GreyOnCooldown.RelatedActionSpells[spellID]) do
				if (GreyOnCooldown.RegisteredActionSpells[relatedSpellID]) then
					local spellCooldownInfo = C_Spell_GetSpellCooldown(relatedSpellID)
					if (spellCooldownInfo) then
						for k, _ in pairs(GreyOnCooldown.RegisteredActionSpells[relatedSpellID]) do
							if (k.GOCUpdateCheck) then
								k:GOCUpdateCheck(spellCooldownInfo.isOnGCD or false)
							end
						end
					else
						for k, _ in pairs(GreyOnCooldown.RegisteredActionSpells[relatedSpellID]) do
							if (k.GOCUpdateCheck) then
								k:GOCUpdateCheck()
							end
						end
					end
				end
			end
		end
	end
	if (baseSpellID ~= nil and baseSpellID ~= spellID) then
		if (GreyOnCooldown.RegisteredActionSpells[baseSpellID]) then
			for k, _ in pairs(GreyOnCooldown.RegisteredActionSpells[baseSpellID]) do
				if (k.GOCUpdateCheck) then
					k:GOCUpdateCheck()
				end
			end
		end
	end
end

-- Function to handle the end of the wand shooting grace period
function GreyOnCooldown:WandShootingGraceTimerFunc()
	GreyOnCooldown.WandShootingGraceTimer = nil
	GreyOnCooldown:CheckWandShooting()
end

-- Function to check if the wand is shooting and update its state
function GreyOnCooldown:CheckWandShooting()
	local isShooting = C_Spell_IsAutoRepeatSpell(GreyOnCooldown.WandSpellId)
	if isShooting then
		GreyOnCooldown.IsWandShooting = true
		if not GreyOnCooldown.CheckWandShootingTicker then
			GreyOnCooldown.CheckWandShootingTicker = C_Timer.NewTicker(GreyOnCooldown.WandShootingCheckTime, GreyOnCooldown.CheckWandShooting)
		end
	elseif GreyOnCooldown.IsWandShooting then
		local remaining = GreyOnCooldown.GCD - (GetTime() - GreyOnCooldown.LastWandShot)
		if (remaining > 0) then
			if not GreyOnCooldown.WandShootingGraceTimer then
				GreyOnCooldown.WandShootingGraceTimer = C_Timer.NewTimer(remaining, GreyOnCooldown.WandShootingGraceTimerFunc)
			end
		else
			GreyOnCooldown.IsWandShooting = false
			if GreyOnCooldown.CheckWandShootingTicker then
				GreyOnCooldown.CheckWandShootingTicker:Cancel()
				GreyOnCooldown.CheckWandShootingTicker = nil
			end
		end
	end
end

-- Function to handle the START_AUTOREPEAT_SPELL event
function GreyOnCooldown:START_AUTOREPEAT_SPELL()
	local wasShooting = self.IsWandShooting
	self:CheckWandShooting()
	if (not wasShooting and self.IsWandShooting and (GetTime() - self.LastWandShot) <= self.WandShootingRefreshWindow) then
		self:UpdateAllActionButtons()
	end
end

-- Function to handle the STOP_AUTOREPEAT_SPELL event
function GreyOnCooldown:STOP_AUTOREPEAT_SPELL()
	if self.IsWandShooting then
		self.LastWandShot = math.max(self.LastWandShot, GetTime() - self.GCD + self.WandShootingMinGrace)
	end
	self:CheckWandShooting()
end

-- Function to handle the INPUT_DEVICE_INTERFACE_TRANSITION event (GamepadUI enabled/disabled)
function GreyOnCooldown:INPUT_DEVICE_INTERFACE_TRANSITION(newMode)
	local isGamepadUIActive = newMode == Enum.InputDeviceInterfaceType.Gamepad
	if (isGamepadUIActive == self.GamepadUIIsActive) then return end
	self.GamepadUIIsActive = isGamepadUIActive
	if (isGamepadUIActive) then
		self:HookGOCGamepadActionButtons()
		if (self.db.profile.desaturatePetActionButtons) then
			self:HookGOCGamepadPetActionButtons()
		end
	else
		self:ReleaseGOCGamepadActionButtons()
	end
end

-- Function to set hooks for SpellFlyout frame to detect the newly created SpellFlyoutButtons
function GreyOnCooldown:HookGOCSpellFlyout()
	if not(GREYONCOOLDOWN_SPELLFLYOUT_HOOKED) then
		hooksecurefunc(SpellFlyout, "Toggle", function(self, flyoutButton)
			if (not(self:IsShown()) or self.flyoutButton ~= flyoutButton) then
				return
			end
			for _, button in ipairs(self.buttons) do
				GreyOnCooldown:HookGOCActionButtonUpdate(button)
			end
		end)
		GREYONCOOLDOWN_SPELLFLYOUT_HOOKED = true
	end
end

-- Function to iterate through ActionButtons and hook them
function GreyOnCooldown:HookGOCActionButtons()
	for i = 1, GreyOnCooldown.NUM_ACTIONBAR_BUTTONS do
		local actionButton
		actionButton = _G["ExtraActionButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["ActionButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBarBottomLeftButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBarBottomRightButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBarLeftButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBarRightButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBar5Button"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBar6Button"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["MultiBar7Button"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["StanceButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["PossessButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
		actionButton = _G["OverrideActionBarButton"..i]
		if (actionButton) then
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
	end
	for _, actionButton in ipairs(SpellFlyout.buttons) do
		GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
	end
	-- SpellFlyoutButtons are created dynamically as needed. This needs to be monitored to apply GOC hooks to new ones.
	GreyOnCooldown:HookGOCSpellFlyout()
	if not(GREYONCOOLDOWN_ACTIONBUTTON_UPDATECOOLDOWN_HOOKED) then
		hooksecurefunc("ActionButton_UpdateCooldown", GreyOnCooldown.ButtonUpdateHookFunc)
		GREYONCOOLDOWN_ACTIONBUTTON_UPDATECOOLDOWN_HOOKED = true
	end
end

-- Function to iterate through PetActionButtons and hook them
function GreyOnCooldown:HookGOCPetActionButtons()
	for i = 1, GreyOnCooldown.NUM_PET_ACTION_SLOTS do
		local petActionButton = _G["PetActionButton"..i]
		if (petActionButton) then
			GreyOnCooldown:HookGOCPetActionButtonUpdate(petActionButton)
		end
	end
	if (GreyOnCooldown.GamepadUIIsActive) then
		GreyOnCooldown:HookGOCGamepadPetActionButtons()
	end
end

-- Function to check if the Blizzard GamepadUI is enabled
function GreyOnCooldown:IsGamepadUIEnabled()
	return (C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad)
end

-- Function to get the Blizzard GamepadUI action bars table
function GreyOnCooldown:GetGamepadActionBars()
	return (GamepadMainActionBarFrame ~= nil and GamepadMainActionBarFrame.PageUnit ~= nil and GamepadMainActionBarFrame.PageUnit.actionBars or nil)
end

-- Function to set hooks for GamepadSpellFlyout frame to detect the newly created GamepadSpellFlyoutButtons
function GreyOnCooldown:HookGOCGamepadSpellFlyout()
	if not(GREYONCOOLDOWN_GAMEPADSPELLFLYOUT_HOOKED) then
		if (GamepadSpellFlyout ~= nil and type(GamepadSpellFlyout.Toggle) == "function") then
			hooksecurefunc(GamepadSpellFlyout, "Toggle", function(self, flyoutButton)
				if (not(GreyOnCooldown.GamepadUIIsActive) or not(self:IsShown()) or self.flyoutButton ~= flyoutButton) then
					return
				end
				for _, button in ipairs(self.buttons) do
					GreyOnCooldown.GamepadButtonsTable[button] = true
					GreyOnCooldown:HookGOCActionButtonUpdate(button)
				end
			end)
			GREYONCOOLDOWN_GAMEPADSPELLFLYOUT_HOOKED = true
		end
	end
end

-- Function to iterate through GamepadActionButtons and hook them (reserved and non-action buttons are excluded)
function GreyOnCooldown:HookGOCGamepadActionButtons()
	local actionBars = GreyOnCooldown:GetGamepadActionBars()
	if (actionBars == nil) then return end
	for _, actionBarKey in ipairs(GreyOnCooldown.GamepadActionBarKeys) do
		local actionBar = actionBars[actionBarKey]
		if (actionBar and actionBar.actionButtons) then
			for _, actionButton in ipairs(actionBar.actionButtons) do
				if not(actionButton.pageUnitSlotID and GamepadActionBarBindingUtil.IsReservedPageUnitSlotID(actionButton.pageUnitSlotID)) then
					GreyOnCooldown.GamepadButtonsTable[actionButton] = true
					GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
				end
			end
		end
	end
	if (GamepadSpellFlyout ~= nil and GamepadSpellFlyout.buttons ~= nil) then
		for _, actionButton in ipairs(GamepadSpellFlyout.buttons) do
			GreyOnCooldown.GamepadButtonsTable[actionButton] = true
			GreyOnCooldown:HookGOCActionButtonUpdate(actionButton)
		end
	end
	-- GamepadSpellFlyoutButtons are created dynamically as needed. This needs to be monitored to apply GOC hooks to new ones.
	GreyOnCooldown:HookGOCGamepadSpellFlyout()
end

-- Function to hook the current pet actions and spells after Blizzard has populated the flyout
GreyOnCooldown.UpdateGamepadPetFlyoutButtons = function(flyout)
	if not(GreyOnCooldown.GamepadUIIsActive) then return end
	for _, button in ipairs(flyout.buttons) do
		if (button.petActionID and button:IsShown()) then
			if (button.GOCUpdateCheck) then
				button:GOCUpdateCheck()
			elseif (GreyOnCooldown.db.profile.desaturatePetActionButtons) then
				GreyOnCooldown.GamepadButtonsTable[button] = true
				GreyOnCooldown:HookGOCPetActionButtonUpdate(button, true)
			end
		end
	end
end

-- Function to set hooks for GamepadPetActionFlyout and GamepadPetSpellFlyout
function GreyOnCooldown:HookGOCGamepadPetFlyout(flyout)
	if not(flyout and type(flyout.UpdateButtons) == "function") then return end
	if (GREYONCOOLDOWN_PETFLYOUT_HOOKED == nil) then
		GREYONCOOLDOWN_PETFLYOUT_HOOKED = {}
	end
	if not(GREYONCOOLDOWN_PETFLYOUT_HOOKED[flyout]) then
		hooksecurefunc(flyout, "UpdateButtons", GreyOnCooldown.UpdateGamepadPetFlyoutButtons)
		GREYONCOOLDOWN_PETFLYOUT_HOOKED[flyout] = true
	end
	if (flyout:IsVisible()) then
		GreyOnCooldown.UpdateGamepadPetFlyoutButtons(flyout)
	end
end

-- Function to hook the button that opens GamepadPetSpellFlyout (it becomes the pet spell itself when the pet has a single spell)
function GreyOnCooldown:HookGOCGamepadPetSpellFlyoutButton()
	local className = UnitClassBase("player")
	if (className ~= "HUNTER" and className ~= "WARLOCK") then return end
	local button = GamepadMainActionBarFrame ~= nil and GamepadMainActionBarFrame.PageUnit ~= nil and GamepadMainActionBarFrame.PageUnit.RightClassAction
	if not(button and button.icon) then return end
	GreyOnCooldown.GamepadButtonsTable[button] = true
	GreyOnCooldown:HookGOCPetActionButtonUpdate(button, true, GreyOnCooldown.GOCGamepadPetSpellButtonUpdateCheck)
	-- Hook 'icon.SetVertexColor' because Blizzard replaces the 'UpdateUsable' function each time the button changes between single and multiple spells
	if not(GREYONCOOLDOWN_GAMEPADPETSPELLFLYOUTBUTTON_HOOKED) then
		hooksecurefunc(button.icon, "SetVertexColor", GreyOnCooldown.ButtonParentUpdateHookFunc)
		GREYONCOOLDOWN_GAMEPADPETSPELLFLYOUTBUTTON_HOOKED = true
	end
	return button
end

-- Function to iterate through GamepadPetActionButtons (GamepadPossessBar) and hook them, and to set hooks for the gamepad pet flyouts
function GreyOnCooldown:HookGOCGamepadPetActionButtons()
	GreyOnCooldown:HookGOCGamepadPetFlyout(GamepadPetActionFlyout)
	GreyOnCooldown:HookGOCGamepadPetFlyout(GamepadPetSpellFlyout)
	local petSpellFlyoutButton = GreyOnCooldown:HookGOCGamepadPetSpellFlyoutButton()
	local actionBars = GreyOnCooldown:GetGamepadActionBars()
	local possessBar = actionBars and actionBars.possessBar
	if (possessBar == nil or possessBar.actionButtons == nil) then return end
	for _, petActionButton in ipairs(possessBar.actionButtons) do
		GreyOnCooldown.GamepadButtonsTable[petActionButton] = true
		GreyOnCooldown:HookGOCPetActionButtonUpdate(petActionButton)
	end
	-- Blizzard updates its gamepad pet buttons through GamepadPossessBar:UpdateCooldowns() (also used to update the GamepadPetSpellFlyout button)
	if not(GREYONCOOLDOWN_UPDATECOOLDOWNS_HOOKED_GPAB) then
		if (type(possessBar.UpdateCooldowns) == "function") then
			hooksecurefunc(possessBar, "UpdateCooldowns", function(self)
				if not(GreyOnCooldown.GamepadUIIsActive and GreyOnCooldown.db.profile.desaturatePetActionButtons) then return end
				for _, butt in ipairs(self.actionButtons) do
					GreyOnCooldown.UpdatePetActionButtonAction(butt)
				end
				if (petSpellFlyoutButton) then
					GreyOnCooldown.ButtonUpdateHookFunc(petSpellFlyoutButton)
				end
			end)
			GREYONCOOLDOWN_UPDATECOOLDOWNS_HOOKED_GPAB = true
		end
	end
end

-- Function to release the GamepadActionButtons when the GamepadUI is disabled (hooks remain, but they do nothing without GOCUpdateCheck)
function GreyOnCooldown:ReleaseGOCGamepadActionButtons()
	for button in pairs(GreyOnCooldown.GamepadButtonsTable) do
		if (button._actionSpellId and GreyOnCooldown.RegisteredActionSpells[button._actionSpellId]) then
			GreyOnCooldown.RegisteredActionSpells[button._actionSpellId][button] = nil
		end
		button._actionSpellId = nil
		button.GOCUpdateCheck = nil
		if (GREYONCOOLDOWN_UPDATECHECK_SET_AB ~= nil) then
			GREYONCOOLDOWN_UPDATECHECK_SET_AB[button] = nil
		end
		if (button.icon) then
			button.icon:SetDesaturation(0)
		end
	end
	table.wipe(GreyOnCooldown.GamepadButtonsTable)
end

-- GreyOnCooldown MainFunction
function GreyOnCooldown:MainFunction()
	-- Main desaturation Curve that distinguishes between zero and a non-zero value
	GreyOnCooldown.DesaturationCurve = C_CurveUtil.CreateCurve()
	GreyOnCooldown.DesaturationCurve:SetType(Enum.LuaCurveType.Step)
	GreyOnCooldown.DesaturationCurve:AddPoint(0, 0)
	GreyOnCooldown.DesaturationCurve:AddPoint(STANDARD_EPSILON, 1)
	-- Alternative desaturation Curve that establishes the GCD duration as the step-point (for cases where isOnGCD is not available/reliable)
	GreyOnCooldown.DesaturationCurveGCD = C_CurveUtil.CreateCurve()
	GreyOnCooldown.DesaturationCurveGCD:SetType(Enum.LuaCurveType.Step)
	GreyOnCooldown.DesaturationCurveGCD:AddPoint(0, 0)
	GreyOnCooldown.DesaturationCurveGCD:AddPoint(GreyOnCooldown.GCD + STANDARD_EPSILON, 1)

	-- Set ActionButton hooks to desaturate the entire action icon when the spell is on cooldown or unusable
	if not(GREYONCOOLDOWN_HOOKED) then
		ActionButton_GreyOnCooldown_UpdateCheck = GreyOnCooldown.GOCActionButtonUpdateCheck
		PetActionButton_GreyOnCooldown_UpdateCheck = GreyOnCooldown.GOCPetActionButtonUpdateCheck
		-- Register the SPELL_UPDATE_COOLDOWN event to update the AB (isOnGCD is updated at this event)
		if not(GreyOnCooldown.frame:IsEventRegistered("SPELL_UPDATE_COOLDOWN")) then
			GreyOnCooldown.frame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
		end
		-- Register START_AUTOREPEAT_SPELL and STOP_AUTOREPEAT_SPELL events
		if not(GreyOnCooldown.frame:IsEventRegistered("START_AUTOREPEAT_SPELL")) then
			GreyOnCooldown.frame:RegisterEvent("START_AUTOREPEAT_SPELL")
		end
		if not(GreyOnCooldown.frame:IsEventRegistered("STOP_AUTOREPEAT_SPELL")) then
			GreyOnCooldown.frame:RegisterEvent("STOP_AUTOREPEAT_SPELL")
		end
		-- Register the INPUT_DEVICE_INTERFACE_TRANSITION event to detect when the GamepadUI is enabled/disabled
		if not(GreyOnCooldown.frame:IsEventRegistered("INPUT_DEVICE_INTERFACE_TRANSITION")) then
			GreyOnCooldown.frame:RegisterEvent("INPUT_DEVICE_INTERFACE_TRANSITION")
		end
		-- Main ActionButtons
		GreyOnCooldown:HookGOCActionButtons()
		-- Handle GamepadActionButtons (only when the GamepadUI is enabled)
		GreyOnCooldown.GamepadUIIsActive = GreyOnCooldown:IsGamepadUIEnabled()
		if (GreyOnCooldown.GamepadUIIsActive) then
			GreyOnCooldown:HookGOCGamepadActionButtons()
		end
		-- Handle PetActionButtons
		if (GreyOnCooldown.db.profile.desaturatePetActionButtons) then
			GreyOnCooldown:HookGOCPetActionButtons()
		end
		-- Check for the presence of addons (LAB, BT4, Dominos and ConsolePort)
		GreyOnCooldown:CheckAddonLAB()
		GreyOnCooldown:CheckAddonBT4()
		GreyOnCooldown:CheckAddonDominos()
		GreyOnCooldown:CheckAddonConsolePort()
		-- Create a ticker to periodically check for the presence of addons
		if (GreyOnCooldown.AddonLABIsPresent == nil or GreyOnCooldown.AddonBT4IsPresent == nil or GreyOnCooldown.AddonDominosIsPresent == nil or GreyOnCooldown.AddonConsolePortIsPresent == nil) then
			GreyOnCooldown.CheckAddonsTicker = C_Timer.NewTicker(GreyOnCooldown.CheckAddonsTickTime, function()
				GreyOnCooldown:CheckAddonLAB()
				GreyOnCooldown:CheckAddonBT4()
				GreyOnCooldown:CheckAddonDominos()
				GreyOnCooldown:CheckAddonConsolePort()
				if (GreyOnCooldown.AddonLABIsPresent ~= nil and GreyOnCooldown.AddonBT4IsPresent ~= nil and GreyOnCooldown.AddonDominosIsPresent ~= nil and GreyOnCooldown.AddonConsolePortIsPresent ~= nil) then
					GreyOnCooldown.CheckAddonsTicker:Cancel()
					GreyOnCooldown.CheckAddonsTicker = nil
				end
			end, math.floor(GreyOnCooldown.CheckAddonsWindowTime/GreyOnCooldown.CheckAddonsTickTime)+1)
		end
		GREYONCOOLDOWN_HOOKED = GreyOnCooldown or true
	end
end

-- Function to flush the queued LAB ActionButton updates
GreyOnCooldown.FlushLABButtonUpdates = function()
	local pendingUpdates = GreyOnCooldown.LABPendingButtonUpdates
	GreyOnCooldown.LABButtonUpdateScheduled = false
	for button in pairs(pendingUpdates) do
		button:GOCUpdateCheck()
		pendingUpdates[button] = nil
	end
end

-- Function to queue a delayed LAB ActionButton update, coalescing multiple updates into a single timer
-- It is also used directly as a hook for LAB ActionButton methods where self is the button
GreyOnCooldown.QueueLABButtonUpdate = function(button)
	if not button.GOCUpdateCheck then return end
	GreyOnCooldown.LABPendingButtonUpdates[button] = true
	if not GreyOnCooldown.LABButtonUpdateScheduled then
		GreyOnCooldown.LABButtonUpdateScheduled = true
		C_Timer.After(0.01, GreyOnCooldown.FlushLABButtonUpdates)
	end
end

-- Function to set the hooks for a new LAB ActionButton
function GreyOnCooldown:HookGOCLABActionButtonUpdate(button)
	if button == nil then return end
	if (not button.GREYONCOOLDOWN_LAB_UPDATEACTION_HOOKED) then
		-- Hook 'UpdateAction' to detect changes in the button prototype (button._state_type) and thus be able to hook the appropriate functions
		if type(button.UpdateAction) == "function" then
			hooksecurefunc(button, "UpdateAction", function()
				GreyOnCooldown:HookGOCLABActionButtonUpdate(button)
			end)
		end
		button.GREYONCOOLDOWN_LAB_UPDATEACTION_HOOKED = true
	end
	if (not button.GREYONCOOLDOWN_LAB_HOOKED_BT) then
		if (not self.LABButtonsTable[button]) then
			self:HookGOCActionButtonUpdate(button)
			-- Hook 'icon.SetVertexColor' (LABButton) function because we can't hook the local 'UpdateUsable' (LABButton) function
			if button.icon and type(button.icon.SetVertexColor) == "function" then
				hooksecurefunc(button.icon, "SetVertexColor", function()
					GreyOnCooldown.QueueLABButtonUpdate(button)
				end)
			end
			self.LABButtonsTable[button] = true
			button.GREYONCOOLDOWN_LAB_HOOKED_BT = true
		end
	end
	if button._state_type ~= "action" and button._state_type ~= "spell" then return end
	local mt = getmetatable(button)
	local methods = mt and mt.__index
	if type(methods) == "table" then
		if not rawget(methods, "GREYONCOOLDOWN_LAB_HOOKED_MT") then
			if (not self.LABMethodHooks[methods]) then
				-- Hook 'GetCooldownDuration' (LABButton) and 'GetPassiveCooldownSpellID' (LABButton-Legacy) functions because we can't hook the local 'UpdateCooldown' (LABButton) function
				if type(methods.GetCooldownDuration) == "function" then
					hooksecurefunc(methods, "GetCooldownDuration", GreyOnCooldown.QueueLABButtonUpdate)
				end
				if type(methods.GetPassiveCooldownSpellID) == "function" then
					hooksecurefunc(methods, "GetPassiveCooldownSpellID", GreyOnCooldown.QueueLABButtonUpdate)
				end
				self.LABMethodHooks[methods] = true
				methods.GREYONCOOLDOWN_LAB_HOOKED_MT = true
			end
		end
	end
end

-- Function to fast-check if some LibActionButtons-1.0 addon is present
function GreyOnCooldown:CheckAddonLAB()
	if (self.AddonLABIsPresent == false) then
		return false
	elseif (self.AddonLABIsPresent) then
		return true
	else
		if ((self.GOCLoadTimestamp == nil) or ((GetTime() - self.GOCLoadTimestamp) < self.CheckAddonsWindowTime)) then
			local LibActionButton = LibStub:GetLibrary("LibActionButton-1.0", true)
			if LibActionButton then
				self.AddonLABIsPresent = true
				if (not LibActionButton.GREYONCOOLDOWN_ONBUTTONUPDATE_LAB_HOOKED) then
					LibActionButton.RegisterCallback(self, "OnButtonUpdate", function(event, button)
						GreyOnCooldown.UpdateActionButtonAction(button)
					end)
					LibActionButton.GREYONCOOLDOWN_ONBUTTONUPDATE_LAB_HOOKED = true
				end
				if (not LibActionButton.GREYONCOOLDOWN_ONBUTTONUSABLE_LAB_HOOKED) then
					LibActionButton.RegisterCallback(self, "OnButtonUsable", function(event, button)
						ActionButton_GreyOnCooldown_UpdateCheck(button)
					end)
					LibActionButton.GREYONCOOLDOWN_ONBUTTONUSABLE_LAB_HOOKED = true
				end
				for button in next, LibActionButton.buttonRegistry do
					GreyOnCooldown:HookGOCLABActionButtonUpdate(button)
				end
				LibActionButton.RegisterCallback(self, "OnButtonCreated", function(event, button)
					GreyOnCooldown:HookGOCLABActionButtonUpdate(button)
				end)
				return true
			else
				return false
			end
		else
			self.AddonLABIsPresent = false
			return false
		end
	end
end

-- Function to iterate through BT4PetActionButtons and hook them
function GreyOnCooldown:HookGOCBT4PetActionButtons(petBarModule)
	if (petBarModule == nil) then
		if (Bartender4 ~= nil and Bartender4.GetModule ~= nil) then
			petBarModule = Bartender4:GetModule("PetBar")
		end
	end
	if (petBarModule ~= nil) then
		if (petBarModule.bar and petBarModule.bar.buttons) then
			for _, petActionButton in ipairs(petBarModule.bar.buttons) do
				GreyOnCooldown:HookGOCPetActionButtonUpdate(petActionButton)
			end
		end
		if (Bartender4 ~= nil and Bartender4.PetButton ~= nil and type(Bartender4.PetButton.Create) == "function") then
			if not(GREYONCOOLDOWN_BT4PETBUTTON_CREATE_HOOKED) then
				hooksecurefunc(Bartender4.PetButton, "Create", function(self, id, parent)
					if (id) then
						local button = _G["BT4PetButton"..id]
						if (button) then
							GreyOnCooldown:HookGOCPetActionButtonUpdate(button)
						end
					end
				end)
				GREYONCOOLDOWN_BT4PETBUTTON_CREATE_HOOKED = true
			end
		end
	end
end

-- Function to fast-check if BT4 addon is present
function GreyOnCooldown:CheckAddonBT4()
	if (self.AddonBT4IsPresent == false) then
		return false
	elseif (self.AddonBT4IsPresent) then
		return true
	else
		if ((self.GOCLoadTimestamp == nil) or ((GetTime() - self.GOCLoadTimestamp) < self.CheckAddonsWindowTime)) then
			if (Bartender4 ~= nil and Bartender4.GetModule ~= nil and Bartender4.PetButton ~= nil and type(Bartender4.PetButton.Create) == "function") then
				local petBarModule = Bartender4:GetModule("PetBar")
				if (petBarModule) then
					if (GreyOnCooldown.db.profile.desaturatePetActionButtons) then
						GreyOnCooldown:HookGOCBT4PetActionButtons(petBarModule)
					end
					self.AddonBT4IsPresent = true
					return true
				else
					return false
				end
			else
				return false
			end
		else
			self.AddonBT4IsPresent = false
			return false
		end
	end
end

-- Function to hook the buttons of a ConsolePort PetRing
function GreyOnCooldown:HookGOCConsolePortPetRing(petRing)
	for _, petActionButton in ipairs(petRing.Buttons) do
		GreyOnCooldown:HookGOCPetActionButtonUpdate(petActionButton, true)
	end
end

-- Function to iterate through ConsolePort PetRings and hook them
function GreyOnCooldown:HookGOCConsolePortPetActionButtons()
	if not(GREYONCOOLDOWN_CPPETRING_ONLOAD_HOOKED) then
		-- Only the first PetRing is named ConsolePortBarPetRing (the others are named ConsolePortBarPetRing<id>)
		if (ConsolePortBarManager) then
			for _, child in ipairs({ConsolePortBarManager:GetChildren()}) do
				local name = child:GetName()
				if (name and name:match("^ConsolePortBarPetRing") and child.Buttons) then
					GreyOnCooldown.ConsolePortPetRings[child] = true
				end
			end
		end
		if (CPPetRing ~= nil and type(CPPetRing.OnLoad) == "function") then
			-- PetRings can be created later (when changing the ConsolePort action bar layout)
			hooksecurefunc(CPPetRing, "OnLoad", function(self)
				GreyOnCooldown.ConsolePortPetRings[self] = true
				GreyOnCooldown:HookGOCConsolePortPetRing(self)
			end)
			GREYONCOOLDOWN_CPPETRING_ONLOAD_HOOKED = true
		end
	end
	for petRing in pairs(GreyOnCooldown.ConsolePortPetRings) do
		GreyOnCooldown:HookGOCConsolePortPetRing(petRing)
	end
end

-- Function to fast-check if ConsolePort_Bar addon is present
function GreyOnCooldown:CheckAddonConsolePort()
	if (self.AddonConsolePortIsPresent == false) then
		return false
	elseif (self.AddonConsolePortIsPresent) then
		return true
	else
		if ((self.GOCLoadTimestamp == nil) or ((GetTime() - self.GOCLoadTimestamp) < self.CheckAddonsWindowTime)) then
			if (ConsolePort ~= nil and CPPetRing ~= nil and type(CPPetRing.OnLoad) == "function") then
				if (GreyOnCooldown.db.profile.desaturatePetActionButtons) then
					GreyOnCooldown:HookGOCConsolePortPetActionButtons()
				end
				self.AddonConsolePortIsPresent = true
				return true
			else
				return false
			end
		else
			self.AddonConsolePortIsPresent = false
			return false
		end
	end
end

-- Function to fast-check if Dominos addon is present
function GreyOnCooldown:CheckAddonDominos()
	if (self.AddonDominosIsPresent == false) then
		return false
	elseif (self.AddonDominosIsPresent) then
		return true
	else
		if ((self.GOCLoadTimestamp == nil) or ((GetTime() - self.GOCLoadTimestamp) < self.CheckAddonsWindowTime)) then
			if (Dominos ~= nil and Dominos.ActionButtons ~= nil and type(Dominos.ActionButtons.GetOrCreateActionButton) == "function") then
				if not(GREYONCOOLDOWN_DOMINOSACTIONBUTTONS_GETORCREATEACTIONBUTTON_HOOKED) then
					if (Dominos.ActionButtons.buttons) then
						for button in next, Dominos.ActionButtons.buttons do
							GreyOnCooldown:HookGOCActionButtonUpdate(button)
						end
					end
					hooksecurefunc(Dominos.ActionButtons, "GetOrCreateActionButton", function(actionButtons)
						if (actionButtons.buttons) then
							for button in pairs(actionButtons.buttons) do
								if not(GREYONCOOLDOWN_UPDATECHECK_SET_AB and GREYONCOOLDOWN_UPDATECHECK_SET_AB[button]) then
									GreyOnCooldown:HookGOCActionButtonUpdate(button)
								end
							end
						end
					end)
					GREYONCOOLDOWN_DOMINOSACTIONBUTTONS_GETORCREATEACTIONBUTTON_HOOKED = true
				end
				self.AddonDominosIsPresent = true
				return true
			else
				return false
			end
		else
			self.AddonDominosIsPresent = false
			return false
		end
	end
end
