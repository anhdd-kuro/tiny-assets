import * as stylex from '@stylexjs/stylex';
import { theme } from './theme.stylex';

export const controls = stylex.create({
  focus: { outlineStyle: { default: 'none', ':focus-visible': 'solid' }, outlineWidth: 3, outlineColor: theme.focus, outlineOffset: 1 },
  button: {
    color: theme.text, backgroundColor: { default: theme.control, ':hover': theme.controlHover, ':active': theme.controlPressed },
    borderWidth: 1, borderStyle: 'solid', borderColor: theme.border, borderRadius: 'var(--radius-pill)', paddingBlock: 'var(--space-1)', paddingInline: 'var(--space-3)',
    fontSize: 'var(--text-ui)', lineHeight: 1.2, minHeight: 32, flexShrink: 0, fontWeight: 600,
    transform: { default: 'none', ':active:not(:disabled)': 'scale(.95)', '@media (prefers-reduced-motion: reduce)': { default: 'none', ':active:not(:disabled)': 'none' } },
    transitionProperty: 'transform, background-color', transitionDuration: { default: '.2s', '@media (prefers-reduced-motion: reduce)': '0s' }, justifySelf: 'end',
  },
  icon: {
    color: theme.secondary, borderWidth: 0, borderStyle: 'solid', borderColor: 'transparent', backgroundColor: { default: 'transparent', ':hover': theme.controlHover, ':active': theme.controlPressed },
    borderRadius: 'var(--radius-pill)', width: 28, height: 28, padding: 0, fontSize: 16, display: 'grid', placeItems: 'center',
  },
  field: {
    color: theme.text, backgroundColor: theme.control, borderWidth: 1, borderStyle: 'solid', borderColor: theme.border, borderRadius: 8,
    paddingBlock: 'var(--space-1)', paddingInline: 'var(--space-2)', height: 32, fontSize: 'var(--text-ui)', width: 224, maxWidth: '100%',
  },
  row: { display: 'grid', gridTemplateColumns: 'minmax(0,1fr) 224px', alignItems: 'center', gap: 'var(--space-3)', fontSize: 'var(--text-ui)', lineHeight: 1.5, minHeight: 32, color: { default: theme.text, ':has(:disabled)': theme.disabledText } },
  section: { marginBottom: 'var(--space-4)', padding: 'var(--space-3)', backgroundColor: theme.surface, borderRadius: 'var(--radius-card)', boxShadow: 'var(--shadow-card)', display: 'flex', flexDirection: 'column', gap: 'var(--space-3)' },
  heading: { color: theme.accent, margin: 0, fontSize: 'var(--text-body)', fontWeight: 600, lineHeight: 1.5 },
  pathRow: { display: 'flex', alignItems: 'center', gap: 'var(--space-2)' },
  path: { fontSize: 'var(--text-caption)', color: theme.secondary, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', flexGrow: 1, flexShrink: 1, flexBasis: 0, minWidth: 0 },
  hidden: { position: 'absolute', width: 1, height: 1, overflow: 'hidden', clipPath: 'inset(50%)', whiteSpace: 'nowrap' },
});
