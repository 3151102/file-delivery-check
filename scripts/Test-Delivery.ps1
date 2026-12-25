[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string[]] $Path,
    [string[]] $Link,
    [switch] $AllowEmpty
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$checkDraft = $PSBoundParameters.ContainsKey('Link')
if ($checkDraft -and (@($Link).Count -ne $Path.Count)) {
    throw 'Supply one draft link for each file in the same order.'
}

$issues = [System.Collections.Generic.List[string]]::new()
$results = for ($index = 0; $index -lt $Path.Count; $index++) {
    $source = $Path[$index]
    try {
        $file = Get-Item -LiteralPath $source -Force
        if ($file -isnot [System.IO.FileInfo]) { throw 'Expected a regular file.' }
        $absolute = $file.FullName
        if ($absolute -match '[\x00-\x1f\x7f]') { throw 'Control character in path.' }

        $stream = $file.OpenRead()
        try {
            $size = $stream.Length
            if ($size -eq 0 -and !$AllowEmpty) { throw 'Empty file.' }
            if ($size -gt 0 -and $stream.ReadByte() -lt 0) { throw 'Read failed.' }
        } finally {
            $stream.Dispose()
        }

        $portable = $absolute.Replace([IO.Path]::DirectorySeparatorChar, [char]'/')
        $target = $portable.Replace('%','%25').Replace('#','%23').Replace('?','%3F')
        $target = $target.Replace('<','%3C').Replace('>','%3E').Replace('&','%26')
        $target = $target.Replace('\','%5C')
        $label = $file.Name -replace '([\\\[\]*_\x60<>~&])','\$1'
        $markdown = '[{0}](<{1}>)' -f $label, $target
        if ($checkDraft -and ![string]::Equals($Link[$index], $markdown, [StringComparison]::Ordinal)) {
            throw 'Draft link differs from the canonical link. Regenerate it without -Link.'
        }
        $destination = [regex]::Match($markdown, '\]\(<([^<>]+)>\)$')
        if (!$destination.Success) { throw 'Invalid Markdown target.' }
        $decoded = [Uri]::UnescapeDataString($destination.Groups[1].Value)
        $resolved = Get-Item -LiteralPath $decoded -Force
        if (![string]::Equals($resolved.FullName, $absolute, [StringComparison]::Ordinal)) {
            throw 'Link resolves to a different path.'
        }
        [pscustomobject]@{
            Markdown = $markdown
            Path = $absolute
            Directory = $file.DirectoryName
            Bytes = $size
        }
    } catch {
        $issues.Add(('{0} - {1}' -f $source, $_.Exception.Message))
    }
}
if ($issues.Count) { throw ($issues -join [Environment]::NewLine) }
$results
