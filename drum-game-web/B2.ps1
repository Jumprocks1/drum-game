param(
    [ArgumentCompleter({
        param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
        $targetPath = "../drum-game-private/resources/dtx-exports"
        $folders = gci $targetPath -Directory -Filter '*-dtx' | sort LastWriteTime -Descending
        return $folders |
            %{ $_.Name -replace '-dtx$', '' } |
            ?{ $_ -like "$wordToComplete*" }
    })]
    [Parameter(Mandatory)][string]$BjsonName
)
$ErrorActionPreference = "Stop"

# Note, this does work for uploading updates to maps, just make sure to adjust dtx.json as necessary.
# It adds a second entry at the top for the new file.

$authUrl = "https://api.backblazeb2.com/b2api/v3/b2_authorize_account"
$key = Get-Content backblaze-b2.key

if (!$BjsonName.EndsWith(".bjson")) {
    $BjsonName += ".bjson"
}

$bjsonNameLeaf = Split-Path $BjsonName -LeafBase
$exportFolder = "../drum-game-private/resources/dtx-exports/$bjsonNameLeaf-dtx"
$zipTarget = (ls $exportFolder *.zip | sort LastWriteTime | select -last 1).FullName
if (!(Test-Path $zipTarget)) {
    echo "$zipTarget not found"
    exit
}

$encodedCreds = [System.Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes($key))

$basicAuthValue = "Basic $encodedCreds"

$headers = @{Authorization = $basicAuthValue}

$auth = irm -Uri $authUrl -Headers $headers
$apiUrl = $auth.apiInfo.storageApi.apiUrl


$headers.Authorization = $auth.authorizationToken

$bucketName = $auth.apiInfo.storageApi.bucketName
$body = @{bucketId = $auth.apiInfo.storageApi.bucketId}

$url = "$apiUrl/b2api/v3/b2_get_upload_url"
$res = irm -Uri $url -Headers $headers -Body $body -SkipHeaderValidation
$uploadUrl = $res.uploadUrl
$uploadAuthToken = $res.authorizationToken

$sha1 = (Get-FileHash -Algorithm SHA1 $zipTarget).Hash

$headers.Authorization = $uploadAuthToken
$filenameLeaf = Split-Path $zipTarget -Leaf
$headers["X-Bz-File-Name"] = [uri]::EscapeDataString($filenameLeaf)
$headers["Content-Type"] = "b2/x-auto"
$headers["X-Bz-Content-Sha1"] = $sha1

$uploadRes = irm -Uri $uploadUrl -Headers $headers -SkipHeaderValidation -Method Post -InFile $zipTarget
$uploadedFilename = [uri]::EscapeDataString($uploadRes.fileName)

$downloadUrlBase = $auth.apiInfo.storageApi.downloadUrl
$downloadUrl = "$downloadUrlBase/file/$bucketName/$uploadedFilename"

$dtxJsonPath = "src/dtx.json"
$dtxJson = Get-Content -Raw $dtxJsonPath | ConvertFrom-Json
$dtxJson.maps = @(@{
    filename = $BjsonName;
    downloadUrl = $downloadUrl;
    date = get-date -Format "yyyy-M-d";
}) + ($dtxJson.maps |? {$_.filename -ne $BjsonName})
$dtxJson | ConvertTo-Json -depth 10 | Out-File $dtxJsonPath -NoNewLine

# force git to recheck the file
# the bjsonNameLeaf part is for secondary difficulties (if they happen to exist)
# separate commands since git throws error when they don't match (and skips the other parts too)
git rm --cached ../resources/maps/$BjsonName 
git rm --cached "../resources/maps/$bjsonNameLeaf-*.bjson"
git add $dtxJsonPath ../resources/maps/$BjsonName
git add "../resources/maps/$bjsonNameLeaf-*.bjson"
