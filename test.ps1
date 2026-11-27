param([Parameter(Mandatory=$true)][string]$LoaderRoot)
$ErrorActionPreference='Stop'
$env:AZURLUA_LOADER_ROOT=[IO.Path]::GetFullPath($LoaderRoot)
if(-not (Test-Path -LiteralPath (Join-Path $env:AZURLUA_LOADER_ROOT 'build\VMFixture.exe'))){throw 'Build the separate AzurLua loader source first.'}
Set-Location -LiteralPath $PSScriptRoot
foreach($test in @(Get-ChildItem -LiteralPath tests -File -Filter '*.py' | Sort-Object Name)){
 python $test.FullName
 if($LASTEXITCODE -ne 0){throw ('Module test failed: '+$test.Name)}
}
