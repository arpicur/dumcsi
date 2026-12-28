// In-app updates: reads update.json from the latest GitHub release, and installs a newer
// build only if its Ed25519 signature matches DUPublicKey (Info.plist).
import Cocoa
import CryptoKit

struct UpdateManifest: Decodable {
    let version: String
    let build: Int
    let url: String
    let signature: String
    let notes: String?                      // Hungarian; version 1.0 reads only this
    let notesByLanguage: [String: String]?
}

struct UpdateError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

final class Updater {
    private var busy = false
    private var declinedBuild = 0          // "Később": do not ask again until the next launch
    private var timer: Timer?
    private var progressWindow: NSWindow?
    /// Test hook: accept the offer and print errors instead of showing dialogs. Checks stay on.
    private let unattended = ProcessInfo.processInfo.environment["DUMCSI_UPDATE_TEST"] == "1"

    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }
    private var currentBuild: Int { Int(info["CFBundleVersion"] as? String ?? "") ?? 0 }
    private var currentVersion: String { info["CFBundleShortVersionString"] as? String ?? "?" }

    func start() {
        check(manual: false)
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.check(manual: false) }
    }

    func check(manual: Bool) {
        guard !busy, let s = info["DUUpdateURL"] as? String, let url = URL(string: s) else { return }
        busy = true
        let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        URLSession.shared.dataTask(with: req) { data, resp, err in
            DispatchQueue.main.async {
                self.busy = false
                guard let data = data, (resp as? HTTPURLResponse)?.statusCode == 200,
                      let m = try? JSONDecoder().decode(UpdateManifest.self, from: data) else {
                    if manual { self.alert(L("Nem sikerült frissítést keresni."), err?.localizedDescription ?? L("Próbáld meg később.")) }
                    return
                }
                guard m.build > self.currentBuild else {
                    if manual { self.alert(L("A legújabb verziót használod."), String(format: L("Verzió: %@"), self.currentVersion)) }
                    return
                }
                if manual || m.build != self.declinedBuild { self.offer(m) }
            }
        }.resume()
    }

    private func offer(_ m: UpdateManifest) {
        if unattended { return download(m) }
        busy = true
        let lang = Bundle.main.preferredLocalizations.first ?? "en"
        let notes = m.notesByLanguage?[lang] ?? m.notes ?? ""
        let a = NSAlert()
        a.messageText = String(format: L("Új verzió érhető el: %@"), m.version)
        a.informativeText = String(format: L("A mostani verziód: %@"), currentVersion) + (notes.isEmpty ? "" : "\n\n" + notes)
        a.addButton(withTitle: L("Frissítés"))
        a.addButton(withTitle: L("Később"))
        let answer = a.runModal()
        busy = false
        if answer == .alertFirstButtonReturn { download(m) } else { declinedBuild = m.build }
    }

    private func download(_ m: UpdateManifest) {
        guard let url = URL(string: m.url), url.scheme == "https" else { return fail(UpdateError(L("Hibás frissítési adatok."))) }
        busy = true
        showProgress()
        URLSession.shared.downloadTask(with: url) { tmp, resp, err in
            let result = Result<URL, Error> {
                guard let tmp = tmp, (resp as? HTTPURLResponse)?.statusCode == 200 else {
                    throw err ?? UpdateError(L("A letöltés nem sikerült."))
                }
                return try self.verifyAndUnpack(tmp, m)
            }
            DispatchQueue.main.async {
                self.busy = false
                self.progressWindow?.orderOut(nil)
                self.progressWindow = nil
                do { try self.install(result.get()) } catch { self.fail(error) }
            }
        }.resume()
    }

    private func verifyAndUnpack(_ zip: URL, _ m: UpdateManifest) throws -> URL {
        let data = try Data(contentsOf: zip)
        guard let keyData = Data(base64Encoded: info["DUPublicKey"] as? String ?? ""),
              let sig = Data(base64Encoded: m.signature),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              key.isValidSignature(sig, for: data) else {
            throw UpdateError(L("A frissítés aláírása nem érvényes, ezért nem telepítem."))
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DumcsiUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Unpack the bytes that were verified, not the file again
        let checked = dir.appendingPathComponent("update.zip")
        try data.write(to: checked)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", checked.path, dir.path]
        try p.run()
        p.waitUntilExit()
        let app = dir.appendingPathComponent("Dumcsi.app")
        guard p.terminationStatus == 0, let b = Bundle(url: app), b.bundleIdentifier == Bundle.main.bundleIdentifier,
              (Int(b.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0) > currentBuild else {
            throw UpdateError(L("A letöltött csomag hibás."))
        }
        return app
    }

    private func install(_ newApp: URL) throws {
        let target = Bundle.main.bundleURL
        guard !target.path.contains("/AppTranslocation/") else {
            throw UpdateError(L("Előbb húzd át a Dumcsit az Alkalmazások mappába, és onnan indítsd el."))
        }
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw UpdateError(String(format: L("Nincs írási jogod ehhez a mappához: %@"), target.deletingLastPathComponent().path))
        }
        // Waits for this process to quit, swaps the bundle (restoring the old one on failure), starts it.
        let script = """
        PID="$1"; OLD="$2"; NEW="$3"; BAK="$OLD.old-$$"
        while kill -0 "$PID" 2>/dev/null; do sleep 0.3; done
        if mv "$OLD" "$BAK"; then
          if mv "$NEW" "$OLD"; then rm -rf "$BAK"; else rm -rf "$OLD"; mv "$BAK" "$OLD"; fi
        fi
        rm -rf "$(dirname "$NEW")"
        open "$OLD"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "dumcsi-update", String(ProcessInfo.processInfo.processIdentifier), target.path, newApp.path]
        try p.run()
        NSApp.terminate(nil)
    }

    private func showProgress() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "Dumcsi"
        let label = NSTextField(labelWithString: L("Frissítés letöltése…"))
        label.frame = NSRect(x: 20, y: 44, width: 280, height: 20)
        let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 16, width: 280, height: 20))
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        w.contentView?.addSubview(label)
        w.contentView?.addSubview(bar)
        if Prefs.alwaysOnTop { w.level = .floating }
        w.center()
        w.makeKeyAndOrderFront(nil)
        progressWindow = w
    }

    private func fail(_ e: Error) { alert(L("A frissítés nem sikerült."), e.localizedDescription) }

    private func alert(_ title: String, _ text: String) {
        if unattended { NSLog("MW update: %@ %@", title, text); return }
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
