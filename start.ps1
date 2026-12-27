param([switch]$Check)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$exe="$env:LOCALAPPDATA\Microsoft\WindowsApps\chatgpt-desktop.exe"
$sessionId=(Get-Process -Id $PID).SessionId
function Show-ThemeMessage([string]$message){
  Add-Content -LiteralPath ./launch.log -Value "$(Get-Date -Format s) $message" -Encoding UTF8
  (New-Object -ComObject WScript.Shell).Popup($message,45,'ChatGPT',64) | Out-Null
}
function Get-ChatWindows {
  Get-Process -Name ChatGPT -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $sessionId -and $_.Path -like '*\WindowsApps\OpenAI.Codex_*\app\ChatGPT.exe' }
}
function Get-ThemeSession {
  $ids=@((Get-ChatWindows).Id)
  if(!$ids.Count){return}
  $app=Get-CimInstance Win32_Process -Filter "Name='ChatGPT.exe' AND SessionId=$sessionId" | Where-Object {
    $_.ProcessId -in $ids -and $_.CommandLine -notmatch '--type=' -and $_.CommandLine -match '--remote-debugging-address=127\.0\.0\.1 ' -and $_.CommandLine -match '--remote-debugging-port=\d+'
  } | Select-Object -First 1
  if(!$app -or $app.CommandLine -notmatch '--remote-debugging-port=(\d+)'){return}
  $portNumber=[int]$Matches[1]
  $runner=Get-CimInstance Win32_Process -Filter "Name='node.exe' AND SessionId=$sessionId" | Where-Object {
    $_.CommandLine -match " run\.mjs $portNumber$" -and $_.CreationDate -ge $app.CreationDate
  } | Select-Object -First 1
  [pscustomobject]@{Port=$portNumber;AppId=$app.ProcessId;Runner=$runner.ProcessId}
}
function Show-ChatWindow {
  $app=Get-ChatWindows | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1
  if($app -and (New-Object -ComObject WScript.Shell).AppActivate([int]$app.Id)){return}
  # ChatGPT's single-instance activation also handles a window hidden in the tray.
  Start-Process -FilePath $exe -WindowStyle Normal
}
$lock=$null
$owns=$false
try {
  # GPT-UI distribution: discover Node without a machine-specific path.
  $node=(Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
  if(Test-Path -LiteralPath "$PSScriptRoot\node-path.txt"){
    $node=Get-Content -LiteralPath "$PSScriptRoot\node-path.txt" -Encoding UTF8 -First 1
  }
  if(!$node -or !(Test-Path -LiteralPath $node) -or (Get-Item -LiteralPath $node).VersionInfo.FileMajorPart -lt 22){
    $node=Get-ChildItem "$env:LOCALAPPDATA\dsh-node\node-v*-win-x64\node.exe" -File -ErrorAction SilentlyContinue |
      Where-Object { $_.VersionInfo.FileMajorPart -ge 22 } | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
  }
  if(!$node -or !(Test-Path -LiteralPath $exe)){throw '请检查 ChatGPT 桌面版和 Node.js 22 或更新版本。'}
  if($Check){
    foreach($file in 'run.mjs','dragon.js','quota.mjs'){
      & $node --check $file
      if($LASTEXITCODE){throw "$file 语法检查失败"}
    }
    foreach($file in 'wall.png','pet.png'){if(!(Test-Path -LiteralPath $file)){throw "缺少 $file"}}
    Get-ThemeSession
    return
  }
  $lock=[Threading.Mutex]::new($false,'Local\ChatGPT-Livery-Theme-Launch')
  try{$owns=$lock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owns=$true}
  if(!$owns){return}
  $session=Get-ThemeSession
  if($session){
    Show-ChatWindow
    if($session.Runner){return}
    $port=$session.Port
  }else{
    if(Get-ChatWindows){
      Show-ThemeMessage '当前是原版 ChatGPT。请先保存工作，在系统托盘完全退出 ChatGPT。退出后两分钟内会自动加载主题，无需再点图标。'
      for($i=0;$i -lt 60 -and (Get-ChatWindows);$i++){Start-Sleep 2}
      if(Get-ChatWindows){return}
    }
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
    $listener.Start()
    $port=$listener.LocalEndpoint.Port
    $listener.Stop()
    Start-Process -FilePath $exe -ArgumentList "--remote-debugging-address=127.0.0.1 --remote-debugging-port=$port --lang=zh-CN" -WindowStyle Normal
  }
  for($i=0;$i -lt 40;$i++){
    Start-Sleep 1
    $tcp=Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalAddress -eq '127.0.0.1' -and $_.OwningProcess -in (Get-ChatWindows).Id }
    if($tcp){break}
  }
  if(!$tcp){throw '无法连接本机 ChatGPT，请从托盘完全退出后再点桌面 ChatGPT。'}
  $env:XLB_CLI=Join-Path (Split-Path (Get-Process -Id $tcp.OwningProcess).Path) "resources\codex.exe"
  $child=Start-Process -FilePath $node -WindowStyle Hidden -WorkingDirectory $PSScriptRoot -ArgumentList "run.mjs $port" -PassThru -RedirectStandardOutput "$PSScriptRoot\status.log" -RedirectStandardError "$PSScriptRoot\error.log"
  for($i=0;$i -lt 45;$i++){
    Start-Sleep 1
    if($child.HasExited){break}
    if(Select-String -Path .\status.log -SimpleMatch '已生效' -Quiet -Encoding UTF8){return}
  }
  Show-ThemeMessage '未能确认主题加载成功。请再次点击桌面 ChatGPT 重试。'
} catch {
  if($Check){throw}
  Show-ThemeMessage ("启动异常："+$_.Exception.Message)
} finally {
  if($owns){$lock.ReleaseMutex()}
  if($lock){$lock.Dispose()}
}

