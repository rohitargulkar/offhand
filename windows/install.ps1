# Makes the command `offhand` for this user, and an entry in the Start menu. It changes nothing else and needs no administrator.
#   powershell -ExecutionPolicy Bypass -File windows\install.ps1            again after the folder has been moved
#   powershell -ExecutionPolicy Bypass -File windows\install.ps1 -Key       also Alt + the Copilot key, and that starts with Windows
#   powershell -ExecutionPolicy Bypass -File windows\install.ps1 -NoKey     takes only the key away again
#   powershell -ExecutionPolicy Bypass -File windows\install.ps1 -Remove    takes everything away again
param([switch]$Remove, [switch]$Key, [switch]$NoKey)
$ErrorActionPreference = 'Stop'
$bin = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'          # Windows looks for commands there already, so the path needs no change
$cmd = Join-Path $bin 'offhand.cmd'; $link = Join-Path ([Environment]::GetFolderPath('Programs')) 'Offhand.lnk'
$state = Join-Path $env:USERPROFILE '.offhand'; $keyExe = Join-Path $state 'programs\offhand-key.exe'; $startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'Offhand key.lnk'
function Stop-Key { Get-Process offhand-key -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $keyExe } | Stop-Process -Force -Confirm:$false; Start-Sleep -Milliseconds 300 }
if ($Remove -or $NoKey) { Stop-Key; foreach ($f in $startup, $keyExe) { if (Test-Path $f) { Remove-Item $f -Confirm:$false; "Taken away: $f" } } }
if ($NoKey) { return }
if ($Remove) { foreach ($f in $cmd, $link) { if (Test-Path $f) { Remove-Item $f -Confirm:$false; "Taken away: $f" } }; return }
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine')   # as a new window will have it
$node = (Get-Command node -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $node -and (Test-Path 'C:\Program Files\nodejs\node.exe')) { $node = 'C:\Program Files\nodejs\node.exe' }
if (-not $node) { 'Node is missing. First:  winget install OpenJS.NodeJS'; exit 1 }
$js = Join-Path $PSScriptRoot 'offhand.js'
if ((Test-Path $cmd) -and -not (Select-String -Path $cmd -Pattern 'offhand.js' -Quiet)) { "There is already another $cmd, so nothing was changed."; exit 1 }
[IO.File]::WriteAllText($cmd, "@echo off`r`nchcp 65001 >nul`r`n`"$node`" `"$js`" %*`r`n")
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($link); $s.TargetPath = $env:ComSpec; $s.Arguments = "/k `"$cmd`""; $s.WorkingDirectory = $env:USERPROFILE; $s.Description = 'Tell this computer what to do'; $s.Save()
"Ready. Type  offhand  in a new PowerShell window, or open Offhand from the Start menu."
& $node (Join-Path $PSScriptRoot 'compile.js') | Out-Null; & $node (Join-Path $PSScriptRoot 'compile.js') --voice | Out-Null
if ($Key) {
  $built = & $node (Join-Path $PSScriptRoot 'compile.js') --key; if (-not (Test-Path $built)) { 'The key program could not be built.'; exit 1 }
  Stop-Key; Copy-Item $built $keyExe -Force
  $s = (New-Object -ComObject WScript.Shell).CreateShortcut($startup); $s.TargetPath = $keyExe; $s.Arguments = "`"$state`""; $s.Description = 'Alt + the Copilot key starts and stops Offhand'; $s.Save()
  Start-Process $keyExe -ArgumentList "`"$state`""; Start-Sleep -Milliseconds 700
  if (Get-Process offhand-key -ErrorAction SilentlyContinue) { 'Alt + the Copilot key is ready. It starts with Windows.' } else { 'The key program did not start.' }
}
$claude = Get-Command claude -ErrorAction SilentlyContinue
if (-not $claude) { 'Claude''s program is missing. Next:  winget install Anthropic.ClaudeCode   and then:  claude auth login' }