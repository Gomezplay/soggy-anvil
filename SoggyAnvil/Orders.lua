-- The Soggy Anvil: craft orders.
--
-- Someone right-clicks a recipe and orders it (how many, from whom - or anyone who can craft it - and a note).
-- The order goes to the guild over the addon channel; the crafter accepts it, marks it crafted, and mails it
-- from the mailbox panel, which fills in the mail for them. Every change is a whole "O" message stamped with
-- the time it was made: the newest one wins, so a lost or repeated message never breaks anything. Whoever
-- placed or is crafting an order repeats it on every roll call / heartbeat until it's finished.
-- A material request ("/anvil need") is the same kind of order with prof = "Materials" and the item ID as recipe:
-- anyone may take it, and it skips the "crafted" step.
local ADDON, ns = ...

local OPEN, ACCEPTED, CRAFTED, SENT, DONE, CANCELLED = "open", "accepted", "crafted", "sent", "done", "cancelled"
local ACTIVE = { open = true, accepted = true, crafted = true, sent = true }
local KNOWN = { open = true, accepted = true, crafted = true, sent = true, done = true, cancelled = true }
local KEEP_CLOSED = 86400       -- finished orders are kept (and shown) this long, then cleared
local KEEP_ACTIVE = 21 * 86400  -- an order nobody touched for this long is dropped
local MAX_QTY, NOTE_MAX = 200, 60
local MAX_ACTIVE = 25 -- open orders one person may have at a time

local Now, Me = GetServerTime, ns.MyKey

local function Orders()
    local DB = ns.DB and ns.DB()
    if not DB then return {} end
    DB.orders = DB.orders or {}
    return DB.orders
end

-- Nothing that would break the message format or chat: ^ | , and line breaks become spaces.
local function Clean(s, max)
    s = tostring(s or ""):gsub("[%^|\r\n]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if max and #s > max then s = s:sub(1, max) end
    return s
end

ns.CleanText = Clean

-- "[Thorium Bar]" links become their plain name.
local function StripLinks(s)
    s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return (s:gsub("|H.-|h%[?(.-)%]?|h", "%1"))
end
ns.StripLinks = StripLinks

local function Same(a, b)
    if not a or not b or a == "" or b == "" then return false end
    return a == b or ns.FullName(a) == ns.FullName(b)
end
ns.SameChar = Same

-- Money: copper <-> "2g 50s". Typed amounts: "5" (gold), "5g", "2g50s", "75s".
function ns.MoneyText(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. "g" end
    if s > 0 then out[#out + 1] = s .. "s" end
    if c > 0 or #out == 0 then out[#out + 1] = c .. "c" end
    return table.concat(out, " ")
end

function ns.ParseMoney(s)
    s = tostring(s or ""):lower():gsub("%s", "")
    if s == "" then return 0 end
    if s:match("^%d+%.?%d*$") then return math.floor(tonumber(s) * 10000 + 0.5) end
    local g, sv, c = tonumber(s:match("(%d+)g")) or 0, tonumber(s:match("(%d+)s")) or 0, tonumber(s:match("(%d+)c")) or 0
    return math.min(g * 10000 + sv * 100 + c, 99999999)
end

---------------------------------------------------------------------------
-- Names and recipes
---------------------------------------------------------------------------
local MATS = "Materials" -- an order with this "profession" is a material request: recipe = the item
ns.MATS = MATS
local function IsMats(o) return o.prof == MATS end
ns.IsMatsOrder = IsMats

local function DisplayName(key)
    if not key or key == "" then return "anyone" end
    local full = ns.FullName(key) or key
    return (full:match("^[^-]+")) or full
end
ns.OrderName = DisplayName

local function ItemName(id)
    local ok, name = pcall(ns.GetItemInfo, id)
    if ok and type(name) == "string" then return name end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end
ns.ItemName = ItemName

function ns.ItemIcon(id)
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local ok, t = pcall(fn or function() end, id)
    return ok and t or nil
end

-- How many of an item my character has (bags + bank).
local function HaveCount(id)
    if type(id) ~= "number" then return 0 end
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, n = pcall(fn or function() end, id, true)
    return ok and type(n) == "number" and n or 0
end
ns.HaveCount = HaveCount

-- Auction price of one item in copper, from Auctionator or TSM if one is installed; nil if unknown.
-- ponytail: no price addon = no prices; scan the auction house ourselves if guildmates ask for it.
local function ItemPrice(id)
    local A = Auctionator and Auctionator.API and Auctionator.API.v1
    if A and A.GetAuctionPriceByItemID then
        local ok, p = pcall(A.GetAuctionPriceByItemID, "SoggyAnvil", id)
        if ok and type(p) == "number" and p > 0 then return p end
    end
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, p = pcall(TSM_API.GetCustomPriceValue, "DBMarket", "i:" .. id)
        if ok and type(p) == "number" and p > 0 then return p end
    end
end

function ns.OrderItemName(o)
    if type(o.recipe) == "number" then
        if IsMats(o) then return ItemName(o.recipe) or ("Item #" .. o.recipe) end
        return ns.SpellName(o.recipe) or ("Recipe #" .. o.recipe)
    end
    return tostring(o.recipe)
end

function ns.OrderIcon(o)
    if type(o.recipe) ~= "number" then return nil end
    if IsMats(o) then return ns.ItemIcon(o.recipe) end
    return ns.RecipeIcon(o.recipe)
end

-- Which of my characters can craft this recipe (nil if none).
local function MyCrafter(recipe, prof)
    local DB = ns.DB()
    local want = ns.TokenKey(recipe)
    local me = Me()
    local order = { me }
    for key in pairs(DB.mine) do if key ~= me then order[#order + 1] = key end end
    for _, key in ipairs(order) do
        local c = DB.chars[key]
        for pname, p in pairs(c and c.profs or {}) do
            if not prof or prof == "" or pname == prof then
                for _, t in ipairs(p.recipes or {}) do
                    if ns.TokenKey(t) == want then return key end
                end
            end
        end
    end
end
ns.MyCrafterFor = MyCrafter

-- Can I take this order? Recipes: one of my characters knows it. Material requests: I have some.
local function CanDo(o)
    if IsMats(o) then return HaveCount(o.recipe) > 0 end
    return MyCrafter(o.recipe, o.prof) ~= nil
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local function Encode(o, noteMax, recipeMax)
    local recipe = type(o.recipe) == "number" and tostring(o.recipe) or ("~" .. Clean(o.recipe, recipeMax or 60))
    return ("O^%s^%s^%s^%s^%d^%s^%s^%d^%s^%s^%d^%d^%d"):format(o.id, o.from, o.to or "", recipe, o.qty or 1,
        o.status, o.by or "", o.updated or 0, Clean(o.prof, 30), Clean(o.note, noteMax or NOTE_MAX),
        o.placed or o.updated or 0, o.paid and 1 or 0, o.price or 0)
end

local function Send(o)
    if not IsInGuild() then return end
    -- long names: shorten the note, then (for recipes sent by name) the name, until it fits
    local msg = Encode(o)
    if #msg > 250 then msg = Encode(o, math.max(0, #Clean(o.note, NOTE_MAX) - (#msg - 250))) end
    if #msg > 250 then msg = Encode(o, 0, math.max(1, #Clean(o.recipe, 60) - (#msg - 250))) end
    ns.QueueCtrl(msg)
end

-- On every roll call / heartbeat: repeat the orders I placed or am crafting, so anyone who missed them catches up.
function ns.AnnounceOrders()
    local me, now = Me(), Now()
    if not me then return end
    for id, o in pairs(Orders()) do
        local age = now - (o.updated or 0)
        if (ACTIVE[o.status] and age > KEEP_ACTIVE) or (not ACTIVE[o.status] and age > KEEP_CLOSED) then
            Orders()[id] = nil
        elseif (Same(o.from, me) or Same(o.by, me)) and (ACTIVE[o.status] or age < 86400) then
            Send(o)
        end
    end
end

local function Touch(o)
    o.updated = math.max(Now(), (o.updated or 0) + 1)
end

---------------------------------------------------------------------------
-- Placing and changing orders
---------------------------------------------------------------------------
function ns.PlaceOrder(recipe, prof, qty, to, note, price)
    local me = Me()
    if not me or not IsInGuild() then ns.Print("You need to be in a guild to place orders."); return end
    if recipe == nil then return end
    qty = math.max(1, math.min(MAX_QTY, math.floor(tonumber(qty) or 1)))
    local active = 0
    for _, o in pairs(Orders()) do if Same(o.from, me) and ACTIVE[o.status] then active = active + 1 end end
    if active >= MAX_ACTIVE then
        ns.Print(("You already have %d open orders - wait for some to finish first."):format(active))
        return
    end
    local id = ns.NewId(Orders())
    local o = {
        id = id, from = me, to = to or "", recipe = recipe, prof = Clean(prof, 30), qty = qty,
        status = OPEN, by = "", note = Clean(note, NOTE_MAX), placed = Now(),
        price = math.max(0, math.min(99999999, math.floor(tonumber(price) or 0))),
    }
    Touch(o)
    Orders()[id] = o
    Send(o)
    ns.Log("Placed order %s: %s x%d for %s", id, ns.OrderItemName(o), qty, o.to ~= "" and o.to or "anyone")
    local who = o.to ~= "" and DisplayName(o.to) or (IsMats(o) and "the whole guild" or "anyone who can craft it")
    ns.Print(("%s: %dx %s%s - %s will see it."):format(IsMats(o) and "Request placed" or "Order placed", qty,
        ns.OrderItemName(o), o.price > 0 and (" for " .. ns.MoneyText(o.price)) or "", who))
    ns.RefreshUISoon()
    return o
end

-- "/anvil need 20 [Thorium Bar]", "/anvil need 20 Thorium Bar", "/anvil need Thorium Bar"
function ns.RequestMaterials(text)
    text = tostring(text or "")
    local qty, rest = text:match("^(%d+)%s*[xX]?%s+(.+)$")
    rest = rest or text
    local id = tonumber(rest:match("item:(%d+)"))
    local name = Clean(StripLinks(rest), 60)
    if not id and name ~= "" then
        -- the game knows the item if you've seen it this session
        local ok, _, link = pcall(ns.GetItemInfo, name)
        id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    if not id and name == "" then
        ns.Print("Usage: /anvil need <how many> <item name or shift-click the item>")
        return
    end
    return ns.PlaceOrder(id or name, MATS, tonumber(qty) or 1, "", "")
end

-- What I may do with an order right now: a list of { label, status } (status = what it becomes).
function ns.OrderActions(o)
    local me = Me()
    local acts = {}
    if not me or not o then return acts end
    local mine, crafting = Same(o.from, me), Same(o.by, me)
    if mine then
        if o.status == SENT then acts[#acts + 1] = { "Got it", DONE } end
        if o.status == OPEN or o.status == ACCEPTED or o.status == CRAFTED then acts[#acts + 1] = { "Cancel", CANCELLED } end
    end
    if crafting then
        if o.status == ACCEPTED then
            -- materials need no crafting: straight to the mailbox
            acts[#acts + 1] = IsMats(o) and { "Mailed", SENT } or { "Crafted", CRAFTED }
            acts[#acts + 1] = { "Drop", OPEN }
        elseif o.status == CRAFTED then
            acts[#acts + 1] = { "Mailed", SENT }
        end
    end
    -- handed over some other way (traded in person...): either side can close it into the Finished list
    if (mine or crafting) and o.by ~= "" and ACTIVE[o.status] and not (mine and o.status == SENT) then
        acts[#acts + 1] = { "Done", DONE }
    end
    -- anyone may answer a material request (they may go and get it); recipes need someone who knows them
    if not mine and o.status == OPEN and (o.to == "" or Same(o.to, me)) and (IsMats(o) or MyCrafter(o.recipe, o.prof)) then
        acts[#acts + 1] = { "Accept", ACCEPTED }
        if Same(o.to, me) then acts[#acts + 1] = { "Decline", OPEN } end
    end
    -- payment: once someone took the order, buyer or crafter can mark it paid; only the crafter can take that back
    if o.by ~= "" and o.status ~= CANCELLED then
        if not o.paid and (mine or crafting) then acts[#acts + 1] = { "Paid", "paid" }
        elseif o.paid and crafting then acts[#acts + 1] = { "Unpaid", "unpaid" } end
    end
    return acts
end

function ns.SetOrderPaid(id, paid)
    local o = Orders()[id]
    if not o or not Me() then return end
    o.paid = paid and true or nil
    Touch(o)
    Send(o)
    ns.Log("Order %s: paid = %s", id, tostring(paid))
    ns.RefreshUISoon()
end

function ns.SetOrderStatus(id, status, quiet)
    local o = Orders()[id]
    local me = Me()
    if not o or not me or not KNOWN[status] then return end
    local was = o.status
    if status == ACCEPTED then
        o.by = me
    elseif status == OPEN then
        if Same(o.by, me) then o.by = ""; o.paid = nil end -- dropped: anyone can take it again
        if Same(o.to, me) then o.to = "" end           -- declined: open to the whole guild
    end
    o.status = status
    Touch(o)
    Send(o)
    ns.Log("Order %s: %s -> %s", id, tostring(was), status)
    if not quiet then
        local item = ns.OrderItemName(o)
        if status == ACCEPTED and IsMats(o) then
            ns.Print(("You'll send %s %dx %s. The mailbox panel fills in the mail for you."):format(DisplayName(o.from), o.qty, item))
        elseif status == ACCEPTED then
            ns.Print(("You accepted %s's order: %dx %s. Mark it Crafted when it's done."):format(DisplayName(o.from), o.qty, item))
        elseif status == CRAFTED then
            ns.Print(("Crafted! Mail it to %s from the mailbox - The Soggy Anvil fills in the mail for you."):format(DisplayName(o.from)))
        elseif status == CANCELLED then
            ns.Print(("Order cancelled: %s."):format(item))
        elseif status == DONE then
            ns.Print(("Order done: %s. It's in the Finished list for 24 hours."):format(item))
        end
    end
    ns.RefreshUISoon()
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function Ping()
    if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081) end
end
local function Toast(title, text, o)
    if ns.Toast then pcall(ns.Toast, title, text, o) end
end

local function Notify(o, was)
    local me = Me()
    local item = ns.OrderItemName(o)
    local qty = o.qty or 1
    if Same(o.from, me) then
        if o.status == ACCEPTED and was ~= ACCEPTED then
            local pos = ns.QueuePosition(o)
            ns.Print(("%s accepted your order: %dx %s%s."):format(DisplayName(o.by), qty, item,
                pos and pos > 1 and (" - you're #%d in their queue"):format(pos) or "")); Ping()
            Toast("Order accepted", ("%s will %s your %dx %s"):format(DisplayName(o.by), IsMats(o) and "send" or "craft", qty, item), o)
        elseif o.status == CRAFTED and was ~= CRAFTED then
            ns.Print(("%s crafted your %dx %s - it's on its way by mail."):format(DisplayName(o.by), qty, item)); Ping()
        elseif o.status == SENT and was ~= SENT then
            ns.Print(("%s mailed your %dx %s - check your mailbox!"):format(DisplayName(o.by), qty, item)); Ping()
            Toast("Your order is in the mail", ("%dx %s from %s"):format(qty, item, DisplayName(o.by)), o)
        elseif o.status == OPEN and was == ACCEPTED then
            ns.Print(("%s can't do your order (%s) - it's open to everyone again."):format("The crafter", item))
        elseif o.status == DONE and was and ACTIVE[was] then
            ns.Print(("%s marked your order for %s as done."):format(DisplayName(o.by), item))
        end
        return
    end
    if o.status == DONE and Same(o.by, me) and was and ACTIVE[was] then
        ns.Print(("%s marked the order for %s as done."):format(DisplayName(o.from), item))
        return
    end
    if o.status == OPEN and (was == nil or was ~= OPEN) then
        if Same(o.to, me) then
            ns.Print(("New craft order for you: %s wants %dx %s. Type /anvil orders"):format(DisplayName(o.from), qty, item)); Ping()
            Toast("New craft order for you", ("%s wants %dx %s"):format(DisplayName(o.from), qty, item), o)
        elseif o.to == "" and IsMats(o) and CanDo(o) then
            ns.Print(("%s needs %dx %s - you have %d. Type /anvil orders"):format(DisplayName(o.from), qty, item, HaveCount(o.recipe))); Ping()
            Toast("Material request", ("%s needs %dx %s - you have some"):format(DisplayName(o.from), qty, item), o)
        elseif o.to == "" and not IsMats(o) and CanDo(o) then
            ns.Print(("New guild order you can craft: %s wants %dx %s. Type /anvil orders"):format(DisplayName(o.from), qty, item)); Ping()
            Toast("New guild order", ("%s wants %dx %s - you can craft it"):format(DisplayName(o.from), qty, item), o)
        end
    elseif o.status == CANCELLED and Same(o.by, me) and was and ACTIVE[was] then
        ns.Print(("%s cancelled the order for %s."):format(DisplayName(o.from), item))
    end
end

ns.handlers.O = function(sender, id, from, to, recipe, qty, status, by, updated, prof, note, placed, paid, price)
    updated, qty, placed = tonumber(updated), tonumber(qty), tonumber(placed)
    if not id or id == "" or #id > 16 or not from or from == "" or not recipe or recipe == "" then return end
    if not updated or not qty or not KNOWN[status] then return end
    to, by = to or "", by or ""
    local o = Orders()[id]
    local fromBuyer = Same(sender, from)
    -- Only people involved may speak for an order: who placed it, who takes it, who crafted / was asked.
    local ok = fromBuyer or (by ~= "" and Same(sender, by))
        or (o and ((o.by ~= "" and Same(sender, o.by)) or (o.to ~= "" and Same(sender, o.to))))
    if not ok then return end
    -- An order "from me" that I don't have was never placed by me: someone made it up.
    if not o and not fromBuyer and Same(from, Me()) then return end
    if o then
        if o.from ~= from and not Same(o.from, from) then return end -- same id, different person: not this order
        if (o.updated or 0) >= updated then return end             -- we already know something newer
        -- someone else already took it: a later "accepted" by another crafter doesn't steal it (the buyer may)
        if status == ACCEPTED and o.status ~= OPEN and o.by ~= "" and not Same(by, o.by) and not Same(sender, from) then return end
    end
    local was = o and o.status
    local fresh = not o
    if fresh then
        o = { id = id, placed = updated }
        Orders()[id] = o
    end
    o.from, o.to, o.by, o.status, o.updated = from, to, by, status, updated
    -- What is ordered and for how much is the buyer's to say. Others only pass it on to someone who
    -- hasn't seen the order yet, never change it.
    if fresh or fromBuyer then
        -- when it was really placed (decides the place in the crafter's queue); never in the future
        if placed and placed > 0 and placed <= updated then o.placed = placed end
        o.qty = math.max(1, math.min(MAX_QTY, math.floor(qty)))
        o.recipe = recipe:sub(1, 1) == "~" and recipe:sub(2) or (tonumber(recipe) or recipe)
        o.prof, o.note = prof or "", note or ""
        price = tonumber(price)
        if price then o.price = math.max(0, math.min(99999999, math.floor(price))) end
    end
    -- versions before 1.6 don't send "paid": keep what we know instead of clearing it
    local wasPaid = o.paid
    if paid == "1" then o.paid = true elseif paid == "0" then o.paid = nil end
    ns.Log("<- order %s %s (%s x%d) from %s", id, status, tostring(o.recipe), o.qty, sender)
    if status ~= was then Notify(o, was) end
    if o.paid and not wasPaid and was and Same(o.by, Me()) then
        ns.Print(("%s marked the order for %s as paid."):format(DisplayName(sender), ns.OrderItemName(o)))
    end
    ns.RefreshUISoon()
end

---------------------------------------------------------------------------
-- The list for the window
---------------------------------------------------------------------------
local function ByPlaced(a, b)
    if (a.placed or 0) ~= (b.placed or 0) then return (a.placed or 0) < (b.placed or 0) end
    return a.id < b.id
end
local function NewestFirst(a, b) return (a.updated or 0) > (b.updated or 0) end

-- A crafter's queue: the orders they accepted and haven't crafted yet, first ordered = first served.
local function QueueOf(crafter)
    local q = {}
    if not crafter or crafter == "" then return q end
    for _, o in pairs(Orders()) do
        if o.status == ACCEPTED and Same(o.by, crafter) then q[#q + 1] = o end
    end
    table.sort(q, ByPlaced)
    return q
end

-- Place in the crafter's queue (1 = being worked on next), and how long that queue is.
function ns.QueuePosition(o)
    if not o or o.status ~= ACCEPTED or not o.by or o.by == "" then return nil end
    local q = QueueOf(o.by)
    for i, x in ipairs(q) do if x == o then return i, #q end end
end

-- The Orders tab, in sections. filter: nil (everything) or one section's key.
local SECTIONS = {
    -- short = the sidebar's label (it has no room for the whole title)
    { key = "action", title = "Waiting on you" },
    { key = "queue", title = "Your crafting queue", short = "Your queue" },
    { key = "mine", title = "Your orders" },
    { key = "guild", title = "Open guild orders", short = "Guild orders" },
    { key = "others", title = "In progress in the guild", short = "In progress" },
    { key = "history", title = "Finished (last 24 hours)", short = "Finished" },
}
ns.ORDER_SECTIONS = SECTIONS

local function SectionOf(o, me)
    local mine, crafting = Same(o.from, me), Same(o.by, me)
    if not ACTIVE[o.status] then return "history" end
    if mine and o.status == SENT then return "action" end                  -- arrived? click Got it
    if not mine and o.status == OPEN and Same(o.to, me) then return "action" end -- asked of you by name
    if crafting and o.status ~= SENT then return "queue" end -- mailed: your part is done
    if mine then return "mine" end
    if o.status == OPEN and o.to == "" then return "guild" end
    return "others"
end
ns.OrderSection = function(o) return SectionOf(o, Me()) end

function ns.OrderSections()
    local me, now = Me(), Now()
    local by = {}
    for _, sec in ipairs(SECTIONS) do by[sec.key] = {} end
    for _, o in pairs(Orders()) do
        if ACTIVE[o.status] or now - (o.updated or 0) < KEEP_CLOSED then
            local list = by[SectionOf(o, me)]
            list[#list + 1] = o
        end
    end
    -- open guild orders you can craft come first
    local canDo = {}
    for _, o in ipairs(by.guild) do canDo[o] = CanDo(o) and 1 or 0 end
    table.sort(by.action, ByPlaced)
    table.sort(by.queue, function(a, b)
        -- crafted ones (ready to mail) first, then the queue in order
        if (a.status == CRAFTED) ~= (b.status == CRAFTED) then return a.status == CRAFTED end
        return ByPlaced(a, b)
    end)
    table.sort(by.mine, ByPlaced)
    table.sort(by.guild, function(a, b)
        if canDo[a] ~= canDo[b] then return canDo[a] > canDo[b] end
        return ByPlaced(a, b)
    end)
    table.sort(by.others, ByPlaced)
    table.sort(by.history, NewestFirst)
    local out = {}
    for _, sec in ipairs(SECTIONS) do
        out[#out + 1] = { key = sec.key, title = sec.title, short = sec.short, orders = by[sec.key], canDo = canDo }
    end
    return out
end

-- Everything, in section order (the mailbox panel and tests use this).
function ns.OrderList()
    local out = {}
    for _, sec in ipairs(ns.OrderSections()) do
        for _, o in ipairs(sec.orders) do out[#out + 1] = o end
    end
    return out
end

-- How many orders are waiting for me to do something (for the badges).
function ns.OrdersWaiting()
    local n = 0
    for _, sec in ipairs(ns.OrderSections()) do
        if sec.key == "action" then n = n + #sec.orders end
    end
    return n
end

function ns.CanCraftOrder(o) return CanDo(o) end

function ns.OrderStatusText(o)
    local by = DisplayName(o.by)
    if o.status == OPEN then
        if o.to ~= "" then return "Waiting for " .. DisplayName(o.to) end
        return IsMats(o) and "Waiting for someone who has it" or "Waiting for a crafter"
    elseif o.status == ACCEPTED then
        local pos, len = ns.QueuePosition(o)
        if pos then return ("#%d of %d in %s's queue"):format(pos, len, by) end
        return "Accepted by " .. by
    elseif o.status == CRAFTED then return "Crafted by " .. by .. " - mailing"
    elseif o.status == SENT then return "Mailed by " .. by
    elseif o.status == DONE then return "Done"
    elseif o.status == CANCELLED then return "Cancelled" end
    return o.status
end

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------
local CC = C_Container
local NumSlots = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
local UseItem = (CC and CC.UseContainerItem) or UseContainerItem

local function SlotItem(bag, slot)
    if CC and CC.GetContainerItemInfo then
        local ok, info = pcall(CC.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" then return info.itemID, info.stackCount or 1, info.isLocked, info.isBound end
        return nil
    end
    if GetContainerItemInfo then
        local _, count, locked, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
        if not id and type(link) == "string" then id = tonumber(link:match("item:(%d+)")) end
        return id, count or 1, locked
    end
end
local function LastBag() return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 end
ns.LastBag = LastBag

-- { [itemID] = count } in `bags` (default: the bags I carry). Only the items in `ids` if given;
-- soulbound items left out if `unbound`.
local function CountItems(bags, ids, unbound)
    local have = {}
    if not NumSlots then return have end
    if not bags then
        bags = {}
        for b = 0, LastBag() do bags[#bags + 1] = b end
    end
    for _, bag in ipairs(bags) do
        for slot = 1, (NumSlots(bag) or 0) do
            local id, count, _, bound = SlotItem(bag, slot)
            if id and (not ids or ids[id]) and not (unbound and bound) then have[id] = (have[id] or 0) + count end
        end
    end
    return have
end
ns.CountItems = CountItems

local function BagCounts(ids) return CountItems(nil, ids) end

-- Stacks to attach so that each item reaches its wanted count (biggest stacks first: fewest attachments).
local function PickStacks(want)
    local stacks = {}
    if not NumSlots then return stacks end
    for bag = 0, LastBag() do
        for slot = 1, (NumSlots(bag) or 0) do
            local id, count, locked = SlotItem(bag, slot)
            if id and want[id] and not locked then stacks[#stacks + 1] = { bag = bag, slot = slot, id = id, count = count } end
        end
    end
    table.sort(stacks, function(a, b) return a.count > b.count end)
    local left, out = {}, {}
    for id, n in pairs(want) do left[id] = n end
    for _, s in ipairs(stacks) do
        if left[s.id] > 0 then
            out[#out + 1] = s
            left[s.id] = left[s.id] - s.count
        end
    end
    return out
end

-- What a recipe needs, times how many: { [itemID] = count }, or nil if the game can't tell.
local function Materials(o)
    if IsMats(o) or type(o.recipe) ~= "number" or not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return nil end
    local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, o.recipe, false)
    if not ok or type(s) ~= "table" then return nil end
    local want, any = {}, false
    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
        local r = slot.reagents and slot.reagents[1]
        local id = r and tonumber(r.itemID)
        local need = tonumber(slot.quantityRequired) or 1
        if id then want[id] = (want[id] or 0) + need * (o.qty or 1); any = true end
    end
    return any and want or nil
end

-- For tooltips: { { id = itemID, need = n, have = n (bags + bank), bags = n, bank = n,
-- price = copper for `need` or nil, name = text }, ... } or nil.
function ns.RecipeMaterials(recipe, qty)
    local want = Materials({ recipe = recipe, qty = qty or 1 })
    if not want then return nil end
    local ids = {}
    for id in pairs(want) do ids[id] = true end
    local bags = BagCounts(ids)
    local out = {}
    for id, n in pairs(want) do
        local name = ItemName(id)
        if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        local inBags = bags[id] or 0
        local have = math.max(inBags, HaveCount(id)) -- HaveCount adds the bank
        local each = ItemPrice(id)
        out[#out + 1] = { id = id, need = n, have = have, bags = inBags, bank = have - inBags,
            price = each and each * n, name = name or ("Item #" .. id) }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- The mailbox panel
---------------------------------------------------------------------------
local MAIL_TAG = "[Soggy Anvil]"
local panel, mcPanel
local pending -- the mail we filled: { id, kind = "item"/"mats", name, at }
local lastSendTo, lastSendSubject

local function MailOpen() return MailFrame and MailFrame:IsShown() end
local function SendTabOpen() return SendMailFrame and SendMailFrame:IsShown() end
local function MaxAttach() return ATTACHMENTS_MAX_SEND or 12 end

local function AttachedState()
    local used = 0
    for i = 1, MaxAttach() do
        if GetSendMailItemLink and GetSendMailItemLink(i) then used = used + 1 end
    end
    return used
end

-- Put money in the mail the way the Send Mail tab's own money boxes do, so Send picks it up.
local function SetMailMoney(copper)
    if SendMailMoney and MoneyInputFrame_SetCopper then
        pcall(MoneyInputFrame_SetCopper, SendMailMoney, copper)
    elseif SetSendMailMoney then
        pcall(SetSendMailMoney, copper)
    end
    if SendMailSendMoneyButton and SendMailSendMoneyButton.SetChecked then
        SendMailSendMoneyButton:SetChecked(true)
        if SendMailCODButton then SendMailCODButton:SetChecked(false) end
    end
end

local function FillMail(name, subject, want, kind, id, label, money, onSent)
    -- The Send Mail tab is opened by the player: clicking it from addon code can break the mailbox.
    if not SendTabOpen() then
        ns.Print("Open the Send Mail tab first, then click again.")
        return
    end
    if InCombatLockdown and InCombatLockdown() then ns.Print("Not during combat."); return end
    local to = SendMailNameEditBox and SendMailNameEditBox:GetText() or ""
    if AttachedState() > 0 and to ~= "" and to:lower() ~= name:lower() then
        ns.Print(("This mail already has items for %s - send it first, then click again."):format(to))
        return
    end
    if SendMailNameEditBox then SendMailNameEditBox:SetText(name) end
    if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(subject) end
    pending = { id = id, kind = kind, name = name, subject = subject, at = GetTime(), onSent = onSent }
    if money then
        if GetMoney and GetMoney() < money then
            ns.Print(("You don't have %s on you."):format(ns.MoneyText(money)))
            pending = nil
            return
        end
        SetMailMoney(money)
        ns.Print(("Mail to %s with %s is filled in - check it, then press Send."):format(name, ns.MoneyText(money)))
        return
    end
    local stacks = want and PickStacks(want) or {}
    if #stacks == 0 then
        ns.Print(("Mail to %s is filled in. Nothing for it in your bags - %s"):format(name, label))
        return
    end
    local n, waits = 0, 0
    local function Finish(full)
        local msg = ("Attached %d stack%s for %s - check the mail, then press Send."):format(n, n == 1 and "" or "s", name)
        if full then msg = msg .. " (The mail is full: send it, then click again for the rest.)" end
        ns.Print(msg)
    end
    local function Next()
        if not MailOpen() or not SendTabOpen() or (InCombatLockdown and InCombatLockdown()) then
            if n > 0 then Finish() end
            return
        end
        local s = stacks[1]
        if not s then return Finish() end
        if AttachedState() >= MaxAttach() then return Finish(true) end
        if CursorHasItem and CursorHasItem() then
            waits = waits + 1
            if waits > 15 then return Finish() end
            C_Timer.After(0.1, Next)
            return
        end
        table.remove(stacks, 1)
        local id, _, locked = SlotItem(s.bag, s.slot)
        if id == s.id and not locked and UseItem then
            -- like a right-click on the stack with Send Mail open: it goes into the next free attachment slot
            UseItem(s.bag, s.slot)
            n = n + 1
        end
        C_Timer.After(0.15, Next)
    end
    Next()
end

-- The rows: what I can mail for orders right now.
local function MailRows()
    local me = Me()
    local rows = {}
    if not me then return rows end
    for _, o in ipairs(ns.OrderList()) do
        local item = ns.OrderItemName(o)
        if Same(o.by, me) and (o.status == ACCEPTED or o.status == CRAFTED) then
            local product
            if IsMats(o) then product = type(o.recipe) == "number" and o.recipe or nil
            else product = ns.RecipeProduct(o.recipe) end
            if product then
                local have = BagCounts({ [product] = true })[product] or 0
                local text
                if have >= (o.qty or 1) then
                    text = ("send %dx %s"):format(o.qty, ItemName(product) or item)
                elseif have > 0 then
                    text = ("send %d of %d %s"):format(have, o.qty, ItemName(product) or item)
                else
                    text = ("%s %dx %s first"):format(IsMats(o) and "get" or "craft", o.qty, item)
                end
                rows[#rows + 1] = {
                    who = o.from, text = text, ready = have > 0,
                    click = function()
                        FillMail(ns.FullName(o.from), ("%s %dx %s"):format(MAIL_TAG, o.qty, ItemName(product) or item),
                            { [product] = o.qty }, "item", o.id, "craft it first.")
                    end,
                }
            end
        elseif Same(o.from, me) and (o.status == ACCEPTED) and o.by ~= "" and not o.matsSent then
            local want = Materials(o)
            if want then
                local ids = {}
                for id in pairs(want) do ids[id] = true end
                local have, kinds, total = BagCounts(ids), 0, 0
                for id, n in pairs(want) do
                    if (have[id] or 0) > 0 then kinds = kinds + 1; total = total + math.min(n, have[id]) end
                end
                rows[#rows + 1] = {
                    who = o.by,
                    text = total > 0 and ("send materials for %s (%d items)"):format(item, total) or ("no materials for %s in your bags"):format(item),
                    ready = total > 0,
                    click = function()
                        FillMail(ns.FullName(o.by), ("%s materials for %dx %s"):format(MAIL_TAG, o.qty, item),
                            want, "mats", o.id, "they'll use their own materials.")
                    end,
                }
            end
        end
        -- the agreed price, once someone took my order
        if Same(o.from, me) and o.by ~= "" and not o.paid and (o.price or 0) > 0 and ACTIVE[o.status] then
            rows[#rows + 1] = {
                who = o.by, text = ("pay %s for %s"):format(ns.MoneyText(o.price), item), ready = true,
                click = function()
                    FillMail(ns.FullName(o.by), ("%s payment for %dx %s"):format(MAIL_TAG, o.qty, item),
                        nil, "pay", o.id, "", o.price)
                end,
            }
        end
    end
    return rows
end

-- Mastercraft's "Send materials to an alt" box sits right of the mailbox. We go under it, never over it.
local function FindMastercraft()
    if mcPanel then return mcPanel end
    if not UIParent or not UIParent.GetChildren then return nil end
    for _, f in ipairs({ UIParent:GetChildren() }) do
        if type(f) == "table" and rawget(f, "mcCovers") ~= nil and type(rawget(f, "buttons")) == "table" and rawget(f, "title") then
            mcPanel = f
            local function Again() if panel and panel:IsShown() and ns.PositionMailPanel then ns.PositionMailPanel() end end
            f:HookScript("OnShow", Again)
            f:HookScript("OnHide", Again)
            return f
        end
    end
end

function ns.PositionMailPanel()
    if not panel or not MailFrame then return end
    panel:ClearAllPoints()
    local mc = FindMastercraft()
    if mc and mc:IsShown() then
        panel:SetPoint("TOPLEFT", mc, "BOTTOMLEFT", 0, -6)
    else
        local letter = OpenMailFrame and OpenMailFrame:IsShown() and OpenMailFrame or nil
        panel:SetPoint("TOPLEFT", letter or MailFrame, "TOPRIGHT", 8, -2)
    end
end

-- Look and feel: the dark/gold of the main window (UI.lua shares its helpers through ns.Skin).
local function BuildPanel()
    local S = ns.Skin
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(310, 60)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    S.Tex(f, "BACKGROUND", S.C.bg):SetAllPoints()
    S.Border(f, S.C.border)
    local head = S.Tex(f, "ARTWORK", S.C.header)
    head:SetPoint("TOPLEFT", 1, -1); head:SetPoint("TOPRIGHT", -1, -1); head:SetHeight(24)
    f.title = S.Text(f, 12, S.C.gold)
    f.title:SetPoint("TOPLEFT", 10, -7)
    f.title:SetText("The Soggy Anvil - craft orders")
    local close = CreateFrame("Button", nil, f)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -5, -4)
    close.x = S.Text(close, 13, S.C.muted, "CENTER")
    close.x:SetPoint("CENTER")
    close.x:SetText("x")
    close:SetScript("OnClick", function() f:Hide(); f.closedByUser = true end)
    close:SetScript("OnEnter", function(self) self.x:SetTextColor(1, 0.4, 0.4) end)
    close:SetScript("OnLeave", function(self) self.x:SetTextColor(S.C.muted[1], S.C.muted[2], S.C.muted[3]) end)
    f.hint = S.Text(f, 10, S.C.muted)
    f.hint:SetPoint("BOTTOMLEFT", 10, 7)
    f.hint:SetText("Open Send Mail, then click a row")
    f.buttons = {}
    MailFrame:HookScript("OnHide", function() f:Hide() end)
    if OpenMailFrame and OpenMailFrame.HookScript then
        OpenMailFrame:HookScript("OnShow", function() if f:IsShown() then ns.PositionMailPanel() end end)
        OpenMailFrame:HookScript("OnHide", function() if f:IsShown() then ns.PositionMailPanel() end end)
    end
    return f
end

local function RowButton(parent, i)
    local S = ns.Skin
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(24)
    b:SetPoint("TOPLEFT", 8, -30 - (i - 1) * 28)
    b:SetPoint("TOPRIGHT", -8, -30 - (i - 1) * 28)
    b.bg = S.Tex(b, "BACKGROUND", { 0.13, 0.10, 0.07, 1 })
    b.bg:SetAllPoints()
    S.Border(b, S.C.border)
    b.label = S.Text(b, 11, S.C.text)
    b.label:SetPoint("LEFT", 8, 0)
    b.label:SetPoint("RIGHT", -20, 0)
    b.arrow = S.Text(b, 12, S.C.gold, "RIGHT")
    b.arrow:SetPoint("RIGHT", -8, 0)
    b.arrow:SetText(">")
    b:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(0.20, 0.15, 0.09, 1)
        self:SetBorderColor(S.C.gold[1], S.C.gold[2], S.C.gold[3])
    end)
    b:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(0.13, 0.10, 0.07, 1)
        self:SetBorderColor(S.C.border[1], S.C.border[2], S.C.border[3])
    end)
    b:SetScript("OnClick", function(self) if self.click then self.click() end end)
    return b
end

function ns.RefreshMailPanel()
    if not MailOpen() or not ns.Skin or not ns.DB or not ns.DB() then
        if panel then panel:Hide() end
        return
    end
    local rows = MailRows()
    if #rows == 0 then
        if panel then panel:Hide() end
        return
    end
    panel = panel or BuildPanel()
    if panel.closedByUser then return end
    for i, r in ipairs(rows) do
        local b = panel.buttons[i] or RowButton(panel, i)
        panel.buttons[i] = b
        local name = "|cffffc75c" .. DisplayName(r.who) .. "|r"
        b.label:SetText(name .. "  |cff998a75-|r  " .. (r.ready and r.text or ("|cff998a75" .. r.text .. "|r")))
        b.click = r.click
        b:Show()
    end
    for i = #rows + 1, #panel.buttons do panel.buttons[i]:Hide() end
    panel:SetHeight(30 + #rows * 28 + 22)
    ns.PositionMailPanel()
    panel:Show()
end

-- Fill in a money mail; onSent runs once it's actually sent (bounties use this).
function ns.MailMoney(name, subject, money, onSent) FillMail(name, subject, nil, "money", nil, "", money, onSent) end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("MAIL_SHOW")
ev:RegisterEvent("MAIL_CLOSED")
ev:RegisterEvent("MAIL_SEND_SUCCESS")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SHOW" then
        if panel then panel.closedByUser = nil end
        -- a moment later, so Mastercraft's box (if any) is placed first; again in case it shows up late
        C_Timer.After(0.4, ns.RefreshMailPanel)
        C_Timer.After(1.5, function() if panel and panel:IsShown() then ns.PositionMailPanel() end end)
    elseif event == "MAIL_CLOSED" then
        if panel then panel:Hide() end
        pending = nil
    elseif event == "MAIL_SEND_SUCCESS" then
        local p = pending
        pending = nil
        if not p or GetTime() - p.at > 600 then return end
        -- only the mail we filled: same person and our subject (not another mail to them sent meanwhile)
        if lastSendTo and lastSendTo:lower() ~= p.name:lower() then return end
        if lastSendSubject and lastSendSubject ~= p.subject then return end
        if p.onSent then p.onSent(); return end
        local o = Orders()[p.id]
        if not o then return end
        if p.kind == "item" and ACTIVE[o.status] and o.status ~= SENT then
            ns.SetOrderStatus(p.id, SENT, true)
            ns.Print(("Order marked as mailed - %s will be told."):format(DisplayName(o.from)))
        elseif p.kind == "mats" then
            o.matsSent = true
            ns.Print("Materials mailed.")
        elseif p.kind == "pay" and not o.paid then
            ns.SetOrderPaid(p.id, true)
            ns.Print(("Payment sent - the order is marked as paid and %s will see it."):format(DisplayName(o.by)))
        end
        ns.Debounce("mailpanel", 0.5, ns.RefreshMailPanel)
    elseif event == "BAG_UPDATE_DELAYED" then
        if panel and panel:IsShown() then ns.Debounce("mailpanel", 0.5, ns.RefreshMailPanel) end
    end
end)

-- Remember who the last mail was sent to (and its subject), so only the mail we filled marks an order as mailed.
if type(SendMail) == "function" and hooksecurefunc then
    hooksecurefunc("SendMail", function(to, subject)
        if type(to) == "string" then lastSendTo = to end
        lastSendSubject = type(subject) == "string" and subject or nil
    end)
end
