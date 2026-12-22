// Draws the pictures for the shop's products, the Founder's Pack and the
// badges into assets/icons, 512 x 512 each. Roblox shows them in a circle, so
// everything that matters stays inside one.
//
//     node tools/icons.js     (needs Playwright with Chromium)
//
// tools/sync_roblox.py uploads them. A picture is only sent when its product
// or badge is made; change one later in Creator Hub.

const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const OUT = path.join(__dirname, "..", "assets", "icons");
const GOLD = "url(#gold)";
const GLIM = "url(#glim)";
const FIRE = "url(#fire)";
const DARK = "#1d1712";

const flame = (x, y, s, fill = FIRE) =>
	`<g transform="translate(${x} ${y}) scale(${s})"><path fill="${fill}" d="M0-100C22-58 62-34 62 18A62 62 0 0 1-62 18C-62-8-44-26-34-48C-28-28-18-20-10-18C-18-46-14-76 0-100Z"/>` +
	`<path fill="#fff3cf" opacity=".85" d="M2-20C14 2 30 14 30 36A30 30 0 0 1-30 36C-30 14-8 8 2-20Z"/></g>`;
const gem = (x, y, s) =>
	`<g transform="translate(${x} ${y}) scale(${s})" stroke="${DARK}" stroke-width="5" stroke-linejoin="round">` +
	`<path fill="${GLIM}" d="M-52-50H52L86-8L0 92L-86-8Z"/><path fill="#ffffff" opacity=".55" stroke="none" d="M-46-44H-6L-34-10H-74Z"/>` +
	`<path fill="none" stroke="#4d3a74" stroke-width="4" d="M-86-8H86M-34-8L0 92L34-8L10-50M-34-8L-10-50"/></g>`;
const star = (x, y, r, fill = GOLD) => {
	const p = [];
	for (let i = 0; i < 10; i++) {
		const a = (i * Math.PI) / 5 - Math.PI / 2;
		const q = i % 2 ? r * 0.44 : r;
		p.push(`${(x + Math.cos(a) * q).toFixed(1)},${(y + Math.sin(a) * q).toFixed(1)}`);
	}
	return `<polygon points="${p.join(" ")}" fill="${fill}"/>`;
};
const lantern = (fill = GOLD) =>
	`<path fill="none" stroke="${fill}" stroke-width="12" d="M218 150A38 38 0 0 1 294 150"/><path fill="${fill}" d="M196 150H316L336 186H176Z"/>` +
	`<rect x="188" y="186" width="136" height="150" rx="10" fill="#3b2c1c" stroke="${fill}" stroke-width="12"/>` +
	`${flame(256, 266, 0.56)}<path fill="${fill}" d="M176 336H336L318 368H194Z"/>`;
const crown = (y, s = 1, fill = GOLD) =>
	`<g transform="translate(256 ${y}) scale(${s})"><path fill="${fill}" d="M-100 60L-116-44L-56 2L0-72L56 2L116-44L100 60Z"/><rect x="-100" y="70" width="200" height="24" rx="6" fill="${fill}"/>` +
	`<circle cx="0" cy="-78" r="13" fill="${fill}"/><circle cx="-118" cy="-52" r="12" fill="${fill}"/><circle cx="118" cy="-52" r="12" fill="${fill}"/></g>`;
const tower = `<path fill="${GOLD}" d="M196 372L208 196H190V140H214V160H240V140H272V160H298V140H322V196H304L316 372Z"/><path fill="${DARK}" d="M236 372V322A20 20 0 0 1 276 322V372Z"/><rect x="246" y="222" width="20" height="44" rx="10" fill="#ffb14e"/>`;
const person = (x, y, s, fill) =>
	`<g transform="translate(${x} ${y}) scale(${s})" fill="${fill}"><circle cy="-52" r="34"/><path d="M-56 70V40A56 50 0 0 1 56 40V70Z"/></g>`;
const cards = (n) => {
	let out = "";
	for (let i = 0; i < n; i++) {
		const a = (i - (n - 1) / 2) * 17;
		out += `<g transform="rotate(${a} 256 400)"><rect x="206" y="160" width="100" height="146" rx="12" fill="#efe0c0" stroke="${DARK}" stroke-width="6"/><circle cx="256" cy="233" r="26" fill="${["#c0503a", "#5a7ab0", "#5f8a4a", "#8a5ab0", "#c9922e"][i % 5]}"/></g>`;
	}
	return out;
};
const raid = (extra) => `${extra}${crown(270, 0.95)}`;
const embers = (list) => list.map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r}" fill="#ffb14e"/>`).join("");

const SHOP = "#3a2c5c";
const ICONS = {
	glimmers_80: [SHOP, gem(256, 250, 1.35)],
	glimmers_240: [SHOP, gem(196, 280, 1.05) + gem(322, 230, 1.05)],
	glimmers_540: [SHOP, gem(256, 180, 0.95) + gem(172, 300, 0.95) + gem(340, 300, 0.95)],
	glimmers_1200: [SHOP, gem(256, 150, 0.8) + gem(150, 230, 0.8) + gem(362, 230, 0.8) + gem(200, 342, 0.85) + gem(312, 342, 0.85)],
	glimmers_2800: [
		SHOP,
		gem(256, 126, 0.66) + gem(156, 176, 0.66) + gem(356, 176, 0.66) + gem(116, 280, 0.66) + gem(396, 280, 0.66) + gem(190, 366, 0.7) + gem(322, 366, 0.7) + gem(256, 254, 1),
	],
	premium_pass: ["#5a3a1c", lantern() + star(140, 196, 26) + star(372, 196, 26) + star(130, 312, 18) + star(382, 312, 18)],
	quest_reroll: [
		"#2f4a44",
		`<g fill="none" stroke="${GOLD}" stroke-width="30" stroke-linecap="round"><path d="M150 236A110 110 0 0 1 346 190"/><path d="M362 276A110 110 0 0 1 166 322"/></g>` +
			`<path fill="${GOLD}" d="M372 128V222H278Z"/><path fill="${GOLD}" d="M140 384V290H234Z"/>${flame(256, 262, 0.5)}`,
	],
	founder: ["#5e2a28", lantern() + `<path fill="${GOLD}" d="M118 384H394L368 414L394 444H118L144 414Z"/>` + star(256, 414, 20, DARK)],
	first_climb: ["#3d4a2b", [0, 1, 2, 3].map((i) => `<rect x="${136 + i * 60}" y="${330 - i * 56}" width="64" height="${60 + i * 56}" fill="${GOLD}"/>`).join("") + flame(346, 104, 0.42)],
	first_boss: [
		"#5e2a28",
		`<path fill="#efe0c0" d="M256 132C178 132 140 184 140 244C140 288 164 308 180 320V364H332V320C348 308 372 288 372 244C372 184 334 132 256 132Z"/>` +
			`<circle cx="208" cy="248" r="32" fill="${DARK}"/><circle cx="304" cy="248" r="32" fill="${DARK}"/><path fill="${DARK}" d="M256 282L274 312H238Z"/>` +
			`<path stroke="${DARK}" stroke-width="8" d="M218 364V334M256 364V334M294 364V334"/><path stroke="${GOLD}" stroke-width="16" stroke-linecap="round" d="M272 112L246 168L272 196L252 232" fill="none"/>`,
	],
	top_floor: ["#2d3a58", tower + flame(256, 104, 0.42)],
	first_win: ["#6b4a22", lantern() + `<g stroke="#ffd27a" stroke-width="12" stroke-linecap="round"><path d="M120 256H146M366 256H392M146 146L166 164M366 146L346 164"/></g>`],
	heat_5: ["#5a3418", flame(256, 270, 1.35)],
	heat_10: ["#6e1f16", flame(166, 300, 0.85) + flame(346, 300, 0.85) + flame(256, 248, 1.4)],
	secret: [
		"#2f3d38",
		`<g fill="#7c776a" stroke="${DARK}" stroke-width="6"><rect x="126" y="150" width="120" height="64"/><rect x="252" y="150" width="134" height="64"/><rect x="126" y="220" width="64" height="64"/><rect x="322" y="220" width="64" height="64"/><rect x="126" y="290" width="76" height="70"/><rect x="310" y="290" width="76" height="70"/></g>` +
			`<path fill="#120d0a" d="M202 360V262A54 54 0 0 1 310 262V360Z"/>${flame(256, 318, 0.36)}`,
	],
	bargain: [
		"#352a4a",
		`<path fill="#120d14" stroke="${GOLD}" stroke-width="8" d="M256 116C190 116 168 182 164 250C160 312 140 356 124 384H388C372 356 352 312 348 250C344 182 322 116 256 116Z"/>` +
			`<ellipse cx="256" cy="226" rx="54" ry="64" fill="#efe0c0"/><circle cx="236" cy="222" r="14" fill="${DARK}"/><circle cx="278" cy="222" r="14" fill="${DARK}"/><path d="M234 262H280" stroke="${DARK}" stroke-width="7"/>`,
	],
	trial: [
		"#352a4a",
		`<g stroke="${GOLD}" stroke-width="14" stroke-linecap="round" fill="none"><path d="M256 130V366M196 372H316M150 186H362"/></g>` +
			`<g fill="${GOLD}"><path d="M94 288H206A56 44 0 0 1 94 288Z"/><path d="M306 288H418A56 44 0 0 1 306 288Z"/></g>` +
			`<path stroke="${GOLD}" stroke-width="5" fill="none" d="M150 188L100 288M150 188L200 288M362 188L312 288M362 188L412 288"/>${flame(150, 256, 0.32)}`,
	],
	together: ["#3d4a2b", person(168, 272, 1, "#8fd8c8") + person(344, 272, 1, "#cdb6ef") + person(256, 300, 1.25, "#ffcf6e")],
	daily: [
		"#2d3a58",
		`<rect x="142" y="156" width="228" height="210" rx="16" fill="#efe0c0"/><path fill="#c0503a" d="M158 156H354A16 16 0 0 1 370 172V212H142V172A16 16 0 0 1 158 156Z"/>` +
			`<g stroke="${DARK}" stroke-width="14" stroke-linecap="round"><path d="M196 134V176M316 134V176"/></g>${flame(256, 296, 0.56)}`,
	],
	reactions: [
		"#2f4a44",
		[["#ff8a4a", 0], ["#8ec5ff", 60], ["#ffe07a", 120], ["#7fd07a", 180], ["#cdb6ef", 240], ["#8fd8c8", 300]]
			.map(([c, a]) => `<circle cx="${(256 + Math.cos((a * Math.PI) / 180) * 104).toFixed(1)}" cy="${(256 + Math.sin((a * Math.PI) / 180) * 104).toFixed(1)}" r="42" fill="${c}"/>`)
			.join("") + star(256, 256, 66, "#fff3cf"),
	],
	relics_40: ["#6b4a22", cards(3)],
	relics_all: ["#6b4a22", cards(5) + star(256, 134, 34)],
	paintings: [
		"#4a2d4a",
		`<rect x="136" y="156" width="240" height="190" fill="#2d3a58" stroke="${GOLD}" stroke-width="22"/><path fill="#3d4a2b" d="M148 334V296C196 262 230 300 270 280C310 262 340 270 364 286V334Z"/>` +
			`<circle cx="312" cy="212" r="26" fill="#ffd27a"/><path fill="none" stroke="#8ec5ff" stroke-width="9" stroke-linecap="round" d="M176 220C196 190 230 200 226 224C222 244 198 236 206 222"/><path fill="${DARK}" d="M196 334C186 290 200 262 208 244C216 262 230 290 220 334Z"/>`,
	],
	raid_normal: ["#3a2c5c", raid("")],
	raid_heroic: ["#5e2a28", raid(star(196, 146, 24) + star(316, 146, 24))],
	raid_mythic: ["#15101f", raid(star(180, 156, 22) + star(256, 128, 28) + star(332, 156, 22) + embers([[120, 330, 7], [392, 320, 9], [140, 220, 6], [380, 236, 6]]))],
};

const page = ([ground, art]) => `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512"><defs>
<linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe3a0"/><stop offset="1" stop-color="#c08a34"/></linearGradient>
<linearGradient id="glim" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#e9dcff"/><stop offset="1" stop-color="#8f6fd0"/></linearGradient>
<linearGradient id="fire" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffc25e"/><stop offset="1" stop-color="#e0532a"/></linearGradient>
<radialGradient id="ground" cx=".5" cy=".42" r=".62"><stop offset="0" stop-color="${ground}"/><stop offset="1" stop-color="${DARK}"/></radialGradient></defs>
<rect width="512" height="512" fill="${DARK}"/><circle cx="256" cy="256" r="246" fill="url(#ground)" stroke="#8a6a3c" stroke-width="14"/>
<circle cx="256" cy="256" r="226" fill="none" stroke="#d8b26a" stroke-opacity=".35" stroke-width="3"/>${art}</svg>`;

(async () => {
	fs.mkdirSync(OUT, { recursive: true });
	const browser = await chromium.launch();
	const tab = await browser.newPage({ viewport: { width: 512, height: 512 } });
	for (const [name, icon] of Object.entries(ICONS)) {
		await tab.setContent(`<body style="margin:0">${page(icon)}`);
		await tab.screenshot({ path: path.join(OUT, `${name}.png`) });
	}
	await browser.close();
	console.log(`${Object.keys(ICONS).length} icons`);
})();
