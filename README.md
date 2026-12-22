# Fast Food Tycoon

A fast-food empire builder for iPhone, iPad and Mac, written in SwiftUI. Open
your first burger stand on a 40×40 town map, hire a crew, price the menu and
watch the crowd decide whether your chain is worth a second outlet.

The whole game — model, simulation, rendering and sound — lives in one file,
[`Fast Food Tycoon/ContentView.swift`](Fast%20Food%20Tycoon/ContentView.swift).
The iOS app and the Mac app are two thin entry points over the same views.

## Download

**Live site:** [fast-food-tycoon.vercel.app](https://fast-food-tycoon.vercel.app)

Grab the latest Mac build from the
[Releases page](https://github.com/leonardran/Fast-Food-Tycoon/releases):
unzip the downloaded zip, move the app to Applications and open it.
The app is ad-hoc signed, so macOS may ask you to confirm the first launch
(System Settings → Privacy & Security → Open Anyway).

**Play in browser:** [fast-food-tycoon.vercel.app/play](https://fast-food-tycoon.vercel.app/play)
runs the classic web original bundled in [`site/play/`](site/play). The site in
[`site/`](site) is a plain static landing page; deploy it with
`vercel deploy site --prod`.

## What you can do

**Build a chain.** Start with $1,500 and a single empty plot. Five kinds of
outlet unlock as your reputation grows:

| Outlet | Cost | Seats | Queue | Staff | Unlocks at |
| --- | ---: | ---: | ---: | ---: | ---: |
| Burger Stand | $850 | 4 | 6 | 2 | start |
| Corner Diner | $1,800 | 9 | 9 | 3 | 32 rep |
| Drive-Thru | $3,600 | 6 | 12 | 3 | 46 rep |
| Food Court Unit | $6,400 | 14 | 15 | 4 | 60 rep |
| Flagship Restaurant | $12,000 | 26 | 20 | 4 | 80 rep |

**Run the menu.** Burgers are on the board from the start; fries, salad, coffee,
shakes, chicken and ice cream unlock with reputation. Each item has a cost, an
appeal and a price you set in 25¢ steps. Cheap prices pull a crowd, dear ones
empty the queue, and every sale feeds back into how much the town likes you.

**Open the districts.** The town is split into seven neighbourhoods — Riverside
Corner, Maple Suburb, Sunny Promenade, Market Plaza, East End, Neon Strip and
Downtown — each with its own rent, foot traffic and crowd. They unlock on
reputation, and Downtown rents are high for a reason.

**Staff the counter.** Hire cooks and cashiers for the day shift (06:00–18:00)
or the night shift (18:00–06:00), each at its own wage. Staff go home at the
shift change, so a shop left without a night cook stalls at dinner. Wages and
rent are charged at midnight on the day report. A faster grill costs extra and
shortens every order's prep time.

**Hire a shop manager.** A manager works for a fixed nightly wage that is dearer
than the cook and cashier they keep hired. While they are on, the outlet stays
staffed for the current shift and the manager nudges the burger price up when
the queue is nearly full and down when it is nearly empty, within a dollar of
the board price. The panel shows every move they made.

**Send the delivery scooter.** Buy a scooter for $600 and a rider carries an
off-map order out of the shop for the menu ticket plus a tip, then has to ride
back before the next run. Bigger outlets (9 seats and up) take a second rider.

**Keep regulars.** A few customers become named regulars with a favourite menu
item. They come back every few days, pay more willingly and tip better — and
they notice if a favourite goes off the board or gets too dear, and stop
coming.

**Compete with a rival chain.** A rival opens its own outlets in the districts
as they unlock, with its own menu and prices. Customers weigh the rival's
appeal against yours; beating them on price and menu takes their crowd back and
earns reputation. Rival outlets show on the map in a cooler colour and the shop
panel compares the two.

**Take the town's pulse.** Reputation unlocks neighbourhoods, new menu items
and later outlets. Draw customers with ads, double tips and queue rails, step
behind the counter to cook patties and serve guests in a small combo minigame,
and watch the day report for takings, wages, rent and what you fell short on.

The game autosaves every few seconds and when the app goes to the background.
The controls at the top let you pause, change speed, mute the procedural sound
and start a new chain.

## Controls

- **Drag** to pan the town, **pinch** (or **double-tap** on Mac / double-tap
  the map) to zoom, and **tap** a glowing plot to build or an outlet to open its
  panel.
- The build menu floats above the chosen plot; the shop panel opens from the
  bottom with the menu board, staffing, manager, scooter and visit controls.
- The HUD shows cash, today's takings, day and clock, speed and mute controls,
  reputation and the next district to unlock.
- A short tutorial card walks through the first steps.

## Requirements

- **iOS / iPadOS app:** Xcode with the iOS 26 SDK (the project targets iOS
  26.0). Open `Fast Food Tycoon.xcodeproj`, pick an iPhone or iPad simulator
  and Run.
- **Mac app:** macOS 15 or later with the command line tools (`swiftc`,
  `xcrun`, `sips`, `codesign`). No Xcode project is needed.

## Build the Mac app

```bash
bash Mac/build.sh
```

The script compiles `ContentView.swift` and `Mac/FastFoodTycoonMac.swift` into
`build/Fast Food Tycoon.app`, builds the `.icns` from the asset catalog's
`AppIcon.png`, ad-hoc signs it and leaves `dist/Fast Food Tycoon Mac.zip`.
`build/` and `dist/` are ignored by git; attach the zip to a GitHub release to
publish it.

The Mac entry point is a single resizable window running the same `ContentView`
as the iOS app:

```swift
WindowGroup("Fast Food Tycoon") {
    ContentView()
        .frame(minWidth: 390, minHeight: 700)
}
```

## Project layout

```
Fast Food Tycoon/            iOS app target
  ContentView.swift          the game: model, simulation, rendering, views
  Fast_Food_TycoonApp.swift iOS entry point
  Assets.xcassets/           app icon and accent colour
  Info.plist
  Utils/ApiKeyManager.swift keychain-backed API key reader from the template
Fast Food TycoonTests/       unit test target
Fast Food TycoonUITests/     UI test target
Mac/                         Mac build: entry point, Info.plist, build.sh
site/                        Landing page and the classic browser game
  index.html                 landing page, deployed to Vercel
  icon.png                   app icon for the site
  play/                      browser original: index.html, src/, assets/
```

Inside `ContentView.swift` the sections are marked in order:

- **Reference tables** — districts, outlets, menu items and tuning constants
  (`K`), ported from the original web game.
- **The town** — the 40×40 tile map generator, roads, buildings and plots.
- **Shops, customers, effects** — the data types for outlets, the crowd,
  regulars, riders, rivals and toasts.
- **Saving** — a `Codable` snapshot of the chain written to `UserDefaults`.
- **The game (`Tycoon`)** — the `@Observable` model: clock and wages, districts
  and reputation, the menu, the rival chain, customers and pathfinding, serving,
  the shop manager, delivery scooters, regulars, the behind-the-counter visit,
  camera, input, and save/load.
- **Procedural sound (`Sound`)** — a handful of synthesised tones, no audio
  assets.
- **Views** — palette, HUD, tutorial, build menu, shop panel cards, the town
  canvas (drawn with Core Graphics) and the visit view.

## How it plays

- Time runs at 6 in-game minutes per real second at 1×; the day runs 06:00 to
  midnight and wages and rent are settled at midnight.
- Customers spawn from the town's pavements, path to an outlet, queue at its
  door, order, wait for a cook and a cashier, and leave with their food or
  leave if the queue is too long or prices are too dear.
- The simulation runs on a 40 Hz timer and the UI is SwiftUI `@Observable`;
  the map is one `Canvas` redrawn each frame, with effects drawn on top.

## License

[MIT](LICENSE) © 2026 leonardran
