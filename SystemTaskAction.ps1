param(
    [Parameter(Mandatory = $true)][string]$RequestPath,
    [Parameter(Mandatory = $true)][string]$ResultPath
)

$ErrorActionPreference = 'Continue'

function Write-Result {
    param($Object)
    try {
        $Object | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ResultPath -Encoding UTF8
    } catch { }
}

try {
    $request = Get-Content -LiteralPath $RequestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $results = @()
    foreach ($item in @($request.Tasks)) {
        $taskPath = [string]$item.TaskPath
        $taskName = [string]$item.TaskName
        $want = [string]$item.State
        $task = Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue
        if (-not $task) {
            $results += [pscustomobject]@{
                TaskPath = $taskPath
                TaskName = $taskName
                Requested = $want
                Success = $false
                Error = 'Task not found'
            }
            continue
        }
        try {
            if ($want -eq 'Disabled') {
                if ($task.State -ne 'Disabled') {
                    Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop | Out-Null
                }
            } else {
                if ($task.State -eq 'Disabled') {
                    Enable-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop | Out-Null
                }
            }
            $results += [pscustomobject]@{
                TaskPath = $taskPath
                TaskName = $taskName
                Requested = $want
                Success = $true
                Error = ''
            }
        } catch {
            $results += [pscustomobject]@{
                TaskPath = $taskPath
                TaskName = $taskName
                Requested = $want
                Success = $false
                Error = [string]$_.Exception.Message
            }
        }
    }
    $failed = @($results | Where-Object { -not $_.Success })
    Write-Result ([ordered]@{
        Success = ($failed.Count -eq 0)
        Results = $results
    })
} catch {
    Write-Result ([ordered]@{
        Success = $false
        Error = [string]$_.Exception.Message
        Results = @()
    })
}
