import Foundation

nonisolated struct KindCount: Codable, Equatable, Sendable {
    let kindId: UUID
    let name: String
    let count: Int
}
