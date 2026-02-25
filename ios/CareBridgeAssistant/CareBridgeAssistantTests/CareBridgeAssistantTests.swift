import XCTest
@testable import CareBridgeAssistant

final class CareBridgeAssistantTests: XCTestCase {
    func testThemePrimaryColorAccessible() {
        XCTAssertNotNil(CareBridgeTheme.primary)
    }
}
