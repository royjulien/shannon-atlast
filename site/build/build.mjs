// Makes the website: the canvas boards (boards/) in, plain files out (public/). Run it from site/: npm run build
import { execFileSync as run } from 'node:child_process'; import { readFileSync as R, writeFileSync as W, mkdirSync } from 'node:fs';
const URL_ = 'https://royjulien.github.io/shannon-atlast/', TITLE = 'Shannon Atlast: every AI and every Chrome profile, in one window', SAY = 'Your AI CLIs and your browser, fused into one Mac app. Run Claude Code, Codex, Grok and Gemini side by side, each project signed in to its own accounts. Free and open source.';
mkdirSync('build/gen', { recursive: true });
run('node', ['build/compile.mjs'], { stdio: 'inherit' });
const es = (...a) => run('npx', ['esbuild', ...a, '--log-level=warning'], { stdio: 'inherit' });
es('build/app.js', '--bundle', '--minify', '--format=iife', '--target=safari16', '--outfile=public/app.js');
es('build/ssr.jsx', '--bundle', '--format=esm', '--platform=node', '--outfile=build/gen/ssr.mjs');
const body = run('node', ['--import', './build/stub.mjs', 'build/gen/ssr.mjs'], { maxBuffer: 1e8 }).toString().trim();
let css = R('build/gen/boards.css', 'utf8').replace(/\/\* An artboard stops[\s\S]*?\*\/\s*@media \(min-width:840px\) and \(min-height:5000px\)\{(?:[^{}]*\{[^{}]*\})*\}/, '').replaceAll('body{margin:0;background:#000}', '');
if (css.includes('5000px')) throw Error('the artboard rule is still there');
W('build/gen/site.css', `@font-face{font-family:Jost;font-weight:400 700;font-display:swap;src:url(fonts/jost.woff2) format('woff2')}
html{background:#000;color-scheme:dark}html,body{height:100%;margin:0}\n` + css);
es('build/gen/site.css', '--minify', '--outfile=public/site.css');
W('public/index.html', `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${TITLE}</title>
<meta name="description" content="${SAY}">
<link rel="canonical" href="${URL_}">
<meta name="theme-color" content="#000000">
<meta property="og:type" content="website">
<meta property="og:url" content="${URL_}">
<meta property="og:title" content="${TITLE}">
<meta property="og:description" content="${SAY}">
<meta property="og:image" content="${URL_}og.png">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" type="image/png" href="favicon.png">
<link rel="apple-touch-icon" href="apple-touch-icon.png">
<link rel="preload" href="fonts/jost.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="site.css">
<script src="app.js" defer></script>
</head>
<body>
<div id="site">${body}</div>
</body>
</html>
`);
W('public/licenses.txt', 'This website uses:\n\nPreact, https://preactjs.com\n\n' + R('node_modules/preact/LICENSE', 'utf8') + '\n\nJost*, https://github.com/indestructible-type/Jost\n\n' + R('build/jost-license.txt', 'utf8'));
