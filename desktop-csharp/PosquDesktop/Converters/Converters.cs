using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace PosquDesktop.Converters;

public sealed class InverseBooleanToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        value is true ? Visibility.Collapsed : Visibility.Visible;

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        value is Visibility.Collapsed;
}

public sealed class StringToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        string.IsNullOrWhiteSpace(value as string) ? Visibility.Collapsed : Visibility.Visible;

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        Binding.DoNothing;
}

public sealed class NullToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        value == null ? Visibility.Collapsed : Visibility.Visible;

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        Binding.DoNothing;
}

public sealed class InverseNullToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        value == null ? Visibility.Visible : Visibility.Collapsed;

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        Binding.DoNothing;
}

/// <summary>
/// Ubah <c>imageUrl</c> produk (data URI base64 atau URL) menjadi gambar pratinjau.
/// Hasil di-cache supaya gulir DataGrid tidak mendecode ulang berkas yang sama.
/// </summary>
public sealed class ProductImageConverter : IValueConverter
{
    private const int MaxCached = 600;
    private static readonly Dictionary<string, ImageSource?> Cache = new(StringComparer.Ordinal);
    private static readonly object Gate = new();

    public object Convert(object value, Type targetType, object parameter, CultureInfo culture) =>
        Load(value as string)!;

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        Binding.DoNothing;

    public static ImageSource? Load(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return null;

        lock (Gate)
        {
            if (Cache.TryGetValue(raw, out var hit)) return hit;
            var source = Decode(raw);
            if (Cache.Count >= MaxCached) Cache.Clear();
            Cache[raw] = source;
            return source;
        }
    }

    private static ImageSource? Decode(string raw)
    {
        try
        {
            if (raw.StartsWith("data:", StringComparison.OrdinalIgnoreCase))
            {
                var comma = raw.IndexOf(',');
                if (comma < 0 || !raw[..comma].Contains(";base64", StringComparison.OrdinalIgnoreCase))
                    return null;

                var bytes = System.Convert.FromBase64String(raw[(comma + 1)..]);
                using var stream = new MemoryStream(bytes);
                var image = new BitmapImage();
                image.BeginInit();
                image.CacheOption = BitmapCacheOption.OnLoad;
                image.StreamSource = stream;
                image.EndInit();
                image.Freeze();
                return image;
            }

            if (!Uri.TryCreate(raw, UriKind.Absolute, out var uri)) return null;
            if (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps &&
                uri.Scheme != Uri.UriSchemeFile)
                return null;

            var remote = new BitmapImage();
            remote.BeginInit();
            remote.UriSource = uri;
            remote.CacheOption = BitmapCacheOption.OnDemand;
            remote.CreateOptions = BitmapCreateOptions.IgnoreColorProfile;
            remote.EndInit();
            return remote;
        }
        catch
        {
            return null;
        }
    }
}
