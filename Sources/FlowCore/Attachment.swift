import Foundation

/// One image a person attached to a plan request or to a comment.
///
/// The record holds a file name, never a path. The file lives in the plan
/// folder's `images` directory, so the folder stays self-contained: copy it,
/// zip it or move it, and the pictures travel with it.
public struct Attachment: Codable, Sendable, Hashable, Identifiable {

    public var id: UUID
    /// File name inside the plan folder's `images` directory.
    public var fileName: String
    public var addedAt: Date

    public init(id: UUID = UUID(), fileName: String, addedAt: Date = Date()) {
        self.id = id
        self.fileName = fileName
        self.addedAt = addedAt
    }
}

/// Copies image files into Flow's own storage, and finds them again.
///
/// The app owns every write here. `flow-mcp` only reads the files and prints
/// their paths, so the rule that the server never writes what the app writes
/// still holds.
public struct AttachmentStore: Sendable {

    /// The file types Flow accepts. Claude reads these with the Read tool.
    public static let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp"]

    public let paths: FlowPaths

    public init(paths: FlowPaths = .default) {
        self.paths = paths
    }

    public static func isImage(_ url: URL) -> Bool {
        allowedExtensions.contains(url.pathExtension.lowercased())
    }

    // MARK: Staging

    /// Copies images into the staging directory, before any plan exists.
    ///
    /// A new plan has no folder yet, because `flow-mcp` makes the folder. So
    /// the pictures wait under the Flow root, where Claude can read them, and
    /// the app moves them into the folder when the plan lands.
    @discardableResult
    public func stage(_ urls: [URL]) throws -> [URL] {
        let directory = paths.staging
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try urls.filter(Self.isImage).map { url in
            try copy(url, into: directory)
        }
    }

    /// Every staged file, oldest name first. Used to move them into a new plan.
    public func stagedFiles() -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: paths.staging,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents.filter(Self.isImage).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Empties the staging directory. Safe to call when it does not exist.
    public func clearStaging() {
        for url in stagedFiles() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: The plan folder

    /// Copies images into a plan folder and returns the records for them.
    @discardableResult
    public func attach(_ urls: [URL], to folder: PlanFolder) throws -> [Attachment] {
        let directory = folder.imagesDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try urls.filter(Self.isImage).map { url in
            let copied = try copy(url, into: directory)
            return Attachment(fileName: copied.lastPathComponent)
        }
    }

    /// Moves the staged images into a plan folder, so the plan owns them.
    @discardableResult
    public func adoptStaged(into folder: PlanFolder) throws -> [Attachment] {
        let staged = stagedFiles()
        guard !staged.isEmpty else { return [] }
        let attachments = try attach(staged, to: folder)
        for url in staged {
            try? FileManager.default.removeItem(at: url)
        }
        return attachments
    }

    /// Where an attachment's file is, or `nil` if the file is gone.
    public func url(of attachment: Attachment, in folder: PlanFolder) -> URL? {
        let url = folder.imagesDirectory.appendingPathComponent(attachment.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Where an attachment's file is, found from the plan id.
    public func url(of attachment: Attachment, planID: UUID) -> URL? {
        guard let folder = paths.folder(for: planID) else { return nil }
        return url(of: attachment, in: folder)
    }

    // MARK: Copying

    /// Copies one file under a fresh name, so two pictures called `shot.png`
    /// never collide.
    private func copy(_ url: URL, into directory: URL) throws -> URL {
        let ext = url.pathExtension.lowercased()
        let name = Self.timestamp() + "-" + UUID().uuidString.prefix(8).lowercased() + "." + ext
        let destination = directory.appendingPathComponent(name)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.timeZone = .current
        return formatter.string(from: Date())
    }
}
