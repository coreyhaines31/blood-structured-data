# blood-structured-data

`sdcheck` is a small command-line checker for the structured data on one web page. Give it a local HTML file or a URL and it finds the page's JSON-LD, checks it, and tells you what is broken or missing. It exits non-zero when structured data is missing or invalid, so it fits in a CI step or a pre-publish script.

It is written in [Blood](https://github.com/anomalyco/blood), Anomaly's systems language, and builds to one native binary. It has no accounts, no hosted service, no analytics and no telemetry. The only network request it makes is fetching the URL you give it.

> [!WARNING]
> **Blood is early pre-alpha.** It changes often and has no backward compatibility before 1.0, and its TLS code is unaudited. This project pins Blood 0.0.23. Treat `sdcheck` as a useful v1 tool, not production infrastructure.

## What it checks

`sdcheck` does not do full schema.org validation. It checks these things and nothing else:

- **JSON-LD blocks.** Every `<script type="application/ld+json">` on the page, including several blocks per page, a list of objects in one block, and `@graph`. Blocks inside HTML comments are ignored.
- **Valid JSON.** A block that does not parse is an error, with the page line and column of the problem.
- **`@context`.** Each top-level object needs a `@context` of `https://schema.org` (`http://`, a trailing slash, a list containing it, or an object with `"@vocab": "https://schema.org"` also pass). Missing or any other context is an error. Items in `@graph` inherit the container's context.
- **`@type`.** Each top-level object and each `@graph` item needs a `@type`, as a string or list of strings. `https://schema.org/Product` and `schema:Product` count as `Product`.
- **Common fields for eight types.** Missing required fields are errors and missing recommended fields are warnings. A field that is `null`, `""`, `[]` or `{}` counts as missing. "One of" means any one of the listed fields is enough.

| Type | Required | Recommended |
|---|---|---|
| Article, BlogPosting | `headline` | `image`, `author`, `datePublished`, `dateModified`, `publisher` |
| Product | `name`; one of `offers`, `review`, `aggregateRating` | `image`, `description`, `brand`; one of `sku`, `gtin`, `gtin8`, `gtin12`, `gtin13`, `gtin14`, `mpn` |
| Product `offers` (each) | one of `price`, `lowPrice`, `priceSpecification`; one of `priceCurrency`, `priceSpecification` | `availability` |
| Organization | `name` | `url`, `logo`, `sameAs` |
| WebSite | `name`, `url` | |
| FAQPage | `mainEntity`; each item is a `Question` with `name` and an `acceptedAnswer` that has `text` | |
| BreadcrumbList | `itemListElement`; each item has `position`, `name` (or `item.name`), and `item` (except the last item, the current page) | |
| LocalBusiness | `name`, `address` | `telephone`, `url`, `image`, `geo`, one of `openingHoursSpecification`, `openingHours`, `priceRange` |

These lists follow the fields Google's structured data guides ask for most often, simplified. They are this tool's own choice of what to check, not an official list, and search engines may want more or less.

Other types, such as `Person` or `Recipe`, pass the `@context` and `@type` checks and get an `info` note that their fields were not checked.

**Extra context, not checks.** The report also lists the page's canonical links and Open Graph tags. It warns about more than one canonical link, and notes when there is no canonical link, no Open Graph, or no `og:title`, `og:type`, `og:image` or `og:url`. These notes never fail the run.

## Build

You need Blood 0.0.23 and Clang 16 or newer. Blood supports macOS 15+ on Apple Silicon and Linux on x86-64 (Haswell or newer) or arm64.

```sh
curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh && sh install.sh
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/coreyhaines31/blood-structured-data
cd blood-structured-data
blood build -o sdcheck
```

`package.blood` pins the toolchain with `toolchain: "0.0.23"`, and `package.lock` pins Blood's `html` and `http` packages to the v0.0.23 tag. The first build downloads those packages from GitHub.

## Run

```sh
./sdcheck page.html
./sdcheck https://example.com/blog/post
./sdcheck --json https://example.com/ > report.json
```

A page with missing fields:

```text
$ ./sdcheck fixtures/missing-fields.html
sdcheck: fixtures/missing-fields.html

JSON-LD block 1 (line 5)
  Product
    warning  Product: missing recommended "description"
    warning  Product: missing recommended "brand"
    warning  Product: missing recommended one of "sku", "gtin", "gtin8", "gtin12", "gtin13", "gtin14", "mpn"
    error    Product offers[0]: missing required one of "priceCurrency", "priceSpecification"
    warning  Product offers[0]: missing recommended "availability"

JSON-LD block 2 (line 14)
  LocalBusiness
    error    LocalBusiness: missing required "address"
    warning  LocalBusiness: missing recommended "url"
    warning  LocalBusiness: missing recommended "image"
    warning  LocalBusiness: missing recommended "geo"
    warning  LocalBusiness: missing recommended one of "openingHoursSpecification", "openingHours"
    warning  LocalBusiness: missing recommended "priceRange"

Page
  info     no canonical link
  info     no Open Graph tags

FAIL: 2 JSON-LD blocks, 2 entities, 2 errors, 9 warnings
```

`--json` prints the same report as JSON: `ok`, `errors`, `warnings`, each block with its `line`, `valid_json`, `findings` and `entities` (each with `path`, `types` and `findings`), page-level `page` findings, `canonical` and `open_graph`. Each finding has a `level` (`error`, `warning` or `info`) and a `message`.

| Exit status | Meaning |
|---|---|
| 0 | The page has JSON-LD and no errors. Warnings and notes are allowed. |
| 1 | Structured data is missing or has at least one error. |
| 2 | Bad arguments, or the file or URL could not be read. |

URLs can be `http://` or `https://`. `sdcheck` follows up to 10 redirects, gives up after 30 seconds, and reads at most 10 MiB. It allows `localhost` and private addresses, so you can check a local dev server or a staging site.

## Test

```sh
blood test        # 29 unit and fixture tests
tests/e2e.sh      # 30 checks against the built binary and a local HTTP server
```

The tests use only the HTML files in `fixtures/`, an in-memory HTTP stub, and a local Python HTTP server on `127.0.0.1` (`tests/serve.py`, which needs Python 3). They never reach the public internet.

## Limits of v1

- It checks one page per run. It does not crawl.
- It reads only JSON-LD. Microdata and RDFa are not read.
- It checks field presence, not values: it does not check that dates are dates, URLs resolve, images exist, or enumerations such as `availability` use schema.org values.
- Subtypes are not mapped to their parents, so `NewsArticle` or `Restaurant` get only the `@context` and `@type` checks.
- Only top-level objects, `@graph` items, Product offers, FAQ questions and breadcrumb items are checked. Other nested objects, such as an `author` or `publisher`, are not.
- It reads the HTML the server sends. JSON-LD that JavaScript adds after the page loads is not seen.
- It does not follow `<meta http-equiv="refresh">`, does not send cookies, and treats the page as UTF-8.
- HTTPS fetching uses Blood's unaudited TLS. The tests cover HTTP only, because they never use the public internet.

## Other Blood primitives

Other small open-source tools in the same set of Blood primitives:

- [blood-analytics](https://github.com/coreyhaines31/blood-analytics): a small self-hosted collector for pageviews and custom events
- [blood-seo-crawler](https://github.com/coreyhaines31/blood-seo-crawler): crawls a site and reports SEO problems
- [blood-forms](https://github.com/coreyhaines31/blood-forms): a single-binary endpoint that stores HTML form submissions
- [blood-links](https://github.com/coreyhaines31/blood-links): a short-link and UTM redirector with click reports
- [blood-email-verifier](https://github.com/coreyhaines31/blood-email-verifier): checks whether an email address can receive mail
- [blood-sitemap](https://github.com/coreyhaines31/blood-sitemap): checks sitemaps and robots.txt, and generates sitemaps
- [blood-og-image](https://github.com/coreyhaines31/blood-og-image): writes 1200x630 Open Graph PNG images
- [blood-link-preview](https://github.com/coreyhaines31/blood-link-preview): reads a page's title, description, and Open Graph and Twitter tags
- [blood-uptime](https://github.com/coreyhaines31/blood-uptime): checks a site's status, response time, and TLS certificate expiry
- [blood-webhooks](https://github.com/coreyhaines31/blood-webhooks): stores incoming webhooks and forwards them with retries
- [blood-invoice](https://github.com/coreyhaines31/blood-invoice): renders an invoice PDF from JSON
- [blood-email-auth](https://github.com/coreyhaines31/blood-email-auth): checks a domain's SPF, DMARC, and DKIM records
- [blood-llms-txt](https://github.com/coreyhaines31/blood-llms-txt): checks that a site's llms.txt exists and has the usual shape

## License

MIT. See [LICENSE](LICENSE).

## Next step

If you want help fixing or writing structured data, [Marketing Skills](https://marketing-skills.com) by Corey Haines includes SEO and schema skills for AI agents.

[Magister](https://magistermarketing.com/) is a marketing agent platform that gives AI agents marketing context and tools.
