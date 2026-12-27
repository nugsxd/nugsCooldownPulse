--------------------------------------------------------------------------------
-- nugsMove
-- Copyright (c) 2026 nugs. All Rights Reserved.
--
-- Dragging a frame, done once for every nugs addon.
--
-- CANONICAL COPY: shared\nugsMove.lua
-- Do not edit the copy inside an addon. Edit this file and run:
--     node sync-shared.js
--
--------------------------------------------------------------------------------
-- WHY THIS EXISTS
--
-- "The window sticks to the cursor" / "the window jumps when I grab the title bar"
-- was fixed four separate times in this family and came back every time.
--
-- Every one of those fixes had the same shape. It named a PATH by which a move could
-- be left running - the frame hidden mid-drag, a guard thrown away by a later
-- SetScript, a list row restructured under the cursor, a click swallowed by a
-- dropdown's full-screen catcher - and closed that path. There was always another
-- path, and the fix for each one lived in its own handler, in its own file, leaving
-- every other frame in the addon exactly as broken as before.
--
-- So this names no path. It asserts the thing that is true whatever the path was:
--
--      A FRAME NOBODY IS HOLDING MUST NOT BE MOVING.
--
-- Checked every frame that a move is running. A move that survives anything at all -
-- known or unknown, understood or not - is over on the next frame, and nobody has to
-- work out how it survived.
--
-- Around that invariant, three guards for the one gap it has (OnUpdate is not
-- delivered to a HIDDEN frame, so a move that outlives the frame being hidden is
-- invisible to it):
--
--   * BEGINNING a move stops any previous one first. StartMoving on a frame that is
--     already moving re-bases the running move onto the cursor - which is exactly
--     what "it jumps when I grab the title bar" looks like from the outside.
--   * OnHide stops one, for a move that outlives the frame being hidden.
--   * The caller's own "assert" path can call EndMove on show.
--
--------------------------------------------------------------------------------
-- USING IT
--
--   ns.InstallMove(frame, {
--       handle  = header,           -- optional: a child that drags the frame
--       body    = true,             -- optional: the frame itself drags too
--       mouse   = false,            -- optional: the caller owns EnableMouse
--       canMove = function(f) return not DB.locked end,   -- optional
--       onBegin = function(f) end,  -- optional, runs BEFORE StartMoving
--       onEnd   = function(f) end,  -- optional, runs after a move that was running
--   })
--
-- With a `handle` and no `body`, only the handle drags - which is what a title bar
-- is. Without a handle the frame drags itself. That default is deliberate: it keeps
-- every window doing exactly what it did before this file existed, so converting an
-- addon changes its guards and nothing else.
--
-- `onEnd` runs when a move that WAS running ends, including when the invariant is
-- what ended it. That matters: position-saving lives in onEnd, and a drag that ended
-- because the mouse-up went missing still has to save where the frame ended up.
--------------------------------------------------------------------------------

local ADDON_NAME, ns = ...

--------------------------------------------------------------------------------
-- PROTECTED FRAMES (a row of secure buttons: nugsConsumes)
--
-- In combat the client refuses StartMoving and StopMovingOrSizing on one, and reports
-- it as ADDON_ACTION_BLOCKED - which a pcall does NOT keep quiet. A state driver hides
-- such a row as combat starts, so the OnHide guard below was doing exactly that on
-- every pull, with no drag anywhere near it.
--
-- So nothing here touches a protected frame in combat. A drag still running when a
-- fight starts is ended on PLAYER_REGEN_DISABLED, which arrives just before the
-- lockdown does; anything left over is ended on PLAYER_REGEN_ENABLED.
--
-- Asked each time, never cached: a frame becomes protected when a secure child is
-- added to it, which is usually after this is installed.
--------------------------------------------------------------------------------
local function IsProtectedFrame(frame)
    return frame.IsProtected ~= nil and frame:IsProtected() and true or false
end

local function Locked(frame)
    return InCombatLockdown ~= nil and InCombatLockdown() and IsProtectedFrame(frame)
end

local installed = {}
local watcher

local function WatchCombat(frame)
    installed[#installed + 1] = frame
    if watcher or not CreateFrame then return end
    watcher = CreateFrame("Frame")
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function()
        for _, f in ipairs(installed) do
            if f.nugsIsMoving() and IsProtectedFrame(f) then f.nugsEndMove() end
        end
    end)
end

function ns.InstallMove(frame, opts)
    if not frame then return end
    opts = opts or {}
    WatchCombat(frame)

    frame:SetMovable(true)

    -- `mouse = false` for a frame that manages its own mouse - the display anchors in
    -- these addons take the mouse only while unlocked, so that clicks pass through to
    -- the world the rest of the time. Enabling it here unconditionally would make an
    -- aura swallow every click underneath it, which is a far worse bug than the one
    -- this file exists to fix.
    if opts.mouse ~= false then frame:EnableMouse(true) end

    local moving = false

    frame.nugsBeginMove = function()
        if Locked(frame) then return end
        if opts.canMove and not opts.canMove(frame) then return end

        -- FIRST, before anything else, for the re-basing reason at the top.
        pcall(frame.StopMovingOrSizing, frame)

        if opts.onBegin then opts.onBegin(frame) end
        moving = true
        frame:StartMoving()
    end

    frame.nugsIsMoving = function() return moving end

    frame.nugsEndMove = function()
        -- Kept, not forgotten: the move ends, and saves, when combat does.
        if Locked(frame) then return end
        local wasMoving = moving
        moving = false
        pcall(frame.StopMovingOrSizing, frame)
        if wasMoving and opts.onEnd then opts.onEnd(frame) end
    end

    local function Begin() frame.nugsBeginMove() end
    local function End()   frame.nugsEndMove()   end

    -- A handle without `body` is a title bar: the bar drags, the window under it does
    -- not. Keeping that split is what makes converting an addon a no-op everywhere
    -- except the guards.
    if opts.handle then
        opts.handle:EnableMouse(true)
        opts.handle:RegisterForDrag("LeftButton")
        opts.handle:SetScript("OnDragStart", Begin)
        opts.handle:SetScript("OnDragStop",  End)
    end

    if opts.body or not opts.handle then
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", Begin)
        frame:SetScript("OnDragStop",  End)
    end

    -- A move that outlived the frame being hidden. The invariant below cannot see this
    -- one: a hidden frame is not given OnUpdate either.
    --
    -- HookScript is safe here ONLY while nothing later calls SetScript("OnHide") on
    -- this frame, which would discard it without a word - as it did for two releases
    -- running. That is not left to anybody's memory: dragcheck.js has a HOOKKILL rule
    -- that fails on exactly that.
    frame:HookScript("OnHide", function(self)
        self.nugsEndMove()
    end)

    -- Runs only while the frame is SHOWN, and does nothing on any frame where no move
    -- is in progress - the first line after the chain returns. That is why it is not
    -- throttled: a throttle would cost more than the check it replaced.
    --
    -- CHAINED, not replaced. Several of these frames drive themselves from an OnUpdate
    -- of their own - a cast bar polling, a pulse animating - and SetScript would throw
    -- that away, silently, leaving a bar that never updates. Whatever was there when
    -- this ran still runs, first.
    --
    -- Which means INSTALL THIS AFTER the frame's own OnUpdate, not before: a handler
    -- set afterwards replaces this one, and the invariant would go quiet without
    -- anything saying so.
    local prevUpdate = frame.GetScript and frame:GetScript("OnUpdate") or nil
    frame:SetScript("OnUpdate", function(self, elapsed)
        if prevUpdate then prevUpdate(self, elapsed) end
        -- THE INVARIANT.
        if moving and not IsMouseButtonDown("LeftButton") then self.nugsEndMove() end
    end)

    return frame
end
