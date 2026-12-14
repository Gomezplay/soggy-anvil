-- The Soggy Anvil: turns a note written in markdown into the HTML that WoW's SimpleHTML frame shows
-- (the Read view of the Notes tab). SimpleHTML has three heading fonts, paragraphs and links, but only one
-- font per paragraph, so bold, italic, code and links are shown with colors instead.
-- Each line of the note becomes its own line on the page (like Obsidian), and a blank line leaves a gap.
-- Every color passes WCAG AA (4.5:1) on the notepad's page color (C.paper in UI.lua).
local ADDON, ns = ...

local NBSP = "\194\160" -- a space SimpleHTML doesn't trim, for indents
local INDENT = NBSP:rep(4)
local COLORS = {
    bold = "ffffffff", italic = "ffc9bfa8", code = "ff8fd18f", strike = "ff9a917f", link = "ff6fb3ff", quote = "ffa89f8c",
}
local BAR = "|TInterface\\Buttons\\WHITE8X8:%d:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t" -- height, width, r, g, b (0-255)
local BOX_OPEN = "|TInterface\\Buttons\\UI-CheckBox-Up:18:18|t"
local BOX_DONE = "|TInterface\\Buttons\\UI-CheckBox-Check:18:18|t"

local function Color(hex, s) return "|c" .. hex .. s .. "|r" end
local function Escape(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end

-- **bold**, *italic*, ~~strike~~, `code`, [text](url)
local function Inline(s)
    s = Escape(s)
    local codes = {} -- code spans are set aside first, so ** inside them stays as typed
    s = s:gsub("`([^`]+)`", function(c) codes[#codes + 1] = c; return "\1" .. #codes .. "\1" end)
    s = s:gsub("%*%*(.-)%*%*", function(t) return Color(COLORS.bold, t) end)
    s = s:gsub("~~(.-)~~", function(t) return Color(COLORS.strike, t) end)
    s = s:gsub("%*([^%*]+)%*", function(t) return Color(COLORS.italic, t) end)
    s = s:gsub("%[([^%]]+)%]%(([^%)]+)%)", function(t) return Color(COLORS.link, t) end)
    s = s:gsub("\1(%d+)\1", function(i) return Color(COLORS.code, codes[tonumber(i)]) end)
    return s
end

-- Task checkboxes link to "task:<line number>", so a click can tick that line in the note.
function ns.MarkdownToHTML(text, width)
    local out, inCode, n = {}, false, 0
    local function Add(s, tag) tag = tag or "p"; out[#out + 1] = ("<%s>%s</%s>"):format(tag, s, tag) end
    for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
        n = n + 1
        local bare = line:gsub("%s", "")
        if line:match("^%s*```") then
            inCode = not inCode
        elseif inCode then
            Add(line == "" and NBSP or Color(COLORS.code, (Escape(line):gsub(" ", NBSP))))
        elseif bare == "" then
            out[#out + 1] = "<br/>"
        elseif bare:match("^%-%-%-+$") or bare:match("^%*%*%*+$") or bare:match("^___+$") then
            Add(BAR:format(1, math.max(40, (width or 400) - 12), 120, 100, 70))
        else
            local hashes, title = line:match("^%s*(#+)%s+(.*)$")
            local tIndent, tick, task = line:match("^(%s*)[-*+]%s+%[([ xX])%]%s*(.*)$")
            local bIndent, item = line:match("^(%s*)[-*+]%s+(.*)$")
            local oIndent, num, oItem = line:match("^(%s*)(%d+)[.)]%s+(.*)$")
            local quote = line:match("^%s*>%s?(.*)$")
            if hashes then
                local level = math.min(#hashes, 3)
                -- a gap above big headings, so sections stand apart (SimpleHTML has no margins)
                if level < 3 and #out > 0 and out[#out] ~= "<br/>" then out[#out + 1] = "<br/>" end
                Add(Inline(title), "h" .. level)
            elseif tick then
                local done = tick ~= " "
                Add(INDENT:rep(math.floor(#tIndent / 2)) .. ('<a href="task:%d">%s</a> '):format(n, done and BOX_DONE or BOX_OPEN)
                    .. (done and Color(COLORS.strike, Escape(task)) or Inline(task)))
            elseif bIndent then
                Add(INDENT:rep(math.floor(#bIndent / 2)) .. NBSP .. "\226\128\162" .. NBSP .. NBSP .. Inline(item)) -- a bullet
            elseif oIndent then
                Add(INDENT:rep(math.floor(#oIndent / 2)) .. NBSP .. num .. "." .. NBSP .. Inline(oItem))
            elseif quote then
                Add(BAR:format(16, 3, 200, 160, 80) .. NBSP .. NBSP .. Color(COLORS.quote, Inline(quote)))
            else
                Add(Inline(line:match("^%s*(.-)%s*$")))
            end
        end
    end
    return "<html><body>" .. table.concat(out) .. "</body></html>"
end

-- Tick or untick the checkbox on line n of a note; returns the new note.
function ns.ToggleTask(text, n)
    local lines = {}
    for line in ((text or "") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    if lines[n] then
        lines[n] = lines[n]:gsub("%[([ xX])%]", function(c) return c == " " and "[x]" or "[ ]" end, 1)
    end
    return table.concat(lines, "\n")
end
