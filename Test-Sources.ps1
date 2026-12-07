param(
    # Saved live Continente pages; they are not in the repo, so their checks are skipped when the files are missing.
    # LiveProductPath must be an in-stock product page for LiveProductUrl.
    [string]$LiveSearchPath = '/tmp/fazguita-continente-search.html',
    [string]$LiveProductPath = '/tmp/fazguita-continente-product.html',
    [string]$LiveProductUrl = 'https://www.continente.pt/produto/raging-surf-8883689.html'
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Watch-Pokemon.ps1"
function Assert($Condition, $Message) { if (-not $Condition) { throw $Message } }
function Reject($Action) { $failed=$false; try { & $Action } catch { $failed=$true }; Assert $failed 'Expected rejection.' }
# Live search tile shape: the inner product-tile card carries pid-<sku> and, when sold out, ct-product-tile-out-of-stock.
function Tile($Sku, [string]$Slug = 'item', [bool]$Available = $true) {
    $stock = if ($Available) { '' } else { ' ct-product-tile-out-of-stock' }
    "<div class=`"product`" data-pid=`"$Sku`"><div class=`"product-tile col-product-tile pid-$Sku$stock ct-product-tile`"><a href=`"/produto/$Slug-$Sku.html`"></a></div></div>"
}
function Footer($Total, $Size = 35, $Page = 0) { "<div class=`"grid-footer`" data-total-count=`"$Total`" data-page-size=`"$Size`" data-page-number=`"$Page`"></div>" }
function Pdp($Sku, [string]$Name, [string]$Availability = 'InStock') {
    '<script type="application/ld+json">{"@type":"Product","sku":"' + $Sku + '","name":"' + $Name + '","offers":{"availability":"https://schema.org/' + $Availability + '"}}</script>'
}
$shop = Get-Source 'https://example.com/collections/cards/products.json?sort=x#top'
Assert ($shop.url -eq 'https://example.com/collections/cards') 'Collection canonicalization failed.'
Assert ((Get-Source 'https://example.com/products/box').endpoint -eq 'https://example.com/products/box.json') 'Product endpoint failed.'
foreach ($url in @('http://example.com/products/box','https://user:pass@example.com/products/box','https://example.com/search','https://www.continente.pt/pesquisa','https://www.continente.pt/pesquisa/?q=%20')) { Reject { Get-Source $url } }
$search = Get-Source 'https://continente.pt/pesquisa/?utm=1&srule=Continente&q=pokemon+tcg&start=0&pmin=0.01#frag'
Assert ($search.kind -eq 'continente-search') 'Search kind failed.'
Assert ($search.url -eq 'https://www.continente.pt/pesquisa/?pmin=0.01&q=pokemon%20tcg&srule=Continente&start=0') 'Search canonicalization failed.'
Assert ((Get-Source 'https://www.continente.pt/pesquisa?q=pokemon').url -eq 'https://www.continente.pt/pesquisa/?q=pokemon') 'Search path must keep trailing slash.'
Reject { Get-Source 'https://www.continente.pt/pesquisa/?q=pokemon&q=cards' }
Reject { Get-Source 'https://www.continente.pt/pesquisa/?q=pokemon&start=-1' }
Reject { Get-Source 'https://www.continente.pt/pesquisa/?q=pokemon&sz=0' }
$product = @{id=1;title='Box';handle='box';variants=@(@{available=$true})}
Assert ((Get-Changes @($product) @{} $true $shop.origin).url -eq 'https://example.com/products/box') 'Wrong origin.'
foreach ($value in @('true',1,$null)) { $product.variants[0].available=$value; Reject { Get-Changes @($product) @{'1'=@{available=$false}} $true } }
$product.variants=@(@{}); Reject { Get-Availability $product }
$source = Get-Source 'https://www.continente.pt/produto/cards-8883406.html'
function Html($Availability='https://schema.org/InStock') {
    '<script type="application/ld+json">' + (@{'@graph'=@(@{'@type'='Product';sku='123';name='Recommendation';offers=@{availability='https://schema.org/OutOfStock'}},@{'@type'='Product';sku='8883406';name='Cards';offers=@{availability=$Availability}})} | ConvertTo-Json -Depth 8 -Compress) + '</script>'
}
Assert ((Convert-SourceBody (Html) $source).variants[0].available) 'Matching structured product missed.'
Assert (-not (Convert-SourceBody (Html 'https://schema.org/SoldOut') $source).variants[0].available) 'SoldOut missed.'
Reject { Convert-SourceBody (Html 'https://schema.org/PreOrder') $source }
Reject { Convert-SourceBody (Html $null) $source }
$button='<button data-container="pdp" data-pid="8883406" data-outofstock="true">'
Assert (-not (Convert-SourceBody ((Html)+$button) $source).variants[0].available) 'PDP sold-out override missed.'
Assert ((Convert-SourceBody ((Html)+$button.Replace('8883406','123')) $source).variants[0].available) 'Recommendation button affected stock.'
Reject { Convert-SourceBody ((Html)+$button.Replace('true','unknown')) $source }
Assert (-not (Convert-SourceBody ((Html)+'<button data-container="pdp" data-pid="8883406" disabled data-outofstock="false">') $source).variants[0].available) 'Disabled PDP button missed.'
Reject { Convert-SourceBody ((Html)+(Html)) $source }
$conflict='<script type="application/ld+json">{"@type":"Product","sku":"8883406","name":"Cards","offers":[{"availability":"https://schema.org/InStock"},{"availability":"https://schema.org/OutOfStock"}]}</script>'
Reject { Convert-SourceBody $conflict $source }
if (Test-Path -LiteralPath $LiveProductPath) {
    $liveSource = Get-Source $LiveProductUrl
    $realPdp = Get-Content -LiteralPath $LiveProductPath -Raw
    Assert ((Convert-SourceBody $realPdp $liveSource).variants[0].available) 'Live in-stock PDP (InStock JSON-LD, enabled button, always-true wrapper) must read as available.'
    $otherSku = Get-Source 'https://www.continente.pt/produto/other-9999999.html'
    Reject { Convert-SourceBody $realPdp $otherSku }
} else { Write-Warning "SKIP live product page checks: $LiveProductPath not found." }
# Continente renders the product-detail wrapper as sold out on every page (in stock or not) and fixes it client-side,
# so the wrapper attribute/class must not affect availability.
$wrapper = '<div class="row product-detail product-wrapper product-out-of-stock" data-pid="8883406" data-is-product-out-of-stock="true">'
Assert ((Convert-SourceBody ((Html)+$wrapper) $source).variants[0].available) 'Always-true wrapper must not force OOS.'
Assert ((Convert-SourceBody ((Html)+$wrapper.Replace('true','maybe')) $source).variants[0].available) 'Unknown wrapper attr must be ignored.'
Assert ((Convert-SourceBody ((Html)+$wrapper+'<button data-container="pdp" data-pid="8883406" data-outofstock="false">') $source).variants[0].available) 'Live in-stock shape must read as available.'
Assert (-not (Convert-SourceBody ((Html 'https://schema.org/OutOfStock')+$wrapper) $source).variants[0].available) 'OutOfStock JSON-LD must still read as sold out.'
$origin = 'https://www.continente.pt'
if (Test-Path -LiteralPath $LiveSearchPath) {
    # Checks that hold for any day's results: every tile on the page is found, with its own URL and stock flag.
    $realSearch = Get-Content -LiteralPath $LiveSearchPath -Raw
    $footer = Get-ContinenteSearchFooter $realSearch
    $liveTiles = @(Get-ContinenteSearchTiles $realSearch $origin)
    $expectedTiles = [Math]::Min($footer.pageSize, $footer.totalCount - $footer.pageNumber * $footer.pageSize)
    Assert ($liveTiles.Count -gt 0 -and $liveTiles.Count -eq $expectedTiles) "Live search found $($liveTiles.Count) tiles; footer expects $expectedTiles."
    foreach ($tile in $liveTiles) {
        Assert ($tile.url -match ('^https://www\.continente\.pt/produto/.+-' + $tile.sku + '\.html$')) "Live search tile URL mismatch: $($tile.url)"
        Assert ($tile.available -is [bool]) "Live search tile $($tile.sku) has no stock flag."
    }
    Write-Host "Live search page: $($liveTiles.Count) tiles, $(@($liveTiles | Where-Object { -not $_.available }).Count) sold out."
} else { Write-Warning "SKIP live search page checks: $LiveSearchPath not found." }
$emptyFooter = Footer 0
Assert ((Get-ContinenteSearchFooter $emptyFooter).totalCount -eq 0) 'Zero-result footer rejected.'
Assert (@(Get-ContinenteSearchTiles $emptyFooter $origin).Count -eq 0) 'Zero-result body should discover no tiles.'
Reject { Get-ContinenteSearchFooter '<div class="grid-footer" data-total-count="x" data-page-size="35" data-page-number="0"></div>' }
Reject { Get-ContinenteSearchFooter '<div>no footer</div>' }
$dupTiles = @(Get-ContinenteSearchTiles ((Tile 1 'a') + (Tile 1 'b') + (Footer 1 '35.0')) $origin)
Assert ($dupTiles.Count -eq 1 -and $dupTiles[0].url -eq 'https://www.continente.pt/produto/a-1.html') 'Duplicate SKU tiles should dedup to the first.'
$stockTiles = @(Get-ContinenteSearchTiles ((Tile 1 'a' $true) + (Tile 2 'b' $false) + (Footer 2)) $origin)
Assert ($stockTiles.Count -eq 2 -and $stockTiles[0].available -eq $true -and $stockTiles[1].available -eq $false) 'Tile stock flags misread.'
Assert ($stockTiles[1].sku -eq '2' -and $stockTiles[1].url -eq 'https://www.continente.pt/produto/b-2.html') 'Tile SKU/URL misread.'
# A tile whose stock card is missing, belongs to another product, is a look-alike class, sits past the grid footer,
# or contradicts itself fails closed.
foreach ($cards in @('', '<div class="product-tile">', '<div class="product-tile pid-2">', '<div class="js-product-tile-skeleton-template pid-1">',
    '<div class="product-tile-x pid-1">', '<div data-class="product-tile pid-1">', '<div class="product-tile pid-1"></div><div class="product-tile pid-1 ct-product-tile-out-of-stock">')) {
    Reject { Get-ContinenteSearchTiles ('<div class="product" data-pid="1">' + $cards + '<a href="/produto/a-1.html"></a></div>' + (Footer 1)) $origin }
}
Reject { Get-ContinenteSearchTiles ('<div class="product" data-pid="1"><a href="/produto/a-1.html"></a></div>' + (Footer 1) + '<div class="product-tile pid-1">') $origin }
$page2 = Get-ContinenteSearchPageUrl $search 35
Assert ($page2 -eq 'https://www.continente.pt/pesquisa/?pmin=0.01&q=pokemon%20tcg&srule=Continente&start=35') 'Pagination URL lost filters.'
$legacy = Read-SourceHistory ([pscustomobject]@{version=1;products=@(@{id='1';available=$false})})
Assert ($legacy['https://geekhaven.pt/collections/pokemon'].initialized -and $legacy['https://geekhaven.pt/collections/pokemon'].products.ContainsKey('1')) 'Legacy migration failed.'
$prefix=Join-Path $PSScriptRoot ('sources-test-'+[guid]::NewGuid())
$configPath="$prefix-config.json"; $statePath="$prefix-state.json"; $fixturePath="$prefix-fixture.json"
try {
    $config=@{sources=@($shop.url,$source.url); soundFile='level-up-ringtone.mp3';volume=0}
    $config | ConvertTo-Json -Depth 8 | Set-Content $configPath
    $fixtures=@{sources=@{}}
    $fixtures.sources[$shop.url]=@{status=403;body=''}
    $fixtures.sources[$source.url]=@{status=200;body=(Html 'https://schema.org/OutOfStock')}
    $fixtures | ConvertTo-Json -Depth 10 | Set-Content $fixturePath
    $output=(& "$PSScriptRoot/Watch-Pokemon.ps1" -Once -MockMute -ConfigPath $configPath -StatePath $statePath -MockResponsePath $fixturePath 6>&1 3>&1 | Out-String)
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]') 'New source baseline alerted.'
    $saved=Get-Content $statePath -Raw | ConvertFrom-Json
    Assert ($saved.sources.Count -eq 1 -and $saved.sources[0].url -eq $source.url) '403 prevented other source baseline.'
    $fixtures.sources[$source.url].body=Html
    $fixtures | ConvertTo-Json -Depth 10 | Set-Content $fixturePath
    $output=(& "$PSScriptRoot/Watch-Pokemon.ps1" -Once -MockMute -ConfigPath $configPath -StatePath $statePath -MockResponsePath $fixturePath 6>&1 3>&1 | Out-String)
    Assert ($output -match '\[RESTOCK\] Cards') '403 prevented other source restock.'
    $before=Get-Content $statePath -Raw
    $fixtures.sources[$source.url].body=Html 'https://schema.org/Unknown'
    $fixtures | ConvertTo-Json -Depth 10 | Set-Content $fixturePath
    $null=& "$PSScriptRoot/Watch-Pokemon.ps1" -Once -MockMute -ConfigPath $configPath -StatePath $statePath -MockResponsePath $fixturePath 6>&1 3>&1
    Assert ((Get-Content $statePath -Raw) -eq $before) 'Unknown stock changed state.'

    $searchUrl = $search.url
    $searchConfigPath="$prefix-search-config.json"; $searchState="$prefix-search-state.json"; $searchFixture="$prefix-search-fixture.json"
    @{sources=@($searchUrl); soundFile='level-up-ringtone.mp3';volume=0; intervalSeconds=10} | ConvertTo-Json -Depth 5 | Set-Content $searchConfigPath
    # A search check fetches only the product pages listed here; any other product page fails with "Missing mock response".
    function Set-SearchFixture([string]$Url, $Pages, $Responses = @{}) {
        $mapped = @{}
        foreach ($key in $Responses.Keys) { $mapped[$key] = @{status=200; body=$Responses[$key]} }
        $pageUrls = @($Pages.Keys)
        for ($i = 1; $i -lt $pageUrls.Count; $i++) { $mapped[$pageUrls[$i]] = @{status=200; body=$Pages[$pageUrls[$i]]} }
        $fx=@{sources=@{}}; $fx.sources[$Url]=@{status=200; body=$Pages[$pageUrls[0]]; responses=$mapped}
        $fx | ConvertTo-Json -Depth 12 | Set-Content $searchFixture
    }
    function Invoke-Search([string]$Config = $searchConfigPath, [string]$State = $searchState) {
        (& "$PSScriptRoot/Watch-Pokemon.ps1" -Once -MockMute -ConfigPath $Config -StatePath $State -MockResponsePath $searchFixture 6>&1 3>&1 | Out-String)
    }
    function Assert-SearchFailure([string]$Expected, [string]$Config = $searchConfigPath, [string]$State = $searchState) {
        $before = if (Test-Path $State) { Get-Content $State -Raw } else { $null }
        $message = $null
        try { $null = Invoke-Search $Config $State } catch { $message = $_.Exception.Message }
        Assert ($message -and $message.Contains($Expected)) "Expected search failure '$Expected', got '$message'."
        $after = if (Test-Path $State) { Get-Content $State -Raw } else { $null }
        Assert ($after -eq $before) "Failed search check ($Expected) changed history."
    }
    function Get-SavedStock([string]$State = $searchState) {
        $stock = @{}
        foreach ($entry in (Get-Content $State -Raw | ConvertFrom-Json).sources[0].products) { $stock[[string]$entry.id] = $entry.available }
        return $stock
    }
    $pdpUrl = 'https://www.continente.pt/produto/cards-1.html'
    $newUrl = 'https://www.continente.pt/produto/cards-2.html'
    $soldOutListing = [ordered]@{ $searchUrl = (Tile 1 'cards' $false) + (Footer 1) }
    $inStockListing = [ordered]@{ $searchUrl = (Tile 1 'cards' $true) + (Footer 1) }

    # The baseline reads stock from the tiles alone.
    Set-SearchFixture $searchUrl $soldOutListing
    $output = Invoke-Search
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]') 'Search baseline alerted.'
    Assert ((Get-SavedStock)['1'] -eq $false) 'Search baseline stock wrong.'
    # A tile turning available is confirmed on the product page; a broken product page fails the whole check.
    Set-SearchFixture $searchUrl $inStockListing @{ $pdpUrl = 'not-a-product' }
    Assert-SearchFailure 'Invalid Continente product'
    Set-SearchFixture $searchUrl $inStockListing
    Assert-SearchFailure "Missing mock response for $pdpUrl"
    # The product page wins: a tile it contradicts records sold out and does not alert.
    Set-SearchFixture $searchUrl $inStockListing @{ $pdpUrl = (Pdp 1 'Search Card' 'OutOfStock') }
    $output = Invoke-Search
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]') 'Tile contradicted by its product page alerted.'
    Assert ((Get-SavedStock)['1'] -eq $false) 'Product page did not override the tile.'
    Set-SearchFixture $searchUrl $inStockListing @{ $pdpUrl = (Pdp 1 'Search Card') }
    $output = Invoke-Search
    Assert ($output -match '\[RESTOCK\] Search Card \(IN STOCK\)') 'Search restock missed or not titled from the product page.'
    Assert ((Get-SavedStock)['1'] -eq $true) 'Confirmed restock not saved.'
    # Unchanged and newly sold-out tiles need no product page.
    Set-SearchFixture $searchUrl $inStockListing
    $output = Invoke-Search
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]') 'Unchanged search listing alerted.'
    Set-SearchFixture $searchUrl $soldOutListing
    $output = Invoke-Search
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]') 'Sold-out tile alerted.'
    Assert ((Get-SavedStock)['1'] -eq $false) 'Sold-out tile not saved.'
    # A new product is always confirmed on its product page, which also supplies its title.
    $twoTiles = [ordered]@{ $searchUrl = (Tile 1 'cards' $false) + (Tile 2 'cards' $true) + (Footer 2) }
    Set-SearchFixture $searchUrl $twoTiles
    Assert-SearchFailure "Missing mock response for $newUrl"
    Set-SearchFixture $searchUrl $twoTiles @{ $newUrl = (Pdp 2 'New Card') }
    $output = Invoke-Search
    Assert ($output -match '\[NEW PRODUCT\] New Card \(IN STOCK\)' -and $output -notmatch '\[RESTOCK\]') 'Search new product missed.'
    $saved = Get-SavedStock
    Assert ($saved.Count -eq 2 -and $saved['1'] -eq $false -and $saved['2'] -eq $true) 'Search new product not saved.'

    # Incomplete totals fail closed.
    $mismatchState="$prefix-mismatch-state.json"
    Set-SearchFixture $searchUrl ([ordered]@{ $searchUrl = (Tile 1 'cards') + (Footer 2) })
    Assert-SearchFailure 'product count mismatch' $searchConfigPath $mismatchState
    Assert (-not (Test-Path $mismatchState)) 'Incomplete search totals should not write history.'

    # More than 30 products across two listing pages: the baseline reads 40 tiles and fetches no product pages; a
    # later check confirms only the new product and the tile that turned available.
    $manySearch = Get-Source 'https://www.continente.pt/pesquisa/?q=many&start=0'
    $manyConfig="$prefix-many-config.json"; $manyState="$prefix-many-state.json"
    @{sources=@($manySearch.url); soundFile='level-up-ringtone.mp3';volume=0} | ConvertTo-Json | Set-Content $manyConfig
    function ManyPages([int]$Total, [int]$SoldOut) {
        $pages = [ordered]@{}
        for ($start = 0; $start -lt $Total; $start += 35) {
            $body = -join (($start + 1)..[Math]::Min($Total, $start + 35) | ForEach-Object { Tile $_ 'many' ($_ -ne $SoldOut) })
            $url = if ($start -eq 0) { $manySearch.url } else { Get-ContinenteSearchPageUrl $manySearch $start }
            $pages[$url] = $body + (Footer $Total 35 ($start / 35))
        }
        return $pages
    }
    Set-SearchFixture $manySearch.url (ManyPages 40 7)
    $output = Invoke-Search $manyConfig $manyState
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]' -and $output -match 'Baseline saved: 40 products') 'Search with more than 30 products failed or alerted at baseline.'
    $saved = Get-SavedStock $manyState
    Assert ($saved.Count -eq 40 -and $saved['7'] -eq $false -and $saved['40'] -eq $true) 'Search with more than 30 products saved wrong stock.'
    Set-SearchFixture $manySearch.url (ManyPages 41 0) @{ 'https://www.continente.pt/produto/many-7.html' = (Pdp 7 'Many Seven'); 'https://www.continente.pt/produto/many-41.html' = (Pdp 41 'Many Forty-One') }
    $output = Invoke-Search $manyConfig $manyState
    Assert ($output -match '\[RESTOCK\] Many Seven' -and $output -match '\[NEW PRODUCT\] Many Forty-One') 'Search with more than 30 products missed alerts.'
    Assert ((Get-SavedStock $manyState).Count -eq 41) 'Search with more than 30 products did not save the new product.'

    # Hard limits: more than 200 products, or more than 5 listing pages, fail closed before any history is written.
    $boundState="$prefix-bound-state.json"
    Set-SearchFixture $searchUrl ([ordered]@{ $searchUrl = (-join (1..201 | ForEach-Object { Tile $_ 'x' })) + (Footer 201 250) })
    Assert-SearchFailure 'Continente search exceeded 200 products' $searchConfigPath $boundState
    Assert (-not (Test-Path $boundState)) 'Product bound failure should not write history.'
    $pageSearch = Get-Source 'https://www.continente.pt/pesquisa/?q=bound&start=0&sz=1'
    $pageConfig="$prefix-page-config.json"; $pageState="$prefix-page-state.json"
    @{sources=@($pageSearch.url); soundFile='level-up-ringtone.mp3';volume=0} | ConvertTo-Json | Set-Content $pageConfig
    $pages = [ordered]@{}
    for ($i=1; $i -le 6; $i++) {
        $url = if ($i -eq 1) { $pageSearch.url } else { Get-ContinenteSearchPageUrl $pageSearch ($i-1) }
        $pages[$url] = (Tile $i 'p') + (Footer 6 1 ($i-1))
    }
    Set-SearchFixture $pageSearch.url $pages
    Assert-SearchFailure 'Continente search exceeded 5 listing pages' $pageConfig $pageState
    Assert (-not (Test-Path $pageState)) 'Listing page bound failure should not write history.'

    $offsetSearch = Get-Source 'https://www.continente.pt/pesquisa/?q=offset&start=2'
    Assert ($offsetSearch.url -match 'start=2') 'Nonzero start dropped from canonical URL.'
    $offsetConfig="$prefix-offset-config.json"; $offsetState="$prefix-offset-state.json"
    @{sources=@($offsetSearch.url); soundFile='level-up-ringtone.mp3';volume=0} | ConvertTo-Json | Set-Content $offsetConfig
    Set-SearchFixture $offsetSearch.url ([ordered]@{ $offsetSearch.url = (Tile 3 'c' $true) + (Tile 4 'd' $false) + (Footer 4 2 1) })
    $output = Invoke-Search $offsetConfig $offsetState
    Assert ($output -notmatch '\[RESTOCK\]|\[NEW PRODUCT\]') 'Offset search baseline alerted.'
    $saved = Get-SavedStock $offsetState
    Assert ($saved.Count -eq 2) 'Nonzero start should keep totalCount-initialStart products, not full totalCount.'
    Assert ($saved['3'] -eq $true -and $saved['4'] -eq $false) 'Offset products missing or wrong stock.'
} finally {
    Get-ChildItem -LiteralPath $PSScriptRoot -Filter ((Split-Path -Leaf $prefix) + '*') | Remove-Item
}
Write-Host 'PASS: source URLs, strict availability, Continente matching/PDP/primary-OOS/class/disabled/unknown/conflicts, search canonical/dedup/tile stock/fail-closed cards/pagination/empty/malformed/bounds/count-mismatch/nonzero-start, product-page confirmation of new products and restocks only, more than 30 products, legacy migration, source isolation, silent baselines, preserved history.'
