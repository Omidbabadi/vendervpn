VenderVPN UI Overhaul Specification

Core Directive

Inspect ui-overhaul.webp in the repository root and extract its complete color palette, surface hierarchy, contrast ratios, typography mood, and component styling directly from the reference image. Apply that visual aesthetic across VenderVPN's UI without altering any underlying UX flows, navigation structure, or custom orb geometry.

Strict Preservation Rules (Do Not Change)

Orb Shape & Physics Untouched: Keep VenderVPN's existing animated orb widget (_WavyAiTalkingSpherePainter and its wave/face/mood animations) completely intact in shape, proportions, and interactive behavior. Only update the orb's color palette stops/glow tints so they harmonize naturally with the palette extracted from ui-overhaul.webp.

UX & Flows Untouched: Do not change user flows, screen navigation, Riverpod providers, Appwrite/3x-ui logic, or the tap-to-test-and-connect behavior.

Cloud vs. Local Node Separation Untouched: Preserve the existing Cloud Nodes (grouped by CloudLocationGroup) and Local Nodes (individual imported configs) tab separation and functionality.

Visual & Layout Reference Rules (Extract from ui-overhaul.webp)

Color Palette Extraction:

Sample the exact background canvas tones, ambient top gradient wash, elevated card surfaces, primary ink/button colors, muted secondary text colors, and soft pastel card fills directly from ui-overhaul.webp.

Build a clean light theme matching the reference image, and derive a balanced dark-mode counterpart using the same accent hues adapted for dark surfaces so theme switching continues to work cleanly.

Typography & Editorial Contrast:

Mirror the typographic contrast in ui-overhaul.webp: clean geometric sans-serif for UI labels and tabular telemetry/timers paired with an expressive italicized serif display style for key hero emphasis words.

Home Screen Styling:

Restyle the top bar, status pill, timer readout, selected-node quick card, 3-column telemetry/quota cards, and floating pill navigation bar to match the airy card surfaces, soft pastel fills, and high-contrast capsule controls seen in ui-overhaul.webp.

Keep the existing interactive orb centered as the primary connection control.

Nodes Screen & List Tiles:

Restyle the search bar, tab/filter pills, Fastest server banner card, grouped list container, and sticky bottom action pill button to match the third screen of ui-overhaul.webp.

List Tile Anatomy (CloudLocationTile & ConfigTile):

Group rows inside a clean rounded container card with subtle dividers, applying the reference's soft pastel fill highlight to the selected/connected row.

Leading circular flag avatar, bold primary title, muted secondary metadata subtitle.

Trailing multi-bar signal strength indicator + latency readout + circular radio/checkmark selection indicator matching ui-overhaul.webp.

Execution & Verification

Read CLAUDE.md, ARCHITECTURE.md, and inspect ui-overhaul.webp in the repository root.

Audit existing theme, color, text style, orb palette, home screen, bottom navigation, and node list widgets.

Apply the extracted visual styling across the app while strictly obeying the preservation rules above.

Run flutter analyze (and dart run build_runner build --delete-conflicting-outputs if any generated files are affected) and summarize the updated files.
