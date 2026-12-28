import SwiftUI
import TripCore
import WebKit

// A user-supplied HTTPS proxy still takes precedence. The local path uses
// an ephemeral loopback relay and never puts the security code in the page.
private final class AtlasMessage: NSObject, WKScriptMessageHandler {
    weak var target: Gaode?
    @MainActor func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
@MainActor final class Gaode: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let web: WKWebView
    var pick: ((Point) -> Void)?
    var select: ((String) -> Void)?
    private var overlays = [[[Double]]]()
    private var pins = [Pin]()
    private var picked: String?
    private var focus: Point?
    private var picking = false
    private var ready = false
    private var failed = false
    private var focusChanged = false

    private(set) var relay: AMapRelay?
    private(set) var loadStatus = "waiting"
    static func configured() -> Gaode? {
        guard !CommandLine.arguments.contains("--render-fixture"), !CommandLine.arguments.contains("--apple-maps")
        else { return nil }
        if let external = externalProxy() { return external }
        return try? fromKeychain()
    }
    static func fromKeychain() throws -> Gaode {
        let access = try AMapAccess.read()
        return try Gaode(key: access.key, host: "", relay: AMapRelay(access))
    }
    private static func externalProxy() -> Gaode? {
        let env = ProcessInfo.processInfo.environment
        guard let key = env["TRIPTRACK_AMAP_JS_KEY"],
            key.range(of: "^[A-Za-z0-9]{16,64}$", options: .regularExpression) != nil,
            let host = env["TRIPTRACK_AMAP_SERVICE_HOST"], let url = URLComponents(string: host),
            url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
            url.query == nil, url.fragment == nil, url.path.hasSuffix("/_AMapService")
        else { return nil }
        return Gaode(key: key, host: host)
    }

    private init(key: String, host: String, relay: AMapRelay? = nil) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        self.relay = relay
        let message = AtlasMessage()
        config.userContentController.add(message, name: "atlas")
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 740, height: 540), configuration: config)
        super.init()
        web.navigationDelegate = self
        message.target = self
        self.key = key
        self.host = host
        if let relay {
            relay.start { [weak self] endpoint in
                guard let self else { return }
                guard let endpoint else {
                    self.failed = true
                    self.loadStatus = "failed"
                    self.web.loadHTMLString("<p>高德地图服务未能启动，请重新打开应用。</p>", baseURL: nil)
                    return
                }
                self.host = endpoint.absoluteString
                self.origin = endpoint.deletingLastPathComponent().deletingLastPathComponent()
                self.web.loadHTMLString(Self.page, baseURL: self.origin)
            }
        } else {
            web.loadHTMLString(Self.page, baseURL: origin)
        }
    }
    private var key = "", host = ""
    private var origin = URL(string: "https://localhost/")!
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let url = action.request.url
        let initial = action.navigationType == .other && url == origin
        decisionHandler(url?.scheme == "about" || initial ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !failed else { return }
        web.callAsyncJavaScript("return boot(key,host)", arguments: ["key": key, "host": host], in: nil, in: .page) {
            [weak self] r in
            guard let self else { return }
            if case .success = r {
                loadStatus = "loaded"
                ready = true
                draw()
            } else {
                loadStatus = "failed"
                failed = true
            }
        }
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        if let pos = message.body as? [Double], pos.count == 2, picking {
            let point = Point(pos[1], pos[0], "GCJ02", "amap-pin")
            if point.valid { pick?(point) }
        } else if let id = message.body as? String, pins.contains(where: { $0.id == id }) {
            select?(id)
        }
    }
    private func request(_ args: [String: Any]) async throws -> Any? {
        for _ in 0..<145 where !ready && !failed { try await Task.sleep(nanoseconds: 100_000_000) }
        try require(ready, "高德地图尚未就绪")
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any, Error>) in
            web.callAsyncJavaScript("return lookup(input)", arguments: ["input": args], in: nil, in: .page) { result in
                continuation.resume(with: result)
            }
        }
    }
    func search(_ name: String, city: String) async throws -> [Hit] {
        let values = try await request(["city": city, "keyword": name])
        guard let result = values as? [[String: Any]] else { throw TripError("高德搜索服务不可用") }
        return result.compactMap { d in
            guard let name = d["name"] as? String, let x = d["x"] as? Double, let y = d["y"] as? Double else {
                return nil
            }
            let p = Point(y, x, "GCJ02", "AMap")
            return p.valid
                ? Hit(
                    name: name, address: d["address"] as? String ?? "", point: p, locality: d["city"] as? String ?? "",
                    providerID: d["poi"] as? String ?? "")
                : nil
        }
    }
    func measure(_ pair: Pair) async throws -> Estimate {
        let result = try await request([
            "city": pair.city, "mode": pair.mode.rawValue,
            "a": [pair.a.longitude, pair.a.latitude], "b": [pair.b.longitude, pair.b.latitude],
        ])
        guard let d = result as? [String: Any], let seconds = d["seconds"] as? Double,
            let distance = d["meters"] as? Double,
            seconds.isFinite, distance.isFinite, (0..<604800).contains(seconds), (0..<50_000_000).contains(distance)
        else { throw TripError("暂时无法测算") }
        let coords = (d["path"] as? [[Double]] ?? []).filter { p in
            p.count == 2 && (-180...180).contains(p[0]) && (-90...90).contains(p[1])
        }
        return Estimate(
            leg: Leg(minutes: max(1, Int(ceil(seconds / 60))), meters: Int(distance)),
            geometry: nil, gaodePath: coords)
    }

    func update(_ pins: [Pin], selection: String?, target: Point?, picking: Bool) {
        let fitAll = self.pins != pins
        guard fitAll || picked != selection || focus != target || self.picking != picking else { return }
        focusChanged = focus != target || picked != selection
        self.pins = pins
        picked = selection
        focus = target
        self.picking = picking
        if fitAll { overlays = [] }
        draw(fitAll)
    }
    func renderPaths(_ paths: [[[Double]]]) {
        overlays = paths
        draw(false)
    }
    func fit() { draw(true) }
    private func draw(_ fit: Bool = true) {
        guard ready else { return }
        let list: [[String: Any]] = pins.map {
            ["id": $0.id, "n": $0.number, "point": [$0.point.longitude, $0.point.latitude], "active": $0.id == picked]
        }
        let center = focusChanged ? (pins.first(where: { $0.id == picked })?.point ?? focus) : nil
        focusChanged = false
        web.callAsyncJavaScript(
            "render(pins,lines,fit,target,pick)",
            arguments: [
                "pins": list, "lines": overlays, "fit": fit,
                "target": center.map { [$0.longitude, $0.latitude] } ?? [], "pick": picking,
            ], in: nil, in: .page, completionHandler: nil)
    }
    static let page = #"""
        <!doctype html><html lang="zh-CN"><meta charset="utf-8"><style>
        body,#map{height:100vh;margin:0;background:#edf2ef;color:#29504a;font:14px system-ui}
        #msg{padding:24px} .pin{width:27px;height:27px;line-height:27px;border-radius:50%;border:2px solid white;background:#08685e;color:white;text-align:center;font-weight:bold;box-shadow:0 1px 4px #0003}
        </style><div id="map"><div id="msg">正在载入高德地图…</div></div>
        <script>
        let map, layers=[], picking=false;
        const post = v => window.webkit.messageHandlers.atlas.postMessage(v);
        function boot(key,host){
          window._AMapSecurityConfig={serviceHost:host};
          return new Promise((resolve,reject)=>{
            const s=document.createElement('script');
            const fail=()=>{document.getElementById('map').textContent='地图加载失败，请核实高德 JS 权限、网络和安全代理。';reject('offline')};
            const timeout=setTimeout(fail,12000);
            s.src='https://webapi.amap.com/maps?v=2.0&key='+encodeURIComponent(key)+'&plugin=AMap.PlaceSearch,AMap.Driving,AMap.Walking,AMap.Transfer';
            s.onerror=fail;
            s.onload=()=>{try {
              clearTimeout(timeout);
              map=new AMap.Map('map',{zoom:11,center:[118.79,32.06],viewMode:'2D'});
              map.on('complete',()=>{window.tripTilesReady=true});
              map.on('click',e=>{if(picking)post([e.lnglat.lng,e.lnglat.lat])});
              resolve(true);
            }catch(e){fail()}};
            document.head.appendChild(s);
          });
        }
        function render(pins,lines,fit,target,pick){
          picking=pick; map.remove(layers); layers=[];
          for(const p of pins){
            const node=document.createElement('div'); node.className='pin';node.textContent=String(p.n);
            if(p.active)node.style.background='#cf5328';
            const m=new AMap.Marker({position:p.point,content:node,anchor:'center'});
            m.on('click',()=>post(p.id));layers.push(m);
          }
          for (const path of lines) if(path.length>1)layers.push(new AMap.Polyline({path,strokeColor:'#087b74',strokeWeight:5}));
          if(layers.length){map.add(layers);if(fit)map.setFitView(layers)}
          if(target.length===2)map.setZoomAndCenter(15,target);
        }
        function lookup(input){
          return new Promise((resolve,reject)=>{
            const timer=setTimeout(()=>reject('timeout'),14000);
            const done=(s,d)=>{
              clearTimeout(timer);
              if(s==='no_data' && input.keyword)return resolve([]);
              if(s!=='complete'){
                  const code=typeof d==='string' ? d : (d && d.info);
                  const known=['INVALID_USER_KEY','INVALID_USER_SCODE','INVALID_USER_DOMAIN','USERKEY_PLAT_NOMATCH','SERVICE_NOT_AVAILABLE','USER_DAILY_QUERY_OVER_LIMIT','CUQPS_HAS_EXCEEDED_THE_LIMIT','INVALID_USER_SIGNATURE','INSUFFICIENT_PRIVILEGES','INVALID_PARAMS'];
                  window.tripFailure=known.includes(code)?code:'SERVICE_ERROR';
                  return reject('map error');
                }
              if(input.keyword)return resolve(d.poiList.pois.filter(p=>p.location).map(p=>({
                name:p.name,poi:String(p.id||''),city:String(p.cityname||p.cityName||''),
                address:[p.cityname||p.cityName,p.adname,p.address].filter(Boolean).join(' '),x:p.location.lng,y:p.location.lat
              })));
              const r=(d.routes||d.plans||[])[0];
              if(!r)return reject('no route');
              const path=(r.steps||[]).flatMap(step=>(step.path||[]).map(p=>[p.lng,p.lat]));
              resolve({seconds:Number(r.time),meters:Number(r.distance),path});
            };
            if(input.keyword)new AMap.PlaceSearch({city:input.city,pageSize:10}).search(input.keyword,done);
            else {
              const route=input.mode==='walk'?new AMap.Walking():input.mode==='transit'?new AMap.Transfer({city:input.city}):new AMap.Driving();
              route.search(input.a,input.b,done);
            }
          });
        }
        </script></html>
        """#
}
struct GaodeCanvas: NSViewRepresentable {
    let bridge: Gaode
    let pins: [Pin]
    let selection: String?
    let target: Point?
    let picking: Bool
    func makeNSView(context: Context) -> WKWebView { bridge.web }
    func updateNSView(_ view: WKWebView, context: Context) {
        bridge.update(pins, selection: selection, target: target, picking: picking)
    }
}
