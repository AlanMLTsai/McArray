import Foundation

/// A single immutable snapshot shared by the displayed rows and insertion.
enum DateTimeFormats {
    static func entries(at date: Date, timeZone: TimeZone) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let year = c.year!, month = c.month!, day = c.day!, hour = c.hour!, minute = c.minute!
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        let western = "\(year)/\(two(month))/\(two(day))"
        let era = year >= 1912 ? "民國\(year - 1911)年" : "民國前\(1912 - year)年"
        let republic = "\(era)\(month)月\(day)日"
        let full = "\(two(hour)):\(two(minute))"
        let half = "\(hour < 12 ? "上午" : "下午") \(hour % 12 == 0 ? 12 : hour % 12):\(two(minute))"
        return [western, republic, full, half,
                "\(western) \(full)", "\(western) \(half)",
                "\(republic) \(full)", "\(republic) \(half)"]
    }
}
