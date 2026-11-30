# Preserved Format Actions

## Purpose

This document defines the expected behavior for the **Preserve**, **Open Preserved Format**, and **Download Preserved Format** actions for a selected Linkwarden link. It is a product and implementation review, not an implementation change.

Linkwarden preserves a link asynchronously. A format is available only when the link response reports a usable value for its `image`, `pdf`, `readable`, or `monolith` field. The current app correctly uses those fields to decide which format menu items to show.

## Formats

| User-facing format | Linkwarden format value | Link field | File type |
|---|---:|---|---|
| Screenshot | 0 (PNG) or 1 (JPEG) | `image` | `.png` or `.jpg` |
| PDF | 2 | `pdf` | `.pdf` |
| Readable | 3 | `readable` | `.json` |
| Webpage | 4 | `monolith` | `.html` |

A format must not appear when its link field is absent, empty, or `"unavailable"`. The app should not guess that a format exists merely because the link is preserved in some other format.

## Preserve / Preserve Again

### Intended user experience

**Preserve** means “ask Linkwarden to regenerate the selected link's preserved formats from its current live URL.” It does not preserve locally and does not complete immediately.

1. The action is enabled only for a selected link.
2. Because Linkwarden removes existing preserved copies before rebuilding them, the app should present a destructive confirmation when at least one format already exists.
3. The confirmation should explain that:
   - existing screenshots, PDFs, readable content, and webpage copies will be removed;
   - Linkwarden will fetch the current live page;
   - preservation runs in the server queue and may take time;
   - a failed or unavailable live page can leave the link with fewer or no preserved copies.
4. After confirmation, the app calls `PUT /api/v1/links/{id}/archive`.
5. On accepted success, the app says that preservation was queued. It must not claim that the formats have been refreshed.
6. The UI should show a pending/queued state, refresh the selected link after a reasonable delay or the next explicit refresh, and keep unavailable formats hidden.
7. An API error, permission failure, or network failure must leave the existing local display unchanged and present the server's safe, user-readable error.

### Implemented behavior

The app now labels this action **Preserve Again…**, asks for confirmation when the selected link already has preserved formats, prevents duplicate queue requests while the API call is active, and reports that preservation was queued rather than completed. The user can refresh the library to observe formats as the server's background work finishes.

## Open Preserved Format

### Intended user experience

**Open** is for viewing an already available preserved copy. It must never trigger preservation, overwrite a file, or change the link.

1. The menu lists only formats reported as available for the selected link.
2. Selecting a format creates a fresh, short-lived authorized URL for that specific link and format.
3. The app opens that URL in the user's default browser with `NSWorkspace`.
4. The browser opens Linkwarden's preservation view, which can display the format and offer Linkwarden's own format controls.
5. Errors are shown in the app and no browser window is opened on failure.

For current Linkwarden servers, the intended flow is:

```
app -- authenticated GET /api/v1/preserved/token?linkId=<id>&format=<format>
    <-- signed short-lived preservation URL
app -- NSWorkspace.open(signed URL) --> default browser
browser -- GET /api/v1/preserved/view?token=... --> Linkwarden user-content domain
```

The signed URL is important: it keeps preserved webpage HTML on Linkwarden's configured user-content domain when one is enabled. That separation is a security boundary for untrusted archived HTML. The token is short-lived and must never be logged, persisted, placed in app status text, or reused.

Opening should work for all available formats, including screenshot, PDF, readable content, and webpage. The server determines the content type; the app should not treat readable JSON or webpage HTML as a local document just to open it.

### Implemented behavior

The app requests `GET /api/v1/preserved/token?linkId=<id>&format=<format>`, decodes the signed URL, and hands it directly to macOS for browser opening when the server has `NEXT_PUBLIC_USER_CONTENT_DOMAIN` configured. It never exposes the signed URL in UI state or status text.

Linkwarden returns HTTP 400 from that endpoint when no user-content domain is configured. In that supported server configuration, the app asks the person to choose a save location, downloads the authenticated archive there, and opens that user-selected file with macOS. A browser cannot reliably access a file in an app's sandboxed temporary directory. The fallback preserves access to all formats while the signed browser flow retains isolation for servers that offer it.

## Download Preserved Format

### Intended user experience

**Download** saves an already available preserved copy where the person chooses. It must never queue a preservation job or alter the copy stored by Linkwarden.

1. The menu lists only available formats.
2. Selecting a format presents a save panel before network transfer, with a descriptive suggested filename based on the link title and the correct extension.
3. If the person cancels the save panel, nothing is downloaded and no error is shown.
4. The app downloads the selected bytes with authenticated `GET /api/v1/archives/{id}?format=<format>`.
5. The app writes atomically to the chosen destination and reports the saved filename or location.
6. If the destination already exists, standard macOS save-panel replacement behavior applies; the app must not silently overwrite a file outside that flow.
7. Failures leave no partial destination file and display a safe, actionable error.

Direct archive retrieval is appropriate for download because Linkwarden documents it as the authenticated archive-file endpoint. For the webpage format, a bearer-authenticated app request avoids the browser-style restriction described for a separately configured user-content domain.

### Implemented behavior

Download remains a separate authenticated archive-data request and still writes atomically after the save destination is selected. The suggested filename now uses a sanitized link title plus the link ID and the appropriate format extension. Success feedback identifies both the format and saved filename, and duplicate download requests are prevented while a transfer is active.

## Shared interaction rules

- Disable Open and Download when there is no selected link or no available format.
- Preserve the selected link and selection state while an action is in progress.
- Prevent duplicate requests for the same action while it is already running, and communicate progress accessibly.
- Keep Open, Download, and Preserve distinct in labels, accessibility labels, and status messages.
- Treat 401/403 as an authorization or permission issue, 404 as a missing/expired/unavailable format, and 5xx/network errors as retryable failures. Do not expose API keys or signed URLs in any error text.
- Add deterministic tests for the token request and browser-open handoff, raw-download request, cancelled save panel, write failure, format availability, and preservation confirmation/queue state.

## Validation still recommended

The app now has deterministic unit coverage for signed-URL opening, direct downloads, and preservation confirmation. Before release, validate all three flows against Linkwarden instances both with and without `NEXT_PUBLIC_USER_CONTENT_DOMAIN` configured, because the latter exercises the isolated preserved-webpage route.

## Sources consulted

- [Linkwarden Preservation guide](https://docs.linkwarden.app/usage/preservation)
- [Linkwarden archive retrieval API](https://docs.linkwarden.app/api/retrieves-an-archive-file-by-link-id)
- [Linkwarden short-lived preserved-format URL API](https://docs.linkwarden.app/api/creates-a-short-lived-preserved-format-url)
- [Linkwarden preserved-view streaming API](https://docs.linkwarden.app/api/streams-an-archived-format-from-the-user-content-domain)
- [Linkwarden user-content-domain guidance](https://docs.linkwarden.app/self-hosting/user-content-domain)
