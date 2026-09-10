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

    // MARK: The page

    static func page(
        source: String,
        dark: Bool,
        commented: [String],
        stepsJSON: String,
        step: Int,
        fontSize: Double,
        still: Bool
    ) -> String {
        let text = dark ? "#e6e6e6" : "#1c1c1e"
        let line = dark ? "#8a8a8e" : "#6c6c70"
        let fill = dark ? "#2c2c2e" : "#f2f2f7"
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
          .node, .cluster, .edgePath, .edgeLabel, .messageText, .flowchart-link {
            transition: \(still ? "none" : "opacity .28s ease");
          }
          .flow-dim { opacity: 0.18; }
          .flow-current rect, .flow-current polygon, .flow-current circle,
          .flow-current path { stroke: #0a84ff !important; stroke-width: 3px !important; }
          /* A node is clickable, and says so. */
          .node, .cluster { cursor: pointer; }
          .node:hover rect, .node:hover polygon, .node:hover circle,
          .node:hover path { stroke-width: 2.5px !important; }
          .flow-commented rect, .flow-commented polygon, .flow-commented circle,
          .flow-commented path { stroke: #ff9500 !important; stroke-width: 2.5px !important; }
          #error { color: #ff453a; font: 13px -apple-system, system-ui; padding: 12px; }
        </style>
        <script src="mermaid.min.js"></script>
        </head>
        <body>
          <div id="wrap"><pre class="mermaid" id="graph">\(escaped(source))</pre></div>
          <script>
          const commented = \(commentedJSON);
          const steps = \(stepsJSON);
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
