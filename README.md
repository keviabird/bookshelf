# Bookshelf

[![CI](https://github.com/keviabird/bookshelf/actions/workflows/ci.yml/badge.svg)](https://github.com/keviabird/bookshelf/actions/workflows/ci.yml)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Strict concurrency](https://img.shields.io/badge/strict%20concurrency-complete-orange)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-informational)
![SwiftData](https://img.shields.io/badge/Storage-SwiftData-informational)

A personal reading tracker for iOS: keep a shelf of books, track reading progress page by page, and add new books from the [Open Library](https://openlibrary.org) catalog.

The app is small on purpose. It exists to show how I build production iOS code: a clear architecture, strict concurrency, storage that stays consistent when writes fail, and a test suite that covers the logic that matters. It is also a working example of an AI-assisted workflow with Claude Code.

> The UI and in-code comments are in Russian; identifiers, commit history and this README are in English.

<p align="center">
  <img src="docs/screenshots/list.png" alt="Shelf" width="250">
  <img src="docs/screenshots/detail.png" alt="Book details" width="250">
  <img src="docs/screenshots/search.png" alt="Open Library search" width="250">
</p>

## Features

- **Shelf** with status filters (want to read / reading / finished), a summary of the shelf and several sort orders; the chosen sort is remembered between launches.
- **Reading progress** by pages, with consistent rules: finishing the last page marks the book as finished, marking a book as finished sets the last page, and so on.
- **Book details** with cover, description, year and progress editing.
- **Search in Open Library** with debounced input, cancellation of outdated requests and duplicate detection against the shelf.
- **Manual adding** with input validation.
- **Import from Goodreads:** pick a CSV export and the books are added in the background, with progress, cancellation, duplicate detection and a summary of what was added or skipped.
- **Safe storage:** a failed save is rolled back and the user sees an error instead of silently losing data.

## Tech stack

Swift 6 · SwiftUI · SwiftData · Swift Concurrency (async/await, `@concurrent`, actors) · Observation (`@Observable`) · URLSession · Swift Testing · XCUITest · SwiftLint · GitHub Actions

No third-party dependencies.

## Architecture

MVVM with a repository layer and a single composition root.

```mermaid
flowchart LR
    View["Views<br/>(SwiftUI)"] --> VM["ViewModels<br/>@Observable, @MainActor"]
    VM --> Repo["BookRepository<br/>(protocol)"]
    VM --> Search["BookSearchService<br/>(protocol)"]
    Repo --> SD["SwiftDataBookRepository<br/>ModelContext"]
    Search --> OL["OpenLibrarySearchService<br/>URLSession, @concurrent"]
    OL --> Mapper["OpenLibraryMapper<br/>DTO → domain"]
    Deps["AppDependencies<br/>composition root"] -.-> SD
    Deps -.-> OL
```

Key decisions:

- **Views never touch SwiftData.** No `@Query` in views: data flows View → ViewModel → `BookRepository`. This keeps every ViewModel testable with an in-memory fake.
- **Every write from the UI goes through the repository and is saved immediately.** On a failed `save()` the repository calls `rollback()` and refetches, because `rollback()` does not restore values in already loaded objects. This behavior is pinned down by `SwiftDataWriteFailureTests`.
- **Bulk import runs in the background and saves in batches.** `BookImporter` is a `@ModelActor` with its own `ModelContext`, the only write path besides the repository, so a large file doesn't block the UI or mix with its pending changes. `Book` is explicitly `nonisolated` so the importer can create books off the main actor; only `Sendable` values cross between actors, never a `Book`. Each batch is saved separately: a failed save rolls back that batch alone, and the summary reports it.
- **Domain rules live in the model.** Status and current page can only be changed through `Book.setStatus` / `Book.setCurrentPage`, so the rules exist in exactly one place.
- **Network types stay inside `Services/Search/`.** Open Library DTOs never leak out; mapping DTO → `BookSearchResult` → `Book` happens only in `OpenLibraryMapper`.
- **One place decides how the app runs.** `AppDependencies.make()` picks live storage and network, sample data for previews and screenshots, or deterministic fakes for UI tests. ViewModels know nothing about launch modes.
- **Swift 6 language mode.** Data-race safety is checked by the compiler, with `MainActor` as the default isolation; stateless types (DTOs, services, pure functions) are explicitly `nonisolated` and `Sendable`, network work runs off the main actor with `@concurrent`.
- **Lightweight migrations.** New model fields get default values so existing stores migrate automatically; covered by `BookMigrationTests`.

## Testing

- **200+ unit tests** with Swift Testing (`@Test`, `#expect`, parameterized tests) for ViewModels, sorting and filtering rules, mapping, search flow, CSV import and storage.
- Storage tests run the **real** `SwiftDataBookRepository` on an in-memory `ModelContainer`, with injectable save failures to verify rollback.
- Search and debounce are tested **without network or real delays**: a fake service actor with gates and an injectable sleeper make async timing deterministic.
- **UI tests** (XCUITest) run against an isolated in-memory store and a fixed search service, and find elements only by accessibility identifiers.
- **CI** runs SwiftLint and the unit tests on every push and pull request.

## AI-assisted development

This project is built with [Claude Code](https://claude.com/claude-code) as a pair programmer. The interesting part is not the generated code but the guardrails around it:

- [`CLAUDE.md`](CLAUDE.md) documents architecture rules, testing conventions and known platform quirks, so the agent follows the same constraints as a human teammate.
- Custom skills in `.claude/skills/`: `new-screen` builds a SwiftUI screen from a Figma frame using the design system in [`DESIGN_SYSTEM.md`](DESIGN_SYSTEM.md); `crash` reproduces a bug with a failing test before fixing it.
- A post-edit hook runs SwiftLint after every change the agent makes.
- Every change still goes through a feature branch, tests and review.

## Running the project

Requirements: Xcode 27, iOS 17+ simulator or device.

```sh
git clone https://github.com/keviabird/bookshelf.git
cd bookshelf
open Bookshelf.xcodeproj
```

Run the unit tests from the command line:

```sh
xcodebuild test -project Bookshelf.xcodeproj -scheme Bookshelf \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:BookshelfTests
```

To launch the app with sample books (useful for screenshots), add the `-seedSampleBooks` launch argument in the scheme.

## Author

Senior iOS developer with 16 years of experience. Open to contract and full-time roles.

[LinkedIn](https://linkedin.com/in/elena-gracheva-85449741)
