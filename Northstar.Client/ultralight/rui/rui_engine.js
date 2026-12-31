(function () {
	"use strict";

	// Ultralight 2D RUI runtime engine.
	//
	// The native game draws all 2D RUI shapes, images and backdrops itself. What this page draws is TEXT:
	// every frame the C++ bridge (primedll/client/rui_ultralight.cpp) sends one JSON frame listing
	//   - "__rui_text"  items: one per 2D RUI text element the bridge routed here, and
	//   - "__vgui_text" items: one per bridged VGUI text run,
	// both rendered by templates/core_ui.js. This file keeps one DOM node per item id (created on first sight,
	// removed when the id is absent from a frame), renders rich text (`0..`3 style tags, inline icon/keycap
	// tokens), and loads mod templates.
	//
	// Mod API (supported, not used by any built-in template): a mod may list scripts/styles through
	// window.nscnRui.getModTemplates() and call NscnRui.register(assetName, argSpecs, renderFn, options) to
	// CLAIM a whole 2D RUI asset. The bridge then suppresses the native draw of that asset and sends its
	// instances here with the requested args (see RegisterClaimedAsset in rui_ultralight.h).

	const ARG_TYPES = Object.freeze({
		string: 1,
		asset: 2,
		bool: 3,
		int: 4,
		float: 5,
		float2: 6,
		float3: 7,
		float4: 8,
		gametime: 9,
		walltime: 10,
		image: 11
	});

	const stage = document.getElementById("rui-stage");
	const templates = new Map();
	const activeNodes = new Map(); // id -> { el, asset, state, x, y, w, h, z, seenSeq }
	const warnedMissingTex = new Set();
	const warnedRenderErrors = new Set();
	let frameSeq = 0;
	let postLayoutTasks = [];
	let pendingModScripts = 0;
	let deferredFrame = null;
	let lastRenderedFrame = null;

	function schedulePostLayout(fn) {
		if (typeof fn === "function") {
			postLayoutTasks.push(fn);
		}
	}

	function normalizeAsset(name) {
		return String(name || "")
			.trim()
			.toLowerCase()
			.replace(/\\/g, "/")
			.replace(/^\/+/, "")
			.replace(/^ui\//, "")
			.replace(/\.rpak$/, "");
	}

	function normalizeArgSpecs(specs) {
		const out = [];
		if (!Array.isArray(specs)) {
			return out;
		}
		for (let i = 0; i < specs.length; ++i) {
			const s = specs[i];
			if (!s || !s.name) {
				continue;
			}
			const t = typeof s.type === "string" ? (ARG_TYPES[s.type.toLowerCase()] || 0) : (s.type | 0);
			if (t >= 1 && t <= 11) {
				out.push({ name: String(s.name), type: t });
			}
		}
		return out;
	}

	function register(assetName, argSpecs, renderFn, options) {
		const key = normalizeAsset(assetName);
		if (!key || typeof renderFn !== "function") {
			return;
		}
		const normalizedArgs = normalizeArgSpecs(argSpecs);
		const requireNonEmpty = options && options.requireNonEmpty ? String(options.requireNonEmpty) : "";
		const skipFocused = !!(options && options.skipFocused);
		templates.set(key, {
			asset: key,
			args: normalizedArgs,
			render: renderFn
		});
		if (key !== "__vgui_text" && key !== "__rui_text" && window.nscnRui && typeof window.nscnRui.claimAsset === "function") {
			if (requireNonEmpty || skipFocused) {
				window.nscnRui.claimAsset(key, normalizedArgs, requireNonEmpty, skipFocused);
			} else {
				window.nscnRui.claimAsset(key, normalizedArgs);
			}
		}
	}

	function float3ToCssRgb(vec, defaultRgb) {
		if (!Array.isArray(vec) || vec.length < 3) {
			return defaultRgb || "rgb(255, 255, 255)";
		}
		const r = Math.max(0, Math.min(255, Math.round(vec[0] * 255)));
		const g = Math.max(0, Math.min(255, Math.round(vec[1] * 255)));
		const b = Math.max(0, Math.min(255, Math.round(vec[2] * 255)));
		return "rgb(" + r + "," + g + "," + b + ")";
	}

	// Safely render Respawn RUI text supporting:
	//  - inline color/style tags (`0..`3 style slots, `4 green)
	//  - optional styleMeta: { c: [c0Css..c3Css], s: [[sizeRatio, scaleXRatio, weight, flags]...] }
	//  - engine-trusted PUA sentinel tokens (\uE000...\uE001):
	//      img:file:///tf2tex/...imgsrc[|aspect,left,top,right,bottom], mouse:1|2|3, key:LABEL
	// Uses pure DOM nodes only (never innerHTML).
	// CJK ideographs / fullwidth forms (mirrors IsCjkOrFullwidthCodepoint in rui_ultralight.cpp).
	const CJK_RUN_RE = /(?:[\u2E80-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\uFE30-\uFE4F\uFF00-\uFFEF]|[\uD840-\uD87E][\uDC00-\uDFFF])+/g;

	// Appends plain text, wrapping CJK runs in span.rui-cjk so they pick up the native TF2 CJK advance
	// (letter-spacing var --rui-cjk-ls, set per element from the engine font's glyph table).
	// Fullwidth colon/semicolon/exclamation/question: TF2's native CJK font centres them in the cell, while
	// NotoSansSC draws the Simplified (left-set) forms; nudge them so they land where native puts them.
	const CJK_CENTERED_PUNCT_RE = /[\uFF1A\uFF1B\uFF01\uFF1F]/;

	function appendCjkRun(span, run) {
		if (!CJK_CENTERED_PUNCT_RE.test(run)) {
			span.textContent = run;
			return;
		}
		let buf = "";
		for (let i = 0; i < run.length; ++i) {
			const ch = run.charAt(i);
			if (CJK_CENTERED_PUNCT_RE.test(ch)) {
				if (buf) {
					span.appendChild(document.createTextNode(buf));
					buf = "";
				}
				const p = document.createElement("span");
				p.className = "rui-cjk-cpunct";
				p.textContent = ch;
				span.appendChild(p);
			} else {
				buf += ch;
			}
		}
		if (buf) {
			span.appendChild(document.createTextNode(buf));
		}
	}

	function appendPlainText(target, chunk) {
		CJK_RUN_RE.lastIndex = 0;
		let last = 0;
		let m;
		while ((m = CJK_RUN_RE.exec(chunk)) !== null) {
			if (m.index > last) {
				target.appendChild(document.createTextNode(chunk.slice(last, m.index)));
			}
			const span = document.createElement("span");
			span.className = "rui-cjk";
			appendCjkRun(span, m[0]);
			target.appendChild(span);
			last = m.index + m[0].length;
		}
		if (last === 0) {
			target.appendChild(document.createTextNode(chunk));
		} else if (last < chunk.length) {
			target.appendChild(document.createTextNode(chunk.slice(last)));
		}
	}

	function setPlainText(container, str) {
		if (!str) {
			if (container.childNodes.length > 0) {
				container.textContent = "";
			}
			return;
		}
		CJK_RUN_RE.lastIndex = 0;
		const m = CJK_RUN_RE.exec(str);
		const first = container.firstChild;
		if (!m) {
			if (first && first === container.lastChild && first.nodeType === 3 && "nodeValue" in first) {
				if (first.nodeValue !== str) {
					first.nodeValue = str;
				}
				return;
			}
			container.textContent = "";
			container.appendChild(document.createTextNode(str));
			return;
		}
		if (m.index === 0 && m[0].length === str.length && !CJK_CENTERED_PUNCT_RE.test(str)) {
			if (first && first === container.lastChild && first.nodeType === 1 && first.className === "rui-cjk") {
				const cjkText = first.firstChild;
				if (cjkText && cjkText === first.lastChild && cjkText.nodeType === 3 && "nodeValue" in cjkText) {
					if (cjkText.nodeValue !== str) {
						cjkText.nodeValue = str;
					}
					return;
				}
			}
		}
		container.textContent = "";
		appendPlainText(container, str);
	}

	// Keep in sync with RuiFrame::Schema::{kStyleSizeRatioOmitEps, kStyleScaleXOmitEps} in primedll/client/rui_frame.h.
	const STYLE_SIZE_RATIO_OMIT_EPS = 0.015;
	const STYLE_SCALE_X_OMIT_EPS = 0.025;

	function renderRichText(container, rawText, baseSlot, styleMeta) {
		const str = rawText == null ? "" : String(rawText);
		if (str.indexOf("`") === -1 && str.indexOf("\uE000") === -1) {
			setPlainText(container, str);
			return;
		}
		container.textContent = "";
		const defaultSlot = (typeof baseSlot === "number" && baseSlot >= 0 && baseSlot <= 3) ? (baseSlot | 0) : 0;
		const colors = (styleMeta && Array.isArray(styleMeta.c)) ? styleMeta.c : null;
		const styles = (styleMeta && Array.isArray(styleMeta.s)) ? styleMeta.s : null;
		const cjkSpacing = (styleMeta && Array.isArray(styleMeta.l)) ? styleMeta.l : null;

		let colorCode = defaultSlot;
		let segStart = 0;
		let currentTarget = null;
		let currentTargetSlot = -1;

		const getSlotMeta = function (slot) {
			if (slot < 0 || slot > 3) {
				return null;
			}
			const col = (colors && typeof colors[slot] === "string" && colors[slot]) ? colors[slot] : "";
			const arr = (styles && Array.isArray(styles[slot]) && styles[slot].length >= 4) ? styles[slot] : null;
			const ls = (cjkSpacing && typeof cjkSpacing[slot] === "number" && isFinite(cjkSpacing[slot])) ? cjkSpacing[slot] : null;
			return { col: col, s: arr, ls: ls };
		};

		const needsStyledSpan = function (slot) {
			if (slot !== defaultSlot) {
				return true;
			}
			const meta = getSlotMeta(slot);
			if (meta && meta.ls !== null) {
				return true;
			}
			if (!meta || !meta.s) {
				return false;
			}
			const sizeRatio = meta.s[0];
			const scaleXRatio = meta.s[1];
			return (
				(typeof sizeRatio === "number" && Math.abs(sizeRatio - 1.0) > STYLE_SIZE_RATIO_OMIT_EPS) ||
				(typeof scaleXRatio === "number" && Math.abs(scaleXRatio - 1.0) > STYLE_SCALE_X_OMIT_EPS)
			);
		};

		const getTarget = function () {
			if (!needsStyledSpan(colorCode)) {
				currentTarget = null;
				currentTargetSlot = -1;
				return container;
			}
			if (currentTarget && currentTargetSlot === colorCode) {
				return currentTarget;
			}
			const span = document.createElement("span");
			span.className = "rui-c" + colorCode;
			const meta = getSlotMeta(colorCode);
			if (meta) {
				if (meta.col) {
					span.style.color = meta.col;
				}
				if (meta.ls !== null) {
					span.style.setProperty("--rui-cjk-ls", meta.ls.toFixed(4) + "em");
				}
				if (meta.s) {
					const sizeRatio = typeof meta.s[0] === "number" ? meta.s[0] : 1.0;
					const scaleXRatio = typeof meta.s[1] === "number" ? meta.s[1] : 1.0;
					const weight = typeof meta.s[2] === "number" ? meta.s[2] : 0;
					const flags = meta.s[3] | 0;
					if (Math.abs(sizeRatio - 1.0) > STYLE_SIZE_RATIO_OMIT_EPS) {
						span.style.fontSize = sizeRatio.toFixed(4) + "em";
					}
					if (weight > 0) {
						const w = Math.round(weight);
						span.style.fontWeight = String(w);
						// s[4]: heavier CJK weight for dark text (Latin keeps the engine's weight).
						span.style.fontVariationSettings = '"wght" ' + (typeof meta.s[4] === "number" ? Math.round(meta.s[4]) : w);
					}
					if (Math.abs(scaleXRatio - 1.0) > STYLE_SCALE_X_OMIT_EPS) {
						span.style.display = "inline-block";
						span.style.transformOrigin = "left bottom";
						span.style.transform = "scaleX(" + scaleXRatio.toFixed(3) + ")";
					}
					if ((flags & 1) !== 0) {
						span.classList.add("is-mono");
					}
				}
			}
			container.appendChild(span);
			currentTarget = span;
			currentTargetSlot = colorCode;
			return span;
		};

		const appendText = function (chunk) {
			if (!chunk) {
				return;
			}
			appendPlainText(getTarget(), chunk);
		};

		const flush = function (endIdx) {
			if (endIdx > segStart) {
				appendText(str.slice(segStart, endIdx));
			}
		};

		const appendToken = function (tokenBody) {
			const target = getTarget();
			if (tokenBody.indexOf("img:") === 0) {
				const parts = tokenBody.slice(4).split("|");
				const url = parts[0];
				if (url.indexOf("file:///tf2tex/") === 0) {
					const img = document.createElement("img");
					img.className = "rui-inline-icon";
					img.src = url;
					img.draggable = false;
					// Size and place the trimmed picture inside its untrimmed box (.rui-inline-icon: 1.16em tall).
					const m = parts.length > 1 ? parts[1].split(",").map(Number) : [];
					if (
						m.length === 5 &&
						m.every(Number.isFinite) &&
						m[0] > 0 && m[0] <= 16 &&
						m[1] >= 0 && m[2] >= 0 && m[3] >= 0 && m[4] >= 0 &&
						m[1] + m[3] < 0.95 &&
						m[2] + m[4] < 0.95
					) {
						const boxH = 1.16;
						const boxW = boxH * m[0];
						img.style.height = (boxH * (1 - m[2] - m[4])).toFixed(3) + "em";
						img.style.verticalAlign = (boxH * m[4] - 0.18).toFixed(3) + "em";
						img.style.marginLeft = (boxW * m[1]).toFixed(3) + "em";
						img.style.marginRight = (boxW * m[3]).toFixed(3) + "em";
					}
					target.appendChild(img);
				}
				return;
			}
			if (tokenBody.indexOf("mouse:") === 0) {
				const btn = tokenBody.slice(6);
				if (btn !== "1" && btn !== "2" && btn !== "3") {
					return;
				}
				const mouse = document.createElement("span");
				mouse.className = "rui-mouse-icon is-btn-" + btn;
				const left = document.createElement("span");
				left.className = "rui-mouse-l";
				const right = document.createElement("span");
				right.className = "rui-mouse-r";
				const mid = document.createElement("span");
				mid.className = "rui-mouse-m";
				mouse.appendChild(left);
				mouse.appendChild(right);
				mouse.appendChild(mid);
				target.appendChild(mouse);
				return;
			}
			if (tokenBody.indexOf("key:") === 0) {
				const label = tokenBody.slice(4);
				if (label) {
					const cap = document.createElement("span");
					cap.className = "rui-keycap";
					cap.textContent = label;
					target.appendChild(cap);
				}
			}
		};

		for (let i = 0; i < str.length; ++i) {
			const ch = str.charCodeAt(i);
			if (ch === 96 && i + 1 < str.length) {
				const next = str.charCodeAt(i + 1) - 48;
				if (next >= 0 && next <= 3) {
					flush(i);
					if (next !== colorCode) {
						colorCode = next;
						currentTarget = null;
						currentTargetSlot = -1;
					}
					i += 1;
					segStart = i + 1;
					continue;
				}
			}
			if (ch === 0xE000) {
				const close = str.indexOf("\uE001", i + 1);
				if (close !== -1) {
					flush(i);
					appendToken(str.slice(i + 1, close));
					i = close;
					segStart = i + 1;
				}
			}
		}
		flush(str.length);
	}

	function warnMissingTexture(path) {
		if (!path || warnedMissingTex.has(path)) {
			return;
		}
		warnedMissingTex.add(path);
		console.warn("[NscnRui] Unresolved TF2 GPU texture path: " + path);
	}

	function loadModTemplates() {
		if (!window.nscnRui || typeof window.nscnRui.getModTemplates !== "function") {
			return;
		}
		let mods;
		try {
			mods = JSON.parse(window.nscnRui.getModTemplates() || "[]");
		} catch (err) {
			console.warn("[NscnRui] Failed to parse mod RUI templates list:", err);
			return;
		}
		if (!Array.isArray(mods) || mods.length === 0) {
			return;
		}
		for (let i = 0; i < mods.length; ++i) {
			const entry = mods[i];
			if (!entry) {
				continue;
			}
			if (Array.isArray(entry.styles)) {
				for (let j = 0; j < entry.styles.length; ++j) {
					const link = document.createElement("link");
					link.rel = "stylesheet";
					link.href = entry.styles[j];
					document.head.appendChild(link);
				}
			}
			if (Array.isArray(entry.scripts)) {
				for (let j = 0; j < entry.scripts.length; ++j) {
					const script = document.createElement("script");
					script.src = entry.scripts[j];
					script.async = false;
					pendingModScripts += 1;
					const onDone = function () {
						pendingModScripts = Math.max(0, pendingModScripts - 1);
						if (pendingModScripts === 0 && deferredFrame) {
							const f = deferredFrame;
							deferredFrame = null;
							updateFrame(f);
						}
					};
					script.onload = onDone;
					script.onerror = onDone;
					document.body.appendChild(script);
				}
			}
		}
	}

	function updateFrame(frame) {
		if (!stage || !frame || !Array.isArray(frame.items)) {
			return;
		}
		if (pendingModScripts > 0) {
			deferredFrame = frame;
			return;
		}
		lastRenderedFrame = frame;

		postLayoutTasks.length = 0;
		const seq = ++frameSeq;
		const items = frame.items;
		const useFrag = typeof document.createDocumentFragment === "function";
		let newFrag = null;

		for (let i = 0; i < items.length; ++i) {
			const inst = items[i];
			const tpl = templates.get(inst.asset);
			if (!tpl) {
				continue;
			}

			const id = String(inst.id);

			let entry = activeNodes.get(id);
			if (!entry || entry.asset !== inst.asset) {
				if (entry && entry.el && entry.el.parentNode) {
					entry.el.parentNode.removeChild(entry.el);
				}
				const el = document.createElement("div");
				el.className = "rui-inst";
				el.dataset.asset = inst.asset;
				if (useFrag) {
					if (!newFrag) {
						newFrag = document.createDocumentFragment();
					}
					newFrag.appendChild(el);
				} else {
					stage.appendChild(el);
				}
				entry = {
					el: el,
					asset: inst.asset,
					state: {},
					x: NaN,
					y: NaN,
					w: NaN,
					h: NaN,
					z: -1,
					seenSeq: seq
				};
				activeNodes.set(id, entry);
			} else {
				entry.seenSeq = seq;
			}

			const el = entry.el;
			if (entry.x !== inst.x || entry.y !== inst.y) {
				el.style.transform = "translate(" + inst.x + "px," + inst.y + "px)";
				entry.x = inst.x;
				entry.y = inst.y;
			}
			if (entry.w !== inst.w) {
				el.style.width = inst.w + "px";
				entry.w = inst.w;
			}
			if (entry.h !== inst.h) {
				el.style.height = inst.h + "px";
				entry.h = inst.h;
			}
			if (entry.z !== inst.z) {
				el.style.zIndex = String(inst.z);
				entry.z = inst.z;
			}

			// Isolate template failures (incl. third-party mod templates) so one throwing renderer
			// cannot abort the rest of the frame or skip the stale-instance prune below.
			try {
				tpl.render(el, inst, entry.state, frame);
			} catch (err) {
				if (!warnedRenderErrors.has(inst.asset)) {
					warnedRenderErrors.add(inst.asset);
					console.error("[NscnRui] Template '" + inst.asset + "' render failed:", err);
				}
			}
		}

		// Prune RUI instances no longer visible this frame.
		for (const [id, entry] of activeNodes) {
			if (entry.seenSeq !== seq) {
				if (entry.el && entry.el.parentNode) {
					entry.el.parentNode.removeChild(entry.el);
				}
				activeNodes.delete(id);
			}
		}

		if (newFrag) {
			stage.appendChild(newFrag);
		}

		// Execute batched post-write layout measurements (e.g., __vgui_text width fitting)
		// in a single pass so DOM reads never interleave with DOM writes.
		if (postLayoutTasks.length > 0) {
			const tasks = postLayoutTasks;
			postLayoutTasks = [];
			const reads = [];
			for (let i = 0; i < tasks.length; ++i) {
				const writeFn = tasks[i]();
				if (typeof writeFn === "function") {
					reads.push(writeFn);
				}
			}
			for (let i = 0; i < reads.length; ++i) {
				reads[i]();
			}
		}
	}

	window.__nscnRuiUpdateJson = function (rawJson) {
		if (!rawJson) {
			return;
		}
		let parsed;
		try {
			parsed = JSON.parse(rawJson);
		} catch (err) {
			console.error("[NscnRui] Failed to parse RUI frame JSON:", err);
			return;
		}
		updateFrame(parsed);
	};

	function rerenderLastFrame() {
		if (lastRenderedFrame) {
			updateFrame(lastRenderedFrame);
		}
	}

	window.NscnRui = Object.freeze({
		ARG_TYPES: ARG_TYPES,
		register: register,
		float3ToCssRgb: float3ToCssRgb,
		renderRichText: renderRichText,
		appendPlainText: appendPlainText,
		setPlainText: setPlainText,
		schedulePostLayout: schedulePostLayout,
		warnMissingTexture: warnMissingTexture,
		loadModTemplates: loadModTemplates,
		rerenderLastFrame: rerenderLastFrame
	});
})();
