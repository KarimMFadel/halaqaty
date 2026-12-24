# Website

Two static pages that share the files in `assets/`. This folder is the site root:

- `index.html`: introduces Halaqaty and links to the two app stores (Arabic).
- `account-deletion/index.html`: how to delete an account, for Google Play
  (Arabic and English). See its [README](account-deletion/README.md).

The deletion page keeps its styles inside the file, so it also opens correctly on
its own. `logo-pen.js` draws the footer logo of `index.html` once, from the
approved sample `docs/engineering/design/logo-motion-final.html`; with reduced
motion or no script the finished logo shows.

No build step, no trackers, and no requests to other sites. Open a page in a
browser to see it.

## When the app is published

Put the store links in `STORES` at the end of `index.html`. An empty link keeps
that button on "قريبًا على" (coming soon) and not clickable; a filled link turns
it into "حمّل من" (download from). Android comes first, iPhone later. The stores'
official badges can replace the buttons then, under each store's badge rules.

## Before it goes online

- **Name and domain.** Not decided. The pages say حلقاتي like the welcome
  screen, but the installed app is named حلقتي. `halaqaty.com` already runs a Quran circle
  service with the same Arabic and English name (see
  `docs/engineering/design/UI_UX_IMPROVEMENT_PLAN.md`), so a search for the name
  may show that service first.
- **Hosting.** Any static host, or the server's nginx. Serve this folder without
  the `README.md` files.
- **Support email.** Replace every `{support-email}` in
  `account-deletion/index.html`. Do not publish while one is left.
- **Logo motion.** A Quran teacher Karim trusts sees it first, as
  `docs/engineering/design/logo-motion-study.md` asks for the app.
- **Check the text** against the released version. The sample screen is drawn in
  HTML and is not a screenshot.

## Later proposals, not built

1. Search setup once the domain is known: canonical address, sitemap, sharing
   picture, and Google Search Console.
2. Footer links to the privacy policy (F-001 T155) and a support email.
3. An English version of the page.
4. Real screenshots of the released app in place of the drawn screen.
5. Smaller font files (WOFF2); the two TTF files are 183 KB.
6. `/join/...` invitation page that opens the app or offers the download.

The fonts and logos in `assets/` are copies of `mobile/assets/`. Copy them again
if the brand changes.

The full sand band on `index.html` is an exception to "gold is not a large page
fill" in `UI_UX_GOVERNANCE.md`: Karim likes the page as it is (2026-12-24).
