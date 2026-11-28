#Requires -Version 7
<#
.SYNOPSIS
    Sends code from your PC to the analysis VM and starts gjennomgang.

.DESCRIPTION
    Runs on the user's Windows PC, not on the VM. Clones a GitHub repo (or
    takes a folder), packs it as a zip without node_modules, bin, obj and .venv,
    copies it to ~/inn/ on the VM and starts gjennomgang. With -Folg it
    shows the job log until the job has finished.

    One SSH connection: the zip is sent as input to ssh, and gjennomgang
    --fra-stdin saves it and starts (and follows) the job, so the key passphrase is
    asked for once. See vm/BRUKERVEILEDNING.md, "Skriptene for PC-en".

    The clone is clean: only what is in git, with history, without .env and
    other files outside git. The job keeps running on the VM when SSH closes.

.EXAMPLE
    .\Start-Gjennomgang.ps1 -Vm analyse01 -Eier min-org -Prosjekt min-app
    .\Start-Gjennomgang.ps1 -Vm analyse01 -Eier min-org -Prosjekt min-app -Dybde grundig -Folg
    .\Start-Gjennomgang.ps1 -Vm analyse01 -Prosjekt MinApp -Mappe C:\Innsendt\MinApp
    .\Start-Gjennomgang.ps1 -Vm analyse01 -Prosjekt MinApp -Mappe C:\Innsendt\MinApp -Modell sonnet

.NOTES
    Requires PowerShell 7, Git for Windows (only when cloning) and the
    OpenSSH client that comes with Windows.
#>
param(
    # Name of the job and the zip file. With -Eier: the repo name on GitHub.
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9._-]+$')]
    [string]$Prosjekt,

    # GitHub user or organisation. Used when -Mappe is not given.
    [ValidatePattern('^[A-Za-z0-9._-]*$')]
    [string]$Eier = "",

    [ValidatePattern('^[A-Za-z0-9._/-]+$')]
    [string]$Gren = "main",

    # Folder with code that is not cloned from GitHub (e.g. submitted code).
    # Skips the clone step.
    [string]$Mappe = "",

    # Passed on to gjennomgang --modus. Default: egen for a clone from
    # GitHub, mottak with -Mappe (submitted code).
    [ValidateSet("", "egen", "mottak", "drift")]
    [string]$Modus = "",

    # Passed on to gjennomgang --dybde. grundig uses about twice the quota.
    [ValidateSet("standard", "grundig")]
    [string]$Dybde = "standard",

    # Passed on to gjennomgang --modell. Empty: the VM default. Tab completes
    # the aliases Claude Code documents. Not a ValidateSet, because a full
    # model id (e.g. claude-opus-5-5) pins a version and must be allowed.
    [ValidatePattern('^[A-Za-z0-9._:\[\]-]*$')]
    [ArgumentCompleter({
        param($command, $parameter, $word)
        "opus", "sonnet", "haiku", "fable", "best", "opus[1m]", "sonnet[1m]" |
            Where-Object { $_ -like "$word*" } |
            ForEach-Object { [System.Management.Automation.CompletionResult]::new("'$_'", $_, "ParameterValue", $_) }
    })]
    [string]$Modell = "",

    # Host name of the analysis VM. Can be set once in $env:VFK_ANALYSE_HOST.
    [string]$Vm = $env:VFK_ANALYSE_HOST,

    # User name on the VM. Default: the Windows user name.
    [ValidatePattern('^[A-Za-z0-9._-]+$')]
    [string]$Bruker = $env:USERNAME,

    # Show the job log until the job has finished or failed. Ctrl+C stops the
    # view, not the job.
    [switch]$Folg
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Vm)) {
    throw "Oppgi analyse-VM-en med -Vm, eller sett `$env:VFK_ANALYSE_HOST."
}

if ($Mappe -eq "" -and $Eier -eq "") {
    throw "Oppgi enten -Eier (klone fra GitHub) eller -Mappe (en mappe på PC-en)."
}

if ($Modus -eq "") {
    $Modus = $Mappe -eq "" ? "egen" : "mottak"
}

$workDir = Join-Path $env:TEMP "vfk-innsending"
$zip = Join-Path $workDir "$Prosjekt.zip"
New-Item -ItemType Directory -Force $workDir | Out-Null

if (Test-Path $zip) {
    Remove-Item -Force $zip
}

if ($Mappe -eq "") {
    $Mappe = Join-Path $workDir $Prosjekt
    if (Test-Path $Mappe) {
        Remove-Item -Recurse -Force $Mappe
    }

    Write-Host "== Kloner $Eier/$Prosjekt ($Gren)"
    # LF on disk, as in git: otherwise every file looks modified on the VM.
    git clone --config core.autocrlf=false --branch $Gren "https://github.com/$Eier/$Prosjekt.git" $Mappe
    if ($LASTEXITCODE -ne 0) {
        throw "git clone feilet."
    }

    git -C $Mappe --no-pager log --oneline -1
}

if (-not (Test-Path $Mappe -PathType Container)) {
    throw "Fant ikke mappa: $Mappe"
}

# Full path: Git for Windows has its own tar, which cannot create zip files.
Write-Host "== Pakker $Mappe"
C:\Windows\System32\tar.exe -a -c -f $zip --exclude node_modules --exclude bin --exclude obj --exclude .venv -C $Mappe .
if ($LASTEXITCODE -ne 0) {
    throw "tar feilet."
}

"{0:N1} MB" -f ((Get-Item $zip).Length / 1MB)

$size = (Get-Item $zip).Length
$command = "gjennomgang --modus $Modus --dybde $Dybde"
if ($Modell -ne "") {
    # Quoted, so a value like opus[1m] is not read as a file pattern on the VM.
    $command += " --modell '$Modell'"
}

if ($Folg) {
    $command += " --folg"
}

$command += " --fra-stdin $Prosjekt --storrelse $size"

# One SSH connection, so the passphrase is asked for once: the zip is sent as
# input to ssh, and gjennomgang saves it, checks the size and starts the job.
# Windows OpenSSH cannot share one connection between several commands (no
# ControlMaster), so scp followed by ssh would ask twice.
# -RedirectStandardInput gives ssh the file itself, byte for byte. The
# passphrase is read from the console, not from the input.
Write-Host "== Sender zip-fila til ${Bruker}@${Vm}: $command"
$process = Start-Process ssh -ArgumentList "${Bruker}@${Vm}", "`"$command`"" `
    -RedirectStandardInput $zip -NoNewWindow -Wait -PassThru
if ($process.ExitCode -ne 0) {
    throw "Overføringen eller gjennomgangen feilet (kode $($process.ExitCode)). Se meldingen over."
}
