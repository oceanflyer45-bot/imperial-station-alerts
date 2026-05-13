# imperial-station-alerts

A small FiveM bridge resource that forwards [ImperialCAD](https://docs.imperialcad.app/)
call events to [Inferno Station Alert](https://docs.inferno-collection.com/resources/station-alert/),
so that calls created in CAD automatically turn out the right station(s) in-game.

> **Status:** v0.1.0 -- player-initiated calls (`/911`, `/a911`, `/ts`, `/panic`) and
> dispatcher calls fired through `ImperialCAD:Server:NewNotify` are bridged.
> Dispatcher-only calls created exclusively from the ImperialCAD web/desktop UI
> (no in-game event) are **not** picked up; see [Limitations](#limitations).

---

## What it does

ImperialCAD's FiveM resource raises a handful of internal net events whenever a
call originates in-game:

| ImperialCAD event             | When it fires                             | Bridged? |
| ----------------------------- | ----------------------------------------- | -------- |
| `ImperialCAD:New911`          | Player runs `/911` or `/a911`             | yes      |
| `ImperialCAD:Server:NewNotify`| Third-party resource raises a dispatch    | yes      |
| `ImperialCAD:TrafficStop`     | Player runs `/ts`                         | yes (off by default) |
| `ImperialCAD:Panic`           | Officer panic toggled on                  | yes      |

This resource listens to those events alongside ImperialCAD itself, renders
configurable message templates from the payload, and calls one of Station Alert's
`newAlert*` / `newGroupAlert` server exports:

* `newAlertNearestStation(coords, radius, alert)`
* `newAlertNearestStationWithPlayers(coords, alert)`
* `newGroupAlert(group, alert, tone)`
* `newAlert(alert)` (explicit `locations`)

The bridge does not replace ImperialCAD's own behaviour -- it adds station turnout
on top of the CAD entry / chat notification / blip that ImperialCAD already creates.

---

## Requirements

* A FiveM server (`/server:5848` or newer).
* [`ImperialCAD`](https://github.com/Zippy01/ImperialCAD) (Standard plan or higher
  for API access; install per their FiveM Installation guide).
* [`inferno-station-alert`](https://docs.inferno-collection.com/resources/station-alert/)
  **Standalone** (the Sonoran Edition does not expose the third-party exports this
  bridge needs).
* `ox_lib` (transitively required by ImperialCAD).

---

## Install

1. Drop this folder into your `resources/` directory as `imperial-station-alerts`.
2. Make sure it starts **after** both dependencies. In `server.cfg`:

   ```cfg
   ensure ox_lib
   ensure inferno-station-alert
   ensure ImperialCAD
   ensure imperial-station-alerts
   ```

3. Edit `config.lua` to match the station groups / locations / tones you have
   defined in Station Alert (see [Configuration](#configuration)).
4. Restart the server, or `refresh && ensure imperial-station-alerts`.

If everything is wired up correctly you should see:

```
[imperial-station-alerts] started; bridging ImperialCAD -> inferno-station-alert.
```

---

## Configuration

All configuration lives in `config.lua`. Each entry under `Config.events` controls
how one ImperialCAD event is mapped to a Station Alert call.

### Routing strategies

Per event (and, for `ImperialCAD:Server:NewNotify`, per `job` branch) you choose
one of:

| Strategy    | Station Alert export used                          | When to use                                                                 |
| ----------- | -------------------------------------------------- | --------------------------------------------------------------------------- |
| `group`     | `newGroupAlert`                                    | Turn out every station in a named Station Alert group (e.g. all Fire).      |
| `nearest`   | `newAlertNearestStation` / `...WithPlayers`        | Route to the single closest station, optionally requiring crewed players.   |
| `locations` | `newAlert`                                         | Hard-code one or more `locations` tables (see Station Alert docs).          |

If `strategy = "nearest"` is used and the incoming event has no coords (e.g. the
ImperialCAD traffic-stop event), the bridge falls back to the `fallback` block --
typically a `group` route -- if one is configured.

### Message templates

`alert.message` and `alert.displayMessage` accept the following placeholders,
which are filled from the ImperialCAD payload at runtime:

| Token            | Source                                                   |
| ---------------- | -------------------------------------------------------- |
| `{name}`         | Caller name (911 only; `"Anonymous Caller"` for `/a911`) |
| `{street}`       | Street name                                              |
| `{crossStreet}`  | Cross street                                             |
| `{postal}`       | Postal code                                              |
| `{city}`         | City                                                     |
| `{county}`       | County                                                   |
| `{info}`         | Call description (`info`, falls back to `message`)       |
| `{nature}`       | Call nature (NewNotify)                                  |
| `{priority}`     | Call priority (NewNotify)                                |
| `{job}`          | Target job, `"LEO"` / `"FIRE"` / other (NewNotify)       |

Missing or empty values render as `N/A`.

Any other field documented by Station Alert's
[server exports page](https://docs.inferno-collection.com/resources/station-alert/developers/exports/server)
(such as `tone`, `toneset`, `unitColors`, `locations`) can be set inside an
`alert = { ... }` block and is passed through verbatim.

### Worked example: route fire dispatches to the nearest crewed fire station

```lua
['ImperialCAD:Server:NewNotify'] = {
    enabled = true,
    byJob = {
        FIRE = {
            strategy               = 'nearest',
            nearestWithPlayersOnly = true,
            fallback = { strategy = 'group', group = 'Fire' },
            alert = {
                message        = 'Fire dispatch: {nature}. {info}. {street} at {crossStreet}, postal {postal}.',
                displayMessage = '{nature} (P{priority}) -- {street} / {crossStreet}',
                unitColors     = { 'red' },
                tone           = 'Fire Tone 1',
            },
        },
        -- ...
    },
},
```

### Debug logging

Set `Config.debug = true` to print every routing decision and export call to the
server console. Useful while you're tuning groups and tones; leave it off in
production.

---

## How it works under the hood

The bridge does **not** poll the ImperialCAD HTTP API. It registers extra
listeners on ImperialCAD's existing FiveM net events, so it sees every call the
moment ImperialCAD itself does:

```lua
RegisterNetEvent('ImperialCAD:New911')
AddEventHandler('ImperialCAD:New911', function(callData) ... end)

RegisterNetEvent('ImperialCAD:Server:NewNotify')
AddEventHandler('ImperialCAD:Server:NewNotify', function(callData) ... end)
```

Multiple `AddEventHandler` registrations against the same `RegisterNetEvent` are
fully supported by FiveM -- both ImperialCAD's own handler and ours run, in
arbitrary order.

For the panic event, ImperialCAD only ships `{ street, postal }` in the payload,
so the bridge re-derives the coordinates server-side from the panicking player's
ped (`GetEntityCoords(GetPlayerPed(source))`) before invoking Station Alert.

Coordinate handling also normalises ImperialCAD's two field spellings: `coords`
on `New911` and `cords` (with the typo) on `Server:NewNotify`.

---

## Limitations

* **Web/desktop dispatcher-only calls are not bridged.** ImperialCAD's hosted
  backend at `imperialcad.app/api/1.1/wf/*` does not currently expose an outbound
  webhook or a "list active calls" endpoint in its public documentation. Calls
  created from the dispatcher UI without an in-game origin therefore never raise
  a FiveM event, and there is nothing for the bridge to listen to. If/when
  Imperial Solutions add a webhook or a calls-list endpoint, polling support can
  be added here.
* **Sonoran Edition of Station Alert is unsupported.** The free Sonoran Edition
  of `inferno-station-alert` deliberately disables the third-party exports this
  bridge depends on. You need the Standalone version (which is what every
  non-Sonoran-Pro customer has).
* **`/ts` traffic stops carry no coordinates.** Only `group` / `locations`
  strategies work for `ImperialCAD:TrafficStop`. The shipped config disables
  this event by default.
* **`/panic` falls back to player coords.** If the panicking player has already
  disconnected by the time the event reaches the bridge, no coords will be
  recovered and the `fallback` routing block is used.

---

## License

MIT. ImperialCAD and Inferno Station Alert remain the property of their
respective owners; this bridge does not redistribute either resource.
