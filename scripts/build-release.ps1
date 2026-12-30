[CmdletBinding()]
param(
    [string]$TargetId = "",
    [switch]$AllTargets,
    [string]$OutputDirectory = "dist"
)

$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $PSScriptRoot
$VersionsPath = Join-Path $RootDir "versions.json"

if (-not (Test-Path -LiteralPath $VersionsPath -PathType Leaf)) {
    throw "Missing version matrix: $VersionsPath"
}

$Versions = Get-Content -LiteralPath $VersionsPath -Raw | ConvertFrom-Json
if ($Versions.schema_version -ne 1 -or $null -eq $Versions.targets) {
    throw "Invalid version matrix schema: $VersionsPath"
}

$TargetEntries = @($Versions.targets.PSObject.Properties)
if ($TargetEntries.Count -eq 0) {
    throw "The version matrix contains no targets."
}

if (-not [string]::IsNullOrWhiteSpace($TargetId) -and $AllTargets) {
    throw "Use either -TargetId or -AllTargets, not both."
}

if ($AllTargets) {
    $SelectedTargets = $TargetEntries
} elseif ([string]::IsNullOrWhiteSpace($TargetId)) {
    if ($TargetEntries.Count -ne 1) {
        throw "Specify -TargetId or use -AllTargets when the version matrix contains multiple targets."
    }
    $SelectedTargets = @($TargetEntries[0])
} else {
    $TargetProperty = $Versions.targets.PSObject.Properties[$TargetId]
    if ($null -eq $TargetProperty) {
        throw "Unknown version target: $TargetId"
    }
    $SelectedTargets = @($TargetProperty)
}

$SourcePack = Join-Path $RootDir "HeartStakes"
if (-not (Test-Path -LiteralPath $SourcePack -PathType Container)) {
    throw "Missing datapack directory: $SourcePack"
}

$OutputPath = Join-Path $RootDir $OutputDirectory
New-Item -ItemType Directory -Force -Path $OutputPath | Out-Null
$ManifestVersions = [ordered]@{}
$BuiltTargetIds = @()

foreach ($TargetProperty in $SelectedTargets) {
    $CurrentTargetId = $TargetProperty.Name
    $Target = $TargetProperty.Value

    if ($Target.pack_format -isnot [int] -and $Target.pack_format -isnot [long] -and $Target.pack_format -isnot [double]) {
        throw "Target $CurrentTargetId has no numeric pack_format."
    }
    if (@($Target.minecraft_versions).Count -eq 0) {
        throw "Target $CurrentTargetId has no Minecraft versions."
    }

    $ZipPath = Join-Path $OutputPath "HeartStakes-$CurrentTargetId.zip"
    $StagingRoot = Join-Path ([IO.Path]::GetTempPath()) "heartstakes-build-$([guid]::NewGuid().ToString('N'))"
    $StagingPack = Join-Path $StagingRoot "HeartStakes"

    try {
        New-Item -ItemType Directory -Force -Path $StagingRoot | Out-Null
        Copy-Item -LiteralPath $SourcePack -Destination $StagingPack -Recurse

        $PackMetadataPath = Join-Path $StagingPack "pack.mcmeta"
        $PackMetadata = Get-Content -LiteralPath $PackMetadataPath -Raw | ConvertFrom-Json
        $PackMetadata.pack.pack_format = [int]$Target.pack_format
        $PackMetadataJson = $PackMetadata | ConvertTo-Json -Depth 20
        [IO.File]::WriteAllText(
            $PackMetadataPath,
            $PackMetadataJson + [Environment]::NewLine,
            [Text.UTF8Encoding]::new($false)
        )

        Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
        Compress-Archive -LiteralPath $StagingPack -DestinationPath $ZipPath -Force
        $ZipHash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()

        foreach ($MinecraftVersion in @($Target.minecraft_versions)) {
            if ($ManifestVersions.Contains($MinecraftVersion)) {
                $existing = $ManifestVersions[$MinecraftVersion]
                if ($existing.file -ne (Split-Path -Leaf $ZipPath) -or $existing.pack_format -ne [int]$Target.pack_format) {
                    throw "Minecraft version $MinecraftVersion is defined by conflicting targets."
                }
            }

            $ManifestVersions[$MinecraftVersion] = [ordered]@{
                file = Split-Path -Leaf $ZipPath
                pack_format = [int]$Target.pack_format
                sha256 = $ZipHash
            }
        }

        $BuiltTargetIds += $CurrentTargetId
        Write-Output "Built $ZipPath"
    }
    finally {
        Remove-Item -LiteralPath $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$Manifest = [ordered]@{
    schema_version = 1
    targets = $BuiltTargetIds
    versions = $ManifestVersions
}
$ManifestPath = Join-Path $OutputPath "manifest.json"
$ManifestJson = $Manifest | ConvertTo-Json -Depth 20
[IO.File]::WriteAllText(
    $ManifestPath,
    $ManifestJson + [Environment]::NewLine,
    [Text.UTF8Encoding]::new($false)
)
Write-Output "Built $ManifestPath"
