// Tap to join: two iPhones held together sit down at one table (iOS 17 and later).
//
// tools/ios.sh puts this file in place of the empty dummy.swift of Godot's Xcode project. It touches nothing in the
// engine and talks to core/tap_join.gd through small files in user:// (the app's Documents folder):
//   tap-offer.txt  the table on screen that someone can still join and how many sit there, "123456 1"; "- 0" in the
//                  lobby, which can go to the other phone's table; no file when the app is busy with something else
//   tap-sync.txt   the table both phones agreed on; the app goes there
//   tap-table.txt  a code that came by AirDrop instead; the app opens its code window with it
// The code travels as a link, <scheme>://table/123456, with the URL scheme tools/ios.sh writes into Info.plist.
import Network
import UIKit

private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

private let scheme: String? = {
    let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
    return (types?.first?["CFBundleURLSchemes"] as? [String])?.first
}()

/// `text` if it is exactly six ASCII digits.
private func digits(_ text: String) -> String? {
    text.utf8.count == 6 && text.utf8.allSatisfy { (48...57).contains($0) } ? text : nil
}

/// Asked by the system when another iPhone comes close: what it may send, the open table on screen or nothing.
private func offered() -> UIActivityItemsConfiguration? {
    guard let text = try? String(contentsOf: folder.appendingPathComponent("tap-offer.txt"), encoding: .utf8) else { return nil }
    let parts = text.split(separator: " ").map(String.init)
    guard parts.count == 2, let weight = Int(parts[1]) else { return nil }
    Meeting.begin(service: "_boardmind-tap._tcp", code: digits(parts[0]) ?? "", weight: weight) { code in
        try? Data(code.utf8).write(to: folder.appendingPathComponent("tap-sync.txt"), options: .atomic)
    }
    guard let code = digits(parts[0]), let scheme, let url = NSURL(string: "\(scheme)://table/\(code)") else { return nil }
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
        guard Meeting.sinceSettled > 60 else { return }  // someone pressed Share as well: the phones already agreed
        for url in contexts.map(\.url) where url.scheme?.lowercased() == scheme && url.host == "table" {
            guard let code = digits(String(url.path.dropFirst())) else { continue }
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

// MARK: - Held together: both apps agree by themselves
//
// The system asks each app what it offers when two iPhones meet, and never says what became of it. So each app then
// looks for the other one directly (Bonjour over Wi-Fi or phone to phone), they trade one line each, and both work out
// the same answer from the two lines: nobody is the sender. It needs the Local Network permission, asked for at the
// first meeting; without it, or when nothing answers, the AirDrop link is still there.

private struct Hello: Codable {
    let id: String  // random, for this meeting only
    let code: String  // "" when this phone has nothing to bring
    let weight: Int  // the larger one's code is taken, the lower id's when they are equal
    let at: Double  // when the phones met, by this one's clock
}

private final class Meeting {
    private static let lasts = 30.0
    private static var current: Meeting?
    private static var settledAt = Date.distantPast

    /// Seconds since two phones last agreed.
    static var sinceSettled: TimeInterval { Date().timeIntervalSince(settledAt) }

    /// `agreed` gets the code both phones take. The system may ask several times while the phones touch: one meeting.
    static func begin(service: String, code: String, weight: Int, agreed: @escaping (String) -> Void) {
        guard current == nil, sinceSettled > 10 else { return }
        let meeting = Meeting(service: service, hello: Hello(id: UUID().uuidString, code: code, weight: weight, at: Date().timeIntervalSince1970), agreed: agreed)
        current = meeting
        meeting.look()
        DispatchQueue.main.asyncAfter(deadline: .now() + lasts) { meeting.end() }
    }

    private final class Line {
        let connection: NWConnection
        var buffer = Data()
        var peer: Hello?
        var heard = false  // the other phone has this one's line
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private let service: String
    private let hello: Hello
    private let agreed: (String) -> Void
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var lines: [Line] = []
    private var met: Set<String> = []
    private var over = false

    private init(service: String, hello: Hello, agreed: @escaping (String) -> Void) {
        self.service = service
        self.hello = hello
        self.agreed = agreed
    }

    private static func parameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        return parameters
    }

    private func look() {
        listener = try? NWListener(using: Self.parameters())
        listener?.service = NWListener.Service(name: hello.id, type: service)
        listener?.newConnectionHandler = { [weak self] in self?.talk($0) }
        listener?.start(queue: .main)
        let browser = NWBrowser(for: .bonjour(type: service, domain: nil), using: Self.parameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            for result in results {
                guard case let .service(name, _, _, _) = result.endpoint, name != self.hello.id, self.met.insert(name).inserted else { continue }
                self.talk(NWConnection(to: result.endpoint, using: Self.parameters()))
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func talk(_ connection: NWConnection) {
        guard !over, lines.count < 8 else { connection.cancel(); return }
        let line = Line(connection)
        lines.append(line)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, case .ready = state, let text = try? JSONEncoder().encode(self.hello) else { return }
            connection.send(content: text + Data("\n".utf8), completion: .idempotent)
            self.listen(line)
        }
        connection.start(queue: .main)
    }

    private func listen(_ line: Line) {
        line.connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, closed, error in
            guard let self else { return }
            line.buffer.append(data ?? Data())
            while let end = line.buffer.firstIndex(of: 10) {
                self.read(Data(line.buffer[line.buffer.startIndex..<end]), on: line)
                line.buffer = Data(line.buffer[line.buffer.index(after: end)...])
            }
            if closed || error != nil || line.buffer.count > 1024 { line.connection.cancel() } else { self.listen(line) }
        }
    }

    private func read(_ text: Data, on line: Line) {
        if text == Data("ok".utf8) {
            line.heard = true
        } else if line.peer == nil, let peer = try? JSONDecoder().decode(Hello.self, from: text), peer.id != hello.id,
                  peer.code.isEmpty || digits(peer.code) != nil, abs(peer.at - hello.at) < Self.lasts {
            line.peer = peer
            line.connection.send(content: Data("ok\n".utf8), completion: .idempotent)
        }
        guard !over, line.heard, let peer = line.peer else { return }
        let mine = hello.weight == peer.weight ? hello.id < peer.id : hello.weight > peer.weight
        let code = mine ? hello.code : peer.code
        if !code.isEmpty {
            Self.settledAt = Date()
            agreed(code)
        }
        end()
    }

    private func end() {
        guard !over else { return }
        over = true
        listener?.cancel()
        browser?.cancel()
        Self.current = nil
        let lines = self.lines  // open a little longer: the other phone may still wait for this one's "ok"
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { lines.forEach { $0.connection.cancel() } }
    }
}
