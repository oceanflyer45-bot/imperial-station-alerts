--[[
    imperial-station-alerts -- ImperialCAD event handlers

    Each handler:
      1. Looks up its configuration from Config.events.
      2. Bails out early if disabled.
      3. Resolves the (per-job, if applicable) routing branch.
      4. Renders message/displayMessage templates from the incoming payload.
      5. Invokes ISA.send to forward the alert to inferno-station-alert.

    The handlers are registered as *additional* listeners on ImperialCAD's existing
    net events, so they fire alongside ImperialCAD's own logic without replacing it.
]]

-- Helper: pull the routing branch from a config entry. For most events the entry
-- itself is the routing. For NewNotify the routing is selected by `job`.
local function resolveRouting(eventCfg, vars)
    if eventCfg.byJob then
        local job = (vars.job and vars.job ~= '') and vars.job or '_default'
        local branch = eventCfg.byJob[job] or eventCfg.byJob._default
        if not branch then return nil end
        if branch.enabled == false then return nil end
        return branch
    end
    return eventCfg
end

-- Helper: build the variable bag used for template substitution.
local function vars(callData, extra)
    local v = {
        name        = callData.name,
        street      = callData.street,
        crossStreet = callData.crossStreet or callData.cross_street,
        postal      = callData.postal,
        city        = callData.city,
        county      = callData.county,
        info        = callData.info or callData.message,
        nature      = callData.nature,
        priority    = callData.priority,
        job         = callData.job,
    }
    if extra then
        for k, val in pairs(extra) do v[k] = val end
    end
    return v
end

-- Helper: full pipeline for one event.
local function handle(eventName, callData, opts)
    local eventCfg = Config.events and Config.events[eventName]
    if not eventCfg then
        ISA.log("no config entry for %s; ignoring", eventName)
        return
    end
    if eventCfg.enabled == false then
        ISA.log("%s disabled in config; ignoring", eventName)
        return
    end

    local v = vars(callData, opts and opts.extraVars)
    local routing = resolveRouting(eventCfg, v)
    if not routing then
        ISA.log("%s: no routing branch matched (job=%s); ignoring", eventName, tostring(v.job))
        return
    end

    local alert = ISA.renderAlert(routing.alert or {}, v)

    local coords = ISA.normalizeCoords(callData)
    if not coords and opts and opts.coordsFromSource and callData.__source then
        local ped = GetPlayerPed(callData.__source)
        if ped and ped ~= 0 then
            coords = GetEntityCoords(ped)
            ISA.log("%s: derived coords from player ped %d", eventName, callData.__source)
        end
    end

    ISA.log("%s: forwarding to Station Alert (strategy=%s)", eventName, tostring(routing.strategy))
    local ok = ISA.send(routing, alert, coords)
    if not ok then
        ISA.warn("%s: Station Alert export returned false", eventName)
    end
end

-- ---------------------------------------------------------------------------
-- Player-initiated 911 (/911, /a911)
-- ---------------------------------------------------------------------------

RegisterNetEvent('ImperialCAD:New911')
AddEventHandler('ImperialCAD:New911', function(callData)
    if type(callData) ~= 'table' then return end
    handle('ImperialCAD:New911', callData)
end)

-- ---------------------------------------------------------------------------
-- Generic dispatcher-issued call (third-party resources, ERS, etc.)
-- ---------------------------------------------------------------------------

RegisterNetEvent('ImperialCAD:Server:NewNotify')
AddEventHandler('ImperialCAD:Server:NewNotify', function(callData)
    if type(callData) ~= 'table' then return end
    handle('ImperialCAD:Server:NewNotify', callData)
end)

-- ---------------------------------------------------------------------------
-- Traffic stop (/ts). No coords on the payload; only group/locations strategies work.
-- ---------------------------------------------------------------------------

RegisterNetEvent('ImperialCAD:TrafficStop')
AddEventHandler('ImperialCAD:TrafficStop', function(callData)
    if type(callData) ~= 'table' then return end
    handle('ImperialCAD:TrafficStop', callData)
end)

-- ---------------------------------------------------------------------------
-- Officer panic. ImperialCAD only sends {street, postal}; we recover coords
-- server-side from the panicking player's ped.
-- ---------------------------------------------------------------------------

RegisterNetEvent('ImperialCAD:Panic')
AddEventHandler('ImperialCAD:Panic', function(callData)
    if type(callData) ~= 'table' then return end
    callData.__source = source
    handle('ImperialCAD:Panic', callData, { coordsFromSource = true })
end)

-- ---------------------------------------------------------------------------
-- Startup banner / dependency sanity check
-- ---------------------------------------------------------------------------

AddEventHandler('onResourceStart', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end

    local missing = {}
    if GetResourceState('ImperialCAD') ~= 'started' then
        table.insert(missing, 'ImperialCAD')
    end
    if GetResourceState('inferno-station-alert') ~= 'started' then
        table.insert(missing, 'inferno-station-alert')
    end

    if #missing > 0 then
        ISA.warn(
            "starting, but dependent resource(s) are not yet running: %s. " ..
            "Events will still bind, but exports may fail until the deps start.",
            table.concat(missing, ', ')
        )
    else
        print('^2[imperial-station-alerts]^7 started; bridging ImperialCAD -> inferno-station-alert.')
    end

    if Config and Config.debug then
        ISA.log("debug mode is ON; expect verbose logging on every call")
    end
end)
