import Foundation
import os

struct AnnotationPerformance {
    static let signposter = OSSignposter(subsystem: subsystem, category: "Annotation")

    private static var subsystem: String {
        Bundle.main.bundleIdentifier ?? "com.pictora"
    }

    static func beginInterval(_ name: StaticString, id: OSSignpostID = .exclusive) -> OSSignpostIntervalState {
        signposter.beginInterval(name, id: id)
    }

    static func endInterval(_ state: OSSignpostIntervalState) {
        signposter.endInterval("", state)
    }
}
