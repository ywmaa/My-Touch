class_name WebVideo

## MP4 (H.264) videos in the browser (Web builds), for TimelapseExport: WebCodecs' VideoEncoder
## encodes, a small MP4 writer here (JS) puts the samples in a file with its index first
## ("faststart", as sites want). Frames go in as their WebP files' bytes: the browser decodes them
## and draws them over the background, fitted into the video (bars for other proportions).
## The JS runs as window.mtWebVideo; GDScript starts work and polls its state each frame
## (the bridge can't await promises). Bytes cross the bridge as base64 text.

## Starts the support check (VideoEncoder.isConfigSupported is a promise): call early, e.g. at
## start. Does nothing outside the Web.
static func setup() -> void:
	if OS.get_name() != "Web":
		return
	JavaScriptBridge.eval(JS, true)

## Whether the browser can make MP4s (false while it's still being checked).
static func supported() -> bool:
	if OS.get_name() != "Web":
		return false
	setup()
	return bool(JavaScriptBridge.eval("window.mtWebVideo.supported === true", true))

static func api() -> JavaScriptObject:
	return JavaScriptBridge.get_interface("mtWebVideo")

const JS := """
(function () {
if (window.mtWebVideo) return;
const V = {state: 'idle', error: '', done: 0, pending: 0, supported: null, codec: '', resultBase64: ''};
window.mtWebVideo = V;
// Baseline first: no B-frames, so samples are stored in the order they're shown
const CODECS = ['avc1.42E028', 'avc1.42E01F', 'avc1.4D4028', 'avc1.640028'];
(async function () {
	if (!window.VideoEncoder || !window.OffscreenCanvas) { V.supported = false; return; }
	for (const codec of CODECS) {
		try {
			const s = await VideoEncoder.isConfigSupported({codec: codec, width: 1280, height: 720, bitrate: 4000000, framerate: 30, avc: {format: 'avc'}});
			if (s.supported) { V.codec = codec; V.supported = true; return; }
		} catch (e) {}
	}
	V.supported = false;
})();

function fail(e) {
	if (V.state !== 'running') return;
	V.error = String(e && e.message ? e.message : e);
	V.state = 'error';
	try { V.encoder.close(); } catch (_) {}
}

V.begin = function (w, h, fps, bitrate, background) {
	V.state = 'running'; V.error = ''; V.done = 0; V.pending = 0; V.frame = 0; V.resultBase64 = '';
	V.w = w; V.h = h; V.fps = fps; V.chunks = []; V.description = null; V.background = background;
	V.canvas = new OffscreenCanvas(w, h);
	V.ctx = V.canvas.getContext('2d');
	V.ctx.imageSmoothingQuality = 'high';
	V.queue = Promise.resolve();
	V.encoder = new VideoEncoder({
		output: function (chunk, meta) {
			if (!V.description && meta && meta.decoderConfig && meta.decoderConfig.description) {
				const d = meta.decoderConfig.description;
				V.description = d.buffer ? new Uint8Array(d.buffer.slice(d.byteOffset, d.byteOffset + d.byteLength)) : new Uint8Array(d.slice(0));
			}
			const data = new Uint8Array(chunk.byteLength);
			chunk.copyTo(data);
			V.chunks.push({data: data, key: chunk.type === 'key'});
		},
		error: fail
	});
	V.encoder.configure({codec: V.codec, width: w, height: h, bitrate: bitrate, framerate: fps, avc: {format: 'avc'}});
};

V.addFrame = function (base64, repeat) {
	V.pending++;
	V.queue = V.queue.then(async function () {
		if (V.state !== 'running') return;
		const raw = atob(base64);
		const bytes = new Uint8Array(raw.length);
		for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
		const bitmap = await createImageBitmap(new Blob([bytes], {type: 'image/webp'}));
		const c = V.ctx;
		c.fillStyle = V.background;
		c.fillRect(0, 0, V.w, V.h);
		const s = Math.min(V.w / bitmap.width, V.h / bitmap.height);
		const dw = Math.min(V.w, Math.max(1, Math.round(bitmap.width * s)));
		const dh = Math.min(V.h, Math.max(1, Math.round(bitmap.height * s)));
		c.drawImage(bitmap, Math.floor((V.w - dw) / 2), Math.floor((V.h - dh) / 2), dw, dh);
		bitmap.close();
		for (let r = 0; r < repeat; r++) {
			while (V.state === 'running' && V.encoder.encodeQueueSize > 8) await new Promise(function (ok) { setTimeout(ok, 4); });
			if (V.state !== 'running') return;
			const frame = new VideoFrame(V.canvas, {timestamp: Math.round(V.frame * 1e6 / V.fps), duration: Math.round(1e6 / V.fps)});
			V.encoder.encode(frame, {keyFrame: V.frame % (V.fps * 2) === 0});
			frame.close();
			V.frame++;
			V.done++;
		}
	}).catch(fail).finally(function () { V.pending--; });
};

V.finish = function () {
	V.queue = V.queue.then(async function () {
		if (V.state !== 'running') return;
		await V.encoder.flush();
		V.encoder.close();
		if (!V.description || V.chunks.length === 0) throw new Error('The encoder gave no video');
		const mp4 = mux();
		V.chunks = [];
		let text = '';
		for (let i = 0; i < mp4.length; i += 32768) text += String.fromCharCode.apply(null, mp4.subarray(i, i + 32768));
		V.resultBase64 = btoa(text);
		V.state = 'done';
	}).catch(fail);
};

V.cancel = function () {
	if (V.state === 'running') V.state = 'cancelled';
	try { V.encoder.close(); } catch (_) {}
	V.chunks = [];
};

// ---- MP4: ftyp, moov (one H.264 track, all samples in one chunk), mdat
function u32(v) { return [(v >>> 24) & 255, (v >>> 16) & 255, (v >>> 8) & 255, v & 255]; }
function u16(v) { return [(v >>> 8) & 255, v & 255]; }
function str(s) { const a = []; for (let i = 0; i < s.length; i++) a.push(s.charCodeAt(i)); return a; }
function box(type, ...parts) {
	let size = 8;
	for (const p of parts) size += p.length;
	const out = new Uint8Array(size);
	out.set(u32(size), 0); out.set(str(type), 4);
	let o = 8;
	for (const p of parts) { out.set(p, o); o += p.length; }
	return out;
}
function full(type, version, flags, ...parts) { return box(type, new Uint8Array([version, (flags >> 16) & 255, (flags >> 8) & 255, flags & 255]), ...parts); }
function bytes(...arrays) { const a = []; for (const x of arrays) for (const v of x) a.push(v); return new Uint8Array(a); }
const MATRIX = [0x00010000, 0, 0, 0, 0x00010000, 0, 0, 0, 0x40000000];
function matrix() { const a = []; for (const m of MATRIX) a.push(...u32(m)); return a; }

function mux() {
	const n = V.chunks.length;
	const timescale = 90000;
	const delta = Math.round(timescale / V.fps);
	const durationMs = Math.round(n * 1000 / V.fps);
	let dataSize = 0;
	for (const c of V.chunks) dataSize += c.data.length;
	const moovFor = function (dataOffset) {
		const sizes = []; for (const c of V.chunks) sizes.push(...u32(c.data.length));
		const syncs = []; let syncCount = 0;
		V.chunks.forEach(function (c, i) { if (c.key) { syncs.push(...u32(i + 1)); syncCount++; } });
		const avc1 = box('avc1', bytes([0, 0, 0, 0, 0, 0], u16(1), new Array(16).fill(0), u16(V.w), u16(V.h),
			u32(0x00480000), u32(0x00480000), u32(0), u16(1), new Array(32).fill(0), u16(0x0018), u16(0xffff)),
			box('avcC', V.description));
		const stbl = box('stbl',
			full('stsd', 0, 0, new Uint8Array(u32(1)), avc1),
			full('stts', 0, 0, bytes(u32(1), u32(n), u32(delta))),
			full('stss', 0, 0, bytes(u32(syncCount), syncs)),
			full('stsc', 0, 0, bytes(u32(1), u32(1), u32(n), u32(1))),
			full('stsz', 0, 0, bytes(u32(0), u32(n), sizes)),
			full('stco', 0, 0, bytes(u32(1), u32(dataOffset))));
		const minf = box('minf', full('vmhd', 0, 1, new Uint8Array(8)),
			box('dinf', full('dref', 0, 0, new Uint8Array(u32(1)), full('url ', 0, 1))), stbl);
		const mdia = box('mdia',
			full('mdhd', 0, 0, bytes(u32(0), u32(0), u32(timescale), u32(n * delta), u16(0x55c4), u16(0))),
			full('hdlr', 0, 0, bytes(u32(0), str('vide'), new Array(12).fill(0), str('VideoHandler'), [0])), minf);
		const tkhd = full('tkhd', 0, 3, bytes(u32(0), u32(0), u32(1), u32(0), u32(durationMs), new Array(8).fill(0),
			u16(0), u16(0), u16(0), u16(0), matrix(), u32(V.w * 65536), u32(V.h * 65536)));
		const mvhd = full('mvhd', 0, 0, bytes(u32(0), u32(0), u32(1000), u32(durationMs), u32(0x00010000), u16(0x0100),
			new Array(10).fill(0), matrix(), new Array(24).fill(0), u32(2)));
		return box('moov', mvhd, box('trak', tkhd, mdia));
	};
	const ftyp = box('ftyp', bytes(str('isom'), u32(512), str('isom'), str('iso2'), str('avc1'), str('mp41')));
	const size = moovFor(0).length; // The same size whatever the offset
	const moov = moovFor(ftyp.length + size + 8);
	const out = new Uint8Array(ftyp.length + moov.length + 8 + dataSize);
	out.set(ftyp, 0);
	out.set(moov, ftyp.length);
	let o = ftyp.length + moov.length;
	out.set(u32(8 + dataSize), o); out.set(str('mdat'), o + 4);
	o += 8;
	for (const c of V.chunks) { out.set(c.data, o); o += c.data.length; }
	return out;
}
})();
"""
