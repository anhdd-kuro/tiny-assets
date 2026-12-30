import { fonts, leading, palette, radius, shadows, spacing, tracking, typography } from './tokens.stylex';
import * as stylex from '@stylexjs/stylex';
import { theme } from './theme.stylex';

export const controls = stylex.create({
  base: { fontFamily: fonts.sans, letterSpacing: tracking.normal },
  pageHeading: { fontSize: typography.heading, lineHeight: leading.normal, fontWeight: 600, letterSpacing: '-.16px', color: `light-dark(${palette.brand},${palette.cream})`, textAlign: 'center' },
  shortcut: { marginInlineStart: spacing.sm, fontFamily: 'inherit', fontSize: typography.caption, fontWeight: 400 },
  focus: { outlineStyle: { default: 'none', ':focus-visible': 'solid' }, outlineWidth: 3, outlineColor: theme.focus, outlineOffset: 1 },
  button: {
    color: theme.text, backgroundColor: { default: theme.control, ':hover': theme.controlHover, ':active': theme.controlPressed },
    borderWidth: 1, borderStyle: 'solid', borderColor: theme.border, borderRadius: radius.pill, paddingBlock: spacing.xs, paddingInline: spacing.md,
    fontSize: typography.ui, lineHeight: leading.compact, minHeight: 32, flexShrink: 0, fontWeight: 600,
    transform: { default: 'none', ':active:not(:disabled)': 'scale(.95)', '@media (prefers-reduced-motion: reduce)': { default: 'none', ':active:not(:disabled)': 'none' } },
    transitionProperty: 'transform, background-color', transitionDuration: { default: '.2s', '@media (prefers-reduced-motion: reduce)': '0s' }, justifySelf: 'end',
  },
  icon: {
    color: theme.secondary, borderWidth: 0, borderStyle: 'solid', borderColor: 'transparent', backgroundColor: { default: 'transparent', ':hover': theme.controlHover, ':active': theme.controlPressed },
    borderRadius: radius.pill, width: 28, height: 28, padding: 0, fontSize: 16, display: 'grid', placeItems: 'center',
  },
  field: {
    color: theme.text, backgroundColor: theme.control, borderWidth: 1, borderStyle: 'solid', borderColor: theme.border, borderRadius: 8,
    paddingBlock: spacing.xs, paddingInline: spacing.sm, height: 32, fontSize: typography.ui, width: 224, maxWidth: '100%',
  },
  row: { display: 'grid', gridTemplateColumns: 'minmax(0,1fr) 224px', alignItems: 'center', gap: spacing.md, fontSize: typography.ui, lineHeight: leading.normal, minHeight: 32, color: { default: theme.text, ':has(:disabled)': theme.disabledText } },
  section: { marginBottom: spacing.lg, padding: spacing.md, backgroundColor: theme.surface, borderRadius: radius.card, boxShadow: shadows.card, display: 'flex', flexDirection: 'column', gap: spacing.md },
  heading: { color: theme.accent, margin: 0, fontSize: typography.body, fontWeight: 600, lineHeight: leading.normal },
  pathRow: { display: 'flex', alignItems: 'center', gap: spacing.sm },
  path: { fontSize: typography.caption, color: theme.secondary, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', flexGrow: 1, flexShrink: 1, flexBasis: 0, minWidth: 0 },
  hidden: { position: 'absolute', width: 1, height: 1, overflow: 'hidden', clipPath: 'inset(50%)', whiteSpace: 'nowrap' },
});
