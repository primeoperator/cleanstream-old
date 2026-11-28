param(
  [string]$HostName = '127.0.0.1',
  [int]$Port = 4455
)

$ErrorActionPreference = 'Stop'
$socket = [System.Net.WebSockets.ClientWebSocket]::new()
$cancel = [System.Threading.CancellationToken]::None

function Receive-ObsMessage {
  param([System.Net.WebSockets.ClientWebSocket]$WebSocket)
  $buffer = New-Object byte[] 16384
  $memory = New-Object System.IO.MemoryStream
  try {
    do {
      $segment = [System.ArraySegment[byte]]::new($buffer)
      $result = $WebSocket.ReceiveAsync($segment, $cancel).GetAwaiter().GetResult()
      if ($result.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) {
        throw 'OBS WebSocket closed the connection.'
      }
      if ($result.Count -gt 0) { $memory.Write($buffer, 0, $result.Count) }
    } while (-not $result.EndOfMessage)
    $raw = [System.Text.Encoding]::UTF8.GetString($memory.ToArray())
    return ($raw | ConvertFrom-Json)
  }
  finally { $memory.Dispose() }
}

function Send-ObsMessage {
  param(
    [System.Net.WebSockets.ClientWebSocket]$WebSocket,
    [object]$Message
  )
  $json = $Message | ConvertTo-Json -Depth 20 -Compress
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
  $segment = [System.ArraySegment[byte]]::new($bytes)
  $WebSocket.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cancel).GetAwaiter().GetResult()
}

function Get-Sha256Base64 {
  param([string]$Text)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    return [Convert]::ToBase64String($sha.ComputeHash($bytes))
  }
  finally { $sha.Dispose() }
}

function Invoke-ObsRequest {
  param(
    [string]$RequestType,
    [hashtable]$RequestData = @{}
  )
  $requestId = [guid]::NewGuid().ToString()
  Send-ObsMessage -WebSocket $socket -Message @{
    op = 6
    d = @{
      requestType = $RequestType
      requestId = $requestId
      requestData = $RequestData
    }
  }
  while ($true) {
    $message = Receive-ObsMessage -WebSocket $socket
    if ($message.op -ne 7) { continue }
    if ($message.d.requestId -ne $requestId) { continue }
    if (-not $message.d.requestStatus.result) {
      $comment = $message.d.requestStatus.comment
      throw "OBS request ${RequestType} failed: ${comment}"
    }
    return $message.d.responseData
  }
}

try {
  $uri = [Uri]::new("ws://${HostName}:${Port}")
  $socket.ConnectAsync($uri, $cancel).GetAwaiter().GetResult()
  $hello = Receive-ObsMessage -WebSocket $socket
  if ($hello.op -ne 0) { throw 'OBS did not send the WebSocket Hello message.' }

  $authentication = $null
  if ($null -ne $hello.d.authentication) {
    $securePassword = Read-Host 'OBS WebSocket password' -AsSecureString
    $passwordPtr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
    try { $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPtr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPtr) }

    $secret = Get-Sha256Base64 -Text ($password + $hello.d.authentication.salt)
    $authentication = Get-Sha256Base64 -Text ($secret + $hello.d.authentication.challenge)
    $password = $null
  }

  $identifyData = @{
    rpcVersion = [int]$hello.d.rpcVersion
    eventSubscriptions = 0
  }
  if ($authentication) { $identifyData.authentication = $authentication }
  Send-ObsMessage -WebSocket $socket -Message @{ op = 1; d = $identifyData }
  $identified = Receive-ObsMessage -WebSocket $socket
  if ($identified.op -ne 2) { throw 'OBS WebSocket authentication/identification failed.' }

  $sceneList = Invoke-ObsRequest -RequestType 'GetSceneList'
  $sceneNames = @($sceneList.scenes | ForEach-Object { $_.sceneName })
  if ($sceneNames -notcontains 'Twitch_Output') {
    throw 'OBS scene "Twitch_Output" was not found. Create it before running this launcher.'
  }
  Invoke-ObsRequest -RequestType 'SetCurrentProgramScene' -RequestData @{ sceneName = 'Twitch_Output' } | Out-Null

  $virtualCam = Invoke-ObsRequest -RequestType 'GetVirtualCamStatus'
  if (-not $virtualCam.outputActive) {
    Invoke-ObsRequest -RequestType 'StartVirtualCam' | Out-Null
    Write-Host 'OBS Virtual Camera started.' -ForegroundColor Green
  } else {
    Write-Host 'OBS Virtual Camera is already running.' -ForegroundColor DarkGreen
  }

  $stream = Invoke-ObsRequest -RequestType 'GetStreamStatus'
  if (-not $stream.outputActive) {
    Invoke-ObsRequest -RequestType 'StartStream' | Out-Null
    Write-Host 'OBS Twitch stream started.' -ForegroundColor Green
  } else {
    Write-Host 'OBS stream is already running.' -ForegroundColor DarkGreen
  }

  Write-Host 'OBS is on Twitch_Output. The Virtual Camera must be preconfigured to show the fixed Clean_Source scene.' -ForegroundColor Cyan
}
catch {
  Write-Error $_
  Write-Host 'Check OBS > Tools > WebSocket Server Settings, port 4455, password, and the Twitch_Output scene.' -ForegroundColor Yellow
  exit 1
}
finally {
  if ($socket.State -eq [System.Net.WebSockets.WebSocketState]::Open) {
    try { $socket.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, 'CleanStream launcher finished', $cancel).GetAwaiter().GetResult() } catch { }
  }
  $socket.Dispose()
}
