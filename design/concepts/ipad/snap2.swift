import AppKit
import WebKit
// snap <projectDir> <outDir> <scale> Name...   pictures of built artboards, drawn by WebKit
let a = CommandLine.arguments
let project = URL(fileURLWithPath: a[1], isDirectory: true), out = a[2], scale = CGFloat(Double(a[3])!)
var queue = Array(a[4...]); var active = 0
@MainActor final class Shot: NSObject, WKNavigationDelegate {
  let name: String, web: WKWebView, window: NSWindow, done: () -> Void
  init(_ n: String, done: @escaping () -> Void) {
    name = n; self.done = done
    let url = project.appendingPathComponent(n + ".dc.html")
    let s = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    let r = s.range(of: #""width":\d+,"height":\d+"#, options: .regularExpression)
    var v: [Double] = [1376, 1032]
    if let r { v = String(s[r]).split(whereSeparator: { !$0.isNumber }).compactMap { Double(String($0)) } }
    let f = NSRect(x: 0, y: 0, width: v[0], height: v[1])
    web = WKWebView(frame: f)
    window = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = web
    super.init(); web.navigationDelegate = self
    web.loadFileURL(url, allowingReadAccessTo: project)
  }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    Task { @MainActor in
      let js = """
      await document.fonts.ready; await Promise.all([...document.images].map(i=>i.decode().catch(()=>0)));
      const bg=new Set(); for(const e of document.querySelectorAll('*')) for(const q of ['',':after',':before']) for(const m of getComputedStyle(e,q||null).backgroundImage.matchAll(/url\\("([^"]+)"\\)/g)) bg.add(m[1]);
      await Promise.all([...bg].map(u=>{const i=new Image(); i.src=u; return i.decode().catch(()=>0)})); await new Promise(r=>setTimeout(r,120));
      const R=document.querySelector('.ir'), B=R.getBoundingClientRect(), out=[];
      if(!document.fonts.check('16px "RuneScape UF"')) out.push('game font missing');
      for(const e of R.querySelectorAll('*')){ const c=getComputedStyle(e); if(e.closest('[data-ok]')||e.closest('svg')) continue;
        const b=e.getBoundingClientRect(); if(!b.width||!b.height) continue;
        const t=[...e.childNodes].filter(n=>n.nodeType==3&&n.data.trim()).map(n=>n.data.trim()).join(' ').slice(0,40);
        if(t&&(b.right>B.right+1||b.bottom>B.bottom+1||b.left<B.left-1||b.top<B.top-1)) out.push('outside the frame: '+t);
        if((c.overflowX!='visible'||c.overflowY!='visible')&&!e.closest('[data-scroll]')&&c.textOverflow!='ellipsis'&&(e.scrollHeight>e.clientHeight+2||e.scrollWidth>e.clientWidth+2)&&e!==R) out.push('cut off inside .'+e.className+' by '+(e.scrollHeight-e.clientHeight)+'x'+(e.scrollWidth-e.clientWidth));
        if(t&&c.textOverflow=='ellipsis'&&e.scrollWidth>e.clientWidth+1) out.push('shortened: '+t);
        if(t&&parseFloat(c.fontSize)<15&&!e.classList.contains('badge')) out.push('smaller than 15: '+t+' '+c.fontSize);
        const p=e.parentElement, pb=p.getBoundingClientRect(); if(t&&getComputedStyle(p).overflow=='visible'&&(b.bottom>pb.bottom+3||b.right>pb.right+3)&&c.position!='absolute') out.push('spills out of .'+(p.className||p.tagName)+': '+t);
      }
      return [...new Set(out)].slice(0,25).join('\\n');
      """
      let links = (try? await web.callAsyncJavaScript("""
      const o=document.querySelector('.ir').getBoundingClientRect(); return JSON.stringify([...document.querySelectorAll('.ir a[href$=".dc.html"]')].map(e=>{const b=e.getBoundingClientRect(); return [e.getAttribute('href').replace('./',''),Math.round(b.left-o.left),Math.round(b.top-o.top),Math.round(b.width),Math.round(b.height),(e.innerText||e.getAttribute('aria-label')||'').replace(/\\s+/g,' ').trim().slice(0,60)]}).filter(x=>x[3]>0&&x[4]>0))
      """, contentWorld: .page)) as? String ?? "[]"
      try? links.write(toFile: out + "/" + name + ".json", atomically: true, encoding: .utf8)
      let faults = (try? await web.callAsyncJavaScript(js, contentWorld: .page)) as? String ?? "check failed"
      let c = WKSnapshotConfiguration(); c.snapshotWidth = NSNumber(value: Double(web.frame.width * scale / (NSScreen.main?.backingScaleFactor ?? 1)))
      do {
        var last: Data? = nil, final: (Data, CGImage)? = nil, steady = false
        for _ in 0..<7 {
          let img = try await web.takeSnapshot(configuration: c)
          var rect = NSRect(origin: .zero, size: img.size)
          guard let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil), let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
          final = (png, cg); if png == last { steady = true; break }; last = png
          try? await Task.sleep(nanoseconds: 60_000_000)
        }
        if !steady { print("\(name): picture never settled, redraw it") }
        if let (png, cg) = final {
          try png.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
          print("\(name): \(cg.width)x\(cg.height)" + (faults.isEmpty ? "  no faults found" : "\n   " + faults.replacingOccurrences(of: "\n", with: "\n   ")))
        }
      } catch { print("\(name): FAILED \(error)") }
      window.contentView = nil; done()
    }
  }
}
@MainActor var shots: [Shot] = []
@MainActor func next() {
  while active < 4, !queue.isEmpty { active += 1; shots.append(Shot(queue.removeFirst()) { active -= 1; next() }) }
  if active == 0 && queue.isEmpty { exit(0) }
}
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
DispatchQueue.main.async { next() }
DispatchQueue.main.asyncAfter(deadline: .now() + 90) { print("gave up after 90 s"); exit(1) }
app.run()
