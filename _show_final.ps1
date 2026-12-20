Write-Output "=== 64-bit build outputs ==="
Get-ChildItem "$PSScriptRoot\_build\livecode\Release\*.exe" | ForEach-Object {
    Write-Output ("  {0} ({1} bytes) {2}" -f $_.Name, $_.Length, $_.LastWriteTime)
}

Write-Output ""
Write-Output "=== Runtime x86-64 ==="
Get-Item "C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\Runtime\Windows\x86-64\Standalone.exe" | ForEach-Object {
    Write-Output ("  {0} ({1} bytes) {2}" -f $_.Name, $_.Length, $_.LastWriteTime)
}

Write-Output ""
Write-Output "=== Deployed IDE ==="
Get-Item "C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\LiveCode-Community.exe" | ForEach-Object {
    Write-Output ("  {0} ({1} bytes) {2}" -f $_.Name, $_.Length, $_.LastWriteTime)
}

Write-Output ""
Write-Output "=== 32-bit build outputs ==="
Get-ChildItem "$PSScriptRoot\build-win-x86\livecode\Release\*.exe" | ForEach-Object {
    Write-Output ("  {0} ({1} bytes) {2}" -f $_.Name, $_.Length, $_.LastWriteTime)
}

Write-Output ""
Write-Output "=== Runtime x86-32 ==="
Get-Item "C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\Runtime\Windows\x86-32\Standalone" | ForEach-Object {
    Write-Output ("  {0} ({1} bytes) {2}" -f $_.Name, $_.Length, $_.LastWriteTime)
}
