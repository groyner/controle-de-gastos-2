import XCTest

final class SidebarTests: XCTestCase {
    func testEdgeSwipeAndMenuButton() {
        let app = XCUIApplication()
        app.launch()
        let open = app.buttons["Abrir menu"]
        let close = app.buttons["Fechar menu"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.45))
        let inside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.45))
        edge.press(forDuration: 0.1, thenDragTo: inside)
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        inside.press(forDuration: 0.1, thenDragTo: edge)
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        open.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 4))
    }
}
