-- Multi-client sync simulation for The Soggy Anvil's Core.lua (WoW Forever = Midnight retail client).
-- Fakes the game API, the guild channel and the clock, then plays out login/logout scenarios.
-- Usage (from the repo root):  lua5.1 tests/sync_sim.lua [SoggyAnvil] [dir with an older Core.lua]
-- The second argument is optional; without it the mixed-version scenario is skipped.
-- Only Core.lua is loaded (no UI, no orders).
local ADDON_DIR = arg[1] or "SoggyAnvil"
local REALM, REALM_NORM = "Living Flame", "LivingFlame"

local W -- world
local function NewWorld()
    W = { now = 0, timers = {}, members = {}, drop = nil, stats = {} }
end

local function strsplit(sep, s)
    local out, start = {}, 1
    while true do
        local i = s:find(sep, start, true)
        if not i then out[#out + 1] = s:sub(start); break end
        out[#out + 1] = s:sub(start, i - 1)
        start = i + 1
    end
    return unpack(out)
end

local function After(owner, d, fn, every)
    W.timers[#W.timers + 1] = { t = W.now + d, fn = fn, every = every, owner = owner, gen = owner.gen }
end

local Member = {}
Member.__index = Member

-- surname (optional): WoW Forever characters have one; the game then names them "Name Surname".
local function AddMember(name, prof, surname)
    local m = setmetatable({ name = name, prof = prof, online = false, saved = nil, sent = {}, gen = 0,
        surname = surname, full = surname and (name .. " " .. surname) or name }, Member)
    W.members[#W.members + 1] = m
    return m
end

function Member:Fire(event, ...)
    for _, fr in ipairs(self.frames) do
        if fr.events[event] and fr.onEvent then fr.onEvent(fr, event, ...) end
    end
end

function Member:Login()
    self.gen = self.gen + 1
    self.online = true
    self.sent = {}
    local m = self
    local env = setmetatable({}, { __index = _G })
    env._G = env
    env.SoggyAnvilDB = self.saved
    env.strsplit = strsplit
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.GetTime = function() return W.now end
    env.GetServerTime = function() return math.floor(1700000000 + W.now) end
    env.time = env.GetServerTime
    env.C_AddOns = { GetAddOnMetadata = function(_, field) if field == "Version" then return "9.9.9" end end }
    env.date = function(fmt) return os.date(fmt, env.GetServerTime()) end
    env.InCombatLockdown = function() return false end
    env.IsInGuild = function() return true end
    env.GetGuildInfo = function() return "Murlock Bath Water" end
    env.UnitName = function() return m.name, m.surname end
    env.UnitClass = function() return "Mage", "MAGE" end
    env.GetNormalizedRealmName = function() return "" end
    env.GetRealmName = function() return REALM end
    m.prints = {}
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) m.lastPrint = s; m.prints[#m.prints + 1] = s end }
    env.SlashCmdList = {}
    env.C_Spell = { GetSpellName = function(id) return "Spell" .. id end }
    env.C_Timer = {
        After = function(d, fn) After(m, d, fn) end,
        NewTicker = function(d, fn) After(m, d, fn, d) end,
    }
    env.Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, GeneralError = 9 } }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() end,
        SendAddonMessage = function(prefix, msg, chan)
            assert(#msg <= 255, "message too long: " .. #msg)
            if m.sendResult then return m.sendResult end
            m.sent[#m.sent + 1] = msg
            for _, o in ipairs(W.members) do
                if o.online then
                    if not (W.drop and W.drop(msg, m, o)) then
                        -- retail echoes your own messages back; Forever often gives an empty realm
                        o:Fire("CHAT_MSG_ADDON", prefix, msg, chan, m.full .. "-" .. (W.senderRealm or ""))
                    end
                end
            end
            return 0
        end,
    }
    env.GetNumGuildMembers = function() return #W.members end
    env.GetGuildRosterInfo = function(i)
        local o = W.members[i]
        -- roster names use the realm as written, which may contain spaces
        local realmShown = W.rosterRealm or REALM_NORM
        return o.full .. "-" .. realmShown, nil, nil, 60, nil, nil, nil, nil, o.online, nil, "MAGE"
    end
    -- The game only lets you refresh the roster every 10 seconds.
    env.C_GuildInfo = { GuildRoster = function()
        if m.lastRoster and W.now - m.lastRoster < 10 then return end
        m.lastRoster = W.now
        After(m, 0.5, function() m:Fire("GUILD_ROSTER_UPDATE") end)
    end }
    env.CreateFrame = function()
        local fr = { events = {} }
        fr.RegisterEvent = function(frame, e) frame.events[e] = true end
        fr.SetScript = function(frame, _, fn) frame.onEvent = fn end
        m.frames[#m.frames + 1] = fr
        return fr
    end
    -- Retail profession API (WoW Forever runs on the Midnight client)
    local prof = m.prof
    env.C_TradeSkillUI = {
        GetAllRecipeIDs = function() local ids = {} for i, r in ipairs(prof.recipes) do ids[i] = r.id end return ids end,
        GetBaseProfessionInfo = function() return { professionName = prof.name, skillLevel = 150, maxSkillLevel = 300 } end,
        GetRecipeInfo = function(id) return { learned = true, name = "Spell" .. id } end,
        GetRecipeSchematic = function(id)
            for _, r in ipairs(prof.recipes) do if r.id == id then return { outputItemID = r.item } end end
        end,
        GetProfessionInfoByRecipeID = function() return { professionName = prof.name } end,
    }
    env.GetProfessions = function() return 1 end
    env.GetProfessionInfo = function() return prof.name end

    m.frames = {}
    m.env = env
    local chunk = assert(loadfile((m.dir or ADDON_DIR) .. "/Core.lua"))
    setfenv(chunk, env)
    m.ns = {}
    chunk("SoggyAnvil", m.ns)
    for _, o in ipairs(W.members) do if o.online and o.frames then o:Fire("GUILD_ROSTER_UPDATE") end end
    m:Fire("PLAYER_LOGIN")
end

function Member:Logout()
    self.saved = self.env.SoggyAnvilDB
    self.online = false
    self.gen = self.gen + 1 -- kills this session's timers
    for _, o in ipairs(W.members) do if o.online then o:Fire("GUILD_ROSTER_UPDATE") end end
end

function Member:OpenProfession() self:Fire("TRADE_SKILL_SHOW") end

local function Key(m, other) return m.ns.NormalizeName((other.full or other.name) .. "-" .. REALM_NORM) end

function Member:Knows(other)
    local c = self.env.SoggyAnvilDB.chars[Key(self, other)]
    local p = c and c.profs[other.prof.name]
    return p and #p.recipes or 0
end

function Member:Sees(other)
    for _, v in ipairs(self.ns.VisibleChars()) do
        if v.key == Key(self, other) then return true end
    end
    return false
end

function Member:Count(pattern)
    local n = 0
    for _, s in ipairs(self.sent) do if s:match(pattern) then n = n + 1 end end
    return n
end

local function Run(seconds)
    local stop = W.now + seconds
    while W.now < stop do
        W.now = W.now + 0.05
        local due = {}
        for i = #W.timers, 1, -1 do
            local tm = W.timers[i]
            if tm.owner.gen ~= tm.gen then
                table.remove(W.timers, i)
            elseif tm.t <= W.now then
                due[#due + 1] = table.remove(W.timers, i)
            end
        end
        table.sort(due, function(a, b) return a.t < b.t end)
        for _, tm in ipairs(due) do
            if tm.owner.gen == tm.gen then
                tm.fn()
                if tm.every then tm.t = tm.t + tm.every; W.timers[#W.timers + 1] = tm end
            end
        end
    end
end

local function Recipes(base, n)
    local r = {}
    for i = 1, n do r[i] = { id = base + i, item = base + 50000 + i } end
    return r
end

local pass, fail = 0, 0
local function Check(cond, what)
    if cond then pass = pass + 1; print("  PASS " .. what) else fail = fail + 1; print("  FAIL " .. what) end
end
local function Scenario(name, fn)
    print(name)
    NewWorld()
    local ok, err = pcall(fn)
    if not ok then fail = fail + 1; print("  ERROR " .. tostring(err)) end
end

---------------------------------------------------------------------------
Scenario("1. Two members online at the same time", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 120) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    anna:Login(); bert:Login()
    Run(15)
    anna:OpenProfession(); bert:OpenProfession()
    Run(90)
    Check(bert:Knows(anna) == 120, "Bert has Anna's 120 recipes (has " .. bert:Knows(anna) .. ")")
    Check(anna:Knows(bert) == 30, "Anna has Bert's 30 recipes")
    Check(bert:Sees(anna), "Bert's window shows Anna")
end)

Scenario("2. Never online together: data passes through a third member", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 120) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    local cleo = AddMember("Cleo", { name = "Alchemy", recipes = Recipes(3000, 40) })
    anna:Login(); bert:Login()
    Run(15)
    anna:OpenProfession()
    Run(90)
    anna:Logout()
    Run(5)
    cleo:Login()
    Run(150)
    Check(cleo:Knows(anna) == 120, "Cleo got Anna's recipes from Bert (has " .. cleo:Knows(anna) .. ")")
    Check(cleo:Sees(anna), "Cleo's window shows Anna")
end)

Scenario("3. Two members log in 10 seconds apart", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 120) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    local cleo = AddMember("Cleo", { name = "Alchemy", recipes = Recipes(3000, 40) })
    anna:Login()
    Run(15)
    anna:OpenProfession()
    Run(30)
    bert:Login()
    Run(5)
    cleo:Login()
    Run(150)
    Check(bert:Knows(anna) == 120, "Bert has Anna's recipes")
    Check(cleo:Knows(anna) == 120, "Cleo has Anna's recipes (has " .. cleo:Knows(anna) .. ")")
    Check(cleo:Sees(anna), "Cleo's window shows Anna")
    Check(bert:Sees(anna), "Bert's window shows Anna")
end)

Scenario("4. One recipe chunk gets lost on the way", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 300) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    anna:Login(); bert:Login()
    Run(15)
    local dropped = false
    W.drop = function(msg, from, to)
        if not dropped and to == bert and msg:match("^D%^Anna[^^]*%^Tailoring%^%d+%^%d+%^%d+%^2%^") then
            dropped = true
            return true
        end
    end
    anna:OpenProfession()
    Run(180)
    Check(dropped, "a chunk was dropped")
    Check(bert:Knows(anna) == 300, "Bert recovered without a new login (has " .. bert:Knows(anna) .. ")")
end)

Scenario("5. Roster and messages write names differently", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 50) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    AddMember("Dag", { name = "Mining", recipes = Recipes(5000, 5) }) -- offline, so the roster lists offline people
    W.rosterRealm = REALM -- roster says "Anna-Living Flame"
    W.senderRealm = REALM_NORM -- messages say "Anna-LivingFlame"
    anna:Login(); bert:Login()
    Run(15)
    anna:OpenProfession()
    Run(90)
    Check(bert:Knows(anna) == 50, "Bert received Anna's data")
    Check(bert:Sees(anna), "Bert's window shows Anna even though roster and messages spell her name differently")
end)

Scenario("6. Sending is blocked for a while, then works again", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 50) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    anna:Login(); bert:Login()
    anna.sendResult = 9
    Run(15)
    anna:OpenProfession()
    Run(30)
    Check(bert:Knows(anna) == 0, "nothing arrives while Anna can't send")
    anna.sendResult = nil
    Run(90)
    Check(bert:Knows(anna) == 50, "once sending works again, Bert gets Anna's recipes")
end)

Scenario("7. Dropped profession is not brought back by someone's old copy", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 50) })
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    local cleo = AddMember("Cleo", { name = "Alchemy", recipes = Recipes(3000, 40) })
    anna:Login(); bert:Login(); cleo:Login()
    Run(15)
    anna:OpenProfession()
    Run(90)
    Check(cleo:Knows(anna) == 50 and bert:Knows(anna) == 50, "everyone has Anna's Tailoring")
    -- Bert goes offline; Anna drops Tailoring for Mining and logs in again
    bert:Logout()
    anna:Logout()
    anna.prof = { name = "Mining", recipes = Recipes(4000, 10) }
    Run(5)
    anna:Login()
    Run(60)
    anna:OpenProfession()
    Run(60)
    anna:Logout()
    Run(5)
    Check(cleo:Knows({ name = "Anna", prof = { name = "Tailoring" } }) == 0, "Cleo dropped Anna's Tailoring")
    -- Bert comes back with his old copy that still has Tailoring
    bert:Login()
    Run(150)
    Check(cleo:Knows({ name = "Anna", prof = { name = "Tailoring" } }) == 0, "Bert's old copy didn't bring Tailoring back to Cleo")
    Check(cleo:Knows({ name = "Anna", prof = { name = "Mining" } }) == 10, "Cleo has Anna's Mining")
end)

Scenario("8. Bigger guild: newcomer gets everyone's data without a flood of messages", function()
    local hub = AddMember("Hub", { name = "Cooking", recipes = Recipes(100, 20) })
    hub:Login()
    Run(15)
    local away = {}
    for i = 1, 10 do
        local m = AddMember("Away" .. i, { name = "Prof" .. i, recipes = Recipes(10000 * i, 80) })
        away[i] = m
        m:Login(); Run(15); m:OpenProfession(); Run(40); m:Logout()
    end
    local helpers = {}
    for i = 1, 4 do
        helpers[i] = AddMember("Helper" .. i, { name = "Alchemy", recipes = Recipes(9000 + i * 100, 10) })
        helpers[i]:Login()
    end
    Run(240)
    local ok = true
    for _, h in ipairs(helpers) do for _, a in ipairs(away) do if h:Knows(a) ~= 80 then ok = false end end end
    Check(ok, "all 4 helpers got all 10 offline members' data")
    local newbie = AddMember("Newbie", { name = "Mining", recipes = Recipes(7000, 5) })
    local before = {}
    for _, m in ipairs(W.members) do before[m] = #m.sent end
    newbie:Login()
    Run(240)
    local got = 0
    for _, a in ipairs(away) do if newbie:Knows(a) == 80 then got = got + 1 end end
    Check(got == 10, "newbie got " .. got .. "/10 offline members' data")
    local relayV, relayD, total = 0, 0, 0
    for _, m in ipairs(W.members) do
        if m.online then
            for i = (before[m] or 0) + 1, #m.sent do
                total = total + 1
                if m.sent[i]:match("^V%^.*%^r$") then relayV = relayV + 1 end
                if m.sent[i]:match("^D%^Away") then relayD = relayD + 1 end
            end
        end
    end
    print(("    relayed V: %d (10 unique), D chunks for offline members: %d, all messages: %d"):format(relayV, relayD, total))
    Check(relayV <= 25, "relayed announcements stay close to one per character")
    -- Everyone is in sync now: a relog shouldn't make anyone pass anything on.
    newbie:Logout()
    Run(30)
    for _, m in ipairs(W.members) do before[m] = #m.sent end
    newbie:Login()
    Run(120)
    relayV = 0
    for _, m in ipairs(W.members) do
        if m.online then
            for i = (before[m] or 0) + 1, #m.sent do
                if m.sent[i]:match("^V%^.*%^r$") then relayV = relayV + 1 end
            end
        end
    end
    Check(relayV == 0, "nothing passed on when the newcomer already has everything (" .. relayV .. " relayed)")
end)

Scenario("9. WoW Forever names with surnames", function()
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 70) }, "Lund")
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) }, "Berg")
    local cleo = AddMember("Cleo", { name = "Alchemy", recipes = Recipes(3000, 40) }, "Strand")
    AddMember("Dag", { name = "Mining", recipes = Recipes(4000, 5) }, "Ek") -- offline
    anna:Login(); bert:Login()
    Run(15)
    anna:OpenProfession(); bert:OpenProfession()
    Run(90)
    Check(bert:Knows(anna) == 70, "Bert Berg has Anna Lund's recipes")
    anna:Logout()
    Run(5)
    cleo:Login()
    Run(150)
    Check(cleo:Knows(anna) == 70, "Cleo Strand got Anna Lund's recipes passed on by Bert")
    Check(cleo:Sees(anna), "Cleo's window shows Anna Lund")
end)

Scenario("10. Mixed versions: some guildmates on the previous version", function()
    if not arg[2] then print("  SKIP (pass a folder with an older Core.lua as the second argument)") return end
    local anna = AddMember("Anna", { name = "Tailoring", recipes = Recipes(1000, 60) })
    anna.dir = arg[2]
    local bert = AddMember("Bert", { name = "Cooking", recipes = Recipes(2000, 30) })
    local cleo = AddMember("Cleo", { name = "Alchemy", recipes = Recipes(3000, 40) })
    local dag = AddMember("Dag", { name = "Mining", recipes = Recipes(4000, 10) })
    dag.dir = arg[2]
    anna:Login(); bert:Login()
    Run(15)
    anna:OpenProfession(); bert:OpenProfession()
    Run(90)
    Check(bert:Knows(anna) == 60, "new version gets data from the old one")
    Check(anna:Knows(bert) == 30, "old version gets data from the new one")
    anna:Logout()
    Run(5)
    cleo:Login(); dag:Login()
    Run(180)
    Check(cleo:Knows(anna) == 60, "old player's data is passed on to a new-version player who logs in later")
    Check(dag:Knows(anna) == 60, "and to an old-version player too, as long as someone online has the new version")
end)

print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
