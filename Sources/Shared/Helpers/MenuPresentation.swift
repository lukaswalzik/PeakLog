import Foundation

/// Allow the iOS 16 context menu to dismiss before presenting another controller.
func afterMenuDismissal(_ present: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: present)
}
