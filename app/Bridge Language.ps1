$bridgeLanguagePath = Join-Path (Split-Path -Parent $directory) 'language.txt'
$bridgeLanguage = if ($reloadData.language -cin 'en','pt') {
    [string] $reloadData.language
} elseif ([IO.File]::Exists($bridgeLanguagePath)) {
    try { [IO.File]::ReadAllText($bridgeLanguagePath).Trim() } catch { '' }
}
if ($bridgeLanguage -cnotin 'en','pt') {
    $bridgeLanguage = if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'pt') { 'pt' } else { 'en' }
}

$bridgeTranslations = @{}
if ($bridgeLanguage -eq 'en') {
    $dictionary = ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Bridge English.json')))
    foreach ($pair in $dictionary.PSObject.Properties) { $bridgeTranslations[$pair.Name] = [string] $pair.Value }
}

function Get-BridgeText([string] $Text, [object[]] $Values) {
    if ($bridgeTranslations.ContainsKey($Text)) { $Text = $bridgeTranslations[$Text] }
    if ($Values.Count) { return ($Text -f $Values) }
    return $Text
}

function Convert-BridgeMarkup([xml] $Markup) {
    if ($bridgeLanguage -ne 'en') { return }
    foreach ($attribute in $Markup.SelectNodes('//@*')) {
        if ($attribute.LocalName -in 'Title','Header','Content','Text','ToolTip','AutomationProperties.Name' -or
            ($attribute.LocalName -eq 'Value' -and $attribute.OwnerElement.LocalName -eq 'Setter' -and
                $attribute.OwnerElement.GetAttribute('Property') -in 'Content','Text','ToolTip')) {
            $attribute.Value = Get-BridgeText $attribute.Value
        }
    }
}
