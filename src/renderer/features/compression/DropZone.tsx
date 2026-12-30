import { leading, palette, spacing, typography } from '../../lib/tokens.stylex';
import * as stylex from '@stylexjs/stylex';
import type { ActionRunner } from '../application/useAppState';
import type { Translator } from '../../../shared/localization';
import { Icon } from '../../lib/Icon';
import { controls } from '../../lib/controls.stylex';
import { theme } from '../../lib/theme.stylex';

export function DropZone({ run, t, targeted, overwrite }: { run: ActionRunner; t: Translator; targeted: boolean; overwrite: boolean }) {
  return <section {...stylex.props(styles.zone)} aria-label={t('drop.accessible')}>
    {overwrite && <p {...stylex.props(styles.overwrite)}><Icon name="warning" size={16} />{t('settings.overwriteWarning')}</p>}
    <svg {...stylex.props(styles.icon)} viewBox="0 0 48 48" fill="none" aria-hidden="true">
      <path d="M24 5v24m-8-8 8 8 8-8M9 28v10a4 4 0 0 0 4 4h22a4 4 0 0 0 4-4V28" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
    <span {...stylex.props(controls.pageHeading)}>{t(targeted ? 'drop.active' : 'drop.prompt')}</span>
    <button type="button" {...stylex.props(controls.focus, controls.button, styles.choose)} onClick={() => void run(() => window.tinyPNG.chooseFiles())}>
      {t('app.addImages')}<kbd {...stylex.props(controls.shortcut)}>⌘O</kbd>
    </button>
  </section>;
}

const styles = stylex.create({
  zone: { display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: spacing.md, width: '100%', maxWidth: 440, minHeight: 240, padding: spacing.lg, color: theme.text },
  icon: { height: 56, width: 56, padding: 12, borderRadius: '50%', backgroundColor: `light-dark(${palette.mint},${palette.uplift})`, color: `light-dark(${palette.brand},${palette.mint})` },
  choose: { minHeight: 36, fontSize: typography.body, paddingBlock: 7, paddingInline: spacing.md, color: theme.primaryText, borderColor: 'transparent', backgroundColor: { default: theme.accent, ':hover': theme.accentHover, ':active': theme.accentPressed } },
  overwrite: { display: 'flex', alignItems: 'center', gap: spacing.sm, margin: 0, color: theme.danger, fontSize: typography.ui, lineHeight: leading.normal },
});
