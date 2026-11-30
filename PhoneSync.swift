import Foundation
import Network
import Cocoa

/// Tiny local HTTP server so a phone browser on the same Wi-Fi can read the
/// clipboard history and push text to the Mac. Protected by a per-session PIN.
final class PhoneSyncServer {
    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    private(set) var pin: String = ""
    private(set) var isRunning = false

    var provideData: (() -> (pinned: [String], history: [String]))?
    var onPush: ((String) -> Void)?
    var onStateChange: (() -> Void)?

    private var failedAttempts = 0
    private var lockedUntil = Date.distantPast

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        pin = String(format: "%06d", Int.random(in: 0..<1_000_000))
        failedAttempts = 0
        isRunning = true
        startListener(preferredPort: 8080)
        onStateChange?()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        port = 0
        onStateChange?()
    }

    private func startListener(preferredPort: UInt16?) {
        let l: NWListener
        do {
            if let p = preferredPort, let nwPort = NWEndpoint.Port(rawValue: p) {
                l = try NWListener(using: .tcp, on: nwPort)
            } else {
                l = try NWListener(using: .tcp)
            }
        } catch {
            stop()
            return
        }
        l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        l.stateUpdateHandler = { [weak self, weak l] state in
            guard let self = self, let l = l, self.listener === l else { return }
            switch state {
            case .ready:
                self.port = l.port?.rawValue ?? 0
                self.onStateChange?()
            case .failed:
                l.cancel()
                if preferredPort != nil {
                    self.startListener(preferredPort: nil) // fall back to a free port
                } else {
                    self.stop()
                }
            default:
                break
            }
        }
        listener = l
        l.start(queue: .main)
    }

    // MARK: Addressing

    static func localIPv4() -> String? {
        var result: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            if let sa = p.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 {
                let name = String(cString: p.pointee.ifa_name)
                if name.hasPrefix("en") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count),
                                   nil, 0, NI_NUMERICHOST) == 0 {
                        result = String(cString: host)
                        if name == "en0" { break }
                    }
                }
            }
            ptr = p.pointee.ifa_next
        }
        return result
    }

    var url: String? {
        guard isRunning, port != 0, let ip = PhoneSyncServer.localIPv4() else { return nil }
        return "http://\(ip):\(port)"
    }

    static func qrImage(for text: String, size: CGFloat = 220) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    // MARK: HTTP

    private struct Request {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: .main)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            var buf = buffer
            if let d = data { buf.append(d) }
            if buf.count > 200_000 { conn.cancel(); return }
            if let req = self.parse(buf) {
                self.route(req, on: conn)
            } else if isComplete || error != nil {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    private func parse(_ data: Data) -> Request? {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[data.startIndex..<sep.lowerBound], encoding: .utf8) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            if let idx = line.firstIndex(of: ":") {
                let k = line[..<idx].lowercased()
                let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[sep.upperBound...]
        if body.count < length { return nil }
        return Request(method: String(requestLine[0]),
                       path: String(requestLine[1]).components(separatedBy: "?")[0],
                       headers: headers,
                       body: Data(body.prefix(length)))
    }

    private func authorized(_ req: Request) -> Bool? {
        if Date() < lockedUntil { return nil } // locked out
        if let given = req.headers["x-pin"], given == pin {
            failedAttempts = 0
            return true
        }
        failedAttempts += 1
        if failedAttempts >= 5 {
            lockedUntil = Date().addingTimeInterval(60)
            failedAttempts = 0
        }
        return false
    }

    private func route(_ req: Request, on conn: NWConnection) {
        switch (req.method, req.path) {
        case ("GET", "/"):
            send(conn, status: "200 OK", type: "text/html; charset=utf-8", body: Data(PhoneSyncServer.page.utf8))
        case ("GET", "/api/history"):
            guard let ok = authorized(req) else {
                return send(conn, status: "429 Too Many Requests", type: "application/json", body: Data("{\"error\":\"locked\"}".utf8))
            }
            guard ok else {
                return send(conn, status: "401 Unauthorized", type: "application/json", body: Data("{\"error\":\"pin\"}".utf8))
            }
            let d = provideData?() ?? (pinned: [], history: [])
            let json = (try? JSONSerialization.data(withJSONObject: ["pinned": d.pinned, "history": d.history])) ?? Data("{}".utf8)
            send(conn, status: "200 OK", type: "application/json", body: json)
        case ("POST", "/api/push"):
            guard let ok = authorized(req) else {
                return send(conn, status: "429 Too Many Requests", type: "application/json", body: Data("{\"error\":\"locked\"}".utf8))
            }
            guard ok else {
                return send(conn, status: "401 Unauthorized", type: "application/json", body: Data("{\"error\":\"pin\"}".utf8))
            }
            if let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
               let text = obj["text"] as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                onPush?(text)
                send(conn, status: "200 OK", type: "application/json", body: Data("{\"ok\":true}".utf8))
            } else {
                send(conn, status: "400 Bad Request", type: "application/json", body: Data("{\"error\":\"bad\"}".utf8))
            }
        default:
            send(conn, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
        }
    }

    private func send(_ conn: NWConnection, status: String, type: String, body: Data) {
        var head = "HTTP/1.1 \(status)\r\n"
        head += "Content-Type: \(type)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    // MARK: Web page

    static let page = #"""
<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Clipboard</title>
<style>
 body{font-family:-apple-system,system-ui,sans-serif;margin:0;padding:16px;background:#111;color:#eee}
 h1{font-size:18px;margin:0 0 12px}
 h2{font-size:12px;color:#999;margin:16px 0 6px;text-transform:uppercase}
 input,textarea,button{font-size:16px;border-radius:8px;border:1px solid #444;background:#222;color:#eee;padding:10px;width:100%;box-sizing:border-box}
 button{background:#2d6cdf;border:0;margin-top:8px}
 .item{background:#1c1c1e;border-radius:8px;padding:10px;margin-bottom:6px;white-space:pre-wrap;word-break:break-word;max-height:6em;overflow:hidden}
 .item:active{background:#2a2a2d}
 #toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);background:#333;padding:8px 14px;border-radius:16px;display:none}
 .err{color:#ff6b6b;margin-top:8px}
</style></head><body>
<h1>📋 Clipboard Manager</h1>
<div id="login">
 <input id="pin" inputmode="numeric" placeholder="PIN shown on your Mac" autocomplete="off">
 <button onclick="login()">Connect</button>
 <div id="err" class="err"></div>
</div>
<div id="app" style="display:none">
 <h2>Send to Mac</h2>
 <textarea id="txt" rows="3" placeholder="Paste or type text…"></textarea>
 <button onclick="push()">Send to Mac</button>
 <div id="pinnedBox"><h2>📌 Pinned</h2><div id="pinned"></div></div>
 <h2>History (tap to copy)</h2><div id="hist"></div>
</div>
<div id="toast"></div>
<script>
const qp = new URLSearchParams(location.search).get('pin');
if (qp) { sessionStorage.setItem('pin', qp); history.replaceState(null, '', '/'); }
let PIN = sessionStorage.getItem('pin') || '';
const $ = id => document.getElementById(id);
function toast(m){const t=$('toast');t.textContent=m;t.style.display='block';setTimeout(()=>t.style.display='none',1500)}
function copyText(s){
  const ta=document.createElement('textarea');ta.value=s;ta.style.position='fixed';ta.style.opacity='0';
  document.body.appendChild(ta);ta.focus();ta.select();
  let ok=false;try{ok=document.execCommand('copy')}catch(e){}
  document.body.removeChild(ta);
  toast(ok?'Copied':'Copy failed');
}
function render(el,items){
  el.innerHTML='';
  items.forEach(s=>{const d=document.createElement('div');d.className='item';d.textContent=s;d.onclick=()=>copyText(s);el.appendChild(d)});
}
async function load(){
  const r=await fetch('/api/history',{headers:{'X-Pin':PIN}});
  if(r.status===401){sessionStorage.removeItem('pin');show(false);$('err').textContent='Wrong PIN';return false}
  if(r.status===429){show(false);$('err').textContent='Too many attempts. Wait a minute.';return false}
  const d=await r.json();
  render($('pinned'),d.pinned);$('pinnedBox').style.display=d.pinned.length?'block':'none';
  render($('hist'),d.history);
  show(true);return true;
}
function show(a){$('login').style.display=a?'none':'block';$('app').style.display=a?'block':'none'}
async function login(){PIN=$('pin').value.trim();sessionStorage.setItem('pin',PIN);$('err').textContent='';await load()}
async function push(){
  const t=$('txt').value;if(!t.trim())return;
  const r=await fetch('/api/push',{method:'POST',headers:{'X-Pin':PIN,'Content-Type':'application/json'},body:JSON.stringify({text:t})});
  if(r.ok){$('txt').value='';toast('Sent to Mac');load()}else toast('Failed');
}
if(PIN)load();
setInterval(()=>{if($('app').style.display!=='none')load()},4000);
</script></body></html>
"""#
}
