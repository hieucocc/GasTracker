import SwiftUI
import WebKit

struct GasWebFetcher: UIViewRepresentable {
    let url: URL
    let reloadTrigger: UUID
    var onDataExtracted: ([GasStationRow]) -> Void
    var onStatusChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDataExtracted: onDataExtracted, onStatusChange: onStatusChange)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            context.coordinator.didExtract = false
            onStatusChange("Đang tải trang...")
            webView.load(URLRequest(url: url))
        }
    }

    class Coordinator: NSObject, WKNavigationDelegate {
        var lastReloadTrigger: UUID?
        var didExtract = false
        let onDataExtracted: ([GasStationRow]) -> Void
        let onStatusChange: (String) -> Void

        init(onDataExtracted: @escaping ([GasStationRow]) -> Void, onStatusChange: @escaping (String) -> Void) {
            self.onDataExtracted = onDataExtracted
            self.onStatusChange = onStatusChange
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onStatusChange("Đang đọc bảng giá...")
            pollForTable(in: webView, attemptsLeft: 10)
        }

        private func pollForTable(in webView: WKWebView, attemptsLeft: Int) {
            guard !didExtract, attemptsLeft > 0 else { return }

            let js = """
            (function() {
                const rows = [];
                const tables = document.querySelectorAll('table');
                for (const table of tables) {
                    const trs = table.querySelectorAll('tr');
                    for (const tr of trs) {
                        const tds = tr.querySelectorAll('td');
                        if (tds.length >= 5) {
                            const price = parseFloat(tds[0].innerText.trim());
                            if (!isNaN(price)) {
                                rows.push({
                                    price: price,
                                    station: tds[1].innerText.trim(),
                                    address: tds[2].innerText.trim(),
                                    city: tds[3].innerText.trim(),
                                    time: tds[4].innerText.trim()
                                });
                            }
                        }
                    }
                }
                return JSON.stringify(rows);
            })();
            """

            webView.evaluateJavaScript(js) { [weak self] result, error in
                guard let self else { return }
                if let jsonString = result as? String,
                   let data = jsonString.data(using: .utf8),
                   let rows = try? JSONDecoder().decode([GasStationRow].self, from: data),
                   !rows.isEmpty {
                    self.didExtract = true
                    DispatchQueue.main.async {
                        self.onStatusChange("Đã lấy \(rows.count) trạm")
                        self.onDataExtracted(rows)
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        self.pollForTable(in: webView, attemptsLeft: attemptsLeft - 1)
                    }
                }
            }
        }
    }
}

