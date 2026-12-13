#if DEBUG
    import CoreData
    import Foundation
    import SwiftData

    /// 개발 빌드 전용. 미러링은 값을 써 본 필드만 CloudKit 스키마에 만들기 때문에, Production 배포 전에 한 번 돌려
    /// `CD_CloudWorkout` 의 모든 필드를 Development 스키마에 만든다.
    /// iCloud 로그인한 시뮬레이터에서 `-initCloudKitSchema` 실행 인자로 켠다. Development 환경에만 영향을 주고,
    /// 출시 빌드에는 포함되지 않는다. 백업 저장소(`backup.store`)와 `CloudWorkout` 만 다룬다.
    enum CloudKitSchemaInitializer {
        static func run() {
            print("[HaruchiFit] CloudKit 스키마 초기화 시작 — CD_CloudWorkout")
            do {
                try autoreleasepool {
                    let description = NSPersistentStoreDescription(url: WorkoutBackupStorage.defaultURL)
                    description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
                        containerIdentifier: "iCloud.com.yj.HaruchiFit"
                    )
                    description.shouldAddStoreAsynchronously = false

                    guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [CloudWorkout.self]) else {
                        throw InitializerError.modelUnavailable
                    }
                    let container = NSPersistentCloudKitContainer(name: "HaruchiBackup", managedObjectModel: model)
                    container.persistentStoreDescriptions = [description]

                    var loadError: Error?
                    container.loadPersistentStores { _, error in
                        loadError = error
                    }
                    if let loadError { throw loadError }

                    // 끝나면 스토어를 떼어, 이어서 SwiftData 가 같은 파일을 다시 열 수 있게 한다.
                    defer {
                        let coordinator = container.persistentStoreCoordinator
                        for store in coordinator.persistentStores {
                            try? coordinator.remove(store)
                        }
                    }
                    try container.initializeCloudKitSchema()
                }
                print("[HaruchiFit] CloudKit 스키마 초기화 완료 — CD_CloudWorkout")
            } catch {
                print("[HaruchiFit] CloudKit 스키마 초기화 실패 — \(error)")
            }
        }

        private enum InitializerError: Error {
            case modelUnavailable
        }
    }
#endif
