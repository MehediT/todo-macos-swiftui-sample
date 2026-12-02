//
//  TodoApp.swift
//  Todo
//
//  Created by Jordan Singer on 7/6/20.
//

import SwiftUI

@main
struct TodoApp: App {
    @State private var store = TodoStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .frame(minWidth: 640, minHeight: 420)
        }
        .defaultSize(width: 840, height: 560)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Task") {
                    store.requestNewTask()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("New List") {
                    store.isPresentingNewListSheet = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }
    }
}
