import UIKit

@MainActor
final class ChatBackgroundTime {
    private var token: UIBackgroundTaskIdentifier = .invalid
    init(expire:@escaping @MainActor () -> Void) {
        token = UIApplication.shared.beginBackgroundTask(withName:"OmniChat") { [weak self] in
            Task { @MainActor in
                guard let self, self.token != .invalid else { return }
                expire()
                self.finish()
            }
        }
    }
    func finish() {
        guard token != .invalid else { return }
        let old = token
        token = .invalid
        UIApplication.shared.endBackgroundTask(old)
    }
}
