# Visual refresh — "indie Apple" direction

Status: direction, partially shipped. The `visual-refresh` branch is merged into `master`
(for example `f14517d`, and the neutral `#F4F4F2` / `#0B0B0C` page backgrounds in `AppTheme`).
This is not proof every item below shipped; check `lib/core/theme/` and the screen's own
source before extending it. Later `AGENTS.md` guidance (no blanket icon or font bans) takes
precedence over the "fewer icons" item.

## Why

Audit of the app on device (Oct 2026) against a reference the owner liked (CRED Circle
onboarding: calm off-white page, one rich gradient card, a black full-width pill, two-tone
headline, almost no icons):

- Every tab painted the whole screen in a saturated wash (navy for IDs, maroon/peach for
  Passes), so the card competed with its own background.
- 179 Material `Icons.*` in mixed filled/outlined styles; every Settings row carried one.
- Primary buttons were small and low-contrast (grey pill on navy, navy pill on peach).
- Inter at default settings everywhere; Geist and Instrument Serif were bundled but unused
  outside the train face. Many widgets hardcode `TextStyle` colors instead of theme tokens.

## Direction

1. **Colour lives in the cards.** Pages are neutral (light `#F4F4F2`, dark `#0B0B0C`). The wallet
   backdrop keeps a soft halo tinted by the focused card, but no full-screen tab colour.
2. **Ink is the primary colour.** Primary CTA = full-width ink pill (black on light, white on
   dark), 56dp, Geist SemiBold 16. Secondary = text button. Press = scale 0.97 + haptic.
3. **Type: Geist** for all chrome. Two-tone headlines (muted line + ink line). Small-caps
   tracking labels for metadata. Card faces keep their own type systems.
4. **Fewer icons.** Settings rows drop leading icons. Remaining icons are monochrome.
5. **Motion.** Staggered entry on empty states; presses scale instead of rippling.

## Out of scope for the first pass

**Not touched, by owner decision:** document card faces (passport, PAN, Aadhaar),
pass faces (train/bus/movie) and the bottom navigation bar. The refresh is about
the UI elements around them — colour, type, buttons, sheets, lists, empty states. Onboarding and entry flows
inherit the token changes but get no layout work yet.

## Onboarding: graphite

Status: implemented (17 December 2026) in `lib/features/onboarding/presentation/graphite/`,
the only onboarding in the app. Always dark, in both themes. The earlier `fuse/` and paper-sky
flows were removed the same day; they remain in git history before this change.

- Art direction is the owner's: Apple's setup sheets (Apple Watch passcode, card reader,
  camera pairing). A black page, one graphite object with hairline edges and a sheen that
  shifts hue as it turns, a faint violet and amber glow, and solid white kept for the one
  thing to look at. Copy is a white line running into grey.
- Get Started is the only action on the welcome page. Its wide, centred white button
  narrows into Continue on the right as the page turns. Skip fades in as small grey text
  on the left. Swiping back reverses the same motion.
- On the order page, four brand marks alternate with flight, train, cinema and bus
  symbols. Their eight dotted trails form a 72-point ring and open into a pass stack.
  The introduction plays once. Each pass carries a single centred mark. As the front pass
  leaves, the next mark grows and its graphite pass takes on the brand colour. The ambient
  glow follows the active pass. Reduced motion holds the first finished stack.
  The symbols represent bookings from connected accounts, not individual sign-ins.
  The actual wallet faces have their own layouts and brand fallbacks.
- Everything is drawn on a canvas with one shared camera. The only image assets are the brand
  marks, rasterised once; until they load a pass keeps its plain glyph.
  `graphite_kit.dart` holds the materials and objects, `graphite_scenes.dart` the six
  illustrations, `graphite_pages.dart` the copy and its timing.
- Flow: welcome, documents on this phone, passes adding themselves, live updates, order,
  a static account page, then "You're All Set". One phone is shared by the middle
  three pages and turns between poses while its contents dissolve through blur.
- Feature Skip leads to Create an account. This full-screen step offers Google sign-in,
  a guest choice, Contact support and [Terms of Service](https://docket.navadeepnaidu.com/terms-of-service).
  Cancellation or an error leaves the user here. Only an explicit guest choice or
  successful sign-in starts the final animation. The ring, title and Enter Docket
  button are centred together. The check finishes drawing before the heading appears,
  followed by the button. Reduced motion skips the wait. On short displays the ring
  shrinks to keep the action in reach. Enter Docket completes onboarding and opens
  the wallet. The standalone preview simulates sign-in and replays on entry.
- Words named by an illustration turn from grey to white as it happens, once, and stay lit.
- Pages are one continuous value: swiping scrubs the dissolve, buttons release a spring, and
  Skip removes the pages in between so Back returns to where the user left.
- Blur is applied in flat screen space, never under a perspective transform, where it
  misplaces the layer.
- Reduce motion shows one resting frame per page with all cued words lit.
- Copy describes the finished wallet, by owner decision. Automatic flight import is ahead
  of the build. [Calendar import](calendar-import.md) covers train, bus and movie only.
- Preview without the wallet: `flutter run -t lib/main_onboarding_preview.dart`. Review
  frames: `flutter test --no-pub tool/onboarding_preview_test.dart`.
