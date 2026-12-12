--------------------------------------------------------------------------------
-- nugsHide
-- Copyright (c) 2026 nugs. All Rights Reserved.
--
-- "Hide while flying, in a vehicle, or in a pet battle", done once for every nugs
-- addon.
--
-- CANONICAL COPY: D:\Claude\shared\nugsHide.lua
-- Do not edit the copy inside an addon. Edit this file and run:
--     node sync-shared.js
--
--------------------------------------------------------------------------------
-- USING IT
--
--   db.hideWhen = db.hideWhen or {}       -- seed from ns.HIDE_DEFAULTS at init
--
--   ns.WatchHide(function() return db.hideWhen end, function(hidden, reason)
--       -- re-run whatever decides whether this addon's frames are shown
--   end)
--
--   if ns.HideReason(db.hideWhen) then ... frames stay hidden ... end
--
-- This file only REPORTS. It never shows or hides anything itself, because what
-- "hide" means differs per addon, and because some addons own protected frames that
-- may not be hidden in combat - a vehicle fight is exactly that case. The caller
-- decides, and defers a protected Hide to PLAYER_REGEN_ENABLED as it already would.
--
--------------------------------------------------------------------------------
-- HOW EACH STATE IS READ (12.1.7 docs, checked 2026-12-11)
--
--   flying    IsFlying("player") or UnitOnTaxi("player"). Covers skyriding and
--             steady flight while airborne, and flight paths. Standing on the
--             ground on a flying mount is not flying, which is the point: you are
--             about to do something.
--   vehicle   UnitInVehicle("player") or UnitHasVehicleUI("player").
--   petBattle C_PetBattles.IsInBattle().
--
-- Steady flight has no event of its own (PLAYER_IS_GLIDING_CHANGED is skyriding
-- only), so the state is polled four times a second - one cheap call each, and the
-- callback fires only when the answer changes. Every call is guarded, so on a
-- client without one of these (Forever has no pet battles) that state is simply
-- never true.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

ns.HIDE_DEFAULTS = { flying = true, vehicle = true, petBattle = true }

ns.HIDE_OPTIONS = {
    { key = "flying",    label = "Hide while flying",        tip = "Skyriding, steady flight and flight paths. Landing brings it back." },
    { key = "vehicle",   label = "Hide while in a vehicle",  tip = "Any vehicle or vehicle-style bar, including boss encounter vehicles." },
    { key = "petBattle", label = "Hide during pet battles" },
}

local function Call(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    return ok and v and true or false
end

local function Flying()
    return Call(_G.IsFlying, "player") or Call(_G.UnitOnTaxi, "player")
end

local function InVehicle()
    return Call(_G.UnitInVehicle, "player") or Call(_G.UnitHasVehicleUI, "player")
end

local function InPetBattle()
    local pb = _G.C_PetBattles
    return pb and Call(pb.IsInBattle) or false
end

-- The first state that applies and is switched on, or nil.
function ns.HideReason(opts)
    if type(opts) ~= "table" then return nil end
    if opts.petBattle and InPetBattle() then return "petBattle" end
    if opts.vehicle and InVehicle() then return "vehicle" end
    if opts.flying and Flying() then return "flying" end
    return nil
end

local POLL = 0.25

function ns.WatchHide(getOpts, onChange)
    local f = CreateFrame("Frame")
    local last, since = nil, 0
    local function Check()
        local reason = ns.HideReason(getOpts())
        if reason ~= last then
            last = reason
            onChange(reason ~= nil, reason)
        end
    end
    f:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < POLL then return end
        since = 0
        Check()
    end)
    -- The events make the common transitions instant rather than up to a poll late.
    for _, e in ipairs({ "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE", "UNIT_ENTERED_VEHICLE",
                         "UNIT_EXITED_VEHICLE", "PLAYER_IS_GLIDING_CHANGED", "PLAYER_ENTERING_WORLD" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", Check)
    -- So a settings change can re-evaluate immediately.
    ns.RecheckHide = function()
        last = "?"
        Check()
    end
    return f
end
