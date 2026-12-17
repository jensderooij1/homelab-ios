import Foundation

extension Date {
    /// Relatieve tijd in het Nederlands: "zojuist", "5 min geleden", "3 uur geleden",
    /// "gisteren", "4 dagen geleden", daarna "12 dec" / "12 dec 2025". Toekomst: "over 5 min".
    func relativeDutch(now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(self)
        let future = seconds < 0
        let s = abs(seconds)
        func phrase(_ t: String) -> String { future ? "over \(t)" : "\(t) geleden" }
        if s < 45 { return future ? "zo meteen" : "zojuist" }
        if s < 3600 { return phrase("\(max(1, Int((s / 60).rounded()))) min") }
        if s < 86_400 { return phrase("\(Int(s / 3600)) uur") }
        let cal = Calendar.current
        let days = abs(cal.dateComponents([.day], from: cal.startOfDay(for: self), to: cal.startOfDay(for: now)).day ?? 0)
        if days == 1 { return future ? "morgen" : "gisteren" }
        if days < 7 { return phrase("\(days) dagen") }
        return shortDutch(includeYear: !cal.isDate(self, equalTo: now, toGranularity: .year))
    }

    /// "12 dec" of "12 dec 2025".
    func shortDutch(includeYear: Bool = false) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "nl_NL")).day().month(.abbreviated)
        return formatted(includeYear ? style.year() : style)
    }

    /// "16 dec 2026 om 14:05".
    func fullDutch() -> String {
        let d = formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "nl_NL")))
        let t = formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "nl_NL")))
        return "\(d) om \(t)"
    }
}

extension BinaryInteger {
    /// "1,2 GB" (decimaal, Nederlandse notatie).
    var formattedBytes: String { Formatters.bytes(Int64(self)) }
}

extension Double {
    /// "1,2 GB" (decimaal, Nederlandse notatie).
    var formattedBytes: String { Formatters.bytes(Int64(self)) }
}

enum Formatters {
    static func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file))
    }

    /// "€ 1.234,56"
    static func euro(_ amount: Double) -> String {
        amount.formatted(.currency(code: "EUR").locale(Locale(identifier: "nl_NL")))
    }

    /// "42%" (0.42 → "42%")
    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "nl_NL")))
    }
}
