import Foundation
import Observation

enum DialMindLaunchAction: Equatable, Sendable {
    case ask
    case newChat
}

@MainActor
@Observable
final class LaunchActionBridge {
    static let shared = LaunchActionBridge()

    private(set) var pendingAction: DialMindLaunchAction?
    private(set) var actionNonce: Int = 0

    private init() {}

    func trigger(_ action: DialMindLaunchAction) {
        pendingAction = action
        actionNonce &+= 1
    }

    func consume() -> DialMindLaunchAction? {
        guard let action = pendingAction else { return nil }
        pendingAction = nil
        return action
    }

    static func parseDeepLink(_ url: URL) -> DialMindLaunchAction? {
        guard url.scheme?.lowercased() == "dialmind" else { return nil }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let target = host.isEmpty ? path : host
        switch target {
        case "new", "newchat":
            return .newChat
        case "ask", "":
            return .ask
        default:
            return .ask
        }
    }
}
