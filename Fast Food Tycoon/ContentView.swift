//
//  ContentView.swift
//  Fast Food Tycoon
//
//  A SwiftUI port of the Fastfood Tycoon web game: one 40x40 town, five kinds
//  of outlet, a menu, reputation-gated districts and a clock that charges the
//  night's wages at midnight. The model, the simulation and the views live in
//  this one file on purpose.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import AVFoundation
import Combine
import Observation

// MARK: - Small helpers

func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T {
    min(max(value, low), high)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: 1.0)
    }
}

struct GridPoint: Hashable {
    var x: Int
    var y: Int
}

struct Dir {
    var dx: Int
    var dy: Int
}

enum Fmt {
    static func group(_ digits: String) -> String {
        let chars = Array(digits)
        var out = ""
        for (i, c) in chars.enumerated() {
            if i > 0 && (chars.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return out
    }

    static func money(_ value: Double) -> String {
        let centsTotal = Int((abs(value) * 100).rounded())
        let whole = centsTotal / 100
        let cents = centsTotal % 100
        let sign = value < -0.004 ? "-" : ""
        return "\(sign)$\(group(String(whole))).\(cents < 10 ? "0" : "")\(cents)"
    }

    static func money0(_ value: Double) -> String {
        let whole = Int(abs(value).rounded())
        return (value < -0.004 ? "-" : "") + "$" + group(String(whole))
    }

    static func clock(_ minutes: Double) -> String {
        var m = Int(minutes) % 1440
        if m < 0 { m += 1440 }
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    static func one(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}

enum Haptic {
    static func light() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #elseif canImport(AppKit)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        #endif
    }

    static func medium() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #elseif canImport(AppKit)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        #endif
    }
}

/// The reference game's deterministic hash, used for decor and stroll targets.
func hash2(_ x: Int, _ y: Int) -> Double {
    var h = Int32(truncatingIfNeeded: x) &* 374761393 &+ Int32(truncatingIfNeeded: y) &* 668265263
    h = (h ^ (h >> 13)) &* 1274126177
    h = h ^ (h >> 16)
    return Double(UInt32(bitPattern: h) % 100003) / 100003.0
}

// MARK: - Reference tables (from the web game)

struct TileRect {
    let x0: Int
    let y0: Int
    let x1: Int
    let y1: Int
}

struct DistrictDef: Identifiable {
    let id: String
    let name: String
    let rep: Double
    let traffic: Double
    let rent: Double
    let crowd: String
    let rects: [TileRect]
}

let districtDefs: [DistrictDef] = [
    DistrictDef(id: "riverside", name: "Riverside Corner", rep: 0, traffic: 1, rent: 6, crowd: "Neighbours",
                rects: [TileRect(x0: 0, y0: 31, x1: 9, y1: 39)]),
    DistrictDef(id: "suburb", name: "Maple Suburb", rep: 28, traffic: 1.15, rent: 12, crowd: "Families",
                rects: [TileRect(x0: 0, y0: 11, x1: 18, y1: 19)]),
    DistrictDef(id: "beach", name: "Sunny Promenade", rep: 38, traffic: 1.3, rent: 18, crowd: "Beachgoers",
                rects: [TileRect(x0: 0, y0: 8, x1: 39, y1: 10)]),
    DistrictDef(id: "plaza", name: "Market Plaza", rep: 48, traffic: 1.5, rent: 30, crowd: "Shoppers",
                rects: [TileRect(x0: 19, y0: 11, x1: 29, y1: 19)]),
    DistrictDef(id: "eastend", name: "East End", rep: 58, traffic: 1.25, rent: 22, crowd: "Students",
                rects: [TileRect(x0: 10, y0: 31, x1: 39, y1: 39)]),
    DistrictDef(id: "nightlife", name: "Neon Strip", rep: 68, traffic: 1.6, rent: 40, crowd: "Night owls",
                rects: [TileRect(x0: 0, y0: 20, x1: 29, y1: 30)]),
    DistrictDef(id: "downtown", name: "Downtown", rep: 80, traffic: 1.85, rent: 55, crowd: "Office workers",
                rects: [TileRect(x0: 30, y0: 11, x1: 39, y1: 30)])
]

struct OutletDef: Identifiable {
    let id: String
    let name: String
    let cost: Double
    let seats: Int
    let queueMax: Int
    let prep: Double
    let baseAppeal: Double
    let staffMax: Int
    let rentMul: Double
    let rep: Double
}

let outletDefs: [OutletDef] = [
    OutletDef(id: "stand", name: "Burger Stand", cost: 850, seats: 4, queueMax: 6, prep: 1.9, baseAppeal: 1.0, staffMax: 2, rentMul: 1, rep: 0),
    OutletDef(id: "diner", name: "Corner Diner", cost: 1800, seats: 9, queueMax: 9, prep: 1.7, baseAppeal: 1.45, staffMax: 3, rentMul: 1.6, rep: 32),
    OutletDef(id: "drivethru", name: "Drive-Thru", cost: 3600, seats: 6, queueMax: 12, prep: 1.5, baseAppeal: 1.8, staffMax: 3, rentMul: 2, rep: 46),
    OutletDef(id: "foodcourt", name: "Food Court Unit", cost: 6400, seats: 14, queueMax: 15, prep: 1.4, baseAppeal: 2.1, staffMax: 4, rentMul: 2.5, rep: 60),
    OutletDef(id: "flagship", name: "Flagship Restaurant", cost: 12000, seats: 26, queueMax: 20, prep: 1.2, baseAppeal: 2.7, staffMax: 4, rentMul: 3.2, rep: 80)
]

func outletDef(_ id: String) -> OutletDef {
    outletDefs.first { $0.id == id } ?? outletDefs[0]
}

enum MenuCat {
    case main, side, drink
}

struct MenuDef: Identifiable {
    let id: String
    let name: String
    let short: String
    let cost: Double
    let price: Double
    let rep: Double
    let appeal: Double
    let cat: MenuCat
}

let menuDefs: [MenuDef] = [
    MenuDef(id: "burger", name: "Burger", short: "BURGERS", cost: 1.20, price: 4.50, rep: 0, appeal: 1.0, cat: .main),
    MenuDef(id: "fries", name: "Fries", short: "FRIES", cost: 0.45, price: 1.80, rep: 20, appeal: 0.55, cat: .side),
    MenuDef(id: "salad", name: "Salad", short: "SALADS", cost: 0.95, price: 3.40, rep: 30, appeal: 0.45, cat: .side),
    MenuDef(id: "coffee", name: "Coffee", short: "COFFEE", cost: 0.35, price: 1.60, rep: 38, appeal: 0.40, cat: .drink),
    MenuDef(id: "shake", name: "Shake", short: "SHAKES", cost: 0.80, price: 2.60, rep: 46, appeal: 0.60, cat: .drink),
    MenuDef(id: "chicken", name: "Chicken", short: "CHICKEN", cost: 1.70, price: 5.20, rep: 55, appeal: 0.85, cat: .main),
    MenuDef(id: "icecream", name: "Ice cream", short: "ICECREAM", cost: 0.60, price: 2.20, rep: 64, appeal: 0.50, cat: .drink)
]

func menuDef(_ id: String) -> MenuDef? {
    menuDefs.first { $0.id == id }
}

enum K {
    static let startCash = 1500.0
    static let startRep = 20.0
    static let timeRate = 6.0            // in-game minutes per real second at 1x
    static let dayStart = 360.0
    static let dayEnd = 1440.0
    static let startClock = 420.0

    static let cookCost = 140.0
    static let cashierCost = 110.0
    static let dayCookWage = 8.0
    static let nightCookWage = 11.0
    static let dayCashierWage = 6.0
    static let nightCashierWage = 9.0
    static let shiftChange = 18 * 60.0

    // A manager is paid a night's wage that is dearer than the cook and the
    // cashier they keep hired, so an outlet has to earn one.
    static let managerWage = 40.0
    static let managerEvery = 5.0          // game seconds between the manager's moves
    static let managerFull = 0.66           // a queue this full can bear a dearer burger
    static let managerEmpty = 0.33
    static let managerMin = defaultPrice     // never undercut the burger's own board price
    static let managerMax = defaultPrice + 1.0

    static let maxRegulars = 5
    static let regularChance = 0.09
    static let regularPay = 0.2
    static let regularTip = 0.15
    static let regularTolerance = 0.2
    static let grillCosts: [Double] = [320, 620]

    static let scooterCost = 600.0
    static let scooterSeats = 9          // an outlet this size takes a second rider
    static let riderSpeed = 2.4           // tiles an in-game second, both ways
    static let deliveryDwell = 10.0        // handing the order over, off the map
    static let deliveryTip = 0.12

    static let itemMin = 0.5
    static let itemMax = 20.0
    static let itemStep = 0.25
    static let defaultPrice = 4.5
    static let sideChance = 0.42
    static let drinkChance = 0.38

    static let customerSpeed = 1.35
    static let maxCustomers = 130
    static let tutorialSteps = 4

    struct PowerDef {
        let id: String
        let name: String
        let cost: Double
        let dur: Double
        let blurb: String
    }

    static let powers: [PowerDef] = [
        PowerDef(id: "traffic", name: "Ad blitz", cost: 150, dur: 45, blurb: "More feet on the street"),
        PowerDef(id: "tips", name: "Double tips", cost: 180, dur: 60, blurb: "Every ticket tips"),
        PowerDef(id: "rails", name: "Queue rails", cost: 140, dur: 60, blurb: "+3 queue space")
    ]
}

// MARK: - The town

enum TileKind: UInt8 {
    case grass, park, water, sand, prom, road, pave, plaza, plot, building
}

struct TownTile {
    var kind: TileKind = .grass
    var district: Int = -1
    var shopID: Int? = nil
    var rivalID: Int? = nil
}

struct TownBuilding {
    let x: Int
    let y: Int
    let w: Int
    let h: Int
    let style: Int      // 0 house, 1 office, 2 cafe
}

enum DecorKind {
    case tree, bench, lamp, fountain
}

struct Decor {
    let kind: DecorKind
    let x: Double
    let y: Double
}

struct SpawnPoint {
    let x: Int
    let y: Int
    let district: Int
}

enum BlockKind {
    case homes, plaza, park, offices
}

struct TownMap {
    static let W = 40
    static let H = 40

    var tiles: [TownTile]
    var buildings: [TownBuilding]
    var decor: [Decor]
    var plots: [GridPoint]
    var spawns: [SpawnPoint]

    init() {
        tiles = Array(repeating: TownTile(), count: TownMap.W * TownMap.H)
        buildings = []
        decor = []
        plots = []
        spawns = []
    }

    static func index(_ x: Int, _ y: Int) -> Int { y * W + x }

    func inside(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < TownMap.W && y < TownMap.H
    }

    func tile(_ x: Int, _ y: Int) -> TownTile? {
        guard inside(x, y) else { return nil }
        return tiles[TownMap.index(x, y)]
    }

    func walkable(_ x: Int, _ y: Int) -> Bool {
        guard inside(x, y) else { return false }
        let tile = tiles[TownMap.index(x, y)]
        if tile.rivalID != nil { return false }
        switch tile.kind {
        case .road, .pave, .prom, .sand, .plaza: return true
        default: return false
        }
    }

    mutating func set(_ x: Int, _ y: Int, _ kind: TileKind) {
        guard inside(x, y) else { return }
        tiles[TownMap.index(x, y)].kind = kind
    }

    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ kind: TileKind) {
        for yy in y..<(y + h) {
            for xx in x..<(x + w) { set(xx, yy, kind) }
        }
    }

    mutating func addBuilding(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ style: Int) {
        for yy in y..<(y + h) {
            for xx in x..<(x + w) { set(xx, yy, .building) }
        }
        buildings.append(TownBuilding(x: x, y: y, w: w, h: h, style: style))
    }

    mutating func addPlot(_ x: Int, _ y: Int) {
        guard inside(x, y) else { return }
        let i = TownMap.index(x, y)
        guard tiles[i].kind == .grass else { return }
        tiles[i].kind = .plot
        plots.append(GridPoint(x: x, y: y))
    }

    static func create() -> TownMap {
        var m = TownMap()

        // Coast: sea, sand, boardwalk
        m.fill(0, 0, W, 3, .water)
        m.fill(0, 3, W, 2, .sand)
        m.fill(0, 5, W, 3, .prom)

        // Streets
        m.fill(0, 9, W, 2, .road)
        m.fill(0, 20, W, 2, .road)
        m.fill(0, 31, W, 2, .road)
        m.fill(7, 9, 2, 31, .road)
        m.fill(19, 9, 2, 31, .road)
        m.fill(30, 9, 2, 31, .road)

        // Pavements ring every street
        for y in 0..<H {
            for x in 0..<W where m.tiles[index(x, y)].kind == .road {
                for d in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = x + d.0, ny = y + d.1
                    guard m.inside(nx, ny) else { continue }
                    let k = m.tiles[index(nx, ny)].kind
                    if k == .grass || k == .sand || k == .prom {
                        m.tiles[index(nx, ny)].kind = .pave
                    }
                }
            }
        }

        // The starting corner: small park, plots, a bench and a lamp
        m.fill(0, 36, 3, 4, .park)
        m.decor.append(Decor(kind: .tree, x: 0.6, y: 36.6))
        m.decor.append(Decor(kind: .tree, x: 2.2, y: 38.3))
        m.decor.append(Decor(kind: .bench, x: 1.5, y: 39.3))
        m.decor.append(Decor(kind: .lamp, x: 4.5, y: 33.5))
        m.addPlot(1, 34)
        m.addPlot(2, 34)
        m.addPlot(3, 34)
        m.addPlot(5, 35)
        m.addPlot(5, 37)

        // The rest of the town, block by block
        let blocks: [(Int, Int, Int, Int, BlockKind)] = [
            (0, 12, 5, 18, .homes),
            (10, 12, 17, 18, .homes),
            (22, 12, 28, 18, .plaza),
            (33, 12, 39, 18, .offices),
            (0, 23, 5, 29, .homes),
            (10, 23, 17, 29, .homes),
            (22, 23, 28, 29, .offices),
            (33, 23, 39, 29, .offices),
            (10, 34, 17, 39, .homes),
            (22, 34, 28, 39, .park),
            (33, 34, 39, 39, .offices)
        ]
        for b in blocks {
            m.fillBlock(b.0, b.1, b.2, b.3, b.4)
        }

        // Lamps along the promenade and the plaza
        for x in stride(from: 2, to: W, by: 9) {
            m.decor.append(Decor(kind: .lamp, x: Double(x) + 0.5, y: 8.4))
        }
        m.decor.append(Decor(kind: .lamp, x: 24.5, y: 13.5))
        m.decor.append(Decor(kind: .lamp, x: 26.5, y: 17.5))

        // District tags: the first matching rect wins
        for y in 0..<H {
            for x in 0..<W {
                var found = -1
                for (di, d) in districtDefs.enumerated() {
                    var hit = false
                    for r in d.rects where x >= r.x0 && y >= r.y0 && x <= r.x1 && y <= r.y1 {
                        hit = true
                        break
                    }
                    if hit {
                        found = di
                        break
                    }
                }
                m.tiles[index(x, y)].district = found
            }
        }

        // Where people come in from, one pair of pavements per district
        m.spawns = [
            SpawnPoint(x: 0, y: 31, district: 0),
            SpawnPoint(x: 2, y: 32, district: 0),
            SpawnPoint(x: 7, y: 39, district: 0),
            SpawnPoint(x: 0, y: 9, district: 2),
            SpawnPoint(x: 39, y: 10, district: 2),
            SpawnPoint(x: 7, y: 13, district: 1),
            SpawnPoint(x: 8, y: 16, district: 1),
            SpawnPoint(x: 19, y: 14, district: 3),
            SpawnPoint(x: 20, y: 17, district: 3),
            SpawnPoint(x: 30, y: 15, district: 6),
            SpawnPoint(x: 31, y: 25, district: 6),
            SpawnPoint(x: 3, y: 20, district: 5),
            SpawnPoint(x: 15, y: 21, district: 5),
            SpawnPoint(x: 34, y: 31, district: 4),
            SpawnPoint(x: 20, y: 32, district: 4)
        ]

        return m
    }

    mutating func fillBlock(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ kind: BlockKind) {
        let w = x1 - x0 + 1
        let ix0 = x0 + 1, iy0 = y0 + 1, ix1 = x1 - 1, iy1 = y1 - 1
        let iw = ix1 - ix0 + 1
        let ih = iy1 - iy0 + 1
        let midX = x0 + (w - 1) / 2

        switch kind {
        case .homes:
            if iw >= 6 && ih >= 5 {
                addBuilding(ix0, iy0, 2, 2, 0)
                addBuilding(ix1 - 1, iy0, 2, 2, 0)
                addBuilding(ix0, iy1 - 1, 2, 2, 0)
                addBuilding(ix1 - 1, iy1 - 1, 2, 2, 0)
                fill(ix0 + 2, iy0 + 2, 2, 1, .park)
                decor.append(Decor(kind: .tree, x: Double(ix0) + 2.6, y: Double(iy0) + 2.5))
            } else if iw >= 2 && ih >= 2 {
                addBuilding(ix0, iy0, 2, 2, 0)
                addBuilding(ix1 - 1, iy1 - 1, 2, 2, 0)
            }
        case .plaza:
            fill(ix0, iy0, iw, ih, .plaza)
            decor.append(Decor(kind: .fountain,
                               x: Double(ix0 + ix1) / 2 + 0.5,
                               y: Double(iy0 + iy1) / 2 + 0.5))
        case .park:
            fill(ix0, iy0, iw, ih, .park)
            decor.append(Decor(kind: .tree, x: Double(ix0) + 1.2, y: Double(iy0) + 1.3))
            decor.append(Decor(kind: .tree, x: Double(ix0) + 3.1, y: Double(iy0) + 2.6))
            decor.append(Decor(kind: .bench, x: Double(ix0) + 2.0, y: Double(iy0) + 3.6))
        case .offices:
            addBuilding(ix0, iy0, 3, 2, 1)
            addBuilding(ix1 - 1, iy0 + 1, 2, 3, 1)
            addBuilding(ix0, iy1 - 1, 3, 2, 2)
        }

        let spots = [
            (x0, y0), (x1, y0), (midX, y0),
            (x0, y1), (x1, y1), (midX, y1)
        ]
        for s in spots { addPlot(s.0, s.1) }
    }

    /// The centre of a district's first rect, in tile units.
    func districtCenter(_ index: Int) -> CGPoint {
        guard index >= 0, index < districtDefs.count, let r = districtDefs[index].rects.first else {
            return CGPoint(x: 20, y: 20)
        }
        return CGPoint(x: Double(r.x0 + r.x1 + 1) / 2, y: Double(r.y0 + r.y1 + 1) / 2)
    }
}

// MARK: - Shops, customers, effects

struct MenuSlot: Codable {
    var on: Bool
    var price: Double
}

func defaultMenu() -> [String: MenuSlot] {
    var menu: [String: MenuSlot] = [:]
    for d in menuDefs {
        menu[d.id] = MenuSlot(on: d.id == "burger" || d.id == "fries", price: d.price)
    }
    return menu
}

struct ServiceJob {
    var customerID: Int
    var t: Double
    var total: Double
}

struct Shop: Identifiable {
    let id: Int
    var type: String
    var x: Int
    var y: Int
    var doorDX: Int
    var doorDY: Int
    var open = true
    var takings = 0.0
    var takingsToday = 0.0
    var served = 0
    var servedToday = 0
    var dayCooks = 0
    var nightCooks = 0
    var dayCashiers = 0
    var nightCashiers = 0
    var grill = 0
    var rent = 6.0
    var queue: [Int] = []
    var service: ServiceJob? = nil
    var menu: [String: MenuSlot] = defaultMenu()
    var scooter = false
    var manager = false
    var managerNote = ""
    var managerT = 0.0
}

/// The other chain: one cool-coloured outlet per district, with a menu and
/// prices of its own, that pulls in the customers the player has to win back.
struct RivalShop: Identifiable {
    let id: Int
    var type: String
    var x: Int
    var y: Int
    var doorDX: Int
    var doorDY: Int
    var district: Int
    var menu: [String: MenuSlot]
    var takings = 0.0
    var served = 0
}

let rivalChainName = "Blue Bun"

enum WalkState {
    case walk, queue, leaving
}

enum BubbleKind {
    case happy, angry
}

struct Customer: Identifiable {
    let id: Int
    var x: Double
    var y: Double
    var path: [CGPoint] = []
    var pi = 0
    var state: WalkState = .walk
    var shopID = 0
    var rivalID: Int? = nil
    var regularID: Int? = nil
    var speed = K.customerSpeed
    var shirt = 0
    var skin = 0
    var hair = 0
    var bubble: BubbleKind? = nil
    var bubbleT = 0.0
    var waitT = 0.0
    var phase = 0.0
    var moving = false
    var strolls = 0
    var dead = false
    var deadTimer = 0.0
    var beingServed = false

    init(id: Int, x: Double, y: Double, shopID: Int, speed: Double, shirt: Int, skin: Int, hair: Int, phase: Double) {
        self.id = id
        self.x = x
        self.y = y
        self.shopID = shopID
        self.speed = speed
        self.shirt = shirt
        self.skin = skin
        self.hair = hair
        self.phase = phase
    }
}

enum RegularMood {
    case happy, due, missed
}

struct Regular: Identifiable {
    let id: Int
    var shopID: Int
    var name: String
    var itemID: String
    var nextDay: Int
    var lastPrice: Double
    var visits = 1
    var lastDay = 0
}

let regularNames = ["Nadia", "Marco", "Priya", "Sam", "Rosa", "Theo", "June", "Omar",
                    "Lena", "Kai", "Mabel", "Nico", "Ada", "Finn", "Ivy", "Rafa"]

enum RiderState {
    case idle, out, delivering, back
}

struct Rider: Identifiable {
    let id: Int
    var shopID: Int
    var x: Double
    var y: Double
    var facing = 1.0
    var state: RiderState = .idle
    var path: [CGPoint] = []
    var returnPath: [CGPoint] = []
    var pi = 0
    var speed = 1.0
    var timer = 0.0
    var deliveryT = 0.0
    var ticket = 0.0
    var tip = 0.0
    var phase = 0.0

    /// The paper bag is on the rack on the way out, empty on the way home.
    var carrying: Bool { state == .out }
}

enum EffectKind {
    case cash, msg, ring
}

struct Effect: Identifiable {
    let id: Int
    let kind: EffectKind
    let x: Double
    let y: Double
    let text: String
    var t = 0.0
    var life = 1.3
}

enum ToastKind {
    case info, good, bad
}

struct Toast: Identifiable {
    let id: Int
    let text: String
    let kind: ToastKind
    var life: Double = 3.6
}

struct DayReport {
    let day: Int
    let takings: Double
    let wages: Double
    let rent: Double
    let short: Double
    var life = 6.5
}

struct Powers {
    var traffic = 0.0
    var tips = 0.0
    var rails = 0.0

    func value(_ kind: String) -> Double {
        switch kind {
        case "traffic": return traffic
        case "tips": return tips
        default: return rails
        }
    }

    mutating func set(_ kind: String, _ value: Double) {
        switch kind {
        case "traffic": traffic = value
        case "tips": tips = value
        default: rails = value
        }
    }
}

struct Stats {
    var served = 0
    var walkoffs = 0
    var revenue = 0.0
}

struct Camera {
    var x = 20.0
    var y = 20.0
    var zoom = 1.0
}

struct Patty: Identifiable {
    let id: Int
    var cookT = 0.0
    var ready = false
    var readyT = 0.0
}

struct Guest: Identifiable {
    let id: Int
    var patience: Double
    let shirt: Int
    let skin: Int
    let hair: Int
}

struct VisitState {
    let shopID: Int
    var patties: [Patty] = []
    var guests: [Guest] = []
    var combo = 0
    var best = 0
    var served = 0
    var spawnTimer = 1.4
    var nextID = 1
    var flash = ""
    var flashT = 0.0
    var shake = 0.0
}

struct NextDistrict {
    let index: Int
    let def: DistrictDef
}

// MARK: - Saving

struct SaveShop: Codable {
    var id: Int
    var type: String
    var x: Int
    var y: Int
    var open: Bool
    var takings: Double
    var takingsToday: Double
    var served: Int
    var servedToday: Int
    var cooks: Int
    var cashiers: Int
    var grill: Int
    var menu: [String: MenuSlot]
    var scooter: Bool?
    var dayCooks: Int?
    var nightCooks: Int?
    var dayCashiers: Int?
    var nightCashiers: Int?
    var manager: Bool?
    var managerNote: String?
}

struct SaveRegular: Codable {
    var id: Int
    var shopID: Int
    var name: String
    var item: String
    var nextDay: Int
    var lastPrice: Double
    var visits: Int
}

struct SaveGame: Codable {
    var v: Int
    var cash: Double
    var rep: Double
    var day: Int
    var clock: Double
    var speed: Int
    var muted: Bool
    var tutorialStep: Int
    var tutorialDismissed: Bool
    var served: Int
    var walkoffs: Int
    var revenue: Double
    var nextShopID: Int
    var todayTakings: Double
    var districts: [String]
    var shops: [SaveShop]
    var regulars: [SaveRegular]?
}

// MARK: - The game

@Observable
final class Tycoon {
    // Town and people
    var map = TownMap.create()
    var shops: [Shop] = []
    var rivals: [RivalShop] = []
    var customers: [Customer] = []
    var regulars: [Regular] = []
    var riders: [Rider] = []
    var effects: [Effect] = []
    var toasts: [Toast] = []
    var unlocked: Set<Int> = [0]

    // The chain
    var cash = K.startCash
    var rep = K.startRep
    var day = 1
    var clock = K.startClock
    var todayTakings = 0.0
    var stats = Stats()
    var power = Powers()

    // Clock and controls
    var speed = 1
    var muted = false

    // Guidance
    var tutorialStep = 0
    var tutorialDismissed = false
    var panelOpened = false
    var cookDayShift = true
    var cashierDayShift = true

    // What is open on screen
    var selectedShopID: Int? = nil
    var buildTarget: GridPoint? = nil
    var dayReport: DayReport? = nil
    var visit: VisitState? = nil
    var showNewGame = false

    // Camera
    var cam = Camera()
    var camGoal: Camera? = nil
    var viewSize: CGSize = .zero
    var magnifyStartZoom: Double? = nil
    var magnifyAnchor: CGPoint = .zero
    var dragStart: CGPoint? = nil

    // Bookkeeping
    var nextShopID = 1
    var nextCustomerID = 1
    var nextRegularID = 1
    var nextRiderID = 1
    var nextRivalID = 1
    var nextEffectID = 1
    var nextToastID = 1
    var spawnTimer = 0.8
    var t = 0.0
    var autosave = 0.0
    var lastTick: Double = 0

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var rivalTried: Set<Int> = []
    @ObservationIgnored private var regularCheck = 0.0
    @ObservationIgnored private let sound = Sound()
    @ObservationIgnored private static let saveKey = "fastfood-tycoon-save-v1"

    init() {
        map = TownMap.create()
        if let saved = Self.readSave() {
            apply(saved)
        }
    }

    // MARK: - Boot and loop

    func boot() {
        guard timer == nil else { return }
        sound.prepare()
        sound.muted = muted
        lastTick = Date.timeIntervalSinceReferenceDate
        let loop = Timer(timeInterval: 1.0 / 40.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Date.timeIntervalSinceReferenceDate
            let dt = min(0.1, max(0, now - self.lastTick))
            self.lastTick = now
            self.advance(dt)
        }
        RunLoop.main.add(loop, forMode: .common)
        timer = loop
    }

    func advance(_ dtRaw: Double) {
        let dtReal = min(0.1, dtRaw)
        t += dtReal
        updateCamera(dtReal)

        // Effects, messages and the day report keep moving even on pause.
        tickEffects(dtReal)
        tickToasts(dtReal)
        if var report = dayReport {
            report.life -= dtReal
            dayReport = report.life > 0 ? report : nil
        }

        let dtSim = dtReal * Double(speed)
        if visit != nil { tickVisit(dtSim) }
        guard speed > 0 else { return }

        advanceClock(dtSim)
        tickPowers(dtSim)
        tickRegulars(dtSim)
        updateCustomers(dtSim)
        updateShops(dtSim)
        tickRiders(dtSim)
        syncDistricts(announce: true)
        checkTutorial()

        autosave += dtReal
        if autosave > 4 {
            autosave = 0
            save()
        }
    }

    // MARK: - Clock

    private func advanceClock(_ dt: Double) {
        clock += dt * K.timeRate
        guard clock >= K.dayEnd else { return }

        clock = K.dayStart + (clock - K.dayEnd)
        day += 1

        var wages = 0.0
        var rent = 0.0
        for i in shops.indices {
            shops[i].servedToday = 0
            shops[i].takingsToday = 0
            wages += wagesOf(shops[i])
            rent += shops[i].rent
        }

        let paidWages = payWages(wages)
        let paidRent = payWages(rent)
        let short = (wages - paidWages) + (rent - paidRent)

        dayReport = DayReport(day: day, takings: todayTakings, wages: wages, rent: rent, short: short)
        todayTakings = 0
        if wages + rent > 0 { sfx("cash") }
        save()
    }

    private func payWages(_ total: Double) -> Double {
        guard total > 0 else { return 0 }
        let paid = min(cash, total)
        cash -= paid
        return paid
    }

    private func tickPowers(_ dt: Double) {
        power.traffic = max(0, power.traffic - dt)
        power.tips = max(0, power.tips - dt)
        power.rails = max(0, power.rails - dt)
    }

    // MARK: - Districts

    func districtIndex(_ x: Int, _ y: Int) -> Int {
        map.tile(x, y)?.district ?? -1
    }

    func isUnlocked(_ x: Int, _ y: Int) -> Bool {
        let d = districtIndex(x, y)
        return d >= 0 && unlocked.contains(d)
    }

    func districtName(_ x: Int, _ y: Int) -> String {
        let d = districtIndex(x, y)
        return (d >= 0 && d < districtDefs.count) ? districtDefs[d].name : "Town"
    }

    func trafficAt(_ x: Int, _ y: Int) -> Double {
        let d = districtIndex(x, y)
        return (d >= 0 && d < districtDefs.count) ? districtDefs[d].traffic : 1
    }

    func rentAt(_ x: Int, _ y: Int, _ typeID: String) -> Double {
        let d = districtIndex(x, y)
        let base = (d >= 0 && d < districtDefs.count) ? districtDefs[d].rent : 10
        return (base * outletDef(typeID).rentMul).rounded()
    }

    var nextDistrict: NextDistrict? {
        var best: NextDistrict? = nil
        for (i, d) in districtDefs.enumerated() where !unlocked.contains(i) {
            if best == nil || d.rep < best!.def.rep { best = NextDistrict(index: i, def: d) }
        }
        return best
    }

    private func unlockEarnedDistricts() -> [DistrictDef] {
        var fresh: [DistrictDef] = []
        for (i, d) in districtDefs.enumerated() where !unlocked.contains(i) && rep >= d.rep {
            unlocked.insert(i)
            fresh.append(d)
        }
        return fresh
    }

    func syncDistricts(announce: Bool) {
        let fresh = unlockEarnedDistricts()
        if !fresh.isEmpty {
            if announce {
                for d in fresh {
                    toast("\(d.name) unlocked — \(d.crowd.lowercased()) are about.", kind: .good)
                }
                sfx("happy")
            }
            save()
        }

        // The other chain follows the player into every district that opens.
        let opened = ensureRivals()
        guard !opened.isEmpty else { return }
        if announce {
            for rival in opened {
                toast("\(rivalChainName) opened a \(outletDef(rival.type).name.lowercased()) in \(districtDefs[rival.district].name).",
                      kind: .bad)
            }
            sfx("error")
        }
    }

    // MARK: - Reputation

    var repLabel: String {
        if rep < 15 { return "Unknown" }
        if rep < 35 { return "Local" }
        if rep < 55 { return "Familiar" }
        if rep < 75 { return "Popular" }
        if rep < 92 { return "Famous" }
        return "Legendary"
    }

    private func repGain() -> Double {
        let head = 1 - clamp(rep, 0, 100) / 100
        return 0.04 + 0.55 * head * head
    }

    private func repLoss() -> Double {
        let head = 1 - clamp(rep, 0, 100) / 100
        return 0.35 + 0.65 * head
    }

    private func addRep(_ delta: Double) {
        rep = clamp(rep + delta, 0, 100)
    }

    // MARK: - The menu

    func menuPrice(_ shop: Shop, _ id: String) -> Double {
        shop.menu[id]?.price ?? menuDef(id)?.price ?? 0
    }

    func itemOn(_ shop: Shop, _ id: String) -> Bool {
        id == "burger" || (shop.menu[id]?.on ?? false)
    }

    func itemUnlocked(_ id: String) -> Bool {
        guard let d = menuDef(id) else { return false }
        return rep >= d.rep
    }

    func itemsOn(_ shop: Shop) -> [MenuDef] {
        menuDefs.filter { d in
            rep >= d.rep && (d.id == "burger" || (shop.menu[d.id]?.on ?? false))
        }
    }

    func appeal(_ shop: Shop) -> Double {
        appealScore(items: itemsOn(shop),
                    price: { menuPrice(shop, $0.id) },
                    typeID: shop.type)
    }

    private func appealScore(items: [MenuDef], price: (MenuDef) -> Double, typeID: String) -> Double {
        guard !items.isEmpty else { return 0.12 }

        var priceScore = 0.0
        var pull = 0.0
        for item in items {
            priceScore += clamp(1.9 - (price(item) - item.price) * 0.34, 0.1, 2.2)
            pull += item.appeal
        }
        priceScore /= Double(items.count)

        let breadth = 0.75 + 0.12 * Double(items.count - 1)
        let quality = 0.9 + 0.1 * pull
        return clamp(breadth * priceScore * quality * outletDef(typeID).baseAppeal, 0.12, 2.8)
    }

    func avgTicket(_ shop: Shop) -> Double {
        let items = itemsOn(shop)
        var mains = 0.0, mainSum = 0.0, sides = 0.0, sideSum = 0.0, drinks = 0.0, drinkSum = 0.0
        for item in items {
            let p = menuPrice(shop, item.id) * item.appeal
            switch item.cat {
            case .main: mains += item.appeal; mainSum += p
            case .side: sides += item.appeal; sideSum += p
            case .drink: drinks += item.appeal; drinkSum += p
            }
        }
        var total = mains > 0 ? mainSum / mains : 0
        if sides > 0 { total += K.sideChance * (sideSum / sides) }
        if drinks > 0 { total += K.drinkChance * (drinkSum / drinks) }
        return total
    }

    /// 06:00 to 18:00 is the day shift; the rest of the day belongs to night.
    var dayShift: Bool {
        clock < K.shiftChange
    }

    func onDutyCooks(_ shop: Shop) -> Int {
        dayShift ? shop.dayCooks : shop.nightCooks
    }

    func onDutyCashiers(_ shop: Shop) -> Int {
        dayShift ? shop.dayCashiers : shop.nightCashiers
    }

    func maxQueue(_ shop: Shop) -> Int {
        var q = outletDef(shop.type).queueMax
        if onDutyCashiers(shop) > 1 { q += 2 }
        if power.rails > 0 { q += 3 }
        return q
    }

    func prepTime(_ shop: Shop) -> Double {
        let staff = 0.72 + 0.48 * Double(onDutyCooks(shop)) + 0.28 * Double(onDutyCashiers(shop))
        let grill = 1 - 0.12 * Double(shop.grill)
        return max(0.35, (outletDef(shop.type).prep / staff) * grill)
    }

    func canServe(_ shop: Shop) -> Bool {
        if visit?.shopID == shop.id { return true }
        return onDutyCooks(shop) > 0 && onDutyCashiers(shop) > 0
    }

    /// The night still pays the whole day: both shifts earn their wage, and a
    /// manager is on the payroll for the night they were hired for.
    func wagesOf(_ shop: Shop) -> Double {
        var wages = Double(shop.dayCooks) * K.dayCookWage
            + Double(shop.nightCooks) * K.nightCookWage
            + Double(shop.dayCashiers) * K.dayCashierWage
            + Double(shop.nightCashiers) * K.nightCashierWage
        if shop.manager { wages += K.managerWage }
        return wages
    }

    /// The staff alone, so the staff card shows its own cost.
    func staffWages(_ shop: Shop) -> Double {
        wagesOf(shop) - (shop.manager ? K.managerWage : 0)
    }

    func makeSale(_ shop: Shop) -> (ticket: Double, cost: Double, items: [MenuDef]) {
        let items = itemsOn(shop)
        let mains = items.filter { $0.cat == .main }
        let sides = items.filter { $0.cat == .side }
        let drinks = items.filter { $0.cat == .drink }

        var order: [MenuDef] = []
        if let m = pick(mains) { order.append(m) }
        if !sides.isEmpty, Double.random(in: 0..<1) < K.sideChance, let s = pick(sides) { order.append(s) }
        if !drinks.isEmpty, Double.random(in: 0..<1) < K.drinkChance, let d = pick(drinks) { order.append(d) }

        var ticket = 0.0
        var cost = 0.0
        for item in order {
            ticket += menuPrice(shop, item.id)
            cost += item.cost
        }
        return (ticket, cost, order)
    }

    private func pick(_ list: [MenuDef]) -> MenuDef? {
        let total = list.reduce(0.0) { $0 + $1.appeal }
        guard total > 0 else { return list.randomElement() }
        var r = Double.random(in: 0..<total)
        for item in list {
            r -= item.appeal
            if r <= 0 { return item }
        }
        return list.last
    }

    func toggleItem(_ id: String) {
        guard let sid = selectedShopID, let si = shopIndex(sid), itemUnlocked(id), id != "burger" else { return }
        guard let slot = shops[si].menu[id] else { return }
        shops[si].menu[id] = MenuSlot(on: !slot.on, price: slot.price)
        toast("\(menuDef(id)?.name ?? id) is \(!slot.on ? "on" : "off") the board.", kind: .info)
        sfx("tap")
        save()
    }

    func adjustPrice(_ id: String, _ delta: Double) {
        guard let sid = selectedShopID, let si = shopIndex(sid), itemUnlocked(id), let def = menuDef(id) else { return }
        var slot = shops[si].menu[id] ?? MenuSlot(on: id == "burger", price: def.price)
        let next = ((slot.price + delta) * 100).rounded() / 100
        slot.price = clamp(next, K.itemMin, K.itemMax)
        shops[si].menu[id] = slot
        sfx("tap")
        save()
    }

    // MARK: - The rival chain

    func rivalInDistrict(_ district: Int) -> RivalShop? {
        rivals.first { $0.district == district }
    }

    /// The rival outlet a shop is up against, if its district has one.
    func rivalNear(_ shop: Shop) -> RivalShop? {
        rivalInDistrict(districtIndex(shop.x, shop.y))
    }

    func rivalPrice(_ rival: RivalShop, _ id: String) -> Double {
        rival.menu[id]?.price ?? menuDef(id)?.price ?? 0
    }

    func rivalItems(_ rival: RivalShop) -> [MenuDef] {
        menuDefs.filter { rival.menu[$0.id]?.on ?? false }
    }

    func rivalAppeal(_ rival: RivalShop) -> Double {
        appealScore(items: rivalItems(rival),
                    price: { rivalPrice(rival, $0.id) },
                    typeID: rival.type)
    }

    /// The rival opens an outlet in every district reputation unlocks.
    @discardableResult
    private func ensureRivals() -> [RivalShop] {
        var fresh: [RivalShop] = []
        for di in 0..<districtDefs.count where unlocked.contains(di) && !rivalTried.contains(di) {
            rivalTried.insert(di)
            guard rivalInDistrict(di) == nil, let spot = rivalSpot(di) else { continue }

            let id = nextRivalID
            nextRivalID += 1
            let type = rivalType(di)
            let door = rivalDoor(spot)
            var rival = RivalShop(id: id, type: type, x: spot.x, y: spot.y,
                                  doorDX: door.dx, doorDY: door.dy,
                                  district: di, menu: rivalMenu(di))
            rival.takings = 0
            rivals.append(rival)
            map.tiles[TownMap.index(spot.x, spot.y)].rivalID = id
            fresh.append(rival)
        }
        return fresh
    }

    /// The other chain keeps pace with what the district's crowd expects.
    private func rivalType(_ di: Int) -> String {
        let cap = districtDefs[di].rep + 2
        var best = outletDefs[0]
        for def in outletDefs where def.rep <= cap { best = def }
        return best.id
    }

    /// The rival's own board: the items its district's crowd expects, at prices
    /// of its own, so it can be cheaper than the player or dearer.
    private func rivalMenu(_ di: Int) -> [String: MenuSlot] {
        var menu: [String: MenuSlot] = [:]
        let cap = districtDefs[di].rep
        for (i, item) in menuDefs.enumerated() where item.rep <= cap {
            let jitter = 0.88 + 0.34 * hash2(di * 97 + i * 13, 41 + di * 7)
            let price = clamp(((item.price * jitter) * 20).rounded() / 20, K.itemMin, K.itemMax)
            menu[item.id] = MenuSlot(on: true, price: price)
        }
        menu["burger"] = MenuSlot(on: true, price: menu["burger"]?.price ?? 4.5)
        return menu
    }

    /// A free tile in the district, on the quiet side of the street where it can.
    private func rivalSpot(_ di: Int) -> GridPoint? {
        var best: GridPoint? = nil
        var bestScore = -Double.infinity

        for y in 0..<TownMap.H {
            for x in 0..<TownMap.W {
                guard let tile = map.tile(x, y), tile.district == di else { continue }
                guard tile.shopID == nil, tile.rivalID == nil else { continue }
                guard rivalGroundOK(tile.kind) else { continue }
                guard !map.spawns.contains(where: { $0.x == x && $0.y == y }) else { continue }
                guard !blocksShopDoor(x, y) else { continue }

                let door = rivalDoor(GridPoint(x: x, y: y))
                guard door.dx != 0 || door.dy != 0 else { continue }

                let open = tile.kind == .plot || tile.kind == .grass || tile.kind == .park
                let score = (open ? 10.0 : 0.0) + hash2(x * 17 + di * 53, y * 29 + di * 71)
                if score > bestScore {
                    bestScore = score
                    best = GridPoint(x: x, y: y)
                }
            }
        }
        return best
    }

    private func rivalGroundOK(_ kind: TileKind) -> Bool {
        switch kind {
        case .plot, .grass, .park, .plaza, .pave, .sand: return true
        default: return false
        }
    }

    /// A step out of the outlet, on a tile people can walk to.
    private func rivalDoor(_ p: GridPoint) -> Dir {
        for d in [(0, 1), (1, 0), (-1, 0), (0, -1)]
        where map.walkable(p.x + d.0, p.y + d.1) && isUnlocked(p.x + d.0, p.y + d.1) {
            return Dir(dx: d.0, dy: d.1)
        }
        return Dir(dx: 0, dy: 0)
    }

    /// Never take the last way in to a shop that is already built.
    private func blocksShopDoor(_ x: Int, _ y: Int) -> Bool {
        for d in [(0, 1), (1, 0), (-1, 0), (0, -1)] {
            let nx = x + d.0, ny = y + d.1
            guard let tile = map.tile(nx, ny), tile.kind == .plot, tile.shopID != nil else { continue }
            let others = [(0, 1), (1, 0), (-1, 0), (0, -1)].filter { o in
                !(nx + o.0 == x && ny + o.1 == y) && map.walkable(nx + o.0, ny + o.1)
            }
            if others.isEmpty { return true }
        }
        return false
    }

    private func rivalTicket(_ rival: RivalShop) -> Double {
        let items = rivalItems(rival)
        let mains = items.filter { $0.cat == .main }
        let sides = items.filter { $0.cat == .side }
        let drinks = items.filter { $0.cat == .drink }

        var total = 0.0
        if let m = pick(mains) { total += rivalPrice(rival, m.id) }
        if !sides.isEmpty, Double.random(in: 0..<1) < K.sideChance, let s = pick(sides) {
            total += rivalPrice(rival, s.id)
        }
        if !drinks.isEmpty, Double.random(in: 0..<1) < K.drinkChance, let d = pick(drinks) {
            total += rivalPrice(rival, d.id)
        }
        return total
    }

    // MARK: - Customers

    private func openSpawns() -> [SpawnPoint] {
        map.spawns.filter { isUnlocked($0.x, $0.y) }
    }

    private func spawnCustomer() {
        guard customers.count < K.maxCustomers else { return }
        guard let sp = openSpawns().randomElement() else { return }

        let id = nextCustomerID
        nextCustomerID += 1
        var w = Customer(id: id,
                         x: Double(sp.x) + 0.5 + Double.random(in: -0.1...0.1),
                         y: Double(sp.y) + 0.5 + Double.random(in: -0.1...0.1),
                         shopID: 0,
                         speed: K.customerSpeed * Double.random(in: 0.85...1.2),
                         shirt: Int.random(in: 0..<12),
                         skin: Int.random(in: 0..<7),
                         hair: Int.random(in: 0..<7),
                         phase: Double.random(in: 0...(2 * .pi)))

        switch chooseTarget(x: w.x, y: w.y) {
        case .shop(let shop):
            let door = doorTile(shop)
            if let path = findPath(from: GridPoint(x: Int(w.x), y: Int(w.y)),
                                   to: GridPoint(x: door.x, y: door.y)), !path.isEmpty {
                w.shopID = shop.id
                w.path = path
                customers.append(w)
                return
            }
        case .rival(let rival):
            let door = GridPoint(x: rival.x + rival.doorDX, y: rival.y + rival.doorDY)
            if let path = findPath(from: GridPoint(x: Int(w.x), y: Int(w.y)), to: door), !path.isEmpty {
                w.rivalID = rival.id
                w.path = path
                customers.append(w)
                return
            }
        case nil:
            break
        }

        // Nobody to serve them: they take a stroll.
        if let target = randomStrollTarget(),
           let path = findPath(from: GridPoint(x: Int(w.x), y: Int(w.y)), to: target), !path.isEmpty {
            w.path = path
            customers.append(w)
            return
        }

        // No path at all: they just walk away.
        w.state = .leaving
        w.bubble = .angry
        w.bubbleT = 1.2
        w.deadTimer = 1.0
        customers.append(w)
    }

    private enum CustomerTarget {
        case shop(Shop)
        case rival(RivalShop)
    }

    /// A customer weighs every outlet, the player's and the rival's, by how
    /// appealing it is, how busy the street is and how far they have to walk.
    private func chooseTarget(x: Double, y: Double) -> CustomerTarget? {
        var choices: [(target: CustomerTarget, score: Double)] = []

        for shop in shops {
            guard shop.open else { continue }
            if visit?.shopID == shop.id { continue }
            let dx = Double(shop.x) + 0.5 - x
            let dy = Double(shop.y) + 0.5 - y
            let d = (dx * dx + dy * dy).squareRoot()
            let score = appeal(shop) * trafficAt(shop.x, shop.y) / (1 + d * 0.11)
            choices.append((.shop(shop), score))
        }

        for rival in rivals {
            let dx = Double(rival.x) + 0.5 - x
            let dy = Double(rival.y) + 0.5 - y
            let d = (dx * dx + dy * dy).squareRoot()
            let score = rivalAppeal(rival) * trafficAt(rival.x, rival.y) / (1 + d * 0.11)
            choices.append((.rival(rival), score))
        }

        guard let best = choices.map({ $0.score }).max(),
              best > 0.25 + Double.random(in: 0...0.45) else { return nil }

        // Appeal is a weight, not a switch: a crowd still splits between two
        // good outlets, and the dearer one keeps the smaller share.
        let weights = choices.map { $0.score * $0.score }
        let total = weights.reduce(0.0, +)
        guard total > 0 else { return choices.randomElement()?.target }

        var roll = Double.random(in: 0..<total)
        for (i, weight) in weights.enumerated() {
            roll -= weight
            if roll <= 0 { return choices[i].target }
        }
        return choices.last?.target
    }

    private func randomStrollTarget() -> GridPoint? {
        var candidates: [GridPoint] = []
        for y in 0..<TownMap.H {
            for x in 0..<TownMap.W where map.walkable(x, y) && isUnlocked(x, y) && hash2(x * 13 + 7, y * 29 + 3) > 0.78 {
                candidates.append(GridPoint(x: x, y: y))
            }
        }
        return candidates.randomElement()
    }

    func doorTile(_ shop: Shop) -> GridPoint {
        GridPoint(x: shop.x + shop.doorDX, y: shop.y + shop.doorDY)
    }

    func queuePos(_ shop: Shop, _ i: Int) -> CGPoint {
        let tx = -shop.doorDY
        let ty = shop.doorDX
        let bx = Double(shop.x) + 0.5 + Double(shop.doorDX) * 0.52
        let by = Double(shop.y) + 0.5 + Double(shop.doorDY) * 0.52
        return CGPoint(x: bx + Double(tx) * 0.32 * Double(i),
                       y: by + Double(ty) * 0.32 * Double(i))
    }

    func findPath(from a: GridPoint, to b: GridPoint) -> [CGPoint]? {
        let sx = a.x, sy = a.y, gx = b.x, gy = b.y
        guard map.inside(sx, sy), map.inside(gx, gy) else { return nil }
        guard map.walkable(sx, sy), map.walkable(gx, gy) else { return nil }
        if sx == gx && sy == gy {
            return [CGPoint(x: Double(gx) + 0.5, y: Double(gy) + 0.5)]
        }

        let total = TownMap.W * TownMap.H
        var prev = [Int](repeating: -1, count: total)
        let start = sy * TownMap.W + sx
        let goal = gy * TownMap.W + gx
        var queue = [Int]()
        queue.reserveCapacity(400)
        queue.append(start)
        prev[start] = -2

        let dx = [1, -1, 0, 0]
        let dy = [0, 0, 1, -1]
        var head = 0
        var found = false

        while head < queue.count {
            let cur = queue[head]
            head += 1
            if cur == goal {
                found = true
                break
            }
            let cx = cur % TownMap.W
            let cy = cur / TownMap.W
            for n in 0..<4 {
                let nx = cx + dx[n]
                let ny = cy + dy[n]
                guard nx >= 0, ny >= 0, nx < TownMap.W, ny < TownMap.H else { continue }
                let ni = ny * TownMap.W + nx
                if prev[ni] != -1 { continue }
                if !map.walkable(nx, ny) { continue }
                if !isUnlocked(nx, ny) { continue }
                prev[ni] = cur
                queue.append(ni)
            }
        }

        guard found else { return nil }

        var path: [CGPoint] = []
        var cur = goal
        while cur >= 0 {
            let cx = cur % TownMap.W
            let cy = cur / TownMap.W
            path.append(CGPoint(x: Double(cx) + 0.5, y: Double(cy) + 0.5))
            cur = prev[cur]
        }
        path.reverse()
        if !path.isEmpty { path.removeFirst() }
        return path
    }

    private func updateCustomers(_ dt: Double) {
        spawnTimer -= dt
        if spawnTimer <= 0 {
            let hour = clock / 60
            let busy = hour > 6.5 && hour < 23.5
            var base = busy ? 1.55 : 3.0
            if hour >= 12 && hour < 14 { base *= 0.72 }
            if hour >= 18 && hour < 20.5 { base *= 0.68 }
            if day % 7 >= 5 { base *= 0.85 }

            let growth = 1 + 0.16 * Double(max(0, shops.count - 1)) + 0.12 * Double(max(0, unlocked.count - 1))
            base /= growth
            if power.traffic > 0 { base /= 1.7 }

            spawnTimer = base * (1 + Double.random(in: 0...0.5))
            spawnCustomer()
        }

        for i in customers.indices { stepCustomer(i, dt) }
        positionQueues(dt)
        customers.removeAll { $0.dead }
    }

    private func stepCustomer(_ i: Int, _ dt: Double) {
        if customers[i].bubbleT > 0 {
            customers[i].bubbleT -= dt
            if customers[i].bubbleT <= 0 { customers[i].bubble = nil }
        }

        if customers[i].deadTimer > 0 {
            customers[i].deadTimer -= dt
            if customers[i].deadTimer <= 0 { customers[i].dead = true }
            return
        }

        if customers[i].state == .queue {
            customers[i].moving = false
            return
        }

        if customers[i].state == .leaving {
            if advanceAlongPath(i, dt) { customers[i].deadTimer = 0.4 }
            return
        }

        if customers[i].path.isEmpty || customers[i].pi >= customers[i].path.count {
            arrive(i)
            return
        }
        if advanceAlongPath(i, dt) { arrive(i) }
    }

    @discardableResult
    private func advanceAlongPath(_ i: Int, _ dt: Double) -> Bool {
        if customers[i].path.isEmpty || customers[i].pi >= customers[i].path.count {
            customers[i].moving = false
            return true
        }

        var remaining = customers[i].speed * dt
        while remaining > 0 && customers[i].pi < customers[i].path.count {
            let p = customers[i].path[customers[i].pi]
            let dx = p.x - customers[i].x
            let dy = p.y - customers[i].y
            let d = (dx * dx + dy * dy).squareRoot()
            if d < 0.0001 {
                customers[i].pi += 1
                continue
            }
            if d <= remaining {
                customers[i].x = p.x
                customers[i].y = p.y
                customers[i].pi += 1
                remaining -= d
            } else {
                customers[i].x += dx / d * remaining
                customers[i].y += dy / d * remaining
                remaining = 0
            }
        }
        customers[i].moving = true
        return customers[i].pi >= customers[i].path.count
    }

    private func arrive(_ i: Int) {
        let w = customers[i]

        if let rivalID = w.rivalID {
            serveAtRival(i, rivalID)
            return
        }

        if w.shopID == 0 {
            customers[i].strolls += 1
            if customers[i].strolls >= 3 {
                releaseCustomer(i, happy: true)
                return
            }
            if let target = randomStrollTarget(),
               let path = findPath(from: GridPoint(x: Int(customers[i].x), y: Int(customers[i].y)), to: target),
               !path.isEmpty {
                customers[i].path = path
                customers[i].pi = 0
                return
            }
            releaseCustomer(i, happy: true)
            return
        }

        guard let si = shopIndex(w.shopID) else {
            releaseCustomer(i, happy: false)
            return
        }
        let shop = shops[si]

        guard shop.open else {
            releaseCustomer(i, happy: false)
            return
        }

        if shop.queue.count >= maxQueue(shop) {
            stats.walkoffs += 1
            addRep(-repLoss())
            addMessage("full!", x: Double(shop.x) + 0.5, y: Double(shop.y) - 0.25)
            sfx("error")
            releaseCustomer(i, happy: false)
            return
        }

        customers[i].state = .queue
        customers[i].waitT = 0
        customers[i].x = Double(shop.x) + 0.5
        customers[i].y = Double(shop.y) + 0.5
        shops[si].queue.append(customers[i].id)
        sfx("tap")
    }

    /// A customer who chose the other chain buys there and walks home.
    private func serveAtRival(_ i: Int, _ rivalID: Int) {
        guard let ri = rivals.firstIndex(where: { $0.id == rivalID }) else {
            releaseCustomer(i, happy: false)
            return
        }
        rivals[ri].takings += rivalTicket(rivals[ri])
        rivals[ri].served += 1
        releaseCustomer(i, happy: true)
    }

    private func releaseCustomer(_ i: Int, happy: Bool) {
        customers[i].state = .leaving
        customers[i].beingServed = false
        customers[i].bubble = happy ? .happy : .angry
        customers[i].bubbleT = 1.6
        sfx(happy ? "happy" : "error")

        var sx = Int(customers[i].x.rounded(.down))
        var sy = Int(customers[i].y.rounded(.down))

        if let si = shopIndex(customers[i].shopID) {
            sx = shops[si].x + shops[si].doorDX
            sy = shops[si].y + shops[si].doorDY
        } else if !map.walkable(sx, sy) {
            for d in [(0, 1), (1, 0), (-1, 0), (0, -1)] where map.walkable(sx + d.0, sy + d.1) {
                sx += d.0
                sy += d.1
                break
            }
        }

        if let sp = nearestSpawn(sx, sy),
           let path = findPath(from: GridPoint(x: sx, y: sy), to: GridPoint(x: sp.x, y: sp.y)),
           !path.isEmpty {
            customers[i].path = path
            customers[i].pi = 0
        } else {
            customers[i].path = []
            customers[i].deadTimer = 1.0
        }
    }

    private func nearestSpawn(_ x: Int, _ y: Int) -> SpawnPoint? {
        var best: SpawnPoint? = nil
        var bestD = Double.infinity
        for sp in map.spawns where isUnlocked(sp.x, sp.y) {
            let dx = Double(sp.x - x), dy = Double(sp.y - y)
            let d = (dx * dx + dy * dy).squareRoot()
            if d < bestD {
                bestD = d
                best = sp
            }
        }
        return best
    }

    private func positionQueues(_ dt: Double) {
        let k = 1 - exp(-14 * dt)
        for si in shops.indices {
            let shop = shops[si]
            for (j, cid) in shop.queue.enumerated() {
                guard let ci = customerIndex(cid) else { continue }
                let p = queuePos(shop, j)
                customers[ci].x += (p.x - customers[ci].x) * k
                customers[ci].y += (p.y - customers[ci].y) * k
                customers[ci].moving = false
                customers[ci].waitT += dt
                customers[ci].beingServed = j == 0 && shop.service?.customerID == cid
            }
        }
    }

    // MARK: - Serving

    private func updateShops(_ dt: Double) {
        for id in shops.map({ $0.id }) {
            guard let si = shopIndex(id) else { continue }
            if visit?.shopID == id { continue }

            if !shops[si].open {
                let queued = shops[si].queue
                shops[si].queue = []
                shops[si].service = nil
                for cid in queued {
                    if let ci = customerIndex(cid) { releaseCustomer(ci, happy: false) }
                }
                continue
            }

            if shops[si].manager { runManager(si, dt) }

            let staffed = canServe(shops[si])
            var kept: [Int] = []
            for cid in shops[si].queue {
                guard let ci = customerIndex(cid) else { continue }
                let limit: Double = staffed ? 45 : 12
                if customers[ci].waitT > limit {
                    stats.walkoffs += 1
                    addRep(-repLoss())
                    sfx("error")
                    releaseCustomer(ci, happy: false)
                } else {
                    kept.append(cid)
                }
            }
            shops[si].queue = kept

            if let service = shops[si].service, !kept.contains(service.customerID) {
                shops[si].service = nil
            }

            guard staffed else {
                shops[si].service = nil
                continue
            }

            if shops[si].service != nil {
                shops[si].service!.t += dt
                if shops[si].service!.t >= shops[si].service!.total {
                    complete(shopID: id)
                }
            } else if !kept.isEmpty {
                shops[si].service = ServiceJob(customerID: kept[0], t: 0, total: prepTime(shops[si]))
            }
        }
    }

    private func complete(shopID: Int) {
        guard let si = shopIndex(shopID) else { return }
        shops[si].service = nil
        guard !shops[si].queue.isEmpty else { return }
        let cid = shops[si].queue.removeFirst()
        guard let ci = customerIndex(cid) else { return }

        let shop = shops[si]
        let order = makeSale(shop)
        var take = order.ticket - order.cost
        if power.tips > 0 { take += order.ticket * 0.6 }

        // A regular pays a little over the board and tips on top.
        var regularBonus = 0.0
        let isRegular = customers[ci].regularID != nil
        if let rid = customers[ci].regularID, let rix = regularIndex(rid) {
            regularBonus = ((order.ticket * K.regularPay + order.ticket * K.regularTip + 0.5) * 100).rounded() / 100
            regulars[rix].visits += 1
            regulars[rix].lastPrice = menuPrice(shop, regulars[rix].itemID)
            regulars[rix].nextDay = day + 2 + Int.random(in: 0..<2)
        }

        cash += take + regularBonus
        stats.revenue += order.ticket + regularBonus
        shops[si].takings += order.ticket + regularBonus
        shops[si].takingsToday += order.ticket + regularBonus
        todayTakings += order.ticket + regularBonus
        shops[si].served += 1
        shops[si].servedToday += 1
        stats.served += 1

        addRep(repGain())
        // Winning a customer back from the other chain with better prices
        // counts for more than a sale in a district it has left alone.
        if let rival = rivalNear(shop), appeal(shop) > rivalAppeal(rival) {
            addRep(repGain() * 0.8)
        }
        sfx("cash")
        effects.append(Effect(id: nextEffectID,
                               kind: .cash,
                               x: Double(shop.x) + 0.5 + Double(shop.doorDX) * 0.4,
                               y: Double(shop.y) + 0.5 + Double(shop.doorDY) * 0.4,
                               text: "+" + Fmt.money(order.ticket + regularBonus)))
        nextEffectID += 1

        if !isRegular { maybeNewRegular(shop, order.items) }
        releaseCustomer(ci, happy: true)
        syncDistricts(announce: true)
        checkTutorial()
        save()
    }

    // MARK: - Effects, toasts, tutorial

    private func tickEffects(_ dt: Double) {
        guard !effects.isEmpty else { return }
        for i in effects.indices { effects[i].t += dt }
        effects.removeAll { $0.t >= $0.life }
    }

    private func tickToasts(_ dt: Double) {
        guard !toasts.isEmpty else { return }
        for i in toasts.indices { toasts[i].life -= dt }
        toasts.removeAll { $0.life <= 0 }
    }

    func toast(_ text: String, kind: ToastKind = .info) {
        toasts.append(Toast(id: nextToastID, text: text, kind: kind))
        nextToastID += 1
        if toasts.count > 3 { toasts.removeFirst() }
    }

    private func addMessage(_ text: String, x: Double, y: Double) {
        effects.append(Effect(id: nextEffectID, kind: .msg, x: x, y: y, text: text, life: 1.1))
        nextEffectID += 1
    }

    func checkTutorial() {
        guard !tutorialDismissed else { return }
        if tutorialStep == 0 && shops.count >= 1 {
            tutorialStep = 1
            save()
        } else if tutorialStep == 1 && panelOpened
                    && shops.contains(where: {
                        $0.dayCooks + $0.nightCooks > 0 && $0.dayCashiers + $0.nightCashiers > 0
                    }) {
            tutorialStep = 2
            save()
        } else if tutorialStep == 2 && stats.served >= 1 {
            tutorialStep = 3
            save()
        }
    }

    var tutorialText: String {
        switch min(3, tutorialStep) {
        case 0: return "Tap a glowing empty plot near your corner to build. Start with a Burger Stand — the Diner comes at reputation 32."
        case 1: return "Your stand is built. Open its panel, hire a cook and a cashier, then set the burger near $4.50."
        case 2: return "Customers walk in from the road, queue at the counter and pay one at a time. Wait for the first sale."
        default: return "Serving people raises your reputation, and reputation opens new districts and bigger outlets."
        }
    }

    func dismissTutorial() {
        tutorialDismissed = true
        closePanels()
        save()
    }

    func sfx(_ key: String) {
        guard !muted else { return }
        sound.play(key)
    }

    // MARK: - Lookups

    func shopIndex(_ id: Int) -> Int? {
        shops.firstIndex { $0.id == id }
    }

    func customerIndex(_ id: Int) -> Int? {
        customers.firstIndex { $0.id == id }
    }

    var selectedShop: Shop? {
        guard let id = selectedShopID else { return nil }
        return shops.first { $0.id == id }
    }

    func shopAt(_ x: Int, _ y: Int) -> Shop? {
        guard let tile = map.tile(x, y), let id = tile.shopID else { return nil }
        return shops.first { $0.id == id }
    }

    // MARK: - Actions

    func setSpeed(_ n: Int) {
        speed = [0, 1, 2, 4].contains(n) ? n : 1
        sfx("tap")
    }

    func toggleMute() {
        muted.toggle()
        sound.muted = muted
        if !muted { sfx("tap") }
        save()
    }

    func selectShop(_ id: Int) {
        guard shops.contains(where: { $0.id == id }) else { return }
        selectedShopID = id
        buildTarget = nil
        panelOpened = true
        // The panel opens on the shift that is on duty now.
        cookDayShift = dayShift
        cashierDayShift = dayShift
        sfx("tap")
        checkTutorial()
    }

    func openBuild(at p: GridPoint) {
        guard let tile = map.tile(p.x, p.y), tile.kind == .plot,
              tile.shopID == nil, tile.rivalID == nil else { return }
        guard isUnlocked(p.x, p.y) else {
            toast("\(districtName(p.x, p.y)) is still locked.", kind: .bad)
            sfx("error")
            return
        }
        buildTarget = p
        selectedShopID = nil
        focus(p)
        sfx("tap")
    }

    func closePanels() {
        if visit != nil {
            exitVisit()
            return
        }
        buildTarget = nil
        selectedShopID = nil
    }

    func build(_ typeID: String) {
        guard let target = buildTarget else { return }
        let def = outletDef(typeID)

        guard rep >= def.rep else {
            toast("\(def.name) needs reputation \(Int(def.rep)).", kind: .bad)
            sfx("error")
            return
        }
        guard cash >= def.cost else {
            toast("Not enough cash — serve a few more customers.", kind: .bad)
            sfx("error")
            return
        }
        guard let tile = map.tile(target.x, target.y), tile.kind == .plot,
              tile.shopID == nil, tile.rivalID == nil else {
            buildTarget = nil
            return
        }

        cash -= def.cost
        let id = nextShopID
        nextShopID += 1

        let door = findDoor(target.x, target.y)
        var shop = Shop(id: id, type: typeID, x: target.x, y: target.y, doorDX: door.dx, doorDY: door.dy)
        shop.menu = defaultMenu()
        shop.rent = rentAt(target.x, target.y, typeID)
        shops.append(shop)
        map.tiles[TownMap.index(target.x, target.y)].shopID = id

        effects.append(Effect(id: nextEffectID, kind: .ring,
                               x: Double(target.x) + 0.5, y: Double(target.y) + 0.5,
                               text: "", life: 0.65))
        nextEffectID += 1

        sfx("plate")
        Haptic.medium()
        buildTarget = nil
        selectShop(id)
        checkTutorial()
        save()
    }

    func setStaffShift(_ role: String, day: Bool) {
        if role == "cook" { cookDayShift = day } else { cashierDayShift = day }
        sfx("tap")
    }

    func hire(_ role: String, day: Bool) {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        let isCook = role == "cook"
        let cap = outletDef(shops[si].type).staffMax
        let count = isCook ? (day ? shops[si].dayCooks : shops[si].nightCooks)
                           : (day ? shops[si].dayCashiers : shops[si].nightCashiers)

        guard count < cap else {
            toast("That is as many \(role)s as the \(day ? "day" : "night") shift takes.", kind: .bad)
            sfx("error")
            return
        }
        let cost = isCook ? K.cookCost : K.cashierCost
        guard cash >= cost else {
            toast("Not enough cash for a \(role).", kind: .bad)
            sfx("error")
            return
        }

        cash -= cost
        if isCook {
            if day { shops[si].dayCooks += 1 } else { shops[si].nightCooks += 1 }
        } else {
            if day { shops[si].dayCashiers += 1 } else { shops[si].nightCashiers += 1 }
        }
        sfx("tap")
        Haptic.light()
        checkTutorial()
        save()
    }

    func fire(_ role: String, day: Bool) {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        if role == "cook" {
            guard day ? shops[si].dayCooks > 0 : shops[si].nightCooks > 0 else { return }
            if day { shops[si].dayCooks -= 1 } else { shops[si].nightCooks -= 1 }
        } else {
            guard day ? shops[si].dayCashiers > 0 : shops[si].nightCashiers > 0 else { return }
            if day { shops[si].dayCashiers -= 1 } else { shops[si].nightCashiers -= 1 }
        }
        sfx("tap")
        save()
    }

    // MARK: - The shop manager

    /// The manager keeps the shift that is on staffed with one cook and one
    /// cashier, and steers the burger to a price the queue stays busy at.
    private func runManager(_ si: Int, _ dt: Double) {
        shops[si].managerT += dt
        let day = dayShift
        let shift = day ? "day" : "night"
        var hired: [String] = []

        if onDutyCooks(shops[si]) == 0 {
            if day { shops[si].dayCooks += 1 } else { shops[si].nightCooks += 1 }
            hired.append("a \(shift) cook")
        }
        if onDutyCashiers(shops[si]) == 0 {
            if day { shops[si].dayCashiers += 1 } else { shops[si].nightCashiers += 1 }
            hired.append("a \(shift) cashier")
        }

        var priceNote: String? = nil
        if shops[si].managerT >= K.managerEvery {
            shops[si].managerT = 0

            let cap = max(1, maxQueue(shops[si]))
            let fill = Double(shops[si].queue.count) / Double(cap)
            let price = menuPrice(shops[si], "burger")

            if fill > K.managerFull && price < K.managerMax {
                let next = min(K.managerMax, ((price + K.itemStep) * 100).rounded() / 100)
                shops[si].menu["burger"] = MenuSlot(on: true, price: next)
                priceNote = "raised the burger to \(Fmt.money(next)) — the queue was nearly full"
            } else if fill < K.managerEmpty && price > K.managerMin {
                let next = max(K.managerMin, ((price - K.itemStep) * 100).rounded() / 100)
                shops[si].menu["burger"] = MenuSlot(on: true, price: next)
                priceNote = "cut the burger to \(Fmt.money(next)) — the queue was nearly empty"
            }
        }

        var parts: [String] = []
        if !hired.isEmpty { parts.append("hired " + hired.joined(separator: " and ")) }
        if let priceNote { parts.append(priceNote) }
        if !parts.isEmpty { shops[si].managerNote = parts.joined(separator: "; ") }
    }

    func hireManager() {
        guard let sid = selectedShopID, let si = shopIndex(sid), !shops[si].manager else { return }
        shops[si].manager = true
        shops[si].managerT = 0
        shops[si].managerNote = "took over the counter"
        toast("A manager takes the \(outletDef(shops[si].type).name) in hand for \(Fmt.money0(K.managerWage)) a night.", kind: .good)
        sfx("cash")
        Haptic.light()
        save()
    }

    func dismissManager() {
        guard let sid = selectedShopID, let si = shopIndex(sid), shops[si].manager else { return }
        shops[si].manager = false
        shops[si].managerT = 0
        shops[si].managerNote = ""
        toast("The manager hands back the keys.", kind: .info)
        sfx("tap")
        save()
    }

    func upgradeGrill() {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        let level = shops[si].grill
        guard level < K.grillCosts.count else {
            toast("The grill is already as fast as it gets.", kind: .info)
            return
        }
        let cost = K.grillCosts[level]
        guard cash >= cost else {
            toast("Not enough cash for the faster grill.", kind: .bad)
            sfx("error")
            return
        }
        cash -= cost
        shops[si].grill += 1
        sfx("plate")
        Haptic.light()
        save()
    }

    func buyPower(_ kind: String) {
        guard let def = K.powers.first(where: { $0.id == kind }) else { return }
        let running = power.value(kind)
        if running > 0 {
            toast("\(def.name) is running for another \(Int(running.rounded(.up)))s.", kind: .info)
            return
        }
        guard cash >= def.cost else {
            toast("Not enough cash for \(def.name.lowercased()).", kind: .bad)
            sfx("error")
            return
        }
        cash -= def.cost
        power.set(kind, def.dur)
        toast("\(def.name) — \(Int(def.dur)) seconds.", kind: .good)
        sfx("cash")
        save()
    }

    func toggleOpen() {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        shops[si].open.toggle()
        if !shops[si].open { shops[si].service = nil }
        sfx("tap")
        save()
    }

    // MARK: - Delivery scooters

    func scooterSlots(_ shop: Shop) -> Int {
        guard shop.scooter else { return 0 }
        return outletDef(shop.type).seats >= K.scooterSeats ? 2 : 1
    }

    func ridersFor(_ shopID: Int) -> [Rider] {
        riders.filter { $0.shopID == shopID }
    }

    func riderNumber(_ rider: Rider) -> Int {
        (ridersFor(rider.shopID).firstIndex { $0.id == rider.id } ?? 0) + 1
    }

    func buyScooter() {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        guard !shops[si].scooter else { return }

        guard cash >= K.scooterCost else {
            toast("Not enough cash for a delivery scooter.", kind: .bad)
            sfx("error")
            return
        }

        cash -= K.scooterCost
        shops[si].scooter = true
        addRiders(for: sid)
        toast("A scooter is parked at the \(outletDef(shops[si].type).name).", kind: .good)
        sfx("plate")
        Haptic.light()
        save()
    }

    func sendRider() {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        guard shops[si].scooter else { return }
        guard let ri = riders.firstIndex(where: { $0.shopID == sid && $0.state == .idle }) else {
            toast("Every rider is already out on a run.", kind: .info)
            return
        }
        guard let route = deliveryRoute(shops[si]) else {
            toast("The rider cannot find a road from this door.", kind: .bad)
            sfx("error")
            return
        }

        let shop = shops[si]
        let order = makeSale(shop)
        let tip = ((order.ticket * K.deliveryTip + 0.4) * 100).rounded() / 100
        let start = queuePos(shop, 0)
        let ride = (Double(route.out.count) + Double(route.home.count)) / K.riderSpeed

        riders[ri].state = .out
        riders[ri].path = route.out
        riders[ri].returnPath = route.home
        riders[ri].pi = 0
        riders[ri].x = Double(start.x)
        riders[ri].y = Double(start.y)
        riders[ri].speed = K.riderSpeed
        riders[ri].timer = ride + K.deliveryDwell
        riders[ri].deliveryT = K.deliveryDwell
        riders[ri].ticket = order.ticket
        riders[ri].tip = tip
        riders[ri].phase = 0

        sfx("tap")
        save()
    }

    private func addRiders(for shopID: Int) {
        guard let si = shopIndex(shopID) else { return }
        let slots = scooterSlots(shops[si])
        let have = ridersFor(shopID).count
        guard have < slots else { return }

        let base = queuePos(shops[si], 0)
        for _ in have..<slots {
            riders.append(Rider(id: nextRiderID, shopID: shopID,
                                x: Double(base.x), y: Double(base.y),
                                phase: Double.random(in: 0...(2 * .pi))))
            nextRiderID += 1
        }
    }

    /// The roads a rider takes from the shop door out of town, and back.
    private func deliveryRoute(_ shop: Shop) -> (out: [CGPoint], home: [CGPoint])? {
        let door = doorTile(shop)
        guard map.inside(door.x, door.y) else { return nil }

        let dist = roadDistances(from: door)
        guard dist[TownMap.index(door.x, door.y)] >= 0 else { return nil }

        var edge: GridPoint? = nil
        var edgeD = Int.max
        var farRoad: GridPoint? = nil
        var farD = 0

        for y in 0..<TownMap.H {
            for x in 0..<TownMap.W {
                guard let tile = map.tile(x, y), tile.kind == .road else { continue }
                let d = dist[TownMap.index(x, y)]
                guard d > 0 else { continue }
                if d > farD {
                    farD = d
                    farRoad = GridPoint(x: x, y: y)
                }
                let border = x == 0 || y == 0 || x == TownMap.W - 1 || y == TownMap.H - 1
                if border && d < edgeD {
                    edgeD = d
                    edge = GridPoint(x: x, y: y)
                }
            }
        }

        // An outlet whose streets never reach the edge still sends its rider out
        // of the neighbourhood, to the far end of its own roads.
        guard let target = edge ?? farRoad else { return nil }
        guard let go = findPath(from: door, to: target), !go.isEmpty,
              let home = findPath(from: target, to: door), !home.isEmpty else { return nil }
        return (go, home)
    }

    private func roadDistances(from a: GridPoint) -> [Int] {
        var dist = [Int](repeating: -1, count: TownMap.W * TownMap.H)
        guard map.inside(a.x, a.y), map.walkable(a.x, a.y) else { return dist }

        let start = TownMap.index(a.x, a.y)
        dist[start] = 0
        var queue = [Int]()
        queue.reserveCapacity(400)
        queue.append(start)
        var head = 0

        while head < queue.count {
            let cur = queue[head]
            head += 1
            let cx = cur % TownMap.W
            let cy = cur / TownMap.W
            for d in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = cx + d.0, ny = cy + d.1
                guard map.inside(nx, ny), map.walkable(nx, ny), isUnlocked(nx, ny) else { continue }
                let ni = TownMap.index(nx, ny)
                if dist[ni] >= 0 { continue }
                dist[ni] = dist[cur] + 1
                queue.append(ni)
            }
        }
        return dist
    }

    private func tickRiders(_ dt: Double) {
        for i in riders.indices where riders[i].state != .idle {
            riders[i].timer = max(0, riders[i].timer - dt)
            riders[i].phase += dt

            switch riders[i].state {
            case .out:
                if advanceRider(i, dt) { riders[i].state = .delivering }
            case .delivering:
                riders[i].deliveryT = max(0, riders[i].deliveryT - dt)
                if riders[i].deliveryT <= 0 { beginReturn(i) }
            case .back:
                if advanceRider(i, dt) { finishRider(i) }
            case .idle:
                break
            }
        }
    }

    private func advanceRider(_ i: Int, _ dt: Double) -> Bool {
        if riders[i].path.isEmpty || riders[i].pi >= riders[i].path.count {
            return true
        }

        var remaining = riders[i].speed * dt
        while remaining > 0 && riders[i].pi < riders[i].path.count {
            let p = riders[i].path[riders[i].pi]
            let dx = p.x - riders[i].x
            let dy = p.y - riders[i].y
            let d = (dx * dx + dy * dy).squareRoot()
            if abs(dx) > 0.01 { riders[i].facing = dx > 0 ? 1 : -1 }
            if d < 0.0001 {
                riders[i].pi += 1
                continue
            }
            if d <= remaining {
                riders[i].x = p.x
                riders[i].y = p.y
                riders[i].pi += 1
                remaining -= d
            } else {
                riders[i].x += dx / d * remaining
                riders[i].y += dy / d * remaining
                remaining = 0
            }
        }
        return riders[i].pi >= riders[i].path.count
    }

    private func beginReturn(_ i: Int) {
        riders[i].state = .back
        riders[i].path = riders[i].returnPath
        riders[i].returnPath = []
        riders[i].pi = 0
        riders[i].speed = K.riderSpeed
        riders[i].deliveryT = 0
    }

    private func finishRider(_ i: Int) {
        let paid = riders[i].ticket + riders[i].tip
        let sid = riders[i].shopID

        riders[i].state = .idle
        riders[i].path = []
        riders[i].returnPath = []
        riders[i].pi = 0
        riders[i].speed = 1
        riders[i].timer = 0
        riders[i].deliveryT = 0
        riders[i].ticket = 0
        riders[i].tip = 0
        riders[i].facing = 1

        guard let si = shopIndex(sid) else { return }
        let base = queuePos(shops[si], 0)
        riders[i].x = Double(base.x)
        riders[i].y = Double(base.y)

        cash += paid
        shops[si].takings += paid
        shops[si].takingsToday += paid
        todayTakings += paid
        shops[si].served += 1
        shops[si].servedToday += 1
        stats.served += 1

        effects.append(Effect(id: nextEffectID, kind: .cash,
                               x: Double(shops[si].x) + 0.5 + Double(shops[si].doorDX) * 0.4,
                               y: Double(shops[si].y) + 0.5 + Double(shops[si].doorDY) * 0.4,
                               text: "+" + Fmt.money(paid)))
        nextEffectID += 1
        sfx("cash")
        save()
    }

    // MARK: - Regulars

    func regularsFor(_ shopID: Int) -> [Regular] {
        regulars.filter { $0.shopID == shopID }
    }

    func regularIndex(_ id: Int) -> Int? {
        regulars.firstIndex { $0.id == id }
    }

    func regularMood(_ regular: Regular) -> RegularMood {
        if day > regular.nextDay { return .missed }
        if day == regular.nextDay { return .due }
        return .happy
    }

    /// A few days later a regular comes back, unless their favourite has been
    /// taken off the board or gone up too far since their last visit.
    private func tickRegulars(_ dt: Double) {
        guard !regulars.isEmpty else { return }
        regularCheck -= dt
        guard regularCheck <= 0 else { return }
        regularCheck = 0.8

        for i in regulars.indices.reversed() {
            let regular = regulars[i]
            guard day >= regular.nextDay, regular.lastDay != day else { continue }
            guard let si = shopIndex(regular.shopID), shops[si].open else { continue }

            let shop = shops[si]
            let itemName = menuDef(regular.itemID)?.name.lowercased() ?? "favourite"
            guard itemsOn(shop).contains(where: { $0.id == regular.itemID }) else {
                stopRegular(i, "the \(itemName) came off the board")
                continue
            }

            let price = menuPrice(shop, regular.itemID)
            guard price <= regular.lastPrice * (1 + K.regularTolerance) + 0.01 else {
                stopRegular(i, "the \(itemName) went up to \(Fmt.money(price))")
                continue
            }

            regulars[i].lastDay = day
            sendRegular(i)
        }
    }

    private func sendRegular(_ i: Int) {
        guard let si = shopIndex(regulars[i].shopID) else { return }
        guard let sp = openSpawns().randomElement() else { return }

        let id = nextCustomerID
        nextCustomerID += 1
        var w = Customer(id: id,
                         x: Double(sp.x) + 0.5 + Double.random(in: -0.1...0.1),
                         y: Double(sp.y) + 0.5 + Double.random(in: -0.1...0.1),
                         shopID: shops[si].id,
                         speed: K.customerSpeed * Double.random(in: 0.85...1.2),
                         shirt: Int.random(in: 0..<12),
                         skin: Int.random(in: 0..<7),
                         hair: Int.random(in: 0..<7),
                         phase: Double.random(in: 0...(2 * .pi)))
        w.regularID = regulars[i].id

        let door = doorTile(shops[si])
        guard let path = findPath(from: GridPoint(x: sp.x, y: sp.y), to: door), !path.isEmpty else { return }
        w.path = path
        customers.append(w)
    }

    private func stopRegular(_ i: Int, _ reason: String) {
        let name = regulars[i].name
        regulars.remove(at: i)
        toast("\(name) stopped coming — \(reason).", kind: .bad)
        sfx("error")
        save()
    }

    private func maybeNewRegular(_ shop: Shop, _ order: [MenuDef]) {
        guard regularsFor(shop.id).count < K.maxRegulars else { return }
        guard Double.random(in: 0..<1) < K.regularChance else { return }

        let taken = Set(regularsFor(shop.id).map(\.name))
        let names = regularNames.filter { !taken.contains($0) }
        guard let name = names.randomElement() else { return }
        guard let item = order.randomElement() ?? itemsOn(shop).randomElement() else { return }

        regulars.append(Regular(id: nextRegularID, shopID: shop.id, name: name,
                                 itemID: item.id,
                                 nextDay: day + 2 + Int.random(in: 0..<2),
                                 lastPrice: menuPrice(shop, item.id)))
        nextRegularID += 1
        toast("\(name) is a regular now — the \(item.name.lowercased()) keeps them coming back.", kind: .good)
        save()
    }

    private func findDoor(_ x: Int, _ y: Int) -> Dir {
        for d in [(0, 1), (1, 0), (-1, 0), (0, -1)] where map.walkable(x + d.0, y + d.1) && isUnlocked(x + d.0, y + d.1) {
            return Dir(dx: d.0, dy: d.1)
        }
        return Dir(dx: 0, dy: 1)
    }

    // MARK: - Visit (behind the counter)

    func startVisit() {
        guard let sid = selectedShopID, let si = shopIndex(sid) else { return }
        guard shops[si].open else {
            toast("Open the shop before you step behind the counter.", kind: .bad)
            sfx("error")
            return
        }
        visit = VisitState(shopID: sid)
        selectedShopID = nil
        buildTarget = nil
        sfx("tap")
        save()
    }

    func exitVisit() {
        visit = nil
        sfx("tap")
        save()
    }

    func tickVisit(_ dt: Double) {
        guard var v = visit else { return }

        for i in v.patties.indices {
            v.patties[i].cookT += dt
            if v.patties[i].cookT >= 1.4 { v.patties[i].ready = true }
            if v.patties[i].ready { v.patties[i].readyT += dt }
        }
        if v.patties.contains(where: { $0.ready && $0.readyT > 6.5 }) {
            v.patties.removeAll { $0.ready && $0.readyT > 6.5 }
            v.flash = "burnt!"
            v.flashT = 1.2
            sfx("error")
        }

        for i in v.guests.indices { v.guests[i].patience -= dt }
        if v.guests.contains(where: { $0.patience <= 0 }) {
            v.guests.removeAll { $0.patience <= 0 }
            v.combo = 0
            v.flash = "left…"
            v.flashT = 1.2
        }

        if v.guests.count < 3 {
            v.spawnTimer -= dt
            if v.spawnTimer <= 0 {
                v.spawnTimer = Double.random(in: 2.2...3.8)
                v.guests.append(Guest(id: v.nextID,
                                       patience: 12,
                                       shirt: Int.random(in: 0..<12),
                                       skin: Int.random(in: 0..<7),
                                       hair: Int.random(in: 0..<7)))
                v.nextID += 1
            }
        } else {
            v.spawnTimer = max(v.spawnTimer, 0.6)
        }

        if v.flashT > 0 { v.flashT -= dt }
        if v.shake > 0 { v.shake = max(0, v.shake - dt * 3) }
        visit = v
    }

    func tapGrill() {
        guard var v = visit else { return }
        guard v.patties.count < 3 else {
            sfx("error")
            return
        }
        v.patties.append(Patty(id: v.nextID))
        v.nextID += 1
        v.flash = "sizzle"
        v.flashT = 0.5
        sfx("tap")
        Haptic.light()
        visit = v
    }

    func serveVisitGuest(_ guestID: Int) {
        guard var v = visit else { return }
        guard let gi = v.guests.firstIndex(where: { $0.id == guestID }) else { return }
        guard let pi = v.patties.firstIndex(where: { $0.ready }) else {
            v.shake = 1
            v.flash = "nothing ready"
            v.flashT = 1.0
            sfx("error")
            visit = v
            return
        }

        v.patties.remove(at: pi)
        v.guests.remove(at: gi)
        v.combo += 1
        v.best = max(v.best, v.combo)
        v.served += 1

        guard let si = shopIndex(v.shopID) else {
            visit = v
            return
        }
        let shop = shops[si]
        let price = menuPrice(shop, "burger")
        let cost = menuDef("burger")?.cost ?? 1.2
        let tip = min(6.0, 1.0 + Double(v.combo) * 0.55)

        cash += price + tip - cost
        shops[si].takings += price + tip
        shops[si].takingsToday += price + tip
        todayTakings += price + tip
        shops[si].served += 1
        shops[si].servedToday += 1
        stats.served += 1
        addRep(repGain() * 1.2)
        syncDistricts(announce: true)

        v.flash = "+" + Fmt.money(price + tip)
        v.flashT = 1.1
        sfx("cash")
        Haptic.light()
        visit = v
        checkTutorial()
        save()
    }

    // MARK: - Camera

    func baseTile(_ size: CGSize) -> CGFloat {
        guard size.width > 1, size.height > 1 else { return 9 }
        return max(3, min(size.width, size.height) / 41)
    }

    func tileSize(_ size: CGSize) -> CGFloat {
        baseTile(size) * CGFloat(cam.zoom)
    }

    func screenPoint(_ x: Double, _ y: Double, _ size: CGSize) -> CGPoint {
        let ts = tileSize(size)
        return CGPoint(x: size.width / 2 + CGFloat(x - cam.x) * ts,
                       y: size.height / 2 + CGFloat(y - cam.y) * ts)
    }

    func worldPoint(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        let ts = tileSize(size)
        guard ts > 0 else { return CGPoint(x: 20, y: 20) }
        return CGPoint(x: cam.x + Double((p.x - size.width / 2) / ts),
                       y: cam.y + Double((p.y - size.height / 2) / ts))
    }

    func clampedCamera(_ c: Camera, _ size: CGSize) -> Camera {
        guard size.width > 1, size.height > 1 else { return c }
        var out = c
        out.zoom = clamp(c.zoom, 0.9, 4.5)

        let ts = baseTile(size) * CGFloat(out.zoom)
        let margin: Double = out.zoom > 1.5 ? 6 : 0
        let halfW = Double(size.width / 2 / ts)
        let halfH = Double(size.height / 2 / ts)

        if halfW * 2 < 40 + margin * 2 {
            out.x = clamp(out.x, halfW - 1 - margin, 40 - halfW + 1 + margin)
        } else {
            out.x = 20
        }
        if halfH * 2 < 40 + margin * 2 {
            out.y = clamp(out.y, halfH - 1 - margin, 40 - halfH + 1 + margin)
        } else {
            out.y = 20
        }
        return out
    }

    func clampCam(_ size: CGSize) {
        cam = clampedCamera(cam, size)
    }

    private func updateCamera(_ dt: Double) {
        guard let goal = camGoal else { return }
        let k = 1 - exp(-9 * dt)
        cam.x += (goal.x - cam.x) * k
        cam.y += (goal.y - cam.y) * k
        cam.zoom += (goal.zoom - cam.zoom) * k
        if abs(goal.x - cam.x) < 0.02 && abs(goal.y - cam.y) < 0.02 && abs(goal.zoom - cam.zoom) < 0.02 {
            cam = goal
            camGoal = nil
        }
    }

    /// Bring a plot into view, a little above the bottom, so its card can float above it.
    func focus(_ p: GridPoint) {
        guard viewSize.width > 10 else { return }
        var c = cam
        c.zoom = max(cam.zoom, 3.0)
        let ts = baseTile(viewSize) * CGFloat(c.zoom)
        c.x = Double(p.x) + 0.5
        c.y = Double(p.y) + 0.5 + Double((viewSize.height / 2 - viewSize.height * 0.62) / ts)
        camGoal = clampedCamera(c, viewSize)
    }

    func fitTown() {
        var c = Camera()
        c.zoom = 1
        camGoal = c
        sfx("tap")
    }

    private func setZoom(_ zoom: Double, around anchor: CGPoint, at onScreen: CGPoint, _ size: CGSize) {
        var c = cam
        c.zoom = clamp(zoom, 0.9, 4.5)
        let ts = baseTile(size) * CGFloat(c.zoom)
        c.x = Double(anchor.x) - Double((onScreen.x - size.width / 2) / ts)
        c.y = Double(anchor.y) - Double((onScreen.y - size.height / 2) / ts)
        cam = clampedCamera(c, size)
        camGoal = nil
    }

    func magnify(_ magnification: Double, startZoom: Double, anchor: CGPoint, at p: CGPoint, _ size: CGSize) {
        setZoom(startZoom * magnification, around: anchor, at: p, size)
    }

    func doubleTap(_ point: CGPoint, _ size: CGSize) {
        if cam.zoom < 1.6 {
            var c = cam
            let anchor = worldPoint(point, size)
            c.zoom = 3.0
            let ts = baseTile(size) * CGFloat(c.zoom)
            c.x = Double(anchor.x) - Double((point.x - size.width / 2) / ts)
            c.y = Double(anchor.y) - Double((point.y - size.height / 2) / ts)
            camGoal = clampedCamera(c, size)
        } else {
            var c = Camera()
            c.zoom = 1
            camGoal = c
        }
    }

    // MARK: - Taps

    func tap(_ point: CGPoint, _ size: CGSize) {
        let w = worldPoint(point, size)
        let x = Int(w.x.rounded(.down))
        let y = Int(w.y.rounded(.down))

        guard map.inside(x, y) else {
            closePanels()
            return
        }

        if let shop = shopAt(x, y) {
            selectShop(shop.id)
            return
        }

        if let tile = map.tile(x, y), let rivalID = tile.rivalID,
           let rival = rivals.first(where: { $0.id == rivalID }) {
            let price = Fmt.money(rivalPrice(rival, "burger"))
            toast("\(rivalChainName) \(outletDef(rival.type).name) · burger \(price) · pull \(Fmt.one(rivalAppeal(rival))).",
                  kind: .info)
            sfx("tap")
            return
        }

        if let tile = map.tile(x, y), tile.kind == .plot, tile.shopID == nil {
            if isUnlocked(x, y) {
                openBuild(at: GridPoint(x: x, y: y))
            } else {
                let d = districtIndex(x, y)
                if d >= 0 {
                    toast("\(districtDefs[d].name) needs reputation \(Int(districtDefs[d].rep)).", kind: .bad)
                }
                sfx("error")
            }
            return
        }

        if selectedShopID != nil || buildTarget != nil {
            closePanels()
            sfx("tap")
        }
    }

    // MARK: - New game

    func newGame() {
        UserDefaults.standard.removeObject(forKey: Self.saveKey)
        map = TownMap.create()
        shops = []
        rivals = []
        customers = []
        regulars = []
        riders = []
        effects = []
        toasts = []
        cash = K.startCash
        rep = K.startRep
        day = 1
        clock = K.startClock
        todayTakings = 0
        stats = Stats()
        power = Powers()
        speed = 1
        tutorialStep = 0
        tutorialDismissed = false
        panelOpened = false
        cookDayShift = true
        cashierDayShift = true
        unlocked = [0]
        rivalTried = []
        nextShopID = 1
        nextCustomerID = 1
        nextRegularID = 1
        nextRiderID = 1
        nextRivalID = 1
        nextEffectID = 1
        selectedShopID = nil
        buildTarget = nil
        visit = nil
        dayReport = nil
        showNewGame = false
        spawnTimer = 0.8
        cam = Camera()
        camGoal = nil
        ensureRivals()
        toast("A fresh start — one stand, one town.", kind: .good)
        sfx("plate")
        save()
    }

    // MARK: - Saving

    func save() {
        let data = SaveGame(
            v: 1,
            cash: cash,
            rep: rep,
            day: day,
            clock: clock,
            speed: speed,
            muted: muted,
            tutorialStep: tutorialStep,
            tutorialDismissed: tutorialDismissed,
            served: stats.served,
            walkoffs: stats.walkoffs,
            revenue: stats.revenue,
            nextShopID: nextShopID,
            todayTakings: todayTakings,
            districts: unlocked.sorted().map { districtDefs[$0].id },
            shops: shops.map { s in
                SaveShop(id: s.id, type: s.type, x: s.x, y: s.y, open: s.open,
                         takings: s.takings, takingsToday: s.takingsToday,
                         served: s.served, servedToday: s.servedToday,
                         cooks: s.dayCooks + s.nightCooks,
                         cashiers: s.dayCashiers + s.nightCashiers, grill: s.grill,
                         menu: s.menu, scooter: s.scooter,
                         dayCooks: s.dayCooks, nightCooks: s.nightCooks,
                         dayCashiers: s.dayCashiers, nightCashiers: s.nightCashiers,
                         manager: s.manager, managerNote: s.managerNote)
            },
            regulars: regulars.map { r in
                SaveRegular(id: r.id, shopID: r.shopID, name: r.name,
                            item: r.itemID, nextDay: r.nextDay,
                            lastPrice: r.lastPrice, visits: r.visits)
            }
        )
        guard let encoded = try? JSONEncoder().encode(data) else { return }
        UserDefaults.standard.set(encoded, forKey: Self.saveKey)
    }

    private static func readSave() -> SaveGame? {
        guard let data = UserDefaults.standard.data(forKey: saveKey) else { return nil }
        return try? JSONDecoder().decode(SaveGame.self, from: data)
    }

    private func apply(_ save: SaveGame) {
        cash = save.cash.isFinite ? save.cash : K.startCash
        rep = clamp(save.rep, 0, 100)
        day = max(1, save.day)
        clock = save.clock > 0 ? save.clock : K.startClock
        speed = [0, 1, 2, 4].contains(save.speed) ? save.speed : 1
        muted = save.muted
        tutorialStep = clamp(save.tutorialStep, 0, K.tutorialSteps - 1)
        tutorialDismissed = save.tutorialDismissed
        stats = Stats(served: save.served, walkoffs: save.walkoffs, revenue: save.revenue)
        nextShopID = max(1, save.nextShopID)
        todayTakings = save.todayTakings
        unlocked = [0]

        for id in save.districts {
            if let i = districtDefs.firstIndex(where: { $0.id == id }) { unlocked.insert(i) }
        }
        // Open what reputation has earned, but never write a save before the
        // shops are back on the map.
        _ = unlockEarnedDistricts()

        for s in save.shops { restoreShop(s) }

        regulars = []
        for r in save.regulars ?? [] {
            guard shops.contains(where: { $0.id == r.shopID }), menuDef(r.item) != nil else { continue }
            regulars.append(Regular(id: r.id, shopID: r.shopID, name: r.name,
                                    itemID: r.item, nextDay: max(day + 1, r.nextDay),
                                    lastPrice: r.lastPrice, visits: max(1, r.visits)))
            nextRegularID = max(nextRegularID, r.id + 1)
        }

        // The rival chain is derived from the districts that are open, so it is
        // placed again after the player's outlets are back on the map.
        ensureRivals()
        sound.muted = muted
    }

    private func restoreShop(_ s: SaveShop) {
        guard map.inside(s.x, s.y) else { return }
        let i = TownMap.index(s.x, s.y)
        guard map.tiles[i].kind == .plot, map.tiles[i].shopID == nil, isUnlocked(s.x, s.y) else { return }

        let typeID = outletDefs.contains(where: { $0.id == s.type }) ? s.type : "stand"
        let def = outletDef(typeID)
        let door = findDoor(s.x, s.y)

        var shop = Shop(id: s.id, type: typeID, x: s.x, y: s.y, doorDX: door.dx, doorDY: door.dy)
        shop.open = s.open
        shop.takings = s.takings
        shop.takingsToday = s.takingsToday
        shop.served = s.served
        shop.servedToday = s.servedToday
        // A save from before the shifts keeps its staff on the day shift.
        shop.dayCooks = min(def.staffMax, max(0, s.dayCooks ?? s.cooks))
        shop.nightCooks = min(def.staffMax, max(0, s.nightCooks ?? 0))
        shop.dayCashiers = min(def.staffMax, max(0, s.dayCashiers ?? s.cashiers))
        shop.nightCashiers = min(def.staffMax, max(0, s.nightCashiers ?? 0))
        shop.grill = min(K.grillCosts.count, max(0, s.grill))
        shop.rent = rentAt(s.x, s.y, typeID)
        shop.menu = restoreMenu(s.menu)
        shop.scooter = s.scooter ?? false
        shop.manager = s.manager ?? false
        shop.managerNote = s.managerNote ?? ""

        shops.append(shop)
        map.tiles[i].shopID = s.id
        nextShopID = max(nextShopID, s.id + 1)
        if shop.scooter { addRiders(for: s.id) }
    }

    private func restoreMenu(_ saved: [String: MenuSlot]?) -> [String: MenuSlot] {
        var menu = defaultMenu()
        guard let saved else { return menu }
        for d in menuDefs {
            guard let slot = saved[d.id] else { continue }
            menu[d.id] = MenuSlot(on: d.id == "burger" ? true : slot.on,
                                    price: clamp(slot.price, K.itemMin, K.itemMax))
        }
        return menu
    }
}



/// One chain per launch, so the views can hold it without SwiftUI's state.
let gameModel = Tycoon()

#if canImport(UIKit)
let appResignPublisher = NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
#elseif canImport(AppKit)
let appResignPublisher = NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
#endif

// MARK: - Procedural sound

final class Sound {
    var muted = false

    private var ready = false
    #if canImport(UIKit)
    private var players: [String: AVAudioPlayer] = [:]
    #elseif canImport(AppKit)
    private var players: [String: NSSound] = [:]
    #endif

    func prepare() {
        guard !ready else { return }
        ready = true

        #if canImport(UIKit)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        #endif

        let tones: [(String, [Float])] = [
            ("tap", Self.tapTone()),
            ("plate", Self.plateTone()),
            ("cash", Self.cashTone()),
            ("happy", Self.happyTone()),
            ("error", Self.errorTone())
        ]

        for (name, samples) in tones {
            let data = Self.wav(samples)
            #if canImport(UIKit)
            if let player = try? AVAudioPlayer(data: data) {
                player.prepareToPlay()
                players[name] = player
            }
            #elseif canImport(AppKit)
            if let sound = NSSound(data: data) {
                players[name] = sound
            }
            #endif
        }
    }

    func play(_ key: String) {
        guard !muted, ready else { return }
        #if canImport(UIKit)
        if let player = players[key] {
            player.currentTime = 0
            player.play()
        }
        #elseif canImport(AppKit)
        if let sound = players[key] {
            if sound.isPlaying { sound.stop() }
            sound.play()
        }
        #endif
    }

    // MARK: A handful of tiny synthesised tones

    private static let rate = 44_100.0

    private static func tone(_ seconds: Double, _ body: (Double) -> Double) -> [Float] {
        let count = Int(seconds * rate)
        var samples = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / rate
            samples[i] = Float(clamp(body(t), -1.0, 1.0))
        }
        return samples
    }

    private static func tapTone() -> [Float] {
        tone(0.06) { t in sin(t * 2 * .pi * 1150) * exp(-t * 55) * 0.20 }
    }

    private static func plateTone() -> [Float] {
        tone(0.12) { t in
            (sin(t * 2 * .pi * 620) * 0.18 + sin(t * 31_337 * 0.5) * 0.10 + sin(t * 2 * .pi * 240) * 0.12) * exp(-t * 28)
        }
    }

    private static func cashTone() -> [Float] {
        tone(0.24) { t in
            let f = t < 0.09 ? 880.0 : 1320.0
            let env = exp(-t * 12) * (t < 0.004 ? t / 0.004 : 1)
            return (sin(t * 2 * .pi * f) * 0.16 + sin(t * 2 * .pi * f * 1.5) * 0.06) * env
        }
    }

    private static func happyTone() -> [Float] {
        tone(0.26) { t in
            let f: Double = t < 0.08 ? 660 : (t < 0.16 ? 880 : 1100)
            let env = exp(-t * 8) * (t < 0.004 ? t / 0.004 : 1)
            return sin(t * 2 * .pi * f) * 0.16 * env
        }
    }

    private static func errorTone() -> [Float] {
        tone(0.20) { t in
            let f = 220 - 70 * (t / 0.20)
            return (sin(t * 2 * .pi * f) * 0.14 + sin(t * 2 * .pi * f * 0.5) * 0.06) * exp(-t * 9)
        }
    }

    private static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        let channels: UInt16 = 1
        let bits: UInt16 = 16
        let sampleRate: UInt32 = 44_100
        let byteRate = sampleRate * UInt32(channels) * UInt32(bits / 8)
        let blockAlign = channels * (bits / 8)
        let dataSize = UInt32(samples.count * 2)

        func add(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        func add32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func add16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        add("RIFF"); add32(36 + dataSize); add("WAVE")
        add("fmt "); add32(16); add16(1); add16(channels); add32(sampleRate)
        add32(byteRate); add16(blockAlign); add16(bits)
        add("data"); add32(dataSize)
        for sample in samples {
            add16(UInt16(bitPattern: Int16(clamp(sample, -1, 1) * 32_767)))
        }
        return data
    }
}

// MARK: - Palette

enum Palette {
    static let appBg = Color(hex: 0xF7E9CD)
    static let cream = Color(hex: 0xFCEFD6)
    static let panel = Color(hex: 0xFFFDF7)
    static let ink = Color(hex: 0x43301F)
    static let inkSoft = Color(hex: 0x9A8267)
    static let mustard = Color(hex: 0xF5B71B)
    static let mustardDeep = Color(hex: 0xE3A30C)
    static let ketchup = Color(hex: 0xD2352A)
    static let line = Color(hex: 0xF2E5CF)
    static let green = Color(hex: 0x5FA860)
    static let shadow = Color(hex: 0x7A542A).opacity(0.18)
}

struct PanelCard: ViewModifier {
    var radius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(Palette.panel, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Palette.line, lineWidth: 1))
            .shadow(color: Palette.shadow, radius: 9, x: 0, y: 3)
    }
}

extension View {
    func panelCard(_ radius: CGFloat = 16) -> some View {
        modifier(PanelCard(radius: radius))
    }
}

// MARK: - Content

struct ContentView: View {
    private let model = gameModel

    var body: some View {
        ZStack {
            Palette.appBg.ignoresSafeArea()
            TownMapView(model: model)
                .ignoresSafeArea()

            HUDView(model: model)

            if let target = model.buildTarget {
                GeometryReader { geo in
                    BuildCardLayer(model: model, target: target, size: geo.size)
                }
            }

            if let shop = model.selectedShop {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ShopSheet(model: model, shop: shop)
                            .frame(maxHeight: min(520, geo.size.height * 0.64))
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            if let report = model.dayReport {
                DayReportCard(model: model, report: report)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }

            if model.visit != nil {
                VisitView(model: model)
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.selectedShopID)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.buildTarget)
        .animation(.spring(response: 0.4, dampingFraction: 0.86), value: model.visit != nil)
        .onAppear {
            model.boot()
            model.clampCam(model.viewSize)
        }
        .onReceive(appResignPublisher) { _ in
            model.save()
        }
        .onDisappear {
            model.save()
        }
        .alert("Start a new chain?",
               isPresented: Binding(get: { model.showNewGame }, set: { model.showNewGame = $0 })) {
            Button("Start over", role: .destructive) { model.newGame() }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text("Every outlet, every unlocked district and the whole ledger will be cleared.")
        }
    }
}

// MARK: - HUD

struct HUDView: View {
    let model: Tycoon

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                cashCard
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 6) {
                    timePill
                    controls
                }
            }
            repCard
            if !model.tutorialDismissed {
                TutorialCard(model: model)
            }
            toastStack
            Spacer(minLength: 0)
            bottomHint
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private var cashCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CASH")
                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(Palette.inkSoft)
            Text(Fmt.money0(model.cash))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 3) {
                Text("today")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
                Text(Fmt.money(model.todayTakings))
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.mustardDeep)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(minWidth: 126, alignment: .leading)
        .panelCard(14)
    }

    private var timePill: some View {
        HStack(spacing: 5) {
            Image(systemName: model.clock >= 20 * 60 || model.clock < 6 * 60 ? "moon.stars.fill" : "sun.max.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.mustardDeep)
            Text("Day \(model.day)")
                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)
            Text("·")
                .foregroundStyle(Palette.inkSoft)
            Text(Fmt.clock(model.clock))
                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .panelCard(11)
    }

    private var controls: some View {
        HStack(spacing: 2) {
            ForEach([0, 1, 2, 4], id: \.self) { s in
                Button {
                    model.setSpeed(s)
                } label: {
                    Group {
                        if s == 0 {
                            Image(systemName: "pause.fill").font(.system(size: 9, weight: .heavy))
                        } else {
                            Text("\(s)×").font(.system(size: 11, weight: .heavy, design: .rounded))
                        }
                    }
                    .frame(width: 26, height: 24)
                    .foregroundStyle(model.speed == s ? Palette.panel : Palette.ink)
                    .background(model.speed == s ? Palette.ink : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Rectangle()
                .fill(Palette.line)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 1)

            Button {
                model.toggleMute()
            } label: {
                Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)

            Button {
                model.showNewGame = true
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(3)
        .panelCard(11)
    }

    private var repCard: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Text("REPUTATION")
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(Palette.inkSoft)
                Text("\(Int(model.rep)) · \(model.repLabel)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 4)
                if let next = model.nextDistrict {
                    Text("Next · \(next.def.name) at \(Int(next.def.rep))")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(1)
                } else {
                    Text("Every district open")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.line)
                    Capsule()
                        .fill(Palette.mustard)
                        .frame(width: max(6, geo.size.width * CGFloat(model.rep / 100)))
                    ForEach(districtDefs.filter { $0.rep > 0 }, id: \.id) { d in
                        Rectangle()
                            .fill(Palette.inkSoft.opacity(0.35))
                            .frame(width: 1, height: 7)
                            .offset(x: geo.size.width * CGFloat(d.rep / 100))
                    }
                }
            }
            .frame(height: 7)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .panelCard(13)
    }

    @ViewBuilder
    private var toastStack: some View {
        VStack(spacing: 4) {
            ForEach(model.toasts) { toast in
                HStack(spacing: 6) {
                    Circle()
                        .fill(toast.kind == .good ? Palette.green : (toast.kind == .bad ? Palette.ketchup : Palette.mustard))
                        .frame(width: 6, height: 6)
                    Text(toast.text)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Palette.panel, in: Capsule())
                .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
                .shadow(color: Palette.shadow, radius: 5, x: 0, y: 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var bottomHint: some View {
        HStack(spacing: 8) {
            if model.selectedShopID == nil && model.buildTarget == nil {
                HStack(spacing: 6) {
                    Image(systemName: "hand.draw.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.mustardDeep)
                    Text("Drag to pan · pinch or double-tap to zoom · tap a glowing plot to build")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .panelCard(12)
            }
            Spacer(minLength: 0)
            Button {
                model.fitTown()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 34, height: 30)
                    .panelCard(11)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Tutorial

struct TutorialCard: View {
    let model: Tycoon

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("!")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Palette.mustard, in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text("TUTORIAL")
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(Palette.inkSoft)
                Text(model.tutorialText)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { i in
                        Capsule()
                            .fill(i <= model.tutorialStep ? Palette.mustard : Palette.line)
                            .frame(width: i == model.tutorialStep ? 14 : 6, height: 4)
                    }
                }
            }

            Spacer(minLength: 0)

            Button {
                model.dismissTutorial()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
        }
        .padding(9)
        .panelCard(14)
    }
}

// MARK: - Build menu (floats above the plot)

struct BuildCardLayer: View {
    let model: Tycoon
    let target: GridPoint
    let size: CGSize

    var body: some View {
        let p = model.screenPoint(Double(target.x) + 0.5, Double(target.y) + 0.5, size)
        let w = min(308, size.width - 18)
        let h: CGFloat = 300
        let x = clamp(p.x, 9 + w / 2, size.width - 9 - w / 2)
        let y = clamp(p.y - h / 2 - 30, 10 + h / 2, size.height - 10 - h / 2)

        BuildCard(model: model, target: target)
            .frame(width: w, height: h)
            .position(x: x, y: y)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}

struct BuildCard: View {
    let model: Tycoon
    let target: GridPoint

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("BUILD")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .tracking(1.3)
                        .foregroundStyle(Palette.inkSoft)
                    Text(model.districtName(target.x, target.y))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(Palette.ink)
                }
                Spacer(minLength: 0)
                Button {
                    model.closePanels()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.inkSoft)
                        .frame(width: 24, height: 24)
                        .background(Palette.cream, in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            ForEach(outletDefs) { type in
                outletRow(type)
            }

            Spacer(minLength: 0)
        }
        .panelCard(18)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    private func outletRow(_ type: OutletDef) -> some View {
        let locked = model.rep < type.rep
        let poor = !locked && model.cash < type.cost
        let rent = model.rentAt(target.x, target.y, type.id)

        return Button {
            model.build(type.id)
        } label: {
            HStack(spacing: 7) {
                OutletBadge(type: type.id)
                    .frame(width: 40, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(type.name)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text("\(type.seats) seats · \(type.queueMax) queue · \(Fmt.one(type.prep))s · \(type.staffMax) staff a shift")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("rent \(Fmt.money0(rent))/night")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.money0(type.cost))
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(locked ? Palette.inkSoft : Palette.ink)
                    if locked {
                        HStack(spacing: 2) {
                            Image(systemName: "lock.fill").font(.system(size: 7))
                            Text("rep \(Int(type.rep))").font(.system(size: 8.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(Palette.ketchup)
                    } else if poor {
                        Text("need cash")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.inkSoft)
                    } else {
                        Text("Build")
                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Palette.mustard, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(locked || poor ? Palette.line.opacity(0.35) : Palette.cream.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 6)
        }
        .buttonStyle(.plain)
        .disabled(locked || poor)
    }
}

// MARK: - Regulars card in the shop panel

struct RegularsCard: View {
    let model: Tycoon
    let shop: Shop

    private var regulars: [Regular] { model.regularsFor(shop.id) }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("REGULARS")
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(Palette.inkSoft)
                Spacer(minLength: 0)
                Text("\(regulars.count) of \(K.maxRegulars)")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }

            if regulars.isEmpty {
                Text("Serve the same faces and a few of them will keep coming back.")
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(regulars) { regular in
                    row(regular)
                }
            }
        }
        .padding(9)
        .background(Palette.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func row(_ regular: Regular) -> some View {
        let item = menuDef(regular.itemID)
        let mood = model.regularMood(regular)
        let word: String
        let detail: String
        let colour: Color

        switch mood {
        case .happy:
            let days = regular.nextDay - model.day
            word = "all smiles"
            detail = days <= 1 ? "back tomorrow" : "back in \(days) days"
            colour = Palette.green
        case .due:
            word = "peckish"
            detail = "due today"
            colour = Palette.mustardDeep
        case .missed:
            word = "sulking"
            detail = "missed us"
            colour = Palette.ketchup
        }

        return HStack(spacing: 7) {
            Image(systemName: "star.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Palette.mustardDeep)
                .frame(width: 22, height: 22)
                .background(Palette.mustard.opacity(0.18), in: Circle())

            VStack(alignment: .leading, spacing: 0) {
                Text(regular.name)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                if let item {
                    Text("\(item.name) \(Fmt.money(model.menuPrice(shop, item.id)))")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 0) {
                Text(word)
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(colour)
                Text(detail)
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }
        }
        .padding(.vertical, 1)
    }
}

// MARK: - Staff card in the shop panel

struct StaffCard: View {
    let model: Tycoon
    let shop: Shop

    var body: some View {
        VStack(spacing: 7) {
            sectionTitle("Staff", "\(Fmt.money0(model.staffWages(shop))) a night, both shifts")
            staffRow(title: "Cooks", role: "cook", isDay: model.cookDayShift,
                     day: shop.dayCooks, night: shop.nightCooks,
                     dayWage: K.dayCookWage, nightWage: K.nightCookWage)
            staffRow(title: "Cashiers", role: "cashier", isDay: model.cashierDayShift,
                     day: shop.dayCashiers, night: shop.nightCashiers,
                     dayWage: K.dayCashierWage, nightWage: K.nightCashierWage)
            if !model.canServe(shop) && model.visit == nil {
                Text(staffNote)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ketchup)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .background(Palette.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var staffNote: String {
        let shift = model.dayShift ? "day" : "night"
        var missing: [String] = []
        if model.onDutyCooks(shop) == 0 { missing.append("cook") }
        if model.onDutyCashiers(shop) == 0 { missing.append("cashier") }
        return "No \(missing.joined(separator: " or ")) on the \(shift) shift — the outlet stalls."
    }

    private func staffRow(title: String, role: String, isDay: Bool,
                          day: Int, night: Int,
                          dayWage: Double, nightWage: Double) -> some View {
        let count = isDay ? day : night
        let cap = outletDef(shop.type).staffMax
        let cost = role == "cook" ? K.cookCost : K.cashierCost

        return VStack(spacing: 3) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                shiftPicker(role: role, isDay: isDay)
                roundButton("minus", enabled: count > 0) { model.fire(role, day: isDay) }
                Text("\(count)/\(cap)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 30)
                roundButton("plus", enabled: count < cap) { model.hire(role, day: isDay) }
            }
            Text("hire \(Fmt.money0(cost)) · day \(Fmt.money0(dayWage)) · night \(Fmt.money0(nightWage)) a shift")
                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func shiftPicker(role: String, isDay: Bool) -> some View {
        HStack(spacing: 1) {
            shiftSegment("DAY", role: role, day: true, selected: isDay)
            shiftSegment("NIGHT", role: role, day: false, selected: !isDay)
        }
        .padding(2)
        .background(Palette.line.opacity(0.55), in: Capsule())
    }

    private func shiftSegment(_ label: String, role: String, day: Bool, selected: Bool) -> some View {
        Button {
            model.setStaffShift(role, day: day)
        } label: {
            Text(label)
                .font(.system(size: 7, weight: .heavy, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(selected ? Palette.panel : Palette.inkSoft)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(selected ? Palette.ink : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func roundButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .heavy))
                .foregroundStyle(enabled ? Palette.ink : Palette.inkSoft.opacity(0.4))
                .frame(width: 26, height: 26)
                .background(Palette.line.opacity(enabled ? 0.8 : 0.3), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func sectionTitle(_ title: String, _ detail: String) -> some View {
        HStack(spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(Palette.inkSoft)
            Spacer(minLength: 0)
            Text(detail)
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
        }
    }
}

// MARK: - The manager card in the shop panel

struct ManagerCard: View {
    let model: Tycoon
    let shop: Shop

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("MANAGER")
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(Palette.inkSoft)
                Spacer(minLength: 0)
                Text("\(Fmt.money0(K.managerWage)) a night")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }

            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Palette.line.opacity(0.6))
                    .frame(width: 30, height: 30)
                    .overlay(
                        Image(systemName: "clipboard.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(shop.manager ? "On the floor" : "Take on a manager")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text(shop.manager
                         ? "keeps a cook and a cashier hired and prices the burger"
                         : "keeps a cook and a cashier hired and prices the burger for you")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Button {
                    if shop.manager {
                        model.dismissManager()
                    } else {
                        model.hireManager()
                    }
                } label: {
                    Text(shop.manager ? "Dismiss" : "Hire")
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(shop.manager ? Palette.ink : .white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(shop.manager ? Palette.line : Palette.mustard, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            Text("Pays more than the cook and the cashier they hire.")
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
                .frame(maxWidth: .infinity, alignment: .leading)

            if shop.manager {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Palette.mustardDeep)
                        .padding(.top, 1)
                    Text(shop.managerNote.isEmpty ? "Took over the counter." : shop.managerNote)
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(7)
                .background(Palette.cream.opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
        .padding(9)
        .background(Palette.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

// MARK: - The rival line in the shop panel

struct RivalLine: View {
    let model: Tycoon
    let shop: Shop

    var body: some View {
        if let rival = model.rivalNear(shop) {
            let mine = model.appeal(shop)
            let theirs = model.rivalAppeal(rival)
            let ahead = mine >= theirs

            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(MapPalette.rivalPale)
                    .frame(width: 30, height: 30)
                    .overlay(
                        Image(systemName: "flag.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(MapPalette.rival)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text("\(rivalChainName.uppercased()) · \(outletDef(rival.type).name.uppercased())")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(MapPalette.rival)
                    Text("their burger \(Fmt.money(model.rivalPrice(rival, "burger"))) · yours \(Fmt.money(model.menuPrice(shop, "burger")))")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(ahead
                         ? "You pull \(Fmt.one(mine)) to their \(Fmt.one(theirs)) — the crowd is coming back."
                         : "They pull \(Fmt.one(theirs)) to your \(Fmt.one(mine)) — undercut them to win the crowd back.")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 0) {
                    Text(Fmt.one(theirs))
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(MapPalette.rival)
                    Text("their pull")
                        .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.inkSoft)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(MapPalette.rivalPale, in: Capsule())
            }
            .padding(9)
            .background(MapPalette.rivalPale.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(MapPalette.rivalPale, lineWidth: 1))
        }
    }
}

// MARK: - Shop panel

struct ShopSheet: View {
    let model: Tycoon
    let shop: Shop

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 9) {
                    statsRow
                    RivalLine(model: model, shop: shop)
                    actionsRow
                    StaffCard(model: model, shop: shop)
                    ManagerCard(model: model, shop: shop)
                    RegularsCard(model: model, shop: shop)
                    grillCard
                    scooterCard
                    powersRow
                    menuCard
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
        }
        .background(Palette.panel.opacity(0.99),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .stroke(Palette.line, lineWidth: 1))
        .shadow(color: Palette.shadow, radius: 14, x: 0, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(outletDef(shop.type).name)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Text("\(model.districtName(shop.x, shop.y)) · rent \(Fmt.money0(shop.rent)) a night")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }
            Spacer(minLength: 0)
            Button {
                model.closePanels()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(width: 28, height: 28)
                    .background(Palette.cream, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var statsRow: some View {
        HStack(spacing: 5) {
            statTile("TAKINGS", Fmt.money(shop.takings))
            statTile("SERVED", "\(shop.served)")
            statTile("QUEUE", "\(shop.queue.count)/\(model.maxQueue(shop))")
            statTile("WAGES", Fmt.money0(model.wagesOf(shop)))
        }
    }

    private func statTile(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(Palette.inkSoft)
            Text(value)
                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Palette.cream.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }


    private var actionsRow: some View {
        HStack(spacing: 7) {
            Button {
                model.toggleOpen()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: shop.open ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(shop.open ? "Open" : "Closed")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .foregroundStyle(.white)
                .background(shop.open ? Palette.green : Palette.inkSoft,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                model.startVisit()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "fork.knife")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Visit")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .foregroundStyle(.white)
                .background(Palette.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var grillCard: some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Faster grill")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Text("Level \(shop.grill) of \(K.grillCosts.count) · \(Fmt.one(model.prepTime(shop)))s an order")
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }
            Spacer(minLength: 0)
            if shop.grill < K.grillCosts.count {
                Button {
                    model.upgradeGrill()
                } label: {
                    Text(Fmt.money0(K.grillCosts[shop.grill]))
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Palette.mustard, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(model.cash < K.grillCosts[shop.grill])
                .opacity(model.cash < K.grillCosts[shop.grill] ? 0.5 : 1)
            } else {
                Text("Maxed")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.green)
            }
        }
        .padding(9)
        .background(Palette.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var scooterCard: some View {
        let slots = model.scooterSlots(shop)

        return VStack(spacing: 7) {
            sectionTitle("Delivery", shop.scooter
                         ? "\(slots) rider\(slots == 1 ? "" : "s")"
                         : Fmt.money0(K.scooterCost) + " scooter")

            if shop.scooter {
                ForEach(model.ridersFor(shop.id)) { rider in
                    riderRow(rider)
                }
                Text("A run pays the ticket and a tip. The rider has to come back before the next order.")
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "scooter")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.inkSoft)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Delivery scooter")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.ink)
                        Text("A rider carries an off-map order and rides back")
                            .font(.system(size: 8.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Palette.inkSoft)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Button {
                        model.buyScooter()
                    } label: {
                        Text(Fmt.money0(K.scooterCost))
                            .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Palette.mustard, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.cash < K.scooterCost)
                    .opacity(model.cash < K.scooterCost ? 0.5 : 1)
                }
            }
        }
        .padding(9)
        .background(Palette.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func riderRow(_ rider: Rider) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "scooter")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(rider.state == .idle ? Palette.inkSoft : Palette.mustardDeep)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 0) {
                Text("Rider \(model.riderNumber(rider))")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Text(riderText(rider))
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }

            Spacer(minLength: 0)

            if rider.state == .idle {
                Button {
                    model.sendRider()
                } label: {
                    Text("Send")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Palette.mustard, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(Int(rider.timer.rounded(.up)))s")
                        .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Palette.ink)
                    Text("+" + Fmt.money(rider.ticket + rider.tip))
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.green)
                }
            }
        }
        .padding(.vertical, 1)
    }

    private func riderText(_ rider: Rider) -> String {
        switch rider.state {
        case .idle: return "Ready at the door"
        case .out: return "Riding out with the paper bag"
        case .delivering: return "Handing the order over"
        case .back: return "Riding home"
        }
    }

    private var powersRow: some View {
        HStack(spacing: 6) {
            ForEach(K.powers, id: \.id) { power in
                let running = model.power.value(power.id)
                Button {
                    model.buyPower(power.id)
                } label: {
                    VStack(spacing: 2) {
                        Text(power.name)
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(running > 0 ? "\(Int(running.rounded(.up)))s" : Fmt.money0(power.cost))
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(running > 0 ? Palette.mustardDeep : Palette.inkSoft)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(running > 0 ? Palette.mustard.opacity(0.22) : Palette.cream,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(running > 0 ? Palette.mustard : Palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var menuCard: some View {
        VStack(spacing: 6) {
            sectionTitle("Menu", "avg ticket \(Fmt.money(model.avgTicket(shop)))")

            ForEach(menuDefs) { item in
                menuRow(item)
            }

            Text("Cheap prices pull a crowd; dear ones empty the queue.")
                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(9)
        .background(Palette.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func menuRow(_ item: MenuDef) -> some View {
        let unlocked = model.itemUnlocked(item.id)
        let slot = shop.menu[item.id] ?? MenuSlot(on: item.id == "burger", price: item.price)

        return HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(unlocked ? Palette.ink : Palette.inkSoft)
                    if !unlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(Palette.ketchup)
                        Text("\(Int(item.rep))")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.ketchup)
                    }
                }
                Text("costs \(Fmt.money(item.cost)) · appeal \(Fmt.one(item.appeal))")
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
            }

            Spacer(minLength: 0)

            if unlocked {
                HStack(spacing: 1) {
                    Button {
                        model.adjustPrice(item.id, -K.itemStep)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 22, height: 24)
                    }
                    .buttonStyle(.plain)

                    Text(Fmt.money(slot.price))
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .frame(minWidth: 42)

                    Button {
                        model.adjustPrice(item.id, K.itemStep)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 22, height: 24)
                    }
                    .buttonStyle(.plain)
                }
                .background(Palette.panel, in: Capsule())
                .overlay(Capsule().stroke(Palette.line, lineWidth: 1))

                Button {
                    model.toggleItem(item.id)
                } label: {
                    Capsule()
                        .fill(slot.on ? Palette.mustard : Palette.line)
                        .frame(width: 32, height: 19)
                        .overlay(alignment: slot.on ? .trailing : .leading) {
                            Circle()
                                .fill(.white)
                                .frame(width: 15, height: 15)
                                .padding(2)
                                .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                        }
                }
                .buttonStyle(.plain)
                .disabled(item.id == "burger")
                .opacity(item.id == "burger" ? 0.65 : 1)
            } else {
                Text(Fmt.money(slot.price))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(minWidth: 56)
            }
        }
        .padding(.vertical, 1)
    }

    private func sectionTitle(_ title: String, _ detail: String) -> some View {
        HStack(spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(Palette.inkSoft)
            Spacer(minLength: 0)
            Text(detail)
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
        }
    }
}

// MARK: - Day report

struct DayReportCard: View {
    let model: Tycoon
    let report: DayReport

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.mustardDeep)
                Text("DAY \(report.day) IS DONE")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(Palette.inkSoft)
            }

            Text("The town is hungry again")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.ink)

            VStack(spacing: 3) {
                row("Takings", Fmt.money(report.takings), Palette.green)
                row("Wages", "-" + Fmt.money(report.wages), Palette.ketchup)
                row("Rent", "-" + Fmt.money(report.rent), Palette.ketchup)
                if report.short > 0.5 {
                    row("Short", "-" + Fmt.money(report.short), Palette.ketchup)
                }
                Rectangle()
                    .fill(Palette.line)
                    .frame(height: 1)
                row("In the till", Fmt.money(model.cash), Palette.ink)
            }

            Text("Day \(report.day + 1) · 06:00 · tap to carry on")
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
        }
        .padding(14)
        .frame(maxWidth: 296)
        .panelCard(20)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture { model.dayReport = nil }
        .padding(.horizontal, 20)
    }

    private func row(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.inkSoft)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}



// MARK: - Town colours

enum MapPalette {
    static let water = Color(hex: 0x7FD2DE)
    static let waterDeep = Color(hex: 0x5EBFCD)
    static let foam = Color(hex: 0xC2ECF1)
    static let sand = Color(hex: 0xF3DDB0)
    static let sandDot = Color(hex: 0xE3C792)
    static let prom = Color(hex: 0xEACBA3)
    static let promLine = Color(hex: 0xD3B086)
    static let road = Color(hex: 0x918F9B)
    static let roadDash = Color(hex: 0xF6F2E8)
    static let roadCurb = Color(hex: 0xC6BFB2)
    static let pave = Color(hex: 0xEFE6D6)
    static let paveLine = Color(hex: 0xDCD0BB)
    static let grass = Color(hex: 0x9CCB7B)
    static let grass2 = Color(hex: 0x95C573)
    static let grassTuft = Color(hex: 0x86B968)
    static let park = Color(hex: 0x8AC76D)
    static let tree = Color(hex: 0x5AA356)
    static let treeDark = Color(hex: 0x478C48)
    static let treeLight = Color(hex: 0x7BC172)
    static let plaza = Color(hex: 0xF6E6CB)
    static let plazaAlt = Color(hex: 0xF0DCBD)
    static let plot = Color(hex: 0xFBF1DE)
    static let plotLine = Color(hex: 0xC8B18E)
    static let plotLocked = Color(hex: 0xD8C9B0)
    static let rival = Color(hex: 0x4B6FA8)
    static let rivalDeep = Color(hex: 0x35527F)
    static let rivalPale = Color(hex: 0xE7EEF8)
    static let rivalGlass = Color(hex: 0x9FD3E8)
}

enum Crowd {
    static let shirts: [Color] = [0xE8845F, 0x7FA8E0, 0xE9C94E, 0x8FCF92, 0xD48FC7, 0xF09A4B,
                                  0x6FC5C9, 0xC8A0E0, 0xE6D26F, 0xB7B7C9, 0xD9746A, 0x79B99A].map { Color(hex: $0) }
    static let skins: [Color] = [0xF3C7A0, 0xE2AC82, 0xC68A5E, 0x9A6A45, 0x7A4E33, 0xFAD9B8, 0xD9A97E].map { Color(hex: $0) }
    static let hairs: [Color] = [0x3E2A20, 0x5B3A28, 0x8A5A32, 0xC89A55, 0x2E2A28, 0xA44A2A, 0xD9BE93].map { Color(hex: $0) }

    static func shirt(_ i: Int) -> Color { shirts[max(0, min(shirts.count - 1, i))] }
    static func skin(_ i: Int) -> Color { skins[max(0, min(skins.count - 1, i))] }
    static func hair(_ i: Int) -> Color { hairs[max(0, min(hairs.count - 1, i))] }
}

// MARK: - Town art

enum TownArt {
    static func drawShadow(_ ctx: inout GraphicsContext, _ rect: CGRect, _ opacity: Double = 0.12) {
        ctx.fill(Path(ellipseIn: rect), with: .color(.black.opacity(opacity)))
    }

    static func drawTree(_ ctx: inout GraphicsContext, x cx: Double, y cy: Double) {
        drawShadow(&ctx, CGRect(x: cx - 0.24, y: cy + 0.16, width: 0.48, height: 0.14))
        ctx.fill(Path(roundedRect: CGRect(x: cx - 0.05, y: cy + 0.0, width: 0.10, height: 0.24),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xB98453)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.26, y: cy - 0.30, width: 0.52, height: 0.52)),
                 with: .color(MapPalette.treeDark))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.21, y: cy - 0.35, width: 0.44, height: 0.44)),
                 with: .color(MapPalette.tree))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.12, y: cy - 0.31, width: 0.24, height: 0.24)),
                 with: .color(MapPalette.treeLight))
    }

    static func drawBench(_ ctx: inout GraphicsContext, x cx: Double, y cy: Double) {
        drawShadow(&ctx, CGRect(x: cx - 0.22, y: cy + 0.1, width: 0.44, height: 0.12), 0.1)
        ctx.fill(Path(roundedRect: CGRect(x: cx - 0.24, y: cy - 0.02, width: 0.48, height: 0.09),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xB98453)))
        ctx.fill(Path(roundedRect: CGRect(x: cx - 0.24, y: cy - 0.16, width: 0.48, height: 0.07),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xC99560)))
        ctx.fill(Path(roundedRect: CGRect(x: cx - 0.2, y: cy + 0.06, width: 0.04, height: 0.1),
                      cornerRadius: 0.01), with: .color(Color(hex: 0x8A5F3C)))
        ctx.fill(Path(roundedRect: CGRect(x: cx + 0.16, y: cy + 0.06, width: 0.04, height: 0.1),
                      cornerRadius: 0.01), with: .color(Color(hex: 0x8A5F3C)))
    }

    static func drawLamp(_ ctx: inout GraphicsContext, x cx: Double, y cy: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.2, y: cy + 0.16, width: 0.4, height: 0.1)), with: .color(.black.opacity(0.1)))
        ctx.fill(Path(roundedRect: CGRect(x: cx - 0.02, y: cy - 0.22, width: 0.04, height: 0.44),
                      cornerRadius: 0.02), with: .color(Color(hex: 0x5A4A3C)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.2, y: cy - 0.34, width: 0.4, height: 0.4)),
                 with: .color(Palette.mustard.opacity(0.22)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.08, y: cy - 0.3, width: 0.16, height: 0.16)),
                 with: .color(Palette.mustard))
    }

    static func drawFountain(_ ctx: inout GraphicsContext, x cx: Double, y cy: Double) {
        drawShadow(&ctx, CGRect(x: cx - 0.36, y: cy + 0.2, width: 0.72, height: 0.16))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.36, y: cy - 0.36, width: 0.72, height: 0.72)),
                 with: .color(Color(hex: 0xD9E7E4)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.29, y: cy - 0.29, width: 0.58, height: 0.58)),
                 with: .color(Color(hex: 0xA7D8DF)))
        ctx.fill(Path(roundedRect: CGRect(x: cx - 0.04, y: cy - 0.2, width: 0.08, height: 0.3),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xD9E7E4)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.12, y: cy - 0.32, width: 0.24, height: 0.16)),
                 with: .color(Color(hex: 0xC2ECF1)))
    }

    static func drawPerson(_ ctx: inout GraphicsContext, x: Double, y: Double,
                          shirt: Int, skin: Int, hair: Int, bob: Double = 0, scale: Double = 1) {
        let s = scale
        let feet = y + bob
        drawShadow(&ctx, CGRect(x: x - 0.17 * s, y: y - 0.03 * s, width: 0.34 * s, height: 0.12 * s), 0.13)
        ctx.fill(Path(roundedRect: CGRect(x: x - 0.13 * s, y: feet + 0.02 * s, width: 0.26 * s, height: 0.30 * s),
                      cornerRadius: 0.10 * s), with: .color(Crowd.shirt(shirt)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.10 * s, y: feet - 0.20 * s, width: 0.20 * s, height: 0.20 * s)),
                 with: .color(Crowd.skin(skin)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.105 * s, y: feet - 0.24 * s, width: 0.21 * s, height: 0.13 * s)),
                 with: .color(Crowd.hair(hair)))
    }

    static func drawScooter(_ ctx: inout GraphicsContext, x: Double, y: Double,
                            facing: Double, bag: Bool, bob: Double = 0) {
        let f = facing >= 0 ? 1.0 : -1.0
        let cy = y + bob

        drawShadow(&ctx, CGRect(x: x - 0.23, y: y + 0.13, width: 0.46, height: 0.15), 0.14)

        ctx.drawLayer { layer in
            layer.translateBy(x: x, y: cy)
            layer.scaleBy(x: f, y: 1)

            let tyre = Color(hex: 0x3C3531)

            // The paper bag of the off-map order on the rack behind the seat.
            if bag {
                layer.fill(Path(roundedRect: CGRect(x: -0.31, y: -0.28, width: 0.24, height: 0.06),
                                cornerRadius: 0.02), with: .color(Color(hex: 0xB38D63)))
                layer.fill(Path(roundedRect: CGRect(x: -0.30, y: -0.25, width: 0.22, height: 0.27),
                                cornerRadius: 0.05), with: .color(Color(hex: 0xC9A57B)))
                layer.fill(Path(roundedRect: CGRect(x: -0.24, y: -0.17, width: 0.10, height: 0.14),
                                cornerRadius: 0.02), with: .color(Palette.cream))
            }

            // The wheels and the deck between them.
            layer.fill(Path(roundedRect: CGRect(x: -0.25, y: 0.02, width: 0.13, height: 0.16),
                            cornerRadius: 0.05), with: .color(tyre))
            layer.fill(Path(roundedRect: CGRect(x: 0.14, y: 0.02, width: 0.13, height: 0.16),
                            cornerRadius: 0.05), with: .color(tyre))
            layer.fill(Path(roundedRect: CGRect(x: -0.18, y: 0.04, width: 0.34, height: 0.12),
                            cornerRadius: 0.04), with: .color(Palette.mustard))
            layer.fill(Path(roundedRect: CGRect(x: 0.10, y: -0.11, width: 0.12, height: 0.21),
                            cornerRadius: 0.05), with: .color(Palette.mustardDeep))
            layer.fill(Path(roundedRect: CGRect(x: 0.04, y: -0.15, width: 0.22, height: 0.05),
                            cornerRadius: 0.02), with: .color(Color(hex: 0x4A413A)))

            // The rider, leaning over the bars, and a helmet in the chain's colours.
            layer.fill(Path(roundedRect: CGRect(x: -0.12, y: -0.18, width: 0.24, height: 0.27),
                            cornerRadius: 0.09), with: .color(Palette.ketchup))
            layer.fill(Path(ellipseIn: CGRect(x: -0.09, y: -0.30, width: 0.18, height: 0.18)),
                       with: .color(Crowd.skin(1)))
            layer.fill(Path(ellipseIn: CGRect(x: -0.10, y: -0.33, width: 0.20, height: 0.13)),
                       with: .color(Palette.mustard))
        }
    }

    static func drawRivalKiosk(_ ctx: inout GraphicsContext, type: String, x: Double, y: Double) {
        let strong = outletDef(type).seats >= 9
        let h = strong ? 0.86 : 0.76

        drawShadow(&ctx, CGRect(x: x + 0.10, y: y + h - 0.02, width: 0.80, height: 0.16))

        // A cool plinth, so the other chain reads at a glance.
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.04, y: y + 0.06, width: 0.92, height: 0.90),
                      cornerRadius: 0.16), with: .color(MapPalette.rivalPale))

        let top = y + 0.94 - h
        // The body and its cool glass front.
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.14, y: top + 0.14, width: 0.72, height: h - 0.24),
                      cornerRadius: 0.07), with: .color(Color(hex: 0xF3F7FC)))
        for i in 0..<2 {
            ctx.fill(Path(roundedRect: CGRect(x: x + 0.20 + Double(i) * 0.32, y: top + 0.30,
                                              width: 0.24, height: h - 0.42),
                          cornerRadius: 0.03), with: .color(MapPalette.rivalGlass))
        }
        // The sign band over the door.
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.08, y: top, width: 0.84, height: 0.15),
                      cornerRadius: 0.05), with: .color(MapPalette.rival))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.10, y: top - 0.01, width: 0.80, height: 0.04),
                      cornerRadius: 0.02), with: .color(MapPalette.rivalDeep))

        let door = CGRect(x: x + 0.43, y: y + 0.70, width: 0.14, height: 0.20)
        ctx.fill(Path(roundedRect: door, cornerRadius: 0.03), with: .color(MapPalette.rivalDeep))

        // A cool roundel on the sign, the mark of the chain.
        ctx.fill(Path(ellipseIn: CGRect(x: x + 0.42, y: top + 0.02, width: 0.16, height: 0.13)),
                 with: .color(Color(hex: 0xEAF1FA)))
        ctx.fill(Path(ellipseIn: CGRect(x: x + 0.46, y: top + 0.045, width: 0.08, height: 0.06)),
                 with: .color(MapPalette.rival))
    }

    static func drawBurger(_ ctx: inout GraphicsContext, _ cx: Double, _ cy: Double, _ r: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r * 0.62, width: 2 * r, height: r * 1.15)),
                 with: .color(Color(hex: 0xF0BE4E)))
        ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.95, y: cy + r * 0.06, width: r * 1.9, height: r * 0.3),
                      cornerRadius: r * 0.15), with: .color(Color(hex: 0x7CBA61)))
        ctx.fill(Path(roundedRect: CGRect(x: cx - r * 0.9, y: cy + r * 0.26, width: r * 1.8, height: r * 0.3),
                      cornerRadius: r * 0.12), with: .color(Color(hex: 0x9A5A33)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.95, y: cy + r * 0.36, width: r * 1.9, height: r * 0.45)),
                 with: .color(Color(hex: 0xE9B45A)))
    }

    // MARK: The five outlets

    static func drawShop(_ ctx: inout GraphicsContext, type: String, x: Double, y: Double) {
        switch type {
        case "diner": drawDiner(&ctx, x: x, y: y)
        case "drivethru": drawDriveThru(&ctx, x: x, y: y)
        case "foodcourt": drawFoodCourt(&ctx, x: x, y: y)
        case "flagship": drawFlagship(&ctx, x: x, y: y)
        default: drawStand(&ctx, x: x, y: y)
        }
    }

    static func drawAwning(_ ctx: inout GraphicsContext, x: Double, y: Double, width: Double, height: Double,
                           stripes: Int, a: Color, b: Color) {
        let step = width / Double(stripes)
        for i in 0..<stripes {
            ctx.fill(Path(roundedRect: CGRect(x: x + Double(i) * step, y: y, width: step + 0.004, height: height),
                          cornerRadius: 0.015), with: .color(i % 2 == 0 ? a : b))
        }
    }

    static func drawStand(_ ctx: inout GraphicsContext, x: Double, y: Double) {
        drawShadow(&ctx, CGRect(x: x + 0.12, y: y + 0.74, width: 0.76, height: 0.18))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.17, y: y + 0.40, width: 0.66, height: 0.46),
                      cornerRadius: 0.09), with: .color(Color(hex: 0xFFF4E0)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.24, y: y + 0.55, width: 0.52, height: 0.17),
                      cornerRadius: 0.05), with: .color(Color(hex: 0x8A5A3C)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.22, y: y + 0.70, width: 0.56, height: 0.08),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xF5B71B)))
        drawAwning(&ctx, x: x + 0.10, y: y + 0.24, width: 0.80, height: 0.15,
                   stripes: 5, a: Color(hex: 0xF5B71B), b: Color(hex: 0xFFF6E2))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.08, y: y + 0.20, width: 0.84, height: 0.06),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xD98F00)))
        drawBurger(&ctx, x + 0.5, y + 0.12, 0.085)
    }

    static func drawDiner(_ ctx: inout GraphicsContext, x: Double, y: Double) {
        drawShadow(&ctx, CGRect(x: x + 0.06, y: y + 0.76, width: 0.88, height: 0.18))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.08, y: y + 0.40, width: 0.84, height: 0.46),
                      cornerRadius: 0.08), with: .color(Color(hex: 0xFCF4E6)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.05, y: y + 0.27, width: 0.90, height: 0.18),
                      cornerRadius: 0.06), with: .color(Color(hex: 0x3E9C9A)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.07, y: y + 0.25, width: 0.86, height: 0.05),
                      cornerRadius: 0.02), with: .color(Color(hex: 0x2C7C7A)))
        for i in 0..<3 {
            ctx.fill(Path(roundedRect: CGRect(x: x + 0.15 + Double(i) * 0.24, y: y + 0.51,
                                              width: 0.17, height: 0.16),
                          cornerRadius: 0.03), with: .color(Color(hex: 0xCBE8E6)))
        }
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.43, y: y + 0.68, width: 0.15, height: 0.18),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xF5B71B)))
        ctx.fill(Path(ellipseIn: CGRect(x: x + 0.38, y: y + 0.08, width: 0.24, height: 0.24)),
                 with: .color(Color(hex: 0xFFF6E2)))
        ctx.stroke(Path(ellipseIn: CGRect(x: x + 0.38, y: y + 0.08, width: 0.24, height: 0.24)),
                   with: .color(Color(hex: 0xD2352A)), lineWidth: 0.04)
        drawBurger(&ctx, x + 0.5, y + 0.20, 0.07)
    }

    static func drawDriveThru(_ ctx: inout GraphicsContext, x: Double, y: Double) {
        drawShadow(&ctx, CGRect(x: x + 0.08, y: y + 0.76, width: 0.86, height: 0.18))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.44, y: y + 0.44, width: 0.48, height: 0.44),
                      cornerRadius: 0.07), with: .color(Color(hex: 0xF4F2EC)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.42, y: y + 0.38, width: 0.52, height: 0.10),
                      cornerRadius: 0.04), with: .color(Color(hex: 0x5C7FC4)))
        for i in 0..<2 {
            ctx.fill(Path(roundedRect: CGRect(x: x + 0.52 + Double(i) * 0.18, y: y + 0.56,
                                              width: 0.13, height: 0.13),
                          cornerRadius: 0.03), with: .color(Color(hex: 0xC3E4E9)))
        }
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.06, y: y + 0.34, width: 0.40, height: 0.08),
                      cornerRadius: 0.03), with: .color(Color(hex: 0x5C7FC4)))
        for i in 0..<2 {
            ctx.fill(Path(roundedRect: CGRect(x: x + 0.09 + Double(i) * 0.34, y: y + 0.40,
                                              width: 0.025, height: 0.16),
                          cornerRadius: 0.01), with: .color(Color(hex: 0x3F5F9C)))
        }
        var lane = Path()
        lane.move(to: CGPoint(x: x + 0.10, y: y + 0.66))
        lane.addLine(to: CGPoint(x: x + 0.40, y: y + 0.66))
        ctx.stroke(lane, with: .color(Color(hex: 0xFFF6E2).opacity(0.85)),
                   style: StrokeStyle(lineWidth: 0.04, dash: [0.06, 0.06]))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.13, y: y + 0.16, width: 0.05, height: 0.42),
                      cornerRadius: 0.02), with: .color(Color(hex: 0x5A4A3C)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.05, y: y + 0.06, width: 0.30, height: 0.20),
                      cornerRadius: 0.07), with: .color(Color(hex: 0x2E3A48)))
        drawBurger(&ctx, x + 0.20, y + 0.16, 0.075)
    }

    static func drawFoodCourt(_ ctx: inout GraphicsContext, x: Double, y: Double) {
        drawShadow(&ctx, CGRect(x: x + 0.05, y: y + 0.76, width: 0.90, height: 0.18))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.06, y: y + 0.42, width: 0.88, height: 0.44),
                      cornerRadius: 0.07), with: .color(Color(hex: 0xFDF3E5)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.03, y: y + 0.29, width: 0.94, height: 0.17),
                      cornerRadius: 0.05), with: .color(Color(hex: 0xE2684B)))
        for i in 0..<3 {
            let sx = x + 0.12 + Double(i) * 0.26
            ctx.fill(Path(roundedRect: CGRect(x: sx, y: y + 0.56, width: 0.18, height: 0.22),
                          cornerRadius: 0.03), with: .color(Color(hex: 0x6B4630)))
            drawAwning(&ctx, x: sx - 0.01, y: y + 0.49, width: 0.20, height: 0.06,
                       stripes: 3, a: Color(hex: 0xFFF6E2), b: Color(hex: 0xE2684B))
        }
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.34, y: y + 0.16, width: 0.32, height: 0.11),
                      cornerRadius: 0.04), with: .color(Color(hex: 0xBF4A31)))
    }

    static func drawFlagship(_ ctx: inout GraphicsContext, x: Double, y: Double) {
        drawShadow(&ctx, CGRect(x: x + 0.04, y: y + 0.78, width: 0.92, height: 0.18))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.06, y: y + 0.27, width: 0.88, height: 0.58),
                      cornerRadius: 0.07), with: .color(Color(hex: 0xFBF7ED)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.02, y: y + 0.17, width: 0.96, height: 0.14),
                      cornerRadius: 0.05), with: .color(Color(hex: 0xC0322B)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.05, y: y + 0.15, width: 0.90, height: 0.05),
                      cornerRadius: 0.02), with: .color(Color(hex: 0x8E211C)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.20, y: y + 0.34, width: 0.60, height: 0.06),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xE3B33F)))
        for row in 0..<2 {
            for col in 0..<4 {
                ctx.fill(Path(roundedRect: CGRect(x: x + 0.14 + Double(col) * 0.19,
                                                  y: y + 0.44 + Double(row) * 0.16,
                                                  width: 0.13, height: 0.11),
                              cornerRadius: 0.03), with: .color(Color(hex: 0xF7D98F)))
            }
        }
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.42, y: y + 0.68, width: 0.16, height: 0.17),
                      cornerRadius: 0.03), with: .color(Color(hex: 0xC0322B)))
        ctx.fill(Path(ellipseIn: CGRect(x: x + 0.40, y: y + 0.05, width: 0.20, height: 0.20)),
                 with: .color(Color(hex: 0xE3B33F)))
        drawBurger(&ctx, x + 0.5, y + 0.14, 0.06)
    }
}

// MARK: - The town canvas

struct TownMapView: View {
    let model: Tycoon

    private struct Window {
        let x0: Int
        let y0: Int
        let x1: Int
        let y1: Int
    }

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                draw(context: context, size: size)
            }
            .contentShape(Rectangle())
            .onAppear {
                model.viewSize = geo.size
                model.clampCam(geo.size)
            }
            .onChange(of: geo.size) { _, newSize in
                model.viewSize = newSize
                model.clampCam(newSize)
            }
            .gesture(taps(size: geo.size))
            .simultaneousGesture(panGesture(size: geo.size))
            .simultaneousGesture(magnifyGesture(size: geo.size))
        }
    }

    // MARK: Gestures

    private func taps(size: CGSize) -> some Gesture {
        ExclusiveGesture(
            SpatialTapGesture(count: 2).onEnded { value in
                model.doubleTap(value.location, size)
            },
            SpatialTapGesture(count: 1).onEnded { value in
                model.tap(value.location, size)
            }
        )
    }

    private func panGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if model.magnifyStartZoom != nil { return }
                if model.dragStart == nil {
                    model.dragStart = CGPoint(x: model.cam.x, y: model.cam.y)
                }
                guard let start = model.dragStart else { return }
                let ts = model.tileSize(size)
                guard ts > 0 else { return }
                var c = model.cam
                c.x = start.x - Double(value.translation.width / ts)
                c.y = start.y - Double(value.translation.height / ts)
                model.camGoal = nil
                model.cam = model.clampedCamera(c, size)
            }
            .onEnded { _ in
                model.dragStart = nil
            }
    }

    private func magnifyGesture(size: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                if model.magnifyStartZoom == nil {
                    model.magnifyStartZoom = model.cam.zoom
                    model.magnifyAnchor = model.worldPoint(value.startLocation, size)
                }
                guard let start = model.magnifyStartZoom else { return }
                model.magnify(Double(value.magnification),
                              startZoom: start,
                              anchor: model.magnifyAnchor,
                              at: value.startLocation,
                              size)
            }
            .onEnded { _ in
                model.magnifyStartZoom = nil
            }
    }

    // MARK: Drawing

    private func draw(context: GraphicsContext, size: CGSize) {
        var ctx = context
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.appBg))

        let ts = model.tileSize(size)
        let origin = model.screenPoint(0, 0, size)
        let cardRect = CGRect(x: origin.x, y: origin.y, width: 40 * ts, height: 40 * ts)
        let radius = min(30, ts * 1.2)
        let card = Path(roundedRect: cardRect, cornerRadius: radius)

        // The town sits like a board on a table.
        ctx.fill(Path(roundedRect: cardRect.offsetBy(dx: 0, dy: max(4, ts * 0.30)), cornerRadius: radius),
                 with: .color(Color(hex: 0x7A542A).opacity(0.14)))
        ctx.fill(Path(roundedRect: cardRect.offsetBy(dx: 0, dy: max(2, ts * 0.12)), cornerRadius: radius),
                 with: .color(Color(hex: 0x7A542A).opacity(0.08)))
        ctx.stroke(card, with: .color(Color(hex: 0xE6D2AE)), lineWidth: 1)

        let window = visibleWindow(size: size)

        ctx.drawLayer { layer in
            layer.clip(to: card)
            layer.translateBy(x: size.width / 2, y: size.height / 2)
            layer.scaleBy(x: ts, y: ts)
            layer.translateBy(x: -model.cam.x, y: -model.cam.y)

            drawGround(&layer, window: window, ts: ts)
            drawTexture(&layer, window: window, ts: ts)
            drawWater(&layer, ts: ts)
            drawPlots(&layer, window: window)
            drawDecor(&layer, window: window)
            drawBuildings(&layer, window: window)
            drawShops(&layer)
            drawRivals(&layer)
            drawLockedDistricts(&layer)
            drawCustomers(&layer, window: window)
            drawRiders(&layer, window: window)
            drawWorldEffects(&layer)
        }

        let night = nightTint()
        if night > 0.01 {
            ctx.fill(card, with: .color(Color(hex: 0x26284F).opacity(night)))
        }

        drawScreenLabels(&ctx, size: size)
    }

    private func visibleWindow(size: CGSize) -> Window {
        let ts = model.tileSize(size)
        let halfW = Double(size.width / 2 / ts)
        let halfH = Double(size.height / 2 / ts)
        let x0 = max(0, Int((model.cam.x - halfW).rounded(.down)) - 1)
        let x1 = min(TownMap.W - 1, Int((model.cam.x + halfW).rounded(.up)) + 1)
        let y0 = max(0, Int((model.cam.y - halfH).rounded(.down)) - 1)
        let y1 = min(TownMap.H - 1, Int((model.cam.y + halfH).rounded(.up)) + 1)
        return Window(x0: min(x0, x1), y0: min(y0, y1), x1: max(x0, x1), y1: max(y0, y1))
    }

    private func groundKey(_ tile: TownTile, _ x: Int, _ y: Int) -> Int {
        switch tile.kind {
        case .water: return 0
        case .sand: return 1
        case .prom: return 2
        case .road: return 3
        case .pave: return 4
        case .grass: return hash2(x * 5 + 3, y * 11 + 1) > 0.55 ? 6 : 5
        case .park: return 7
        case .plaza: return hash2(x * 7 + 2, y * 3 + 9) > 0.5 ? 9 : 8
        case .plot: return tile.shopID == nil ? 10 : 4
        case .building: return 5
        }
    }

    private func groundColor(_ key: Int) -> Color {
        switch key {
        case 0: return MapPalette.water
        case 1: return MapPalette.sand
        case 2: return MapPalette.prom
        case 3: return MapPalette.road
        case 4: return MapPalette.pave
        case 5: return MapPalette.grass
        case 6: return MapPalette.grass2
        case 7: return MapPalette.park
        case 8: return MapPalette.plaza
        case 9: return MapPalette.plazaAlt
        default: return MapPalette.plot
        }
    }

    private func drawGround(_ ctx: inout GraphicsContext, window: Window, ts: CGFloat) {
        var paths: [Int: Path] = [:]

        for y in window.y0...window.y1 {
            for x in window.x0...window.x1 {
                guard let tile = model.map.tile(x, y) else { continue }
                let key = groundKey(tile, x, y)
                paths[key, default: Path()].addRect(CGRect(x: Double(x), y: Double(y), width: 1.004, height: 1.004))
            }
        }

        for (key, path) in paths {
            ctx.fill(path, with: .color(groundColor(key)))
        }
    }

    private func drawTexture(_ ctx: inout GraphicsContext, window: Window, ts: CGFloat) {
        guard ts > 10 else { return }

        var tufts = Path()
        var dots = Path()
        for y in window.y0...window.y1 {
            for x in window.x0...window.x1 {
                guard let tile = model.map.tile(x, y) else { continue }
                switch tile.kind {
                case .grass, .park:
                    if hash2(x * 3 + 1, y * 7 + 2) > 0.6 {
                        let px = Double(x) + 0.2 + hash2(x, y) * 0.6
                        let py = Double(y) + 0.3 + hash2(y, x) * 0.5
                        tufts.move(to: CGPoint(x: px, y: py))
                        tufts.addLine(to: CGPoint(x: px + 0.05, y: py - 0.12))
                        tufts.move(to: CGPoint(x: px + 0.07, y: py))
                        tufts.addLine(to: CGPoint(x: px + 0.12, y: py - 0.10))
                    }
                case .sand:
                    if hash2(x * 5 + 4, y * 9 + 7) > 0.55 {
                        let px = Double(x) + 0.15 + hash2(x + 3, y) * 0.7
                        let py = Double(y) + 0.15 + hash2(x, y + 5) * 0.7
                        dots.addEllipse(in: CGRect(x: px, y: py, width: 0.05, height: 0.05))
                    }
                default:
                    break
                }
            }
        }
        ctx.stroke(tufts, with: .color(MapPalette.grassTuft.opacity(0.75)), lineWidth: 0.035)
        ctx.fill(dots, with: .color(MapPalette.sandDot))

        var planks = Path()
        for x in stride(from: 0.0, to: 40.0, by: 1.0) {
            planks.move(to: CGPoint(x: x, y: 5.0))
            planks.addLine(to: CGPoint(x: x, y: 8.0))
        }
        planks.move(to: CGPoint(x: 0, y: 6.5))
        planks.addLine(to: CGPoint(x: 40, y: 6.5))
        ctx.stroke(planks, with: .color(MapPalette.promLine.opacity(0.55)), lineWidth: 0.03)

        var dashes = Path()
        for y in [10.0, 21.0, 32.0] {
            dashes.move(to: CGPoint(x: 0, y: y))
            dashes.addLine(to: CGPoint(x: 40, y: y))
        }
        for x in [8.0, 20.0, 31.0] {
            dashes.move(to: CGPoint(x: x, y: 9))
            dashes.addLine(to: CGPoint(x: x, y: 40))
        }
        ctx.stroke(dashes, with: .color(MapPalette.roadDash.opacity(0.8)),
                   style: StrokeStyle(lineWidth: 0.09, dash: [0.42, 0.38]))
    }

    private func drawWater(_ ctx: inout GraphicsContext, ts: CGFloat) {
        guard ts > 6 else { return }
        let time = model.t

        var shore = Path()
        shore.move(to: CGPoint(x: 0, y: 2.94))
        shore.addLine(to: CGPoint(x: 40, y: 2.94))
        ctx.stroke(shore, with: .color(MapPalette.foam.opacity(0.9)), lineWidth: 0.24)

        var deep = Path()
        for x in stride(from: 0.0, to: 40.0, by: 2.0) {
            let wy = 0.9 + 0.12 * sin(time * 1.3 + x * 0.6)
            deep.move(to: CGPoint(x: x, y: wy))
            deep.addLine(to: CGPoint(x: x + 1.2, y: wy))
        }
        ctx.stroke(deep, with: .color(MapPalette.waterDeep.opacity(0.5)), lineWidth: 0.045)

        var foam = Path()
        for x in stride(from: 0.4, to: 40.0, by: 2.4) {
            let wy = 2.55 + 0.1 * sin(time * 1.9 + x * 0.4)
            foam.move(to: CGPoint(x: x, y: wy))
            foam.addLine(to: CGPoint(x: x + 1.0, y: wy))
        }
        ctx.stroke(foam, with: .color(MapPalette.foam), lineWidth: 0.07)
    }

    private func drawPlots(_ ctx: inout GraphicsContext, window: Window) {
        let pulse = 0.5 + 0.5 * sin(model.t * 2.4)
        for y in window.y0...window.y1 {
            for x in window.x0...window.x1 {
                guard let tile = model.map.tile(x, y), tile.kind == .plot,
                      tile.shopID == nil, tile.rivalID == nil else { continue }
                let unlockedHere = model.isUnlocked(x, y)
                let base = Path(roundedRect: CGRect(x: Double(x) + 0.07, y: Double(y) + 0.07,
                                                    width: 0.86, height: 0.86), cornerRadius: 0.16)
                ctx.fill(base, with: .color(unlockedHere ? MapPalette.plot : MapPalette.plotLocked))
                guard unlockedHere else {
                    ctx.stroke(base, with: .color(MapPalette.plotLine.opacity(0.7)), lineWidth: 0.04)
                    continue
                }

                ctx.fill(Path(ellipseIn: CGRect(x: Double(x) + 0.14, y: Double(y) + 0.14,
                                                width: 0.72, height: 0.72)),
                         with: .color(Palette.mustard.opacity(0.10 + 0.12 * pulse)))
                ctx.stroke(base, with: .color(Palette.mustard.opacity(0.55 + 0.35 * pulse)),
                           style: StrokeStyle(lineWidth: 0.07, dash: [0.2, 0.14]))

                var plus = Path()
                plus.addRoundedRect(in: CGRect(x: Double(x) + 0.44, y: Double(y) + 0.29, width: 0.12, height: 0.42),
                                    cornerSize: CGSize(width: 0.05, height: 0.05))
                plus.addRoundedRect(in: CGRect(x: Double(x) + 0.29, y: Double(y) + 0.44, width: 0.42, height: 0.12),
                                    cornerSize: CGSize(width: 0.05, height: 0.05))
                ctx.fill(plus, with: .color(Palette.mustardDeep.opacity(0.5 + 0.4 * pulse)))
            }
        }
    }

    private func drawDecor(_ ctx: inout GraphicsContext, window: Window) {
        for d in model.map.decor {
            if d.x < Double(window.x0) - 1 || d.x > Double(window.x1) + 1 { continue }
            if d.y < Double(window.y0) - 1 || d.y > Double(window.y1) + 1 { continue }
            switch d.kind {
            case .tree: TownArt.drawTree(&ctx, x: d.x, y: d.y)
            case .bench: TownArt.drawBench(&ctx, x: d.x, y: d.y)
            case .lamp: TownArt.drawLamp(&ctx, x: d.x, y: d.y)
            case .fountain: TownArt.drawFountain(&ctx, x: d.x, y: d.y)
            }
        }
    }

    private func drawBuildings(_ ctx: inout GraphicsContext, window: Window) {
        for b in model.map.buildings {
            if b.x > window.x1 || b.x + b.w < window.x0 || b.y > window.y1 || b.y + b.h < window.y0 { continue }
            drawTownBuilding(&ctx, b)
        }
    }

    private func drawTownBuilding(_ ctx: inout GraphicsContext, _ b: TownBuilding) {
        let x = Double(b.x), y = Double(b.y), w = Double(b.w), h = Double(b.h)

        let body: Color
        let roof: Color
        let ridge: Color
        switch b.style {
        case 1:
            body = Color(hex: 0xEFE3CE)
            roof = Color(hex: 0xC9B79B)
            ridge = Color(hex: 0xAF9C7F)
        case 2:
            body = Color(hex: 0xFDF0D8)
            roof = Color(hex: 0xF2BE45)
            ridge = Color(hex: 0xD6A025)
        default:
            body = Color(hex: 0xFAEBD7)
            roof = Color(hex: 0xE6A172)
            ridge = Color(hex: 0xC4824F)
        }

        ctx.fill(Path(roundedRect: CGRect(x: x + 0.10, y: y + 0.36, width: w - 0.16, height: h - 0.38),
                      cornerRadius: 0.14), with: .color(.black.opacity(0.09)))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.12, y: y + 0.38, width: w - 0.24, height: h - 0.44),
                      cornerRadius: 0.10), with: .color(body))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.05, y: y + 0.18, width: w - 0.10,
                                          height: max(0.26, min(0.44, h * 0.20))),
                      cornerRadius: 0.08), with: .color(roof))
        ctx.fill(Path(roundedRect: CGRect(x: x + 0.09, y: y + 0.16, width: w - 0.18, height: 0.05),
                      cornerRadius: 0.02), with: .color(ridge))

        // Windows sit under the roof, in rows for the taller offices.
        let cols = max(2, b.w)
        let rows = b.style == 1 ? 2 : 1
        for c in 0..<cols {
            for r in 0..<rows {
                let wx = x + 0.24 + Double(c) * (w - 0.48) / Double(cols)
                let wy = y + (b.style == 1 ? 0.52 : 0.64) + Double(r) * 0.28
                let ww = min(0.22, (w - 0.48) / Double(cols) * 0.6)
                ctx.fill(Path(roundedRect: CGRect(x: wx - 0.02, y: wy - 0.02,
                                                  width: ww + 0.04, height: ww * 0.9 + 0.04),
                              cornerRadius: 0.035), with: .color(.white.opacity(0.35)))
                ctx.fill(Path(roundedRect: CGRect(x: wx, y: wy, width: ww, height: ww * 0.9),
                              cornerRadius: 0.03), with: .color(Color(hex: 0xF3C878)))
            }
        }

        // A door at the bottom of the wall.
        ctx.fill(Path(roundedRect: CGRect(x: x + w / 2 - 0.10, y: y + h - 0.30,
                                          width: 0.20, height: 0.26),
                      cornerRadius: 0.04), with: .color(Color(hex: 0x96643F)))
    }

    private func drawShops(_ ctx: inout GraphicsContext) {
        for shop in model.shops {
            let x = Double(shop.x), y = Double(shop.y)

            ctx.fill(Path(roundedRect: CGRect(x: x + 0.02, y: y + 0.02, width: 0.96, height: 0.96),
                          cornerRadius: 0.16), with: .color(MapPalette.pave))
            TownArt.drawShop(&ctx, type: shop.type, x: x, y: y)

            if !shop.open {
                ctx.fill(Path(roundedRect: CGRect(x: x + 0.02, y: y + 0.02, width: 0.96, height: 0.96),
                              cornerRadius: 0.16), with: .color(Palette.ink.opacity(0.22)))
            }
            if model.selectedShopID == shop.id {
                let pulse = 0.5 + 0.5 * sin(model.t * 3)
                ctx.stroke(Path(roundedRect: CGRect(x: x + 0.03, y: y + 0.03, width: 0.94, height: 0.94),
                                cornerRadius: 0.18),
                           with: .color(Palette.mustard.opacity(0.6 + 0.3 * pulse)), lineWidth: 0.07)
            }
        }
    }

    private func drawRivals(_ ctx: inout GraphicsContext) {
        for rival in model.rivals {
            let x = Double(rival.x), y = Double(rival.y)
            TownArt.drawRivalKiosk(&ctx, type: rival.type, x: x, y: y)
        }
    }

    private func drawLockedDistricts(_ ctx: inout GraphicsContext) {
        for (i, d) in districtDefs.enumerated() where !model.unlocked.contains(i) {
            for r in d.rects {
                let rect = CGRect(x: Double(r.x0), y: Double(r.y0),
                                  width: Double(r.x1 - r.x0 + 1), height: Double(r.y1 - r.y0 + 1))
                ctx.fill(Path(rect), with: .color(Palette.cream.opacity(0.60)))
                ctx.stroke(Path(rect.insetBy(dx: 0.3, dy: 0.3)),
                           with: .color(Color(hex: 0xB08B62).opacity(0.42)),
                           style: StrokeStyle(lineWidth: 0.05, dash: [0.42, 0.34]))
            }
        }
    }

    private func drawCustomers(_ ctx: inout GraphicsContext, window: Window) {
        for w in model.customers {
            if w.x < Double(window.x0) - 1 || w.x > Double(window.x1) + 1 { continue }
            if w.y < Double(window.y0) - 1 || w.y > Double(window.y1) + 1 { continue }

            let bob = w.moving ? -abs(sin(model.t * 9 + w.phase)) * 0.045 : 0
            TownArt.drawPerson(&ctx, x: w.x, y: w.y, shirt: w.shirt, skin: w.skin, hair: w.hair, bob: bob)

            if w.beingServed {
                ctx.fill(Path(ellipseIn: CGRect(x: w.x - 0.22, y: w.y + 0.18, width: 0.44, height: 0.16)),
                         with: .color(Palette.mustard.opacity(0.22)))
            }
        }
    }

    private func drawRiders(_ ctx: inout GraphicsContext, window: Window) {
        for r in model.riders where r.state == .out || r.state == .back {
            if r.x < Double(window.x0) - 1 || r.x > Double(window.x1) + 1 { continue }
            if r.y < Double(window.y0) - 1 || r.y > Double(window.y1) + 1 { continue }

            let bob = abs(sin(model.t * 10 + r.phase)) * 0.03
            TownArt.drawScooter(&ctx, x: r.x, y: r.y, facing: r.facing,
                                bag: r.carrying, bob: bob)
        }
    }

    private func drawWorldEffects(_ ctx: inout GraphicsContext) {
        for e in model.effects where e.kind == .ring {
            let k = CGFloat(clamp(e.t / e.life, 0, 1))
            let r = 0.2 + 1.2 * k
            ctx.stroke(Path(ellipseIn: CGRect(x: e.x - Double(r), y: e.y - Double(r),
                                               width: Double(r * 2), height: Double(r * 2))),
                       with: .color(Palette.mustard.opacity(1 - Double(k))), lineWidth: 0.09)
        }
    }

    private func nightTint() -> Double {
        let hour = model.clock / 60
        if hour >= 6 && hour < 17 { return 0 }
        if hour >= 17 && hour < 20 { return 0.06 * (hour - 17) / 3 }
        if hour >= 20 { return min(0.26, 0.10 + 0.16 * (hour - 20) / 4) }
        return 0.22
    }

    // MARK: Screen-space labels

    private func drawScreenLabels(_ ctx: inout GraphicsContext, size: CGSize) {
        for (i, d) in districtDefs.enumerated() where !model.unlocked.contains(i) {
            var biggest = d.rects[0]
            var area = 0
            for r in d.rects {
                let a = (r.x1 - r.x0 + 1) * (r.y1 - r.y0 + 1)
                if a > area {
                    area = a
                    biggest = r
                }
            }
            let rw = biggest.x1 - biggest.x0 + 1
            let rh = biggest.y1 - biggest.y0 + 1
            let c = model.screenPoint(Double(biggest.x0 + biggest.x1 + 1) / 2,
                                       Double(biggest.y0 + biggest.y1 + 1) / 2, size)
            let brown = Color(hex: 0x7A5A3C)

            if rh >= 6 && rw >= 6 {
                drawLock(&ctx, at: CGPoint(x: c.x, y: c.y - 15), size: 19)
                drawText(&ctx, d.name.uppercased(), size: 12, weight: .heavy,
                         color: brown.opacity(0.85), at: CGPoint(x: c.x, y: c.y + 8))
                drawText(&ctx, "Reputation \(Int(d.rep)) to open", size: 9.5, weight: .semibold,
                         color: brown.opacity(0.7), at: CGPoint(x: c.x, y: c.y + 22))
            } else {
                drawLock(&ctx, at: CGPoint(x: c.x - 92, y: c.y), size: 15)
                drawText(&ctx, "\(d.name.uppercased()) · REPUTATION \(Int(d.rep))",
                         size: 10.5, weight: .heavy, color: brown.opacity(0.85),
                         at: CGPoint(x: c.x + 10, y: c.y))
            }
        }

        // A gentle pointer to the tight little plots at the starting corner.
        if model.shops.isEmpty && !model.tutorialDismissed
            && model.buildTarget == nil && model.selectedShopID == nil {
            let pulse = 0.5 + 0.5 * sin(model.t * 2.4)
            let p = model.screenPoint(3.6, 34.8, size)
            let halo = CGRect(x: p.x - 31, y: p.y - 25, width: 62, height: 50)
            ctx.fill(Path(ellipseIn: halo), with: .color(Palette.mustard.opacity(0.10 + 0.08 * pulse)))
            ctx.stroke(Path(ellipseIn: halo.insetBy(dx: 4, dy: 4)),
                       with: .color(Palette.mustardDeep.opacity(0.45 + 0.3 * pulse)), lineWidth: 2)
            let tag = CGPoint(x: p.x, y: p.y - 42)
            drawTag(&ctx, "BUILD HERE", at: tag, color: Palette.mustardDeep)
            var chevron = Path()
            chevron.move(to: CGPoint(x: tag.x - 5, y: tag.y + 13))
            chevron.addLine(to: CGPoint(x: tag.x, y: tag.y + 18))
            chevron.addLine(to: CGPoint(x: tag.x + 5, y: tag.y + 13))
            ctx.stroke(chevron, with: .color(Palette.mustardDeep), lineWidth: 2)
        }

        let ts = model.tileSize(size)
        guard ts > 6 else { return }

        for shop in model.shops {
            let top = model.screenPoint(Double(shop.x) + 0.5, Double(shop.y) - 0.04, size)

            if model.selectedShopID != shop.id {
                if !shop.open {
                    drawTag(&ctx, "CLOSED", at: CGPoint(x: top.x, y: top.y - 12), color: Palette.ink)
                } else if shop.queue.count > 0 {
                    drawCountBubble(&ctx, "\(shop.queue.count)",
                                    at: CGPoint(x: top.x + min(19, ts * 0.72), y: top.y - 9))
                }
            }

            if let service = shop.service, service.total > 0 {
                let progress = CGFloat(clamp(service.t / service.total, 0, 1))
                let w: CGFloat = 24
                let h: CGFloat = 3
                let rect = CGRect(x: top.x - w / 2, y: top.y - 22, width: w, height: h)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(Palette.ink.opacity(0.22)))
                ctx.fill(Path(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: w * progress, height: h),
                              cornerRadius: 1.5), with: .color(Palette.mustard))
            }
        }

        for w in model.customers {
            guard w.bubbleT > 0, let bubble = w.bubble else { continue }
            let p = model.screenPoint(w.x, w.y - 0.28, size)
            drawBubble(&ctx, bubble, at: CGPoint(x: p.x, y: p.y - 13),
                       scale: clamp(ts / 22, 0.75, 1.25))
        }

        for e in model.effects where e.kind != .ring {
            let k = CGFloat(clamp(e.t / e.life, 0, 1))
            let p = model.screenPoint(e.x, e.y, size)
            let y = p.y - 10 - 26 * k
            let alpha = 1 - Double(k * k)
            let color = e.kind == .cash ? Palette.mustardDeep : Palette.ketchup
            drawText(&ctx, e.text, size: e.kind == .cash ? 12 : 10, weight: .heavy,
                     color: color.opacity(alpha), at: CGPoint(x: p.x, y: y))
        }
    }

    private func drawText(_ ctx: inout GraphicsContext, _ text: String, size: CGFloat,
                          weight: Font.Weight, color: Color, at p: CGPoint) {
        let resolved = Text(text)
            .font(.system(size: size, weight: weight, design: .rounded))
            .foregroundStyle(color)
        ctx.draw(resolved, at: p, anchor: .center)
    }

    private func drawLock(_ ctx: inout GraphicsContext, at c: CGPoint, size: CGFloat) {
        let color = Color(hex: 0x60422A).opacity(0.36)
        let body = CGRect(x: c.x - size * 0.45, y: c.y - size * 0.05,
                          width: size * 0.9, height: size * 0.7)
        ctx.fill(Path(roundedRect: body, cornerRadius: size * 0.13), with: .color(color))
        var shackle = Path()
        shackle.addArc(center: CGPoint(x: c.x, y: c.y - size * 0.05), radius: size * 0.28,
                       startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        ctx.stroke(shackle, with: .color(color), lineWidth: size * 0.13)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - size * 0.06, y: c.y + size * 0.18,
                                        width: size * 0.12, height: size * 0.12)),
                 with: .color(Palette.cream.opacity(0.85)))
    }

    private func drawTag(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint, color: Color) {
        let resolved = ctx.resolve(Text(text)
            .font(.system(size: 8, weight: .heavy, design: .rounded))
            .foregroundStyle(Palette.cream))
        let textSize = resolved.measure(in: CGSize(width: 120, height: 40))
        let rect = CGRect(x: p.x - textSize.width / 2 - 4, y: p.y - textSize.height / 2 - 2,
                          width: textSize.width + 8, height: textSize.height + 4)
        ctx.fill(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(color.opacity(0.82)))
        ctx.draw(resolved, at: p, anchor: .center)
    }

    private func drawCountBubble(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint) {
        let r: CGFloat = 8
        let circle = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        ctx.fill(circle, with: .color(Palette.panel))
        ctx.stroke(circle, with: .color(Palette.mustard), lineWidth: 1.2)
        drawText(&ctx, text, size: 9.5, weight: .heavy, color: Palette.ink,
                 at: CGPoint(x: p.x, y: p.y + 0.5))
    }

    private func drawBubble(_ ctx: inout GraphicsContext, _ kind: BubbleKind, at p: CGPoint, scale: CGFloat) {
        let r: CGFloat = 9 * scale

        var tail = Path()
        tail.move(to: CGPoint(x: p.x - r * 0.42, y: p.y + r * 0.7))
        tail.addLine(to: CGPoint(x: p.x + r * 0.42, y: p.y + r * 0.7))
        tail.addLine(to: CGPoint(x: p.x, y: p.y + r * 1.35))
        tail.closeSubpath()
        ctx.fill(tail, with: .color(Palette.panel))

        let circle = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        ctx.fill(circle, with: .color(Palette.panel))
        ctx.stroke(circle, with: .color(Palette.line), lineWidth: 1)

        if kind == .happy {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.45, y: p.y - r * 0.32,
                                            width: r * 0.22, height: r * 0.22)),
                     with: .color(Palette.ink))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x + r * 0.23, y: p.y - r * 0.32,
                                            width: r * 0.22, height: r * 0.22)),
                     with: .color(Palette.ink))
            var smile = Path()
            smile.addArc(center: CGPoint(x: p.x, y: p.y + r * 0.02), radius: r * 0.42,
                         startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
            ctx.stroke(smile, with: .color(Palette.ink), lineWidth: max(1, r * 0.12))
        } else {
            drawText(&ctx, "!", size: r * 1.5, weight: .heavy, color: Palette.ketchup,
                     at: CGPoint(x: p.x, y: p.y + 0.5))
        }
    }
}

// MARK: - Outlet badge (the mini building in the build menu)

struct OutletBadge: View {
    let type: String

    var body: some View {
        Canvas { context, size in
            var ctx = context
            let s = min(size.width, size.height)
            ctx.translateBy(x: (size.width - s) / 2, y: (size.height - s) / 2 + s * 0.04)
            ctx.scaleBy(x: s, y: s)
            TownArt.drawShop(&ctx, type: type, x: 0, y: 0)
        }
        .background(Palette.cream.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }
}

// MARK: - Behind the counter

struct VisitView: View {
    let model: Tycoon

    private static func grillRect(_ size: CGSize) -> CGRect {
        CGRect(x: size.width * 0.055, y: size.height * 0.72,
               width: size.width * 0.42, height: size.height * 0.19)
    }

    private static func guestPoint(_ i: Int, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width * (0.18 + 0.29 * Double(i)), y: size.height * 0.60)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Canvas { context, size in
                    if let visit = model.visit { draw(context: context, size: size, visit: visit) }
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    handle(location, geo.size)
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            model.exitVisit()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 10, weight: .heavy))
                                Text("Town")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                            }
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .panelCard(11)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 0) {
                            Text("BEHIND THE COUNTER")
                                .font(.system(size: 8, weight: .heavy, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(Palette.inkSoft)
                            Text(shopName)
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(Palette.ink)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .panelCard(11)

                        Spacer(minLength: 0)

                        if let visit = model.visit {
                            VStack(spacing: 0) {
                                Text("COMBO")
                                    .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                                    .tracking(1)
                                    .foregroundStyle(Palette.inkSoft)
                                Text("\(visit.combo)×")
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Palette.ink)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .panelCard(11)
                        }
                    }

                    Spacer(minLength: 0)

                    HStack(spacing: 6) {
                        Image(systemName: "hand.tap.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Tap the grill to cook · tap a guest to serve")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Palette.cream)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Palette.ink.opacity(0.75), in: Capsule())
                    .padding(.bottom, 6)
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 10)

                if let visit = model.visit, visit.flashT > 0 {
                    GeometryReader { geo in
                        let grill = Self.grillRect(geo.size)
                        Text(visit.flash)
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Palette.mustardDeep.opacity(0.94), in: Capsule())
                            .position(x: grill.midX, y: grill.minY - 18)
                            .transition(.opacity)
                    }
                }
            }
        }
    }

    private var shopName: String {
        guard let visit = model.visit,
              let shop = model.shops.first(where: { $0.id == visit.shopID }) else { return "Burger Stand" }
        return outletDef(shop.type).name
    }

    private func handle(_ point: CGPoint, _ size: CGSize) {
        guard let visit = model.visit else { return }

        if Self.grillRect(size).insetBy(dx: -14, dy: -14).contains(point) {
            model.tapGrill()
            return
        }

        for (i, guest) in visit.guests.enumerated() {
            let g = Self.guestPoint(i, size)
            let dx = point.x - g.x
            let dy = point.y - g.y
            if dx * dx + dy * dy < 58 * 58 {
                model.serveVisitGuest(guest.id)
                return
            }
        }
    }

    private func draw(context: GraphicsContext, size: CGSize, visit: VisitState) {
        var ctx = context

        // Wall and floor
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0xF6E3C2)))
        var tiles = Path()
        for x in stride(from: 0.0, to: size.width + 40, by: 34) {
            tiles.move(to: CGPoint(x: x, y: 0))
            tiles.addLine(to: CGPoint(x: x, y: size.height * 0.62))
        }
        tiles.move(to: CGPoint(x: 0, y: size.height * 0.34))
        tiles.addLine(to: CGPoint(x: size.width, y: size.height * 0.34))
        ctx.stroke(tiles, with: .color(Color(hex: 0xEBD3AC).opacity(0.7)), lineWidth: 1.5)

        ctx.fill(Path(CGRect(x: 0, y: size.height * 0.62, width: size.width, height: size.height * 0.38)),
                 with: .color(Color(hex: 0xC79A6C)))
        var boards = Path()
        for y in stride(from: size.height * 0.64, to: size.height, by: 22) {
            boards.move(to: CGPoint(x: 0, y: y))
            boards.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.stroke(boards, with: .color(Color(hex: 0xB58457).opacity(0.7)), lineWidth: 1.2)

        // Menu board behind the counter
        let board = CGRect(x: size.width * 0.56, y: size.height * 0.13,
                           width: size.width * 0.36, height: size.height * 0.23)
        ctx.fill(Path(roundedRect: board, cornerRadius: 10), with: .color(Color(hex: 0x3E4A42)))
        ctx.stroke(Path(roundedRect: board.insetBy(dx: -2.5, dy: -2.5), cornerRadius: 12),
                   with: .color(Color(hex: 0x8A5F3C)), lineWidth: 4)
        let boardTitle = Text("MENU")
            .font(.system(size: 10, weight: .heavy, design: .rounded))
            .foregroundStyle(Palette.cream)
        ctx.draw(boardTitle, at: CGPoint(x: board.midX, y: board.minY + 20), anchor: .center)
        let boardPrice = Text(Fmt.money(shopPrice))
            .font(.system(size: 19, weight: .heavy, design: .rounded))
            .foregroundStyle(Palette.mustard)
        ctx.draw(boardPrice, at: CGPoint(x: board.midX, y: board.midY + 6), anchor: .center)
        let boardSub = Text("a burger · tips for speed")
            .font(.system(size: 8, weight: .semibold, design: .rounded))
            .foregroundStyle(Palette.cream.opacity(0.8))
        ctx.draw(boardSub, at: CGPoint(x: board.midX, y: board.maxY - 18), anchor: .center)

        // Guests waiting at the counter
        let personScale = Double(size.height) * 0.115
        for (i, guest) in visit.guests.enumerated() {
            let g = Self.guestPoint(i, size)
            let bob = sin(model.t * 2.2 + Double(i)) * 1.4
            TownArt.drawPerson(&ctx, x: Double(g.x), y: Double(g.y), shirt: guest.shirt,
                               skin: guest.skin, hair: guest.hair, bob: bob, scale: personScale)

            // the order above their head
            let bubble = CGPoint(x: g.x, y: g.y - personScale * 0.58)
            ctx.fill(Path(ellipseIn: CGRect(x: bubble.x - 14, y: bubble.y - 14, width: 28, height: 28)),
                     with: .color(Palette.panel))
            ctx.stroke(Path(ellipseIn: CGRect(x: bubble.x - 14, y: bubble.y - 14, width: 28, height: 28)),
                       with: .color(Palette.line), lineWidth: 1)
            TownArt.drawBurger(&ctx, Double(bubble.x), Double(bubble.y), 8)

            // how much patience the guest has left
            let patience = CGFloat(clamp(guest.patience / 12, 0, 1))
            let bar = CGRect(x: g.x - 16, y: g.y + 12, width: 32, height: 4)
            ctx.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(.black.opacity(0.12)))
            ctx.fill(Path(roundedRect: CGRect(x: bar.minX, y: bar.minY,
                                              width: bar.width * patience, height: bar.height),
                          cornerRadius: 2), with: .color(patience > 0.35 ? Palette.green : Palette.ketchup))
        }

        // The counter
        let counter = CGRect(x: size.width * 0.02, y: size.height * 0.62,
                             width: size.width * 0.96, height: size.height * 0.075)
        ctx.fill(Path(roundedRect: counter, cornerRadius: 10), with: .color(Color(hex: 0x9A6A45)))
        ctx.fill(Path(roundedRect: CGRect(x: counter.minX, y: counter.minY,
                                           width: counter.width, height: counter.height * 0.34),
                      cornerRadius: 6), with: .color(Color(hex: 0xC99560)))
        ctx.fill(Path(roundedRect: CGRect(x: counter.minX + 6, y: counter.minY + 3,
                                           width: counter.width - 12, height: 2),
                      cornerRadius: 1), with: .color(Color(hex: 0xE3B58A)))

        // A few plates and a bottle along the counter.
        for i in 0..<3 {
            let px = counter.minX + counter.width * (0.10 + 0.07 * Double(i))
            ctx.fill(Path(ellipseIn: CGRect(x: px, y: counter.midY - 3, width: 19, height: 8)),
                     with: .color(Palette.panel))
            ctx.stroke(Path(ellipseIn: CGRect(x: px, y: counter.midY - 3, width: 19, height: 8)),
                       with: .color(Palette.line), lineWidth: 1)
        }
        let bottle = CGRect(x: counter.maxX - 30, y: counter.minY + 2, width: 12, height: 20)
        ctx.fill(Path(roundedRect: bottle, cornerRadius: 3), with: .color(Palette.ketchup))
        ctx.fill(Path(roundedRect: CGRect(x: bottle.midX - 3, y: bottle.minY - 5,
                                          width: 6, height: 6),
                      cornerRadius: 1.5), with: .color(Palette.inkSoft))

        // The grill
        let grill = Self.grillRect(size)
        ctx.fill(Path(roundedRect: CGRect(x: grill.minX - 7, y: grill.minY - 7,
                                           width: grill.width + 14, height: grill.height + 14),
                      cornerRadius: 16), with: .color(Color(hex: 0x5A4638)))
        ctx.fill(Path(roundedRect: grill, cornerRadius: 11), with: .color(Color(hex: 0x3A3A40)))

        var coals = Path()
        for i in 0..<7 {
            let gx = grill.minX + grill.width * (0.08 + 0.14 * Double(i))
            coals.addEllipse(in: CGRect(x: gx, y: grill.maxY - 10, width: 9, height: 6))
        }
        ctx.fill(coals, with: .color(Color(hex: 0xE2684B).opacity(0.55 + 0.2 * sin(model.t * 6))))

        for i in 0..<3 {
            let cx = grill.minX + grill.width * (0.22 + 0.28 * Double(i))
            let cy = grill.midY - 2
            let r = min(grill.height * 0.30, grill.width / 8.2)
            ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r * 0.55, width: r * 2, height: r * 1.1)),
                     with: .color(.black.opacity(0.32)))
            guard i < visit.patties.count else { continue }
            let patty = visit.patties[i]
            let ready = patty.ready
            if ready {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 1.5, y: cy - r * 1.5,
                                                width: r * 3, height: r * 3)),
                         with: .color(Palette.mustard.opacity(0.20 + 0.10 * sin(model.t * 7))))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r * 0.55, width: r * 2, height: r * 1.1)),
                     with: .color(ready ? Color(hex: 0xB06A3C) : Color(hex: 0x8A5A3C)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 0.65, y: cy - r * 0.34,
                                            width: r * 1.3, height: r * 0.55)),
                     with: .color(ready ? Color(hex: 0xD18A52) : Color(hex: 0xA06A44)))
            if ready {
                ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r * 0.55,
                                                  width: r * 2, height: r * 1.1)),
                           with: .color(Palette.mustard), lineWidth: 2)
            }
        }

        // Steam over the grill
        for i in 0..<3 {
            let drift = sin(model.t * 1.4 + Double(i)) * 6
            let sx = grill.minX + grill.width * (0.3 + 0.2 * Double(i)) + drift
            ctx.fill(Path(ellipseIn: CGRect(x: sx, y: grill.minY - 18 - CGFloat(i % 2) * 5,
                                            width: 12, height: 8)),
                     with: .color(.white.opacity(0.16)))
        }

        // A warming shelf on the right
        let shelf = CGRect(x: size.width * 0.55, y: size.height * 0.83,
                           width: size.width * 0.39, height: size.height * 0.09)
        ctx.fill(Path(roundedRect: shelf, cornerRadius: 9), with: .color(Color(hex: 0x9A6A45)))
        ctx.fill(Path(roundedRect: CGRect(x: shelf.minX + 4, y: shelf.minY + 4,
                                           width: shelf.width - 8, height: shelf.height - 8),
                      cornerRadius: 6), with: .color(Color(hex: 0xC99560)))
        ctx.draw(Text("READY")
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .foregroundStyle(Palette.cream.opacity(0.85)),
                 at: CGPoint(x: shelf.midX, y: shelf.midY), anchor: .center)
    }

    private var shopPrice: Double {
        guard let visit = model.visit,
              let shop = model.shops.first(where: { $0.id == visit.shopID }) else { return 4.5 }
        return model.menuPrice(shop, "burger")
    }
}

#if canImport(UIKit)
#Preview {
    ContentView()
}
#endif
