# Changelog — UsxToMarkdown

All notable changes to this script will be documented in this file.

---

## [1.0.0] – Initial Release

### Added
- Full **USX**, **USFM**, and **SFM** parsing support.
- Superscript **verse numbers**.
- **Drop‑cap chapter** numbers.
- Paragraph reconstruction for:
  - prose
  - poetry (`q1`, `q2`, `q3`)
  - centered lines (`qc`)
- Optional **footnotes** and **cross-references** (`-IncludeNotes`).
- Optional **inline CSS block** (`-IncludeCss`).
- Optional **per‑chapter two-column layout** (`-TwoColumn`).
- Robust folder/file handling with automatic output folder creation.
- Markdown‑safe character handling and whitespace normalization.

---

## [Unreleased]
- Additional formatting modes
- User‑defined CSS themes
- Pandoc presets for PDF layout
