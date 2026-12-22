#if DEBUG
    import CoreData
    import Foundation
    @testable import Hanjan
    import SwiftData
    import Testing

    struct CloudKitSchemaInitializerTests {
        @Test func modelCoversEveryRecordFieldAndRelationship() throws {
            let model = try #require(CloudKitSchemaInitializer.makeModel())

            #expect(CloudKitSchemaInitializer.recordTypeNames(in: model) == [
                "CD_CompanionRecord", "CD_DrinkKindRecord", "CD_EntryRecord", "CD_SessionRecord",
            ])
            #expect(Dictionary(uniqueKeysWithValues: model.entities.map { entity in
                (entity.name ?? "", entity.attributesByName.mapValues(\.attributeType))
            }) == [
                "CompanionRecord": ["id": .UUIDAttributeType, "name": .stringAttributeType],
                "DrinkKindRecord": [
                    "id": .UUIDAttributeType, "name": .stringAttributeType, "abv": .doubleAttributeType,
                    "volumeML": .doubleAttributeType, "isPreset": .booleanAttributeType, "sortOrder": .integer64AttributeType,
                ],
                "EntryRecord": [
                    "id": .UUIDAttributeType, "kindId": .UUIDAttributeType, "kindName": .stringAttributeType,
                    "alcoholGrams": .doubleAttributeType, "loggedAt": .dateAttributeType, "source": .stringAttributeType,
                    "isToastOnly": .booleanAttributeType,
                ],
                "SessionRecord": [
                    "id": .UUIDAttributeType, "startedAt": .dateAttributeType, "endedAt": .dateAttributeType,
                    "limit": .doubleAttributeType, "toastOnlyCount": .integer64AttributeType, "latitude": .doubleAttributeType,
                    "longitude": .doubleAttributeType, "placeName": .stringAttributeType, "condition": .integer64AttributeType,
                    "memo": .stringAttributeType, "totalGrams": .doubleAttributeType,
                    "removedEntryIdsText": .stringAttributeType, "mergedSessionIdsText": .stringAttributeType,
                ],
            ])
            #expect(names(in: model) { Set($0.relationshipsByName.keys) } == [
                "CompanionRecord": ["sessions"],
                "DrinkKindRecord": [],
                "EntryRecord": ["session"],
                "SessionRecord": ["entries", "companions"],
            ])
        }

        /// Production 배포 뒤에는 필드의 암호화 여부를 바꿀 수 없다.
        @Test func encryptsOnlySensitiveFields() throws {
            let model = try #require(CloudKitSchemaInitializer.makeModel())

            #expect(names(in: model) { entity in
                Set(entity.attributesByName.values.filter(\.allowsCloudEncryption).map(\.name))
            } == [
                "CompanionRecord": ["name"],
                "DrinkKindRecord": [],
                "EntryRecord": [],
                "SessionRecord": ["latitude", "longitude", "placeName", "condition", "memo"],
            ])
        }

        @MainActor @Test func versionHashesMatchAppStore() throws {
            let model = try #require(CloudKitSchemaInitializer.makeModel())
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("app.store")
            let schema = Schema(HanjanSchema.models)
            let container = try ModelContainer(
                for: schema,
                configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            )

            try withExtendedLifetime(container) {
                let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
                let hashes = try #require(metadata[NSStoreModelVersionHashesKey] as? [String: Data])
                #expect(hashes == model.entityVersionHashesByName)
            }
        }

        private func names(
            in model: NSManagedObjectModel,
            _ pick: (NSEntityDescription) -> Set<String>
        ) -> [String: Set<String>] {
            Dictionary(uniqueKeysWithValues: model.entities.map { ($0.name ?? "", pick($0)) })
        }
    }
#endif
