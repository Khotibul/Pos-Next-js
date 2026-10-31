using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Microsoft.Win32;
using PosquDesktop.Converters;

namespace PosquDesktop.Views.Dialogs;

public sealed class FormOption
{
    public string Value { get; }
    public string Label { get; }
    public FormOption(string value, string label) { Value = value; Label = label; }
    public override string ToString() => Label;
}

public sealed class FormField
{
    public required string Key { get; init; }
    public required string Label { get; init; }
    public string? Value { get; init; }
    public bool Required { get; init; }
    public bool Multiline { get; init; }
    public bool Password { get; init; }
    public bool IsImage { get; init; }
    public IReadOnlyList<FormOption>? Options { get; init; }
}

public sealed class FormDialog : Window
{
    /// <summary>Batas berkas gambar. Base64-nya tetap di bawah batas skema server (4 MB).</summary>
    private const long MaxImageBytes = 2 * 1024 * 1024;

    private readonly List<(FormField Field, Control Input)> _controls = new();
    private readonly Dictionary<string, string> _imageValues = new(StringComparer.Ordinal);
    private readonly TextBlock _error;

    public Dictionary<string, string> Values { get; } = new();

    public FormDialog(string title, string? subtitle, IReadOnlyList<FormField> fields, string okText = "Simpan")
    {
        Title = title;
        Width = 470;
        SizeToContent = SizeToContent.Height;
        MaxHeight = 720;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ResizeMode = ResizeMode.NoResize;
        Background = (Brush)FindResource("SurfaceBrush");
        FontFamily = new FontFamily("Segoe UI");

        var root = new DockPanel { Margin = new Thickness(24) };

        var header = new StackPanel { Margin = new Thickness(0, 0, 0, 16) };
        header.Children.Add(new TextBlock
        {
            Text = title,
            FontSize = 20,
            FontWeight = FontWeights.SemiBold,
            Foreground = (Brush)FindResource("TextPrimaryBrush")
        });
        if (!string.IsNullOrWhiteSpace(subtitle))
        {
            header.Children.Add(new TextBlock
            {
                Text = subtitle,
                FontSize = 12,
                Margin = new Thickness(0, 4, 0, 0),
                Foreground = (Brush)FindResource("TextMutedBrush"),
                TextWrapping = TextWrapping.Wrap
            });
        }
        DockPanel.SetDock(header, Dock.Top);
        root.Children.Add(header);

        _error = new TextBlock
        {
            Foreground = (Brush)FindResource("DangerBrush"),
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 8, 0, 0),
            Visibility = Visibility.Collapsed
        };
        DockPanel.SetDock(_error, Dock.Bottom);
        root.Children.Add(_error);

        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 16, 0, 0)
        };
        var cancel = new Button
        {
            Content = "Batal",
            Style = (Style)FindResource("SecondaryButton"),
            MinWidth = 92,
            Margin = new Thickness(0, 0, 8, 0),
            IsCancel = true
        };
        var ok = new Button
        {
            Content = okText,
            Style = (Style)FindResource("PrimaryButton"),
            MinWidth = 110,
            IsDefault = true
        };
        ok.Click += (_, _) => Accept();
        buttons.Children.Add(cancel);
        buttons.Children.Add(ok);
        DockPanel.SetDock(buttons, Dock.Bottom);
        root.Children.Add(buttons);

        var scroll = new ScrollViewer
        {
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            MaxHeight = 520
        };
        var form = new StackPanel();
        foreach (var field in fields)
            AddField(form, field);
        scroll.Content = form;
        root.Children.Add(scroll);

        Content = root;
    }

    private void AddField(Panel panel, FormField field)
    {
        panel.Children.Add(new TextBlock
        {
            Text = field.Label + (field.Required ? " *" : ""),
            FontSize = 12,
            FontWeight = FontWeights.SemiBold,
            Foreground = (Brush)FindResource("TextSecondaryBrush"),
            Margin = new Thickness(0, 0, 0, 6)
        });

        Control input;
        UIElement row;
        if (field.IsImage)
        {
            (row, input) = BuildImageField(field);
        }
        else if (field.Options is { Count: > 0 })
        {
            var combo = new ComboBox { Style = (Style)FindResource("InputCombo") };
            foreach (var option in field.Options)
                combo.Items.Add(option);
            combo.SelectedIndex = 0;
            for (var i = 0; i < field.Options.Count; i++)
            {
                if (string.Equals(field.Options[i].Value, field.Value, StringComparison.OrdinalIgnoreCase))
                {
                    combo.SelectedIndex = i;
                    break;
                }
            }
            input = combo;
            row = combo;
        }
        else
        {
            var textBox = new TextBox
            {
                Text = field.Value ?? "",
                Style = (Style)FindResource("InputTextBox"),
                AcceptsReturn = field.Multiline,
                TextWrapping = field.Multiline ? TextWrapping.Wrap : TextWrapping.NoWrap,
                Height = field.Multiline ? 84 : double.NaN,
                VerticalContentAlignment = field.Multiline ? VerticalAlignment.Top : VerticalAlignment.Center
            };
            input = textBox;
            row = textBox;
        }

        input.Margin = new Thickness(0, 0, 0, 14);
        input.Tag = field;
        _controls.Add((field, input));
        panel.Children.Add(row);
    }

    /// <summary>
    /// Baris pilih gambar: pratinjau kecil, ringkasan berkas, tombol Pilih/Hapus.
    /// Data URI besar tidak pernah dimasukkan ke TextBox agar UI tetap ringan.
    /// </summary>
    private (UIElement Row, Control Input) BuildImageField(FormField field)
    {
        _imageValues[field.Key] = field.Value ?? "";

        var summary = new TextBox
        {
            IsReadOnly = true,
            IsReadOnlyCaretVisible = false,
            Style = (Style)FindResource("InputTextBox"),
            VerticalContentAlignment = VerticalAlignment.Center
        };

        var preview = new Image
        {
            Width = 54,
            Height = 54,
            Stretch = Stretch.Uniform,
            Margin = new Thickness(0, 0, 10, 0),
            VerticalAlignment = VerticalAlignment.Center,
            Visibility = Visibility.Collapsed
        };

        var pick = new Button { Content = "Pilih...", Style = (Style)FindResource("SecondaryButton") };
        var clear = new Button
        {
            Content = "Hapus",
            Style = (Style)FindResource("SecondaryButton"),
            Margin = new Thickness(6, 0, 0, 0)
        };

        void Refresh()
        {
            var raw = _imageValues.GetValueOrDefault(field.Key, "");
            var source = ProductImageConverter.Load(raw);
            preview.Source = source;
            preview.Visibility = source == null ? Visibility.Collapsed : Visibility.Visible;
            summary.Text = DescribeImage(raw);
            clear.IsEnabled = raw.Length > 0;
        }

        pick.Click += (_, _) =>
        {
            var dialog = new OpenFileDialog
            {
                Title = "Pilih gambar produk",
                Filter = "Gambar|*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.webp|Semua file|*.*",
                CheckFileExists = true
            };
            if (dialog.ShowDialog(this) != true) return;

            var info = new FileInfo(dialog.FileName);
            if (info.Length > MaxImageBytes)
            {
                _error.Text = $"Gambar terlalu besar (maksimal {MaxImageBytes / (1024 * 1024)} MB).";
                _error.Visibility = Visibility.Visible;
                return;
            }

            try
            {
                var bytes = File.ReadAllBytes(dialog.FileName);
                _imageValues[field.Key] =
                    $"data:{MimeTypeOf(dialog.FileName)};base64,{Convert.ToBase64String(bytes)}";
                _error.Visibility = Visibility.Collapsed;
                Refresh();
            }
            catch (IOException ex)
            {
                _error.Text = "Gambar gagal dibaca: " + ex.Message;
                _error.Visibility = Visibility.Visible;
            }
        };

        clear.Click += (_, _) =>
        {
            _imageValues[field.Key] = "";
            _error.Visibility = Visibility.Collapsed;
            Refresh();
        };

        Refresh();

        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(10, 0, 0, 0)
        };
        buttons.Children.Add(pick);
        buttons.Children.Add(clear);

        var row = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(preview, Dock.Left);
        row.Children.Add(preview);
        DockPanel.SetDock(buttons, Dock.Right);
        row.Children.Add(buttons);
        row.Children.Add(summary);

        return (row, summary);
    }

    private static string MimeTypeOf(string path) => Path.GetExtension(path).ToLowerInvariant() switch
    {
        ".png" => "image/png",
        ".gif" => "image/gif",
        ".bmp" => "image/bmp",
        ".webp" => "image/webp",
        _ => "image/jpeg"
    };

    private static string DescribeImage(string raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return "";

        if (raw.StartsWith("data:", StringComparison.OrdinalIgnoreCase))
        {
            var comma = raw.IndexOf(',');
            var payload = comma >= 0 ? raw[(comma + 1)..] : "";
            var bytes = payload.Length * 3 / 4;
            return bytes < 1024
                ? $"Gambar terlampir ({bytes} B)"
                : $"Gambar terlampir ({bytes / 1024} KB)";
        }

        return raw;
    }

    private void Accept()
    {
        Values.Clear();
        foreach (var (field, input) in _controls)
        {
            string value;
            if (field.IsImage)
                value = _imageValues.GetValueOrDefault(field.Key, "");
            else if (input is ComboBox combo)
                value = (combo.SelectedItem as FormOption)?.Value ?? "";
            else
                value = ((TextBox)input).Text.Trim();

            if (field.Required && string.IsNullOrWhiteSpace(value))
            {
                _error.Text = $"Kolom “{field.Label}” wajib diisi.";
                _error.Visibility = Visibility.Visible;
                input.Focus();
                return;
            }
            Values[field.Key] = value;
        }
        DialogResult = true;
    }

    public static Dictionary<string, string>? Show(
        Window? owner,
        string title,
        string? subtitle,
        IReadOnlyList<FormField> fields,
        string okText = "Simpan")
    {
        var dialog = new FormDialog(title, subtitle, fields, okText);
        if (owner != null && owner.IsVisible) dialog.Owner = owner;
        return dialog.ShowDialog() == true ? dialog.Values : null;
    }
}
