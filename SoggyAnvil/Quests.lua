-- The Soggy Anvil: daily, weekly and other time-gated quests on WoW: Forever, and whether each of my
-- characters has done them since the last reset. Kept on this computer only (c.quests = { [key] = turned in at }).
--
-- The list comes from public guides, quest databases and Blizzard's hotfix notes, checked 6 December 2026
-- (client 1.60.1). Blizzard hasn't published a full list for Forever, so check these when patches land.
-- Quests are recognized by quest ID where known, otherwise by their title when turned in ("match", a Lua pattern).
local ADDON, ns = ...

local Now = GetServerTime
local DAY, WEEK = 86400, 7 * 86400

ns.QUESTS = {
    {
        key = "indemand", period = "weekly", level = 60, icon = "Interface\\Icons\\INV_Misc_Bag_10",
        name = "In Demand", where = "Pix Xizzix, Booty Bay (28.4, 75.8)",
        ids = { 96075, 96076, 96087, 96088 }, match = "^In Demand",
        req = "Level 60, either faction, once per character per week. Pix offers one version a week: "
            .. "Ancient Elven Curiosities (all three Dire Maul wings; West and North need the Crescent Key from Pusillin), "
            .. "Blackrock Legal Records (Blackrock Depths, Lower and Upper Blackrock Spire; Upper needs one Seal of Ascension "
            .. "in the group) or Titan Relics (Sunken Temple, Blackmaw Hold, Shaper's Terrace). A fourth, Plague Records "
            .. "(Scholomance and Stratholme), is in the game files. Shareable, but everyone hands it in. "
            .. "It leaves your quest log at the weekly reset, progress and all.",
        reward = "Undermine Satchel: a Gold Nugget, Huge Quartz Gem, Silver Necklace or Gold Ring "
            .. "(sells for 10, 20, 40 or 100 gold) plus some materials",
    },
    {
        -- one quest per week of the PvP season, "Field of Honor: Week 1" (96912) to "Week 10" (96921);
        -- week 5 opened at the 1 December 2026 reset (Americas), and missed weeks stay open
        key = "honor", period = "weekly", level = 60, icon = "Interface\\Icons\\INV_BannerPVP_02",
        name = "Field of Honor", where = "Wizzik Dustfizz, Gadgetzan, Tanaris (51.8, 27.2)",
        chain = { first = 96912, count = 10, anchor = 1796137200, anchorWeek = 5 },
        req = "Level 60, either faction. A new step opens at each weekly reset of the PvP season (10 weeks: duels, "
            .. "Warsong Gulch, Arathi Basin, Darkspear Islands, Gurubashi Arena, Alterac Valley). You can catch up on missed weeks, "
            .. "in order. Shows as done once every step open so far is finished.",
        reward = "Weeks 1-3: 300 Honor and 500 Rank Points each. Weeks 4, 7 and 10 also give a Legacy Point",
    },
    {
        key = "writs", period = "daily", icon = "Interface\\Icons\\INV_Scroll_03",
        name = "Craftsman's Writs", where = "Depends on the writ, e.g. Kixxle, Wetlands (50.2, 37.8)",
        match = "^Craftsman's Writ",
        req = "Either faction. Writs are rare world drops you can trade. Bring the item the writ asks for (Alchemy, Blacksmithing, Engineering, "
            .. "Leatherworking or Tailoring; you can buy it, but it can't be soulbound). Each writ can be handed in once a "
            .. "day, and you can do several different writs on the same day. Shows as done once you've handed in one today.",
        reward = "Reputation with the Azeroth Commerce Authority (Alliance) or Durotar Supply and Logistics (Horde): "
            .. "75 for Journeyman writs (Expert 125 and Artisan 200 are reported but disputed), plus a Coin Pouch",
    },
    {
        key = "fishing", period = "sunday", icon = "Interface\\Icons\\INV_Fishingpole_02",
        name = "Stranglethorn Fishing Extravaganza", where = "Stranglethorn coast; hand in to Riggle Bassbait or Jang, Booty Bay",
        match = "^%a+ Angler$",
        req = "Sundays 14:00 to 16:00 realm time. No sign-up: fish the Speckled Tastyfish schools. The first 250 to hand "
            .. "Riggle 40 fish win (Master Angler); Jang takes fish in fives from everyone else (Apprentice Angler). "
            .. "The fish expire after 4 hours.",
        reward = "Winners: Arcanite Fishing Pole, an Extravagant Extravaganza Coin and the Master Angler title. "
            .. "Jang: silver and coins to spend on his prizes",
    },
    {
        key = "faire", period = "faire", icon = "Interface\\Icons\\INV_Misc_Ticket_Darkmoon_01",
        name = "Darkmoon Faire turn-ins", where = "Elwynn Forest in odd months, Mulgore in even months",
        req = "One week a month: from 04:00 realm time on the Monday after the month's first Friday, to the next Monday "
            .. "04:00. Ticket turn-ins need level 1, 10, 20, 30 or 40 depending on the tier.",
        reward = "Darkmoon Faire tickets (prizes up to the level 60 Amulet and Orb of the Darkmoon), reputation and "
            .. "Sayge's fortune buffs",
    },
    {
        key = "veil", period = "holiday", from = { 12, 15 }, to = { 1, 2 }, icon = "Interface\\Icons\\INV_Holiday_Christmas_Present_01",
        name = "Feast of Winter Veil", where = "Greatfather Winter, Ironforge (33.2, 65.4) or Orgrimmar (52.5, 69.2)",
        req = "15 December 06:00 to 2 January 06:00 realm time. Quests from level 1 (Winter's Presents) to 40 "
            .. "(Metzen the Reindeer); The Hero of the Day needs Cooking 300. They start with Wulmort Jinglepocket "
            .. "(Ironforge) or Kaymard Copperpinch (Orgrimmar).",
        reward = "Holiday gifts, recipes and the Winter Clothes and Winter Boots patterns",
    },
}

ns.QUEST_PERIOD_NAMES = { daily = "Daily", weekly = "Weekly", sunday = "Weekly event", faire = "Monthly", holiday = "Holiday" }

local function Seconds(fn)
    local ok, s = pcall(fn or function() end)
    return ok and type(s) == "number" and s or nil
end
local function UntilDaily()
    local D = C_DateAndTime
    return Seconds(D and D.GetSecondsUntilDailyReset) or Seconds(GetQuestResetTime)
end
local function UntilWeekly()
    local D = C_DateAndTime
    return Seconds(D and D.GetSecondsUntilWeeklyReset)
end

-- Realm time: weekday (1 = Sunday), hour, minute, month, day, year
local function RealmClock()
    local D = C_DateAndTime
    local ok, t = pcall(D and D.GetCurrentCalendarTime or function() end)
    if ok and t then return t.weekday, t.hour, t.minute, t.month, t.monthDay, t.year end
    local d = date("*t")
    return d.wday, d.hour, d.min, d.month, d.day, d.year
end

-- Realm time as a number of seconds (only for differences between realm times).
local function RealmNow()
    local _, h, m, mo, d, y = RealmClock()
    return time({ year = y, month = mo, day = d, hour = h, min = m })
end

-- Fishing Extravaganza: seconds until next Sunday 14:00 realm time (negative while it's on: 2 hours).
local function UntilFishing()
    local wday, h, m = RealmClock()
    local s = ((1 - wday) % 7) * DAY + 14 * 3600 - (h * 3600 + m * 60)
    if s <= -2 * 3600 then s = s + WEEK end
    return s
end

-- Darkmoon Faire: opens 04:00 realm time on the Monday after the month's first Friday, for a week.
-- Returns seconds until it opens (negative while it's on), seconds until it closes, and where it is.
local function FaireTimes()
    local _, _, _, mo, _, y = RealmClock()
    local now = RealmNow()
    for _ = 1, 2 do -- this month, or next month if this month's is over
        local wday1 = date("*t", time({ year = y, month = mo, day = 1, hour = 12 })).wday
        local firstFriday = 1 + (6 - wday1) % 7
        local open = time({ year = y, month = mo, day = firstFriday + 3, hour = 4 })
        if now < open + WEEK then
            return open - now, open + WEEK - now, mo % 2 == 1 and "Elwynn Forest" or "Mulgore"
        end
        mo = mo + 1
        if mo > 12 then mo, y = 1, y + 1 end
    end
end

-- Days until a month/day date, counting from today (0 = today).
local function DaysUntil(month, day)
    local _, _, _, cm, cd, cy = RealmClock()
    local today = time({ year = cy, month = cm, day = cd, hour = 12 })
    local t = time({ year = cy, month = month, day = day, hour = 12 })
    if t < today then t = time({ year = cy + 1, month = month, day = day, hour = 12 }) end
    return math.floor((t - today) / DAY + 0.5)
end

-- When the current period started (server time), or nil if this quest can't be tracked.
local function PeriodStart(q)
    if q.period == "daily" then
        local s = UntilDaily()
        return s and (Now() + s - DAY)
    elseif q.period == "weekly" then
        local s = UntilWeekly()
        return s and (Now() + s - WEEK)
    elseif q.period == "sunday" then
        local s = UntilFishing()
        return Now() + (s > 0 and s - WEEK or s)
    end
end

-- Field of Honor: which week of the season it is (1..count), counted from a known week's reset.
local function ChainWeek(q)
    local start = PeriodStart(q)
    if not start then return nil end
    local ch = q.chain
    local week = ch.anchorWeek + math.floor((start - ch.anchor) / WEEK + 0.5) -- EU resets 13h after the Americas
    return math.max(1, math.min(ch.count, week))
end

-- true / false for a character this period; nil when it can't be told (no reset info, or not a tracked quest)
function ns.QuestDone(q, key)
    local start = PeriodStart(q)
    if not start then return nil end
    local c = ns.DB() and ns.DB().chars[key]
    local me = key == ns.MyKey()
    if q.chain then
        -- every step that's open so far: steps are one-off quests, so the game remembers them for good
        local week, steps = ChainWeek(q), 0
        if me then
            for i = 1, week do if ns.QuestFlagged(q.chain.first + i - 1) then steps = i else break end end
            local mine = ns.GetChar(key, true)
            mine.quests = mine.quests or {}
            mine.quests[q.key .. "Steps"] = steps
        else
            steps = c and c.quests and c.quests[q.key .. "Steps"] or 0
        end
        return steps >= week
    end
    if c and c.quests and (c.quests[q.key] or 0) >= start then return true end
    if me then
        for _, id in ipairs(q.ids or {}) do if ns.QuestFlagged(id) then return true end end
    end
    return false
end

-- "resets in 2d 3h" / "starts in 4d" / ..., and whether the quest can be done right now
function ns.QuestTimer(q)
    if q.period == "daily" or q.period == "weekly" then
        local s = q.period == "daily" and UntilDaily() or UntilWeekly()
        local text = s and ("resets in " .. ns.Duration(s)) or "reset time unknown"
        if q.chain and ChainWeek(q) then text = ("week %d of %d, %s"):format(ChainWeek(q), q.chain.count, text) end
        return text, true
    elseif q.period == "sunday" then
        local s = UntilFishing()
        if s <= 0 then return "on now, " .. ns.Duration(2 * 3600 + s) .. " left", true end
        return "starts in " .. ns.Duration(s), false
    elseif q.period == "faire" then
        local toOpen, toClose, where = FaireTimes()
        if not toOpen then return "see the calendar", nil end
        if toOpen <= 0 then return ("in %s, ends in %s"):format(where, ns.Duration(toClose)), true end
        return ("in %s, starts in %s"):format(where, ns.Duration(toOpen)), false
    elseif q.period == "holiday" then
        local toStart, toEnd = DaysUntil(q.from[1], q.from[2]), DaysUntil(q.to[1], q.to[2])
        if toEnd < toStart then return toEnd == 0 and "on now, ends today" or ("on now, ends in " .. toEnd .. "d"), true end
        return "starts in " .. toStart .. "d", false
    end
    return "see the calendar", nil
end

---------------------------------------------------------------------------
-- Recording turn-ins
---------------------------------------------------------------------------
local lastTitle -- the quest whose reward window is open (some clients can't name a quest from its ID)

local function Record(questID)
    local me = ns.MyKey()
    if not me or not ns.DB() then return end
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID) or lastTitle
    for _, q in ipairs(ns.QUESTS) do
        local hit = false
        for _, id in ipairs(q.ids or {}) do if id == questID then hit = true end end
        if not hit and q.match and type(title) == "string" and title:find(q.match) then hit = true end
        if hit then
            local c = ns.GetChar(me, true)
            c.quests = c.quests or {}
            c.quests[q.key] = Now()
            ns.RefreshUISoon()
        end
    end
end

local ev = CreateFrame("Frame")
for _, name in ipairs({ "QUEST_COMPLETE", "QUEST_TURNED_IN" }) do pcall(ev.RegisterEvent, ev, name) end
ev:SetScript("OnEvent", function(_, event, questID)
    if event == "QUEST_COMPLETE" then
        lastTitle = GetTitleText and GetTitleText()
    else
        Record(questID)
    end
end)
