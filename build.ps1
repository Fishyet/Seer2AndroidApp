param(
    [string]$Toolchain = "$PSScriptRoot\toolchain.local.psd1",
    [string]$Signing = "$PSScriptRoot\signing.local.psd1"
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Toolchain))
{
    throw "Missing toolchain config: $Toolchain (copy toolchain.example.psd1 to toolchain.local.psd1)"
}
if (-not (Test-Path -LiteralPath $Signing))
{
    throw "Missing signing config: $Signing (copy signing.example.psd1 to signing.local.psd1)"
}

$sdk = Import-PowerShellDataFile -LiteralPath $Toolchain
$sign = Import-PowerShellDataFile -LiteralPath $Signing
$keystorePath = if ( [IO.Path]::IsPathRooted($sign.Keystore))
{
    $sign.Keystore
}
else
{
    Join-Path $PSScriptRoot $sign.Keystore
}
if (-not (Test-Path -LiteralPath $keystorePath))
{
    throw "Missing release keystore: $keystorePath"
}

$env:JAVA_HOME = $sdk.Jdk
$env:ANDROID_HOME = $sdk.AndroidSdk
$env:Path = "$( $sdk.Jdk )\bin;$env:Path"

$src = "$PSScriptRoot\src"
$login = "$PSScriptRoot\login\src"
$native = "$PSScriptRoot\native"
$assets = "$PSScriptRoot\assets"
$lib = "$PSScriptRoot\lib"
$out = "$PSScriptRoot\out"
$work = "$out\work"
$aneDir = "$work\extensions"
$java = "$( $sdk.Jdk )\bin\java.exe"
$adt = "$( $sdk.AirSdk )\bin\adt.bat"
$flex = @('-Dsun.io.useCanonCaches=false', "-Dflexlib=$( $sdk.AirSdk )/frameworks")

function Invoke-BuildTool([string]$tool)
{
    & $tool @args
    if ($LASTEXITCODE -ne 0)
    {
        throw "$tool failed with exit code $LASTEXITCODE"
    }
}

if (Test-Path -LiteralPath $work)
{
    Remove-Item -LiteralPath $work -Recurse -Force
}
New-Item -ItemType Directory -Force "$work\java", "$work\ane", $aneDir | Out-Null

Write-Host '[1/3] Build Seer2Native ANE'
$airAndroid = "$( $sdk.AirSdk )\lib\android"
$javaLibs = "$( $sdk.AndroidSdk )\platforms\android-36\android.jar;$airAndroid\FlashRuntimeExtensions.jar;$airAndroid\lib\runtimeClasses.jar"
$javaSources = Get-ChildItem "$native\src" -Filter '*.java' -File -Recurse | ForEach-Object FullName
Invoke-BuildTool "$( $sdk.Jdk )\bin\javac.exe" --release 8 "-Xlint:-options" -classpath $javaLibs -d "$work\java" @javaSources
Invoke-BuildTool "$( $sdk.Jdk )\bin\jar.exe" cf "$work\ane\Seer2Native.jar" -C "$work\java" com
Invoke-BuildTool $java @flex -jar "$( $sdk.AirSdk )\lib\compc-cli.jar" +configname=airmobile "-source-path=$src" `
    -include-classes=NativeBridge "-output=$work\NativeBridge.swc"

Add-Type -AssemblyName System.IO.Compression.FileSystem
$swc = [IO.Compression.ZipFile]::OpenRead("$work\NativeBridge.swc")
try
{
    [IO.Compression.ZipFileExtensions]::ExtractToFile($swc.GetEntry('library.swf'), "$work\ane\library.swf", $true)
}
finally
{
    $swc.Dispose()
}
$ane = "$aneDir\Seer2Native.ane"
Invoke-BuildTool $adt -package -target ane $ane "$native\extension.xml" -swc "$work\NativeBridge.swc" `
    -platform Android-ARM64 -C "$work\ane" library.swf Seer2Native.jar `
    -platform Android-ARM -C "$work\ane" library.swf Seer2Native.jar

Write-Host '[2/3] Compile Launcher and LoginModule'
$mxmlc = "$( $sdk.AirSdk )\lib\mxmlc-cli.jar"
Invoke-BuildTool $java @flex -jar $mxmlc +configname=airmobile "-library-path+=$lib\as3corelib.swc" `
    "-external-library-path+=$ane" "-source-path=$src,$work" "-output=$work\Launcher.swf" -debug=false "$src\Launcher.as"
Invoke-BuildTool $java @flex -jar $mxmlc +configname=airmobile "-source-path=$login" `
    "-library-path+=$lib\as3corelib.swc" "-library-path+=$lib\greensock-taomee.swc" `
    "-output=$work\LoginModule.swf" -debug=false -warnings=false "$login\LoginModule.as"

Write-Host '[3/3] Package CPU and GPU APKs'
$signArgs = @('-storetype', $sign.StoreType, '-keystore', $keystorePath, '-storepass', $sign.StorePass)
if ($sign.StoreType -ne 'pkcs12' -and $sign.Alias)
{
    $signArgs += @('-alias', $sign.Alias)
}

$cpuDescriptor = "$PSScriptRoot\application.xml"
$gpuDescriptor = "$work\application-gpu.xml"
$app = [xml]::new()
$app.Load($cpuDescriptor)
$app.application.initialWindow.renderMode = 'gpu'
$app.application.id = $app.application.id + '.gpu'
$app.application.name = $app.application.name + ' GPU'
$app.Save($gpuDescriptor)

$variants = @(
    @{ Suffix = ''; Descriptor = $cpuDescriptor }
    @{ Suffix = '-GPU'; Descriptor = $gpuDescriptor }
)
$architectures = [ordered]@{ armv8 = ''; armv7 = '-ARMv7' }
foreach ($arch in $architectures.Keys)
{
    foreach ($variant in $variants)
    {
        $apk = "$out\Seer2AndroidApp$( $variant.Suffix )$( $architectures[$arch] ).apk"
        Invoke-BuildTool $adt -package -target apk-captive-runtime -arch $arch @signArgs `
            $apk $variant.Descriptor -platformsdk $sdk.AndroidSdk `
            -C $work Launcher.swf LoginModule.swf -extdir $aneDir -C $assets .
        Write-Output $apk
    }
}
