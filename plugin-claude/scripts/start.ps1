. (Join-Path $PSScriptRoot 'version.ps1')
$ErrorActionPreference = 'Stop'
$profileRoot = Get-MatterDeskDataDirectory
$taskUpdateJob = $null
try { $taskUpdateJob = Get-Content -LiteralPath (Join-Path $profileRoot 'update-job.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
if ($taskUpdateJob.status -in @('preparing','waiting-exit','starting')) {
  foreach ($taskUpdatePid in @($taskUpdateJob.workerPid,$taskUpdateJob.parentPid)) {
    if ($taskUpdatePid -gt 0 -and (Get-Process -Id $taskUpdatePid -ErrorAction SilentlyContinue)) { exit 0 }
  }
}
$registration = Join-Path $profileRoot 'install.json'
if (-not (Test-Path -LiteralPath $registration)) { throw '有数尚未完成首次设置，请让 Agent 帮你安装并打开配置引导。' }
$installation = Get-Content -LiteralPath $registration -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($target in @($installation.executable, $installation.entry, $installation.workingDirectory)) {
  if ($target -and ($target -match '["\r\n]' -or -not (Test-Path -LiteralPath $target))) { throw '暂时找不到有数的安装文件，请让 Agent 检查并修复安装。' }
}
# Win32_Process creates an independent user process. Closing or reloading
# the Agent's MCP connection must not tear down the desktop with its job tree.
$taskEnvironment=@{}
foreach($taskName in [Environment]::GetEnvironmentVariables().Keys){
  $taskName=[string]$taskName
  if($taskName -notmatch '^[A-Za-z_][A-Za-z0-9_()]*$'){continue}
  $taskValue=[Environment]::GetEnvironmentVariable($taskName)
  if($null -ne $taskValue -and -not $taskValue.Contains([char]0)){$taskEnvironment[$taskName]=$taskValue}
}
$taskEnvironment['MATTERDESK_DATA_DIR']=$profileRoot
$taskEnvironment.Remove('ELECTRON_RUN_AS_NODE')
$taskLaunch='"'+$installation.executable+'"'
if($installation.entry){$taskLaunch+=' "'+$installation.entry+'"'}
$taskStartup=New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{
  ShowWindow=[uint16]0
  EnvironmentVariables=[string[]]@($taskEnvironment.GetEnumerator()|ForEach-Object{$_.Key+'='+$_.Value})
}
$taskResult=Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
  CommandLine=$taskLaunch
  CurrentDirectory=$installation.workingDirectory
  ProcessStartupInformation=$taskStartup
}
if($taskResult.ReturnValue -ne 0){throw ('有数启动失败（系统返回 '+$taskResult.ReturnValue+'），请重试。')}
try {
  $taskRecord = @{ at = [DateTime]::UtcNow.ToString('o'); event = 'launch-requested'; pid = $taskResult.ProcessId } | ConvertTo-Json -Compress
  [IO.File]::AppendAllText((Join-Path $profileRoot 'desktop.log'), $taskRecord + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
} catch { }
