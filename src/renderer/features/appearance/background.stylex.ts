import { palette } from '../../lib/tokens.stylex';
import * as stylex from '@stylexjs/stylex';
import type { Settings } from '../../../shared/contracts';

type BackgroundSettings = Pick<Settings, 'backgroundStyle' | 'glassEnabled' | 'glassOpacity'>;
export function backgroundPaint(settings: BackgroundSettings | undefined, hud = false) {
  const requested = settings?.glassEnabled ? settings.glassOpacity / 100 : 1;
  const alpha = hud && settings?.glassEnabled ? .78 + .22 * requested : requested;
  return {
    image: settings?.backgroundStyle === 'solid' ? 'none' : `linear-gradient(35deg,rgba(30,57,50,${alpha}) 0%,rgba(43,81,72,${alpha}) 48%,rgba(0,98,65,${alpha}) 100%)`,
    color: settings?.backgroundStyle === 'solid' ? `rgba(30,57,50,${alpha})` : 'transparent',
    hudAlpha: alpha,
    chromeAlpha: .35 + .47 * (1 - requested) / .8,
    surfaceAlpha: .88 + .12 * requested,
  };
}

export const backgroundStyles = stylex.create({
  paint: (image: string, color: string) => ({
    backgroundImage: { default: image, '@media (prefers-reduced-transparency: reduce)': 'none', '@media (prefers-contrast: more)': 'none' },
    backgroundColor: { default: color, '@media (prefers-reduced-transparency: reduce)': palette.house, '@media (prefers-contrast: more)': palette.house },
  }),
});
