<script def>
{
  "navigationBarTitleText": "Radar"
}
</script>

<script setup>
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
    build: 'rdr-b14',
    status: '読込中…',
    imgSrc: '',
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
  pollMs: 3000,
  onLoad() {
    this._openAt = Math.floor(Date.now() / 1000);
    this.loadMeta('home', (m) => {
      if (m && Array.isArray(m.frames) && m.frames.length) this._paintedVt = m.frames[0].vt;
      this.applyView();
    });
    this.postOpenPing();
    this.pollHomeFresh();
    this.startHere();
    this.startProbes();
  },
  postOpenPing() {
    try {
      wx.request({
        url: this._base + 'request',
        method: 'POST',
        header: { 'X-Talk-Token': this._token, 'content-type': 'application/json' },
        data: {},
        success: () => {},
        fail: () => {}
      });
    } catch (e) {}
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
      const ready = this._mode === 'home' ? this._homeReady : this._hereReady;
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
    const ready = this._mode === 'home' ? this._homeReady : this._hereReady;
    if (!ready) this.applyView();
  },
  // The home frame counts as ready when the listener has answered
  // this open (answered_at) or a newer frame has landed; after ~2
  // min of silence, fall back to the stored (stale) frames.
  pollHomeFresh() {
    let left = 40;
    const step = () => {
      if (this._homeReady) return;
      if (left-- <= 0) {
        this._homeReady = true;
        if (this._mode === 'home') this.applyView();
        return;
      }
      this.loadMeta('home', (m) => {
        const answered = m && typeof m.answered_at === 'number' && m.answered_at >= this._openAt - 5;
        const newer = m && Array.isArray(m.frames) && m.frames.length
          && this._paintedVt && m.frames[0].vt !== this._paintedVt;
        if (answered || newer) {
          this._homeReady = true;
          if (this._mode === 'home') this.applyView();
          return;
        }
        this._homeTimer = setTimeout(step, this.pollMs);
      });
    };
    this._homeTimer = setTimeout(step, this.pollMs);
  },
  loadMeta(mode, cb) {
    try {
      wx.request({
        url: this._base + this._modes[mode].meta,
        success: (res) => {
          const m = (res && res.data) || {};
          if (Array.isArray(m.frames) && m.frames.length) {
            if (mode === this._mode) {
              this._frames = m.frames;
              if (this._fIdx >= this._frames.length) this._fIdx = this._frames.length - 1;
              this.applyDefaultFrame();
            }
          }
          if (cb) cb(m);
        },
        fail: () => { if (cb) cb(null); }
      });
    } catch (e) { if (cb) cb(null); }
  },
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
              data: { lat: this._hereLat, lon: this._hereLon },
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
            this._view = 0;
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
      this.setData({ hint: '現在地レーダーが間に合いませんでした' });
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
            this._view = 0;
            if (this._fIdx >= m.frames.length) this._fIdx = 0;
            this._frames = m.frames;
            this.applyDefaultFrame();
            this._hereReady = true;
            this.setData({ hint: 'タップ: 切替 / スワイプ: 時刻 / バック: 再読込' });
            this.applyView();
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
  applyView() {
    const views = this._modes[this._mode].views;
    const v = views[this._view % views.length];
    const f = this._frames[this._fIdx] || this._frames[0];
    const ready = this._mode === 'home' ? this._homeReady : this._hereReady;
    if (!ready) {
      if (this._lastFrameSrc) {
        // rdr-b10: a frame was already painted this session —
        // keep showing it until the fresh frame is ready, and
        // swap exactly once then. Only the status changes.
        this.setData({ status: v.label + '（更新中…）' + this.probeText() });
        return;
      }
      // Map-only stage (cold open): the base map for the
      // current view. Scale taps and time swipes already took
      // effect on _view/_fIdx and will apply to the frame
      // when it lands.
      const bust = this._mode === 'here' && this._basesAt ? ('?v=' + this._basesAt) : '';
      this.setData({
        imgSrc: this._base + 'base_' + v.key + '.png' + bust,
        status: v.label + ' の地図（作成中…）' + this.probeText()
      });
      return;
    }
    const suffix = f.off ? ('_p' + f.off) : '';
    const q = f.vt ? ('?v=' + f.vt) : '';
    const src = this._base + v.key + suffix + '.png' + q;
    this._lastFrameSrc = src;
    this.setData({
      imgSrc: src,
      status: v.label + '  ' + (f.off ? ('+' + f.off + '分予測 ' + f.display) : (f.display + ' の雨雲'))
    });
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
    this._probePub = '';
    this._probePc = '';
    this._probeShown = '';
    this._openAt = Math.floor(Date.now() / 1000);
    this.setData({ status: '再読込中…', hint: 'もう一度バック: 終了' });
    this.loadMeta('home', (m) => {
      if (m && Array.isArray(m.frames) && m.frames.length) this._paintedVt = m.frames[0].vt;
      this.applyView();
    });
    this.postOpenPing();
    this.pollHomeFresh();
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
    <image class="radar" src="{{ imgSrc }}"></image>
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

</style>
