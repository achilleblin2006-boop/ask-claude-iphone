import AskProto
import EventKit
import UIKit

/// Exécute une `DeviceAction` sur l'iPhone (EventKit, Plans, Téléphone, Messages, Raccourcis).
enum PhoneActions {
    static func perform(_ action: DeviceAction) async -> (String, Bool) {
        switch action {
        case let .shortcut(name, input):
            var bits = "name=" + enc(name)
            if !input.isEmpty { bits += "&input=" + enc(input) }
            return await open(URL(string: "shortcuts://run-shortcut?\(bits)"), action.done)
        case let .reminder(title, due):
            return await reminder(title, due, done: action.done)
        case let .event(title, start, end):
            return await event(title, start, end, done: action.done)
        case let .maps(query):
            return await open(URL(string: "http://maps.apple.com/?q=" + enc(query)), action.done)
        case let .call(number):
            let digits = number.filter { $0.isNumber || $0 == "+" }
            return await open(URL(string: "tel:\(digits)"), action.done)
        case let .message(to, body):
            var s = "sms:"
            if !to.isEmpty { s += to.filter { $0.isNumber || $0 == "+" } }
            if !body.isEmpty { s += "&body=" + enc(body) }
            return await open(URL(string: s), action.done)
        }
    }

    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    private static func open(_ url: URL?, _ done: String) async -> (String, Bool) {
        guard let url else { return ("Error: invalid URL", true) }
        await MainActor.run { UIApplication.shared.open(url) }
        return (done, false)
    }

    private static func parseDate(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        if let d = f.date(from: s) { return d }
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    private static func reminder(_ title: String, _ due: String, done: String) async -> (String, Bool) {
        let store = EKEventStore()
        do {
            guard try await store.requestFullAccessToReminders() else {
                return ("Rappels refusés : autorise-les dans Réglages > Ask Claude.", true)
            }
        } catch {
            return ("Rappels indisponibles.", true)
        }
        guard let cal = store.defaultCalendarForNewReminders() else {
            return ("Aucun calendrier de rappels.", true)
        }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = cal
        if let date = parseDate(due) {
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        }
        do {
            try store.save(r, commit: true)
            return (done, false)
        } catch {
            return ("Impossible de créer le rappel.", true)
        }
    }

    private static func event(_ title: String, _ start: String, _ end: String, done: String) async -> (String, Bool) {
        let store = EKEventStore()
        do {
            guard try await store.requestWriteOnlyAccessToEvents() else {
                return ("Calendrier refusé : autorise-le dans Réglages > Ask Claude.", true)
            }
        } catch {
            return ("Calendrier indisponible.", true)
        }
        guard let cal = store.defaultCalendarForNewEvents else {
            return ("Aucun calendrier.", true)
        }
        guard let from = parseDate(start) else { return ("Error: missing event start", true) }
        let ev = EKEvent(eventStore: store)
        ev.title = title
        ev.startDate = from
        ev.endDate = parseDate(end) ?? from.addingTimeInterval(3600)
        ev.calendar = cal
        do {
            try store.save(ev, span: .thisEvent, commit: true)
            return (done, false)
        } catch {
            return ("Impossible de créer l'événement.", true)
        }
    }
}
