import XCTest
@testable import PhantasieCore

final class ArtistMemoryTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ArtistMemoryTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testTrimsAndCollapsesWhitespace() {
        ArtistMemory(defaults: defaults).remember("  Ada \n\t  Lovelace ")
        XCTAssertEqual(ArtistMemory(defaults: defaults).names, ["Ada Lovelace"])
    }

    func testIgnoresEmptyNames() {
        let memory = ArtistMemory(defaults: defaults)
        memory.remember("")
        memory.remember("   \n ")
        XCTAssertEqual(memory.names, [])
    }

    func testDeduplicatesCaseInsensitivelyAndLatestSpellingWins() {
        let memory = ArtistMemory(defaults: defaults)
        memory.remember("miles davis")
        memory.remember("Nina Simone")
        memory.remember("Miles Davis")
        XCTAssertEqual(memory.names, ["Miles Davis", "Nina Simone"])
    }

    func testMostRecentFirst() {
        let memory = ArtistMemory(defaults: defaults)
        memory.remember("A")
        memory.remember("B")
        memory.remember("C")
        XCTAssertEqual(memory.names, ["C", "B", "A"])
        memory.remember("A")
        XCTAssertEqual(memory.names, ["A", "C", "B"])
    }

    func testCapsAtFiftyNewestNames() {
        let memory = ArtistMemory(defaults: defaults)
        for index in 0..<60 { memory.remember("Artist \(index)") }
        let names = memory.names
        XCTAssertEqual(names.count, ArtistMemory.limit)
        XCTAssertEqual(names.first, "Artist 59")
        XCTAssertEqual(names.last, "Artist 10")
    }

    func testClearRemovesEveryName() {
        let memory = ArtistMemory(defaults: defaults)
        memory.remember("Ada Lovelace")
        memory.clear()
        XCTAssertEqual(memory.names, [])
    }

    func testNamesPersistAcrossInstancesOnTheSameDefaults() {
        ArtistMemory(defaults: defaults).remember("Ada Lovelace")
        XCTAssertEqual(ArtistMemory(defaults: defaults).names, ["Ada Lovelace"])
    }
}
