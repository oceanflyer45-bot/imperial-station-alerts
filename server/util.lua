--[[
    imperial-station-alerts -- server-side utilities

    Helpers for:
      * debug logging (gated on Config.debug)
      * template token substitution in message/displayMessage strings
      * coord normalization across ImperialCAD's two spellings (`coords` and `cords`)
      * dispatching a resolved alert to inferno-station-alert via the appropriate export
]]

ISA = ISA or {}

-- ---------------------------------------------------------------------------
-- Logging
-- ---------------------------------------------------------------------------

function ISA.log(fmt, ...)
    if Config and Config.debug then
        print(('^5[imperial-station-alerts]^7 ' .. fmt):format(...))
    end
end

function ISA.warn(fmt, ...)
    print(('^3[imperial-station-alerts]^7 ' .. fmt):format(...))
end

function ISA.err(fmt, ...)
    print(('^1[imperial-station-alerts]^7 ' .. fmt):format(...))
end

-- ---------------------------------------------------------------------------
-- Template substitution
-- ---------------------------------------------------------------------------

-- Replace {token} occurrences in `template` with values from `vars`.
-- Missing/empty values fall back to "N/A" so alerts always read cleanly.
function ISA.render(template, vars)
    if type(template) ~= 'string' or template == '' then return template end
    return (template:gsub('{(%w+)}', function(key)
        local v = vars[key]
        if v == nil or v == '' then return 'N/A' end
        return tostring(v)
    end))
end

-- Apply ISA.render to every string field of `alert` that is a known template field.
function ISA.renderAlert(alert, vars)
    if type(alert) ~= 'table' then return alert end
    local out = {}
    for k, v in pairs(alert) do out[k] = v end
    out.message        = ISA.render(out.message, vars)
    out.displayMessage = ISA.render(out.displayMessage, vars)
    return out
end

-- ---------------------------------------------------------------------------
-- Coord normalization
-- ---------------------------------------------------------------------------

-- ImperialCAD's `New911` event uses `coords` (correct), while `Server:NewNotify` uses
-- `cords` (typo). Accept either, and accept both vector3 and {x,y,z} table forms.
function ISA.normalizeCoords(callData)
    local c = callData and (callData.coords or callData.cords)
    if not c then return nil end
    if type(c) == 'vector3' then return c end
    if type(c) == 'table' then
        local x = c.x or c[1]
        local y = c.y or c[2]
        local z = c.z or c[3]
        if x and y and z then return vector3(x + 0.0, y + 0.0, z + 0.0) end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Alert dispatch
-- ---------------------------------------------------------------------------

local SA = 'inferno-station-alert'

-- Strip nil/false-y locations so we don't pass a half-built table to Station Alert.
local function cleanLocations(loc)
    if type(loc) ~= 'table' then return nil end
    if next(loc) == nil then return nil end
    return loc
end

-- Strategy dispatcher. Returns the boolean Station Alert returned, or false if we
-- could not resolve a usable strategy.
function ISA.send(routing, alert, coords)
    local strategy = routing.strategy

    if strategy == 'group' then
        if not routing.group or routing.group == '' then
            ISA.warn("strategy 'group' selected but no group name was configured; skipping alert")
            return false
        end
        ISA.log("dispatching newGroupAlert -> group=%s", routing.group)
        return exports[SA]:newGroupAlert(routing.group, alert, routing.tone)
    end

    if strategy == 'locations' then
        local locs = cleanLocations(routing.locations) or cleanLocations(alert.locations)
        if not locs then
            ISA.warn("strategy 'locations' selected but no locations table was configured; skipping alert")
            return false
        end
        alert.locations = locs
        ISA.log("dispatching newAlert -> %d explicit locations", (function()
            local n = 0; for _ in pairs(locs) do n = n + 1 end; return n
        end)())
        return exports[SA]:newAlert(alert)
    end

    if strategy == 'nearest' then
        if not coords then
            ISA.log("strategy 'nearest' selected but no coords on payload; trying fallback")
            if routing.fallback then
                return ISA.send(routing.fallback, alert, coords)
            end
            ISA.warn("strategy 'nearest' has no coords and no fallback configured; skipping alert")
            return false
        end
        if routing.nearestWithPlayersOnly then
            ISA.log("dispatching newAlertNearestStationWithPlayers @ %s", tostring(coords))
            return exports[SA]:newAlertNearestStationWithPlayers(coords, alert)
        else
            local radius = routing.nearestRadius or -1
            ISA.log("dispatching newAlertNearestStation @ %s radius=%s", tostring(coords), tostring(radius))
            return exports[SA]:newAlertNearestStation(coords, radius, alert)
        end
    end

    ISA.warn("unknown strategy %q; skipping alert", tostring(strategy))
    return false
end
