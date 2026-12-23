import { h, render } from 'preact';
import Site from './gen/Site.js';
const root = document.getElementById('site');
root.textContent = '';
render(h(Site, {}), root);
// The shop inside the demo has links of its own: they stay in the demo
document.addEventListener('click', (e) => { const l = e.target.closest && e.target.closest('.sa a[href^="#"]'); if (l) e.preventDefault(); });
