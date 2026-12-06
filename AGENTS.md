# aiui-radar

"radar" — rain-radar viewer for Rokid Glasses. Shows JMA
high-resolution precipitation nowcast rendered for the green
monochrome display (dark base map, rain as a green brightness
ladder, legend band, frame time baked into the image). The
baked time (top left, RadarGen render()) used to sit on a
black plate; since 2026-12-02 it is drawn with the same black
outline as the place labels and no plate (user request: the
plate was distracting). The +Nmin tag top right keeps its
small plate.

Listener offsets (2026-12-06, user request): RadarGen's
OFFSETS grew from 0/5/10/30/60 to 0/5/10/20/30/45/60
(JMA publishes 5-min steps to +60). The page needed no
change — frames arrive via the meta — so swipe stepping
and prefetch (now 35 frames: home 14 + here 21) cover
the new offsets automatically. Note: the +60 frame can
be absent for part of each publication cycle, when JMA's
freshest forecast basetime still lags the analysis time
(the +60 target validtime is not published yet); the
cycle then simply has 6 frames. That predates this
change and applies to the old offset set too.
WHITELIST GOTCHA (found the same day during the
odk-b17 device check): the listener's GET /radar
filename whitelist regexes (the .z route and the
.png route) enumerated the old offsets
(_p(5|10|30|60)), so _p20/_p45 requests returned
404 — silently, since 404s leave no log line; the
frames never cached and stepping to +20 painted
black (the PNG fallback 404'd too). Both regexes
are now _p(5|10|20|30|45|60) (listener backup
GlassesChatServer.java.bak-20261206-pre-whitelist).
When OFFSETS changes again, update the whitelist
regexes in the same edit.

Builds: rdr-b1 = home pipeline viewer. rdr-b2 was a server-side
step only (forecast frames). rdr-b3 = swipe steps frame time
(+5/+10/+30/+60), and on open the page geolocates, POSTs
/radar/request, and polls meta-here.json until frames centred on
the current location are ready. rdr-b4 = generation is on demand:
on open the page also POSTs a bare /radar/request and repaints
when the refreshed home frame lands. rdr-b5 = staged display:
at open the page shows the base map only (base_<view>.png —
static per centre+zoom); scale taps swap the base at once, time
swipes are remembered, and the rendered frame replaces the map
when ready (home: meta answered_at; here: base-meta-here.json
lands first, then meta-here.json). rdr-b6 = hint line above the
image. rdr-b7 = tap lockout (700 ms after a confirmed tap —
one physical tap had been advancing twice), zooms reworked
(z9 regional view dropped; both modes are near z12 / wide z11
with the local label set only), and the fixed set is centred
on KYOTO STATION instead of home (screenshots must not give
away the home location; view keys stay home/wide). rdr-b8 =
BACK key reloads: back is the first stage of the OS exit
gesture but reaches the app first, so the page consumes it
(Backspace/Escape/BrowserBack/Back/GoBack or keyCode 4/27)
and re-runs the full open sequence (reset to the fixed set
at the current frame, fresh request, geolocation, polling).
rdr-b9 = back twice to exit: b8 ate every back press and the
agent became unclosable (device report); now a second press
within 3 s of a reload is NOT consumed and passes through to
the OS exit sequence.
rdr-b10 = never blank the picture during an update (user
request 2026-11-14): applyView remembers the last painted
rain frame (_lastFrameSrc); while a mode is not ready, a
session that has painted a frame keeps showing it (status
（更新中…）) and swaps exactly once when the fresh frame is
ready. The base-map stage remains only for a cold open.
Server-side the same day: the base-map luminance budget was
compressed from G<=64 to G<=32 (linear x0.5, water pinned to
G2: landuse shades 2/10/14/16/20/24 in landuse.json, prefecture
rings G23, roads G27/31 in RadarGen) at the user's pick from
rendered samples; labels and the centre marker stay bright.
Also server-side the same night: JMA hrpns tiles exist only
up to z10 (z11/z12 return transparent tiles), so RadarGen now
fetches at z10 and upscales (nearest-neighbour) — before this
fix no real rain was ever rendered; and the centre marker +
place labels are drawn AGAIN over the rain (View.drawMarks)
so echoes cannot erase them.
rdr-b11 = a third here-mode view, detail (現在地・詳細): the
current location at 1.5x the near zoom — server-side a z12
View with scale 1.5 (base_detail.png, detail[_pN].png). The
here tap cycle is here -> widehere -> detail -> here. The
home (fixed) cycle stays two views.
rdr-b12 = BACK right after an interaction exits (user
request 2026-11-16): taps (fireTap) and swipes stamp
_lastInteractAt, and the BACK branch passes through when
pressed within 3 s of the last tap/swipe as well as within
3 s of the last reload — so swipe/tap then BACK leaves at
once instead of reloading first. Zaisen got the same
change as zai-b40.
rdr-b13 = the startup default frame is the +10 min
forecast (user request 2026-11-27; applied to odekake
too): _defPending is armed at open and by reload(), and
applyDefaultFrame() selects the off === 10 frame when
frames land (loadMeta / pollHere). A manual time step
disarms it.
rdr-b14 = staged reachability probes while frames are
not ready (user request 2026-12-02, after that morning's
silent iPhone-Tailscale drop left the page at 作成中
with no hint which leg was dead): startProbes() runs
from onLoad / reload() every ~6 s for up to 150 s while
the current mode is not ready; stage A fetches a public
JMA HTTPS file (glasses -> phone relay -> internet),
stage B fetches the listener's meta.json (phone ->
Tailscale -> laptop). applyView's two not-ready status
lines append probeText() (' iPhone:OK PC:NG', '…' while
a stage is pending); refreshWait() repaints only when
the composed text changed, so the base map is not
re-set needlessly. Ported to odekake as odk-b15.
rdr-b15 = instant view/time switching via canvas (user
request 2026-12-06, built on the kensho vrf-b37..b43
canvas findings). Server-side: GET /radar/<frame>.z
serves the frame's GREEN channel zlib-compressed
(measured 23,928 B vs the 35,907 B PNG of the same frame
— the PNG also carries the dead R/B channels; a naive
RLE was 91,836 B, worse). Page-side: a minimal JS
inflate (byte-exact vs Python zlib on 13 vectors incl.
the real frame stream) + expand to ImageData +
putImageData (1 ms). When a mode becomes ready,
kickPrefetch queues ALL its views x offsets (current
selection first, then current view's offsets by
distance, then other views); the pump expands one frame
per task tick (the vrf-b42 rule). A switch to a cached
frame is one putImageData — no blank, no fetch (sim-
verified: tap and swipe after warm-up cause zero new
fetches). A switch to a missing frame keeps the current
picture (status 読込中…); a failed .z falls back to the
b14 PNG <image> path for that frame. The cold-open
base-map stage is unchanged (still the <image> PNG), so
first display is not slower than b14; once the first
frame paints, the canvas takes over for the session and
a reload keeps the last frame on it. Cache is keyed
mode|view|vt|off and dropped per mode when its vt
changes; worst case ~13 MB of ImageData (home 10 +
here 15 frames). Sim-verified end to end (stubbed wx:
default +10 first paint, full prefetch, instant
switches, PNG fallback, reload repaint). Studio 1.0.13,
package 5e5e88fa270844b8952cb28d0b02951d-1796518172995.aix;
the same Studio pass also restored the two history
comments the b14 update had rewritten (rdr-b14 -> back
to rdr-b13, comments only). DEVICE-VERIFIED 2026-12-06
by daemon self-drive: title rdr-b15, here +10 painted on
canvas, listener log showed exactly 25 'radar raw'
fetches (home 10 + here 15 = full prefetch), then a
daemon Enter (view near -> wide) and ArrowUp (+10 ->
+30) both repainted from cache with the raw count
unchanged at 26 (incl. the earlier curl test) — zero
fetches per switch.
rdr-b16 = startup-flow redesign (user design 2026-12-06:
the first display must not feel like waiting). The home
rain set is RETIRED: the listener no longer generates
it (tickRequests only ensures the two Kyoto base PNGs
exist), and the page opens on the Kyoto Station base
map EMBEDDED in the page itself — BASE_B64 (the green
channel of base_home.png / base_wide.png, zlib + base64
in ~4 KB chunks, ~50 KB total) decoded via b64ToU8 +
inflateZlib and painted on the canvas with zero
network. BASE_SUM (inflated byte sum per view) guards
the embed: a mismatch makes basePix() return null and
the page falls back to the listener's base PNG (b15
behaviour), per view. The two embedded zooms swap on
tap during the base stage, and the chosen zoom carries
over to the here set (pollHereBase / pollHere no longer
reset _view), whose +10 is the first rain frame shown.
Generation is now want-ordered: the page's /radar/request
POST carries want="<view>:10" (wantHint(); _wantView is
an override hook for the odekake shell), the listener
renders that frame first and publishes meta-here early
with "partial": true, then renders the want view's
remaining offsets by distance, then the other views.
The page accepts the early meta, keeps polling for the
final one, and on its arrival clears the here pixFail
set and re-kicks prefetch (frames whose .z failed
against not-yet-rendered PNGs get retried). Prefetch
order: displayed frame, same view's offsets by
distance, other views each from their +10 (a _prefView
hook lets the odekake combo prefetch around widehere).
postOpenPing / pollHomeFresh / loadMeta are gone.
Stub-sim verified: embedded base paints at onLoad with
no network (sample bytes match the two bases), tap
swaps zooms, want=widehere:10 after a pre-POST tap,
zoom carry-over into here mode, partial->final meta
flow with exactly 21 .z fetches, and the tampered-embed
fallback (one flipped base64 char -> listener PNG for
that view only). Listener side deployed + verified the
same day (early-meta log lines for want=here:10 from an
old page and want=widehere:10 for a Tokyo test request;
Tokyo set generated in ~4 s, early meta ~3 s before
completion). Studio/device verification pending in the
same round as odk-b19.
rdr-b17 (2026-12-06, same day): the b16 embed was
superseded before ever reaching Studio. The user asked
whether AIUI can hold PNG resources; the official docs
say yes — bundled assets under assets/ referenced as
<image src="/assets/...">, and Studio's AIUI Coding can
upload local images into a project. A direct-paste
Studio update of the b16 file also failed (the cloud
browser cannot send Ctrl+C/V at all), so b17 = the b16
design with the base stage switched to the bundled
assets (assets/base_home.png, assets/base_wide.png —
the listener's canonical base PNGs; copies live in the
local project dir and in the Studio project — the
GitHub snapshot push is text-only and cannot carry
them) via imgSrc; BASE_B64/BASE_SUM/b64ToU8/basePix
are gone and the page is back to ~890 lines. Sim-
verified (asset paths at the base stage, tap swaps
assets, want + zoom carry-over unchanged). The b16
embed remains in GitHub history as the fallback if
bundled assets fail on device.
STUDIO DONE 2026-12-06: the PNGs reached the project
through the user's own route — Download Project, add
the files locally, "Import from local folder" (the
Studio web UI has NO file upload: the file tree offers
only New File/Folder, drag-and-drop is not accepted,
and AIUI Coding's Upload Image only attaches images
to the coding conversation on Rokid's CDN — its file
tools are text-only). Agent ID unchanged. The b15 ->
b17 code update went in as 16 enumerated AIUI Coding
edits + 1 repair (EDIT 3 had also dropped onLoad's
startProbes() call); all Find counts matched.
Repackage -> Studio Version 1.0.16, package
5e5e88fa270844b8952cb28d0b02951d-1796538024007.aix
(69.71 KB). The downloaded .aix diffs CLEAN against
GitHub: zero functional differences (only the skipped
banner comments, blank lines, one stale comment, and
the package's base_home.png is a pixel-identical
re-encode). DEVICE-VERIFIED 2026-12-06 (daemon
self-drive): title "Radar rdr-b17"; the open's POST
carried want=here:10 (odekake's carried
widehere:10); here +10 painted within ~9 s of open
on the warm listener cache; tap switched to the
wide here view instantly from the prefetch cache.
The base-asset stage itself flashed past on the
warm cache (not eyeballed); the /assets/ render
mechanism is proven on-device by the odekake
package (same device, same mechanism) and this
package's PNGs were verified inside the .aix.
Frame layout since 2026-11-15 (server-side only, no page
change): the image is still 448x286, but the map is now
404x286 (full height) and the legend is a VERTICAL column
in the right 44 px (strongest class at top, mm/h numbers
inside the blocks) — the old 36 px bottom band is gone.
Rain compositing is ADDITIVE since then: pixel = terrain G
(0..32) + rain value, clamped at 255, so the terrain stays
visible under a full rain cover (user design, from rendered
samples). The rain ladder was 80 + strength*140 (G80..220)
until 2026-11-15 evening, when the floor was lowered to
40 + strength*180 (G40..220, top unchanged) at the user's
request so light rain sits dimmer; the legend swatches use
the same formula. Backup: GlassesChatServer.java.bak-20261115-pre-g40. Land-use
meshes are built ON DEMAND per primary mesh (Kyoto asset
stays prebuilt): RadarGen.ensureLanduse downloads the
L03-b GML zip from MLIT and caches landuse-<code>.json in
the radar dir (~1.4 MB per mesh). Label rendering note:
drawMarks draws each label's outline in pure black (G0)
at the 8 neighbouring offsets, AFTER the rain composite,
so production frames keep a G0 outline over any rain.
Offline sample generators must lift the outline into the
marks mask too (dilate the core-colour mask), or the
composite dissolves the outline into the rain colour and
the labels look unreadable on bright fields — a sample
bug, not a production one (hit 2026-11-15, kensho b27
samples v1; fixed in v2 by dilating 2 px, which reads
slightly heavier than production's 1 px outline).
Place labels are no longer Kyoto-only (2026-11-15):
besides the curated LABELS_HOME (prio 0-2), drawMarks
merges AUTOMATIC labels from labels_auto.tsv in the
radar dir (22,428 entries, 0.86 MB; built by
radar/data/make_labels_auto.py from KSJ N02-25 stations
— same-name features chain-merged within ~500 m pooling
lines; prio 3 = Shinkansen or >=3 lines, 4 = 2 lines,
6 = 1 line — and KSJ P12-14 tourism points, prio 5,
MultiPoint centroid anchors, name-filtered: >12 chars or
containing 株式会社/有限会社/一般公開/まつり are dropped).
Auto candidates are pre-sorted by distance from the
view centre (the stable prio sort keeps that order
within a tier), dropped within ~350 m of a curated
label, capped at 10 drawn per view, and skipped when
the name fits on neither side of its dot. P12 coverage
is uneven by prefecture (Niigata ~2k resources, Aichi
6) — that is the published data, not a bug. Server
76,6xx B (backups …bak-20261115-pre-autolabels and
…-autolabels-v1); verified server-side on Tokyo
Station (major stations), Amanohashidate (tourism)
and the Kyoto home view (curated intact, no dupes).
Collision clearance and scenic quota (2026-11-15
night, user-approved after three samples): text-vs-
text clearance is 5 px (was 2 px — too dense at 15
labels); every dot-involved test stays exact-overlap.
A full 15 px margin was sampled and rejected: it
thinned even the curated Kyoto set. After the main
pass, if fewer than 5 tourism labels (prio 5) were
drawn, a guarantee pass retries the missed ones in
distance order with text placements (R,0) (L,0)
(R,-14) (L,-14) (R,+14) (L,+14) — side flips and
vertical TEXT shifts only, the dot stays true — until
5 are drawn; these draws ignore the 10-slot cap, so a
frame can carry 15 auto labels. Placement lives in
View.placeLabel, shared by both passes. Server
78,766 B (backup …bak-20261115-pre-poiquota);
production-verified on Tokyo (10 stations + 5 scenic:
上野動物園・東京国立近代美術館・隅田川橋梁群・東京タワー
ほか), Kyoto home (16 labels, curated intact) and
Amanohashidate (all-scenic frame).
Event-name filter (2026-11-16, user request): P12
also registers EVENTS as tourism points (祇園祭,
fireworks shows, marathons) - not place names, so
the builder's name filter now also drops names
containing 祭・花火・大会・フェスティバル・マラソン・
駅伝・カーニバル・盆踊り・イベント・博覧会・コンテスト・
グランプリ・コンサート, plus an exact-name denylist
(ＫＡＲＡ−１ = the KARA-1グランプリ spicy-food contest
in Muko, truncated in P12 so no pattern catches it).
ライブ is NOT a pattern (would kill ドライブウェイ /
ドライブイン). Shrine festivals drop too (events;
the shrines themselves stay). Applied by post-
filtering the TSV: 22,428 -> 20,986 rows (tourism
13,399 -> 11,957); builder carries the same rules
for rebuilds. Verified on the Kyoto home base:
KARA-1 gone, 向日市天文館 appears in its area,
curated set intact. Backups: labels_auto.tsv
.bak-20261116-pre-eventfilter (VM + laptop).
After b7: base maps also draw major roads (Natural Earth 10m Japan
extract — expressways + main national routes, 103 KB
roads.geojson served from the listener's radar dir; made by
radar/data/make_roads.py; server-side only, no page change).

Pipeline: generation lives INSIDE the laptop listener
(GlassesChatServer's RadarGen, a Java port of radar_gen.py).
Nothing runs periodically: opening the agent POSTs /radar/request
(with {lat,lon} when a fix is available, bare otherwise); the
listener watches radar-requests.jsonl every 2 s and generates —
the home set when its stored frame is stale, the here set for a
new fix (10 min / ~1 km cache). The listener serves /radar/*.png
and /radar/meta(-here).json on the tailnet (no token auth on GET
/radar: an <image> cannot send headers, the content is public JMA
data, and the listener binds only to the Tailscale address).
This page fetches meta.json for the frame time and points the
<image> at the matching PNG with ?v=<validtime> as a cache-buster.
Tap cycles 京都駅周辺 (z12) <-> 京都駅・広域 (z11) in the fixed
mode, 現在地 (z12) <-> 現在地・広域 (z11) in here mode. The old VM hooks
(radar-refresh, radar-on-demand) were disabled 2026-11-13;
radar_gen.py remains as a backup implementation.

Voice launch name: "radar".
Personal use only; do not submit for store review.

Cloudflare migration (assessed 2026-11-17, user considering):
Workers FREE tier cannot host RadarGen — the 10 ms CPU per
request cap kills base-map rendering, tile compositing and
PNG encoding (request volume, storage and serving all fit
easily). Workers Paid ($5/mo, 30 s CPU) would fit a full port
(JS rewrite; landuse meshes pre-built into R2). A hybrid
(laptop generates, Cloudflare only serves) is the free-tier
option. User leaned to Cloud Run but decided against it
(2026-11-17): with a few opens a day the instance would
almost always be cold, making the typical open slower than
the always-warm laptop listener — "if it's slower than now,
pass". Do not re-propose unless the latency picture changes.

Note: radar is also embedded in aiui-odekake (combo agent).
Standing rule (user, 2026-11-17): functional fixes here must
be ported to odekake too — edit this agent, then re-run
`../aiui-odekake/tools/merge.py` and rebuild odekake in Studio.
