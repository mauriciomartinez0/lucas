import BackgroundTasks
import Foundation
import Security

/// Versions with the Gmail connection kept an access token in the Keychain. The app no longer uses
/// it, so it must not stay behind.
enum AutomationCleanup {
    /// Refreshes that the previous version left scheduled would open the app for nothing.
    static func cancelBackgroundRefresh() {
        BGTaskScheduler.shared.cancelAllTaskRequests()
    }

    static func removeGmailCredentials() {
        SecItemDelete([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.mauromm.pulso.gmail",
        ] as [CFString: Any] as CFDictionary)
    }
}
