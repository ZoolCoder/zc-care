import Foundation
import Testing
@testable import ZCCareCore

@Test func clutterReviewCountsEachLocationOnce() {
    let a = LargeFile(url: URL(fileURLWithPath: "/one/Kit.dmg"), size: 12)
    let b = LargeFile(url: URL(fileURLWithPath: "/two/Kit.dmg"), size: 24)
    let files = SmartClutter.files(large: [a], downloads: [b, a], installers: [b], query: "", byName: false)
    #expect(files == [b, a])
    #expect(SmartClutter.files(large: [], downloads: [b, a], installers: [], query: "kit", byName: true) == [a, b])
}

@Test func clutterReviewFiltersBeforeShowingSortedMatches() {
    let a = LargeFile(url: URL(fileURLWithPath: "/one/Sample 2.mov"), size: 10)
    let b = LargeFile(url: URL(fileURLWithPath: "/two/Sample 10.mov"), size: 12)
    let c = LargeFile(url: URL(fileURLWithPath: "/one/Kit.dmg"), size: 20)
    #expect(SmartClutter.files(large: [b, a], downloads: [], installers: [c], query: ".MOV", byName: true) == [a, b])
    #expect(SmartClutter.files(large: [a], downloads: [], installers: [b], query: "absent", byName: false).isEmpty)
}
