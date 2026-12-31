import UserNotifications

extension News {
    /// Its words and its answers, in the notification that only said there was something.
    func put(in content: UNMutableNotificationContent, hides: Bool) async {
        content.userInfo["chat"] = chat.uuidString
        content.threadIdentifier = chat.uuidString
        // One that's done waits in the list: it lights no screen and makes no sound.
        if isDone { content.interruptionLevel = .passive; content.sound = nil }
        guard !hides else { return }
        (content.title, content.subtitle, content.body) = (title, place, body)
        guard let question, !question.onMac, !answers.isEmpty || (question.options.isEmpty && question.takesWords) else { return }

        content.userInfo["question"] = question.id.uuidString
        content.userInfo["labels"] = Dictionary(answers.map { (String($0.id), $0.label) }) { first, _ in first }
        // Only to who can unlock the iPhone.
        var actions = answers.map { UNNotificationAction(identifier: "pick \($0.id)", title: $0.short, options: .authenticationRequired) }
        if question.takesWords {
            actions.append(UNTextInputNotificationAction(identifier: "answer", title: answers.isEmpty ? "Answer" : "Something else", options: .authenticationRequired, textInputButtonTitle: "Send", textInputPlaceholder: "Your answer"))
        }
        let category = UNNotificationCategory(identifier: "ask " + question.id.uuidString, actions: actions, intentIdentifiers: [])
        let center = UNUserNotificationCenter.current()
        // Each question has its own answers: those of notifications that are gone go too.
        let there = Set(await center.deliveredNotifications().map(\.request.content.categoryIdentifier))
        center.setNotificationCategories(await center.notificationCategories().filter { there.contains($0.identifier) }.union([category]))
        _ = await center.notificationCategories() // it has them by now
        content.categoryIdentifier = category.identifier
    }
}
