import { h } from 'preact'; import { render } from 'preact-render-to-string'; import Site from './gen/Site.js';
console.log(render(h(Site, {})));
