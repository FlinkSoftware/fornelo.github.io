# Fornelo marketing site

The Jekyll site that tells what Fornelo is: Dutch at `/`, English at `/en/`. The app itself lives at
https://fornelo.app (sign-up, sign-in, pricing); `app_url` in `_config.yml` is where every button points. The legal
pages are here, and the app links to them (Legal pages below). The site is served on https://fornelo.nl (`url` in
`_config.yml`) by GitHub Pages, from `main` (Where it runs below).

## Local development

### Prerequisites
- Ruby 3.3, the same as the image's build (`brew install ruby@3.3`), or Docker.
- Node.js, or Docker.

### Jekyll
```bash
export PATH="/opt/homebrew/opt/ruby@3.3/bin:/opt/homebrew/lib/ruby/gems/3.3.0/bin:$PATH"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8   # without a UTF-8 locale the build stops at the first é
gem install bundler:2.5.22
bundle install
bundle exec jekyll serve
# Open http://127.0.0.1:4000
```

Without Ruby on the Mac, Docker works too. The gems are kept in the `fornelo-site-gems-3.3` volume (a volume
filled by another Ruby image makes Bundler rewrite `Gemfile.lock`, which `BUNDLE_FROZEN` refuses); three of them
are compiled, hence `build-base`:
```bash
docker run --rm -p 4000:4000 -e LANG=C.UTF-8 -e BUNDLE_FROZEN=true -v "$PWD":/srv -v fornelo-site-gems-3.3:/usr/local/bundle -w /srv ruby:3.3-alpine sh -c "apk add --no-cache build-base && bundle install && bundle exec jekyll serve --host 0.0.0.0"
```

The Gemfile is Jekyll 3.9 with `jekyll-seo-tag` and nothing of GitHub's: the `github-pages` gem added a theme, a
feed and `jekyll-github-metadata`, which stops the build with "No repo name found" wherever it cannot tell which
GitHub repository it is in.

### CSS, JavaScript and assets
The layout inlines `docs/_includes/app.min.css`, built with Tailwind CLI v4 from `resources/css/app.css`; the
JavaScript is minified from `resources/js/app.js` to `docs/js/app.js`; the fonts and images are copied from
`resources/` to `docs/`. All three outputs are committed: the image's build only runs Jekyll.

```bash
npm install
npm run build   # css, js and assets at once
npm run watch   # while developing
```

Without Node.js:
```bash
docker run --rm -v "$PWD":/srv -w /srv node:22-alpine sh -c "npm install && npm run build"
```

### Texts
Everything the visitor reads is in `docs/_data/i18n.yml`, Dutch under `nl` and English under `en`, with the same
keys. The prices there are the ones in the auth-server's `fornelo.billing.prices` and `fornelo.tiers`; change both
when one changes.

The hero's examples and the cut-outs in the features section are drawn in HTML (`docs/_includes/mocks/`), so
there are no screenshots to keep up to date.

### Legal pages
The privacy statement (`/privacy`), the general terms (`/voorwaarden`) and the withdrawal form
(`/herroepingsformulier`) are written and reviewed as drafts in the app's repository (`5. legal/` in Fornelo), with
notes for the lawyer in them. `scripts/legal-pages.mjs` writes the pages from those drafts, without the notes and the
list of open points; the pages are committed like the built CSS. After a draft changed:

```bash
node scripts/legal-pages.mjs "../Fornelo/5. legal"
```

The pages use the `legal` layout and `resources/css/legal.css`. While `legal_draft` in `_config.yml` is true they
say they are a draft and carry `noindex`; it is off since 4 December 2026, when the texts were declared final without
a lawyer (best effort; the drafts keep the notes on what we were unsure of). They are not in the sitemap until they
exist in English too, since its entries pair a Dutch and an English page.
The web app, the mobile apps and the mails link to these addresses, so a page that moves has to move there too.

### Addresses
A page's address has no slash at the end: `/privacy`, `/veelgestelde-vragen`, `/en/faq` (its `permalink`, which makes
Jekyll write `privacy.html`). Only the home pages, `/` and `/en/`, are directories. Until December 2026 every address
ended in a slash, and links to those keep working: the image's nginx answers them with a 301, and on GitHub Pages,
which has no redirects, the 404 page sends the browser on.

## Where it runs
On GitHub Pages. `.github/workflows/pages.yml` runs on every push to `main`: it builds the site with Jekyll from
this repository's own `Gemfile` (not Pages' built-in Jekyll, so `_config.yml` and the plugins are ours), runs
`scripts/check-self-contained.rb` on the result and deploys it. A change reaches https://fornelo.nl a minute or two
after it lands on `main`; the workflow's run under Actions shows when.

The domain is set in two places that have to agree: `docs/CNAME` (`fornelo.nl`) and the repository's settings,
Pages, "Custom domain". At TransIP, where the DNS of `fornelo.nl` is, the apex points at GitHub's Pages addresses
(four `A` records, `185.199.108.153` to `185.199.111.153`, and four `AAAA` records, `2606:50c0:8000::153` to
`2606:50c0:8003::153`) and `www` is a `CNAME` to `flinksoftware.github.io`; GitHub redirects `www` to the apex and
issues the certificate itself once the records resolve. "Enforce HTTPS" in the same settings sends `http://` to
`https://`.

What Pages does not do: the headers, the caching rules and the visitor-less log below are the image's, and Pages
serves the files without them. GitHub, in the United States, logs the address of everyone who opens a page, and the
privacy statement (`docs/privacy.md`, written from the drafts in the app's repository) has to say where the site
runs and who sees what.

### The image
A server of our own can serve the site too: the app's repository, `deployments/compose/README.md`, "The website",
has the steps (`build-website.sh [ref]`, then `update.sh`). `Dockerfile` builds the site with Jekyll and puts the
result in an unprivileged nginx on port 8080 (`server/`):

```bash
docker build -t fornelo/website .
docker run --rm -p 8080:8080 fornelo/website   # http://localhost:8080, as the server serves it
```

Everything about serving the site is in the image, so it is the same wherever it runs; whoever is in front adds
TLS, the host name and the redirect from `www`:

- **Nothing from another host.** The build runs `scripts/check-self-contained.rb` on Jekyll's output and fails
  when a page, a stylesheet or the script would make the browser fetch from anywhere else (a font, an embedded
  video, a counter); the `Content-Security-Policy` header tells the browser the same. Whatever is added to the site
  has to be served by the site.
- **No record of the visitor.** The access log has the time, the method, the path (a query string only as `?***`),
  the status, the size and the duration — no address, no browser, no referrer — and nginx's error log, which names
  the client, is off below `crit`.
- **Headers:** the ones the app's gateway sets (`X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy`,
  `Strict-Transport-Security`), plus the policy above.
- **Caching:** pages, `app.js` and the manifest are asked for again every time (`no-cache`, answered 304 when
  unchanged); fonts, images and videos may be kept a day. A year and `immutable` is only for a file with a hash of
  its content in its name (`app.3f9c2a1b.js`), which no file has yet.
- **The 404 page** is the site's own (`docs/404.html`), gzip for text, `/healthz` for a probe.
- **`WEBSITE_NOINDEX=true`** in the container's environment sends `X-Robots-Tag: noindex, nofollow` with every
  response: for a test host, whatever the pages say themselves. The legal pages carry their own `noindex` while
  `legal_draft` is true.

The container runs as a non-root user and needs nothing writable but `/tmp`.

### Checks
`scripts/test-image.sh` builds the image, runs it the way a cluster would (read-only root filesystem, no
capabilities), asks for a page, a legal page, a font and a page that is not there, and reads the headers and the
log. `.github/workflows/build.yml` runs it on every pull request; run it locally after changing `server/` or the
`Dockerfile`.

## Screenshots
The screenshots under `resources/images/fornelo/` are the real app, in two local test recipe books: "Keuken van Sanne"
(Dutch, the files without prefix) and "Emma's kitchen" (English, the `en-` files), each Familie tier, eight recipes, three
members; the dish photos are AI-generated placeholders. The clips under `resources/video/` are the processing page while a page is read
(`scan-nl.mp4`, `scan-en.mp4`), a screencast of the real pipeline at work. The page that is scanned in
the hero and the scan screenshots is our own: `scripts/magazine-page.html` laid out as a magazine page and rendered to
an image, so no page of a real magazine or cookbook (someone else's copyright) appears on the site. To take them again:

1. Run the Fornelo stack locally (root `CLAUDE.md` of the Fornelo repository: compose infrastructure with the
   `pipeline` profile, auth-server, api and the web dev server on the host) and sign in to the test account.
2. Web, at 2x from a 1440×900 Chrome: `scripts/shoot-web.mjs` takes the shots in `scripts/shots.json`
   (`FORNELO_EMAIL`/`FORNELO_PASSWORD` for the account; `puppeteer-core` next to it and Google Chrome installed),
   `scripts/shoot-add.mjs` scans one page (`FORNELO_PHOTO`, the rendered `magazine-page.html`) and shoots the upload,
   processing and review steps.
3. The clip: `scripts/record-processing.mjs` screencasts the processing page while the pipeline reads the page
   (`node record-processing.mjs <account-file> <photo> <name>`, frames plus `frames.json` with their timestamps), then
   `ffmpeg -f concat -i list.txt -vf "crop=1100:1100:1130:320,scale=880:880,format=yuv420p" -r 30 -c:v libx264 -crf 23 scan.mp4`
   with the frames' own durations, so the spinners turn as they did.
4. Phones: the iOS Simulator (`xcrun simctl io <udid> screenshot`) and the Android emulator (`adb exec-out screencap -p`),
   both set to Dutch.
5. Crop (`sips --cropToHeightWidth`) and convert with `cwebp -q 82 -resize 1600 0` (web), `-resize 600 0` (phones),
   plus an `-800` variant of every web shot for the `srcset`.
