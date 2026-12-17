# Third-party asset attributions

## Dune: Part Three demo title artwork

`assets/passes/fixtures/dune_part_three_logo.png` is the unmodified title
treatment from the [official film site](https://www.dunemovie.com/images/tt_small.png),
downloaded 24 November 2026 for the mock movie pass. Copyright and trademarks
remain with Warner Bros. Entertainment Inc. and Legendary. This is promotional
film artwork, not an open-source asset, and does not imply endorsement.

The matching demo posters are bundled unchanged from TMDB at `w500`:

- `dune_part_three_poster.jpg`: [Dune: Part Three, TMDB 1170608](https://www.themoviedb.org/movie/1170608/images/posters), image `4mTXkCtz75P4VjbaxRJzTVZkUxK.jpg`. Film rights remain with Warner Bros. and Legendary.
- `avengers_doomsday_poster.jpg`: [Avengers: Doomsday, TMDB 1003596](https://www.themoviedb.org/movie/1003596/images/posters), image `s2Fkuq0tj7mjAHEdbfQkFkdbeRI.jpg`. Film rights remain with Marvel Studios / Disney.

These identify mock bookings only; promotional artwork is not open-source licensed.

## Additional payment-network marks — Apache 2.0

Amex, Discover, UnionPay, JCB and Diners Club SVG marks come from
[Aaron Fagan's SVG Credit Card & Payment Icons](https://github.com/aaronfagan/svg-credit-card-payment-icons),
commit `6dd023ae32415ed7b01bf809f15a25613a52098c`.
Transparent outer canvas is cropped through viewBox changes; path geometry is
unchanged. American Express and Discover use a white monochrome rendering on dark faces.
Original files, source URLs, hashes and bundled hashes are recorded in
`tool/design_src/network_logos/`. Reproduce with `tool/bundle_network_logos.py`
(requires svgpathtools). The Apache 2.0 licence ships as
`assets/wallet/networks/LICENSE.txt` and appears in the in-app licences.
Marks remain trademarks of their owners and identify card networks only.

## Bank identification marks — MIT collection

The 23 SVGs in `assets/wallet/banks/` come from
[auraveni/global-bank-logos](https://github.com/auraveni/global-bank-logos),
commit `ad33060ca976397a9fcb46dd40c2d77bce5ce7e1`.
The collection's MIT notice ships as `assets/wallet/banks/LICENSE.txt` and
is registered in the in-app licences. Per-file source URLs, byte sizes and
SHA-256 hashes are in `tool/design_src/bank_logos/sources.json`.
Federal Bank and Wells Fargo are normalized for Flutter: CSS class fills are
inlined and style/metadata elements removed; geometry and colors are unchanged.
The other 21 files ship verbatim. Reproduce with `tool/bundle_bank_logos.py`.
Bank marks remain trademarks of their respective owners. They identify the
confirmed issuer and do not imply endorsement. App composition adds a white
background without recoloring the artwork.

Docket bundles the following third-party assets under their own licences. Each
entry states whether it ships verbatim or modified, and what was changed. This
file satisfies the attribution requirement; the same credits are registered with
Flutter's `LicenseRegistry` from `lib/main.dart` so they also appear in-app under
Settings -> About -> Licences.

## Passport cover artwork — CC BY-SA 4.0

Used in the add menu to illustrate the Passport option and the e-passport /
regular passport choice.

| Bundled as | Source | Author | Licence |
|---|---|---|---|
| `assets/wallet/passport/covers/passport_regular.svg` | [Indian Passport.svg](https://commons.wikimedia.org/wiki/File:Indian_Passport.svg) | Swapnil1101 | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| `assets/wallet/passport/covers/passport_epassport.svg` | [Indian Passport (e-Passport, 2024).svg](https://commons.wikimedia.org/wiki/File:Indian_Passport_(e-Passport,_2024).svg) | FireDragonValo | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |

Both are hosted on Wikimedia Commons. Masters are kept in
`tool/design_src/passport_covers/`.

**ShareAlike, in practice.** CC BY-SA 4.0 obliges attribution and requires that
the work *and any adaptation of it* stay under a compatible licence. Bundling
these files alongside the app is aggregation, not adaptation — it does not
relicense Docket. But **editing either SVG** (recolouring, cropping, re-pathing)
produces a derivative that must itself remain CC BY-SA 4.0 and be credited as a
modified version. Both files are currently byte-identical to the Commons
originals; keep them that way and compose effects around them
(`PassportCoverArt` adds shadow and rotation externally for exactly this reason).

The Ashoka emblem depicted within the artwork is the State Emblem of India; its
use here is depictive, as part of a rendering of a passport cover.

## Pass category icons — ISC

The legacy pass line glyphs (`assets/passes/icons/`) are from
[Lucide](https://lucide.dev), **modified**: `stroke-width` is reduced from
Lucide's default `2` to `1.5`. At the ~95pt tile these render into, the stock
weight read as chunky rather than as the thin line set the design calls for.
No geometry was changed. ISC permits modification; the notice below still
applies.

Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2022 as part of
Feather (MIT). All other copyright (c) for Lucide are held by Lucide Contributors
2022, under the [ISC License](https://github.com/lucide-icons/lucide/blob/main/LICENSE).

Files: `train-front`, `bus`, `plane`, `ticket`, `calendar-days`, `ellipsis`,
`camera`, `file-text`, `hash`.

The interface glyphs in `assets/icons/` come from the same Lucide release
(1.31.0) with the same single modification (`stroke-width` 2 to 1.5), so they
match the pass icons' weight. Files: `trash-2`, `undo-2`, `plus`,
`grip-vertical`, `house`.

ISC is permissive: use, copy, modify and distribute freely, provided the
copyright and permission notice travel with the work. That notice is registered
with `LicenseRegistry` in `lib/core/assets/asset_licenses.dart` so it ships
inside the app, not only in this file.

## Archive category photographs — Pexels License

The Archive category chooser bundles the three photographs approved in the
Apple + Sofa preview. They are category artwork and do not depict a particular
saved booking. Their downloaded JPEG bytes are unchanged; the interface applies
a cover crop and a slight dark-mode veil.

| Bundled as | Photograph | Photographer |
|---|---|---|
| `assets/archive/covers/trains.jpg` | [Running Indian Train](https://www.pexels.com/photo/running-indian-train-20309650/) | GOWTHAM AGM |
| `assets/archive/covers/movies.jpg` | [Number in a Red Seat](https://www.pexels.com/photo/number-in-a-red-seat-11718584/) | Linda Gschwentner |
| `assets/archive/covers/buses.jpg` | [Photo of a Coach on a Road in Perspective](https://www.pexels.com/photo/photo-of-a-coach-on-a-road-in-perspective-16962781/) | 虎 曼 |

Used under the [Pexels License](https://www.pexels.com/license/). The credits are
also registered in-app. Download URLs, byte lengths, and SHA-256 hashes are pinned
in `tool/design_src/archive_covers/sources.json`.

## Other bundled assets

- `assets/summary/brands/` — unmodified source app artwork used to identify
  BookMyShow, District, IRCTC Rail Connect, and redBus in the account summary.
  Artwork and trademarks belong to their respective owners. Listing URLs,
  download URLs, owners, and SHA-256 hashes are pinned in
  `tool/design_src/summary_brands/sources.json`. These marks identify the source
  of passes and do not imply endorsement. Credits also appear in-app.
- `assets/summary/cinema.svg` and `assets/summary/coach.svg` — original Docket
  artwork for unbranded cinema and bus passes.

- `assets/emoji/waving_hand.json` — Google’s [Animated Noto Emoji](https://googlefonts.github.io/noto-emoji-files/?view=docs),
  [waving hand Lottie asset](https://fonts.gstatic.com/s/e/notoemoji/latest/1f44b/lottie.json),
  under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Modified to add
  a short settling tail: the hand eases to rest and its motion lines fade out.
  Bundled for offline playback; attribution also appears in the in-app licences.

- `assets/fonts/` — Inter, Roboto Mono, Noto Sans Devanagari, Geist, and
  Instrument Serif, unmodified Google Fonts binaries under the SIL Open Font
  License 1.1. Each family's copyright and licence ship as `*-OFL.txt` and are
  registered in the in-app licence page. `manifest.json` records the pinned
  Google Fonts download URLs, byte lengths and SHA-256 digests. Reproduce with
  `tool/bundle_fonts.py` using the pinned `google_fonts` package directory.

- `assets/branding/`, `assets/navbar/`, `assets/wallet/passport/emblems/`,
  `assets/wallet/aadhaar/` — Docket's own artwork, rasterized from masters in
  `tool/design_src/`.
- `assets/auth/google/` — Google Sign-In branding, used per Google's branding
  guidelines with the official filenames unchanged.
- `assets/passes/bookmyshow*.svg`, `assets/passes/district-logo.svg`,
  `assets/passes/zomato.svg` — third-party brand marks, used nominatively to
  identify the source of a pass.
- `assets/onboarding/brands/` — one-colour silhouettes of the
  [Emirates](https://commons.wikimedia.org/wiki/File:Emirates_logo.svg) and
  [IndiGo](https://commons.wikimedia.org/wiki/File:IndiGo_Airlines_logo.svg) logos from
  Wikimedia Commons. Trademarks of their airlines, shown to illustrate supported passes;
  they do not imply endorsement.
- Passes add-menu symbols use the MIT-licensed `cupertino_icons` package;
  the bus silhouette is original Docket vector artwork. The former generated
  artwork in `assets/passes/add/` is retained as a design archive and does not
  ship in the app.


## Weather data - CC BY 4.0

Weather data by [Open-Meteo](https://open-meteo.com/), under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Docket rounds temperatures and maps weather codes to original illustrations.
Credits, provider and licence links appear in Settings > About > Weather credits,
and the data attribution is also registered with Flutter's LicenseRegistry.
