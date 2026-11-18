# Design System: SnapSpec (Document Shrinking Studio)

## 1. Visual Theme & Atmosphere
SnapSpec is a precision-engineered, high-utility document fitting studio designed for high-stakes government and exam portal submissions. 
The aesthetic is **"Industrial Precision Studio"** — purposeful, clean, tactile, and completely devoid of generic AI slop. 

- **Density:** Balanced Utility (5/10) — clear, spacious touch targets with dense, monospaced technical readouts for byte sizes and pixel geometries.
- **Variance:** Structural Offset (6/10) — asymmetrical layout featuring an architectural tactile upload zone, crisp spec pills, and an anchored full-width primary CTA.
- **Motion:** Spring-Damped Fluidity (6/10) — smooth sheet transitions, subtle press depth on button interactions, and progressive indicator checkmarks.

---

## 2. Color Calibration & Material Tokens

### Neutral Base (Strict Zinc / Slate Foundation)
- **Canvas Base:** `#F8FAFC` (Light) / `#0A0E17` (Dark)
- **Elevated Surface:** `#FFFFFF` (Light) / `#131B2E` (Dark)
- **Subtle Well:** `#F1F5F9` (Light) / `#0F1728` (Dark)
- **Primary Ink:** `#0F172A` (Light) / `#F8FAFC` (Dark)
- **Secondary Muted Ink:** `#475569` (Light) / `#94A3B8` (Dark)
- **Structural Border:** `#E2E8F0` (Light) / `rgba(255, 255, 255, 0.08)` (Dark)

### Singular High-Contrast Accent
- **Cobalt Precision Accent:** `#2563EB` (Primary CTAs, Active Selection, Focus Rings)
- **Cobalt Deep:** `#1D4ED8` (Active Push Feedback)
- **Cobalt Wash:** `rgba(37, 99, 235, 0.08)` (Selected Preset highlights, chip backgrounds)

### Semantic Technical Readouts
- **Verified Pass Green:** `#059669` (Emerald 600 — for passed KB, DPI, and dimension gates)
- **Verified Background:** `rgba(5, 150, 105, 0.10)`
- **Warning Amber:** `#D97706` (Amber 600 — for fallback alerts or borderline byte sizes)
- **Notice Blue:** `#0284C7` (Sky 600 — for format and dimension pills)

---

## 3. Typographic Hierarchy

- **Headline / Display:** Bold Grotesk (`Plus Jakarta Sans` or system geometric) — `-0.02em` tracking, optical kerning, high visual weight without excessive size.
- **Body & Subtitles:** Regular/Medium Grotesk (`Plus Jakarta Sans` / system) — clean line-height ($1.5$), relaxed reading rhythm.
- **Technical Readouts & Specifications:** Monospaced (`JetBrains Mono` or tabular figures) — strictly used for numbers, byte ranges, DPI readings, and pixel dimensions (`413×531 px`, `20.0 KB – 50.0 KB`, `200 DPI`).
- **Banned:** Generic Inter font for displays, decorative brush fonts, non-standard serif fonts in dashboards.

---

## 4. Screen Architecture & Information Hierarchy

### A. Home Directory (`HomeSearchScreen`)
1. **Header Section:** Minimalist brand title with verified offline privacy badge ("100% On-Device • Zero Cloud Storage").
2. **Search & Filter Row:** High-contrast search input with quick portal chips: `All`, `SSC`, `UPSC`, `Banking`, `State & University`, `Government ID`.
3. **Featured Combo Packs:** Asymmetric preview banner for multi-document bundles (Photo + Signature + Certificate PDF).
4. **Preset Grid / List:** Crisp two-column asymmetric cards displaying portal name, slot badge, required dimensions, and exact KB bounds in monospaced chips.

### B. Upload & Fitting Studio (`StudioEditorScreen`)
1. **Specification Top Banner:** Pinned summary badge showing exact target constraints: e.g., `SSC CGL Photo • 413×531 px • 20–50 KB • 200 DPI`.
2. **Tactile Upload Dropzone:**
   - Architectural dashed border (`2px dashed #94A3B8`).
   - Prominent dual CTA buttons: **"Take Photo"** (Camera) and **"Upload from Gallery / Files"** (Storage).
   - Instant live thumbnail preview with interactive aspect-ratio crop guide.
3. **Spec Enhancement Options (Collapsible Precision Cards):**
   - **Candidate Name & DOP Slate:** Clean toggle with input fields for Name & Date of Photo.
   - **Signature Ink Optimizer:** High-contrast threshold toggle to eliminate phone shadows and paper wrinkles.
4. **Anchored Primary CTA Bar:** Floating bottom dock with high-contrast tactile button: **"Process & Fit Specification"** with real-time processing indicator.

### C. Pre-Flight Verification Report (`VerificationReportScreen`)
1. **Interactive Comparison View:** Split slider or zoomable side-by-side inspection of original vs. fitted output.
2. **Deterministic Compliance Ledger:**
   - `[✔ PASS]` Dimensions: $413 \times 531\text{ px}$ (Exact match)
   - `[✔ PASS]` File Size: $34.2\text{ KB}$ (Strictly inside $20.0 - 50.0\text{ KB}$)
   - `[✔ PASS]` Header DPI: $200\text{ DPI}$ (Embedded in binary JFIF APP0)
   - `[✔ PASS]` Format: Standard JPEG (`image/jpeg`)
3. **Action Footers:** Dual high-contrast buttons: **"Save to Photos / Files"** (Primary Cobalt) and **"Verified Vault"** (Secondary Outline).

---

## 5. Explicit Anti-Patterns (Anti-AI Clichés)
- **NO emojis:** Absolutely no emojis used as UI icons (use standard Material Symbols / Icons instead).
- **NO purple neon glows:** Strict ban on generic AI purple gradients and glowing card borders.
- **NO 3-column equal boxes:** Use asymmetric 2-column or list structures with clear visual weight.
- **NO AI buzzwords:** Banned words: "Magic", "Unleash", "Next-Gen", "Seamless", "Elevate".
- **NO fake placeholder names:** Use realistic portal context ("CANDIDATE NAME", "17-11-2026").
- **NO missing touch targets:** All interactive areas are minimum $48 \times 48\text{ dp}$.
