local ADDON, ns = ...

-- A round button on the edge of the minimap. Drag it to move it around the edge.
-- Left-click: open/close the window. Right-click: sync with guild.

local button
local atan2 = math.atan2 or math.atan -- (math.atan2 in WoW; newer Lua only has math.atan)

local function Settings()
    local db = ns.DB()
    db.minimap = db.minimap or { angle = 200, hide = false }
    return db.minimap
end

local function UpdatePosition()
    local angle = math.rad(Settings().angle or 200)
    local r = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    Settings().angle = math.deg(atan2(py - my, px - mx)) % 360
    UpdatePosition()
end

function ns.CreateMinimapButton()
    if button then return end
    button = CreateFrame("Button", "SoggyAnvilMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then
            ns.Sync()
            ns.Print("Asking guild for updates...")
        else
            ns.ToggleUI()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", OnDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("The Soggy Anvil")
        local waiting = ns.OrdersWaiting and ns.OrdersWaiting() or 0
        if waiting > 0 then
            GameTooltip:AddLine(("%d craft order%s waiting on you"):format(waiting, waiting == 1 and "" or "s"), 1, 0.5, 0.25)
        end
        GameTooltip:AddLine("Left-click: open recipe browser", 1, 1, 1)
        GameTooltip:AddLine("Right-click: sync with guild", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)

    UpdatePosition()
    button:SetShown(not Settings().hide)
end

function ns.ToggleMinimapButton()
    local s = Settings()
    s.hide = not s.hide
    if button then button:SetShown(not s.hide) end
    ns.Print(s.hide and "Minimap button hidden. Type /anvil minimap to show it again." or "Minimap button shown.")
end
