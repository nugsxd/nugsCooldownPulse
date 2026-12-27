--------------------------------------------------------------------------------
-- nugsCooldownPulse
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsCooldownPulse  -  Options.lua
-- One settings window. The first page is what the addon is about: every ability this
-- character has, with its switch, its sound and its glow on one line. The other pages
-- hold the settings, beside a live preview of the pulse.
--
-- This file says WHAT the settings are. How a row, a switch or a slider looks and works
-- is nugsUI.lua's business, shared with the rest of the nugs addons.
--------------------------------------------------------------------------------
local ADDON_NAME, CDP = ...
local Kit = CDP.Kit
local K = Kit.C

-- The family's own colours, for the few things drawn here by hand.
local C = {
    accent = { 0.35, 0.72, 1.00, 1.00 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
}

-- The rail is wide enough for the addon's name.
local WIDTH, HEIGHT, RAIL_W, SIDE_W = 1024, 650, 206, 300

local window, preview, sideNote
local orderPopup, soundPopup
local search, trackedOnly = "", false

--------------------------------------------------------------------------------
-- Short ways to say things
--------------------------------------------------------------------------------

-- `after` runs once the setting is stored.
local function General(key, row, after)
    row.get = function() return CDP.db[key] end
    row.set = function(v)
        CDP.db[key] = v
        if after then after() end
    end
    row.default = function() return CDP.defaults[key] end
    return row
end

local function Seconds(s)
    -- Tenths only where there are any: 7.5 against a minimum of 8 must not read as 8.
    if s < 60 then return ("%.1f"):format(s):gsub("%.0$", "") .. " s" end
    s = math.floor(s + 0.5)
    local m, rest = math.floor(s / 60), s % 60
    return m .. " min" .. (rest > 0 and " " .. rest .. " s" or "")
end

local function ResetPosition()
    local a = CDP.defaults.anchor
    CDP.db.anchor = { point = a.point, x = a.x, y = a.y }
    CDP.Pulse:ApplySettings()
    CDP.RefreshOptions()
end

--------------------------------------------------------------------------------
-- Sound and glow: off, the same for everything, or each ability its own
--------------------------------------------------------------------------------
local MODES = {
    { key = "off", label = "Off" },
    { key = "one", label = "One for all" },
    { key = "per", label = "Per ability", tip = "Only abilities you have given one. Pick them on the Abilities page." },
}

local function SoundMode() return CDP.db.soundEnabled and CDP.db.soundMode or "off" end
local function SetSoundMode(v)
    CDP.db.soundEnabled = v ~= "off"
    if v ~= "off" then CDP.db.soundMode = v end
end

local function GlowMode() return CDP.db.actionGlow and CDP.db.glowMode or "off" end
local function SetGlowMode(v)
    CDP.db.actionGlow = v ~= "off"
    if v == "off" then return end
    CDP.db.glowMode = v
    -- Which button holds what is only worked out while the glow is on, so it is done now.
    -- Left to the next bar change, the first cooldown after this would glow nothing.
    CDP.Glow.Rebuild(true)
end

-- A list for one ability opens with this while its choice would not be used yet.
local function OfferPerAbility(out, mode, set, off, one)
    if mode() == "per" then return end
    out[#out + 1] = { text = mode() == "off" and off or one, title = true }
    out[#out + 1] = { text = "Let each ability have its own", keepOpen = true, func = function()
        set("per")
        CDP.RefreshOptions()
    end }
    out[#out + 1] = { divider = true }
end

local OpenSoundForm

-- Every sound, as a list: { get, set, owner = function, none = true (offer silence),
-- before = function(out) (rows of your own first) }.
local function SoundItems(o)
    local function Items()
        local out = {}
        if o.before then o.before(out) end
        -- First, not last: with a sound pack installed the list runs to dozens, and
        -- anything at the end of it is found by scrolling or not at all.
        out[#out + 1] = { text = "Add your own sound...", func = function() OpenSoundForm(o.owner(), Items) end }
        local chosen = o.get()
        if o.none then
            out[#out + 1] = { text = "No sound", checked = not chosen, func = function()
                o.set(nil)
                CDP.RefreshOptions()
            end }
        end
        out[#out + 1] = { divider = true }
        chosen = chosen and CDP.SoundByKey(chosen).key
        for _, s in ipairs(CDP.SoundList()) do
            out[#out + 1] = {
                text = s.name, checked = s.key == chosen,
                func = function()
                    o.set(s.key)
                    CDP.PlayCue(s.key)
                    CDP.RefreshOptions()
                end,
                aside = { icon = "play", tip = "Hear it", func = function() CDP.PlayCue(s.key) end },
            }
        end
        return out
    end
    return Items
end

-- A few strong colours that can be told apart out of the corner of an eye.
local GLOW_PRESETS = {
    { name = "Storm blue", c = { 0.35, 0.72, 1.00, 1 } },
    { name = "Green",      c = { 0.35, 1.00, 0.45, 1 } },
    { name = "Gold",       c = { 1.00, 0.82, 0.25, 1 } },
    { name = "White",      c = { 1.00, 1.00, 1.00, 1 } },
    { name = "Red",        c = { 1.00, 0.35, 0.35, 1 } },
    { name = "Purple",     c = { 0.78, 0.45, 1.00, 1 } },
}
local HOLDS = { 0.5, 0.8, 1.2, 2.0, 3.0 }

local function GlowName(c)
    for _, p in ipairs(GLOW_PRESETS) do
        if p.c[1] == c[1] and p.c[2] == c[2] and p.c[3] == c[3] then return p.name end
    end
    return "Own colour"
end

-- A dot in that colour, for inside a line of text: the disc on the kit's sheet.
local function Dot(c)
    return ("|TInterface\\AddOns\\%s\\nugsUI:12:12:0:0:512:512:68:124:4:60:%d:%d:%d|t  "):format(
        ADDON_NAME, c[1] * 255, c[2] * 255, c[3] * 255)
end

-- Every colour, added to `out`: { get, set, none = true }. `set` gets a table of its own,
-- never the preset's, or a later change would rewrite the preset.
local function AddGlowItems(out, o)
    local now = o.get()
    local name = now and GlowName(now)
    if o.none then
        out[#out + 1] = { text = "No glow", checked = not now, func = function() o.set(nil) end }
    end
    for _, p in ipairs(GLOW_PRESETS) do
        out[#out + 1] = { text = Dot(p.c) .. p.name, checked = p.name == name, func = function() o.set({ unpack(p.c) }) end }
    end
    out[#out + 1] = { text = (name == "Own colour" and Dot(now) or "") .. "Another colour...", checked = name == "Own colour", func = function()
        local from = now or CDP.db.glowColor
        Kit.PickColor(from[1], from[2], from[3], 1, false, function(r, g, b)
            -- The picker also reports the colour it opened on, and Cancel hands it back.
            -- For an ability that had no glow, that means still none.
            local same = r == from[1] and g == from[2] and b == from[3]
            if same and not now then o.set(nil) else o.set({ r, g, b, 1 }) end
        end)
    end }
end

--------------------------------------------------------------------------------
-- Abilities page
--------------------------------------------------------------------------------
local ROW_H, HEAD_H = 38, 30
-- Each column's distance from the right end of a row, and how wide it is.
local GLOW_X, GLOW_W = 56, 142
local SOUND_X, SOUND_W = 206, 152
local TIME_X = 392

local rows, heads = {}, {}
local list, emptyText

local function Shown()
    local out, group = {}, nil
    local filter = search:lower()
    for _, entry in ipairs(CDP.catalog) do
        if (not trackedOnly or CDP.IsEnabled(entry))
           and (filter == "" or entry.name:lower():find(filter, 1, true)) then
            if entry.group ~= group then
                group = entry.group
                out[#out + 1] = { head = group }
            end
            out[#out + 1] = { entry = entry }
        end
    end
    return out
end

local function TrackShown(on)
    for _, item in ipairs(Shown()) do
        if item.entry then CDP.SetEnabled(item.entry, on, true) end
    end
    CDP.BuildWatch()
    CDP.RefreshOptions()
end

-- A small field in a row that opens a list. Loud when it counts, quiet when it is set but
-- not in use, and out of the way until pointed at when there is nothing to say.
local function Chip(row, width, x)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(width, 26)
    b:SetPoint("RIGHT", -x, 0)
    local box = Kit.Round(b, 6, K.well)
    b.dot = Kit.Glyph(b, "disc", 10)
    b.dot:SetPoint("LEFT", 10, 0)
    b.text = Kit.Text(b, "", 11.5)
    b.text:SetWordWrap(false)
    local arrow = Kit.Glyph(b, "chevron", 9, K.sub)
    arrow:SetPoint("RIGHT", -9, 0)
    function b:Paint()
        local hot = self.over
        box:SetColor(unpack(hot and K.hover or K.well))
        box:SetShown(self.assigned or hot)
        arrow:SetShown(self.assigned or hot)
        self.text:SetTextColor(unpack((hot or self.assigned) and K.text or K.faint))
        self:SetAlpha((hot or self.live) and 1 or (self.assigned or row.over) and 0.5 or 0)
    end
    -- `live`: this choice is what will be used.
    function b:Say(text, assigned, live, color)
        self.assigned, self.live = assigned and true or false, live
        self.dot:SetShown(color and true or false)
        if color then self.dot:SetVertexColor(color[1], color[2], color[3]) end
        self.text:SetText(text)
        self.text:ClearAllPoints()
        self.text:SetPoint("LEFT", color and 26 or 10, 0)
        self.text:SetPoint("RIGHT", -22, 0)
        self:Paint()
    end
    return b
end

local function AbilityRow(i)
    local row = rows[i]
    if row then return row end
    row = Kit.ListRow(list.content, { toggle = true, height = ROW_H - 2, iconSize = 24 })
    local function Track() CDP.SetEnabled(row.entry, not CDP.IsEnabled(row.entry)); CDP.RefreshOptions() end
    row.onClick = function(_, button) if button ~= "RightButton" then Track() end end
    row.onToggle = Track

    -- The lists outlive a redraw, and a redraw can hand this row another ability, so each
    -- one keeps hold of the entry it was opened for.
    row.sound = Chip(row, SOUND_W, SOUND_X)
    row.sound:SetScript("OnClick", function(self)
        local key = row.entry.key
        Kit.Menu.Open(self, SoundItems({
            none = true,
            owner = function() return self end,
            get = function() return CDP.char.sounds[key] end,
            set = function(v) CDP.char.sounds[key] = v end,
            before = function(out)
                OfferPerAbility(out, SoundMode, SetSoundMode, "Sounds are off", "Every ability plays the same sound")
            end,
        }), nil, SOUND_W)
    end)

    row.play = Kit.Button(row, "", 24, 24, function() CDP.PlayCue(CDP.char.sounds[row.entry.key]) end, "ghost")
    row.play:SetIcon("play", 10)
    row.play:SetPoint("RIGHT", row.sound, "LEFT", -2, 0)
    row.play.tip = "Hear it"

    row.glow = Chip(row, GLOW_W, GLOW_X)
    row.glow:SetScript("OnClick", function(self)
        local entry = row.entry
        local function Now() return CDP.char.glows[entry.key] end
        local function Done()
            CDP.Glow.Preview(entry)
            CDP.RefreshOptions()
        end
        Kit.Menu.Open(self, function()
            local out, per = {}, Now()
            OfferPerAbility(out, GlowMode, SetGlowMode, "The action bar glow is off", "Every ability glows the same")
            AddGlowItems(out, {
                none = true,
                get = function() return Now() and Now().color end,
                set = function(color)
                    CDP.char.glows[entry.key] = color
                        and { color = color, hold = Now() and Now().hold or CDP.db.glowHold } or nil
                    Done()
                end,
            })
            if per then
                out[#out + 1] = { divider = true }
                out[#out + 1] = { text = "Glows for", title = true }
                for _, h in ipairs(HOLDS) do
                    out[#out + 1] = {
                        text = ("%.1f s"):format(h), keepOpen = true,
                        checked = math.abs((per.hold or CDP.db.glowHold) - h) < 0.01,
                        func = function() per.hold = h; Done() end,
                    }
                end
            end
            return out
        end, nil, GLOW_W)
    end)

    local function Over(on)
        row.over = on
        row:Hot(on)
        row.sound:Paint()
        row.glow:Paint()
    end
    for _, f in ipairs({ row, row.toggle, row.play, row.sound, row.glow }) do
        f:HookScript("OnEnter", function(self)
            self.over = true
            Over(true)
            if self == row and row.why then Kit.ShowTip(self, row.entry.name, row.why) end
        end)
        f:HookScript("OnLeave", function(self)
            self.over = false
            Over(false)
            if self == row then GameTooltip:Hide() end
        end)
    end
    rows[i] = row
    return row
end

local function FillRow(row, entry)
    local on = CDP.IsEnabled(entry)
    row.entry, row.kitLabel = entry, entry.name
    row.why = nil

    -- Only a length known for sure can say "too short": see CDP.UnderMinimum.
    local note = ""
    if CDP.UnderMinimum(entry) then
        note = "|cffff9933" .. Seconds(CDP.TrustedLength(entry)) .. ", too short|r"
        row.why = "It is on, but shorter than your minimum cooldown of " .. Seconds(CDP.db.minCooldown)
                  .. ", so it never pulses. The minimum is on the Behaviour page."
    elseif CDP.Length(entry) then
        note = Seconds(CDP.Length(entry))
    end
    -- Off without anybody having switched it off: say which rule did it.
    if not on and entry.kind == "spell" and CDP.char.spells[entry.id] == nil then
        local length = CDP.Length(entry)
        if not entry.core and not CDP.db.includeGeneral then
            row.why = "Off by itself: general, racial and profession abilities are only tracked when you switch them on, here or all together on the Behaviour page."
        elseif length and length < CDP.db.minCooldown then
            row.why = "Off by itself: its cooldown is shorter than your minimum of " .. Seconds(CDP.db.minCooldown)
                      .. ". The minimum is on the Behaviour page."
        end
    end
    row:Set({ title = entry.name, icon = entry.icon or 134400, note = note, on = on, dim = not on })
    row.note:ClearAllPoints()
    row.note:SetPoint("RIGHT", -TIME_X, 0)

    -- A sound or glow for something that never pulses is a setting that can only
    -- disappoint, so only tracked abilities offer them.
    row.sound:SetShown(on)
    row.glow:SetShown(on)
    local sound, glow = CDP.char.sounds[entry.key], CDP.char.glows[entry.key]
    row.play:SetShown(on and sound ~= nil)
    if not on then return end
    row.sound.kitLabel = "Sound for " .. entry.name
    row.sound:Say(sound and CDP.SoundByKey(sound).name or "No sound", sound, SoundMode() == "per")
    row.glow.kitLabel = "Glow for " .. entry.name
    row.glow:Say(glow and ("%s  |cff8f99ab%.1f s|r"):format(GlowName(glow.color), glow.hold or CDP.db.glowHold) or "No glow",
                 glow, GlowMode() == "per", glow and glow.color)
end

local function RefreshList()
    local items = Shown()
    local y, nRow, nHead = 4, 0, 0
    for _, item in ipairs(items) do
        if item.head then
            nHead = nHead + 1
            local head = heads[nHead]
            if not head then
                head = Kit.Text(list.content, "", 11, K.sub)
                heads[nHead] = head
            end
            if nHead > 1 then y = y + 8 end
            head:SetText(item.head)
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 12, -y - 6)
            head:Show()
            y = y + 26
        else
            nRow = nRow + 1
            local row = AbilityRow(nRow)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            FillRow(row, item.entry)
            row:Show()
            y = y + ROW_H
        end
    end
    for i = nRow + 1, #rows do rows[i]:Hide() end
    for i = nHead + 1, #heads do heads[i]:Hide() end
    list.content:SetHeight(y + 8)
    list:UpdateBar()

    emptyText:SetShown(#items == 0)
    emptyText:SetText(#CDP.catalog == 0 and "No abilities with a cooldown found yet."
                      or search ~= "" and "Nothing matches \"" .. search .. "\"."
                      or "Nothing is being tracked.")
end

-- The top of the sound and glow columns: says how that column is used, and changes it.
local function ColumnHead(parent, what, width, x, mode, set)
    local b = Kit.Button(parent, "", width, 22, function(self)
        local out = {}
        for _, m in ipairs(MODES) do
            out[#out + 1] = { text = m.label, checked = mode() == m.key, func = function()
                set(m.key)
                CDP.RefreshOptions()
            end }
        end
        out[#out + 1] = { divider = true }
        out[#out + 1] = { text = what .. " settings...", func = function() window:Open("alerts") end }
        Kit.Menu.Open(self, out, nil, width)
    end, "ghost")
    b:SetPoint("RIGHT", -x, 0)
    b.kitLabel = what .. " column"
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", 10, 0)
    -- The kit nudges centred words when pressed, which these are not.
    b:SetScript("OnMouseDown", nil)
    b:SetScript("OnMouseUp", nil)
    local arrow = Kit.Glyph(b, "chevron", 9, K.sub)
    arrow:SetPoint("RIGHT", -9, 0)
    function b.Refresh()
        for _, m in ipairs(MODES) do
            if m.key == mode() then b:SetLabel(what .. ": " .. m.label:lower()) end
        end
    end
    return b
end

local function BuildAbilitiesPage()
    local page = window:Page({
        key = "abilities", label = "Abilities", icon = "list", fill = true, side = false,
        subtitle = function()
            if not CDP.db.enabled then return "Pulses are off. Turn them on under Behaviour." end
            return ("Tracking |cff8cd2ff%d|r of %d on this character."):format(#CDP.watch, #CDP.catalog)
        end,
    })
    local body = page.body

    local field = Kit.Field(body, { label = "Search abilities", placeholder = "Search", icon = "search", live = function(text)
        search = text
        RefreshList()
        list:Go(0, true)
    end })
    field:SetPoint("TOPLEFT")
    field:SetWidth(250)

    local only = Kit.Toggle(body, function()
        trackedOnly = not trackedOnly
        window:Refresh()
    end, 16)
    only.kitLabel = "Tracked only"
    only:SetPoint("LEFT", field, "RIGHT", 16, 0)
    Kit.Text(body, "Tracked only", 11.5, K.sub):SetPoint("LEFT", only, "RIGHT", 8, 0)

    local auto = Kit.Button(body, "Back to auto", 104, 28, function()
        CDP.ResetSelections()
        CDP.RefreshOptions()
    end)
    auto.tip = "Forgets what you switched yourself. Abilities are tracked if their cooldown is at least your minimum."
    auto:SetPoint("TOPRIGHT", -14, 0)
    local none = Kit.Button(body, "Disable all", 92, 28, function() TrackShown(false) end)
    none:SetPoint("RIGHT", auto, "LEFT", -8, 0)
    local all = Kit.Button(body, "Enable all", 92, 28, function() TrackShown(true) end)
    all:SetPoint("RIGHT", none, "LEFT", -8, 0)
    all.tip = "Every ability in the list below. A search narrows it."
    none.tip = all.tip

    -- Everything below hangs from the thing above it, so the list cannot end up under the
    -- buttons. It once did, when its top was a number worked out by hand.
    local panel = CreateFrame("Frame", nil, body)
    panel:SetPoint("TOPLEFT", field, "BOTTOMLEFT", 0, -12)
    panel:SetPoint("BOTTOMRIGHT", -14, 0)
    Kit.Panel(panel, 10, K.card, K.cardRim)
    local head = CreateFrame("Frame", nil, panel)
    head:SetPoint("TOPLEFT", 8, -5)
    head:SetPoint("TOPRIGHT", -14, -5)
    head:SetHeight(HEAD_H)
    Kit.Text(head, "Ability", 11, K.sub):SetPoint("LEFT", 12, 0)
    Kit.Text(head, "Cooldown", 11, K.sub):SetPoint("RIGHT", -TIME_X, 0)
    local sound = ColumnHead(head, "Sound", SOUND_W, SOUND_X, SoundMode, SetSoundMode)
    local glow = ColumnHead(head, "Glow", GLOW_W, GLOW_X, GlowMode, SetGlowMode)
    local track = Kit.Text(head, "Track", 11, K.sub)
    track:SetPoint("CENTER", head, "RIGHT", -24, 0)
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 8, -4)
    line:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", -8, -4)
    line:SetHeight(1)
    line:SetColorTexture(unpack(K.line))

    list = Kit.Scroll(panel, page.width - 22)
    list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -5)
    list:SetPoint("BOTTOMRIGHT", -14, 6)
    Kit.Fade(list, K.card)
    emptyText = Kit.Text(panel, "", 12, K.sub)
    emptyText:SetPoint("CENTER")

    page.onRefresh = function()
        only:SetOn(trackedOnly)
        sound.Refresh()
        glow.Refresh()
        RefreshList()
    end
end

--------------------------------------------------------------------------------
-- Icon page
--------------------------------------------------------------------------------
local OUTLINE_NAMES = { NONE = "None", OUTLINE = "Thin", THICKOUTLINE = "Thick" }

local function BuildIconPage()
    local page = window:Page({
        key = "icon", label = "Icon", icon = "star",
        subtitle = "How the pulse looks and moves.",
    })

    local card = page:Card("Look")
    card:Slider(General("size", { label = "Size", min = 16, max = 160, step = 2 }))
    card:Slider(General("alpha", { label = "Opacity", min = 0.05, max = 1, step = 0.05, percent = true }))
    local masque = _G.LibStub and _G.LibStub("Masque", true)
    card:Switch(General("masque", {
        label = "Let Masque skin it",
        desc = CDP.masqueActive and "Skinned now, in the group nugsCooldownPulse."
               or masque and "Takes effect after a /reload."
               or "Masque is not installed.",
        grey = function() return not masque end,
    }, function() CDP.Print("Masque setting changed - /reload to apply.") end))

    card = page:Card("Movement")
    card:Slider(General("popScale", { label = "Starts at", desc = "Shrinks as it fades in.",
        min = 1, max = 3, step = 0.05, percent = true }))
    card:Slider(General("fadeIn", { label = "Fade in", min = 0, max = 1.5, step = 0.05, format = "%.2f s" }))
    card:Slider(General("hold", { label = "Stay", min = 0, max = 5, step = 0.05, format = "%.2f s" }))
    card:Slider(General("fadeOut", { label = "Fade out", min = 0, max = 3, step = 0.05, format = "%.2f s" }))

    card = page:Card("Ability name")
    local function Nameless() return not CDP.db.showName end
    card:Switch(General("showName", { label = "Show it under the icon" }))
    local font = General("fontKey", { label = "Font", grey = Nameless })
    font.text = function() return tostring(font.get()) end
    font.font = CDP.FontPath
    font.items = function()
        local out = {}
        for _, f in ipairs(CDP.FontList()) do
            out[#out + 1] = { text = f.name, font = f.path, checked = f.name == font.get(),
                              func = function() font.set(f.name); window:Changed() end }
        end
        return out
    end
    card:Dropdown(font)
    card:Slider(General("fontSize", { label = "Text size", min = 6, max = 32, step = 1, grey = Nameless }))
    local outlines = {}
    for i, key in ipairs(CDP.OUTLINES) do outlines[i] = { key = key, label = OUTLINE_NAMES[key] or key } end
    card:Segment(General("fontOutline", { label = "Outline", options = outlines, grey = Nameless }))
end

--------------------------------------------------------------------------------
-- Placing page
--------------------------------------------------------------------------------

-- Which way a row of icons grows, each way as a small picture: the blue square is the spot
-- the player placed, the others are where the rest go.
local GROWS = {
    { key = "centered", label = "Centred", at = { { -1, 0 }, { 0, 0, true }, { 1, 0 } } },
    { key = "right",    label = "Right",   at = { { -1, 0, true }, { 0, 0 }, { 1, 0 } } },
    { key = "left",     label = "Left",    at = { { -1, 0 }, { 0, 0 }, { 1, 0, true } } },
    { key = "up",       label = "Up",      at = { { 0, -1, true }, { 0, 0 }, { 0, 1 } } },
    { key = "down",     label = "Down",    at = { { 0, -1 }, { 0, 0 }, { 0, 1, true } } },
}
local TILE_H, TILE_GAP = 78, 8

local function GrowTile(holder, grow, width)
    local tile = CreateFrame("Button", nil, holder)
    tile.kitLabel = grow.label
    tile:SetSize(width, TILE_H)
    local box = Kit.Panel(tile, 8, K.well, K.cardRim)
    for _, at in ipairs(grow.at) do
        local sq = tile:CreateTexture(nil, "ARTWORK")
        sq:SetSize(11, 11)
        sq:SetPoint("CENTER", tile, "TOP", at[1] * 14, -31 + at[2] * 14)
        sq:SetColorTexture(unpack(at[3] and C.accent or K.faint))
    end
    local name = Kit.Text(tile, grow.label, 11.5, K.sub)
    name:SetPoint("BOTTOM", 0, 8)
    local function Paint()
        -- Not the accent while greyed: half see-through, the rim shows behind the whole tile.
        local lit = tile.chosen and CDP.db.mode == "row"
        box:SetRim(unpack(lit and C.accent or tile.over and K.hover or K.cardRim))
        name:SetTextColor(unpack((tile.chosen or tile.over) and K.text or K.sub))
    end
    tile:SetScript("OnClick", function()
        if CDP.db.mode ~= "row" then return end
        CDP.db.grow = grow.key
        window:Changed()
    end)
    tile:SetScript("OnEnter", function(self) self.over = CDP.db.mode == "row"; Paint() end)
    tile:SetScript("OnLeave", function(self) self.over = false; Paint() end)
    function tile.Refresh()
        tile.chosen = CDP.db.grow == grow.key
        Paint()
    end
    return tile
end

local function BuildPlacingPage()
    local page = window:Page({
        key = "placing", label = "Placing", icon = "move",
        subtitle = "Where it appears, and what happens when several land together.",
    })

    local card = page:Card("Position")
    -- As far as the screen goes. The numbers count from its centre, which is what the
    -- anchor has always stored, so the same ones give the same spot on every character.
    local function Along(axis, label, screen)
        local most = math.max(400, math.floor(screen / 2))
        card:Slider({
            label = label, min = -most, max = most, step = 1,
            get = function() return CDP.db.anchor[axis] end,
            set = function(v) CDP.db.anchor[axis] = v end,
            default = function() return CDP.defaults.anchor[axis] end,
        })
    end
    Along("x", "Left or right", UIParent:GetWidth() or 0)
    Along("y", "Down or up", UIParent:GetHeight() or 0)
    card:Buttons({
        { label = "Drag it into place", icon = "move", func = function() CDP.Pulse:ToggleLock(false) end,
          tip = "Puts this window away and shows a blue box to drag." },
        { label = "Reset position", icon = "revert", func = ResetPosition },
    })

    card = page:Card("Several at once")
    local function Single() return CDP.db.mode ~= "row" end
    card:Segment(General("mode", { label = "Show them", options = {
        { key = "single", label = "One at a time" }, { key = "row", label = "In a row" } } }))
    local holder, tiles = CreateFrame("Frame"), {}
    local tileW = (page.width - 32 - TILE_GAP * (#GROWS - 1)) / #GROWS
    for i, grow in ipairs(GROWS) do
        tiles[i] = GrowTile(holder, grow, tileW)
        tiles[i]:SetPoint("TOPLEFT", (i - 1) * (tileW + TILE_GAP), 0)
    end
    holder.Refresh = function() for _, t in ipairs(tiles) do t.Refresh() end end
    card:Custom(holder, TILE_H, { label = "The row grows", grey = Single })
    card:Slider(General("maxIcons", { label = "Most at once", min = 1, max = 8, step = 1, grey = Single }))
    card:Button({ label = "Which comes first", desc = "Your order decides which one you see first.",
        button = "Set the order...", func = function() CDP.TogglePriority() end })
end

--------------------------------------------------------------------------------
-- Sound and glow page
--------------------------------------------------------------------------------
local function BuildAlertsPage()
    local page = window:Page({
        key = "alerts", label = "Sound and glow", icon = "bell",
        subtitle = "Other ways to be told, along with the icon.",
    })

    local card = page:Card("Sound")
    card:Segment({
        label = "Play a sound", options = MODES, get = SoundMode, set = SetSoundMode,
        default = function() return CDP.defaults.soundEnabled and CDP.defaults.soundMode or "off" end,
    })
    local row
    row = card:Dropdown({
        label = "Which sound", desc = "Sound packs are listed too.",
        grey = function() return SoundMode() ~= "one" end,
        text = function() return CDP.SoundByKey(CDP.db.soundKey).name end,
        items = SoundItems({
            owner = function() return row.control end,
            get = function() return CDP.db.soundKey end,
            set = function(v) CDP.db.soundKey = v end,
        }),
    })
    card:Buttons({
        { label = "Play it", icon = "play", func = function() CDP.PlayCue(CDP.db.soundKey) end,
          grey = function() return SoundMode() ~= "one" end },
        { label = "Your own sounds...", icon = "sound", func = function() OpenSoundForm() end },
    })
    card:Note("Pick them on the Abilities page. One without a sound stays silent.",
              function() return SoundMode() == "per" end)

    card = page:Card("Action bar glow")
    card:Segment({
        label = "Light up the button", options = MODES, get = GlowMode, set = SetGlowMode,
        default = function() return CDP.defaults.actionGlow and CDP.defaults.glowMode or "off" end,
    })
    local function NotShared() return GlowMode() ~= "one" end
    card:Dropdown({
        label = "Colour", grey = NotShared,
        text = function() return Dot(CDP.db.glowColor) .. GlowName(CDP.db.glowColor) end,
        items = function()
            local out = {}
            AddGlowItems(out, {
                get = function() return CDP.db.glowColor end,
                set = function(c) CDP.db.glowColor = c; window:Changed() end,
            })
            return out
        end,
    })
    card:Slider(General("glowHold", { label = "Glows for", min = 0.4, max = 3, step = 0.1, format = "%.1f s", grey = NotShared }))
    card:Slider(General("glowSize", { label = "Spill", desc = "How far it reaches past the button.",
        min = 0, max = 24, step = 1, grey = function() return GlowMode() == "off" end }))
    card:Buttons({ { label = "Show it on my bars", icon = "eye", func = function() CDP.Glow.Test() end,
        grey = function() return GlowMode() == "off" end } })
    card:Note("Pick them on the Abilities page. One without a colour does not glow.",
              function() return GlowMode() == "per" end)
end

--------------------------------------------------------------------------------
-- Behaviour page
--------------------------------------------------------------------------------
local function BuildBehaviourPage()
    local page = window:Page({
        key = "behaviour", label = "Behaviour", icon = "tune",
        subtitle = "What gets tracked, and when it may pulse.",
    })

    local card = page:Card("Pulses")
    card:Switch(General("enabled", { label = "Pulses on", desc = "When off, nothing sounds or glows either." }))
    card:Slider(General("lead", { label = "Announce early",
        desc = "Makes up for your reaction time.", min = 0, max = 2, step = 0.05, format = "%.2f s" }))

    card = page:Card("What to track")
    card:Slider(General("minCooldown", { label = "Minimum cooldown", desc = "Anything shorter never pulses.",
        min = 1, max = 300, step = 1, format = "%d s" }, CDP.BuildWatch))
    card:Switch(General("trackTrinkets", { label = "Equipped trinkets" }, CDP.BuildWatch))
    card:Switch(General("includeGeneral", { label = "General, racial and profession abilities" }, CDP.RebuildCatalog))

    -- No pulse, glow or sound at all while these hold, and nothing is saved up for later.
    card = page:Card("When to stay quiet")
    card:Switch(General("onlyInCombat", { label = "Only pulse in combat" }))
    for _, opt in ipairs(CDP.HIDE_OPTIONS) do
        card:Switch({
            label = opt.label, desc = opt.tip,
            get = function() return (CDP.db.hideWhen or {})[opt.key] end,
            set = function(v)
                CDP.db.hideWhen = CDP.db.hideWhen or {}
                CDP.db.hideWhen[opt.key] = v and true or false
                if CDP.RecheckHide then CDP.RecheckHide() end
            end,
            default = function() return CDP.defaults.hideWhen[opt.key] end,
        })
    end
end

--------------------------------------------------------------------------------
-- Profiles page
--------------------------------------------------------------------------------
local profileName = ""

local function ConfirmDelete(name)
    StaticPopupDialogs["NUGSCOOLDOWNPULSE_DELETE_PROFILE"] = StaticPopupDialogs["NUGSCOOLDOWNPULSE_DELETE_PROFILE"] or {
        text = "Delete the profile \"%s\"?", button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
        OnAccept = function(_, which)
            if CDP.DeleteProfile(which) then CDP.Print("profile deleted: " .. which) end
            CDP.RefreshOptions()
        end,
        timeout = 0, whileDead = true, hideOnEscape = true,
    }
    StaticPopup_Show("NUGSCOOLDOWNPULSE_DELETE_PROFILE", name, nil, name)
end

local function ProfileRow(holder, i)
    local row = Kit.ListRow(holder, { height = 42 })
    row:SetPoint("TOPLEFT", -8, -(i - 1) * 44)
    row:SetPoint("TOPRIGHT", 8, -(i - 1) * 44)
    row.trash = Kit.Button(row, "", 28, 26, function() ConfirmDelete(row.kitLabel) end, "danger")
    row.trash:SetIcon("trash", 12)
    row.trash.tip = "Delete"
    row.trash:SetPoint("RIGHT", -8, 0)
    row.load = Kit.Button(row, "Load", 60, 26, function()
        if CDP.LoadProfile(row.kitLabel) then CDP.Print("profile loaded: " .. row.kitLabel) end
    end)
    row.load:SetPoint("RIGHT", row.trash, "LEFT", -6, 0)
    -- Puts the name in the box, ready to be saved over.
    row.onClick = function()
        profileName = row.kitLabel
        CDP.RefreshOptions()
    end
    return row
end

local function BuildProfilesPage()
    local page = window:Page({
        key = "profiles", label = "Profiles", icon = "copy",
        subtitle = "Save this look, and load it on any character.",
    })

    local card = page:Card("Save these settings")
    local holder = CreateFrame("Frame")
    local save = Kit.Button(holder, "Save", 84, 28, function()
        local name = CDP.TrimName(profileName)
        local existed = CDP.Profile.account.profiles[name] ~= nil
        if CDP.SaveProfile(name) then
            CDP.Print((existed and "profile updated: " or "profile saved: ") .. name)
            profileName = ""
            CDP.RefreshOptions()
        end
    end, "primary")
    save:SetPoint("TOPRIGHT")
    local function DressSave()
        local name = CDP.TrimName(profileName)
        save:SetLabel(CDP.Profile.account.profiles[name] and "Update" or "Save")
        save:SetGrey(name == "")
    end
    local field = Kit.Field(holder, {
        label = "Profile name", placeholder = "Profile name", maxLetters = 60,
        get = function() return profileName end,
        set = function(v) profileName = v end,
        live = function(v) profileName = v; DressSave() end,
    })
    field:SetPoint("TOPLEFT")
    field:SetPoint("RIGHT", save, "LEFT", -8, 0)
    holder.Refresh = function() field:Sync(); DressSave() end
    card:Custom(holder, 28)
    card:Note("Which abilities you track, their order, sounds and glows belong to each character and are not part of a profile.")

    card = page:Card("Saved profiles")
    local listed, profileRows, row = CreateFrame("Frame"), {}, nil
    listed.Refresh = function()
        local names = CDP.ProfileNames()
        local active, matches = CDP.ProfileStatus()
        for i, name in ipairs(names) do
            local r = profileRows[i] or ProfileRow(listed, i)
            profileRows[i] = r
            r.kitLabel = name
            -- "Changed since" is the honest state after loading one and then touching a
            -- setting: the change is not in the profile until it is saved again.
            r:Set({ title = name, glyph = "copy", sub = name == active and (matches and "|cff8cd2ffLoaded|r" or "|cff8cd2ffLoaded|r, changed since") or nil })
            r.note:ClearAllPoints()
            r.note:SetPoint("RIGHT", r.load, "LEFT", -10, 0)
            r:Show()
        end
        for i = #names + 1, #profileRows do profileRows[i]:Hide() end
        row.controlH = math.max(1, #names * 44 - 2)
        listed:SetHeight(row.controlH)
    end
    local function Any() return #CDP.ProfileNames() > 0 end
    row = card:Custom(listed, 42, { show = Any })
    card:Note("None yet. Type a name above and save.", function() return not Any() end)
end

--------------------------------------------------------------------------------
-- The side panel: the pulse itself, and the glow on a picture of a button
--------------------------------------------------------------------------------
local mock

-- What the glow would show next: with each ability its own, one that has a colour.
local function GlowEntry(pulsing)
    if GlowMode() ~= "per" then return pulsing end
    for _, entry in ipairs(CDP.PriorityList()) do
        if CDP.char.glows[entry.key] then return entry end
    end
end

local function RefreshSide()
    preview:Refresh()
    if GlowMode() == "off" then
        mock.sub:SetText("The glow is off.")
    elseif GlowMode() == "per" then
        local entry = GlowEntry()
        mock.sub:SetText(entry and entry.name or "No ability has a glow yet.")
    else
        mock.sub:SetText("Every tracked ability.")
    end
    mock:SetAlpha(GlowMode() == "off" and 0.4 or 1)
    sideNote:SetText(not CDP.db.enabled and "Pulses are off"
                     or preview.shrunk < 0.995 and ("Shown at |cffffd56b%d%%|r to fit"):format(preview.shrunk * 100)
                     or "Shown at its real size")
end

local function BuildSide(side)
    local title = Kit.Text(side, "Live preview", 12.5)
    title:SetPoint("TOPLEFT", 15, -14)
    local hint = Kit.Text(side, "Your own abilities, as they will pulse.", 11, K.sub)
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)

    preview = CDP.Pulse:CreatePreview(side, SIDE_W - 20, 350)
    preview:SetPoint("TOP", 0, -56)

    local line = side:CreateTexture(nil, "ARTWORK")
    line:SetPoint("BOTTOMLEFT", 15, 142)
    line:SetPoint("BOTTOMRIGHT", -15, 142)
    line:SetHeight(1)
    line:SetColorTexture(unpack(K.line))

    mock = CreateFrame("Frame", nil, side)
    mock:SetSize(40, 40)
    mock:SetPoint("BOTTOMLEFT", 44, 72)
    local edge = mock:CreateTexture(nil, "BACKGROUND")
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0, 0, 0, 1)
    mock.icon = mock:CreateTexture(nil, "ARTWORK")
    mock.icon:SetAllPoints()
    mock.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    mock.icon:SetTexture(134400)
    local name = Kit.Text(side, "On your action bar", 12)
    name:SetPoint("LEFT", mock, "RIGHT", 38, 9)
    mock.sub = Kit.Text(side, "", 11, K.sub)
    mock.sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -5)
    mock.sub:SetPoint("RIGHT", side, "RIGHT", -12, 0)
    mock.sub:SetWordWrap(false)

    preview.onPulse = function(pulsing)
        local entry = GlowEntry(pulsing)
        mock.icon:SetTexture(CDP.EntryIcon(entry or pulsing) or 134400)
        if entry then CDP.Glow.Sample(mock, entry) end
    end

    local dot = Kit.Glyph(side, "disc", 7, C.gold)
    dot:SetPoint("BOTTOMLEFT", 16, 16)
    sideNote = Kit.Text(side, "", 11.5)
    sideNote:SetPoint("LEFT", dot, "RIGHT", 8, 0)
end

--------------------------------------------------------------------------------
-- The order
-- Which icon wins when several cooldowns land together. Arrows rather than dragging: the
-- list is short, and an arrow cannot drop a row somewhere you did not mean.
--------------------------------------------------------------------------------
local ORDER_W, ORDER_H, ORDER_ROW = 380, 500, 38

local function RefreshOrder()
    if not (orderPopup and orderPopup:IsShown()) then return end
    local f = orderPopup
    local entries = CDP.PriorityList()
    for i, entry in ipairs(entries) do
        local row = f.rows[i]
        if not row then
            row = Kit.ListRow(f.scroll.content, { height = ORDER_ROW - 2, iconSize = 24 })
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ORDER_ROW)
            row:SetPoint("TOPRIGHT", 0, -(i - 1) * ORDER_ROW)
            row.rank = Kit.Text(row, tostring(i), 11, K.sub)
            row.rank:SetPoint("RIGHT", row, "LEFT", 28, 0)
            local function Mover(icon, by)
                local b = Kit.Button(row, "", 26, 26, function()
                    if CDP.MovePriority(row.entryKey, by) then CDP.RefreshOptions() end
                end, "ghost")
                b:SetIcon(icon, 12)
                b:HookScript("OnEnter", function() row:Hot(true) end)
                b:HookScript("OnLeave", function() row:Hot(false) end)
                return b
            end
            row.down, row.up = Mover("down", 1), Mover("up", -1)
            row.down:SetPoint("RIGHT", -6, 0)
            row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
            f.rows[i] = row
        end
        row.entryKey, row.kitLabel = entry.key, entry.name
        row:Set({ title = entry.name, icon = entry.icon or 134400, indent = 26 })
        row.note:ClearAllPoints()
        row.note:SetPoint("RIGHT", row.up, "LEFT", -4, 0)
        row.up:SetGrey(i == 1)
        row.down:SetGrey(i == #entries)
        row:Show()
    end
    for i = #entries + 1, #f.rows do f.rows[i]:Hide() end
    f.scroll.content:SetHeight(math.max(1, #entries * ORDER_ROW))
    f.scroll:UpdateBar()
    f.empty:SetShown(#entries == 0)
    f.clear:SetGrey(next(CDP.char.priority) == nil)
end

local function BuildOrder()
    local f = Kit.Popup({
        name = "nugsCooldownPulsePriority", owner = window, width = ORDER_W, height = ORDER_H,
        title = "Which comes first", subtitle = "When several land together, the highest is shown first.",
    })
    -- In a fight the popup cannot listen for Escape itself, so the game closes it.
    tinsert(UISpecialFrames, "nugsCooldownPulsePriority")
    local panel = CreateFrame("Frame", nil, f.body)
    panel:SetPoint("TOPLEFT")
    panel:SetPoint("BOTTOMRIGHT", 0, 40)
    Kit.Panel(panel, 10, K.card, K.cardRim)
    f.scroll = Kit.Scroll(panel, ORDER_W - 36 - 20)
    f.scroll:SetPoint("TOPLEFT", 6, -6)
    f.scroll:SetPoint("BOTTOMRIGHT", -14, 6)
    Kit.Fade(f.scroll, K.card)
    f.rows = {}
    f.empty = Kit.Text(panel, "Nothing is being tracked yet.", 12, K.sub)
    f.empty:SetPoint("CENTER")
    f.clear = Kit.Button(f.body, "Clear order", 100, 28, function()
        CDP.ResetPriority()
        CDP.RefreshOptions()
    end)
    f.clear:SetPoint("BOTTOMLEFT")
    local note = Kit.Text(f.body, "Without an order, they go by name.", 11, K.sub)
    note:SetPoint("LEFT", f.clear, "RIGHT", 12, 0)
    f:HookScript("OnShow", RefreshOrder)
    orderPopup = f
end

--------------------------------------------------------------------------------
-- Your own sounds
--
-- Paste a path, press Test, hear it, name it. The name is then in every sound list, in the
-- other nugs addons too.
--
-- Test is not decoration: the game says nothing at all about a file it cannot find, so a
-- path is checked by playing it before it can be kept. Without that, people would find out
-- it was wrong by hearing silence in a raid.
--------------------------------------------------------------------------------
local FORM_W, FORM_H, FORM_ROW = 460, 540, 34

local function BuildSoundForm()
    local f = Kit.Popup({
        owner = window, width = FORM_W, height = FORM_H,
        title = "Your own sounds", subtitle = "They join every sound list, in the other nugs addons too.",
    })
    local body = f.body

    -- At the top, before the boxes: everything people get wrong here is decided before
    -- they reach them.
    local y = 4
    local function Step(n, words, height)
        Kit.Text(body, tostring(n), 11.5, C.gold):SetPoint("TOPLEFT", 2, -y)
        local t = Kit.Text(body, words, 11.5, K.sub)
        t:SetPoint("TOPLEFT", 20, -y)
        t:SetWidth(FORM_W - 36 - 20)
        t:SetSpacing(3)
        y = y + height
    end
    Step(1, "Put your |cffe6ebf2.ogg|r or |cffe6ebf2.mp3|r inside any addon's folder, with the game closed. "
         .. "For a file added while it runs, a /reload is not enough.", 38)
    Step(2, "Paste its path here, with every folder and the ending, like\n"
         .. "|cff8cd2ffInterface/AddOns/EXBoss/Sound/testsplat.ogg|r", 38)
    Step(3, "Press Test. If you hear it, name it and save it.", 26)

    local verified, save, test
    local status = Kit.Text(body, "", 11, K.sub)
    local function Say(words, color)
        status:SetText(words)
        status:SetTextColor(unpack(color or K.sub))
    end
    -- On every edit: a tick left from the last path would be a claim about one nobody
    -- has tested.
    local function Unverify()
        verified = nil
        save:SetGrey(true)
        Say("")
    end

    local path = Kit.Field(body, { label = "File path", placeholder = "File path", maxLetters = 500, live = Unverify })
    path:SetPoint("TOPLEFT", 0, -y)
    path:SetWidth(FORM_W - 36 - 92)
    local name = Kit.Field(body, { label = "Sound name", placeholder = "Name", maxLetters = 60 })
    name:SetPoint("TOPLEFT", path, "BOTTOMLEFT", 0, -8)
    name:SetWidth(FORM_W - 36 - 92)

    test = Kit.Button(body, "Test", 84, 28, function()
        local typed = path:GetText() or ""
        local ok, why = CDP.VerifySound(typed)
        verified = ok and CDP.TrimName(typed) or nil
        save:SetGrey(not ok)
        Say(ok and "Played. Give it a name and save it." or why, ok and C.accent or C.gold)
        if ok and (name:GetText() or "") == "" then
            -- The file's own name, which is what people were going to type anyway.
            name:SetText(verified:match("([^/\\]+)%.%w+$") or "")
        end
    end)
    test:SetIcon("play", 10)
    test:SetPoint("LEFT", path, "RIGHT", 8, 0)

    save = Kit.Button(body, "Save", 84, 28, function()
        if not verified then return end
        local ok, why = CDP.AddCustomSound(name:GetText(), verified)
        if not ok then return Say(why, C.gold) end
        f.added = true
        Unverify()
        path:SetText("")
        name:SetText("")
        CDP.RefreshOptions()
        f.RefreshOwn()
        Say("Saved. It is in the sound lists now.", C.accent)
    end, "primary")
    save:SetPoint("LEFT", name, "RIGHT", 8, 0)

    status:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 2, -9)
    status:SetWidth(FORM_W - 40)
    status:SetSpacing(2)

    local panel = CreateFrame("Frame", nil, body)
    panel:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -46)
    panel:SetPoint("BOTTOMRIGHT")
    Kit.Panel(panel, 10, K.card, K.cardRim)
    local scroll = Kit.Scroll(panel, FORM_W - 36 - 20)
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -14, 6)
    Kit.Fade(scroll, K.card)
    local empty = Kit.Text(panel, "Sounds you add are listed here.", 12, K.sub)
    empty:SetPoint("CENTER")

    -- Only this addon's own are listed. Those from another nugs addon show in the sound
    -- lists too, but they are that addon's to remove.
    local own = {}
    function f.RefreshOwn()
        local sounds = CDP.db.customSounds or {}
        for i, sound in ipairs(sounds) do
            local row = own[i]
            if not row then
                row = Kit.ListRow(scroll.content, { height = FORM_ROW - 2 })
                row:SetPoint("TOPLEFT", 0, -(i - 1) * FORM_ROW)
                row:SetPoint("TOPRIGHT", 0, -(i - 1) * FORM_ROW)
                row.remove = Kit.Button(row, "", 26, 24, function()
                    CDP.RemoveCustomSound(row.kitLabel)
                    CDP.RefreshOptions()
                    f.RefreshOwn()
                end, "danger")
                row.remove:SetIcon("trash", 12)
                row.remove.tip = "Remove it. An ability using it goes silent."
                row.remove:SetPoint("RIGHT", -6, 0)
                row.play = Kit.Button(row, "", 26, 24, function() PlaySoundFile(row.path, "Master") end)
                row.play:SetIcon("play", 10)
                row.play.tip = "Hear it"
                row.play:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
                own[i] = row
            end
            row.kitLabel, row.path = sound.name, sound.path
            row:Set({ title = sound.name, glyph = "sound" })
            row.note:ClearAllPoints()
            row.note:SetPoint("RIGHT", row.play, "LEFT", -4, 0)
            row:Show()
        end
        for i = #sounds + 1, #own do own[i]:Hide() end
        scroll.content:SetHeight(math.max(1, #sounds * FORM_ROW))
        scroll:UpdateBar()
        empty:SetShown(#sounds == 0)
    end

    f:HookScript("OnShow", function()
        f.added = false
        Unverify()
        f.RefreshOwn()
    end)
    -- Back to the list it was opened from once there is something new in it to pick. Not
    -- after each save: adding two in a row is common.
    f:HookScript("OnHide", function()
        local owner, items = f.from, f.items
        f.from, f.items = nil, nil
        if f.added and owner and owner:IsVisible() then Kit.Menu.Open(owner, items) end
    end)
    soundPopup = f
end

-- `from` and `items`: the field whose list asked for this, and that list.
function OpenSoundForm(from, items)
    if not soundPopup then BuildSoundForm() end
    soundPopup.from, soundPopup.items = from, items
    soundPopup:Show()
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local function BuildWindow()
    window = Kit.Window({
        name = "nugsCooldownPulseOptions", title = "nugsCooldownPulse", version = CDP.version,
        icon = "Interface\\AddOns\\nugsCooldownPulse\\icon",
        width = WIDTH, height = HEIGHT, railWidth = RAIL_W, sideWidth = SIDE_W,
        changed = function() CDP.Pulse:ApplySettings() end,
        refreshed = function()
            RefreshSide()
            RefreshOrder()
        end,
    })
    BuildAbilitiesPage()
    BuildIconPage()
    BuildPlacingPage()
    BuildAlertsPage()
    BuildBehaviourPage()
    BuildProfilesPage()
    BuildSide(window.side)

    window:Signature("/ncp")
    window:FootButton(function() return CDP.db.locked and "Unlock anchor" or "Lock anchor" end,
                      function() return CDP.db.locked and "lock" or "unlock" end,
                      function() CDP.Pulse:ToggleLock(not CDP.db.locked) end)
    window:FootButton("Test pulse", "play", function() CDP.Pulse:Test() end)
    window:Open("abilities")
end

function CDP.RefreshOptions()
    if not (window and CDP.db) then return end
    if window:IsShown() then window:Refresh() else RefreshOrder() end
end

--------------------------------------------------------------------------------
-- Move bar
--
-- Placing the pulse means dragging a box that the settings window is usually on top of.
-- So unlocking puts the window away and shows a small bar instead, and locking brings the
-- window back.
--------------------------------------------------------------------------------
local moveBar

-- Whether the settings window was open when the anchor was unlocked. Locking puts it back
-- only then: unlocking by slash command should not conjure up a window on lock.
local windowWasOpen = false

-- Unlocking hides the window, and the window's OnHide calls straight back in here.
local changingLock = false

function CDP.OnLockChanged(locked)
    if changingLock then return end
    changingLock = true

    if not locked then
        if window and window:IsShown() then
            windowWasOpen = true
            window:Hide()
        end
        moveBar = moveBar or Kit.MoveBar({
            name = "nugsCooldownPulseMoveBar", title = "Placing the pulse",
            hint = "Drag the blue box to where you want it.",
            lock = "Lock anchor", onLock = function() CDP.Pulse:ToggleLock(true) end,
            buttons = {
                { label = "Reset position", icon = "revert", func = function() ResetPosition(); CDP.Pulse:Test() end },
                { label = "Test", icon = "play", func = function() CDP.Pulse:Test() end },
            },
        })
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        if windowWasOpen then
            windowWasOpen = false
            if window then window:Show() end
        end
    end

    changingLock = false
end

-- Every way in goes through here. The two hooks keep window and bar a pair: opening the
-- settings while unlocked must not leave two lock buttons on screen, and closing them
-- while unlocked puts the bar back rather than leaving no way out.
local function EnsureWindow()
    if window then return end
    BuildWindow()
    window:HookScript("OnShow", function()
        if moveBar then moveBar:Hide() end
    end)
    window:HookScript("OnHide", function()
        if not CDP.db.locked then CDP.OnLockChanged(false) end
    end)
end

function CDP.ToggleOptions()
    EnsureWindow()
    window:SetShown(not window:IsShown())
end

function CDP.TogglePriority()
    EnsureWindow()
    if not orderPopup then BuildOrder() end
    orderPopup:SetShown(not orderPopup:IsShown())
end

-- Keeps the list and the order honest when talents, pet or gear change under them.
CDP.OnCatalogChanged = CDP.RefreshOptions

--------------------------------------------------------------------------------
-- Combat
--
-- The window closes and the anchor locks the moment a fight starts. Nothing here would be
-- blocked, but both put made-up pulses on screen, and during a real pull those cannot be
-- told apart from real ones. Nothing reopens when the fight ends: a window appearing by
-- itself while you are looting is worse than pressing a button.
--------------------------------------------------------------------------------
local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatch:SetScript("OnEvent", function()
    if CDP.db and not CDP.db.locked then
        -- SetLocked and OnLockChanged directly: ToggleLock prints, and a line of chat on
        -- every pull is noise. windowWasOpen first, or locking would bring the settings
        -- back just as the fight starts.
        windowWasOpen = false
        CDP.Pulse:SetLocked(true)
        CDP.OnLockChanged(true)
    end
    if window and window:IsShown() then window:Hide() end
end)

function CDP.InitOptions()
    Kit.GameSettings("nugsCooldownPulse", "Pulses an icon on screen when one of your cooldowns comes back up.", "/ncp",
        function()
            EnsureWindow()
            window:Show()
        end)
end
