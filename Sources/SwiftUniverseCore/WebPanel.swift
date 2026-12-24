import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public final class SnapshotStore: @unchecked Sendable {
    private var snapshot: SimulationSnapshot?
    private let lock = NSLock()

    public init() {}

    public func update(_ snapshot: SimulationSnapshot) {
        lock.lock()
        self.snapshot = snapshot
        lock.unlock()
    }

    public func get() -> SimulationSnapshot? {
        lock.lock()
        let value = snapshot
        lock.unlock()
        return value
    }
}

public final class WebPanelServer {
    private let port: UInt16
    private let store: SnapshotStore
    private var listenFD: Int32 = -1
    private var started = false
    private let queue = DispatchQueue(label: "swift-universe.webpanel", attributes: .concurrent)

    public init(port: UInt16 = 3330, store: SnapshotStore) {
        self.port = port
        self.store = store
    }

    public func start() throws {
        guard !started else { return }
        #if canImport(Darwin)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #else
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else {
            throw WebPanelError.socketCreationFailed(errnoString())
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port.bigEndian)
        addr.sin_addr = in_addr(s_addr: inet_addr("0.0.0.0"))

        let bindResult = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                #if canImport(Darwin)
                return Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                #else
                return Glibc.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        guard bindResult >= 0 else {
            close(fd)
            throw WebPanelError.bindFailed(errnoString())
        }

        #if canImport(Darwin)
        let listenResult = Darwin.listen(fd, 16)
        #else
        let listenResult = Glibc.listen(fd, 16)
        #endif
        guard listenResult >= 0 else {
            close(fd)
            throw WebPanelError.listenFailed(errnoString())
        }

        listenFD = fd
        started = true
        print("[web] panel running at http://localhost:\(port)")

        queue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    deinit {
        if listenFD >= 0 {
            close(listenFD)
        }
    }

    private func acceptLoop() {
        while true {
            var clientAddr = sockaddr()
            var len: socklen_t = socklen_t(MemoryLayout<sockaddr>.size)
            #if canImport(Darwin)
            let client = Darwin.accept(listenFD, &clientAddr, &len)
            #else
            let client = Glibc.accept(listenFD, &clientAddr, &len)
            #endif
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            queue.async { [weak self] in
                self?.handleClient(fd: client)
            }
        }
    }

    private func handleClient(fd client: Int32) {
        defer { close(client) }
        var buffer = [UInt8](repeating: 0, count: 16384)
        #if canImport(Darwin)
        let n = Darwin.read(client, &buffer, buffer.count)
        #else
        let n = Glibc.read(client, &buffer, buffer.count)
        #endif
        guard n > 0 else { return }
        let request = String(decoding: buffer.prefix(n), as: UTF8.self)
        let firstLine = request.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        let method = parts.count > 0 ? String(parts[0]) : "GET"
        let path = parts.count > 1 ? String(parts[1]) : "/"

        guard method == "GET" || method == "HEAD" else {
            sendResponse(fd: client, status: "405 Method Not Allowed", contentType: "text/plain; charset=utf-8", body: Data("Method Not Allowed".utf8), headOnly: method == "HEAD")
            return
        }

        switch path {
        case "/api/state":
            let body: Data
            if let snap = store.get() {
                body = (try? JSONEncoder.web.encode(snap)) ?? Data("{\"error\":\"encode_failed\"}".utf8)
            } else {
                body = Data("{\"status\":\"starting\"}".utf8)
            }
            sendResponse(fd: client, status: "200 OK", contentType: "application/json; charset=utf-8", body: body, headOnly: method == "HEAD")
        case "/", "/index.html":
            let body = Data(Self.indexHTML.utf8)
            sendResponse(fd: client, status: "200 OK", contentType: "text/html; charset=utf-8", body: body, headOnly: method == "HEAD")
        default:
            sendResponse(fd: client, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8), headOnly: method == "HEAD")
        }
    }

    private func sendResponse(fd client: Int32, status: String, contentType: String, body: Data, headOnly: Bool) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n"
        header += "Cache-Control: no-store\r\n"
        header += "Access-Control-Allow-Origin: *\r\n\r\n"
        let headerData = Data(header.utf8)
        headerData.withUnsafeBytes { ptr in
            if let base = ptr.bindMemory(to: UInt8.self).baseAddress {
                _ = writeAll(fd: client, buffer: base, count: headerData.count)
            }
        }
        if !headOnly {
            body.withUnsafeBytes { ptr in
                if let base = ptr.bindMemory(to: UInt8.self).baseAddress {
                    _ = writeAll(fd: client, buffer: base, count: body.count)
                }
            }
        }
    }

    @discardableResult
    private func writeAll(fd: Int32, buffer: UnsafePointer<UInt8>, count: Int) -> Bool {
        var total = 0
        while total < count {
            #if canImport(Darwin)
            let written = Darwin.write(fd, buffer.advanced(by: total), count - total)
            #else
            let written = Glibc.write(fd, buffer.advanced(by: total), count - total)
            #endif
            if written <= 0 {
                if errno == EINTR { continue }
                return false
            }
            total += written
        }
        return true
    }

    private func errnoString() -> String {
        String(cString: strerror(errno))
    }

    private static let indexHTML: String = """
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>swift-universe // retro biosphere monitor</title>
  <style>
    :root{
      --bg:#05010d; --panel:#140a24; --border:#7a4bc4;
      --cyan:#54f6ff; --pink:#ff5ec8; --yellow:#ffe66d; --green:#7dff9a; --orange:#ffb067;
      --text:#f7f2ff; --muted:#c0afd9; --water:#4fe6ff; --oxy:#7dff9a; --atm:#ffbf69; --hab:#ff7ad9; --temp:#ff9f7a;
    }
    *{box-sizing:border-box}
    body{margin:0;color:var(--text);font-family:"Courier New",Courier,monospace;background:
      radial-gradient(circle at 15% 0%, #4a1472 0%, #1d0938 28%, #090312 65%, #030109 100%);}
    body::before{content:"";position:fixed;inset:0;pointer-events:none;opacity:.14;
      background:repeating-linear-gradient(to bottom,rgba(255,255,255,.09) 0,rgba(255,255,255,.09) 1px,transparent 2px,transparent 4px);}
    .wrap{max-width:1600px;margin:0 auto;padding:14px}
    .hero{display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap;align-items:flex-start;
      border:2px solid var(--cyan);background:linear-gradient(180deg,rgba(40,14,72,.96),rgba(10,5,22,.96));
      box-shadow:0 0 0 2px #2a114d,0 0 30px rgba(84,246,255,.18);padding:14px;margin-bottom:12px}
    h1{margin:0;font-size:30px;letter-spacing:2px;color:var(--yellow);text-shadow:2px 2px 0 #7a2ee0,0 0 12px rgba(255,230,109,.28)}
    .sub{margin-top:6px;color:#b6fcff;font-size:12px;line-height:1.7}
    .status{min-width:280px;border:1px solid var(--pink);background:#190824;padding:10px;font-size:12px;color:#ffd8f1;line-height:1.6}
    .blink{color:var(--green);animation:blink 1s steps(2,start) infinite}@keyframes blink{to{visibility:hidden}}

    .stats{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:10px;margin-bottom:12px}
    .card{background:linear-gradient(180deg,#1d1138,#10091f);border:2px solid #6540a8;padding:10px;min-width:0;position:relative;overflow:hidden}
    .card::after{content:"";position:absolute;inset:auto -20px -20px auto;width:70px;height:70px;border-radius:50%;opacity:.12;background:currentColor}
    .card.water{border-color:#2f9db2;color:var(--water);box-shadow:0 0 18px rgba(79,230,255,.10)}
    .card.oxy{border-color:#3ea86a;color:var(--oxy);box-shadow:0 0 18px rgba(125,255,154,.08)}
    .card.hab{border-color:#b35ea0;color:var(--hab)}
    .card.life{border-color:#7c58d8;color:var(--green)}
    .k{font-size:11px;color:var(--muted);text-transform:uppercase;letter-spacing:1px}
    .v{margin-top:6px;font-size:24px;line-height:1.1;color:#fff}
    .v.yellow{color:var(--yellow)} .v.cyan{color:var(--water)} .v.green{color:var(--oxy)} .v.pink{color:var(--hab)} .v.orange{color:var(--orange)}
    .mini{margin-top:6px;font-size:11px;color:var(--muted);line-height:1.5}

    .main{display:grid;grid-template-columns:1.25fr 1fr;gap:12px;align-items:start}
    .panel{background:linear-gradient(180deg,rgba(22,10,42,.96),rgba(8,5,18,.96));border:2px solid var(--border);padding:12px;min-width:0}
    .panel h2,.inspect h3{margin:0;color:var(--green);font-size:16px;letter-spacing:1px}
    .panel h2::before{content:"> ";color:var(--pink)}
    .head{display:flex;justify-content:space-between;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:10px}
    .small{font-size:11px;color:var(--muted)}
    .controls{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:10px}
    .btn, select{font:inherit;font-size:12px;background:#130d25;color:var(--text);border:1px solid #8a63d2;padding:7px 10px}
    .btn{cursor:pointer;color:#dffcff;border-color:#3aa9bf;background:#0d2230}
    .btn.active{background:linear-gradient(180deg,#53f6ff,#2ebed2);color:#082029;font-weight:bold;border-color:#9ff8ff;box-shadow:0 0 10px rgba(84,246,255,.25)}
    .btn.alt{border-color:#9d6be6;background:#1a1130;color:#f2e8ff}
    .btn.alt.active{background:linear-gradient(180deg,#ffcf6a,#ff9f5f);color:#2a1208;border-color:#ffe3a0}
    .btn.pick{border-color:#4e8f5e;background:#102418;color:#caffd8}
    .btn.pick:hover{filter:brightness(1.1)}
    select{padding:7px 8px}
    #map{width:100%;height:520px;display:block;border:2px solid var(--cyan);background:radial-gradient(circle at center,#221255 0%, #0d0822 45%, #03020b 100%);cursor:crosshair}
    .legend{margin-top:10px;display:flex;gap:14px;flex-wrap:wrap;font-size:12px;color:var(--muted)}
    .sw{width:10px;height:10px;display:inline-block;vertical-align:middle;margin-right:6px;border:1px solid rgba(255,255,255,.35)}

    .right{display:grid;gap:12px}
    .inspect{border:2px solid #42b9d0;background:linear-gradient(180deg,#102033,#0a111d);padding:10px;box-shadow:0 0 18px rgba(79,230,255,.06)}
    .inspect h3{color:var(--cyan);font-size:14px}
    .navrow{display:flex;gap:8px;flex-wrap:wrap}
    .inspect-grid{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:8px;margin-top:10px}
    .field{background:#110a22;border:1px solid #4a357a;padding:8px;min-width:0}
    .field .fk{font-size:10px;color:var(--muted);text-transform:uppercase;letter-spacing:1px}
    .field .fv{margin-top:5px;font-size:18px;color:#fff0a8;word-break:break-word}
    .field .fv.water{color:var(--water)} .field .fv.oxy{color:var(--oxy)} .field .fv.atm{color:var(--atm)} .field .fv.hab{color:var(--hab)} .field .fv.temp{color:var(--temp)}
    .bars{display:grid;grid-template-columns:1fr;gap:8px;margin-top:10px}
    .meter{background:#0d0820;border:1px solid #3f2d6f;padding:8px}
    .meter-top{display:flex;justify-content:space-between;gap:8px;font-size:11px;color:var(--muted);margin-bottom:6px}
    .track{height:14px;background:#24163f;border:1px solid #5d4492;overflow:hidden}
    .fill{height:100%;width:0%}
    .fill.water{background:linear-gradient(90deg,#1fd2ff,#8cf7ff);box-shadow:0 0 10px rgba(79,230,255,.35)}
    .fill.oxy{background:linear-gradient(90deg,#56f08b,#c7ff6a);box-shadow:0 0 10px rgba(125,255,154,.25)}
    .fill.atm{background:linear-gradient(90deg,#ff9f43,#ffe66d)}
    .fill.hab{background:linear-gradient(90deg,#ff5ec8,#ffd36f)}
    .readout{margin-top:10px;font-size:12px;color:#caffd6;line-height:1.7;min-height:20px;padding:8px;border:1px solid #2f6a50;background:#07140f}

    .table-wrap{max-height:270px;overflow:auto;border:1px solid #55f6ff;background:#0a0818}
    table{width:100%;border-collapse:collapse;font-size:12px}
    th,td{padding:8px 7px;border-bottom:1px solid #2a234a;text-align:left;vertical-align:top}
    th{position:sticky;top:0;background:#1a1233;color:var(--yellow);z-index:1}
    tr:hover{background:#191434;cursor:pointer}
    tr.sel{background:#2a1240;outline:1px solid var(--pink)}
    .tag{display:inline-block;padding:1px 6px;border:1px solid var(--yellow);color:var(--yellow);background:#2a2208;font-size:11px}
    .muted{color:var(--muted)} .good{color:var(--green)} .hot{color:var(--pink)} .waterTxt{color:var(--water)} .atmTxt{color:var(--atm)}
    .wbar{height:8px;background:#1d2a45;border:1px solid #35507a;margin-top:4px;min-width:70px}
    .wbar > span{display:block;height:100%;background:linear-gradient(90deg,#2fdcff,#7dffea)}
    @media (max-width:1250px){.stats{grid-template-columns:repeat(3,minmax(0,1fr));}.main{grid-template-columns:1fr;}}
    @media (max-width:760px){.stats{grid-template-columns:repeat(2,minmax(0,1fr));}.inspect-grid{grid-template-columns:repeat(2,minmax(0,1fr));}#map{height:390px;}h1{font-size:24px;}}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="hero">
      <div>
        <h1>SWIFT-UNIVERSE // BIOSPHERE MONITOR</h1>
        <div class="sub">RETRO CONTROL CONSOLE <span class="blink">●</span><br>
        Simple to use: choose a filter, click a planet, read the colored telemetry.<br>
        Main signals: <span style="color:#4fe6ff">WATER</span> <span style="color:#7dff9a">OXYGEN</span> <span style="color:#ffbf69">ATMOSPHERE</span> <span style="color:#ff7ad9">HABITABILITY</span> <span style="color:#ff9f7a">TEMP</span></div>
      </div>
      <div class="status" id="status">BOOTING LINK...</div>
    </div>

    <div class="stats">
      <div class="card"><div class="k">Epoch / Time</div><div class="v yellow" id="epoch">-</div><div class="mini" id="age">-</div></div>
      <div class="card water"><div class="k">Water (Global)</div><div class="v cyan" id="water">-</div><div class="mini" id="waterNote">environment water</div></div>
      <div class="card oxy"><div class="k">Oxygen (Global)</div><div class="v green" id="oxygen">-</div><div class="mini">environment oxygen</div></div>
      <div class="card hab"><div class="k">Habitability / Atmosphere</div><div class="v pink" id="hab">-</div><div class="mini" id="atmGlobal">avg atmosphere -</div></div>
      <div class="card life"><div class="k">Life</div><div class="v green" id="life">-</div><div class="mini" id="species">-</div></div>
      <div class="card"><div class="k">Planets / Stars</div><div class="v orange" id="cosmos">-</div><div class="mini" id="cosmos2">-</div></div>
    </div>

    <div class="main">
      <section class="panel">
        <div class="head">
          <h2>PLANET MAP</h2>
          <div class="small" id="mapMeta">-</div>
        </div>
        <div class="controls">
          <button class="btn active" id="filterAll" type="button">ALL</button>
          <button class="btn" id="filterLife" type="button">INHABITED</button>
          <button class="btn" id="filterWater" type="button">WATER-RICH</button>
          <label class="small">Color
            <select id="colorMode">
              <option value="water" selected>Water</option>
              <option value="life">Life</option>
              <option value="habitability">Habitability</option>
            </select>
          </label>
          <label class="small"><input type="checkbox" id="showLabels" checked> labels</label>
          <button class="btn pick" id="pickWater" type="button">PICK TOP WATER</button>
        </div>
        <canvas id="map" width="1200" height="700"></canvas>
        <div class="legend">
          <span><span class="sw" style="background:#4fe6ff"></span>water-rich</span>
          <span><span class="sw" style="background:#7dff9a"></span>inhabited</span>
          <span><span class="sw" style="background:#ffcf69"></span>medium</span>
          <span><span class="sw" style="background:#7b879f"></span>low</span>
          <span><span class="sw" style="background:#ffe66d"></span>ALT target</span>
        </div>
      </section>

      <div class="right">
        <section class="inspect">
          <div class="head">
            <h3>SELECTED PLANET (ADVANCED INFO)</h3>
            <div class="navrow">
              <button class="btn alt" id="prevBtn" type="button">◀ PREV</button>
              <button class="btn alt" id="nextBtn" type="button">NEXT ▶</button>
            </div>
          </div>
          <div class="inspect-grid">
            <div class="field"><div class="fk">Planet</div><div class="fv" id="fName">-</div></div>
            <div class="field"><div class="fk">Star / Type</div><div class="fv" id="fType">-</div></div>
            <div class="field"><div class="fk">Temperature</div><div class="fv temp" id="fTemp">-</div></div>
            <div class="field"><div class="fk">Life / Species</div><div class="fv" id="fLife">-</div></div>
            <div class="field"><div class="fk">Water</div><div class="fv water" id="fWater">-</div></div>
            <div class="field"><div class="fk">Oxygen</div><div class="fv oxy" id="fOxy">-</div></div>
            <div class="field"><div class="fk">Atmosphere</div><div class="fv atm" id="fAtm">-</div></div>
            <div class="field"><div class="fk">Habitability</div><div class="fv hab" id="fHab">-</div></div>
          </div>
          <div class="bars">
            <div class="meter"><div class="meter-top"><span>WATER LEVEL</span><span id="barWaterVal">-</span></div><div class="track"><div class="fill water" id="barWater"></div></div></div>
            <div class="meter"><div class="meter-top"><span>OXYGEN LEVEL</span><span id="barOxygenVal">-</span></div><div class="track"><div class="fill oxy" id="barOxygen"></div></div></div>
            <div class="meter"><div class="meter-top"><span>ATMOSPHERE</span><span id="barAtmVal">-</span></div><div class="track"><div class="fill atm" id="barAtm"></div></div></div>
            <div class="meter"><div class="meter-top"><span>HABITABILITY</span><span id="barHabVal">-</span></div><div class="track"><div class="fill hab" id="barHab"></div></div></div>
          </div>
          <div class="readout" id="selectedBox">No planet selected yet.</div>
        </section>

        <section class="panel">
          <div class="head">
            <h2>ALT TARGETS (LIFE PLANETS)</h2>
            <div class="small" id="targetCount">0 targets</div>
          </div>
          <div class="table-wrap">
            <table>
              <thead><tr><th>ALT</th><th>Planet</th><th>Water</th><th>O2</th><th>ATM</th><th>Hab</th><th>Life</th></tr></thead>
              <tbody id="targets"><tr><td colspan="7" class="muted">WAITING FOR TELEMETRY...</td></tr></tbody>
            </table>
          </div>
        </section>
      </div>
    </div>
  </div>

<script>
const statusEl = document.getElementById('status');
const canvas = document.getElementById('map');
const ctx = canvas.getContext('2d');
const showLabelsEl = document.getElementById('showLabels');
const colorModeEl = document.getElementById('colorMode');
const selectedBox = document.getElementById('selectedBox');
const filterButtons = { all: document.getElementById('filterAll'), life: document.getElementById('filterLife'), water: document.getElementById('filterWater') };
let latest = null;
let selectedPlanetId = null;
let pulse = 0;
let lastProjected = [];
let filterMode = 'all';

function fmt(n,d=2){ return (n===null||n===undefined||Number.isNaN(n)) ? '-' : Number(n).toFixed(d); }
function esc(s){ return String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
function clamp01(x){ return Math.max(0, Math.min(1, Number(x)||0)); }
function setBar(id,valId,value){
  const v = Number(value); const pct = clamp01(v) * 100;
  document.getElementById(id).style.width = (isNaN(v)?0:pct) + '%';
  document.getElementById(valId).textContent = (value===null||value===undefined||isNaN(v)) ? '-' : fmt(v,2);
}
function avg(arr, key){
  if(!arr || !arr.length) return 0;
  let s = 0; for(const p of arr) s += Number(p[key]||0);
  return s / arr.length;
}
function setFilter(mode){
  filterMode = mode;
  Object.entries(filterButtons).forEach(([k,btn]) => btn.classList.toggle('active', k===mode));
  render();
}
filterButtons.all.onclick = () => setFilter('all');
filterButtons.life.onclick = () => setFilter('life');
filterButtons.water.onclick = () => setFilter('water');
document.getElementById('pickWater').onclick = () => {
  const planets = latest?.planetSnapshots || [];
  const best = [...planets].sort((a,b)=> (b.water-a.water) || (b.habitability-a.habitability))[0];
  if(best){ selectedPlanetId = best.id; if(!passesFilter(best)) setFilter('all'); else render(); }
};

function passesFilter(p){
  if(filterMode === 'life') return !!p.hasLife;
  if(filterMode === 'water') return (p.water || 0) >= 0.35;
  return true;
}
function getMapPlanets(planets){ return (planets || []).filter(p => passesFilter(p)); }
function getTargets(planets){
  return (planets || []).filter(p => p.hasLife).sort((a,b)=> (b.lifeCount-a.lifeCount) || (b.water-a.water) || (b.habitability-a.habitability));
}
function getSelectionList(planets){
  const filtered = getMapPlanets(planets);
  const base = filtered.length ? filtered : (planets || []);
  return [...base].sort((a,b)=> {
    if(!!a.hasLife !== !!b.hasLife) return a.hasLife ? -1 : 1;
    if((b.water||0) !== (a.water||0)) return (b.water||0) - (a.water||0);
    return (b.habitability||0) - (a.habitability||0);
  });
}
function setSelected(id){ selectedPlanetId = id; render(); }

function planetColor(p){
  const mode = colorModeEl.value;
  if(mode === 'water'){
    if(p.hasLife && (p.water||0) > 0.5) return '#7dffea';
    const w = clamp01(p.water||0); if(w>0.66) return '#54f6ff'; if(w>0.33) return '#6ea8ff'; if(w>0.12) return '#ffcf69'; return '#6f7688';
  }
  if(mode === 'habitability'){
    if(p.hasLife) return '#7dff9a';
    const h = clamp01(p.habitability||0); if(h>0.66) return '#54f6ff'; if(h>0.33) return '#ffe66d'; return '#6f7688';
  }
  if(p.hasLife) return '#7dff9a';
  const h = clamp01(p.habitability||0); if(h>0.55) return '#7aa2ff'; return '#7b879f';
}

function drawMap(planets){
  pulse += 0.08;
  const w = canvas.width, h = canvas.height;
  ctx.clearRect(0,0,w,h);
  ctx.strokeStyle = 'rgba(84,246,255,0.10)';
  for(let i=0;i<=12;i++){ const x=(w*i/12)|0,y=(h*i/12)|0; ctx.beginPath(); ctx.moveTo(x,0); ctx.lineTo(x,h); ctx.stroke(); ctx.beginPath(); ctx.moveTo(0,y); ctx.lineTo(w,y); ctx.stroke(); }
  ctx.strokeStyle='rgba(255,94,200,0.28)';
  ctx.beginPath(); ctx.moveTo(w/2,0); ctx.lineTo(w/2,h); ctx.stroke();
  ctx.beginPath(); ctx.moveTo(0,h/2); ctx.lineTo(w,h/2); ctx.stroke();
  ctx.fillStyle='rgba(255,230,109,.75)'; ctx.font='12px Courier New, monospace';
  ctx.fillText('X-',8,h/2-6); ctx.fillText('X+',w-24,h/2-6); ctx.fillText('Z-',w/2+6,14); ctx.fillText('Z+',w/2+6,h-10);

  lastProjected = [];
  if(!planets || planets.length===0){
    ctx.fillStyle='#c7b7e6'; ctx.font='16px Courier New, monospace';
    ctx.fillText('NO PLANETS MATCH THIS VIEW', 20, 32);
    return;
  }
  const maxR = Math.max(10, ...planets.map(p => Math.max(Math.abs(p.x||0), Math.abs(p.z||0))));
  const pad = 45; const scale = Math.min((w/2 - pad)/maxR, (h/2 - pad)/maxR);
  const cx = w/2, cy = h/2;
  const sorted = [...planets].sort((a,b)=> (a.hasLife===b.hasLife?0:(a.hasLife?1:-1)));
  for(const p of sorted){
    const x = cx + (p.x||0)*scale;
    const y = cy + (p.z||0)*scale;
    lastProjected.push({id:p.id,x,y});
    const life = !!p.hasLife; const selected = p.id === selectedPlanetId;
    const r = selected ? (life ? 7 : 5) : (life ? 4.5 : 3);
    if(life){ const glow = 10 + Math.sin(pulse + (p.id||0))*2.5; ctx.beginPath(); ctx.arc(x,y,glow,0,Math.PI*2); ctx.fillStyle='rgba(125,255,154,0.10)'; ctx.fill(); }
    else if((p.water||0) > 0.6){ ctx.beginPath(); ctx.arc(x,y,8,0,Math.PI*2); ctx.fillStyle='rgba(79,230,255,0.08)'; ctx.fill(); }
    ctx.beginPath(); ctx.arc(x,y,r,0,Math.PI*2); ctx.fillStyle=planetColor(p); ctx.fill();
    ctx.lineWidth = selected ? 2 : 1; ctx.strokeStyle = selected ? '#54f6ff' : (life ? '#eafff0' : '#d3daea'); ctx.stroke();
    if(life){
      ctx.strokeStyle = selected ? '#54f6ff' : '#ffe66d'; ctx.lineWidth=1.5;
      ctx.beginPath(); ctx.arc(x,y,11,0,Math.PI*2); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(x-15,y); ctx.lineTo(x-7,y); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(x+7,y); ctx.lineTo(x+15,y); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(x,y-15); ctx.lineTo(x,y-7); ctx.stroke();
      ctx.beginPath(); ctx.moveTo(x,y+7); ctx.lineTo(x,y+15); ctx.stroke();
    }
    if((showLabelsEl.checked && (life || (p.water||0) > 0.75)) || selected){
      ctx.fillStyle = selected ? '#54f6ff' : (life ? '#ffe66d' : '#9befff');
      ctx.font = `${selected?'bold ':''}12px Courier New, monospace`;
      ctx.fillText((life ? 'ALT ' : '') + (p.name || 'planet'), x+12, y-10);
    }
  }
}

function updateInspector(p){
  if(!p){
    ['fName','fType','fTemp','fLife','fWater','fOxy','fAtm','fHab'].forEach(id=>document.getElementById(id).textContent='-');
    ['barWater','barOxygen','barAtm','barHab'].forEach(id=>document.getElementById(id).style.width='0%');
    ['barWaterVal','barOxygenVal','barAtmVal','barHabVal'].forEach(id=>document.getElementById(id).textContent='-');
    selectedBox.textContent='No planet selected yet.'; return;
  }
  document.getElementById('fName').textContent = p.name || '-';
  document.getElementById('fType').textContent = `${p.starName || '-'} / ${p.type || '-'}`;
  document.getElementById('fTemp').textContent = `${fmt(p.temperatureK,0)} K`;
  document.getElementById('fLife').textContent = `${p.lifeCount ?? 0} cells / ${p.speciesCount ?? 0} sp.`;
  document.getElementById('fWater').textContent = fmt(p.water,2);
  document.getElementById('fOxy').textContent = fmt(p.oxygen,2);
  document.getElementById('fAtm').textContent = fmt(p.atmosphere,2);
  document.getElementById('fHab').textContent = fmt(p.habitability,2);
  setBar('barWater','barWaterVal', p.water);
  setBar('barOxygen','barOxygenVal', p.oxygen);
  setBar('barAtm','barAtmVal', p.atmosphere);
  setBar('barHab','barHabVal', p.habitability);
  selectedBox.innerHTML = `${p.hasLife ? '<span style="color:#7dff9a">LIFE SIGNAL ACTIVE (ALT TARGET)</span>' : '<span style="color:#c0afd9">No life detected</span>'} &nbsp;|&nbsp; water ${fmt(p.water,2)} • O2 ${fmt(p.oxygen,2)} • atm ${fmt(p.atmosphere,2)} • hab ${fmt(p.habitability,2)} &nbsp;|&nbsp; pos x=${fmt(p.x,1)} y=${fmt(p.y,1)} z=${fmt(p.z,1)}`;
}

function pickDefaultSelection(planets){
  const targets = getTargets(planets);
  if(targets.length) return targets[0].id;
  const waterBest = [...(planets||[])].sort((a,b)=> (b.water-a.water) || (b.habitability-a.habitability))[0];
  return waterBest ? waterBest.id : null;
}

function renderTargets(planets){
  const tbody = document.getElementById('targets');
  const targets = getTargets(planets);
  document.getElementById('targetCount').textContent = `${targets.length} target${targets.length===1?'':'s'}`;
  if(targets.length === 0){
    tbody.innerHTML = '<tr><td colspan="7" class="muted">No inhabited planets yet. Use WATER-RICH or PICK TOP WATER.</td></tr>';
    return;
  }
  tbody.innerHTML = targets.map((p,i)=>`
    <tr class="${p.id===selectedPlanetId?'sel':''}" data-id="${p.id}">
      <td><span class="tag">ALT-${i+1}</span></td>
      <td><strong style="color:#ffd7f2">${esc(p.name)}</strong><div class="small">${esc(p.starName)} / ${esc(p.type)}</div></td>
      <td class="waterTxt">${fmt(p.water,2)}<div class="wbar"><span style="width:${clamp01(p.water||0)*100}%"></span></div></td>
      <td class="good">${fmt(p.oxygen,2)}</td>
      <td class="atmTxt">${fmt(p.atmosphere,2)}</td>
      <td class="hot">${fmt(p.habitability,2)}</td>
      <td><span class="good">${p.lifeCount ?? 0}</span><div class="small">${p.speciesCount ?? 0} sp.</div></td>
    </tr>`).join('');
  tbody.querySelectorAll('tr[data-id]').forEach(row => row.addEventListener('click', ()=>setSelected(Number(row.dataset.id))));
}

function render(){
  const planets = latest?.planetSnapshots || [];
  if(selectedPlanetId == null || !planets.some(p=>p.id===selectedPlanetId)){
    selectedPlanetId = pickDefaultSelection(planets);
  }
  drawMap(getMapPlanets(planets));
  renderTargets(planets);
  const selected = planets.find(p=>p.id===selectedPlanetId) || null;
  updateInspector(selected);
}

function stepSelection(dir){
  const planets = latest?.planetSnapshots || [];
  const list = getSelectionList(planets);
  if(!list.length) return;
  let idx = list.findIndex(p=>p.id===selectedPlanetId);
  if(idx < 0) idx = 0;
  idx = (idx + dir + list.length) % list.length;
  selectedPlanetId = list[idx].id;
  render();
}
document.getElementById('prevBtn').onclick = () => stepSelection(-1);
document.getElementById('nextBtn').onclick = () => stepSelection(1);

canvas.addEventListener('click', (e) => {
  const rect = canvas.getBoundingClientRect();
  const sx = (e.clientX - rect.left) * (canvas.width / rect.width);
  const sy = (e.clientY - rect.top) * (canvas.height / rect.height);
  let best=null, bestDist=999999;
  for(const p of lastProjected){ const dx=p.x-sx, dy=p.y-sy; const d=dx*dx+dy*dy; if(d<bestDist){bestDist=d; best=p;} }
  if(best && bestDist <= 18*18) setSelected(best.id);
});

async function refresh(){
  try{
    const res = await fetch('/api/state', {cache:'no-store'});
    const s = await res.json();
    if(s.status === 'starting'){ statusEl.textContent='BOOTING SIMULATION...'; return; }
    latest = s;
    const planets = s.planetSnapshots || [];
    const inhabited = planets.filter(p=>p.hasLife).length;
    const atmAvg = avg(planets, 'atmosphere');
    statusEl.innerHTML = `LINK: ONLINE <span class="blink">●</span><br>tick ${s.tick} | updated ${new Date().toLocaleTimeString()}<br>filter: ${filterMode.toUpperCase()} | color: ${esc(colorModeEl.value.toUpperCase())}`;
    document.getElementById('epoch').textContent = s.epoch ?? '-';
    document.getElementById('age').textContent = `${fmt(s.ageMyr,1)} Myr | ${Number(s.temperatureK).toExponential(2)} K`;
    document.getElementById('water').textContent = fmt(s.water,2);
    document.getElementById('waterNote').textContent = `avg planet water ${fmt(avg(planets,'water'),2)}`;
    document.getElementById('oxygen').textContent = fmt(s.oxygen,2);
    document.getElementById('hab').textContent = fmt(s.habitability,2);
    document.getElementById('atmGlobal').textContent = `avg atmosphere ${fmt(atmAvg,2)} | resources ${fmt(s.resources,0)}`;
    document.getElementById('life').textContent = `${s.cells ?? 0} cells`;
    document.getElementById('species').textContent = `${s.species ?? 0} species | ${inhabited} inhabited`;
    document.getElementById('cosmos').textContent = `${s.planets ?? 0} / ${s.stars ?? 0}`;
    document.getElementById('cosmos2').textContent = `${s.habitablePlanets ?? 0} habitable | ${s.blackHoles ?? 0} BH`;
    document.getElementById('mapMeta').textContent = `matter ${s.matter ?? 0} | atoms ${s.atoms ?? 0} | organic ${s.organicMolecules ?? 0} | z ${fmt(s.redshift,3)}`;
    render();
  }catch(e){
    statusEl.textContent = 'LINK ERROR: ' + e;
  }
}

showLabelsEl.addEventListener('change', render);
colorModeEl.addEventListener('change', render);
refresh();
setInterval(refresh, 1000);
setInterval(() => { if(latest) drawMap(getMapPlanets((latest.planetSnapshots || []).slice(0, 20))); }, 40);
</script>
</body>
</html>
"""}

public enum WebPanelError: Error, CustomStringConvertible {
    case socketCreationFailed(String)
    case bindFailed(String)
    case listenFailed(String)

    public var description: String {
        switch self {
        case .socketCreationFailed(let msg): return "Socket creation failed: \(msg)"
        case .bindFailed(let msg): return "Bind failed: \(msg)"
        case .listenFailed(let msg): return "Listen failed: \(msg)"
        }
    }
}

private extension JSONEncoder {
    static var web: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }
}
