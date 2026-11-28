// Open Lounge process entry: Firebase (push, phone sign-in), CallKit / PushKit, and scene configuration.
import FirebaseAuth
import FirebaseCore
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    private weak var shell: ShellViewController?
    private var pendingURL: String?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        if FirebaseApp.app() == nil, Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        }
        // PushKit and CallKit start before any scene exists so a VoIP wake can report and answer its ring.
        Push.shared.install()
        CallCenter.shared.start()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        if FirebaseApp.app() != nil { Auth.auth().setAPNSToken(deviceToken, type: .unknown) }
        Push.shared.didRegister(apnsToken: deviceToken)
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        if FirebaseApp.app() != nil, Auth.auth().canHandleNotification(userInfo) { return completionHandler(.noData) }
        Push.shared.didReceive(userInfo)
        completionHandler(.newData)
    }

    func attach(shell: ShellViewController) {
        self.shell = shell
        guard let pendingURL else { return }
        self.pendingURL = nil
        DispatchQueue.main.async { [weak shell] in shell?.handleIncomingURL(pendingURL) }
    }

    func open(_ url: URL) {
        let value = url.absoluteString
        guard shell != nil else { pendingURL = value; return }
        DispatchQueue.main.async { [weak shell] in shell?.handleIncomingURL(value) }
    }
}
