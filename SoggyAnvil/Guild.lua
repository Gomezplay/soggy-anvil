-- The Soggy Anvil: guild life beyond crafting.
--
--   P^char^ts^attunes^cooldowns^stockTs   a character's profile: attunement keys (mc,ony), crafting cooldowns
--                                         (token=readyAt,... in base 36), and the version of its shared stock (0 = not shared)
--   G^char                                "please send char's shared stock"
--   K^char^ts^i^n^id=count,...           one chunk (i of n) of a character's shared stock (base 36)
--   W^id^from^ts^state^text               a recipe wish: "can someone learn this?" (state open / removed)
--   E^id^from^ts^when^state^title         a guild event (state open / cancelled), when = unix time
--   J^id^char^ts^role                     a sign-up for an event: tank, heal, dps or out
--   M^char^ts^main                        char belongs to the same player as main (char == main: it is the main)
--   B^id^from^ts^state^target^reward^paidTo   a bounty on a player (state open / removed; paidTo: who got it)
--   C^id^char^ts^how                      char claims bounty id: how = kill (the addon saw their group kill
--                                         the target) or said (they clicked Claim)
--
-- Same rules as orders: whoever owns a thing repeats it on every roll call / heartbeat, and the newest
-- timestamp wins, so a lost message is caught up within ~10 minutes.
local ADDON, ns = ...

local Now, Me, Data, Same, NewId = GetServerTime, ns.MyKey, ns.DB, ns.SameChar, ns.NewId
local function Table(name)
    local db = Data()
    if not db then return {} end
    db[name] = db[name] or {}
    return db[name]
end

-- "3d 4h", "2h 10m", "5m"
function ns.Duration(s)
    s = math.max(0, math.floor(s))
    if s >= 86400 then return ("%dd %dh"):format(s / 86400, (s % 86400) / 3600) end
    if s >= 3600 then return ("%dh %dm"):format(s / 3600, (s % 3600) / 60) end
    return ("%dm"):format(math.max(1, s / 60))
end

---------------------------------------------------------------------------
-- Attunements
---------------------------------------------------------------------------
-- ponytail: Classic quest / item IDs. WoW Forever may differ: if an attuned character shows as not attuned,
-- fix the IDs here. Any finished quest or any item in bags/bank counts, and once seen it stays.
-- `words`: an event whose title has one of them is for that raid (see EventRaid).
local ATTUNEMENTS = {
    { key = "mc", name = "Molten Core", quests = { 7848 }, words = { "mc", "molten" } },
    { key = "ony", name = "Onyxia", quests = { 6502, 6602 }, items = { 16309 }, words = { "ony", "onyxia" } },
    { key = "bwl", name = "Blackwing Lair", quests = { 7761 }, words = { "bwl", "blackwing" } },
    { key = "naxx", name = "Naxxramas", quests = { 9121, 9122, 9123 }, words = { "naxx", "naxxramas" } },
    { key = "ubrs", name = "UBRS key", items = { 12344 }, words = { "ubrs", "upper blackrock" } },
    { key = "scholo", name = "Scholo key", items = { 13704 }, words = { "scholo", "scholomance" } },
}
ns.ATTUNEMENTS = ATTUNEMENTS

-- The raid an event is for, from its title ("Fri MC", "Onyxia 20:00"): an ATTUNEMENTS entry, or nil.
function ns.EventRaid(title)
    local t = " " .. tostring(title or ""):lower() .. " "
    for _, a in ipairs(ATTUNEMENTS) do
        for _, w in ipairs(a.words) do
            if t:find("%f[%w]" .. w:gsub(" ", "%%s+") .. "%f[%W]") then return a end
        end
    end
end

-- Consumables worth bringing, per raid: { itemID, suggested count }.
-- ponytail: Classic item IDs and a guess at amounts; change them to suit the guild.
local CONSUMES = {
    mc = { { 13457, 5 }, { 13446, 5 }, { 13444, 5 }, { 5634, 1 } },   -- Greater Fire Protection, Major Healing, Major Mana, Free Action
    ony = { { 13457, 2 }, { 13446, 5 }, { 13444, 5 } },
    bwl = { { 13457, 3 }, { 13446, 5 }, { 13444, 5 }, { 5634, 1 } },
    naxx = { { 13456, 5 }, { 13458, 3 }, { 13459, 3 }, { 13446, 5 }, { 13444, 5 } }, -- Frost, Nature, Shadow Protection
}

-- My consumables for a raid: { { id, name, need, have }, ... } or nil if the raid has no list.
function ns.ConsumeCheck(raidKey)
    local list = raidKey and CONSUMES[raidKey]
    if not list then return nil end
    local out = {}
    for _, x in ipairs(list) do
        local name = ns.ItemName(x[1])
        if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, x[1]) end
        out[#out + 1] = { id = x[1], name = name or ("Item #" .. x[1]), need = x[2], have = ns.HaveCount(x[1]) }
    end
    return out
end

local function QuestDone(q) -- also used by Quests.lua
    local fn = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    local ok, r = pcall(fn or function() end, q)
    return ok and r == true
end
ns.QuestFlagged = QuestDone

local function CheckAttunements()
    local me = Me()
    if not me or not Data() then return end
    local c = ns.GetChar(me, true)
    c.attune = c.attune or {}
    local changed = false
    for _, a in ipairs(ATTUNEMENTS) do
        if not c.attune[a.key] then
            local yes = false
            for _, q in ipairs(a.quests or {}) do if QuestDone(q) then yes = true end end
            for _, i in ipairs(a.items or {}) do if ns.HaveCount(i) > 0 then yes = true end end
            if yes then c.attune[a.key] = true; changed = true end
        end
    end
    if changed then ns.ProfileChanged() end
end

-- { "Molten Core", "Onyxia" } for a saved character
function ns.AttunedNames(c)
    local out = {}
    for _, a in ipairs(ATTUNEMENTS) do
        if c and c.attune and c.attune[a.key] then out[#out + 1] = a.name end
    end
    return out
end

-- People signed up for an event (not "can't come") whose saved data says they lack its attunement.
-- Anyone we have no profile for is left out rather than guessed at.
function ns.NotAttuned(ev)
    local a = ev and ns.EventRaid(ev.title)
    local out = {}
    if not a then return out, nil end
    local db = Data()
    for char, s in pairs(ev.signups or {}) do
        local c = db and db.chars[char]
        if s.role ~= "out" and c and (c.profileTs or db.mine[char]) and not (c.attune and c.attune[a.key]) then
            out[#out + 1] = char
        end
    end
    table.sort(out)
    return out, a
end

-- "ready" or "1d 3h" for a cooldown time from c.cds
function ns.CooldownText(at)
    local left = (at or 0) - Now()
    if left <= 0 then return "|cff5fd35fready|r" end
    return ns.Duration(left)
end

---------------------------------------------------------------------------
-- Profiles: attunements + cooldowns + stock version, one message per character
---------------------------------------------------------------------------
local function ProfileMsg(char, c)
    local att = {}
    for _, a in ipairs(ATTUNEMENTS) do if c.attune and c.attune[a.key] then att[#att + 1] = a.key end end
    local cds = {}
    for tok, at in pairs(c.cds or {}) do cds[#cds + 1] = ns.EncodeToken(tok) .. "=" .. ns.EncodeToken(math.max(0, at)) end
    table.sort(cds)
    local msg
    repeat -- a character with many long-named cooldowns: drop some rather than break the message
        msg = ("P^%s^%d^%s^%s^%d"):format(char, c.profileTs or 0, table.concat(att, ","), table.concat(cds, ","),
            c.stock and c.stock.ts or 0)
        if #msg > 250 then table.remove(cds) end
    until #msg <= 250
    return msg
end

function ns.ProfileChanged()
    local me = Me()
    if not me or not Data() then return end
    local c = ns.GetChar(me, true)
    c.profileTs = math.max(Now(), (c.profileTs or 0) + 1)
    ns.Debounce("profile", 5, function()
        if IsInGuild() then ns.QueueCtrl(ProfileMsg(me, c)) end
    end)
    ns.RefreshUISoon()
end

local stockAsked = {} -- [char] = GetTime() when anyone last asked for their stock

local function AskStock(char)
    if stockAsked[char] and GetTime() - stockAsked[char] < 60 then return end
    stockAsked[char] = GetTime()
    ns.Debounce("stockq:" .. char, 1 + math.random() * 3, function() ns.QueueCtrl("G^" .. char) end)
end

ns.handlers.P = function(sender, char, ts, att, cds, stockTs)
    ts, stockTs = tonumber(ts), tonumber(stockTs) or 0
    local db = Data()
    if not char or char == "" or not ts or db.mine[char] then return end
    local c = ns.GetChar(char, true)
    c.owner = c.owner or sender
    c.guild = ns.guild or c.guild
    if (c.profileTs or 0) < ts then
        c.profileTs = ts
        c.attune = {}
        for k in (att or ""):gmatch("[^,]+") do c.attune[k] = true end
        c.cds = {}
        for tok, at in (cds or ""):gmatch("([^,=]+)=([^,]+)") do
            local t, a = ns.DecodeToken(tok), tonumber(at, 36)
            if t and a then c.cds[t] = a end
        end
        ns.RefreshUISoon()
    end
    if stockTs == 0 then
        if c.stock then c.stock = nil; ns.RefreshUISoon() end
    elseif not c.stock or c.stock.ts < stockTs then
        AskStock(char)
    end
end

---------------------------------------------------------------------------
-- Shared stock (opt-in per character: /anvil stock on). Bags always, the bank as of the last visit.
---------------------------------------------------------------------------
local bankOpen = false

local function BankList()
    local t = { BANK_CONTAINER or -1 }
    for i = 1, (NUM_BANKBAGSLOTS or 7) do t[#t + 1] = ns.LastBag() + i end
    return t
end

local function Sharing(key)
    local db = Data()
    return db and db.stockShare and db.stockShare[key]
end

local function ScanStock()
    local me = Me()
    if not me or not Sharing(me) then return end
    local c = ns.GetChar(me, true)
    c.stockBags = ns.CountItems(nil, nil, true)
    if bankOpen then c.stockBank = ns.CountItems(BankList(), nil, true) end
    local items = {}
    for _, src in ipairs({ c.stockBags, c.stockBank or {} }) do
        for id, n in pairs(src) do items[id] = (items[id] or 0) + n end
    end
    -- only a real change makes a new version
    local same = c.stock ~= nil
    if same then
        for id, n in pairs(items) do if c.stock.items[id] ~= n then same = false; break end end
        for id in pairs(c.stock.items) do if not items[id] then same = false; break end end
    end
    if not same then
        c.stock = { ts = math.max(Now(), c.stock and c.stock.ts + 1 or 0), items = items }
        ns.ProfileChanged()
    end
end

function ns.StockCommand(arg)
    local me, db = Me(), Data()
    if not me or not db then return end
    db.stockShare = db.stockShare or {}
    arg = (arg or ""):lower()
    if arg == "on" then
        db.stockShare[me] = true
        ScanStock()
        ns.Print("Sharing this character's bags with the guild (soulbound items are left out). Open your bank once to share it too.")
    elseif arg == "off" then
        db.stockShare[me] = nil
        local c = ns.GetChar(me, true)
        c.stock, c.stockBags, c.stockBank = nil, nil, nil
        ns.ProfileChanged()
        ns.Print("Stopped sharing this character's bags and bank.")
    else
        ns.Print(("Stock sharing is %s for this character. Type /anvil stock on (or off)."):format(Sharing(me) and "ON" or "off"))
        ns.ShowView("stock")
    end
end

local function SendStock(char)
    local c = Data().chars[char]
    local s = c and c.stock
    if not s or not IsInGuild() then return end
    local list = {}
    for id, n in pairs(s.items) do list[#list + 1] = ns.EncodeToken(id) .. "=" .. ns.EncodeToken(n) end
    table.sort(list)
    local chunks, cur, len = {}, {}, 0
    for _, e in ipairs(list) do
        if len + #e + 1 > 180 and #cur > 0 then
            chunks[#chunks + 1] = table.concat(cur, ",")
            cur, len = {}, 0
        end
        cur[#cur + 1] = e
        len = len + #e + 1
    end
    chunks[#chunks + 1] = table.concat(cur, ",")
    for i, chunk in ipairs(chunks) do
        ns.QueueData(("K^%s^%d^%d^%d^%s"):format(char, s.ts, i, #chunks, chunk))
    end
    ns.Log("Sending %s's stock: %d items in %d parts", char, #list, #chunks)
end

ns.handlers.G = function(sender, char)
    if not char or char == "" then return end
    if Data().mine[char] then
        ns.Debounce("stocksend:" .. char, 3, function() SendStock(char) end)
    else
        stockAsked[char] = GetTime() -- someone else asked; the answer reaches us too
    end
end

-- ponytail: a lost chunk isn't asked for again; the next heartbeat's P notices and fetches the whole list.
local stockIn = {}
ns.handlers.K = function(sender, char, ts, i, n, data)
    ts, i, n = tonumber(ts), tonumber(i), tonumber(n)
    if not char or not ts or not i or not n or i < 1 or n < 1 or i > n or n > 50 or Data().mine[char] then return end
    local c = ns.GetChar(char, true)
    if c.stock and c.stock.ts >= ts then return end
    local key = char .. "^" .. ts
    local buf = stockIn[key]
    if not buf then buf = { parts = {}, got = 0 }; stockIn[key] = buf end
    if not buf.parts[i] then buf.parts[i] = data or ""; buf.got = buf.got + 1 end
    if buf.got < n then return end
    stockIn[key] = nil
    local items = {}
    for p = 1, n do
        for id, cnt in buf.parts[p]:gmatch("(%w+)=(%w+)") do
            id, cnt = tonumber(id, 36), tonumber(cnt, 36)
            if id and cnt then items[id] = cnt end
        end
    end
    c.stock = { ts = ts, items = items }
    c.owner = c.owner or sender
    c.guild = ns.guild or c.guild
    ns.Log("Received %s's stock from %s", char, sender)
    ns.RefreshUISoon()
end

-- Everything shared in the guild, per item: { { id, name, total, holders = { { key, n }, ... } }, ... }
function ns.StockList()
    local db = Data()
    local byId, out = {}, {}
    if not db or not ns.guild then return out end
    for key, c in pairs(db.chars) do
        local current = c.guild == ns.guild and (not ns.rosterHasOffline or ns.RosterOf(key) or db.mine[key])
        if c.stock and current then
            for id, n in pairs(c.stock.items) do
                local e = byId[id]
                if not e then
                    e = { id = id, total = 0, holders = {} }
                    byId[id] = e
                    out[#out + 1] = e
                end
                e.total = e.total + n
                e.holders[#e.holders + 1] = { key = key, n = n }
            end
        end
    end
    for _, e in ipairs(out) do
        e.name = ns.ItemName(e.id) or ("Item #" .. e.id)
        table.sort(e.holders, function(a, b) return a.n > b.n end)
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Who else has an item in shared stock (my alts included), most first: { { key, n }, ... }
function ns.StockHolders(id)
    local db, me, out = Data(), Me(), {}
    if not db or not ns.guild then return out end
    for key, c in pairs(db.chars) do
        local n = c.stock and c.stock.items[id]
        if n and key ~= me and c.guild == ns.guild then out[#out + 1] = { key = key, n = n } end
    end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end

---------------------------------------------------------------------------
-- Mains and alts: each character, while it's logged in, says which character on its account is the main
-- (/anvil main picks it; until then the first character to log in with this version is). Only a
-- character can speak for itself, so nobody can claim someone else's characters as their alts;
-- an alt shows up linked once it has logged in. Kept per character as c.main.
---------------------------------------------------------------------------
local function MainMsg(char) return ("M^%s^%d^%s"):format(char, Data().mainTs or 0, Data().main) end

local function ApplyMain()
    local db = Data()
    for char in pairs(db.mine) do
        local c = db.chars[char]
        if c then c.main = (char ~= db.main) and db.main or nil end
    end
end

local function AnnounceMains()
    local db, me = Data(), Me()
    if not db.main then db.main, db.mainTs = me, Now() end
    ApplyMain()
    ns.QueueCtrl(MainMsg(me))
end

function ns.SetMain()
    local db, me = Data(), Me()
    if not db or not me then return end
    db.main, db.mainTs = me, math.max(Now(), (db.mainTs or 0) + 1)
    ApplyMain()
    if IsInGuild() then AnnounceMains() end
    ns.Print(("%s is now your main. Your other characters show as its alts."):format(me))
    ns.RefreshUISoon()
end

ns.handlers.M = function(sender, char, ts, main)
    ts = tonumber(ts)
    local db = Data()
    if not char or char == "" or not main or main == "" or not ts or db.mine[char] or not Same(sender, char) then return end
    local c = ns.GetChar(char, true)
    if (c.mainTs or 0) >= ts then return end
    c.mainTs, c.main = ts, (main ~= char) and main or nil
    c.owner = c.owner or sender
    ns.RefreshUISoon()
end

-- The main of a saved character (nil if it is one, or we don't know), and a main's known alts.
function ns.MainOf(key)
    local c = Data() and Data().chars[key]
    return c and c.main
end

function ns.AltsOf(main)
    local out = {}
    for key, c in pairs(Data().chars) do
        if c.main and Same(c.main, main) and c.guild == ns.guild then out[#out + 1] = key end
    end
    table.sort(out)
    return out
end

---------------------------------------------------------------------------
-- Recipe wishlist
---------------------------------------------------------------------------
local function Wishes() return Table("wishes") end
local function WishMsg(w) return ("W^%s^%s^%d^%s^%s"):format(w.id, w.from, w.ts, w.state, w.text) end

function ns.AddWish(text)
    local me = Me()
    if not me or not IsInGuild() then ns.Print("You need to be in a guild for the wishlist."); return end
    text = ns.CleanText(ns.StripLinks(text), 60)
    if text == "" then return end
    for _, w in pairs(Wishes()) do
        if w.state == "open" and w.text:lower() == text:lower() then
            ns.Print(("%s is already on the wishlist."):format(text))
            return
        end
    end
    local w = { id = NewId(Wishes()), from = me, ts = Now(), state = "open", text = text }
    Wishes()[w.id] = w
    ns.QueueCtrl(WishMsg(w))
    ns.Print(("Added to the guild wishlist: %s. You'll see it here when someone learns it."):format(text))
    ns.RefreshUISoon()
end

function ns.RemoveWish(id)
    local w = Wishes()[id]
    if not w then return end
    w.state, w.ts = "removed", math.max(Now(), w.ts + 1)
    ns.QueueCtrl(WishMsg(w))
    ns.RefreshUISoon()
end

ns.handlers.W = function(sender, id, from, ts, state, text)
    ts = tonumber(ts)
    if not id or id == "" or #id > 16 or not from or not ts or not text or text == "" then return end
    if (state ~= "open" and state ~= "removed") or not Same(sender, from) then return end
    local w = Wishes()[id]
    if w and (w.ts >= ts or not Same(w.from, from)) then return end
    Wishes()[id] = { id = id, from = from, ts = ts, state = state, text = ns.CleanText(text, 60) }
    ns.RefreshUISoon()
end

-- [lower-case recipe name] = { keys of who knows it }
local function KnownByName()
    local known = {}
    for _, v in ipairs(ns.VisibleChars()) do
        for _, p in pairs(v.c.profs) do
            for _, tok in ipairs(p.recipes or {}) do
                local name = type(tok) == "number" and ns.SpellName(tok) or tok
                if type(name) == "string" then
                    local k = name:lower()
                    known[k] = known[k] or {}
                    known[k][#known[k] + 1] = v.key
                end
            end
        end
    end
    return known
end

-- Open wishes, each with who already knows a recipe of that name: { { w, learned = { keys } }, ... }
function ns.WishList()
    local known = KnownByName()
    local out = {}
    for _, w in pairs(Wishes()) do
        if w.state == "open" then out[#out + 1] = { w = w, learned = known[w.text:lower()] } end
    end
    table.sort(out, function(a, b) return a.w.ts > b.w.ts end)
    return out
end

-- Recipes a raiding guild wants someone to have. The Wishlist tab lists the ones nobody knows.
-- ponytail: a fixed list of Classic names; add or remove to taste (names must match the recipe exactly).
local GAP_RECIPES = {
    "Transmute: Arcanite", "Flask of the Titans", "Flask of Supreme Power", "Flask of Distilled Wisdom",
    "Greater Fire Protection Potion", "Greater Shadow Protection Potion", "Greater Nature Protection Potion",
    "Greater Frost Protection Potion", "Major Healing Potion", "Major Mana Potion", "Free Action Potion",
    "Elixir of the Mongoose", "Elixir of Giants", "Greater Arcane Elixir", "Mageblood Potion",
    "Mooncloth", "Elemental Sharpening Stone", "Dense Sharpening Stone", "Thorium Grenade", "Goblin Sapper Charge",
    "Enchant Weapon - Crusader", "Enchant Weapon - Lifestealing", "Enchant Chest - Major Health",
    "Enchant Boots - Minor Speed", "Enchant Bracer - Superior Strength", "Enchant Bracer - Healing",
}

-- Names from GAP_RECIPES that nobody in the guild knows and nobody has wished for yet.
function ns.GapList()
    local known, wished, out = KnownByName(), {}, {}
    for _, w in pairs(Wishes()) do if w.state == "open" then wished[w.text:lower()] = true end end
    for _, name in ipairs(GAP_RECIPES) do
        if not known[name:lower()] and not wished[name:lower()] then out[#out + 1] = name end
    end
    return out
end

---------------------------------------------------------------------------
-- Events and sign-ups
---------------------------------------------------------------------------
local ROLES = { "tank", "heal", "dps", "out" }
local ROLE_NAMES = { tank = "Tank", heal = "Healer", dps = "DPS", out = "Can't come" }
ns.EVENT_ROLES, ns.ROLE_NAMES = ROLES, ROLE_NAMES
local KEEP_EVENT = 12 * 3600 -- shown this long after it started

local function Events() return Table("events") end
local function EventMsg(e) return ("E^%s^%s^%d^%d^%s^%s"):format(e.id, e.from, e.ts, e.when, e.state, e.title) end
local function SignupMsg(id, char, s) return ("J^%s^%s^%d^%s"):format(id, char, s.ts, s.role) end

-- "20:00 MC", "fri 20:00 Molten Core", "tomorrow 19:30 Ony", "2026-12-05 20:00 BWL" -> time, title
local WEEKDAYS = { sun = 1, mon = 2, tue = 3, wed = 4, thu = 5, fri = 6, sat = 7 }
function ns.ParseEvent(text)
    local now = time()
    local today = date("*t", now)
    local function At(y, m, d, h, mi) return time({ year = y, month = m, day = d, hour = h, min = mi, sec = 0 }) end
    local y, mo, d, h, mi, title = text:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)%s+(%d%d?)[:.](%d%d)%s+(.+)$")
    if y then return At(tonumber(y), tonumber(mo), tonumber(d), tonumber(h), tonumber(mi)), title end
    local day
    day, h, mi, title = text:match("^(%a+)%s+(%d%d?)[:.](%d%d)%s+(.+)$")
    local add
    if day then
        day = day:lower()
        if day == "today" then add = 0
        elseif day == "tomorrow" then add = 1
        elseif WEEKDAYS[day:sub(1, 3)] then add = (WEEKDAYS[day:sub(1, 3)] - today.wday) % 7
        else return nil end
    else
        h, mi, title = text:match("^(%d%d?)[:.](%d%d)%s+(.+)$")
        if not h then return nil end
        add = 0
    end
    local when = At(today.year, today.month, today.day + add, tonumber(h), tonumber(mi))
    if when < now then
        if not day then when = when + 86400                                       -- "20:00" already passed: tomorrow
        elseif WEEKDAYS[day:sub(1, 3)] then when = when + 7 * 86400 end           -- "fri" today but passed: next week
    end
    return when, title
end

local function PostEvent(when, title, weekly)
    local e = { id = NewId(Events()), from = Me(), ts = Now(), when = when, state = "open", title = title,
        signups = {}, weekly = weekly or nil }
    Events()[e.id] = e
    ns.QueueCtrl(EventMsg(e))
    ns.RefreshUISoon()
    return e
end

-- Weekly events: once one starts, the organizer's addon posts next week's (it only exists on their side,
-- so it needs them to log in; if they were away for weeks, the next one still lands in the future).
local function RepeatEvents()
    local me, now = Me(), Now()
    for _, e in pairs(Events()) do
        if e.weekly and not e.repeated and e.title and e.when <= now and Same(e.from, me) then
            e.repeated = true
            local t = date("*t", e.when)
            repeat
                t.day, t.isdst = t.day + 7, nil -- through a date table, so a clock change keeps the hour
                t = date("*t", time(t))
            until time(t) > now
            local nxt = PostEvent(time(t), e.title, true)
            ns.Print(("Weekly event posted: %s, %s."):format(nxt.title, date("%a %d %b %H:%M", nxt.when)))
        end
    end
end

function ns.StopWeekly(id)
    local e = Events()[id]
    if e then e.weekly = nil; ns.RefreshUISoon() end
end

function ns.EventCommand(text)
    local me = Me()
    if not me or not IsInGuild() then ns.Print("You need to be in a guild to post events."); return end
    local weekly
    text = text:gsub("^[Ww]eekly%s+", function() weekly = true; return "" end)
    local when, title = ns.ParseEvent(text)
    title = title and ns.CleanText(ns.StripLinks(title), 50) or ""
    if not when or title == "" then
        ns.Print("Usage: /anvil event [weekly] <day> <HH:MM> <title>  -  day is today, tomorrow, mon..sun or 2026-12-05 (or leave it out)")
        return
    end
    PostEvent(when, title, weekly)
    ns.Print(("%s posted: %s, %s. The guild can sign up in the Events tab."):format(weekly and "Weekly event" or "Event",
        title, date("%a %d %b %H:%M", when)))
    ns.ShowView("events")
end

function ns.CancelEvent(id)
    local e = Events()[id]
    if not e or not Same(e.from, Me()) then return end
    e.state, e.ts = "cancelled", math.max(Now(), e.ts + 1)
    ns.QueueCtrl(EventMsg(e))
    ns.RefreshUISoon()
end

function ns.SignUp(id, role)
    local e, me = Events()[id], Me()
    if not e or not me or not ROLE_NAMES[role] then return end
    local s = e.signups[me] or {}
    s.role, s.ts = role, math.max(Now(), (s.ts or 0) + 1)
    e.signups[me] = s
    ns.QueueCtrl(SignupMsg(id, me, s))
    ns.RefreshUISoon()
end

ns.handlers.E = function(sender, id, from, ts, when, state, title)
    ts, when = tonumber(ts), tonumber(when)
    if not id or id == "" or #id > 16 or not from or not ts or not when or not title or title == "" then return end
    if (state ~= "open" and state ~= "cancelled") or not Same(sender, from) then return end
    local e = Events()[id]
    if e and e.from and (e.ts >= ts or not Same(e.from, from)) then return end
    e = e or { id = id, signups = {} }
    e.from, e.ts, e.when, e.state, e.title = from, ts, when, state, ns.CleanText(title, 50)
    Events()[id] = e
    ns.RefreshUISoon()
end

ns.handlers.J = function(sender, id, char, ts, role)
    ts = tonumber(ts)
    if not id or id == "" or #id > 16 or not char or not ts or not ROLE_NAMES[role] or not Same(sender, char) then return end
    local e = Events()[id]
    if not e then
        e = { id = id, signups = {}, seen = Now() } -- the event itself comes with its owner's next announce
        Events()[id] = e
    end
    local s = e.signups[char]
    if s and s.ts >= ts then return end
    e.signups[char] = { role = role, ts = ts }
    ns.RefreshUISoon()
end

-- Upcoming (and just started) events, soonest first.
function ns.EventList()
    local out, now = {}, Now()
    for _, e in pairs(Events()) do
        if e.title and e.when and e.when > now - KEEP_EVENT then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.when < b.when end)
    return out
end

-- { tank = { keys }, heal = ..., dps = ..., out = ... }
function ns.EventRoster(e)
    local r = { tank = {}, heal = {}, dps = {}, out = {} }
    for char, s in pairs(e.signups or {}) do
        if r[s.role] then r[s.role][#r[s.role] + 1] = char end
    end
    for _, list in pairs(r) do table.sort(list) end
    return r
end

---------------------------------------------------------------------------
-- Bounties: a guildmate puts a price on another player's head; everyone with the addon is warned when
-- that player comes near. The game only tells addons about players nearby through nameplates, the
-- target, the mouseover and (where addons may read it) the combat log, so "near" means within their range.
---------------------------------------------------------------------------
local function Bounties() return Table("bounties") end
local function BountyMsg(b)
    return ("B^%s^%s^%d^%s^%s^%s^%s"):format(b.id, b.from, b.ts, b.state, b.target, b.reward, b.paidTo or "")
end
local function ClaimMsg(id, char, c) return ("C^%s^%s^%d^%s"):format(id, char, c.ts, c.how) end
local function Lower(s) return tostring(s or ""):lower() end

-- The money at the start of the reward ("50g, camped me in STV" -> 50 gold), in copper; 0 if none.
function ns.BountyAmount(b) return ns.ParseMoney(b.reward:match("^[%d%s%.gsc]*")) end

-- A player unit's name, and its full "Name Surname" on Forever (same as the name elsewhere).
local function UnitNames(unit)
    if not UnitIsPlayer(unit) then return end
    local first, second = UnitName(unit)
    if type(first) ~= "string" or (issecretvalue and issecretvalue(first)) then return end
    if type(second) == "string" and second ~= "" and not (issecretvalue and issecretvalue(second)) then
        return first, first .. ns.SURNAME_SEP .. second
    end
    return first, first
end

-- [lower-case target] = true for open bounties; rebuilt after a bounty is added (a removed one just stays
-- until then, harmlessly: Spotted checks the bounties themselves)
local wanted
local function Wanted()
    if not wanted then
        wanted = {}
        for _, b in pairs(Bounties()) do if b.state == "open" then wanted[Lower(b.target)] = true end end
    end
    return wanted
end

-- "Name Surname - 50g, ganked me in STV" -> "Name Surname", "50g, ganked me in STV"
function ns.BountyCommand(text)
    local me = Me()
    if not me or not IsInGuild() then ns.Print("You need to be in a guild to post bounties."); return end
    local name, reward = text:match("^(.-)%s+%-%s+(.*)$")
    name, reward = name or text, reward or ""
    if Lower(name) == "target" then
        name = select(2, UnitNames("target"))
        if not name then ns.Print("Target a player first."); return end
    end
    name = ns.NormalizeName(ns.CleanText(ns.StripLinks(name), 40)) or "" -- "Name-Realm" -> "Name"
    reward = ns.CleanText(ns.StripLinks(reward), 60)
    if name == "" then
        ns.Print("Usage: /anvil bounty <name> [- reward or reason]   (name can be \"target\")")
        return
    end
    for _, b in pairs(Bounties()) do
        if b.state == "open" and Lower(b.target) == Lower(name) and Same(b.from, me) then
            ns.Print(("You already have a bounty on %s."):format(name))
            return
        end
    end
    local b = { id = NewId(Bounties()), from = me, ts = Now(), state = "open", target = name, reward = reward }
    Bounties()[b.id] = b
    wanted = nil
    ns.QueueCtrl(BountyMsg(b))
    ns.Print(("Bounty posted on %s%s. The guild is warned when they come near."):format(name, reward ~= "" and (": " .. reward) or ""))
    ns.ShowView("bounties")
end

function ns.RemoveBounty(id)
    local b = Bounties()[id]
    if not b or not Same(b.from, Me()) then return end
    b.state, b.ts = "removed", math.max(Now(), b.ts + 1)
    ns.QueueCtrl(BountyMsg(b))
    ns.RefreshUISoon()
end

ns.handlers.B = function(sender, id, from, ts, state, target, reward, paidTo)
    ts = tonumber(ts)
    if not id or id == "" or #id > 16 or not from or not ts or not target or target == "" then return end
    if (state ~= "open" and state ~= "removed") or not Same(sender, from) then return end
    local b = Bounties()[id]
    if b and (b.ts >= ts or not Same(b.from, from)) then return end
    b = b or { id = id }
    if state == "removed" and b.state == "open" and paidTo and paidTo ~= "" and Same(paidTo, Me()) then
        ns.Print(("%s paid you the bounty on %s - check your mail."):format(ns.OrderName(from), target))
    end
    b.from, b.ts, b.state = from, ts, state
    b.target, b.reward = ns.CleanText(target, 40), ns.CleanText(reward or "", 60)
    b.paidTo = paidTo ~= "" and paidTo or nil
    Bounties()[id] = b
    wanted = nil
    ns.RefreshUISoon()
end

-- Claiming: whoever got the target says so; only the poster can pay and close the bounty.
function ns.ClaimBounty(id, how)
    local b, me = Bounties()[id], Me()
    if not b or b.state ~= "open" or not me or Same(b.from, me) then return end
    b.claims = b.claims or {}
    local c = b.claims[me]
    if c and (c.how == "kill" or how ~= "kill") then return end -- a seen kill outranks a word, nothing else changes
    c = { ts = math.max(Now(), c and c.ts + 1 or 0), how = how }
    b.claims[me] = c
    ns.QueueCtrl(ClaimMsg(id, me, c))
    ns.Print(("You claimed the bounty on %s - %s will pay you."):format(b.target, ns.OrderName(b.from)))
    ns.RefreshUISoon()
end

ns.handlers.C = function(sender, id, char, ts, how)
    ts = tonumber(ts)
    if not id or not char or char == "" or not ts or (how ~= "kill" and how ~= "said") or not Same(sender, char) then return end
    local b = Bounties()[id]
    if not b or b.state ~= "open" or Same(b.from, char) then return end -- an unknown bounty: the claim comes again later
    b.claims = b.claims or {}
    local old = b.claims[char]
    if old and old.ts >= ts then return end
    b.claims[char] = { ts = ts, how = how }
    if not old and Same(b.from, Me()) then
        ns.Print(("|cffff4040%s claims your bounty on %s|r (%s). Pay them in the Bounties tab: /anvil bounty"):format(
            ns.OrderName(char), b.target, how == "kill" and "the addon saw the kill" or "their word"))
        if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960) end
    end
    ns.RefreshUISoon()
end

-- A bounty's claims, seen kills first, then oldest first: { { char, how, ts }, ... }
function ns.BountyClaims(b)
    local out = {}
    for char, c in pairs(b.claims or {}) do out[#out + 1] = { char = char, how = c.how, ts = c.ts } end
    table.sort(out, function(x, y)
        if x.how ~= y.how then return x.how == "kill" end
        return x.ts < y.ts
    end)
    return out
end

-- Mail the reward to a claimer; once the mail is sent, the bounty closes as paid.
function ns.PayBounty(id, char)
    local b = Bounties()[id]
    if not b or b.state ~= "open" or not Same(b.from, Me()) then return end
    local money = ns.BountyAmount(b)
    if money <= 0 then ns.Print("The reward has no amount - mail them yourself, then click Remove."); return end
    ns.MailMoney(ns.FullName(char), "Bounty: " .. b.target, money, function()
        b.state, b.ts, b.paidTo = "removed", math.max(Now(), b.ts + 1), char
        ns.QueueCtrl(BountyMsg(b))
        ns.Print(("Bounty on %s paid to %s."):format(b.target, ns.OrderName(char)))
        ns.RefreshUISoon()
    end)
end

-- Open bounties, newest first.
function ns.BountyList()
    local out = {}
    for _, b in pairs(Bounties()) do if b.state == "open" then out[#out + 1] = b end end
    table.sort(out, function(a, b) return a.ts > b.ts end)
    return out
end

-- A player seen nearby, by the names the game gave us. Warns once per target every 5 minutes.
local ALERT_EVERY = 300
local alerted = {} -- [lower-case target] = GetTime()
-- Open bounties on a player, by both their names; nil if none.
local function OpenOn(first, full)
    local a, b = Lower(first), Lower(full)
    if not (Wanted()[a] or Wanted()[b]) then return nil end
    local hits
    for _, x in pairs(Bounties()) do
        local t = Lower(x.target)
        if x.state == "open" and (t == a or t == b) then hits = hits or {}; hits[#hits + 1] = x end
    end
    return hits
end

local function Spotted(first, full)
    local hits = OpenOn(first, full)
    if not hits then return end
    local key = Lower(hits[1].target)
    if alerted[key] and GetTime() - alerted[key] < ALERT_EVERY then return end
    alerted[key] = GetTime()
    local zone = GetZoneText and GetZoneText() or ""
    local parts = {}
    for _, x in ipairs(hits) do
        x.seen, x.seenZone = Now(), zone
        parts[#parts + 1] = ns.OrderName(x.from) .. (x.reward ~= "" and (": " .. x.reward) or "")
    end
    local msg = ("BOUNTY: %s is nearby!"):format(full)
    ns.Print(("|cffff4040%s|r  (%s)"):format(msg, table.concat(parts, "; ")))
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, ChatTypeInfo.RAID_WARNING)
    end
    if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
    ns.RefreshUISoon()
end

local function SpottedUnit(unit)
    local first, full = UnitNames(unit)
    if first and not UnitIsUnit(unit, "player") then Spotted(first, full) end
end

-- combat log names are "Name" or "Name-Realm" (or "Name Surname" on Forever)
local PLAYER_FLAG = COMBATLOG_OBJECT_TYPE_PLAYER or 0x400
local function LogNames(name, flags)
    if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) or bit.band(flags or 0, PLAYER_FLAG) == 0 then return end
    local n = ns.NormalizeName(name)
    if n then return n:match("^%S+"), n end
end

local function SpottedLog(name, flags)
    local first, full = LogNames(name, flags)
    if first then Spotted(first, full) end
end

-- PARTY_KILL: someone in my group (or I) landed the killing blow. Everyone in the group claims.
local function Killed(name, flags)
    local first, full = LogNames(name, flags)
    for _, b in ipairs(first and OpenOn(first, full) or {}) do
        if not Same(b.from, Me()) then ns.ClaimBounty(b.id, "kill") end
    end
end

local bountyEv = CreateFrame("Frame")
for _, name in ipairs({ "NAME_PLATE_UNIT_ADDED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "COMBAT_LOG_EVENT_UNFILTERED" }) do
    pcall(bountyEv.RegisterEvent, bountyEv, name) -- newer clients don't let addons read the combat log
end
bountyEv:SetScript("OnEvent", function(_, event, unit)
    if not Data() or not next(Wanted()) then return end
    if event == "NAME_PLATE_UNIT_ADDED" then SpottedUnit(unit)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then SpottedUnit("mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then SpottedUnit("target")
    elseif CombatLogGetCurrentEventInfo then
        local _, sub, _, _, srcName, srcFlags, _, _, dstName, dstFlags = CombatLogGetCurrentEventInfo()
        if sub == "PARTY_KILL" then Killed(dstName, dstFlags) end
        SpottedLog(srcName, srcFlags)
        SpottedLog(dstName, dstFlags)
    end
end)

---------------------------------------------------------------------------
-- Announcing (Core.lua calls this on every roll call / heartbeat)
---------------------------------------------------------------------------
function ns.AnnounceGuild()
    local db, me, now = Data(), Me(), Now()
    if not db or not me then return end
    RepeatEvents() -- before old events are cleared below
    AnnounceMains()
    for char in pairs(db.mine) do
        local c = db.chars[char]
        if c and c.guild == ns.guild and c.profileTs then ns.QueueCtrl(ProfileMsg(char, c)) end
    end
    for id, w in pairs(Wishes()) do
        if (w.state == "removed" and now - w.ts > 3 * 86400) or now - w.ts > 90 * 86400 then
            Wishes()[id] = nil
        elseif Same(w.from, me) then
            ns.QueueCtrl(WishMsg(w))
        end
    end
    for id, b in pairs(Bounties()) do
        if (b.state == "removed" and now - b.ts > 3 * 86400) or now - b.ts > 90 * 86400 then
            Bounties()[id] = nil
        elseif Same(b.from, me) then
            ns.QueueCtrl(BountyMsg(b))
        elseif b.state == "open" and b.claims and b.claims[me] then
            ns.QueueCtrl(ClaimMsg(id, me, b.claims[me]))
        end
    end
    for id, e in pairs(Events()) do
        if (e.when and e.when < now - KEEP_EVENT) or (not e.when and now - (e.seen or 0) > 86400) then
            Events()[id] = nil
        elseif e.title then
            if Same(e.from, me) then ns.QueueCtrl(EventMsg(e)) end
            local s = e.signups[me]
            if s then ns.QueueCtrl(SignupMsg(id, me, s)) end
        end
    end
end

---------------------------------------------------------------------------
-- Reminders
---------------------------------------------------------------------------
function ns.LoginReminder()
    local me, now = Me(), Now()
    if not me or not ns.OrderSections then return end
    local lines = {}
    for _, sec in ipairs(ns.OrderSections()) do
        local n = #sec.orders
        if n > 0 and sec.key == "action" then
            lines[#lines + 1] = ("|cffff7f3f%d order%s waiting on you|r"):format(n, n == 1 and "" or "s")
        elseif n > 0 and sec.key == "queue" then
            local oldest = now
            for _, o in ipairs(sec.orders) do oldest = math.min(oldest, o.placed or now) end
            lines[#lines + 1] = ("%d order%s in your crafting queue (oldest %s ago)"):format(n, n == 1 and "" or "s", ns.Duration(now - oldest))
        elseif n > 0 and sec.key == "mine" then
            lines[#lines + 1] = ("%d of your orders in progress"):format(n)
        end
    end
    for _, e in ipairs(ns.EventList()) do
        if e.state == "open" and e.when > now and e.when - now < 86400 then
            local s = e.signups[me]
            lines[#lines + 1] = ("Event %s, %s - %s"):format(e.title, date("%a %H:%M", e.when),
                s and ("you're signed up as " .. ROLE_NAMES[s.role]) or "|cffffc75cyou haven't signed up|r")
        end
    end
    if #lines == 0 then return end
    ns.Print("Welcome back! " .. table.concat(lines, ";  ") .. ".  Type /anvil")
end

-- 15 minutes before an event you're coming to.
local reminded = {}
local function EventSoon()
    local me, now = Me(), Now()
    if not me then return end
    for _, e in ipairs(ns.EventList()) do
        local s = e.signups[me]
        if e.state == "open" and s and s.role ~= "out" and not reminded[e.id] and e.when > now and e.when - now <= 15 * 60 then
            reminded[e.id] = true
            ns.Print(("%s starts in %s - you're coming as %s."):format(e.title, ns.Duration(e.when - now), ROLE_NAMES[s.role]))
            local raid = ns.EventRaid(e.title)
            local short = {}
            for _, x in ipairs(ns.ConsumeCheck(raid and raid.key) or {}) do
                if x.have < x.need then short[#short + 1] = ("%s %d/%d"):format(x.name, x.have, x.need) end
            end
            if #short > 0 then ns.Print("|cffffc75cShort on:|r " .. table.concat(short, ", ")) end
            if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960) end
        end
    end
end

-- A crafting cooldown on any of my characters came off cooldown (told once per use).
local function CooldownAlerts()
    local db, now = Data(), Now()
    for char in pairs(db.mine) do
        local c = db.chars[char]
        for tok, at in pairs(c and c.cds or {}) do
            c.cdAlerted = c.cdAlerted or {}
            if at > 0 and at <= now and c.cdAlerted[tok] ~= at then
                c.cdAlerted[tok] = at
                local name = type(tok) == "number" and ns.SpellName(tok) or tostring(tok)
                ns.Print(("%s is ready%s."):format(name, char == Me() and "" or (" on " .. char)))
            end
        end
    end
end

local function EveryMinute()
    EventSoon()
    RepeatEvents()
    CooldownAlerts()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, name)
end
ev:SetScript("OnEvent", function(_, event)
    if not Data() or not Me() then return end
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(10, CheckAttunements)
        C_Timer.After(12, ScanStock)
        if not ev.ticker then
            ev.ticker = C_Timer.NewTicker(60, EveryMinute)
            C_Timer.After(15, CooldownAlerts) -- what came off cooldown while you were away
        end
    elseif event == "QUEST_TURNED_IN" then
        C_Timer.After(2, CheckAttunements)
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        ns.Debounce("stockscan", 1, ScanStock)
    elseif event == "BANKFRAME_CLOSED" then
        bankOpen = false
    else -- bags or bank changed
        ns.Debounce("stockscan", 5, ScanStock)
        ns.Debounce("attunescan", 5, CheckAttunements)
    end
end)
