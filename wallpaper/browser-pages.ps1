# Browser activity is scoped to the same vault sessions as the feed. Never inspect browser
# profiles, personal browsing history, model reasoning, shell commands or tool results.
function Add-BrowserPage($s, [string]$url, [string]$kind, [int64]$ts) {
    if ($url.Length -gt 2048) { return }
    # Keep only simple public-looking HTTPS addresses. Never keep credentials, ports,
    # query parameters, fragments, encoded characters, signing links or long identifiers.
    $url = ($url -split '[?#]', 2)[0]
    if ($url.Length -gt 240 -or $url -notmatch '^https://((?:[a-z0-9][a-z0-9-]{0,62}\.)+[a-z]{2,24})(/[a-z0-9_./~-]*)?\z') { return }
    $domain = $Matches[1].ToLowerInvariant()
    $path = $Matches[2]
    if ($domain -match '\.(local|internal|localhost|lan|home|test|invalid|onion)$' -or $url -match '(?i)(^|[./_-])(oauth|auth|login|logout|signin|signout|reset|token|callback|verify|invite|unsubscribe|password|activate|private|share|checkout|confirm|delete)([./_-]|$)|\.\.|[a-z0-9_~-]{32,}' -or $secretRx.IsMatch($url)) { return }
    if (-not $path) { $path = '/' }
    $url = 'https://' + $domain + $path
    foreach ($item in @($s.pages)) {
        if ($item.url -ceq $url) {
            if ($item.kind -eq 'request' -and $kind -eq 'reply') { return }
            [void]$s.pages.Remove($item)
        }
    }
    Add-Capped $s.pages @{ url=$url; kind=$kind; t=$ts; key=[guid]::NewGuid().ToString('N') } 8
}

function Add-BrowserReply($s, [string]$text, [int64]$ts) {
    # Keep explicit citations separate from navigation requests. Ignore raw user text.
    if ($text -notmatch '\]\(https://') { return }
    foreach ($m in [regex]::Matches($text, '(?i)\]\((https://[^\s()<>]+)\)') | Select-Object -First 8) {
        Add-BrowserPage $s $m.Groups[1].Value 'reply' $ts
    }
}

function Add-BrowserCall($s, [string]$name, $inputData, [int64]$ts) {
    if ($name -notmatch '(?i)^(WebFetch|WebSearch|web_search_call|web_search|browser|browser_open|browser_navigate|web\.run|web__run|mcp__.*(browser|playwright|chrome|cua_repl|__web__|__web_).*)$') { return }
    $s.webAt = $ts
    if ($inputData -is [string]) {
        if ($inputData.Length -gt 32768) { return }
        if ($inputData.TrimStart().StartsWith('{')) {
            try { $inputData = $inputData | ConvertFrom-Json } catch { return }
        } else { $inputData = @{code=$inputData} }
    }
    if ($name -match '(?i)(navigate|webfetch|open|browser$|web_search_call|web\.run|web__run)') {
        foreach ($url in @($inputData.url) + @($inputData.action.url) + @($inputData.open | ForEach-Object { $_.ref_id })) {
            if ($url -is [string]) { Add-BrowserPage $s $url 'request' $ts }
        }
    }
    if ($name -match '(?i)cua_repl|browser.*(js|run)') {
        # Only literal navigation destinations, never arbitrary links in scripts.
        foreach ($m in [regex]::Matches([string]$inputData.code, '(?i)\.(?:goto\(\s*|createBrowserTab\(\s*[^,\r\n]+,\s*|getTab\(\s*\{\s*url\s*:\s*)["''](https://[^"''\s]+)["'']\s*[,)}]') | Select-Object -First 8) {
            Add-BrowserPage $s $m.Groups[1].Value 'request' $ts
        }
    }
}
