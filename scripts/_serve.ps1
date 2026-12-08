param([int]$Port = 18740, [string]$Root = ".")
$ErrorActionPreference = "Stop"
$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()
while ($true) {
    $client = $listener.AcceptTcpClient()
    try {
        $stream = $client.GetStream()
        $reader = New-Object System.IO.StreamReader($stream)
        $requestLine = $reader.ReadLine()
        while ($true) { $line = $reader.ReadLine(); if (-not $line) { break } }
        $name = "index.bin"
        if ($requestLine -match "^GET\s+/([^\s?]+)") { $name = $Matches[1] }
        $path = Join-Path $Root $name
        if (Test-Path $path) {
            $bytes = [System.IO.File]::ReadAllBytes($path)
            $head = "HTTP/1.1 200 OK" + "`r`n" + "Content-Type: application/octet-stream" + "`r`n" + "Content-Length: " + $bytes.Length + "`r`n" + "Connection: close" + "`r`n`r`n"
            $hb = [System.Text.Encoding]::ASCII.GetBytes($head)
            $stream.Write($hb, 0, $hb.Length)
            $stream.Write($bytes, 0, $bytes.Length)
        } else {
            $msg = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 404 Not Found" + "`r`n" + "Content-Length: 0" + "`r`n`r`n")
            $stream.Write($msg, 0, $msg.Length)
        }
        $stream.Flush()
    } catch { }
    finally { $client.Close() }
}
