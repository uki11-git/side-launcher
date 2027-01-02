import Foundation

/// 裏で動き続けていたかどうかの記録。止まったと思われるときの時刻と理由を、新しい順に残す
enum MonitorLog
{
    private static let entriesKey = "monitorLogEntries"
    private static let aliveKey = "monitorLastAlive"
    private static let terminatedKey = "monitorDidTerminate"
    private static let buildKey = "monitorBuild"
    private static var defaults: UserDefaults { return .standard }
    
    static var entries: [String] {
        return self.defaults.stringArray(forKey: self.entriesKey) ?? []
    }
    
    /// 起動したときに呼ぶ。前回どのように終わったかを推し量って残す
    static func didLaunch(byLocation: Bool)
    {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let now = Date()
        
        if let last = self.defaults.object(forKey: self.aliveKey) as? Date
        {
            // systemUptime はスリープ中に止まるので、スリープ中も進む時計で起動時刻を求める
            let uptime = TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
            let bootDate = now.addingTimeInterval(-uptime)
            let reason: String
            if self.defaults.string(forKey: self.buildKey) != build { reason = "アプリの更新" }
            else if self.defaults.bool(forKey: self.terminatedKey) { reason = "終了の合図あり(強制終了など)" }
            else if bootDate > last { reason = "iPhoneの再起動" }
            else { reason = "合図なし(上へ払って終了、iOSによる停止、クラッシュのどれか)" }
            self.add("\(self.text(last)) に停止、\(self.text(now)) に\(byLocation ? "自動で" : "")起動: \(reason)")
        }
        
        self.defaults.set(build, forKey: self.buildKey)
        self.defaults.set(false, forKey: self.terminatedKey)
        self.defaults.set(now, forKey: self.aliveKey)
    }
    
    /// 動いている間、定期的に呼ぶ。前回から間が空いていたら、止まっていたとみなして残す
    static func isAlive(expectedInterval: TimeInterval)
    {
        let now = Date()
        if let last = self.defaults.object(forKey: self.aliveKey) as? Date
        {
            let gap = now.timeIntervalSince(last)
            if gap > expectedInterval * 2
            {
                self.add("\(self.text(last)) から \(Int(gap))秒、一時停止(アプリは終了していない)")
            }
        }
        self.defaults.set(now, forKey: self.aliveKey)
    }
    
    private static var didOpen = false
    
    /// 画面を開いたときに呼ぶ。起動してから最初の1回だけ残す(裏で起動したのか、自分で開いたのかを見分けるため)
    static func didOpenScreen()
    {
        guard !self.didOpen else { return }
        self.didOpen = true
        self.add("\(self.text(Date())) に、起動後はじめて画面を開いた")
    }
    
    /// 画面を開いたときに、コピーの中身を読み直したら呼ぶ(「○○からペースト」が出る場面)。理由を調べるための回数も残す
    static func didReadPasteboard(changes: Int?, saves: Int)
    {
        let count = changes.map { "コピー\($0)回" } ?? "コピーの回数は不明"
        self.add("\(self.text(Date())) に、開いたとき読み直した(\(count)、保存\(saves)回)")
    }
    
    /// ショートカットの「見張りを再開」で呼ばれたときに残す
    static func didResumeFromShortcut()
    {
        self.add("\(self.text(Date())) に、ショートカットから見張りを再開した")
    }
    
    static func willTerminate()
    {
        self.defaults.set(Date(), forKey: self.aliveKey)
        self.defaults.set(true, forKey: self.terminatedKey)
    }
    
    private static func add(_ entry: String)
    {
        self.defaults.set(Array(([entry] + self.entries).prefix(40)), forKey: self.entriesKey)
    }
    
    private static func text(_ date: Date) -> String
    {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "M/d HH:mm:ss"
        return formatter.string(from: date)
    }
}
