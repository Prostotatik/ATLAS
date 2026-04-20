# ATLAS Traffic Light Simulation

Simulates **physical hub boards** (board + camera) that aren't available
to deploy yet. Each simulated board has a fixed MAC address and a batch
of preloaded photos. As soon as an ATLAS panel hub is paired to that
MAC, the board starts pushing photos on the hub's configured upload
interval.

**Where a hub sits on the map, its name, its traffic lights, its overlay
zones, and its photo upload interval are all configured by the user in
the ATLAS panel** — the simulator does not touch any of that. It only
replaces the camera feed.

## Folder layout

```
simulation/
  README.md
  hubs.json                 ← MAC list + image settings
  hub_1/
    images/                 ← drop image_1.png, image_2.png, ... here
  hub_2/
    images/
  hub_3/
    images/
```

## How to use it

1. Launch ATLAS. The simulator starts **automatically** on boot; there
   is no Start button.
2. In the ATLAS panel **add a hub** like you normally would (name,
   coordinates, traffic lights, overlay zones, upload interval).
3. In that hub's **MAC Address** field, type one of the simulated MACs
   (e.g. `SIM:HUB_1`). The detail dialog also shows them as clickable
   chips under the MAC field.
4. Save. On each `Photo Upload Interval (seconds)` tick the simulator
   pushes the next photo from `simulation/hub_{N}/images/` to that hub.
   ATLAS overlays the user's zone polygons on the photo, runs it through
   Gemini, and flips the hub's traffic lights to green/red accordingly.

Only boards whose MAC is actually paired with a panel hub send photos —
unpaired boards are silent.

## Config — `hubs.json`

```json
{
  "maxImagesPerHub": 10,
  "hubs": [
    { "slug": "hub_1", "macAddress": "SIM:HUB_1" },
    { "slug": "hub_2", "macAddress": "SIM:HUB_2" },
    { "slug": "hub_3", "macAddress": "SIM:HUB_3" }
  ]
}
```

- `slug` — folder name under `simulation/` where photos live.
- `macAddress` — the MAC this board broadcasts. User types this into a
  panel hub to pair.
- `maxImagesPerHub` — how many sequential images to probe per board.

Photo upload interval is **per-hub** and lives in the ATLAS panel — on
real hardware it would live on the board firmware; the simulator simply
respects the panel value for each paired hub.

## Adding photos

Drop sequential PNGs into `simulation/hub_{n}/images/`:

```
image_1.png
image_2.png
image_3.png
...
```

If a folder is empty the board still "pings" ATLAS — photos come through
as `null` and the mock analyzer produces synthetic vehicle counts.

## Adding a new simulated board

1. Create `simulation/hub_4/images/` and drop your PNGs.
2. Add an entry to `hubs.json`:
   ```json
   { "slug": "hub_4", "macAddress": "SIM:HUB_4" }
   ```
3. Register the asset path in `pubspec.yaml`:
   ```yaml
   - simulation/hub_4/images/
   ```
4. `flutter pub get`, hot restart.

## Notes

- Yellow is not emitted; it's only a transition on real hardware. ATLAS
  only returns green / red.
- Overlay zones are drawn **once per hub** in the Zone Setup editor and
  are automatically composited onto every subsequent photo before it
  goes to Gemini.
