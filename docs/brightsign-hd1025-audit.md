# BrightSign HD1025 Readiness Audit

## 1. Platform recap
- **Target hardware**: BrightSign HD1025 (HD3 series) plays 1080p60 HTML5/graphics and H.265/H.264 video with a quad-core CPU and 1GB memory. The HTML engine is Chromium-based (BrightSign OS 8/9 ships with Chromium 72) and omits some progressive web app APIs, notably service workers and smooth scrolling options.
- **Deployment model**: The project launches via `roHtmlWidget` from `autorun.brs`, so every HTML asset is delivered locally from the BrightSign storage volume.【F:autorun.brs†L1-L4】

## 2. HTML/CSS/JS feature review

### 2.1 Service worker manifest
- `index.html` registers `sw-manifest.json` as a service worker manifest during `window.load`. BrightSign’s Chromium build does not expose the service worker API, so the registration promise will reject, and the huge pre-cache list (hundreds of `.webp` files) is never installed.【F:index.html†L8-L22】【F:sw-manifest.json†L1-L10】
- Action: gate the registration behind a capability test (`navigator.serviceWorker`) already exists, but consider removing or providing a BrightSign-specific build without the manifest to avoid needless console errors and startup delays.

### 2.2 Remote font dependency
- Every page loads the Cinzel font directly from Google Fonts. BrightSign players are commonly deployed offline, so the font request will fail and fall back to device serif fonts.【F:index.html†L8-L11】【F:PageAllPassengersBefore.html†L12-L16】【F:PageGalleryConstruction.html†L9-L12】
- Action: self-host the font files alongside the app or bake them into CSS via `@font-face` to guarantee deterministic typography.

### 2.3 Data loading & storage
- `AllPassengersControl.js` performs 125+ `fetch` calls in 24-item batches, caching the merged payload into `localStorage` with a 12-hour TTL.【F:Components/AllPassengersControl.js†L16-L144】 This is compatible with BrightSign’s persistent storage, but the cumulative JSON size will approach several megabytes.
- BrightSign’s file:// fetch implementation is synchronous per request. To keep interactivity responsive, retain batching and consider lowering `FETCH_BATCH_SIZE` (e.g., 12) to smooth CPU spikes if frame rate drops during initial load.

### 2.4 Smooth scrolling & lazy loading
- Several UI flows rely on `window.scrollTo({ behavior: "smooth" })`. BrightSign’s Chromium 72 build ignores the `behavior` option, so scrolling reverts to instantaneous jumps.【F:Components/GalleryConstructionIsotope.js†L66-L93】
- Image tags created for the galleries use `loading="lazy"`. Chromium 72 predates native lazy loading, so the attribute is ignored, and every image loads immediately.【F:Components/GalleryConstructionIsotope.js†L31-L43】
- Action: leave the API calls in place (they degrade gracefully) but avoid counting on the smooth animation or lazy loading to optimize performance. If needed, polyfill smooth scroll or implement manual intersection observers for viewport-based loading.

### 2.5 Heavy grid layout work
- The construction gallery instantiates Isotope and ImagesLoaded (both bundled locally) across hundreds of images, then animates each tile with staggered `setTimeout` calls.【F:PageGalleryConstruction.html†L23-L88】【F:Components/GalleryConstructionIsotope.js†L47-L158】 On the HD1025’s GPU, the combination of masonry layout, CSS transitions, and full-resolution `.webp` sources can reach the limits of the 1GB memory budget.
- Action: validate memory usage on device (Diagnostic Web Server → Status → Memory) while toggling filters. If peaks exceed ~70% RAM, downscale images or segment the galleries (e.g., pagination per category).

## 3. Assets & storage footprint
- `sw-manifest.json` enumerates every gallery image (~700 entries) for offline caching, which would exceed 1.5 GB if actually precached. Even though the service worker is skipped, the manifest still sits in storage and adds to update payload size.【F:sw-manifest.json†L1-L10】
- Action: replace the monolithic manifest with targeted asset bundles per experience (Deck, Gallery, Passengers) so updates remain small and easier to transfer over USB/SD.

## 4. BrightSign-specific validation checklist
1. **HTML engine profile** – Confirm the player runs BrightSign OS 8.2 or later so the Chromium engine matches the features expected by the app.
2. **Local font packaging** – Bundle Cinzel into `/Assets/fonts` and update CSS to use `@font-face`. Verify the font renders offline.
3. **Service worker fallback** – Remove or stub the registration in production builds to keep the JavaScript console clean for support diagnostics.
4. **JSON throughput** – Monitor CPU usage via the Diagnostic Web Server during initial passenger load. If spikes exceed 60%, reduce concurrent fetches or precompile combined JSON.
5. **Gallery stress test** – Load each gallery page, switch filters rapidly, and watch memory usage. Capture logs if crashes occur.
6. **Touch latency** – The HD1025 accepts HID touch screens; exercise the filter buttons and back navigation to ensure no frame drops.
7. **Video/audio (if added later)** – Reserve enough decoding budget; HD1025 handles one 1080p60 video (H.265/H.264) plus audio. Avoid simultaneous high-bitrate playback alongside the heavy galleries.

## 5. Next steps
- Produce an offline build profile that strips the service worker manifest and ships self-hosted fonts.
- Script a BrightAuthor:connected presentation or BSN.cloud schedule that preloads the JSON data (copy to `sd:/`), minimizing fetch overhead.
- After deployment, capture diagnostic logs (`/sd/diag.txt`) to confirm there are no JavaScript errors related to unsupported APIs.
