import { h, Fragment as F, Component, isValidElement } from 'preact';
export { h, F };
// words from the logic sit in a span of their own: the style sheet counts on it
export const x = (v, svg) => v === null || v === undefined || typeof v === 'boolean' ? null : isValidElement(v) || Array.isArray(v) ? v : h(svg ? 'tspan' : 'span', { class: 'sc-interp' }, String(v));
export const t = (v) => (v === null || v === undefined ? '' : v);
export const e = (l, f) => (Array.isArray(l) ? l.map(f) : []);
export const c = (f) => { let v; return () => v || (v = f()); };
// A part's logic keeps its own state and sees a change at once; its host draws it a moment later
export class DCLogic {
  constructor(props) { this.props = props; this.state = {}; }
  setState(p, done) { this.state = { ...this.state, ...(typeof p === 'function' ? p(this.state) : p) }; this.host && this.host.forceUpdate(done); }
  forceUpdate() { this.host && this.host.forceUpdate(); }
  componentDidMount() {} componentDidUpdate() {} componentWillUnmount() {}
}
export const part = (Logic, tpl) => class extends Component {
  constructor(props) { super(props); this.logic = new Logic(props); this.logic.host = this; }
  componentDidMount() { this.logic.componentDidMount(); }
  componentDidUpdate(prev) { this.logic.componentDidUpdate(prev); }
  componentWillUnmount() { this.logic.componentWillUnmount(); }
  render(props) { this.logic.props = props; return tpl(this.logic.renderVals()); }
};
