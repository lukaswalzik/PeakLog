import XCTest
@testable import StrongTracker

final class MistralModelTests: XCTestCase {
    func testMistral5FlashModelIdentifierAndMetadata() {
        XCTAssertEqual(MistralModel.flash5.rawValue, "mistral-5-flash")
        XCTAssertEqual(MistralModel(rawValue: "mistral-5-flash"), .flash5)
        XCTAssertTrue(MistralModel.allCases.contains(.flash5))
    }

    func testAllMistralModelsDecodeAndProvideNonEmptyLabels() {
        XCTAssertEqual(MistralModel(rawValue: "mistral-small-latest"), .smallLatest)
        XCTAssertEqual(MistralModel(rawValue: "mistral-large-latest"), .largeLatest)

        for model in MistralModel.allCases {
            XCTAssertFalse(model.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(model.shortSubtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    func testMistral5FlashOmitsTemperatureFromChatCompletionBody() {
        let body = MistralAIService.makeChatCompletionBody(
            model: MistralModel.flash5.rawValue,
            messages: [],
            expectJSON: false,
            temperature: 0.2
        )

        XCTAssertEqual(body["model"] as? String, "mistral-5-flash")
        XCTAssertNil(body["temperature"])
    }

    func testOtherMistralModelsKeepTemperatureInChatCompletionBody() {
        for model in [MistralModel.smallLatest, .largeLatest] {
            let body = MistralAIService.makeChatCompletionBody(
                model: model.rawValue,
                messages: [],
                expectJSON: false,
                temperature: 0.4
            )

            XCTAssertEqual(body["temperature"] as? Double, 0.4)
        }
    }
}
