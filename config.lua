--[[
    imperial-station-alerts -- Configuration

    This file maps ImperialCAD call events to Inferno Station Alert "alerts".

    Three routing strategies are supported per event:

      strategy = "group"            -- send to every station in a Station Alert group.
                                       Requires the `group` field. Uses inferno-station-alert's
                                       `newGroupAlert` export.

      strategy = "nearest"          -- send to the nearest station to the call's coords,
                                       optionally limited to stations with crewed players
                                       (`nearestWithPlayersOnly = true`). Falls back to
                                       `locations` / `group` if no coords were supplied.
                                       Uses `newAlertNearestStation` /
                                       `newAlertNearestStationWithPlayers`.

      strategy = "locations"        -- send to an explicit list of station locations.
                                       Requires `locations`. Uses `newAlert`.

    See the Station Alert docs for the exact shapes of `locations`, `unitColors`, `tone`,
    and `toneset`:
      https://docs.inferno-collection.com/resources/station-alert/developers/exports/server
]]

Config = {}

-- When true, the bridge prints every decision it makes to the server console.
Config.debug = false

-- ----------------------------------------------------------------------------
-- Per-event configuration
-- ----------------------------------------------------------------------------
-- Each entry mirrors the parameters of `inferno-station-alert`'s alert exports.
-- Any field documented by Station Alert (tone, toneset, unitColors, displayMessage,
-- locations, etc.) may be set here; the bridge passes them through unchanged.
--
-- The `displayMessage` and `message` fields support the following template tokens,
-- which are replaced at runtime with values from the incoming ImperialCAD payload:
--
--   {name}         caller name (911 only; "Anonymous Caller" for /a911)
--   {street}       street name
--   {crossStreet}  cross street name
--   {postal}       postal code
--   {city}         city
--   {county}       county
--   {info}         call description / info
--   {nature}       call nature (NewNotify only)
--   {priority}     call priority (NewNotify only)
--   {job}          target job, e.g. "LEO" or "FIRE" (NewNotify only)

Config.events = {

    -- /911 and /a911 from the ImperialCAD chat commands.
    ['ImperialCAD:New911'] = {
        enabled              = true,
        strategy             = 'nearest',
        nearestRadius        = -1,           -- meters; -1 = unlimited
        nearestWithPlayersOnly = false,      -- true = only crewed stations
        -- Fallback used if `nearest` cannot resolve (e.g. missing coords).
        fallback = {
            strategy = 'group',
            group    = 'Police',
        },
        alert = {
            message        = '911 call from {name}. {info}. Location: {street} at {crossStreet}, postal {postal}.',
            displayMessage = '911: {info} -- {street} / {crossStreet} ({postal})',
            unitColors     = { 'blue', 'red' },
            -- tone        = 'Tone 1',  -- omit to use Station Alert's default tone
        },
    },

    -- Generic dispatcher-issued call. ImperialCAD's `job` field ("LEO" / "FIRE" / other)
    -- determines which sub-config below applies.
    ['ImperialCAD:Server:NewNotify'] = {
        enabled = true,
        byJob = {
            LEO = {
                strategy = 'group',
                group    = 'Police',
                alert = {
                    message        = 'Dispatch: {nature}. {info}. {street} at {crossStreet}, postal {postal}.',
                    displayMessage = '{nature} (P{priority}) -- {street} / {crossStreet}',
                    unitColors     = { 'blue' },
                },
            },
            FIRE = {
                strategy               = 'nearest',
                nearestRadius          = -1,
                nearestWithPlayersOnly = true,
                fallback = {
                    strategy = 'group',
                    group    = 'Fire',
                },
                alert = {
                    message        = 'Fire dispatch: {nature}. {info}. {street} at {crossStreet}, postal {postal}.',
                    displayMessage = '{nature} (P{priority}) -- {street} / {crossStreet}',
                    unitColors     = { 'red' },
                    -- tone        = 'Fire Tone 1',
                },
            },
            -- Default branch used when `job` is anything other than the keys above.
            -- Set `enabled = false` here to ignore non-LEO/FIRE dispatches.
            _default = {
                enabled  = false,
                strategy = 'group',
                group    = 'EMS',
                alert = {
                    message        = 'Dispatch: {nature}. {info}. {street} at {crossStreet}.',
                    displayMessage = '{nature} -- {street} / {crossStreet}',
                    unitColors     = { 'green' },
                },
            },
        },
    },

    -- /ts traffic stop. No coords are sent by ImperialCAD with this event, so only
    -- `group` and `locations` strategies are usable. Off by default; traffic stops
    -- rarely warrant a station turnout.
    ['ImperialCAD:TrafficStop'] = {
        enabled  = false,
        strategy = 'group',
        group    = 'Police',
        alert = {
            message        = 'Traffic stop: {info}. {street} at {crossStreet}, postal {postal}.',
            displayMessage = 'Traffic stop -- {street}',
            unitColors     = { 'blue' },
        },
    },

    -- Officer panic. The server re-derives coords from the panicking player's ped.
    ['ImperialCAD:Panic'] = {
        enabled                = true,
        strategy               = 'nearest',
        nearestRadius          = -1,
        nearestWithPlayersOnly = false,
        fallback = {
            strategy = 'group',
            group    = 'Police',
        },
        alert = {
            message        = 'OFFICER PANIC at {street}, postal {postal}.',
            displayMessage = 'PANIC -- {street} ({postal})',
            unitColors     = { 'red', 'blue' },
            -- tone        = 'Panic Tone',
        },
    },
}
