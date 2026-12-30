---
version: alpha
name: Tiny Assets Blood
color-scheme: dark
colors:
  primary: "#DC1F3A"
  primary-hover: "#B21831"
  secondary: "#5A2236"
  background: "#0A0A0A"
  surface: "#141414"
  raised: "#1B1B1B"
  outline: "#262626"
  on-surface: "#979797"
  surface-bright: "#FFFFFF"
  on-primary: "#FFFFFF"
  accent: "#E0354E"
  error: "#DC1F3A"
typography:
  family: JetBrains Mono
  fallback: macOS system monospace
  title: 22
  section: 16
  body: 15
  metadata: 13
spacing: [4, 8, 16, 24, 32, 48]
rounded:
  control: 8
  row: 0
  card: 12
  drop: 16
---

# Tiny Assets

Blood is the only appearance of the native macOS app. The supplied Linear design study informs the spacing, surface hierarchy and restrained use of accent color. The [Blood reference](https://uiuxskills.com/library/blood) defines the dark palette and monospace type. Linear's lavender and the previous green theme are retired.

## Colors and depth

Use the black canvas for the workspace and dark gray for the sidebar, cards and table. Separate adjacent rows with a one-point outline. Keep surfaces flat. Round tabs, buttons and fields to 8 pt, cards to 12 pt and drop targets to 16 pt. Use a circular switch thumb. Keep table rows flush so separators stay continuous. Glass remains opt-in and must respect Reduce Transparency and Increase Contrast.

Use red for the primary action, active switches and brand details. Use burgundy for selected tabs, selected segments and the macOS icon tile. Hovered tabs use the neutral outline color so selection remains distinct. Pair errors with a localized description. Use white on the primary button and selected burgundy surfaces for contrast.

## Typography and layout

Use JetBrains Mono when installed and the native monospaced font otherwise. Let AppKit choose fallback glyphs for Japanese. Body text is 15 pt. Use medium weight for controls and bold for headings. Keep labels readable in Vietnamese, English and Japanese. Allow long labels to wrap. Truncate paths in the middle only when their full value is accessible.

Use a four-point spacing grid, 24 pt outer margins and 16 pt panel padding. Keep window controls, menus, file pickers and keyboard shortcuts native. Keep the three native window buttons at the top left. Place actions directly in the content area without a separate title bar. Use the red dinosaur on the menu bar and floating drop target. Finder and Dock share the burgundy app icon.

## Components

[shadcn Base UI](https://ui.shadcn.com/docs/components) supplies interaction patterns. Blood supplies the component palette, sidebar model, disclosure state, table geometry and settings schema. AppKit renders the controls and handles input, focus and accessibility.

| Pattern | Tiny Assets behavior |
| --- | --- |
| [Sidebar](https://ui.shadcn.com/docs/components/base/sidebar) | Each icon and label form one target. Keep hover, selection and focus distinguishable. |
| [Table](https://ui.shadcn.com/docs/components/base/table) | Align name, activity and local time. Give extra horizontal space to the name. |
| [Collapsible](https://ui.shadcn.com/docs/components/base/collapsible) | Press a row to expand its details. Press it again to collapse. Only one event opens at a time. Keep paths selectable. |
| [Field](https://ui.shadcn.com/docs/components/base/field) | Align labels and controls. Keep native menus and secure text fields. |
| [Toggle Group](https://ui.shadcn.com/docs/components/base/toggle-group) | Indicate the current compression level with burgundy fill and a red outline. |
| [Switch](https://ui.shadcn.com/docs/components/base/switch) | Show state with both thumb position and track color. Preserve keyboard activation. |
| [Button](https://ui.shadcn.com/docs/components/base/button) | Use a single red primary action, outlined secondary actions and quiet icon buttons. Give icon-only controls localized names. |

## Implementation

- [Blood components](prototype/components.blood) and [form schema](prototype/settings.blood)
- [Settings and History](prototype/settings.m), [main window](prototype/native.m) and [drop target](prototype/corner.m)
- [macOS icon generator](scripts/packaging/icon.ts)
- [Native UI regression checks](prototype/test-ui.m)

Run `pnpm test:blood` and `pnpm qa:ui` after changing component behavior. Verify the fresh profile and migration from Classic, including saved compression settings.
