import SwiftUI
import FlowCore
import WebKit

/// Renders a Mermaid diagram and lets the user click a node to comment on it.
///
/// `mermaid.min.js` is bundled, and the page is loaded from the app bundle, so
/// diagrams render with no network at all.
struct MermaidView: NSViewRepresentable {

    let source: String
    /// Nodes that already carry a comment. They get a marker.
    let commentedNodeIDs: [String]
    /// Walks the picture one group of nodes at a time. Empty means show it all.
    let steps: [DiagramStep]
    /// Which step the presenter is on.
    let revealIndex: Int
    /// Diagram text scales with the rest of the slide.
    let fontSize: Double
    /// What this diagram adds to the diagram before it. Those parts get a mark.
    var change: MermaidSource.DiagramChange? = nil
    let onNodeClick: (String, String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator {
        Coordinator(onNodeClick: onNodeClick)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "flow")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")  // let the slide show through
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let signature = [
            source,
            "\(colorScheme)",
            commentedNodeIDs.sorted().joined(separator: ","),
            stepsJSON,
            messagesJSON,
            changeJSON,
            "\(fontSize)",
            "\(reduceMotion)",
        ].joined(separator: "|")

        // Only the step changed, so move the highlight in place. Reloading the
        // page would flash the whole diagram on every advance.
        if context.coordinator.lastSignature == signature {
            guard context.coordinator.lastStep != revealIndex else { return }
            context.coordinator.lastStep = revealIndex
            webView.evaluateJavaScript("applyStep(\(revealIndex))")
            return
        }
        context.coordinator.lastSignature = signature
        context.coordinator.lastStep = revealIndex

        guard let bundleURL = Bundle.main.resourceURL else { return }
        webView.loadHTMLString(
            Self.page(
                source: source,
                dark: colorScheme == .dark,
                commented: commentedNodeIDs,
                stepsJSON: stepsJSON,
                messagesJSON: messagesJSON,
                changeJSON: changeJSON,
                step: revealIndex,
                fontSize: fontSize,
                still: reduceMotion
            ),
            baseURL: bundleURL
        )
    }

    /// The node groups, as JSON the page reads.
    private var stepsJSON: String {
        let groups = steps.map(\.nodes)
        guard let data = try? JSONSerialization.data(withJSONObject: groups) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The two ends of every sequence message, in the order Mermaid draws them.
    /// A message carries no id in the SVG, so the page matches it by position.
    private var messagesJSON: String {
        let pairs = MermaidSource.messages(in: source).map { [$0.from, $0.to] }
        guard let data = try? JSONSerialization.data(withJSONObject: pairs) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The new actor ids and the positions of the new messages, as JSON the
    /// page reads.
    private var changeJSON: String {
        let object: [String: Any] = [
            "nodes": (change?.addedNodes ?? []).sorted(),
            "messages": (change?.addedMessages ?? []).sorted(),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: The page

    static func page(
        source: String,
        dark: Bool,
        commented: [String],
        stepsJSON: String,
        messagesJSON: String,
        changeJSON: String,
        step: Int,
        fontSize: Double,
        still: Bool
    ) -> String {
        let text = dark ? "#e6e6e6" : "#1c1c1e"
        let line = dark ? "#8a8a8e" : "#6c6c70"
        let fill = dark ? "#2c2c2e" : "#f2f2f7"
        // The library marks a new slide green, so a new part of a diagram is
        // green too. Blue already marks the current step.
        let added = dark ? "#30d158" : "#248a3d"
        let addedFill = dark ? "rgba(48, 209, 88, 0.22)" : "rgba(52, 199, 89, 0.18)"
        let commentedJSON = (try? String(
            decoding: JSONSerialization.data(withJSONObject: commented), as: UTF8.self
        )) ?? "[]"

        return """
        <!doctype html>
        <html><head><meta charset="utf-8">
        <style>
          html, body { margin: 0; background: transparent; height: 100%;
                       overflow: hidden; }
          #wrap { display: flex; align-items: center; justify-content: center;
                  height: 100%; padding: 16px; box-sizing: border-box; }
          .mermaid { width: 100%; height: 100%; }
          /* Mermaid writes its own max-width in pixels, which leaves a small
             graph tiny in the middle of a large slide. The viewBox does the
             scaling instead, so the picture fills the stage either way. */
          #wrap svg { width: 100% !important; height: 100% !important;
                      max-width: none !important;
                      /* The highlight stroke is drawn a little outside the
                         viewBox, and would otherwise be cut at the edge. The
                         padding above gives it room. */
                      overflow: visible; }
          .node, .cluster, .edgePath, .edgeLabel, .messageText, .messageLine0,
          .messageLine1, .flowchart-link, .flow-actor {
            transition: \(still ? "none" : "opacity .28s ease");
          }
          .flow-dim { opacity: 0.18; }
          .flow-current rect, .flow-current polygon, .flow-current circle,
          .flow-current path, .flow-current line {
            stroke: #0a84ff !important; stroke-width: 3px !important; }
          /* A node is clickable, and says so. An actor is a node here too. */
          .node, .cluster, .flow-actor { cursor: pointer; }
          .node:hover rect, .node:hover polygon, .node:hover circle,
          .node:hover path { stroke-width: 2.5px !important; }
          .flow-commented rect, .flow-commented polygon, .flow-commented circle,
          .flow-commented path, .flow-commented line {
            stroke: #ff9500 !important; stroke-width: 2.5px !important; }
          /* A part the after diagram adds. The fill and the text carry the
             mark, so the blue stroke of the current step still shows. */
          .flow-new rect, .flow-new polygon, .flow-new circle {
            fill: \(addedFill) !important; }
          .flow-new text, .flow-new tspan, text.flow-new {
            fill: \(added) !important; font-weight: 600; }
          line.flow-new, path.flow-new, .flow-new line {
            stroke: \(added) !important; stroke-width: 2.5px !important; }
          #error { color: #ff453a; font: 13px -apple-system, system-ui; padding: 12px; }
        </style>
        <script src="mermaid.min.js"></script>
        </head>
        <body>
          <div id="wrap"><pre class="mermaid" id="graph">\(escaped(source))</pre></div>
          <script>
          const commented = \(commentedJSON);
          const steps = \(stepsJSON);
          /* The two ends of each sequence message, in drawing order. */
          const messages = \(messagesJSON);
          /* What this diagram adds to the one before it. */
          const added = \(changeJSON);
          /* Every node id in the picture, in the author's own spelling. An edge
             id joins two of them, and either one may hold an underscore, so the
             ids themselves are the only safe way to split it. */
          let known = [];

          function send(id, label) {
            window.webkit.messageHandlers.flow.postMessage({ id: id, label: label });
          }

          /* Reads the author's id back out of a Mermaid DOM id such as
             "flowchart-plan_store-3". Hyphens separate; underscores do not. */
          function authorID(element) {
            const raw = element.id || '';
            const parts = raw.split('-');
            return parts.length > 2 ? parts.slice(1, -1).join('-') : raw;
          }

          /* Splits an edge id such as "L_comments_plan_store_0" into its two
             node ids. Returns null when neither half is a node in the picture. */
          function edgeEnds(raw) {
            if (raw.indexOf('L_') !== 0) return null;
            const body = raw.slice(2).replace(/_[0-9]+$/, '');
            for (let i = 0; i < known.length; i++) {
              const head = known[i];
              if (body.indexOf(head + '_') !== 0) continue;
              const tail = body.slice(head.length + 1);
              if (known.indexOf(tail) !== -1) return [head, tail];
            }
            return null;
          }

          /* A sequence diagram draws an actor, not a node, so the node rules
             above find nothing in it. Mermaid writes the author's own id into a
             name attribute on the actor's shapes, and the label sits in the
             same group, so the group is what lights and dims. */
          function actors() {
            const found = [];
            const seen = [];
            document.querySelectorAll('[name]').forEach(function (part) {
              const id = part.getAttribute('name');
              if (!id) return;
              const group = part.classList.contains('actor-line')
                ? part
                : (part.parentNode || part);
              if (seen.indexOf(group) !== -1) return;
              seen.push(group);
              group.classList.add('flow-actor');
              found.push({ id: id, group: group });
            });
            return found;
          }

          /* Lights the nodes of one step, keeps the earlier ones lit, and dims
             everything the reader has not reached. With no steps the whole
             picture stays lit. */
          function applyStep(index) {
            if (!steps.length) return;
            const seen = {};
            for (let i = 0; i <= index && i < steps.length; i++) {
              steps[i].forEach(function (id) { if (seen[id] === undefined) seen[id] = i; });
            }
            document.querySelectorAll('.node, .cluster').forEach(function (node) {
              const id = authorID(node);
              node.classList.toggle('flow-dim', seen[id] === undefined);
              node.classList.toggle('flow-current', seen[id] === index);
            });
            actors().forEach(function (actor) {
              actor.group.classList.toggle('flow-dim', seen[actor.id] === undefined);
              actor.group.classList.toggle('flow-current', seen[actor.id] === index);
            });

            /* A link belongs to the later of the two nodes it joins, so it is
               drawn with the node it points at. Mermaid emits one edge label
               per edge, in edge order, and gives it no id of its own. */
            const edges = document.querySelectorAll('.edgePath, .flowchart-link');
            const labels = document.querySelectorAll('.edgeLabels > g');
            edges.forEach(function (edge, position) {
              const ends = edgeEnds(edge.id || '');
              const lit = ends !== null
                && seen[ends[0]] !== undefined
                && seen[ends[1]] !== undefined;
              edge.classList.toggle('flow-dim', !lit);
              if (labels.length === edges.length) {
                labels[position].classList.toggle('flow-dim', !lit);
              }
            });

            /* A sequence message has no id at all, so it is matched by its
               position. Only dim when the counts agree, because a wrong pairing
               would dim the arrow the reader is on. */
            const lines = document.querySelectorAll('.messageLine0, .messageLine1');
            const texts = document.querySelectorAll('.messageText');
            if (messages.length === lines.length) {
              messages.forEach(function (pair, position) {
                const lit = seen[pair[0]] !== undefined && seen[pair[1]] !== undefined;
                lines[position].classList.toggle('flow-dim', !lit);
                if (texts.length === lines.length) {
                  texts[position].classList.toggle('flow-dim', !lit);
                }
              });
            }
          }

          /* Marks the actors and the messages the diagram adds. A message is
             matched by position, so only mark when the counts agree. */
          function markChange() {
            const nodes = added.nodes || [];
            const positions = added.messages || [];
            actors().forEach(function (actor) {
              actor.group.classList.toggle('flow-new', nodes.indexOf(actor.id) !== -1);
            });
            const lines = document.querySelectorAll('.messageLine0, .messageLine1');
            const texts = document.querySelectorAll('.messageText');
            if (messages.length !== lines.length) return;
            positions.forEach(function (position) {
              if (lines[position]) lines[position].classList.add('flow-new');
              if (texts.length === lines.length && texts[position]) {
                texts[position].classList.add('flow-new');
              }
            });
          }

          function wire() {
            document.querySelectorAll('.node, .cluster').forEach(function (node) {
              const id = authorID(node);
              known.push(id);
              const label = (node.textContent || '').trim();
              if (commented.indexOf(id) !== -1) node.classList.add('flow-commented');
              node.addEventListener('click', function (event) {
                event.preventDefault();
                send(id, label);
              });
            });
            actors().forEach(function (actor) {
              known.push(actor.id);
              const label = (actor.group.textContent || '').trim() || actor.id;
              if (commented.indexOf(actor.id) !== -1) {
                actor.group.classList.add('flow-commented');
              }
              actor.group.addEventListener('click', function (event) {
                event.preventDefault();
                send(actor.id, label);
              });
            });
            markChange();
            applyStep(\(step));
          }
          try {
            mermaid.initialize({
              startOnLoad: false,
              securityLevel: 'strict',
              theme: 'base',
              themeVariables: {
                background: 'transparent',
                primaryColor: '\(fill)',
                primaryTextColor: '\(text)',
                primaryBorderColor: '\(line)',
                lineColor: '\(line)',
                secondaryColor: '\(fill)',
                tertiaryColor: '\(fill)',
                fontSize: '\(Int(fontSize.rounded()))px'
              },
              flowchart: { useMaxWidth: false },
              sequence: { useMaxWidth: false },
              class: { useMaxWidth: false }
            });
            mermaid.run({ querySelector: '.mermaid' }).then(wire).catch(function (e) {
              document.body.innerHTML = '<div id="error">Diagram error: ' + e.message + '</div>';
            });
          } catch (e) {
            document.body.innerHTML = '<div id="error">Diagram error: ' + e.message + '</div>';
          }
          </script>
        </body></html>
        """
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let onNodeClick: (String, String) -> Void
        var lastSignature: String?
        var lastStep: Int?

        init(onNodeClick: @escaping (String, String) -> Void) {
            self.onNodeClick = onNodeClick
        }

        func userContentController(
            _ controller: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard let payload = message.body as? [String: Any],
                  let id = payload["id"] as? String else { return }
            let label = payload["label"] as? String ?? id
            onNodeClick(id, label)
        }
    }
}
