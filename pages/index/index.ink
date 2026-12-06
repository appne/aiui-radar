<script def>
{
  "navigationBarTitleText": "Radar"
}
</script>

<script setup>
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
// rdr-b16: the Kyoto Station base maps, embedded (user
// design 2026-12-06: the first display must not feel like
// waiting, so it is map-only, no rain, no network).
// BASE_B64 holds the green channel of the listener's
// base_home.png (near z12) and base_wide.png (z11), zlib
// level 6, base64 in chunks. Decoded with b64ToU8 +
// inflateZlib and expanded like a frame. BASE_SUM is the
// inflated bytes' sum (uint32); a mismatch (a mangled
// copy) makes basePix() return null and the page falls
// back to the listener's base PNG, i.e. b15 behaviour.
// Regenerate from the listener's current base PNGs if
// the Kyoto base rendering ever changes.
const BASE_B64 = {
  home: [
    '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'
  ].join(''),
  wide: [
    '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'
  ].join('')
};
const BASE_SUM = { home: 3770616, wide: 3530770 };
function b64ToU8(s) {
  const T = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const rev = {};
  for (let i = 0; i < T.length; i++) rev[T[i]] = i;
  let len = s.length;
  while (len > 0 && s[len - 1] === '=') len--;
  const out = new Uint8Array(Math.floor(len * 6 / 8));
  let acc = 0, bits = 0, op = 0;
  for (let i = 0; i < len; i++) {
    const v = rev[s[i]];
    if (v === undefined) continue;
    acc = (acc << 6) | v; bits += 6;
    if (bits >= 8) { bits -= 8; out[op++] = (acc >> bits) & 0xff; }
  }
  return out.subarray(0, op);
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
    build: 'rdr-b16',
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
  _basePixCache: {},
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
        // rdr-b16 cold open: the embedded Kyoto base map on
        // the canvas — no network at all. Scale taps swap
        // between the two embedded zooms; the chosen zoom
        // carries over to the here set when it lands.
        const im = this.basePix(v.key);
        if (im) {
          const ctx = this.ensureCtx();
          if (ctx) {
            ctx.putImageData(im, 0, 0);
            if (this.data.cvClass !== 'cv') this.setData({ cvClass: 'cv', imgClass: 'radar gone2' });
            this.setData({ status: v.label + ' の地図（作成中…）' + this.probeText() });
            return;
          }
        }
        // Embed unavailable: the b15 listener-PNG stage.
        this.setData({
          imgSrc: this._base + 'base_' + v.key + '.png',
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
  // rdr-b16: decode an embedded Kyoto base map to
  // ImageData (cached per view). null when the embed is
  // missing or fails its checksum.
  basePix(viewKey) {
    if (this._basePixCache[viewKey] !== undefined) return this._basePixCache[viewKey];
    let im = null;
    try {
      const b64 = BASE_B64[viewKey];
      if (b64) {
        const gray = inflateZlib(b64ToU8(b64), 448 * 286);
        if (gray && gray.length === 448 * 286) {
          let sum = 0;
          for (let i = 0; i < gray.length; i++) sum = (sum + gray[i]) >>> 0;
          if (sum === BASE_SUM[viewKey]) im = this.expandFrame(gray);
        }
      }
    } catch (e) { im = null; }
    this._basePixCache[viewKey] = im;
    return im;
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
