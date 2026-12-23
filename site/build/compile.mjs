// Turns the canvas boards (boards/*.dc.html) into plain Preact components (build/gen/*.js) and one style sheet.
import { parse, defaultTreeAdapter as T } from 'parse5';
import { readFileSync, writeFileSync } from 'node:fs';
const SVG = 'http://www.w3.org/2000/svg', q = JSON.stringify;
const EV = { onfocus: 'onFocusIn', onblur: 'onFocusOut', onchange: 'onInput' };
const attr = (n, k) => n.attrs?.find((a) => a.name === k)?.value;
const find = (n, f) => { if (f(n)) return n; for (const c of n.childNodes || []) { const r = find(c, f); if (r) return r; } };
const hole = /\{\{\s*([^}]+?)\s*\}\}/g;

export function compile(name, src) {
  const doc = parse(src);
  const events = {}; for (const m of src.matchAll(/\s(on[A-Z]\w*)=/g)) events[m[1].toLowerCase()] = m[1];
  const root = find(doc, (n) => n.nodeName === 'x-dc'), helmet = find(root, (n) => n.nodeName === 'helmet');
  const css = helmet.childNodes.filter((n) => n.nodeName === 'style').map((n) => n.childNodes[0].value).join('\n');
  const script = find(doc, (n) => attr(n, 'data-dc-script') !== undefined).childNodes[0].value;
  const uses = new Set(), kept = new Map();
  // parts that never change are made once and shared, so nothing is compared twice
  const keep = (ks) => ks.map((k) => { if (k[1] || k[0].length < 60 || !k[0].startsWith('h(')) return k; if (!kept.has(k[0])) kept.set(k[0], '$' + kept.size); return [kept.get(k[0]) + '()', true]; });
  const path = (p, sc) => { if (/^(true|false|null|-?\d+(\.\d+)?)$/.test(p)) return p; const [h, ...r] = p.split('.'); return (sc.has(h) ? '_' + h.replace('$', '') : 's.' + h) + r.map((x) => '?.' + x).join(''); };
  // an attribute's value: words, a value from the logic, or a mix of both
  const val = (v, sc) => {
    const m = v.match(/^\s*\{\{\s*([^}]+?)\s*\}\}\s*$/); if (m) return [path(m[1], sc), true];
    if (!v.includes('{{')) return [q(v), false];
    return ['`' + v.replace(/[`\\]|\$(?=\{)/g, '\\$&').replace(hole, (_, p) => '${t(' + path(p, sc) + ')}') + '`', true];
  };
  const text = (v, sc, ns) => {
    if (!v.includes('{{')) return v.trim() || v.includes(' ') ? [[q(v), false]] : [];
    return v.split(/(\{\{[^}]+\}\})/).filter(Boolean).map((x) => { const m = x.match(/^\{\{\s*([^}]+?)\s*\}\}$/); return m ? [`x(${path(m[1], sc)}${ns ? ',1' : ''})`, true] : [q(x), false]; });
  };
  const kids = (n, sc, inT) => n.childNodes.flatMap((c) => node(c, sc, inT));
  const list = (ks) => ks.map((k) => k[0]).join(',');
  function node(n, sc, inT) {
    if (n.nodeName === '#text') return text(n.value, sc, inT);
    if (!n.tagName || n === helmet) return [];
    if (n.tagName === 'sc-if') { const k = keep(kids(n, sc, inT)); return [[`${val(attr(n, 'value'), sc)[0]}?${k.length === 1 ? k[0][0] : `h(F,null,${list(k)})`}:null`, true]]; }
    if (n.tagName === 'sc-for') { const as = attr(n, 'as') || 'item', s2 = new Set([...sc, as, '$index']), k = keep(kids(n, s2, inT)); return [[`e(${val(attr(n, 'list'), sc)[0]},(_${as},_index)=>h(F,{key:_index},${list(k)}))`, true]]; }
    let dyn = false; const ps = [], svg = n.namespaceURI === SVG;
    const child = n.tagName === 'dc-import';
    for (const a of n.attrs) {
      if (a.name.startsWith('hint-') || (child && a.name === 'name')) continue;
      const [v, d] = val(a.value, sc); dyn ||= d;
      const key = events[a.name] ? EV[a.name] || events[a.name] : a.prefix ? a.prefix + ':' + a.name : a.name;
      if (key === 'style') ps.push(`style:${v.replace(/\s*!important/g, '')}`);
      else if (a.value === '' && /^(disabled|checked|hidden|open|autofocus|multiple|readonly|required)$/.test(key)) ps.push(`${key === 'readonly' ? 'readOnly' : key}:true`);
      else if (/^(spellcheck|draggable)$/.test(key)) ps.push(`${key}:${a.value === 'true'}`);
      else ps.push(`${/^[\w$]+$/.test(key) ? key : q(key)}:${v}`);
    }
    const p = ps.length ? `{${ps.join(',')}}` : 'null';
    if (child) { const c = attr(n, 'name'); uses.add(c); return [[`h('div',{class:'sc-host'},h(${c},${p}))`, true]]; }
    let ks = kids(n, sc, svg && /^(text|tspan|textPath|a)$/.test(n.tagName)); dyn ||= ks.some((k) => k[1]); if (dyn) ks = keep(ks);
    const code = `h(${q(n.tagName)},${p}${ks.length ? ',' + list(ks) : ''})`;
    return [[code, dyn]];
  }
  const tops = root.childNodes.flatMap((c) => node(c, new Set(), false));
  let body = tops.length === 1 ? String(tops[0][0]) : `h(F,null,${list(tops)})`;
  const made = [...kept].map(([c, i]) => `const ${i}=c(()=>${c});`).join('\n');
  return { css, script, body, uses, made };
}
const names = ['Site', 'Window', 'Fleet', 'Team'];
let css = '';
for (const n of names) {
  const r = compile(n, readFileSync(`boards/${n}.dc.html`, 'utf8').replaceAll('/_blob/ec3b74173519a638d93ebb7f61b485b3', 'logo.svg'));
  css += r.css + '\n';
  writeFileSync(`build/gen/${n}.js`, `import {h,F,x,t,e,c,DCLogic,part} from '../rt.js';\n${[...r.uses].map((u) => `import ${u} from './${u}.js';`).join('\n')}\n${r.made}\n${r.script}\nexport default part(Component,(s)=>${r.body});\n`);
  console.log(n, r.body.length, [...r.uses].join());
}
writeFileSync('build/gen/boards.css', css);
