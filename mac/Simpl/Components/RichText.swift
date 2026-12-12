import SwiftUI
import WebKit

/// Canvas's own rich text inside a native screen (an announcement, a discussion, an assignment's instructions, a page):
/// the HTML the page has already cleaned, in a small web view that grows to the height of what it holds — the Mac's
/// system font, its colours in light and dark (a formula, which Canvas draws as black on clear, turned light in dark),
/// pictures at the width of the column. It shares the Canvas session, so the course's own pictures and files load. A
/// link clicked in it goes through the app; the scroll wheel scrolls the screen around it, never the text inside.
struct RichText: View {
    let html: String
    var size: CGFloat = 14
    /// (courses-1) Its words drawn natively, as plain text, until the web view has measured what it holds: a web view
    /// paints in a process of its own, and on a busy Mac a discussion's post stood as an empty strip with nothing to say
    /// its words were missing. Once measured, the web view's own drawing (links, pictures, formulas) fades in instead.
    var placeholder = false
    @EnvironmentObject private var engine: Engine
    @State private var height: CGFloat = 24
    @State private var measured = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let waiting = placeholder && !measured
        ZStack(alignment: .topLeading) {
            HTMLBlock(html: html, base: engine.web.baseURL, size: size, height: $height, measured: $measured) { url in engine.openLink(url) }
                .frame(height: waiting ? 1 : height) // (laid out at the column's width, measuring, out of sight)
                .opacity(waiting ? 0 : 1)
                .accessibilityHidden(waiting)
            if waiting {
                Text(RichText.plainText(html))
                    .font(.system(size: size))
                    .lineSpacing(size * 0.36)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.2), value: measured) // (a crossfade, once)
        .accessibilityElement(children: .contain)
        .task(id: html) {
            // (the screenshot suite: a post whose web view never measured is said in the console, its words natively shown)
            guard placeholder, UserDefaults.standard.string(forKey: "SimplShotFile") != nil else { return }
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if !Task.isCancelled, !measured { NSLog("[richtext] not measured after 12 s, shown as plain text: %@", String(html.prefix(48))) }
        }
    }

    /// HTML's words as plain text: a line for each paragraph, line break and list item, the tags left out, the common
    /// entities written out. For a placeholder only — the web view draws the real thing.
    static func plainText(_ html: String) -> String {
        var s = html
        for (pattern, with) in [("(?i)<br\\s*/?>", "\n"), ("(?i)</(p|div|li|h[1-6]|tr|blockquote)>", "\n"), ("(?i)<li[^>]*>", "• "), ("<[^>]+>", "")] {
            s = s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        for (entity, char) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"), ("&mdash;", "—"), ("&ndash;", "–"), ("&amp;", "&")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        let lines = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }
}

/// A web view that never takes the scroll wheel: what it holds is as tall as it is, so a scroll over it is the page's.
/// (1.4.11) Words selected past the edge of what the screen shows scroll the screen on (EdgeScroll).
final class PassThroughWebView: WKWebView {
    private lazy var edge = EdgeScroll(self) { [weak self] e in self?.passDrag(e) }

    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        edge.dragged(event)
    }

    override func mouseUp(with event: NSEvent) {
        edge.ended()
        super.mouseUp(with: event)
    }

    private func passDrag(_ e: NSEvent) { super.mouseDragged(with: e) }
}

/// (1.4.11) A drag held at or past the top or bottom of the scroll view around a web view — words being selected —
/// scrolls that scroll view, as a text view's selection does, and goes on while the pointer is held there. A web view as
/// tall as what it holds has nothing of its own to scroll, so WebKit's own scrolling while selecting did nothing and
/// the selection stopped at the window's edge. Once scrolled, the drag is told to the page again where the pointer now
/// is over it, so the selection reaches the words just brought into view.
///
/// It starts 20 points inside the edge (as WebKit's own does, so a window against the foot of the screen still
/// scrolls) and the further past it the pointer goes, the faster: slow at the edge, quick well beyond it.
@MainActor
final class EdgeScroll {
    private weak var view: NSView?
    private let redrag: (NSEvent) -> Void
    private var last: NSEvent?
    private var timer: Timer?
    private var tickedAt: TimeInterval = 0
    static let belt: CGFloat = 20

    init(_ view: NSView, redrag: @escaping (NSEvent) -> Void) {
        self.view = view
        self.redrag = redrag
    }

    /// The pointer moved with the button down: scrolling started if it is in the edge's belt, stopped if it left it.
    func dragged(_ e: NSEvent) {
        last = e
        if speed(e) == 0 { stop(); return }
        guard timer == nil else { return }
        tickedAt = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common) // (it runs while a drag is being tracked too)
        timer = t
    }

    /// The button let go (or the view gone): no more scrolling.
    func ended() {
        stop()
        last = nil
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Points a second to scroll for where the pointer is: negative towards the top, positive towards the foot, 0 when
    /// it is clear of both edges (the scroll view's insets — the toolbar over the content — count as past the top).
    private func speed(_ e: NSEvent) -> CGFloat {
        guard let v = view, v.window != nil, let sv = v.enclosingScrollView else { return 0 }
        let p = sv.convert(e.locationInWindow, from: nil)
        let h = sv.bounds.height
        let fromTop = sv.isFlipped ? p.y : h - p.y
        let top = sv.contentInsets.top + EdgeScroll.belt
        let foot = h - sv.contentInsets.bottom - EdgeScroll.belt
        guard foot > top else { return 0 }
        let rate = { (d: CGFloat) in min(3000, 90 + d * 30) } // (90 pt/s at the belt's start, 690 at the edge, 3000 at most)
        if fromTop < top { return -rate(top - fromTop) }
        if fromTop > foot { return rate(fromTop - foot) }
        return 0
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.05, max(0, now - tickedAt))
        tickedAt = now
        guard let e = last, let v = view, v.window != nil, NSEvent.pressedMouseButtons & 1 != 0 || EdgeScroll.probing,
              let sv = v.enclosingScrollView, let doc = sv.documentView else { ended(); return }
        let s = speed(e)
        guard s != 0 else { stop(); return }
        let clip = sv.contentView
        var b = clip.bounds
        b.origin.y += (doc.isFlipped ? 1 : -1) * s * CGFloat(dt)
        b = clip.constrainBoundsRect(b) // (held at the top and the foot, the insets allowed for)
        guard abs(b.origin.y - clip.bounds.origin.y) >= 0.25 else { return } // (at the end already: the drag waits)
        clip.scroll(to: b.origin)
        sv.reflectScrolledClipView(clip)
        if let again = NSEvent.mouseEvent(with: .leftMouseDragged, location: e.locationInWindow, modifierFlags: e.modifierFlags,
                                          timestamp: now, windowNumber: e.windowNumber, context: nil,
                                          eventNumber: e.eventNumber, clickCount: e.clickCount, pressure: e.pressure) {
            redrag(again)
        }
    }

    /// (the screenshot suite's probe: its button is down though no hand holds the mouse)
    static var probing = false
    private static var probed = false
    private static var asked = 0

    /// (1.4.11, the screenshot suite: -SimplSelectProbe YES) Six seconds after the last rich text measures (the screen
    /// pushed over the course's home, its words drawn), the top one on show is selected as a hand would: pressed on its
    /// first line, dragged to just above the foot of its screen, then into the foot and held there. The console says how
    /// far the screen scrolled and how many characters were selected before and after the hold ("SimplSelectProbe:
    /// scrolled yes (0 → 412, …), selection 180 → 655").
    static func probe() {
        guard !probed else { return }
        asked += 1
        let mine = asked
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { MainActor.assumeIsolated {
            guard mine == EdgeScroll.asked, !EdgeScroll.probed else { return } // (another measured since: its own wait)
            EdgeScroll.probed = true
            func texts(_ v: NSView?) -> [PassThroughWebView] {
                guard let v, !v.isHidden else { return [] }
                if let w = v as? PassThroughWebView { return [w] }
                return v.subviews.flatMap { texts($0) }
            }
            let shown = NSApp.windows.filter { $0.isVisible }.flatMap { texts($0.contentView) }.filter { w in
                guard let sv = w.enclosingScrollView else { return false }
                return w.convert(w.bounds, to: nil).intersects(sv.convert(sv.bounds, to: nil))
            }
            guard let web = shown.max(by: { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY }),
                  let window = web.window, let sv = web.enclosingScrollView else {
                NSLog("SimplSelectProbe: no rich text on show in a scroll view")
                return
            }
            let clip = sv.contentView
            let before = clip.bounds.origin.y
            let seen = sv.convert(sv.bounds, to: nil) // (in the window: its top is maxY)
            let top = seen.maxY - sv.contentInsets.top, foot = seen.minY + sv.contentInsets.bottom
            let words = web.convert(web.bounds, to: nil)
            let start = NSPoint(x: words.minX + 12, y: min(words.maxY, top) - 10)
            let near = NSPoint(x: words.minX + 60, y: foot + EdgeScroll.belt + 40)
            let edge = NSPoint(x: words.minX + 60, y: foot + 6)
            func event(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            func selected(_ done: @escaping (Int) -> Void) {
                web.evaluateJavaScript("String(getSelection()).length") { r, _ in done((r as? NSNumber)?.intValue ?? -1) }
            }
            guard start.y > near.y, let down = event(.leftMouseDown, start) else {
                NSLog("SimplSelectProbe: no room (the rich text's top %.0f, the screen's foot %.0f)", Double(start.y), Double(foot))
                return
            }
            EdgeScroll.probing = true
            web.mouseDown(with: down)
            for i in 1...4 { // (a few steps down to just above the foot: no scrolling yet)
                let p = NSPoint(x: start.x + (near.x - start.x) * CGFloat(i) / 4, y: start.y + (near.y - start.y) * CGFloat(i) / 4)
                if let d = event(.leftMouseDragged, p) { web.mouseDragged(with: d) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated {
                selected { chars in
                    let still = clip.bounds.origin.y
                    if let d = event(.leftMouseDragged, edge) { web.mouseDragged(with: d) } // (into the foot, and held)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated {
                        selected { after in
                            let moved = clip.bounds.origin.y
                            if let up = event(.leftMouseUp, edge) { web.mouseUp(with: up) }
                            EdgeScroll.probing = false
                            NSLog("SimplSelectProbe: scrolled %@ (%.0f → %.0f, still %@ before the foot), selection %d → %d",
                                  abs(moved - still) > 20 ? "yes" : "no", Double(before), Double(moved),
                                  abs(still - before) < 1 ? "yes" : "no", chars, after)
                        }
                    } }
                }
            } }
        } }
    }
}

struct HTMLBlock: NSViewRepresentable {
    let html: String
    let base: URL
    var size: CGFloat = 14
    @Binding var height: CGFloat
    /// (1.3.17) Maths written as TeX ($$…$$, Alta's $_…$_, \(…\), \[…\]) typeset with the KaTeX the app carries.
    var math = false
    /// (courses-1) Set once the page inside has told its height for the first time (RichText's placeholder waits on it).
    var measured: Binding<Bool>? = nil
    let onLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let ucc = WKUserContentController()
        ucc.add(WeakHandler(context.coordinator), name: "size")
        if math { for s in TeX.scripts { ucc.addUserScript(s) } } // (before the sizer: it measures the typeset page)
        ucc.addUserScript(WKUserScript(source: HTMLBlock.readableInk, injectionTime: .atDocumentEnd, forMainFrameOnly: true)) // (1.3.141)
        ucc.addUserScript(WKUserScript(source: math ? HTMLBlock.mathSizer : HTMLBlock.sizer, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController = ucc
        let v = PassThroughWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 24), configuration: config)
        v.setValue(false, forKey: "drawsBackground") // (the card shows through)
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        context.coordinator.load(v, html: html, base: base, size: size)
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loaded != html { context.coordinator.load(v, html: html, base: base, size: size) }
    }

    static func dismantleNSView(_ v: WKWebView, coordinator: Coordinator) {
        v.configuration.userContentController.removeScriptMessageHandler(forName: "size")
        v.navigationDelegate = nil
        v.uiDelegate = nil
    }

    /// (1.3.141) Words the page coloured itself (Canvas's editor writes its dark grey into the text, a teacher's highlight
    /// behind it) made to read in either appearance, as the web's prose does (course.js fitInk): each colour measured
    /// against what is behind it — the nearest background the page paints, else the card — and, below a contrast of 3,
    /// moved in lightness, its hue kept, until it reads (4.5). Done again when the appearance changes.
    static let readableInk = #"""
    (function(){
      var MIN=3,AIM=4.5;
      function rgb(css){var m=/rgba?\(([^)]+)\)/.exec(css||'');if(!m)return null;var p=m[1].split(/[\s,\/]+/).filter(Boolean).map(Number);return{r:p[0],g:p[1],b:p[2],a:p.length>3?p[3]:1};}
      function lum(c){function f(v){v/=255;return v<=0.03928?v/12.92:Math.pow((v+0.055)/1.055,2.4);}return 0.2126*f(c.r)+0.7152*f(c.g)+0.0722*f(c.b);}
      function con(a,b){return(Math.max(a,b)+0.05)/(Math.min(a,b)+0.05);}
      function hsl(c){var R=c.r/255,G=c.g/255,B=c.b/255,mx=Math.max(R,G,B),mn=Math.min(R,G,B),d=mx-mn,l=(mx+mn)/2,h=0;if(d){h=mx===R?((G-B)/d)%6:mx===G?(B-R)/d+2:(R-G)/d+4;h*=60;if(h<0)h+=360;}return{h:h,s:d?d/(1-Math.abs(2*l-1)):0,l:l};}
      function fromHsl(h,s,l){function k(n){return(n+h/30)%12;}var a=s*Math.min(l,1-l);function f(n){return Math.round(255*(l-a*Math.max(-1,Math.min(k(n)-3,9-k(n),1))));}return{r:f(0),g:f(8),b:f(4)};}
      function readable(c,plate){var x=hsl(c),sat=Math.min(0.8,x.s),pl=lum(plate),up=con(pl,1)>=con(pl,0);var l=up?Math.min(0.96,Math.max(0.72,1-x.l)):Math.max(0.08,Math.min(0.32,1-x.l));for(var i=0;i<12&&con(lum(fromHsl(x.h,sat,l)),pl)<AIM;i++)l=up?Math.min(0.98,l+0.03):Math.max(0.04,l-0.03);return'hsl('+Math.round(x.h)+','+Math.round(sat*100)+'%,'+Math.round(l*100)+'%)';}
      function pass(){
        if(!document.body)return;
        document.querySelectorAll('[data-simpl-ink]').forEach(function(e){e.style.removeProperty('color');e.removeAttribute('data-simpl-ink');});
        var dark=matchMedia('(prefers-color-scheme: dark)').matches;
        var card=dark?{r:30,g:30,b:32}:{r:255,g:255,b:255};
        var plates=new Map();
        function plateOf(el){for(var p=el;p&&p!==document.documentElement;p=p.parentElement){if(plates.has(p))return plates.get(p);var st=getComputedStyle(p);if(st.backgroundImage&&st.backgroundImage!=='none'&&!/gradient/.test(st.backgroundImage)){plates.set(p,null);return null;}var bg=rgb(st.backgroundColor);if(bg&&bg.a>0.5){plates.set(p,bg);return bg;}}return card;}
        var holders=new Set(),tw=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT,{acceptNode:function(n){return/\S/.test(n.nodeValue)?NodeFilter.FILTER_ACCEPT:NodeFilter.FILTER_REJECT;}});
        while(tw.nextNode()){var e=tw.currentNode.parentElement;if(e&&!e.closest('.katex'))holders.add(e);}
        var fixes=[];
        holders.forEach(function(el){var plate=plateOf(el);if(!plate)return;var c=rgb(getComputedStyle(el).color);if(!c||c.a<0.2)return;var seen=c.a<1?{r:c.r*c.a+plate.r*(1-c.a),g:c.g*c.a+plate.g*(1-c.a),b:c.b*c.a+plate.b*(1-c.a)}:c;if(con(lum(seen),lum(plate))>=MIN)return;fixes.push([el,readable(seen,plate)]);});
        fixes.forEach(function(f){f[0].style.setProperty('color',f[1],'important');f[0].setAttribute('data-simpl-ink','');});
      }
      pass();
      try{matchMedia('(prefers-color-scheme: dark)').addEventListener('change',pass);}catch(e){}
    })();
    """#

    /// The height of what it holds, told whenever it changes (a picture loading, the window narrowing).
    static let sizer = """
    (function(){var last=0;function post(){var h=Math.ceil(document.documentElement.getBoundingClientRect().height);if(h!==last){last=h;window.webkit.messageHandlers.size.postMessage(h);}}
    try{new ResizeObserver(post).observe(document.documentElement);}catch(e){}
    window.addEventListener('load',post);document.querySelectorAll('img').forEach(function(i){i.addEventListener('load',post);});post();})();
    """

    /// (1.3.17) For typeset maths: the height of everything in it, KaTeX's struts and raised exponents (which reach past
    /// their boxes) included, and never a scroll bar — a bar narrowing the page made it taller, and measured again,
    /// and so on. A font arriving later still moves it.
    static let mathSizer = """
    (function(){var st=document.createElement('style');st.textContent='html,body{overflow:hidden!important}';(document.head||document.documentElement).appendChild(st);
    var last=0;function post(){var b=document.body;var h=Math.ceil(Math.max(b?b.scrollHeight:0,b?b.getBoundingClientRect().height:0));if(h!==last){last=h;window.webkit.messageHandlers.size.postMessage(h);}}
    try{new ResizeObserver(post).observe(document.body||document.documentElement);}catch(e){}
    if(document.fonts&&document.fonts.ready)document.fonts.ready.then(post);
    window.addEventListener('load',post);post();})();
    """

    static func page(_ body: String, size: CGFloat) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <style>
        :root{color-scheme:light dark}
        html,body{margin:0;padding:0;background:transparent}
        body{font:\(Int(size))px/1.55 -apple-system,system-ui,sans-serif;color:CanvasText;overflow-wrap:anywhere;-webkit-font-smoothing:antialiased}
        a{color:-apple-system-control-accent;text-decoration:none}
        a:hover{text-decoration:underline}
        img,video{max-width:100%;height:auto;border-radius:8px}
        img.equation_image,img[src*="/equation_images/"]{border-radius:0;vertical-align:middle;display:inline-block}
        @media (prefers-color-scheme:dark){img.equation_image,img[src*="/equation_images/"]{filter:invert(1) hue-rotate(180deg)}}
        iframe{max-width:100%;width:100%;aspect-ratio:16/9;height:auto;border:0;border-radius:10px}
        table{border-collapse:collapse;max-width:100%;display:block;overflow-x:auto}
        td,th{border:1px solid rgba(128,128,128,.3);padding:6px 9px;vertical-align:top}
        pre,code{white-space:pre-wrap;font:12.5px ui-monospace,Menlo,monospace}
        blockquote{margin:10px 0;padding-left:14px;border-left:3px solid rgba(128,128,128,.4);color:rgba(128,128,128,1)}
        h1,h2,h3,h4{line-height:1.25;margin:18px 0 8px;letter-spacing:-.01em}
        h1{font-size:1.45em}h2{font-size:1.28em}h3{font-size:1.12em}
        p{margin:0 0 11px}
        body>*:first-child{margin-top:0}body>*:last-child{margin-bottom:0}
        ul,ol{padding-left:24px}
        li{margin:3px 0}
        hr{border:0;border-top:1px solid rgba(128,128,128,.3)}
        ::selection{background:rgba(10,132,255,.28)}
        </style></head><body>\(body)</body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: HTMLBlock
        var loaded: String?

        init(_ parent: HTMLBlock) { self.parent = parent }

        func load(_ v: WKWebView, html: String, base: URL, size: CGFloat) {
            loaded = html
            v.loadHTMLString(HTMLBlock.page(html, size: size), baseURL: base)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "size", let n = message.body as? NSNumber else { return }
            let h = max(CGFloat(truncating: n), 8)
            if parent.math, UserDefaults.standard.string(forKey: "SimplShotFile") != nil { // (the screenshot suite: what each maths block measured)
                NSLog("[tex] %.0f pt: %@", Double(h), String(parent.html.prefix(48)))
            }
            if abs(h - parent.height) > 0.5 {
                DispatchQueue.main.async { self.parent.height = h }
            }
            if let m = parent.measured, !m.wrappedValue {
                DispatchQueue.main.async { m.wrappedValue = true } // (after the height above: the view grows, then shows)
            }
            if UserDefaults.standard.bool(forKey: "SimplSelectProbe") { // (1.4.11, the screenshot suite)
                DispatchQueue.main.async { MainActor.assumeIsolated { EdgeScroll.probe() } }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // a link clicked in the text: the app opens it (a native screen, Canvas's window, or the browser)
            if navigationAction.navigationType == .linkActivated, navigationAction.targetFrame?.isMainFrame ?? true, let url = navigationAction.request.url {
                decisionHandler(.cancel)
                parent.onLink(url)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url { parent.onLink(url) }
            return nil
        }
    }
}

/// A script message handler held weakly, so the web view's controller never keeps its coordinator alive.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// (1.3.17) TeX in a page, typeset with the KaTeX the app carries (the extension's own copy, lib/vendor/katex): its
/// script and its stylesheet put in first, then every $$…$$, $_…$_ (Knewton Alta's inline maths), \[…\] and \(…\) in
/// the page's text typeset in place. With no KaTeX to hand the TeX stays as written.
enum TeX {
    static let folder: URL? = Bundle.main.url(forResource: "extension", withExtension: nil)?.appendingPathComponent("lib/vendor/katex", isDirectory: true)

    static let scripts: [WKUserScript] = {
        guard let dir = folder,
              let katex = try? String(contentsOf: dir.appendingPathComponent("katex.min.js"), encoding: .utf8),
              let css = try? String(contentsOf: dir.appendingPathComponent("katex-css.js"), encoding: .utf8) else { return [] }
        // (the stylesheet's fonts from the app's own copies: url(fonts/…) pointed at the folder they are in)
        let fonts = dir.appendingPathComponent("fonts", isDirectory: true).absoluteString
        let place = "(function(){try{var c=String(self.BCV_KATEX_CSS||'').split('url(fonts/').join('url(\(fonts)');var s=document.createElement('style');s.textContent=c;(document.head||document.documentElement).appendChild(s);}catch(e){}})();"
        return [
            WKUserScript(source: css + "\n" + place, injectionTime: .atDocumentEnd, forMainFrameOnly: true),
            WKUserScript(source: katex, injectionTime: .atDocumentEnd, forMainFrameOnly: true),
            WKUserScript(source: typeset, injectionTime: .atDocumentEnd, forMainFrameOnly: true),
        ]
    }()

    static let typeset = #"""
    (function () {
      if (!window.katex || !document.body) return;
      var dec = function (t) { var x = document.createElement('textarea'); x.innerHTML = t.replace(/<br\s*\/?>/gi, ' '); return x.value; };
      var tex = function (t, display) { try { return katex.renderToString(dec(t), { displayMode: display, throwOnError: false }); } catch (e) { return t; } };
      document.body.innerHTML = document.body.innerHTML
        .replace(/\$\$([\s\S]+?)\$\$/g, function (m, t) { return tex(t, true); })
        .replace(/\$_([\s\S]+?)\$_/g, function (m, t) { return tex(t, false); })
        .replace(/\\\[([\s\S]+?)\\\]/g, function (m, t) { return tex(t, true); })
        .replace(/\\\(([\s\S]+?)\\\)/g, function (m, t) { return tex(t, false); });
    })();
    """#
}
