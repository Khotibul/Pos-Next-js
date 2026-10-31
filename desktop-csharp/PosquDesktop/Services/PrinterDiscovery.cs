using System.Printing;

namespace PosquDesktop.Services;

/// Cara koneksi printer ke komputer, disimpulkan dari nama port spooler Windows.
public enum PrinterConnectionKind
{
    Unknown,
    Usb,
    BluetoothSerial,
    Network,
    Parallel,
    Virtual,
    Other,
}

/// Satu antrean printer yang terdaftar di Windows beserta metadata
/// deteksi otomatis (port + jenis koneksi).
public sealed record PrinterInfo(
    string Name,
    string PortName,
    PrinterConnectionKind Kind,
    bool IsOffline,
    bool IsInError)
{
    public string KindLabel => Kind switch
    {
        PrinterConnectionKind.Usb => "USB",
        PrinterConnectionKind.BluetoothSerial => "Bluetooth",
        PrinterConnectionKind.Network => "Jaringan",
        PrinterConnectionKind.Parallel => "Paralel",
        PrinterConnectionKind.Virtual => "Virtual",
        _ => "Tidak diketahui",
    };

    /// Label siap tampil: "POS-80 (USB004) · USB".
    public string DisplayName => string.IsNullOrWhiteSpace(PortName)
        ? $"{Name} · {KindLabel}"
        : $"{Name} ({PortName}) · {KindLabel}";

    public string StatusLabel
    {
        get
        {
            if (IsOffline) return "offline";
            if (IsInError) return "dalam kesalahan";
            return "siap";
        }
    }

    /// Nilai yang dipakai WPF bila `ComboBox` menurunkan teks item lewat
    /// `item.ToString()` (bila `TextSearch.TextPath` diabaikan). Harus berupa
    /// **nama printer murni**, bukan [DisplayName], supaya
    /// `PrinterDiscovery.Find()` tetap bisa mencarinya kembali.
    public override string ToString() => Name;
}

/// Deteksi otomatis printer yang terpasang (USB, Bluetooth/serial, jaringan, virtual).
///
/// Windows tidak punya API khusus "printer USB"; satu-satunya penanda yang
/// andal adalah **port spooler** antrean (`USB00x`, `COMx`, `TCPMON…`, `FILE:`).
/// Karena itu klasifikasi dilakukan dari port, bukan dari nama printer
/// (nama sering sama antar pabrikan dan port selalu unik per antrean).
public static class PrinterDiscovery
{
    private static readonly PrintQueueIndexedProperty[] ProjectedProperties =
    {
        PrintQueueIndexedProperty.Name,
        PrintQueueIndexedProperty.QueuePort,
        PrintQueueIndexedProperty.QueueStatus,
    };

    private static readonly EnumeratedPrintQueueTypes[] QueueTypes =
    {
        EnumeratedPrintQueueTypes.Local,
        EnumeratedPrintQueueTypes.Connections,
    };

    /// Ambil semua antrean printer lokal + koneksi jaringan beserta metadanya.
    public static IReadOnlyList<PrinterInfo> Enumerate()
    {
        var result = new List<PrinterInfo>();
        try
        {
            using var server = new LocalPrintServer();
            // Proyeksi properti: satu panggilan RPC untuk nama+port+status,
            // bukan satu panggilan per properti per antrean.
            foreach (var queue in server.GetPrintQueues(ProjectedProperties, QueueTypes))
            {
                try
                {
                    var name = queue.Name?.Trim();
                    if (string.IsNullOrEmpty(name)) continue;

                    var port = SafePort(queue);
                    var status = SafeStatus(queue);

                    result.Add(new PrinterInfo(
                        Name: name,
                        PortName: port,
                        Kind: ClassifyPort(port, name),
                        IsOffline: (status & PrintQueueStatus.Offline) != 0 ||
                                   (status & PrintQueueStatus.NotAvailable) != 0 ||
                                   (status & PrintQueueStatus.ServerUnknown) != 0,
                        IsInError: (status & PrintQueueStatus.Error) != 0 ||
                                   (status & PrintQueueStatus.PaperOut) != 0 ||
                                   (status & PrintQueueStatus.NoToner) != 0 ||
                                   (status & PrintQueueStatus.Offline) != 0));
                }
                catch
                {
                    // Antrean rusak/terkunci — lewati, jangan gagalkan seluruh daftar.
                }
            }
        }
        catch
        {
            // Layanan spooler tidak tersedia: daftar kosong, nama manual tetap bisa diketik.
        }

        return result
            .OrderBy(p => KindPriority(p.Kind))
            .ThenBy(p => p.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public static PrinterInfo? Find(string? name, IReadOnlyList<PrinterInfo>? pool = null)
    {
        if (string.IsNullOrWhiteSpace(name)) return null;
        pool ??= Enumerate();
        var trimmed = name.Trim();
        return pool.FirstOrDefault(p =>
            string.Equals(p.Name, trimmed, StringComparison.OrdinalIgnoreCase));
    }

    /// Pilih printer otomatis bila belum ada yang terpilih / yang tersimpan
    /// sudah tidak ada. Urutan: USB → Bluetooth → printer lain → default Windows.
    public static string? AutoSelectName(IReadOnlyList<PrinterInfo> printers, string? current)
    {
        if (!string.IsNullOrWhiteSpace(current))
        {
            var wanted = current.Trim();
            if (printers.Any(p => string.Equals(p.Name, wanted, StringComparison.OrdinalIgnoreCase)))
                return wanted;
        }

        PrinterInfo? Pick(PrinterConnectionKind kind) =>
            printers.FirstOrDefault(p => p.Kind == kind && !p.IsOffline && !p.IsInError)
            ?? printers.FirstOrDefault(p => p.Kind == kind);

        var candidate =
            Pick(PrinterConnectionKind.Usb) ??
            Pick(PrinterConnectionKind.BluetoothSerial) ??
            Pick(PrinterConnectionKind.Parallel) ??
            printers.FirstOrDefault(p => p.Kind == PrinterConnectionKind.Network && !p.IsOffline) ??
            printers.FirstOrDefault(p => p.Kind != PrinterConnectionKind.Virtual && !p.IsOffline) ??
            printers.FirstOrDefault();

        if (candidate != null) return candidate.Name;

        try
        {
            return LocalPrintServer.GetDefaultPrintQueue()?.Name;
        }
        catch
        {
            return null;
        }
    }

    /// Ringkasan untuk baris status: "POS-80 · Port USB004 · USB · siap".
    public static string Describe(PrinterInfo? info)
    {
        if (info == null) return "Printer tidak ditemukan di Windows.";
        var port = string.IsNullOrWhiteSpace(info.PortName) ? "tanpa port" : $"Port {info.PortName}";
        return $"{info.Name} · {port} · {info.KindLabel} · {info.StatusLabel}";
    }

    /// Klasifikasi port spooler → jenis koneksi.
    public static PrinterConnectionKind ClassifyPort(string port, string name = "")
    {
        if (string.IsNullOrWhiteSpace(port))
            return ClassifyByName(name);

        var p = port.Trim();

        // USB001, USB002, ... (printer USB / OTG-OTG driver MPOS)
        if (p.StartsWith("USB", StringComparison.OrdinalIgnoreCase))
            return PrinterConnectionKind.Usb;

        // COM1..COMn — driver serial; dipakai printer Bluetooth dengan
        // "virtual serial port" (kebanyakan printer thermal BT lama).
        if (p.StartsWith("COM", StringComparison.OrdinalIgnoreCase))
            return PrinterConnectionKind.BluetoothSerial;

        if (p.StartsWith("LPT", StringComparison.OrdinalIgnoreCase))
            return PrinterConnectionKind.Parallel;

        // TCPMON1, 192.168.1.10, "IP_...", "hostname" -> jaringan
        if (p.StartsWith("TCPMON", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("IP_", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("192.", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("10.", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("172.", StringComparison.OrdinalIgnoreCase) ||
            (Uri.TryCreate(p, UriKind.Absolute, out var uri) && uri.Scheme == "socket") ||
            System.Net.IPAddress.TryParse(p, out _))
            return PrinterConnectionKind.Network;

        if (p.StartsWith("FILE", StringComparison.OrdinalIgnoreCase) ||
            p.Equals("nul", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("PROMPT", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("PORTPROMPT", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("Microsoft", StringComparison.OrdinalIgnoreCase))
            return PrinterConnectionKind.Virtual;

        if (p.StartsWith("Ne0", StringComparison.OrdinalIgnoreCase) ||
            p.StartsWith("Zero", StringComparison.OrdinalIgnoreCase))
            return PrinterConnectionKind.Network;

        return ClassifyByName(name);
    }

    /// Cadangan bila port tidak tersedia: tebak dari nama antrean.
    private static PrinterConnectionKind ClassifyByName(string name)
    {
        if (string.IsNullOrWhiteSpace(name)) return PrinterConnectionKind.Unknown;

        var n = name.ToLowerInvariant();
        if (n.Contains("pdf") || n.Contains("xps") || n.Contains("onenote") ||
            n.Contains("fax") || n.Contains("note") || n.Contains("virtual"))
            return PrinterConnectionKind.Virtual;

        // Port tidak terbaca tapi model jelas thermal -> tetap layak diprioritaskan.
        if (n.Contains("pos-") || n.Contains("pos ") || n.Contains("thermal") ||
            n.Contains("esc/pos") || n.Contains("tm-") || n.Contains("rp80") ||
            n.Contains("rtprinter") || n.Contains("xprinter") || n.Contains("gprinter"))
            return PrinterConnectionKind.Usb;

        return PrinterConnectionKind.Unknown;
    }

    private static int KindPriority(PrinterConnectionKind kind) => kind switch
    {
        PrinterConnectionKind.Usb => 0,
        PrinterConnectionKind.BluetoothSerial => 1,
        PrinterConnectionKind.Parallel => 2,
        PrinterConnectionKind.Network => 3,
        PrinterConnectionKind.Other => 4,
        PrinterConnectionKind.Unknown => 5,
        PrinterConnectionKind.Virtual => 6,
        _ => 7,
    };

    private static string SafePort(PrintQueue queue)
    {
        try { return queue.QueuePort?.Name?.Trim() ?? ""; }
        catch { return ""; }
    }

    private static PrintQueueStatus SafeStatus(PrintQueue queue)
    {
        try { return queue.QueueStatus; }
        catch { return PrintQueueStatus.None; }
    }
}
