# Passport / visa photo rules used by SnapSpec (checked 21 Nov 2026)

Only rules read on an official government page are used. Quotes are short.

| Spec | Source | What the page says |
|---|---|---|
| United States – Passport | https://fam.state.gov/fam/08fam/08fam040201.html (8 FAM 402.1, CT:CITZ-136, 01-12-2026) | "2” x 2” (about 5 cm. x 5 cm.)"; facial image "no less than 1” … and no more than 1 3/8”" from top of head to bottom of chin; "plain, white, off-white, or light-colored background". Digital upload limits were not reachable (travel.state.gov returned 403 / bot check), so the app makes a 600 × 600 px file (2 in at 300 DPI) without claiming an official file limit. |
| United Kingdom – Passport | https://www.gov.uk/photos-for-passports/photo-requirements and https://www.gov.uk/photos-for-passports | Printed "45 millimetres (mm) high by 35mm wide"; crown to chin "between 29mm and 34mm"; "plain cream or light grey background". Digital: "at least 600 pixels wide and 750 pixels tall", "at least 50KB and no more than 10MB", "unaltered by computer software". |
| Canada – Passport (printed) | https://www.canada.ca/en/immigration-refugees-citizenship/services/canadian-passports/photos.html | "50 mm wide by 70 mm high"; face "between 31 mm … and 36 mm" chin to crown; "plain white or light-coloured background". Digital photos for online renewal must come from a commercial photographer, so the app offers printed photos only. |
| Australia – Passport | https://www.passports.gov.au/help/passport-photos | "35–40 mm wide", "45–50 mm high"; chin to crown "32–36 mm"; "plain white or light grey background"; prints by dye sublimation on 200 gsm glossy paper. The page also says it does not recommend mobile apps; the app repeats the official rules and asks users to check. |
| India – e-Visa | https://indianvisaonline.gov.in/evisa/ | "Format - JPEG"; "Minimum 10 KB" / "Maximum 1 MB"; "The height and width of the Photo must be equal."; "plain light colored or white background"; full head "from top of hair to bottom of chin". No head size is given; the app uses a medium head size. |

Not included: Schengen (no official page with the photo rules could be read).

The app never edits the background or face: the UK, Canada and Australia reject photos altered by software. It only crops and scales, and warns when the background isn't plain and light.
