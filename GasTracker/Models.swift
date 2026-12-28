import Foundation
import SwiftData

struct GasStationRow: Identifiable, Codable, Hashable {
    let id = UUID()
    let price: Double
    let station: String
    let address: String
    let city: String
    let time: String

    enum CodingKeys: String, CodingKey {
        case price, station, address, city, time
    }
}

@Model
final class GasPriceEntry {
    var date: Date
    var price: Double
    var station: String
    var address: String
    var city: String
    var reportedTime: String

    init(date: Date = .now, price: Double, station: String, address: String, city: String, reportedTime: String) {
        self.date = date
        self.price = price
        self.station = station
        self.address = address
        self.city = city
        self.reportedTime = reportedTime
    }
}

