// main.swift
// Layer: App (AppKit glue). The entry point of the program.
// A Swift package executable starts here. We create the NSApplication, attach our delegate and run.
// `.accessory` means: no Dock icon and no app menu bar; the app only lives in the menu bar.
import AppKit

let application = NSApplication.shared
let appDelegate = AppDelegate()      // kept in a global so it lives as long as the app
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
