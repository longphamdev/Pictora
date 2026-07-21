import CoreGraphics

enum CropHandle: CaseIterable, Equatable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left
}

enum CropInteraction: Equatable {
    case idle
    case creating(anchor: CGPoint, draft: CGRect)
    case moving(startPoint: CGPoint, original: CGRect, draft: CGRect)
    case resizing(handle: CropHandle, startPoint: CGPoint, original: CGRect, draft: CGRect)

    var draftRect: CGRect? {
        switch self {
        case .idle:
            return nil
        case .creating(_, let draft), .moving(_, _, let draft), .resizing(_, _, _, let draft):
            return draft
        }
    }
}
