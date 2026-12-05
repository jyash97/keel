// LibraryNames.swift
// Layer: glue. Xcode's DeveloperToolsSupport module (imported along with SwiftUI and XCTest on newer
// Xcode versions) has its own public `LibraryItem` and `LibraryContentBuilder`, for the Xcode library.
// A name declared in this module wins over imported ones, so these aliases keep the plain names meaning
// Keel's types everywhere in the app without writing `KeelCore.` at every use.
import KeelCore

typealias LibraryItem = KeelCore.LibraryItem
