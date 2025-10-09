# BrightSign HD1025 Deployment Audit & Checklist

## 1. Platform snapshot
- **Target hardware** – BrightSign HD1025 (HD3 series) delivers 1080p60 playback with a quad-core ARM CPU, VideoCore GPU, and ~1 GB of RAM. The HTML engine ships with Chromium 72 and BrightSign OS 8/9, omitting progressive web app features such as service workers, smooth scroll animations, and native `loading="lazy"`.
- **Launch model** – The kiosk boots `autorun.brs` which instantiates an `roHtmlWidget`, so every HTML asset is read from the player’s storage volume rather than an external server.【F:autorun.brs†L1-L4】

## 2. Application readiness summary
- **Service worker-free build path** – `prepare_hd1025_package.sh` removes the `navigator.serviceWorker.register` block from `index.html`, confirms the reference is gone, and outputs a staging build without `sw-manifest.json`, preventing unsupported API calls on device.【F:prepare_hd1025_package.sh†L112-L146】
- **Offline typography** – The packaging script can download Cinzel WOFF2 assets, emit a local `@font-face` stylesheet, and rewrite every HTML entry point to target the bundled font files instead of Google Fonts so BrightSign renders consistently offline.【F:prepare_hd1025_package.sh†L148-L193】
- **Gallery performance tuning** – Construction and launch galleries now enqueue images through a capped queue (`MAX_CONCURRENT = 6`), load an initial batch eagerly, and rely on `IntersectionObserver` to lazy-load the rest, reducing CPU spikes on HD1025’s Chromium build while keeping Isotope layouts updated smoothly.【F:Components/GalleryConstructionIsotope.js†L61-L126】【F:Components/GalleryLancementIsotope.js†L61-L126】
- **Localization cache** – Gallery controllers reuse cached translation payloads and normalise category keys so BrightSign’s slower storage is hit once per session rather than on every filter change.【F:Components/GalleryConstructionIsotope.js†L28-L59】【F:Components/GalleryLancementIsotope.js†L28-L59】

## 3. Compatibility notes & mitigations
1. **Smooth scrolling** – Calls to `window.scrollTo({ behavior: "smooth" })` degrade to instant jumps on Chromium 72. Behaviour is acceptable but lacks animation.【F:Components/GalleryConstructionIsotope.js†L143-L158】 If touch testing shows confusion, swap for manual tweens or disable the option when packaging.
2. **Native lazy loading** – Although `<img loading="lazy">` is ignored on Chromium 72, the custom queue/observer keeps loading sequential. Retain the attribute for modern browsers; it’s harmless on BrightSign.【F:Components/GalleryConstructionIsotope.js†L43-L126】
3. **Memory footprint** – Galleries reference hundreds of `.webp` files. Use the deployment report (section 4) and on-device diagnostics to confirm memory stays below ~70 % while switching filters. Consider splitting categories or downscaling images if spikes occur.

## 4. Packaging workflow (`prepare_hd1025_package.sh`)
1. **Run the script** from the repository root: `./prepare_hd1025_package.sh` (add `--skip-font-download` when offline, `--no-zip` to leave an unpacked staging folder for direct SD copy). The script verifies dependencies, stages assets, sanitises HTML, optionally bundles fonts, and produces `dist/titanic-hd1025-package.zip`.
2. **Deployment report** – The script now emits `dist/hd1025-package-report.txt` with file counts, total footprint, and a check that no HTML files reference service workers. Review the JSON before copying the build.【F:prepare_hd1025_package.sh†L197-L238】
3. **Checklist** – `README-HD1025.txt` inside the staging output summarises pre-flight checks for the operator (fonts present, layout validation against Chromium 72, diagnostic monitoring).【F:prepare_hd1025_package.sh†L202-L216】

## 5. Validation plan on hardware
- **Preflight on desktop** – Launch `index.html` in Chrome with a BrightSign HD profile (e.g., `--user-agent="BrightSign/8.2"`) to ensure layout integrity and confirm fonts resolve from the bundled path.
- **Copy to SD/USB** – Either unzip `titanic-hd1025-package.zip` or use the `--no-zip` option and copy the staging folder contents to the root of the storage media.
- **Runtime checks** – On first boot, browse each gallery and passenger screen. Monitor the Diagnostic Web Server → Status page for CPU and memory usage while filters animate. Expect short bursts under 60 % CPU thanks to the capped image queue.
- **Post-deployment logs** – After a full interaction session, pull `/sd/diag.txt` to confirm the console remains free of service worker or font-loading errors.

## 6. Outstanding considerations
- **Image optimisation** – If the deployment report shows several gigabytes of assets or HD1025 exhibits frame drops, recompress `.webp` assets (target < 1920 px width) or split galleries per decade/phase.
- **Future localisation** – Passenger JSON files embed Dutch translations directly; ensure any future automation scripts update the enriched `index.json` map alongside individual passenger files.【F:Assets/Data/split_passengers/index.json†L1-L1488】
- **BrightAuthor presentation** – When scheduling in BrightAuthor:connected, configure HTML5 State > Graphics plane to 1920×1080 and disable GPU-accelerated transitions to keep Isotope animations stable on HD1025.
