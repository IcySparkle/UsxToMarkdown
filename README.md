# UsxToMarkdown

`UsxToMarkdown.ps1` converts **USX**, **USFM**, and **SFM** Bible source files into clean, styled **Markdown** suitable for printing, study layouts, PDF conversion (via Pandoc), or sharing.

This script is part of the broader *USX/USFM processing tools*, but also works entirely on its own.

---

## ✨ Features

### ✔ Superscript Verse Numbers
All verse numbers render as:

```
<sup>1</sup>
```

### ✔ Drop‑cap Chapter Number
At the first verse of each chapter, the chapter number appears as a styled dropcap:

```html
<span class="chapter-dropcap">1</span>
```

### ✔ Optional Footnotes & Cross‑References
If `-IncludeNotes:$true` is enabled, USX/USFM notes become **Markdown footnotes**:

```
[^fn1]: footnote text here
```

### ✔ Optional Inline CSS
When `-IncludeCss:$true`, a `<style>` block is added at the top of each `.md` file with typography presets such as:

- chapter dropcap styling  
- poetry indentation  
- footnote styling  
- column layout rules  

Works in:
- VSCode Markdown preview  
- Obsidian  
- any HTML-based Markdown renderer  
- Pandoc (HTML → PDF)

### ✔ Per‑Chapter Two‑Column Layout
Using `-TwoColumn:$true`, each chapter body is wrapped in:

```html
<div class="two-column">
    ... verses ...
</div>
```

Front matter, book title, and headings remain full-width.

---

## 🧩 Usage

### Convert a single file

```powershell
.\UsxToMarkdown.ps1 -InputPath .\USX_1\MRK.usx -OutputFolder .\Output
```

### Convert an entire folder recursively

```powershell
.\UsxToMarkdown.ps1 -InputPath .\USX_1\ -OutputFolder .\Output
```

### With footnotes, inline CSS, and per‑chapter two columns

```powershell
.\UsxToMarkdown.ps1 `
    -InputPath .\USX_1\MRK.usx `
    -OutputFolder .\Output `
    -IncludeNotes:$true `
    -IncludeCss:$true `
    -TwoColumn:$true
```

---

## 📌 Parameters

| Parameter | Type | Description |
|----------|------|-------------|
| `-InputPath` | string | Required. Path to a `.usx`, `.usfm`, `.sfm` file **or** folder. |
| `-OutputFolder` | string | Optional. If omitted, output is written alongside source file(s). |
| `-IncludeNotes` | bool | Include footnotes & cross-references in Markdown. Default: `false`. |
| `-IncludeCss` | bool | Embed CSS in the output. Default: `true`. |
| `-TwoColumn` | bool | Wrap each chapter in a two-column HTML div. Default: `false`. |

---

## 📄 Output Example (abbreviated)

```markdown
# Mark

### The Messiah’s Herald

<span class="chapter-dropcap">1</span> <sup>1</sup> The beginning of the gospel...

<div class="two-column">
<sup>2</sup> As it is written in Isaiah the prophet...
...
</div>

[^fn1]: Footnote text here.
```

---

## 🧪 Supported Input Types

- USX 2.x XML (Paratext export)
- USFM (Paratext, Bibledit, etc.)
- SFM legacy marker style

---

## 🔧 Requirements

- PowerShell 5.1 (Windows) or PowerShell 7+ (cross‑platform)
- No external modules required

---

## 📜 License

Choose any license (MIT recommended).

---

## 📚 Related Tools

- **UsxToCsv.ps1** — Verse-level CSV output  
- **UsxToPlainText.ps1** — Clean plain text output  

---

## 📝 Changelog

See [`CHANGELOG.md`](CHANGELOG.md) for detailed history.
