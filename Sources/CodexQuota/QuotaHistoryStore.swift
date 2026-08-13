import CoreData
import Foundation

/// The time span queried by the menu-bar history chart.
enum QuotaHistoryRange: String, CaseIterable, Identifiable {
    case last24Hours = "24H"
    case last7Days = "7D"
    case last30Days = "30D"
    case lastYear = "1Y"

    /// Ranges currently exposed in the compact menu-bar panel. The one-year
    /// retention/query capability remains available to the store, but is hidden
    /// from the picker until the chart has a more suitable long-range layout.
    static let menuCases: [QuotaHistoryRange] = [
        .last24Hours,
        .last7Days,
        .last30Days
    ]

    var id: String { rawValue }

    var duration: TimeInterval {
        switch self {
        case .last24Hours:
            24 * 60 * 60
        case .last7Days:
            7 * 24 * 60 * 60
        case .last30Days:
            30 * 24 * 60 * 60
        case .lastYear:
            QuotaHistoryStore.retentionInterval
        }
    }
}

/// A credential-free value returned to the menu-bar presentation layer.
struct QuotaHistorySample: Equatable, Identifiable {
    let timestamp: Date
    let weeklyRemainingPercent: Int
    let weeklyUsedPercent: Int
    let resetAt: Date

    /// Timestamps are the public identity used by the chart. Core Data rows do
    /// not use this value as a unique key, so duplicate observations are kept.
    var id: Date { timestamp }
}

enum QuotaHistoryStoreError: Error, Equatable {
    /// A safe error for callers to use in UI state. Underlying Core Data errors
    /// intentionally never cross the repository boundary.
    case unavailable
}

@MainActor
protocol QuotaHistoryRepository: AnyObject {
    func append(weeklyWindow: QuotaWindow, at timestamp: Date) throws
    func fetch(range: QuotaHistoryRange, now: Date) throws -> [QuotaHistorySample]
}

@objc(QuotaHistoryManagedObject)
private final class QuotaHistoryManagedObject: NSManagedObject {
    @NSManaged var timestamp: Date
    @NSManaged var weeklyRemainingPercent: Int16
    @NSManaged var weeklyUsedPercent: Int16
    @NSManaged var resetAt: Date
}

/// A small Core Data repository for local weekly-quota observations.
///
/// The model is built in code so the history store does not need an `.xcdatamodeld`
/// resource. The production store is an SQLite file in the existing App Group;
/// tests can use `inMemory()` and never touch the user's application data.
@MainActor
final class QuotaHistoryStore: QuotaHistoryRepository {
    static let appGroupIdentifier = QuotaSnapshotStore.appGroupIdentifier
    nonisolated static let retentionInterval: TimeInterval = 365 * 24 * 60 * 60

    private static let storeFileName = "QuotaHistory.sqlite"
    private static let entityName = "QuotaHistoryPoint"

    private let context: NSManagedObjectContext

    init() throws {
        let fileManager = FileManager.default
        guard let containerURL = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier
        ) else {
            throw QuotaHistoryStoreError.unavailable
        }

        let directoryURL = containerURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        } catch {
            throw QuotaHistoryStoreError.unavailable
        }

        let storeURL = directoryURL.appendingPathComponent(Self.storeFileName)
        do {
            context = try Self.makeContext(storeType: NSSQLiteStoreType, storeURL: storeURL)
        } catch {
            throw QuotaHistoryStoreError.unavailable
        }
    }

    /// Creates an isolated in-memory repository for unit tests and previews.
    static func inMemory() throws -> QuotaHistoryStore {
        do {
            return try QuotaHistoryStore(
                context: Self.makeContext(storeType: NSInMemoryStoreType, storeURL: nil)
            )
        } catch {
            throw QuotaHistoryStoreError.unavailable
        }
    }

    private init(context: NSManagedObjectContext) {
        self.context = context
    }

    func append(weeklyWindow: QuotaWindow, at timestamp: Date) throws {
        do {
            let point = QuotaHistoryManagedObject(context: context)
            point.timestamp = timestamp
            point.weeklyUsedPercent = Int16(weeklyWindow.usedPercent)
            point.weeklyRemainingPercent = Int16(weeklyWindow.remainingPercent)
            point.resetAt = weeklyWindow.resetAt

            try prune(before: timestamp.addingTimeInterval(-Self.retentionInterval))
            if context.hasChanges {
                try context.save()
            }
        } catch {
            context.rollback()
            throw QuotaHistoryStoreError.unavailable
        }
    }

    func fetch(range: QuotaHistoryRange, now: Date) throws -> [QuotaHistorySample] {
        do {
            try prune(before: now.addingTimeInterval(-Self.retentionInterval))
            if context.hasChanges {
                try context.save()
            }

            let request = NSFetchRequest<QuotaHistoryManagedObject>(entityName: Self.entityName)
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "timestamp >= %@", now.addingTimeInterval(-range.duration) as NSDate),
                NSPredicate(format: "timestamp <= %@", now as NSDate)
            ])
            request.sortDescriptors = [NSSortDescriptor(key: #keyPath(QuotaHistoryManagedObject.timestamp), ascending: true)]

            return try context.fetch(request).map { point in
                QuotaHistorySample(
                    timestamp: point.timestamp,
                    weeklyRemainingPercent: Int(point.weeklyRemainingPercent),
                    weeklyUsedPercent: Int(point.weeklyUsedPercent),
                    resetAt: point.resetAt
                )
            }
        } catch {
            throw QuotaHistoryStoreError.unavailable
        }
    }

    private func prune(before cutoff: Date) throws {
        let request = NSFetchRequest<QuotaHistoryManagedObject>(entityName: Self.entityName)
        request.predicate = NSPredicate(format: "timestamp < %@", cutoff as NSDate)
        let oldPoints = try context.fetch(request)
        oldPoints.forEach(context.delete)
    }

    private static func makeContext(
        storeType: String,
        storeURL: URL?
    ) throws -> NSManagedObjectContext {
        let container = NSPersistentContainer(name: "QuotaHistory", managedObjectModel: makeModel())
        let coordinator = container.persistentStoreCoordinator
        try coordinator.addPersistentStore(
            ofType: storeType,
            configurationName: nil,
            at: storeURL,
            options: [
                NSMigratePersistentStoresAutomaticallyOption: true,
                NSInferMappingModelAutomaticallyOption: true
            ]
        )

        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private static func makeModel() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()
        let entity = NSEntityDescription()
        entity.name = Self.entityName
        entity.managedObjectClassName = NSStringFromClass(QuotaHistoryManagedObject.self)

        let timestamp = NSAttributeDescription()
        timestamp.name = #keyPath(QuotaHistoryManagedObject.timestamp)
        timestamp.attributeType = .dateAttributeType
        timestamp.isOptional = false

        let weeklyRemainingPercent = NSAttributeDescription()
        weeklyRemainingPercent.name = #keyPath(QuotaHistoryManagedObject.weeklyRemainingPercent)
        weeklyRemainingPercent.attributeType = .integer16AttributeType
        weeklyRemainingPercent.isOptional = false

        let weeklyUsedPercent = NSAttributeDescription()
        weeklyUsedPercent.name = #keyPath(QuotaHistoryManagedObject.weeklyUsedPercent)
        weeklyUsedPercent.attributeType = .integer16AttributeType
        weeklyUsedPercent.isOptional = false

        let resetAt = NSAttributeDescription()
        resetAt.name = #keyPath(QuotaHistoryManagedObject.resetAt)
        resetAt.attributeType = .dateAttributeType
        resetAt.isOptional = false

        entity.properties = [timestamp, weeklyRemainingPercent, weeklyUsedPercent, resetAt]
        entity.indexes = [
            NSFetchIndexDescription(
                name: "timestampIndex",
                elements: [NSFetchIndexElementDescription(property: timestamp, collationType: .binary)]
            )
        ]
        model.entities = [entity]
        return model
    }
}
