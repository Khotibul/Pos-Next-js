using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PosquDesktop.Services;

namespace PosquDesktop.ViewModels;

public partial class SettingsViewModel : ViewModelBase
{
    private readonly AppServices _services;

    [ObservableProperty] private string apiBaseUrl = "";
    [ObservableProperty] private string printerName = "";
    [ObservableProperty] private bool autoPrintAfterPayment;
    [ObservableProperty] private bool rememberPassword;

    [ObservableProperty] private string paperSize = ReceiptPaper.Size80mm;
    [ObservableProperty] private string receiptHeaderTitle = "";
    [ObservableProperty] private string receiptHeaderSubtitle = "";
    [ObservableProperty] private string receiptFooterNote = "Terima kasih telah berbelanja";
    [ObservableProperty] private bool showSku = true;
    [ObservableProperty] private bool showDiscount = true;
    [ObservableProperty] private bool showTax = true;
    [ObservableProperty] private bool showPolicyLine = true;

    [ObservableProperty] private string statusPrinter = "Belum ada printer dipilih";
    [ObservableProperty] private string printerConnectionInfo = "";

    /// Hasil deteksi otomatis (port + USB/Bluetooth/jaringan/virtual).
    /// Observable agar daftar isi ComboBox ikut ter-refresh saat pindai ulang.
    [ObservableProperty] private IReadOnlyList<PrinterInfo> detectedPrinters =
        Array.Empty<PrinterInfo>();

    public string TenantName => _services.TenantName;
    public string PlanLabel => _services.PlanLabel;
    public string UserName => _services.User.Name;
    public string UserEmail => _services.User.Email;
    public string UserRole => _services.User.DisplayRole;
    public string DataFolder => _services.Store.DataDirectory;
    public string AppVersion { get; } =
        typeof(SettingsViewModel).Assembly.GetName().Version?.ToString(3) ?? "1.3.0";
    public string SessionInfo => _services.Session == null
        ? "Tidak ada sesi aktif"
        : $"Login {_services.Session.SavedAt:dd/MM/yyyy HH:mm}";

    public SettingsViewModel(AppServices services)
    {
        _services = services;
        LoadSettings();
        RefreshPrinters();
    }

    private void LoadSettings()
    {
        var settings = _services.Store.Settings;
        ApiBaseUrl = settings.ApiBaseUrl;
        PrinterName = settings.PrinterName ?? "";
        AutoPrintAfterPayment = settings.AutoPrintAfterPayment;
        RememberPassword = settings.RememberPassword;
        PaperSize = settings.NormalizedPaperSize;
        ReceiptHeaderTitle = settings.ReceiptHeaderTitle;
        ReceiptHeaderSubtitle = settings.ReceiptHeaderSubtitle;
        ReceiptFooterNote = settings.ReceiptFooterNote;
        ShowSku = settings.ShowSku;
        ShowDiscount = settings.ShowDiscount;
        ShowTax = settings.ShowTax;
        ShowPolicyLine = settings.ShowPolicyLine;
        UpdatePrinterStatus();
    }

    partial void OnPrinterNameChanged(string value) => UpdatePrinterStatus();

    private void UpdatePrinterStatus()
    {
        var name = PrinterName?.Trim();
        var detected = PrinterDiscovery.Find(name, DetectedPrinters);

        if (string.IsNullOrWhiteSpace(name))
        {
            StatusPrinter = "Belum ada printer dipilih";
            PrinterConnectionInfo = "";
            return;
        }

        StatusPrinter = detected == null
            ? $"Terpilih: {name} (tidak terdeteksi saat ini — printer belum terpasang/offline)"
            : $"Terpilih: {name}";

        PrinterConnectionInfo = detected == null
            ? "Nama manual dipertahankan. Colokkan printer lalu klik \"Muat daftar printer\" untuk memastikan portnya."
            : PrinterDiscovery.Describe(detected);
    }

    [RelayCommand]
    private void RefreshPrinters()
    {
        // Baca pilihan pengguna SEBELUM daftar diganti. Mengganti ItemsSource
        // pada ComboBox editable membuat WPF menulis ulang Text dari
        // SelectedItem — nilai yang dibaca sesudahnya bisa terlanjur berubah
        // jadi nama item lama, sehingga nama manual dianggap "kosong"/hilang.
        var current = PrinterName?.Trim();

        DetectedPrinters = PrinterDiscovery.Enumerate();

        // Auto-detect hanya mengisi nilai yang **kosong** (belum pernah
        // dikonfigurasi / baru dikosongkan). Nama yang sudah diketik
        // pengguna tidak boleh ditimpa: bisa jadi milik printer yang sedang
        // tidak dicolok, dan menimpanya diam-diam justru menghapus pilihan
        // yang disengaja.
        if (string.IsNullOrWhiteSpace(current))
        {
            var storedRaw = _services.Store.Settings.PrinterName;
            var auto = PrinterDiscovery.AutoSelectName(
                DetectedPrinters,
                string.IsNullOrWhiteSpace(storedRaw) ? null : storedRaw.Trim());

            PrinterName = auto ?? "";
            if (!string.IsNullOrWhiteSpace(auto))
            {
                _services.Store.Settings.PrinterName = auto;
                _services.Store.SaveSettings();
            }
        }
        else
        {
            // Pulihkan nama manual yang tadi tertimpa oleh ItemsSource.
            PrinterName = current;
        }

        UpdatePrinterStatus();
    }

    [RelayCommand]
    private void Save()
    {
        var newUrl = ApiClient.NormalizeBaseUrl(ApiBaseUrl);
        var oldUrl = _services.Api.BaseUrl;
        var urlChanged = !string.Equals(newUrl, oldUrl, StringComparison.OrdinalIgnoreCase);

        _services.Store.Settings.ApiBaseUrl = newUrl;
        _services.Store.Settings.PrinterName = string.IsNullOrWhiteSpace(PrinterName) ? null : PrinterName.Trim();
        _services.Store.Settings.AutoPrintAfterPayment = AutoPrintAfterPayment;
        _services.Store.Settings.PaperSize = PaperSize == ReceiptPaper.Size58mm
            ? ReceiptPaper.Size58mm
            : ReceiptPaper.Size80mm;
        _services.Store.Settings.ReceiptHeaderTitle = ReceiptHeaderTitle.Trim();
        _services.Store.Settings.ReceiptHeaderSubtitle = ReceiptHeaderSubtitle.Trim();
        _services.Store.Settings.ReceiptFooterNote = ReceiptFooterNote.Trim();
        _services.Store.Settings.ShowSku = ShowSku;
        _services.Store.Settings.ShowDiscount = ShowDiscount;
        _services.Store.Settings.ShowTax = ShowTax;
        _services.Store.Settings.ShowPolicyLine = ShowPolicyLine;
        if (!RememberPassword) _services.Store.ClearRememberedCredentials();
        else _services.Store.Settings.RememberPassword = true;

        _services.Api.SetBaseUrl(newUrl);
        _services.Store.SaveSettings();
        ApiBaseUrl = newUrl;
        UpdatePrinterStatus();

        if (urlChanged)
        {
            StatusMessage = "Alamat server diperbarui. Silakan login ulang.";
            _services.SignOut();
            App.CurrentApp.ShowLogin();
        }
        else
        {
            StatusMessage = "Pengaturan berhasil disimpan.";
        }
    }

    [RelayCommand]
    private void TestPrinter()
    {
        var dialog = new System.Windows.Controls.PrintDialog();
        var name = PrinterName?.Trim();
        if (!string.IsNullOrWhiteSpace(name))
        {
            // Pakai deteksi port terbaru agar nama yang sudah dipindai tidak
            // harus dimuat ulang manual.
            var found = PrinterDiscovery.Find(name) ?? PrinterDiscovery.Find(name, DetectedPrinters);
            if (found != null)
            {
                try
                {
                    dialog.PrintQueue = new System.Printing.PrintQueue(
                        new System.Printing.LocalPrintServer(), found.Name);
                }
                catch
                {
                    // Nama printer tidak ditemukan; pengguna tetap bisa memilih manual.
                }
            }
            else
            {
                StatusMessage = $"Printer \"{name}\" tidak ditemukan di Windows.";
            }
        }

        if (dialog.ShowDialog() != true) return;

        var document = PrintHelper.BuildTestDocument(
            _services.Store.Settings, TenantName, PrinterName);
        dialog.PrintDocument(
            ((System.Windows.Documents.IDocumentPaginatorSource)document).DocumentPaginator,
            "POSQU Test Print");
        StatusMessage = "Tes cetak dikirim ke printer.";
    }

    [RelayCommand]
    private void Logout()
    {
        if (!Confirm("Keluar dari akun ini sekarang?", "Logout")) return;
        _services.SignOut();
        App.CurrentApp.ShowLogin();
    }
}
