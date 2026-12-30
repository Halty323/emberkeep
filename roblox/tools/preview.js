// Paints what tools/preview.luau wrote down, the way Roblox draws it:
//
//     node tools/preview.js <in.json> <out.png> [background.png] [pixel ratio]
//
// Fonts come from npm, from the folder in FONTS (default ./node_modules):
//     npm i @fontsource/source-sans-pro @fontsource/merriweather @fontsource/fredoka-one
const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const [input, output, background, ratio] = process.argv.slice(2);
const scene = JSON.parse(fs.readFileSync(input, "utf8"));
const FONTS = path.join(process.env.FONTS || "node_modules", "@fontsource");
const face = (name, file, weight) =>
	`@font-face{font-family:"${name}";font-weight:${weight};src:url(data:font/woff2;base64,${fs.readFileSync(path.join(FONTS, file)).toString("base64")})}`;
const css = [
	face("SourceSans", "source-sans-pro/files/source-sans-pro-latin-400-normal.woff2", 400),
	face("SourceSansBold", "source-sans-pro/files/source-sans-pro-latin-700-normal.woff2", 400),
	face("Merriweather", "merriweather/files/merriweather-latin-400-normal.woff2", 400),
	face("FredokaOne", "fredoka-one/files/fredoka-one-latin-400-normal.woff2", 400),
].join("\n");
const back = background ? `data:image/png;base64,${fs.readFileSync(background).toString("base64")}` : null;

async function draw([scene, back]) {
	await Promise.all(["SourceSans", "SourceSansBold", "Merriweather", "FredokaOne"].map((f) => document.fonts.load(`20px ${f}`)));
	const canvas = document.querySelector("canvas");
	const k = window.devicePixelRatio;
	canvas.width = scene.w * k;
	canvas.height = scene.h * k;
	canvas.style.width = scene.w + "px";
	const g = canvas.getContext("2d");
	g.scale(k, k);
	if (back) {
		const img = new Image();
		img.src = back;
		await img.decode();
		const s = Math.max(scene.w / img.width, scene.h / img.height);
		g.filter = scene.blur ? `blur(${(scene.blur / 4) * k}px)` : "none";
		g.drawImage(img, (scene.w - img.width * s) / 2, (scene.h - img.height * s) / 2, img.width * s, img.height * s);
		g.filter = "none";
	} else {
		g.fillStyle = "#3a3026";
		g.fillRect(0, 0, scene.w, scene.h);
	}
	const at = (list, t) => {
		if (t <= list[0][0]) return list[0].slice(1);
		for (let i = 1; i < list.length; i++) {
			if (t <= list[i][0]) {
				const [a, b] = [list[i - 1], list[i]];
				const f = b[0] === a[0] ? 1 : (t - a[0]) / (b[0] - a[0]);
				return a.slice(1).map((v, j) => v + (b[j + 1] - v) * f);
			}
		}
		return list[list.length - 1].slice(1);
	};
	// A fill in one colour, or that colour through a UIGradient.
	const fill = (rgb, transparency, gr, w, h) => {
		const c = rgb.split(",").map(Number);
		if (!gr) return `rgba(${rgb},${1 - transparency})`;
		let made;
		const cx = gr.x * w;
		const cy = gr.y * h;
		if (gr.type === "Linear") {
			const a = (gr.rotation * Math.PI) / 180;
			const reach = ((Math.abs(Math.cos(a)) * w + Math.abs(Math.sin(a)) * h) / 2) * gr.scale;
			made = g.createLinearGradient(cx - Math.cos(a) * reach, cy - Math.sin(a) * reach, cx + Math.cos(a) * reach, cy + Math.sin(a) * reach);
		} else if (gr.type === "Conical") {
			made = g.createConicGradient((gr.rotation * Math.PI) / 180, cx, cy);
		} else {
			made = g.createRadialGradient(cx, cy, 0, cx, cy, Math.max(0.01, ((w + h) / 4) * gr.scale));
		}
		const times = [...new Set([...gr.color.map((p) => p[0]), ...gr.alpha.map((p) => p[0])])].sort((a, b) => a - b);
		for (const t of times) {
			const m = at(gr.color, t);
			const clear = at(gr.alpha, t)[0];
			made.addColorStop(t, `rgba(${c.map((v, i) => Math.round(v * m[i])).join(",")},${(1 - transparency) * (1 - clear)})`);
		}
		return made;
	};
	const box = (x, y, w, h, r) => {
		g.beginPath();
		g.roundRect(x, y, Math.max(0, w), Math.max(0, h), Math.max(0, Math.min(r || 0, w / 2, h / 2)));
	};
	for (const i of scene.items) {
		if (!Array.isArray(i.strokes)) i.strokes = []; // an empty Lua table
		g.save();
		if (i.clip) {
			g.beginPath();
			g.rect(i.clip[0], i.clip[1], i.clip[2] - i.clip[0], i.clip[3] - i.clip[1]);
			g.clip();
		}
		g.globalAlpha = i.alpha;
		g.translate(i.x + i.w / 2, i.y + i.h / 2);
		g.rotate((i.rot * Math.PI) / 180);
		const [x, y] = [-i.w / 2, -i.h / 2];
		if (i.shadow) {
			const s = i.shadow;
			g.save();
			g.beginPath();
			g.rect(-9999, -9999, 19998, 19998);
			g.roundRect(x, y, i.w, i.h, Math.min(i.radius || 0, i.w / 2, i.h / 2));
			g.clip("evenodd");
			g.filter = `blur(${(s.blur / 2) * k}px)`;
			g.fillStyle = `rgba(${s.color},${1 - s.t})`;
			box(x + s.x - s.spread, y + s.y - s.spread, i.w + 2 * s.spread, i.h + 2 * s.spread, i.radius);
			g.fill();
			g.restore();
		}
		if (i.bt < 1) {
			g.fillStyle = fill(i.bg, i.bt, i.gradient, i.w, i.h);
			box(x, y, i.w, i.h, i.radius);
			g.fill();
		}
		if (i.class === "ViewportFrame") {
			g.strokeStyle = "rgba(255,225,176,.35)";
			g.strokeRect(x + i.w * 0.3, y + i.h * 0.2, i.w * 0.4, i.h * 0.6);
		}
		for (const s of i.strokes.filter((s) => !s.text)) {
			// Inner strokes lie inside the edge, others outside or across it.
			const out = s.inner === "Inner" ? -s.thick / 2 : s.inner === "Center" ? 0 : s.thick / 2;
			const d = out + s.offset;
			g.lineWidth = s.thick;
			g.strokeStyle = fill(s.color, s.t, s.gradient, i.w, i.h);
			box(x - d, y - d, i.w + 2 * d, i.h + 2 * d, i.radius ? Math.max(0, i.radius + d) : 0);
			g.stroke();
		}
		if (i.text && i.text.t < 1) {
			const t = i.text;
			const pad = i.pad || [0, 0, 0, 0];
			g.font = `${t.em}px ${{ SourceSansSemibold: "SourceSansBold" }[t.font] || t.font}`;
			const tall = t.lines.length * t.size;
			const room = i.h - pad[1] - pad[3];
			const top = y + pad[1] + (t.ay === "Center" ? (room - tall) / 2 : t.ay === "Bottom" ? room - tall : 0);
			let left = t.shown >= 0 ? t.shown : 1e9;
			t.lines.forEach((line, n) => {
				line = [...line].slice(0, left).join("");
				left -= [...line].length;
				const w = g.measureText(line).width;
				const free = i.w - pad[0] - pad[2] - w;
				const lx = x + pad[0] + (t.ax === "Center" ? free / 2 : t.ax === "Right" ? free : 0);
				const ly = top + n * t.size + t.asc;
				if (t.st < 1) {
					g.strokeStyle = `rgba(${t.stroke},${1 - t.st})`;
					g.lineWidth = 2;
					g.lineJoin = "round";
					g.strokeText(line, lx, ly);
				}
				g.fillStyle = i.gradient && i.bt >= 1 ? fill(t.color, t.t, i.gradient, i.w, i.h) : `rgba(${t.color},${1 - t.t})`;
				g.fillText(line, lx, ly);
			});
		}
		g.restore();
	}
}

(async () => {
	const browser = await chromium.launch();
	const page = await browser.newPage({ viewport: { width: Math.ceil(scene.w), height: Math.ceil(scene.h) }, deviceScaleFactor: Number(ratio) || 1 });
	await page.setContent(`<style>${css}body{margin:0;background:#000}canvas{display:block}</style><canvas></canvas>`);
	await page.evaluate(draw, [scene, back]);
	await page.screenshot({ path: output });
	await browser.close();
})();
