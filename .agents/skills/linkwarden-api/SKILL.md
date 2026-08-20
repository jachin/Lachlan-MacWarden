---
name: linkwarden-api
description: Work with Linkwarden's REST API in Link MacWarden. Use when adding or changing API endpoints, request/response models, authentication, link/collection/tag operations, preservation handling, API error mapping, or deterministic API tests.
---

# Linkwarden API skill

Use this skill for all Linkwarden API work in this repository. Treat `Link MacWarden/LinkwardenAPI.swift` as the app's executable API contract and verify any new or changed behavior against the upstream Linkwarden documentation or server implementation before coding.

## Repository architecture

Keep responsibilities separated:

- `Link MacWarden/LinkwardenAPI.swift` owns URL construction, HTTP transport, authentication headers, JSON encoding/decoding, API response envelopes, credentials, and value models.
- `Link MacWarden/LinkwardenStore.swift` owns presentation state and user actions such as refresh, scope selection, creating, archiving, deleting, and opening links.
- SwiftUI views should call store actions and render state; they should not construct API requests or decode API payloads.
- New API functionality normally belongs in `LinkwardenAPIClient`, with a focused store method and UI integration only when the feature is user-facing.

The app uses Foundation `URL`, `URLComponents`, `URLRequest`, `URLSession`, `Codable`, and async/await. Preserve this stack rather than introducing another networking library or persistence layer.

## Base URL and authentication

The user supplies a Linkwarden server URL and API key. `LinkwardenCredentials.normalized(baseURLString:apiKey:)`:

1. Trims surrounding whitespace.
2. Adds `https://` when no scheme is supplied.
3. Accepts only `http` or `https` schemes and requires a host.
4. Removes query and fragment components while preserving a possible path prefix.
5. Trims API-key whitespace but does not otherwise transform the key.

Requests are built relative to the configured base URL, so a server hosted under a path prefix must continue to work. The client sends:

```http
Authorization: Bearer <API key>
Accept: application/json
Content-Type: application/json   # only when a JSON body is present
```

Never log, display, test-fixture, preview, screenshot, or commit an API key. API keys belong in Keychain through `LinkwardenCredentialStore`; only the non-secret server URL belongs in `UserDefaults`. Do not put credentials in URLs or query parameters.

## Current API surface

All paths below are relative to the configured server URL and currently use the `/api/v1` API namespace.

| Operation | Method and path | Query/body | Current decoding |
|---|---|---|---|
| Search links | `GET /api/v1/search` | `searchQueryString` when nonblank; optional integer `cursor` | `SearchResponse`, supporting `data.links`/`data.nextCursor` and legacy/top-level `response` |
| List links | `GET /api/v1/links` | Optional `collectionId`, `tagId`, and nonblank `searchQueryString` | `ResponseEnvelope<[LinkwardenLink]>` |
| List collections | `GET /api/v1/collections` | None | `ResponseEnvelope<[LinkwardenCollection]>` |
| List tags | `GET /api/v1/tags` | None | `TagsResponse`, supporting `data.tags` and top-level `response` |
| Create link | `POST /api/v1/links` | `CreateLinkRequest` JSON | `ResponseEnvelope<LinkwardenLink>` |
| Update link | `PUT /api/v1/links/{id}` | `UpdateLinkRequest` JSON | `ResponseEnvelope<LinkwardenLink>` |
| Archive/preserve link | `PUT /api/v1/links/{id}/archive` | None | `ResponseEnvelope<String>`; result is not used by the app |
| Delete link | `DELETE /api/v1/links` | `{"linkIds":[id]}` JSON | `DeleteLinksResponse`, optionally containing `response.count` |
| Get preserved format URL | `GET /api/v1/preserved/token` | Required `linkId`; `format` defaults to `4` | `ResponseEnvelope<PreservedFormatURL>` with a string `url` |

Do not infer undocumented query parameter names or response shapes. Preserve the exact existing names, paths, methods, and coding-key mappings when modifying these operations.

## Response envelopes and compatibility

The client currently supports two common shapes:

```json
{"response": [...]}
```

and, for search/tags responses, a newer data shape such as:

```json
{"data": {"links": [...], "nextCursor": 123}}
```

Search and tag decoding intentionally fall back from `data` to top-level `response`. Keep this compatibility behavior unless the supported Linkwarden server versions are deliberately narrowed. For a new endpoint, first determine whether the endpoint returns a `response` envelope, a `data` container, a direct payload, or an error object; model that shape explicitly instead of decoding loosely into `[String: Any]`.

All domain models are value-oriented, `Codable`, and resilient to incomplete remote data:

- `LinkwardenLink`: required `id`; optional name, URL, description, preservation fields, collection ID/object, timestamps, and tags. Use `displayName` and `host` fallbacks rather than force-unwrapping missing values.
- `LinkwardenCollection`: required `id` and `name`; optional metadata and `_count.links`, exposed as `linkCount`.
- `LinkwardenTag`: required `id` and `name`; optional owner metadata and `_count.links`, exposed as `linkCount`.
- `LinkSearchPage`: app-facing search results plus optional `nextCursor`.
- `NewLinkDraft`: UI input model; it is not sent directly over the wire.

When Linkwarden returns a field that can be absent, null, or version-dependent, prefer an optional Swift property and provide a sensible presentation fallback.

## Request payloads

### Create link

`createLink(_:)` converts `NewLinkDraft` into `CreateLinkRequest`:

- Blank `name`, `url`, and `description` values become `null` through `nilIfBlank`.
- `type` is currently sent as `"url"`.
- Tags are encoded as objects containing `id` when known and `name`.
- A collection is encoded as an object containing `id` and `name`.

Do not send the UI draft directly or silently change blank-string semantics. Validate any new required input at the UI/store boundary and preserve API-specific encoding in the client.

### Update link

`updateLink(_:)` sends `id`, optional name/URL/description, optional tag objects, and an optional collection containing `id` and `ownerId`. Keep update payloads distinct from create payloads because their collection fields differ.

### Delete link

Deletion is a bulk-shaped request even for one link:

```json
{"linkIds":[123]}
```

Keep the array form and use the endpoint's `DELETE` method.

## HTTP and error handling

`LinkwardenAPIClient.send`:

1. Builds a URL using `URLComponents` and `URLQueryItem`.
2. Applies the HTTP method and headers.
3. Encodes JSON bodies with `JSONEncoder`.
4. Performs `URLSession.data(for:)` asynchronously.
5. Requires an `HTTPURLResponse`.
6. Accepts any 2xx status.
7. Maps non-2xx responses to `LinkwardenAPIError.serverStatus(statusCode, message)`.
8. Maps malformed response data to `decodingFailed`.

Use `LinkwardenAPIError` and `LocalizedError` for user-facing failures. Preserve useful status-code context, but sanitize response text if an upstream error could contain credentials, tokens, or other sensitive data. Do not catch and discard errors merely to make a UI action appear successful.

`LinkwardenStore` should translate failures into `statusMessage` and maintain loading/selection state. Network work must remain asynchronous; observable state updates are applied on the main actor through the store.

## Adding a new endpoint

Before implementation:

1. Check the current upstream Linkwarden API documentation and, when necessary, the server route/controller/schema implementation. Linkwarden is self-hostable and API behavior can vary by version.
2. Record the exact method, path, query names, headers, request JSON, success status behavior, response envelope, pagination semantics, and error shape.
3. Check whether an existing model or envelope can represent the payload without weakening type safety.
4. Decide whether the endpoint belongs only in the client or also needs a store action and UI state.

Then:

1. Add a small `Encodable` request type and/or `Decodable` response type near the existing API types.
2. Add a focused async method to `LinkwardenAPIClient`.
3. Build query parameters with `URLQueryItem`; build paths through the existing URL-component request helper. Never concatenate unescaped query strings or JSON manually.
4. Decode the documented response shape explicitly.
5. Add store coordination for loading, selection, status, cancellation, and stale-result behavior as applicable.
6. Add deterministic unit tests using an injected `URLSession`/`URLProtocol` or equivalent transport.
7. Add or update accessibility identifiers and XCTest UI coverage if the operation is user-visible.

## Testing checklist

API tests must not contact a real Linkwarden server or require a real API key. Cover, as relevant:

- URL normalization with and without schemes, path prefixes, query strings, fragments, invalid schemes, and missing hosts.
- Authorization and content headers without asserting or printing a real secret.
- Correct URL paths, HTTP methods, encoded query items, and JSON bodies.
- `response` and `data` response variants.
- Missing optional fields and malformed payloads.
- 2xx success, non-2xx status mapping, invalid responses, and decoding failures.
- Search cursor handling and blank-query omission.
- Link creation, update, archive, delete, and preserved-URL decoding.
- Store behavior after refresh, scope changes, creates, archives, deletes, disconnect, empty results, and errors.

Use Swift Testing (`import Testing`, `@Test`, `#expect`) for new unit tests. Use XCTest for user-visible macOS flows.

## Source of truth and maintenance

The implementation in `Link MacWarden/LinkwardenAPI.swift` is the source of truth for what this app currently supports. Update this skill whenever an endpoint, payload, model, authentication rule, or compatibility fallback changes. For undocumented or newly discovered Linkwarden features, document the upstream source and server-version assumptions in the code change rather than presenting guesses as guaranteed API behavior.
