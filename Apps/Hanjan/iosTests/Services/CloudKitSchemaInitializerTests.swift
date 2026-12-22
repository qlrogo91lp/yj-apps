#if DEBUG
    import CoreData
    @testable import Hanjan
    import Testing

    struct CloudKitSchemaInitializerTests {
        @Test func modelCoversEveryRecordAndRelationship() throws {
            let model = try #require(CloudKitSchemaInitializer.makeModel())

            #expect(CloudKitSchemaInitializer.recordTypeNames(in: model) == [
                "CD_CompanionRecord", "CD_DrinkKindRecord", "CD_EntryRecord", "CD_SessionRecord",
            ])
            let session = try #require(model.entitiesByName["SessionRecord"])
            #expect(Set(session.relationshipsByName.keys) == ["entries", "companions"])
        }
    }
#endif
