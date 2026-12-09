using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

internal class Program
{
    private static readonly HttpClient Http = new HttpClient
    {
        Timeout = TimeSpan.FromSeconds(20)
    };

    private static string _serverUrl = "";
    private static string _deviceToken = "";
    private static JsonSerializerOptions _jsonOptions = new JsonSerializerOptions
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    [STAThread]
    private static async Task Main()
    {
        _serverUrl = Environment.GetEnvironmentVariable("MALIX_SERVER_URL")
            ?? "http://127.0.0.1:8787";
        _deviceToken = Environment.GetEnvironmentVariable("MALIX_DEVICE_TOKEN") ?? "";

        Http.BaseAddress = new Uri(_serverUrl.TrimEnd('/') + "/");

        if (string.IsNullOrWhiteSpace(_deviceToken))
        {
            Console.WriteLine("MALIX REMOTE - Windows pairing");
            await SendPairingRequestAsync();
            return;
        }

        Http.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Bearer", _deviceToken);

        Console.WriteLine("MALIX REMOTE Windows Agent started.");
        Console.WriteLine($"Server: {_serverUrl}");
        Console.WriteLine("CPU | RAM | Disk | Battery monitoring enabled.");
        Console.WriteLine("Remote commands: ping, shutdown, restart, lock, sleep, message, screenshot");
        Console.WriteLine("Heartbeat: 10s | Command poll: 3s");
        Console.WriteLine("Stop: Ctrl+C");

        using var cts = new CancellationTokenSource();
        Console.CancelKeyPress += (s, e) =>
        {
            e.Cancel = true;
            cts.Cancel();
            Console.WriteLine("Shutting down...");
        };

        var heartbeatTask = HeartbeatLoopAsync(cts.Token);
        var commandTask = CommandPollLoopAsync(cts.Token);

        try
        {
            await Task.WhenAll(heartbeatTask, commandTask);
        }
        catch (OperationCanceledException)
        {
            Console.WriteLine("Agent stopped.");
        }
    }

    private static async Task SendPairingRequestAsync()
    {
        var pairing = new
        {
            deviceName = Environment.MachineName,
            platform = "Windows"
        };

        string json = JsonSerializer.Serialize(pairing, _jsonOptions);
        using var content = new StringContent(json, Encoding.UTF8, "application/json");

        try
        {
            using var response = await Http.PostAsync("api/pairing/request", content);
            Console.WriteLine($"HTTP {(int)response.StatusCode}");
            Console.WriteLine(await response.Content.ReadAsStringAsync());
            Console.WriteLine("Owner approval ke baad token set karke agent dobara run karein.");
        }
        catch (Exception ex)
        {
            Console.WriteLine($"Pairing failed: {ex.Message}");
        }
    }

    // ============ HEARTBEAT LOOP ============
    private static async Task HeartbeatLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                var metrics = await GetMetricsAsync();
                string json = JsonSerializer.Serialize(metrics, _jsonOptions);
                using var content = new StringContent(json, Encoding.UTF8, "application/json");
                using var response = await Http.PostAsync("api/device/heartbeat", content);
                string body = await response.Content.ReadAsStringAsync();

                if (!response.IsSuccessStatusCode)
                {
                    Console.WriteLine($"Heartbeat failed: HTTP {(int)response.StatusCode} - {body}");
                    if ((int)response.StatusCode == 401 || (int)response.StatusCode == 404)
                    {
                        Console.WriteLine("Device token invalid, revoked, or unavailable. Agent stopped.");
                        return;
                    }
                }
                else
                {
                    Console.WriteLine(
                        $"{DateTime.Now:T} | " +
                        $"CPU {metrics.CpuUsagePercent?.ToString("0.0") ?? "N/A"}% | " +
                        $"RAM {metrics.RamUsedPercent:0.0}% | " +
                        $"Disk {metrics.DiskUsedGB:0.00}/{metrics.DiskTotalGB:0.00} GB | " +
                        $"Battery {metrics.BatteryPercent?.ToString() ?? "N/A"}%");
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"Heartbeat error: {ex.Message}");
            }

            try { await Task.Delay(TimeSpan.FromSeconds(10), ct); }
            catch (OperationCanceledException) { return; }
        }
    }

    // ============ COMMAND POLL LOOP ============
    private static async Task CommandPollLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                using var response = await Http.GetAsync("api/device/commands/pending", ct);
                if (response.IsSuccessStatusCode)
                {
                    string body = await response.Content.ReadAsStringAsync(ct);
                    using var doc = JsonDocument.Parse(body);
                    if (doc.RootElement.TryGetProperty("commands", out var cmds)
                        && cmds.ValueKind == JsonValueKind.Array
                        && cmds.GetArrayLength() > 0)
                    {
                        foreach (var cmd in cmds.EnumerateArray())
                        {
                            await ExecuteCommandAsync(cmd, ct);
                        }
                    }
                }
                else if ((int)response.StatusCode == 401)
                {
                    Console.WriteLine("Command poll: unauthorized. Agent stopped.");
                    return;
                }
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex)
            {
                Console.WriteLine($"Command poll error: {ex.Message}");
            }

            try { await Task.Delay(TimeSpan.FromSeconds(3), ct); }
            catch (OperationCanceledException) { return; }
        }
    }

    private static async Task ExecuteCommandAsync(JsonElement cmd, CancellationToken ct)
    {
        string commandId = cmd.GetProperty("commandId").GetString() ?? "";
        string type = cmd.GetProperty("type").GetString() ?? "";
        JsonElement payload = default;
        if (cmd.TryGetProperty("payload", out var p)) payload = p;

        Console.WriteLine($"→ Received command: {type} ({commandId})");

        await AckCommandAsync(commandId, ct);

        bool success = false;
        string? error = null;
        object? result = null;

        try
        {
            switch (type)
            {
                case "download_file":
                    {
                        string fileName = "";
                        string fileData = "";
                        if (payload.ValueKind == JsonValueKind.Object)
                        {
                            if (payload.TryGetProperty("fileName", out var fn)) fileName = fn.GetString() ?? "received_file";
                            if (payload.TryGetProperty("fileData", out var fd)) fileData = fd.GetString() ?? "";
                        }

                        if (string.IsNullOrWhiteSpace(fileData))
                        {
                            error = "File data empty";
                        }
                        else
                        {
                            string savePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", fileName);
                            byte[] fileBytes = Convert.FromBase64String(fileData);
                            await File.WriteAllBytesAsync(savePath, fileBytes);
                            result = new { message = $"File saved to Downloads folder", path = savePath };
                            success = true;
                        }
                    }
                    break;

                case "screenshot":
                    {
                        try
                        {
                            var bounds = Screen.PrimaryScreen.Bounds;
                            using (var bitmap = new Bitmap(bounds.Width, bounds.Height))
                            using (var graphics = Graphics.FromImage(bitmap))
                            {
                                graphics.CopyFromScreen(Point.Empty, Point.Empty, bounds.Size);
                                using (var ms = new MemoryStream())
                                {
                                    var encoder = ImageCodecInfo.GetImageEncoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid);
                                    var parameters = new EncoderParameters(1);
                                    parameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 50L);
                                    
                                    bitmap.Save(ms, encoder, parameters);
                                    byte[] imageBytes = ms.ToArray();
                                    string base64Image = Convert.ToBase64String(imageBytes);
                                    
                                    result = new { imageData = base64Image };
                                    success = true;
                                }
                            }
                        }
                        catch (Exception ex)
                        {
                            error = "Screenshot failed: " + ex.Message;
                        }
                    }
                    break;
                    
                case "ping":
                    result = new { message = "pong", machine = Environment.MachineName };
                    success = true;
                    break;

                case "lock":
                    LockWorkStation();
                    result = new { message = "Workstation locked" };
                    success = true;
                    break;

                case "shutdown":
                    {
                        int delay = 30;
                        if (payload.ValueKind == JsonValueKind.Object
                            && payload.TryGetProperty("delaySeconds", out var d)
                            && d.TryGetInt32(out var dv))
                            delay = Math.Max(0, dv);
                        var psi = new ProcessStartInfo("shutdown", $"/s /t {delay} /c \"MALIX REMOTE shutdown\"")
                        { CreateNoWindow = true, UseShellExecute = false };
                        Process.Start(psi);
                        result = new { message = $"Shutdown in {delay}s", delaySeconds = delay };
                        success = true;
                    }
                    break;

                case "restart":
                    {
                        int delay = 30;
                        if (payload.ValueKind == JsonValueKind.Object
                            && payload.TryGetProperty("delaySeconds", out var d)
                            && d.TryGetInt32(out var dv))
                            delay = Math.Max(0, dv);
                        var psi = new ProcessStartInfo("shutdown", $"/r /t {delay} /c \"MALIX REMOTE restart\"")
                        { CreateNoWindow = true, UseShellExecute = false };
                        Process.Start(psi);
                        result = new { message = $"Restart in {delay}s", delaySeconds = delay };
                        success = true;
                    }
                    break;

                case "sleep":
                    {
                        var psi = new ProcessStartInfo("rundll32.exe", "powrprof.dll,SetSuspendState 0,1,0")
                        { CreateNoWindow = true, UseShellExecute = false };
                        Process.Start(psi);
                        result = new { message = "Sleep requested" };
                        success = true;
                    }
                    break;

                case "upload_file_to_server":
                    {
                        string filePath = "";
                        if (payload.ValueKind == JsonValueKind.Object && payload.TryGetProperty("filePath", out var fp))
                            filePath = fp.GetString() ?? "";

                        if (File.Exists(filePath)) {
                            byte[] fileBytes = File.ReadAllBytes(filePath);
                            string base64 = Convert.ToBase64String(fileBytes);
                            result = new { fileData = base64, fileName = Path.GetFileName(filePath) };
                            success = true;
                        } else {
                            error = "File not found on PC";
                        }
                    }
                    break;

                case "message":
                    {
                        string text = "";
                        if (payload.ValueKind == JsonValueKind.Object
                            && payload.TryGetProperty("text", out var t))
                            text = t.GetString() ?? "";
                        if (string.IsNullOrWhiteSpace(text))
                        {
                            error = "Message text empty";
                        }
                        else
                        {
                            Console.WriteLine("========== MESSAGE FROM MOBILE ==========");
                            Console.WriteLine(text);
                            Console.WriteLine("=========================================");

                            string psCommand = $"Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('{text}', 'MALIX REMOTE Message')";
                            var psi = new ProcessStartInfo("powershell", $"-NoProfile -Command \"{psCommand}\"")
                            { CreateNoWindow = true, UseShellExecute = false };
                            Process.Start(psi);

                            result = new { message = "Message displayed on PC screen", text };
                            success = true;
                        }
                    }
                    break;

                default:
                    error = $"Unknown command: {type}";
                    break;
            }
        }
        catch (Exception ex)
        {
            error = ex.Message;
        }

        await ReportResultAsync(commandId, success, result, error, ct);
    }

    private static async Task AckCommandAsync(string commandId, CancellationToken ct)
    {
        try
        {
            using var content = new StringContent("{}", Encoding.UTF8, "application/json");
            await Http.PostAsync($"api/device/commands/{commandId}/ack", content, ct);
        }
        catch { }
    }

    private static async Task ReportResultAsync(
        string commandId, bool success, object? result, string? error, CancellationToken ct)
    {
        try
        {
            var body = new { success, result, error };
            string json = JsonSerializer.Serialize(body, _jsonOptions);
            using var content = new StringContent(json, Encoding.UTF8, "application/json");
            await Http.PostAsync($"api/device/commands/{commandId}/result", content, ct);
            Console.WriteLine($"← Command result sent: {commandId} ({(success ? "OK" : "FAIL")})");
        }
        catch (Exception ex)
        {
            Console.WriteLine($"Result report failed: {ex.Message}");
        }
    }
    
    // ============ METRICS COLLECTION ============
    private static async Task<DeviceMetrics> GetMetricsAsync()
    {
        var memory = new MemoryStatus
        {
            Length = (uint)Marshal.SizeOf<MemoryStatus>()
        };

        if (!GlobalMemoryStatusEx(ref memory) || memory.TotalPhysical == 0)
            throw new InvalidOperationException("Unable to read system memory.");

        double ramTotal = memory.TotalPhysical / 1024d / 1024d / 1024d;
        double ramAvailable = memory.AvailablePhysical / 1024d / 1024d / 1024d;
        double ramUsed = Math.Round(
            100d * (memory.TotalPhysical - memory.AvailablePhysical) / memory.TotalPhysical, 1);

        string driveRoot = Path.GetPathRoot(Environment.SystemDirectory)!;
        var drive = new DriveInfo(driveRoot);

        if (!drive.IsReady || drive.TotalSize <= 0)
            throw new InvalidOperationException("System drive is unavailable.");

        double diskTotal = drive.TotalSize / 1024d / 1024d / 1024d;
        double diskFree = drive.AvailableFreeSpace / 1024d / 1024d / 1024d;
        double diskUsed = Math.Max(0, diskTotal - diskFree);

        int? batteryPercent = null;
        bool? batteryCharging = null;

        if (GetSystemPowerStatus(out var power))
        {
            if (power.BatteryLifePercent <= 100)
                batteryPercent = power.BatteryLifePercent;
            if (power.BatteryFlag != 128 && power.BatteryFlag != 255)
                batteryCharging = (power.BatteryFlag & 8) != 0;
        }

        double? cpu = await GetCpuUsageAsync();

        return new DeviceMetrics
        {
            Machine = Environment.MachineName,
            OS = Environment.OSVersion.VersionString,
            CpuUsagePercent = cpu,
            RamUsedPercent = ramUsed,
            RamTotalGB = Math.Round(ramTotal, 2),
            RamAvailableGB = Math.Round(ramAvailable, 2),
            DiskTotalGB = Math.Round(diskTotal, 2),
            DiskUsedGB = Math.Round(diskUsed, 2),
            DiskFreeGB = Math.Round(diskFree, 2),
            BatteryPercent = batteryPercent,
            BatteryCharging = batteryCharging,
            CapturedAt = DateTime.UtcNow
        };
    }

    private static async Task<double?> GetCpuUsageAsync()
    {
        if (!GetSystemTimes(out var idle1, out var kernel1, out var user1))
            return null;

        await Task.Delay(500);

        if (!GetSystemTimes(out var idle2, out var kernel2, out var user2))
            return null;

        ulong idleDelta = ToUInt64(idle2) - ToUInt64(idle1);
        ulong kernelDelta = ToUInt64(kernel2) - ToUInt64(kernel1);
        ulong userDelta = ToUInt64(user2) - ToUInt64(user1);
        ulong totalDelta = kernelDelta + userDelta;

        if (totalDelta == 0 || idleDelta > totalDelta)
            return null;

        return Math.Round(100d * (totalDelta - idleDelta) / totalDelta, 1);
    }

    private static ulong ToUInt64(SystemFileTime time)
    {
        return ((ulong)time.High << 32) | time.Low;
    }

    private sealed class DeviceMetrics
    {
        public string Machine { get; set; } = "";
        public string OS { get; set; } = "";
        public double? CpuUsagePercent { get; set; }
        public double RamUsedPercent { get; set; }
        public double RamTotalGB { get; set; }
        public double RamAvailableGB { get; set; }
        public double DiskTotalGB { get; set; }
        public double DiskUsedGB { get; set; }
        public double DiskFreeGB { get; set; }
        public int? BatteryPercent { get; set; }
        public bool? BatteryCharging { get; set; }
        public DateTime CapturedAt { get; set; }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MemoryStatus
    {
        public uint Length;
        public uint MemoryLoad;
        public ulong TotalPhysical;
        public ulong AvailablePhysical;
        public ulong TotalPageFile;
        public ulong AvailablePageFile;
        public ulong TotalVirtual;
        public ulong AvailableVirtual;
        public ulong AvailableExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GlobalMemoryStatusEx(ref MemoryStatus buffer);

    [StructLayout(LayoutKind.Sequential)]
    private struct SystemFileTime
    {
        public uint Low;
        public uint High;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetSystemTimes(
        out SystemFileTime idleTime,
        out SystemFileTime kernelTime,
        out SystemFileTime userTime);

    [StructLayout(LayoutKind.Sequential)]
    private struct SystemPowerStatus
    {
        public byte ACLineStatus;
        public byte BatteryFlag;
        public byte BatteryLifePercent;
        public byte SystemStatusFlag;
        public uint BatteryLifeTime;
        public uint BatteryFullLifeTime;
    }

    [DllImport("kernel32.dll")]
    private static extern bool GetSystemPowerStatus(out SystemPowerStatus status);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool LockWorkStation();
}