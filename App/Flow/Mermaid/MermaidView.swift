import SwiftUI
import WebKit

/// Renders a Mermaid diagram and lets the user click a node to comment on it.
///
/// `mermaid.min.js` is bundled, and the page is loaded from the app bundle, so
/// diagrams render with no network at all.
struct MermaidView: NSViewRepresentable {

    let source: String
    /// Nodes that already carry a comment. They get a marker.
    let commentedNodeIDs: [String]
    let onNodeClick: (String, String) -> Void

    @Environment(\.colorScheme) private var colorScheme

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
        let signature = "\(source)|\(colorScheme)|\(commentedNodeIDs.sorted().joined(separator: ","))"
        guard context.coordinator.lastSignature != signature else { return }
        context.coordinator.lastSignature = signature

        guard let bundleURL = Bundle.main.resourceURL else { return }
        webView.loadHTMLString(
            Self.page(source: source, dark: colorScheme == .dark, commented: commentedNodeIDs),
            baseURL: bundleURL
        )
    }

    // MARK: The page

    static func page(source: String, dark: Bool, commented: [String]) -> String {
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
          html, body { margin: 0; background: transparent; height: 100%; }
          #wrap { display: flex; align-items: center; justify-content: center;
                  height: 100%; padding: 8px; box-sizing: border-box; }
          .mermaid { max-width: 100%; }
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
          function send(id, label) {
            window.webkit.messageHandlers.flow.postMessage({ id: id, label: label });
          }
          function wire() {
            document.querySelectorAll('.node, .cluster').forEach(function (node) {
              // Mermaid ids look like "flowchart-mcp-3"; recover the author's id.
              const raw = node.id || '';
              const parts = raw.split('-');
              const id = parts.length > 2 ? parts.slice(1, -1).join('-') : raw;
              const label = (node.textContent || '').trim();
              if (commented.indexOf(id) !== -1) node.classList.add('flow-commented');
              node.addEventListener('click', function (event) {
                event.preventDefault();
                send(id, label);
              });
            });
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
                fontSize: '16px'
              }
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
