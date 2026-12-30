import * as stylex from '@stylexjs/stylex';

export const fonts = stylex.defineVars({
  sans: 'SoDoSans, "Helvetica Neue", Helvetica, Arial, sans-serif',
});

export const palette = stylex.defineVars({
  brand: '#006241',
  accent: '#00754a',
  house: '#1e3932',
  uplift: '#2b5148',
  mint: '#d4e9e2',
  cream: '#f2f0eb',
  ceramic: '#edebe9',
  error: '#c82014',
});

export const typography = stylex.defineVars({
  caption: '.8125rem',
  ui: '.875rem',
  body: '1rem',
  title: '1.1875rem',
  heading: '1.5rem',
  hero: '2.8125rem',
  jumbo: '3.625rem',
  display: '5rem',
});

export const tracking = stylex.defineVars({
  normal: '-.01rem',
  loose: '.1em',
  looser: '.15em',
});

export const leading = stylex.defineVars({
  normal: '1.5',
  compact: '1.2',
});

export const spacing = stylex.defineVars({
  xs: '.25rem',
  sm: '.5rem',
  md: '1rem',
  lg: '1.5rem',
  xl: '2rem',
  '2xl': '2.5rem',
  '3xl': '3rem',
  '4xl': '3.5rem',
  '5xl': '4rem',
});

export const radius = stylex.defineVars({
  card: '12px',
  pill: '50px',
});

export const shadows = stylex.defineVars({
  card: '0 0 .5px rgba(0,0,0,.14), 0 1px 1px rgba(0,0,0,.24)',
  nav: '0 1px 3px rgba(0,0,0,.1), 0 2px 2px rgba(0,0,0,.06), 0 0 2px rgba(0,0,0,.07)',
});
