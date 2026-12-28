import SwiftUI
import SwiftData
import Charts
import CoreLocation

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query(sort: \GasPriceEntry.date, order: .reverse) private var history: [GasPriceEntry]

    @AppStorage("userLocationText") private var userLocationText = "Richmond Centre, Richmond, BC"
    @AppStorage("selectedCity") private var selectedCityRaw = CityOption.richmond.rawValue

    @State private var liveRows: [GasStationRow] = []
    @State private var statusText = "Đang tải..."
    @State private var reloadTrigger = UUID()
    @State private var showWebView = false
    @State private var chartMode: ChartMode = .daily
    @State private var sortMode: SortMode = .price
    @State private var isEditingLocation = false
    @State private var locationInput = ""
    @State private var userCoordinate: CLLocation?
    @State private var stationDistances: [String: Double] = [:]

    enum ChartMode: String, CaseIterable {
        case daily = "Theo ngày"
        case monthly = "Theo tháng"
    }

    enum SortMode: String, CaseIterable {
        case price = "Giá"
        case distance = "Gần nhất"
        case brand = "Cây xăng"
    }

    enum CityOption: String, CaseIterable, Identifiable {
        case richmond = "Richmond"
        case vancouver = "Vancouver"
        case burnaby = "Burnaby"
        case northShore = "North Shore"
        case triCities = "Tri-Cities"
        case delta = "Delta"

        var id: String { rawValue }

        var url: URL {
            switch self {
            case .richmond: return URL(string: "https://www.richmond-news.com/gas-prices")!
            case .vancouver: return URL(string: "https://www.vancouverisawesome.com/gas-prices")!
            case .burnaby: return URL(string: "https://www.burnabynow.com/gas-prices")!
            case .northShore: return URL(string: "https://www.nsnews.com/gas-prices")!
            case .triCities: return URL(string: "https://www.tricitynews.com/gas-prices")!
            case .delta: return URL(string: "https://www.delta-optimist.com/gas-prices")!
            }
        }
    }

    private var selectedCity: CityOption {
        CityOption(rawValue: selectedCityRaw) ?? .richmond
    }

    private var targetURL: URL {
        selectedCity.url
    }

    var body: some View {
        TabView {
            liveTab
                .tabItem {
                    Label("Hôm nay", systemImage: "fuelpump.fill")
                }

            historyTab
                .tabItem {
                    Label("Lịch sử", systemImage: "chart.xyaxis.line")
                }
        }
    }

    private var sortedRows: [GasStationRow] {
        switch sortMode {
        case .price:
            return liveRows.sorted { $0.price < $1.price }
        case .distance:
            return liveRows.sorted {
                let d0 = stationDistances[$0.address] ?? .greatestFiniteMagnitude
                let d1 = stationDistances[$1.address] ?? .greatestFiniteMagnitude
                if d0 != d1 { return d0 < d1 }
                return $0.price < $1.price
            }
        case .brand:
            return liveRows.sorted {
                if $0.station != $1.station { return $0.station.localizedCaseInsensitiveCompare($1.station) == .orderedAscending }
                return $0.price < $1.price
            }
        }
    }

    private var liveTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(.red)
                    if isEditingLocation {
                        TextField("Nhập địa chỉ của bạn...", text: $locationInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .submitLabel(.done)
                            .onSubmit {
                                applyNewLocation()
                            }
                        Button("Lưu") {
                            applyNewLocation()
                        }
                        .font(.caption.bold())
                    } else {
                        Text(userLocationText)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Button("Đổi vị trí") {
                            locationInput = userLocationText
                            isEditingLocation = true
                        }
                        .font(.caption)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground))

                Picker("Sắp xếp", selection: $sortMode) {
                    ForEach(SortMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 6)

                HStack {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(showWebView ? "Ẩn Web" : "Hiện Web") {
                        showWebView.toggle()
                    }
                    .font(.caption)
                }
                .padding(.horizontal)
                .padding(.bottom, 4)

                if showWebView {
                    GasWebFetcher(
                        url: targetURL,
                        reloadTrigger: reloadTrigger,
                        onDataExtracted: { rows in
                            liveRows = rows
                            saveLowestIfNeeded(rows)
                            Task { await updateDistances() }
                        },
                        onStatusChange: { statusText = $0 }
                    )
                    .frame(height: 260)
                } else {
                    GasWebFetcher(
                        url: targetURL,
                        reloadTrigger: reloadTrigger,
                        onDataExtracted: { rows in
                            liveRows = rows
                            saveLowestIfNeeded(rows)
                            Task { await updateDistances() }
                        },
                        onStatusChange: { statusText = $0 }
                    )
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                }

                List(sortedRows) { row in
                    Button {
                        openInGoogleMaps(row)
                    } label: {
                        HStack {
                            Text(String(format: "%.1f", row.price))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.green)
                                .frame(width: 58, alignment: .leading)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.station)
                                    .font(.headline)
                                Text("\(row.address), \(row.city)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                if let km = stationDistances[row.address] {
                                    Text(String(format: "%.1f km", km))
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(.blue)
                                }
                                Text(row.time)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
                .overlay {
                    if liveRows.isEmpty {
                        ContentUnavailableView(
                            "Chưa có dữ liệu",
                            systemImage: "fuelpump",
                            description: Text("Nếu Cloudflare hỏi xác minh, bấm \"Hiện Web\" ở góc trên.")
                        )
                    }
                }
            }
            .navigationTitle("Giá xăng \(selectedCity.rawValue)")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Picker("Thành phố", selection: $selectedCityRaw) {
                        ForEach(CityOption.allCases) { city in
                            Text(city.rawValue).tag(city.rawValue)
                        }
                    }
                    .onChange(of: selectedCityRaw) { _, _ in
                        liveRows = []
                        stationDistances.removeAll()
                        reloadTrigger = UUID()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        reloadTrigger = UUID()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private var historyTab: some View {
        NavigationStack {
            List {
                if let bestDay = bestWeekdayToFill() {
                    Section("Gợi ý") {
                        Label("Ngày đổ rẻ nhất: **\(bestDay)**", systemImage: "sparkles")
                            .foregroundStyle(.green)
                    }
                }

                Section {
                    Picker("Chế độ", selection: $chartMode) {
                        ForEach(ChartMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if !history.isEmpty {
                        Chart(chartData) { point in
                            LineMark(
                                x: .value("Thời gian", point.label),
                                y: .value("Giá", point.price)
                            )
                            PointMark(
                                x: .value("Thời gian", point.label),
                                y: .value("Giá", point.price)
                            )
                        }
                        .frame(height: 220)
                        .padding(.vertical, 8)
                    }
                }

                Section("Lịch sử đã lưu") {
                    ForEach(history) { entry in
                        HStack {
                            Text(String(format: "%.1f", entry.price))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.blue)
                                .frame(width: 58, alignment: .leading)
                            VStack(alignment: .leading) {
                                Text(entry.station)
                                    .font(.subheadline.bold())
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            modelContext.delete(history[index])
                        }
                    }
                }
            }
            .navigationTitle("Thống kê")
        }
    }

    private func saveLowestIfNeeded(_ rows: [GasStationRow]) {
        guard let lowest = rows.min(by: { $0.price < $1.price }) else { return }
        let today = Calendar.current.startOfDay(for: .now)
        let alreadySavedToday = history.contains { Calendar.current.isDate($0.date, inSameDayAs: today) }
        guard !alreadySavedToday else { return }

        let entry = GasPriceEntry(
            date: .now,
            price: lowest.price,
            station: lowest.station,
            address: lowest.address,
            city: lowest.city,
            reportedTime: lowest.time
        )
        modelContext.insert(entry)
    }

    private struct ChartPoint: Identifiable {
        let id = UUID()
        let label: String
        let price: Double
    }

    private var chartData: [ChartPoint] {
        let sorted = history.sorted { $0.date < $1.date }
        switch chartMode {
        case .daily:
            return sorted.suffix(14).map {
                ChartPoint(label: $0.date.formatted(.dateTime.day().month()), price: $0.price)
            }
        case .monthly:
            let grouped = Dictionary(grouping: sorted) {
                $0.date.formatted(.dateTime.year().month())
            }
            return grouped.keys.sorted().map { key in
                let avg = grouped[key]!.map(\.price).reduce(0, +) / Double(grouped[key]!.count)
                return ChartPoint(label: key, price: avg)
            }
        }
    }

    private func bestWeekdayToFill() -> String? {
        guard history.count >= 3 else { return nil }
        let grouped = Dictionary(grouping: history) {
            Calendar.current.component(.weekday, from: $0.date)
        }
        guard let best = grouped.min(by: {
            let avgA = $0.value.map(\.price).reduce(0, +) / Double($0.value.count)
            let avgB = $1.value.map(\.price).reduce(0, +) / Double($1.value.count)
            return avgA < avgB
        }) else { return nil }

        return Calendar.current.weekdaySymbols[best.key - 1]
    }

    private func applyNewLocation() {
        let trimmed = locationInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            userLocationText = trimmed
            stationDistances.removeAll()
            Task { await updateDistances() }
        }
        isEditingLocation = false
    }

    private func updateDistances() async {
        let geocoder = CLGeocoder()
        guard let userPlacemark = try? await geocoder.geocodeAddressString(userLocationText).first,
              let userLoc = userPlacemark.location else {
            return
        }
        userCoordinate = userLoc

        for row in liveRows {
            if stationDistances[row.address] != nil { continue }
            let query = "\(row.address), \(row.city), BC, Canada"
            if let placemark = try? await geocoder.geocodeAddressString(query).first,
               let loc = placemark.location {
                let km = userLoc.distance(from: loc) / 1000.0
                stationDistances[row.address] = km
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }

    private func openInGoogleMaps(_ row: GasStationRow) {
        let destination = "\(row.station), \(row.address), \(row.city), BC, Canada"
        guard let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }

        if let appURL = URL(string: "comgooglemaps://?daddr=\(encoded)&directionsmode=driving"),
           UIApplication.shared.canOpenURL(appURL) {
            openURL(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(encoded)&travelmode=driving") {
            openURL(webURL)
        }
    }
}

