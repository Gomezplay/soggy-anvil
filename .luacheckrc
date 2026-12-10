-- luacheck settings for The Soggy Anvil. Run from the repo root: luacheck SoggyAnvil tests
-- The point is to catch typos and accidental globals (a missing "local") before they reach the guild.
--
-- Using a game function or frame the addon hasn't used before? Add its name to read_globals below,
-- otherwise the check fails with "accessing undefined variable".

std = "lua51"
max_line_length = false
unused_args = false

-- Globals the addon is meant to write.
globals = {
    "SoggyAnvilDB",                                              -- SavedVariables
    "SLASH_SOGGYANVIL1", "SLASH_SOGGYANVIL2", "SLASH_SOGGYANVIL3", -- slash commands
    "SlashCmdList",
}

-- The game's own functions, frames and constants the addon reads.
read_globals = {
    -- Lua helpers the game adds
    "bit", "date", "time", "strsplit", "tinsert", "wipe", "hooksecurefunc", "issecretvalue",

    -- C_ namespaces and tables
    "C_AddOns", "C_ChatInfo", "C_Container", "C_DateAndTime", "C_GuildInfo", "C_Item", "C_QuestLog",
    "C_Spell", "C_Timer", "C_TradeSkillUI", "Constants", "Enum", "TooltipDataProcessor",

    -- functions
    "Ambiguate", "ChatEdit_InsertLink", "ChatFrame_OpenChat", "ChatFrame_SendTell", "CombatLogGetCurrentEventInfo",
    "CreateColor", "CreateFrame", "CursorHasItem", "ExpandTradeSkillSubClass", "GameTooltip_Hide",
    "GetAddOnMetadata", "GetBuildInfo", "GetContainerItemInfo", "GetContainerNumSlots", "GetCraftDisplaySkillLine",
    "GetCraftInfo", "GetCraftItemLink", "GetCraftRecipeLink", "GetCursorPosition", "GetGuildInfo",
    "GetGuildRosterInfo", "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemQualityColor", "GetMoney",
    "GetNormalizedRealmName", "GetNumCrafts", "GetNumGuildMembers", "GetNumTradeSkills", "GetProfessionInfo",
    "GetProfessions", "GetQuestResetTime", "GetRealmName", "GetSendMailItemLink", "GetServerTime", "GetSpellInfo",
    "GetSpellLink", "GetSpellTexture", "GetTime", "GetTitleText", "GetTradeSkillCooldown", "GetTradeSkillInfo",
    "GetTradeSkillLine", "GetTradeSkillRecipeLink", "GetZoneText", "GuildRoster", "InCombatLockdown", "IsInGuild",
    "IsQuestFlaggedCompleted", "IsShiftKeyDown", "IsTradeSkillLinked", "MoneyInputFrame_SetCopper", "OpenMailFrame",
    "PlaySound", "RaidNotice_AddMessage", "RegisterAddonMessagePrefix", "SendAddonMessage", "SendMail",
    "SetSendMailMoney", "UnitClass", "UnitIsPlayer", "UnitIsUnit", "UnitLevel", "UnitName", "UnitNameUnmodified",
    "UseContainerItem",

    -- frames
    "ChatFrameUtil", "ChatTypeInfo", "DEFAULT_CHAT_FRAME", "GameTooltip", "ItemRefTooltip", "MailFrame", "Minimap",
    "RaidWarningFrame", "SendMailCODButton", "SendMailFrame", "SendMailMoney", "SendMailNameEditBox",
    "SendMailSendMoneyButton", "SendMailSubjectEditBox", "UIParent", "UISpecialFrames",

    -- constants
    "ATTACHMENTS_MAX_SEND", "BANK_CONTAINER", "CLASS_ICON_TCOORDS", "COMBATLOG_OBJECT_TYPE_PLAYER",
    "ITEM_QUALITY_COLORS", "NUM_BAG_SLOTS", "NUM_BANKBAGSLOTS", "NUM_TOTAL_EQUIPPED_BAG_SLOTS", "RAID_CLASS_COLORS",
    "SOUNDKIT", "STANDARD_TEXT_FONT",

    -- other addons the addon talks to when they're installed
    "Auctionator", "TSM_API",
}

-- Every file starts with "local ADDON, ns = ...", even where it only needs ns.
ignore = { "211/ADDON" }

-- Known and harmless; clean them up the next time someone changes these lines (and drop the exception):
-- Core.lua declares tinsert with the other table helpers but never uses it, and in Orders.lua's FillMail
-- the item loop reuses the name "id" for an item ID (the order's id isn't needed inside that loop).
files["SoggyAnvil/Core.lua"] = { ignore = { "211/tinsert" } }
files["SoggyAnvil/Orders.lua"] = { ignore = { "432/id" } }

-- The tests run outside the game with plain Lua 5.1 and build their own fake game.
files["tests/"] = { std = "lua51", globals = {}, read_globals = {}, ignore = {} }