import { leading, palette, radius, shadows, spacing, typography } from './lib/tokens.stylex';
import { useEffect } from 'react';
import { createRoot } from 'react-dom/client';
import * as stylex from '@stylexjs/stylex';
import { useAppState } from './features/application/useAppState';
import { backgroundPaint, backgroundStyles } from './features/appearance/background.stylex';
import { useFileDrop } from './features/compression/useFileDrop';
import { DropZone } from './features/compression/DropZone';
import { Queue, QueueFooter } from './features/compression/Queue';
import { WatchStatus } from './features/folder-watch/WatchControls';
import { controls } from './lib/controls.stylex';
import { originalTheme, theme } from './lib/theme.stylex';
import { Icon } from './lib/Icon';
import './reset.css';
import { APP_NAME } from '../shared/app';
import dino from './assets/dino.png';

function App() {
  const { state, error, clearError, run, t } = useAppState();
  useEffect(() => { document.title = APP_NAME; }, []);
  const targeted = useFileDrop(run);
  const notice = error || state?.notice;
  const populated = !!state?.jobs.length;
  const glass = state?.settings.glassEnabled ?? false;
  const paint = backgroundPaint(state?.settings);
  return <div {...stylex.props(controls.base, styles.app, backgroundStyles.paint(paint.image, paint.color))}>
    <header {...stylex.props(styles.titlebar, originalTheme, glass && styles.glassChrome(`rgba(18,43,35,${paint.chromeAlpha})`))} data-window-drag>
      <div {...stylex.props(styles.brand)}>
        <img src={dino} alt={t('app.mascot')} {...stylex.props(styles.mascot)} draggable={false} />
        <h1 {...stylex.props(styles.heading)}>{APP_NAME}</h1>
      </div>
      <div {...stylex.props(styles.titleActions)}>
        {populated && <button type="button" {...stylex.props(controls.focus, controls.icon)} aria-label={t('app.addImages')} title={`${t('app.addImages')} (⌘O)`} onClick={() => void run(() => window.tinyPNG.chooseFiles())}><Icon name="plus" size={16} /></button>}
        {state && <WatchStatus state={state} t={t} openSettings={() => void run(() => window.tinyPNG.openSettings('automation'))} />}
        <button type="button" {...stylex.props(controls.focus, controls.icon)} aria-label={t('settings.heading')} title={`${t('settings.heading')} (⌘,)`} onClick={() => void run(() => window.tinyPNG.openSettings())}><Icon name="settings" size={16} /></button>
      </div>
    </header>
    <main {...stylex.props(styles.workspace, !populated && styles.empty, glass && styles.glassWorkspace(paint.surfaceAlpha), targeted && styles.targeted)}>
      {!populated && <DropZone run={run} t={t} targeted={targeted} overwrite={state?.settings.overwrite ?? false} />}
      {state && <Queue state={state} run={run} t={t} />}
    </main>
    {notice && <div {...stylex.props(styles.notice)} role="alert"><span>{notice}</span><button type="button" {...stylex.props(controls.focus, controls.icon)} aria-label={t('common.close')}
      onClick={() => { clearError(); void run(() => window.tinyPNG.dismissNotice()); }}><Icon name="close" size={16} /></button></div>}
    {state && <QueueFooter state={state} run={run} t={t} glass={glass} chromeAlpha={paint.chromeAlpha} />}
  </div>;
}

const styles = stylex.create({
  app: { height: '100%', display: 'flex', flexDirection: 'column', color: theme.text, fontSize: typography.ui, lineHeight: leading.normal },
  titlebar: { boxShadow: shadows.nav, height: 52, flexShrink: 0, display: 'flex', alignItems: 'center', gap: spacing.md, paddingLeft: 82, paddingRight: spacing.md, color: theme.text, backgroundColor: theme.toolbar, borderBottomWidth: 1, borderBottomStyle: 'solid', borderBottomColor: 'rgba(255,255,255,.1)' },
  glassChrome: (color: string) => ({ boxShadow: 'inset 0 1px rgba(255,255,255,.12)', backgroundColor: { default: color, '@media (prefers-reduced-transparency: reduce)': palette.house, '@media (prefers-contrast: more)': palette.house }, backdropFilter: { default: 'blur(24px)', '@media (prefers-reduced-transparency: reduce)': 'none', '@media (prefers-contrast: more)': 'none' } }),
  brand: { display: 'flex', alignItems: 'center', gap: spacing.sm, minWidth: 0 },
  mascot: { width: 28, height: 28, objectFit: 'contain' },
  heading: { fontSize: typography.title, letterSpacing: '-.16px', fontWeight: 600, lineHeight: leading.compact, margin: 0, whiteSpace: 'nowrap' },
  titleActions: { marginLeft: 'auto', display: 'flex', alignItems: 'center', gap: spacing.sm },
  workspace: { overflowY: 'auto', flexGrow: 1, flexShrink: 1, flexBasis: 0, minHeight: 0, margin: spacing.md, padding: spacing.md, borderWidth: 1, borderStyle: 'solid', borderColor: 'transparent', borderRadius: radius.card, color: theme.text, backgroundColor: theme.surface, boxShadow: shadows.card, scrollbarGutter: 'stable' },
  glassWorkspace: (alpha: number) => ({ backgroundColor: { default: `light-dark(rgba(242,240,235,${alpha}),rgba(20,41,35,${alpha}))`, '@media (prefers-reduced-transparency: reduce)': theme.canvas, '@media (prefers-contrast: more)': theme.canvas } }),
  empty: { display: 'flex', flexDirection: 'column', justifyContent: 'center', alignItems: 'center', scrollbarGutter: 'auto', backgroundColor: theme.canvas },
  targeted: { outlineStyle: 'dashed', outlineWidth: 2, outlineOffset: -8, outlineColor: theme.accent },
  notice: { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: spacing.sm, paddingBlock: spacing.sm, paddingInline: spacing.md, backgroundColor: theme.dangerBackground, color: theme.danger, fontSize: typography.ui, lineHeight: leading.normal, borderTopWidth: 1, borderTopStyle: 'solid', borderTopColor: theme.separator },
});

createRoot(document.getElementById('root')!).render(<App />);
