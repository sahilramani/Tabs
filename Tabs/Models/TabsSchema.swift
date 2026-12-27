//
//  TabsSchema.swift
//  Tabs
//
//  Versioned SwiftData schema. Version 1 is the model as it shipped through
//  0.3.x. The next change to `Subscription` that lightweight migration can't
//  infer (a renamed property, a new non-optional field without a default, a
//  type change) adds a `SchemaV2` here plus a stage in `TabsMigrationPlan`,
//  instead of failing to open the store and losing the user's list.
//

import SwiftData

enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Subscription.self]
    }
}

enum TabsMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
