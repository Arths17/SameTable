import SwiftUI
import WidgetKit
import ActivityKit

/// Publishes only a deliberately small public projection, after the journal has saved.
@MainActor @Observable
final class FocusSurfaceService {
    private(set) var enabled = UserDefaults.standard.bool(forKey: "focus.surfaces.enabled")
    private(set) var message: String?
    private var last: FocusSurfaceState?
    private var owner: String?
    private var generation = 0
    private var activityKey: String?

    func setEnabled(_ on: Bool, session: Participation?, owner: String) {
        enabled = on
        UserDefaults.standard.set(on, forKey: "focus.surfaces.enabled")
        reconcile(session: session, owner: owner, force: true)
    }

    func reconcile(session: Participation?, owner: String, force: Bool = false) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") { return }
        #endif
        let state = FocusSurfaceState.project(start: session?.startedAt,
            end: session?.finishedAt == nil ? session?.endsAt : nil, enabled: enabled)
        guard force || last != state || self.owner != owner else { return }
        let switched = self.owner != owner
        self.owner = owner
        last = state
        generation += 1
        let token = generation
        do { try FocusSurfaceStore.write(state); WidgetCenter.shared.reloadTimelines(ofKind: FocusSurfaceStore.widgetKind) }
        catch { message = "Couldn't update your widget. Your session is saved in SameTable." }
        let key = state.isActive ? session?.sessionId : nil
        let priorKey = activityKey
        activityKey = key
        Task { [weak self] in
            guard let self, token == self.generation else { return }
            // Never publish a journal ID or account ID into the activity attributes.
            let existing = Activity<FocusActivityAttributes>.activities
            if switched || key == nil || priorKey != key {
                for activity in existing {
                    guard token == self.generation else { return }
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            guard token == self.generation, let key, let start = state.start, let end = state.end else { return }
            let content = ActivityContent(state: FocusActivityAttributes.ContentState(start: start, end: end), staleDate: end)
            if !switched, priorKey == key, let activity = Activity<FocusActivityAttributes>.activities.first {
                await activity.update(content)
            } else if UIApplication.shared.applicationState == .active, ActivityAuthorizationInfo().areActivitiesEnabled {
                do { _ = try Activity.request(attributes: FocusActivityAttributes(sessionKey: UUID().uuidString), content: content, pushType: nil) }
                catch { self.message = "Live Activity isn't available right now. Your focus timer still works." }
            }
        }
    }
}
