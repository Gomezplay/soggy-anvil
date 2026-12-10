local ADDON, ns = ...

-- The Soggy Anvil window: dark, warm, gold accents. Built only from flat colors and the
-- game's own icons, so it needs no art files.

---------------------------------------------------------------------------
-- Look & layout
---------------------------------------------------------------------------
local W, H = 920, 530           -- default size; drag the bottom-right corner to resize (saved in SoggyAnvilDB.ui)
local MIN_W, MIN_H = 760, 400
local HEADER_H, SIDEBAR_W = 52, 186
local ROW_H, ROWS, MAX_ROWS = 30, 14, 40 -- ROWS = how many fit the current height (see Relayout)
local FOOTER_H = 32
local LIST_TOP = HEADER_H + 54
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

local C = {
    bg       = { 0.050, 0.041, 0.033, 0.97 },
    bgTop    = { 0.072, 0.058, 0.044, 0.97 },
    header   = { 0.085, 0.066, 0.047, 1 },
    headerTop = { 0.125, 0.095, 0.064, 1 },
    sidebar  = { 0.066, 0.053, 0.040, 1 },
    sidebarEnd = { 0.052, 0.042, 0.032, 1 },
    btn      = { 0.11, 0.085, 0.06, 1 },
    btnTop   = { 0.17, 0.13, 0.085, 1 },
    btnHot   = { 0.18, 0.135, 0.08, 1 },
    btnHotTop = { 0.27, 0.20, 0.11, 1 },
    iconBorder = { 0.36, 0.28, 0.16, 1 },
    border   = { 0.42, 0.32, 0.17, 1 },
    gold     = { 1.00, 0.78, 0.36 },
    goldDim  = { 0.78, 0.62, 0.34 },
    text     = { 0.93, 0.90, 0.84 },
    muted    = { 0.60, 0.54, 0.46 },
    input    = { 0.025, 0.020, 0.016, 1 },
    paper    = { 0.125, 0.110, 0.090, 1 }, -- the notepad page: a warm dark gray, not black (body text on it is about 13:1)
    rowAlt   = { 1, 1, 1, 0.025 },
    hover    = { 1, 0.72, 0.30, 0.10 },
    selected = { 1, 0.72, 0.30, 0.14 },
}
local MUTED_HEX = "ff998a75"

local PROF_ICONS = {
    Alchemy = "Interface\\Icons\\Trade_Alchemy",
    Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    Enchanting = "Interface\\Icons\\Trade_Engraving",
    Engineering = "Interface\\Icons\\Trade_Engineering",
    Leatherworking = "Interface\\Icons\\INV_Misc_ArmorKit_17",
    Tailoring = "Interface\\Icons\\Trade_Tailoring",
    Cooking = "Interface\\Icons\\INV_Misc_Food_15",
    ["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    Mining = "Interface\\Icons\\Trade_Mining",
    Smelting = "Interface\\Icons\\Spell_Fire_FlameBlades",
    Jewelcrafting = "Interface\\Icons\\INV_Misc_Gem_01",
    Inscription = "Interface\\Icons\\INV_Inscription_Tradeskill01",
    Fishing = "Interface\\Icons\\Trade_Fishing",
    Herbalism = "Interface\\Icons\\Trade_Herbalism",
    Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    Poisons = "Interface\\Icons\\Trade_BrewPoison",
}
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local function ProfIcon(prof) return PROF_ICONS[prof] or DEFAULT_ICON end
local function InlineIcon(path, size)
    size = size or 14
    return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t"):format(path, size, size)
end

---------------------------------------------------------------------------
-- Small building blocks
---------------------------------------------------------------------------
local function Tex(parent, layer, color, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return t
end

local function Border(f, color, inset)
    inset = inset or 0
    local parts = {}
    local function line()
        local t = Tex(f, "BORDER", color)
        parts[#parts + 1] = t
        return t
    end
    local top, bot, left, right = line(), line(), line(), line()
    top:SetPoint("TOPLEFT", inset, -inset); top:SetPoint("TOPRIGHT", -inset, -inset); top:SetHeight(1)
    bot:SetPoint("BOTTOMLEFT", inset, inset); bot:SetPoint("BOTTOMRIGHT", -inset, inset); bot:SetHeight(1)
    left:SetPoint("TOPLEFT", inset, -inset); left:SetPoint("BOTTOMLEFT", inset, inset); left:SetWidth(1)
    right:SetPoint("TOPRIGHT", -inset, -inset); right:SetPoint("BOTTOMRIGHT", -inset, inset); right:SetWidth(1)
    function f:SetBorderColor(r, g, b, a)
        for _, t in ipairs(parts) do t:SetColorTexture(r, g, b, a or 1) end
    end
end

local function Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size or 12, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- A color fade across a texture: "VERTICAL" goes bottom (from) to top (to), "HORIZONTAL" left to right.
-- Every supported client has SetGradient(orientation, color, color); if one doesn't, the texture stays a flat `to`.
local function Gradient(t, orientation, from, to)
    t:SetColorTexture(1, 1, 1, 1)
    local ok = CreateColor and pcall(t.SetGradient, t, orientation,
        CreateColor(from[1], from[2], from[3], from[4] or 1), CreateColor(to[1], to[2], to[3], to[4] or 1))
    if not ok then t:SetColorTexture(to[1], to[2], to[3], to[4] or 1) end
    return t
end

local function GradTex(parent, layer, orientation, from, to, sub)
    return Gradient(parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub), orientation, from, to)
end

-- A window or popup: soft shadow, a body a little lighter at the top, a border and a faint top highlight.
local function Panel(f, borderColor)
    for i, a in ipairs({ 0.10, 0.16, 0.24 }) do -- three layers of shadow, each smaller and darker
        local s = Tex(f, "BACKGROUND", { 0, 0, 0, a }, -8)
        local d = 10 - i * 3
        s:SetPoint("TOPLEFT", -d, d - 2)
        s:SetPoint("BOTTOMRIGHT", d, -d - 2)
    end
    GradTex(f, "BACKGROUND", "VERTICAL", C.bg, C.bgTop, -7):SetAllPoints()
    Border(f, borderColor or C.border)
    local shine = Tex(f, "BORDER", { 1, 0.9, 0.7, 0.07 })
    shine:SetPoint("TOPLEFT", 1, -1); shine:SetPoint("TOPRIGHT", -1, -1); shine:SetHeight(1)
end

-- A line that fades out toward both ends (for headers and dividers).
local function FadeLine(parent, color, alpha, layer)
    local l = GradTex(parent, layer or "ARTWORK", "HORIZONTAL", { color[1], color[2], color[3], 0 }, { color[1], color[2], color[3], alpha })
    local r = GradTex(parent, layer or "ARTWORK", "HORIZONTAL", { color[1], color[2], color[3], alpha }, { color[1], color[2], color[3], 0 })
    l:SetHeight(1); r:SetHeight(1)
    local line = { l = l, r = r }
    -- along the parent's bottom edge, y up from it, from lx (left inset) to rx (right inset, negative)
    function line:Place(lx, y, rx)
        l:ClearAllPoints(); r:ClearAllPoints()
        l:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", lx, y)
        l:SetPoint("BOTTOMRIGHT", parent, "BOTTOM", 0, y)
        r:SetPoint("BOTTOMLEFT", parent, "BOTTOM", 0, y)
        r:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", rx, y)
    end
    return line
end

local function IconBox(parent, size)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)
    Tex(holder, "BACKGROUND", { 0, 0, 0, 1 }):SetAllPoints()
    local icon = holder:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.icon = icon
    Border(holder, C.iconBorder)
    -- a soft dark edge inside the frame, so icons look set in rather than pasted on
    local inner = holder:CreateTexture(nil, "OVERLAY")
    inner:SetPoint("TOPLEFT", 1, -1); inner:SetPoint("BOTTOMRIGHT", -1, 1)
    Gradient(inner, "VERTICAL", { 0, 0, 0, 0.35 }, { 0, 0, 0, 0 })
    return holder
end

-- A button background: lighter at the top, brighter while the mouse is over it.
local function PaintButton(bg, hot)
    if hot then Gradient(bg, "VERTICAL", C.btnHot, C.btnHotTop) else Gradient(bg, "VERTICAL", C.btn, C.btnTop) end
end

local function FlatButton(parent, w, h, label)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    PaintButton(b.bg, false)
    Border(b, C.border)
    b.label = Text(b, 12, C.gold, "CENTER")
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(label)
    b:SetScript("OnEnter", function(self) PaintButton(self.bg, true); self:SetBorderColor(C.gold[1], C.gold[2], C.gold[3]) end)
    b:SetScript("OnLeave", function(self) PaintButton(self.bg, false); self:SetBorderColor(C.border[1], C.border[2], C.border[3]) end)
    b:SetScript("OnMouseDown", function(self) self.label:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", 0, 0) end)
    return b
end

ns.Skin = { C = C, Tex = Tex, Border = Border, Text = Text, FlatButton = FlatButton, Panel = Panel,
    PaintButton = PaintButton, Gradient = Gradient }

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local frame, searchBox, placeholder, onlineToggle, countText, emptyText, subtitle, statusText, slider, versionText
local navButtons, profButtons, rows = {}, {}, {}
local entries = {}
local profFilter          -- nil = all professions
local memberFilter        -- a character key: Recipes view shows only their recipes
local memberChip          -- the "Name  x" tag in the search box while memberFilter is set
local mode = "recipes"    -- or "members", "orders", "stock", "events", "wishes", "bounties", "quests", "notes", "help"
local notePad            -- the Notes tab: a plain notepad (notePad.edit is the text box)
local entriesMode = "recipes" -- the view the current list was built for
local onlineOnly = false
local offset = 0
local updatingSlider = false
local resetScroll = false -- set by ResetScroll(): the next refresh starts at the top
local lastQuery = ""
local orderDialog
local orderFilter         -- Orders view: nil = all sections, or one section key ("queue", "mine", ...)
local SECTION_ICONS = {
    action = "Interface\\Icons\\INV_Misc_Bell_01", queue = "Interface\\Icons\\Trade_BlackSmithing",
    mine = "Interface\\Icons\\INV_Letter_15", guild = "Interface\\Icons\\INV_Misc_Note_02",
    others = "Interface\\Icons\\INV_Misc_GroupNeedMore", history = "Interface\\Icons\\INV_Misc_Book_08",
}
-- progress pips: ordered, accepted, crafted, mailed, received
local STEPS = { open = 1, accepted = 2, crafted = 3, sent = 4, done = 5 }
local PIPS = 5

-- "just now", "5m ago", "3h ago", "2d ago"
local function Ago(t)
    if not t or t == 0 then return "" end
    local d = math.max(0, GetServerTime() - t)
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end
local function ResetScroll() offset = 0; resetScroll = true end

local ORDER_STATUS = {
    open = { "Open", "ffffc75c" }, accepted = { "Accepted", "ff5fb4ff" }, crafted = { "Crafted", "ff5fd35f" },
    sent = { "Mailed", "ff5fd35f" }, done = { "Received", "ff998a75" }, cancelled = { "Cancelled", "ff998a75" },
}


---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function ShortName(key)
    if type(key) ~= "string" then return "?" end
    if ns.FullName then key = ns.FullName(key) or key end
    if Ambiguate then return Ambiguate(key, "guild") end
    return key:match("^[^-]+") or key
end

local function ClassOf(key)
    local r = ns.RosterOf(key)
    if r and r.class then return r.class end
    if key == ns.MyKey() then return select(2, UnitClass("player")) end
    local c = ns.DB().chars[key]
    return c and c.class
end

-- Online: a green dot and the class color. Offline: grey, no dot. (Green alone also means
-- "uncommon item" and "paid", so the dot is what says "online".)
local ONLINE_DOT = "|TInterface\\COMMON\\Indicator-Green:0|t"
local function ColoredName(key)
    local short = ShortName(key)
    if not ns.IsOnline(key) then return "|cff6e665c" .. short .. "|r" end
    local class = ClassOf(key)
    local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return ONLINE_DOT .. "|c" .. (cc and cc.colorStr or "ff40ff40") .. short .. "|r"
end

local function SortCrafters(a, b)
    local oa, ob = ns.IsOnline(a) and 1 or 0, ns.IsOnline(b) and 1 or 0
    if oa ~= ob then return oa > ob end
    return a < b
end

local function Matches(q, ...)
    if q == "" then return true end
    for i = 1, select("#", ...) do
        local s = select(i, ...)
        if s and s:lower():find(q, 1, true) then return true end
    end
    return false
end

local function InsertLink(text)
    local fn = ChatEdit_InsertLink or (ChatFrameUtil and ChatFrameUtil.InsertLink)
    if fn then return fn(text) end
end

-- Open a whisper to a guildmate with `text` ready to send (not sent - they press Enter).
-- The game's own "send tell" handles names with a surname ("Yasuo Hasakey"); "/w Name text" would cut at the space.
local function OpenWhisper(key, text)
    local name = ShortName(key)
    local sendTell = ChatFrame_SendTell or (ChatFrameUtil and ChatFrameUtil.SendTell)
    if sendTell and pcall(sendTell, name) then
        if text and text ~= "" then InsertLink(text) end
        return
    end
    local fn = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
    if fn then fn("/w " .. name .. " " .. (text or "")) end
end

---------------------------------------------------------------------------
-- Building the list
---------------------------------------------------------------------------
local function BuildRecipeEntries(q)
    local agg, list = {}, {}
    local chars = ns.VisibleChars()
    if memberFilter then
        chars = {}
        local c = ns.DB().chars[memberFilter]
        if c then chars[1] = { key = memberFilter, c = c } end
    end
    for _, v in ipairs(chars) do
        if memberFilter or not onlineOnly or ns.IsOnline(v.key) then
            for prof, p in pairs(v.c.profs) do
                if not profFilter or profFilter == prof then
                    for _, tok in ipairs(p.recipes or {}) do
                        local k = prof .. "\1" .. ns.TokenKey(tok)
                        local e = agg[k]
                        if not e then
                            local id = type(tok) == "number" and tok or nil
                            e = {
                                prof = prof,
                                id = id,
                                name = id and (ns.SpellName(id) or ("Recipe #" .. id)) or tok,
                                crafters = {},
                            }
                            agg[k] = e
                            list[#list + 1] = e
                        end
                        e.crafters[#e.crafters + 1] = v.key
                    end
                end
            end
        end
    end

    for _, e in ipairs(list) do
        local ok = Matches(q, e.name, e.prof)
        if not ok and not memberFilter then
            for _, key in ipairs(e.crafters) do
                if ShortName(key):lower():find(q, 1, true) then ok = true; break end
            end
        end
        if ok then
            table.sort(e.crafters, SortCrafters)
            entries[#entries + 1] = e
        end
    end
    table.sort(entries, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.prof < b.prof
    end)
end

local function BuildMemberEntries(q)
    for _, v in ipairs(ns.VisibleChars()) do
        if not onlineOnly or ns.IsOnline(v.key) then
            local profs = {}
            for prof in pairs(v.c.profs) do
                if not profFilter or profFilter == prof then profs[#profs + 1] = prof end
            end
            table.sort(profs)
            if #profs > 0 then
                local main = ns.MainOf(v.key)
                local ok = Matches(q, ShortName(v.key), main and ShortName(main),
                    table.concat(ns.AttunedNames and ns.AttunedNames(v.c) or {}, " "))
                if not ok then
                    for _, prof in ipairs(profs) do
                        if prof:lower():find(q, 1, true) then ok = true; break end
                    end
                end
                if ok then entries[#entries + 1] = { key = v.key, c = v.c, profs = profs } end
            end
        end
    end
    if not profFilter then
        local listed = {}
        for _, e in ipairs(entries) do listed[e.key] = true; listed[ns.FullName(e.key)] = true end
        for _, name in ipairs(ns.ActivePeers()) do
            if not listed[name] and (not onlineOnly or ns.IsOnline(name)) and Matches(q, ShortName(name)) then
                entries[#entries + 1] = { key = name, c = { profs = {} }, profs = {}, noData = true }
            end
        end
    end
    table.sort(entries, function(a, b)
        local oa, ob = ns.IsOnline(a.key) and 1 or 0, ns.IsOnline(b.key) and 1 or 0
        if oa ~= ob then return oa > ob end
        return a.key < b.key
    end)
end

local function BuildOrderEntries(q)
    for _, sec in ipairs(ns.OrderSections and ns.OrderSections() or {}) do
        if not orderFilter or orderFilter == sec.key then
            local shown = {}
            for _, o in ipairs(sec.orders) do
                if Matches(q, ns.OrderItemName(o), o.prof, ns.OrderName(o.from), ns.OrderName(o.by), ns.OrderName(o.to), o.note) then
                    shown[#shown + 1] = { o = o, section = sec.key, canDo = sec.canDo[o] == 1 }
                end
            end
            if #shown > 0 then
                entries[#entries + 1] = { header = sec.title, key = sec.key, count = #shown }
                for _, e in ipairs(shown) do entries[#entries + 1] = e end
            end
        end
    end
end

-- Does anyone besides my own characters have this stock item?
local function OthersHold(s)
    for _, h in ipairs(s.holders) do if not ns.IsMine(h.key) then return true end end
    return false
end

local function AnyOnline(holders)
    for _, h in ipairs(holders) do if ns.IsOnline(h.key) then return true end end
    return false
end

local function BuildStockEntries(q)
    for _, e in ipairs(ns.StockList and ns.StockList() or {}) do
        local ok = Matches(q, e.name)
        if not ok then
            for _, h in ipairs(e.holders) do
                if ShortName(h.key):lower():find(q, 1, true) then ok = true; break end
            end
        end
        if ok and (not onlineOnly or AnyOnline(e.holders)) then
            entries[#entries + 1] = { stock = e }
        end
    end
end

local function BuildEventEntries(q)
    for _, ev in ipairs(ns.EventList and ns.EventList() or {}) do
        if Matches(q, ev.title, ns.OrderName(ev.from)) then entries[#entries + 1] = { event = ev } end
    end
end

-- The Help view: { section, { { what, short description, longer tooltip text }, ... } }
-- A "what" starting with / is a command: clicking it puts it in the chat box (up to any <placeholder>).
local HELP = {
    { "Getting started", {
        { "Open each profession window", "shares your recipes with the guild (do it on every character)",
          "Open them again after learning new recipes. Your guildmates need The Soggy Anvil too." },
        { "/anvil", "open or close this window", "The anvil button on the minimap does the same. Drag it to move it." },
        { "/anvil search <text>", "open the window and search for a recipe, member or profession" },
        { "/anvil help", "this page" },
        { "Resize the window", "drag the bottom-right corner (double-click it for the default size)" },
    } },
    { "Recipes and members", {
        { "Click a recipe", "whisper someone online who can craft it (the item is linked)" },
        { "Right-click a recipe", "order it: how many, from whom, a note and a price" },
        { "Shift-click a recipe", "link it in chat" },
        { "Hover a recipe", "who can craft it, their cooldowns, the materials you have (bags and bank) and what they cost" },
        { "Hover any item", "bags, chat links, auction house: \"Guild crafters\" lists who can make it, online first" },
        { "Members: click someone", "show all their recipes (Backspace or the name tag to go back)" },
        { "Members: search Onyxia", "lists who is attuned (Molten Core, BWL, Naxxramas, keys...)",
          "Attunements are detected automatically. Hover a member to see theirs." },
        { "/anvil main", "make this character your main; your other characters show as its alts",
          "Until you do, the first character you log in with is the main. Each alt is linked once it has logged in. "
            .. "Searching a main's name in Members lists their alts too." },
        { "Hover a recipe: missing materials", "shows who has them in shared stock" },
        { "Cooldown ready", "you're told in chat when a transmute or Mooncloth on any of your characters is ready",
          "Once per cooldown. It needs the profession window opened after using it, so the addon knows the time." },
    } },
    { "Orders", {
        { "/anvil orders", "open the Orders tab: waiting on you, your queue, your orders, guild orders" },
        { "/anvil need 20 <item>", "ask the guild for materials (shift-click the item)",
          "Anyone can accept it and mail it to you. You can also right-click an item in the Stock tab." },
        { "Accept, Crafted, Mailed", "the crafter's steps; the buyer clicks Got it when it arrives" },
        { "Done", "close an order that was handed over another way, like a trade",
          "Buyer or crafter can click it once someone has taken the order. Finished orders stay in the list for 24 hours, then clear." },
        { "Paid", "mark an order as paid (the crafter can click Unpaid to undo)",
          "If the order has a price, the mailbox panel has a \"pay\" row that fills in the gold. Sending it marks the order paid." },
        { "The mailbox panel", "open Send Mail and click a row: name, subject and items are filled in",
          "It lists what to mail for your orders: crafted items, materials for a crafter, and payments. Press Send yourself." },
    } },
    { "Stock (guild bank)", {
        { "/anvil stock on", "share this character's bags and bank with the guild",
          "Open the bank once so it's included. Soulbound items are left out. Great for bank alts." },
        { "/anvil stock off", "stop sharing this character's items" },
        { "/anvil stock", "show the Stock tab and whether this character shares" },
    } },
    { "Events", {
        { "/anvil event fri 20:00 Molten Core", "post an event (today, tomorrow, mon..sun or 2026-12-05)",
          "Leave the day out for today (or tomorrow if that time has passed). Everyone signs up in the Events tab." },
        { "/anvil event weekly fri 20:00 MC", "a weekly event: next week's is posted when this one starts",
          "It's posted by the organizer's addon, so they need to log in. \"Stop weekly\" on the event ends the series." },
        { "Tank, Heal, DPS, Can't", "sign up in the Events tab (click another role to change)",
          "You get a reminder 15 minutes before, with any consumables you're short on. The organizer can Cancel the event." },
        { "Raid events", "titles with MC, Ony, BWL or Naxx show who isn't attuned, and your consumables",
          "Hover the event. Attunements come from each member's saved data; anyone without it isn't listed." },
        { "/anvil events", "open the Events tab" },
    } },
    { "Wishlist", {
        { "/anvil wish <recipe>", "ask for someone in the guild to learn a recipe",
          "The Wishlist tab shows \"known by ...\" as soon as someone sharing recipes has it." },
        { "/anvil wish", "open the Wishlist tab" },
        { "Nobody in the guild knows", "important raid recipes nobody has shared, at the bottom of the Wishlist",
          "Click Wish on one to put it on the wishlist." },
    } },
    { "Bounties", {
        { "/anvil bounty <name> - <reward>", "put a bounty on a player, e.g. /anvil bounty Gankalot - 50g, camped me in STV",
          "Everyone in the guild with the addon gets a raid warning when that player comes near (nameplates, target, "
            .. "mouseover or combat nearby). Use \"target\" as the name for the player you have targeted." },
        { "Claim and Pay", "kill a bounty target (you or your group) and your claim goes to whoever posted it",
          "No kill seen (or on a client where addons can't read the combat log)? Click Claim. The poster opens the "
            .. "Send Mail tab and clicks Pay: the reward from the start of the bounty text (\"50g, ...\") is filled in, "
            .. "and sending the mail closes the bounty." },
        { "/anvil bounty", "open the Bounties tab, where you can claim, pay or remove bounties" },
    } },
    { "Quests", {
        { "Quests tab", "daily, weekly and other time-gated quests, whether you've done them, and when they reset",
          "The addon sees you hand a quest in, so it can only mark quests done while it's running. "
            .. "Hover a quest to see your other characters." },
    } },
    { "Notes", {
        { "/anvil notes", "open the Notes tab: a notepad for anything you want to remember",
          "Saved as you type, on this computer only, and shared by all your characters on this account. "
            .. "Nobody in the guild can see it." },
        { "Read view", "write in markdown, then click Read view (or Ctrl+E) to see it as a page",
          "# Heading (## and ### are smaller), - list, 1. list, - [ ] task (click the box in Read view to tick it), "
            .. "**bold**, *italic*, ~~struck~~, `code`, ```code block```, > quote, --- divider. "
            .. "Bold, italic and code show as colors: WoW can't mix fonts within a line." },
    } },
    { "If something doesn't sync", {
        { "/anvil sync", "ask everyone online for fresh data" },
        { "/anvil status", "is sending working, and who has the addon (and which version)" },
        { "/anvil log 30", "the last sync events" },
        { "/anvil debug", "show sync events in chat as they happen (type it again to stop)" },
        { "/anvil clear", "forget all guildmates' data and fetch it again" },
        { "/anvil minimap", "show or hide the minimap button" },
    } },
}

local helpCollapsed = {} -- [section title] = true; click a header to fold it (searching shows everything)

local function BuildHelpEntries(q)
    for _, sec in ipairs(HELP) do
        local shown = {}
        for _, h in ipairs(sec[2]) do
            if Matches(q, h[1], h[2], h[3], sec[1]) then shown[#shown + 1] = { help = h } end
        end
        if #shown > 0 then
            local collapsed = q == "" and helpCollapsed[sec[1]] or false
            entries[#entries + 1] = { header = sec[1], key = "help:" .. sec[1], count = #shown,
                helpSection = sec[1], collapsed = collapsed }
            if not collapsed then
                for _, e in ipairs(shown) do entries[#entries + 1] = e end
            end
        end
    end
end

-- Time-gated quests (Quests.lua), grouped by how often they come back.
local function BuildQuestEntries(q)
    for _, period in ipairs({ "daily", "weekly", "sunday", "faire", "holiday" }) do
        local shown = {}
        for _, x in ipairs(ns.QUESTS or {}) do
            if x.period == period and Matches(q, x.name, x.where, x.req, x.reward) then shown[#shown + 1] = { quest = x } end
        end
        if #shown > 0 then
            entries[#entries + 1] = { header = ns.QUEST_PERIOD_NAMES[period], key = "quests:" .. period, count = #shown }
            for _, e in ipairs(shown) do entries[#entries + 1] = e end
        end
    end
end

local function BuildWishEntries(q)
    for _, x in ipairs(ns.WishList and ns.WishList() or {}) do
        if Matches(q, x.w.text, ns.OrderName(x.w.from)) then entries[#entries + 1] = { wish = x.w, learned = x.learned } end
    end
    -- important recipes nobody in the guild knows (Guild.lua's list)
    local gaps = {}
    for _, name in ipairs(ns.GapList and ns.GapList() or {}) do
        if Matches(q, name) then gaps[#gaps + 1] = { gap = name } end
    end
    if #gaps > 0 then
        entries[#entries + 1] = { header = "Nobody in the guild knows", key = "gaps", count = #gaps }
        for _, e in ipairs(gaps) do entries[#entries + 1] = e end
    end
end

local function BuildBountyEntries(q)
    for _, b in ipairs(ns.BountyList and ns.BountyList() or {}) do
        if Matches(q, b.target, b.reward, ns.OrderName(b.from)) then entries[#entries + 1] = { bounty = b } end
    end
end

-- Identity of a row, so a refresh can keep the same row at the top of the list.
local function EntryId(e)
    if not e then return nil end
    if e.header then return "h:" .. e.key end
    if e.o then return "o:" .. e.o.id end
    if e.stock then return "s:" .. e.stock.id end
    if e.event then return "e:" .. e.event.id end
    if e.wish then return "w:" .. e.wish.id end
    if e.bounty then return "b:" .. e.bounty.id end
    if e.gap then return "g:" .. e.gap end
    if e.help then return "?:" .. e.help[1] end
    if e.quest then return "q:" .. e.quest.key end
    if e.crafters then return "r:" .. e.prof .. "\1" .. tostring(e.name) end
    return "m:" .. tostring(e.key)
end

-- Professions in the guild, with how many members have each.
local function ProfessionCounts()
    local counts, list = {}, {}
    for _, v in ipairs(ns.VisibleChars()) do
        for prof in pairs(v.c.profs) do
            if not counts[prof] then counts[prof] = 0; list[#list + 1] = prof end
            counts[prof] = counts[prof] + 1
        end
    end
    table.sort(list)
    return list, counts
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function MaxOffset() return math.max(0, #entries - ROWS) end

local function TextWidth(fs)
    if (fs:GetText() or "") == "" then return 0 end
    return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
end

-- Share a row's width out by what its texts need: the name first (cut last), the status word in full,
-- and the details on the right get the rest (they keep at least 160px, and their tooltip has everything).
local function FitRow(row)
    local total = row:GetWidth()
    if not total or total < 200 then total = W - SIDEBAR_W - 40 end
    for _, b in ipairs(row.acts) do
        if b:IsShown() then total = total - b:GetWidth() - 4 end
    end
    total = total - 40 - 10 -- icon + gaps on the left, margin on the right
    row.name:SetWidth(0); row.sub:SetWidth(0) -- 0 = unconstrained, so they measure their full text
    local subW = math.min(TextWidth(row.sub), 150)
    if subW > 0 and entriesMode == "orders" then subW = math.max(subW, PIPS * 15) end -- room for the progress pips
    local rightKeep = math.min(TextWidth(row.right), 160)
    local nameW = math.min(TextWidth(row.name) + 4, total - subW - 16 - rightKeep)
    row.name:SetWidth(math.max(80, nameW))
    row.sub:SetWidth(math.max(1, subW + 2))
end

-- Right-aligned row buttons: acts = { { label, function }, ... } (at most 4).
local function ShowActions(row, acts)
    local last
    for k, btn in ipairs(row.acts) do
        local a = acts[k]
        if a then
            btn.label:SetText(a[1])
            btn.run = a[2]
            btn:ClearAllPoints()
            if last then btn:SetPoint("RIGHT", last, "LEFT", -4, 0) else btn:SetPoint("RIGHT", -6, 0) end
            btn:Show()
            last = btn
        end
    end
    if last then row.right:SetPoint("RIGHT", last, "LEFT", -8, 0) end
    row.nActs = math.min(#acts, #row.acts)
end

-- Rows with hoverActs show their buttons only while the mouse is over them.
local function SetActsShown(row, on)
    for k = 1, row.nActs or 0 do row.acts[k]:SetShown(on) end
end

local function Muted(s) return "|c" .. MUTED_HEX .. s .. "|r" end

-- The game's rarity color for an item ("|cff1eff00" for green...), or nil if it isn't known (yet).
local function QualityHex(item)
    if not item then return nil end
    local ok, _, _, q = pcall(ns.GetItemInfo, item)
    if not ok or type(q) ~= "number" then
        -- not loaded yet: ask the server; GET_ITEM_INFO_RECEIVED redraws the list
        if type(item) == "number" and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, item) end
        return nil
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c and c.hex then return c.hex end
    local qc = (C_Item and C_Item.GetItemQualityColor) or GetItemQualityColor
    local ok2, _, _, _, hex = pcall(qc or function() end, q)
    if ok2 and type(hex) == "string" then return "|c" .. hex end
end

-- `text` in the rarity color of `item` (an item ID); recipes pass what they make, else their name.
local function InRarity(text, item, byName)
    local hex = QualityHex(item) or (byName and QualityHex(byName))
    return hex and (hex .. text .. "|r") or text
end

-- What an order or recipe makes, as an item ID (nil for enchants and the like).
local function ProductOf(recipe, mats)
    if type(recipe) ~= "number" then return nil end
    if mats then return recipe end
    return ns.RecipeProduct(recipe)
end

local function UpdateRows()
    if not frame then return end
    offset = math.max(0, math.min(offset, MaxOffset()))

    for i = 1, ROWS do
        local row = rows[i]
        local e = entries[i + offset]
        row.entry = e
        row.entryMode = entriesMode
        if not e then
            row:Hide()
        else
            row.stripe:SetShown((i + offset) % 2 == 0)
            for _, b in ipairs(row.acts) do b:Hide() end
            row.nActs, row.hoverActs = 0, nil
            row.right:SetPoint("LEFT", row.sub, "RIGHT", 8, 0)
            row.right:SetPoint("RIGHT", -10, 0)
            row.right:SetJustifyH("RIGHT")
            row.icon:Show(); row.isHeader = nil
            row.headLine:Hide()
            for _, pip in ipairs(row.pips) do pip:Hide() end
            row.sub:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
            if e.header then
                -- a section title inside the list
                row.isHeader = true
                row.headLine:Show()
                row.stripe:Hide()
                row.icon:Hide()
                local fold = e.helpSection and (e.collapsed and "|cffffc75c+|r  " or "|cffffc75c-|r  ") or ""
                row.name:SetText(("%s|cffffc75c%s|r  |c%s(%d)|r"):format(fold, e.header:upper(), MUTED_HEX, e.count))
                row.sub:SetText("")
                row.right:SetText("")
            elseif entriesMode == "orders" then
                local o = e.o
                row.icon.icon:SetTexture(ns.OrderIcon(o) or ProfIcon(o.prof))
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                local pos = (e.section == "queue") and ns.QueuePosition(o)
                local prefix = pos and ("|cffffc75c#%d|r  "):format(pos) or ""
                local itemName = ns.OrderItemName(o)
                row.name:SetText(("%s|cffffc75c%dx|r %s"):format(prefix, o.qty or 1,
                    InRarity(itemName, ProductOf(o.recipe, ns.IsMatsOrder(o)), itemName)))
                -- status word + a 5-step progress bar under it (raised to make room, only when there is one)
                local st = ORDER_STATUS[o.status] or { o.status, MUTED_HEX }
                row.sub:SetText("|c" .. st[2] .. st[1] .. "|r")
                local step = STEPS[o.status]
                row.sub:SetPoint("LEFT", row.name, "RIGHT", 8, step and 4 or 0)
                for k, pip in ipairs(row.pips) do
                    if step then
                        if k <= step then pip:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.9)
                        else pip:SetColorTexture(1, 1, 1, 0.12) end
                        pip:Show()
                    end
                end
                local me = ns.MyKey()
                local parts = {}
                if e.section == "queue" then
                    parts[1] = "for " .. ColoredName(o.from)
                elseif e.section == "mine" or (e.section == "action" and ns.SameChar(o.from, me)) then
                    local qpos, qlen = ns.QueuePosition(o)
                    local who = (o.by ~= "" and o.by) or o.to
                    parts[1] = who == "" and ("|c" .. MUTED_HEX .. "anyone|r") or ColoredName(who)
                    if qpos then parts[#parts + 1] = ("|cffffc75c#%d|r of %d in queue"):format(qpos, qlen) end
                else
                    local who = (o.by ~= "" and o.by) or o.to
                    parts[1] = ColoredName(o.from) .. " |c" .. MUTED_HEX .. "->|r " ..
                        (who == "" and ("|c" .. MUTED_HEX .. "anyone|r") or (ns.SameChar(who, me) and "you" or ColoredName(who)))
                    if e.canDo then parts[#parts + 1] = ns.IsMatsOrder(o) and "|cff5fd35fyou have it|r" or "|cff5fd35fyou can craft it|r" end
                end
                local price = (o.price or 0) > 0 and (ns.MoneyText(o.price) .. " ") or ""
                if o.by ~= "" and o.status ~= "cancelled" then
                    parts[#parts + 1] = o.paid and ("|cff5fd35f" .. price .. "paid|r") or Muted(price .. "not paid")
                elseif price ~= "" then
                    parts[#parts + 1] = "|cffffc75c" .. ns.MoneyText(o.price) .. "|r"
                end
                parts[#parts + 1] = "|c" .. MUTED_HEX .. Ago(o.placed) .. "|r"
                row.right:SetText(table.concat(parts, "  |c" .. MUTED_HEX .. "-|r  "))
                local acts = {}
                for _, a in ipairs(ns.OrderActions(o)) do
                    local id, status = o.id, a[2]
                    acts[#acts + 1] = { a[1], function()
                        if status == "paid" or status == "unpaid" then ns.SetOrderPaid(id, status == "paid")
                        else ns.SetOrderStatus(id, status) end
                    end }
                end
                ShowActions(row, acts)
            elseif entriesMode == "stock" then
                local s = e.stock
                row.icon.icon:SetTexture(ns.ItemIcon(s.id) or DEFAULT_ICON)
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText(InRarity(s.name, s.id))
                -- the total only adds something when several people have it
                row.sub:SetText(#s.holders > 1 and ("|cffffc75c%d|r in the guild"):format(s.total) or "")
                local names = {}
                for j = 1, math.min(3, #s.holders) do
                    names[j] = ColoredName(s.holders[j].key) .. Muted(" " .. s.holders[j].n)
                end
                local txt = table.concat(names, Muted(",") .. " ")
                if #s.holders > 3 then txt = txt .. "  " .. Muted("+" .. (#s.holders - 3)) end
                row.right:SetText(txt)
                -- Every row keeps the button's place, so the names line up in one column. It shows on hover,
                -- and never when only my own characters have the item (nothing to ask for).
                local entry = e
                ShowActions(row, { { "Request", function() ns.OpenStockRequest(entry) end } })
                if OthersHold(s) then
                    row.hoverActs = true
                else
                    SetActsShown(row, false)
                    row.nActs = 0
                end
            elseif entriesMode == "events" then
                local ev = e.event
                local me = ns.MyKey()
                row.icon.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_06")
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                local cancelled = ev.state == "cancelled"
                row.name:SetText(cancelled and Muted(ev.title .. "  (cancelled)") or ev.title)
                local started = ev.when <= GetServerTime()
                row.sub:SetText(started and Muted("started " .. date("%H:%M", ev.when)) or ("|cffffc75c" .. date("%a %d %b %H:%M", ev.when) .. "|r"))
                local roster = ns.EventRoster(ev)
                local mine = ev.signups[me]
                if ev.weekly then row.sub:SetText(row.sub:GetText() .. Muted("  weekly")) end
                local parts = {
                    ("%d tank  %d heal  %d dps"):format(#roster.tank, #roster.heal, #roster.dps),
                }
                local unattuned = ns.NotAttuned(ev)
                if #unattuned > 0 and not cancelled then parts[#parts + 1] = ("|cffff7f3f%d not attuned|r"):format(#unattuned) end
                parts[#parts + 1] = mine and ("you: |cff5fd35f" .. ns.ROLE_NAMES[mine.role] .. "|r") or (not cancelled and "|cffffc75cnot signed up|r" or nil)
                row.right:SetText(table.concat(parts, Muted("  -  ")))
                local acts = {}
                if not cancelled and not started then
                    local organizer = ns.SameChar(ev.from, me)
                    local short = { tank = "Tank", heal = "Heal", dps = "DPS", out = "Can't" }
                    for _, role in ipairs(ns.EVENT_ROLES) do
                        if not (mine and mine.role == role) and not (organizer and role == "out") then
                            local id = ev.id
                            acts[#acts + 1] = { short[role], function() ns.SignUp(id, role) end }
                        end
                    end
                    if organizer then
                        local id = ev.id
                        acts[#acts + 1] = { "Cancel", function() ns.CancelEvent(id) end }
                        if ev.weekly then acts[#acts + 1] = { "Stop weekly", function() ns.StopWeekly(id) end } end
                    end
                end
                ShowActions(row, acts)
            elseif entriesMode == "wishes" and e.gap then
                row.icon.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText(Muted(e.gap))
                row.sub:SetText("")
                row.right:SetText(Muted("nobody knows it"))
                local name = e.gap
                ShowActions(row, { { "Wish", function() ns.AddWish(name) end } })
                row.hoverActs = true
            elseif entriesMode == "wishes" then
                local w = e.wish
                row.icon.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_11")
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText(w.text)
                row.sub:SetText(Muted("by ") .. ColoredName(w.from))
                local txt
                if e.learned then
                    local names = {}
                    for j = 1, math.min(3, #e.learned) do names[j] = ColoredName(e.learned[j]) end
                    txt = "|cff5fd35fknown by|r " .. table.concat(names, Muted(",") .. " ")
                else
                    txt = Muted("nobody knows it yet")
                end
                row.right:SetText(txt .. Muted("  -  " .. Ago(w.ts)))
                if ns.SameChar(w.from, ns.MyKey()) then
                    local id = w.id
                    ShowActions(row, { { "Remove", function() ns.RemoveWish(id) end } })
                end
            elseif entriesMode == "bounties" then
                local b = e.bounty
                row.icon.icon:SetTexture("Interface\\Icons\\INV_Misc_Bone_HumanSkull_01")
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText("|cffff4040" .. b.target .. "|r" .. (b.reward ~= "" and ("  " .. b.reward) or ""))
                row.sub:SetText(Muted("by ") .. ColoredName(b.from))
                local claims = ns.BountyClaims(b)
                local status
                if #claims > 0 then
                    local names = {}
                    for j = 1, math.min(3, #claims) do names[j] = ColoredName(claims[j].char) end
                    status = "|cff5fd35fclaimed by|r " .. table.concat(names, Muted(",") .. " ")
                elseif b.seen then
                    status = "seen " .. Ago(b.seen) .. (b.seenZone ~= "" and (" in " .. b.seenZone) or "")
                else
                    status = Muted("not seen yet")
                end
                row.right:SetText(status .. Muted("  -  posted " .. Ago(b.ts)))
                local id, me, acts = b.id, ns.MyKey(), {}
                if ns.SameChar(b.from, me) then
                    if ns.BountyAmount(b) > 0 then
                        for j = 1, math.min(4, #claims) do
                            local char = claims[j].char
                            acts[#acts + 1] = { "Pay " .. ShortName(char):sub(1, 5), function() ns.PayBounty(id, char) end }
                        end
                    end
                    acts[#acts + 1] = { "Remove", function() ns.RemoveBounty(id) end }
                elseif not (b.claims and b.claims[me]) then
                    acts[#acts + 1] = { "Claim", function() ns.ClaimBounty(id, "said") end }
                end
                ShowActions(row, acts)
            elseif entriesMode == "quests" then
                local x = e.quest
                row.icon.icon:SetTexture(x.icon)
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText(x.name)
                row.sub:SetText(Muted(x.where))
                local timer, on = ns.QuestTimer(x)
                local done = ns.QuestDone(x, ns.MyKey())
                local state
                if x.level and (UnitLevel("player") or 0) < x.level then
                    state = Muted("needs level " .. x.level)
                elseif done then
                    state = "|cff5fd35fdone|r"
                elseif done == false and on then
                    state = "|cffffc75cnot done|r"
                end
                row.right:SetText(state and (state .. Muted("  -  " .. timer)) or Muted(timer))
            elseif entriesMode == "help" then
                local h = e.help
                local cmd = h[1]:sub(1, 1) == "/"
                row.icon.icon:SetTexture(cmd and "Interface\\Icons\\INV_Misc_Note_01" or "Interface\\Icons\\INV_Misc_QuestionMark")
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText(cmd and ("|cffffc75c" .. h[1] .. "|r") or h[1])
                row.sub:SetText("")
                row.right:SetPoint("LEFT", row.name, "RIGHT", 8, 0) -- use the whole width
                row.right:SetJustifyH("LEFT")
                row.right:SetText(Muted(h[2]))
            elseif entriesMode == "recipes" then
                row.icon.icon:SetTexture((e.id and ns.RecipeIcon(e.id)) or ProfIcon(e.prof))
                row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.name:SetText(InRarity(e.name, ProductOf(e.id), e.name))
                -- the profession tag only matters when several professions are listed
                row.sub:SetText(profFilter and "" or (InlineIcon(ProfIcon(e.prof), 11) .. " " .. e.prof))
                local names = {}
                for j = 1, math.min(3, #e.crafters) do names[j] = ColoredName(e.crafters[j]) end
                local s = table.concat(names, "|c" .. MUTED_HEX .. ",|r ")
                if #e.crafters > 3 then s = s .. "  |c" .. MUTED_HEX .. "+" .. (#e.crafters - 3) .. "|r" end
                -- cooldown recipes (Mooncloth, transmutes): when the first crafter can make it again
                local soonest
                for _, key in ipairs(e.crafters) do
                    local c = ns.DB().chars[key]
                    local at = c and c.cds and c.cds[e.id or e.name]
                    if at and (not soonest or at < soonest) then soonest = at end
                end
                if soonest then s = ns.CooldownText(soonest) .. Muted("  -  ") .. s end
                row.right:SetText(s)
            else
                local class = ClassOf(e.key)
                local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
                if coords then
                    row.icon.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
                    row.icon.icon:SetTexCoord(coords[1] + 0.02, coords[2] - 0.02, coords[3] + 0.02, coords[4] - 0.02)
                else
                    row.icon.icon:SetTexture(DEFAULT_ICON)
                    row.icon.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                end
                row.name:SetText(ColoredName(e.key))
                local peer = ns.PeerOf(e.key)
                local sub = ns.IsOnline(e.key) and "|cff5fd35fOnline|r" or "Offline"
                local main = ns.MainOf(e.key)
                if main then sub = sub .. Muted("  alt of ") .. ColoredName(main) end
                if e.key == ns.MyKey() then
                    sub = sub .. "  |c" .. MUTED_HEX .. "(you)|r"
                elseif peer then
                    sub = sub .. "  |c" .. MUTED_HEX .. "v" .. peer.version .. "|r"
                end
                row.sub:SetText(sub)
                local parts = {}
                for _, prof in ipairs(e.profs) do
                    local p = e.c.profs[prof]
                    parts[#parts + 1] = ("%s %s |c%s%d/%d|r"):format(InlineIcon(ProfIcon(prof), 14), prof, MUTED_HEX, p.skill or 0, p.max or 0)
                end
                if e.noData then
                    row.right:SetText("|c" .. MUTED_HEX .. "Has the addon - no profession window opened yet|r")
                else
                    row.right:SetText(table.concat(parts, "    "))
                end
            end
            FitRow(row) -- (measured with the buttons shown, so the text doesn't move when they appear)
            if row.hoverActs and not row:IsMouseOver() then SetActsShown(row, false) end
            row:Show()
        end
    end

    -- scrollbar
    local maxOff = MaxOffset()
    updatingSlider = true
    slider:SetMinMaxValues(0, maxOff)
    slider:SetValue(offset)
    updatingSlider = false
    slider:SetShown(maxOff > 0)

    -- empty state
    if #entries == 0 then
        local anyData = #ns.VisibleChars() > 0
        if entriesMode == "stock" then
            emptyText:SetText("Nothing shared yet.\n\nType /anvil stock on to share a character's bags and bank\n(bank alts!) with the guild. Soulbound items are left out.")
        elseif entriesMode == "events" then
            emptyText:SetText("No events coming up.\n\nPost one: /anvil event fri 20:00 Molten Core\n(or today / tomorrow / a date like 2026-12-05)")
        elseif entriesMode == "wishes" then
            emptyText:SetText("The wishlist is empty.\n\nWish for a recipe nobody has: /anvil wish Flask of the Titans\nYou'll see it here when someone learns it.")
        elseif entriesMode == "bounties" then
            emptyText:SetText("No bounties.\n\nPut one on a player: /anvil bounty Gankalot - 50g\nThe guild is warned when they come near.")
        elseif entriesMode == "help" then
            emptyText:SetText("No help matches your search.")
        elseif entriesMode == "quests" then
            emptyText:SetText("No quests match your search.")
        elseif entriesMode == "orders" and orderFilter then
            emptyText:SetText("Nothing here right now.\n\nClick \"All orders\" on the left to see everything.")
        elseif entriesMode == "orders" then
            emptyText:SetText("No craft orders yet.\n\nRight-click any recipe to order it from a guildmate.\nOrders for you show up here, with Accept / Crafted buttons.")
        elseif not IsInGuild() then
            emptyText:SetText("You're not in a guild yet.\n\nJoin one to share recipes with guildmates.")
        elseif not anyData then
            emptyText:SetText("No recipes shared yet.\n\nOpen your profession window to share yours.\nGuildmates with The Soggy Anvil will show up here automatically.")
        else
            emptyText:SetText("Nothing matches your search.")
        end
        emptyText:Show()
    else
        emptyText:Hide()
    end
end



-- Newer clients rebuild a spell or item tooltip when its data arrives, which wipes any lines added after
-- SetHyperlink. So our lines go in through the game's own "tooltip built" hooks, every time it's built,
-- for as long as one of our rows owns the tooltip.
local tipOwner, tipExtra, tipDone, tipInLink

-- The text of the tooltip's last line: our lines always end with a "Click: ..." hint, so this tells
-- whether they're still there.
local function LastLine(tooltip)
    local fs = _G[(tooltip:GetName() or "") .. "TextLeft" .. tooltip:NumLines()]
    return fs and fs:GetText()
end

local function OnTooltipBuilt(tooltip)
    if tooltip ~= GameTooltip or not tipExtra or tooltip:GetOwner() ~= tipOwner then return end
    if tipDone and LastLine(tooltip) == tipDone then return end -- our lines are still there
    tipExtra(tooltip)
    tipDone = LastLine(tooltip) or true
    if not tipInLink then tooltip:Show() end -- rebuilt later on: fit the new lines
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and TooltipDataProcessor.AllTypes then
    TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, OnTooltipBuilt)
else
    for _, script in ipairs({ "OnTooltipSetSpell", "OnTooltipSetItem" }) do
        if GameTooltip:HasScript(script) then GameTooltip:HookScript(script, OnTooltipBuilt) end
    end
end

-- "Who can craft this" on every item tooltip (bags, chat links, auction house...).
-- The index maps item ID and lower-case recipe name to the guildmates who know it; matching by name
-- too covers clients that can't tell what a recipe makes. Core clears it whenever data changes.
local craftIndex
function ns.ClearCraftIndex() craftIndex = nil end

local function CraftIndex()
    if craftIndex then return craftIndex end
    local idx = {}
    local function add(k, key)
        if not k then return end
        idx[k] = idx[k] or {}
        idx[k][key] = true
    end
    for _, v in ipairs(ns.VisibleChars()) do
        for _, p in pairs(v.c.profs) do
            for _, tok in ipairs(p.recipes or {}) do
                if type(tok) == "number" then
                    add(ns.RecipeProduct(tok), v.key)
                    local n = ns.SpellName(tok)
                    add(n and n:lower(), v.key)
                elseif type(tok) == "string" then
                    add(tok:lower(), v.key)
                end
            end
        end
    end
    if ns.guild then craftIndex = idx end -- before the guild is known the list is empty: don't keep it
    return idx
end

local MAX_TIP_CRAFTERS = 6
local function AddCrafters(tooltip)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end -- not the comparison tooltips
    if tooltip == GameTooltip and tipExtra and tooltip:GetOwner() == tipOwner then return end -- our rows list them already
    local ok, name, link = pcall(tooltip.GetItem, tooltip)
    if not ok or type(link) ~= "string" then return end
    local ok2, id = pcall(string.match, link, "item:(%d+)")
    local ok3, lname = pcall(string.lower, name or "")
    local idx = CraftIndex()
    local seen, keys = {}, {}
    for _, set in ipairs({ ok2 and idx[tonumber(id)] or {}, ok3 and idx[lname] or {} }) do
        for key in pairs(set) do
            if not seen[key] then seen[key] = true; keys[#keys + 1] = key end
        end
    end
    if #keys == 0 then return end
    table.sort(keys, SortCrafters)
    local names = {}
    for i = 1, math.min(#keys, MAX_TIP_CRAFTERS) do names[i] = ColoredName(keys[i]) end
    local more = #keys > MAX_TIP_CRAFTERS and ("  |c%s+%d more|r"):format(MUTED_HEX, #keys - MAX_TIP_CRAFTERS) or ""
    tooltip:AddLine("|cffffc75cGuild crafters:|r " .. table.concat(names, ", ") .. more, 1, 1, 1, true)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddCrafters)
else
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt and tt:HasScript("OnTooltipSetItem") then tt:HookScript("OnTooltipSetItem", AddCrafters) end
    end
end

-- The game's tooltip for `link` ("spell:123", "item:456") with our lines under it: extra(tooltip) adds them.
-- Without a link (or if the game doesn't know it) the tooltip is `title` plus our lines.
local function LinkTooltip(owner, link, title, extra)
    tipOwner, tipExtra, tipDone, tipInLink = owner, extra, nil, true
    local ok = link and pcall(GameTooltip.SetHyperlink, GameTooltip, link)
    if not ok then GameTooltip:SetText(title, 1, 1, 1) end
    if not tipDone then -- no hook ran: plain text, or a client without them
        extra(GameTooltip)
        tipDone = LastLine(GameTooltip) or true
    end
    tipInLink = false
    GameTooltip:Show()
end

local function RowOnEnter(self)
    if self.isHeader then
        if self.entry and self.entry.helpSection then self.hover:Show() end -- foldable: show it's clickable
        return
    end
    self.hover:Show()
    self.accent:Show()
    if self.hoverActs then SetActsShown(self, true) end
    local e = self.entry
    if not e or self.entryMode ~= mode then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if mode == "orders" then
        local o = e.o
        local id = type(o.recipe) == "number" and o.recipe or nil
        LinkTooltip(self, id and ((ns.IsMatsOrder(o) and "item:" or "spell:") .. id), ns.OrderItemName(o), function(GameTooltip)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Amount", tostring(o.qty or 1), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        GameTooltip:AddDoubleLine("Ordered by", ns.OrderName(o.from), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        GameTooltip:AddDoubleLine("Asked", ns.OrderName(o.to), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        GameTooltip:AddDoubleLine("Status", ns.OrderStatusText(o), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        if (o.price or 0) > 0 then
            GameTooltip:AddDoubleLine("Price", ns.MoneyText(o.price), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        end
        if o.by ~= "" then
            GameTooltip:AddDoubleLine("Paid", o.paid and (ns.OrderName(o.from) .. " has paid") or "Not yet",
                C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        end
        if o.placed then
            GameTooltip:AddDoubleLine("Placed", date("%Y-%m-%d %H:%M", o.placed), C.gold[1], C.gold[2], C.gold[3], 0.7, 0.7, 0.7)
        end
        if o.note and o.note ~= "" then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine('"' .. o.note .. '"', 1, 1, 1, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: whisper about this order", 0.6, 0.6, 0.6)
        end)
        return
    end
    if mode == "stock" then
        local s = e.stock
        LinkTooltip(self, "item:" .. s.id, s.name, function(GameTooltip)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("%d in the guild:"):format(s.total), C.gold[1], C.gold[2], C.gold[3])
        for _, h in ipairs(s.holders) do
            GameTooltip:AddDoubleLine("  " .. ColoredName(h.key), tostring(h.n), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: whisper someone online who has it", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Request / right-click: ask for some (it becomes an order)", 0.6, 0.6, 0.6)
        end)
        return
    elseif mode == "events" then
        local ev = e.event
        GameTooltip:SetText(ev.title, 1, 1, 1)
        GameTooltip:AddDoubleLine("When", date("%A %d %B, %H:%M", ev.when), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        GameTooltip:AddDoubleLine("Posted by", ns.OrderName(ev.from), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        local roster = ns.EventRoster(ev)
        for _, role in ipairs(ns.EVENT_ROLES) do
            local list = roster[role]
            if #list > 0 then
                local names = {}
                for j, key in ipairs(list) do names[j] = ColoredName(key) end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(("%s (%d)"):format(ns.ROLE_NAMES[role], #list), C.gold[1], C.gold[2], C.gold[3])
                GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
            end
        end
        local unattuned, raid = ns.NotAttuned(ev)
        if #unattuned > 0 then
            local names = {}
            for j, key in ipairs(unattuned) do names[j] = ColoredName(key) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(("Not attuned to %s (%d)"):format(raid.name, #unattuned), 1, 0.5, 0.25)
            GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
        end
        local consumes = ns.ConsumeCheck(raid and raid.key)
        if consumes then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Your consumables (have / suggested):", C.gold[1], C.gold[2], C.gold[3])
            for _, x in ipairs(consumes) do
                local enough = x.have >= x.need
                GameTooltip:AddDoubleLine("  " .. x.name, ("%d / %d"):format(x.have, x.need),
                    1, 1, 1, enough and 0.37 or 1, enough and 0.83 or 0.45, enough and 0.37 or 0.45)
            end
        end
        if ev.weekly then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Weekly: next week's is posted when this one starts.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: whisper the organizer", 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    elseif mode == "quests" then
        local x = e.quest
        GameTooltip:SetText(x.name, C.gold[1], C.gold[2], C.gold[3])
        GameTooltip:AddLine(ns.QUEST_PERIOD_NAMES[x.period] .. "  -  " .. (ns.QuestTimer(x)), 0.8, 0.8, 0.8)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Where", x.where, C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        GameTooltip:AddLine(x.req, 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Reward: " .. x.reward, 1, 1, 1, true)
        -- my characters, so alts' weeklies aren't forgotten
        local mine = {}
        for key in pairs(ns.DB().mine or {}) do
            local d = ns.QuestDone(x, key)
            if d ~= nil then mine[#mine + 1] = { key = key, done = d } end
        end
        if #mine > 0 then
            table.sort(mine, function(a, b) return a.key < b.key end)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Your characters:", C.gold[1], C.gold[2], C.gold[3])
            for _, m in ipairs(mine) do
                GameTooltip:AddDoubleLine("  " .. ColoredName(m.key), m.done and "|cff5fd35fdone|r" or "|cffffc75cnot done|r")
            end
            GameTooltip:AddLine("An alt shows as done once it hands the quest in.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
        return
    elseif mode == "help" then
        GameTooltip:SetText(e.help[1], C.gold[1], C.gold[2], C.gold[3])
        GameTooltip:AddLine(e.help[2], 1, 1, 1, true)
        if e.help[3] then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(e.help[3], 0.8, 0.8, 0.8, true)
        end
        if e.help[1]:sub(1, 1) == "/" then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click: put it in the chat box", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
        return
    elseif mode == "wishes" and e.gap then
        GameTooltip:SetText(e.gap, 1, 1, 1)
        GameTooltip:AddLine("A recipe raiding guilds usually want, and nobody here has shared it.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Wish: put it on the wishlist", 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    elseif mode == "wishes" then
        GameTooltip:SetText(e.wish.text, 1, 1, 1)
        GameTooltip:AddDoubleLine("Wished by", ns.OrderName(e.wish.from), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        if e.learned then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Known by:", C.gold[1], C.gold[2], C.gold[3])
            for _, key in ipairs(e.learned) do GameTooltip:AddLine("  " .. ColoredName(key)) end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: whisper " .. ns.OrderName(e.wish.from), 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    elseif mode == "bounties" then
        local b = e.bounty
        GameTooltip:SetText("Bounty: " .. b.target, 1, 0.25, 0.25)
        GameTooltip:AddDoubleLine("Posted by", ns.OrderName(b.from), C.gold[1], C.gold[2], C.gold[3], 1, 1, 1)
        if b.reward ~= "" then GameTooltip:AddLine(b.reward, 1, 1, 1, true) end
        local claims = ns.BountyClaims(b)
        if #claims > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Claimed by:", C.gold[1], C.gold[2], C.gold[3])
            for _, c in ipairs(claims) do
                GameTooltip:AddDoubleLine("  " .. ColoredName(c.char), c.how == "kill" and "kill seen by the addon" or "their word", 1, 1, 1, 0.7, 0.7, 0.7)
            end
        end
        if b.seen then GameTooltip:AddDoubleLine("You last saw them", Ago(b.seen) .. (b.seenZone ~= "" and (", " .. b.seenZone) or ""), 0.8, 0.8, 0.8, 1, 1, 1) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("You get a raid warning when they come near. Kill them and your claim is sent for you.", 0.8, 0.8, 0.8, true)
        if ns.SameChar(b.from, ns.MyKey()) and ns.BountyAmount(b) > 0 then
            GameTooltip:AddLine("Pay: fills in a mail with " .. ns.MoneyText(ns.BountyAmount(b)) .. " (Send Mail tab open); sending it closes the bounty.", 0.6, 0.6, 0.6, true)
        end
        if not ns.SameChar(b.from, ns.MyKey()) then GameTooltip:AddLine("Click: whisper " .. ns.OrderName(b.from), 0.6, 0.6, 0.6) end
        GameTooltip:Show()
        return
    end
    if mode == "recipes" then
        LinkTooltip(self, e.id and ("spell:" .. e.id), e.name, function(GameTooltip)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(InlineIcon(ProfIcon(e.prof)) .. " " .. e.prof .. " - can craft:", C.gold[1], C.gold[2], C.gold[3])
        local db = ns.DB()
        for _, key in ipairs(e.crafters) do
            local c = db.chars[key]
            local p = c and c.profs[e.prof]
            local right = p and ((p.skill or 0) .. "/" .. (p.max or 0)) or ""
            local cd = c and c.cds and c.cds[e.id or e.name]
            if cd then right = ns.CooldownText(cd) .. "   " .. right end
            local main = ns.MainOf(key)
            local alt = main and (Muted(" (alt of ") .. ColoredName(main) .. Muted(")")) or ""
            GameTooltip:AddDoubleLine("  " .. ColoredName(key) .. alt, right, 1, 1, 1, 0.7, 0.7, 0.7)
        end
        local mats = e.id and ns.RecipeMaterials and ns.RecipeMaterials(e.id, 1)
        if mats and #mats > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Materials (you have / needed):", C.gold[1], C.gold[2], C.gold[3])
            local cost, priced, missing = 0, 0, 0
            for _, m in ipairs(mats) do
                local enough = m.have >= m.need
                if not enough then missing = missing + 1 end
                if m.price then cost, priced = cost + m.price, priced + 1 end
                local right = ("%d / %d"):format(m.have, m.need)
                if m.bank > 0 then right = right .. Muted((" (%d in bank)"):format(m.bank)) end
                if m.price then right = right .. Muted("  " .. ns.MoneyText(m.price)) end
                GameTooltip:AddDoubleLine("  " .. m.name, right,
                    1, 1, 1, enough and 0.37 or 0.7, enough and 0.83 or 0.7, enough and 0.37 or 0.7)
                if not enough then
                    local holders, names = ns.StockHolders(m.id), {}
                    for j = 1, math.min(3, #holders) do names[j] = ColoredName(holders[j].key) .. Muted(" " .. holders[j].n) end
                    if #names > 0 then GameTooltip:AddLine("      " .. Muted("in guild stock: ") .. table.concat(names, Muted(", "))) end
                end
            end
            if priced > 0 then
                GameTooltip:AddDoubleLine("  Cost to craft" .. (priced < #mats and " (some prices unknown)" or ""),
                    ns.MoneyText(cost), 1, 1, 1, 1, 0.82, 0)
            end
            if missing == 0 then
                GameTooltip:AddLine("  You have all the materials", 0.37, 0.83, 0.37)
            else
                GameTooltip:AddLine(("  Missing %d of %d materials"):format(missing, #mats), 1, 0.45, 0.45)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: whisper an online crafter", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Right-click: order it", 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Shift-click: link recipe in chat", 0.6, 0.6, 0.6)
        end)
        return
    else
        GameTooltip:SetText(ColoredName(e.key))
        for _, prof in ipairs(e.profs) do
            local p = e.c.profs[prof]
            GameTooltip:AddDoubleLine(InlineIcon(ProfIcon(prof)) .. " " .. prof,
                ("%d/%d  -  %d recipes"):format(p.skill or 0, p.max or 0, #(p.recipes or {})), 1, 1, 1, 0.7, 0.7, 0.7)
        end
        if e.noData then
            GameTooltip:AddLine("Has The Soggy Anvil but hasn't shared recipes yet.", 1, 1, 1, true)
            GameTooltip:AddLine("They need to open their profession windows once.", 0.8, 0.8, 0.8, true)
        end
        local main = ns.MainOf(e.key)
        local alts = ns.AltsOf(main or e.key)
        if main or #alts > 0 then
            GameTooltip:AddLine(" ")
            if main then GameTooltip:AddLine("Alt of " .. ColoredName(main), C.gold[1], C.gold[2], C.gold[3]) end
            local names = {}
            for _, key in ipairs(alts) do if key ~= e.key then names[#names + 1] = ColoredName(key) end end
            if #names > 0 then
                GameTooltip:AddLine((main and "Other alts: " or "Alts: ") .. table.concat(names, ", "), C.gold[1], C.gold[2], C.gold[3], true)
            end
        end
        local attuned = ns.AttunedNames and ns.AttunedNames(e.c) or {}
        if #attuned > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Attuned: " .. table.concat(attuned, ", "), C.gold[1], C.gold[2], C.gold[3], true)
        end
        if e.c.cds and next(e.c.cds) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Cooldowns:", C.gold[1], C.gold[2], C.gold[3])
            for tok, at in pairs(e.c.cds) do
                local name = type(tok) == "number" and (ns.SpellName(tok) or ("Recipe #" .. tok)) or tok
                GameTooltip:AddDoubleLine("  " .. name, ns.CooldownText(at), 1, 1, 1, 0.8, 0.8, 0.8)
            end
        end
        local peer = ns.PeerOf(e.key)
        if peer then
            GameTooltip:AddLine("The Soggy Anvil v" .. peer.version, 0.6, 0.6, 0.6)
        end
        if e.c.updated then
            GameTooltip:AddLine("Last received " .. date("%Y-%m-%d %H:%M", e.c.updated), 0.6, 0.6, 0.6)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: show this member's recipes", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function RowOnLeave(self)
    tipOwner, tipExtra = nil, nil
    self.hover:Hide()
    self.accent:Hide()
    GameTooltip:Hide()
    -- moving onto the row's own button also "leaves" the row: keep the button then
    if self.hoverActs and not self:IsMouseOver() then SetActsShown(self, false) end
end

local function RowOnClick(self, button)
    local e = self.entry
    if e and e.helpSection and self.entryMode == mode then
        if (searchBox:GetText() or ""):match("%S") then return end -- while searching every section stays open
        helpCollapsed[e.helpSection] = not helpCollapsed[e.helpSection] or nil
        ns.RefreshUI()
        return
    end
    if not e or e.header or self.entryMode ~= mode or mode == "quests" then return end
    if mode == "stock" then
        if button == "RightButton" then
            if OthersHold(e.stock) then ns.OpenStockRequest(e)
            else ns.Print("Only your own characters have " .. e.stock.name .. ".") end
            return
        end
        for _, h in ipairs(e.stock.holders) do
            if not ns.IsMine(h.key) and ns.IsOnline(h.key) then
                local link = ns.ItemLink and ns.ItemLink(e.stock.id) or e.stock.name
                OpenWhisper(h.key, "Hi! Could you spare some " .. link .. "? ")
                return
            end
        end
        ns.Print("Nobody who has " .. e.stock.name .. " is online right now - Request it instead.")
        return
    elseif mode == "events" then
        if not ns.SameChar(e.event.from, ns.MyKey()) then OpenWhisper(e.event.from, ("About %s: "):format(e.event.title)) end
        return
    elseif mode == "help" then
        -- commands go into the chat box, up to the first <placeholder>, for the player to finish and send
        local cmd = e.help[1]
        if cmd:sub(1, 1) ~= "/" then return end
        cmd = cmd:match("^([^<]*)")
        local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
        if open then open(cmd) end
        return
    elseif mode == "bounties" then
        if not ns.SameChar(e.bounty.from, ns.MyKey()) then OpenWhisper(e.bounty.from, ("About the bounty on %s: "):format(e.bounty.target)) end
        return
    elseif mode == "wishes" then
        if e.wish and not ns.SameChar(e.wish.from, ns.MyKey()) then OpenWhisper(e.wish.from, ("About %s: "):format(e.wish.text)) end
        return
    end
    if mode == "orders" then
        local o = e.o
        local me = ns.MyKey()
        local other = ns.SameChar(o.from, me) and ((o.by ~= "" and o.by) or o.to) or o.from
        if not other or other == "" then
            ns.Print("Nobody has taken this order yet.")
            return
        end
        local id = type(o.recipe) == "number" and o.recipe or nil
        local function whisper(link)
            OpenWhisper(other, ("About the order for %dx %s: "):format(o.qty or 1, link or ns.OrderItemName(o)))
        end
        if id and ns.IsMatsOrder(o) then whisper(ns.ItemLink and ns.ItemLink(id))
        elseif id then ns.CraftLink(id, ns.OrderItemName(o), whisper) else whisper() end
        return
    end
    if mode == "recipes" and button == "RightButton" then
        if ns.OpenOrderDialog then ns.OpenOrderDialog(e) end
        return
    end
    if mode == "recipes" then
        if IsShiftKeyDown() then
            if e.id then ns.CraftLink(e.id, e.name, InsertLink) else InsertLink(e.name) end
            return
        end
        for _, key in ipairs(e.crafters) do
            if key ~= ns.MyKey() and ns.IsOnline(key) then
                local function whisper(link)
                    OpenWhisper(key, "Hi! Could you craft " .. (link or e.name) .. " for me? ")
                end
                if e.id then ns.CraftLink(e.id, e.name, whisper) else whisper(e.name) end
                return
            end
        end
        ns.Print("Nobody who knows " .. e.name .. " is online right now.")
    else
        if e.noData then
            ns.Print(ShortName(e.key) .. " has The Soggy Anvil but hasn't shared any recipes yet. "
                .. "They need to open each profession window once.")
            return
        end
        ns.ShowMember(e.key)
    end
end

-- Recipes view, only this member's recipes (all professions).
function ns.ShowMember(key)
    if not frame then return end
    memberFilter = key
    mode = "recipes"
    profFilter = nil
    ResetScroll()
    searchBox:SetText("")
    searchBox:ClearFocus()
    ns.RefreshUI()
end

local function ClearMember()
    if not memberFilter then return end
    memberFilter = nil
    ResetScroll()
    ns.RefreshUI()
end

---------------------------------------------------------------------------
-- Sidebar
---------------------------------------------------------------------------
local NAV_H = 24
local LIST_H = 20 -- the professions / order sections list is tighter, so more fit
local profOffset = 0 -- that list scrolls with the mouse wheel when it doesn't fit
local function NavButton(parent, icon, label, h)
    h = h or NAV_H
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SIDEBAR_W - 16, h)
    local sel, hov = C.selected, C.hover
    b.sel = GradTex(b, "BACKGROUND", "HORIZONTAL", { sel[1], sel[2], sel[3], sel[4] * 1.8 }, { sel[1], sel[2], sel[3], 0 })
    b.sel:SetAllPoints(); b.sel:Hide()
    b.hov = GradTex(b, "BACKGROUND", "HORIZONTAL", { hov[1], hov[2], hov[3], hov[4] * 1.5 }, { hov[1], hov[2], hov[3], 0 }, 1)
    b.hov:SetAllPoints(); b.hov:Hide()
    b.bar = Tex(b, "ARTWORK", { C.gold[1], C.gold[2], C.gold[3], 1 })
    b.bar:SetPoint("TOPLEFT", 0, -3); b.bar:SetPoint("BOTTOMLEFT", 0, 3); b.bar:SetWidth(3); b.bar:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(h - 6, h - 6)
    b.icon:SetPoint("LEFT", 10, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon:SetTexture(icon)
    b.label = Text(b, 12, C.text)
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    b.label:SetPoint("RIGHT", -30, 0)
    b.label:SetText(label)
    b.count = Text(b, 10, C.muted, "RIGHT")
    b.count:SetPoint("RIGHT", -8, 0)
    b:SetScript("OnEnter", function(self) self.hov:Show() end)
    b:SetScript("OnLeave", function(self) self.hov:Hide() end)
    function b:SetSelected(on)
        self.sel:SetShown(on)
        self.bar:SetShown(on)
        if on then
            self.label:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
            self.icon:SetDesaturated(false)
            self.icon:SetAlpha(1)
        else
            self.label:SetTextColor(C.text[1], C.text[2], C.text[3])
            self.icon:SetAlpha(0.85)
        end
    end
    return b
end

local function SectionLabel(parent, text)
    local fs = Text(parent, 10, C.goldDim)
    fs:SetText(text)
    local line = Tex(parent, "ARTWORK", { C.border[1], C.border[2], C.border[3], 0.5 })
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 6, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -10, 0)
    fs.line = line -- hide it along with the label
    return fs
end

local sidebar, profLabel, profMore
local function UpdateSidebar()
    for key, b in pairs(navButtons) do b:SetSelected(mode == key) end
    local waiting = ns.OrdersWaiting and ns.OrdersWaiting() or 0
    navButtons.orders.count:SetText(waiting > 0 and ("|cffff7f3f" .. waiting .. "|r") or "")

    local items
    local noList = mode == "stock" or mode == "events" or mode == "wishes" or mode == "bounties" or mode == "help" or mode == "quests" or mode == "notes"
    profLabel:SetShown(not noList)
    profLabel.line:SetShown(not noList)
    if noList then
        items = {}
    elseif mode == "orders" then
        profLabel:SetText("ORDERS")
        local total = 0
        items = {}
        for _, sec in ipairs(ns.OrderSections and ns.OrderSections() or {}) do
            local n = #sec.orders
            total = total + n
            local count = n > 0 and tostring(n) or ""
            if sec.key == "action" and n > 0 then count = "|cffff7f3f" .. n .. "|r" end
            items[#items + 1] = { section = sec.key, label = sec.short or sec.title, icon = SECTION_ICONS[sec.key], count = count }
        end
        table.insert(items, 1, { section = nil, label = "All orders", icon = "Interface\\Icons\\INV_Misc_Note_01", count = total > 0 and tostring(total) or "" })
    else
        profLabel:SetText("PROFESSIONS")
        local list, counts = ProfessionCounts()
        if profFilter and not counts[profFilter] then profFilter = nil end
        items = { { prof = nil, label = "All professions", icon = "Interface\\Icons\\INV_Misc_Note_01" } }
        for _, prof in ipairs(list) do
            items[#items + 1] = { prof = prof, label = prof, icon = ProfIcon(prof), count = counts[prof] }
        end
    end

    -- as many rows as fit under the label; the rest scroll (mouse wheel over the sidebar)
    local room = (profLabel:GetBottom() or 0) - (sidebar:GetBottom() or 0) - 22
    local maxButtons = room > 0 and math.floor(room / LIST_H) or 10
    profOffset = math.max(0, math.min(profOffset, #items - maxButtons))
    for i = 1, math.max(maxButtons, #profButtons) do
        local item = i <= maxButtons and items[i + profOffset]
        local b = profButtons[i]
        if item then
            if not b then
                b = NavButton(sidebar, DEFAULT_ICON, "", LIST_H)
                b:SetPoint("TOPLEFT", profLabel, "BOTTOMLEFT", -2, -6 - (i - 1) * LIST_H)
                b:SetScript("OnClick", function(self)
                    if mode == "orders" then orderFilter = self.section else profFilter = self.prof end
                    ResetScroll()
                    ns.RefreshUI()
                end)
                profButtons[i] = b
            end
            b.prof, b.section = item.prof, item.section
            b.icon:SetTexture(item.icon)
            b.label:SetText(item.label)
            b.count:SetText(item.count and tostring(item.count) or "")
            if mode == "orders" then b:SetSelected(orderFilter == item.section) else b:SetSelected(profFilter == item.prof) end
            b:Show()
        elseif b then
            b:Hide()
        end
    end
    local above, below = profOffset, math.max(0, #items - profOffset - maxButtons)
    profMore:SetText(below > 0 and Muted(("+%d more - scroll down"):format(below))
        or above > 0 and Muted(("+%d more - scroll up"):format(above)) or "")
    profMore:ClearAllPoints()
    profMore:SetPoint("TOPLEFT", profLabel, "BOTTOMLEFT", 8, -10 - math.min(#items, maxButtons) * LIST_H)

    -- the same count as the Recipes list: each recipe once, however many people know it
    local chars = ns.VisibleChars()
    local seen, recipes = {}, 0
    for _, v in ipairs(chars) do
        for prof, p in pairs(v.c.profs) do
            for _, tok in ipairs(p.recipes or {}) do
                local k = prof .. "\1" .. ns.TokenKey(tok)
                if not seen[k] then seen[k] = true; recipes = recipes + 1 end
            end
        end
    end
    local peers = #ns.ActivePeers()
    subtitle:SetText((ns.guild and ("<" .. ns.guild .. ">") or "No guild")
        .. ("   |c%s%d members sharing  -  %d recipes  -  %d other%s online with the addon|r"):format(
            MUTED_HEX, #chars, recipes, peers, peers == 1 and "" or "s"))
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local function CreateUI()
    frame = CreateFrame("Frame", "SoggyAnvilFrame", UIParent)
    local saved = ns.DB() and ns.DB().ui
    frame:SetSize(saved and saved.w or W, saved and saved.h or H)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:Hide()
    tinsert(UISpecialFrames, "SoggyAnvilFrame")

    Panel(frame)

    -- header
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() frame:StartMoving() end)
    header:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
    GradTex(header, "BACKGROUND", "VERTICAL", C.header, C.headerTop):SetAllPoints()
    local glow = GradTex(header, "BORDER", "VERTICAL", { C.gold[1], C.gold[2], C.gold[3], 0 }, { C.gold[1], C.gold[2], C.gold[3], 0.07 })
    glow:SetPoint("TOPLEFT"); glow:SetPoint("TOPRIGHT"); glow:SetHeight(HEADER_H / 2)
    local base = Tex(header, "ARTWORK", { C.border[1], C.border[2], C.border[3], 0.45 })
    base:SetPoint("BOTTOMLEFT"); base:SetPoint("BOTTOMRIGHT"); base:SetHeight(1)
    FadeLine(header, C.gold, 0.9, "OVERLAY"):Place(0, 0, 0) -- bright in the middle, over the dim base line

    local logo = IconBox(header, 34)
    logo:SetPoint("LEFT", 12, 0)
    logo.icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
    logo:SetBorderColor(C.gold[1], C.gold[2], C.gold[3], 0.8)

    local title = Text(header, 19, C.gold)
    title:SetShadowOffset(1, -2)
    title:SetShadowColor(0, 0, 0, 1)
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -1)
    title:SetText("The Soggy Anvil")

    subtitle = Text(header, 11, C.muted)
    subtitle:SetPoint("BOTTOMLEFT", logo, "BOTTOMRIGHT", 10, 1)

    local close = CreateFrame("Button", nil, header)
    close:SetSize(26, 26)
    close:SetPoint("RIGHT", -12, 0)
    close.bg = Tex(close, "BACKGROUND", { 0, 0, 0, 0 }); close.bg:SetAllPoints()
    close.x = Text(close, 16, C.muted, "CENTER"); close.x:SetPoint("CENTER", 1, 0); close.x:SetText("X")
    close:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.6, 0.12, 0.08, 0.6); self.x:SetTextColor(1, 1, 1) end)
    close:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0, 0, 0, 0); self.x:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end)
    close:SetScript("OnClick", function() frame:Hide() end)

    local sync = FlatButton(header, 84, 26, "Sync")
    sync:SetPoint("RIGHT", close, "LEFT", -10, 0)
    sync:SetScript("OnClick", function()
        ns.Sync()
        ns.Print("Asking guild for updates...")
    end)
    sync:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Sync with guild")
        GameTooltip:AddLine("Asks online guildmates for their latest recipes.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    sync:HookScript("OnLeave", GameTooltip_Hide)

    -- sidebar
    sidebar = CreateFrame("Frame", nil, frame)
    sidebar:SetPoint("TOPLEFT", 1, -(HEADER_H + 1))
    sidebar:SetPoint("BOTTOMLEFT", 1, 1)
    sidebar:SetWidth(SIDEBAR_W)
    GradTex(sidebar, "BACKGROUND", "VERTICAL", C.sidebarEnd, C.sidebar):SetAllPoints()
    local sep = Tex(sidebar, "ARTWORK", { C.border[1], C.border[2], C.border[3], 0.6 })
    sep:SetPoint("TOPRIGHT"); sep:SetPoint("BOTTOMRIGHT"); sep:SetWidth(1)

    local viewLabel = SectionLabel(sidebar, "VIEW")
    viewLabel:SetPoint("TOPLEFT", 12, -14)

    navButtons.recipes = NavButton(sidebar, "Interface\\Icons\\INV_Misc_Book_09", "Recipes")
    navButtons.recipes:SetPoint("TOPLEFT", viewLabel, "BOTTOMLEFT", -2, -6)
    navButtons.recipes:SetScript("OnClick", function() mode = "recipes"; memberFilter = nil; ResetScroll(); ns.RefreshUI() end)

    navButtons.members = NavButton(sidebar, "Interface\\Icons\\INV_Misc_Head_Human_01", "Members")
    navButtons.members:SetPoint("TOPLEFT", navButtons.recipes, "BOTTOMLEFT", 0, 0)
    navButtons.members:SetScript("OnClick", function() mode = "members"; memberFilter = nil; ResetScroll(); ns.RefreshUI() end)

    local last = navButtons.members
    for _, v in ipairs({
        { "orders", "Interface\\Icons\\INV_Letter_15", "Orders" },
        { "stock", "Interface\\Icons\\INV_Misc_Bag_10", "Stock" },
        { "events", "Interface\\Icons\\INV_Misc_Note_06", "Events" },
        { "wishes", "Interface\\Icons\\INV_Misc_Book_11", "Wishlist" },
        { "bounties", "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", "Bounties" },
        { "quests", "Interface\\Icons\\INV_Misc_Note_02", "Quests" },
        { "notes", "Interface\\Icons\\INV_Scroll_02", "Notes" },
        { "help", "Interface\\Icons\\INV_Misc_QuestionMark", "Help" },
    }) do
        local key = v[1]
        local b = NavButton(sidebar, v[2], v[3])
        b:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, 0)
        b:SetScript("OnClick", function() mode = key; memberFilter = nil; ResetScroll(); ns.RefreshUI() end)
        navButtons[key] = b
        last = b
    end

    profLabel = SectionLabel(sidebar, "PROFESSIONS")
    profLabel:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 2, -14)
    profMore = Text(sidebar, 10, C.muted)
    sidebar:EnableMouseWheel(true)
    sidebar:SetScript("OnMouseWheel", function(_, delta)
        profOffset = math.max(0, profOffset - delta)
        UpdateSidebar() -- clamps the offset to the list
    end)

    -- content: search + online toggle
    local contentLeft = SIDEBAR_W + 16

    searchBox = CreateFrame("EditBox", nil, frame)
    searchBox:SetSize(320, 28)
    searchBox:SetPoint("TOPLEFT", contentLeft, -(HEADER_H + 14))
    searchBox:SetAutoFocus(false)
    searchBox:SetFont(FONT, 12, "")
    searchBox:SetTextColor(C.text[1], C.text[2], C.text[3])
    searchBox:SetTextInsets(28, 8, 0, 0)
    Tex(searchBox, "BACKGROUND", C.input):SetAllPoints()
    local shade = GradTex(searchBox, "BACKGROUND", "VERTICAL", { 0, 0, 0, 0 }, { 0, 0, 0, 0.35 }, 1)
    shade:SetPoint("TOPLEFT", 1, -1); shade:SetPoint("TOPRIGHT", -1, -1); shade:SetHeight(8)
    Border(searchBox, C.border)
    local mag = searchBox:CreateTexture(nil, "OVERLAY")
    mag:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    mag:SetSize(14, 14)
    mag:SetPoint("LEFT", 9, -1)
    mag:SetVertexColor(C.goldDim[1], C.goldDim[2], C.goldDim[3])
    placeholder = Text(searchBox, 12, { 0.42, 0.38, 0.32 })
    placeholder:SetPoint("LEFT", 28, 0)
    placeholder:SetText("Search recipes, members, professions...")
    searchBox:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        placeholder:SetShown(text == "")
        if text == lastQuery then return end -- the game re-reporting the same text: keep the scroll position
        lastQuery = text
        ResetScroll()
        ns.Debounce("search", 0.15, ns.RefreshUI)
    end)
    memberChip = CreateFrame("Button", nil, searchBox)
    memberChip:SetHeight(20)
    memberChip:SetPoint("LEFT", 26, 0)
    Tex(memberChip, "BACKGROUND", C.selected):SetAllPoints()
    Border(memberChip, C.gold)
    memberChip.label = Text(memberChip, 11, C.gold)
    memberChip.label:SetPoint("LEFT", 7, 0)
    memberChip.x = Text(memberChip, 11, C.muted)
    memberChip.x:SetPoint("RIGHT", -6, 0)
    memberChip.x:SetText("x")
    memberChip:SetScript("OnClick", ClearMember)
    memberChip:SetScript("OnEnter", function(self)
        self.x:SetTextColor(1, 0.4, 0.4)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Showing only this member's recipes")
        GameTooltip:AddLine("Click to show everyone again", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    memberChip:SetScript("OnLeave", function(self)
        self.x:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        GameTooltip:Hide()
    end)
    memberChip:Hide()
    searchBox:HookScript("OnKeyDown", function(self, key)
        -- Backspace in an empty search box removes the member tag
        if key == "BACKSPACE" and memberFilter and self:GetText() == "" then ClearMember() end
    end)

    searchBox:SetScript("OnEditFocusGained", function(self) self:SetBorderColor(C.gold[1], C.gold[2], C.gold[3]) end)
    searchBox:SetScript("OnEditFocusLost", function(self) self:SetBorderColor(C.border[1], C.border[2], C.border[3]) end)
    searchBox:SetScript("OnEscapePressed", searchBox.ClearFocus)
    searchBox:SetScript("OnEnterPressed", searchBox.ClearFocus)

    onlineToggle = CreateFrame("Button", nil, frame)
    onlineToggle:SetSize(110, 28)
    onlineToggle:SetPoint("LEFT", searchBox, "RIGHT", 14, 0)
    local box = CreateFrame("Frame", nil, onlineToggle)
    box:SetSize(16, 16)
    box:SetPoint("LEFT")
    Tex(box, "BACKGROUND", C.input):SetAllPoints()
    Border(box, C.border)
    local tick = Tex(box, "ARTWORK", { C.gold[1], C.gold[2], C.gold[3], 1 })
    tick:SetPoint("TOPLEFT", 4, -4); tick:SetPoint("BOTTOMRIGHT", -4, 4)
    tick:Hide()
    local tlabel = Text(onlineToggle, 12, C.text)
    tlabel:SetPoint("LEFT", box, "RIGHT", 8, 0)
    tlabel:SetText("Online only")
    onlineToggle:SetScript("OnClick", function()
        onlineOnly = not onlineOnly
        tick:SetShown(onlineOnly)
        ResetScroll()
        ns.RefreshUI()
    end)
    onlineToggle:SetScript("OnEnter", function() box:SetBorderColor(C.gold[1], C.gold[2], C.gold[3]) end)
    onlineToggle:SetScript("OnLeave", function() box:SetBorderColor(C.border[1], C.border[2], C.border[3]) end)

    countText = Text(frame, 11, C.muted, "RIGHT")
    countText:SetPoint("RIGHT", frame, "TOPRIGHT", -20, -(HEADER_H + 28))

    -- list
    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", contentLeft, -LIST_TOP)
    list:SetPoint("TOPRIGHT", -24, -LIST_TOP)
    list:SetHeight(ROWS * ROW_H) -- (Relayout sets it from the window height)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        UpdateRows()
    end)

    for i = 1, MAX_ROWS do
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        row.stripe = Tex(row, "BACKGROUND", C.rowAlt); row.stripe:SetAllPoints()
        local hov = C.hover
        row.hover = GradTex(row, "BACKGROUND", "HORIZONTAL", { hov[1], hov[2], hov[3], hov[4] * 1.6 }, { hov[1], hov[2], hov[3], hov[4] * 0.3 }, 1)
        row.hover:SetAllPoints(); row.hover:Hide()
        row.accent = Tex(row, "ARTWORK", { C.gold[1], C.gold[2], C.gold[3], 0.9 })
        row.accent:SetPoint("TOPLEFT", 0, -2); row.accent:SetPoint("BOTTOMLEFT", 0, 2); row.accent:SetWidth(2); row.accent:Hide()
        -- the gold underline of a section title in the list (shown only on those rows)
        row.headLine = GradTex(row, "ARTWORK", "HORIZONTAL", { C.gold[1], C.gold[2], C.gold[3], 0.5 }, { C.gold[1], C.gold[2], C.gold[3], 0 })
        row.headLine:SetPoint("BOTTOMLEFT", 4, 3); row.headLine:SetPoint("BOTTOMRIGHT", -4, 3); row.headLine:SetHeight(1)
        row.headLine:Hide()

        row.icon = IconBox(row, 22)
        row.icon:SetPoint("LEFT", 8, 0)

        row.name = Text(row, 13, C.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.name:SetWidth(210)

        row.sub = Text(row, 10, C.muted)
        row.sub:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
        row.sub:SetWidth(110)

        row.right = Text(row, 12, C.text, "RIGHT")
        row.right:SetPoint("LEFT", row.sub, "RIGHT", 8, 0)
        row.right:SetPoint("RIGHT", -10, 0)

        -- order progress: small bars under the status word (Orders view only)
        row.pips = {}
        for k = 1, PIPS do
            local pip = row:CreateTexture(nil, "ARTWORK")
            pip:SetSize(12, 3)
            pip:SetPoint("TOPLEFT", row.sub, "BOTTOMLEFT", (k - 1) * 15, -3)
            pip:Hide()
            row.pips[k] = pip
        end

        -- row buttons (Accept / Crafted / Tank / ...): each carries what it does in btn.run
        row.acts = {}
        for k = 1, 5 do -- an organizer's weekly event needs 5: Tank, Heal, DPS, Cancel, Stop weekly
            local b = FlatButton(row, 58, 20, "")
            b.label:SetFont(FONT, 11, "")
            b:HookScript("OnClick", function(btn) if btn.run then btn.run() end end)
            b:HookScript("OnLeave", function()
                if row.hoverActs and not row:IsMouseOver() then SetActsShown(row, false) end
            end)
            b:Hide()
            row.acts[k] = b
        end

        row:SetScript("OnEnter", RowOnEnter)
        row:SetScript("OnLeave", RowOnLeave)
        row:SetScript("OnClick", RowOnClick)
        rows[i] = row
    end

    emptyText = Text(list, 13, C.muted, "CENTER")
    emptyText:SetWordWrap(true)
    emptyText:SetSpacing(4)
    emptyText:SetPoint("CENTER", 0, 20)
    emptyText:SetWidth(420)

    -- slim scrollbar
    slider = CreateFrame("Slider", nil, frame)
    slider:SetOrientation("VERTICAL")
    slider:SetWidth(6)
    slider:SetPoint("TOPLEFT", list, "TOPRIGHT", 9, 0)
    slider:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 9, 0)
    slider:SetValueStep(1)
    local track = Tex(slider, "BACKGROUND", { 0, 0, 0, 0.35 })
    track:SetPoint("TOP"); track:SetPoint("BOTTOM"); track:SetWidth(2)
    local thumb = slider:CreateTexture(nil, "ARTWORK")
    Gradient(thumb, "HORIZONTAL", { C.goldDim[1], C.goldDim[2], C.goldDim[3], 0.75 }, { C.gold[1], C.gold[2], C.gold[3], 0.9 })
    thumb:SetSize(6, 40)
    slider:SetThumbTexture(thumb)
    slider:SetScript("OnValueChanged", function(_, value)
        if updatingSlider then return end
        offset = math.floor(value + 0.5)
        UpdateRows()
    end)
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3; UpdateRows() end)

    -- Notes tab: a plain notepad over the search box and list, saved in SoggyAnvilDB.notes
    -- (this account, every character). Kept on this computer, never sent to the guild.
    frame.list = list
    notePad = CreateFrame("Frame", nil, frame)
    notePad:SetPoint("TOPLEFT", contentLeft, -(LIST_TOP - 6)) -- the Edit/Read button sits above it, in the search box's place
    notePad:SetPoint("BOTTOMRIGHT", -16, FOOTER_H + 6)
    Tex(notePad, "BACKGROUND", C.paper):SetAllPoints()
    Border(notePad, C.border)
    notePad:EnableMouse(true)
    notePad:Hide()
    -- readability: 14 pt text with room between lines, generous margins, and lines no wider than
    -- about 80 characters however wide the window gets (longer lines are hard to follow)
    local TEXT_MAX_W, PAD = 720, 18
    local sf = CreateFrame("ScrollFrame", nil, notePad, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", PAD, -PAD + 2)
    sf:SetPoint("BOTTOMRIGHT", -30, PAD - 6)
    sf.scrollBarHideable = true -- Blizzard's template hides the bar while everything fits
    if sf.ScrollBar then sf.ScrollBar:Hide() end -- until there is something to scroll
    local edit = CreateFrame("EditBox", nil, sf)
    notePad.edit = edit
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetFont(FONT, 14, "")
    edit:SetSpacing(3)
    edit:SetTextColor(C.text[1], C.text[2], C.text[3])
    edit:SetSize(400, 20)
    sf:SetScrollChild(edit)
    sf:SetScript("OnSizeChanged", function(_, w) edit:SetWidth(math.min(w, TEXT_MAX_W)) end) -- word wrap follows the window

    -- Read view: the note's markdown shown as a page (Notes.lua turns it into SimpleHTML)
    local rsf = CreateFrame("ScrollFrame", nil, notePad, "UIPanelScrollFrameTemplate")
    rsf:SetPoint("TOPLEFT", PAD, -PAD + 2)
    rsf:SetPoint("BOTTOMRIGHT", -30, PAD - 6)
    rsf.scrollBarHideable = true
    if rsf.ScrollBar then rsf.ScrollBar:Hide() end -- until there is something to scroll
    rsf:Hide()
    local html = CreateFrame("SimpleHTML", nil, rsf)
    html:SetSize(400, 20)
    rsf:SetScrollChild(html)
    -- a clear size step between heading levels; h3 a softer gold so the levels read apart
    for tag, size in pairs({ h1 = 24, h2 = 19, h3 = 16, p = 14 }) do
        html:SetFont(tag, FONT, size, "")
        local c = (tag == "p" and C.text) or (tag == "h3" and C.goldDim) or C.gold
        html:SetTextColor(tag, c[1], c[2], c[3])
        pcall(html.SetSpacing, html, tag, 3) -- room between wrapped lines, where the client allows it
    end
    if html.SetHyperlinkFormat then html:SetHyperlinkFormat("|H%s|h%s|h") end -- no [brackets] around links
    if html.SetHyperlinksEnabled then html:SetHyperlinksEnabled(true) end

    local function Reading() return ns.DB() and ns.DB().notesRead end
    local function Render()
        local text = ns.DB() and ns.DB().notes or ""
        local w = math.min(rsf:GetWidth(), TEXT_MAX_W)
        html:SetWidth(w)
        if text:match("^%s*$") then
            html:SetText("<html><body><p>|cff9a917fNothing here yet. Click Edit and write in markdown: "
                .. "# Heading, - list, - [ ] task, **bold**, *italic*, `code`, &gt; quote, ---|r</p></body></html>")
        else
            html:SetText(ns.MarkdownToHTML(text, w))
        end
        -- the page is as tall as its text, so the scroll frame knows how far it goes
        local h = html.GetContentHeight and html:GetContentHeight()
        if not h or h <= 0 then
            local top, low = html:GetTop(), nil
            for _, r in ipairs({ html:GetRegions() }) do
                local b = r:GetBottom()
                if b and (not low or b < low) then low = b end
            end
            h = (top and low) and (top - low) or 0
        end
        html:SetHeight(math.max(20, h + 10))
    end
    rsf:SetScript("OnSizeChanged", function() if rsf:IsShown() then Render() end end)
    html:SetScript("OnHyperlinkClick", function(_, link, text, button)
        local n = tonumber(link:match("^task:(%d+)$"))
        if n then
            if ns.DB() then ns.DB().notes = ns.ToggleTask(ns.DB().notes, n) end
            Render()
        else
            SetItemRef(link, text, button) -- an item link pasted into the note
        end
    end)
    html:SetScript("OnHyperlinkEnter", function(self, link)
        if not link:match("^item:") then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    end)
    html:SetScript("OnHyperlinkLeave", GameTooltip_Hide)

    -- one button switches between writing and reading, like Obsidian's (Ctrl+E too, while writing)
    local viewBtn = FlatButton(notePad, 96, 28, "")
    viewBtn:SetPoint("BOTTOMLEFT", notePad, "TOPLEFT", 0, 6)
    local viewHint = Text(notePad, 11, C.muted)
    viewHint:SetPoint("LEFT", viewBtn, "RIGHT", 12, 0)
    local function SetReading(on, focus)
        if ns.DB() then ns.DB().notesRead = on or nil end
        sf:SetShown(not on)
        rsf:SetShown(on)
        viewBtn.label:SetText(on and "Edit" or "Read view")
        viewHint:SetText(on and "Click a checkbox to tick it   -   Hover an item link for its tooltip"
            or "Write in markdown: # heading, - list, - [ ] task, **bold**, `code`, > quote")
        if on then
            edit:ClearFocus()
            Render()
        else
            edit:SetText(ns.DB() and ns.DB().notes or "")
            if focus then edit:SetFocus() end
        end
        ns.UpdateStatus()
    end
    viewBtn:SetScript("OnClick", function() SetReading(not Reading(), true) end)
    edit:SetScript("OnKeyDown", function(_, key)
        if key == "E" and IsControlKeyDown() then SetReading(true) end
    end)

    -- clicking the empty space under the text puts the cursor at the end, like Notepad
    notePad:SetScript("OnMouseDown", function()
        if Reading() then return end
        edit:SetFocus()
        edit:SetCursorPosition(#(edit:GetText() or ""))
    end)
    notePad:SetScript("OnShow", function() SetReading(Reading()) end)
    notePad:SetScript("OnHide", function() edit:ClearFocus() end) -- or it keeps the keyboard while hidden
    edit:SetScript("OnEditFocusGained", function() notePad:SetBorderColor(C.gold[1], C.gold[2], C.gold[3]) end)
    edit:SetScript("OnEditFocusLost", function() notePad:SetBorderColor(C.border[1], C.border[2], C.border[3]) end)
    edit:SetScript("OnEscapePressed", edit.ClearFocus)
    edit:SetScript("OnTabPressed", function(self) self:Insert("    ") end)
    edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and ns.DB() then ns.DB().notes = self:GetText() end
        if ScrollingEdit_OnTextChanged then ScrollingEdit_OnTextChanged(self, sf) end
        ns.UpdateStatus()
    end)
    -- keep the cursor in view while typing (Blizzard's helpers from UIPanelTemplates)
    edit:SetScript("OnCursorChanged", function(self, ...)
        if ScrollingEdit_OnCursorChanged then ScrollingEdit_OnCursorChanged(self, ...) end
        ns.UpdateStatus()
    end)
    edit:SetScript("OnUpdate", function(self, elapsed)
        if ScrollingEdit_OnUpdate then ScrollingEdit_OnUpdate(self, elapsed, sf) end
    end)

    -- resizing: as many rows as fit the height; rows stretch with the width
    local function Relayout()
        ROWS = math.max(1, math.min(MAX_ROWS, math.floor((frame:GetHeight() - LIST_TOP - FOOTER_H) / ROW_H)))
        list:SetHeight(ROWS * ROW_H)
        for i = ROWS + 1, MAX_ROWS do rows[i]:Hide() end
    end
    local maxH = LIST_TOP + FOOTER_H + MAX_ROWS * ROW_H
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H, 2000, maxH)
    else
        frame:SetMinResize(MIN_W, MIN_H)
        frame:SetMaxResize(2000, maxH)
    end
    frame:SetScript("OnSizeChanged", function()
        Relayout()
        UpdateRows()
        ns.Debounce("uiresize", 0.15, ns.RefreshUI) -- the sidebar and the rest, once dragging settles
    end)
    Relayout()

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(frame:GetFrameLevel() + 10)
    -- six gold dots in a corner triangle (drawn, not a game texture: those differ between clients)
    local dots = {}
    for _, d in ipairs({ { 0, 0 }, { 4, 0 }, { 8, 0 }, { 0, 4 }, { 4, 4 }, { 0, 8 } }) do
        local t = grip:CreateTexture(nil, "OVERLAY")
        t:SetSize(2, 2)
        t:SetPoint("BOTTOMRIGHT", -2 - d[1], 2 + d[2])
        t:SetColorTexture(C.goldDim[1], C.goldDim[2], C.goldDim[3], 1)
        t:SetAlpha(0.7)
        dots[#dots + 1] = t
    end
    local function Glow(on) for _, t in ipairs(dots) do t:SetAlpha(on and 1 or 0.7) end end
    grip:SetScript("OnEnter", function(self)
        Glow(true)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drag to resize", 1, 1, 1)
        GameTooltip:AddLine("Double-click: default size", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() Glow(false); GameTooltip:Hide() end)
    grip:SetScript("OnMouseDown", function() GameTooltip:Hide(); frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        local w, h = frame:GetSize()
        if ns.DB() then ns.DB().ui = { w = math.floor(w + 0.5), h = math.floor(h + 0.5) } end
    end)
    grip:SetScript("OnDoubleClick", function() frame:SetSize(W, H); if ns.DB() then ns.DB().ui = nil end end)

    -- footer
    FadeLine(frame, C.border, 0.7):Place(contentLeft, 30, -16)

    versionText = Text(frame, 10, C.muted, "RIGHT")
    versionText:SetPoint("BOTTOMRIGHT", -22, 11) -- (clear of the resize grip)

    statusText = Text(frame, 10, C.muted)
    statusText:SetPoint("BOTTOMLEFT", contentLeft, 11)
    statusText:SetPoint("BOTTOMRIGHT", versionText, "BOTTOMLEFT", -12, 0)

    frame:SetScript("OnShow", function()
        ns.RequestRoster()
        ns.RefreshUI()
    end)

    C_Timer.NewTicker(2, function() if frame:IsShown() then ns.UpdateStatus() end end)
    -- keep the cooldown timers on recipe rows counting down
    C_Timer.NewTicker(60, function() if frame:IsShown() and (entriesMode == "recipes" or entriesMode == "quests") then UpdateRows() end end)
end

function ns.UpdateStatus()
    if not statusText then return end
    local newer = ns.NewerVersion()
    versionText:SetText("v" .. ns.VERSION .. (newer and ("  |cffffc75cv" .. newer .. " available|r") or ""))
    if mode == "notes" and notePad then
        -- Notepad's status bar: where the cursor is, and how long the note is
        local text = notePad.edit:GetText() or ""
        local before = text:sub(1, notePad.edit:GetCursorPosition())
        local _, breaks = before:gsub("\n", "")
        local len = strlenutf8 or string.len
        if ns.DB() and ns.DB().notesRead then
            statusText:SetText(("Read view   -   %d characters   -   Click Edit to change the note"):format(len(text)))
        else
            statusText:SetText(("Ln %d, Col %d   -   %d characters   -   Saved as you type   -   Ctrl+E: Read view")
                :format(breaks + 1, len(before:match("[^\n]*$")) + 1, len(text)))
        end
        return
    end
    local q = ns.QueueLength()
    if not IsInGuild() then
        statusText:SetText("Not in a guild")
    elseif ns.LinkState() == "paused" then
        local _, why = ns.LinkState()
        statusText:SetText("|cffffc75cSending paused|r - " .. tostring(why) .. ". It continues by itself.")
    elseif ns.LinkState() == "failing" then
        local _, why = ns.LinkState()
        statusText:SetText("|cffff5555The game is refusing addon messages|r (" .. tostring(why) .. ") - type /anvil status")
    elseif q > 0 then
        statusText:SetText(("|cffffc75cSharing with guild...|r  %d messages left"):format(q))
    elseif ns.LinkState() == "waiting" then
        statusText:SetText("Listening for guildmates with The Soggy Anvil...   Type /anvil status for details")
    elseif mode == "orders" then
        statusText:SetText("Click an order to whisper about it   -   /anvil need 20 <item> asks the guild for materials")
    elseif mode == "stock" then
        statusText:SetText("Click: whisper someone who has it   -   Right-click: request it   -   /anvil stock on: share yours")
    elseif mode == "events" then
        statusText:SetText("Click a role to sign up   -   New event: /anvil event fri 20:00 Molten Core")
    elseif mode == "help" then
        statusText:SetText("Click a section title to fold it   -   Hover for details   -   Click a command to put it in chat")
    elseif mode == "wishes" then
        statusText:SetText("Wish for a recipe nobody knows: /anvil wish <recipe name>")
    elseif mode == "bounties" then
        statusText:SetText("Click: whisper whoever posted it   -   New bounty: /anvil bounty <name> - <reward>")
    elseif mode == "quests" then
        statusText:SetText("Hover a quest to see where to go, what it needs and which of your characters have done it")
    elseif mode == "recipes" and memberFilter then
        statusText:SetText("Showing " .. ShortName(memberFilter) .. "'s recipes   -   Click the name tag (or Backspace) to see everyone")
    elseif mode == "recipes" then
        statusText:SetText("Click: whisper a crafter   -   Right-click: order it   -   Shift-click: link it")
    else
        statusText:SetText("Click a member to see their recipes")
    end
end

function ns.RefreshUI()
    if not frame or not frame:IsShown() then return end
    -- keep the same row at the top, unless the view or search changed
    local anchor = (not resetScroll and entriesMode == mode) and EntryId(entries[offset + 1]) or nil
    local anchorOffset = offset
    resetScroll = false
    wipe(entries)
    local q = (searchBox:GetText() or ""):lower():match("^%s*(.-)%s*$")

    entriesMode = mode
    -- only these lists can be cut down to who's online
    onlineToggle:SetShown(mode == "recipes" or mode == "members" or mode == "stock")
    if memberFilter and (mode ~= "recipes" or not ns.DB().chars[memberFilter]) then memberFilter = nil end
    local notes = mode == "notes"
    notePad:SetShown(notes)
    searchBox:SetShown(not notes)
    frame.list:SetShown(not notes)
    countText:SetShown(not notes)
    if notes then
        slider:Hide()
        UpdateSidebar()
        ns.UpdateStatus()
        return
    end
    if memberFilter then
        memberChip.label:SetText(ShortName(memberFilter))
        local w = math.min(200, (memberChip.label:GetStringWidth() or 80) + 28)
        memberChip:SetWidth(w)
        memberChip:Show()
        searchBox:SetTextInsets(28 + w + 6, 8, 0, 0)
        placeholder:SetText("Search " .. ShortName(memberFilter) .. "'s recipes...")
        placeholder:SetPoint("LEFT", 28 + w + 6, 0)
    else
        memberChip:Hide()
        searchBox:SetTextInsets(28, 8, 0, 0)
        placeholder:SetText("Search recipes, members, professions...")
        placeholder:SetPoint("LEFT", 28, 0)
    end
    if mode == "stock" then
        BuildStockEntries(q)
        countText:SetText(("%d items"):format(#entries))
    elseif mode == "events" then
        BuildEventEntries(q)
        countText:SetText(("%d events"):format(#entries))
    elseif mode == "wishes" then
        BuildWishEntries(q)
        local n = 0
        for _, e in ipairs(entries) do if e.wish then n = n + 1 end end -- not the "nobody knows" rows
        countText:SetText(("%d wish%s"):format(n, n == 1 and "" or "es"))
    elseif mode == "bounties" then
        BuildBountyEntries(q)
        countText:SetText(("%d bount%s"):format(#entries, #entries == 1 and "y" or "ies"))
    elseif mode == "help" then
        BuildHelpEntries(q)
        countText:SetText("")
    elseif mode == "quests" then
        BuildQuestEntries(q)
        countText:SetText(("%d quests"):format(#(ns.QUESTS or {})))
    elseif mode == "orders" then
        BuildOrderEntries(q)
        local n = 0
        for _, e in ipairs(entries) do if e.o then n = n + 1 end end
        countText:SetText(("%d orders"):format(n))
    elseif mode == "recipes" then
        BuildRecipeEntries(q)
        countText:SetText(("%d recipes"):format(#entries))
    else
        BuildMemberEntries(q)
        countText:SetText(("%d members"):format(#entries))
    end
    if anchor then
        offset = anchorOffset
        for i, e in ipairs(entries) do
            if EntryId(e) == anchor then offset = i - 1; break end
        end
    end
    UpdateSidebar()
    ns.UpdateStatus()
    UpdateRows()
end

function ns.ShowOrders(section)
    if not frame then CreateUI() end
    frame:Show()
    mode = "orders"
    memberFilter = nil
    orderFilter = section
    searchBox:SetText("")
    ResetScroll()
    ns.RefreshUI()
end

-- Open the window on a view: "stock", "events", "wishes", ...
function ns.ShowView(view)
    if not frame then CreateUI() end
    frame:Show()
    mode = view
    memberFilter = nil
    searchBox:SetText("")
    ResetScroll()
    ns.RefreshUI()
end

function ns.ShowUI(search)
    if not frame then CreateUI() end
    frame:Show()
    if search then
        mode = "recipes"
        memberFilter = nil
        ResetScroll()
        searchBox:SetText(search)
    end
    ns.RefreshUI()
end

function ns.ToggleUI()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        ns.ShowUI()
    end
end

---------------------------------------------------------------------------
-- Order dialog: right-click a recipe
---------------------------------------------------------------------------
local function BuildOrderDialog()
    local d = CreateFrame("Frame", "SoggyAnvilOrderDialog", frame)
    d:SetSize(340, 268)
    d:SetPoint("CENTER", frame, "CENTER", 60, 20)
    d:SetFrameStrata("DIALOG")
    d:EnableMouse(true)
    Panel(d, C.gold)
    local head = GradTex(d, "ARTWORK", "VERTICAL", C.header, C.headerTop)
    head:SetPoint("TOPLEFT", 1, -1); head:SetPoint("TOPRIGHT", -1, -1); head:SetHeight(26)
    d.title = Text(d, 13, C.gold)
    d.title:SetPoint("TOPLEFT", 12, -8)
    tinsert(UISpecialFrames, "SoggyAnvilOrderDialog")

    d.icon = IconBox(d, 32)
    d.icon:SetPoint("TOPLEFT", 14, -38)
    d.item = Text(d, 14, C.text)
    d.item:SetPoint("LEFT", d.icon, "RIGHT", 10, 6)
    d.item:SetPoint("RIGHT", -12, 0)
    d.prof = Text(d, 10, C.muted)
    d.prof:SetPoint("TOPLEFT", d.item, "BOTTOMLEFT", 0, -3)

    local function Label(text, y)
        local l = Text(d, 12, C.goldDim)
        l:SetPoint("TOPLEFT", 16, y)
        l:SetText(text)
        return l
    end

    -- how many
    Label("How many", -88)
    d.minus = FlatButton(d, 24, 22, "-")
    d.minus:SetPoint("TOPLEFT", 110, -84)
    d.qtyText = Text(d, 14, C.text, "CENTER")
    d.qtyText:SetPoint("LEFT", d.minus, "RIGHT", 4, 0)
    d.qtyText:SetWidth(40)
    d.plus = FlatButton(d, 24, 22, "+")
    d.plus:SetPoint("LEFT", d.qtyText, "RIGHT", 4, 0)
    local function SetQty(n)
        d.qty = math.max(1, math.min(200, n))
        d.qtyText:SetText(tostring(d.qty))
    end
    d.SetQty = SetQty
    d.minus:SetScript("OnClick", function() SetQty(d.qty - (IsShiftKeyDown() and 5 or 1)) end)
    d.plus:SetScript("OnClick", function() SetQty(d.qty + (IsShiftKeyDown() and 5 or 1)) end)
    local hint = Text(d, 10, C.muted)
    hint:SetPoint("LEFT", d.plus, "RIGHT", 8, 0)
    hint:SetText("Shift: 5 at a time")

    -- from whom
    d.whoLabel = Label("Crafter", -120)
    d.who = FlatButton(d, 200, 22, "")
    d.who:SetPoint("TOPLEFT", 110, -116)
    d.who.label:SetFont(FONT, 11, "")
    d.who:SetScript("OnClick", function(_, button)
        local n = #d.choices
        if n == 0 then return end
        d.choice = (button == "RightButton") and ((d.choice - 2) % n + 1) or (d.choice % n + 1)
        d.UpdateWho()
    end)
    d.who:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    function d.UpdateWho()
        local key = d.choices[d.choice]
        if key == "" then
            d.who.label:SetText((d.mats and "Anyone in the guild" or "Anyone who can craft it") .. "  |cff998a75(click to pick)|r")
        else
            local online = ns.IsOnline(key) and "|cff5fd35fonline|r" or "|cff998a75offline|r"
            d.who.label:SetText(ShortName(key) .. "  " .. online)
        end
    end

    -- note
    Label("Note", -152)
    d.note = CreateFrame("EditBox", nil, d)
    d.note:SetSize(200, 22)
    d.note:SetPoint("TOPLEFT", 110, -148)
    d.note:SetAutoFocus(false)
    d.note:SetFont(FONT, 11, "")
    d.note:SetTextColor(C.text[1], C.text[2], C.text[3])
    d.note:SetTextInsets(6, 6, 0, 0)
    d.note:SetMaxLetters(60)
    Tex(d.note, "BACKGROUND", C.input):SetAllPoints()
    Border(d.note, C.border)
    d.note:SetScript("OnEscapePressed", d.note.ClearFocus)
    d.note:SetScript("OnEnterPressed", d.note.ClearFocus)

    -- price / tip (optional): the buyer can pay it from the mailbox panel
    Label("Price", -184)
    d.price = CreateFrame("EditBox", nil, d)
    d.price:SetSize(80, 22)
    d.price:SetPoint("TOPLEFT", 110, -180)
    d.price:SetAutoFocus(false)
    d.price:SetFont(FONT, 11, "")
    d.price:SetTextColor(C.text[1], C.text[2], C.text[3])
    d.price:SetTextInsets(6, 6, 0, 0)
    d.price:SetMaxLetters(14)
    Tex(d.price, "BACKGROUND", C.input):SetAllPoints()
    Border(d.price, C.border)
    d.price:SetScript("OnEscapePressed", d.price.ClearFocus)
    d.price:SetScript("OnEnterPressed", d.price.ClearFocus)
    local priceHint = Text(d, 10, C.muted)
    priceHint:SetPoint("LEFT", d.price, "RIGHT", 8, 0)
    priceHint:SetText("optional - 5g, 2g50s, 75s")

    -- buttons
    d.place = FlatButton(d, 140, 26, "Place order")
    d.place:SetPoint("BOTTOMRIGHT", -14, 14)
    d.cancel = FlatButton(d, 90, 26, "Cancel")
    d.cancel:SetPoint("RIGHT", d.place, "LEFT", -8, 0)
    d.cancel:SetScript("OnClick", function() d:Hide() end)
    d.place:SetScript("OnClick", function()
        local e = d.entry
        if not e then return end
        local note = d.note:GetText() or ""
        ns.PlaceOrder(e.id or e.name, e.prof, d.qty, d.choices[d.choice], note, ns.ParseMoney(d.price:GetText()))
        d:Hide()
        ns.ShowOrders()
    end)
    d:Hide()
    return d
end

function ns.OpenOrderDialog(e)
    if not frame or not e then return end
    orderDialog = orderDialog or BuildOrderDialog()
    local d = orderDialog
    d.entry = e
    d.mats = e.prof == ns.MATS
    d.title:SetText(d.mats and "Request materials" or "Order a craft")
    d.whoLabel:SetText(d.mats and "From" or "Crafter")
    local icon = e.id and (d.mats and ns.ItemIcon(e.id) or ns.RecipeIcon(e.id))
    d.icon.icon:SetTexture(icon or ProfIcon(e.prof))
    d.item:SetText(e.name)
    d.prof:SetText(d.mats and "Materials from a guildmate" or (InlineIcon(ProfIcon(e.prof), 11) .. " " .. e.prof))
    d.SetQty(1)
    d.note:SetText("")
    d.price:SetText("")
    -- who can craft it: anyone (default), then each crafter, online ones first; never yourself
    d.choices = { "" }
    local me = ns.MyKey()
    for _, key in ipairs(e.crafters or {}) do
        if not ns.IsMine(key) and not ns.SameChar(key, me) then d.choices[#d.choices + 1] = key end
    end
    d.choice = 1
    -- the person you were looking at (member page) is picked straight away
    if memberFilter then
        for i, key in ipairs(d.choices) do if key == memberFilter then d.choice = i end end
    end
    if not d.mats and #d.choices == 1 and ns.MyCrafterFor and ns.MyCrafterFor(e.id or e.name, e.prof) then
        ns.Print("Only you know this recipe so far - the order goes to anyone who learns it.")
    end
    d.UpdateWho()
    d:Show()
    d:Raise()
end

-- Stock view: ask for an item. The dialog's "from" list is whoever holds it.
function ns.OpenStockRequest(e)
    local s = e and e.stock
    if not s then return end
    local holders = {}
    for _, h in ipairs(s.holders) do holders[#holders + 1] = h.key end
    ns.OpenOrderDialog({ id = s.id, name = s.name, prof = ns.MATS, crafters = holders })
end

---------------------------------------------------------------------------
-- Pop-up alerts: "New craft order for you", "Your order is in the mail"...
---------------------------------------------------------------------------
local toast
local toastQueue = {}
local toastToken = 0

local function ShowNextToast()
    local t = table.remove(toastQueue, 1)
    if not t then return end
    toastToken = toastToken + 1
    local my = toastToken
    toast.title:SetText(t.title)
    toast.text:SetText(t.text)
    toast.icon.icon:SetTexture((t.o and ns.OrderIcon(t.o)) or ProfIcon(t.o and t.o.prof))
    toast:Show()
    C_Timer.After(12, function() if toastToken == my and toast:IsShown() then toast:Hide() end end)
end

local function BuildToast()
    local f = CreateFrame("Button", nil, UIParent)
    f:SetSize(330, 58)
    f:SetPoint("TOP", UIParent, "TOP", 0, -110)
    f:SetFrameStrata("DIALOG")
    Panel(f, C.gold)
    local bar = Tex(f, "ARTWORK", { C.gold[1], C.gold[2], C.gold[3], 0.9 })
    bar:SetPoint("TOPLEFT"); bar:SetPoint("BOTTOMLEFT"); bar:SetWidth(3)
    f.icon = IconBox(f, 36)
    f.icon:SetPoint("LEFT", 12, 0)
    f.title = Text(f, 13, C.gold)
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.title:SetPoint("RIGHT", -60, 0)
    f.text = Text(f, 11, C.text)
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.text:SetPoint("RIGHT", -60, 0)
    f.view = FlatButton(f, 46, 20, "View")
    f.view.label:SetFont(FONT, 11, "")
    f.view:SetPoint("RIGHT", -10, -8)
    local close = CreateFrame("Button", nil, f)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", -6, -4)
    close.x = Text(close, 12, C.muted, "CENTER")
    close.x:SetPoint("CENTER")
    close.x:SetText("x")
    local function Done() f:Hide() end
    close:SetScript("OnClick", Done)
    f.view:SetScript("OnClick", function() f:Hide(); ns.ShowOrders() end)
    f:SetScript("OnClick", function() f:Hide(); ns.ShowOrders() end)
    f:SetScript("OnHide", function() C_Timer.After(0.3, function() if not f:IsShown() then ShowNextToast() end end) end)
    f:Hide()
    return f
end

function ns.Toast(title, text, o)
    toast = toast or BuildToast()
    if #toastQueue >= 5 then table.remove(toastQueue, 1) end
    toastQueue[#toastQueue + 1] = { title = title, text = text, o = o }
    if not toast:IsShown() then ShowNextToast() end
end

-- Item names and rarity colors arrive from the server a moment after we first ask: redraw the list then.
local itemEvents = CreateFrame("Frame")
pcall(itemEvents.RegisterEvent, itemEvents, "GET_ITEM_INFO_RECEIVED")
itemEvents:SetScript("OnEvent", function()
    if frame and frame:IsShown() then ns.Debounce("ui-items", 0.5, ns.RefreshUI) end
end)
