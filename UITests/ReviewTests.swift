import XCTest

final class ReviewTests: XCTestCase {
    func testClearFocusedField() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Abrir menu"].waitForExistence(timeout: 10))
        let url = try XCTUnwrap(URL(string: "controledegastos://registrar?valor=12%2C34&descricao=MercadoTeste"))
        app.open(url)
        let inbox = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'compras pendentes'")).firstMatch
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        inbox.tap()
        let purchase = app.buttons.matching(NSPredicate(format: "label CONTAINS 'MercadoTeste'")).firstMatch
        XCTAssertTrue(purchase.waitForExistence(timeout: 5))
        purchase.tap()

        let amount = app.textFields.element(boundBy: 0)
        let merchant = app.textFields.element(boundBy: 1)
        let clearAmount = app.buttons["Limpar valor"]
        let clearMerchant = app.buttons["Limpar estabelecimento"]
        let save = app.buttons["Salvar"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 5))
        let originalAmount = try XCTUnwrap(amount.value as? String)
        XCTAssertFalse(clearAmount.exists || clearMerchant.exists)
        merchant.tap()
        XCTAssertTrue(clearMerchant.waitForExistence(timeout: 3))
        XCTAssertFalse(clearAmount.exists)
        clearMerchant.tap()
        XCTAssertFalse(clearMerchant.exists)
        merchant.typeText("Loja")
        XCTAssertEqual(merchant.value as? String, "Loja")
        XCTAssertEqual(amount.value as? String, originalAmount)
        amount.tap()
        XCTAssertTrue(clearAmount.waitForExistence(timeout: 3))
        XCTAssertFalse(clearMerchant.exists)
        XCTAssertTrue(save.isEnabled)
        clearAmount.tap()
        XCTAssertFalse(clearAmount.exists)
        XCTAssertFalse(save.isEnabled)
        amount.typeText("25")
        XCTAssertTrue(save.isEnabled)
        XCTAssertEqual(merchant.value as? String, "Loja")
        XCTAssertEqual(amount.value as? String, "25")
    }
}
