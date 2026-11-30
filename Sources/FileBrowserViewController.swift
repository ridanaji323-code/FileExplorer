import UIKit
import QuickLook

enum Clipboard {
    static var url: URL?
    static var isCut = false
}

final class FileBrowserViewController: UITableViewController, QLPreviewControllerDataSource {
    private let dir: URL
    private var items: [FileItem] = []
    private var previewURL: URL?

    private static let textExts: Set<String> = [
        "txt", "md", "json", "plist", "xml", "log", "swift", "h", "m", "mm", "c", "cpp", "py", "js",
        "html", "css", "sh", "strings", "yaml", "yml", "conf", "ini", "csv", "list", "entitlements"
    ]
    private static let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "bmp", "tiff", "webp"]

    init(directory: URL) {
        self.dir = directory
        super.init(style: .plain)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = dir.path == "/" ? "/" : dir.lastPathComponent
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addTapped)),
            UIBarButtonItem(image: UIImage(systemName: "doc.on.clipboard"), style: .plain, target: self, action: #selector(pasteTapped)),
            UIBarButtonItem(image: UIImage(systemName: "arrow.right.circle"), style: .plain, target: self, action: #selector(goTapped))
        ]
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(reload), for: .valueChanged)
        reload()
    }

    @objc private func reload() {
        do {
            items = try FileItem.load(directory: dir).sorted {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            tableView.backgroundView = nil
        } catch {
            items = []
            let label = UILabel()
            label.text = error.localizedDescription
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .secondaryLabel
            tableView.backgroundView = label
        }
        tableView.reloadData()
        refreshControl?.endRefreshing()
    }

    // MARK: Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell") ??
            UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        let item = items[indexPath.row]
        var name = item.name
        if item.isSymlink, let t = item.symlinkTarget { name += " → " + t }
        cell.textLabel?.text = name
        cell.textLabel?.numberOfLines = 1
        var detail = item.permissions
        if !item.isDirectory { detail += "  " + ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file) }
        if let d = item.modified { detail += "  " + Self.dateFormatter.string(from: d) }
        cell.detailTextLabel?.text = detail
        cell.detailTextLabel?.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        cell.imageView?.image = UIImage(systemName: item.isDirectory ? "folder.fill" : "doc")
        cell.accessoryType = item.isDirectory ? .disclosureIndicator : .none
        return cell
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short; return f
    }()

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        open(items[indexPath.row])
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let item = items[indexPath.row]
        let del = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            self?.confirmDelete(item); done(true)
        }
        return UISwipeActionsConfiguration(actions: [del])
    }

    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath,
                            point: CGPoint) -> UIContextMenuConfiguration? {
        let item = items[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self = self else { return nil }
            return UIMenu(children: [
                UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in
                    Clipboard.url = item.url; Clipboard.isCut = false },
                UIAction(title: "Cut", image: UIImage(systemName: "scissors")) { _ in
                    Clipboard.url = item.url; Clipboard.isCut = true },
                UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { _ in self.rename(item) },
                UIAction(title: "Info", image: UIImage(systemName: "info.circle")) { _ in self.showInfo(item) },
                UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up")) { _ in self.share(item) },
                UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    self.confirmDelete(item) }
            ])
        }
    }

    // MARK: Open

    private func open(_ item: FileItem) {
        if item.isDirectory {
            navigationController?.pushViewController(FileBrowserViewController(directory: item.url), animated: true)
            return
        }
        let ext = item.url.pathExtension.lowercased()
        if Self.imageExts.contains(ext) {
            navigationController?.pushViewController(ImageViewerViewController(url: item.url), animated: true)
        } else if Self.textExts.contains(ext) || item.size == 0 {
            navigationController?.pushViewController(TextViewerViewController(url: item.url), animated: true)
        } else {
            previewURL = item.url
            let ql = QLPreviewController()
            ql.dataSource = self
            present(ql, animated: true)
        }
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewURL == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        previewURL! as NSURL
    }

    // MARK: Actions

    @objc private func addTapped() {
        let sheet = UIAlertController(title: "New", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Folder", style: .default) { _ in
            self.prompt(title: "New folder", text: "") { name in
                try FileManager.default.createDirectory(at: self.dir.appendingPathComponent(name),
                                                        withIntermediateDirectories: false)
            }
        })
        sheet.addAction(UIAlertAction(title: "Empty file", style: .default) { _ in
            self.prompt(title: "New file", text: "") { name in
                let ok = FileManager.default.createFile(atPath: self.dir.appendingPathComponent(name).path, contents: Data())
                if !ok { throw CocoaError(.fileWriteUnknown) }
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItems?.first
        present(sheet, animated: true)
    }

    @objc private func pasteTapped() {
        guard let src = Clipboard.url else { return }
        var dest = dir.appendingPathComponent(src.lastPathComponent)
        let fm = FileManager.default
        var n = 1
        while fm.fileExists(atPath: dest.path) {
            let base = src.deletingPathExtension().lastPathComponent
            let ext = src.pathExtension
            let name = base + (n == 1 ? " copy" : " copy \(n)") + (ext.isEmpty ? "" : "." + ext)
            dest = dir.appendingPathComponent(name)
            n += 1
        }
        do {
            if Clipboard.isCut {
                try fm.moveItem(at: src, to: dest)
                Clipboard.url = nil
            } else {
                try fm.copyItem(at: src, to: dest)
            }
            reload()
        } catch { show(error) }
    }

    @objc private func goTapped() {
        let a = UIAlertController(title: "Go to path", message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = "/"; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Go", style: .default) { _ in
            let path = a.textFields?.first?.text ?? "/"
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                self.navigationController?.pushViewController(
                    FileBrowserViewController(directory: URL(fileURLWithPath: path)), animated: true)
            } else {
                self.show(CocoaError(.fileNoSuchFile))
            }
        })
        present(a, animated: true)
    }

    private func rename(_ item: FileItem) {
        prompt(title: "Rename", text: item.name) { name in
            try FileManager.default.moveItem(at: item.url, to: self.dir.appendingPathComponent(name))
        }
    }

    private func confirmDelete(_ item: FileItem) {
        let a = UIAlertController(title: "Delete \(item.name)?", message: item.url.path, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
            do { try FileManager.default.removeItem(at: item.url); self.reload() } catch { self.show(error) }
        })
        present(a, animated: true)
    }

    private func showInfo(_ item: FileItem) {
        var text = "Path: \(item.url.path)\nPermissions: \(item.permissions)"
        if !item.isDirectory { text += "\nSize: \(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))" }
        if let d = item.modified { text += "\nModified: \(Self.dateFormatter.string(from: d))" }
        if let t = item.symlinkTarget { text += "\nSymlink → \(t)" }
        let a = UIAlertController(title: item.name, message: text, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }

    private func share(_ item: FileItem) {
        let vc = UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = view
        vc.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(vc, animated: true)
    }

    private func prompt(title: String, text: String, action: @escaping (String) throws -> Void) {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        a.addTextField { $0.text = text; $0.autocapitalizationType = .none; $0.autocorrectionType = .no }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            guard let name = a.textFields?.first?.text, !name.isEmpty, !name.contains("/") else { return }
            do { try action(name); self.reload() } catch { self.show(error) }
        })
        present(a, animated: true)
    }

    private func show(_ error: Error) {
        let a = UIAlertController(title: "Error", message: error.localizedDescription, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }
}
