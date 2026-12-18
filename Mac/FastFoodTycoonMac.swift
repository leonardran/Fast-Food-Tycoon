//
//  FastFoodTycoonMac.swift
//  Fast Food Tycoon
//
//  The Mac build: the same game model and views as the iOS app, in one plain
//  resizable window. Build it with Mac/build.sh, then open the app in dist/.
//

import SwiftUI

@main
struct FastFoodTycoonMacApp: App {
    var body: some Scene {
        WindowGroup("Fast Food Tycoon") {
            ContentView()
                .frame(minWidth: 390, minHeight: 700)
        }
        .defaultSize(width: 430, height: 900)
        .windowResizability(.contentMinSize)
    }
}
