# Secure student records management system

This team project pairs a SQL Server database with a local Python portal. Students can review published grades, staff can manage attendance, and administrators can review role requests. The [project report](SRMS-Report.pdf) describes the schema, access rules and example test cases. The submission sheet with student identifiers has been omitted.

## Local setup on Windows

Use a disposable SQL Server instance with Windows authentication, SQLCMD, Python 3, and Microsoft ODBC Driver 17 or 18 for SQL Server. The example uses SQL Express. Run these commands from the project directory.

1. Install the Python dependency with `python -m pip install -r requirements.txt`.
2. Review [setup.sql](setup.sql). It creates a new `SRMS` database with demonstration records. It stops if that name is already in use. The last section exercises the stored procedures.
3. In PowerShell 7, enter a new strong database master key password when prompted. Use a value without a single quote, a dollar sign or a newline because SQLCMD expands it into a SQL string. Store it securely if you need to restore the database.

```powershell
$env:SRMS_SERVER = '.\SQLEXPRESS'
$env:SRMS_MASTER_KEY = Read-Host 'Local database master key password' -MaskInput
# Generate distinct random passwords for this local session.
foreach ($role in 'GUEST','ADMIN','INSTRUCTOR','TA','STUDENT1','STUDENT2','STUDENT3') {
    Set-Item "Env:SRMS_$role" ([Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16)))
}
try {
    sqlcmd -S $env:SRMS_SERVER -E -b -i setup.sql
    if ($LASTEXITCODE -ne 0) { throw 'Database setup failed' }
} finally {
    Remove-Item Env:SRMS_MASTER_KEY
}
```

4. In the same terminal, run `python app.py`. The [server](app.py) opens the [portal](index.html) on a loopback port. Try guest access first, then compare it with the seeded student and instructor accounts in Part 4 of the SQL script.
5. Press Ctrl+C to stop the server. Set `SRMS_PORT` for a fixed port or `SRMS_HEADLESS=1` to prevent the browser from opening automatically.

Use `$env:SRMS_STUDENT2` for student2 and `$env:SRMS_INSTRUCTOR` for instructor. These passwords exist only in the current shell session. Keep the terminal open while testing. All users are synthetic.
