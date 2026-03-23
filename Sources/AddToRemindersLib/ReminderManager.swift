import EventKit

class ReminderManager {
    private let eventStore = EKEventStore()

    /// Request access to Reminders. Call on app launch.
    func requestAccess(completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToReminders { granted, error in
                if let error = error {
                    print("Reminders access error: \(error)")
                }
                completion(granted)
            }
        } else {
            eventStore.requestAccess(to: .reminder) { granted, error in
                if let error = error {
                    print("Reminders access error: \(error)")
                }
                completion(granted)
            }
        }
    }

    /// Create a reminder from a ParsedReminder.
    /// Returns a formatted success message or throws on failure.
    func createReminder(from parsed: ParsedReminder) throws -> String {
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = parsed.title
        reminder.notes = parsed.notes

        // Find the target calendar (list)
        var usedFallback = false
        if let listName = parsed.list {
            let calendars = eventStore.calendars(for: .reminder)
            if let match = calendars.first(where: { $0.title.lowercased() == listName.lowercased() }) {
                reminder.calendar = match
            } else {
                reminder.calendar = eventStore.defaultCalendarForNewReminders()
                usedFallback = true
            }
        } else {
            reminder.calendar = eventStore.defaultCalendarForNewReminders()
        }

        // Set due date and alarm
        if let dueDate = parsed.dueDate {
            let calendar = Calendar.current
            reminder.dueDateComponents = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: dueDate
            )
            let alarm = EKAlarm(absoluteDate: dueDate)
            reminder.addAlarm(alarm)
        }

        try eventStore.save(reminder, commit: true)

        // Build success message
        var message = "Added: \(parsed.title)"
        if let dueDate = parsed.dueDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d, h:mm a"
            message += " (\(formatter.string(from: dueDate)))"
        }
        if usedFallback, let listName = parsed.list {
            message += " (list \"\(listName)\" not found, used default)"
        }
        return message
    }
}
