(function () {
	"use strict";

	// Core Ultralight 2D Text Renderers (__vgui_text & __rui_text).
	// All native 2D RUI button chrome, icons, images, chamfered focus bars, switch arrows,
	// and backdrops render natively in D3D11 for 100% 1:1 vanilla visuals & Z-order, while
	// universal __rui_text and __vgui_text render every 2D text glyph crisply in Ultralight.

	const R = window.NscnRui;
	if (!R) {
		return;
	}

	// Shared helpers (see wire schema & weight scale in primedll/client/rui_frame.h and rui_text_policy.h).

	const DEFAULT_WHITE = [1, 1, 1, 1];
	const NO_LS = -2147483648;
	const IS_3D = !!(window.location && typeof window.location.search === "string" &&
		window.location.search.indexOf("3d=1") !== -1);

	function packRgba(v) {
		if (!Array.isArray(v) || v.length < 4) {
			return -1;
		}
		const r = Math.round(Math.max(0, Math.min(1, v[0])) * 255);
		const g = Math.round(Math.max(0, Math.min(1, v[1])) * 255);
		const b = Math.round(Math.max(0, Math.min(1, v[2])) * 255);
		const a = Math.round(Math.max(0, Math.min(1, v[3])) * 1000);
		return (((r * 256 + g) * 256 + b) * 1024) + a;
	}

	function float4ToCssRgba(v, fallback) {
		if (!Array.isArray(v) || v.length < 4) {
			return fallback;
		}
		return (
			"rgba(" +
			Math.round(Math.max(0, Math.min(1, v[0])) * 255) + "," +
			Math.round(Math.max(0, Math.min(1, v[1])) * 255) + "," +
			Math.round(Math.max(0, Math.min(1, v[2])) * 255) + "," +
			Math.max(0, Math.min(1, v[3])).toFixed(3) + ")"
		);
	}

	function pushShadowRing4(parts, r, css) {
		const rs = r.toFixed(2) + "px";
		parts.push(
			rs + " 0 0 " + css,
			"-" + rs + " 0 0 " + css,
			"0 " + rs + " 0 " + css,
			"0 -" + rs + " 0 " + css
		);
	}

	function pushShadowRing4Diag(parts, r, css) {
		const ds = (r * 0.7071).toFixed(2) + "px";
		parts.push(
			ds + " " + ds + " 0 " + css,
			"-" + ds + " " + ds + " 0 " + css,
			ds + " -" + ds + " 0 " + css,
			"-" + ds + " -" + ds + " 0 " + css
		);
	}

	function pushShadowRing8(parts, r, css) {
		const rs = r.toFixed(2) + "px";
		const ds = (r * 0.7071).toFixed(2) + "px";
		parts.push(
			rs + " 0 0 " + css,
			"-" + rs + " 0 0 " + css,
			"0 " + rs + " 0 " + css,
			"0 -" + rs + " 0 " + css,
			ds + " " + ds + " 0 " + css,
			"-" + ds + " " + ds + " 0 " + css,
			ds + " -" + ds + " 0 " + css,
			"-" + ds + " -" + ds + " 0 " + css
		);
	}

	// Clip the element to `clip` (the native panel bounds) and `vis` (what a later opaque panel leaves visible), both
	// [x0, y0, x1, y1] in screen pixels. It has to be set on `el`, which is never rotated or scaled.
	function applyClip(el, inst, state, clip, vis) {
		let css = "none";
		const rects = [clip, vis].filter((r) => Array.isArray(r) && r.length >= 4);
		if (rects.length) {
			const x0 = Math.max(...rects.map((r) => r[0]));
			const y0 = Math.max(...rects.map((r) => r[1]));
			const x1 = Math.min(...rects.map((r) => r[2]));
			const y1 = Math.min(...rects.map((r) => r[3]));
			if (x0 > inst.x + 1.0 || y0 > inst.y + 1.0 || x1 < inst.x + inst.w - 1.5 || y1 < inst.y + inst.h - 1.5) {
				css = "inset(" + (y0 - inst.y).toFixed(1) + "px " + (inst.x + inst.w - x1).toFixed(1) + "px " +
					(inst.y + inst.h - y1).toFixed(1) + "px " + (x0 - inst.x).toFixed(1) + "px)";
			}
		}
		if ((state.clipCss || "none") !== css) {
			el.style.clipPath = css;
			state.clipCss = css;
		}
	}

	// `dim`: brightness left by a see-through panel that the game draws over this text (the scoreboard's gradient).
	function applyDim(el, state, dim) {
		const css = typeof dim === "number" && dim < 0.995 ? "brightness(" + Math.max(0, dim).toFixed(2) + ")" : "none";
		if ((state.dimCss || "none") !== css) {
			el.style.filter = css;
			state.dimCss = css;
		}
	}

	// =========================================================================
	// 1. __vgui_text (Bridged VGUI 2D labels rendered in unified Z-order)
	// =========================================================================

	// Dark text on a bright surface (focused buttons: black on the white highlight bar). Antialiased coverage
	// is blended in gamma space here, which thins dark-on-light strokes: at the engine's weight they come out
	// grey and hollow-looking where native SDF text is solid. Compensate with a heavier weight.
	// Only CJK takes the boost (through the variable font's "wght"): font-weight keeps the engine's value so
	// Latin does not jump to its semibold file. Dark Latin is thickened by the .is-dark rules in rui.css instead.
	// +85 (VGUI: +120, its regular weight is lower) matches the ink of native black CJK text at 1920x1080 (focused button and server description);
	// more than that closes the gaps inside dense glyphs.
	const DARK_TEXT_WEIGHT_BOOST = 85;
	const DARK_TEXT_WEIGHT_BOOST_VGUI = 120;
	function isDarkText(col) {
		if (!Array.isArray(col) || col.length < 4 || col[3] < 0.5) {
			return false;
		}
		return 0.2126 * col[0] + 0.7152 * col[1] + 0.0722 * col[2] < 0.3;
	}
	function darkTextWeight(weight, col, boost) {
		return isDarkText(col) ? Math.min(900, weight + (boost || DARK_TEXT_WEIGHT_BOOST)) : weight;
	}

	// The game's VGUI font is fetched lazily (and can be a large CJK file), so text first lays out in a fallback
	// font. Bump a generation counter when fonts finish loading so cached width fits are measured again.
	let vguiFontGen = 0;
	// Advances, in em, of the page's VGUI font stack: one CJK glyph, and the Latin reference string for the
	// regular and bold faces. The bridge sends the native advances of the same things (cjkPx, latPx), so
	// native px / page em is the exact font size native rasterized at, whatever font the game maps to VGUI.
	// Keep VGUI_LATIN_REF in sync with kVguiLatinRef in vgui_ultralight.cpp.
	const VGUI_LATIN_REF = "AaBbEeGgHhMmNnOoRrSsTt0123456789";
	let vguiCjkAdvEm = 1;
	const vguiLatAdvEm = [0, 0];
	// Batch all 3 VGUI em probes into a single append -> 3 reads -> single remove pass (1 layout instead of 3).
	function measureVguiEms(probes) {
		const host = document.createElement("div");
		host.style.cssText = "position:absolute;left:-9999px;top:0;visibility:hidden;pointer-events:none;";
		const spans = new Array(probes.length);
		for (let i = 0; i < probes.length; ++i) {
			const probe = document.createElement("div");
			probe.className = "rui-vgui-text";
			probe.style.cssText =
				"position:absolute;left:0;top:0;width:auto;height:auto;display:block;font-size:100px;font-weight:" + probes[i][1] + ";";
			const span = document.createElement("span");
			span.textContent = probes[i][0];
			probe.appendChild(span);
			host.appendChild(probe);
			spans[i] = span;
		}
		document.body.appendChild(host);
		const out = new Array(probes.length);
		for (let i = 0; i < spans.length; ++i) {
			out[i] = spans[i].getBoundingClientRect().width / 100;
		}
		document.body.removeChild(host);
		return out;
	}
	let vguiFontBumpScheduled = false;
	function bumpVguiFontGen() {
		if (vguiFontBumpScheduled) {
			return;
		}
		vguiFontBumpScheduled = true;
		const run = function () {
			vguiFontBumpScheduled = false;
			vguiFontGen += 1;
			try {
				const widths = measureVguiEms([
					["\u56fd\u56fd\u56fd\u56fd", 400],
					[VGUI_LATIN_REF, 400],
					[VGUI_LATIN_REF, 700]
				]);
				const cjk = widths[0] / 4;
				vguiCjkAdvEm = cjk > 0.5 && cjk < 1.5 ? cjk : 1;
				vguiLatAdvEm[0] = widths[1];
				vguiLatAdvEm[1] = widths[2];
			} catch (err) {
				vguiCjkAdvEm = 1;
				vguiLatAdvEm[0] = 0;
				vguiLatAdvEm[1] = 0;
			}
			// Re-render any static menu screen whose __vgui_text widths were measured before the font finished loading.
			if (typeof R.rerenderLastFrame === "function") {
				R.rerenderLastFrame();
			}
		};
		if (typeof queueMicrotask === "function") {
			queueMicrotask(run);
		} else {
			setTimeout(run, 0);
		}
	}
	if (document.fonts) {
		if (typeof document.fonts.addEventListener === "function") {
			document.fonts.addEventListener("loadingdone", bumpVguiFontGen);
		}
		if (typeof document.fonts.load === "function") {
			document.fonts.load('400 16px "NSCN VGUI"').then(bumpVguiFontGen, function () {});
			document.fonts.load('700 16px "NSCN VGUI"').then(bumpVguiFontGen, function () {});
			document.fonts.load('400 16px "Source Han Sans CJK SC"', "\u56fd").then(bumpVguiFontGen, function () {});
			document.fonts.load('700 16px "Source Han Sans CJK SC"', "\u56fd").then(bumpVguiFontGen, function () {});
		}
	}

	R.register("__vgui_text", [], function (el, inst, state, frame) {
		const args = inst.args || {};
		const gpuShadow = !!(frame && frame.gpuShadow);
		const text = args.text || "";
		const col = Array.isArray(args.color) && args.color.length >= 4 ? args.color : DEFAULT_WHITE;
		const baseWeight = typeof args.weight === "number" ? args.weight : 315;
		const weight = darkTextWeight(baseWeight, col, DARK_TEXT_WEIGHT_BOOST_VGUI);
		// Font size: native Latin advance sum / the page font's advance sum in em. Falls back to the bridge's
		// cell-height estimate until the font is measured.
		const latEm = vguiLatAdvEm[baseWeight > 500 ? 1 : 0];
		const estPx = typeof args.fontPx === "number" && args.fontPx > 4 ? args.fontPx : 14;
		const fontPx = typeof args.latPx === "number" && args.latPx > 0 && latEm > 1
			? Math.max(estPx * 0.75, Math.min(estPx * 1.2, args.latPx / latEm))
			: estPx;
		// Native CJK pitch from the engine font. CJK runs are sized so one glyph advances exactly that far
		// (relative to fontPx, so the fit-to-width fallback below still scales everything together).
		const cjkPx = typeof args.cjkPx === "number" && args.cjkPx > 3 ? args.cjkPx : 0;
		const cjkEm = cjkPx > 0 ? cjkPx / (fontPx * vguiCjkAdvEm) : 1;
		const italic = !!args.italic;
		const shadow = !!args.shadow;
		const shadowHard = shadow && !!args.shadowHard;
		const outline = !!args.outline;
		const thickenDark = !shadow && !outline && isDarkText(col);
		const clip = Array.isArray(args.clip) && args.clip.length >= 4 ? args.clip : null;

		if (!state.node) {
			const div = document.createElement("div");
			div.className = "rui-vgui-text";
			const inner = document.createElement("span");
			inner.className = "rui-vgui-text-inner";
			div.appendChild(inner);
			el.appendChild(div);
			state.node = div;
			state.inner = inner;
			state.vFontPxQ = -1;
			state.vCjkEmQ = -1;
			state.vWeight = -1;
			state.vBaseWeight = -1;
			state.vFlags = -1;
			state.vFontGen = -1;
			state.fitTargetWQ = -2;
			state.colorP = -2;
		}

		const node = state.node;
		const inner = state.inner;
		let contentChanged = false;
		if (state.text !== text) {
			if (R.setPlainText) {
				R.setPlainText(inner, text);
			} else {
				inner.textContent = "";
				if (text && R.appendPlainText) {
					R.appendPlainText(inner, text);
				} else {
					inner.textContent = text;
				}
			}
			inner.classList.toggle("is-pipe", text.trim() === "|");
			state.text = text;
			contentChanged = true;
		}

		const fontPxQ = Math.round(fontPx * 100);
		const cjkEmQ = Math.round(cjkEm * 10000);
		const vFlags = (italic ? 1 : 0) | (shadow ? 2 : 0) | (outline ? 4 : 0) | (gpuShadow ? 8 : 0) |
			(shadowHard ? 16 : 0) | (thickenDark ? 32 : 0);
		if (state.vFontPxQ !== fontPxQ || state.vCjkEmQ !== cjkEmQ ||
			state.vWeight !== weight || state.vBaseWeight !== baseWeight ||
			state.vFlags !== vFlags || state.vFontGen !== vguiFontGen) {
			node.style.fontSize = fontPx.toFixed(2) + "px";
			node.style.setProperty("--vgui-cjk-em", cjkEm.toFixed(4) + "em");
			node.style.fontWeight = String(baseWeight);
			node.style.fontVariationSettings = '"wght" ' + weight;
			node.style.fontStyle = italic ? "italic" : "normal";
			node.classList.toggle("is-dark", thickenDark);
			if (outline) {
				// Crisp 0px-blur 4-way outline: matches native Source VGUI and avoids Ultralight's
				// per-element blurred text-shadow offscreen RT + D3D11 CommandType::Flush() storm.
				node.style.textShadow =
					"1px 0 0 rgba(0,0,0,0.86), -1px 0 0 rgba(0,0,0,0.86), 0 1px 0 rgba(0,0,0,0.86), 0 -1px 0 rgba(0,0,0,0.86)";
			} else if (shadow && !gpuShadow) {
				node.style.textShadow = shadowHard ? "1px 1px 0 rgba(0,0,0,0.95)" : "0 1px 0 rgba(0,0,0,0.82)";
			} else {
				node.style.textShadow = "none";
			}
			state.vFontPxQ = fontPxQ;
			state.vCjkEmQ = cjkEmQ;
			state.vWeight = weight;
			state.vBaseWeight = baseWeight;
			state.vFlags = vFlags;
			state.vFontGen = vguiFontGen;
			contentChanged = true;
		}

		// Fit to the native run width. Noto's Latin/digit advances are a little wider than the engine font's, so
		// most numeric strings overflow by a few percent. Shrinking font-size to fit (the old behaviour) gave every
		// string its own glyph size ("5.0" next to "110" visibly differed); instead keep the glyph size fixed and
		// close the gap with letter-spacing, falling back to a horizontal squeeze only for large overflows.
		const clipAvailW = clip && clip[2] > inst.x + 2 ? (clip[2] - inst.x - 2) : Infinity;
		const fitTargetW = Math.min(inst.w, clipAvailW);
		const fitTargetWQ = isFinite(fitTargetW) ? Math.round(fitTargetW * 10) : -1;
		if (contentChanged || state.fitTargetWQ !== fitTargetWQ) {
			state.fitTargetWQ = fitTargetWQ;
			if (state.fitted) {
				inner.style.letterSpacing = "";
				inner.style.transform = "";
				state.fitted = false;
			}
			if (fitTargetW >= 6 && R.schedulePostLayout) {
				const targetW = fitTargetW;
				const basePx = fontPx;
				const charCount = Math.max(1, Array.from(text).length);
				R.schedulePostLayout(function () {
					const actualW = inner.getBoundingClientRect().width;
					if (actualW <= targetW + 0.5) {
						return null;
					}
					const ls = Math.max(-0.09 * basePx, (targetW - actualW) / charCount);
					const spacedW = actualW + ls * charCount;
					const sx = spacedW > targetW + 0.5 ? Math.max(0.70, targetW / spacedW) : 1;
					return function () {
						inner.style.letterSpacing = ls.toFixed(2) + "px";
						inner.style.transformOrigin = "left center";
						inner.style.transform = sx < 1 ? "scaleX(" + sx.toFixed(4) + ")" : "";
						state.fitted = true;
					};
				});
			}
		}

		const colorP = packRgba(col);
		if (state.colorP !== colorP) {
			node.style.color = float4ToCssRgba(col, "rgba(255,255,255,1.000)");
			state.colorP = colorP;
		}

		applyClip(el, inst, state, clip, args.vis);
		applyDim(el, state, args.dim);
	});

	// =========================================================================
	// 2. __rui_text (Universal 2D RUI Text Interceptor — renders ALL 2D RUI text
	//    across menus, buttons, dialogs, HUD, killfeed, subtitles & mods)
	//    Wire schema documented in primedll/client/rui_frame.h.
	// =========================================================================

	function compareSlotStyle(sQ, offset, s, col) {
		if (!Array.isArray(s) || s.length < 4) {
			if (sQ[offset] !== 0) {
				sQ[offset] = 0;
				return true;
			}
			return false;
		}
		const q0 = Math.round(Number(s[0] || 0) * 1000);
		const q1 = Math.round(Number(s[1] || 0) * 1000);
		const rawW = typeof s[2] === "number" ? s[2] : 0;
		const adjW = rawW > 0 ? Math.round(darkTextWeight(rawW, col)) : 0;
		const wKey = (Math.round(rawW) * 1024) + adjW;
		const fl = s[3] | 0;
		if (sQ[offset] !== 1 || sQ[offset + 1] !== q0 || sQ[offset + 2] !== q1 ||
			sQ[offset + 3] !== wKey || sQ[offset + 4] !== fl) {
			sQ[offset] = 1;
			sQ[offset + 1] = q0;
			sQ[offset + 2] = q1;
			sQ[offset + 3] = wKey;
			sQ[offset + 4] = fl;
			return true;
		}
		return false;
	}

	function adjustSlotStyle(s, col) {
		if (!Array.isArray(s) || s.length < 4) {
			return null;
		}
		const rawW = typeof s[2] === "number" ? s[2] : 0;
		const adjW = rawW > 0 ? darkTextWeight(rawW, col) : 0;
		return adjW !== rawW ? [s[0], s[1], rawW, s[3], adjW] : s;
	}

	R.register("__rui_text", [], function (el, inst, state, frame) {
		const args = inst.args || {};
		const gpuShadow = !!(frame && frame.gpuShadow);
		const text = args.text || "";
		// Allow 3D cockpit / TargetInfo / World fontPx down to kMinFontPxCockpit (3.0px) without exploding to 16px.
		const fontPx = typeof args.fontPx === "number" && args.fontPx >= 2.5 ? args.fontPx : 16;
		const baseWeight = typeof args.weight === "number" ? args.weight : 350;
		const weight = darkTextWeight(baseWeight, args.color);
		const hAlign = typeof args.hAlign === "number" ? args.hAlign : 0.0;
		const lineH = typeof args.lineH === "number" && args.lineH > 0.5 ? args.lineH : 1.20;
		const scaleX = typeof args.scaleX === "number" && args.scaleX > 0.1 ? args.scaleX : 1.0;
		const cjkLs = typeof args.cjkLs === "number" && isFinite(args.cjkLs) ? args.cjkLs : 0.0;
		const mono = !!args.mono;
		const display = !!args.display;
		const mat = Array.isArray(args.mat) && args.mat.length === 4 ? args.mat : null;

		if (!state.node) {
			const div = document.createElement("div");
			div.className = "rui-univ-text";
			const inner = document.createElement("span");
			inner.className = "rui-univ-text-inner";
			div.appendChild(inner);
			el.appendChild(div);
			state.node = div;
			state.inner = inner;
			state.c0P = -1; state.c1P = -1; state.c2P = -1; state.c3P = -1;
			state.c0Css = ""; state.c1Css = ""; state.c2Css = ""; state.c3Css = "";
			state.baseSlot = 0;
			state.l0Q = NO_LS; state.l1Q = NO_LS; state.l2Q = NO_LS; state.l3Q = NO_LS;
			state.hasSlotStyles = false;
			state.sQ = null;
			state.rFontPxQ = -1;
			state.rWeight = -1;
			state.rBaseWeight = -1;
			state.rLineHQ = -1;
			state.rCjkLsQ = NO_LS;
			state.rStyleFlags = -1;
			state.hasCssShadow = false;
			state.shFlags = -1;
			state.outColP = -1;
			state.outWQ = 0;
			state.fColP = -1;
			state.fWQ = 0;
			state.shColP = -1;
			state.shOxQ = 0;
			state.shOyQ = 0;
			state.shBlurQ = 0;
			state.sxFlags = 0;
			state.kxQ = 100000;
			state.fsKQ = 100000;
			state.colorP = -2;
			state.hasMat = false;
			state.m0Q = 0; state.m1Q = 0; state.m2Q = 0; state.m3Q = 0;
		}

		const node = state.node;
		const inner = state.inner;
		const baseSlot = typeof args.baseSlot === "number" && args.baseSlot >= 0 && args.baseSlot <= 3 ? (args.baseSlot | 0) : 0;

		const c0P = args.c0 ? packRgba(args.c0) : -1;
		const c1P = args.c1 ? packRgba(args.c1) : -1;
		const c2P = args.c2 ? packRgba(args.c2) : -1;
		const c3P = args.c3 ? packRgba(args.c3) : -1;
		let palChanged = false;
		if (state.c0P !== c0P) {
			state.c0P = c0P;
			state.c0Css = c0P !== -1 ? float4ToCssRgba(args.c0, "") : "";
			if (state.c0Css) node.style.setProperty("--rui-c0", state.c0Css); else node.style.removeProperty("--rui-c0");
			palChanged = true;
		}
		if (state.c1P !== c1P) {
			state.c1P = c1P;
			state.c1Css = c1P !== -1 ? float4ToCssRgba(args.c1, "") : "";
			if (state.c1Css) node.style.setProperty("--rui-c1", state.c1Css); else node.style.removeProperty("--rui-c1");
			palChanged = true;
		}
		if (state.c2P !== c2P) {
			state.c2P = c2P;
			state.c2Css = c2P !== -1 ? float4ToCssRgba(args.c2, "") : "";
			if (state.c2Css) node.style.setProperty("--rui-c2", state.c2Css); else node.style.removeProperty("--rui-c2");
			palChanged = true;
		}
		if (state.c3P !== c3P) {
			state.c3P = c3P;
			state.c3Css = c3P !== -1 ? float4ToCssRgba(args.c3, "") : "";
			if (state.c3Css) node.style.setProperty("--rui-c3", state.c3Css); else node.style.removeProperty("--rui-c3");
			palChanged = true;
		}

		const l0Q = typeof args.l0 === "number" && isFinite(args.l0) ? Math.round(args.l0 * 10000) : NO_LS;
		const l1Q = typeof args.l1 === "number" && isFinite(args.l1) ? Math.round(args.l1 * 10000) : NO_LS;
		const l2Q = typeof args.l2 === "number" && isFinite(args.l2) ? Math.round(args.l2 * 10000) : NO_LS;
		const l3Q = typeof args.l3 === "number" && isFinite(args.l3) ? Math.round(args.l3 * 10000) : NO_LS;
		const hasLs = l0Q !== NO_LS || l1Q !== NO_LS || l2Q !== NO_LS || l3Q !== NO_LS;

		const hasStyleArrays = !!(
			(Array.isArray(args.s0) && args.s0.length >= 4) ||
			(Array.isArray(args.s1) && args.s1.length >= 4) ||
			(Array.isArray(args.s2) && args.s2.length >= 4) ||
			(Array.isArray(args.s3) && args.s3.length >= 4)
		);
		let slotStylesChanged = state.hasSlotStyles !== hasStyleArrays;
		if (hasStyleArrays) {
			if (!state.sQ) {
				state.sQ = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
			}
			if (compareSlotStyle(state.sQ, 0, args.s0, args.c0)) slotStylesChanged = true;
			if (compareSlotStyle(state.sQ, 5, args.s1, args.c1)) slotStylesChanged = true;
			if (compareSlotStyle(state.sQ, 10, args.s2, args.c2)) slotStylesChanged = true;
			if (compareSlotStyle(state.sQ, 15, args.s3, args.c3)) slotStylesChanged = true;
		} else if (state.hasSlotStyles && state.sQ) {
			state.sQ[0] = 0; state.sQ[5] = 0; state.sQ[10] = 0; state.sQ[15] = 0;
		}
		state.hasSlotStyles = hasStyleArrays;

		const metaChanged =
			palChanged || slotStylesChanged || state.baseSlot !== baseSlot ||
			state.l0Q !== l0Q || state.l1Q !== l1Q || state.l2Q !== l2Q || state.l3Q !== l3Q;
		if (state.text !== text || metaChanged) {
			const lsArr = hasLs
				? [
					l0Q !== NO_LS ? args.l0 : null,
					l1Q !== NO_LS ? args.l1 : null,
					l2Q !== NO_LS ? args.l2 : null,
					l3Q !== NO_LS ? args.l3 : null
				]
				: null;
			const sArr = hasStyleArrays
				? [
					adjustSlotStyle(args.s0, args.c0),
					adjustSlotStyle(args.s1, args.c1),
					adjustSlotStyle(args.s2, args.c2),
					adjustSlotStyle(args.s3, args.c3)
				]
				: null;
			const styleMeta = (state.c0Css || state.c1Css || state.c2Css || state.c3Css || hasStyleArrays || hasLs)
				? { c: [state.c0Css, state.c1Css, state.c2Css, state.c3Css], s: sArr, l: lsArr }
				: null;
			R.renderRichText(inner, text, baseSlot, styleMeta);
			if (sArr) {
				let displaySlotMask = 0;
				for (let si = 0; si < 4; ++si) {
					if (sArr[si] && ((sArr[si][3] | 0) & 2) !== 0) {
						displaySlotMask |= (1 << si);
					}
				}
				if (displaySlotMask !== 0) {
					const children = inner.childNodes;
					for (let ci = 0; ci < children.length; ++ci) {
						const ch = children[ci];
						if (!ch || ch.nodeType !== 1 || !ch.classList) {
							continue;
						}
						for (let si = 0; si < 4; ++si) {
							if ((displaySlotMask & (1 << si)) !== 0 && ch.classList.contains("rui-c" + si)) {
								ch.classList.add("is-display");
								break;
							}
						}
					}
				}
			}
			state.text = text;
			state.baseSlot = baseSlot;
			state.l0Q = l0Q;
			state.l1Q = l1Q;
			state.l2Q = l2Q;
			state.l3Q = l3Q;
		}

		const alignCode = hAlign >= 0.75 ? 2 : (hAlign >= 0.25 ? 1 : 0);
		const isSingleLine = !!args.singleLine;
		const noWrap = !isSingleLine && !!args.noWrap;
		const fontPxQ = Math.round(fontPx * 100);
		const lineHQ = Math.round(lineH * 10000);
		const cjkLsQ = Math.round(cjkLs * 10000);
		const rStyleFlags = alignCode | (mono ? 4 : 0) | (isSingleLine ? 8 : 0) | (noWrap ? 16 : 0) | (display ? 32 : 0);
		// Ultralight/WebKit rounds font-size to whole pixels (15.51px renders as 16px, measured in-game), which
		// makes small RUI text up to ~3% too large/wide. Lay out at the integer size and scale the inner box by
		// fontPx / fsInt so glyph size, advances, letter-spacing and line pitch all land on the exact RUI size.
		const fsInt = Math.max(1, Math.round(fontPx));
		const fsK = fontPx / fsInt;
		if (state.rFontPxQ !== fontPxQ || state.rWeight !== weight || state.rBaseWeight !== baseWeight ||
			state.rLineHQ !== lineHQ || state.rCjkLsQ !== cjkLsQ || state.rStyleFlags !== rStyleFlags) {
			const alignCss = alignCode === 2 ? "right" : (alignCode === 1 ? "center" : "left");
			const justifyCss = alignCode === 2 ? "flex-end" : (alignCode === 1 ? "center" : "flex-start");
			node.style.fontSize = fsInt + "px";
			if (Math.abs(cjkLs) > 0.002) {
				node.style.setProperty("--rui-cjk-ls", cjkLs.toFixed(4) + "em");
			} else {
				node.style.removeProperty("--rui-cjk-ls");
			}
			node.style.fontWeight = String(baseWeight);
			node.style.fontVariationSettings = '"wght" ' + weight;
			node.style.lineHeight = lineH.toFixed(4);
			node.style.textAlign = alignCss;
			node.style.justifyContent = isSingleLine ? justifyCss : "";
			node.classList.toggle("is-mono", mono);
			node.classList.toggle("is-display", display);
			node.classList.toggle("is-single-line", isSingleLine);
			node.classList.toggle("is-nowrap", noWrap);
			state.rFontPxQ = fontPxQ;
			state.rWeight = weight;
			state.rBaseWeight = baseWeight;
			state.rLineHQ = lineHQ;
			state.rCjkLsQ = cjkLsQ;
			state.rStyleFlags = rStyleFlags;
		}

		const hasOutlineArg = Array.isArray(args.outlineColor) && args.outlineColor.length >= 4 &&
			typeof args.outlineW === "number" && args.outlineW > 0.01;
		const allowBlurShadow = !!window.__nscnRuiAllowBlurShadow;
		const hasFeatherArg = Array.isArray(args.featherColor) && args.featherColor.length >= 4 &&
			typeof args.featherW === "number" && args.featherW > 0.01;
		const featherEnabled = hasFeatherArg && !gpuShadow;
		const hasShadowBlurArg = typeof args.shadowBlur === "number";
		// Allow up to 16.0px (8.0px cap * 2.0x cockpit atlas supersampling).
		const shadowBlur = Math.max(0, Math.min(16.0, hasShadowBlurArg ? args.shadowBlur : 1.0));
		const hasShadowOff = Array.isArray(args.shadowOff) && args.shadowOff.length >= 2;
		const hasShadowArg = Array.isArray(args.shadowColor) && args.shadowColor.length >= 4 &&
			(hasShadowOff || (hasShadowBlurArg && shadowBlur > 0.25));
		const shadowEnabled = hasShadowArg && (!gpuShadow || allowBlurShadow);

		const outColP = hasOutlineArg ? packRgba(args.outlineColor) : -1;
		// Allow up to 12.0px (rui_text_policy.h 6.0px cap * 2.0x cockpit atlas supersampling).
		const outWQ = hasOutlineArg ? Math.round(Math.max(0.5, Math.min(12.0, args.outlineW)) * 100) : 0;
		const fColP = featherEnabled ? packRgba(args.featherColor) : -1;
		const fWQ = featherEnabled ? Math.round(Math.max(0.25, Math.min(12.0, args.featherW)) * 100) : 0;
		const shColP = shadowEnabled ? packRgba(args.shadowColor) : -1;
		const shOxQ = shadowEnabled && hasShadowOff ? Math.round(Number(args.shadowOff[0] || 0) * 100) : 0;
		const shOyQ = shadowEnabled && hasShadowOff ? Math.round(Number(args.shadowOff[1] || 0) * 100) : 0;
		const shBlurQ = shadowEnabled ? Math.round(shadowBlur * 100) : 0;
		const shFlags = (hasOutlineArg ? 1 : 0) | (shadowEnabled ? 2 : 0) |
			(hasShadowOff ? 4 : 0) | (allowBlurShadow ? 8 : 0) | (gpuShadow ? 16 : 0) | (featherEnabled ? 32 : 0);

		if (state.shFlags !== shFlags || state.outColP !== outColP || state.outWQ !== outWQ ||
			state.fColP !== fColP || state.fWQ !== fWQ ||
			state.shColP !== shColP || state.shOxQ !== shOxQ || state.shOyQ !== shOyQ || state.shBlurQ !== shBlurQ) {
			const shadowParts = [];
			if (hasOutlineArg) {
				const a = Math.max(0, Math.min(1, Number(args.outlineColor[3] || 0)));
				if (a > 0.01) {
					// True solid/semi-solid outline (only emitted when vanilla outer outline alpha > 0.05).
					const outlineCss = float4ToCssRgba(
						[args.outlineColor[0], args.outlineColor[1], args.outlineColor[2], Math.min(1, a * 0.90)],
						""
					);
					if (outlineCss) {
						const r = Math.max(0.5, Math.min(12.0, args.outlineW));
						if (IS_3D || r <= 2.5) {
							// 4-pass diagonal ring cuts WebKit glyph overdraw by 50-67% while covering both axes.
							pushShadowRing4Diag(shadowParts, r, outlineCss);
						} else {
							if (r > 3.5) {
								pushShadowRing4(shadowParts, r * 0.5, outlineCss);
							}
							pushShadowRing8(shadowParts, r, outlineCss);
						}
					}
				}
			}
			if (featherEnabled) {
				const fa = Math.max(0, Math.min(1, Number(args.featherColor[3] || 0)));
				if (fa > 0.01) {
					const fw = Math.max(0.25, Math.min(12.0, args.featherW));
					if (allowBlurShadow) {
						const fCss = float4ToCssRgba(args.featherColor, "");
						if (fCss) {
							shadowParts.push("0 0 " + fw.toFixed(2) + "px " + fCss);
						}
					} else {
						// The engine's outline fades from full colour at the glyph edge to nothing at `fw`.
						// Two stacked rings approximate that for 3D Cockpit/World RUI (2D uses D3D11 kRuiShadowPS).
						const fRgba = (alpha) => float4ToCssRgba(
							[args.featherColor[0], args.featherColor[1], args.featherColor[2], Math.min(1, alpha)],
							""
						);
						if (fw < 1.5) {
							pushShadowRing4(shadowParts, Math.max(0.5, fw * 0.6), fRgba(fa * 0.6));
						} else {
							// Both rings overlap next to the glyph and combine to 0.8 * fa there.
							const outer = fa * 0.4;
							pushShadowRing4(shadowParts, fw * 0.4, fRgba(1 - (1 - fa * 0.8) / (1 - outer)));
							pushShadowRing4Diag(shadowParts, fw, fRgba(outer));
						}
					}
				}
			}
			if (shadowEnabled) {
				const shadowAlpha = Math.max(0, Math.min(1, Number(args.shadowColor[3] || 0)));
				const shadowCss = float4ToCssRgba(args.shadowColor, "");
				if (shadowCss && shadowAlpha > 0.01) {
					const oxNum = hasShadowOff ? Number(args.shadowOff[0] || 0) : 0;
					const oyNum = hasShadowOff ? Number(args.shadowOff[1] || 0) : 0;
					const hasOffset = Math.abs(oxNum) > 0.01 || Math.abs(oyNum) > 0.01;
					if (hasOffset || shadowBlur > 0.25) {
						if (allowBlurShadow) {
							shadowParts.push(
								oxNum.toFixed(2) + "px " + oyNum.toFixed(2) + "px " + shadowBlur.toFixed(2) + "px " + shadowCss
							);
						} else if (!hasOffset && shadowBlur > 0.25) {
							// Subtle centered 8-way glow for 3D Cockpit/World RUI (zero scratch RTs / GPU flushes).
							const r = Math.min(2.5, Math.max(0.75, shadowBlur * 0.40));
							const haloCss = float4ToCssRgba(
								[args.shadowColor[0], args.shadowColor[1], args.shadowColor[2], Math.min(1, shadowAlpha * 0.35)],
								""
							);
							if (haloCss) {
								if (IS_3D) {
									pushShadowRing4(shadowParts, r, haloCss);
								} else {
									pushShadowRing8(shadowParts, r, haloCss);
								}
							}
						} else {
							// Zero-blur offset drop shadow (zero scratch RTs / GPU flushes).
							if (shadowBlur >= 1.5) {
								const coreCss = float4ToCssRgba(
									[args.shadowColor[0], args.shadowColor[1], args.shadowColor[2], shadowAlpha * 0.72],
									shadowCss
								);
								const softCss = float4ToCssRgba(
									[args.shadowColor[0], args.shadowColor[1], args.shadowColor[2], shadowAlpha * 0.35],
									""
								);
								const spread = Math.min(3.5, Math.max(0.75, shadowBlur * 0.38));
								const sx = Math.abs(oxNum) > 0.01 ? (oxNum > 0 ? spread : -spread) : 0;
								const sy = Math.abs(oyNum) > 0.01 ? (oyNum > 0 ? spread : -spread) : 0;
								shadowParts.push(oxNum.toFixed(2) + "px " + oyNum.toFixed(2) + "px 0 " + coreCss);
								if (softCss) {
									shadowParts.push((oxNum + sx).toFixed(2) + "px " + (oyNum + sy).toFixed(2) + "px 0 " + softCss);
								}
							} else {
								shadowParts.push(oxNum.toFixed(2) + "px " + oyNum.toFixed(2) + "px 0 " + shadowCss);
							}
						}
					}
				}
			}
			node.style.textShadow = shadowParts.length > 0 ? shadowParts.join(", ") : "none";
			state.hasCssShadow = shadowParts.length > 0;
			state.shFlags = shFlags;
			state.outColP = outColP;
			state.outWQ = outWQ;
			state.fColP = fColP;
			state.fWQ = fWQ;
			state.shColP = shColP;
			state.shOxQ = shOxQ;
			state.shOyQ = shOyQ;
			state.shBlurQ = shBlurQ;
		}

		const kx = scaleX * fsK;
		const sxActive = Math.abs(kx - 1.0) > 0.0005 || Math.abs(fsK - 1.0) > 0.0005;
		const kxQ = sxActive ? Math.round(kx * 100000) : 100000;
		const fsKQ = sxActive ? Math.round(fsK * 100000) : 100000;
		const sxFlags = sxActive ? (1 | (alignCode << 1) | (isSingleLine ? 8 : 0)) : 0;
		if (state.sxFlags !== sxFlags || state.kxQ !== kxQ || state.fsKQ !== fsKQ) {
			if (sxActive) {
				const alignCss = alignCode === 2 ? "right" : (alignCode === 1 ? "center" : "left");
				// Multi-line inner spans [0, W/kx] as a block box, so scaling around "left top" maps [0, W/kx]
				// back onto [0, W] with zero rightward shift for left, center, and right alignments.
				inner.style.transformOrigin = isSingleLine ? (alignCss + " top") : "left top";
				inner.style.transform = "scale(" + kx.toFixed(5) + "," + fsK.toFixed(5) + ")";
				inner.style.width = isSingleLine ? "" : ((100 / kx).toFixed(3) + "%");
			} else {
				inner.style.transform = "";
				inner.style.transformOrigin = "";
				inner.style.width = "";
			}
			state.sxFlags = sxFlags;
			state.kxQ = kxQ;
			state.fsKQ = fsKQ;
		}

		const plainText = !state.hasCssShadow && !hasFeatherArg && !hasShadowArg;
		const thickenDark = plainText && isDarkText(args.color);
		if (state.thickenDark !== thickenDark) {
			node.classList.toggle("is-dark", thickenDark);
			state.thickenDark = thickenDark;
		}

		const colorP = packRgba(args.color);
		if (state.colorP !== colorP) {
			node.style.color = float4ToCssRgba(args.color, "rgba(255,255,255,1)");
			state.colorP = colorP;
		}

		const hasMat = mat !== null;
		const m0Q = hasMat ? Math.round(mat[0] * 10000) : 0;
		const m1Q = hasMat ? Math.round(mat[1] * 10000) : 0;
		const m2Q = hasMat ? Math.round(mat[2] * 10000) : 0;
		const m3Q = hasMat ? Math.round(mat[3] * 10000) : 0;
		if (state.hasMat !== hasMat || (hasMat && (state.m0Q !== m0Q || state.m1Q !== m1Q || state.m2Q !== m2Q || state.m3Q !== m3Q))) {
			node.style.transform = hasMat
				? ("matrix(" + mat[0].toFixed(4) + "," + mat[1].toFixed(4) + "," + mat[2].toFixed(4) + "," + mat[3].toFixed(4) + ",0,0)")
				: "";
			state.hasMat = hasMat;
			state.m0Q = m0Q;
			state.m1Q = m1Q;
			state.m2Q = m2Q;
			state.m3Q = m3Q;
		}

		applyClip(el, inst, state, null, args.vis);
		applyDim(el, state, args.dim);
	});
})();
