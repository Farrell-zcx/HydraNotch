# HydraNotch Design System and Architecture (v1.4 Custom Hydra Brand, Lyrics & Per-App Audio Tap)

Reading this as: native macOS notch utility overlay and companion workspace for MacBook Air M5 users, matching Gliese single-row header ergonomics, custom transparent Hydra branding, universal synced lyrics, and independent CoreAudio Process Tap per-app audio mixing, dial ENERGY 2 / RHYTHM 2 / MOTION 2.

## Owner Direction Updates (R-37)
- **Gliese-Parity Single-Row Header (`640pt` wide, `168 to 196pt` tall):** Eliminates redundant dual-row chrome by placing the 8-tab compact capsule rail on the left of the physical `179pt` camera notch and the Live Battery Pill + quick utility actions (`HydraShot`, `Settings`, `Pin`, `Close`) on the right.
- **Gliese-Parity Practical Audio Tab:** Uses custom slim pill sliders (`HydraSleekSlider`), inline 1-click CoreAudio Output & Input device menus, and a dedicated right-hand Active Audio Apps list with real app icons, Spotify/Music sliders, and click-to-focus.
- **Dynamic UI Themes (Not Locked to Green):** Supports 7 WCAG AA verified accent presets (`Gliese Mono` default, `System macOS`, `Ocean Sky`, `Cobalt Indigo`, `Emerald Jade`, `Warm Amber`, `Coral Rose`) and 3 notch surfaces (`Obsidian Glass`, `Gliese Black`, `Frosted Frost`).
- **Owner-Selected Settings Innovations:**
  1. **Hide from Screen Recording:** Sets `NSPanel.sharingType = .none` live.
  2. **Live Wing Width (`0.3 to 1.2 cm`) & Hover Delay (`0.05 to 0.60 s`) Sliders:** Adjusts collapsed bezel wings (default `0.5 cm` = `229 x 32pt`) and hover responsiveness live.
  3. **Live Battery Pill (`IOKit.ps`):** Real-time battery percentage, charging bolt, and low-power indicators in the open notch header and optional closed right wing.
- **2-Line Below-Notch Floating Running Lyrics:** Music tab defaults to a full-bezel player without right-hand lyrics; pressing the Lyrics icon (`captions.bubble`) reveals synced lyrics inside the right side of the expanded bezel (`-1s`/`+1s` nudge included), and moving the cursor away from the notch smoothly hands off to a click-through 2-line upward-scrolling ticker (`400 x 54pt`) positioned `6pt` below the physical `32pt` camera cutout (inferring browser elapsed time & LRCLIB duration when `elapsedTime` is omitted by Gecko/Zen).
- **Non-Stealing Key Focus & Cooperative Restoration:** `HydraNotchPanel` uses `becomesKeyOnlyIfNeeded = true`, restricts `canBecomeKey` strictly to text-input tabs (`Todo`, `Board`, `Ketik`), and restores activation cleanly to the last external app via `NSApp.yieldActivation(to:)` when collapsed or closed.

## Palette and Contrast (WCAG AA Verified Over Worst-Case Bright Glass `#404347` & Light Frost `#E8ECF2`)
- **Gliese Mono:** `#0D1014` on `#F8FAFC` (18.22:1), `#F8FAFC` on `#404347` (9.50:1), `#FFFFFF` on `#111827` (17.74:1).
- **Ocean Sky:** `#082F49` on `#38BDF8` (6.48:1), `#7DD3FC` on `#404347` (5.96:1), `#FFFFFF` on `#0369A1` (5.93:1).
- **Cobalt Indigo:** `#FFFFFF` on `#4F46E5` (6.29:1), `#C7D2FE` on `#404347` (6.67:1), `#FFFFFF` on `#4338CA` (7.90:1).
- **Emerald Jade:** `#0D1014` on `#34D399` (9.92:1), `#6EE7B7` on `#404347` (6.52:1), `#FFFFFF` on `#047857` (5.48:1).
- **Warm Amber:** `#1C1917` on `#FBBF24` (10.48:1), `#FDE68A` on `#404347` (7.98:1), `#FFFFFF` on `#B45309` (5.02:1).
- **Coral Rose:** `#FFFFFF` on `#BE123C` (6.29:1), `#FDA4AF` on `#404347` (5.26:1).
- **Frosted Frost Light Surface:** `#111827` primary (14.96:1) and `#374151` secondary (8.69:1) over `#E8ECF2`.

## One-Line Reasons (R-31)
- **Why single-row header flanking the `179pt` camera notch:** Removes 36pt of wasted vertical chrome so the Audio and Media drawers open compactly right under the camera bezel like Gliese.
- **Why custom `HydraSleekSlider` instead of default `NSSlider`:** Eliminates the bulky macOS circular thumb seen in earlier screenshots for a clean horizontal fill bar matching Gliese.
- **Why `Gliese Mono` as default with 6 selectable color presets:** Removes forced green bias while keeping every theme WCAG AA compliant across dark glass, OLED black, and light frost.
