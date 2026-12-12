# Windows PowerShell 5.1 or PowerShell 7. Run from the project directory.
[CmdletBinding()]
param(
    [string]$PgBin = '',
    [string]$DbHost = 'localhost',
    [int]$Port = 5432,
    [string]$DbUser = 'postgres'
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$evidence = Join-Path $root 'evidence'
$main = 'bon_matin'
$perf = 'bon_matin_perf'
$restored = 'bon_matin_restored'
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not $PgBin) {
    $found = Get-Command psql.exe -ErrorAction SilentlyContinue
    if ($found) { $PgBin = Split-Path $found.Source }
    else {
        $base = Join-Path $env:ProgramFiles 'PostgreSQL'
        if (Test-Path $base) {
            $install = Get-ChildItem $base -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'bin\psql.exe') } | Sort-Object { [int]($_.Name -replace '\D.*$','') } -Descending | Select-Object -First 1
            if ($install) { $PgBin = Join-Path $install.FullName 'bin' }
        }
    }
}
if (-not $PgBin) { throw 'PostgreSQL tools not found. Specify -PgBin "C:\Program Files\PostgreSQL\17\bin".' }
foreach ($name in @('psql','pg_dump','pg_restore')) {
    if (-not (Test-Path (Join-Path $PgBin "$name.exe"))) { throw "Missing $name.exe in $PgBin" }
}
New-Item -ItemType Directory -Force -Path $evidence | Out-Null
$oldPassword = $env:PGPASSWORD
$oldEncoding = $env:PGCLIENTENCODING
$oldConsoleEncoding = [Console]::OutputEncoding
$env:PGCLIENTENCODING = 'UTF8'
[Console]::OutputEncoding = $utf8
$conn = @('-h',$DbHost,'-p',"$Port",'-U',$DbUser,'-w')
$psqlOpts = @('-X','-v','ON_ERROR_STOP=1','-P','pager=off','-P','null=(NULL)')
function Invoke-Pg {
    param([string]$Tool, [string[]]$Arguments, [string]$Log = '', [string]$ExpectedState = '', [switch]$PassThru)
    $exe = Join-Path $PgBin "$Tool.exe"
    $previous = $ErrorActionPreference
    try {
        # Native stderr may be wrapped as ErrorRecord on Windows PowerShell.
        $ErrorActionPreference = 'Continue'
        $raw = & $exe @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    $lines = @($raw | ForEach-Object { if ($null -ne $_) { $_.ToString() } })
    if ($Log) { [IO.File]::WriteAllLines((Join-Path $evidence $Log), [string[]]$lines, $utf8) }
    if ($ExpectedState) {
        if ($code -eq 0 -or (($lines -join "`n") -notmatch [regex]::Escape($ExpectedState))) { throw "Expected SQLSTATE $ExpectedState; got exit code $code. See $Log." }
    } elseif ($code -ne 0) { throw "$Tool failed (exit $code): $($lines -join "`n")" }
    if ($PassThru) { $lines } else { $lines | ForEach-Object { Write-Host $_ } }
}
function Run-SqlFile {
    param([string]$Database,[string]$File,[string]$Log)
    Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-d',$Database,'-a','-f',(Join-Path $root $File))) -Log $Log
}
function Run-Sql {
    param([string]$Database,[string]$Sql,[string]$Log = '')
    Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-d',$Database,'-c',$Sql)) -Log $Log
}
$counts = @'
SELECT 'categories' AS table_name, COUNT(*) AS row_count FROM categories
UNION ALL SELECT 'customers', COUNT(*) FROM customers
UNION ALL SELECT 'menu_items', COUNT(*) FROM menu_items
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'orders', COUNT(*) FROM orders
ORDER BY table_name;
'@
try {
    if (-not $env:PGPASSWORD) {
        $secure = Read-Host "Password for PostgreSQL user $DbUser" -AsSecureString
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    }
    # Stop before making changes if ANY of the target database names already exists.
    $existing = @(Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-d','postgres','-At','-c',"SELECT datname FROM pg_database WHERE datname IN ('$main','$perf','$restored');")) -PassThru)
    if ($existing.Count -gt 0) { throw "Target database(s) already exist: $($existing -join ', '). Nothing was overwritten. Use fresh databases or remove your own previous test copies manually." }
    Run-Sql postgres 'SELECT version();' 'postgresql_version.txt'
    Write-Host 'DAY 28: schema and seed'
    Run-Sql postgres "CREATE DATABASE $main WITH TEMPLATE template0 ENCODING 'UTF8' LC_COLLATE 'C' LC_CTYPE 'C';"
    Run-SqlFile $main '01_schema.sql' 'schema.txt'
    Run-SqlFile $main '02_seed.sql' 'seed.txt'
    Run-Sql $main $counts 'row_counts_main.txt'
    Write-Host 'DAY 29: analytical queries, transactions and negative tests'
    Run-SqlFile $main '03_queries.sql' 'queries.txt'
    Run-SqlFile $main '04_checks.sql' 'transactions.txt'
    Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-v','VERBOSITY=verbose','-d',$main,'-c',"INSERT INTO menu_items (category_id, name, price) VALUES (1, 'Invalid price', -100);")) -Log 'check_price.txt' -ExpectedState '23514'
    Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-v','VERBOSITY=verbose','-d',$main,'-c',"INSERT INTO orders (customer_id) VALUES (999999);")) -Log 'check_fk.txt' -ExpectedState '23503'
    Write-Host 'DAY 30: independent performance experiment'
    Run-Sql postgres "CREATE DATABASE $perf WITH TEMPLATE template0 ENCODING 'UTF8' LC_COLLATE 'C' LC_CTYPE 'C';"
    Run-SqlFile $perf '01_schema.sql' 'schema_perf.txt'
    Run-SqlFile $perf '02_seed.sql' 'seed_perf.txt'
    Run-SqlFile $perf '05_indexes.sql' 'plans.txt'
    # Split the actual six plans into BEFORE and AFTER files and calculate medians.
    $planText = [IO.File]::ReadAllText((Join-Path $evidence 'plans.txt'))
    $cut = $planText.IndexOf('-- No row changes between the measurements.')
    if ($cut -lt 0) { throw 'Plan split marker not found.' }
    $before = $planText.Substring(0,$cut)
    $after = $planText.Substring($cut)
    [IO.File]::WriteAllText((Join-Path $evidence 'plans_before.txt'),$before,$utf8)
    [IO.File]::WriteAllText((Join-Path $evidence 'plans_after.txt'),$after,$utf8)
    function Get-ExecutionTimes([string]$content) {
        @([regex]::Matches($content,'Execution Time:\s*([0-9]+(?:\.[0-9]+)?)\s*ms') | ForEach-Object { [double]::Parse($_.Groups[1].Value,[Globalization.CultureInfo]::InvariantCulture) })
    }
    $bt = @(Get-ExecutionTimes $before | Sort-Object)
    $at = @(Get-ExecutionTimes $after | Sort-Object)
    $summary = @('Actual PostgreSQL experiment: query 01','Same data before/after: 20050 menu items, 25 matching rows.','Times in milliseconds (sorted).')
    if ($bt.Count -eq 3 -and $at.Count -eq 3) {
        $summary += "Before: $($bt -join ', '); median: $($bt[1])"
        $summary += "After: $($at -join ', '); median: $($at[1])"
    } else { $summary += 'Automatic time extraction failed (possibly localized output). Read all six plans manually.' }
    $summary += 'Inspect Seq Scan / Index Scan / Bitmap Scan and Buffers in the actual plan files. Do not infer a scan type from the index definition alone.'
    [IO.File]::WriteAllLines((Join-Path $evidence 'index_summary.txt'),[string[]]$summary,$utf8)
    # Apply the same indexes in the main database only AFTER the experiment.
    Run-Sql $main 'CREATE INDEX idx_menu_items_price ON menu_items USING btree (price); CREATE INDEX idx_orders_customer_id ON orders USING btree (customer_id); ANALYZE;' 'main_indexes.txt'
    Write-Host 'Backup and restore'
    $dump = Join-Path $root 'backup.dump'
    Invoke-Pg -Tool pg_dump -Arguments ($conn + @('-Fc','-d',$main,'-f',$dump))
    Run-Sql postgres "CREATE DATABASE $restored WITH TEMPLATE template0 ENCODING 'UTF8' LC_COLLATE 'C' LC_CTYPE 'C';"
    Invoke-Pg -Tool pg_restore -Arguments ($conn + @('--exit-on-error','-d',$restored,$dump))
    $original = @(Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-d',$main,'-At','-F',':','-c',$counts)) -Log 'row_counts_main_final.txt' -PassThru)
    $copy = @(Invoke-Pg -Tool psql -Arguments ($conn + $psqlOpts + @('-d',$restored,'-At','-F',':','-c',$counts)) -Log 'row_counts_restored.txt' -PassThru)
    $expected = @('categories:10','customers:8','menu_items:50','order_items:72','orders:24')
    if (($original -join "`n") -ne ($copy -join "`n") -or ($original -join "`n") -ne ($expected -join "`n")) { throw 'Row counts do not match expected counts or restored database.' }
    Run-Sql $restored "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename;" 'restored_tables.txt'
    [IO.File]::WriteAllLines((Join-Path $evidence 'restore_confirmation.txt'),[string[]](@('RESTORE VERIFIED: table row counts match.',('Main database: '+$main),('Restored database: '+$restored)) + $copy + @('Total: 164 rows')),$utf8)
    Write-Host 'SUCCESS: backup.dump and actual evidence created. Complete author, group and the index conclusion in README.md.' -ForegroundColor Green
} finally {
    $env:PGPASSWORD = $oldPassword
    $env:PGCLIENTENCODING = $oldEncoding
    [Console]::OutputEncoding = $oldConsoleEncoding
}
