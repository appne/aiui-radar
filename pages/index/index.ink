<script def>
{
  "navigationBarTitleText": "Radar"
}
</script>

<script setup>
// rdr-b17: same design as b16, but the Kyoto base maps
// are bundled PNG ASSETS (assets/base_home.png,
// assets/base_wide.png) shown through the <image>, not
// the b16 base64 embed. The official AIUI docs confirm
// bundled assets with application-root paths
// (<image src="/assets/...">), and Studio's AIUI Coding
// can upload the PNGs into the project — so the page
// stays slim and Studio edits stay small. The b16 embed
// (GitHub history) remains the fallback if bundled
// assets ever fail on device. The base stage therefore
// paints via imgSrc again (b15-style), with the asset
// path instead of the listener URL; everything else
// (want hint, early meta, prefetch order, zoom
// carry-over) is exactly b16.
// rdr-b16: startup-flow redesign (user design 2026-12-06).
// The home rain set is GONE: the listener no longer
// generates it, and this page opens on the EMBEDDED Kyoto
// Station base map (below, map only, no rain, no network)
// at the current zoom. The generation request now carries
// a want hint ("view:off") naming the frame that will be
// displayed first; the listener renders that frame first
// and publishes an early meta ("partial": true) right
// after it, then renders the rest. This page accepts the
// early meta, keeps polling for the final one, and
// retries any frame whose .z failed during the partial
// window. Prefetch order follows the same design: the
// displayed frame, then the same view's other offsets,
// then the other views (each from its +10). The view
// chosen on the base stage carries over to the here set
// (same zoom), whose +10 is the first rain frame shown.
// rdr-b15: instant view/time switching via canvas (user
// request 2026-12-06, on the vrf-b37..b43 canvas findings).
// Until b14 every switch re-pointed the <image> at another
// PNG and the picture blanked while it loaded. Now the
// listener also serves each frame as <name>.z — the green
// channel zlib-compressed (23.9 KB vs the 35.9 KB PNG,
// measured) — and the page inflates it in JS (verified
// byte-exact against Python zlib), expands it to ImageData
// and paints with putImageData (1 ms, vrf-b40). When a
// mode's frames land, ALL its views x offsets are
// prefetched in priority order (current selection first)
// in the background, one frame per task tick (the vrf-b42
// wedge rule: never a long synchronous loop). A switch to
// a cached frame is a single putImageData — no blank. A
// switch to a not-yet-cached frame keeps the current
// picture (status 読込中…) and paints when it lands. The
// cold-open base-map stage still uses the <image> PNG,
// unchanged, so first display is not slower than b14; the
// canvas takes over at the first painted frame and stays
// (a reload keeps the last frame on the canvas, the b10
// rule in canvas form). If a .z fetch or inflate fails,
// that frame falls back to the b14 PNG <image> path.
// inflateZlib: minimal RFC 1950/1951 decoder, no deps.
function inflateZlib(u8, expectedLen) {
  try {
    let bp = 0;
    let bitbuf = 0, bitcnt = 0;
    function bits(n) {
      while (bitcnt < n) {
        if (bp >= u8.length) throw new Error('eof');
        bitbuf |= u8[bp++] << bitcnt;
        bitcnt += 8;
      }
      const v = bitbuf & ((1 << n) - 1);
      bitbuf >>= n; bitcnt -= n;
      return v;
    }
    function build(lengths) {
      const max = 15;
      const count = new Array(max + 1).fill(0);
      for (let i = 0; i < lengths.length; i++) count[lengths[i]]++;
      if (count[0] === lengths.length) return null;
      const offs = new Array(max + 1).fill(0);
      for (let i = 1; i < max; i++) offs[i + 1] = offs[i] + count[i];
      const symbol = new Array(lengths.length);
      for (let i = 0; i < lengths.length; i++)
        if (lengths[i] !== 0) symbol[offs[lengths[i]]++] = i;
      return { count, symbol };
    }
    function decode(tab) {
      let code = 0, first = 0, index = 0;
      for (let len = 1; len <= 15; len++) {
        code |= bits(1);
        const cnt = tab.count[len];
        if (code - first < cnt) return tab.symbol[index + (code - first)];
        index += cnt; first = (first + cnt) << 1; code <<= 1;
      }
      throw new Error('bad code');
    }
    const LBASE = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258];
    const LEXT  = [0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0];
    const DBASE = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577];
    const DEXT  = [0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13];
    function inflateBlock(out, op, litTab, dstTab) {
      for (;;) {
        const sym = decode(litTab);
        if (sym < 256) { out[op++] = sym; continue; }
        if (sym === 256) return op;
        const li = sym - 257;
        if (li >= 29) throw new Error('bad len sym');
        const len = LBASE[li] + bits(LEXT[li]);
        const dsym = decode(dstTab);
        if (dsym >= 30) throw new Error('bad dist sym');
        const dist = DBASE[dsym] + bits(DEXT[dsym]);
        if (dist > op) throw new Error('dist too far');
        for (let i = 0; i < len; i++) { out[op] = out[op - dist]; op++; }
      }
    }
    if (u8.length < 2) return null;
    if ((u8[0] & 0x0f) !== 8) return null;
    bp = 2; bitbuf = 0; bitcnt = 0;
    const out = new Uint8Array(expectedLen);
    let op = 0;
    let last = 0;
    do {
      last = bits(1);
      const type = bits(2);
      if (type === 0) {
        bitbuf = 0; bitcnt = 0;
        if (bp + 4 > u8.length) throw new Error('eof');
        const len = u8[bp] | (u8[bp + 1] << 8);
        bp += 4;
        for (let i = 0; i < len; i++) out[op++] = u8[bp++];
      } else {
        let litTab, dstTab;
        if (type === 1) {
          const ll = new Array(288), dd = new Array(32);
          for (let i = 0; i < 144; i++) ll[i] = 8;
          for (let i = 144; i < 256; i++) ll[i] = 9;
          for (let i = 256; i < 280; i++) ll[i] = 7;
          for (let i = 280; i < 288; i++) ll[i] = 8;
          for (let i = 0; i < 32; i++) dd[i] = 5;
          litTab = build(ll); dstTab = build(dd);
        } else if (type === 2) {
          const hlit = bits(5) + 257, hdist = bits(5) + 1, hclen = bits(4) + 4;
          const ORDER = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];
          const cl = new Array(19).fill(0);
          for (let i = 0; i < hclen; i++) cl[ORDER[i]] = bits(3);
          const clTab = build(cl);
          if (!clTab) throw new Error('bad cl');
          const lens = new Array(hlit + hdist).fill(0);
          let i = 0;
          while (i < hlit + hdist) {
            const s = decode(clTab);
            if (s < 16) { lens[i++] = s; continue; }
            if (s === 16) {
              if (i === 0) throw new Error('rep at 0');
              const prev = lens[i - 1];
              let rep = 3 + bits(2);
              while (rep-- > 0) lens[i++] = prev;
            } else if (s === 17) {
              let rep = 3 + bits(3);
              while (rep-- > 0) lens[i++] = 0;
            } else {
              let rep = 11 + bits(7);
              while (rep-- > 0) lens[i++] = 0;
            }
          }
          if (lens[256] === 0) throw new Error('no end code');
          litTab = build(lens.slice(0, hlit));
          dstTab = build(lens.slice(hlit));
          if (!litTab || !dstTab) throw new Error('bad tables');
        } else {
          throw new Error('bad btype');
        }
        op = inflateBlock(out, op, litTab, dstTab);
      }
    } while (!last);
    if (op !== expectedLen) return null;
    return out;
  } catch (e) {
    return null;
  }
}
// rdr-b14: reachability probes while frames are not ready
// (user request 2026-12-02, after that morning's silent
// iPhone-Tailscale drop left the page sitting at 作成中 with
// no hint which leg was dead). Two stages, mirroring the
// path the data takes: A = a public HTTPS fetch (glasses ->
// phone relay -> internet), B = the listener's meta.json
// (phone -> Tailscale -> laptop). The not-ready status
// lines append probeText(), e.g. ' iPhone:OK PC:NG'.
// Probes run only while the current mode is not ready and
// stop on their own after ~2.5 min.
// rdr-b13: the startup default frame is the +10 min forecast
// (user request 2026-11-27, radar + odekake). _defPending is
// armed at open and by reload() (a reload re-runs the open
// sequence); the first frames to land select off === 10 via
// applyDefaultFrame. A manual time step disarms it.
// rdr-b11: a third here-mode view, 詳細 (detail): the current
// location at 1.5x the near zoom (user request 2026-11-14).
// The here cycle is now here -> widehere -> detail -> here.
// Server-side the detail view is the z12 View at scale 1.5
// (base_detail.png / detail[_pN].png from RadarGen).
// rdr-b10: never blank the picture during an update
// (2026-11-14, user request). Until b9, any not-ready moment
// (reload, here-mode staging) swapped the <image> back to the
// base map, and every swap left a blank while the PNG loaded.
// Now applyView remembers the last painted rain frame: while
// the current mode is not ready, a session that has already
// painted a frame KEEPS showing it (status switches to
// （更新中…）) and swaps exactly once when the fresh frame is
// ready. The base-map stage remains only for a cold open,
// when nothing has been painted yet.
// rdr-b12: BACK right after an interaction also exits
// (2026-11-16, user request). A tap or swipe arms the same
// 3 s pass-through window the reload-BACK arms: BACK within
// 3 s of the last tap/swipe is NOT consumed, so e.g. swipe
// then BACK leaves at once instead of reloading first.
// rdr-b9: BACK twice to exit (2026-11-14, device report on b8:
// the reload worked but the page ate EVERY back press, so the
// AIUI exit sequence never ran and the agent could not be
// closed). Now: a back press more than 3 s after the last
// reload consumes + reloads; a second press inside 3 s is NOT
// consumed and passes through to the OS exit.
// rdr-b8: BACK key reloads (2026-11-14, user request). Back is
// the first stage of the OS exit gesture, but it is delivered
// to the app first (seen in another app), so the page consumes
// it and re-runs the whole open sequence: back to the fixed
// set at the current frame, fresh /radar/request, geolocation
// and polling restarted.
// rdr-b7: dedicated rain-radar agent (2026-11-13).
// Changes from b6 (user device feedback):
// - Tap lockout: one physical temple tap could advance the view
//   TWICE (an extra GlobalHook after the Enter confirm armed a
//   second tap). After a confirmed tap, further tap gestures are
//   ignored for 700 ms.
// - Zooms: the z9 regional view is gone. Both modes are now
//   near z12 / wide z11 (the old z11 "current" range is the new
//   wide; near is a 2x zoom of it). Labels are the local set at
//   both zooms (off-frame ones clip, thinning the near view).
// - The fixed set is centred on KYOTO STATION, not home — the
//   startup map must not give away the home location in
//   screenshots. (View keys stay home/wide for file compat.)
// Layout: hint line moved ABOVE the image (user device report:
// text below the image falls outside the visible band).
// Generation is ON DEMAND inside the laptop listener (RadarGen):
// nothing is rendered periodically. On open the page POSTs a bare
// /radar/request to trigger a home-set refresh (the listener
// regenerates only when its stored frame is stale).
// Staged display (user design): at open, show the base MAP only
// for the current view — the map itself never changes, so it is
// served as its own file (base_<view>.png). Scale taps swap the
// base immediately; time swipes are remembered as the wanted
// offset. When the rendered frame is ready (meta answered_at /
// validtime change), the display switches to the rain image at
// the remembered view + offset. The here mode stages the same
// way: base-meta-here.json lands first (map), meta-here.json
// second (rain).
// - Home mode: frames centred on Kyoto Station; views home
//   (z12, 京都駅周辺) / wide (z11, 京都駅・広域).
// - Here mode: the page reads navigator.geolocation, POSTs
//   {lat,lon} to the listener (/radar/request), and polls
//   meta-here.json until the listener has rendered frames centred
//   on the current location; views here (z12) / widehere (z11).
//   Falls back to home mode when geolocation or generation fails.
// - Gestures (temple model from kensho b16 + b7 lockout): tap
//   (GlobalHook arm + Enter confirm, or a bare Enter) cycles the
//   view; swipe (ArrowUp/ArrowDown) steps the frame time through
//   the nowcast forecasts +5/+10/+30/+60 min and back.
// Layout follows the kensho b24 device findings: status above the
// image, nothing essential below it.
export default {
  data: {
    build: 'rdr-b17',
    status: '読込中…',
    imgSrc: '',
    imgClass: 'radar',
    cvClass: 'cv gone2',
    hint: 'タップ: 切替 / スワイプ: 時刻 / バック: 再読込'
  },
  _base: 'http://100.124.235.107:18765/radar/',
  _token: 'gchat-4c1d9a72',
  _modes: {
    home: { meta: 'meta.json', views: [
      { key: 'home', label: '京都駅周辺' },
      { key: 'wide', label: '京都駅・広域' } ] },
    here: { meta: 'meta-here.json', views: [
      { key: 'here', label: '現在地' },
      { key: 'widehere', label: '現在地・広域' },
      { key: 'detail', label: '現在地・詳細' } ] }
  },
  _mode: 'home',
  _view: 0,
  _fIdx: 0,
  _defPending: true,
  _frames: [{ off: 0, vt: '', display: '' }],
  _tapTimer: null,
  _tapLockUntil: 0,
  _lastReloadAt: 0,
  _lastInteractAt: 0,
  _pollTimer: null,
  _pollLeft: 0,
  _hereReqAt: 0,
  _hereLat: null,
  _hereLon: null,
  _openAt: 0,
  _paintedVt: '',
  _lastFrameSrc: '',
  _homeReady: false,
  _hereReady: false,
  _hereBaseReady: false,
  _basesAt: 0,
  _baseLeft: 0,
  _probePub: '',
  _probePc: '',
  _probeShown: '',
  _probeTimer: null,
  _probeStopAt: 0,
  _ctx: null,
  _framesByMode: {},
  _pix: {},
  _pixFail: {},
  _pixVt: {},
  _fetchQ: [],
  _fetchBusy: false,
  _painted: false,
  _curKey: '',
  _herePartial: false,
  _wantView: '',
  _prefView: '',
  pollMs: 3000,
  onLoad() {
    this._openAt = Math.floor(Date.now() / 1000);
    this.ensureCtx();
    this.applyView();
    this.startHere();
    this.startProbes();
  },
  // rdr-b14: staged reachability probes (see the header
  // comment). runProbes fires both stages; each landing
  // updates its stage and, only when the composed text
  // actually changed, refreshes the waiting display via
  // applyView (so the base map is not re-set needlessly).
  startProbes() {
    if (this._probeTimer) return;
    this._probeStopAt = Date.now() + 150000;
    const tick = () => {
      this._probeTimer = null;
      if (Date.now() > this._probeStopAt) return;
      const ready = this._hereReady;
      if (ready) return;
      this.runProbes();
      this._probeTimer = setTimeout(tick, 6000);
    };
    this._probeTimer = setTimeout(tick, 1500);
  },
  runProbes() {
    try {
      wx.request({
        url: 'https://www.jma.go.jp/bosai/jmatile/data/nowc/targetTimes_N1.json',
        timeout: 8000,
        success: () => { this._probePub = 'OK'; this.refreshWait(); },
        fail: () => { this._probePub = 'NG'; this.refreshWait(); }
      });
    } catch (e) { this._probePub = 'NG'; }
    try {
      wx.request({
        url: this._base + 'meta.json',
        timeout: 8000,
        success: () => { this._probePc = 'OK'; this.refreshWait(); },
        fail: () => { this._probePc = 'NG'; this.refreshWait(); }
      });
    } catch (e) { this._probePc = 'NG'; }
  },
  probeText() {
    if (!this._probePub && !this._probePc) return '';
    return ' iPhone:' + (this._probePub || '…') + ' PC:' + (this._probePc || '…');
  },
  refreshWait() {
    const t = this.probeText();
    if (t === this._probeShown) return;
    this._probeShown = t;
    const ready = this._hereReady;
    if (!ready) this.applyView();
  },
  // The home frame counts as ready when the listener has answered
  // this open (answered_at) or a newer frame has landed; after ~2
  // min of silence, fall back to the stored (stale) frames.
  // rdr-b13: while _defPending is armed, select the +10 min
  // forecast frame as the default display. Disarms once a
  // +10 frame exists in the landed frames; frames without a
  // +10 entry leave it armed for the next landing.
  applyDefaultFrame() {
    if (!this._defPending) return;
    for (let i = 0; i < this._frames.length; i++) {
      if (this._frames[i].off === 10) {
        this._fIdx = i;
        this._defPending = false;
        return;
      }
    }
  },
  startHere() {
    let geo = null;
    try { geo = (typeof navigator !== 'undefined') ? navigator.geolocation : null; } catch (e) { geo = null; }
    if (!geo || !geo.getCurrentPosition) return;
    this.setData({ hint: '現在地を取得中…' });
    try {
      geo.getCurrentPosition(
        (pos) => {
          const c = (pos && pos.coords) || {};
          if (typeof c.latitude !== 'number' || typeof c.longitude !== 'number') { this.hereFailed(); return; }
          this._hereLat = c.latitude; this._hereLon = c.longitude;
          this._hereReqAt = Math.floor(Date.now() / 1000);
          this.setData({ hint: '現在地レーダーを作成中…' });
          try {
            wx.request({
              url: this._base + 'request',
              method: 'POST',
              header: { 'X-Talk-Token': this._token, 'content-type': 'application/json' },
              data: { lat: this._hereLat, lon: this._hereLon, want: this.wantHint() },
              success: () => {},
              fail: () => {}
            });
          } catch (e) {}
          this._pollLeft = 40;
          this._baseLeft = 40;
          this.pollHereBase();
          this.pollHere();
        },
        () => this.hereFailed(),
        { timeout: 15000 }
      );
    } catch (e) { this.hereFailed(); }
  },
  hereFailed() {
    this.setData({ hint: '現在地が取れませんでした（京都駅を表示）' });
  },
  // rdr-b16: the frame this page will display first, sent
  // with the generation request so the listener renders
  // it first and publishes an early meta. _wantView lets
  // the odekake shell override the view (its combo shows
  // the wide view while the engine's view is near).
  wantHint() {
    const views = this._modes.here.views;
    const key = this._wantView || views[this._view % views.length].key;
    return key + ':10';
  },
  // Stage 1 of here mode: the listener writes base maps + this
  // meta before rendering frames; switch to the current-location
  // MAP as soon as it matches this request.
  pollHereBase() {
    if (this._mode === 'here' || this._baseLeft <= 0) return;
    this._baseLeft--;
    try {
      wx.request({
        url: this._base + 'base-meta-here.json',
        success: (res) => {
          const m = (res && res.data) || {};
          const ctr = Array.isArray(m.centre) ? m.centre : null;
          const fresh = typeof m.bases_at === 'number' && m.bases_at >= this._hereReqAt - 660;
          const near = ctr && Math.abs(ctr[0] - this._hereLat) + Math.abs(ctr[1] - this._hereLon) <= 0.02;
          if (ctr && fresh && near) {
            this._mode = 'here';
            this._hereBaseReady = true;
            this._basesAt = m.bases_at;
            this.applyView();
            return;
          }
          this._baseTimer = setTimeout(() => this.pollHereBase(), this.pollMs);
        },
        fail: () => { this._baseTimer = setTimeout(() => this.pollHereBase(), this.pollMs); }
      });
    } catch (e) {
      this._baseTimer = setTimeout(() => this.pollHereBase(), this.pollMs);
    }
  },
  pollHere() {
    if (this._pollLeft <= 0) {
      if (!this._hereReady) this.setData({ hint: '現在地レーダーが間に合いませんでした' });
      return;
    }
    this._pollLeft--;
    try {
      wx.request({
        url: this._base + 'meta-here.json',
        success: (res) => {
          const m = (res && res.data) || {};
          const ctr = Array.isArray(m.centre) ? m.centre : null;
          const fresh = typeof m.generated_at === 'number' && m.generated_at >= this._hereReqAt - 660;
          const near = ctr && Math.abs(ctr[0] - this._hereLat) + Math.abs(ctr[1] - this._hereLon) <= 0.02;
          if (ctr && fresh && near && Array.isArray(m.frames) && m.frames.length) {
            this._mode = 'here';
            if (this._fIdx >= m.frames.length) this._fIdx = 0;
            this._frames = m.frames;
            this._framesByMode['here'] = m.frames;
            this.applyDefaultFrame();
            this._hereReady = true;
            this.kickPrefetch('here');
            this.setData({ hint: 'タップ: 切替 / スワイプ: 時刻 / バック: 再読込' });
            this.applyView();
            if (m.partial) {
              // rdr-b16: early meta — the listener is still
              // rendering the rest of the set. Keep polling
              // for the final meta; frames whose .z failed
              // against not-yet-rendered PNGs are retried
              // when it lands (the branch below).
              this._herePartial = true;
              this._pollLeft = 20;
              this._pollTimer = setTimeout(() => this.pollHere(), this.pollMs);
            } else if (this._herePartial) {
              this._herePartial = false;
              for (const k in this._pixFail) if (k.indexOf('here|') === 0) delete this._pixFail[k];
              this.kickPrefetch('here');
              this.applyView();
            }
            return;
          }
          this._pollTimer = setTimeout(() => this.pollHere(), this.pollMs);
        },
        fail: () => { this._pollTimer = setTimeout(() => this.pollHere(), this.pollMs); }
      });
    } catch (e) {
      this._pollTimer = setTimeout(() => this.pollHere(), this.pollMs);
    }
  },
  // rdr-b15 canvas engine. Frames are keyed
  // mode|viewKey|vt|off; _pix holds ImageData, _pixFail
  // marks frames whose .z path failed (PNG fallback).
  ensureCtx() {
    if (this._ctx) return this._ctx;
    try { this._ctx = wx.createCanvasContext('cv'); } catch (e) { this._ctx = null; }
    return this._ctx;
  },
  frameBase(viewKey, f) {
    return viewKey + (f.off ? ('_p' + f.off) : '');
  },
  keyOf(mode, viewKey, f) {
    return mode + '|' + viewKey + '|' + (f.vt || '') + '|' + f.off;
  },
  // Queue every frame of a mode for background expansion,
  // current selection first, then the current view's other
  // offsets by distance, then the other views. A new vt
  // drops the mode's stale cached frames first.
  kickPrefetch(mode) {
    const frames = this._framesByMode[mode];
    if (!frames || !frames.length) return;
    const vt = frames[0].vt || '';
    if (this._pixVt[mode] !== vt) {
      this._pixVt[mode] = vt;
      for (const k in this._pix) if (k.indexOf(mode + '|') === 0) delete this._pix[k];
      for (const k in this._pixFail) if (k.indexOf(mode + '|') === 0) delete this._pixFail[k];
      this._fetchQ = this._fetchQ.filter((j) => j.mode !== mode);
    }
    const views = this._modes[mode].views;
    let curView = mode === this._mode ? (this._view % views.length) : 0;
    // _prefView (odekake combo hook): prefetch around the
    // view the SHELL is displaying, which can differ from
    // this engine's own view. Unused in the standalone page.
    if (this._prefView) {
      const pi = views.findIndex((v) => v.key === this._prefView);
      if (pi >= 0) curView = pi;
    }
    const curF = mode === this._mode ? this._fIdx : 0;
    // rdr-b16 prefetch order (user design): the displayed
    // frame first, then the same view's other offsets by
    // distance, then the other views — each starting from
    // the +10 default frame, then by distance.
    let defF = 0;
    for (let i = 0; i < frames.length; i++) if (frames[i].off === 10) { defF = i; break; }
    const orderFrom = (c) => {
      const o = [];
      for (let d = 0; d < frames.length; d++) {
        const a = c + d, b = c - d;
        if (a < frames.length) o.push(a);
        if (d > 0 && b >= 0) o.push(b);
      }
      return o;
    };
    const vOrder = [];
    for (let d = 0; d < views.length; d++) {
      vOrder.push((curView + d) % views.length);
    }
    for (const vi of vOrder) {
      const order = orderFrom(vi === curView ? curF : defF);
      for (const fi of order) {
        const f = frames[fi];
        const key = this.keyOf(mode, views[vi].key, f);
        if (this._pix[key] || this._pixFail[key]) continue;
        if (this._fetchQ.some((j) => j.key === key)) continue;
        this._fetchQ.push({ mode, viewKey: views[vi].key, f, key });
      }
    }
    this.pumpQueue();
  },
  pumpQueue() {
    if (this._fetchBusy) return;
    const job = this._fetchQ.shift();
    if (!job) return;
    this._fetchBusy = true;
    const done = () => {
      this._fetchBusy = false;
      setTimeout(() => this.pumpQueue(), 30);
    };
    try {
      wx.request({
        url: this._base + this.frameBase(job.viewKey, job.f) + '.z' + (job.f.vt ? ('?v=' + job.f.vt) : ''),
        responseType: 'arraybuffer',
        timeout: 15000,
        success: (res) => {
          try {
            const gray = (res && res.data) ? inflateZlib(new Uint8Array(res.data), 448 * 286) : null;
            if (gray) {
              this._pix[job.key] = this.expandFrame(gray);
            } else {
              this._pixFail[job.key] = true;
            }
          } catch (e) { this._pixFail[job.key] = true; }
          if (job.mode === this._mode) this.paintCurrent();
          done();
        },
        fail: () => {
          this._pixFail[job.key] = true;
          if (job.mode === this._mode) this.paintCurrent();
          done();
        }
      });
    } catch (e) {
      this._pixFail[job.key] = true;
      done();
    }
  },
  expandFrame(gray) {
    const ctx = this.ensureCtx();
    const im = ctx.createImageData(448, 286);
    const d = im.data;
    for (let i = 0, j = 0; i < gray.length; i++, j += 4) {
      d[j] = 0; d[j + 1] = gray[i]; d[j + 2] = 0; d[j + 3] = 255;
    }
    return im;
  },
  // Paint the current selection. Cached: one putImageData.
  // Failed: the b14 PNG path. Missing: keep the current
  // picture and say 読込中… (or the base-map stage when
  // nothing has been painted yet).
  paintCurrent() {
    const views = this._modes[this._mode].views;
    const v = views[this._view % views.length];
    const f = this._frames[this._fIdx] || this._frames[0];
    const key = this.keyOf(this._mode, v.key, f);
    const status = v.label + '  ' + (f.off ? ('+' + f.off + '分予測 ' + f.display) : (f.display + ' の雨雲'));
    const im = this._pix[key];
    if (im) {
      const ctx = this.ensureCtx();
      if (ctx) {
        ctx.putImageData(im, 0, 0);
        this._painted = true;
        this._curKey = key;
        if (this.data.cvClass !== 'cv') this.setData({ cvClass: 'cv', imgClass: 'radar gone2' });
        this.setData({ status });
        return;
      }
      this._pixFail[key] = true; // no canvas after all: PNG path
    }
    if (this._pixFail[key]) {
      const suffix = f.off ? ('_p' + f.off) : '';
      const q = f.vt ? ('?v=' + f.vt) : '';
      const src = this._base + v.key + suffix + '.png' + q;
      this._lastFrameSrc = src;
      if (this.data.cvClass !== 'cv gone2') this.setData({ cvClass: 'cv gone2', imgClass: 'radar' });
      this.setData({ imgSrc: src, status });
      return;
    }
    if (this._painted) {
      this.setData({ status: v.label + '（読込中…）' });
      return;
    }
    const bust = this._mode === 'here' && this._basesAt ? ('?v=' + this._basesAt) : '';
    if (this.data.cvClass !== 'cv gone2') this.setData({ cvClass: 'cv gone2', imgClass: 'radar' });
    this.setData({
      imgSrc: this._base + 'base_' + v.key + '.png' + bust,
      status: v.label + ' の地図（作成中…）' + this.probeText()
    });
  },
  applyView() {
    const views = this._modes[this._mode].views;
    const v = views[this._view % views.length];
    const ready = this._mode === 'here' && this._hereReady;
    if (!ready) {
      if (this._painted || this._lastFrameSrc) {
        // rdr-b10: a frame was already painted this session —
        // keep showing it until the fresh frame is ready.
        // Only the status changes.
        this.setData({ status: v.label + '（更新中…）' + this.probeText() });
        return;
      }
      if (this._mode === 'home') {
        // rdr-b17 cold open: the bundled Kyoto base map
        // asset — no network at all. Scale taps swap
        // between the two bundled zooms; the chosen zoom
        // carries over to the here set when it lands.
        if (this.data.cvClass !== 'cv gone2') this.setData({ cvClass: 'cv gone2', imgClass: 'radar' });
        this.setData({
          imgSrc: '/assets/base_' + v.key + '.png',
          status: v.label + ' の地図（作成中…）' + this.probeText()
        });
        return;
      }
      // Here base stage: the current-location map (listener
      // PNG) while its frames are still rendering.
      const bust = this._basesAt ? ('?v=' + this._basesAt) : '';
      if (this.data.cvClass !== 'cv gone2') this.setData({ cvClass: 'cv gone2', imgClass: 'radar' });
      this.setData({
        imgSrc: this._base + 'base_' + v.key + '.png' + bust,
        status: v.label + ' の地図（作成中…）' + this.probeText()
      });
      return;
    }
    this.paintCurrent();
  },
  // BACK key: full reload, identical to closing and reopening
  // the agent — reset to the fixed set at the current frame,
  // drop all ready flags, stop every poll, then run the open
  // sequence again (request ping, home poll, geolocation).
  // Since rdr-b10 the picture itself is NOT dropped: applyView
  // keeps the last painted frame on screen until the fresh
  // one is ready.
  reload() {
    if (this._tapTimer) { clearTimeout(this._tapTimer); this._tapTimer = null; }
    if (this._homeTimer) { clearTimeout(this._homeTimer); this._homeTimer = null; }
    if (this._pollTimer) { clearTimeout(this._pollTimer); this._pollTimer = null; }
    if (this._baseTimer) { clearTimeout(this._baseTimer); this._baseTimer = null; }
    if (this._probeTimer) { clearTimeout(this._probeTimer); this._probeTimer = null; }
    this._mode = 'home';
    this._view = 0;
    this._fIdx = 0;
    this._defPending = true;
    this._frames = [{ off: 0, vt: '', display: '' }];
    this._paintedVt = '';
    this._homeReady = false;
    this._hereReady = false;
    this._hereBaseReady = false;
    this._herePartial = false;
    this._probePub = '';
    this._probePc = '';
    this._probeShown = '';
    this._pix = {};
    this._pixFail = {};
    this._pixVt = {};
    this._fetchQ = [];
    this._framesByMode = {};
    this._curKey = '';
    this._openAt = Math.floor(Date.now() / 1000);
    this.setData({ status: '再読込中…', hint: 'もう一度バック: 終了' });
    this.applyView();
    this.startHere();
    this.startProbes();
  },
  cycleView() {
    const views = this._modes[this._mode].views;
    this._view = (this._view + 1) % views.length;
    this.applyView();
  },
  stepTime(dir) {
    this._defPending = false;
    const n = this._fIdx + dir;
    if (n < 0 || n >= this._frames.length) return;
    this._fIdx = n;
    this.applyView();
  },
  // One physical tap must cycle exactly once. The temple sends
  // GlobalHook then the gesture key; an extra GlobalHook can
  // trail the Enter, and without a lockout it armed a second tap
  // (device report 2026-11-13: wide -> wide). After a confirmed
  // tap, ignore tap gestures for 700 ms.
  fireTap() {
    this._tapLockUntil = Date.now() + 700;
    this._lastInteractAt = Date.now();
    this.cycleView();
  },
  onKeyUp(event) {
    const code = event && event.code;
    const kc = event && (typeof event.keyCode === 'number' ? event.keyCode
      : (typeof event.which === 'number' ? event.which : -1));
    // BACK (rdr-b8/b9/b12): the name the runtime gives it is
    // not pinned down, so accept the plausible set. First press
    // consumes + reloads; a press within 3 s of that reload —
    // or within 3 s of the last tap/swipe (b12) — is left
    // unconsumed so the OS exit sequence can proceed (b8 ate
    // every press and the agent became unclosable).
    if (code === 'Backspace' || code === 'Escape' || code === 'BrowserBack'
        || code === 'Back' || code === 'GoBack' || kc === 4 || kc === 27) {
      if (Date.now() - this._lastReloadAt < 3000
          || Date.now() - this._lastInteractAt < 3000) return;
      event.preventDefault();
      this._lastReloadAt = Date.now();
      this.reload();
      return;
    }
    if (code === 'GlobalHook') {
      event.preventDefault();
      if (Date.now() < this._tapLockUntil) return;
      if (this._tapTimer) return;
      this._tapTimer = setTimeout(() => { this._tapTimer = null; this.fireTap(); }, 300);
      return;
    }
    if (code === 'Enter') {
      event.preventDefault();
      if (Date.now() < this._tapLockUntil) return;
      if (this._tapTimer) { clearTimeout(this._tapTimer); this._tapTimer = null; }
      this.fireTap();
      return;
    }
    if (code === 'ArrowUp' || code === 'ArrowDown') {
      event.preventDefault();
      if (this._tapTimer) { clearTimeout(this._tapTimer); this._tapTimer = null; }
      this._lastInteractAt = Date.now();
      // Temple swipes: forward (ArrowUp) = later, back = earlier.
      this.stepTime(code === 'ArrowUp' ? 1 : -1);
    }
  }
}
</script>

<page>
  <view class="container">
    <text class="title">Radar {{ build }}</text>
    <text class="line sub">{{ status }}</text>
    <text class="line hint">{{ hint }}</text>
    <image class="{{ imgClass }}" src="{{ imgSrc }}"></image>
    <canvas id="cv" width="448" height="286" class="{{ cvClass }}"></canvas>
  </view>
</page>

<style>
.container {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  justify-content: flex-start;
  height: 100vh;
  padding: 10px;
}

.title {
  color: #40FF5E;
  font-size: 13px;
  line-height: 16px;
  margin-bottom: 4px;
}

.line {
  color: #40FF5E;
  font-size: 22px;
  line-height: 26px;
}

.sub {
  color: #40FF5E99;
  font-size: 18px;
  line-height: 22px;
}

.hint {
  color: #40FF5E99;
  font-size: 13px;
  line-height: 16px;
}

.radar {
  width: 448px;
  height: 286px;
  margin: 4px 0;
}

.cv {
  width: 448px;
  height: 286px;
  margin: 4px 0;
}

.gone2 {
  width: 0;
  height: 0;
  margin: 0;
  font-size: 0;
  line-height: 0;
}

</style>
