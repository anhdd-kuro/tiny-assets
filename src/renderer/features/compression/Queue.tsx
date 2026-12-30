import * as stylex from '@stylexjs/stylex';
import type { AppState, Job, Language } from '../../../shared/contracts';
import type { ActionRunner } from '../application/useAppState';
import type { Translator } from '../../../shared/localization';
import { controls } from '../../lib/controls.stylex';
import { originalTheme, theme } from '../../lib/theme.stylex';
import { formatReduction } from './formatting';
import { Icon } from '../../lib/Icon';

interface QueueProps { state: AppState; run: ActionRunner; t: Translator }
function bytes(value: number, language: Language) {
  if (!Number.isFinite(value) || value <= 0) return '0 B';
  const unit = Math.min(Math.floor(Math.log(value) / Math.log(1024)), 3);
  return `${new Intl.NumberFormat(language, { maximumFractionDigits: unit ? 1 : 0 }).format(value / 1024 ** unit)} ${['B', 'KB', 'MB', 'GB'][unit]}`;
}
function stats(jobs: Job[]) {
  const completed = jobs.filter((job) => job.state === 'completed');
  return {
    completed, failed: jobs.filter((job) => job.state === 'failed').length, pending: jobs.filter((job) => job.state === 'queued').length,
    saved: completed.reduce((sum, job) => sum + Math.max(0, job.result?.savedBytes ?? 0), 0),
    original: completed.reduce((sum, job) => sum + (job.result?.originalBytes || job.originalBytes), 0),
  };
}

export function Queue({ state, run, t }: QueueProps) {
  const summary = stats(state.jobs);
  return <>
    {state.jobs.length > 0 && <section {...stylex.props(styles.section)} aria-labelledby="queue-heading">
      <div {...stylex.props(styles.heading)}>
        <h2 id="queue-heading" {...stylex.props(styles.title)}>{t('queue.heading')} <span {...stylex.props(styles.count)}>{state.jobs.length}</span></h2>
        <div {...stylex.props(styles.actions)}>
          {summary.failed > 0 && <button type="button" {...stylex.props(controls.focus, styles.textButton)} onClick={() => void run(async () => {
            for (const job of state.jobs.filter((item) => item.state === 'failed')) await window.tinyPNG.retry(job.id);
          })}>{t('queue.retryAll')}</button>}
          <button type="button" {...stylex.props(controls.focus, styles.textButton)} disabled={!state.jobs.some((job) => job.state === 'completed' || job.state === 'failed')}
            onClick={() => void run(() => window.tinyPNG.clearFinished())}>{t('queue.clear')}</button>
        </div>
      </div>
      <ul {...stylex.props(styles.list)} aria-label={t('queue.list')}>
        {state.jobs.map((job) => <li key={job.id} {...stylex.props(styles.row)}>
          <span {...stylex.props(styles.fileIcon, job.state === 'failed' && styles.errorColor)}><Icon name="photo" size={16} /></span>
          <div {...stylex.props(styles.info)}>
            <div {...stylex.props(styles.nameLine)}><span {...stylex.props(styles.name)} title={job.source}>{job.name}</span>
              {job.result?.remoteLocation && <span {...stylex.props(styles.s3)} title={`${t('s3.uploaded')}: ${job.result.remoteLocation}`} aria-label={t('s3.uploaded')}>S3</span>}</div>
            {job.error && <p {...stylex.props(styles.error)}>{job.error}</p>}
          </div>
          <div {...stylex.props(styles.meta)}><span {...stylex.props(job.state === 'completed' && styles.strike)}>{bytes(job.originalBytes, state.settings.language)}</span>
            {job.result && <span {...stylex.props(styles.output)}>{bytes(job.result.outputBytes, state.settings.language)}</span>}</div>
          <div {...stylex.props(styles.result)}>
            {job.state === 'processing' ? <span {...stylex.props(styles.spinner)} role="status" aria-label={t(job.phase === 'uploading' ? 's3.uploading' : 'app.processing')} title={t(job.phase === 'uploading' ? 's3.uploading' : 'app.processing')} /> : job.result ?
              <span {...stylex.props(styles.saved)} title={job.result.skipped ? t('queue.noReduction') : undefined}>{job.result.skipped ? '—' : `−${formatReduction(job.result.originalBytes, job.result.outputBytes, state.settings.language)}%`}</span> :
              job.state === 'queued' ? <span {...stylex.props(styles.state)}>{t('queue.queued')}</span> : null}
          </div>
          <div {...stylex.props(styles.rowActions)}>
            {job.result && <button type="button" {...stylex.props(controls.focus, controls.icon, styles.action)} aria-label={t('queue.reveal', { name: job.name })} title={t('queue.revealShort')}
              onClick={() => void run(() => window.tinyPNG.reveal(job.result!.outputPath))}><Icon name="folder" size={16} /></button>}
            {job.state === 'failed' && <button type="button" {...stylex.props(controls.focus, controls.icon, styles.action)} aria-label={t('queue.retry', { name: job.name })} title={t('queue.retry', { name: job.name })}
              onClick={() => void run(() => window.tinyPNG.retry(job.id))}><Icon name="retry" size={16} /></button>}
            {job.state !== 'processing' && <button type="button" {...stylex.props(controls.focus, controls.icon, styles.action)} aria-label={t('queue.remove', { name: job.name })} title={t('queue.remove', { name: job.name })}
              onClick={() => void run(() => window.tinyPNG.remove(job.id))}><Icon name="close" size={15} /></button>}
          </div>
        </li>)}
      </ul>
    </section>}
    <div {...stylex.props(controls.hidden)} role="status" aria-live="polite" aria-atomic="true">{t('queue.announcement', { done: summary.completed.length, failed: summary.failed, pending: summary.pending })}</div>
  </>;
}

export function QueueFooter({ state, run, t, glass = false, chromeAlpha = .35 }: QueueProps & { glass?: boolean; chromeAlpha?: number }) {
  const summary = stats(state.jobs);
  const hasCompleted = summary.completed.length > 0;
  const primary = state.jobs.some((job) => job.state === 'processing' && job.phase === 'uploading') ? t('s3.uploading') : hasCompleted ? t('queue.saved', { size: bytes(summary.saved, state.settings.language) }) : state.isProcessing ? t('app.processing') : summary.failed ? t('app.errorCount', { count: summary.failed }) : t('queue.ready');
  const button = state.isProcessing ? t(state.paused ? 'queue.pausing' : 'queue.pause') : summary.pending ? t('queue.compress', { count: summary.pending }) : '';
  if (!state.jobs.length) return null;
  return <footer {...stylex.props(styles.footer, originalTheme, glass && styles.glassChrome(`rgba(18,43,35,${chromeAlpha})`))}>
    <div {...stylex.props(styles.summary)}><strong {...stylex.props(styles.summaryTitle)}>{primary}</strong>
      {state.settings.overwrite && <span {...stylex.props(styles.overwrite)}><Icon name="warning" size={14} />{t('settings.overwriteWarning')}</span>}
      {hasCompleted && <span {...stylex.props(styles.summaryMeta)}>{t('queue.completed', { count: summary.completed.length, percent: formatReduction(summary.original, summary.original - summary.saved, state.settings.language) })}</span>}</div>
    {(state.isProcessing || summary.pending > 0) && <button type="button" {...stylex.props(controls.focus, controls.button, styles.primary)} disabled={state.isProcessing && state.paused} onClick={() => void run(() => state.isProcessing ? window.tinyPNG.pause() : window.tinyPNG.resume())}>{button}</button>}
  </footer>;
}

const spin = stylex.keyframes({ to: { transform: 'rotate(360deg)' } });
const styles = stylex.create({
  section: { margin: 0 }, heading: { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 'var(--space-3)', marginBottom: 'var(--space-2)' },
  title: { fontSize: 'var(--text-ui)', fontWeight: 600, margin: 0, color: theme.accent }, count: { paddingInline: 'var(--space-2)', paddingBlock: 2, borderRadius: 'var(--radius-pill)', backgroundColor: theme.accentTint, fontWeight: 600, marginLeft: 5, fontVariantNumeric: 'tabular-nums' },
  actions: { display: 'flex', gap: 'var(--space-3)' }, textButton: { borderWidth: 0, borderStyle: 'solid', borderColor: 'transparent', paddingBlock: 5, paddingInline: 'var(--space-2)', backgroundColor: { default: 'transparent', ':hover': theme.accentTint, ':active': theme.controlPressed }, borderRadius: 'var(--radius-pill)', fontSize: 'var(--text-caption)', color: { default: theme.secondary, ':hover': theme.text } },
  list: { listStyle: 'none', padding: 0, margin: 0, borderTopWidth: 1, borderTopStyle: 'solid', borderTopColor: theme.separator },
  row: { display: 'grid', gridTemplateColumns: { default: '16px minmax(0,1fr) 144px 56px 92px', '@media (max-width: 740px)': '16px minmax(0,1fr) 124px 48px 92px' }, alignItems: 'center', gap: 'var(--space-2)', paddingBlock: 'var(--space-2)', paddingInline: 0, minHeight: 44, borderBottomWidth: 1, borderBottomStyle: 'solid', borderBottomColor: theme.separator },
  fileIcon: { display: 'flex', alignItems: 'center', color: theme.accent }, errorColor: { color: theme.danger },
  info: { minWidth: 0 }, nameLine: { display: 'flex', alignItems: 'center', gap: 'var(--space-2)', minWidth: 0 }, name: { display: 'block', fontSize: 'var(--text-ui)', fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', lineHeight: 1.5 },
  meta: { display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: 'var(--space-2)', fontSize: 'var(--text-caption)', color: theme.secondary, fontVariantNumeric: 'tabular-nums', whiteSpace: 'nowrap' }, strike: { textDecoration: 'line-through' }, output: { color: theme.text },
  error: { fontSize: 'var(--text-caption)', lineHeight: 1.5, color: theme.danger, overflowWrap: 'anywhere', marginTop: 'var(--space-1)', marginBottom: 0 },
  result: { display: 'flex', alignItems: 'center', justifyContent: 'flex-end', minWidth: 0 }, saved: { color: theme.success, fontSize: 'var(--text-ui)', fontWeight: 550, fontVariantNumeric: 'tabular-nums' },
  s3: { fontSize: 'var(--text-caption)', color: theme.secondary, fontWeight: 500, flexShrink: 0 }, rowActions: { display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: 'var(--space-1)' }, action: { width: 28, height: 28 },
  state: { fontSize: 'var(--text-caption)', color: theme.secondary }, spinner: { width: 14, height: 14, borderWidth: 1.5, borderStyle: 'solid', borderColor: theme.border, borderTopColor: theme.secondary, borderRadius: '50%', animationName: { default: spin, '@media (prefers-reduced-motion: reduce)': 'none' }, animationDuration: '.8s', animationTimingFunction: 'linear', animationIterationCount: 'infinite' },
  footer: { color: theme.text, display: 'flex', alignItems: 'center', gap: 'var(--space-3)', minHeight: 56, paddingBlock: 'var(--space-2)', paddingInline: 'var(--space-3)', backgroundColor: theme.toolbar, borderTopWidth: 1, borderTopStyle: 'solid', borderTopColor: theme.separator, flexShrink: 0 },
  glassChrome: (color: string) => ({ boxShadow: 'inset 0 1px rgba(255,255,255,.12)', backgroundColor: { default: color, '@media (prefers-reduced-transparency: reduce)': 'var(--color-house)', '@media (prefers-contrast: more)': 'var(--color-house)' }, backdropFilter: { default: 'blur(24px)', '@media (prefers-reduced-transparency: reduce)': 'none', '@media (prefers-contrast: more)': 'none' } }),
  overwrite: { display: 'flex', alignItems: 'center', gap: 'var(--space-2)', color: theme.danger, fontSize: 'var(--text-caption)', lineHeight: 1.5 },
  summary: { display: 'flex', flexDirection: 'column', gap: 'var(--space-1)', minWidth: 0 }, summaryTitle: { fontSize: 'var(--text-ui)', fontWeight: 550 }, summaryMeta: { fontSize: 'var(--text-caption)', color: theme.secondary },
  primary: { marginLeft: 'auto', paddingBlock: 7, paddingInline: 'var(--space-3)', fontSize: 'var(--text-body)', fontWeight: 600, minHeight: 36, whiteSpace: 'nowrap', color: theme.primaryText, borderColor: 'transparent', backgroundColor: { default: theme.accent, ':hover': theme.accentHover, ':active': theme.accentPressed } },
});
