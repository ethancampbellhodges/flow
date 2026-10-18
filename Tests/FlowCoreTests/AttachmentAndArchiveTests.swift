import Foundation
import Testing
@testable import FlowCore

/// Writes a tiny real PNG, so a copy has something to copy.
private func makeImage(named name: String, in directory: URL) throws -> URL {
    let url = directory.appendingPathComponent(name)
    // A 1×1 PNG. The bytes do not matter; the file existing does.
    let png = Data(base64Encoded: """
        iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmM\
        IQAAAABJRU5ErkJggg==
        """)!
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try png.write(to: url)
    return url
}

@Suite struct AttachmentTests {

    /// A picture attached to a comment must end up inside the plan folder, so
    /// the folder can be copied or zipped and still hold everything.
    @Test func copiesAnImageIntoThePlanFolder() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            let folder = try store.create(plan)

            let source = try makeImage(named: "shot.png", in: paths.root.appendingPathComponent("source"))
            let attachments = try AttachmentStore(paths: paths).attach([source], to: folder)

            #expect(attachments.count == 1)
            let copied = folder.imagesDirectory.appendingPathComponent(attachments[0].fileName)
            #expect(FileManager.default.fileExists(atPath: copied.path))
            #expect(copied.pathExtension == "png")
            // The original stays where it was.
            #expect(FileManager.default.fileExists(atPath: source.path))
        }
    }

    /// Two files called `shot.png` must both survive the copy.
    @Test func givesEveryCopyItsOwnName() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let folder = try store.create(makePlan())

            let first = try makeImage(named: "shot.png", in: paths.root.appendingPathComponent("a"))
            let second = try makeImage(named: "shot.png", in: paths.root.appendingPathComponent("b"))
            let attachments = try AttachmentStore(paths: paths).attach([first, second], to: folder)

            #expect(attachments.count == 2)
            #expect(attachments[0].fileName != attachments[1].fileName)
        }
    }

    /// Anything that is not an image is dropped, not copied.
    @Test func ignoresAFileThatIsNotAnImage() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let folder = try store.create(makePlan())

            let directory = paths.root.appendingPathComponent("source")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let text = directory.appendingPathComponent("notes.txt")
            try Data("hello".utf8).write(to: text)

            let attachments = try AttachmentStore(paths: paths).attach([text], to: folder)
            #expect(attachments.isEmpty)
        }
    }

    /// A new plan has no folder yet, so its pictures wait in staging and move
    /// in when the plan lands.
    @Test func movesStagedImagesIntoANewPlan() throws {
        try withTemporaryFlowHome { paths in
            let attachments = AttachmentStore(paths: paths)
            let source = try makeImage(named: "screen.png", in: paths.root.appendingPathComponent("source"))
            let staged = try attachments.stage([source])

            #expect(staged.count == 1)
            #expect(attachments.stagedFiles().count == 1)

            let folder = try PlanStore(paths: paths).create(makePlan())
            let adopted = try attachments.adoptStaged(into: folder)

            #expect(adopted.count == 1)
            #expect(attachments.stagedFiles().isEmpty)
            let copied = folder.imagesDirectory.appendingPathComponent(adopted[0].fileName)
            #expect(FileManager.default.fileExists(atPath: copied.path))
        }
    }

    /// `url(of:)` answers `nil` once the file is gone, so a missing picture
    /// shows as missing rather than as a broken path.
    @Test func reportsAMissingImage() throws {
        try withTemporaryFlowHome { paths in
            let folder = try PlanStore(paths: paths).create(makePlan())
            let store = AttachmentStore(paths: paths)
            let source = try makeImage(named: "gone.png", in: paths.root.appendingPathComponent("source"))
            let attachment = try store.attach([source], to: folder)[0]

            #expect(store.url(of: attachment, in: folder) != nil)
            try FileManager.default.removeItem(at: folder.imagesDirectory.appendingPathComponent(attachment.fileName))
            #expect(store.url(of: attachment, in: folder) == nil)
        }
    }

    /// Every `comments.json` written before `images` existed must still load.
    @Test func loadsACommentWrittenWithoutImages() throws {
        let json = """
            {
              "id": "\(UUID().uuidString)",
              "planID": "\(UUID().uuidString)",
              "planVersion": 1,
              "slideID": "\(UUID().uuidString)",
              "slideTitle": "Overview",
              "anchor": { "slide": {} },
              "text": "Written by an older build",
              "createdAt": "2026-09-09T08:02:07.000Z",
              "status": "open"
            }
            """
        let comment = try FlowJSON.decoder.decode(FlowCore.Comment.self, from: Data(json.utf8))
        #expect(comment.images == nil)
        #expect(comment.text == "Written by an older build")
    }
}

@Suite struct ArchiveTests {

    /// Archiving writes a marker file. Nothing in `plan.json` changes, so the
    /// app and `flow-mcp` still never write the same file.
    @Test func marksAPlanArchived() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            let folder = try store.create(plan)

            #expect(!store.isArchived(id: plan.id))
            try store.setArchived(true, id: plan.id)

            #expect(store.isArchived(id: plan.id))
            #expect(FileManager.default.fileExists(atPath: folder.archiveFile.path))
            #expect(store.archivedIDs() == [plan.id])
            // The plan itself is untouched.
            #expect(try store.load(id: plan.id).version == 1)
        }
    }

    /// Unarchiving removes the marker, and the plan comes back.
    @Test func bringsAPlanBack() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            try store.setArchived(true, id: plan.id)
            try store.setArchived(false, id: plan.id)

            #expect(!store.isArchived(id: plan.id))
            #expect(store.archivedIDs().isEmpty)
        }
    }

    /// Unarchiving a plan that was never archived does nothing bad.
    @Test func unarchivingTwiceIsSafe() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            try store.setArchived(false, id: plan.id)
            #expect(!store.isArchived(id: plan.id))
        }
    }

    /// Both actions land in the log, so the record says what happened.
    @Test func recordsBothActionsInTheHistory() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            try store.setArchived(true, id: plan.id)
            try store.setArchived(false, id: plan.id)

            let kinds = store.history(of: plan.id).map(\.kind)
            #expect(kinds.contains(.archived))
            #expect(kinds.contains(.unarchived))
        }
    }

    /// An archived plan still loads and still lists. Only the sidebar and
    /// `list_plans` hide it.
    @Test func keepsAnArchivedPlanReadable() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)
            try store.setArchived(true, id: plan.id)

            #expect(store.list().count == 1)
            #expect(try store.load(id: plan.id).title == plan.title)
        }
    }
}
