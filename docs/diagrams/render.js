// Render the README diagrams (*.mmd in this folder) to animated SVG files.
//
//   npm install mermaid@11 playwright      (once, anywhere; needs a Chromium for Playwright)
//   node docs/diagrams/render.js
//
// GitHub does not allow hover or click in a README, and its built-in Mermaid may be older
// than the edge syntax used here, so the README shows these pre-rendered SVGs instead.
// The animations are plain CSS inside each SVG (they also stop for people who turn on
// "reduce motion"). Edit the .mmd files, then rerun this script.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const dir = __dirname;
const mermaidJs = process.env.MERMAID_JS || require.resolve('mermaid/dist/mermaid.min.js', { paths: [process.cwd(), dir] });

// Arial and Liberation Sans have the same letter widths, so labels sized here fit on
// macOS, Windows and Linux alike.
const FONT = 'Arial, "Liberation Sans", Helvetica, sans-serif';

const CSS = `
  @keyframes lca-flow { to { stroke-dashoffset: -28; } }
  @keyframes lca-blink { 0%, 100% { opacity: 1; } 50% { opacity: 0.35; } }
  @keyframes lca-alarm {
    0%, 100% { filter: drop-shadow(0 0 0px rgba(220, 38, 38, 0)); }
    50% { filter: drop-shadow(0 0 9px rgba(220, 38, 38, 0.95)); }
  }
  @keyframes lca-breathe {
    0%, 100% { filter: drop-shadow(0 0 0px rgba(22, 163, 74, 0)); }
    50% { filter: drop-shadow(0 0 7px rgba(22, 163, 74, 0.8)); }
  }
  .edgeLabel, .edgeLabel p { background-color: #ffffff !important; font-size: 13px; }
  .label foreignObject div, .nodeLabel { line-height: 1.35; }
  path.flow { stroke: #7c3aed !important; stroke-width: 2.5px !important; stroke-dasharray: 9 5; animation: lca-flow 1.1s linear infinite; }
  path.calm { stroke: #16a34a !important; stroke-width: 2px !important; }
  path.approve { stroke: #d97706 !important; stroke-width: 2.5px !important; stroke-dasharray: 9 5; animation: lca-flow 2.2s linear infinite; }
  path.setupEdge { stroke: #64748b !important; stroke-width: 2px !important; stroke-dasharray: 3 4; animation: lca-flow 2.5s linear infinite; }
  path.cut { stroke: #dc2626 !important; stroke-width: 2px !important; animation: lca-blink 1.8s ease-in-out infinite; }
  path.toExplain { stroke: #0284c7 !important; stroke-width: 2.5px !important; stroke-dasharray: 9 5; animation: lca-flow 1.1s linear infinite; }
  path.toEdit { stroke: #ea580c !important; stroke-width: 2.5px !important; stroke-dasharray: 9 5; animation: lca-flow 1.1s linear infinite; }
  path.allowEdge { stroke: #16a34a !important; stroke-width: 2.5px !important; stroke-dasharray: 9 5; animation: lca-flow 1.1s linear infinite; }
  path.askEdge { stroke: #d97706 !important; stroke-width: 2.5px !important; stroke-dasharray: 9 5; animation: lca-flow 2.2s linear infinite; }
  path.denyEdge { stroke: #dc2626 !important; stroke-width: 2.5px !important; }
  path.answerEdge { stroke: #15803d !important; stroke-width: 3px !important; stroke-dasharray: 9 5; animation: lca-flow 1.1s linear infinite; }
  path.noteEdge { stroke: #f59e0b !important; stroke-width: 1.5px !important; }
  g.node.blocked { animation: lca-alarm 1.8s ease-in-out infinite; }
  g.node.ai, g.node.answer { animation: lca-breathe 3s ease-in-out infinite; }
  @media (prefers-reduced-motion: reduce) { * { animation: none !important; } }
`;

// Arrowheads share one black marker by default; give each coloured edge a matching one.
const EDGE_COLOURS = {
  flow: '#7c3aed', calm: '#16a34a', approve: '#d97706', setupEdge: '#64748b', cut: '#dc2626',
  toExplain: '#0284c7', toEdit: '#ea580c', allowEdge: '#16a34a', askEdge: '#d97706',
  denyEdge: '#dc2626', answerEdge: '#15803d', noteEdge: '#f59e0b',
};

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  await page.setContent('<html><body><div id="c"></div></body></html>');
  await page.addScriptTag({ path: mermaidJs });
  const files = fs.readdirSync(dir).filter((f) => f.endsWith('.mmd')).sort();
  for (const f of files) {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    const svg = await page.evaluate(async ({ src, css, font, colours, id }) => {
      mermaid.initialize({
        startOnLoad: false, securityLevel: 'strict', theme: 'base', themeCSS: css,
        themeVariables: { fontFamily: font, fontSize: '15px', lineColor: '#475569', primaryTextColor: '#1e293b' },
        flowchart: { curve: 'basis', padding: 14, nodeSpacing: 46, rankSpacing: 54 },
      });
      const { svg } = await mermaid.render(id, src);
      const el = document.getElementById('c');
      el.innerHTML = svg;
      const root = el.querySelector('svg');
      // Edge classes from the source's `class e1,e2 name` lines (Mermaid keeps them only
      // with a matching classDef; these are styled by the CSS above instead).
      for (const m of src.matchAll(/^\s*class\s+([\w,]+)\s+(\w+)\s*$/gm)) {
        for (const id of m[1].split(',')) {
          const p = root.querySelector(`path.flowchart-link[data-id="${id}"]`);
          if (p) p.classList.add(m[2]);
        }
      }
      // Layout data Mermaid leaves behind; not needed to draw the picture.
      root.querySelectorAll('[data-points]').forEach((e) => e.removeAttribute('data-points'));
      // Coloured arrowheads.
      const defs = root.querySelector('defs') || root.insertBefore(document.createElementNS('http://www.w3.org/2000/svg', 'defs'), root.firstChild);
      for (const p of root.querySelectorAll('path.flowchart-link')) {
        const cls = Object.keys(colours).find((c) => p.classList.contains(c));
        if (!cls) continue;
        for (const attr of ['marker-end', 'marker-start']) {
          const m = (p.getAttribute(attr) || '').match(/url\(#(.+)\)/);
          if (!m) continue;
          const newId = `${m[1]}-${cls}`;
          if (!root.getElementById(newId)) {
            const orig = root.getElementById(m[1]);
            if (!orig) continue;
            const copy = orig.cloneNode(true);
            copy.id = newId;
            copy.querySelectorAll('path, circle').forEach((s) => { s.style.fill = colours[cls]; s.style.stroke = colours[cls]; s.style.strokeDasharray = 'none'; });
            defs.appendChild(copy);
          }
          p.setAttribute(attr, `url(#${newId})`);
        }
      }
      // Fixed size (an <img> needs it) and a light card, so it reads well in dark mode too.
      const [, , w, h] = root.getAttribute('viewBox').split(/\s+/).map(Number);
      root.setAttribute('width', String(Math.ceil(w)));
      root.setAttribute('height', String(Math.ceil(h)));
      root.removeAttribute('style');
      const bg = document.createElementNS('http://www.w3.org/2000/svg', 'rect');
      const [x0, y0] = root.getAttribute('viewBox').split(/\s+/).map(Number);
      Object.entries({ x: x0, y: y0, width: w, height: h, rx: 14, fill: '#ffffff' }).forEach(([k, v]) => bg.setAttribute(k, v));
      root.insertBefore(bg, root.firstChild);
      return new XMLSerializer().serializeToString(root);
    }, { src, css: CSS, font: FONT, colours: EDGE_COLOURS, id: 'lca-' + f.replace('.mmd', '') });
    const out = path.join(dir, f.replace('.mmd', '.svg'));
    // Two decimal places are plenty for drawing; the full precision triples the file size.
    fs.writeFileSync(out, svg.replace(/(\d+\.\d\d)\d+/g, '$1') + '\n');
    console.log(`wrote ${path.relative(process.cwd(), out)} (${Math.round(fs.statSync(out).size / 1024)} KB)`);
  }
  await browser.close();
})().catch((e) => { console.error(e.message || e); process.exit(1); });
