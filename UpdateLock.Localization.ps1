# WinUpdateLock localization support.
# Loaded by UpdateLock.Core.ps1 before any localizable source text is evaluated.

$script:AppLanguageSetting = 'system'
$script:AppLanguageEffective = ''
$script:AppLanguageDictionary = $null

function Resolve-AppLanguageOption {
    param([string]$Value)
    $text = ([string]$Value).Trim()
    if (-not $text) { return '' }
    foreach ($option in @('system', 'zh-CN', 'en-US')) {
        if ($text -ieq $option) { return $option }
    }
    return ''
}

function Get-AppSystemUiLanguage {
    try {
        $culture = [System.Globalization.CultureInfo]::CurrentUICulture
        if (-not $culture -or -not $culture.Name) {
            $culture = [System.Globalization.CultureInfo]::InstalledUICulture
        }
        if ($culture -and $culture.TwoLetterISOLanguageName -eq 'zh') { return 'zh-CN' }
    } catch { }
    return 'en-US'
}

function Resolve-AppLanguage {
    param([string]$Setting)
    $option = Resolve-AppLanguageOption -Value $Setting
    if ($option -eq 'zh-CN' -or $option -eq 'en-US') { return $option }
    return (Get-AppSystemUiLanguage)
}

function Set-AppUiLanguageSetting {
    param([string]$Setting)
    $option = Resolve-AppLanguageOption -Value $Setting
    if (-not $option) { $option = 'system' }
    $script:AppLanguageSetting = $option
    $script:AppLanguageEffective = Resolve-AppLanguage -Setting $option
    return $script:AppLanguageEffective
}

function Get-AppUiLanguage {
    if (-not $script:AppLanguageEffective) {
        $script:AppLanguageEffective = Resolve-AppLanguage -Setting $script:AppLanguageSetting
    }
    return $script:AppLanguageEffective
}

function T {
    param([AllowNull()][string]$Text)
    if ($null -eq $Text -or $Text.Length -eq 0) { return $Text }
    if ((Get-AppUiLanguage) -ne 'en-US') { return $Text }
    if ($null -eq $script:AppLanguageDictionary) {
        $dictionary = [System.Collections.Generic.Dictionary[string,string]]::new([System.StringComparer]::Ordinal)
        try {
            $resourceFile = Join-Path $script:AppRoot 'locales\en-US.json'
            if (Test-Path -LiteralPath $resourceFile -PathType Leaf) {
                $raw = Get-Content -LiteralPath $resourceFile -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($raw) {
                    foreach ($property in $raw.PSObject.Properties) {
                        $dictionary[[string]$property.Name] = [string]$property.Value
                    }
                }
            }
        } catch { }
        $script:AppLanguageDictionary = $dictionary
    }
    if ($script:AppLanguageDictionary.ContainsKey($Text)) { return $script:AppLanguageDictionary[$Text] }
    return $Text
}

$script:AppLanguageEffective = Resolve-AppLanguage -Setting 'system'
