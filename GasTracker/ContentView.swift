import SwiftUI
import SwiftData
import Charts

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GasPriceEntry.date, order: .reverse) private var history: [GasPriceEntry]

    @State private var liveRows: [GasStationRow] = []
    @State private var statusText = "Đang tải..."
    @State private var reloadTrigger = UUID()
    @State private var showWebView = false
    @State private var chartMode: ChartMode = .daily

    enum ChartMode: String, CaseIterable {
        case daily = "Theo ngày"
        case monthly = "Theo tháng"
    }

    private let targetURL = URL(string: "https://www.richmond-news.com/gas-prices")!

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

    private var liveTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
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
                .padding(.vertical, 6)

                if showWebView {
                    GasWebFetcher(
                        url: targetURL,
                        reloadTrigger: reloadTrigger,
                        onDataExtracted: { rows in
                            liveRows = rows
                            saveLowestIfNeeded(rows)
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
                        },
                        onStatusChange: { statusText = $0 }
                    )
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                }

                List(liveRows) { row in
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

                        Text(row.time)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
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
            .navigationTitle("Giá xăng Richmond")
            .toolbar {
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
}

