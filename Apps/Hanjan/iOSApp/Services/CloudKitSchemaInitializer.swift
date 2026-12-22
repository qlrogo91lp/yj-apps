#if DEBUG
    import CoreData
    import Foundation
    import SwiftData

    /// 개발 빌드 전용. 미러링은 값을 써 본 필드만 CloudKit 스키마에 만들기 때문에, Production 배포 전에 한 번 돌려
    /// `HanjanSchema.models` 의 모든 레코드 타입·필드·관계를 Development 스키마에 만든다.
    /// iCloud 로그인한 시뮬레이터에서 `-initCloudKitSchema` 실행 인자로 켠다. 출시 빌드에는 포함되지 않는다.
    /// 실제 기록이 있는 아이폰에서는 Debug 로 실행하지 않는다 — 그 기록이 Development 환경으로 올라갈 수 있다.
    /// 앱의 기록 저장소는 열지 않고 임시 디렉터리의 빈 저장소만 쓴다.
    enum CloudKitSchemaInitializer {
        static func run() {
            print("[Hanjan] CloudKit 스키마 초기화 시작")
            do {
                guard let model = makeModel() else { throw InitializerError.modelUnavailable }
                try autoreleasepool {
                    // 이전 실행의 저장소와 동기화 상태를 지우고 새로 시작한다. 끝난 뒤에는 미러링이 비동기로
                    // 정리 중일 수 있어 지우지 않는다.
                    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CloudKitSchema")
                    try? FileManager.default.removeItem(at: directory)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

                    let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("schema.store"))
                    description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
                        containerIdentifier: "iCloud.com.yj.Hanjan"
                    )
                    description.shouldAddStoreAsynchronously = false

                    let container = NSPersistentCloudKitContainer(name: "HanjanSchema", managedObjectModel: model)
                    container.persistentStoreDescriptions = [description]

                    var loadError: Error?
                    container.loadPersistentStores { _, error in
                        loadError = error
                    }
                    if let loadError { throw loadError }

                    // 끝나면 스토어를 떼어, 이어서 열리는 앱 컨테이너와 동시에 미러링하지 않게 한다.
                    defer {
                        let coordinator = container.persistentStoreCoordinator
                        for store in coordinator.persistentStores {
                            try? coordinator.remove(store)
                        }
                    }
                    try container.initializeCloudKitSchema()
                }
                print("[Hanjan] CloudKit 스키마 초기화 완료 — \(recordTypeNames(in: model).joined(separator: ", "))")
            } catch {
                print("[Hanjan] CloudKit 스키마 초기화 실패 — \(error)")
            }
        }

        static func makeModel() -> NSManagedObjectModel? {
            NSManagedObjectModel.makeManagedObjectModel(for: HanjanSchema.models)
        }

        /// 미러링은 Core Data 엔터티 이름 앞에 `CD_` 를 붙여 레코드 타입을 만든다.
        static func recordTypeNames(in model: NSManagedObjectModel) -> [String] {
            model.entities.compactMap(\.name).map { "CD_\($0)" }.sorted()
        }

        private enum InitializerError: Error {
            case modelUnavailable
        }
    }
#endif
