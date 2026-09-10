import Foundation

/// Renders a plan as Markdown, written beside `plan.json` as `plan.md`.
///
/// The JSON is the record; this is the copy a person reads in Finder, greps, or
/// pastes into a message. It is regenerated on every write.
public enum PlanMarkdown {

    public static func render(_ plan: Plan) -> String {
        var out = "# \(plan.title)\n\n"
        if let summary = plan.summary { out += "\(summary)\n\n" }

        out += "- Kind: \(plan.purpose.rawValue)\n"
        out += "- Version: \(plan.version)\n"
        out += "- Created: \(stamp(plan.createdAt))\n"
        out += "- Updated: \(stamp(plan.updatedAt))\n"
        if let project = plan.project { out += "- Project: `\(project)`\n" }
        if !plan.tags.isEmpty { out += "- Tags: \(plan.tags.joined(separator: ", "))\n" }
        out += "- Plan id: `\(plan.id.uuidString)`\n\n---\n\n"

        for (index, slide) in plan.slides.enumerated() {
            out += "## \(index + 1). \(slide.title)\n\n"
            if let body = slide.body { out += "\(body)\n\n" }
            if let bullets = slide.bullets, !bullets.isEmpty {
                for (item, bullet) in bullets.enumerated() {
                    out += "- \(bullet)\n"
                    if let line = slide.stepNotes?[safe: item] { out += "  > \(line)\n" }
                }
                out += "\n"
            }
            if let files = slide.files, !files.isEmpty {
                for (item, path) in files.enumerated() {
                    out += "- `\(path)`\n"
                    if let line = slide.stepNotes?[safe: item] { out += "  > \(line)\n" }
                }
                out += "\n"
            }
            if let code = slide.code {
                out += "```\(code.language)\n\(code.text)\n```\n\n"
            }
            if let mermaid = slide.mermaid {
                out += "```mermaid\n\(mermaid)\n```\n\n"
            }
            if let steps = slide.diagramSteps, !steps.isEmpty {
                for step in steps {
                    out += "- \(step.nodes.joined(separator: ", "))\n"
                    if let line = step.notes { out += "  > \(line)\n" }
                }
                out += "\n"
            }
            if let notes = slide.notes {
                out += "> \(notes)\n\n"
            }
        }
        return out
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

extension Array {
    /// Nil rather than a crash when a spoken line is missing for an item.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
