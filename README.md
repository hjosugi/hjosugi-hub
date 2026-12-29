<!-- i18n: language-switcher -->
[English](README.md) | [日本語](README.ja.md)

# Hjosugi Hub

An Elixir-powered static portfolio and public technical radar.

The deployed site is plain static HTML/CSS/JS for GitHub Pages. Elixir Mix tasks
collect RSS/Atom feeds, normalize and tag items, then export the portfolio and
searchable radar page to `public/`.

## Quick Start

Requires Elixir 1.18 or newer.

```bash
mix test
mix hub.collect
mix hub.digest
mix hub.export --out public
```

`mix hub.digest` is optional. It stores finished weekly digests in
`digest-archive/`, where they outlive the item cache.

Open `public/index.html` for the portfolio and `public/radar/index.html` for
the searchable radar index. For the radar page, serve `public/` over HTTP so
browser `fetch()` can load `radar-data/items.json`.

## E2E / responsive design checks

Browser-based end-to-end tests (Playwright) verify the exported site stays
responsive — no horizontal overflow on phone, tablet, and desktop viewports —
and capture full-page screenshots of every page for design review. This is
dev-only tooling and is never deployed to `public/`.

```bash
npm ci
npx playwright install --with-deps chromium
make e2e   # exports the site, then runs the responsive suite
```

Screenshots land in `e2e/screenshots/<viewport>/` (gitignored) and are uploaded
as CI artifacts by the `e2e` job in [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

## Configuration

- `config/site.exs`: profile, links, skills, and selected projects. Each project
  takes a required `url` plus optional `docs_url`, `demo_url`, and `store_url`
  links, rendered on the project card as `source`, `docs`, `live demo`, and
  `chrome web store`.
- `config/feeds.exs`: RSS/Atom/YouTube feed sources, their ranking weight, and
  how many items each may keep. Hacker News is collected through its search API.
- `radar-cache/`: generated local collection cache, ignored by Git
- `digest-archive/`: finished weekly digests as JSON, kept on the
  `digest-archive` branch and ignored on `main`
- `radar-data/items.sample.json`: sample public radar JSON payload
- `priv/static_site/templates/`: static HTML templates
- `priv/static_site/assets/`: CSS and browser-side search JavaScript

See [docs/architecture.md](docs/architecture.md) for the collect -> cache ->
export data flow, module responsibilities, and public/private data boundary.

## Deployment

GitHub Pages is the intended production target for Hjosugi Hub: no always-on
server, no database, and no paid worker. The repository should be named
`hjosugi-hub`; with the default GitHub Pages domain the site will be published at
`https://hjosugi.github.io/hjosugi-hub/`.

Deployment is handled by [`.github/workflows/pages.yml`](.github/workflows/pages.yml):

1. `mix test`
2. `mix hub.collect --timeout 20000 --workers 6 --max-items 2000`
3. `mix hub.digest`, with the `digest-archive` branch checked out in
   `digest-archive/`
4. `mix hub.export --out public --base-url <GitHub Pages URL>`
5. Deploys `public/` with `actions/deploy-pages`
6. Commits new weekly digests to the `digest-archive` branch in a separate job,
   the only one with write access to the repository

A fork needs that branch before its first run:

```bash
git switch --orphan digest-archive
git commit --allow-empty -m "Start the digest archive"
git push origin digest-archive
```

Set it up once in GitHub:

1. Open the repository settings for `hjosugi/hjosugi-hub`.
2. Go to **Pages**.
3. Set **Build and deployment** -> **Source** to **GitHub Actions**.
4. Push to `main`, or run **Deploy Hjosugi Hub** from the Actions tab.

The deploy workflow also runs daily at 06:00 JST to refresh the public radar
data. GitHub Actions schedules are UTC, so the workflow uses `0 21 * * *`.
It passes GitHub Pages' resolved URL to `mix hub.export --base-url`, so
`robots.txt` and `sitemap.xml` match the actual Pages URL. No secrets are
required.

`public/` is generated output and is intentionally ignored by Git. Do not commit
it; GitHub Pages receives it from the workflow artifact.

Important: GitHub Pages cannot hide collected data. Anything in
`public/radar-data/items.json` is public.

## License

0BSD. You can use, copy, modify, and distribute this project for almost any purpose.


MIT
