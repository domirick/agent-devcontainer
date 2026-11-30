param (
    [Parameter(Position=0)]
    [ValidateSet("gemini", "copilot", "opencode", "claude", "")]
    [string]$Agent = ""
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if ([string]::IsNullOrWhiteSpace($Agent)) {
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "       AI Agent DevContainer Profile Switcher" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host " 1) Google Gemini CLI       (@google/gemini-cli)"
    Write-Host " 2) GitHub Copilot CLI      (@github/copilot)"
    Write-Host " 3) OpenCode CLI            (opencode-ai)"
    Write-Host " 4) Anthropic Claude Code   (@anthropic-ai/claude-code)"
    Write-Host "============================================================" -ForegroundColor Cyan
    
    $choice = Read-Host "Select agent profile [1-4]"
    switch ($choice) {
        "1" { $Agent = "gemini" }
        "2" { $Agent = "copilot" }
        "3" { $Agent = "opencode" }
        "4" { $Agent = "claude" }
        default {
            Write-Error "Invalid selection. Exiting."
            exit 1
        }
    }
}

$Agent = $Agent.ToLower()
Write-Host ">>> Switching active sandbox profile to: $Agent" -ForegroundColor Green

# 1. Update or create .env
$envFile = Join-Path $ScriptDir ".env"
$envExample = Join-Path $ScriptDir ".env.example"

if (-not (Test-Path $envFile)) {
    if (Test-Path $envExample) {
        Copy-Item $envExample $envFile
    } else {
        Set-Content -Path $envFile -Value ""
    }
}

$envLines = [System.IO.File]::ReadAllLines($envFile)
$updated = $false
$newLines = [System.Collections.Generic.List[string]]::new()

foreach ($line in $envLines) {
    if ($line -match "^AGENT_CLI=") {
        $newLines.Add("AGENT_CLI=$Agent")
        $updated = $true
    } else {
        $newLines.Add($line)
    }
}

if (-not $updated) {
    $newLines.Add("AGENT_CLI=$Agent")
}

[System.IO.File]::WriteAllLines($envFile, $newLines)

# 2. Update .devcontainer/devcontainer.json
#    Rewrite relative paths from .devcontainer/<agent>/ to .devcontainer/
$sourceConfig = Join-Path $ScriptDir ".devcontainer\$Agent\devcontainer.json"
$targetConfig = Join-Path $ScriptDir ".devcontainer\devcontainer.json"

if (Test-Path $sourceConfig) {
    $content = [System.IO.File]::ReadAllText($sourceConfig)
    $content = $content.Replace('"dockerfile": "../Dockerfile"', '"dockerfile": "Dockerfile"')
    $content = $content.Replace('"context": ".."', '"context": "."')
    [System.IO.File]::WriteAllText($targetConfig, $content)
    Write-Host ">>> Updated .devcontainer/devcontainer.json with $Agent profile." -ForegroundColor Green
} else {
    Write-Error "Profile config not found at $sourceConfig"
    exit 1
}

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Active Agent Profile switched to: $Agent" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Next steps:"
Write-Host " - In VS Code: Press F1 (or Ctrl+Shift+P) and run:"
Write-Host "   'Dev Containers: Rebuild Container'"
Write-Host " - In Terminal / Docker Compose:"
Write-Host "   docker compose build --no-cache"
Write-Host "   docker compose up -d"
Write-Host "   docker compose exec -u node agent-sandbox bash"
Write-Host "============================================================" -ForegroundColor Cyan
