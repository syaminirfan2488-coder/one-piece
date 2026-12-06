// Draws the Boss HUD trees printed by bosshud.luau. Approximates Roblox UI
// (UDim2 layout, UIScale, UIPadding, UIListLayout, UICorner, UIStroke,
// UIGradient, TextScaled) in HTML so the composition can be checked by eye.
// NOT a Roblox render: fonts are stand-ins (Bodoni/Garamond -> a serif,
// Gotham -> Inter) and strokes/gradients are close approximations.
const fs = require('fs');
const { chromium } = require('playwright');

const scenes = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const out = process.argv[3];

const page_js = `
const rgba = (c, t) => c ? \`rgba(\${Math.round(c.R*255)},\${Math.round(c.G*255)},\${Math.round(c.B*255)},\${(1-(t??0)).toFixed(3)})\` : 'transparent';
const mul = (a, b) => ({ R: a.R*b.R, G: a.G*b.G, B: a.B*b.B });
const kids = (n, cls) => n.children.filter(c => c.class === cls);
const kid = (n, cls) => kids(n, cls)[0];
const GUI = new Set(['Frame','TextLabel','TextButton','ImageLabel','ViewportFrame']);
const ud = (u, size) => (u ? u.Scale*size + u.Offset : 0);
function gradientCss(g, base, isText) {
  const angle = (g.props.Rotation ?? 0) + 90;
  const cs = g.props.Color ? g.props.Color.Keypoints : [{Time:0,Value:{R:1,G:1,B:1}},{Time:1,Value:{R:1,G:1,B:1}}];
  const colors = cs.map(k => \`\${rgba(mul(base, k.Value), 0)} \${(k.Time*100).toFixed(1)}%\`).join(',');
  const ts = g.props.Transparency ? g.props.Transparency.Keypoints : null;
  const mask = ts ? \`linear-gradient(\${angle}deg,\${ts.map(k => \`rgba(0,0,0,\${(1-k.Value).toFixed(3)}) \${(k.Time*100).toFixed(1)}%\`).join(',')})\` : null;
  return { image: \`linear-gradient(\${angle}deg,\${colors})\`, mask };
}
function fontCss(p) {
  const fam = (p.FontFace && p.FontFace.Family) || p.Font || '';
  const serif = /Bodoni|Garamond|Antique/.test(fam) || /Bodoni|Garamond/.test(p.Font || '');
  const w = (p.FontFace && p.FontFace.Weight) || '';
  const bold = /Bold|Heavy|Black/.test(w) || /Bold|Black/.test(p.Font || '');
  const italic = /Italic/.test((p.FontFace && p.FontFace.Style) || '');
  return \`font-family:\${serif ? "'DejaVu Serif','FreeSerif',serif" : "'Inter','DejaVu Sans',sans-serif"};font-weight:\${bold ? 700 : 500};font-style:\${italic ? 'italic' : 'normal'};\`;
}
function rich(text) {
  return text.replace(/&/g,'&amp;').replace(/<font([^>]*)>/g, (m, a) => {
    const c = /color="([^"]+)"/.exec(a), s = /size="([^"]+)"/.exec(a);
    return \`<span style="\${c ? 'color:'+c[1]+';' : ''}\${s ? 'font-size:'+s[1]+'px;' : ''}">\`;
  }).replace(/<\\/font>/g, '</span>');
}
const scaledTexts = [];
function build(n, pw, ph, flexParent) {
  const p = n.props;
  if (!GUI.has(n.class) || p.Visible === false) return null;
  const el = document.createElement('div');
  const auto = p.AutomaticSize || '';
  let w = ud(p.Size && p.Size.X, pw), h = ud(p.Size && p.Size.Y, ph);
  const ax = p.AnchorPoint ? p.AnchorPoint.X : 0, ay = p.AnchorPoint ? p.AnchorPoint.Y : 0;
  let st = 'box-sizing:border-box;';
  if (flexParent) {
    st += 'position:relative;flex-shrink:0;';
  } else {
    st += \`position:absolute;left:\${ud(p.Position && p.Position.X, pw) - ax*w}px;top:\${ud(p.Position && p.Position.Y, ph) - ay*h}px;\`;
  }
  st += /X/.test(auto) ? 'width:auto;' : \`width:\${w}px;\`;
  st += /Y/.test(auto) ? 'height:auto;' : \`height:\${h}px;\`;
  st += \`z-index:\${p.ZIndex ?? 1};\`;
  const transforms = [];
  if (p.Rotation) transforms.push(\`rotate(\${p.Rotation}deg)\`);
  const sc = kid(n, 'UIScale');
  if (sc && sc.props.Scale !== undefined && sc.props.Scale !== 1) transforms.push(\`scale(\${sc.props.Scale})\`);
  if (transforms.length) st += \`transform:\${transforms.join(' ')};transform-origin:\${ax*100}% \${ay*100}%;\`;
  const corner = kid(n, 'UICorner');
  if (corner) {
    const r = corner.props.CornerRadius || {Scale:0,Offset:8};
    st += \`border-radius:\${Math.min(r.Scale*Math.min(w,h) + r.Offset, Math.min(w,h)/2)}px;\`;
  }
  const grad = kid(n, 'UIGradient');
  const isText = n.class === 'TextLabel' || n.class === 'TextButton';
  const bt = p.BackgroundTransparency ?? 0;
  if (bt < 1) {
    if (grad) {
      const g = gradientCss(grad, p.BackgroundColor3 || {R:1,G:1,B:1});
      st += \`background-image:\${g.image};opacity:\${1-bt};\`;
      if (g.mask) st += \`-webkit-mask-image:\${g.mask};\`;
    } else st += \`background:\${rgba(p.BackgroundColor3, bt)};\`;
  }
  if (n.class === 'ViewportFrame' && bt >= 1) st += 'background:rgba(20,24,34,0.9);';
  const strokes = kids(n, 'UIStroke');
  const shadows = [], textShadows = [];
  for (const s of strokes) {
    const t = s.props.Transparency ?? 0; if (t >= 1) continue;
    const sg = kid(s, 'UIGradient');
    let c = s.props.Color || {R:0,G:0,B:0};
    if (sg && sg.props.Color) c = mul(c, sg.props.Color.Keypoints[Math.floor(sg.props.Color.Keypoints.length/2)].Value);
    const th = s.props.Thickness ?? 1;
    if (isText && /Contextual/.test(s.props.ApplyStrokeMode || '')) {
      for (const [dx, dy] of [[1,0],[-1,0],[0,1],[0,-1],[1,1],[-1,-1],[1,-1],[-1,1]]) textShadows.push(\`\${dx*th}px \${dy*th}px 0 \${rgba(c, t)}\`);
    } else shadows.push(\`0 0 0 \${th}px \${rgba(c, t)}\`);
  }
  if (shadows.length) st += \`box-shadow:\${shadows.join(',')};\`;
  const pad = kid(n, 'UIPadding');
  const pl = pad ? ud(pad.props.PaddingLeft, w) : 0, pr = pad ? ud(pad.props.PaddingRight, w) : 0;
  const pt = pad ? ud(pad.props.PaddingTop, h) : 0, pb = pad ? ud(pad.props.PaddingBottom, h) : 0;
  const cw = w - pl - pr, chh = h - pt - pb;
  const list = kid(n, 'UIListLayout');
  const inner = document.createElement('div');
  let ist = \`position:\${/X|Y/.test(auto) || flexParent && /X|Y/.test(auto) ? 'relative' : 'absolute'};left:\${pl}px;top:\${pt}px;width:\${/X/.test(auto) ? 'auto' : cw+'px'};height:\${/Y/.test(auto) ? 'auto' : chh+'px'};\`;
  if (/X|Y/.test(auto)) ist = \`position:relative;padding:\${pt}px \${pr}px \${pb}px \${pl}px;\${/X/.test(auto) ? '' : 'width:'+w+'px;box-sizing:border-box;'}\${/Y/.test(auto) ? '' : 'height:'+h+'px;box-sizing:border-box;'}\`;
  if (list) {
    const row = /Horizontal/.test(list.props.FillDirection || '');
    const ha = list.props.HorizontalAlignment || '', va = list.props.VerticalAlignment || '';
    const main = row ? ha : va, cross = row ? va : ha;
    const j = /Right|Bottom/.test(main) ? 'flex-end' : /Center/.test(main) ? 'center' : 'flex-start';
    const a = /Right|Bottom/.test(cross) ? 'flex-end' : /Center/.test(cross) ? 'center' : 'flex-start';
    ist += \`display:flex;flex-direction:\${row ? 'row' : 'column'};justify-content:\${j};align-items:\${a};gap:\${list.props.Padding ? list.props.Padding.Offset : 0}px;\`;
  }
  inner.style.cssText = ist;
  if (isText && p.Text) {
    const span = document.createElement('div');
    const xa = p.TextXAlignment || '';
    const ya = p.TextYAlignment || '';
    let ts = \`display:flex;width:100%;height:100%;white-space:\${p.TextWrapped ? 'normal' : 'nowrap'};line-height:1.1;\`;
    ts += \`justify-content:\${/Right/.test(xa) ? 'flex-end' : /Center/.test(xa) ? 'center' : 'flex-start'};text-align:\${/Right/.test(xa) ? 'right' : /Center/.test(xa) ? 'center' : 'left'};\`;
    ts += \`align-items:\${/Top/.test(ya) ? 'flex-start' : /Bottom/.test(ya) ? 'flex-end' : 'center'};\`;
    ts += fontCss(p);
    const tt = p.TextTransparency ?? 0;
    if ((p.TextStrokeTransparency ?? 1) < 1) for (const [dx, dy] of [[1,0],[-1,0],[0,1],[0,-1]]) textShadows.push(\`\${dx}px \${dy}px 0 \${rgba(p.TextStrokeColor3, p.TextStrokeTransparency)}\`);
    const txt = document.createElement('span');
    let txs = '';
    if (grad) {
      const g = gradientCss(grad, p.TextColor3 || {R:1,G:1,B:1}, true);
      txs += \`background-image:\${g.image};-webkit-background-clip:text;background-clip:text;color:transparent;opacity:\${1-tt};\`;
      if (textShadows.length) txs += \`filter:\${textShadows.slice(0,4).map(s => 'drop-shadow(' + s.replace(/ 0 /,' 0 ') + ')').join(' ')};\`;
    } else {
      txs += \`color:\${rgba(p.TextColor3, tt)};\`;
      if (textShadows.length) txs += \`text-shadow:\${textShadows.join(',')};\`;
    }
    if (p.TextTruncate && /AtEnd/.test(p.TextTruncate)) { ts += 'overflow:hidden;'; txs += 'overflow:hidden;text-overflow:ellipsis;max-width:100%;'; }
    txt.style.cssText = txs;
    if (p.RichText) txt.innerHTML = rich(p.Text); else txt.textContent = p.Text;
    span.style.cssText = ts;
    span.appendChild(txt);
    inner.appendChild(span);
    const lim = kid(n, 'UITextSizeConstraint');
    if (p.TextScaled) scaledTexts.push({ box: span, txt, max: lim ? lim.props.MaxTextSize ?? 100 : 100, min: lim ? lim.props.MinTextSize ?? 1 : 1 });
    else span.style.fontSize = (p.TextSize ?? 14) + 'px';
  }
  if (p.ClipsDescendants) st += 'overflow:hidden;';
  el.style.cssText = st;
  el.title = p.Name || n.class;
  el.appendChild(inner);
  for (const c of n.children) {
    const ce = build(c, /X/.test(auto) ? 0 : cw, /Y/.test(auto) ? 0 : chh, !!list);
    if (ce) inner.appendChild(ce);
  }
  if (list) {
    // LayoutOrder sort
    const items = [...inner.children];
    const orders = n.children.filter(c => GUI.has(c.class) && c.props.Visible !== false).map(c => c.props.LayoutOrder ?? 0);
    items.forEach((it, i) => it.style.order = orders[i] ?? 0);
  }
  return el;
}
function fitTexts() {
  for (const t of scaledTexts) {
    // Roblox shrinks scaled text before truncating: measure untruncated.
    const saved = [t.txt.style.maxWidth, t.txt.style.overflow];
    t.txt.style.maxWidth = 'none'; t.txt.style.overflow = 'visible'; t.txt.style.flexShrink = '0';
    let lo = t.min, hi = Math.min(t.max, 100);
    t.box.style.fontSize = hi + 'px';
    for (let i = 0; i < 14; i++) {
      const mid = (lo + hi) / 2;
      t.box.style.fontSize = mid + 'px';
      const fits = t.txt.scrollWidth <= t.box.clientWidth + 0.5 && t.txt.offsetHeight <= t.box.clientHeight + 0.5;
      if (fits) lo = mid; else hi = mid;
    }
    t.box.style.fontSize = lo + 'px';
    t.txt.style.maxWidth = saved[0]; t.txt.style.overflow = saved[1]; t.txt.style.flexShrink = '';
  }
}
window.renderScenes = (scenes) => {
  const root = document.getElementById('root');
  for (const s of scenes) {
    const card = document.createElement('div');
    card.className = 'card';
    card.innerHTML = \`<h3>\${s.label}</h3><div class="meta">screen \${s.screen.w}x\${s.screen.h} · variant \${s.variant} · HUD scale \${s.scale.toFixed(2)}</div>\`;
    const fit = Math.min(1, 900 / s.screen.w);
    const holder = document.createElement('div');
    holder.style.cssText = \`width:\${s.screen.w*fit}px;height:\${s.screen.h*fit}px;position:relative;overflow:hidden;border:1px solid #444;\`;
    const screen = document.createElement('div');
    screen.className = 'screen';
    screen.style.cssText = \`width:\${s.screen.w}px;height:\${s.screen.h}px;transform:scale(\${fit});transform-origin:0 0;position:absolute;\`;
    for (const [name, r] of Object.entries(s.panels)) {
      if (name === 'BossBar' || name === 'Banner' || name === 'RewardPanel') continue;
      const d = document.createElement('div');
      d.className = 'panel';
      d.style.cssText = \`left:\${r.x}px;top:\${r.y}px;width:\${r.w}px;height:\${r.h}px;\`;
      d.textContent = name;
      screen.appendChild(d);
    }
    const hud = build(s.tree, 0, 0, false);
    const wrap = document.createElement('div');
    wrap.style.cssText = \`position:absolute;left:\${s.rect.x}px;top:\${s.rect.y}px;transform:scale(\${s.scale});transform-origin:0 0;\`;
    hud.style.left = '0px'; hud.style.top = '0px';
    wrap.appendChild(hud);
    screen.appendChild(wrap);
    holder.appendChild(screen);
    card.appendChild(holder);
    const zoomLabel = document.createElement('div');
    zoomLabel.className = 'meta';
    zoomLabel.textContent = 'Close-up (base size x1.5):';
    card.appendChild(zoomLabel);
    const zoom = document.createElement('div');
    const base = s.tree.props.Size;
    zoom.style.cssText = \`position:relative;width:\${base.X.Offset*1.5}px;height:\${base.Y.Offset*1.5 + 10}px;background:linear-gradient(#41607e,#26384a);\`;
    const hud2 = build(s.tree, 0, 0, false);
    hud2.style.left = '0px'; hud2.style.top = '6px';
    hud2.style.transform = 'scale(1.5)'; hud2.style.transformOrigin = '0 0';
    zoom.appendChild(hud2);
    card.appendChild(zoom);
    root.appendChild(card);
  }
  fitTexts();
};
`;

const html = `<html><head><style>
body{margin:0;background:#0b0f16;color:#ddd;font-family:Inter,sans-serif;padding:16px}
h2{margin:0 0 4px} h3{margin:0 0 2px;font-size:16px} .meta{font-size:12px;color:#99a;margin:4px 0}
.card{margin:0 0 22px;padding:12px;background:#121825;border-radius:8px;display:inline-block;vertical-align:top;margin-right:16px}
.screen{background:linear-gradient(#6fa3cf 0%,#a9cfe6 45%,#7fb08a 46%,#4d7a52 100%)}
.panel{position:absolute;border:1px dashed rgba(255,255,255,.45);color:rgba(255,255,255,.6);font-size:11px;padding:2px;box-sizing:border-box;background:rgba(10,20,35,.25)}
</style></head><body><h2>Boss HUD preview — real BossHUD modules run on a mock engine (approximation, not a Roblox render)</h2>
<div class="meta">Dashed boxes: other HUD panels from UILayout at the same screen size. Fonts are stand-ins for Bodoni / Garamond / Gotham.</div>
<div id="root"></div><script>${page_js}</script></body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1900, height: 1200 }, deviceScaleFactor: Number(process.env.DPR || 1) });
  await page.setContent(html);
  await page.evaluate((s) => window.renderScenes(s), scenes);
  await page.waitForTimeout(200);
  await page.screenshot({ path: out, fullPage: true });
  if (process.env.HTML_OUT) fs.writeFileSync(process.env.HTML_OUT, html.replace('<div id="root"></div>', '<div id="root"></div><script id="data" type="application/json">' + JSON.stringify(scenes) + '</script>').replace('</body>', '<script>renderScenes(JSON.parse(document.getElementById("data").textContent))</script></body>'));
  await browser.close();
})();
