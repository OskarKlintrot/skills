#Requires -Version 7

function Split-ShellCommand {
    # Rough shell tokenizer for bash and PowerShell. Returns an array of segments (token arrays),
    # split on newlines, ';', '&', '|', '(' and ')' outside quotes.
    param([string]$Command, [bool]$IsPowerShell)

    $escape = if ($IsPowerShell) { '`' } else { '\' }
    $segments = [System.Collections.Generic.List[object]]::new()
    $tokens = [System.Collections.Generic.List[string]]::new()
    $sb = [System.Text.StringBuilder]::new()
    $hasToken = $false
    $i = 0
    $n = $Command.Length

    $endToken = {
        if ($hasToken) {
            $tokens.Add($sb.ToString())
            [void]$sb.Clear()
            $hasToken = $false
        }
    }
    # Dot-sourced so they update this function's variables.
    $endSegment = {
        . $endToken
        if ($tokens.Count -gt 0) {
            $segments.Add($tokens.ToArray())
            $tokens.Clear()
        }
    }

    while ($i -lt $n) {
        $c = $Command[$i]

        if ($IsPowerShell -and -not $hasToken -and $c -eq '@' -and $i + 1 -lt $n -and ($Command[$i + 1] -eq '"' -or $Command[$i + 1] -eq "'")) {
            $q = $Command[$i + 1]
            $start = $Command.IndexOf("`n", $i)
            $endMarker = [regex]::Match($Command.Substring([Math]::Max($start, 0)), "\r?\n$q@")
            if ($start -ge 0 -and $endMarker.Success) {
                $bodyStart = $start + 1
                $bodyEnd = $start + $endMarker.Index
                [void]$sb.Append($Command.Substring($bodyStart, [Math]::Max(0, $bodyEnd - $bodyStart)))
                $hasToken = $true
                $i = $start + $endMarker.Index + $endMarker.Length
                continue
            }
        }

        if ($c -eq "'") {
            $close = $Command.IndexOf("'", $i + 1)
            if ($close -lt 0) { $close = $n }
            [void]$sb.Append($Command.Substring($i + 1, $close - $i - 1))
            $hasToken = $true
            $i = $close + 1
            continue
        }

        if ($c -eq '"') {
            $hasToken = $true
            $i++
            while ($i -lt $n -and $Command[$i] -ne '"') {
                $d = $Command[$i]
                if ($d -eq $escape -and $i + 1 -lt $n) {
                    $next = $Command[$i + 1]
                    if ($IsPowerShell) {
                        switch -CaseSensitive ($next) {
                            'n' { [void]$sb.Append("`n") }
                            'r' { }
                            't' { [void]$sb.Append("`t") }
                            default { [void]$sb.Append($next) }
                        }
                    }
                    elseif ($next -in '"', '\', '$', '`') {
                        [void]$sb.Append($next)
                    }
                    else {
                        [void]$sb.Append($d).Append($next)
                    }
                    $i += 2
                    continue
                }
                [void]$sb.Append($d)
                $i++
            }
            $i++
            continue
        }

        if ($c -eq $escape -and $i + 1 -lt $n) {
            $next = $Command[$i + 1]
            if ($next -ne "`n" -and $next -ne "`r") {
                [void]$sb.Append($next)
                $hasToken = $true
            }
            $i += 2
            continue
        }

        if ($c -eq ' ' -or $c -eq "`t" -or $c -eq "`r") {
            . $endToken
            $i++
            continue
        }

        if ($c -in "`n", ';', '&', '|', '(', ')') {
            . $endSegment
            $i++
            continue
        }

        [void]$sb.Append($c)
        $hasToken = $true
        $i++
    }
    . $endSegment
    return , $segments.ToArray()
}

function Get-CommandBaseName {
    param([string]$Token)
    return ([System.IO.Path]::GetFileName($Token) -replace '\.exe$', '').ToLowerInvariant()
}

function Get-ArgString {
    param($ToolArgs, [string[]]$Names)
    foreach ($name in $Names) {
        $prop = $ToolArgs.PSObject.Properties[$name]
        if ($prop -and $prop.Value -is [string] -and $prop.Value.Trim()) { return $prop.Value }
    }
    return $null
}
