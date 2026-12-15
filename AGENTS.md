# Akribos Flutter App

Android/iOS smartphones and tablets only, Flutter 3.47 / Dart 3.13, German UI.
Normal-user features only: no administration, resource import or admin help.
E-Ink mode must work without a proprietary device SDK. Keep contrast and reduced
animations; reading uses continuous scrolling without screen-page controls.
Run formatting, `flutter analyze`,
targeted regression tests and an Android build when relevant. Full local test suites
are not a release gate; leave comprehensive testing to CI as requested by the user.
The server repository is `../akribos`; the first-party protocol is documented in
`docs/API.md`. Keep that contract and the feature matrix up to date.

Use native Flutter controls and available window width, including OS split-screen,
landscape and large accessibility text. Reader text uses the local OFL fonts.
The six native AkribosText faces in `assets/fonts/` and their OFL notice come
from `../akribos/data/fonts/pdf/`. Use the same files for online and offline
reading. Keep NotoSansHebrew as a separate fallback. Both font notices are
registered by family in Mehr → Über Akribos → Open-Source-Lizenzen.
The user explicitly chose the existing Akribos web editor in a system WebView for
document editing. This exception is scoped to the document editor; other screens stay native.

The session cookie belongs in encrypted platform storage. Never bundle API keys,
passwords, certificates or live account fixtures. Account-dependent drafts must be
scoped by server, account and document; they must never appear for another user.
Reader resources use the Reader authorization channel. Public API keys do not grant
Reader privileges. Every mutation must preserve the server's owner/role checks,
document revisions and the relevant server action contracts. Native Reader tabs use the
explicit local mode below instead of publishing saved-workspace versions. Never retry a failed
write silently or overwrite a conflicting document. Flush before navigation.

Use explicit route/action contracts. New Web actions are not automatically native
API actions. Imports need preview/confirm; exports are explicit native share/save.
Exclude admin-only actions from both navigation and the first-party protocol.

No deployment, store publication, signing-identity setup or remote push is implied
by editing the local app. Distinguish local checks from device acceptance.

The direct Pixel APK is built by `scripts/build-android-production.sh`: fixed HTTPS
origin `https://akribos.de`, ARM64, version `0.2.9+12`, optimized AOT release with the existing local debug signing identity. Keep it
independent of local test-server defines and do not install/deploy from the script.
Ordinary app use requires no API key, USB or ADB. The ignored artifact and its SHA-256
file are written to `artifacts/`; store signing remains a separate explicit task.

Keep the PWA palette and compact reader chrome; the floating bottom navigation has
16px side margins. Android adds 18px to the bottom safe area. On iOS use the larger
of 16pt and the home indicator inset. Clip the frosted backdrop to the rounded
surface. Sliding across the bar previews the target locally. Only release over a
different destination invokes the shell's guarded navigation. A cancelled slide
or a return to the original destination must not trigger the repeat tap on Lesen.
Keep E-Ink and high contrast opaque. The reader obtains its scroll inset
from the Scaffold body below the measured navigation bar. E-Ink
navigation uses opaque black 2px boundaries: a frame around the bottom bar and separators
below the app header and resource navigation; keep these independent of shadows or gray fills. Reader tabs
are browsable as visual cards and by swipe. Sources are in docs/MOBILE-DESIGN.md.
Android uses system Back without a back button beside the logo. iOS subpages
with actual history retain a chevron. On narrow iPhones it replaces the wordmark
when the camera leaves room for only one 48pt target. Keep the controls and the
reading slot centered on the island or the top safe band. Prefer reported cutout
bounds. Without them reserve 160pt centrally for tall iOS insets, keeping the
wider notch clearance on older phones. Shell subpages share one Navigator route:
their edge gesture must use the same guarded back path. Pushed routes use Flutter's
native pop gesture. Keep the Reader, active editors and storage guards protected.
The moving reading label keeps its final text width throughout the transition.
Hide the toolbar copy until return completes to avoid double painting.

Preserve loaded screen/scroll state on ordinary section switches, but invalidate all private
branches immediately at authentication boundaries, even if bootstrap fails. Delayed hidden
redirects must resume on the next visit; explicit Reader links must reload even if their URL is identical. Flush document and reader guards before navigation. Reader positions, searches and filters are saved to the device-local account-scoped snapshot.
Do not infer performance from debug builds. Direct device APKs use AOT release and must match
the already installed certificate; never regenerate the signing key for an update.

Defer horizontal swipe activation and its linked-position/storage work until the
PageView settles; navigation guards must flush an interrupted gesture's visible choice.
Reuse chapter slivers and VerseText presentation across selection/save-only updates.
Invalidate presentation for replacement chapter data, reading preferences and inherited
styles. Chapter reloads replace segment lists; cached actions must resolve current
callbacks rather than retain an earlier tab's handlers. Performance regressions must
exercise long Fließtext paragraphs as well as versewise rows, without equating widget
test timing to release-device frame rates.

ReaderRichText inherits native RenderParagraph layout, painting and semantic leaves.
Its semantics hierarchy is grouped recursively into at most 32 siblings, avoiding
quadratic spatial sorting of long linked paragraphs. Pure viewport clipping updates
must reuse native leaves, their parentage and sort keys, updating only changed hidden
flags. Reassembling native leaves recreates sort keys and dirties every word; detaching
and regrouping also forces full retransmission to Android. Invalidate the cached leaf
configuration for layout, semantic metadata and recognizer callback changes; unsupported
inline content must fall back to native assembly. Preserve native labels, actions,
node IDs, clipping and paragraph-local rectangles; do not disable accessibility or
replace word actions with a single paragraph label. Regression tests must enable
semantics and cover fast flings, reflow and disabling/re-enabling semantics. FrameTiming
build/raster values alone miss semantic work after compositing; verify fast release-device
gestures and post-release scrolling with native thread traces and practical feedback.

Word-triggered lexicon lookup is a temporary bottom sheet using the read-only
Strong API. Reader bottom sheets dismiss on a deliberate downward pull when the touched
scrollable has reached its start. Content scrolls normally until it reaches that edge. Keep the source Bible mounted with its scroll position and workspace untouched;
Back and dismiss return to it. Explicit lexicon resources still work as normal tabs. Carry
source resource, reference, word and wordPosition into lookups. Tab groups use the web
palette plus visible letters. Center the painted capitals A–E by their baseline
independently of the platform line height. E-Ink must retain labels without depending on color.
Do not render the full account tag catalogue in note lists. Keep tag filters on demand and
tag editing available; large tag collections must not create a wall of chips by default.

PersistCookieJar 4.0.9 does not load a stored host cookie map before saveFromResponse.
initializeReader must await loadForRequest(origin) before writing reader preference cookies;
otherwise every cold start overwrites the persisted session. Keep the secure-storage namespace,
key format and encryption options stable across app updates. Test with fresh persistent jars,
not only an in-memory CookieJar. Install updates with adb install -r; never uninstall/clear data.
Credential autofill must be explicit per field. Keep the login identifier and password mounted
in the same group, cancel on abandonment, and save credentials only after server-confirmed
success. Ordinary text fields must not be offered as usernames or passwords.
Email input uses TextInputType.emailAddress with suggestions enabled but autocorrect off.
Disabling suggestions can mask the email keyboard on Android. EditableText already
advances focus on Next, so do not advance it a second time.

On every phone/tablet width, keep Reader resources in one flat tab sequence. An optional
tablet notes companion follows the visible Bible chapter when the available window width
and system text scaling allow two usable columns. Settings choose visibility and side;
the companion is not a tab/workspace and its scrolling never changes Bible/group positions.
Use the existing owner-only `/api/documents?kind=note&passage=…` endpoint without a resource
filter so notes match across translations. Only chapter changes reload, never each verse;
failed or pending chapter requests hide old summaries, and late responses cannot replace the
current chapter. Guests see sign-in instead of requesting private notes. Opening/creating
notes flushes Reader positions and uses the existing guarded WebView document editor;
returning refreshes summaries. The encrypted local snapshot stores only companion enabled/side
preferences outside the shared URL; ignore old commentary resourceId without changing tabs.
Tab cards support long-press drag with edge autoscroll and screen-reader move actions.
Reordering normalizes imported multi-tile URL state to one local tile, preserving every tab's
ID/content, group, search and selected identity; resize alone never rearranges tabs. Store tabs,
positions, groups and searches locally per origin and account (guests separate), encrypted,
with serial writes. A different phone/tablet has its own independent tabs. Never import,
activate or publish named browser workspaces. Send x-akribos-reader-mode: local; Reader
actions are explicitly detached and carry no named-workspace selection/content versions.
Do not call workspace follow/view APIs or expose workspace-management UI. Respect current
server resource permissions when restoring local tabs. Offline works require an
explicit server-side per-work license and Reader grant; store packages encrypted
and isolated by origin and account. On reconnection recheck grants and remove
revoked packages; an offline device cannot discover revocation until it reconnects.
Fail closed at authentication boundaries and bind offline startup to the last
confirmed session. Offline writes stay unavailable; saved reading positions and
display preferences remain account-scoped. Download progress measures received uncompressed
bytes. Use the server's package size when available and show received bytes on older servers.
JSON validation and encryption run in a worker isolate without transferring a parsed package
to the UI isolate. See docs/API.md for the package contract.
The tab overview ends with an empty plus card; adding it opens the resource chooser without
creating a persistent empty tab; dropping a tab there moves it to the end. Mehr > Einstellungen offers Textdarstellung with Versweise
and Fließtext, available to guests too; never put it in the tab overview. Appearance belongs only to Settings;
signed-in settings reuse /account actions for reading font, default Bible and highlight colors.
Refresh the retained Reader after font/style edits, preserving its flushed local position.
Account remains reachable via the person icon and contains profile, password, sign-out and
a clear deletion-request entry. The latter opens the public operator resource
`/datenschutz#konto-loeschen` without account identifiers or credentials in the URL;
it requests deletion rather than deleting or signing out, and launch failures stay visible.
Operator links use an explicit browser on Android, never a generic URL/Custom Tab
intent that the verified Akribos App Link could resolve back to this app. The public
browser receives no native session. Keep the complete URL including fragments;
information-screen titles compare the parsed path only. Browser failures must be
visible for both the deletion entry and the operator-information button.
Do not expose API-key management or a duplicate account destination in More. Fließtext uses
justified paragraphs, Versweise stays start-aligned. Settings use the attached ReaderController
to flush positions and change the retained reader, including when it is offstage. Store
versePerLine in the existing encrypted local snapshot (missing means false; explicit saved
choices remain unchanged), never in shared
Reader URLs or server workspaces. Flow paragraphs keep source headings/line breaks and
per-verse word positions, actions and scroll anchors. Verses with explicit source line
breaks are separate start-aligned blocks, including breaks nested in wj/nd containers;
verses without such metadata continue as flow text without guessing poetry boundaries. In display-only
whitespace normalization, a source newline immediately before a `br` is
part of that line break, while consecutive explicit `br` segments remain distinct. Adjacent
multiline verse blocks add no vertical padding. Preserve source word and highlight indices.
Use actual RenderParagraph glyph boxes
for continuous marker strokes and in-paragraph verse alignment; include spaces, preserve
partial word boundaries and retain opaque, pixel-aligned monochrome underlines without
antialiasing in E-Ink. Scripture section/chapter
headings scale with the reading font (1.2/1.4), including accessibility scaling.
Commentary and lexicon article bodies, original forms and search excerpts use the same
reading scale; navigation labels retain their UI sizes. Flow verse numbers use a
non-breaking space before the first word, keeping source word positions unchanged.
Source notes before the first scripture word describe the verse and display at its end.
Combine them with final-word/end notes into one superscript marker and dialog; retain source
markers/numbers and all bodies. Ordinary word notes stay attached without inserted spaces.
This is display-only: stored source segments, tagged positions and highlight word indices never
change. Automatic Strong-assignment warnings keep their original word binding and visibility.
Note markers remain native text spans joined to the preceding word by a word joiner;
WidgetSpan can orphan them after punctuation in justified text. Count the joiner plus the
actual UTF-16 marker length in glyph offsets. Foreground paint raises the visible glyphs
without changing native shaping, line breaking, selection or accessible tap actions;
include their raised bounds in hit testing. Shape the cached paint overlay with the
complete native paragraph context and layout parameters, not isolated marker strings:
mixed RTL/LTR text can split a marker into multiple visual runs. Keep all marker text
at the reading scale and dispose the cached TextPainter with its owning state.
In the online reader, a verse-number tap selects the full verse. On a
stationary hold, reopen the shortest saved word mark containing the pressed
display word, including Strong words. Compare the number of selected words
across all touched verses in this translation. Otherwise select the whole verse.
Never infer a group from the matching color of neighboring whole-verse marks.
Resolve the range before the first painted frame, then keep it until release.
Holding again on the active range selects the pressed word. A direct drag always
starts at that word. Keep the viewport steady until release. Use the same shaded
text range and two handles for a whole verse and an excerpt. Use shaped UTF-16
boundaries for grips and hit tests. Keep both handles clear of the toolbar.
Only offer Strong word lookup when no selection is active. During a selection,
Strong words behave like all other words, including inside or outside an excerpt.
When whole verses are selected, a tap on a verse number or word extends the selection by one
immediate neighbor or removes an endpoint. Tapping a distant verse or an interior
verse clears the selection. Never leave gaps. Headings, margins and blank line
tails dismiss the selection without a write.
The visible range is inclusive. Whole-verse coverage determines whether the
title shows “(Auszug)”. Save newly selected complete verses individually.
For excerpts, use the source translation and display-word indices from verseRuns.
Strong positions count tagged words separately. Reopened word marks retain their
resource and original bounds when recoloring or erasing. This includes a local
0..last-word range after a rejoin. Show its delete button without the excerpt suffix.
Each loaded translation has one visible color per word. Overwriting an excerpt
can split a verse into left, middle and right marks. After removing the middle,
leave its words unmarked. Use the refreshed server response. Legacy overlaps are
resolved only during paragraph construction, with the same shortest-mark priority
as long press. Keep the original bounds for editing and avoid per-frame resolution.
The API accepts only one chapter per range. When a selection spans adjacent chapters, save clipped
boundary verses as word ranges and complete rows as whole verses. Preserve the
unconfirmed suffix on failure. Only the online reader writes marks.
In monochrome E-Ink flow text, the next verse starts on a new line after the visible
end-of-run highlight label. Color E-Ink draws stronger, opaque colored underlines
with no trailing labels. In color E-Ink, the palette shows the same
opaque color as the underline. Increase HSI saturation and scale the result
uniformly to preserve hue. Neutral colors remain achromatic. E-Ink underlines
use gently curved paint paths tied to the shaped glyph bounds. Their variation is
stable per verse and wrapped line. Normal reading paints translucent hand-drawn marker
bands behind the glyphs. Both E-Ink variants and the system high-contrast mode
use underlines for stored marks. The temporary selection is a separate translucent
background that leaves saved marks visible. Never draw temporary dashed underlines.
A selection replaces the app's bottom navigation with an inset verse menu that
reserves body space and stays usable after the verse leaves the viewport. The heading
lists all selected references and contains the close control. Below it the marking
styles scroll in their configured order. The outer insets clear rounded display
corners. The selected style's name appears next to its swatch. Tapping the swatch
clears an existing whole-verse mark. The last row offers
collections, notes and sharing. Clearing the selection or pressing Back returns to
the previous reading mode. Scroll gestures while the selection is open keep that mode.
The Reader owns selection, data and mutations; the shell
only hosts its published menu. Use the same action bar for verses and excerpts.
For excerpts append “(Auszug)” to the reference, share only the selected text with
its citation and URL, and use every touched verse for collections and notes. Keep
the iPad share origin and preserve unconfirmed rows if a multi-step write fails. Large
accessibility text may scroll instead of shrinking text, touch targets or clipping controls.
The floating Notes destination opens /notes?kind=note after flushing guards, with passage set
to the visible Reader chapter by default. Remove the compact chapter chip to disable this,
or change Aktuelles Kapitel in the filter dialog. Persist that preference per origin/account.
When enabled in the dialog, the current chapter replaces manual passage, book and translation
filters. Other filters apply in the same navigation. Use the existing server passage filter across
translations, never only filter a loaded page.
The library header offers Notes and Preparations tabs and keeps the trash in its overflow.
The Reader's tab overview has no separate Notes button. More has no duplicate Preparations destination. Import, template management and preparation
column editing are excluded from mobile UI; moving documents between existing steps remains.
Help stays native and app-specific. Keep instructions available without a help request.
On explicit tap, open the matching public video section via openOperatorPage at the configured
origin. Only use fixed article paths and anchors. An incoming /help URL can select a local
lesson but must never become the browser target. Keep the anchors in sync with the web help
catalogue and cover them in test/core/operator_browser_test.dart.
The Search destination uses exactly the visible Reader resource, names it, and reruns the
existing query when that resource changes. It must never silently search other translations.
Android app links require the matching public signer association on akribos.de. iOS release
and domain association wait for the user's Apple organization enrollment; never invent IDs.

Installed version/build come from PackageManager/Bundle through `de.akribos.app/updates`,
never from a separately maintained UI constant. Settings and About share the same update
controller. Android checks Play account/installation eligibility with AppUpdateManager;
iOS checks Apple's public lookup for the exact bundle and actual StoreKit storefront,
comparing numeric marketing versions and the minimum OS version. Do not invent an Apple
listing ID or use GitHub releases as Store availability. Known direct Android installations,
iOS development/simulator builds and sandbox receipts report unsupported checks; absent iOS
receipts remain unknown. Store requests use separate unauthenticated transport, never AppApi,
cookies, account identifiers or arbitrary response URLs. Auto-check at start/resume, throttle
successful checks for 12 hours and failed/unavailable checks for 15 minutes. Dismiss an offered
version for 24 hours on this device; newer versions remain visible. Manual checks show current,
unavailable and failed distinctly. Before a voluntary external Store launch, flush active
navigation guards and the retained Reader; failed saves block launching. Dispose cancels
outstanding check deadlines. No forced update, background installation or push permission.
CI includes Android policy tests and an unsigned iOS simulator build plus native XCTest;
that does not establish Store/device acceptance or authorize publication.
iOS CI and TestFlight use the same pinned Xcode 27 toolchain on GitHub's `xcode-27` runner.
The signed IPA must report an iOS SDK of at least 27 before upload. The app still
targets iOS 15.
Flutter CI cancels superseded runs per event/ref; reruns use a separate run-ID group so
an older exact-commit verification cannot cancel current main CI. TestFlight preflight
may retry one cancelled older source push CI after validating release identity; actual
test failures and later release gates remain strict. See `docs/TESTFLIGHT.md` for limits.

Android store automation is separate from the direct Pixel APK. `release.yml` has no
store secrets and dispatches `android-play.yml` explicitly on `main`; the verified
`android-play-internal` Environment permits only that branch, never tags. Do not move
signing secrets to repository scope. Gate the published tag, exact current main commit
and latest successful push CI again before signing and committing the Play edit.
The initial `wait-for-ci` check waits up to 45 minutes for that exact main push CI,
so publishing a release immediately after merging does not fail just because CI is
still running. Revalidate main/tag/release identity on every poll; finished failed
checks and API errors must fail immediately. Later gates remain strict, without waiting.
Store version codes exceed all current Play artifacts/tracks, the configured historical
floor and permanent `play-build-android-N` reservation tags; never delete/reuse a
reservation after failure. Bootstrap builds only an AAB for the mandatory first manual
Play upload. Automatic uploads target `internal` only. Keep pinned Actions/dependency
hashes, artifact checksums and actual upload/readback status. Setup is documented in
`docs/PLAY-STORE.md`; the existing Pixel signing identity and script stay unchanged.

Book and chapter selection use the same two independently scrolling panes in the
online and offline readers. Center the actual reader book and chapter on opening,
including first and last entries, using vertical viewport padding. Browsing keeps its
scroll offsets. Full book names and textual group headings remain readable in E-Ink.
Online choices come from the selected resource's navigation endpoint, with the
existing lexicon fallback. Offline choices use that downloaded resource's actual
positive chapter keys and continue to work beyond canonical chapter counts.

## Legacy standalone source/reader widgets

The following notes describe the retained standalone native widgets, not the active
WebView document editor described below. The source widget edits canonical Markdown
directly in a native TextField. Never
introduce a Delta/AST-to-Markdown save conversion. Opening, selection and Read/Edit
switches must preserve original source bytes and produce no PATCH. Keep the source
TextField mounted across modes: its internal UndoHistory owns the undo stack. Exclude
its focus/semantics while reading. Read mode cannot edit title or mutate metadata.
Keep DocumentDraft revisions, serialized saves, encrypted account/origin/document
drafts and navigation guards; only content changes update drafts.

MarkdownDocumentReader renders a complete document through the native HtmlContent
renderer, never by splitting on blank lines. Use server bodyHtml only when the source
matches the current draft; otherwise render the current source locally without writes
or network preview calls. Local GFM rendering is a preview, not a second persistence
format. Preserve genuine code blocks, loose/nested lists, lists containing quotes,
tables, footnotes and allowed inline HTML. The scoped FootnoteDefSyntax override puts
backlinks in a paragraph to avoid markdown 7.3.1's covariant-list crash; regression-test
rich footnote bodies. Footnote references open a native sheet and close back to the same reading position;
other same-document anchors remain local. External media must
never be fetched implicitly; continue using the private authenticated image factory.

Source mode intentionally shows Markdown syntax; typed prefixes are not rewritten.
Formatting is contextual, not a permanent wrapped toolbar. Insertion helpers edit only
the selected source span or lines and respect active IME composition. Keep the mode
selector at the left and the document menu at the right, with no separate plus button.
Extra insertions and details remain in that menu. Lists in reading mode use native HTML layout and first-line baselines. The opt-in
marker factory uses the scaled reading font because upstream HtmlListMarker omits
TextScaler; marker position still belongs to native HtmlListItem layout. Preserve edit/reading scroll positions independently across toggles.

## Active document editor: shared web component

The active document editor embeds the authenticated HTTPS `/app/editor/[id]` page.
Use the same Web DocumentEditor, custom tables/footnotes/highlight schema and Markdown
converters. Opening, selection and unmodified Read/Edit switches preserve original
Markdown and produce no PATCH. The web editor owns text saves. Native metadata and
attachment actions reserve/flush its queue, return the resulting revision, then unlock.
Keep the editor instance and undo history across reading/editing modes.

The native session bridge sets the app session in the native cookie store with
HttpOnly, Secure and path=/ before loading the exact origin. Never pass session values
through JavaScript, URLs, logs or an ordinary first-request header. Authentication
boundaries clear the web session and destroy private views. Trust bridge messages only
for the expected document, account and page instance; expose only versioned editor
commands. No arbitrary URL/native request proxy. External navigation flushes first.

Encrypted drafts retain the existing origin/account/document key and original revision.
Snapshots come from the real editor. Stale restored drafts must not acquire a newer
revision automatically. Wait for flush acknowledgements and local draft writes before
navigation. Errors, conflicts and timeouts preserve the editor and draft. Page-load
failure is visible and must never replace document content with an empty value.

The native header owns Bearbeiten/Lesen and the menu at the far right. The embedded
editor supplies contextual selection formatting and Markdown input rules. Reading
is non-editable, including title and metadata. No duplicate web navigation, workspaces,
two-row toolbar or plus button. Device checks cover keyboard/selection/back gestures,
dark/light/E-Ink, lists, tables, footnotes, undo and conflicts. iOS device acceptance
remains separate from Linux checks. The retained native source/reader widgets are
not a second writer for an active web document.

Die Werkauswahl hat feste Tabs für Bibeln, Kommentare, Lexika und Querverweise.
Der lokale Werkkatalog enthält ausschließlich Anzeige-Metadaten. Nach Server
und Konto getrennt speichern und nach Offline-Identitätsprüfung anzeigen.
Eine Katalogzeile erteilt keine Leseberechtigung und ersetzt kein Downloadpaket.

Die App blendet ihre Systemleisten ab dem Start aus. Die Kopfleiste nutzt den
oberen Bildschirmrand, lässt Kameraaussparungen frei und hält seitlichen Abstand
für abgerundete Ecken. Ausgeklappte Online- und Offline-Leisten trennen
Buchkürzel und Kapitel durch ein Leerzeichen („Joh 3,16“). Links und
Aktionsfelder behalten die kompakte Form („Joh3,16“).
Im Online-Lesefokus ersetzt die live nachgeführte
Stellenangabe das Logo. Sie bleibt einzeilig, mit ausgeschriebenem Buchnamen
oder bei Platzmangel mit Kürzel und Leerzeichen vor dem Kapitel. Die Werkzeile
samt Werkmenü fällt weg. Die Stellenangabe bewegt sich zwischen der gemessenen
Reader-Zeile und einem freien Platz neben der Kamera. Die Kopfleiste behält
dabei ihre Höhe.
Ein Tipp auf die Stellenangabe blendet die Lesemenüs wieder ein. Die Positionsmeldung
an die Kopfleiste bleibt von Speicherablauf und übriger Navigation getrennt.
Die obere Leiste gleitet nach oben, die untere nach unten. Beide verblassen dabei.
Die Leisten überlagern den unveränderten Textausschnitt. Feste Scrollränder halten
Kapitelanfang und -ende bei sichtbaren Leisten erreichbar. Der Scrollcontroller bleibt
beim Wechsel eingebunden. Das gilt auch offline und bei reduzierter Bewegung.

In reader bottom sheets, a downward gesture at the top scroll boundary drives the same
route animation as the native sheet handle. Keep the content at its scroll boundary
while the complete sheet moves. A short drag settles the route back in place.
A completed drag slides out from the released position, including in E-Ink mode.
System reduced motion remains effective.

Online chapter streams preload in the direction of a user scroll, including a
pull at either clamped edge. The anchored center sliver stays on the same verse
when earlier chapters are prepended. Each failed edge keeps its own manual retry.

Der angemeldete Online-Reader prüft die Markierungen des aktuellen Bibelkapitels
alle 30 Sekunden, bei einem Kapitelwechsel per Scrollen und bei der Rückkehr zur App
oder zur Leseansicht. Er nutzt den Reader-Kapitelendpunkt und aktualisiert im
Kapitelcache nur die Markierungen. Eigene Schreibvorgänge und Sitzungswechsel
verwerfen ältere Abfragen. Ausstehende Abfragen werden bei pausierter App oder
verlassener Leseansicht nicht mehr angewendet.

For signed-in accounts, server bootstrap field `unreadNews` enables the native
news archive, account-level read receipts and newsletter preference. Older servers
omit the field. Read and subscription changes are separate explicit actions.
Send the installed X.Y.Z marketing version in `x-akribos-installed-version` only
to the configured server's `/api/app/*` endpoints, starting with the first bootstrap.
Share the local package read with the update controller without waiting for store
availability. The native feed includes editorial posts and compatible app releases.
The server excludes web releases before choosing the newest item, paginating and
acknowledging posts. Clients without a valid version receive app
releases through 0.9.0, the first native archive version.

Der sichtbare Online-/Offline-Reader und die Notizbibliothek einschließlich
geöffneter Dokumente halten das Display nur im Vordergrund aktiv. Die Shell
verwaltet die native Displaysperre zentral, da die einzelnen Tabs beim Wechsel
eingebunden bleiben. Verlassen der Ansicht, Inaktivität und Dispose geben sie frei.

Stift-Hover kennzeichnet im gerenderten Bibeltext das antippbare Strong-Wort
oder Fußnotenzeichen. Die sichtbaren, hochgestellten Zeichen werden in ihrer
gemalten Position getroffen. Hover malt ausschließlich den Rückmelderahmen;
Tippen, Versauswahl, gespeicherte Markierungen und die Textgeometrie bleiben
in der Verantwortung ihrer bisherigen Abläufe.

## Lesepläne und gemeinsamer Lesefortschritt

„Mehr → Lesepläne“ öffnet die Planung und den Verlauf. Die Implementierung unter
`lib/features/reading_plan_preview/` verwendet weiterhin den ursprünglichen
Speicherschlüssel `akribos.review.plans.v1.…`. Der Name gehört zum Speicherformat.
Änderungen daran erfordern eine Migration der vorhandenen Pläne. Angemeldete Konten gleichen
Pläne und Fortschritt über `POST /api/reading-plans` ab. Beim ersten Laden werden bestehende
Kontopläne einschließlich Verlauf automatisch zur Übernahme vorgemerkt. Gäste bleiben getrennt
und können ihre Pläne nach der Anmeldung ausdrücklich ins Konto verschieben. `PlanQueue`
speichert Änderungen mit fortlaufenden Bestätigungen zusammen mit der lokalen Kopie. Nur
explizite Zielzustände senden. Kein wiederholtes Umschalten bei einem zweiten Versuch und
keine Übernahme einer verspäteten Antwort nach Konto- oder Serverwechsel.
`sync.dart` übersetzt die lokalen Kalendertag-Abstände in nullbasierte Abschnittsindizes.
Datum ohne Uhrzeit für den Start und UTC für tatsächliche Lesezeitpunkte verwenden.
Nur laufende Pläne erscheinen in der normalen Bibelansicht. Die Tagesstelle
verwendet `setTabReference` für die aktive Bibel bzw. `openBibleReference` aus einem
anderen Werk. Das Lesen ändert den Fortschritt erst nach Auswahl von „Als gelesen
markieren“. Der Rückweg zu den Plandetails erhält den laufenden Reader und nutzt
seine Navigationswache. Vorlagen verwenden die ganzen Kapitel und die LUTH1912-
Versgewichte der Studienwerkstatt. Plan und Fortschritt liegen im verschlüsselten
Gerätespeicher je Server und Konto, Gäste in einem eigenen Bereich.

Die Dauer beschreibt den Kalenderzeitraum ab dem gewählten Start. Der erste
passende Lesetag bestimmt, ab wann der Plan im Reader erscheint. Die Verteilung
erhält ganze Kapitel und verwendet nur die gewählten Wochentage. Die gespeicherten
Schlüssel in `done` sind Kalendertag-Abstände zum Start. Beim Abhaken speichert
`Plan.setDone` zusätzlich den tatsächlichen Zeitpunkt in `readAt`. Zurücknehmen
entfernt beide Werte. Ältere Haken bleiben als „Ohne Lesedatum“ sichtbar, ältere
Pläne ohne Wochentage behalten den täglichen Rhythmus.
