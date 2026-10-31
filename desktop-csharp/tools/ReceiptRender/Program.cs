using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using PosquDesktop.Models;
using PosquDesktop.Services;

namespace ReceiptRender;

/// <summary>
/// Merender FlowDocument struk (hasil PrintHelper.BuildDocument) menjadi PNG sehingga
/// layout cetak bisa diperiksa tanpa printer fisik.
/// </summary>
public static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        var outDir = args.Length > 0 ? args[0] : @"C:\Users\Risa\AppData\Local\Temp\opencode";
        Directory.CreateDirectory(outDir);

        _ = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        AppServices.Initialize();

        var method = typeof(PrintHelper).GetMethod("BuildDocument",
            BindingFlags.NonPublic | BindingFlags.Static)
            ?? throw new InvalidOperationException("PrintHelper.BuildDocument tidak ditemukan.");

        var failures = 0;
        foreach (var paper in new[] { ReceiptPaper.Size80mm, ReceiptPaper.Size58mm })
        {
            var metrics = ReceiptPaper.Resolve(paper);
            var settings = new AppSettings
            {
                PaperSize = paper,
                ReceiptHeaderTitle = "KOPI NUSANTARA",
                ReceiptHeaderSubtitle = "Jl. Merdeka No. 12, Bandung - 0812 3456 7890",
                ReceiptFooterNote = "Terima kasih telah berbelanja",
                ShowSku = true,
                ShowDiscount = true,
                ShowTax = true,
                ShowPolicyLine = true
            };

            foreach (var count in new[] { 4, 30 })
            {
                var sale = SampleSale(count);
                var doc = (FlowDocument)method.Invoke(null, new object?[] { sale, "KOPI NUSANTARA", settings })!;

                var paginator = ((IDocumentPaginatorSource)doc).DocumentPaginator;
                paginator.PageSize = new Size(doc.PageWidth, doc.PageHeight);
                paginator.ComputePageCount();
                var pageCount = paginator.PageCount;

                Console.WriteLine($"[{paper}] item={count} pageWidth={doc.PageWidth:0} " +
                                  $"pageHeight={doc.PageHeight:0} pageSize={paginator.PageSize.Width:0}x{paginator.PageSize.Height:0} " +
                                  $"content={metrics.ContentWidth:0} pageCount={pageCount} " +
                                  $"nameCol={metrics.ColumnName:0} amountCol={metrics.ColumnAmount:0} " +
                                  $"body={metrics.FontBody}pt title={metrics.FontTitle}pt");

                if (pageCount != 1)
                {
                    Console.WriteLine($"  FAIL struk {count} item pecah jadi {pageCount} halaman");
                    failures++;
                }

                for (var p = 0; p < pageCount; p++)
                {
                    var pg = paginator.GetPage(p);
                    Console.WriteLine($"    page[{p}] size={pg.Size.Width:0}x{pg.Size.Height:0} " +
                                      $"content={pg.ContentBox.X:0},{pg.ContentBox.Y:0} " +
                                      $"{pg.ContentBox.Width:0}x{pg.ContentBox.Height:0}");
                }

                var page = paginator.GetPage(0);
                var path = Path.Combine(outDir, $"receipt-{paper}-{count}item.png");
                Render(page, path, dpi: 144);
                Console.WriteLine($"  -> {path}");
            }
        }

        Console.WriteLine(failures == 0 ? "RENDER OK" : $"RENDER FAILURES={failures}");
        return failures == 0 ? 0 : 1;
    }

    private static Sale SampleSale(int itemCount)
    {
        var sale = new Sale
        {
            Id = Guid.NewGuid().ToString(),
            InvoiceNo = "INV-20261030200327123",
            CashierId = "u1",
            CustomerName = "Pelanggan Umum",
            Status = "PAID",
            Subtotal = 0,
            Total = 0,
            PaidAmount = 200000,
            ChangeAmount = 0,
            PaymentMethod = "CASH",
            CreatedAt = new DateTime(2026, 10, 30, 20, 3, 27),
            UpdatedAt = new DateTime(2026, 10, 30, 20, 3, 27),
            Items = new List<SaleItem>()
        };

        for (var i = 1; i <= itemCount; i++)
        {
            var price = 3500m + i * 1375m;
            var qty = (i % 4) + 1;
            sale.Items.Add(new SaleItem
            {
                Id = Guid.NewGuid().ToString(),
                SaleId = sale.Id,
                ProductId = "p" + i,
                Name = i % 3 == 0
                    ? $"PRODUK CONTOH NOMOR {i} VERSI PANJANG"
                    : $"Produk {i}",
                Sku = $"SKU-{i:0000}",
                Price = price,
                Qty = qty,
                LineTotal = price * qty
            });
        }

        sale.Subtotal = sale.Items.Sum(i => i.LineTotal);
        sale.Discount = 5000;
        sale.Tax = sale.Subtotal * 0.11m;
        sale.Total = sale.Subtotal - sale.Discount + sale.Tax;
        sale.ChangeAmount = Math.Max(0, sale.PaidAmount - sale.Total);
        return sale;
    }

    private static void Render(DocumentPage page, string path, double dpi)
    {
        var width = page.Size.Width;
        // Batasi tinggi gambar: halaman FlowDocument tingginya 1200 DIP.
        var height = page.Size.Height;

        var pixelWidth = (int)Math.Ceiling(width * dpi / 96.0);
        var pixelHeight = (int)Math.Ceiling(height * dpi / 96.0);

        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            dc.DrawRectangle(Brushes.White, null, new Rect(0, 0, width, height));
            var brush = new VisualBrush(page.Visual) { Stretch = Stretch.None };
            dc.DrawRectangle(brush, null, page.ContentBox);
        }

        var bitmap = new RenderTargetBitmap(pixelWidth, pixelHeight, dpi, dpi, PixelFormats.Pbgra32);
        bitmap.Render(visual);

        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var stream = File.Create(path);
        encoder.Save(stream);
    }
}
