using System.Printing;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using PosquDesktop.Models;

namespace PosquDesktop.Services;

public static class PrintHelper
{
    // Courier New dipilih karena hampir selalu tersedia di driver printer termal.
    // Font seperti Consolas sering digantikan driver dengan font proporsional sehingga
    // kolom yang diratakan dengan spasi jadi miring/tidak berbaris.
    private static readonly FontFamily MonoFont = new("Courier New");

    /// Cetak struk. Mengembalikan pesan kesalahan bila gagal, atau null bila
    /// berhasil / pengguna membatalkan dialog cetak.
    public static string? Print(Sale sale, string storeName, AppSettings settings, bool silent)
    {
        var configured = settings.PrinterName?.Trim();
        var found = string.IsNullOrWhiteSpace(configured)
            ? null
            : PrinterDiscovery.Find(configured);

        if (silent)
        {
            // Cetak otomatis tidak boleh diam-diam mengalihkan ke printer lain:
            // struk keluar di printer yang salah lebih merugikan daripada tidak
            // keluar sama sekali. Beri tahu pengguna, jangan tebak.
            if (string.IsNullOrWhiteSpace(configured))
                return "Printer belum dipilih. Buka Pengaturan > Printer lalu pilih printer.";
            if (found == null)
                return $"Printer \"{configured}\" tidak ditemukan di Windows. Colokkan printer lalu muat ulang daftar printer.";
            if (found.IsOffline)
                return $"Printer \"{configured}\" sedang offline. Nyalakan printer lalu cetak ulang dari pratinjau struk.";
        }

        var dialog = CreateDialog(found?.Name ?? configured);
        if (!silent)
        {
            // Cetak manual: selalu tampilkan dialog Windows agar pengguna bisa
            // memilih printer/copies.
            if (dialog.ShowDialog() != true) return null;
        }
        else if (dialog.PrintQueue == null)
        {
            return "Antrean printer tidak tersedia untuk cetak otomatis.";
        }

        var document = BuildDocument(sale, storeName, settings);
        var paginator = ((IDocumentPaginatorSource)document).DocumentPaginator;
        dialog.PrintDocument(paginator, "Struk " + sale.InvoiceNo);
        return null;
    }

    public static PrintDialog CreateDialog(string? printerName)
    {
        var dialog = new PrintDialog();
        if (!string.IsNullOrWhiteSpace(printerName))
        {
            try
            {
                dialog.PrintQueue = new PrintQueue(new LocalPrintServer(), printerName.Trim());
            }
            catch
            {
                // fallback ke printer default
            }
        }

        if (dialog.PrintQueue == null)
        {
            try { dialog.PrintQueue = LocalPrintServer.GetDefaultPrintQueue(); }
            catch { /* biarkan pengguna memilih */ }
        }

        return dialog;
    }

    public static FlowDocument BuildTestDocument(AppSettings settings, string storeName, string? printerName)
    {
        var metrics = ReceiptPaper.Resolve(settings.NormalizedPaperSize, settings.ReceiptFontScale);
        var title = string.IsNullOrWhiteSpace(settings.ReceiptHeaderTitle)
            ? storeName
            : settings.ReceiptHeaderTitle.Trim();

        var document = CreateDocument(metrics);

        document.Blocks.Add(Centered(title, metrics.FontTitle, FontWeights.Bold, Brushes.Black, 0, 4));
        if (!string.IsNullOrWhiteSpace(settings.ReceiptHeaderSubtitle))
            document.Blocks.Add(Centered(settings.ReceiptHeaderSubtitle.Trim(), metrics.FontSmall,
                FontWeights.Normal, Brushes.DimGray, 0, 8));

        document.Blocks.Add(NewSeparator(metrics));

        var labelWidth = LabelWidth(
            ("Halaman uji", metrics.FontBody), ("Dicetak", metrics.FontBody),
            ("Printer", metrics.FontBody), ("Ukuran kertas", metrics.FontBody),
            ("Ukuran font", metrics.FontBody), ("Lebar konten", metrics.FontBody));

        var info = CreateTable(metrics.ContentWidth, labelWidth);
        AddRow(info, metrics.FontBody, "Halaman uji", "Cetak tes", false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Dicetak", DateTime.Now.ToString("dd/MM/yyyy HH:mm"), false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Printer", string.IsNullOrWhiteSpace(printerName) ? "(printer default)" : printerName.Trim(), false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Ukuran kertas", PaperLabel(settings.NormalizedPaperSize), false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Ukuran font", settings.ReceiptFontScale.ToString("0%"), false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Lebar konten", $"{metrics.ContentWidth:0} DIP", false, Brushes.Black);
        document.Blocks.Add(info);

        document.Blocks.Add(NewSeparator(metrics));
        document.Blocks.Add(Centered("TES CETAK BERHASIL", metrics.FontTotal, FontWeights.Bold, Brushes.Black, 4, 4));
        document.Blocks.Add(Centered("POSQU Desktop " + AppVersionLabel, metrics.FontSmall,
            FontWeights.Normal, Brushes.DimGray, 0, 0));

        FitPageHeight(document);
        return document;
    }

    /// <summary>Lebar/tinggi halaman sementara saat tinggi isi belum diketahui.</summary>
    private const double ProvisionalPageHeight = 10000;

    private static FlowDocument CreateDocument(ReceiptPaper.Metrics metrics) => new()
    {
        FontFamily = MonoFont,
        FontSize = metrics.FontBody,
        PageWidth = metrics.PageWidth,
        PageHeight = ProvisionalPageHeight,
        ColumnWidth = metrics.ContentWidth,
        PagePadding = new Thickness(ReceiptPaper.PagePadding),
        Foreground = Brushes.Black
    };

    /// <summary>
    /// Pas tinggi halaman ke tinggi isi struk. Tanpa ini struk pendek menyisakan
    /// kertas kosong panjang, sedangkan struk panjang terpotong ke halaman kedua.
    /// </summary>
    private static void FitPageHeight(FlowDocument document)
    {
        try
        {
            var viewer = new FlowDocumentScrollViewer
            {
                Document = document,
                Margin = new Thickness(0),
                Padding = new Thickness(0),
                BorderThickness = new Thickness(0),
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                VerticalScrollBarVisibility = ScrollBarVisibility.Hidden
            };

            viewer.Measure(new Size(document.PageWidth, double.PositiveInfinity));
            var height = viewer.DesiredSize.Height;
            viewer.Document = null;

            document.PageHeight = height > 40 && height < ProvisionalPageHeight
                ? height
                : 1200;
        }
        catch
        {
            document.PageHeight = 1200;
        }
    }

    /// <summary>Struk contoh untuk pratinjau pengaturan — bukan transaksi nyata.</summary>
    public static Sale CreateSampleSale()
    {
        var now = DateTime.Now;
        var sale = new Sale
        {
            Id = "preview",
            InvoiceNo = "INV-CONTOH-001",
            CustomerName = "Budi Kusuma",
            Status = "PAID",
            PaymentMethod = "cash",
            CreatedAt = now,
            UpdatedAt = now
        };

        sale.Items.Add(new SaleItem
        {
            Id = "1", Name = "Nasi Goreng Spesial", Sku = "NSG-001",
            Price = 25000, Qty = 2, LineTotal = 50000
        });
        sale.Items.Add(new SaleItem
        {
            Id = "2", Name = "Es Teh Manis", Sku = "EST-002",
            Price = 8000, Qty = 3, LineTotal = 24000
        });

        sale.Subtotal = 74000;
        sale.Discount = 4000;
        sale.Tax = 7700;
        sale.Total = 77700;
        sale.PaidAmount = 80000;
        sale.ChangeAmount = 2300;
        return sale;
    }

    /// <summary>
    /// FlowDocument struk persis seperti hasil cetak (memakai pengaturan yang
    /// diberikan, termasuk ukuran font) — dipakai pratinjau di Pengaturan.
    /// Tanpa FitPageHeight: mengukur dokumen via viewer temporer lalu
    /// dirender ulang di FlowDocumentScrollViewer memicu crash PTS WPF
    /// (FailFast di TableParaClient). Cetak tetap memakai FitPageHeight
    /// lewat jalur paginator yang berbeda.
    /// </summary>
    public static FlowDocument BuildReceiptDocument(Sale sale, string storeName, AppSettings settings) =>
        BuildDocument(sale, storeName, settings, fitPage: false);

    private static FlowDocument BuildDocument(Sale sale, string storeName, AppSettings settings,
        bool fitPage = true)
    {
        var metrics = ReceiptPaper.Resolve(settings.NormalizedPaperSize, settings.ReceiptFontScale);
        var document = CreateDocument(metrics);

        var title = string.IsNullOrWhiteSpace(settings.ReceiptHeaderTitle)
            ? storeName
            : settings.ReceiptHeaderTitle.Trim();

        document.Blocks.Add(Centered(title, metrics.FontTitle, FontWeights.Bold, Brushes.Black, 0, 2));

        if (!string.IsNullOrWhiteSpace(settings.ReceiptHeaderSubtitle))
            document.Blocks.Add(Centered(settings.ReceiptHeaderSubtitle.Trim(), metrics.FontSmall,
                FontWeights.Normal, Brushes.DimGray, 0, 4));

        document.Blocks.Add(Centered("Struk Penjualan", metrics.FontSmall, FontWeights.Normal,
            Brushes.DimGray, 0, 6));
        document.Blocks.Add(NewSeparator(metrics));

        var labelWidth = LabelWidth(
            ("No. Inv", metrics.FontBody), ("Tanggal", metrics.FontBody),
            ("Kasir", metrics.FontBody), ("Pelanggan", metrics.FontBody),
            ("Subtotal", metrics.FontBody), ("Diskon", metrics.FontBody),
            ("Pajak", metrics.FontBody), ("TOTAL", metrics.FontTotal),
            ("Diterima", metrics.FontBody), ("Kembalian", metrics.FontBody),
            ("Bayar", metrics.FontBody), ("Jatuh tempo", metrics.FontBody));

        var info = CreateTable(metrics.ContentWidth, labelWidth);
        AddRow(info, metrics.FontBody, "No. Inv", sale.InvoiceNo, false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Tanggal", sale.CreatedAt.ToString("dd/MM/yyyy HH:mm"), false, Brushes.Black);
        AddRow(info, metrics.FontBody, "Kasir", AppServices.Current.User.Name, false, Brushes.Black);
        if (!string.IsNullOrWhiteSpace(sale.CustomerName))
            AddRow(info, metrics.FontBody, "Pelanggan", sale.CustomerName, false, Brushes.Black);
        document.Blocks.Add(info);
        document.Blocks.Add(NewSeparator(metrics));

        var table = new Table { CellSpacing = 0, Margin = new Thickness(0) };
        table.Columns.Add(new TableColumn { Width = new GridLength(metrics.ColumnName) });
        table.Columns.Add(new TableColumn { Width = new GridLength(metrics.ColumnAmount) });
        var rowGroup = new TableRowGroup();
        table.RowGroups.Add(rowGroup);

        foreach (var item in sale.Items)
        {
            var row = new TableRow();

            var nameCell = new TableCell { Padding = new Thickness(0, 2, 4, 2) };
            nameCell.Blocks.Add(new Paragraph(new Run(item.Name))
            {
                FontWeight = FontWeights.Bold,
                Margin = new Thickness(0),
                FontSize = metrics.FontBody
            });
            nameCell.Blocks.Add(new Paragraph(new Run(
                $"{Formatters.Number(item.Qty)} x {Formatters.Rupiah(item.Price)}"))
            {
                FontSize = metrics.FontSmall,
                Foreground = Brushes.DimGray,
                Margin = new Thickness(0, 1, 0, 0)
            });
            if (settings.ShowSku && !string.IsNullOrWhiteSpace(item.Sku))
            {
                nameCell.Blocks.Add(new Paragraph(new Run(item.Sku))
                {
                    FontSize = metrics.FontSmall,
                    Foreground = Brushes.DimGray,
                    Margin = new Thickness(0, 1, 0, 0)
                });
            }
            row.Cells.Add(nameCell);

            var amountCell = new TableCell { Padding = new Thickness(0, 2, 0, 2) };
            amountCell.Blocks.Add(new Paragraph(new Run(Formatters.Rupiah(item.LineTotal)))
            {
                TextAlignment = TextAlignment.Right,
                Margin = new Thickness(0),
                FontSize = metrics.FontBody
            });
            row.Cells.Add(amountCell);
            rowGroup.Rows.Add(row);
        }

        document.Blocks.Add(table);
        document.Blocks.Add(NewSeparator(metrics));

        var totals = CreateTable(metrics.ContentWidth, labelWidth);
        AddRow(totals, metrics.FontBody, "Subtotal", Formatters.Rupiah(sale.Subtotal), false, Brushes.Black, 1, 1);
        if (sale.Discount > 0 && settings.ShowDiscount)
            AddRow(totals, metrics.FontBody, "Diskon", "-" + Formatters.Rupiah(sale.Discount), false, Brushes.Black, 1, 1);
        if (sale.Tax > 0 && settings.ShowTax)
            AddRow(totals, metrics.FontBody, "Pajak", Formatters.Rupiah(sale.Tax), false, Brushes.Black, 1, 1);
        AddRow(totals, metrics.FontTotal, "TOTAL", Formatters.Rupiah(sale.Total), true, Brushes.Black, 3, 2);
        AddRow(totals, metrics.FontBody, "Diterima", Formatters.Rupiah(sale.PaidAmount), false, Brushes.Black, 1, 1);
        AddRow(totals, metrics.FontBody, "Kembalian", Formatters.Rupiah(sale.ChangeAmount), false, Brushes.Black, 1, 1);
        AddRow(totals, metrics.FontBody, "Bayar", sale.PaymentLabel, false, Brushes.Black, 1, 1);
        if (sale.DueDate.HasValue)
            AddRow(totals, metrics.FontBody, "Jatuh tempo", sale.DueDate.Value.ToString("dd/MM/yyyy"), false, Brushes.Black, 1, 1);
        document.Blocks.Add(totals);

        if (!string.IsNullOrWhiteSpace(sale.Notes))
            document.Blocks.Add(new Paragraph(new Run("Catatan: " + sale.Notes))
            {
                FontSize = metrics.FontSmall,
                Foreground = Brushes.DimGray,
                Margin = new Thickness(0, 3, 0, 0)
            });

        document.Blocks.Add(NewSeparator(metrics));

        var footer = settings.ReceiptFooterNote.Trim();
        if (!string.IsNullOrWhiteSpace(footer))
            document.Blocks.Add(Centered(footer, metrics.FontBody, FontWeights.Bold, Brushes.Black, 4, 2));

        if (settings.ShowPolicyLine)
            document.Blocks.Add(Centered("Barang yang sudah dibeli tidak dapat ditukar",
                metrics.FontSmall, FontWeights.Normal, Brushes.DimGray, 0, 0));

        if (fitPage) FitPageHeight(document);
        return document;
    }

    private static string PaperLabel(string paperSize) =>
        paperSize == ReceiptPaper.Size58mm ? "58 mm" : "80 mm";

    /// <summary>
    /// Tabel dua kolom: label di kiri, nilai di kanan. Keduanya diberi lebar absolut
    /// karena kolom <c>Star</c> pada <see cref="Table"/> WPF tidak terpakai dan menyebabkan
    /// kolom nilai menyusut nyaris nol (teks menumpuk satu karakter per baris).
    /// Satu lebar label yang sama dipakai semua tabel agar kolom nilai sejajar.
    /// </summary>
    private static Table CreateTable(double contentWidth, double labelWidth)
    {
        var table = new Table { CellSpacing = 0, Margin = new Thickness(0) };
        table.Columns.Add(new TableColumn { Width = new GridLength(labelWidth) });
        table.Columns.Add(new TableColumn { Width = new GridLength(contentWidth - labelWidth) });
        table.RowGroups.Add(new TableRowGroup());
        return table;
    }

    /// <summary>DIP per karakter Courier New (0,6 em × 96/72 titik-ke-DIP).</summary>
    private const double MonoCharDip = 0.8;

    /// <summary>Jarak kanan label ke kolom nilai.</summary>
    private const double LabelPadding = 8;

    /// <summary>Lebar kolom label = label terlebar (Courier New monospasi) + jarak kanan.</summary>
    private static double LabelWidth(params (string Text, double Size)[] labels)
    {
        var max = 0d;
        foreach (var (text, size) in labels)
        {
            var width = text.Length * size * MonoCharDip + LabelPadding;
            if (width > max) max = width;
        }
        return max;
    }

    private static void AddRow(Table table, double fontSize, string label, string value,
        bool bold, Brush foreground, double padTop = 0, double padBottom = 0)
    {
        var weight = bold ? FontWeights.Bold : FontWeights.Normal;
        var row = new TableRow();

        var labelCell = new TableCell { Padding = new Thickness(0, padTop, LabelPadding, padBottom) };
        labelCell.Blocks.Add(new Paragraph(new Run(label))
        {
            FontSize = fontSize,
            FontWeight = weight,
            Foreground = foreground,
            Margin = new Thickness(0)
        });
        row.Cells.Add(labelCell);

        var valueCell = new TableCell { Padding = new Thickness(0, padTop, 0, padBottom) };
        valueCell.Blocks.Add(new Paragraph(new Run(value))
        {
            FontSize = fontSize,
            FontWeight = weight,
            Foreground = foreground,
            TextAlignment = TextAlignment.Right,
            Margin = new Thickness(0)
        });
        row.Cells.Add(valueCell);

        table.RowGroups[0].Rows.Add(row);
    }

    private static Paragraph Centered(string text, double size, FontWeight weight,
        Brush foreground, double marginTop, double marginBottom)
    {
        return new Paragraph(new Run(text))
        {
            FontFamily = MonoFont,
            FontSize = size,
            FontWeight = weight,
            TextAlignment = TextAlignment.Center,
            Foreground = foreground,
            Margin = new Thickness(0, marginTop, 0, marginBottom)
        };
    }

    private static Paragraph NewSeparator(ReceiptPaper.Metrics metrics) => new(
        new Run(new string('-', metrics.DashCount)))
    {
        TextAlignment = TextAlignment.Center,
        Foreground = Brushes.Gray,
        Margin = new Thickness(0, 5, 0, 5),
        FontSize = metrics.FontBody
    };

    private static readonly string AppVersionLabel =
        typeof(PrintHelper).Assembly.GetName().Version?.ToString(3) ?? "1.2.0";
}
