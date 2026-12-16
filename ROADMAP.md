# Remembrew — Roadmap

Ideas agreed for later. Nothing here is built yet.

## Pro plan (paid)

Remembrew will have a paid Pro plan. The core library stays free.

For now the only Pro feature is reading the bag label with the camera (OCR), see [section 1](#1-read-the-bag-label-with-the-camera-ocr--pro). More Pro features will be added later. Nothing else is decided yet.

Open questions to decide later:

- Pricing model: one-time purchase or subscription?
- How purchases are handled on Android (Google Play Billing).
- Whether there is a free trial.
- What happens to Pro data if the plan ends. Proposed: the data stays readable; only the Pro feature stops.

## 1. Read the bag label with the camera (OCR) — Pro

This is a Pro feature (part of the Pro plan).

**Goal:** point the camera at the back of a bag and get the coffee sheet filled in (origin, region, altitude, process, variety, roast date, tasting notes…), so adding a specialty coffee takes seconds instead of typing every field.

### How it would work for the user
1. *Add coffee → Read label* (also offered after a barcode scan when the barcode is not in the catalog).
2. Take one or more photos (front and back of the bag). The text is recognised **on the phone**: no internet, nothing leaves the device.
3. A **review screen** lists every detected field with the text it came from and a confidence mark. The user ticks or edits each one before anything is saved. Nothing is written silently.
4. Accepted fields prefill the normal *New coffee* form (same flow as adding a coffee today).

### Technical approach
- **Text recognition:** Google ML Kit Text Recognition v2 (`google_mlkit_text_recognition`), on-device, Latin script. Free, works offline, good on printed labels. Android first; iOS works with the same package.
- **Field extraction** (pure Dart, unit-testable, no AI service needed):

  | Field | How to detect it |
  |---|---|
  | Country | Match against the app's country list (English, Spanish, Catalan names: "Etiopía", "Colòmbia"…) |
  | Region | Words next to "Region/Región/Regió" labels, or after the country on the same line |
  | Altitude | Regex for `1.800–2.000 m`, `1800 masl`, `1,900 MSNM`, ranges and single values |
  | Process | Keywords: washed/lavado/rentat, natural, honey, anaerobic, carbonic maceration, wet-hulled… |
  | Variety | Known varieties list (Bourbon, Caturra, Geisha/Gesha, SL28, Typica, Pink Bourbon, Castillo…) |
  | Roast level | "light/medium/dark", "filter roast", "espresso roast" (also fills *Recommended for*) |
  | Roast date | Dates near "roasted/tostado/torrat/roast date", formats `12/11/2026`, `12.11.26`, `12 Nov 2026` |
  | Tasting notes | Words matching the app's flavour-wheel descriptors (+ synonyms in Spanish/Catalan) |
  | SCA score | Numbers 80–95 with one decimal near "SCA/score/puntuación/cup" |
  | Weight | `250 g`, `1 kg`, `12 oz` → first purchase weight |
  | Producer / farm | Lines after "Producer/Productor/Farm/Finca/Cooperative" |

- **Confidence:** each match scores high (label keyword + value on the same line), medium (known value anywhere) or low (pattern only). Low ones are shown unticked.
- **Learning from the user (later):** remember roaster-specific layouts ("Nomad bags put the altitude after the region") to improve future scans of the same roaster.

### Steps
1. Spike: run ML Kit on 10–15 real bags (supermarket and specialty) and measure what text comes out.
2. Write the extractor with a test set of real label texts (anonymised) — aim for >80 % correct on country, process, altitude and roast date.
3. Review screen + integration in *Add coffee*.
4. Combine with barcode: if the barcode finds the product, OCR only fills the missing fields.

**Effort:** medium (about 1–2 weeks of work). **Risks:** curved or glossy bags, small fonts, handwritten roast dates (show them as low confidence).

## 2. Backup safety

- **Reminder** when the last export is older than N days (cheap, no account needed).
- **Automatic export to Google Drive** (a folder the user picks), on a schedule.
- **Cloud sync between devices** (account + database in the cloud). Much bigger: only if more than one device is really needed.

## 3. Brewing diary

Log each brew (date, recipe used, tweaks, result) to see how grind/dose changes over a bag's life and dial in faster. Builds on recipes and freshness.

## 4. Equipment presets for specific models

Today there are generic templates (super-automatic, espresso machine, pour-over…). If they turn out not to be enough, add a generic "describe your machine" template or shareable presets per model.

## 5. Compare two coffees (on standby)

Built and working (`lib/features/compare/`, route `/compare?a=&b=`): two coffees side by side with origin, roast, SCA, an overlaid sensory radar, tasting tags, price per kg and freshness. The library selection mode is still in place; only the button that starts it was removed. To bring it back, restore the "Compare two coffees" action in `library_screen.dart`.

## 6. Smaller ideas

- Home-screen widget with the current coffee and its favourite recipe.
- Share a coffee sheet or a recipe as an image.

## Discarded

- **Inventory** (grams left per bag): not useful enough for now.
