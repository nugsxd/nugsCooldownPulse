--------------------------------------------------------------------------------
-- nugsUI
-- Copyright (c) 2026 nugs. All Rights Reserved.
--
-- The settings window, done once for every nugs addon.
--
-- CANONICAL COPY: shared\nugsUI.lua in the workspace.
-- Do not edit the copy inside an addon. Edit this file and run:
--     node sync-shared.js
--
-- The shapes and icons come from nugsUI.blp, drawn by shared-art\ui-sheet.js.
--------------------------------------------------------------------------------
-- WHAT IT GIVES YOU
--
--   local Kit = ns.Kit
--   local win = Kit.Window({
--       name = "nugsMeterOptions",  title = "nugsMeter",  version = "0.5.0",
--       icon = "Interface\\AddOns\\nugsMeter\\icon",
--       width = 1000, height = 640,  sideWidth = 320,
--       changed = function() end,       -- after any setting is changed
--       refreshed = function() end,     -- after the page has redrawn itself
--   })
--   local page = win:Page({ key = "bars", label = "Bars", icon = "bars", title = "Bars",
--                           subtitle = "How every bar looks." })
--   local card = page:Card("Shape")
--   card:Slider({ label = "Bar height", min = 10, max = 40, step = 1, get = f, set = f })
--
-- A PAGE is a stack of CARDS, a card is a stack of ROWS. Every row takes:
--   label, desc      the name, and one short plain sentence under it (optional)
--   get, set         read and write the setting
--   default          a function returning the default; the row then offers to go back
--   show             a function; the row is there only while it returns true
--   grey             a function; the row is there but cannot be used while it is true
--
-- Rows: Switch, Slider, Segment, Dropdown, Color, Input, TextArea, Button, Buttons, Note,
-- Custom. Each one's own options are described above it.
--
-- An addon whose window edits ONE THING FROM A LIST (an alert, an aura) puts the list in
-- the rail and its pages across the top:
--
--   local win = Kit.Window({ ..., tabs = true, railWidth = 250,
--                            heading = function() return thing.name, "what it does" end })
--   local body = win:RailBody()          -- call after every win:Foot
--   local row = Kit.ListRow(content, { toggle = true })
--
-- Page options: side = false (this page does without the side panel and gets its room),
-- fill = true (no cards: draw in page.body yourself, page.onRefresh redraws it).
--
-- Loose pieces: Button, Toggle, Field, TextArea, Scroll, ListRow, ListHead, Menu, Popup,
-- MoveBar, PickColor, ShowTip, Round, Pill, Panel, Shadow, Glyph, Text, OnEscape, GameSettings.
--
-- Nothing here is a Blizzard template: those get renamed and reskinned between
-- expansions, and retail and WoW Forever do not agree on which ones exist.
--------------------------------------------------------------------------------

local ADDON_NAME, ns = ...

local Kit = {}
ns.Kit = Kit

local SHEET = "Interface\\AddOns\\" .. ADDON_NAME .. "\\nugsUI"
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

--------------------------------------------------------------------------------
-- Colours
-- A cool near-black, stepping lighter as things come towards you: window, card,
-- control, control under the mouse. One accent, used only for "on", "chosen" and
-- "this much" - when everything is blue, blue means nothing.
--------------------------------------------------------------------------------
local C = {
    window  = { 0.055, 0.062, 0.078, 0.985 },
    rail    = { 0.038, 0.043, 0.055, 1 },
    card    = { 0.086, 0.097, 0.120, 1 },
    cardRim = { 0.130, 0.146, 0.178, 1 },
    well    = { 0.050, 0.057, 0.072, 1 },     -- sunk: fields, segment tracks
    control = { 0.140, 0.158, 0.194, 1 },     -- raised: buttons, the chosen segment
    hover   = { 0.190, 0.213, 0.258, 1 },
    rim     = { 0.190, 0.212, 0.255, 1 },
    line    = { 1, 1, 1, 0.055 },
    accent  = { 0.35, 0.72, 1.00, 1 },
    text    = { 0.90, 0.92, 0.95, 1 },
    sub     = { 0.56, 0.60, 0.67, 1 },
    faint   = { 0.40, 0.44, 0.51, 1 },
    danger  = { 0.96, 0.42, 0.40, 1 },
    onAccent = { 0.03, 0.08, 0.13, 1 },
}
Kit.C = C

--------------------------------------------------------------------------------
-- The art sheet. Same order as CELLS in shared-art\ui-sheet.js.
--------------------------------------------------------------------------------
local CELL = {
    corner = 0, disc = 1, shadow = 2, glow = 3, check = 4, chevron = 5, close = 6, plus = 7,
    minus = 8, revert = 9, lock = 10, unlock = 11, windows = 12, bars = 13, text = 14, tune = 15,
    list = 16, trash = 17, cornerS = 18,
    chevronR = 19, search = 20, play = 21, sound = 22, info = 23, user = 24, users = 25, share = 26,
    import = 27, copy = 28, up = 29, down = 30, eye = 31, clock = 32, move = 33, grid = 34, star = 35,
    bell = 36, target = 37, layers = 38, drop = 39, shield = 40, bolt = 41, power = 42, pencil = 43,
}
Kit.CELL = CELL

-- Where a cell's picture is, without the 4 clear pixels round it.
local function CellRect(name)
    local i = CELL[name]
    local x, y = (i % 8) * 64, floor(i / 8) * 64
    if name == "cornerS" then return (x + 20) / 512, (x + 32) / 512, (y + 20) / 512, (y + 32) / 512 end
    return (x + 4) / 512, (x + 60) / 512, (y + 4) / 512, (y + 60) / 512
end

local function Glyph(parent, name, size, color, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetTexture(SHEET)
    t:SetTexCoord(CellRect(name))
    t:SetSize(size, size)
    t:SetVertexColor(unpack(color or C.text))
    function t:SetGlyph(n) self:SetTexCoord(CellRect(n)) end
    return t
end
Kit.Glyph = Glyph

--------------------------------------------------------------------------------
-- Moving things. One driver for the lot, asleep whenever nothing is moving.
--
-- Tween(owner, key, to, seconds, apply): walks owner[key] to `to`, calling apply(v)
-- each frame. A frame nobody can see goes straight there, so a window never opens
-- half way through an animation it started while closed.
--------------------------------------------------------------------------------
local moving = {}
local driver = CreateFrame("Frame")
driver:Hide()

local function Tween(owner, key, to, seconds, apply)
    local slot = tostring(owner) .. key
    local from = owner[key]
    if from == nil or from == to or not (owner.IsVisible and owner:IsVisible()) then
        owner[key] = to
        moving[slot] = nil
        apply(to)
        return
    end
    moving[slot] = { owner = owner, key = key, from = from, to = to, t = 0, len = seconds, apply = apply }
    -- Now, not on the next frame: a window fading in would flash at full strength first.
    apply(from)
    driver:Show()
end
Kit.Tween = Tween

-- Listed first, then walked: apply() can start or stop others. Hiding a window from it
-- fires OnLeave on the button under the mouse, which starts one of its own, and a table
-- may not gain an entry while pairs() is going through it.
local slots = {}
driver:SetScript("OnUpdate", function(self, elapsed)
    local n = 0
    for slot in pairs(moving) do n = n + 1; slots[n] = slot end
    for i = 1, n do
        local slot = slots[i]
        local m = moving[slot]
        slots[i] = nil
        if m then
            m.t = m.t + (elapsed or 0)
            local p = min(1, m.t / m.len)
            local eased = 1 - (1 - p) ^ 3          -- quick off the mark, gentle to stop
            local v = m.from + (m.to - m.from) * eased
            if p >= 1 then v = m.to; moving[slot] = nil end
            m.owner[m.key] = v
            m.apply(v)
        end
    end
    if not next(moving) then self:Hide() end
end)

local function Mix(a, b, t)
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t,
           (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * t
end

--------------------------------------------------------------------------------
-- Rounded boxes
--
-- Four corners cut from the sheet and three plain strips between them. The game's own
-- nine-slice would do it with one texture, but it draws a corner at the size it was
-- painted, and these need to be painted big and drawn small to be crisp on a 4K screen.
--------------------------------------------------------------------------------
local hairline = 1
local rimmed = {}

-- The game moves each texture's edges on to whole pixels, each on its own, which can
-- leave a one-pixel gap between two that share an edge. Off, a shared edge is shared.
local function Unsnap(tex)
    if tex.SetSnapToPixelGrid and tex.SetTexelSnappingBias then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
    return tex
end

-- One physical pixel, or two on a very dense screen, in interface units.
local function MeasureHairline()
    local _, high = 768, 768
    if GetPhysicalScreenSize then _, high = GetPhysicalScreenSize() end
    local scale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    if not high or high <= 0 or not scale or scale <= 0 then return 1 end
    return 768 / high / scale * (high >= 2000 and 2 or 1)
end

-- `rel` is what the box covers (the frame itself unless given), pulled in by `inset`.
local function Round(frame, radius, color, layer, sub, rel, inset)
    rel, layer, sub, inset = rel or frame, layer or "BACKGROUND", sub or 0, inset or 0
    local l, r, t, b = CellRect(radius <= 3 and "cornerS" or "corner")
    local box = { parts = {} }
    local function Part(sheet)
        local tex = frame:CreateTexture(nil, layer, nil, sub)
        if sheet then tex:SetTexture(SHEET) else tex:SetTexture("Interface\\Buttons\\WHITE8X8") end
        box.parts[#box.parts + 1] = tex
        return Unsnap(tex)
    end
    local tl, tr, bl, br = Part(true), Part(true), Part(true), Part(true)
    tl:SetTexCoord(l, r, t, b); tr:SetTexCoord(r, l, t, b)
    bl:SetTexCoord(l, r, b, t); br:SetTexCoord(r, l, b, t)
    local top, mid, bot = Part(), Part(), Part()
    -- The strips reach a sliver over the corners. An edge that falls exactly between two
    -- pixels can be rounded either way by the pieces on each side of it, and then neither
    -- draws there.
    local lap = 0.15
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT", -lap, 0); top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT", lap, 0)
    bot:SetPoint("TOPLEFT", bl, "TOPRIGHT", -lap, 0); bot:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT", lap, 0)
    mid:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, lap); mid:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT", 0, -lap)

    function box:SetInset(i, rad)
        for _, c in ipairs({ { tl, "TOPLEFT", i, -i }, { tr, "TOPRIGHT", -i, -i },
                             { bl, "BOTTOMLEFT", i, i }, { br, "BOTTOMRIGHT", -i, i } }) do
            c[1]:ClearAllPoints()
            c[1]:SetPoint(c[2], rel, c[2], c[3], c[4])
            c[1]:SetSize(rad, rad)
        end
    end
    function box:SetColor(cr, cg, cb, ca)
        for _, p in ipairs(self.parts) do p:SetVertexColor(cr, cg, cb, ca or 1) end
    end
    function box:SetShown(on) for _, p in ipairs(self.parts) do p:SetShown(on) end end
    box:SetInset(inset, radius)
    box:SetColor(unpack(color))
    return box
end
Kit.Round = Round

-- A bar with fully round ends, lying down or standing up. Two half discs and a strip:
-- made as a Round it has a seam along its whole length, which shows as a stripe as soon
-- as the bar is see-through, as everything greyed out is. `thick` is its thickness.
local function Pill(frame, thick, color, layer, sub, rel, upright)
    rel, layer, sub = rel or frame, layer or "BACKGROUND", sub or 0
    local l, r, t, b = CellRect("disc")
    local mx, my = (l + r) / 2, (t + b) / 2
    local pill = { parts = {} }
    local function Part(sheet)
        local tex = frame:CreateTexture(nil, layer, nil, sub)
        tex:SetTexture(sheet and SHEET or "Interface\\Buttons\\WHITE8X8")
        pill.parts[#pill.parts + 1] = tex
        return Unsnap(tex)
    end
    local one, two, mid = Part(true), Part(true), Part()
    local lap = 0.15
    if upright then
        one:SetTexCoord(l, r, t, my); two:SetTexCoord(l, r, my, b)
        one:SetPoint("TOPLEFT", rel); one:SetPoint("TOPRIGHT", rel); one:SetHeight(thick / 2)
        two:SetPoint("BOTTOMLEFT", rel); two:SetPoint("BOTTOMRIGHT", rel); two:SetHeight(thick / 2)
        mid:SetPoint("TOPLEFT", one, "BOTTOMLEFT", 0, lap); mid:SetPoint("BOTTOMRIGHT", two, "TOPRIGHT", 0, -lap)
    else
        one:SetTexCoord(l, mx, t, b); two:SetTexCoord(mx, r, t, b)
        one:SetPoint("TOPLEFT", rel); one:SetPoint("BOTTOMLEFT", rel); one:SetWidth(thick / 2)
        two:SetPoint("TOPRIGHT", rel); two:SetPoint("BOTTOMRIGHT", rel); two:SetWidth(thick / 2)
        mid:SetPoint("TOPLEFT", one, "TOPRIGHT", -lap, 0); mid:SetPoint("BOTTOMRIGHT", two, "BOTTOMLEFT", lap, 0)
    end
    function pill:SetColor(cr, cg, cb, ca)
        for _, p in ipairs(self.parts) do p:SetVertexColor(cr, cg, cb, ca or 1) end
    end
    function pill:SetShown(on) for _, p in ipairs(self.parts) do p:SetShown(on) end end
    pill:SetColor(unpack(color))
    return pill
end
Kit.Pill = Pill

-- A box with a hairline rim: the rim is a box, and the fill is one a pixel smaller on
-- top of it. So the fill has to be solid.
local function Panel(frame, radius, fill, rim, layer, sub, rel)
    sub = sub or 0
    local outer = Round(frame, radius, rim, layer, sub, rel)
    local inner = Round(frame, radius - hairline, fill, layer, sub + 1, rel, hairline)
    local p = { outer = outer, inner = inner, radius = radius }
    function p:SetFill(...) inner:SetColor(...) end
    function p:SetRim(...) outer:SetColor(...) end
    rimmed[#rimmed + 1] = p
    return p
end
Kit.Panel = Panel

-- Kept to whole pixels when the interface scale or the resolution changes.
local function UpdateHairline()
    local now = MeasureHairline()
    if abs(now - hairline) < 0.001 then return end
    hairline = now
    for _, p in ipairs(rimmed) do p.inner:SetInset(hairline, p.radius - hairline) end
end
hairline = MeasureHairline()

-- The scale is not settled while addons load, and an addon's own windows may use the
-- kit's panels without ever opening a kit window.
local scaleWatch = CreateFrame("Frame")
scaleWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
scaleWatch:RegisterEvent("UI_SCALE_CHANGED")
scaleWatch:RegisterEvent("DISPLAY_SIZE_CHANGED")
scaleWatch:SetScript("OnEvent", UpdateHairline)

local function Shadow(frame, spread, alpha, radius)
    local size = spread + radius
    local l, r, t, b = CellRect("shadow")
    local edge = 0.5 / 512
    local function Part(u1, u2, v1, v2)
        local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        tex:SetTexture(SHEET)
        tex:SetTexCoord(u1, u2, v1, v2)
        tex:SetVertexColor(0, 0, 0, alpha)
        return Unsnap(tex)
    end
    local tl, tr, bl, br = Part(l, r, t, b), Part(r, l, t, b), Part(l, r, b, t), Part(r, l, b, t)
    for _, c in ipairs({ { tl, "TOPLEFT", -1, 1 }, { tr, "TOPRIGHT", 1, 1 },
                         { bl, "BOTTOMLEFT", -1, -1 }, { br, "BOTTOMRIGHT", 1, -1 } }) do
        c[1]:SetSize(size, size)
        -- Lower than centred: light comes from above.
        c[1]:SetPoint(c[2], c[3] * spread, c[4] * spread - 6)
    end
    local top, bot = Part(r - edge, r, t, b), Part(r - edge, r, b, t)
    local left, right = Part(l, r, b - edge, b), Part(r, l, b - edge, b)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT"); top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    bot:SetPoint("TOPLEFT", bl, "TOPRIGHT"); bot:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT"); right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
end
Kit.Shadow = Shadow

--------------------------------------------------------------------------------
-- Text. The game's own font file at our sizes, so it reads as part of the game and
-- works in whatever language the client is in.
--------------------------------------------------------------------------------
local function FontPath()
    local path = GameFontNormal and GameFontNormal.GetFont and GameFontNormal:GetFont()
    return path or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local function Text(parent, text, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(FontPath(), size or 12, "")
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(unpack(color or C.text))
    fs:SetText(text or "")
    return fs
end
Kit.Text = Text

--------------------------------------------------------------------------------
-- Tooltip
--------------------------------------------------------------------------------
local function ShowTip(owner, title, lines, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
    if title then GameTooltip:AddLine(title, 1, 1, 1) end
    if type(lines) == "string" then lines = { lines } end
    for _, line in ipairs(lines or {}) do GameTooltip:AddLine(line, 0.72, 0.76, 0.82, true) end
    GameTooltip:Show()
end
Kit.ShowTip = ShowTip

--------------------------------------------------------------------------------
-- Button. kind: nil (quiet), "primary" (the one thing to do here), "danger" (goes
-- red under the mouse, for what cannot be undone), "ghost" (no box until hovered).
--------------------------------------------------------------------------------
function Kit.Button(parent, text, w, h, onClick, kind)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    local rest, over = C.control, C.hover
    local ink, inkOver = C.text, { 1, 1, 1, 1 }
    if kind == "primary" then
        rest, over = C.accent, { 0.52, 0.80, 1.00, 1 }
        ink, inkOver = C.onAccent, C.onAccent
    elseif kind == "danger" then
        over, inkOver = { 0.32, 0.13, 0.14, 1 }, { 1.00, 0.62, 0.60, 1 }
    elseif kind == "ghost" then
        rest = { C.control[1], C.control[2], C.control[3], 0 }
        ink = C.sub
    end
    local box = Round(b, 6, rest)
    b.text = Text(b, text, 11.5, ink)
    b.text:SetPoint("CENTER")
    b.text:SetJustifyH("CENTER")

    -- Greyed is a colour of its own, not the button made see-through: the pieces a round
    -- corner is built from lap over each other, and that shows as lines through a
    -- see-through one.
    local off = kind == "ghost" and rest or { Mix(C.card, C.control, 0.45) }
    local function Paint(v)
        if b.greyed then
            box:SetColor(unpack(off))
            b.text:SetTextColor(unpack(C.faint))
            if b.glyph then b.glyph:SetVertexColor(unpack(C.faint)) end
            return
        end
        box:SetColor(Mix(rest, over, v))
        b.text:SetTextColor(Mix(ink, inkOver, v))
        if b.glyph then b.glyph:SetVertexColor(Mix(ink, inkOver, v)) end
    end
    b._hot = 0
    b:SetScript("OnEnter", function(self)
        if not self.greyed then Tween(self, "_hot", 1, 0.12, Paint) end
        if self.tip then ShowTip(self, self.tipTitle, self.tip) end
    end)
    b:SetScript("OnLeave", function(self)
        Tween(self, "_hot", 0, 0.18, Paint)
        GameTooltip:Hide()
    end)
    b:SetScript("OnMouseDown", function(self) if not self.greyed then self.text:SetPoint("CENTER", self.shift or 0, -1) end end)
    b:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", self.shift or 0, 0) end)
    b:SetScript("OnClick", onClick)

    function b:SetLabel(t) self.text:SetText(t) end
    function b:SetGrey(grey)
        self.greyed = grey and true or false
        if grey then self:Disable() else self:Enable() end
        if grey then Tween(self, "_hot", 0, 0, Paint) end
        Paint(self._hot)
    end
    -- An icon before the words; with no words, on its own in the middle.
    function b:SetIcon(name, size)
        size = size or 12
        if not self.glyph then self.glyph = Glyph(self, name, size, ink) end
        self.glyph:SetGlyph(name)
        self.glyph:ClearAllPoints()
        if (self.text:GetText() or "") == "" then
            self.glyph:SetPoint("CENTER")
        else
            self.shift = (size + 6) / 2
            self.text:SetPoint("CENTER", self.shift, 0)
            self.glyph:SetPoint("RIGHT", self.text, "LEFT", -6, 0)
        end
        return self
    end
    return b
end

--------------------------------------------------------------------------------
-- Popup list, used by every dropdown and menu.
--
-- Closes on a pick, on a click anywhere else, and on Escape - and Escape closes only
-- the list, not the window behind it.
--
-- Items: { text, func, checked, disabled, title = true, divider = true,
--          texture = path  (the row shows a bar drawn in that texture),
--          font = path     (the row's text is drawn in that font),
--          icon = texture  (a small picture before the text, such as a spell's),
--          indent = true   (belongs to the row above it),
--          tip = lines     (shown under the mouse),
--          aside = { icon = "play", func, tip }  (a small button at the end of the row
--                          that acts without picking the row or closing the list),
--          keepOpen = true (a tick list: the list stays, and is read again after each) }
--
-- The list itself may be a function returning the items, which keepOpen needs.
--
-- Media lists show themselves because picking a texture or a font from its name alone
-- is guesswork. A LibSharedMedia pack can put dozens of entries in one list, so past
-- MENU_MAX it scrolls with the wheel, and opens scrolled to the current choice.
--------------------------------------------------------------------------------
local Menu = {}
Kit.Menu = Menu

local MENU_ROW, MENU_MEDIA, MENU_PAD, MENU_MIN, MENU_MAX, MENU_BAR = 24, 26, 5, 150, 400, 74
local menu, catcher, mScroll, mContent, mThumb
-- Heights are kept rather than read back with GetHeight: on the first open the scroll
-- frame was made a moment ago, has had no layout pass, and measures 0.
local viewH, listH = 0, 0
local mRows = {}

-- SetPropagateKeyboardInput is protected in combat, and a blocked call taints rather
-- than raising an error.
local function SafePropagate(frame, value)
    if InCombatLockdown() then return end
    frame:SetPropagateKeyboardInput(value)
end

-- Escape runs `fn(frame)` and goes no further, so it closes this and not the window
-- behind it. Every other key passes through.
--
-- Never at the price of the keyboard: a frame that listens without passing keys on
-- swallows all of them, and passing them on cannot be switched on in combat. A frame
-- first shown mid-fight stays deaf until it is shown again.
--
-- Call it after any SetScript("OnShow" / "OnHide") of your own, which would undo it.
function Kit.OnEscape(frame, fn)
    frame:EnableKeyboard(false)
    frame:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            SafePropagate(self, false)
            fn(self)
        else
            SafePropagate(self, true)
        end
    end)
    local function Listen(self)
        -- Put back on show as well as on hide: an Escape landing just as combat starts
        -- skips the one on hide, and the next showing would swallow every key.
        SafePropagate(self, true)
        if self.kitListening or InCombatLockdown() then return end
        self.kitListening = true
        self:EnableKeyboard(true)
    end
    frame:HookScript("OnShow", Listen)
    frame:HookScript("OnHide", function(self) SafePropagate(self, true) end)
    if frame:IsShown() then Listen(frame) end
end

local function BuildMenu()
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(100)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnClick", function() Menu.Close() end)
    catcher:Hide()

    menu = CreateFrame("Frame", ADDON_NAME .. "Menu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(120)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    Shadow(menu, 14, 0.55, 8)
    Panel(menu, 8, { 0.098, 0.111, 0.138, 1 }, C.rim)

    mScroll = CreateFrame("ScrollFrame", nil, menu)
    mScroll:SetPoint("TOPLEFT", 0, -MENU_PAD)
    mScroll:SetPoint("BOTTOMRIGHT", 0, MENU_PAD)
    mContent = CreateFrame("Frame", nil, mScroll)
    mContent:SetSize(MENU_MIN, 1)
    mScroll:SetScrollChild(mContent)
    mThumb = menu:CreateTexture(nil, "OVERLAY")
    mThumb:SetWidth(3)
    mThumb:SetColorTexture(1, 1, 1, 0.22)
    mThumb:Hide()
    menu:EnableMouseWheel(true)
    menu:SetScript("OnMouseWheel", function(_, delta) Menu.Scroll(-delta * MENU_ROW * 3) end)

    menu:SetScript("OnShow", function() catcher:Show() end)
    menu:SetScript("OnHide", function(self)
        catcher:Hide()
        self.owner = nil
        GameTooltip:Hide()
    end)
    Kit.OnEscape(menu, function() Menu.Close() end)
    -- Closes with whatever opened it.
    menu:SetScript("OnUpdate", function(self)
        if self.owner and not self.owner:IsVisible() then Menu.Close() end
    end)
    menu:Hide()
end

local function MenuRow(i)
    local row = mRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, mContent)
    row:SetHeight(MENU_ROW)
    row.area = row:CreateTexture(nil, "BACKGROUND")
    row.area:SetColorTexture(0, 0, 0, 0)
    row.area:SetPoint("TOPLEFT", MENU_PAD, 0)
    row.area:SetPoint("BOTTOMRIGHT", -MENU_PAD, 0)
    row.hl = Round(row, 5, C.hover, "BACKGROUND", 1, row.area)
    row.hl:SetShown(false)
    row.check = Glyph(row, "check", 11, C.accent)
    row.check:SetPoint("LEFT", 11, 0)
    row.preview = CreateFrame("StatusBar", nil, row)
    row.preview:SetPoint("LEFT", 28, 0)
    row.preview:SetSize(MENU_BAR, 13)
    row.preview:SetMinMaxValues(0, 1)
    row.preview:SetValue(1)
    row.preview:SetStatusBarColor(unpack(C.accent))
    row.preview:Hide()
    row.text = Text(row, "", 12)
    row.text:SetWordWrap(false)
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetPoint("LEFT", 10, 0)
    row.line:SetPoint("RIGHT", -10, 0)
    row.line:SetHeight(1)
    row.line:SetColorTexture(1, 1, 1, 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon:Hide()

    row.aside = CreateFrame("Button", nil, row)
    row.aside:SetSize(26, MENU_ROW)
    row.aside:SetPoint("RIGHT", -MENU_PAD, 0)
    row.aside.glyph = Glyph(row.aside, "play", 11, C.sub)
    row.aside.glyph:SetPoint("CENTER")
    row.aside:SetScript("OnEnter", function(self)
        self.glyph:SetVertexColor(1, 1, 1)
        row.hl:SetShown(true)
        if row.item.aside.tip then ShowTip(self, nil, row.item.aside.tip) end
    end)
    row.aside:SetScript("OnLeave", function(self)
        self.glyph:SetVertexColor(unpack(C.sub))
        row.hl:SetShown(false)
        GameTooltip:Hide()
    end)
    row.aside:SetScript("OnClick", function() row.item.aside.func() end)
    row.aside:Hide()

    row:SetScript("OnEnter", function(self)
        local item = self.item
        if item and item.func and not item.disabled then self.hl:SetShown(true) end
        if item and item.tip then ShowTip(self, item.text, item.tip, "ANCHOR_RIGHT") end
    end)
    row:SetScript("OnLeave", function(self)
        self.hl:SetShown(false)
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function(self)
        local item = self.item
        if not item or item.disabled or not item.func then return end
        if item.keepOpen then
            item.func()
            if menu:IsShown() then
                Menu.Again()
                self.hl:SetShown(self:IsMouseOver())
            end
            return
        end
        Menu.Close()
        item.func()
    end)
    mRows[i] = row
    return row
end

function Menu.Scroll(by)
    if not mScroll then return end
    local most = max(0, listH - viewH)
    local v = max(0, min(most, (mScroll:GetVerticalScroll() or 0) + by))
    mScroll:SetVerticalScroll(v)
    if most > 0 then
        local h = max(16, viewH * viewH / listH)
        mThumb:ClearAllPoints()
        mThumb:SetHeight(h)
        mThumb:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -2, -MENU_PAD - (viewH - h) * v / most)
        mThumb:Show()
    else
        mThumb:Hide()
    end
end

function Menu.IsOpen() return menu and menu:IsShown() end
function Menu.Close() if menu then menu:Hide() end end

-- Draws the items and sizes the list to them. Returns where the first ticked one is.
local function Fill(items, atLeast)
    local y, width, checkedY = 0, MENU_MIN, nil
    for i, item in ipairs(items) do
        local row = MenuRow(i)
        row.item = item
        row:ClearAllPoints()
        local h = item.divider and 9 or ((item.texture or item.font) and MENU_MEDIA or MENU_ROW)
        row:SetHeight(h)
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        row.line:SetShown(item.divider and true or false)
        row.check:SetShown(item.checked and true or false)
        row.hl:SetShown(false)
        if item.checked and not checkedY then checkedY = y end
        row.text:ClearAllPoints()
        row.text:SetPoint("RIGHT", -12, 0)
        if item.texture then
            row.preview:SetStatusBarTexture(item.texture)
            row.preview:Show()
            row.text:SetPoint("LEFT", row.preview, "RIGHT", 10, 0)
        else
            row.preview:Hide()
            local left = (item.title and 12 or 28) + (item.indent and 16 or 0)
            if item.icon then
                row.icon:SetTexture(item.icon)
                row.icon:SetPoint("LEFT", left, 0)
                left = left + 26
            end
            row.text:SetPoint("LEFT", left, 0)
        end
        row.icon:SetShown(item.icon and true or false)
        row.check:ClearAllPoints()
        row.check:SetPoint("LEFT", item.indent and 27 or 11, 0)
        row.aside:SetShown(item.aside and true or false)
        if item.aside then
            row.aside.glyph:SetGlyph(item.aside.icon or "play")
            row.text:SetPoint("RIGHT", -34, 0)
        end
        -- Rows are reused, so the plain font goes back first.
        row.text:SetFont(FontPath(), item.title and 10.5 or 12, "")
        row.text:SetText(item.text or "")
        if item.font then
            local ok, applied = pcall(row.text.SetFont, row.text, item.font, 13, "")
            if not ok or applied == false then
                row.text:SetFont(FontPath(), 12, "")
                row.text:SetText((item.text or "") .. " |cff888888(unavailable)|r")
            end
        end
        row.text:SetTextColor(unpack(item.title and C.sub or item.disabled and C.faint
                                     or item.checked and { 1, 1, 1 } or C.text))
        if not item.divider then
            local w = (row.text:GetStringWidth() or 0) + 44 + (item.texture and MENU_BAR + 10 or 0)
                      + (item.icon and 26 or 0) + (item.indent and 16 or 0) + (item.aside and 24 or 0)
            if w > width then width = w end
        end
        row:Show()
        y = y + h
    end
    for i = #items + 1, #mRows do mRows[i]:Hide() end

    width = max(min(width, 330), atLeast or 0)
    viewH, listH = min(y, MENU_MAX), y
    mContent:SetSize(width, max(1, y))
    menu:SetSize(width, viewH + MENU_PAD * 2)
    return checkedY
end

local function Read(items) return type(items) == "function" and items() or items end

-- A tick list after a tick: read again, still open, still scrolled to the same place.
function Menu.Again()
    Fill(Read(menu.items), max(menu.atLeast or 0, menu:GetWidth()))
    Menu.Scroll(0)
end

-- `atLeast`: no narrower than this, so a list matches the field it drops from.
function Menu.Open(owner, items, point, atLeast)
    if not menu then BuildMenu() end
    if menu:IsShown() and menu.owner == owner then
        Menu.Close()
        return
    end
    menu.items, menu.atLeast = items, atLeast
    local checkedY = Fill(Read(items), atLeast)
    mScroll:SetVerticalScroll(0)
    menu:ClearAllPoints()
    local below = (owner:GetBottom() or 0) * owner:GetEffectiveScale() / UIParent:GetEffectiveScale() - menu:GetHeight()
    if (point or "below") == "below" and below > 10 then
        menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
    else
        menu:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 4)
    end
    menu.owner = owner
    menu:Show()
    menu:Raise()
    menu._fade = 0
    Tween(menu, "_fade", 1, 0.12, function(v) menu:SetAlpha(v) end)
    -- Open on the current choice: in a long list it may be far down.
    Menu.Scroll(checkedY and max(0, checkedY - viewH / 2) or 0)
end

--------------------------------------------------------------------------------
-- The game's colour picker
--------------------------------------------------------------------------------
-- The picker calls these from its own OK and Cancel buttons and only closes itself
-- AFTER they return. An error in one would leave it stuck open with both doing nothing,
-- so the error is reported and the picker still closes.
local function Safely(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) end
    end
end

function Kit.PickColor(r, g, b, a, hasAlpha, apply)
    local function CurrentAlpha()
        if ColorPickerFrame.GetColorAlpha then
            local ok, v = pcall(ColorPickerFrame.GetColorAlpha, ColorPickerFrame)
            if ok and type(v) == "number" then return v end
        end
        if _G.OpacitySliderFrame then return 1 - _G.OpacitySliderFrame:GetValue() end
        return a or 1
    end
    local function OnChange()
        local nr, ng, nb = ColorPickerFrame:GetColorRGB()
        Safely(apply, nr, ng, nb, hasAlpha and CurrentAlpha() or a)
    end
    local info = {
        r = r, g = g, b = b,
        hasOpacity = hasAlpha,
        opacity    = hasAlpha and (a or 1) or nil,
        swatchFunc = OnChange,
        opacityFunc = OnChange,
        cancelFunc = function() Safely(apply, r, g, b, a) end,
    }
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow(info)
    else
        ColorPickerFrame.func        = info.swatchFunc
        ColorPickerFrame.opacityFunc = info.opacityFunc
        ColorPickerFrame.cancelFunc  = info.cancelFunc
        ColorPickerFrame.hasOpacity  = hasAlpha
        ColorPickerFrame.opacity     = hasAlpha and (1 - (a or 1)) or nil
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

--------------------------------------------------------------------------------
-- Scroll area
--
-- The content gets its width when it is made. Copying it over in OnSizeChanged is not
-- enough: that fires while the scroll frame still measures 0, copies the 0, and every
-- row comes out with no width - drawn, but with nothing to click.
--------------------------------------------------------------------------------
function Kit.Scroll(parent, contentWidth)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(contentWidth, 1)
    scroll:SetScrollChild(content)
    scroll.content = content
    scroll.target = 0

    -- Wider to grab than it looks.
    local thumb = CreateFrame("Button", nil, parent)
    thumb:SetWidth(12)
    local area = thumb:CreateTexture(nil, "BACKGROUND")
    area:SetColorTexture(0, 0, 0, 0)
    area:SetPoint("TOPRIGHT", -3, 0)
    area:SetPoint("BOTTOMRIGHT", -3, 0)
    area:SetWidth(4)
    local pill = Pill(thumb, 4, { 1, 1, 1, 0.14 }, "ARTWORK", 0, area, true)
    thumb._hot = 0
    local function Paint(v) pill:SetColor(1, 1, 1, 0.14 + 0.24 * v) end

    local function Most() return max(0, (content:GetHeight() or 1) - (scroll:GetHeight() or 1)) end
    local function Place()
        local viewHeight, most = scroll:GetHeight() or 1, Most()
        if scroll.onPlace then scroll.onPlace(scroll:GetVerticalScroll() or 0, most) end
        if most <= 0.5 then thumb:Hide() return end
        local h = max(28, viewHeight * viewHeight / (viewHeight + most))
        thumb:SetHeight(h)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 0, -(scroll:GetVerticalScroll() / most) * (viewHeight - h))
        thumb:Show()
    end
    local function Set(v)
        scroll:SetVerticalScroll(v)
        Place()
    end
    function scroll:Go(to, now)
        self.target = max(0, min(Most(), to))
        self._at = self:GetVerticalScroll() or 0
        Tween(self, "_at", self.target, now and 0.001 or 0.22, Set)
    end
    function scroll:UpdateBar()
        if (self:GetVerticalScroll() or 0) > Most() then
            self.target = Most()
            self:SetVerticalScroll(self.target)
        end
        Place()
    end
    scroll:EnableMouseWheel(true)
    -- From where it is heading, not where it has got to, so a fast wheel adds up.
    scroll:SetScript("OnMouseWheel", function(self, delta) self:Go(self.target - delta * 60) end)
    scroll:SetScript("OnSizeChanged", function(self) self:UpdateBar() end)

    local function CursorY()
        local _, y = GetCursorPosition()
        return y / thumb:GetEffectiveScale()
    end
    thumb:SetScript("OnEnter", function(self) Tween(self, "_hot", 1, 0.12, Paint) end)
    thumb:SetScript("OnLeave", function(self) if not self.grab then Tween(self, "_hot", 0, 0.18, Paint) end end)
    thumb:SetScript("OnMouseDown", function(self)
        self.grab, self.from = CursorY(), scroll:GetVerticalScroll() or 0
    end)
    thumb:SetScript("OnUpdate", function(self)
        if not self.grab then return end
        -- Asked every frame rather than trusting a mouse-up that may never arrive.
        if not IsMouseButtonDown("LeftButton") then
            self.grab = nil
            if not self:IsMouseOver() then Tween(self, "_hot", 0, 0.18, Paint) end
            return
        end
        local room = (scroll:GetHeight() or 1) - (self:GetHeight() or 1)
        if room <= 0 then return end
        local v = max(0, min(Most(), self.from + (self.grab - CursorY()) / room * Most()))
        scroll.target = v
        Set(v)
    end)
    thumb:SetScript("OnHide", function(self) self.grab = nil end)
    return scroll
end

--------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------
local PAD_X, PAD_Y = 16, 9
local CONTROL_GAP = 16

local function SameValue(a, b)
    if type(a) == "number" and type(b) == "number" then return abs(a - b) < 1e-4 end
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for i = 1, 4 do
        if abs((a[i] or 1) - (b[i] or 1)) > 1e-3 then return false end
    end
    return true
end

local Card = {}
Card.__index = Card

-- The frame every row is built on: name and sentence on the left, control on the right.
-- `controlW` is how much room the control wants; `below` puts it on its own line.
function Card:Row(o, controlW, controlH, below)
    local win = self.win
    local row = CreateFrame("Frame", nil, self.frame)
    row.opts, row.kitLabel, row.card = o, o.label, self
    row.controlW, row.controlH, row.below = controlW or 0, controlH or 0, below
    row:EnableMouse(true)

    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetPoint("TOPLEFT", PAD_X, 0)
    row.line:SetPoint("TOPRIGHT", -PAD_X, 0)
    row.line:SetHeight(hairline)
    row.line:SetColorTexture(unpack(C.line))

    if o.label then row.label = Text(row, o.label, 12.5, C.text) end
    if o.desc then
        row.desc = Text(row, o.desc, 11, C.sub)
        row.desc:SetSpacing(2)
        row.desc:SetWordWrap(true)
    end

    if o.default and o.set then
        local back = CreateFrame("Button", nil, row)
        back:SetSize(20, 20)
        back.glyph = Glyph(back, "revert", 12, C.sub)
        back.glyph:SetPoint("CENTER")
        back:SetScript("OnClick", function()
            local d = o.default()
            if type(d) == "table" then
                local t = o.get()
                for i = 1, 4 do t[i] = d[i] end
            else
                o.set(d)
            end
            GameTooltip:Hide()
            win:Changed()
        end)
        row.back = back
    end

    -- The way back shows only under the mouse. Moving on to the control leaves the row
    -- as far as the game is concerned, so ask where the mouse is, not which frame it left.
    local function Hover()
        if not row.back then return end
        local on = row.modified and not row.greyed and row:IsMouseOver()
        row.back:SetShown(on and true or false)
    end
    row.Hover = Hover
    row:SetScript("OnEnter", Hover)
    row:SetScript("OnLeave", Hover)
    function row:Watch(frame)
        frame:HookScript("OnEnter", Hover)
        frame:HookScript("OnLeave", Hover)
    end
    if row.back then
        row:Watch(row.back)
        row.back:HookScript("OnEnter", function(self)
            self.glyph:SetVertexColor(1, 1, 1)
            ShowTip(self, nil, "Back to the default")
        end)
        row.back:HookScript("OnLeave", function(self)
            self.glyph:SetVertexColor(unpack(C.sub))
            GameTooltip:Hide()
        end)
        row.back:Hide()
    end

    -- Places everything for this width and says how tall the row is.
    function row:Fit(width)
        local side = (not self.below) and self.controlW > 0 and self.controlW + CONTROL_GAP or 0
        local room = width - PAD_X * 2 - side
        local h = 0
        if self.label then
            self.label:ClearAllPoints()
            self.label:SetWidth(room - (self.back and side > 0 and 22 or 0))
            h = max(14, self.label:GetStringHeight() or 14)
        end
        local titleH = h
        if self.desc then
            self.desc:ClearAllPoints()
            self.desc:SetWidth(room)
            h = h + (h > 0 and 4 or 0) + max(12, self.desc:GetStringHeight() or 12)
        end
        local total
        if self.below then
            total = PAD_Y + h + (h > 0 and 9 or 0) + self.controlH + PAD_Y + 3
        else
            total = max(38, max(h, self.controlH) + PAD_Y * 2)
        end
        local top = self.below and PAD_Y + 1 or (total - h) / 2
        if self.label then self.label:SetPoint("TOPLEFT", PAD_X, -top) end
        if self.desc then self.desc:SetPoint("TOPLEFT", PAD_X, -top - (self.label and titleH + 4 or 0)) end
        if self.control then
            self.control:ClearAllPoints()
            if self.below then
                self.control:SetPoint("BOTTOMLEFT", PAD_X, PAD_Y + 3)
                self.control:SetPoint("BOTTOMRIGHT", -PAD_X, PAD_Y + 3)
            else
                self.control:SetPoint("RIGHT", -PAD_X, 0)
            end
        end
        if self.back then
            self.back:ClearAllPoints()
            if self.below then
                self.back:SetPoint("TOPRIGHT", -PAD_X + 4, -PAD_Y + 3)
            else
                self.back:SetPoint("RIGHT", -(PAD_X + self.controlW + 5), 0)
            end
        end
        return total
    end

    function row:Refresh()
        if o.grey then
            local grey = o.grey() and true or false
            if grey ~= self.greyed then
                self.greyed = grey
                if self.label then self.label:SetAlpha(grey and 0.45 or 1) end
                if self.desc then self.desc:SetAlpha(grey and 0.6 or 1) end
                if self.control then self.control:SetAlpha(grey and 0.35 or 1) end
                if self.SetGrey then self:SetGrey(grey) end
            end
        end
        if self.back then self.modified = not SameValue(o.get(), o.default()) end
        if self.Update then self:Update() end
        Hover()
    end

    self.rows[#self.rows + 1] = row
    return row
end

-- The switch by itself. toggle:SetOn(on) shows a state; what a click does is `onClick`.
-- `h` is its height, 20 unless given; 16 suits a list row.
function Kit.Toggle(parent, onClick, h)
    h = h or 20
    local w, gap = floor(h * 1.8 + 0.5), h * 0.15
    local dot = h - gap * 2
    local sw = CreateFrame("Button", nil, parent)
    sw:SetSize(w, h)
    local track = Pill(sw, h, C.control)
    local knob = Glyph(sw, "disc", dot, { 1, 1, 1, 1 })
    local OFF, ON = { 0.62, 0.66, 0.73, 1 }, { 1, 1, 1, 1 }
    local function Paint(v)
        local bed, dotted = { Mix(C.hover, C.accent, v) }, { Mix(OFF, ON, v) }
        -- Greyed in solid colours, like a button: see-through, the track shows its joins.
        if sw.greyed then
            bed = { Mix(C.card, bed, 0.35) }
            dotted = { Mix(bed, dotted, 0.4) }
        end
        track:SetColor(unpack(bed))
        knob:SetVertexColor(unpack(dotted))
        knob:ClearAllPoints()
        knob:SetPoint("LEFT", gap + (w - gap * 2 - dot) * v, 0)
    end
    sw:SetScript("OnClick", onClick)
    function sw:SetOn(on)
        self.isOn = on and true or false
        Tween(self, "_on", on and 1 or 0, 0.16, Paint)
    end
    function sw:SetGrey(grey)
        self.greyed = grey and true or false
        Paint(self._on or 0)
    end
    return sw
end

-- On or off. The whole row is the target, not just the small switch.
function Card:Switch(o)
    local row = self:Row(o, 36, 20)
    local sw = Kit.Toggle(row)
    row.control = sw
    local function Flip()
        if row.greyed then return end
        o.set(not o.get())
        self.win:Changed()
    end
    sw:SetScript("OnClick", Flip)
    row:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" and row:IsMouseOver() then Flip() end end)
    row:Watch(sw)
    function row:SetGrey(grey) sw:SetAlpha(1); sw:SetGrey(grey) end
    function row:Update() sw:SetOn(o.get()) end
    return row
end

-- A number: drag it or type it. `format` is a string.format pattern; `percent` shows
-- 0.85 as 85% and takes 85 back; `write` turns the number into its text itself (it must
-- start with the number, which is what is read back when somebody types). `commit` waits
-- for the mouse to be let go, for a setting that is slow to apply.
function Card:Slider(o)
    local row = self:Row(o, 214, 22)
    local win = self.win
    local holder = CreateFrame("Frame", nil, row)
    holder:SetSize(214, 22)
    row.control = holder

    local function Show(v)
        if o.write then return o.write(v) end
        if o.percent then return floor(v * 100 + 0.5) .. "%" end
        return string.format(o.format or "%d", v)
    end
    local function Snap(v)
        v = max(o.min, min(o.max, v))
        return tonumber(string.format("%.4f", floor(v / o.step + 0.5) * o.step))
    end

    local value = CreateFrame("EditBox", nil, holder)
    value:SetSize(50, 22)
    value:SetPoint("RIGHT", 0, 0)
    value:SetAutoFocus(false)
    value:SetFont(FontPath(), 11.5, "")
    value:SetJustifyH("CENTER")
    value:SetTextColor(unpack(C.text))
    local well = Panel(value, 6, C.well, C.cardRim)

    local sl = CreateFrame("Slider", nil, holder)
    sl:SetOrientation("HORIZONTAL")
    sl:SetPoint("LEFT", 0, 0)
    sl:SetPoint("RIGHT", value, "LEFT", -12, 0)
    sl:SetHeight(22)
    sl:EnableMouse(true)
    sl:SetMinMaxValues(o.min, o.max)
    sl:SetValueStep(o.step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    sl:SetThumbTexture(SHEET)
    local thumb = sl:GetThumbTexture()
    if thumb then
        thumb:SetTexCoord(CellRect("disc"))
        thumb:SetSize(14, 14)
        thumb:SetDrawLayer("OVERLAY", 2)
        thumb:SetVertexColor(1, 1, 1, 1)
    end
    local groove = sl:CreateTexture(nil, "BACKGROUND")
    groove:SetColorTexture(0, 0, 0, 0)
    groove:SetPoint("LEFT"); groove:SetPoint("RIGHT")
    groove:SetHeight(4)
    Pill(sl, 4, C.hover, "BACKGROUND", 1, groove)
    if thumb then
        local filled = sl:CreateTexture(nil, "BACKGROUND")
        filled:SetColorTexture(0, 0, 0, 0)
        filled:SetPoint("LEFT")
        filled:SetPoint("RIGHT", thumb, "CENTER")
        filled:SetHeight(4)
        Pill(sl, 4, C.accent, "ARTWORK", 0, filled)
        -- A ring in the card's own colour lifts the handle off the bar.
        local ring = Glyph(sl, "disc", 20, C.card, "OVERLAY", 1)
        ring:SetPoint("CENTER", thumb, "CENTER")
        sl._hot = 0
        local function Grow(v)
            thumb:SetSize(14 + 2 * v, 14 + 2 * v)
            ring:SetSize(20 + 2 * v, 20 + 2 * v)
        end
        sl:SetScript("OnEnter", function(self) if not row.greyed then Tween(self, "_hot", 1, 0.12, Grow) end end)
        sl:SetScript("OnLeave", function(self) Tween(self, "_hot", 0, 0.18, Grow) end)
    end

    local applying = false
    local function ShowValue(v)
        if value:HasFocus() then return end
        value:SetText(Show(v))
        value:SetCursorPosition(0)
    end
    sl:SetScript("OnValueChanged", function(_, v)
        if applying then return end
        v = Snap(v)
        if o.commit then
            row.pending = v
            ShowValue(v)
            return
        end
        if SameValue(v, o.get()) then return end
        o.set(v)
        ShowValue(v)
        win:Changed()
    end)
    if o.commit then
        sl:SetScript("OnMouseUp", function()
            local v = row.pending
            row.pending = nil
            if v and not SameValue(v, o.get()) then
                o.set(v)
                win:Changed()
            end
        end)
    end

    -- Typing counts on Enter and on clicking away, kept inside the slider's range.
    local function Commit(text)
        local now = o.get() or o.min
        local n = tonumber((text or ""):match("^%s*(-?%d*%.?%d+)"))
        -- Unchanged text is not a new number: 0.333 shown as 33% must not become 0.33.
        if n and text ~= Show(now) then
            if o.percent then n = n / 100 end
            n = Snap(n)
            if not SameValue(n, now) then
                o.set(n)
                win:Changed()
            end
        end
        value:SetText(Show(o.get()))
        value:SetCursorPosition(0)
    end
    value:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    value:SetScript("OnEscapePressed", function(self)
        self:SetText(Show(o.get()))
        self:ClearFocus()
    end)
    value:SetScript("OnEditFocusGained", function(self)
        well:SetRim(unpack(C.accent))
        self:HighlightText()
    end)
    value:SetScript("OnEditFocusLost", function(self)
        well:SetRim(unpack(C.cardRim))
        self:HighlightText(0, 0)
        Commit(self:GetText())
    end)
    row:Watch(sl)
    row:Watch(value)

    function row:Update()
        applying = true
        local v = o.get()
        sl:SetValue(v)
        ShowValue(v)
        applying = false
    end
    function row:SetGrey(grey)
        if grey then sl:Disable(); value:Disable() else sl:Enable(); value:Enable() end
    end
    return row
end

-- A few choices, all in view, the chosen one raised. options = { { key, label }, ... }.
-- `below` gives it the whole width on its own line, for when the labels are long.
function Card:Segment(o)
    local n = #o.options
    local widths, total = {}, 0
    local holder = CreateFrame("Frame", nil, self.frame)
    local buttons = {}
    for i, opt in ipairs(o.options) do
        local b = CreateFrame("Button", nil, holder)
        b.text = Text(b, opt.label, 11.5, C.sub)
        b.text:SetPoint("CENTER")
        b.text:SetJustifyH("CENTER")
        widths[i] = floor((b.text:GetStringWidth() or 40) + 24.5)
        total = total + widths[i]
        buttons[i] = b
    end
    local row = self:Row(o, total + 6, 26, o.below)
    holder:SetParent(row)
    holder:SetSize(total + 6, 26)
    row.control = holder
    Panel(holder, 7, C.well, C.cardRim)

    local mark = holder:CreateTexture(nil, "BACKGROUND")
    mark:SetColorTexture(0, 0, 0, 0)
    mark:SetHeight(20)
    Round(holder, 5, C.hover, "BORDER", 0, mark)

    local win = self.win
    local at, wide = {}, {}
    local function Place()
        local x = 3
        local full = o.below and (row.width or 0) - PAD_X * 2 - 6 or nil
        for i, b in ipairs(buttons) do
            wide[i] = full and full > 0 and full / n or widths[i]
            at[i] = x
            b:ClearAllPoints()
            b:SetPoint("LEFT", x, 0)
            b:SetSize(wide[i], 26)
            x = x + wide[i]
        end
    end
    local function Chosen()
        for i, opt in ipairs(o.options) do if opt.key == o.get() then return i end end
    end
    -- Slides between two places, so `v` runs over positions: 1.5 is half way from the
    -- first to the second.
    local function Slide(v)
        local i = max(1, min(n, floor(v)))
        local j, t = min(n, i + 1), v - i
        mark:ClearAllPoints()
        mark:SetPoint("LEFT", at[i] + (at[j] - at[i]) * t, 0)
        mark:SetWidth(max(1, wide[i] + (wide[j] - wide[i]) * t))
    end
    for i, b in ipairs(buttons) do
        b.kitLabel = o.options[i].label
        b:SetScript("OnClick", function()
            if row.greyed or Chosen() == i then return end
            o.set(o.options[i].key)
            win:Changed()
        end)
        b:SetScript("OnEnter", function(self)
            if Chosen() ~= i then self.text:SetTextColor(unpack(C.text)) end
            if o.options[i].tip then ShowTip(self, o.options[i].label, o.options[i].tip) end
        end)
        b:SetScript("OnLeave", function(self)
            self.text:SetTextColor(unpack(Chosen() == i and { 1, 1, 1 } or C.sub))
            GameTooltip:Hide()
        end)
        row:Watch(b)
    end
    Place()
    function row:Update()
        Place()
        local c = Chosen()
        for i, b in ipairs(buttons) do b.text:SetTextColor(unpack(i == c and { 1, 1, 1 } or C.sub)) end
        Tween(holder, "_mark", c or 1, 0.18, Slide)
    end
    return row
end

-- A field that opens a list. `text` returns what it shows, `items` the list.
-- `texture` / `font` return a path, so the field shows the choice and not just its name.
function Card:Dropdown(o)
    local W = o.width or 190
    local row = self:Row(o, W, 28)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(W, 28)
    row.control = b
    b.kitLabel = o.label
    local box = Panel(b, 7, C.well, C.cardRim)
    local text = Text(b, "", 12)
    text:SetWordWrap(false)
    text:SetPoint("RIGHT", -26, 0)
    local arrow = Glyph(b, "chevron", 11, C.sub)
    arrow:SetPoint("RIGHT", -10, 0)
    local strip
    if o.texture then
        strip = b:CreateTexture(nil, "ARTWORK")
        strip:SetPoint("LEFT", 10, 0)
        strip:SetSize(36, 11)
        strip:SetVertexColor(unpack(C.accent))
        text:SetPoint("LEFT", strip, "RIGHT", 8, 0)
    else
        text:SetPoint("LEFT", 11, 0)
    end
    b._hot = 0
    local function Paint(v)
        box:SetRim(Mix(C.cardRim, { 0.30, 0.34, 0.41, 1 }, v))
        arrow:SetVertexColor(Mix(C.sub, C.text, v))
    end
    b:SetScript("OnEnter", function(self) if not row.greyed then Tween(self, "_hot", 1, 0.12, Paint) end end)
    b:SetScript("OnLeave", function(self) Tween(self, "_hot", 0, 0.18, Paint) end)
    b:SetScript("OnClick", function(self) if not row.greyed then Menu.Open(self, o.items, nil, W) end end)
    row:Watch(b)
    function row:Update()
        if o.font then
            local ok, applied = pcall(text.SetFont, text, o.font(), 12, "")
            if not ok or applied == false then text:SetFont(FontPath(), 12, "") end
        end
        text:SetText(o.text())
        if strip then strip:SetTexture(o.texture()) end
    end
    return row
end

-- A colour. `get` returns the colour's own table, which is changed in place.
function Card:Color(o)
    -- Going back to the default copies into the table, so `set` has nothing to do; it
    -- only has to be there for the row to offer it.
    o.set = o.set or function() end
    local row = self:Row(o, 128, 22)
    local win = self.win
    local b = CreateFrame("Button", nil, row)
    b:SetSize(128, 22)
    row.control = b
    b.kitLabel = o.label
    local well = CreateFrame("Frame", nil, b)
    well:SetSize(40, 22)
    well:SetPoint("RIGHT")
    -- The colour lies over a light and dark check, which is what makes a see-through one
    -- look see-through; the light rim keeps black from reading as a hole.
    local rim = Panel(well, 6, { 0.40, 0.42, 0.46, 1 }, { 0.42, 0.46, 0.53, 1 })
    if o.alpha then
        for i = 0, 5 do
            local sq = well:CreateTexture(nil, "BACKGROUND", nil, 2)
            sq:SetColorTexture(0.28, 0.29, 0.33, 1)
            sq:SetSize(5, 7)
            sq:SetPoint("TOPLEFT", 5 + i * 5, -(4 + (i % 2) * 7))
        end
    end
    local fill = Round(well, 5, { 1, 1, 1, 1 }, "BACKGROUND", 3, nil, hairline)
    local code = Text(b, "", 11, C.sub)
    code:SetPoint("RIGHT", well, "LEFT", -9, 0)
    code:SetJustifyH("RIGHT")

    b:SetScript("OnClick", function()
        if row.greyed then return end
        local c = o.get()
        Kit.PickColor(c[1], c[2], c[3], c[4] or 1, o.alpha, function(r, g, bl, a)
            -- The colour that was clicked, not o.get() again: by now the window may be
            -- showing another bar or profile.
            c[1], c[2], c[3] = r, g, bl
            if o.alpha then c[4] = a end
            win:Changed()
        end)
    end)
    b._hot = 0
    local function Paint(v)
        rim:SetRim(Mix({ 0.42, 0.46, 0.53, 1 }, C.accent, v))
        code:SetTextColor(Mix(C.sub, C.text, v))
    end
    b:SetScript("OnEnter", function(self) if not row.greyed then Tween(self, "_hot", 1, 0.12, Paint) end end)
    b:SetScript("OnLeave", function(self) Tween(self, "_hot", 0, 0.18, Paint) end)
    row:Watch(b)
    function row:Update()
        local c = o.get()
        fill:SetColor(c[1], c[2], c[3], o.alpha and (c[4] or 1) or 1)
        local hex = ("#%02X%02X%02X"):format(floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
        local a = o.alpha and floor((c[4] or 1) * 100 + 0.5) or 100
        code:SetText(a < 100 and hex .. "  " .. a .. "%" or hex)
    end
    return row
end

-- A box to type a line in. Its width is up to you (SetWidth, or two points).
--   placeholder, icon ("search"), maxLetters, numeric, height (28)
--   get, set     the text; `set` runs on Enter and on clicking away, if it changed
--   live         runs with the text on every key, for a search
--   tip          tooltip lines, under the title `label`
-- box:Sync() reads `get` again, unless somebody is typing.
function Kit.Field(parent, o)
    local h = o.height or 28
    local left = o.icon and 30 or 11
    local box = CreateFrame("EditBox", nil, parent)
    box:SetHeight(h)
    box:SetAutoFocus(false)
    box:SetFont(FontPath(), 12, "")
    box:SetTextColor(unpack(C.text))
    box:SetTextInsets(left, 28, 0, 0)
    box:SetMaxLetters(o.maxLetters or 200)
    if o.numeric then box:SetNumeric(true) end
    box.kitLabel = o.label or o.placeholder
    local well = Panel(box, 7, C.well, C.cardRim)
    local ghost = Text(box, o.placeholder or "", 12, C.faint)
    ghost:SetPoint("LEFT", left, 0)
    ghost:SetPoint("RIGHT", -8, 0)
    ghost:SetWordWrap(false)
    if o.icon then Glyph(box, o.icon, 12, C.sub):SetPoint("LEFT", 11, 0) end

    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(26, h)
    clear:SetPoint("RIGHT")
    local x = Glyph(clear, "close", 11, C.sub)
    x:SetPoint("CENTER")

    local function Stored() return tostring(o.get and o.get() or "") end
    local function Commit(text)
        if o.set and text ~= Stored() then o.set(text) end
    end
    clear:SetScript("OnClick", function()
        box:SetText("")
        box:ClearFocus()
        Commit("")
        if o.live then o.live("") end
    end)
    clear:SetScript("OnEnter", function() x:SetVertexColor(1, 1, 1) end)
    clear:SetScript("OnLeave", function() x:SetVertexColor(unpack(C.sub)) end)
    local function Dress()
        local empty = (box:GetText() or "") == ""
        ghost:SetShown(empty and not box:HasFocus())
        clear:SetShown(not empty and not box.greyed)
    end
    box:SetScript("OnTextChanged", function(self, typed)
        Dress()
        if typed and o.live then o.live(self:GetText() or "") end
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        if o.get then self:SetText(Stored()) end
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusGained", function()
        well:SetRim(unpack(C.accent))
        Dress()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        well:SetRim(unpack(C.cardRim))
        Commit(self:GetText() or "")
        Dress()
    end)
    if o.tip then
        box:SetScript("OnEnter", function(self) ShowTip(self, o.label, o.tip, "ANCHOR_RIGHT") end)
        box:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    function box:Sync()
        if o.get and not self:HasFocus() then self:SetText(Stored()) end
        Dress()
    end
    function box:SetGrey(grey)
        self.greyed = grey and true or false
        if grey then self:Disable() else self:Enable() end
        self:SetAlpha(grey and 0.4 or 1)
        Dress()
    end
    Dress()
    return box
end

-- A Field as a row. `status` returns a message under it and whether it is a problem.
function Card:Input(o)
    local row = self:Row(o, 0, 28 + (o.status and 20 or 0), true)
    local win = self.win
    local holder = CreateFrame("Frame", nil, row)
    holder:SetHeight(row.controlH)
    row.control = holder
    local spec = setmetatable({ set = function(text)
        o.set(text)
        win:Changed()
    end }, { __index = o })
    local box = Kit.Field(holder, spec)
    box:SetPoint("TOPLEFT")
    box:SetPoint("TOPRIGHT")
    local status = o.status and Text(holder, "", 11, C.sub)
    if status then
        status:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 1, -7)
        status:SetPoint("RIGHT")
        status:SetWordWrap(false)
    end
    row:Watch(box)
    function row:Update()
        box:Sync()
        if status then
            local message, problem = o.status()
            status:SetText(message or "")
            status:SetTextColor(unpack(problem and C.danger or C.sub))
        end
    end
    function row:SetGrey(grey)
        if grey then box:Disable() else box:Enable() end
    end
    row.box, row.status = box, status
    return row
end

-- A box of many lines, for a string to hand out or paste in.
--   readOnly     can be selected and copied; typing is put straight back
--   placeholder, live (runs with the text whenever it changes by hand)
-- area:SetContent(text), area:GetContent(), area.edit is the EditBox.
function Kit.TextArea(parent, w, h, o)
    o = o or {}
    local area = CreateFrame("Frame", nil, parent)
    area:SetSize(w, h)
    area:EnableMouse(true)
    local well = Panel(area, 7, C.well, C.cardRim)
    local inner = w - 32
    local scroll = Kit.Scroll(area, inner)
    scroll:SetPoint("TOPLEFT", 11, -9)
    scroll:SetPoint("BOTTOMRIGHT", -21, 9)
    local edit = CreateFrame("EditBox", nil, scroll.content)
    edit:SetPoint("TOPLEFT")
    edit:SetSize(inner, h - 18)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFont(FontPath(), 11, "")
    edit:SetTextColor(unpack(C.text))
    local ghost = Text(area, o.placeholder or "", 11.5, C.faint)
    ghost:SetPoint("TOPLEFT", 12, -10)
    ghost:SetPoint("RIGHT", -12, 0)

    -- An edit box cannot say how tall its text is, so a hidden label with the same font
    -- and width is asked instead.
    local measure = Text(area, "", 11, C.text, "ARTWORK")
    measure:SetWidth(inner)
    measure:SetWordWrap(true)
    if measure.SetNonSpaceWrap then measure:SetNonSpaceWrap(true) end
    measure:Hide()
    local function Fit()
        local text = edit:GetText() or ""
        measure:SetText(text)
        local tall = max(h - 18, (measure:GetStringHeight() or 0) + 12)
        edit:SetHeight(tall)
        scroll.content:SetHeight(tall)
        scroll:UpdateBar()
        ghost:SetShown(text == "" and not edit:HasFocus())
    end

    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnTextChanged", function(self, typed)
        -- Put back here and not in OnChar, which backspace, delete and cut never raise.
        if o.readOnly and typed and self:GetText() ~= (area.locked or "") then
            self:SetText(area.locked or "")
            self:HighlightText()
        end
        Fit()
        if typed and o.live then o.live(self:GetText() or "") end
    end)
    edit:SetScript("OnEditFocusGained", function(self)
        well:SetRim(unpack(C.accent))
        ghost:Hide()
        if o.readOnly then self:HighlightText() end
    end)
    edit:SetScript("OnEditFocusLost", function(self)
        well:SetRim(unpack(C.cardRim))
        self:HighlightText(0, 0)
        Fit()
    end)
    -- Keeps the caret in view.
    edit:SetScript("OnCursorChanged", function(_, _, cy, _, ch)
        local viewHeight, at = scroll:GetHeight() or 1, scroll:GetVerticalScroll() or 0
        local top, bottom = -cy, -cy + ch
        if top < at then scroll:Go(top, true)
        elseif bottom > at + viewHeight then scroll:Go(bottom - viewHeight, true) end
    end)
    area:SetScript("OnMouseDown", function() edit:SetFocus() end)

    function area:SetContent(text)
        self.locked = text
        edit:SetText(text or "")
        edit:SetCursorPosition(0)
        Fit()
        scroll:Go(0, true)
    end
    function area:GetContent() return edit:GetText() or "" end
    area.edit = edit
    Fit()
    return area
end

-- A TextArea as a row. Same options, plus `height` (90). row.area is the box.
function Card:TextArea(o)
    local h = o.height or 90
    local row = self:Row(o, 0, h, true)
    row.area = Kit.TextArea(row, self.width - PAD_X * 2, h, o)
    row.control = row.area
    return row
end

-- A name and sentence on the left, one button on the right:
-- { label, desc, button = "Reset", icon, kind, func, grey, tip }. `button` may be a function.
function Card:Button(o)
    local words = type(o.button) == "function" and o.button() or o.button
    local b = Kit.Button(self.frame, words, 100, 28, o.func, o.kind)
    local w = o.width or floor((b.text:GetStringWidth() or 60) + 28.5 + (o.icon and 18 or 0))
    b:SetWidth(w)
    if o.icon then b:SetIcon(o.icon, 12) end
    b.tip = o.tip
    local row = self:Row(o, w, 28)
    b:SetParent(row)
    row.control = b
    row:Watch(b)
    function row:Update()
        if type(o.button) == "function" then b:SetLabel(o.button()) end
    end
    function row:SetGrey(grey) b:SetGrey(grey) end
    return row
end

-- Buttons side by side. Each: { label, func, kind, icon, tip, grey = function,
-- show = function, width }. Their labels may be functions.
function Card:Buttons(o)
    local row = self:Row(o, 0, 28, true)
    local holder = CreateFrame("Frame", nil, row)
    holder:SetHeight(28)
    row.control = holder
    row.buttons = {}
    local function Wide(b, spec)
        return spec.width or floor((b.text:GetStringWidth() or 60) + 28.5 + (spec.icon and 18 or 0))
    end
    for i, spec in ipairs(o) do
        local words = type(spec.label) == "function" and spec.label() or spec.label
        local b = Kit.Button(holder, words, 100, 28, spec.func, spec.kind)
        if spec.icon then b:SetIcon(spec.icon, 12) end
        if spec.tip then b.tip = spec.tip end
        row.buttons[i] = b
    end
    function row:Update()
        local x = 0
        for i, spec in ipairs(o) do
            local b, there = self.buttons[i], not spec.show or spec.show()
            b:SetShown(there and true or false)
            if type(spec.label) == "function" then b:SetLabel(spec.label()) end
            if spec.grey then b:SetGrey(spec.grey()) end
            if there then
                local w = Wide(b, spec)
                b:SetWidth(w)
                b:ClearAllPoints()
                b:SetPoint("LEFT", x, 0)
                x = x + w + 8
            end
        end
    end
    row:Update()
    return row
end

-- A sentence or two on its own. `text` may be a function.
function Card:Note(text, show)
    local isFn = type(text) == "function"
    local row = self:Row({ desc = isFn and "" or text, show = show })
    if isFn then function row:Update() self.desc:SetText(text()) end end
    return row
end

-- Anything else: a frame of your own, given the full width and `height`.
function Card:Custom(frame, height, o)
    local row = self:Row(o or {}, 0, height, true)
    frame:SetParent(row)
    frame:SetHeight(height)
    row.control = frame
    if frame.Refresh then function row:Update() frame.Refresh() end end
    return row
end

--------------------------------------------------------------------------------
-- Lists
--------------------------------------------------------------------------------

-- One thing in a list. Make as many as you need, place them yourself, and give each its
-- contents with row:Set({ ... }):
--   title, sub, note (small, at the right), icon (a texture), glyph (a name on the sheet)
--   selected, dim, on (the switch, if made with toggle = true), indent (in pixels)
-- Clicks: row.onClick(row, button), row.onToggle(row, now).
function Kit.ListRow(parent, o)
    o = o or {}
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(o.height or 42)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local box = Round(row, 7, C.control)
    local pip = row:CreateTexture(nil, "BORDER")
    pip:SetColorTexture(0, 0, 0, 0)
    pip:SetSize(3, 16)
    pip:SetPoint("LEFT")
    local mark = Pill(row, 3, C.accent, "BORDER", 2, pip, true)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(o.iconSize or 26, o.iconSize or 26)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.glyph = Glyph(row, "list", 14, C.sub)
    row.title = Text(row, "", 12.5)
    row.title:SetWordWrap(false)
    row.sub = Text(row, "", 10.5, C.sub)
    row.sub:SetWordWrap(false)
    row.note = Text(row, "", 10.5, C.sub)
    row.note:SetJustifyH("RIGHT")
    if o.toggle then
        row.toggle = Kit.Toggle(row, function() if row.onToggle then row:onToggle(not row.toggle.isOn) end end, 16)
        row.toggle:SetPoint("RIGHT", -10, 0)
        row.toggle:HookScript("OnEnter", function() row:Hot(true) end)
        row.toggle:HookScript("OnLeave", function() row:Hot(false) end)
    end
    local at = {}
    row._hot = 0
    local function Paint(v)
        box:SetColor(C.control[1], C.control[2], C.control[3], at.selected and 1 or 0.55 * v)
    end
    function row:Hot(on) Tween(self, "_hot", on and 1 or 0, 0.12, Paint) end
    row:SetScript("OnEnter", function(self) self:Hot(true) end)
    row:SetScript("OnLeave", function(self) self:Hot(false) end)
    row:SetScript("OnClick", function(self, button) if self.onClick then self:onClick(button) end end)

    function row:Set(v)
        at = v
        mark:SetShown(v.selected and true or false)
        Paint(self._hot)
        local left = 12 + (v.indent or 0)
        self.icon:SetShown(v.icon and true or false)
        self.glyph:SetShown(v.glyph and not v.icon and true or false)
        if v.icon then
            self.icon:SetTexture(v.icon)
            self.icon:SetPoint("LEFT", left, 0)
            self.icon:SetDesaturated(v.dim and true or false)
            self.icon:SetAlpha(v.dim and 0.55 or 1)
            left = left + (o.iconSize or 26) + 10
        elseif v.glyph then
            self.glyph:SetGlyph(v.glyph)
            self.glyph:SetPoint("LEFT", left, 0)
            self.glyph:SetVertexColor(unpack(v.selected and C.accent or C.sub))
            left = left + 24
        end
        self.note:SetText(v.note or "")
        self.note:ClearAllPoints()
        self.note:SetPoint("RIGHT", self.toggle and -48 or -12, 0)
        local two = v.sub and v.sub ~= ""
        self.title:SetText(v.title or "")
        self.title:SetTextColor(unpack(v.dim and C.sub or v.selected and { 1, 1, 1 } or C.text))
        self.title:ClearAllPoints()
        self.title:SetPoint("LEFT", left, two and 7 or 0)
        self.title:SetPoint("RIGHT", self.note, "LEFT", -8, two and 7 or 0)
        self.sub:SetShown(two and true or false)
        self.sub:SetText(v.sub or "")
        self.sub:ClearAllPoints()
        self.sub:SetPoint("LEFT", left, -8)
        self.sub:SetPoint("RIGHT", self.note, "LEFT", -8, -8)
        if self.toggle then self.toggle:SetOn(v.on) end
    end
    return row
end

-- A heading in a list that folds what is under it. head:Set({ title, count, open, color }),
-- head.onClick(head).
function Kit.ListHead(parent)
    local head = CreateFrame("Button", nil, parent)
    head:SetHeight(24)
    head.arrow = Glyph(head, "chevron", 9, C.sub)
    head.arrow:SetPoint("LEFT", 6, 0)
    head.title = Text(head, "", 11, C.sub)
    head.title:SetPoint("LEFT", 21, 0)
    head.count = Text(head, "", 10.5, C.faint)
    head.count:SetPoint("RIGHT", -12, 0)
    local ink = C.sub
    head:SetScript("OnEnter", function(self) self.title:SetTextColor(1, 1, 1) end)
    head:SetScript("OnLeave", function(self) self.title:SetTextColor(unpack(ink)) end)
    head:SetScript("OnClick", function(self, button) if self.onClick then self:onClick(button) end end)
    function head:Set(v)
        ink = v.color or C.sub
        self.arrow:SetGlyph(v.open and "chevron" or "chevronR")
        self.title:SetText(v.title or "")
        self.title:SetTextColor(unpack(ink))
        self.count:SetText(v.count or "")
    end
    return head
end

--------------------------------------------------------------------------------
-- Small windows of their own
--------------------------------------------------------------------------------

-- A panel that opens over the settings, for a job that needs more room than a list:
-- { name, title, subtitle, width, height, owner = win }. Draw in popup.body. Closes on
-- its cross, on Escape, and with its owner. Made hidden.
function Kit.Popup(o)
    local f = CreateFrame("Frame", o.name, UIParent)
    f:SetSize(o.width, o.height)
    f:SetPoint("CENTER", o.owner or UIParent, "CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    Shadow(f, 26, 0.7, 12)
    Panel(f, 12, C.window, C.rim, "BACKGROUND", -6)
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
    head:SetHeight(o.subtitle and 58 or 46)
    ns.InstallMove(f, { handle = head })
    f.title = Text(head, o.title or "", 15)
    f.title:SetPoint("TOPLEFT", 18, -16)
    f.sub = Text(head, o.subtitle or "", 11, C.sub)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
    local close = Kit.Button(f, "", 26, 26, function() f:Hide() end, "ghost")
    close:SetIcon("close", 12)
    close:SetPoint("TOPRIGHT", -11, -11)
    close:SetFrameLevel(head:GetFrameLevel() + 5)
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", 18, -(head:GetHeight() + 4))
    f.body:SetPoint("BOTTOMRIGHT", -18, 18)
    f:SetScript("OnShow", function(self)
        self._fade = 0
        Tween(self, "_fade", 1, 0.14, function(v) self:SetAlpha(v) end)
    end)
    f:SetScript("OnHide", function() Menu.Close() end)
    Kit.OnEscape(f, function(self) self:Hide() end)
    if o.owner then o.owner:HookScript("OnHide", function() f:Hide() end) end
    f:Hide()
    return f
end

-- What stays on screen while things are unlocked and the settings are out of the way:
-- { name, title, hint, lock = "Lock bar", onLock, buttons = { { label, func, icon } } }.
-- Escape locks rather than only putting the bar away: that would leave things unlocked
-- with nothing on screen to end it. Not saved where it was; it starts at the top again.
function Kit.MoveBar(o)
    local f = CreateFrame("Frame", o.name, UIParent)
    f:SetPoint("TOP", UIParent, "TOP", 0, -60)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    ns.InstallMove(f)
    Shadow(f, 22, 0.6, 10)
    Panel(f, 10, C.window, C.rim)
    local badge = Glyph(f, "move", 18, C.accent)
    badge:SetPoint("TOPLEFT", 16, -18)
    local title = Text(f, o.title, 13)
    title:SetPoint("TOPLEFT", 46, -14)
    f.hint = Text(f, o.hint or "", 11, C.sub)
    f.hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    local x = 14
    f.buttons = {}
    local function Add(label, func, kind, icon)
        local b = Kit.Button(f, label, 80, 28, func, kind)
        b:SetWidth(floor((b.text:GetStringWidth() or 50) + 28.5 + (icon and 18 or 0)))
        if icon then b:SetIcon(icon, 12) end
        b:SetPoint("BOTTOMLEFT", x, 14)
        x = x + b:GetWidth() + 8
        f.buttons[#f.buttons + 1] = b
    end
    Add(o.lock or "Lock", o.onLock, "primary", "lock")
    for _, b in ipairs(o.buttons or {}) do Add(b.label, b.func, b.kind, b.icon) end
    local words = max(title:GetStringWidth() or 0, f.hint:GetStringWidth() or 0)
    f:SetSize(max(x + 6, words + 64), 98)
    Kit.OnEscape(f, o.onLock)
    f:Hide()
    return f
end

-- The entry in the game's own settings list, so the addon can be found there. The real
-- settings are in the window; this has a button that opens it.
function Kit.GameSettings(name, words, command, open)
    if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    local panel = CreateFrame("Frame")
    panel.name = name
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(name)
    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    note:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
    note:SetJustifyH("LEFT")
    note:SetText(words .. "\n\nAll settings live in the " .. name .. " window - open it with the button below or with |cffffd479"
        .. command .. "|r.")
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(220, 24)
    b:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -16)
    b:SetText("Open " .. name)
    b:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        open()
    end)
    local category = Settings.RegisterCanvasLayoutCategory(panel, name)
    category.ID = name
    Settings.RegisterAddOnCategory(category)
end

--------------------------------------------------------------------------------
-- Cards and pages
--------------------------------------------------------------------------------
local Page = {}
Page.__index = Page

-- `show` hides the whole card, heading and all. The heading may be a function.
function Page:Card(title, show)
    local content = self.scroll.content
    local card = setmetatable({ win = self.win, rows = {}, show = show, width = self.width }, Card)
    if title then
        card.title = Text(content, type(title) == "function" and title() or title, 12, C.sub)
        if type(title) == "function" then card.titleOf = title end
    end
    card.frame = CreateFrame("Frame", nil, content)
    Panel(card.frame, 10, C.card, C.cardRim)
    self.cards[#self.cards + 1] = card
    return card
end

function Page:Layout()
    if self.body then return end
    local width, y = self.width, 2
    local any = false
    for _, card in ipairs(self.cards) do
        local on = not card.show or card.show()
        card.frame:SetShown(on and true or false)
        if card.title then card.title:SetShown(on and true or false) end
        if on and card.titleOf then card.title:SetText(card.titleOf()) end
        if on then
            if any then y = y + 20 end
            any = true
            if card.title then
                card.title:ClearAllPoints()
                card.title:SetPoint("TOPLEFT", 3, -y)
                y = y + 21
            end
            local h, first = 1, true
            for _, row in ipairs(card.rows) do
                local there = not row.opts.show or row.opts.show()
                row:SetShown(there and true or false)
                if there then
                    row.width = width
                    local rowH = row:Fit(width)
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", 0, -h)
                    row:SetSize(width, rowH)
                    row.line:SetShown(not first and not row.opts.tight)
                    first = false
                    h = h + rowH
                end
            end
            card.frame:ClearAllPoints()
            card.frame:SetPoint("TOPLEFT", 0, -y)
            card.frame:SetSize(width, h + 1)
            y = y + h + 1
        end
    end
    self.scroll.content:SetHeight(y + 18)
    self.scroll:UpdateBar()
end

function Page:Refresh()
    if self.onRefresh then self:onRefresh() end
    if self.body then return end
    -- Laid out first: a row that slides its marker needs to know how wide it is.
    self:Layout()
    for _, card in ipairs(self.cards) do
        -- A hidden card is hidden because there is nothing for its rows to read.
        if not card.show or card.show() then
            for _, row in ipairs(card.rows) do
                if not row.opts.show or row.opts.show() then row:Refresh() end
            end
        end
    end
    -- And again if what a row now says made it taller.
    self:Layout()
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local RAIL_W, HEAD_H, EDGE, TABS_H = 178, 74, 18, 42
local Window = {}

function Kit.Window(o)
    local f = CreateFrame("Frame", o.name, UIParent)
    for k, v in pairs(Window) do f[k] = v end
    f.opts, f.pages, f.nav = o, {}, {}
    f.railW = o.railWidth or RAIL_W
    f.viewTop = HEAD_H + (o.tabs and TABS_H or 0)
    f.onRefresh = {}
    f:SetSize(o.width, o.height)
    f:SetPoint("CENTER")
    -- HIGH, one below the game's colour picker (DIALOG): clicking this window must never
    -- raise it over the picker it opened.
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if o.name then tinsert(UISpecialFrames, o.name) end   -- Escape closes it

    Shadow(f, 30, 0.62, 12)
    Panel(f, 12, C.window, C.rim, "BACKGROUND", -6)

    -- The rail down the left. Square on its right side, so a plain strip covers the two
    -- rounded corners there.
    local rail = CreateFrame("Frame", nil, f)
    rail:SetPoint("TOPLEFT", hairline, -hairline)
    rail:SetPoint("BOTTOMLEFT", hairline, hairline)
    rail:SetWidth(f.railW)
    Round(rail, 11, C.rail)
    local square = rail:CreateTexture(nil, "BACKGROUND", nil, 1)
    square:SetPoint("TOPRIGHT"); square:SetPoint("BOTTOMRIGHT")
    square:SetWidth(12)
    square:SetColorTexture(unpack(C.rail))
    local seam = rail:CreateTexture(nil, "BORDER")
    seam:SetPoint("TOPRIGHT"); seam:SetPoint("BOTTOMRIGHT")
    seam:SetWidth(hairline)
    seam:SetColorTexture(unpack(C.cardRim))
    f.rail = rail

    -- The whole top edge drags the window.
    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
    head:SetHeight(HEAD_H - 8)
    head:SetFrameLevel(rail:GetFrameLevel() + 2)
    ns.InstallMove(f, { handle = head })

    local glow = head:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(SHEET)
    glow:SetTexCoord(CellRect("glow"))
    glow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.22)
    glow:SetSize(84, 84)
    local icon = head:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("TOPLEFT", 16, -18)
    icon:SetTexture(o.icon)
    -- The game's own icons carry a border; ours do not.
    if type(o.icon) == "string" and o.icon:find("^Interface\\Icons\\") then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    glow:SetPoint("CENTER", icon)
    local brand = Text(head, o.title, 14, C.text)
    brand:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
    local version = Text(head, "Version " .. tostring(o.version or "?"), 10.5, C.sub)
    version:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 1)

    f.pageTitle = Text(head, "", 19, C.text)
    f.pageTitle:SetPoint("TOPLEFT", f.railW + EDGE + 4, -19)
    f.pageTitle:SetPoint("RIGHT", -52, 0)
    f.pageTitle:SetWordWrap(false)
    f.pageSub = Text(head, "", 11.5, C.sub)
    f.pageSub:SetPoint("TOPLEFT", f.pageTitle, "BOTTOMLEFT", 0, -6)

    local close = Kit.Button(f, "", 28, 28, function() f:Hide() end, "ghost")
    close:SetIcon("close", 13)
    close:SetPoint("TOPRIGHT", -14, -16)
    close:SetFrameLevel(head:GetFrameLevel() + 5)

    -- The chosen page's marker, behind the buttons, sliding between them.
    if o.tabs then
        local strip = CreateFrame("Frame", nil, f)
        strip:SetPoint("TOPLEFT", f.railW + EDGE, -HEAD_H)
        strip:SetPoint("TOPRIGHT", -EDGE, -HEAD_H)
        strip:SetHeight(30)
        local under = strip:CreateTexture(nil, "BACKGROUND")
        under:SetPoint("BOTTOMLEFT"); under:SetPoint("BOTTOMRIGHT")
        under:SetHeight(hairline)
        under:SetColorTexture(unpack(C.cardRim))
        f.strip = strip
        f.spot = strip:CreateTexture(nil, "BORDER")
        f.spot:SetColorTexture(0, 0, 0, 0)
        f.spot:SetHeight(3)
        Pill(strip, 3, C.accent, "ARTWORK", 1, f.spot)
    else
        f.spot = rail:CreateTexture(nil, "BACKGROUND")
        f.spot:SetColorTexture(0, 0, 0, 0)
        f.spot:SetSize(f.railW - 20, 34)
        Round(rail, 7, C.control, "BORDER", 1, f.spot)
        local pip = rail:CreateTexture(nil, "BORDER")
        pip:SetColorTexture(0, 0, 0, 0)
        pip:SetSize(3, 16)
        pip:SetPoint("LEFT", f.spot, "LEFT", 0, 0)
        Pill(rail, 3, C.accent, "BORDER", 2, pip, true)
    end

    -- Room at the right for a picture of the result.
    if o.sideWidth then
        local side = CreateFrame("Frame", nil, f)
        side:SetPoint("TOPRIGHT", -EDGE, -f.viewTop)
        side:SetPoint("BOTTOMRIGHT", -EDGE, EDGE)
        side:SetWidth(o.sideWidth)
        Panel(side, 10, C.rail, C.cardRim)
        f.side = side
    end

    f.view = 0
    f:HookScript("OnShow", function(self)
        self:Raise()          -- over whichever window it was opened from
        UpdateHairline()
        self._fade = 0
        Tween(self, "_fade", 1, 0.16, function(v) self:SetAlpha(v) end)
        self:Refresh()
    end)
    f:HookScript("OnHide", function() Menu.Close() end)
    -- CreateFrame hands back a SHOWN frame. Left so, the first /command would build a
    -- visible window and then toggle it straight back off.
    f:Hide()
    return f
end

-- Something at the foot of the rail, building upwards.
function Window:Foot(frame, gap)
    self.footY = (self.footY or 14)
    frame:SetParent(self.rail)
    frame:SetPoint("BOTTOMLEFT", 10, self.footY)
    self.footY = self.footY + (frame:GetHeight() or 0) + (gap or 6)
    return frame
end

-- The command that opens the window, and the family name where the suite is not
-- installed to say it itself. At the very bottom, so call it before other feet.
function Window:Signature(command)
    local foot = CreateFrame("Frame", nil, self.rail)
    foot:SetSize(self.railW - 20, _G.nugsSuite and 14 or 30)
    local hint = Text(foot, "|cff8cd2ff" .. command .. "|r for commands", 10.5, C.sub)
    hint:SetPoint("BOTTOMLEFT", 4, 0)
    if not _G.nugsSuite then
        local suite = Text(foot, "Part of the |cff8cd2ffnugs suite|r", 10.5, C.sub)
        suite:SetPoint("BOTTOMLEFT", hint, "TOPLEFT", 0, 5)
    end
    return self:Foot(foot, 12)
end

-- A button across the rail. `label` and `icon` may be functions.
function Window:FootButton(label, icon, func, kind)
    local function Now(v) if type(v) == "function" then return v() end return v end
    local b = Kit.Button(self.rail, Now(label), self.railW - 20, 30, func, kind)
    self.onRefresh[#self.onRefresh + 1] = function()
        b:SetLabel(Now(label))
        if icon then b:SetIcon(Now(icon), 13) end
    end
    self.onRefresh[#self.onRefresh]()
    return self:Foot(b)
end

-- The rail between the addon's name and whatever is at its foot, to put a list in.
function Window:RailBody()
    local body = CreateFrame("Frame", nil, self.rail)
    body:SetPoint("TOPLEFT", 10, -HEAD_H)
    body:SetPoint("BOTTOMRIGHT", -10, (self.footY or 14) + 6)
    return body
end

function Window:Page(o)
    local index = #self.pages + 1
    local sideRoom = self.side and o.side ~= false and self.opts.sideWidth + 16 or 0
    -- 14 kept clear on the right for the scroll bar.
    local width = self.opts.width - self.railW - EDGE * 2 - sideRoom - 14
    local page = setmetatable({ win = self, opts = o, key = o.key, cards = {}, width = width }, Page)

    page.frame = CreateFrame("Frame", nil, self)
    page.frame:SetPoint("TOPLEFT", self.railW + EDGE, -self.viewTop)
    page.frame:SetPoint("BOTTOMLEFT", self.railW + EDGE, 2)
    page.frame:SetWidth(width + 14)
    page.frame:Hide()
    if o.fill then
        page.body = CreateFrame("Frame", nil, page.frame)
        page.body:SetPoint("TOPLEFT")
        page.body:SetPoint("BOTTOMRIGHT", 0, EDGE - 2)
    else
        page.scroll = Kit.Scroll(page.frame, width)
        page.scroll:SetPoint("TOPLEFT")
        page.scroll:SetPoint("BOTTOMRIGHT", -14, 0)
        Kit.Fade(page.scroll, C.window)
    end
    self:Nav(o, index)

    self.pages[index] = page
    self.pages[o.key] = page
    return page
end

-- Fades a scroll area out at whichever end there is more, so a list that goes on looks
-- like it. `color` is what is behind it.
function Kit.Fade(scroll, color)
    if CreateColor then
        local solid = CreateColor(color[1], color[2], color[3], 1)
        local clear = CreateColor(color[1], color[2], color[3], 0)
        -- A frame each, and the frame is what gets faded and hidden: the game does not
        -- honour SetAlpha on a texture with a gradient, which left the top one lying over
        -- the first heading of a page that had not been scrolled at all.
        local function Shade(edge, height, low, high)
            local veil = CreateFrame("Frame", nil, scroll:GetParent())
            veil:SetPoint(edge .. "LEFT", scroll); veil:SetPoint(edge .. "RIGHT", scroll)
            veil:SetHeight(height)
            veil:SetFrameLevel(scroll:GetFrameLevel() + 30)
            local t = veil:CreateTexture(nil, "OVERLAY")
            t:SetAllPoints()
            t:SetTexture("Interface\\Buttons\\WHITE8X8")
            t:SetGradient("VERTICAL", low, high)
            veil:Hide()
            return veil
        end
        local function Set(veil, v)
            veil:SetShown(v > 0.01)
            veil:SetAlpha(max(0, min(1, v)))
        end
        local top, bottom = Shade("TOP", 22, clear, solid), Shade("BOTTOM", 30, solid, clear)
        scroll.onPlace = function(at, most)
            Set(top, at / 22)
            Set(bottom, (most - at) / 30)
        end
    end
end

-- The button that opens a page: down the rail, or across the top with `tabs`.
function Window:Nav(o, index)
    local tabs = self.strip
    local nav = CreateFrame("Button", nil, tabs or self.rail)
    nav.key = o.key
    nav.text = Text(nav, o.label, 12.5, C.sub)
    if tabs then
        nav.glyph = Glyph(nav, o.icon or "list", 13, C.sub)
        nav.glyph:SetPoint("LEFT", 4, 3)
        nav.text:SetPoint("LEFT", o.icon and 24 or 4, 3)
        nav.glyph:SetShown(o.icon and true or false)
        local before = self.nav[index - 1]
        nav.x = before and before.x + before.w + 18 or 0
        nav.w = floor((nav.text:GetStringWidth() or 40) + (o.icon and 28.5 or 8.5))
        nav:SetSize(nav.w, 30)
        nav:SetPoint("LEFT", nav.x, 0)
    else
        nav:SetSize(self.railW - 20, 34)
        nav:SetPoint("TOPLEFT", 10, -(HEAD_H + 4 + (index - 1) * 38))
        nav.glyph = Glyph(nav, o.icon or "list", 15, C.sub)
        nav.glyph:SetPoint("LEFT", 13, 0)
        nav.text:SetPoint("LEFT", 38, 0)
    end
    nav._lit = 0
    local function Paint(v)
        nav.text:SetTextColor(Mix(C.sub, { 1, 1, 1, 1 }, v))
        nav.glyph:SetVertexColor(Mix(C.sub, self.at == o.key and C.accent or C.text, v))
    end
    function nav.Light(over)
        Tween(nav, "_lit", self.at == o.key and 1 or over and 0.7 or 0, 0.14, Paint)
    end
    nav:SetScript("OnClick", function() self:Open(o.key) end)
    nav:SetScript("OnEnter", function() nav.Light(true) end)
    nav:SetScript("OnLeave", function() nav.Light(false) end)
    self.nav[index] = nav
end

-- Puts the marker at a page; between two, part of the way from one to the next.
function Window:Spot(v)
    self.spot:ClearAllPoints()
    if self.strip then
        local i = max(1, min(#self.nav, floor(v)))
        local a, b, t = self.nav[i], self.nav[min(#self.nav, i + 1)], v - i
        self.spot:SetPoint("BOTTOMLEFT", a.x + (b.x - a.x) * t, 0)
        self.spot:SetWidth(a.w + (b.w - a.w) * t)
    else
        self.spot:SetPoint("TOPLEFT", self.rail, "TOPLEFT", 10, -(HEAD_H + 4 + (v - 1) * 38))
    end
end

-- Every pick closes any open list, or it would be left hanging over another page.
function Window:Open(key)
    local index
    for i, p in ipairs(self.pages) do if p.key == key then index = i end end
    if not index then return end
    local page, changed = self.pages[index], self.at ~= key
    Menu.Close()
    self.at = key
    for i, p in ipairs(self.pages) do
        p.frame:SetShown(i == index)
        self.nav[i].Light(false)
    end
    if self.side then self.side:SetShown(page.opts.side ~= false) end
    Tween(self, "_spot", index, 0.2, function(v) self:Spot(v) end)
    self:Refresh()
    if changed then
        page.frame._fade = 0
        Tween(page.frame, "_fade", 1, 0.18, function(v) page.frame:SetAlpha(v) end)
    end
end

function Window:Refresh()
    if not self:IsShown() then return end
    local page = self.at and self.pages[self.at]
    if page then
        local title, sub = page.opts.title or page.opts.label, page.opts.subtitle
        if self.opts.heading then title, sub = self.opts.heading(page) end
        self.pageTitle:SetText(title or "")
        self.pageSub:SetText(type(sub) == "function" and sub() or sub or "")
        page:Refresh()
    end
    for _, fn in ipairs(self.onRefresh) do fn() end
    if self.opts.refreshed then self.opts.refreshed(self) end
end

-- A setting was changed: the addon applies it, and the window redraws.
function Window:Changed()
    if self.opts.changed then self.opts.changed() end
    self:Refresh()
end
