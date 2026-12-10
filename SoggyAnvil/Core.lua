-- The Soggy Anvil: share profession recipes with your guild (made for Murloc Bath Water).
--
-- VERSIONING RULE, for every person and AI agent changing this addon:
--   Every release gets a new vX.Y.Z number. It lives in one place, "## Version:" in SoggyAnvil.toc,
--   and the code reads it from there.
--     X: big changes, or addon messages older versions can't understand
--     Y: big new features, like a new tab
--     Z: fixes and small additions, like a new button on an existing list
--   Bump it in the same change as the code, never ship a change under an old number, and name the
--   commit "vX.Y.Z: what changed". Guildmates' addons compare versions (see NotePeer) and the footer
--   shows "vX.Y.Z available" when someone runs a newer one, so a release without a new number never
--   shows up as an update.
--
-- How syncing works (all over the hidden GUILD addon channel, prefix "SoggyAnvil2"):
--   H^version                          "hello, I run The Soggy Anvil <version>"
--   R[^n.fingerprint]                  "roll call" - everyone online says hello and announces what they have
--                                      (n.fingerprint: how many recipe lists I have, plus a hash of them)
--   V^char^prof^ts^skill^max[^r]       "I have data for char/prof, last changed at ts"
--   Q^char^prof[^ts^1,4,7]             "please send char/prof" - or only the listed parts of version ts
--   D^char^prof^ts^skill^max^i^n^ids[^r]  one chunk (i of n) of the recipe list
--   L^char^prof1,prof2                 the full list of professions that char currently has
--   O^id^from^to^recipe^qty^status^by^updated^prof^note^placed^paid^price   a craft order (see Orders.lua)
--   P, G, K, W, E, J, M, B, C          profiles, shared stock, wishlist, events, mains/alts, bounties and claims (see Guild.lua)
--   A^char                             "please announce (V) everything you have for char" (sent when an L
--                                      names a profession we have nothing for - the V was probably lost)
--
-- A trailing "^r" on V and D means "I'm passing on someone else's data". When someone sends R,
-- everyone also announces what they've saved for guildmates who are offline, and answers Q for
-- them. That way two people who are never online at the same time still get each other's
-- recipes. Each copy waits a random moment and skips what someone else already sent, so a
-- newcomer gets about one announcement per character. If the roll call's fingerprint matches
-- ours, the newcomer already has every list we have and nothing is passed on.
-- Older versions ignore the "^r" and the fingerprint.
-- Profession lists (L) and craft orders are only ever sent by their owners.
--
-- Recipe IDs are spell IDs sent in base 36 to keep messages short. If an ID can't be
-- found (some Classic recipes), the recipe name is sent instead, prefixed with "~".
--
-- Version 1.2 keeps the same prefix and messages as 1.1, so both versions work together.
-- Unknown message types are ignored, which is how 1.1 treats "H".

local ADDON, ns = ...
_G.SoggyAnvil = ns

-- the version comes from the .toc (see the versioning rule at the top)
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local VERSION = GetMeta(ADDON, "Version") or "?"
ns.VERSION = VERSION

-- Is version a newer than b? Compares number by number, so "1.10.0" beats "1.9.2".
local function IsNewerVersion(a, b)
    local x, y = {}, {}
    for n in tostring(a):gmatch("%d+") do x[#x + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do y[#y + 1] = tonumber(n) end
    for i = 1, math.max(#x, #y) do
        if (x[i] or 0) ~= (y[i] or 0) then return (x[i] or 0) > (y[i] or 0) end
    end
    return false
end

-- The newest version a guildmate runs, if it's newer than mine (remembered between sessions).
function ns.NewerVersion()
    local v = SoggyAnvilDB and SoggyAnvilDB.newestVersion
    return v and IsNewerVersion(v, VERSION) and v or nil
end

local PREFIX = "SoggyAnvil2"
local MAX_MSG = 250

-- Sending pace: a small burst, then one message every 1.2 seconds (Forever's limits are tight).
local BUCKET_MAX, REFILL_SECONDS = 4, 1.2
-- How long to wait for a requested recipe list before asking again, and how often.
local REQUEST_TIMEOUT, REQUEST_TRIES = 30, 8
-- Every ~10 minutes everyone repeats a short "here's what I have", so anything missed gets picked up.
local HEARTBEAT_SECONDS = 600

local floor, tinsert, tremove, concat = math.floor, table.insert, table.remove, table.concat

ns.roster = {}
ns.guild = nil
ns.peers = {}   -- [name] = { seen = GetTime(), version = "1.2.0" or "1.1" }
ns.stats = { sent = 0, failed = 0, received = 0, echo = 0, secret = 0 }

local DB, myKey, myFirst

---------------------------------------------------------------------------
-- Client compatibility helpers
---------------------------------------------------------------------------
local SendAddon = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix

-- Newer clients can hand addons "secret" values that can't be compared or read.
local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function AnySecret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local nameCache = {}
function ns.SpellName(id)
    local n = nameCache[id]
    if n then return n end
    if C_Spell and C_Spell.GetSpellName then
        n = C_Spell.GetSpellName(id)
    elseif GetSpellInfo then
        n = GetSpellInfo(id)
    end
    if not n and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
        if ok and info then n = info.name end
    end
    if n then nameCache[id] = n end
    return n
end

local iconCache = {}
function ns.RecipeIcon(id)
    local t = iconCache[id]
    if t then return t end
    if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
        local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
        if ok and info and info.icon then t = info.icon end
    end
    if not t then
        if C_Spell and C_Spell.GetSpellTexture then t = C_Spell.GetSpellTexture(id)
        elseif GetSpellTexture then t = GetSpellTexture(id) end
    end
    if t then iconCache[id] = t end
    return t
end

function ns.SpellLink(id)
    if C_Spell and C_Spell.GetSpellLink then return C_Spell.GetSpellLink(id) end
    if GetSpellLink then return GetSpellLink(id) end
end

-- The item a recipe makes (nil for things like enchants).
local productOf = {}
function ns.RecipeProduct(id)
    if type(id) ~= "number" then return nil end
    local v = productOf[id]
    if v ~= nil then return v or nil end
    local out
    if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then
        local ok, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, id, false)
        local o = ok and type(sch) == "table" and sch.outputItemID
        if type(o) == "number" and not IsSecret(o) and o > 0 then out = o end
    end
    productOf[id] = out or false
    return out
end

-- GetItemInfo on any client (does nothing where there is none); call it through pcall.
ns.GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo or function() end

local function ItemLink(item)
    local ok, _, link = pcall(ns.GetItemInfo, item)
    if ok and type(link) == "string" and not IsSecret(link) and link:find("|H", 1, true) then return link end
end
ns.ItemLink = ItemLink

-- Best link for a recipe: the item it makes, else the recipe spell, else its name.
-- The item may not be loaded yet, so the answer comes through `done(link)` (at most ~1.5s later).
function ns.CraftLink(id, name, done)
    local function fallback()
        local ok, l = pcall(ns.SpellLink, id)
        if ok and type(l) == "string" and not IsSecret(l) and l ~= "" then return l end
        return name
    end
    local item = ns.RecipeProduct(id)
    if not item then done(fallback()); return end
    local link = ItemLink(item)
    if link then done(link); return end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
    local tries = 0
    local function poll()
        tries = tries + 1
        local l = ItemLink(item)
        if l then done(l)
        elseif tries >= 6 then done(fallback())
        else C_Timer.After(0.25, poll) end
    end
    C_Timer.After(0.25, poll)
end

function ns.RequestRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

local function CurrentGuild()
    if not IsInGuild() then return nil end
    local g = GetGuildInfo("player")
    if g == "" then return nil end
    return g
end

---------------------------------------------------------------------------
-- Chat output and the flight recorder
--
-- Every sync event is written to SoggyAnvilDB.log (the last 500 lines), so a problem
-- can be read from the save file after /reload. /anvil debug also shows it in chat.
---------------------------------------------------------------------------
local LOG_MAX = 500
local earlyLog = {}
ns.debug = false

function ns.Log(fmt, ...)
    local ok, text = pcall(string.format, fmt, ...)
    if not ok then text = tostring(fmt) end
    local line = date("%H:%M:%S ") .. text
    local log = (DB and DB.log) or earlyLog
    log[#log + 1] = line
    if #log > LOG_MAX + 100 then
        local keep = {}
        for i = #log - LOG_MAX + 1, #log do keep[#keep + 1] = log[i] end
        if DB and DB.log == log then DB.log = keep else earlyLog = keep end
    end
    if ns.debug and DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff888888[Anvil]|r " .. text)
    end
end

function ns.Debug(msg) ns.Log("%s", tostring(msg)) end

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffc75cThe Soggy Anvil:|r " .. tostring(msg))
end

-- Character keys are plain names. WoW Forever often gives an empty server name,
-- and everyone in a guild is on the same server.
local function NormalizeName(name)
    if type(name) ~= "string" or name == "" then return nil end
    return (name:match("^[^-]+")) or name
end
ns.NormalizeName = NormalizeName

-- WoW Forever characters have a surname: the guild list and addon messages say "Yasuo Hasakey",
-- while UnitName("player") returns "Yasuo", "Hasakey". The full name is the unique one, so that's the key.
local SURNAME_SEP = " "
if type(Constants) == "table" and type(Constants.CharacterNameSeparatorConsts) == "table"
    and type(Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) == "string" then
    SURNAME_SEP = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
end
ns.SURNAME_SEP = SURNAME_SEP

local function ReadMyName()
    local first, second = (UnitNameUnmodified or UnitName)("player")
    if IsSecret(first) or type(first) ~= "string" or first == "" then return nil end
    first = NormalizeName(first)
    if not IsSecret(second) and type(second) == "string" and second ~= "" then
        -- elsewhere the second value is a realm name: never treat that as a surname
        local realm = GetRealmName and GetRealmName() or ""
        local norm = GetNormalizedRealmName and GetNormalizedRealmName()
        if IsSecret(realm) or type(realm) ~= "string" then realm = "" end
        if second ~= realm and second ~= norm and second ~= realm:gsub("[%s%-]", "") then
            return first .. SURNAME_SEP .. second, first
        end
    end
    return first, first
end

---------------------------------------------------------------------------
-- Encoding
---------------------------------------------------------------------------
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function EncodeToken(t)
    if type(t) == "number" then
        local s, n = "", floor(t)
        repeat
            local d = n % 36
            s = DIGITS:sub(d + 1, d + 1) .. s
            n = floor(n / 36)
        until n == 0
        return s
    end
    return "~" .. t
end

local function DecodeToken(s)
    if s:sub(1, 1) == "~" then
        local name = s:sub(2)
        return name ~= "" and name or nil
    end
    return tonumber(s, 36)
end

local function CleanName(s)
    return (s:gsub("[,%^~|]", ""))
end

ns.EncodeToken, ns.DecodeToken = EncodeToken, DecodeToken

local function TokenKey(t)
    return type(t) == "number" and ("#" .. t) or ("~" .. t)
end
ns.TokenKey = TokenKey

local function SortTokens(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta == "number" end
    return a < b
end

-- Profession names can differ slightly between game functions (e.g. "Cooking" vs
-- "Classic Cooking"), so treat names that contain each other as the same profession.
local function SameProf(a, b)
    if a == b then return true end
    if a == "" or b == "" then return false end
    return a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- Database
---------------------------------------------------------------------------
function ns.GetChar(key, create)
    local c = DB.chars[key]
    if not c and create then
        c = { profs = {} }
        DB.chars[key] = c
    end
    return c
end

function ns.IsMine(key) return DB.mine[key] == true end

-- The name the game uses for a saved character: its full "Name Surname" when we know it.
function ns.FullName(key)
    if type(key) ~= "string" then return key end
    local c = DB and DB.chars[key]
    local owner = c and c.owner
    if type(owner) == "string" and owner ~= key and owner:sub(1, #key + #SURNAME_SEP) == key .. SURNAME_SEP then
        return owner
    end
    return key
end

-- The roster entry for a saved character (by its key, or its full name).
function ns.RosterOf(key)
    return ns.roster[key] or ns.roster[ns.FullName(key)]
end

-- What we heard from a saved character's player (by its key, or its full name).
function ns.PeerOf(key)
    return ns.peers[key] or ns.peers[ns.FullName(key)]
end
function ns.MyKey() return myKey end
function ns.DB() return DB end

-- Whether a saved character belongs to the current guild and should be shown.
function ns.IsVisible(key, c)
    c = c or (DB and DB.chars[key])
    if not c or not ns.guild or c.guild ~= ns.guild or not next(c.profs) then return false end
    -- Only trust the roster for hiding ex-members if it actually lists offline people.
    return not ns.rosterHasOffline or ns.RosterOf(key) ~= nil or DB.mine[key] == true
end

-- Characters that belong to the current guild and should be shown.
function ns.VisibleChars()
    local out = {}
    if not ns.guild or not DB then return out end
    local me = DB.chars[myKey]
    if me then me.guild = ns.guild end
    for key, c in pairs(DB.chars) do
        if ns.IsVisible(key, c) then out[#out + 1] = { key = key, c = c } end
    end
    return out
end

function ns.IsOnline(key)
    if key == myKey then return true end
    -- Heard from them in the last 10 minutes: online, even if the roster hasn't caught up yet.
    local p = ns.PeerOf(key)
    if p and GetTime() - p.seen < 600 then return true end
    local r = ns.RosterOf(key)
    return r ~= nil and r.online == true
end

-- Stricter than IsOnline, for deciding whether to pass on someone's data: when the roster
-- knows the person, it decides (IsOnline still says "online" for 10 minutes after logging off).
local function OnlineNow(key)
    if type(key) ~= "string" or key == "" then return false end
    if key == myKey then return true end
    local r = ns.RosterOf(key)
    if r then return r.online == true end
    return ns.IsOnline(key)
end

-- True if the player who owns this character is online - on it, or on another character
-- (players announce their alts themselves).
function ns.OwnerOnline(key)
    if OnlineNow(key) then return true end
    local c = DB and DB.chars[key]
    return c ~= nil and c.owner ~= nil and OnlineNow(c.owner)
end

-- Guildmates running the addon that we heard from in the last 15 minutes.
function ns.ActivePeers()
    local out, now = {}, GetTime()
    for name, p in pairs(ns.peers) do
        if now - p.seen < 900 then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

-- "ok": we've heard the guild addon channel working; "waiting": nothing heard yet; "paused": chat lockdown
function ns.LinkState()
    if ns.pausedReason then return "paused", ns.pausedReason end
    local now = GetTime()
    if (ns.lastEcho and now - ns.lastEcho < 900) or #ns.ActivePeers() > 0 then return "ok" end
    if ns.stats.failed > 0 and ns.stats.sent == 0 then return "failing", ns.lastSendError end
    return "waiting"
end

---------------------------------------------------------------------------
-- Timers
---------------------------------------------------------------------------
local pendingTimers = {}
local function Debounce(key, delay, fn)
    if pendingTimers[key] then return end
    pendingTimers[key] = true
    C_Timer.After(delay, function()
        pendingTimers[key] = nil
        fn()
    end)
end
ns.Debounce = Debounce

-- A new id for orders, wishes and events: the time plus a random part, unique in `tbl`.
function ns.NewId(tbl)
    local id
    repeat id = ("%x%04x"):format(GetServerTime(), math.random(0, 65535)) until not tbl[id]
    return id
end

local function RefreshUISoon()
    if ns.ClearCraftIndex then ns.ClearCraftIndex() end -- item tooltips' "Guild crafters" (UI.lua)
    Debounce("ui", 0.3, function() if ns.RefreshUI then ns.RefreshUI() end end)
    if ns.RefreshMailPanel then Debounce("mailpanel", 0.3, ns.RefreshMailPanel) end
end
ns.RefreshUISoon = RefreshUISoon

---------------------------------------------------------------------------
-- Send queue
---------------------------------------------------------------------------
local ctrlQ, dataQ = {}, {}
local queuedData = {}   -- [char^prof] = true while its chunks are waiting to go out
local sentAt = {}       -- [char^prof] = GetTime() when its last chunk went out
local tokens, lastRefill = BUCKET_MAX, nil
local failStreak, holdUntil = 0, 0

-- What we've recently heard others send, so that passing on data doesn't repeat it.
local seenV = {}       -- [char^prof] = { ts = newest announced, t = GetTime() }
local seenD = {}       -- [char^prof^ts] = GetTime() when someone last sent a chunk of it
local lastRollAt = -100 -- when we last got a roll call; a relayed V is skipped only if heard after it
ns.stats.relayed = 0   -- recipe lists we passed on for offline guildmates

local resultNames
local function ResultName(code)
    if not resultNames then
        resultNames = {}
        local enum = Enum and Enum.SendAddonMessageResult
        if type(enum) == "table" then
            for k, v in pairs(enum) do resultNames[v] = k end
        end
    end
    return resultNames[code] or ("code " .. tostring(code))
end

local recentSent, recentCount = {}, 0
local function RawSend(msg)
    recentCount = recentCount + 1
    if recentCount > 300 then wipe(recentSent); recentCount = 0 end
    recentSent[msg] = GetTime()
    local ok, r = pcall(SendAddon, PREFIX, msg, "GUILD")
    if not ok then return false, "error: " .. tostring(r) end
    if IsSecret(r) or r == nil or r == true then return true end
    if r == false then return false, "refused" end
    if type(r) == "number" and r ~= 0 then return false, ResultName(r) end
    return true
end

local function Describe(msg)
    local t, a, b, _, _, _, i, n = strsplit("^", msg)
    if t == "D" then return ("D %s/%s part %s of %s"):format(tostring(a), tostring(b), tostring(i), tostring(n)) end
    return msg:sub(1, 80)
end

local function ChatLocked()
    if InCombatLockdown and InCombatLockdown() then return "in combat" end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if not ok or IsSecret(locked) or locked == true then return "chat is locked by the game" end
    end
end

-- skip (optional): checked when the message's turn comes; if it returns true, the message is dropped.
local function QueueCtrl(msg, skip)
    for _, item in ipairs(ctrlQ) do if item.msg == msg then return end end
    ctrlQ[#ctrlQ + 1] = { msg = msg, skip = skip }
end

function ns.QueueLength() return #ctrlQ + #dataQ end
ns.QueueCtrl = QueueCtrl

-- Bulk data (shared stock) waits behind control messages, like recipe lists do.
function ns.QueueData(msg)
    for _, item in ipairs(dataQ) do if item.msg == msg then return end end
    dataQ[#dataQ + 1] = { msg = msg }
end

local function ProcessQueue()
    if not IsInGuild() then
        if #ctrlQ + #dataQ > 0 then
            wipe(ctrlQ); wipe(dataQ); wipe(queuedData)
        end
        return
    end
    local now = GetTime()
    lastRefill = lastRefill or now
    tokens = math.min(BUCKET_MAX, tokens + (now - lastRefill) / REFILL_SECONDS)
    lastRefill = now
    if #ctrlQ + #dataQ == 0 or now < holdUntil then return end

    local locked = ChatLocked()
    if locked then
        if ns.pausedReason ~= locked then ns.Log("Sending paused: %s", locked) end
        ns.pausedReason = locked
        return
    elseif ns.pausedReason then
        ns.Log("Sending resumed")
        ns.pausedReason = nil
    end

    while tokens >= 1 do
        -- Short messages go first, but take turns with recipe data when both are waiting,
        -- so a long list of announcements can't hold the data back.
        local q = (#ctrlQ > 0 and not (lastWasCtrl and #dataQ > 0)) and ctrlQ or dataQ
        local item = q[1]
        if not item then return end
        if item.skip and item.skip() then
            tremove(q, 1)
            if item.done then queuedData[item.done] = nil end
            ns.Log("Skipped, someone else sent it: %s", Describe(item.msg))
        else
            local ok, why = RawSend(item.msg)
            if ok then
                lastWasCtrl = (q == ctrlQ)
                tremove(q, 1)
                tokens = tokens - 1
                failStreak = 0
                ns.stats.sent = ns.stats.sent + 1
                ns.lastSendError = nil
                if item.done then
                    queuedData[item.done] = nil
                    sentAt[item.done] = now
                end
                ns.Log("-> %s", Describe(item.msg))
            else
                failStreak = failStreak + 1
                local wait = math.min(30, 2 ^ failStreak)
                holdUntil = now + wait
                ns.stats.failed = ns.stats.failed + 1
                ns.lastSendError = why
                item.fails = (item.fails or 0) + 1
                if item.fails >= 3 and not tostring(why):find("Throttle") then
                    -- the game rejects this one message: skip it so it doesn't block everything behind it
                    tremove(q, 1)
                    if item.done then queuedData[item.done] = nil end
                    ns.Log("Send FAILED (%s) 3 times - skipped: %s", tostring(why), Describe(item.msg))
                else
                    ns.Log("Send FAILED (%s), retrying in %ds: %s", tostring(why), wait, Describe(item.msg))
                end
                return
            end
        end
    end
end

local function BuildChunks(p)
    local chunks, cur, curLen = {}, {}, 0
    for _, t in ipairs(p.recipes or {}) do
        local s = EncodeToken(t)
        local add = #s + (curLen > 0 and 1 or 0)
        if curLen + add > MAX_MSG - 100 and #cur > 0 then
            chunks[#chunks + 1] = concat(cur, ",")
            cur, curLen, add = {}, 0, #s
        end
        cur[#cur + 1] = s
        curLen = curLen + add
    end
    chunks[#chunks + 1] = concat(cur, ",")
    return chunks
end

-- Queue a recipe list for sending. `parts` (optional) = { [index] = true } to resend only those parts.
-- relay = true when it's someone else's list: each chunk is dropped if another guildmate is
-- already sending the same list (receivers combine chunks from different senders).
local function SendProf(char, prof, parts, relay)
    local key = char .. "^" .. prof
    if queuedData[key] then return end -- the whole list is already on its way
    local c = DB.chars[char]
    local p = c and c.profs[prof]
    if not p then return end
    if not parts and sentAt[key] and GetTime() - sentAt[key] < 8 then return end -- just sent it to everyone

    local head = ("D^%s^%s^%d^%d^%d^"):format(char, prof, p.ts or 0, p.skill or 0, p.max or 0)
    local tail, skip = "", nil
    if relay then
        local tkey = key .. "^" .. (p.ts or 0)
        tail = "^r"
        skip = function() return seenD[tkey] ~= nil and GetTime() - seenD[tkey] < 15 end
    end
    local chunks = BuildChunks(p)
    local total = #chunks
    local items = {}
    for i, chunk in ipairs(chunks) do
        if not parts or parts[i] then
            local msg = head .. i .. "^" .. total .. "^" .. chunk .. tail
            local dup = false
            for _, q in ipairs(dataQ) do if q.msg == msg then dup = true; break end end
            if not dup then items[#items + 1] = { msg = msg, skip = skip } end
        end
    end
    if #items == 0 then return end
    if not parts then
        queuedData[key] = true
        items[#items].done = key
    end
    for _, item in ipairs(items) do dataQ[#dataQ + 1] = item end
    if relay then ns.stats.relayed = ns.stats.relayed + 1 end
    ns.Log("Queued %s/%s: %d recipes, %d of %d parts%s", char, prof, #(p.recipes or {}), #items, total,
        relay and " (passing it on)" or "")
end

-- relay = true when announcing someone else's data: dropped if someone already announced
-- the same (or newer) data since the last roll call.
local function Announce(char, prof, relay)
    local c = DB.chars[char]
    local p = c and c.profs[prof]
    if not p or not IsInGuild() then return end
    local msg = ("V^%s^%s^%d^%d^%d"):format(char, prof, p.ts or 0, p.skill or 0, p.max or 0)
    if not relay then return QueueCtrl(msg) end
    local key, ts = char .. "^" .. prof, p.ts or 0
    QueueCtrl(msg .. "^r", function()
        local s = seenV[key]
        return s ~= nil and s.ts >= ts and s.t >= lastRollAt
    end)
end

local function AnnounceAll()
    QueueCtrl("H^" .. VERSION)
    -- craft orders I placed or am crafting (Orders.lua)
    if ns.AnnounceOrders then
        local ok, err = pcall(ns.AnnounceOrders)
        if not ok then ns.Log("ERROR announcing orders: %s", tostring(err)) end
    end
    -- profiles, stock, wishes and events (Guild.lua)
    if ns.AnnounceGuild then
        local ok, err = pcall(ns.AnnounceGuild)
        if not ok then ns.Log("ERROR announcing guild data: %s", tostring(err)) end
    end
    for char in pairs(DB.mine) do
        local c = DB.chars[char]
        if c and c.guild == ns.guild then
            if c.profList and #c.profList > 0 then
                QueueCtrl("L^" .. char .. "^" .. concat(c.profList, ","))
            end
            for prof in pairs(c.profs) do Announce(char, prof) end
        end
    end
end

-- A short fingerprint of every recipe list we know: how many, and a hash of who/which/which version.
-- Two guildmates with the same fingerprint have the same lists, so there's nothing to pass on.
local function StrHash(str)
    local h = 0
    for i = 1, #str do h = (h * 31 + str:byte(i)) % 16777213 end
    return h
end

function ns.Fingerprint()
    local sum, n = 0, 0
    for _, v in ipairs(ns.VisibleChars()) do
        for prof, p in pairs(v.c.profs) do
            sum = (sum + StrHash(v.key .. "^" .. prof .. "^" .. (p.ts or 0))) % 4294967291
            n = n + 1
        end
    end
    return n .. "." .. EncodeToken(sum)
end

local function RollCall()
    return "R^" .. ns.Fingerprint()
end

-- After a roll call: announce what we've saved for guildmates who are offline right now.
local function RelayAll()
    local list = {}
    for _, v in ipairs(ns.VisibleChars()) do
        if not DB.mine[v.key] and not ns.OwnerOnline(v.key) then list[#list + 1] = v.key end
    end
    if #list == 0 then return end
    -- Shuffle, so different guildmates start with different characters and skip each other's.
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
    local n = 0
    for _, char in ipairs(list) do
        for prof in pairs(DB.chars[char].profs) do
            Announce(char, prof, true)
            n = n + 1
        end
    end
    ns.Log("Offering %d recipe lists of %d offline guildmates", n, #list)
end

---------------------------------------------------------------------------
-- Storing my own scans
---------------------------------------------------------------------------
function ns.StoreMine(prof, skill, max, list, merge)
    if not prof or prof == "" or not DB then return end
    prof = CleanName(prof)
    ns.guild = ns.guild or CurrentGuild()
    local c = ns.GetChar(myKey, true)
    c.guild = ns.guild or c.guild
    local p = c.profs[prof]

    local seen, out = {}, {}
    local function add(t)
        local k = TokenKey(t)
        if not seen[k] then seen[k] = true; out[#out + 1] = t end
    end
    if merge and p and p.recipes then for _, t in ipairs(p.recipes) do add(t) end end
    for _, t in ipairs(list) do add(t) end
    table.sort(out, SortTokens)

    local oldSig
    if p and p.recipes then
        local tmp = {}
        for i, t in ipairs(p.recipes) do tmp[i] = TokenKey(t) end
        oldSig = concat(tmp, ",")
    end
    local newTmp = {}
    for i, t in ipairs(out) do newTmp[i] = TokenKey(t) end
    local newSig = concat(newTmp, ",")

    local changed = false
    if not p then
        p = {}
        c.profs[prof] = p
        changed = true
    end
    if oldSig ~= newSig then
        p.recipes = out
        p.ts = GetServerTime()
        changed = true
        ns.Print(("Saved %d %s recipes%s."):format(#out, prof,
            IsInGuild() and " - sharing with your guild" or " (join a guild to share them)"))
        ns.Log("Saved my %s: %d recipes (ts %d)", prof, #out, p.ts)
    end
    if p.skill ~= skill or p.max ~= max then
        p.skill, p.max = skill, max
        changed = true
    end
    if changed then
        Debounce("announce:" .. prof, 3, function() Announce(myKey, prof) end)
        RefreshUISoon()
    end
end

---------------------------------------------------------------------------
-- Crafting cooldowns (transmutes, Mooncloth...): c.cds[token] = server time it's ready again, 0 = ready.
-- The game only tells us about a cooldown while it runs, so a recipe is tracked from its first use on;
-- these are tracked straight away.
---------------------------------------------------------------------------
local KNOWN_CDS = { [17187] = true, [18560] = true } -- Transmute: Arcanite, Mooncloth
local cdsChanged = false

local function NoteCooldown(tok, left)
    left = (type(left) == "number" and not IsSecret(left)) and left or 0
    if not tok or (left <= 0 and not KNOWN_CDS[tok] and not (DB.chars[myKey] and DB.chars[myKey].cds and DB.chars[myKey].cds[tok])) then return end
    local c = ns.GetChar(myKey, true)
    c.cds = c.cds or {}
    local old = c.cds[tok]
    local at = left > 0 and (GetServerTime() + floor(left)) or 0
    if at == 0 and old and old <= GetServerTime() then return end -- was ready, still ready
    if not old or math.abs(old - at) > 60 then
        c.cds[tok] = at
        cdsChanged = true
    end
end

local function CooldownsScanned()
    if cdsChanged and ns.ProfileChanged then ns.ProfileChanged() end
    cdsChanged = false
end

---------------------------------------------------------------------------
-- Scanning the profession window
---------------------------------------------------------------------------
local function TokenFromLink(link, name)
    if link then
        local id = link:match("enchant:(%d+)") or link:match("spell:(%d+)")
        if id then return tonumber(id) end
    end
    if name and name ~= "" then return CleanName(name) end
end

-- Skill level from the character's profession list (works even when the window's info is 0).
local function SkillFromProfessions(profName)
    if not GetProfessions or not GetProfessionInfo then return end
    for _, idx in pairs({ GetProfessions() }) do
        local name, _, rank, maxRank = GetProfessionInfo(idx)
        if name == profName then return rank, maxRank end
    end
end

-- Does this recipe belong to the profession that's open? Compares IDs first, then names.
local function RecipeBelongs(T, id, base)
    if not T.GetProfessionInfoByRecipeID then return true end
    local ok, pinfo = pcall(T.GetProfessionInfoByRecipeID, id)
    if not ok or not pinfo then return true end
    local baseID = base.professionID
    if baseID and baseID ~= 0 then
        if pinfo.professionID == baseID or pinfo.parentProfessionID == baseID then return true end
    end
    local want = base.professionName
    for _, n in ipairs({ pinfo.parentProfessionName or "", pinfo.professionName or "" }) do
        if n ~= "" and (n == want or n:find(want, 1, true) or want:find(n, 1, true)) then return true end
    end
    -- nothing to compare with: don't block the scan
    return not (pinfo.professionName and pinfo.professionName ~= "") and not (pinfo.parentProfessionName and pinfo.parentProfessionName ~= "")
end

local function ScanRetail()
    local T = C_TradeSkillUI
    if not T or not T.GetAllRecipeIDs then return end
    if (T.IsTradeSkillLinked and T.IsTradeSkillLinked())
        or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) then
        ns.Debug("Skipped: this is someone else's profession window.")
        return
    end
    local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    local profName = info and info.professionName
    if (not profName or profName == "") and GetTradeSkillLine then profName = GetTradeSkillLine() end
    if not profName or profName == "" or profName == "UNKNOWN" then
        ns.Debug("Profession window not ready yet (no name).")
        ns.scanRetries = (ns.scanRetries or 0) + 1
        if ns.scanRetries <= 5 then C_Timer.After(1, ns.Scan) end
        return
    end
    info = info or {}
    info.professionName = profName

    local ids = T.GetAllRecipeIDs()
    if not ids or #ids == 0 then
        ns.Debug(profName .. ": recipe list is empty so far, retrying...")
        ns.scanRetries = (ns.scanRetries or 0) + 1
        if ns.scanRetries <= 5 then C_Timer.After(1, ns.Scan) end
        return
    end

    -- Right after switching professions the list can still hold the previous one's recipes.
    -- Check a few recipes; if most don't belong, wait a moment and try again.
    local checked, wrong = 0, 0
    for i = 1, math.min(5, #ids) do
        checked = checked + 1
        if not RecipeBelongs(T, ids[i], info) then wrong = wrong + 1 end
    end
    if wrong > checked / 2 and (ns.scanRetries or 0) < 4 then
        ns.Debug(("%s: list still looks like another profession (%d/%d), retrying..."):format(profName, wrong, checked))
        ns.scanRetries = (ns.scanRetries or 0) + 1
        C_Timer.After(0.7, ns.Scan)
        return
    end
    ns.scanRetries = 0

    local learned = {}
    for _, id in ipairs(ids) do
        local ok, r = pcall(T.GetRecipeInfo, id)
        if ok and r and r.learned then
            learned[#learned + 1] = id
            if T.GetRecipeCooldown then
                local okc, left = pcall(T.GetRecipeCooldown, id)
                if okc then NoteCooldown(id, left) end
            end
        end
    end
    CooldownsScanned()

    local skill, max = info.skillLevel or 0, info.maxSkillLevel or 0
    local child = T.GetChildProfessionInfo and T.GetChildProfessionInfo()
    if child and child.maxSkillLevel and child.maxSkillLevel > 0 then
        skill, max = child.skillLevel or 0, child.maxSkillLevel
    end
    if (max or 0) == 0 then
        local r, m = SkillFromProfessions(profName)
        if r then skill, max = r, m end
    end

    ns.Debug(("%s: %d recipes in window, %d learned, skill %d/%d"):format(profName, #ids, #learned, skill or 0, max or 0))
    if #learned == 0 then
        ns.Debug(profName .. ": no learned recipes found - nothing to share.")
        return
    end
    ns.StoreMine(profName, skill, max, learned, false)
end

local function ScanClassicTrade()
    if not GetTradeSkillLine or not GetNumTradeSkills then return end
    if IsTradeSkillLinked and IsTradeSkillLinked() then return end
    local name, rank, max = GetTradeSkillLine()
    if not name or name == "UNKNOWN" then return end
    local n = GetNumTradeSkills()
    if not n or n == 0 then return end

    -- Collapsed categories hide their recipes, so expand everything first.
    for i = 1, n do
        local _, rtype, _, expanded = GetTradeSkillInfo(i)
        if (rtype == "header" or rtype == "subheader") and not expanded and ExpandTradeSkillSubClass then
            ExpandTradeSkillSubClass(0)
            return -- TRADE_SKILL_UPDATE will fire again and we rescan
        end
    end

    local list = {}
    for i = 1, n do
        local rname, rtype = GetTradeSkillInfo(i)
        if rname and rtype ~= "header" and rtype ~= "subheader" then
            local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
            local tok = TokenFromLink(link, rname)
            if tok then
                list[#list + 1] = tok
                if GetTradeSkillCooldown then NoteCooldown(tok, GetTradeSkillCooldown(i)) end
            end
        end
    end
    CooldownsScanned()
    -- merge=true: search/"have materials" filters can hide recipes, so never drop known ones.
    ns.StoreMine(name, rank or 0, max or 0, list, true)
end

local function ScanClassicCraft()
    if not GetCraftDisplaySkillLine or not GetNumCrafts then return end
    local name, rank, max = GetCraftDisplaySkillLine()
    if not name then return end -- e.g. Beast Training
    local list = {}
    for i = 1, GetNumCrafts() do
        local cname, _, ctype = GetCraftInfo(i)
        if cname and ctype ~= "header" then
            local link = (GetCraftRecipeLink and GetCraftRecipeLink(i)) or (GetCraftItemLink and GetCraftItemLink(i))
            local tok = TokenFromLink(link, cname)
            if tok then list[#list + 1] = tok end
        end
    end
    ns.StoreMine(name, rank or 0, max or 0, list, true)
end

local scanErrorShown = false
local function Scan()
    local fn = (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) and ScanRetail or ScanClassicTrade
    local ok, err = pcall(fn)
    if not ok and not scanErrorShown then
        scanErrorShown = true
        ns.Print("|cffff5555Couldn't read the profession window:|r " .. tostring(err))
        ns.Print("Please send this message to whoever maintains The Soggy Anvil.")
    end
end
ns.Scan = Scan

-- The professions this character has, from the game's profession list.
local function MyProfessionNames()
    local list = {}
    if not GetProfessions or not GetProfessionInfo then return list end
    for _, idx in pairs({ GetProfessions() }) do
        local ok, pname = pcall(GetProfessionInfo, idx)
        if ok and type(pname) == "string" and pname ~= "" then list[#list + 1] = CleanName(pname) end
    end
    table.sort(list)
    return list
end

-- Drop professions this character no longer has. Only when the game's list is loaded,
-- and names are compared loosely so a naming difference never deletes real data.
local function PruneMyProfs()
    local list = MyProfessionNames()
    if #list == 0 then return end
    local c = ns.GetChar(myKey, true)
    for prof in pairs(c.profs) do
        local keep = false
        for _, have in ipairs(list) do
            if SameProf(prof, have) then keep = true; break end
        end
        if not keep then
            c.profs[prof] = nil
            ns.Log("Removed my %s (no longer learned)", prof)
        end
    end
    -- What others are told: the game's names plus the names my saved lists use.
    local told, seen = {}, {}
    for _, n in ipairs(list) do if not seen[n] then seen[n] = true; told[#told + 1] = n end end
    for prof in pairs(c.profs) do if not seen[prof] then seen[prof] = true; told[#told + 1] = prof end end
    table.sort(told)
    c.profList = told
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local incoming = {}   -- [char^prof^ts] = { parts = {}, n = 0, t = started, last = last part }
local seenQ = {}      -- [char^prof] = GetTime() when anyone last asked for it
local annAsked = {}  -- [char] = { at = last "please announce", list = their L, tries = n, answered = bool }
local wanted = {}     -- [char^prof] = { ts = newest announced, asked = GetTime(), tries = n }
local lastRollReply = -100

local arrived = {}
local function NoteArrived(char, prof, n)
    arrived[#arrived + 1] = ("%s's %s (%d)"):format(char, prof, n)
    Debounce("arrived", 4, function()
        if #arrived > 0 then
            ns.Print("Got recipes: " .. concat(arrived, ", ") .. ".")
            wipe(arrived)
        end
    end)
end

local function MissingParts(key, ts)
    local buf = incoming[key .. "^" .. ts]
    if not buf or not buf.total then return nil end
    local missing = {}
    for i = 1, buf.total do
        if buf.parts[i] == nil then missing[#missing + 1] = i end
    end
    if #missing == 0 or #missing > 40 then return nil end
    return concat(missing, ",")
end

local function AskNow(key)
    local w = wanted[key]
    if not w then return end
    local char = key:match("^([^%^]+)")
    local c = char and DB.chars[char]
    local owner = c and c.owner
    if owner and not ns.IsOnline(owner) and not (w.via and ns.IsOnline(w.via)) then
        -- the owner is offline and nobody online offered it: the next roll call or heartbeat will
        wanted[key] = nil
        return
    end
    local missing = MissingParts(key, w.ts)
    if not missing then
        local seen = seenQ[key]
        if seen and GetTime() - seen < 20 then
            -- someone else just asked for the whole list; it's already on its way to everyone
            w.asked = seen
            return
        end
        seenQ[key] = GetTime()
    end
    w.tries = w.tries + 1
    w.asked = GetTime()
    if missing then
        QueueCtrl(("Q^%s^%d^%s"):format(key, w.ts, missing))
        ns.Log("Asking for %s parts %s (try %d)", key, missing, w.tries)
    else
        QueueCtrl("Q^" .. key)
        ns.Log("Asking for %s (try %d)", key, w.tries)
    end
end

-- via: who offered it, when someone passed on an offline guildmate's data
local function RequestProf(char, prof, ts, via)
    local key = char .. "^" .. prof
    local w = wanted[key]
    if w and via then w.via = via end
    if w and w.ts >= ts and w.asked and GetTime() - w.asked < REQUEST_TIMEOUT then return end
    if not w or w.ts < ts then
        wanted[key] = { ts = ts, tries = 0, via = via }
    end
    -- Small random delay so that if several people need it, only one asks.
    Debounce("req:" .. key, 1 + math.random() * 3, function() AskNow(key) end)
end

-- Ask again for transfers that never finished (a lost message, the sender logging off...).
local function CheckRequests()
    local now = GetTime()
    if ns.CheckAnnounces then ns.CheckAnnounces() end
    for key, w in pairs(wanted) do
        if w.asked and now - w.asked > REQUEST_TIMEOUT then
            local flowing = false
            for ikey, buf in pairs(incoming) do
                if ikey:sub(1, #key + 1) == key .. "^" and now - buf.last < 15 then flowing = true end
            end
            if not flowing then
                if w.tries >= REQUEST_TRIES then
                    ns.Log("Gave up on %s for now after %d tries", key, w.tries)
                    wanted[key] = nil
                else
                    AskNow(key)
                end
            end
        end
    end
    for k, b in pairs(incoming) do
        if now - b.last > 600 then incoming[k] = nil end
    end
    for k, v in pairs(seenV) do if now - v.t > 600 then seenV[k] = nil end end
    for k, t in pairs(seenD) do if now - t > 600 then seenD[k] = nil end end
end

-- True if this character dropped the profession after data from ts was made, so the data is outdated.
-- (Someone's old copy must not bring a profession back once its owner said it's gone.)
local function Dropped(c, prof, ts)
    local d = c and c.dropped and c.dropped[prof]
    return d ~= nil and ts <= d
end

local function NotePeer(name, version)
    local p = ns.peers[name]
    local isNew = not p or GetTime() - p.seen > 900
    if not p then
        p = {}
        ns.peers[name] = p
    end
    p.seen = GetTime()
    if version then p.version = version end
    p.version = p.version or "1.1"
    if DB and IsNewerVersion(p.version, DB.newestVersion or VERSION) then
        DB.newestVersion = p.version
        RefreshUISoon()
    end
    if isNew then
        ns.Log("Heard %s (Soggy Anvil %s)", name, p.version)
        RefreshUISoon()
    end
end

local handlers = {}
ns.handlers = handlers -- Orders.lua adds its message types here

handlers.H = function(sender, version)
    NotePeer(sender, version)
end

local rollFrom = {}
handlers.R = function(sender, fingerprint)
    -- Answer each person at most every 20 seconds (two people logging in close together both get an answer).
    if rollFrom[sender] and GetTime() - rollFrom[sender] < 20 then return end
    rollFrom[sender] = GetTime()
    lastRollAt = GetTime()
    Debounce("rollreply", 1 + math.random() * 4, function()
        if GetTime() - lastRollReply >= 3 then
            lastRollReply = GetTime()
            AnnounceAll()
        end
        if fingerprint and fingerprint == ns.Fingerprint() then
            ns.Log("%s already has the same recipe lists as me - nothing to pass on", sender)
        else
            RelayAll()
        end
    end)
end

handlers.V = function(sender, char, prof, ts, skill, max, relayed)
    ts, skill, max = tonumber(ts), tonumber(skill), tonumber(max)
    if not char or char == "" or not prof or prof == "" or not ts or DB.mine[char] then return end
    relayed = relayed == "r"
    local key = char .. "^" .. prof
    local seen = seenV[key]
    if not seen or ts >= seen.ts then seenV[key] = { ts = ts, t = GetTime() } end
    if char == sender then
        local old = {}
        for k, oc in pairs(DB.chars) do
            if k ~= char and not DB.mine[k] and oc.owner == sender
                and sender:sub(1, #k + #SURNAME_SEP) == k .. SURNAME_SEP then old[#old + 1] = k end
        end
        for _, k in ipairs(old) do
            DB.chars[k] = nil
            ns.Log("%s now shares under their full name - dropped the old copy '%s'", sender, k)
            RefreshUISoon()
        end
    end
    local c = ns.GetChar(char, true)
    c.guild = ns.guild or CurrentGuild() or c.guild
    if not relayed then
        c.owner = sender
        local asked = annAsked[char]
        if asked and asked.tries > 0 then asked.answered = true end
    end
    if Dropped(c, prof, ts) then return end
    local p = c.profs[prof]
    if p and p.ts and p.ts >= ts then
        if p.ts == ts and skill and max and (p.skill ~= skill or p.max ~= max) then
            p.skill, p.max = skill, max
            RefreshUISoon()
        end
        return
    end
    RequestProf(char, prof, ts, relayed and sender or nil)
end

handlers.Q = function(sender, char, prof, ts, partList)
    if not char or not prof then return end
    local key = char .. "^" .. prof
    if not DB.mine[char] then
        if not partList then seenQ[key] = GetTime() end
        -- Someone else's character: help out if its owner is offline and our copy is the newest we know of.
        local c = DB.chars[char]
        local p = c and c.profs[prof]
        if not p or not p.ts or ns.OwnerOnline(char) or not ns.IsVisible(char, c) then return end
        local seen = seenV[key]
        if seen and seen.ts > p.ts then return end
        local parts
        ts = tonumber(ts)
        if ts and partList and partList ~= "" then
            if ts ~= p.ts then return end
            parts = {}
            for n in partList:gmatch("%d+") do parts[tonumber(n)] = true end
        end
        -- Wait a random moment: usually one guildmate sends it, and the others see that and skip.
        Debounce("relay:" .. key, 1 + math.random() * 2.5, function() SendProf(char, prof, parts, true) end)
        return
    end
    local p = DB.chars[char] and DB.chars[char].profs[prof]
    if not p then return end
    ts = tonumber(ts)
    if ts and partList and partList ~= "" and ts == p.ts then
        local parts = {}
        for n in partList:gmatch("%d+") do parts[tonumber(n)] = true end
        SendProf(char, prof, parts)
    else
        SendProf(char, prof)
    end
end


-- Professions in their L list that we have no data for and aren't fetching.
local function UnknownProfs(char, list)
    local c = DB.chars[char]
    local profs = c and c.profs or {}
    for h in list:gmatch("[^,]+") do
        local known = false
        for prof in pairs(profs) do if SameProf(prof, h) then known = true; break end end
        if not known then
            for key in pairs(wanted) do
                local wc, wp = key:match("^([^%^]+)%^(.+)$")
                if wc == char and SameProf(wp, h) then known = true; break end
            end
        end
        if not known then return true end
    end
    return false
end

local function AskAnnounce(char)
    local a = annAsked[char]
    if not a or a.answered or not UnknownProfs(char, a.list) then return end
    a.tries = a.tries + 1
    a.at = GetTime()
    ns.Log("%s lists professions we have nothing for - asking them to announce (try %d)", char, a.tries)
    QueueCtrl("A^" .. char)
end

-- Called from CheckRequests: ask again if the question or the answer got lost.
function ns.CheckAnnounces()
    local now = GetTime()
    for char, a in pairs(annAsked) do
        if not a.answered and a.tries > 0 and a.tries < 4 and now - a.at > 45 then AskAnnounce(char) end
    end
end

handlers.A = function(sender, char)
    if not char or char == "" then return end
    if DB.mine[char] then
        local c = DB.chars[char]
        if c then for prof in pairs(c.profs) do Announce(char, prof) end end
    else
        -- someone else asked; the answer reaches us too, so don't ask as well
        local a = annAsked[char]
        if a then a.at = GetTime() end
    end
end

handlers.L = function(sender, char, list)
    if not char or DB.mine[char] or not list or list == "" then return end
    local c = DB.chars[char]
    local have = {}
    for prof in list:gmatch("[^,]+") do have[#have + 1] = prof end
    if UnknownProfs(char, list) then
        local a = annAsked[char]
        local now = GetTime()
        -- New list, or a long time since we last asked: start over.
        if not a or a.list ~= list or now - a.at > 1800 then
            a = { at = now, list = list, tries = 0, answered = false }
            annAsked[char] = a
            -- Wait a bit: their V usually follows right after the L.
            Debounce("ann:" .. char, 8 + math.random() * 6, function()
                local b = annAsked[char]
                if b and b.tries == 0 and b.at > now then
                    b.tries = 1 -- someone else asked meanwhile; check back later
                    return
                end
                AskAnnounce(char)
            end)
        end
    end
    if not c then return end
    local changed = false
    for prof, p in pairs(c.profs) do
        local keep = false
        for _, h in ipairs(have) do
            if SameProf(prof, h) then keep = true; break end
        end
        if not keep then
            c.profs[prof] = nil
            c.dropped = c.dropped or {}
            c.dropped[prof] = math.max(c.dropped[prof] or 0, p.ts or 0)
            changed = true
            ns.Log("%s no longer has %s - removed", char, prof)
        end
    end
    if changed then RefreshUISoon() end
end

handlers.D = function(sender, char, prof, ts, skill, max, idx, total, data, relayed)
    ts, skill, max, idx, total = tonumber(ts), tonumber(skill), tonumber(max), tonumber(idx), tonumber(total)
    if not char or char == "" or not prof or prof == "" or not ts or not idx or not total then return end
    if DB.mine[char] or idx < 1 or total < 1 or idx > total or total > 200 then return end
    relayed = relayed == "r"
    seenD[char .. "^" .. prof .. "^" .. ts] = GetTime()
    local c = ns.GetChar(char, true)
    if Dropped(c, prof, ts) then return end
    local p = c.profs[prof]
    if p and p.ts and p.ts >= ts then return end

    local key = char .. "^" .. prof .. "^" .. ts
    local buf = incoming[key]
    if not buf then
        buf = { parts = {}, n = 0, t = GetTime() }
        incoming[key] = buf
    end
    buf.last = GetTime()
    buf.total = total
    if buf.parts[idx] == nil then
        buf.parts[idx] = data or ""
        buf.n = buf.n + 1
    end
    if buf.n < total then return end

    incoming[key] = nil
    local recipes = {}
    for i = 1, total do
        for tok in (buf.parts[i] or ""):gmatch("[^,]+") do
            local v = DecodeToken(tok)
            if v then recipes[#recipes + 1] = v end
        end
    end
    c.guild = ns.guild or CurrentGuild() or c.guild
    if not relayed then c.owner = sender end
    c.updated = GetServerTime()
    c.profs[prof] = { ts = ts, skill = skill, max = max, recipes = recipes }
    local w = wanted[char .. "^" .. prof]
    if w and w.ts <= ts then wanted[char .. "^" .. prof] = nil end
    ns.Log("Received %s/%s: %d recipes from %s%s", char, prof, #recipes, sender, relayed and " (passed on)" or "")
    NoteArrived(char, prof, #recipes)
    RefreshUISoon()
end

local function OnAddonMessage(prefix, msg, channel, sender)
    if AnySecret(prefix, msg, channel, sender) then
        ns.stats.secret = ns.stats.secret + 1
        return
    end
    if prefix ~= PREFIX or channel ~= "GUILD" or type(msg) ~= "string" then return end
    sender = NormalizeName(sender)
    if not sender then return end
    -- (only messages about my own character count: nobody else sends those, so a guildmate
    -- with the same first name is never mistaken for me)
    if sender ~= myKey and sender ~= ns.echoName and not ns.lastEcho and myFirst and recentSent[msg]
        and GetTime() - recentSent[msg] < 30 and sender:sub(1, #myFirst) == myFirst
        and msg:find("^" .. myKey .. "^", 1, true) then
        -- this is our own message, the game just spells our name differently than UnitName does
        ns.echoName = sender
        ns.Log("My name on the guild channel is '%s' (expected '%s')", sender, tostring(myKey))
    end
    if sender == myKey or sender == ns.echoName then
        -- The game hands our own guild messages back to us: proof the channel works.
        if not ns.lastEcho then ns.Log("Guild addon channel works (heard my own message)") end
        ns.lastEcho = GetTime()
        ns.stats.echo = ns.stats.echo + 1
        return
    end
    if not DB then return end
    ns.stats.received = ns.stats.received + 1
    local fields = { strsplit("^", msg) }
    local kind = fields[1]
    if kind ~= "H" then NotePeer(sender) end
    if kind == "D" then
        ns.Log("<- %s: %s", sender, Describe(msg))
    else
        ns.Log("<- %s: %s", sender, msg:sub(1, 80))
    end
    local h = handlers[kind]
    if h then
        local ok, err = pcall(h, sender, unpack(fields, 2))
        if not ok then ns.Log("ERROR handling %s from %s: %s", tostring(kind), sender, tostring(err)) end
    end
end

---------------------------------------------------------------------------
-- Guild roster
---------------------------------------------------------------------------
local Startup
local started = false
local nextBeat = math.huge

local function Heartbeat()
    if not started or not IsInGuild() or GetTime() < nextBeat then return end
    nextBeat = GetTime() + HEARTBEAT_SECONDS + math.random() * 120
    ns.Log("Heartbeat")
    AnnounceAll()
end
local rosterLogged = false

local function RebuildRoster()
    wipe(ns.roster)
    ns.rosterHasOffline = false
    ns.guild = CurrentGuild()
    local n = GetNumGuildMembers() or 0
    local sample = {}
    for i = 1, n do
        local name, _, _, _, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
        local key = not IsSecret(name) and NormalizeName(name)
        if key then
            ns.roster[key] = { online = online and true or false, class = class }
            if not online then ns.rosterHasOffline = true end
            if #sample < 3 then sample[#sample + 1] = tostring(name) .. "=" .. key end
        end
    end
    if not rosterLogged and n > 0 then
        rosterLogged = true
        ns.Log("Roster: %d members, offline listed: %s, e.g. %s", n, tostring(ns.rosterHasOffline), concat(sample, ", "))
    end
    if ns.guild and not started and myKey then Startup() end
    RefreshUISoon()
end

---------------------------------------------------------------------------
-- Startup & events
---------------------------------------------------------------------------
function ns.Sync()
    ns.guild = CurrentGuild()
    if not ns.guild then
        ns.Print("You're not in a guild.")
        return
    end
    lastRollReply = GetTime() -- our own roll call answers itself
    QueueCtrl(RollCall())
    AnnounceAll()
    ns.Log("Sync: roll call sent")
end

function Startup()
    ns.guild = CurrentGuild()
    if not ns.guild then
        ns.Log("Startup: guild not known yet, waiting for the roster")
        return
    end
    started = true
    local c = ns.GetChar(myKey, true)
    c.guild = ns.guild
    c.class = select(2, UnitClass("player"))
    PruneMyProfs()
    ns.Log("Startup: %s in <%s>", myKey, ns.guild)
    ns.RequestRoster()
    ns.Sync()
    nextBeat = GetTime() + HEARTBEAT_SECONDS + math.random() * 120
    -- "welcome back": orders waiting, events coming up (once per login, after the first sync settles)
    if not ns.reminded and ns.LoginReminder then
        ns.reminded = true
        C_Timer.After(20, function() pcall(ns.LoginReminder) end)
    end
    -- If nobody answered (a lost message, or nobody else online yet), ask once more.
    C_Timer.After(45 + math.random() * 15, function()
        if #ns.ActivePeers() == 0 and IsInGuild() then
            ns.Log("No answer yet - roll call again")
            QueueCtrl(RollCall())
        end
    end)
end

local function OnLogin()
    SoggyAnvilDB = SoggyAnvilDB or {}
    DB = SoggyAnvilDB
    DB.chars = DB.chars or {}
    DB.mine = DB.mine or {}
    DB.log = DB.log or {}
    for _, line in ipairs(earlyLog) do DB.log[#DB.log + 1] = line end
    wipe(earlyLog)

    myKey, myFirst = ReadMyName()
    myKey = myKey or "Unknown"
    -- older saves used "Name-Server" keys (or "Name-" on Forever): fold them into plain names
    for _, tbl in ipairs({ DB.chars, DB.mine }) do
        local old = {}
        for key in pairs(tbl) do
            if NormalizeName(key) ~= key then old[#old + 1] = key end
        end
        for _, key in ipairs(old) do
            local short = NormalizeName(key)
            if short and tbl[short] == nil then tbl[short] = tbl[key] end
            tbl[key] = nil
        end
    end
    -- 1.2.0 and older saved this character under its first name only: move it to the full name
    if myFirst and myFirst ~= myKey and DB.mine[myFirst] then
        if DB.chars[myKey] == nil then DB.chars[myKey] = DB.chars[myFirst] end
        DB.chars[myFirst] = nil
        DB.mine[myFirst] = nil
        ns.Log("Moved my data from '%s' to my full name '%s'", myFirst, myKey)
    end
    if DB.chars[myKey] then DB.chars[myKey].owner = nil end
    DB.mine[myKey] = true

    local build, _, _, iface = "?", nil, nil, "?"
    if GetBuildInfo then build, _, _, iface = GetBuildInfo() end
    ns.Log("=== Login: Soggy Anvil %s, %s, client %s (%s), realm '%s'", VERSION, myKey, tostring(build), tostring(iface),
        tostring(GetRealmName and GetRealmName() or ""))

    local ok, res = pcall(RegisterPrefix, PREFIX)
    ns.Log("Registered prefix %s: %s", PREFIX, ok and tostring(res) or ("error " .. tostring(res)))

    if ns.CreateMinimapButton then ns.CreateMinimapButton() end
    C_Timer.NewTicker(0.25, ProcessQueue)
    C_Timer.NewTicker(10, CheckRequests)
    C_Timer.NewTicker(30, Heartbeat)
    C_Timer.After(8, function()
        if not started then Startup() end
    end)
    -- Tell the player once if nothing works after a while.
    C_Timer.After(90, function()
        if IsInGuild() and not ns.lastEcho and #ns.ActivePeers() == 0 and ns.stats.sent > 0 then
            ns.Log("Warning: no guild addon messages heard after 90s (sent %d, failed %d, last error %s)",
                ns.stats.sent, ns.stats.failed, tostring(ns.lastSendError))
        end
    end)
end

local f = CreateFrame("Frame")
local function SafeRegister(ev) pcall(f.RegisterEvent, f, ev) end

f:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        OnLogin()
    elseif event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
    elseif not DB then
        return
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE"
        or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
        Debounce("scan", 1, Scan)
    elseif event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then
        Debounce("scanCraft", 1, ScanClassicCraft)
    elseif event == "GUILD_ROSTER_UPDATE" then
        Debounce("roster", 1, RebuildRoster)
    elseif event == "PLAYER_GUILD_UPDATE" then
        Debounce("guild", 3, function()
            local old = ns.guild
            ns.guild = CurrentGuild()
            if ns.guild and ns.guild ~= old then
                ns.Log("Guild changed to <%s>", ns.guild)
                Startup()
            end
        end)
    end
end)

for _, ev in ipairs({
    "PLAYER_LOGIN", "CHAT_MSG_ADDON", "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "CRAFT_SHOW", "CRAFT_UPDATE",
}) do SafeRegister(ev) end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function Ago(t)
    if not t then return "never" end
    local s = floor(GetTime() - t)
    if s < 60 then return s .. "s ago" end
    return floor(s / 60) .. "m ago"
end

local function PrintStatus()
    local state, why = ns.LinkState()
    local stateText = ({
        ok = "|cff5fd35fworking|r",
        waiting = "|cffffc75cwaiting for guildmates|r",
        paused = "|cffffc75cpaused|r (" .. tostring(why) .. ")",
        failing = "|cffff5555messages are being refused|r (" .. tostring(why) .. ")",
    })[state]
    ns.Print(("Version %s - you are %s in <%s>"):format(VERSION, tostring(myKey), tostring(ns.guild)))
    ns.Print(("Guild link: %s. Sent %d, failed %d, received %d, own echo %s, waiting to send %d")
        :format(stateText, ns.stats.sent, ns.stats.failed, ns.stats.received, Ago(ns.lastEcho), ns.QueueLength()))
    if ns.stats.relayed > 0 then
        ns.Print(("Passed on %d recipe lists for offline guildmates this session."):format(ns.stats.relayed))
    end
    local peers = ns.ActivePeers()
    if #peers == 0 then
        ns.Print("Guildmates with the addon heard: none yet")
    else
        local parts = {}
        for _, name in ipairs(peers) do parts[#parts + 1] = name .. " (" .. ns.peers[name].version .. ")" end
        ns.Print("Guildmates with the addon heard: " .. concat(parts, ", "))
    end
    local n = 0
    for _, v in ipairs(ns.VisibleChars()) do
        for prof, p in pairs(v.c.profs) do
            n = n + 1
            ns.Print(("  %s - %s: %d recipes"):format(v.key, prof, #(p.recipes or {})))
        end
    end
    if n == 0 then ns.Print("  No recipes saved yet. Open a profession window.") end
end

SLASH_SOGGYANVIL1 = "/anvil"
SLASH_SOGGYANVIL2 = "/soggy"
SLASH_SOGGYANVIL3 = "/gp"
SlashCmdList.SOGGYANVIL = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if not DB then return end
    if cmd == "" then
        ns.ToggleUI()
    elseif cmd == "sync" then
        ns.Sync()
        ns.Print("Asking guild for updates...")
    elseif cmd == "clear" then
        for key in pairs(DB.chars) do
            if not DB.mine[key] then DB.chars[key] = nil end
        end
        wipe(wanted)
        ns.Print("Cleared all guildmates' data. Type /anvil sync to fetch it again.")
        RefreshUISoon()
    elseif cmd == "debug" then
        ns.debug = not ns.debug
        ns.Print("Debug mode " .. (ns.debug and "ON - sync messages and scans show in chat." or "off."))
        if ns.debug then ns.Scan() end
    elseif cmd == "status" or cmd == "who" then
        PrintStatus()
    elseif cmd == "log" then
        local count = tonumber(rest) or 15
        local log = DB.log or {}
        ns.Print(("Last %d log lines (all of it is saved in SoggyAnvil.lua after /reload):"):format(math.min(count, #log)))
        for i = math.max(1, #log - count + 1), #log do
            DEFAULT_CHAT_FRAME:AddMessage("|cff888888" .. log[i] .. "|r")
        end
    elseif cmd == "minimap" then
        ns.ToggleMinimapButton()
    elseif cmd == "search" then
        ns.ShowUI(rest)
    elseif cmd == "orders" or cmd == "order" then
        if ns.ShowOrders then ns.ShowOrders() end
    elseif cmd == "help" then
        ns.ShowView("help")
    elseif cmd == "need" or cmd == "request" then
        ns.RequestMaterials(rest)
    elseif cmd == "stock" then
        ns.StockCommand(rest)
    elseif cmd == "wish" or cmd == "wishlist" then
        if rest == "" then ns.ShowView("wishes") else ns.AddWish(rest) end
    elseif cmd == "event" or cmd == "events" then
        if rest == "" then ns.ShowView("events") else ns.EventCommand(rest) end
    elseif cmd == "bounty" or cmd == "bounties" then
        if rest == "" then ns.ShowView("bounties") else ns.BountyCommand(rest) end
    elseif cmd == "notes" or cmd == "note" then
        ns.ShowView("notes")
    elseif cmd == "main" then
        ns.SetMain()
    else
        ns.Print("Commands (/anvil help shows them in the window, with how to use them):")
        ns.Print("  /anvil - open the window")
        ns.Print("  /anvil search <text> - open the window and search")
        ns.Print("  /anvil notes - your notepad")
        ns.Print("  /anvil orders - craft orders (right-click a recipe to order it)")
        ns.Print("  /anvil need 20 <item> - ask the guild for materials")
        ns.Print("  /anvil stock on|off - share this character's bags and bank with the guild")
        ns.Print("  /anvil wish <recipe> - ask for someone to learn a recipe (no text: show the wishlist)")
        ns.Print("  /anvil event [weekly] fri 20:00 Molten Core - post an event (no text: show events)")
        ns.Print("  /anvil bounty <name|target> [- reward] - put a bounty on a player (no text: show bounties)")
        ns.Print("  /anvil main - make this character your main (your others show as its alts)")
        ns.Print("  /anvil sync - ask the guild for fresh data")
        ns.Print("  /anvil status - is syncing working, and who has the addon")
        ns.Print("  /anvil log [n] - show the last sync events")
        ns.Print("  /anvil debug - show sync events in chat as they happen")
        ns.Print("  /anvil clear - forget all guildmates' data (keeps yours)")
        ns.Print("  /anvil minimap - show/hide the minimap button")
    end
end
