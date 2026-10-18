import Foundation

/// The rules Claude follows to write a plan, as plain text.
///
/// Three places hand these rules to Claude: the MCP tool descriptions, the
/// prompts of Flow's own Claude session, and the skill. The first two read
/// them from here. A test checks that the skill holds the same words, so the
/// three copies cannot drift apart.
public enum AuthorRules {

    /// Keeps the voice and the screen together.
    public static let narration = """
        Match the narration to the slide. A bullet is a short phrase of 8 words \
        at most. It names the point and stops. Write one stepNotes line for \
        every bullet, in the same order. Open each line with that bullet's own \
        words, then add one sentence the bullet does not say. Flow speaks line i \
        as it reveals bullet i, so the reader hears what they read. Walk a \
        diagram the same way with diagramSteps. Keep notes for the title, prose \
        and code slides, which reveal at once.

        Signpost every slide. The first spoken line says what the slide covers, \
        in words the title does not already hold. The last spoken line names \
        what the next slide covers, so the listener never drifts.
        """

    /// Closes a change plan with a few questions.
    public static let quiz = """
        End a change plan with three to five quiz slides, after the risks slide. \
        Each one asks about an important point, never a detail. Put four choices in \
        bullets, the zero-based index of the right choice in answer, why it is right \
        in reason, and the title of the slide that teaches it in source. Write two \
        stepNotes lines: the first asks the question, the second explains the answer.
        """

    /// Puts the problem before the answer, after Barbara Minto's Pyramid
    /// Principle. `PlanShape` checks the order.
    public static let storyBeats = """
        Tell a change plan as a story. Give every slide but a quiz slide a beat, \
        in this order: situation, complication, resolution, risk. A situation slide \
        says how the code works today. A complication slide says what is wrong with \
        that. A resolution slide says what the change does. A risk slide says what \
        could go wrong.
        """

    /// Frames each slide as a question and its answer. People remember an
    /// answer better when they hear the question first.
    public static let questions = """
        Frame every slide as a question and its answer. Put the question the \
        slide answers in question. Ask the high-level question on the title \
        slide. Each later slide asks about one part, or about why that part \
        matters. Flow shows the question above the title and speaks it first. A \
        quiz slide needs no question, because it already asks one.
        """

    /// Every rule, in the order a plan meets them.
    public static let all = [storyBeats, questions, narration, quiz]
}
