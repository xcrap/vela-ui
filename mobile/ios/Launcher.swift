import UIKit

@main final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        guard let raw = ProcessInfo.processInfo.environment["VELA_SESSION"], let url = URL(string: raw),
              let controller = VelaViewController(session: url) else {
            print("Set VELA_SESSION to the local UI address")
            return false
        }
        let window = UIWindow(frame: UIScreen.main.bounds)
        controller.onFailure = { [weak controller] error in
            let alert = UIAlertController(title: "Vela session unavailable", message: error.localizedDescription,
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Close", style: .cancel))
            controller?.present(alert, animated: true)
        }
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
