// Node tests for rui_engine.js and templates/core_ui.js using a minimal DOM stub.
// Run with: node --test Northstar.Client/ultralight/rui/rui_web.test.mjs

import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ENGINE_SRC = fs.readFileSync(path.join(__dirname, "rui_engine.js"), "utf8");
const CORE_UI_SRC = fs.readFileSync(path.join(__dirname, "templates", "core_ui.js"), "utf8");

function makeStubStyle() {
	const props = new Map();
	const backing = {};
	return new Proxy(backing, {
		get(target, prop) {
			if (prop === "setProperty") {
				return (k, v) => props.set(k, String(v));
			}
			if (prop === "removeProperty") {
				return (k) => props.delete(k);
			}
			if (prop === "getPropertyValue") {
				return (k) => props.get(k) || "";
			}
			return target[prop] || "";
		},
		set(target, prop, value) {
			target[prop] = String(value);
			return true;
		}
	});
}

function makeStubElement(tagName, measureFn) {
	const classes = new Set();
	const el = {
		tagName: tagName.toUpperCase(),
		nodeType: 1,
		parentNode: null,
		childNodes: [],
		dataset: {},
		style: makeStubStyle(),
		src: "",
		draggable: true,
		get className() {
			return Array.from(classes).join(" ");
		},
		set className(val) {
			classes.clear();
			for (const tok of String(val || "").split(/\s+/).filter(Boolean)) {
				classes.add(tok);
			}
		},
		classList: {
			add(c) { classes.add(c); },
			remove(c) { classes.delete(c); },
			contains(c) { return classes.has(c); },
			toggle(c, force) {
				if (force === undefined) {
					if (classes.has(c)) { classes.delete(c); return false; }
					classes.add(c); return true;
				}
				if (force) classes.add(c); else classes.delete(c);
				return !!force;
			}
		},
		get textContent() {
			return el.childNodes.map((c) => c.textContent).join("");
		},
		set textContent(val) {
			el.childNodes = [];
			const s = String(val);
			if (s.length > 0) {
				el.appendChild({ nodeType: 3, textContent: s, parentNode: null });
			}
		},
		appendChild(child) {
			child.parentNode = el;
			el.childNodes.push(child);
			return child;
		},
		removeChild(child) {
			const idx = el.childNodes.indexOf(child);
			if (idx !== -1) {
				el.childNodes.splice(idx, 1);
				child.parentNode = null;
			}
			return child;
		},
		getBoundingClientRect() {
			const w = measureFn ? measureFn(el) : el.textContent.length * 10;
			return { width: w, height: 16 };
		}
	};
	// Guard: neither rui_engine.js nor core_ui.js may ever touch innerHTML.
	Object.defineProperty(el, "innerHTML", {
		get() { throw new Error("innerHTML access forbidden"); },
		set() { throw new Error("innerHTML assignment forbidden"); }
	});
	return el;
}

function createRuiEnv(measureFn, search) {
	const stage = makeStubElement("div", measureFn);
	const body = makeStubElement("body", measureFn);
	const head = makeStubElement("head", measureFn);
	body.appendChild(stage);

	const document = {
		head,
		body,
		getElementById(id) {
			return id === "rui-stage" ? stage : null;
		},
		createElement(tag) {
			return makeStubElement(tag, measureFn);
		},
		createTextNode(text) {
			return { nodeType: 3, textContent: String(text), parentNode: null };
		}
	};

	const window = {
		document,
		console,
		location: { search: search || "" },
		nscnRui: {
			claims: [],
			claimAsset(key, args, req, skip) {
				this.claims.push({ key, args, req, skip });
			}
		}
	};
	window.window = window;

	const ctx = vm.createContext(window);
	vm.runInContext(ENGINE_SRC, ctx, { filename: "rui_engine.js" });
	vm.runInContext(CORE_UI_SRC, ctx, { filename: "core_ui.js" });
	return { window, document, stage };
}

test("appendPlainText wraps CJK runs and centered fullwidth punctuation", () => {
	const { window, document } = createRuiEnv();
	const box = document.createElement("div");
	window.NscnRui.appendPlainText(box, "AB\u4E2D\uFF1A\u6587CD");

	assert.equal(box.childNodes.length, 3);
	assert.equal(box.childNodes[0].nodeType, 3);
	assert.equal(box.childNodes[0].textContent, "AB");

	const cjkSpan = box.childNodes[1];
	assert.equal(cjkSpan.className, "rui-cjk");
	assert.equal(cjkSpan.childNodes.length, 3);
	assert.equal(cjkSpan.childNodes[0].textContent, "\u4E2D");
	assert.equal(cjkSpan.childNodes[1].className, "rui-cjk-cpunct");
	assert.equal(cjkSpan.childNodes[1].textContent, "\uFF1A");
	assert.equal(cjkSpan.childNodes[2].textContent, "\u6587");

	assert.equal(box.childNodes[2].nodeType, 3);
	assert.equal(box.childNodes[2].textContent, "CD");
});

test("renderRichText handles style tags, trusted tokens and rejects untrusted image URLs", () => {
	const { window, document } = createRuiEnv();
	const box = document.createElement("div");
	const raw =
		"`1\u8B8A\u66F4`0 \uE000key:Left Shift\uE001 " +
		"\uE000mouse:2\uE001 " +
		"\uE000img:file:///tf2tex/uimg_s_icon.imgsrc\uE001 " +
		"\uE000img:https://evil.example/x.png\uE001";
	const meta = {
		c: ["rgba(230,230,230,1.000)", "", "", ""],
		s: [[0.8, 1.25, 350, 1], null, null, null],
		l: [-0.0144, null, null, null]
	};

	window.NscnRui.renderRichText(box, raw, 1, meta);

	// First segment is baseSlot 1 (plain on container), second segment is slot 0 (styled span.rui-c0).
	assert.equal(box.childNodes[0].className, "rui-cjk");
	assert.equal(box.childNodes[0].textContent, "\u8B8A\u66F4");

	const slot0 = box.childNodes[1];
	assert.equal(slot0.classList.contains("rui-c0"), true);
	assert.equal(slot0.classList.contains("is-mono"), true);
	assert.equal(slot0.style.color, "rgba(230,230,230,1.000)");
	assert.equal(slot0.style.fontSize, "0.8000em");
	assert.equal(slot0.style.transform, "scaleX(1.250)");
	assert.equal(slot0.style.getPropertyValue("--rui-cjk-ls"), "-0.0144em");

	const keycap = slot0.childNodes.find((n) => n.className === "rui-keycap");
	assert.ok(keycap);
	assert.equal(keycap.textContent, "Left Shift");

	const mouse = slot0.childNodes.find((n) => n.className === "rui-mouse-icon is-btn-2");
	assert.ok(mouse);
	assert.equal(mouse.childNodes.length, 3);

	const imgs = slot0.childNodes.filter((n) => n.tagName === "IMG");
	assert.equal(imgs.length, 1);
	assert.equal(imgs[0].src, "file:///tf2tex/uimg_s_icon.imgsrc");
});

test("golden C++ frame JSON renders __rui_text and __vgui_text and prunes on empty frame", () => {
	// Exact golden "menu" frame from primedll/tests/rui_frame_golden.inc
	const menuGoldenJson =
		'{"w":1920,"h":1080,"items":[{"id":"v_00000000_0","asset":"__vgui_text","x":-3.0,' +
		'"y":2.0,"w":1.0,"h":1.0,"z":1,"args":{"text":"OK","fontPx":4.0,"weight":290,' +
		'"color":[0.0,0.0,0.0,1.0]}},{"id":"t_1a2b3c4d5e6f_7","asset":"__rui_text","x":412.3,' +
		'"y":96.10000000000001,"w":380.0,"h":28.0,"z":12,"args":{"text":"`1\u8B8A\u66F4`0 \\"Loadout\\"\\n' +
		'\uE000key:Left Shift\uE001 \\\\ \uE000img:file:///tf2tex/uimg_s_rui_hud_x.imgsrc\uE001",' +
		'"fontPx":15.512999534606934,"weight":410,"hAlign":0.5,"color":[1.0,0.7353000044822693,' +
		'0.21220000088214874,0.8500000238418579],"baseSlot":1,"singleLine":true,"lineH":1.440600037574768,' +
		'"scaleX":0.8730999827384949,"cjkLs":0.06722690165042877,"l0":-0.01440580002963543,' +
		'"c0":[0.8999999761581421,0.8999999761581421,0.8999999761581421,1.0],"s0":[0.800000011920929,' +
		'1.25,350.0,1.0],"outlineColor":[0.0,0.0,0.0,0.6000000238418579],"outlineW":1.5,"shadowColor":' +
		'[0.0,0.0,0.0,0.5],"shadowOff":[1.25,-2.0],"shadowBlur":2.5,"mono":true,"mat":[0.9962000250816345,' +
		'-0.08720000088214874,0.08720000088214874,0.9962000250816345]}},{"id":"v_0badf00d_3","asset":' +
		'"__vgui_text","x":640.0,"y":300.0,"w":123.0,"h":18.0,"z":13,"args":{"text":"110 \u8996\u8A0A|\\t",' +
		'"fontPx":15.300000190734863,"cjkPx":13.0,"latPx":266.0,"weight":390,"italic":true,"shadow":true,' +
		'"outline":true,"color":[1.0,0.501960813999176,0.0,0.7843137383460999],"clip":[600.0,290.0,700.0,330.0]}}]}';

	// Force post-layout fit overflow on the second VGUI label (clipAvailW = 700 - 640 - 2 = 58px).
	const { window, stage } = createRuiEnv((el) => (el.className === "rui-vgui-text-inner" ? 95 : 20));
	window.__nscnRuiUpdateJson(menuGoldenJson);

	assert.equal(stage.childNodes.length, 3);

	// 1. Minimal dark VGUI text gets darkTextWeight boost (+120 -> 410, CJK only) and the Latin thickening class.
	const vguiMinNode = stage.childNodes[0].childNodes[0];
	assert.equal(vguiMinNode.style.fontWeight, "290");
	assert.equal(vguiMinNode.style.fontVariationSettings, '"wght" 410');
	assert.equal(vguiMinNode.classList.contains("is-dark"), true);
	assert.equal(vguiMinNode.style.color, "rgba(0,0,0,1.000)");

	// 2. Full __rui_text item: integer font-size + fsK/scaleX transform + affine matrix + outline+shadow.
	const ruiInst = stage.childNodes[1];
	assert.equal(ruiInst.dataset.asset, "__rui_text");
	assert.equal(ruiInst.style.zIndex, "12");
	const ruiNode = ruiInst.childNodes[0];
	const ruiInner = ruiNode.childNodes[0];
	assert.equal(ruiNode.style.fontSize, "16px");
	assert.equal(ruiNode.style.fontWeight, "410");
	assert.equal(ruiNode.style.textAlign, "center");
	assert.equal(ruiNode.classList.contains("is-mono"), true);
	assert.equal(ruiNode.classList.contains("is-single-line"), true);
	assert.equal(ruiNode.style.transform, "matrix(0.9962,-0.0872,0.0872,0.9962,0,0)");
	// 4-way diagonal zero-blur solid outline for thin outlines (<= 2.5px) with vanilla-balanced alpha (0.6 * 0.90 = 0.540).
	assert.match(ruiNode.style.textShadow, /1\.06px 1\.06px 0 rgba\(0,0,0,0\.540\)/);
	assert.match(ruiNode.style.textShadow, /-1\.06px -1\.06px 0 rgba\(0,0,0,0\.540\)/);
	assert.equal(ruiNode.style.textShadow.includes("1.50px 0 0"), false);
	// Zero-blur proportional soft-step drop shadow by default (avoids Ultralight per-node blur RT + D3D11 Flush).
	assert.match(ruiNode.style.textShadow, /1\.25px -2\.00px 0 rgba\(0,0,0,0\.360\)/);
	assert.match(ruiNode.style.textShadow, /2\.20px -2\.95px 0 rgba\(0,0,0,0\.175\)/);
	assert.match(ruiInner.style.transform, /^scale\(/);
	assert.equal(ruiInner.style.transformOrigin, "center top");

	// 3. Full __vgui_text item: clipPath + zero-blur outline + post-layout letterSpacing + scaleX floor >= 0.70.
	const vguiFullInst = stage.childNodes[2];
	assert.match(vguiFullInst.style.clipPath, /^inset\(/);
	const vguiFullNode = vguiFullInst.childNodes[0];
	const vguiFullInner = vguiFullNode.childNodes[0];
	assert.equal(vguiFullNode.style.fontStyle, "italic");
	assert.match(vguiFullNode.style.textShadow, /^1px 0 0 rgba\(/);
	assert.equal(vguiFullNode.style.textShadow.includes("2px"), false);
	assert.match(vguiFullInner.style.letterSpacing, /^-\d+\.\d{2}px$/);
	assert.match(vguiFullInner.style.transform, /^scaleX\(0\.7000\)$/);

	// 4. Empty golden frame prunes all DOM nodes cleanly.
	window.__nscnRuiUpdateJson('{"w":1920,"h":1080,"items":[]}');
	assert.equal(stage.childNodes.length, 0);
});

test("gpuShadow frame flag delegates drop shadows to D3D11 while preserving crisp outlines", () => {
	const { window, stage } = createRuiEnv();
	const frameJson = JSON.stringify({
		w: 1920,
		h: 1080,
		gpuShadow: true,
		items: [
			{
				id: "r1",
				asset: "__rui_text",
				x: 100,
				y: 100,
				w: 200,
				h: 32,
				z: 1,
				args: {
					text: "GLOW",
					fontPx: 20,
					weight: 400,
					color: [1, 1, 1, 1],
					outlineColor: [0, 0, 0, 0.8],
					outlineW: 1.0,
					shadowColor: [0.2, 0.8, 1.0, 0.7],
					shadowOff: [0, 2],
					shadowBlur: 4.0
				}
			},
			{
				id: "v1",
				asset: "__vgui_text",
				x: 100,
				y: 160,
				w: 200,
				h: 20,
				z: 2,
				args: { text: "SHADOW", fontPx: 14, weight: 400, color: [1, 1, 1, 1], shadow: true }
			}
		]
	});
	window.__nscnRuiUpdateJson(frameJson);
	const ruiNode = stage.childNodes[0].childNodes[0];
	const vguiNode = stage.childNodes[1].childNodes[0];
	// Outline kept (4-pass diagonal ring at 1.0 * 0.7071 = 0.71px), drop shadow omitted because D3D11 shader draws it.
	assert.match(ruiNode.style.textShadow, /0\.71px 0\.71px 0 rgba\(0,0,0,/);
	assert.equal(ruiNode.style.textShadow.split(", ").length, 4);
	assert.equal(ruiNode.style.textShadow.includes("204"), false);
	assert.equal(vguiNode.style.textShadow, "none");
});

test("VGUI drop-shadow labels get a crisp offset shadow, and only plain dark text is thickened", () => {
	const { window, stage } = createRuiEnv();
	const item = (id, args) => ({ id, asset: "__vgui_text", x: 100, y: 100, w: 200, h: 20, z: 1,
		args: Object.assign({ text: "NAME", fontPx: 14, weight: 350 }, args) });
	window.__nscnRuiUpdateJson(JSON.stringify({ w: 1920, h: 1080, items: [
		item("hard", { color: [1, 1, 1, 1], shadow: true, shadowHard: true }),
		item("glow", { color: [1, 1, 1, 1], shadow: true }),
		item("dark", { color: [0, 0, 0, 1] }),
		item("darkShadow", { color: [0, 0, 0, 1], shadow: true })
	] }));
	const [hard, glow, dark, darkShadow] = stage.childNodes.map((n) => n.childNodes[0]);
	assert.match(hard.style.textShadow, /^1px 1px 0 /);
	assert.match(glow.style.textShadow, /^0 1px 0 /);
	assert.equal(hard.classList.contains("is-dark"), false);
	assert.equal(dark.classList.contains("is-dark"), true);
	assert.equal(dark.style.fontWeight, "350");
	assert.equal(dark.style.fontVariationSettings, '"wght" 470');
	assert.equal(darkShadow.classList.contains("is-dark"), false);
});

test("multi-line scaleX anchors left top, thick outlines add inner ring, and centered 3D halo renders rings", () => {
	const { window, stage } = createRuiEnv();
	const frameJson = JSON.stringify({
		w: 1920,
		h: 1080,
		items: [
			{
				id: "ml_center",
				asset: "__rui_text",
				x: 200,
				y: 120,
				w: 400,
				h: 64,
				z: 1,
				args: {
					text: "BOOST READY\nPRESS V",
					fontPx: 20,
					weight: 400,
					hAlign: 0.5,
					singleLine: false,
					scaleX: 0.8,
					color: [1, 1, 1, 1]
				}
			},
			{
				id: "announce_halo",
				asset: "__rui_text",
				x: 400,
				y: 260,
				w: 600,
				h: 80,
				z: 2,
				args: {
					text: "TITAN READY",
					fontPx: 44,
					weight: 700,
					hAlign: 0.5,
					singleLine: true,
					color: [1, 1, 1, 1],
					outlineColor: [0, 0, 0, 1.0],
					outlineW: 4.0,
					shadowColor: [0.2, 0.8, 1.0, 0.9],
					shadowOff: [0, 0],
					shadowBlur: 6.0
				}
			}
		]
	});
	window.__nscnRuiUpdateJson(frameJson);

	// 1. Multi-line centered text with scaleX < 1 must scale from left top so [0, W/kx] maps onto [0, W].
	const mlNode = stage.childNodes[0].childNodes[0];
	const mlInner = mlNode.childNodes[0];
	assert.equal(mlNode.classList.contains("is-single-line"), false);
	assert.equal(mlInner.style.transformOrigin, "left top");
	assert.equal(mlInner.style.width, "125.000%");

	// 2. Announcement gets 8-way 4.00px solid outline + inner 2.00px fill ring + single subtle 8-way centered glow (0px blur).
	const annNode = stage.childNodes[1].childNodes[0];
	assert.match(annNode.style.textShadow, /4\.00px 0 0 rgba\(0,0,0,0\.900\)/);
	assert.match(annNode.style.textShadow, /2\.83px 2\.83px 0 rgba\(0,0,0,0\.900\)/);
	assert.match(annNode.style.textShadow, /2\.00px 0 0 rgba\(0,0,0,0\.900\)/);
	assert.match(annNode.style.textShadow, /2\.40px 0 0 rgba\(51,204,255,0\.315\)/);
	assert.equal(annNode.style.textShadow.includes("5.10px"), false);
});

test("featherColor/featherW skipped under gpuShadow=true and rendered subtly under gpuShadow=false", () => {
	const { window, stage } = createRuiEnv();
	const makeFrame = (gpuShadow, featherW) => JSON.stringify({
		w: 1920,
		h: 1080,
		gpuShadow,
		items: [
			{
				id: "f1",
				asset: "__rui_text",
				x: 100,
				y: 100,
				w: 220,
				h: 32,
				z: 1,
				args: {
					text: "KILLFEED",
					fontPx: 20,
					weight: 400,
					color: [1, 1, 1, 1],
					featherColor: [0, 0, 0, 0.8],
					featherW
				}
			}
		]
	});

	// 1. 2D RUI (gpuShadow=true): feather is rendered by D3D11 kRuiShadowPS, so CSS textShadow stays "none".
	window.__nscnRuiUpdateJson(makeFrame(true, 3.0));
	const node = stage.childNodes[0].childNodes[0];
	assert.equal(node.style.textShadow, "none");

	// 2. 3D Cockpit/World (gpuShadow=false): two rings, strong next to the glyph and weak at the outline's edge.
	window.__nscnRuiUpdateJson(makeFrame(false, 3.0));
	const parts = node.style.textShadow.split(", ");
	assert.equal(parts.length, 8);
	assert.match(node.style.textShadow, /1\.20px 0 0 rgba\(0,0,0,0\.471\)/);
	assert.match(node.style.textShadow, /2\.12px 2\.12px 0 rgba\(0,0,0,0\.320\)/);

	// 3. Updating featherW invalidates the dirty-check cache; thin outlines use one ring.
	window.__nscnRuiUpdateJson(makeFrame(false, 1.0));
	assert.equal(node.style.textShadow.split(", ").length, 4);
	assert.match(node.style.textShadow, /0\.60px 0 0 rgba\(0,0,0,0\.480\)/);

	// 4. With allowBlurShadow enabled on !gpuShadow, emits single native blurred shadow.
	window.__nscnRuiAllowBlurShadow = true;
	window.__nscnRuiUpdateJson(makeFrame(false, 3.0));
	assert.equal(node.style.textShadow, "0 0 3.00px rgba(0,0,0,0.800)");
});

test("noWrap flag toggles is-nowrap on unwrapped multi-line text without single-line flex mode", () => {
	const { window, stage } = createRuiEnv();
	const makeFrame = (noWrap) => JSON.stringify({
		w: 1920,
		h: 1080,
		items: [
			{
				id: "ann_sub",
				asset: "__rui_text",
				x: 800,
				y: 300,
				w: 166,
				h: 60,
				z: 1,
				args: {
					text: "擊殺敵方泰坦。\n無彈射",
					fontPx: 23.3,
					weight: 400,
					hAlign: 0.0,
					noWrap,
					color: [1, 1, 1, 1]
				}
			}
		]
	});

	window.__nscnRuiUpdateJson(makeFrame(true));
	const node = stage.childNodes[0].childNodes[0];
	const inner = node.childNodes[0];
	assert.equal(node.classList.contains("is-single-line"), false);
	assert.equal(node.classList.contains("is-nowrap"), true);
	assert.equal(inner.style.transformOrigin, "left top");

	window.__nscnRuiUpdateJson(makeFrame(false));
	assert.equal(node.classList.contains("is-nowrap"), false);
});

test("display and mono font classes stay distinct on top-level and inline styled slots", () => {
	const { window, stage } = createRuiEnv();
	const makeFrame = (args) => JSON.stringify({
		w: 1920,
		h: 1080,
		items: [
			{
				id: "font_split",
				asset: "__rui_text",
				x: 40,
				y: 20,
				w: 400,
				h: 24,
				z: 1,
				args
			}
		]
	});

	// 1. Monospace console text (Arame/Mono) gets is-mono only (never is-display).
	window.__nscnRuiUpdateJson(makeFrame({
		text: "NSCN Client v2.0  \u6D4B\u8BD5",
		fontPx: 16.66,
		weight: 350,
		hAlign: 0.0,
		mono: true,
		color: [0.9, 0.9, 0.9, 0.6]
	}));
	const node = stage.childNodes[0].childNodes[0];
	assert.equal(node.classList.contains("is-mono"), true);
	assert.equal(node.classList.contains("is-display"), false);

	// 2. Titanfall display text gets is-display only (never is-mono), and inline s1 bitmask flags work cleanly.
	window.__nscnRuiUpdateJson(makeFrame({
		text: "`0TITANFALL `1\u673A\u7532 `2HUD",
		fontPx: 32,
		weight: 420,
		hAlign: 0.0,
		display: true,
		baseSlot: 0,
		color: [1, 1, 1, 1],
		c1: [0.5, 0.8, 1.0, 1.0],
		s1: [1.0, 1.0, 350, 1],
		c2: [1.0, 0.7, 0.2, 1.0],
		s2: [1.0, 1.0, 420, 2]
	}));
	assert.equal(node.classList.contains("is-mono"), false);
	assert.equal(node.classList.contains("is-display"), true);
	const inner = node.childNodes[0];
	const span1 = inner.childNodes.find((n) => n.nodeType === 1 && n.classList.contains("rui-c1"));
	const span2 = inner.childNodes.find((n) => n.nodeType === 1 && n.classList.contains("rui-c2"));
	assert.ok(span1);
	assert.ok(span2);
	assert.equal(span1.classList.contains("is-mono"), true);
	assert.equal(span1.classList.contains("is-display"), false);
	assert.equal(span2.classList.contains("is-mono"), false);
	assert.equal(span2.classList.contains("is-display"), true);

	// 3. Clearing display updates dirty-check flags and removes is-display.
	window.__nscnRuiUpdateJson(makeFrame({
		text: "PLAIN",
		fontPx: 16,
		weight: 350,
		hAlign: 0.0,
		color: [1, 1, 1, 1]
	}));
	assert.equal(node.classList.contains("is-mono"), false);
	assert.equal(node.classList.contains("is-display"), false);
});

test("3D mode (?3d=1) caps outlines and centered halos to 4 passes even for thick outlines", () => {
	const { window, stage } = createRuiEnv(null, "?3d=1");
	window.__nscnRuiUpdateJson(JSON.stringify({
		w: 2560,
		h: 1440,
		items: [
			{
				id: "c3d",
				asset: "__rui_text",
				x: 100,
				y: 100,
				w: 400,
				h: 64,
				z: 1,
				args: {
					text: "TITAN",
					fontPx: 40,
					weight: 700,
					color: [1, 1, 1, 1],
					outlineColor: [0, 0, 0, 1.0],
					outlineW: 4.0,
					shadowColor: [0.2, 0.8, 1.0, 0.9],
					shadowOff: [0, 0],
					shadowBlur: 6.0
				}
			}
		]
	}));
	const node = stage.childNodes[0].childNodes[0];
	const parts = node.style.textShadow.split(", ");
	// 4 diagonal outline passes + 4 cardinal halo passes = 8 total (down from 12 + 8 = 20 in 2D).
	assert.equal(parts.length, 8);
	assert.match(node.style.textShadow, /2\.83px 2\.83px 0 rgba\(0,0,0,0\.900\)/);
	assert.equal(node.style.textShadow.includes("4.00px 0 0"), false);
	assert.match(node.style.textShadow, /2\.40px 0 0 rgba\(51,204,255,0\.315\)/);
});

test("text partly covered by a dialog is cut at its edge and restored when the dialog closes", () => {
	const { window, stage } = createRuiEnv(() => 20);
	const push = (vis) => window.__nscnRuiUpdateJson(JSON.stringify({ w: 1920, h: 1080, items: [
		{ id: "r1", asset: "__rui_text", x: 100, y: 272, w: 100, h: 40, z: 1,
			args: { text: "A", fontPx: 30, weight: 400, hAlign: 0, color: [1, 1, 1, 1], ...(vis ? { vis } : {}) } },
		{ id: "v1", asset: "__vgui_text", x: 100, y: 580, w: 100, h: 40, z: 2,
			args: { text: "B", fontPx: 20, weight: 400, color: [1, 1, 1, 1], clip: [100, 580, 180, 620],
				...(vis ? { vis: [-1920, 600, 3840, 2160] } : {}) } }
	] }));
	push([-1920, -1080, 3840, 300]);
	const [rui, vgui] = stage.childNodes;
	// Bottom 12 px hidden; the other sides stay open for overflowing glyphs.
	assert.equal(rui.style.clipPath, "inset(-1352.0px -3640.0px 12.0px -2020.0px)");
	// The panel clip still applies on the right, the dialog on top.
	assert.equal(vgui.style.clipPath, "inset(20.0px 20.0px 0.0px 0.0px)");
	push(null);
	assert.equal(rui.style.clipPath, "none");
	assert.equal(vgui.style.clipPath, "inset(0.0px 20.0px 0.0px 0.0px)");
});

test("text behind the scoreboard's gradient is dimmed and restored when it closes", () => {
	const { window, stage } = createRuiEnv(() => 20);
	const push = (dim) => window.__nscnRuiUpdateJson(JSON.stringify({ w: 1920, h: 1080, items: [
		{ id: "r1", asset: "__rui_text", x: 1700, y: 90, w: 180, h: 30, z: 1,
			args: { text: "A", fontPx: 20, weight: 400, hAlign: 1, color: [1, 1, 1, 1], ...dim } },
		{ id: "v1", asset: "__vgui_text", x: 1700, y: 130, w: 180, h: 30, z: 2,
			args: { text: "B", fontPx: 20, weight: 400, color: [1, 1, 1, 1], ...dim } }
	] }));
	push({ dim: 0.333 });
	const [rui, vgui] = stage.childNodes;
	assert.equal(rui.style.filter, "brightness(0.33)");
	assert.equal(vgui.style.filter, "brightness(0.33)");
	push({});
	assert.equal(rui.style.filter, "none");
	assert.equal(vgui.style.filter, "none");
});

test("inline pictures keep the transparent margins their atlas trimmed off", () => {
	const { window, document } = createRuiEnv();
	const box = document.createElement("div");
	const icon = "\uE000img:file:///tf2tex/uimg_s_mouse.imgsrc";
	window.NscnRui.renderRichText(box, icon + "|1.000,0.300,0.150,0.200,0.250\uE001" + icon + "\uE001" + icon + "|bad\uE001", 0, null);
	const [trimmed, plain, bad] = box.childNodes;
	assert.equal(trimmed.src, "file:///tf2tex/uimg_s_mouse.imgsrc");
	assert.equal(trimmed.style.height, "0.696em");
	assert.equal(trimmed.style.verticalAlign, "0.110em");
	assert.equal(trimmed.style.marginLeft, "0.348em");
	assert.equal(trimmed.style.marginRight, "0.232em");
	assert.ok(!plain.style.height);
	assert.ok(!bad.style.height);
});

test("inline img: rejects negative, huge, or overflowing inset/aspect metrics", () => {
	const { window, document } = createRuiEnv();
	const box = document.createElement("div");
	const icon = "\uE000img:file:///tf2tex/uimg_s_mouse.imgsrc";
	const raw =
		icon + "|1.0,-0.5,0.1,0.1,0.1\uE001" +       // negative left inset
		icon + "|1.0,0.1,-999,0.1,0.1\uE001" +       // negative top inset (huge height DoS)
		icon + "|100,0.2,0.1,0.2,0.1\uE001" +        // huge aspect > 16
		icon + "|0,0.2,0.1,0.2,0.1\uE001" +          // non-positive aspect
		icon + "|1.0,0.5,0.1,0.5,0.1\uE001" +        // horizontal insets sum >= 0.95
		icon + "|1.0,0.1,0.5,0.1,0.5\uE001" +        // vertical insets sum >= 0.95
		icon + "|1.0,Infinity,0.1,0.1,0.1\uE001";    // non-finite inset
	window.NscnRui.renderRichText(box, raw, 0, null);
	assert.equal(box.childNodes.length, 7);
	for (const img of box.childNodes) {
		assert.equal(img.tagName, "IMG");
		assert.equal(img.style.height, "");
		assert.equal(img.style.marginLeft, "");
		assert.equal(img.style.marginRight, "");
	}
});

test("mouse: tokens whitelist only buttons 1, 2, 3 and drop unknown or crafted payloads", () => {
	const { window, document } = createRuiEnv();
	const box = document.createElement("div");
	const raw =
		"\uE000mouse:1\uE001" +
		"\uE000mouse:2\uE001" +
		"\uE000mouse:3\uE001" +
		"\uE000mouse:4\uE001" +
		"\uE000mouse:\uE001" +
		"\uE000mouse:1 is-spoofed\uE001" +
		"\uE000mouse:abc\uE001";
	window.NscnRui.renderRichText(box, raw, 0, null);
	assert.equal(box.childNodes.length, 3);
	assert.equal(box.childNodes[0].className, "rui-mouse-icon is-btn-1");
	assert.equal(box.childNodes[1].className, "rui-mouse-icon is-btn-2");
	assert.equal(box.childNodes[2].className, "rui-mouse-icon is-btn-3");
});

test("core_ui.js updates fontWeight when baseWeight changes with identical dark-adjusted weight, and updates .is-dark under gpuShadow", () => {
	const { window, stage } = createRuiEnv();
	const push = (frame) => window.__nscnRuiUpdateJson(JSON.stringify(frame));

	// 1. __rui_text: baseWeight 365 + dark (+85 = 450) -> baseWeight 450 + light (450): computed weight is 450 in both frames,
	//    so fontWeight MUST still update from "365" to "450".
	push({
		w: 1920,
		h: 1080,
		gpuShadow: true,
		items: [
			{
				id: "w_rui",
				asset: "__rui_text",
				x: 10,
				y: 10,
				w: 200,
				h: 30,
				z: 1,
				args: { text: "BTN", fontPx: 20, weight: 365, color: [0, 0, 0, 1] }
			},
			{
				id: "w_vgui",
				asset: "__vgui_text",
				x: 10,
				y: 50,
				w: 200,
				h: 20,
				z: 2,
				args: { text: "LBL", fontPx: 14, weight: 350, shadow: true, color: [0, 0, 0, 1] }
			}
		]
	});
	const ruiNode = stage.childNodes[0].childNodes[0];
	const vguiNode = stage.childNodes[1].childNodes[0];
	assert.equal(ruiNode.style.fontWeight, "365");
	assert.equal(ruiNode.style.fontVariationSettings, '"wght" 450');
	assert.equal(ruiNode.classList.contains("is-dark"), true);
	assert.equal(vguiNode.style.fontWeight, "350");
	assert.equal(vguiNode.style.fontVariationSettings, '"wght" 470');

	// Transition both to light text whose baseWeight equals the previous boosted weight (450 and 470).
	push({
		w: 1920,
		h: 1080,
		gpuShadow: true,
		items: [
			{
				id: "w_rui",
				asset: "__rui_text",
				x: 10,
				y: 10,
				w: 200,
				h: 30,
				z: 1,
				args: { text: "BTN", fontPx: 20, weight: 450, color: [1, 1, 1, 1] }
			},
			{
				id: "w_vgui",
				asset: "__vgui_text",
				x: 10,
				y: 50,
				w: 200,
				h: 20,
				z: 2,
				args: { text: "LBL", fontPx: 14, weight: 470, shadow: true, color: [1, 1, 1, 1] }
			}
		]
	});
	assert.equal(ruiNode.style.fontWeight, "450");
	assert.equal(ruiNode.style.fontVariationSettings, '"wght" 450');
	assert.equal(ruiNode.classList.contains("is-dark"), false);
	assert.equal(vguiNode.style.fontWeight, "470");
	assert.equal(vguiNode.style.fontVariationSettings, '"wght" 470');

	// 2. Under gpuShadow=true, toggling featherColor/featherW or shadowColor/shadowBlur on dark text
	//    must still toggle .is-dark cleanly even though CSS textShadow stays "none".
	const pushDark = (extraArgs) => push({
		w: 1920,
		h: 1080,
		gpuShadow: true,
		items: [{
			id: "w_rui",
			asset: "__rui_text",
			x: 10,
			y: 10,
			w: 200,
			h: 30,
			z: 1,
			args: Object.assign({ text: "BTN", fontPx: 20, weight: 365, color: [0, 0, 0, 1] }, extraArgs)
		}]
	});

	pushDark({});
	assert.equal(ruiNode.style.textShadow, "none");
	assert.equal(ruiNode.classList.contains("is-dark"), true);

	pushDark({ featherColor: [1, 1, 1, 0.8], featherW: 2.0 });
	assert.equal(ruiNode.style.textShadow, "none");
	assert.equal(ruiNode.classList.contains("is-dark"), false);

	pushDark({});
	assert.equal(ruiNode.classList.contains("is-dark"), true);

	pushDark({ shadowColor: [0, 0, 0, 0.6], shadowBlur: 2.0 });
	assert.equal(ruiNode.style.textShadow, "none");
	assert.equal(ruiNode.classList.contains("is-dark"), false);

	pushDark({});
	assert.equal(ruiNode.classList.contains("is-dark"), true);
});
