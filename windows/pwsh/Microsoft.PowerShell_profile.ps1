# pwsh configuration
# install fzf, ripgrep, neovim

# set some defaults
$env:EDITOR = 'nvim'
$env:VISUAL = 'nvim'
$env:EUPORIE_CONFIG_FILE = (Join-Path $env:APPDATA "euporie\config.json")

# set aliases here for quicker access
# Set-Alias zl zellij
Set-Alias ll dir

# Wrapper for calling wsl bash
function bash {
  $env:CHERE_INVOKING = 1
  & "C:\Windows\system32\wsl.exe" --distribution Ubuntu -e bash
}

# and some functionality, taking into account that we have some tools installed
# use fzf for backwards search
Set-PSReadLineKeyHandler -Key 'Ctrl+r' -ScriptBlock {
  $line = ""
  $cursor = 0
  [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
  
  $command = Get-Content (Get-PSReadLineOption).HistorySavePath |
    Select-Object -Unique |
    fzf --query "$line" --reverse
  
  if ($command) {
    [Microsoft.PowerShell.PSConsoleReadLine]::DeleteLine()
    [Microsoft.PowerShell.PSConsoleReadLine]::Insert($command)
  }
}

# Wrapper for waking up my deskmeat
function Wake-Computer {
  <#
  .SYNOPSIS
      Sends a Wake-on-LAN packet via an SSH connection to a router using 'wakeonlan'.
  .DESCRIPTION
      Connects to a specified router over SSH and executes the wakeonlan utility
      using a broadcast IP address and a hardware MAC address.
  .PARAMETER RouterIP
      The IP address or hostname of the Tailscale router.
  .PARAMETER TargetMAC
      The MAC address of the target workstation.
  .PARAMETER RouterUser
      The SSH username for the router. Defaults to 'root'.
  .PARAMETER BroadcastIP
      The broadcast IP of your local subnet (e.g., 192.168.8.255). 
      Defaults to 255.255.255.255 if omitted.
  .EXAMPLE
      wake -RouterIP "100.1.2.3" -TargetMAC "AA:BB:CC:DD:EE:FF" -BroadcastIP "192.168.8.255"
  #>
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true, HelpMessage = "The IP address or hostname of the Tailscale router.")]
    [string]$RouterIP,

    [Parameter(Mandatory = $true, HelpMessage = "The MAC address of the target workstation.")]
    [string]$TargetMAC,

    [Parameter(Mandatory = $false, HelpMessage = "The SSH username for the router. Defaults to 'root'.")]
    [string]$RouterUser = "root",

    [Parameter(Mandatory = $false, HelpMessage = "The local subnet broadcast IP (e.g. 192.168.8.255).")]
    [string]$BroadcastIP = "255.255.255.255"
  )

  process {
    # Custom validation logic to ensure parameters aren't blank strings
    if ([string]::IsNullOrWhiteSpace($RouterIP) -or [string]::IsNullOrWhiteSpace($TargetMAC)) {
      $MissingArgs = [System.Collections.Generic.List[string]]::new()
      if ([string]::IsNullOrWhiteSpace($RouterIP)) { $MissingArgs.Add("-RouterIP") }
      if ([string]::IsNullOrWhiteSpace($TargetMAC)) { $MissingArgs.Add("-TargetMAC") }
      
      $ErrorMsg = "Required arguments are missing or empty: {0}. Please specify these parameters when executing the function." -f ($MissingArgs -join ", ")
      
      Write-Error -Message $ErrorMsg -Category InvalidArgument
      return
    }

    Write-Host "Connecting to router at $RouterIP to wake $TargetMAC via $BroadcastIP..." -ForegroundColor Cyan
    
    # wakeonlan uses -i for the destination/broadcast IP address
    ssh "${RouterUser}@${RouterIP}" "wakeonlan -i $BroadcastIP $TargetMAC"
  }
}
