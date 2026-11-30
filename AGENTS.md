# AGENTS.md

## Project overview

Lachlan MacWarden is a native macOS application for working with a Linkwarden instance. It is an Xcode project written in Swift and SwiftUI. The app currently includes:

- SwiftUI views and a `NavigationSplitView`-style macOS layout.
- `LinkwardenStore`, an `@Observable` and `@MainActor` state/coordination object.
- `LinkwardenAPIClient`, which uses Foundation networking and async/await to call the Linkwarden API.
- Linkwarden models for links, collections, tags, and link-creation drafts.
- Keychain storage for the API key and `UserDefaults` storage for the server URL.
- Swift Testing unit-test targets and XCTest UI-test targets.

Keep changes focused on the app’s Linkwarden workflow. Do not introduce web-platform patterns or a second persistence/networking stack without a clear need.

## Repository layout

- `Link MacWarden/Link MacWarden/`: application source and assets.
- `Link MacWarden/LinkwardenAPI.swift`: API client, response models, credential handling, and Linkwarden domain models.
- `Link MacWarden/LinkwardenStore.swift`: main-actor application state and user actions.
- `Link MacWarden/Link MacWardenTests/`: unit tests using Swift Testing.
- `Link MacWarden/Link MacWardenUITests/`: macOS UI tests using XCTest.
- `Link MacWarden/Lachlan MacWarden.xcodeproj/`: Xcode project configuration.

## SwiftUI conventions

- Prefer native SwiftUI controls, modifiers, and layout containers over custom AppKit views. Use AppKit only for macOS capabilities that SwiftUI does not provide directly, such as opening URLs through `NSWorkspace`.
- Use `NavigationSplitView` for sidebar/content/detail navigation and design for resizable macOS windows.
- Keep views declarative and small. Move API calls, mutations, loading state, and error handling into `LinkwardenStore` or another focused model rather than embedding business logic in `body`.
- Use `@Observable` models with `@MainActor` isolation consistently with `LinkwardenStore`. Inject shared state through SwiftUI’s environment where appropriate; avoid global mutable state and singleton stores.
- Use `Task`/`.task` for asynchronous view work, and make cancellation and stale-result behavior explicit when a request can outlive the view or search text changes.
- Prefer semantic controls (`Button`, `Menu`, `Picker`, `TextField`, `Form`, `List`) and provide `Label`s with SF Symbols for toolbar and menu actions.
- Use `withAnimation` for user-visible collection/list changes when it improves continuity, but do not animate network loading or error state by default.
- Support keyboard navigation, standard macOS commands/shortcuts where practical, focus management, and accessible labels/values. Do not rely on color alone for status or selection.
- Keep previews useful and deterministic. Use in-memory model containers or small mock stores rather than real credentials or network requests.
- Prefer current Swift language and framework APIs over deprecated equivalents. Match the project’s deployment target before using newer APIs.

## Linkwarden/API rules

- Keep API transport and decoding in `LinkwardenAPIClient`; keep presentation and user-flow state in `LinkwardenStore`.
- Use `URL`, `URLComponents`, `URLRequest`, `URLSession`, `Codable`, and async/await. Do not build query strings or request bodies by unsafe string concatenation.
- Preserve the existing Linkwarden API paths, query parameter names, response envelopes, and coding-key mappings unless the API contract is intentionally being updated.
- Normalize and validate server URLs at the credential boundary. Avoid silently changing a user’s configured server beyond the existing normalization behavior.
- Never log, display, commit, or include API keys in previews, fixtures, screenshots, test output, or error messages. Store the API key in Keychain; use `UserDefaults` only for non-secret settings such as the server URL.
- Surface failures through `LocalizedError` and user-readable `statusMessage` values. Preserve useful HTTP status context without exposing credentials or sensitive response data.
- Treat remote data as incomplete: optional fields and missing names/URLs should have sensible UI fallbacks. Keep link, collection, and tag models `Codable` and value-oriented unless identity/state requirements justify otherwise.
- Keep network work off the main thread while applying observable state changes on the main actor. Avoid force-unwrapping server data or URLs.

## State and persistence

- Keep selection, loading, connection, and transient UI state in the observable store rather than duplicating it in multiple views.
- When changing the selected scope or search behavior, ensure the selected link and displayed results remain synchronized after refreshes, creates, archives, and deletes.
- Do not persist API responses locally unless the feature explicitly requires offline support. If SwiftData is used, define a clear ownership and migration strategy; do not mix the template `Item` model with Linkwarden data accidentally.
- Handle credential changes and disconnect by clearing in-memory authenticated state and sensitive values as well as persistent credentials.

## Testing

- Add focused unit tests for URL normalization, model decoding, display-name/host fallbacks, scope matching, credential behavior, and API error mapping.
- Keep API tests deterministic by injecting a custom `URLSession`/`URLProtocol` or an equivalent test transport. Tests must not call a real Linkwarden server or require a real API key.
- Use Swift Testing (`import Testing`, `@Test`, `#expect`) for new unit tests to match the existing target.
- Use XCTest UI tests for user-visible flows: launch, connection/settings, scope selection, search, adding a link, and destructive-action confirmation. Give important controls stable accessibility identifiers when UI tests need them.
- Test loading, empty, error, and disconnected states—not just the successful populated state.

## Validation

From the repository root, inspect available schemes with:

```sh
xcodebuild -list -project "Link MacWarden/Lachlan MacWarden.xcodeproj"
```

Build and test using an available macOS destination and the project’s scheme, for example:

```sh
xcodebuild test \
  -project "Link MacWarden/Lachlan MacWarden.xcodeproj"
  -scheme "Lachlan MacWarden" \
  -destination 'platform=macOS'
```

If the scheme or destination differs, use the values reported by `xcodebuild -list`. Before finishing, review the Xcode build/test output and check the changed files for compiler warnings or concurrency diagnostics.

## Change hygiene

- Make the smallest change that solves the task and follow the existing naming/style conventions.
- Do not commit changes, add branches, or rewrite unrelated generated/project files unless explicitly requested.
- Keep Xcode project membership and build settings in sync when adding or removing source files.
- Update tests and user-facing copy when behavior changes. Document security, API-contract, migration, or deployment-target implications in the change description.
