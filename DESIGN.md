# HydraNotch Design System and Architecture (v1.5 Standalone Media, Live EQ, HydraShot Toolkit & System Monitor)

Reading this as: native macOS notch utility overlay and companion workspace for Apple Silicon MacBook users, matching Gliese single-row header ergonomics, custom transparent Hydra branding, standalone universal synced lyrics, single-owner CoreAudio Process Tap per-app audio mixing + live equalizer, HydraShot QR/OCR/Color Picker, and compact unprivileged System & Agent Monitor, dial ENERGY 2 / RHYTHM 2 / MOTION 2.

## Owner Direction Updates (R-37)
- **Gliese-Parity Single-Row Header (`640pt` wide, `168 to 196pt` tall):** Places the 8-tab compact capsule rail (`Musik`, `Audio`, `Fokus`, `To-Do`, `Board`, `Cermin`, `Jadwal`, `Sistem`) with modular Settings visibility toggles on the left of the physical `179pt` camera notch, and the Live Battery Pill + quick utility actions (`HydraShot` with QR/Color Picker menu, `Settings`, `Pin`, `Close`) on the right.
- **Standalone Media & Single-Owner Live Equalizer:** Hybrid 3-tier Now Playing provider (`media-control` if installed -> bundled Perl + `MediaRemote` bridge -> event-driven `NSDistributedNotificationCenter` + AppleScript + Zen window-title fallback -> CoreAudio active process). Opt-in Live Equalizer (`liveEqualizerEnabled`, default OFF) coordinates inside `ProcessAudioTapEngine` so an active mixer tap reuses its post-gain IOProc samples while unmixed apps use 1 passive `.unmuted` tap-only aggregate device with 2.5s pause teardown and an isolated `AudioSpectrumStore` (20 Hz GPU-only `scaleEffect`, zero `AppState` redraws).
- **HydraShot Toolkit (Annotate + OCR + QR + Color Picker):** Adds Vision `VNDetectBarcodesRequest` with strict `http`/`https` URL validation, standalone desktop `NSColorSampler` HEX/RGB capture, in-editor `ShotTool.eyedropper` with a 9x9 pixel magnifying loupe, and a unified 3-mode right inspector (`OCR | QR | Warna`).
- **Compact Apple Silicon System & Agent Monitor (`Sistem` tab):** Unprivileged `host_processor_info` (+ `vm_deallocate`), `host_statistics64`, `ProcessInfo.thermalState` (+ optional `AppleSmartBattery` temperature), on-demand Darwin `libproc` + `KERN_PROCARGS2` CLI/dev server detection polling every 3s only when expanded on `.monitor`, and a bounded 30s structural `task-*.log` watchdog (default 5 MB or >= 1 MB/30s rapid growth, never touching `.db` files, safe `truncate -s 0` copy & Finder reveal).
- **Gliese-Parity Practical Audio Tab:** Uses custom slim pill sliders (`HydraSleekSlider`), inline 1-click CoreAudio Output & Input device menus, and a dedicated Active Audio Apps grid with real app icons and independent CoreAudio Process Tap sliders.
- **Dynamic UI Themes (Not Locked to Green):** Supports 7 WCAG AA verified accent presets (`Gliese Mono` default, `System macOS`, `Ocean Sky`, `Cobalt Indigo`, `Emerald Jade`, `Warm Amber`, `Coral Rose`) and 3 notch surfaces (`Obsidian Glass`, `Gliese Black`, `Frosted Frost`).
- **2-Line Below-Notch Floating Running Lyrics:** Music tab defaults to a full-bezel player; pressing the Lyrics icon (`captions.bubble`) reveals synced lyrics inside the right side of the expanded bezel (`-1s`/`+1s` nudge included), and moving the cursor away smoothly hands off to a click-through 2-line upward-scrolling ticker (`400 x 54pt`) positioned `6pt` below the physical `32pt` camera cutout.
- **Non-Stealing Key Focus & Cooperative Restoration:** `HydraNotchPanel` uses `becomesKeyOnlyIfNeeded = true`, restricts `canBecomeKey` strictly to text-input tabs (`Todo`, `Board`), and restores activation cleanly to the last external app via `NSApp.yieldActivation(to:)` when collapsed or closed.

## Palette and Contrast (WCAG AA Verified Over Worst-Case Bright Glass `#404347` & Light Frost `#E8ECF2`)
- **Gliese Mono:** `#0D1014` on `#F8FAFC` (18.22:1), `#F8FAFC` on `#404347` (9.50:1), `#FFFFFF` on `#111827` (17.74:1).
- **Ocean Sky:** `#082F49` on `#38BDF8` (6.48:1), `#7DD3FC` on `#404347` (5.96:1), `#FFFFFF` on `#0369A1` (5.93:1).
- **Cobalt Indigo:** `#FFFFFF` on `#4F46E5` (6.29:1), `#C7D2FE` on `#404347` (6.67:1), `#FFFFFF` on `#4338CA` (7.90:1).
- **Emerald Jade:** `#0D1014` on `#34D399` (9.92:1), `#6EE7B7` on `#404347` (6.52:1), `#FFFFFF` on `#047857` (5.48:1).
- **Warm Amber:** `#1C1917` on `#FBBF24` (10.48:1), `#FDE68A` on `#404347` (7.98:1), `#FFFFFF` on `#B45309` (5.02:1).
- **Coral Rose:** `#FFFFFF` on `#BE123C` (6.29:1), `#FDA4AF` on `#404347` (5.26:1).
- **Frosted Frost Light Surface:** `#111827` primary (14.96:1) and `#374151` secondary (8.69:1) over `#E8ECF2`.

## One-Line Reasons (R-31)
- **Why single-row header flanking the `179pt` camera notch:** Removes 36pt of wasted vertical chrome so drawers open compactly right under the camera bezel like Gliese.
- **Why custom `HydraSleekSlider` instead of default `NSSlider`:** Eliminates the bulky macOS circular thumb for a clean horizontal fill bar matching Gliese.
- **Why `Gliese Mono` as default with 6 selectable color presets:** Removes forced green bias while keeping every theme WCAG AA compliant across dark glass, OLED black, and light frost.
