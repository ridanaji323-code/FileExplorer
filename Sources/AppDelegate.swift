import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let root = UINavigationController(rootViewController: FileBrowserViewController(directory: URL(fileURLWithPath: "/")))
        root.tabBarItem = UITabBarItem(title: "Root", image: UIImage(systemName: "externaldrive"), tag: 0)

        let home = UINavigationController(rootViewController: FileBrowserViewController(directory: URL(fileURLWithPath: "/var/mobile")))
        home.tabBarItem = UITabBarItem(title: "Home", image: UIImage(systemName: "house"), tag: 1)

        let apps = UINavigationController(rootViewController: AppsViewController())
        apps.tabBarItem = UITabBarItem(title: "Apps", image: UIImage(systemName: "square.grid.2x2"), tag: 2)

        let tabs = UITabBarController()
        tabs.viewControllers = [root, home, apps]

        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = tabs
        window?.makeKeyAndVisible()
        return true
    }
}
