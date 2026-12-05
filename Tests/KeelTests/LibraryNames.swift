// LibraryNames.swift
// XCTest on newer Xcode versions also brings in DeveloperToolsSupport, which has its own public
// `LibraryItem` and `LibraryContentBuilder`. Names declared in this test module win over imported ones,
// so in these tests they always mean Keel's.
import KeelCore
@testable import Keel

typealias LibraryItem = KeelCore.LibraryItem
typealias LibraryContentBuilder = Keel.LibraryContentBuilder
