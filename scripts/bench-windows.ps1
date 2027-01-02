# Times codestats on Windows against its last release, mezura, scc, and tokei, and prints the README's Windows table.
# It only writes inside %USERPROFILE%\cs-bench and changes no settings. tokei has no Windows download, so cargo builds it there, and it's left out without cargo.
# Run with: powershell -ExecutionPolicy Bypass -File bench-windows.ps1 [-New <cs.exe>]
# -New times that binary instead of the latest nightly, such as a build of a commit the nightly doesn't have yet.

param([string]$New)

$root = Join-Path $env:USERPROFILE 'cs-bench'
$results = Join-Path $root 'win-bench-results.txt'
$null = New-Item -ItemType Directory -Force -Path $root
Set-Location $root
Set-Content -Path $results -Value "codestats Windows benchmark, $(Get-Date -Format s)"

function Say($text) {
	Write-Output $text
	Add-Content -Path $results -Value $text
}

# Machine state, which decides how far these numbers can be trusted.
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
Say "OS: $($os.Caption) $($os.Version)"
Say "CPU: $($cpu.Name), $($cpu.NumberOfCores) cores, $($cpu.NumberOfLogicalProcessors) threads"
Say "Memory: $([math]::Round($os.TotalVisibleMemorySize / 1MB)) GB"
Say "Architecture: $env:PROCESSOR_ARCHITECTURE"
Say "Power plan: $(powercfg /getactivescheme)"
try {
	$status = Get-MpComputerStatus -ErrorAction Stop
	Say "Defender real-time protection: $($status.RealTimeProtectionEnabled)"
} catch {
	Say "Defender real-time protection: could not be read"
}
try {
	$preference = Get-MpPreference -ErrorAction Stop
	Say "Defender process exclusions: $($preference.ExclusionProcess -join ', ')"
	Say "Defender path exclusions: $($preference.ExclusionPath -join ', ')"
} catch {
	Say "Defender exclusions: could not be read"
}

function Fetch($url, $file) {
	if (Test-Path $file) { return }
	Write-Output "Downloading $file"
	curl.exe -L -f -s -S -o "$file.part" $url
	if ($LASTEXITCODE -ne 0) { throw "Couldn't download $url" }
	Move-Item "$file.part" $file
}

function Expand($archive, $directory) {
	if (-not (Test-Path $directory)) { Expand-Archive -Path $archive -DestinationPath $directory }
}

# These change how the other tools run.
$env:RAYON_NUM_THREADS = $null
$env:SCC_CONFIG_PATH = $null

# The binaries. mezura only ships for x86-64, which runs under emulation on ARM.
$target = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'cs-aarch64-pc-windows-gnullvm.exe' } else { 'cs-x86_64-pc-windows-gnu.exe' }
$base = 'https://github.com/trypsynth/codestats/releases/download'
Remove-Item 'cs-new.exe' -ErrorAction SilentlyContinue
if ($New) {
	Copy-Item -Path $New -Destination 'cs-new.exe'
	Say "New binary: $New"
} else {
	# Always the latest nightly, unlike the pinned downloads below. The nightly is rebuilt on every push, so its commit is recorded.
	Fetch "$base/nightly/$target" 'cs-new.exe'
	try {
		$nightly = Invoke-RestMethod -Uri 'https://api.github.com/repos/trypsynth/codestats/releases/tags/nightly' -Headers @{ 'User-Agent' = 'codestats-bench' }
		$commit = if ($nightly.body -match 'Commit:\*\*\s*([0-9a-f]{7,40})') { $Matches[1].Substring(0, 7) } else { 'unknown' }
		Say "Nightly commit: $commit"
	} catch {
		Say 'Nightly commit: could not be read'
	}
}
Fetch "$base/v1.1.2/$target" 'cs-112.exe'
Fetch 'https://github.com/subamanis/mezura/releases/download/v3.5.0/mezura-v3.5.0-windows-x86_64.zip' 'mezura-3.5.0.zip'
Expand 'mezura-3.5.0.zip' 'mezura-3.5.0'
$sccArchitecture = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x86_64' }
Fetch "https://github.com/boyter/scc/releases/download/v4.1.0/scc_Windows_$sccArchitecture.zip" 'scc-4.1.0.zip'
Expand 'scc-4.1.0.zip' 'scc-4.1.0'
$new = Join-Path $root 'cs-new.exe'
$old = Join-Path $root 'cs-112.exe'
$mezura = (Get-ChildItem -Path 'mezura-3.5.0' -Recurse -Filter 'mezura.exe' | Select-Object -First 1).FullName
$scc = Join-Path $root 'scc-4.1.0\scc.exe'
$tokei = Join-Path $root 'tokei-15.0.0\bin\tokei.exe'
if (-not (Test-Path $tokei)) {
	if (Get-Command cargo -ErrorAction SilentlyContinue) {
		Write-Output 'Building tokei'
		cargo install tokei --version 15.0.0 --locked --quiet --root (Join-Path $root 'tokei-15.0.0')
	}
	if (-not (Test-Path $tokei)) {
		Say 'tokei: left out, as cargo could not build it'
		$tokei = $null
	}
}

# The repositories, at the commits scripts/bench.sh pins.
$repositories = @(
	@{ Name = 'ripgrep'; Repo = 'BurntSushi/ripgrep'; Sha = '91f5d22ef48bde459d90a8c7dbeab416e97d0f2b'; Rounds = 40 },
	@{ Name = 'cli'; Repo = 'cli/cli'; Sha = '9490d204a2ba95434153dedce99898ce9f281426'; Rounds = 30 },
	@{ Name = 'cpython'; Repo = 'python/cpython'; Sha = 'ef1fce0a69a19360643fb82ea3545ede21495c73'; Ext = 'py,c,h,html,js,bat,sh,m'; Types = 'Python,C,C Header,HTML,JavaScript,Batch,Shell,Objective-C'; Rounds = 20 },
	@{ Name = 'kubernetes'; Repo = 'kubernetes/kubernetes'; Sha = 'a972b672c7612c4892557f3d6d2a952c741c5d1f'; Ext = 'go,sh,py'; Types = 'Go,Shell,Python'; Rounds = 10 }
)
foreach ($repository in $repositories) {
	$dir = Join-Path $root $repository.Name
	if (Test-Path (Join-Path $dir '.unpacked')) { continue }
	Fetch "https://codeload.github.com/$($repository.Repo)/tar.gz/$($repository.Sha)" "$($repository.Name).tar.gz"
	Write-Output "Unpacking $($repository.Name)"
	$null = New-Item -ItemType Directory -Force -Path $dir
	# A few names can't exist on NTFS. tar skips them, and every tool then sees the same files.
	# It has to be Windows' own tar: the one in Git's PATH takes C:\ for another machine.
	& "$env:SystemRoot\System32\tar.exe" -xzf "$($repository.Name).tar.gz" --strip-components=1 -C $dir 2>$null
	if (-not (Get-ChildItem -Force $dir)) { throw "Couldn't unpack $($repository.Name)" }
	Set-Content -Path (Join-Path $dir '.unpacked') -Value 'done'
}
$empty = Join-Path $root 'empty'
$null = New-Item -ItemType Directory -Force -Path $empty

function Invoke-Tool($exe, $argumentLine) {
	$info = New-Object System.Diagnostics.ProcessStartInfo
	$info.FileName = $exe
	$info.Arguments = $argumentLine
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$info.WorkingDirectory = $root
	$watch = [System.Diagnostics.Stopwatch]::StartNew()
	$process = [System.Diagnostics.Process]::Start($info)
	$outputTask = $process.StandardOutput.ReadToEndAsync()
	$errorTask = $process.StandardError.ReadToEndAsync()
	$process.WaitForExit()
	$watch.Stop()
	return @{ Ms = $watch.Elapsed.TotalMilliseconds; Output = $outputTask.Result; Error = $errorTask.Result; Code = $process.ExitCode }
}

function Get-Median($values) {
	$sorted = @($values | Sort-Object)
	$middle = [math]::Floor($sorted.Count / 2)
	if ($sorted.Count % 2 -eq 1) { return $sorted[$middle] }
	return ($sorted[$middle - 1] + $sorted[$middle]) / 2
}

# The commands for one comparison, leaving tokei out if there isn't one. codestats 1.1.2 is only in some.
function Get-Commands($newLine, $oldLine, $mezuraLine, $sccLine, $tokeiLine) {
	@{ Name = 'codestats new'; Exe = $new; Line = $newLine }
	if ($null -ne $oldLine) { @{ Name = 'codestats 1.1.2'; Exe = $old; Line = $oldLine } }
	@{ Name = 'mezura'; Exe = $mezura; Line = $mezuraLine }
	@{ Name = 'scc'; Exe = $scc; Line = $sccLine }
	if ($tokei) { @{ Name = 'tokei'; Exe = $tokei; Line = $tokeiLine } }
}

# Runs each command in a new random order every round, so that heat and caches fall on all of them alike. Leaves the medians in $medians.
function Compare-Tools($title, $commands, $rounds) {
	Say ''
	Say $title
	Write-Output "  measuring, $rounds rounds"
	foreach ($command in $commands) { $null = Invoke-Tool $command.Exe $command.Line }
	foreach ($command in $commands) { $null = Invoke-Tool $command.Exe $command.Line }
	$times = @{}
	$script:medians = @{}
	foreach ($command in $commands) { $times[$command.Name] = New-Object System.Collections.ArrayList }
	for ($round = 0; $round -lt $rounds; $round++) {
		foreach ($command in ($commands | Sort-Object { Get-Random })) {
			$run = Invoke-Tool $command.Exe $command.Line
			if ($run.Code -ne 0) { Say "  $($command.Name) exited with $($run.Code): $($run.Error)" }
			$null = $times[$command.Name].Add($run.Ms)
		}
	}
	foreach ($command in $commands) {
		$median = Get-Median $times[$command.Name]
		$script:medians[$command.Name] = $median
		$fastest = ($times[$command.Name] | Measure-Object -Minimum).Minimum
		Say ("  {0}: median {1:N2} ms, fastest {2:N2} ms" -f $command.Name, $median, $fastest)
	}
}

# The files and lines a command counts. The timed runs write each tool's usual output, as tokei's JSON lists every file, so these are runs of their own.
function Get-Counts($command) {
	$json = switch ($command.Name) {
		'mezura' { ' --output json' }
		'scc' { ' --format json' }
		'tokei' { '' }
		default { ' -o json-compact' }
	}
	$run = Invoke-Tool $command.Exe ($command.Line + $json)
	try {
		if ($command.Name -eq 'tokei') {
			if ($run.Output -notmatch '(?m)^\s*Total\s+(\d+)\s+(\d+)') { throw 'no total' }
			return @{ Files = [long]$Matches[1]; Lines = [long]$Matches[2] }
		}
		$report = $run.Output | ConvertFrom-Json
		if ($command.Name -eq 'mezura') { return @{ Files = [long]$report.total.files; Lines = [long]$report.total.lines } }
		if ($command.Name -eq 'scc') {
			return @{
				Files = [long]($report | Measure-Object -Property Count -Sum).Sum
				Lines = [long]($report | Measure-Object -Property Lines -Sum).Sum
			}
		}
		return @{ Files = [long]$report.totals.file_count; Lines = [long]$report.totals.lines.total }
	} catch {
		return $null
	}
}

# Says what each command counted, and adds the comparison just timed to the README's table.
function Add-Row($repository, $settings, $commands) {
	$ours = $null
	foreach ($command in $commands) {
		$counts = Get-Counts $command
		if (-not $counts) {
			Say "  $($command.Name): counts could not be read"
			continue
		}
		if (-not $ours) { $ours = $counts }
		Say "  counted by $($command.Name): $($counts.Files) files, $($counts.Lines) lines"
		$apart = [math]::Max([math]::Abs($counts.Files / $ours.Files - 1), [math]::Abs($counts.Lines / $ours.Lines - 1))
		if ($settings -eq 'Equal work' -and $apart -gt 0.01) {
			Say ("  WARNING: {0}'s files or lines are {1:N1}% apart from codestats', over the 1% that passes for equal work" -f $command.Name, ($apart * 100))
		}
	}
	$lines = if ($ours.Lines -ge 1e6) { '{0:N1}M' -f ($ours.Lines / 1e6) } else { '{0:N0}K' -f ($ours.Lines / 1e3) }
	$names = @('codestats new', 'mezura', 'scc', 'tokei')
	$best = ($names | Where-Object { $medians.ContainsKey($_) } | ForEach-Object { $medians[$_] } | Measure-Object -Minimum).Minimum
	$cells = foreach ($name in $names) {
		if (-not $medians.ContainsKey($name)) { '-' }
		else {
			$time = if ($medians[$name] -ge 1000) { '{0:N2} s' -f ($medians[$name] / 1000) } else { '{0:N0} ms' -f $medians[$name] }
			if ($medians[$name] -eq $best) { "**$time**" } else { $time }
		}
	}
	$link = "[$($repository.Name)](https://github.com/$($repository.Repo))"
	$null = $table.Add("| $link | $('{0:N0}' -f $ours.Files) | $lines | $settings | $($cells -join ' | ') |")
}

foreach ($command in (Get-Commands '--version' '--version' '--version' '--version' '--version')) {
	Say "$($command.Name): $((Invoke-Tool $command.Exe $command.Line).Output.Trim())"
}

$table = New-Object System.Collections.ArrayList
Compare-Tools 'Startup: --version' (Get-Commands '--version' '--version' '--version' '--version' '--version') 50
$path = "`"$empty`""
Compare-Tools 'Startup: an empty directory' (Get-Commands $path $path $path $path $path) 50

foreach ($repository in $repositories) {
	$path = "`"$(Join-Path $root $repository.Name)`""
	$commands = Get-Commands $path $path $path $path $path
	Compare-Tools "$($repository.Name), default settings" $commands $repository.Rounds
	Add-Row $repository 'Default' $commands

	# mezura's --languages leaves out Markdown and TOML, so only repositories without them in Ext get equal-work runs.
	if (-not $repository.Ext) { continue }
	# The flags linebench gives each tool. tokei's --types also takes scripts by their shebangs, which adds 67 files to cpython, but few lines.
	$commands = Get-Commands `
		"$path --ext $($repository.Ext) --no-gitignore --hidden --include-generated --include-vendored --no-gitattributes --no-config" `
		$null `
		"$path --languages $($repository.Ext) --no-gitignore --no-ignore-files --search-in-dotted --no-local --no-default-config --hide keywords,tests --count-minified --count-generated --count-not-code --counting region --no-shebang" `
		"$path -i $($repository.Ext) --no-gitignore --no-ignore --no-scc-ignore -c --no-cocomo --no-config" `
		"$path -t `"$($repository.Types)`" --no-ignore --hidden"
	Compare-Tools "$($repository.Name), equal work" $commands $repository.Rounds
	Add-Row $repository 'Equal work' $commands
}

Say ''
Say '| Repository | Files | Lines | Settings | codestats | mezura | scc | tokei |'
Say '| --- | ---: | ---: | --- | ---: | ---: | ---: | ---: |'
foreach ($settings in 'Equal work', 'Default') {
	foreach ($row in $table) {
		if ($row.Contains("| $settings |")) { Say $row }
	}
}
Say ''
Say 'Done.'
Write-Output "Results are in $results"
