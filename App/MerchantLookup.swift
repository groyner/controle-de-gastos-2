import Foundation
import MapKit

enum MerchantLookup {
    static let preference = "review_apple_maps_enabled"

    struct Place {
        let name: String
        let kind: MKPointOfInterestCategory?
    }

    // Compare exact normalized names. Multiple branches must agree on the segment.
    @MainActor
    static func suggestion(for merchant: String,
                           search: @MainActor (String) async throws -> [Place]) async -> String? {
        guard !Task.isCancelled, let places = try? await search(merchant), !Task.isCancelled else { return nil }
        let key = MerchantCategory.normalize(merchant)
        var result: String?
        for place in places where MerchantCategory.normalize(place.name) == key {
            guard let kind = place.kind, let category = categories[kind],
                  result == nil || result == category else { return nil }
            result = category
        }
        return result
    }

    private static let categories: [MKPointOfInterestCategory: String] = [
        .restaurant: "Alimentação", .bakery: "Alimentação", .cafe: "Alimentação",
        .gasStation: "Transporte", .parking: "Transporte", .evCharger: "Transporte",
        .movieTheater: "Lazer", .theater: "Lazer", .amusementPark: "Lazer", .museum: "Lazer",
        .pharmacy: "Saúde", .hospital: "Saúde", .foodMarket: "Mercado", .postOffice: "Outros"
    ]

    @MainActor
    static func appleMaps(_ merchant: String) async throws -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = merchant
        request.resultTypes = .pointOfInterest
        let search = MKLocalSearch(request: request)
        let timeout = Task { @MainActor in
            try await Task.sleep(for: .seconds(5))
            search.cancel()
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let response = try await search.start()
            return response.mapItems.map { Place(name: $0.name ?? "", kind: $0.pointOfInterestCategory) }
        } onCancel: {
            Task { @MainActor in search.cancel() }
        }
    }
}
