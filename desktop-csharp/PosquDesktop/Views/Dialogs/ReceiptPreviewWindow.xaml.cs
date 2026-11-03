using System.Windows;
using PosquDesktop.Models;
using PosquDesktop.Services;

namespace PosquDesktop.Views.Dialogs;

/// <summary>
/// Pratinjau struk untuk Pengaturan: menampilkan FlowDocument persis seperti
/// yang dikirim ke printer (termasuk skala font), plus tombol cetak langsung
/// agar ukuran font bisa diuji sebelum disimpan.
/// </summary>
public partial class ReceiptPreviewWindow : Window
{
    private readonly Sale _sale;
    private readonly string _storeName;
    private readonly AppSettings _settings;

    public ReceiptPreviewWindow(System.Windows.Documents.FlowDocument document, Sale sale,
        string storeName, AppSettings settings)
    {
        _sale = sale;
        _storeName = storeName;
        _settings = settings;

        InitializeComponent();

        // Tanpa FitPageHeight (lihat PrintHelper.BuildReceiptDocument): tinggi
        // halaman tetap ProvisionalPageHeight dari CreateDocument — nonaktifkan
        // agar pratinjau continuous tanpa pagination. Cetak dari pratinjau
        // membangun dokumen baru via PrintHelper (jalur paginator).
        document.PageHeight = double.NaN;
        DocViewer.Document = document;
    }

    private void Print_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var error = PrintHelper.Print(_sale, _storeName, _settings, silent: false);
            if (error != null)
            {
                StatusLabel.Text = error;
                StatusBanner.Visibility = Visibility.Visible;
                return;
            }
            StatusBanner.Visibility = Visibility.Collapsed;
        }
        catch (Exception ex)
        {
            StatusLabel.Text = "Gagal mencetak: " + ex.Message;
            StatusBanner.Visibility = Visibility.Visible;
        }
    }

    private void Close_Click(object sender, RoutedEventArgs e) => Close();
}
