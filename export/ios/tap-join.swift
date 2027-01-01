// Tap to join: two iPhones held together pass the code of an open table on (AirDrop, iOS 17 and later).
//
// tools/ios.sh puts this file in place of the empty dummy.swift of Godot's Xcode project. It touches nothing in the
// engine and talks to core/tap_join.gd through two small files in user:// (the app's Documents folder):
//   tap-offer.txt  the table on screen; the app keeps it only while someone can still join it
//   tap-table.txt  a code that arrived; the app takes it and opens its code window with it
// The code travels as a link, <scheme>://table/123456, with the URL scheme tools/ios.sh writes into Info.plist.
import UIKit

private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

private let scheme: String? = {
    let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
    return (types?.first?["CFBundleURLSchemes"] as? [String])?.first
}()

/// `text` if it is exactly six ASCII digits.
private func table(_ text: String) -> String? {
    text.utf8.count == 6 && text.utf8.allSatisfy { (48...57).contains($0) } ? text : nil
}

/// What the system may send when another iPhone comes close: the open table on screen, else nothing.
private func offered() -> UIActivityItemsConfiguration? {
    guard let text = try? String(contentsOf: folder.appendingPathComponent("tap-offer.txt"), encoding: .utf8),
          let code = table(text), let scheme, let url = NSURL(string: "\(scheme)://table/\(code)") else { return nil }
    let items = UIActivityItemsConfiguration(objects: [url])
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""
    items.metadataProvider = { key in
        key == .title ? "\(name) table \(code)" : nil
    }
    return items
}

/// Godot 4.6 takes no links, so the app's scene gets this delegate beside SwiftUI's own, which passes events on to it.
final class TapJoinScene: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        receive(options.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        receive(contexts)
    }

    private func receive(_ contexts: Set<UIOpenURLContext>) {
        for url in contexts.map(\.url) where url.scheme?.lowercased() == scheme && url.host == "table" {
            guard let code = table(String(url.path.dropFirst())) else { continue }
            try? Data(code.utf8).write(to: folder.appendingPathComponent("tap-table.txt"), options: .atomic)
        }
    }
}

/// Runs as the app loads (tools/ios.sh adds the call to dummy.cpp), before the first scene connects.
@_cdecl("tap_join_start")
public func tapJoinStart() {
    guard let delegate = NSClassFromString("GDTApplicationDelegate"),
          let controller = NSClassFromString("GDTViewController") else {
        NSLog("tap join: this Godot has no GDTApplicationDelegate or GDTViewController")
        return
    }
    let configure: @convention(block) (AnyObject, UIApplication, UISceneSession, UIScene.ConnectionOptions) -> UISceneConfiguration = { _, _, session, _ in
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = TapJoinScene.self
        return configuration
    }
    if !class_addMethod(delegate, NSSelectorFromString("application:configurationForConnectingSceneSession:options:"), imp_implementationWithBlock(configure), "@@:@@@") {
        NSLog("tap join: this Godot sets up its scene itself; take links through its services instead")
    }
    // The system asks the responder chain for activityItemsConfiguration. Godot's view controller sits inside a SwiftUI
    // one, so a search that starts at the root misses it: the window, which every chain passes, answers too.
    let answer: @convention(block) (AnyObject) -> UIActivityItemsConfigurationReading? = { _ in offered() }
    for responder: AnyClass in [controller, UIWindow.self]
    where !class_addMethod(responder, NSSelectorFromString("activityItemsConfiguration"), imp_implementationWithBlock(answer), "@@:") {
        NSLog("tap join: \(responder) already has an activityItemsConfiguration")
    }
}
