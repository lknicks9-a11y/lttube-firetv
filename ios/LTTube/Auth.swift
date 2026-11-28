import Foundation
import SwiftUI
import WebKit
import CryptoKit
import Security

/// Keeps the Google/YouTube sign-in. Cookies live in the app's cookie jar (which
/// YouTube keeps refreshing on every request) and a copy is kept in the Keychain,
/// so you only ever sign in once.
final class AuthStore: ObservableObject {
    static let shared = AuthStore()
    @Published private(set) var signedIn = false
    @Published var accountName = ""
    @Published var accountPhoto = ""
    @Published var accountHandle = ""

    private let keychainKey = "lttube.cookies"
    let jar = HTTPCookieStorage.shared

    init() {
        jar.cookieAcceptPolicy = .always
        if sapisid() == nil { restoreFromKeychain() }
        signedIn = sapisid() != nil
    }

    func ytCookies() -> [HTTPCookie] {
        (jar.cookies ?? []).filter { $0.domain.hasSuffix("youtube.com") || $0.domain.hasSuffix("google.com") }
    }

    func sapisid() -> String? {
        let c = (jar.cookies ?? []).filter { $0.domain.hasSuffix("youtube.com") }
        return c.first(where: { $0.name == "SAPISID" })?.value ?? c.first(where: { $0.name == "__Secure-3PAPISID" })?.value
    }

    /// SAPISIDHASH authorization header YouTube expects from signed-in web clients.
    func authHeader(origin: String) -> String? {
        guard let s = sapisid() else { return nil }
        let ts = Int(Date().timeIntervalSince1970)
        let digest = Insecure.SHA1.hash(data: Data("\(ts) \(s) \(origin)".utf8)).map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(ts)_\(digest)"
    }

    func adopt(_ cookies: [HTTPCookie]) {
        for c in cookies where c.domain.hasSuffix("youtube.com") || c.domain.hasSuffix("google.com") {
            // Make session cookies persistent so the sign-in survives restarts.
            var props = c.properties ?? [:]
            if c.expiresDate == nil { props[.expires] = Date().addingTimeInterval(60 * 60 * 24 * 400) }
            if let fixed = HTTPCookie(properties: props) { jar.setCookie(fixed) }
        }
        saveToKeychain()
        DispatchQueue.main.async { self.signedIn = self.sapisid() != nil }
    }

    /// Paste a "Cookie:" header copied from a desktop browser.
    func adopt(cookieHeader raw: String) -> Bool {
        let header = raw.replacingOccurrences(of: "cookie:", with: "", options: [.caseInsensitive, .anchored]).trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [HTTPCookie] = []
        for part in header.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2 else { continue }
            for domain in [".youtube.com", ".google.com"] {
                if let c = HTTPCookie(properties: [.domain: domain, .path: "/", .name: kv[0], .value: kv[1], .secure: "TRUE", .expires: Date().addingTimeInterval(60 * 60 * 24 * 400)]) { out.append(c) }
            }
        }
        adopt(out)
        return sapisid() != nil
    }

    func signOut() {
        for c in ytCookies() { jar.deleteCookie(c) }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: keychainKey]
        SecItemDelete(q as CFDictionary)
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        UserDefaults.standard.removeObject(forKey: "pageId")
        signedIn = false
        accountName = ""; accountPhoto = ""; accountHandle = ""
    }

    func saveToKeychain() {
        let list: [[String: Any]] = ytCookies().compactMap { c in
            var d: [String: Any] = ["name": c.name, "value": c.value, "domain": c.domain, "path": c.path, "secure": c.isSecure]
            if let e = c.expiresDate { d["expires"] = e.timeIntervalSince1970 }
            return d
        }
        guard let data = try? JSONSerialization.data(withJSONObject: list) else { return }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: keychainKey]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    private func restoreFromKeychain() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: keychainKey, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return }
        for d in list {
            var props: [HTTPCookiePropertyKey: Any] = [.name: d["name"] ?? "", .value: d["value"] ?? "", .domain: d["domain"] ?? "", .path: d["path"] ?? "/"]
            if (d["secure"] as? Bool) == true { props[.secure] = "TRUE" }
            props[.expires] = Date(timeIntervalSince1970: (d["expires"] as? Double) ?? Date().addingTimeInterval(60 * 60 * 24 * 400).timeIntervalSince1970)
            if let c = HTTPCookie(properties: props) { jar.setCookie(c) }
        }
    }

    func refreshAccount() async {
        guard signedIn else { return }
        if let a = try? await YT.shared.accountInfo() {
            await MainActor.run { accountName = a.name; accountPhoto = a.photo; accountHandle = a.handle }
        }
    }
}

// MARK: - Sign-in screen (real Google page inside the app)

struct SignInView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showPaste = false
    @State private var pasted = ""
    var onDone: () -> Void = {}

    var body: some View {
        NavigationStack {
            GoogleWebView { cookies in
                AuthStore.shared.adopt(cookies)
                onDone()
                dismiss()
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Sign in with Google")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Paste cookie") { showPaste = true } }
            }
            .sheet(isPresented: $showPaste) {
                NavigationStack {
                    Form {
                        Section(footer: Text("Only if Google won't let you sign in here: copy the \"cookie\" request header from youtube.com in a desktop browser's developer tools and paste it.")) {
                            TextEditor(text: $pasted).frame(minHeight: 160).font(.system(.footnote, design: .monospaced))
                        }
                    }
                    .navigationTitle("Paste cookie")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                if AuthStore.shared.adopt(cookieHeader: pasted) { showPaste = false; onDone(); dismiss() }
                            }
                        }
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showPaste = false } }
                    }
                }
            }
        }
    }
}

struct GoogleWebView: UIViewRepresentable {
    var onSignedIn: ([HTTPCookie]) -> Void
    static let url = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fm.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Dm%26next%3D%252F")!

    func makeCoordinator() -> Coordinator { Coordinator(onSignedIn) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        // Look like Safari so Google allows the sign-in.
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
        wv.navigationDelegate = context.coordinator
        wv.load(URLRequest(url: Self.url))
        context.coordinator.webView = wv
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let done: ([HTTPCookie]) -> Void
        weak var webView: WKWebView?
        var finished = false
        init(_ done: @escaping ([HTTPCookie]) -> Void) { self.done = done }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { check(webView) }
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { check(webView) }

        func check(_ wv: WKWebView) {
            wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let yt = cookies.filter { $0.domain.hasSuffix("youtube.com") }
                let ok = yt.contains { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" } && yt.contains { $0.name == "SID" || $0.name == "__Secure-3PSID" }
                guard ok, !self.finished else { return }
                self.finished = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { all in
                        DispatchQueue.main.async { self.done(all) }
                    }
                }
            }
        }
    }
}
