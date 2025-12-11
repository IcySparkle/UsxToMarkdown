param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,

    [Parameter(Mandatory = $false)]
    [string]$OutputFolder,

    [bool]$IncludeNotes = $false,
    [bool]$IncludeCss   = $true,
    [bool]$TwoColumn    = $true
)

# Expose IncludeNotes to helpers
$script:IncludeNotes = $IncludeNotes

# -----------------------------
# Helpers: file collection
# -----------------------------

function Get-ScriptureFiles {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "InputPath '$Path' does not exist."
    }

    $item = Get-Item -LiteralPath $Path

    if ($item.PSIsContainer) {
        return Get-ChildItem -LiteralPath $Path -Recurse -File |
            Where-Object { $_.Extension -match '^\.(usx|usfm|sfm)$' }
    }
    else {
        if ($item.Extension -notmatch '^\.(usx|usfm|sfm)$') {
            throw "File '$Path' must be .usx, .usfm, or .sfm."
        }
        return ,$item
    }
}

# -----------------------------
# Shared helpers
# -----------------------------

function Clean-FootnoteText {
    param([string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }

    $t = $Text

    # Strip simple "1:11 " style refs at start (rough but useful)
    $t = $t -replace '^\s*\d+:\d+\s*', ''

    # Collapse whitespace
    $t = $t -replace '\s+', ' '
    $t.Trim()
}

function Add-Chunk {
    param(
        [ref]$Builder,
        [string]$Chunk
    )

    if ([string]::IsNullOrWhiteSpace($Chunk)) { return }

    $chunk = $Chunk.Trim()

    if ([string]::IsNullOrWhiteSpace($Builder.Value)) {
        $Builder.Value = $chunk
    }
    else {
        $last = $Builder.Value[$Builder.Value.Length - 1]
        if ($last -ne ' ' -and $last -ne '(' -and $last -ne '[') {
            $Builder.Value += " "
        }
        $Builder.Value += $chunk
    }
}

# -----------------------------
# USFM-specific helpers
# -----------------------------

function Clean-InlineUsfmText {
    param([string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }

    $t = $Text

    # Remove common inline markers (keep \f / \x for separate handling)
    $t = [System.Text.RegularExpressions.Regex]::Replace(
        $t,
        '\\(it\*?|em\*?|bd\*?|bdit\*?|add\*?|nd\*?|qs\*?|qac\*?|wj\*?|k\*?|ord\*?|xt\*?|xo\*?|xot\*?|xnt\*?|fqa\*?|fr\*?|ft\*?|fv\*?)\s*',
        ''
    )

    # Generic fallback: remove stray \xx markers
    $t = [System.Text.RegularExpressions.Regex]::Replace(
        $t,
        '\\[a-z0-9]+\s*',
        ''
    )

    $t = $t -replace '\s+', ' '
    $t.Trim()
}

function Process-UsfmTextWithFootnotes {
    param(
        [string]$Text,
        [ref]$Footnotes,
        [ref]$FootnoteIndex
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return ""
    }

    # If notes disabled, just strip \f and \x contents
    if (-not $script:IncludeNotes) {
        $noNotes = [System.Text.RegularExpressions.Regex]::Replace(
            $Text,
            '\\[fx]\s+\+?\s*.*?\\[fx]\*',
            '',
            [System.Text.RegularExpressions.RegexOptions]::Singleline
        )
        return (Clean-InlineUsfmText -Text $noNotes)
    }

    # Treat \x ... \x* as \f ... \f*
    $t = [System.Text.RegularExpressions.Regex]::Replace(
        $Text,
        '\\x\s+\+?\s*(?<content>.*?)\\x\*',
        '\f ${content} \f*',
        [System.Text.RegularExpressions.RegexOptions]::Singleline
    )

    $pattern = '\\f\s+\+?\s*(?<content>.*?)\\f\*'

    $result = [System.Text.RegularExpressions.Regex]::Replace(
        $t,
        $pattern,
        {
            param($m)
            $rawContent   = $m.Groups['content'].Value
            $cleanContent = Clean-FootnoteText -Text $rawContent

            if (-not [string]::IsNullOrWhiteSpace($cleanContent)) {
                $id = "fn$($FootnoteIndex.Value)"
                $Footnotes.Value.Add(@{
                    Id   = $id
                    Text = $cleanContent
                })
                $FootnoteIndex.Value++
                return "[^$id]"
            }
            else {
                return ""
            }
        },
        [System.Text.RegularExpressions.RegexOptions]::Singleline
    )

    Clean-InlineUsfmText -Text $result
}

# -----------------------------
# USX inline renderer
# -----------------------------

function Render-InlineNodes {
    param(
        [System.Xml.XmlNodeList]$Nodes,
        [ref]$Footnotes,
        [ref]$FootnoteIndex,
        [int]$CurrentChapter,
        [ref]$IsFirstVerseOfChapter
    )

    $builder = ""

    foreach ($node in $Nodes) {
        switch ($node.NodeType) {
            'Text' {
                $text = $node.InnerText
                if (-not [string]::IsNullOrWhiteSpace($text)) {
                    $text = $text -replace '\s+', ' '
                    Add-Chunk -Builder ([ref]$builder) -Chunk $text
                }
            }

            'Element' {
                switch ($node.LocalName) {

                    'verse' {
                        $numAttr = $node.Attributes["number"]
                        if (-not $numAttr) { break }

                        $num = [int]$numAttr.Value

                        if ($IsFirstVerseOfChapter.Value -and $CurrentChapter -gt 0) {
                            $frag = "<span class=""chapter-dropcap"">$CurrentChapter</span> <sup>$num</sup>"
                            $IsFirstVerseOfChapter.Value = $false
                        }
                        else {
                            $frag = "<sup>$num</sup>"
                        }
                        Add-Chunk -Builder ([ref]$builder) -Chunk $frag
                    }

                    'char' {
                        $inner = Render-InlineNodes -Nodes $node.ChildNodes `
                                  -Footnotes ([ref]$Footnotes) `
                                  -FootnoteIndex ([ref]$FootnoteIndex) `
                                  -CurrentChapter $CurrentChapter `
                                  -IsFirstVerseOfChapter ([ref]$IsFirstVerseOfChapter)
                        Add-Chunk -Builder ([ref]$builder) -Chunk $inner
                    }

                    'ref' {
                        $inner = $node.InnerText
                        if (-not [string]::IsNullOrWhiteSpace($inner)) {
                            $inner = $inner -replace '\s+', ' '
                            Add-Chunk -Builder ([ref]$builder) -Chunk $inner
                        }
                    }

                    'note' {
                        if (-not $script:IncludeNotes) { break }

                        $noteText = Clean-FootnoteText -Text $node.InnerText
                        if (-not [string]::IsNullOrWhiteSpace($noteText)) {
                            $id = "fn$($FootnoteIndex.Value)"
                            $Footnotes.Value.Add(@{ Id = $id; Text = $noteText })
                            $FootnoteIndex.Value++
                            Add-Chunk -Builder ([ref]$builder) -Chunk "[^$id]"
                        }
                    }

                    default {
                        $inner = $node.InnerText
                        if (-not [string]::IsNullOrWhiteSpace($inner)) {
                            $inner = $inner -replace '\s+', ' '
                            Add-Chunk -Builder ([ref]$builder) -Chunk $inner
                        }
                    }
                }
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($builder)) { return "" }

    $builder = $builder -replace '\s+', ' '
    $builder.Trim()
}

# -----------------------------
# USX → Markdown
# -----------------------------

function Convert-UsxXmlToMarkdown {
    param(
        [xml]$Doc,
        [string]$SourceName
    )

    $output        = New-Object System.Collections.Generic.List[string]
    $footnotes     = New-Object System.Collections.Generic.List[object]
    $footnoteIndex = 1

    $bookHeadingWritten    = $false
    $currentChapter        = 0
    $IsFirstVerseOfChapter = $false
    $twoColumnOpened       = $false

    $root = $Doc.usx
    if (-not $root) {
        throw "USX file '$SourceName' does not have a <usx> root."
    }

    # Book metadata
    $bookNode = $root.book
    $bookCode = $null
    $bookName = $null

    if ($bookNode) {
        $codeAttr = $bookNode.Attributes["code"]
        if ($codeAttr) { $bookCode = $codeAttr.Value }

        $nameAttr = $bookNode.Attributes["name"]
        if ($nameAttr) { $bookName = $nameAttr.Value }
    }

    $bookTitle = if ($bookName) {
        $bookName
    } elseif ($bookCode) {
        $bookCode
    } else {
        [System.IO.Path]::GetFileNameWithoutExtension($SourceName)
    }

    # Pre-pass for mt / toc1
    foreach ($n in $root.ChildNodes) {
        if ($n.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($n.LocalName -ne 'para') { continue }

        $sa = $n.Attributes["style"]
        if (-not $sa) { continue }
        $style = $sa.Value

        if ($style -eq 'mt' -or $style -eq 'toc1') {
            $t = ($n.InnerText -replace '\s+', ' ').Trim()
            if ($t) {
                $bookTitle = $t
                break
            }
        }
    }

    foreach ($node in $root.ChildNodes) {

        if ($node.NodeType -ne [System.Xml.XmlNodeType]::Element) {
            continue
        }

        switch ($node.LocalName) {

            'chapter' {
                $numAttr = $node.Attributes["number"]
                if (-not $numAttr) { break }

                # Close previous chapter wrapper if any
                if ($TwoColumn -and $twoColumnOpened) {
                    $output.Add("</div>")
                    $output.Add("")
                    $twoColumnOpened = $false
                }

                $currentChapter        = [int]$numAttr.Value
                $IsFirstVerseOfChapter = $true

                if (-not $bookHeadingWritten) {
                    $output.Add("# $bookTitle")
                    $output.Add("")
                    $bookHeadingWritten = $true
                }

                # Open new wrapper for this chapter (body will begin at first para/verse)
                if ($TwoColumn) {
                    $output.Add("")
                    $output.Add('<div class="two-column">')
                    $output.Add("")
                    $twoColumnOpened = $true
                }
            }

            'para' {
                $styleAttr = $node.Attributes["style"]
                $style = if ($styleAttr) { $styleAttr.Value } else { "" }

                switch ($style) {

                    'ide'  { continue }
                    'rem'  { continue }
                    'toc1' { continue }
                    'toc2' { continue }
                    'toc3' { continue }
                    'mt'   { continue }

                    's1' {
                        $heading = ($node.InnerText -replace '\s+', ' ').Trim()
                        if ($heading) {
                            $output.Add("### $heading")
                            $output.Add("")
                        }
                    }

                    'b' {
                        $output.Add("")
                    }

                    'q1' {
                        $paraText = Render-InlineNodes -Nodes $node.ChildNodes `
                                     -Footnotes ([ref]$footnotes) `
                                     -FootnoteIndex ([ref]$footnoteIndex) `
                                     -CurrentChapter $currentChapter `
                                     -IsFirstVerseOfChapter ([ref]$IsFirstVerseOfChapter)
                        if ($paraText) {
                            $output.Add("> <span class=""poetry-indent-1"">$paraText</span>")
                            $output.Add("")
                        }
                    }

                    'q2' {
                        $paraText = Render-InlineNodes -Nodes $node.ChildNodes `
                                     -Footnotes ([ref]$footnotes) `
                                     -FootnoteIndex ([ref]$footnoteIndex) `
                                     -CurrentChapter $currentChapter `
                                     -IsFirstVerseOfChapter ([ref]$IsFirstVerseOfChapter)
                        if ($paraText) {
                            $output.Add("> <span class=""poetry-indent-2"">$paraText</span>")
                            $output.Add("")
                        }
                    }

                    'q3' {
                        $paraText = Render-InlineNodes -Nodes $node.ChildNodes `
                                     -Footnotes ([ref]$footnotes) `
                                     -FootnoteIndex ([ref]$footnoteIndex) `
                                     -CurrentChapter $currentChapter `
                                     -IsFirstVerseOfChapter ([ref]$IsFirstVerseOfChapter)
                        if ($paraText) {
                            $output.Add("> <span class=""poetry-indent-2"">$paraText</span>")
                            $output.Add("")
                        }
                    }

                    'qc' {
                        $paraText = Render-InlineNodes -Nodes $node.ChildNodes `
                                     -Footnotes ([ref]$footnotes) `
                                     -FootnoteIndex ([ref]$footnoteIndex) `
                                     -CurrentChapter $currentChapter `
                                     -IsFirstVerseOfChapter ([ref]$IsFirstVerseOfChapter)
                        if ($paraText) {
                            $output.Add("<div class=""center-line"">$paraText</div>")
                            $output.Add("")
                        }
                    }

                    default {
                        $paraText = Render-InlineNodes -Nodes $node.ChildNodes `
                                     -Footnotes ([ref]$footnotes) `
                                     -FootnoteIndex ([ref]$footnoteIndex) `
                                     -CurrentChapter $currentChapter `
                                     -IsFirstVerseOfChapter ([ref]$IsFirstVerseOfChapter)
                        if ($paraText) {
                            $output.Add($paraText)
                            $output.Add("")
                        }
                    }
                }
            }

            default { }
        }
    }

    if ($TwoColumn -and $twoColumnOpened) {
        $output.Add("</div>")
        $output.Add("")
    }

    if ($script:IncludeNotes -and $footnotes.Count -gt 0) {
        $output.Add("")
        $output.Add("---")
        $output.Add("")
        foreach ($fn in $footnotes) {
            $output.Add("[^$($fn.Id)]: $($fn.Text)")
        }
    }

    $output.ToArray()
}

# -----------------------------
# USFM/SFM → Markdown
# -----------------------------

function Convert-UsfmTextToMarkdown {
    param(
        [string[]]$Lines,
        [string]$SourceName
    )

    $output        = New-Object System.Collections.Generic.List[string]
    $footnotes     = New-Object System.Collections.Generic.List[object]
    $footnoteIndex = 1

    $bookId                = ""
    $bookTitle             = $null
    $bookHeadingWritten    = $false
    $currentChapter        = 0
    $IsFirstVerseOfChapter = $false
    $twoColumnOpened       = $false

    $paragraphBuffer = ""

    foreach ($rawLine in $Lines) {
        if ($null -eq $rawLine) { continue }
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }

        # --- Book / title ---

        if ($line -match '^\s*\\id\s+(\S+)\s*(.*)$') {
            $bookId = $matches[1]
            $possibleTitle = $matches[2].Trim()
            if ($possibleTitle) { $bookTitle = $possibleTitle }
            continue
        }

        if (-not $bookTitle) {
            if ($line -match '^\s*\\mt1\s+(.+)$') {
                $bookTitle = $matches[1].Trim()
                continue
            }
            if ($line -match '^\s*\\toc1\s+(.+)$') {
                $bookTitle = $matches[1].Trim()
                continue
            }
            if ($line -match '^\s*\\h\s+(.+)$') {
                $bookTitle = $matches[1].Trim()
                continue
            }
        }

        # --- Chapter marker ---

        if ($line -match '^\s*\\c\s+(\d+)') {
            $chapter = [int]$matches[1]

            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }

            if (-not $bookHeadingWritten) {
                $heading = if ($bookTitle) {
                    $bookTitle
                } elseif ($bookId) {
                    $bookId
                } else {
                    [System.IO.Path]::GetFileNameWithoutExtension($SourceName)
                }

                $output.Add("# $heading")
                $output.Add("")
                $bookHeadingWritten = $true
            }

            # Close previous chapter wrapper
            if ($TwoColumn -and $twoColumnOpened) {
                $output.Add("</div>")
                $output.Add("")
                $twoColumnOpened = $false
            }

            $currentChapter        = $chapter
            $IsFirstVerseOfChapter = $true

            # Open wrapper for this chapter
            if ($TwoColumn) {
                $output.Add("")
                $output.Add('<div class="two-column">')
                $output.Add("")
                $twoColumnOpened = $true
            }
            continue
        }

        # --- Section heading ---

        if ($line -match '^\s*\\s1\s+(.+)$') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }

            $headingText = Clean-InlineUsfmText -Text $matches[1].Trim()
            if ($headingText) {
                $output.Add("### $headingText")
                $output.Add("")
            }
            continue
        }

        # --- Blank spacer ---

        if ($line -match '^\s*\\b\b') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }
            $output.Add("")
            continue
        }

        # --- Paragraph styles ---

        $paragraphStyle = ""

        if ($line -match '^\s*\\(p|m|pmo)\b') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }
            $paragraphStyle = "body"
            $line = [System.Text.RegularExpressions.Regex]::Replace(
                $line,
                '^\s*\\(p|m|pmo)\b\s*',
                ''
            ).Trim()
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
        }
        elseif ($line -match '^\s*\\q1\b') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }
            $paragraphStyle = "q1"
            $line = [System.Text.RegularExpressions.Regex]::Replace(
                $line,
                '^\s*\\q1\b\s*',
                ''
            ).Trim()
        }
        elseif ($line -match '^\s*\\q2\b') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }
            $paragraphStyle = "q2"
            $line = [System.Text.RegularExpressions.Regex]::Replace(
                $line,
                '^\s*\\q2\b\s*',
                ''
            ).Trim()
        }
        elseif ($line -match '^\s*\\q3\b') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }
            $paragraphStyle = "q3"
            $line = [System.Text.RegularExpressions.Regex]::Replace(
                $line,
                '^\s*\\q3\b\s*',
                ''
            ).Trim()
        }
        elseif ($line -match '^\s*\\qc\b') {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }
            $paragraphStyle = "qc"
            $line = [System.Text.RegularExpressions.Regex]::Replace(
                $line,
                '^\s*\\qc\b\s*',
                ''
            ).Trim()
        }

        # --- Lines with verse markers ---

        if ($line -match '\\v\s+\d+') {

            $versePattern = '\\v\s+(\d+)\s*(.*?)(?=(\\v\s+\d+)|$)'
            $matches = [System.Text.RegularExpressions.Regex]::Matches(
                $line,
                $versePattern,
                [System.Text.RegularExpressions.RegexOptions]::Singleline
            )

            $poemBuilder = ""

            foreach ($m in $matches) {
                $verseNum  = $m.Groups[1].Value
                $verseText = $m.Groups[2].Value

                $cleanText = Process-UsfmTextWithFootnotes -Text $verseText `
                                  -Footnotes ([ref]$footnotes) `
                                  -FootnoteIndex ([ref]$footnoteIndex)

                if ($cleanText) {
                    if ($IsFirstVerseOfChapter -and $currentChapter -gt 0) {
                        $frag = "<span class=""chapter-dropcap"">$currentChapter</span> <sup>$verseNum</sup> $cleanText"
                        $IsFirstVerseOfChapter = $false
                    }
                    else {
                        $frag = "<sup>$verseNum</sup> $cleanText"
                    }

                    if ($paragraphStyle -eq "q1" -or
                        $paragraphStyle -eq "q2" -or
                        $paragraphStyle -eq "q3" -or
                        $paragraphStyle -eq "qc") {

                        Add-Chunk -Builder ([ref]$poemBuilder) -Chunk $frag
                    }
                    else {
                        if ([string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                            $paragraphBuffer = $frag
                        }
                        else {
                            $paragraphBuffer += " " + $frag
                        }
                    }
                }
            }

            if ($poemBuilder) {
                if     ($paragraphStyle -eq "q1") { $output.Add("> <span class=""poetry-indent-1"">$poemBuilder</span>") }
                elseif ($paragraphStyle -eq "q2") { $output.Add("> <span class=""poetry-indent-2"">$poemBuilder</span>") }
                elseif ($paragraphStyle -eq "q3") { $output.Add("> <span class=""poetry-indent-2"">$poemBuilder</span>") }
                elseif ($paragraphStyle -eq "qc") { $output.Add("<div class=""center-line"">$poemBuilder</div>") }
                $output.Add("")
            }

            continue
        }

        # --- Paragraph style without verses ---

        if ($paragraphStyle -eq "body") {
            $cleanPara = Clean-InlineUsfmText -Text $line
            if ($cleanPara) {
                if ([string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                    $paragraphBuffer = $cleanPara
                }
                else {
                    $paragraphBuffer += " " + $cleanPara
                }
            }
            continue
        }

        if ($paragraphStyle -eq "q1" -or
            $paragraphStyle -eq "q2" -or
            $paragraphStyle -eq "q3" -or
            $paragraphStyle -eq "qc") {

            $cleanText = Process-UsfmTextWithFootnotes -Text $line `
                              -Footnotes ([ref]$footnotes) `
                              -FootnoteIndex ([ref]$footnoteIndex)

            if ($cleanText) {
                if     ($paragraphStyle -eq "q1") { $output.Add("> <span class=""poetry-indent-1"">$cleanText</span>") }
                elseif ($paragraphStyle -eq "q2") { $output.Add("> <span class=""poetry-indent-2"">$cleanText</span>") }
                elseif ($paragraphStyle -eq "q3") { $output.Add("> <span class=""poetry-indent-2"">$cleanText</span>") }
                elseif ($paragraphStyle -eq "qc") { $output.Add("<div class=""center-line"">$cleanText</div>") }
                $output.Add("")
            }
            continue
        }

        # --- Fallback: plain paragraph after chapter start ---

        if ($currentChapter -gt 0) {
            if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
                $output.Add($paragraphBuffer.Trim())
                $output.Add("")
                $paragraphBuffer = ""
            }

            $cleanPara = Clean-InlineUsfmText -Text $line
            if ($cleanPara) {
                $output.Add($cleanPara)
                $output.Add("")
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($paragraphBuffer)) {
        $output.Add($paragraphBuffer.Trim())
        $output.Add("")
    }

    if ($TwoColumn -and $twoColumnOpened) {
        $output.Add("</div>")
        $output.Add("")
    }

    if ($script:IncludeNotes -and $footnotes.Count -gt 0) {
        $output.Add("")
        $output.Add("---")
        $output.Add("")
        foreach ($fn in $footnotes) {
            $output.Add("[^$($fn.Id)]: $($fn.Text)")
        }
    }

    $output.ToArray()
}

# -----------------------------
# MAIN
# -----------------------------

$files = Get-ScriptureFiles -Path $InputPath

if (-not $files -or $files.Count -eq 0) {
    Write-Warning "No .usx, .usfm, or .sfm files found for '$InputPath'."
    return
}

# Resolve/create OutputFolder once
$resolvedOutputFolder = $null
if ($OutputFolder) {
    $resolvedOutputFolder = Resolve-Path -LiteralPath $OutputFolder -ErrorAction SilentlyContinue
    if (-not $resolvedOutputFolder) {
        $newFolder = New-Item -ItemType Directory -Path $OutputFolder -Force
        $resolvedOutputFolder = $newFolder.FullName
    }
    else {
        $resolvedOutputFolder = $resolvedOutputFolder.Path
    }
}

foreach ($file in $files) {
    Write-Host "Processing: $($file.FullName)"

    $raw = Get-Content -LiteralPath $file.FullName -Raw
    if ([string]::IsNullOrWhiteSpace($raw)) {
        Write-Warning "File '$($file.FullName)' is empty. Skipping."
        continue
    }

    $ext     = $file.Extension.ToLowerInvariant()
    $mdLines = $null

    if ($ext -eq ".usx") {
        try { [xml]$doc = $raw }
        catch {
            Write-Warning "Failed to parse '$($file.FullName)' as XML: $_"
            continue
        }
        $mdLines = Convert-UsxXmlToMarkdown -Doc $doc -SourceName $file.Name
    }
    else {
        $lines  = $raw -split "`r?`n"
        $mdLines = Convert-UsfmTextToMarkdown -Lines $lines -SourceName $file.Name
    }

    if (-not $mdLines -or $mdLines.Count -eq 0) {
        Write-Warning "No Markdown content produced for '$($file.FullName)'. Skipping."
        continue
    }

    $targetFolder = if ($resolvedOutputFolder) { $resolvedOutputFolder } else { $file.DirectoryName }
    $outName      = [System.IO.Path]::GetFileNameWithoutExtension($file.Name) + ".md"
    $outPath      = Join-Path -Path $targetFolder -ChildPath $outName

    $finalLines = New-Object System.Collections.Generic.List[string]

    if ($IncludeCss) {
        $finalLines.Add("<!-- bible-style-v1 -->")
        $finalLines.Add("<style>")
        $finalLines.Add(".chapter-dropcap { font-size: 2.9rem; font-weight: bold; float: left; line-height: 0.8; margin-right: 0.35em; font-family: serif; color: #000; }")
        $finalLines.Add(".chapter-dropcap + sup { font-size: 1.1rem; vertical-align: super; }")
        $finalLines.Add("sup { font-size: 0.65em; vertical-align: super; color: #444; }")
        $finalLines.Add("blockquote { margin-left: 1.5em; margin-right: 1em; padding-left: 0.8em; border-left: 3px solid #bbb; font-family: serif; color: #333; }")
        $finalLines.Add("blockquote p { margin: 0.25em 0; }")
        $finalLines.Add(".poetry-indent-1 { margin-left: 0; }")
        $finalLines.Add(".poetry-indent-2 { margin-left: 2em; }")
        $finalLines.Add(".center-line { text-align: center; font-style: italic; margin: 0.4em 0; }")
        $finalLines.Add("h3 { margin-top: 1.2em; margin-bottom: 0.3em; font-family: serif; color: #111; }")
        $finalLines.Add("p { margin-top: 0.65em; margin-bottom: 0.75em; line-height: 1.45; font-family: serif; }")
        $finalLines.Add("footer, .footnotes { font-size: 0.75em; color: #555; margin-top: 2em; border-top: 1px solid #ccc; padding-top: 0.5em; }")
        $finalLines.Add(".two-column { column-count: 2; column-gap: 2em; }")
        $finalLines.Add("</style>")
        $finalLines.Add("")
    }

    foreach ($l in $mdLines) {
        $finalLines.Add($l)
    }

    [System.IO.File]::WriteAllLines($outPath, $finalLines, [System.Text.Encoding]::UTF8)

    Write-Host " → Wrote: $outPath"
}

Write-Host "Done."
