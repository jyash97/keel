// LibraryNames.swift
// XCTest on newer Xcode versions also brings in DeveloperToolsSupport, which has its own public
// `LibraryItem`. A name declared in this test module wins over imported ones, so `LibraryItem` in these
// tests always means Keel's.
@testable import KeelCore

typealias LibraryItem = KeelCore.LibraryItem
