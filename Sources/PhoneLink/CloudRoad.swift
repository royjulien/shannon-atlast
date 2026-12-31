import CloudKit
import Foundation

/// The long road: a place of its own in your iCloud, for each phone. It works from anywhere, and there's no server of
/// ours in it. Both ends have to be signed in with the same Apple Account.
public actor CloudRoad {
    public static let container = "iCloud.com.julienroy.shannon"

    public enum Trouble: Error, Equatable, Sendable {
        /// Not signed in to iCloud, or not allowed.
        case noAccount
        /// The phone (or the Mac) was disconnected: its place is gone.
        case gone
        /// iCloud asks to wait this long.
        case wait(TimeInterval)
        /// What it had read is too old to go on from.
        case old
        case other(String)
    }

    private enum Name { static let page = "Page", order = "Order", news = "News", number = "number", body = "body", file = "file", kind = "kind" }
    /// CloudKit takes a megabyte in a record; more than this goes as a file.
    private static let fits = 700_000

    public let pair: UUID
    private let zone: CKRecordZone.ID
    private let database: CKDatabase
    private let cloud: CKContainer
    private var token: CKServerChangeToken?
    private let folder = FileManager.default.temporaryDirectory.appending(path: "PhoneLink", directoryHint: .isDirectory)

    /// The app has to be signed for iCloud: `CKContainer` stops one that isn't.
    public init(pair: UUID) {
        self.pair = pair
        zone = CKRecordZone.ID(zoneName: "phone-" + pair.uuidString)
        cloud = CKContainer(identifier: Self.container)
        database = cloud.privateCloudDatabase
    }

    public static func hasAccount() async -> Bool { (try? await CKContainer(identifier: container).accountStatus()) == .available }

    // MARK: Its place

    public func make() async throws {
        try await tried { _ = try await self.database.modifyRecordZones(saving: [CKRecordZone(zoneID: self.zone)], deleting: []) }
    }

    /// Everything in it goes, and the other end finds it gone.
    public func remove() async throws {
        try await tried { _ = try await self.database.modifyRecordZones(saving: [], deleting: [self.zone]) }
    }

    // MARK: Sending

    public func send(_ parcel: Parcel) async throws {
        let record = CKRecord(recordType: parcel.kind == .order ? Name.order : Name.page, recordID: id(parcel.kind == .order ? "order-" + parcel.name : parcel.name))
        record[Name.number] = parcel.number
        var file: URL?
        if parcel.body.count > Self.fits {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: UUID().uuidString)
            try parcel.body.write(to: url)
            record[Name.file] = CKAsset(fileURL: url)
            file = url
        } else {
            record[Name.body] = parcel.body
        }
        defer { if let file { try? FileManager.default.removeItem(at: file) } }
        try await save([record])
    }

    /// The Mac has done these: they needn't stay.
    public func clear(orders ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        let old = ids.map { id("order-" + $0.uuidString) }
        try await tried { _ = try await self.database.modifyRecords(saving: [], deleting: old, savePolicy: .allKeys, atomically: false) }
    }

    private func save(_ records: [CKRecord]) async throws {
        try await tried {
            let (saved, _) = try await self.database.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false)
            for case .failure(let error) in saved.values { throw error }
        }
    }

    // MARK: Reading

    /// What came since the last look. `mine`: pages this end writes itself, which come back too.
    public func look(mine: Set<String>) async throws -> [Parcel] {
        var parcels: [Parcel] = [], more = true
        while more {
            let since = token
            let page: (modificationResultsByID: [CKRecord.ID: Result<CKDatabase.RecordZoneChange.Modification, any Error>],
                       deletions: [CKDatabase.RecordZoneChange.Deletion], changeToken: CKServerChangeToken, moreComing: Bool)
            do { page = try await tried { try await self.database.recordZoneChanges(inZoneWith: self.zone, since: since) } }
            catch Trouble.old where since != nil { token = nil; continue } // iCloud forgot where it was: from the start
            for case .success(let change) in page.modificationResultsByID.values {
                if let parcel = parcel(change.record), !mine.contains(parcel.name) { parcels.append(parcel) }
            }
            token = page.changeToken
            more = page.moreComing
        }
        return parcels
    }

    /// Reads everything again at the next look.
    public func forget() { token = nil }

    private func parcel(_ record: CKRecord) -> Parcel? {
        let name = record.recordID.recordName
        guard let number = record[Name.number] as? Int64 else { return nil }
        guard let body = record[Name.body] as? Data ?? (record[Name.file] as? CKAsset)?.fileURL.flatMap({ try? Data(contentsOf: $0) }) else { return nil }
        if name == Self.join { return Parcel(pair: pair, kind: .join, name: name, number: number, body: body) }
        if record.recordType == Name.order { return Parcel(pair: pair, kind: .order, name: String(name.dropFirst("order-".count)), number: number, body: body) }
        return Parcel(pair: pair, kind: .page, name: name, number: number, body: body)
    }

    static let join = "join"

    // MARK: News, which iCloud tells the phone about by itself

    public enum Kind: String, CaseIterable, Sendable { case needsYou, done }

    /// The Mac's: a chat needs you, or is done. iCloud's notification says no more than that, since it can't be sealed:
    /// what it's about is in a page of its own beside it, which only the phone can read.
    public func tell(_ kind: Kind, _ note: Parcel, at now: Date = Date()) async throws {
        let record = CKRecord(recordType: Name.news, recordID: id("news-" + note.name.dropFirst(Parcel.note.count)))
        record[Name.kind] = kind.rawValue
        // First: the notification comes as soon as the other one is there.
        try await send(note)
        told.append((id(note.name), now))
        try await save([record])
        told.append((record.recordID, now))
        // The notification has long been shown.
        let old = told.filter { now.timeIntervalSince($0.at) > 3600 }.map(\.id)
        guard !old.isEmpty else { return }
        told.removeAll { old.contains($0.id) }
        _ = try? await database.modifyRecords(saving: [], deleting: old, savePolicy: .allKeys, atomically: false)
    }
    private var told: [(id: CKRecord.ID, at: Date)] = []

    /// The phone's, as a notification comes: the page that goes with it.
    public func note(of notification: [AnyHashable: Any]) async throws -> Parcel? {
        guard let query = CKNotification(fromRemoteNotificationDictionary: notification) as? CKQueryNotification, let news = query.recordID,
              news.zoneID.zoneName == zone.zoneName, news.recordName.hasPrefix("news-") else { return nil }
        let note = id(Parcel.note + news.recordName.dropFirst("news-".count))
        return parcel(try await tried { try await self.database.record(for: note) })
    }
    /// The pair it's for.
    public static func pair(of notification: [AnyHashable: Any]) -> UUID? {
        ((CKNotification(fromRemoteNotificationDictionary: notification) as? CKQueryNotification)?.recordID?.zoneID.zoneName).flatMap { UUID(uuidString: String($0.dropFirst("phone-".count))) }
    }

    /// The phone's: what it wants to be told, in its words.
    public func subscribe(_ words: [Kind: String]) async throws {
        var wanted: [CKSubscription] = [], unwanted: [CKSubscription.ID] = []
        for news in Kind.allCases {
            let id = "\(news.rawValue)-\(pair.uuidString)"
            guard let text = words[news] else { unwanted.append(id); continue }
            let subscription = CKQuerySubscription(recordType: Name.news, predicate: NSPredicate(format: "%K == %@", Name.kind, news.rawValue),
                                                   subscriptionID: id, options: .firesOnRecordCreation)
            subscription.zoneID = zone
            let shown = CKSubscription.NotificationInfo()
            shown.alertBody = text
            // One that's done can wait: no sound.
            if news == .needsYou { shown.soundName = "default" }
            shown.shouldSendMutableContent = true // the iPhone puts the question in it (`NewsService`)
            shown.category = news.rawValue
            subscription.notificationInfo = shown
            wanted.append(subscription)
        }
        try await tried { [wanted, unwanted] in
            let (saved, _) = try await self.database.modifySubscriptions(saving: wanted, deleting: unwanted)
            for case .failure(let error) in saved.values { throw error }
        }
    }

    /// Either end's: iCloud wakes it when something changes, without a word to you.
    public func listen(as end: Pair.End) async throws {
        let subscription = CKRecordZoneSubscription(zoneID: zone, subscriptionID: "changes-\(end.rawValue)-\(pair.uuidString)")
        let quiet = CKSubscription.NotificationInfo()
        quiet.shouldSendContentAvailable = true
        subscription.notificationInfo = quiet
        try await tried {
            let (saved, _) = try await self.database.modifySubscriptions(saving: [subscription], deleting: [])
            for case .failure(let error) in saved.values { throw error }
        }
    }

    // MARK: Trouble

    private func id(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zone) }

    private func tried<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        do { return try await work() } catch let error as CKError { throw Self.plain(error) } catch let error as Trouble { throw error } catch { throw Trouble.other(error.localizedDescription) }
    }

    private static func plain(_ error: CKError) -> Trouble {
        switch error.code {
        case .notAuthenticated, .accountTemporarilyUnavailable, .managedAccountRestricted: return .noAccount
        case .zoneNotFound, .userDeletedZone: return .gone
        case .changeTokenExpired: return .old
        case .requestRateLimited, .zoneBusy, .serviceUnavailable: return .wait(error.retryAfterSeconds ?? 5)
        case .partialFailure:
            let inside = error.partialErrorsByItemID?.values.compactMap { $0 as? CKError }.map(plain) ?? []
            return inside.contains(.gone) ? .gone : inside.first ?? .other(error.localizedDescription)
        default: return .other(error.localizedDescription)
        }
    }
}

public extension CloudRoad {
    /// The phone's first word, in a place it makes itself.
    func join(_ body: Data, number: Int64) async throws {
        try await make()
        try await send(Parcel(pair: pair, kind: .join, name: Self.join, number: number, body: body))
    }
}
