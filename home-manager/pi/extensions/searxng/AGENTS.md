# searxng internals

For whoever changes the request or the output. [README.md](README.md) stops at what a user has to set up; this is how
a query becomes the text the model reads.

## The request

One `GET` to `<base>/search` with `q`, `format=json`, `pageno`, `categories` (`general` when the caller passed
none), plus `language` and `time_range` only when they were given. `Accept: application/json`.

The signal handed to `fetch` is the caller's own abort signal combined with `AbortSignal.timeout(20s)` through
`AbortSignal.any`, so a cancelled tool call and a timeout both end the request; with no caller signal the timeout is
used alone.

`base` is `SEARXNG_URL` trimmed of trailing slashes, validated to start with `http://` or `https://` — a base with a
typo would otherwise surface as a confusing `fetch failed`.

## The answer

`results` is passed through `collectResults`: entries with neither URL nor title are dropped, the rest are keyed by
`host + pathname (no trailing slash) + search`, lowercased — a result with no usable URL is keyed by its title
instead — and the first 10 kept. Deduplicating matters because the same page arrives from several engines with
different tracking parameters, and 10 slots is all there is.

Each result prints as: title (or URL when there is no title, or "Untitled result"), the URL, the snippet at 400
chars, and a meta line joining `via <engines>` and `published <date>` — the engine list comes from `engines`, falling
back to `engine`, and the date is the first 10 characters of `publishedDate`. Whitespace is collapsed everywhere and
anything over its limit gets an ellipsis.

Two notes go after the list: the page-full hint (only when exactly 10 came out and another page exists, naming
`page+1`), and `unresponsive_engines` verbatim.

## Errors

| Seen as | Reported as |
|---|---|
| 403 | told to add `"json"` to `search.formats`, with the base URL named |
| body that is not JSON | the same hint, as a question about `search.formats` |
| `AbortError` / `TimeoutError` | the 20s budget and the base URL |
| anything else, incl. connection refused | `Could not reach SearXNG at <base>` + the original message + "Set SEARXNG_URL" |
| aborted while an error is on its way | `Search cancelled.` with `cancelled: true`, not an error |

## Files

| file | what it holds |
|---|---|
| `index.ts` | everything: parameters, the request, dedup and formatting, both render functions |
| `test-utils/check.mjs` | the offline checks, plus one real search with `--live` |

`details` (`query`, `page`, `returned`, `possiblyMore`, `url`) is what `renderResult` prints: the count and the page.
`possiblyMore` says whether another page exists: 10 results came out and the page is not the last one.

## Testing

`node test-utils/check.mjs` runs offline in about a second: it imports `index.ts`, stubs `fetch` and the pi API, and
asserts the request URL, the error mapping, dedup, formatting and both renderers. `--live` adds one real search
against `SEARXNG_URL` (`http://search.framework:7777` here), so the instance must be reachable and accept JSON.

The check finds `typebox` and `pi-tui` through the `pi` on `PATH`;
`PI_NODE_MODULES=/nix/store/<hash>-pi/lib/pi/node_modules` overrides it. The type check is the tsc recipe in
`../llama-dx/TESTING.md`, naming only `index.ts`.
