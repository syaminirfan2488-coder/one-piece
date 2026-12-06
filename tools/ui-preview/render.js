const fs = require('fs');
const { chromium } = require('playwright');
const layouts = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const out = process.argv[3];
const colors = { PlayerPanel:'#1f3a5f', QuestTracker:'#1f3a5f', BossBar:'#7a1f25', Dialogue:'#2e4a3a', Toasts:'#3a3a55', Guard:'#55606e', Combo:'#6b5a20', CounterPrompt:'#1f5a66', ActionBar:'#4a3a1f', Banner:'rgba(222,178,82,0.18)', RewardPanel:'rgba(120,240,255,0.15)' };
const labels = { M1:'ATTACK', Heavy:'HEAVY', Block:'BLOCK', Dodge:'DODGE', LockOn:'LOCK', Jump:'JUMP', Skill1:'1', Skill2:'2', Skill3:'3', Skill4:'4' };
let html = `<html><body style="margin:0;background:#0b0f16;font-family:Arial;color:#eee;padding:16px">
<h2 style="margin:4px 0 2px">Stage 5 HUD layouts computed by UILayout (layout maths, not a Roblox render)</h2>
<div style="font-size:13px;color:#9aa">Each frame is the safe area at its real pixel size scaled to fit. Dashed = overlays (banner/reward, shown briefly). Green dashed = joystick zone.</div>
<div style="display:flex;flex-wrap:wrap;gap:16px;margin-top:12px">`;
for (const L of layouts) {
  const dw = 620, k = dw / L.w, dh = L.h * k;
  let svg = `<svg width="${dw}" height="${dh}" viewBox="0 0 ${L.w} ${L.h}" style="background:linear-gradient(#5d9bc9,#8fc6a0);display:block">`;
  const fs1 = Math.max(9, 11 / k);
  for (const [n, r] of Object.entries(L.panels)) {
    const overlay = n === 'Banner' || n === 'RewardPanel';
    svg += `<rect x="${r.x}" y="${r.y}" width="${r.w}" height="${r.h}" fill="${colors[n]||'#444'}" fill-opacity="${overlay?1:0.85}" stroke="#deb252" stroke-width="${1/k}" ${overlay?`stroke-dasharray="${6/k}"`:''} rx="${4/k}"/>`;
    svg += `<text x="${r.x + 4/k}" y="${r.y + fs1 + 2/k}" font-size="${fs1}" fill="#fff">${n}</text>`;
  }
  if (L.joystick) {
    const j = L.joystick, z = j.zone;
    svg += `<rect x="${z.x}" y="${z.y}" width="${z.w}" height="${z.h}" fill="rgba(80,255,140,0.08)" stroke="#5f5" stroke-width="${1.5/k}" stroke-dasharray="${6/k}"/>`;
    svg += `<text x="${z.x+4/k}" y="${z.y+fs1+2/k}" font-size="${fs1}" fill="#bfb">joystick zone</text>`;
    svg += `<circle cx="${j.hx}" cy="${j.hy}" r="${j.radius}" fill="rgba(12,22,38,0.45)" stroke="#deb252" stroke-width="${1.5/k}"/>`;
    svg += `<circle cx="${j.hx}" cy="${j.hy}" r="${j.knob}" fill="rgba(238,240,245,0.6)"/>`;
  }
  for (const [n, r] of Object.entries(L.buttons)) {
    const cx = r.x + r.w/2, cy = r.y + r.h/2;
    svg += `<circle cx="${cx}" cy="${cy}" r="${r.w/2}" fill="rgba(12,22,38,0.8)" stroke="#deb252" stroke-width="${2/k}"/>`;
    svg += `<text x="${cx}" y="${cy + r.w*0.09}" font-size="${Math.min(r.w*0.26, 16/k)}" fill="#fff" text-anchor="middle" font-weight="bold">${labels[n]}</text>`;
  }
  svg += `</svg>`;
  html += `<div><div style="font-size:14px;margin-bottom:4px"><b>${L.name}</b> - ${L.platform} - safe area ${L.w}x${L.h}px - HUD scale ${L.scale.toFixed(2)}${L.platform==='Touch'?` - controls ${L.cscale.toFixed(2)}`:''} - <span style="color:${L.problems?'#f66':'#6f6'}">${L.problems} layout problems</span></div>${svg}</div>`;
}
html += `</div></body></html>`;
fs.writeFileSync(out.replace(/\.png$/, '.html'), html);
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1320, height: 800 }, deviceScaleFactor: 1 });
  await p.setContent(html);
  await p.screenshot({ path: out, fullPage: true });
  await b.close();
})();
