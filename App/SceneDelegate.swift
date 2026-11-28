// One window scene owns the shell; process services remain in AppDelegate.
import FirebaseAuth
import FirebaseCore
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var shell: ShellViewController?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let shell = ShellViewController()
        self.shell = shell
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = shell
        window.makeKeyAndVisible()
        self.window = window
        let app = UIApplication.shared.delegate as? AppDelegate
        app?.attach(shell: shell)
        for context in connectionOptions.urlContexts { open(context.url) }
        for activity in connectionOptions.userActivities { open(activity) }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        for context in contexts { open(context.url) }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        open(userActivity)
    }

    private func open(_ url: URL) {
        // Firebase owns its sign-in and phone-auth returns; every other URL goes to the same shell route.
        if FirebaseApp.app() != nil, Auth.auth().canHandle(url) { return }
        (UIApplication.shared.delegate as? AppDelegate)?.open(url)
    }

    private func open(_ activity: NSUserActivity) {
        guard activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL else { return }
        open(url)
    }
}
