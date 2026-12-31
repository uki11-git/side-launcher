import EventKit
import PhotosUI
import UIKit
import WebKit

/// 画面(calendar.html)を表示し、画面からの依頼(予定の読み書きなど)にこたえる。
/// 画面とのやり取りの決まりは Scriptable 版と同じ:
///   画面は依頼をためる → こちらが __take() で取り出す → 結果を __push(id, ok, data) で返す
final class CalendarViewController: UIViewController, WKNavigationDelegate, PHPickerViewControllerDelegate {
    private struct AppError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    private static let probe =
        "typeof __take === 'function' ? (__state() === 'ok' ? (__take() || '-') : 'bad') : 'dead'"

    private let store = EKEventStore()
    private var webView: WKWebView!
    private var calendars: [EKCalendar] = []
    private var cache: [String: EKEvent] = [:]
    private var pollTask: Task<Void, Never>?
    private var pageReady = false
    private var photoContinuation: CheckedContinuation<Any, Never>?
    private var backgroundedAt: Date?
    private var askedDay: Double?
    private var askedView: String?
    private let messageLabel = UILabel()

    // MARK: - 画面の準備

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let config = WKWebViewConfiguration()
        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        view.addSubview(webView)

        messageLabel.numberOfLines = 0
        messageLabel.textAlignment = .center
        messageLabel.textColor = .secondaryLabel
        messageLabel.font = .preferredFont(forTextStyle: .body)
        messageLabel.isHidden = true
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(messageLabel)
        NSLayoutConstraint.activate([
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            messageLabel.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(didOpenURL(_:)), name: .duoCalendarOpenURL, object: nil)

        Task { await start() }
    }

    private func start() async {
        var granted = false
        do {
            granted = try await store.requestFullAccessToEvents()
        } catch {
            granted = false
        }
        guard granted else {
            webView.isHidden = true
            messageLabel.isHidden = false
            messageLabel.text = "カレンダーを読めません。\n設定アプリでこのアプリのカレンダーへのアクセスを「フルアクセス」にしてください。"
            return
        }
        loadPage()
        startPolling()
    }

    @objc private func didEnterBackground() {
        backgroundedAt = Date()
    }

    @objc private func didBecomeActive() {
        // しばらく裏にいたあとは、予定と「今日」を新しくするために開き直す
        if let since = backgroundedAt, Date().timeIntervalSince(since) > 300, pageReady {
            loadPage()
        }
        backgroundedAt = nil
    }

    /// ウィジェットなどから duocal://open?day=<ミリ秒>&view=<week|day|list> で開かれたとき
    @objc private func didOpenURL(_ notification: Notification) {
        guard let url = notification.object as? URL,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return }
        if let text = items.first(where: { $0.name == "day" })?.value, let value = Double(text), value > 0 {
            askedDay = value
        }
        if let value = items.first(where: { $0.name == "view" })?.value, ["week", "day", "list"].contains(value) {
            askedView = value
        }
        if webView != nil, !webView.isHidden { loadPage() }
    }

    // MARK: - 画面に中身を入れる

    private func loadPage() {
        guard let url = Bundle.main.url(forResource: "calendar", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            webView.isHidden = true
            messageLabel.isHidden = false
            messageLabel.text = "画面のファイルが見つかりません。"
            return
        }
        calendars = store.calendars(for: .event)

        let base = askedDay.map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month], from: base)
        let year = parts.year ?? 2026
        let month = parts.month ?? 1
        // 見ている月の1年前から3年先まで(1回で読めるのは最長4年)
        let from = calendar.date(from: DateComponents(year: year - 1, month: month, day: 1)) ?? base
        let toStart = calendar.date(from: DateComponents(year: year + 3, month: month, day: 1)) ?? base
        let to = toStart.addingTimeInterval(-1)

        let boot: [String: Any] = [
            "calendars": calendars.map(calendarInfo),
            "settings": loadSettings(),
            "events": loadEvents(from: ms(from), to: ms(to)),
            "range": [ms(from), ms(to)],
            "day": askedDay.map { NSNumber(value: Int64($0)) } ?? NSNull(),
            "view": askedView ?? NSNull(),
            "log": [String](),
        ]
        askedDay = nil
        askedView = nil

        let page = html.replacingOccurrences(of: "/*__BOOT__*/", with: "window.__APP__ = " + safeJSON(boot) + ";")
        pageReady = false
        webView.loadHTMLString(page, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageReady = true
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // 画面の中身が消えたときは作り直す
        loadPage()
    }

    // MARK: - 画面とのやり取り

    private func eval(_ script: String) async -> Any? {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script) { result, _ in
                continuation.resume(returning: result)
            }
        }
    }

    private func pause(_ milliseconds: UInt64) async {
        try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var idle = 0
            var trouble = 0
            while !Task.isCancelled {
                guard let self else { return }
                if !self.pageReady || UIApplication.shared.applicationState != .active {
                    await self.pause(200)
                    continue
                }
                let raw = (await self.eval(Self.probe)) as? String ?? "dead"
                switch raw {
                case "dead":
                    trouble += 1
                    if trouble >= 10 {
                        trouble = 0
                        self.loadPage()
                    }
                    await self.pause(300)
                case "bad":
                    trouble += 1
                    if trouble == 1 { _ = await self.eval("__nudge()") }
                    await self.pause(300)
                case "-":
                    trouble = 0
                    idle += 1
                    await self.pause(idle > 60 ? 250 : 80)
                default:
                    trouble = 0
                    idle = 0
                    await self.answer(raw)
                }
            }
        }
    }

    private func answer(_ raw: String) async {
        guard let data = raw.data(using: .utf8),
              let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = (request["id"] as? NSNumber)?.intValue else { return }
        let type = request["type"] as? String ?? ""
        let payload = request["data"] as? [String: Any] ?? [:]

        var ok = true
        var result: Any = NSNull()
        do {
            result = try await handle(type: type, data: payload)
        } catch {
            ok = false
            result = error.localizedDescription
        }
        _ = await eval("__push(\(id), \(ok ? "true" : "false"), \(safeJSON(result))); \"ok\"")
    }

    private func handle(type: String, data: [String: Any]) async throws -> Any {
        switch type {
        case "load":
            guard let from = number(data["from"]), let to = number(data["to"]) else { throw AppError("期間の指定が正しくありません") }
            return loadEvents(from: from, to: to)
        case "save":
            try saveEvent(data)
            return true
        case "remove":
            try removeEvent(data)
            return true
        case "calColor":
            try setCalendarColor(data)
            return true
        case "settings":
            try saveSettings(data)
            return true
        case "bgPick":
            return await pickPhoto()
        case "bgSave":
            try saveBackground(data)
            return true
        case "bgLoad":
            return loadBackground()
        default:
            throw AppError("対応していない操作です")
        }
    }

    // MARK: - 予定

    private func loadEvents(from: Double, to: Double) -> [[String: Any]] {
        let predicate = store.predicateForEvents(
            withStart: Date(timeIntervalSince1970: from / 1000),
            end: Date(timeIntervalSince1970: to / 1000),
            calendars: nil)
        let list = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        cache.removeAll()
        return list.map { event in
            let key = (event.eventIdentifier ?? UUID().uuidString) + "@" + String(Int64(ms(event.startDate)))
            cache[key] = event
            return [
                "key": key,
                "title": event.title ?? "",
                "s": NSNumber(value: Int64(ms(event.startDate))),
                "e": NSNumber(value: Int64(ms(event.endDate))),
                "allDay": event.isAllDay,
                "cal": event.calendar.calendarIdentifier,
                "place": event.location ?? "",
                "memo": event.notes ?? "",
            ]
        }
    }

    private func cachedEvent(_ key: String) throws -> EKEvent {
        guard let event = cache[key] else { throw AppError("予定が見つかりません。画面を開き直してください") }
        return event
    }

    /// 繰り返しの予定を、どの範囲で変える・消すか(画面で選んだもの)
    private enum Scope: String {
        case one, future, all
    }

    /// 繰り返しの予定の、最初の回。見つからなければ nil
    private func firstOccurrence(of event: EKEvent) -> EKEvent? {
        guard let id = event.eventIdentifier else { return nil }
        return store.event(withIdentifier: id)
    }

    private func saveEvent(_ data: [String: Any]) throws {
        let key = (data["key"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let picked = try key.map(cachedEvent) ?? EKEvent(eventStore: store)
        guard let calendarId = data["cal"] as? String,
              let calendar = calendars.first(where: { $0.calendarIdentifier == calendarId }) else {
            throw AppError("カレンダーが見つかりません")
        }
        guard let start = number(data["s"]), let end = number(data["e"]) else { throw AppError("日時の指定が正しくありません") }
        let newStart = Date(timeIntervalSince1970: start / 1000)
        let newEnd = Date(timeIntervalSince1970: end / 1000)

        // 繰り返しの予定だったかは、書き換える前に見ておく
        let wasRepeating = key != nil && picked.hasRecurrenceRules
        // 範囲の指定がない繰り返しの予定は、いちばん影響の小さい「この予定のみ」として扱う
        let scope: Scope = wasRepeating ? ((data["scope"] as? String).flatMap(Scope.init(rawValue:)) ?? .one) : .one

        // 「すべての予定」のときは、最初の回を書き換える。日時は、選んだ回を動かした分だけ、同じようにずらす
        var event = picked
        var eventStart = newStart
        if scope == .all, let first = firstOccurrence(of: picked), first.hasRecurrenceRules {
            eventStart = first.startDate.addingTimeInterval(newStart.timeIntervalSince(picked.startDate))
            event = first
        }
        let eventEnd = eventStart.addingTimeInterval(newEnd.timeIntervalSince(newStart))

        event.title = data["title"] as? String ?? ""
        event.isAllDay = truthy(data["allDay"])
        event.startDate = eventStart
        event.endDate = eventEnd
        event.location = data["place"] as? String ?? ""
        event.notes = data["memo"] as? String ?? ""
        if key == nil || event.calendar?.calendarIdentifier != calendar.calendarIdentifier {
            event.calendar = calendar
        }

        // 「変更しない」(keep)のときは、繰り返しには触らない。
        // 繰り返しの予定の1回分だけを変えるときも、繰り返しの決まりは変えない
        if let rule = data["repeat"] as? [String: Any], let freq = rule["freq"] as? String, freq != "keep",
           !(wasRepeating && scope == .one) {
            if key != nil { event.recurrenceRules = nil }
            if freq != "none" { event.addRecurrenceRule(try recurrenceRule(rule)) }
        }

        try store.save(event, span: wasRepeating && scope != .one ? .futureEvents : .thisEvent, commit: true)
    }

    private func removeEvent(_ data: [String: Any]) throws {
        guard let key = data["key"] as? String else { throw AppError("予定が見つかりません。画面を開き直してください") }
        let picked = try cachedEvent(key)
        let scope: Scope = picked.hasRecurrenceRules ? ((data["scope"] as? String).flatMap(Scope.init(rawValue:)) ?? .one) : .one
        switch scope {
        case .one:
            try store.remove(picked, span: .thisEvent, commit: true)
        case .future:
            try store.remove(picked, span: .futureEvents, commit: true)
        case .all:
            // 最初の回から「これ以降すべて」を消すと、全部が消える
            try store.remove(firstOccurrence(of: picked) ?? picked, span: .futureEvents, commit: true)
        }
        cache[key] = nil
    }

    /// 画面から届いた繰り返しの決まりを、カレンダーの形式にする。
    /// r = { freq, every, end: never|date|count, until, count } に、次のどれかが付く
    ///   毎週: days [0〜6] / 毎月: by "dates", dates [1〜31] / 毎月: by "nth", nth, wd / 毎年: months [0〜11]
    private func recurrenceRule(_ r: [String: Any]) throws -> EKRecurrenceRule {
        let every = max(1, Int((number(r["every"]) ?? 1).rounded()))

        var end: EKRecurrenceEnd?
        switch r["end"] as? String {
        case "date":
            if let until = number(r["until"]) {
                end = EKRecurrenceEnd(end: Date(timeIntervalSince1970: (until + 86_399_000) / 1000))
            }
        case "count":
            end = EKRecurrenceEnd(occurrenceCount: max(1, Int((number(r["count"]) ?? 1).rounded())))
        default:
            break
        }

        let freq = r["freq"] as? String ?? ""
        let frequency: EKRecurrenceFrequency
        switch freq {
        case "daily": frequency = .daily
        case "weekly": frequency = .weekly
        case "monthly": frequency = .monthly
        case "yearly": frequency = .yearly
        default: throw AppError("この繰り返しは設定できません")
        }

        var daysOfWeek: [EKRecurrenceDayOfWeek]?
        var daysOfMonth: [NSNumber]?
        var months: [NSNumber]?
        var positions: [NSNumber]?
        let by = r["by"] as? String

        // 画面の曜日は 0 = 日曜 〜 6 = 土曜、月は 0〜11。カレンダー側は 1 始まり
        if freq == "weekly", let days = integers(r["days"]), !days.isEmpty {
            daysOfWeek = days.compactMap { EKWeekday(rawValue: $0 + 1) }.map { EKRecurrenceDayOfWeek($0) }
        } else if freq == "monthly", by == "dates", let dates = integers(r["dates"]), !dates.isEmpty {
            daysOfMonth = dates.map { NSNumber(value: $0) }
        } else if freq == "monthly", by == "nth", let nth = number(r["nth"]).map({ Int($0) }) {
            if (r["wd"] as? String) == "day" {
                daysOfMonth = [NSNumber(value: nth)]
            } else if let weekday = number(r["wd"]).flatMap({ EKWeekday(rawValue: Int($0) + 1) }) {
                daysOfWeek = [EKRecurrenceDayOfWeek(weekday)]
                positions = [NSNumber(value: nth)]
            }
        } else if freq == "yearly", let list = integers(r["months"]), !list.isEmpty {
            months = list.map { NSNumber(value: $0 + 1) }
        }

        if daysOfWeek != nil || daysOfMonth != nil || months != nil || positions != nil {
            return EKRecurrenceRule(
                recurrenceWith: frequency, interval: every,
                daysOfTheWeek: daysOfWeek, daysOfTheMonth: daysOfMonth, monthsOfTheYear: months,
                weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: positions, end: end)
        }
        return EKRecurrenceRule(recurrenceWith: frequency, interval: every, end: end)
    }

    // MARK: - カレンダー

    private func calendarInfo(_ calendar: EKCalendar) -> [String: Any] {
        let title = calendar.title
        let holiday = title.contains("祝日") || (calendar.isSubscribed && title.range(of: "holiday", options: .caseInsensitive) != nil)
        return [
            "id": calendar.calendarIdentifier,
            "title": title,
            "color": hexString(calendar.cgColor),
            "writable": calendar.allowsContentModifications,
            "holiday": holiday,
        ]
    }

    private func setCalendarColor(_ data: [String: Any]) throws {
        guard let id = data["id"] as? String,
              let calendar = calendars.first(where: { $0.calendarIdentifier == id }) else {
            throw AppError("カレンダーが見つかりません")
        }
        guard let text = data["color"] as? String, let color = color(fromHex: text) else {
            throw AppError("色の指定が正しくありません")
        }
        calendar.cgColor = color.cgColor
        do {
            try store.saveCalendar(calendar, commit: true)
        } catch {
            throw AppError("このカレンダーの色は変えられません")
        }
        // 本当に変わったかを読み直して確かめる
        calendars = store.calendars(for: .event)
        guard let again = calendars.first(where: { $0.calendarIdentifier == id }),
              hexString(again.cgColor).lowercased() == text.lowercased() else {
            throw AppError("このカレンダーの色は変えられません")
        }
    }

    // MARK: - 設定と背景の写真(アプリの中のファイルにしまう)

    private func fileURL(_ name: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
    }

    private func loadSettings() -> Any {
        guard let data = try? Data(contentsOf: fileURL("calendar-app-settings.json")),
              let value = try? JSONSerialization.jsonObject(with: data), value is [String: Any] else {
            return [String: Any]()
        }
        return value
    }

    private func saveSettings(_ settings: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: settings)
        try data.write(to: fileURL("calendar-app-settings.json"), options: .atomic)
    }

    private func saveBackground(_ value: [String: Any]) throws {
        let url = fileURL("calendar-app-bg.json")
        if let image = value["url"] as? String {
            let keep: [String: Any] = ["url": image, "lum": value["lum"] ?? NSNull()]
            try JSONSerialization.data(withJSONObject: keep).write(to: url, options: .atomic)
        } else if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func loadBackground() -> Any {
        guard let data = try? Data(contentsOf: fileURL("calendar-app-bg.json")),
              let value = try? JSONSerialization.jsonObject(with: data) else {
            return NSNull()
        }
        return value
    }

    /// 写真の一覧を開き、選んだ写真を小さくして画面に渡す。選ばずに閉じたら null
    private func pickPhoto() async -> Any {
        if photoContinuation != nil { return NSNull() }
        return await withCheckedContinuation { continuation in
            photoContinuation = continuation
            var config = PHPickerConfiguration()
            config.filter = .images
            config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            present(picker, animated: true)
        }
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            finishPhoto(NSNull())
            return
        }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            let image = object as? UIImage
            DispatchQueue.main.async {
                guard let self else { return }
                guard let image else {
                    self.finishPhoto(NSNull())
                    return
                }
                self.finishPhoto(self.dataURL(for: image) ?? NSNull())
            }
        }
    }

    private func finishPhoto(_ value: Any) {
        photoContinuation?.resume(returning: value)
        photoContinuation = nil
    }

    private func dataURL(for image: UIImage) -> String? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, 1500 / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let data = small.jpegData(compressionQuality: 0.85) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }

    // MARK: - 小さな道具

    private func ms(_ date: Date) -> Double {
        (date.timeIntervalSince1970 * 1000).rounded()
    }

    private func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private func integers(_ value: Any?) -> [Int]? {
        (value as? [Any])?.compactMap { number($0).map { Int($0) } }
    }

    private func truthy(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? false
    }

    private func hexString(_ color: CGColor?) -> String {
        guard let color else { return "#8e8e93" }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(cgColor: color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return "#8e8e93" }
        let part: (CGFloat) -> Int = { Int((max(0, min(1, $0)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", part(r), part(g), part(b))
    }

    private func color(fromHex text: String) -> UIColor? {
        guard text.count == 7, text.hasPrefix("#"), let value = UInt32(text.dropFirst(), radix: 16) else { return nil }
        return UIColor(
            red: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1)
    }

    /// 画面に埋め込む文字にする(HTML や JavaScript の中に置いても壊れない形)
    private func safeJSON(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
