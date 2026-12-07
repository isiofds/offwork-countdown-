using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Text.Json;
using System.Threading;
using System.Windows.Forms;

namespace OffWorkCountdown
{
    internal sealed class AppSettings
    {
        public int OffHour { get; set; } = 18;
        public int OffMinute { get; set; } = 0;
        public bool WorkdaysOnly { get; set; } = true;
        public bool Notify { get; set; } = true;
        public bool Compact { get; set; } = false;

        private static string FilePath =>
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                         "OffWorkCountdown", "settings.json");

        public static AppSettings Load()
        {
            try
            {
                if (File.Exists(FilePath))
                {
                    var s = JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(FilePath));
                    if (s != null)
                    {
                        if (s.OffHour < 0 || s.OffHour > 23) s.OffHour = 18;
                        if (s.OffMinute < 0 || s.OffMinute > 59) s.OffMinute = 0;
                        return s;
                    }
                }
            }
            catch { }
            return new AppSettings();
        }

        public void Save()
        {
            try
            {
                var dir = Path.GetDirectoryName(FilePath);
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                File.WriteAllText(FilePath, JsonSerializer.Serialize(this));
            }
            catch { }
        }
    }

    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            bool createdNew;
            using (var mutex = new Mutex(true, "OffWorkCountdown_WorkBuddy_SingleInstance", out createdNew))
            {
                if (!createdNew) return;
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new TrayApp());
            }
        }
    }

    internal sealed class TrayApp : ApplicationContext
    {
        private readonly NotifyIcon _tray;
        private readonly System.Windows.Forms.Timer _timer;
        private readonly AppSettings _settings;
        private readonly ToolStripMenuItem _infoItem;
        private readonly ToolStripMenuItem _compactItem;
        private readonly ToolStripMenuItem _notifyItem;

        private DateTime _lastNotifiedTarget = DateTime.MinValue;
        private Icon _currentIcon;

        public TrayApp()
        {
            _settings = AppSettings.Load();

            _tray = new NotifyIcon
            {
                Visible = true,
                Text = "🥳 --:--:--"
            };
            _tray.MouseClick += (s, e) =>
            {
                if (e.Button == MouseButtons.Left && _tray.ContextMenuStrip != null)
                    _tray.ContextMenuStrip.Show(Cursor.Position);
            };

            var menu = new ContextMenuStrip();
            _infoItem = new ToolStripMenuItem("计算中…") { Enabled = false };
            var settingsItem = new ToolStripMenuItem("设置下班时间…");
            settingsItem.Click += (s, e) => OpenSettings();
            _compactItem = new ToolStripMenuItem("精简图标（只显示表情）") { CheckOnClick = true };
            _compactItem.Click += (s, e) => { _settings.Compact = _compactItem.Checked; _settings.Save(); Tick(); };
            _notifyItem = new ToolStripMenuItem("到点提醒") { CheckOnClick = true };
            _notifyItem.Click += (s, e) => { _settings.Notify = _notifyItem.Checked; _settings.Save(); };
            var exitItem = new ToolStripMenuItem("退出");
            exitItem.Click += (s, e) => ExitThread();

            menu.Items.Add(_infoItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(settingsItem);
            menu.Items.Add(_compactItem);
            menu.Items.Add(_notifyItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(exitItem);
            _tray.ContextMenuStrip = menu;

            _compactItem.Checked = _settings.Compact;
            _notifyItem.Checked = _settings.Notify;

            _timer = new System.Windows.Forms.Timer { Interval = 1000 };
            _timer.Tick += (s, e) => Tick();
            Tick();
            _timer.Start();
        }

        private void Tick()
        {
            var now = DateTime.Now;
            var target = NextOffTime(now);
            string text;

            if (now < target)
            {
                text = Format(target - now);
                _infoItem.Text = "距离下班还有 " + text;
            }
            else
            {
                text = Format(now - target);
                _infoItem.Text = "已下班 " + text + " · 好好休息";
                if (_settings.Notify && _lastNotifiedTarget != target)
                {
                    _lastNotifiedTarget = target;
                    _tray.ShowBalloonTip(5000, "下班啦 🎉", "今天辛苦了，关掉电脑，去享受生活吧！", ToolTipIcon.Info);
                }
            }

            _tray.Text = "🥳 " + text;
            var shortText = text.Substring(0, 5); // HH:MM
            var next = CreateIcon(_settings.Compact, shortText);
            var old = _currentIcon;
            _currentIcon = next;
            _tray.Icon = next;
            old?.Dispose();
        }

        private static string Format(TimeSpan span)
        {
            var s = Math.Max(0, (int)span.TotalSeconds);
            return string.Format("{0:00}:{1:00}:{2:00}", s / 3600, (s % 3600) / 60, s % 60);
        }

        private DateTime NextOffTime(DateTime now)
        {
            var candidate = new DateTime(now.Year, now.Month, now.Day, _settings.OffHour, _settings.OffMinute, 0);
            if (candidate > now && IsAllowed(candidate)) return candidate;
            for (int i = 1; i <= 7; i++)
            {
                var day = candidate.AddDays(i);
                if (IsAllowed(day)) return day;
            }
            return candidate.AddDays(1);
        }

        private bool IsAllowed(DateTime date)
        {
            if (!_settings.WorkdaysOnly) return true;
            var d = date.DayOfWeek;
            return d != DayOfWeek.Saturday && d != DayOfWeek.Sunday;
        }

        private static Icon CreateIcon(bool compact, string shortText)
        {
            var bmp = new Bitmap(32, 32);
            using (var g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;

                using (var path = RoundedRect(new Rectangle(0, 0, 32, 32), 8))
                using (var brush = new SolidBrush(Color.FromArgb(26, 34, 58)))
                    g.FillPath(brush, path);

                if (compact)
                {
                    using (var face = new SolidBrush(Color.FromArgb(255, 214, 74)))
                        g.FillEllipse(face, 6, 6, 20, 20);
                    using (var eye = new SolidBrush(Color.FromArgb(26, 34, 58)))
                    {
                        g.FillEllipse(eye, 11, 13, 2.5f, 3.5f);
                        g.FillEllipse(eye, 19, 13, 2.5f, 3.5f);
                    }
                    using (var pen = new Pen(Color.FromArgb(26, 34, 58), 2))
                    {
                        pen.StartCap = LineCap.Round;
                        pen.EndCap = LineCap.Round;
                        g.DrawArc(pen, 11, 14, 10, 9, 20, 140);
                    }
                    using (var confetti = new SolidBrush(Color.FromArgb(90, 220, 150)))
                    {
                        g.FillRectangle(confetti, 3, 4, 3, 3);
                        g.FillRectangle(confetti, 27, 8, 3, 3);
                        g.FillRectangle(confetti, 5, 25, 3, 3);
                    }
                }
                else
                {
                    using (var font = new Font("Segoe UI", 11, FontStyle.Bold, GraphicsUnit.Pixel))
                    using (var brush = new SolidBrush(Color.White))
                    {
                        var sf = new StringFormat
                        {
                            Alignment = StringAlignment.Center,
                            LineAlignment = StringAlignment.Center
                        };
                        g.DrawString(shortText, font, brush, new RectangleF(0, 0, 32, 32), sf);
                    }
                }
            }
            var icon = Icon.FromHandle(bmp.GetHicon());
            bmp.Dispose();
            return icon;
        }

        private static GraphicsPath RoundedRect(Rectangle bounds, int radius)
        {
            int d = radius * 2;
            var path = new GraphicsPath();
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        private void OpenSettings()
        {
            using (var form = new SettingsForm(_settings))
            {
                if (form.ShowDialog() == DialogResult.OK)
                {
                    form.ApplyTo(_settings);
                    _settings.Save();
                    _compactItem.Checked = _settings.Compact;
                    _notifyItem.Checked = _settings.Notify;
                    Tick();
                }
            }
        }

        protected override void ExitThreadCore()
        {
            _timer.Stop();
            _tray.Visible = false;
            _tray.Dispose();
            _currentIcon?.Dispose();
            base.ExitThreadCore();
        }
    }

    internal sealed class SettingsForm : Form
    {
        private readonly DateTimePicker _picker;
        private readonly CheckBox _cbWorkday;
        private readonly CheckBox _cbNotify;
        private readonly CheckBox _cbCompact;

        public SettingsForm(AppSettings s)
        {
            Text = "下班倒计时 · 设置";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            StartPosition = FormStartPosition.CenterScreen;
            MaximizeBox = false;
            MinimizeBox = false;
            ClientSize = new Size(340, 220);

            var label = new Label { Text = "每天下班时间：", Left = 20, Top = 22, Width = 110, Height = 24 };
            _picker = new DateTimePicker
            {
                Left = 140, Top = 18, Width = 170, Height = 26,
                Format = DateTimePickerFormat.Time,
                ShowUpDown = true,
                Value = new DateTime(2000, 1, 1, s.OffHour, s.OffMinute, 0)
            };

            _cbWorkday = new CheckBox { Text = "仅工作日倒计时（周一至周五）", Left = 20, Top = 62, Width = 300, Height = 24, Checked = s.WorkdaysOnly };
            _cbNotify = new CheckBox { Text = "下班时弹窗提醒", Left = 20, Top = 92, Width = 300, Height = 24, Checked = s.Notify };
            _cbCompact = new CheckBox { Text = "精简图标（托盘只显示表情）", Left = 20, Top = 122, Width = 300, Height = 24, Checked = s.Compact };

            var ok = new Button { Text = "保存", Left = 185, Top = 170, Width = 75, Height = 28, DialogResult = DialogResult.OK };
            var cancel = new Button { Text = "取消", Left = 110, Top = 170, Width = 65, Height = 28, DialogResult = DialogResult.Cancel };
            AcceptButton = ok;
            CancelButton = cancel;

            Controls.Add(label);
            Controls.Add(_picker);
            Controls.Add(_cbWorkday);
            Controls.Add(_cbNotify);
            Controls.Add(_cbCompact);
            Controls.Add(ok);
            Controls.Add(cancel);
        }

        public void ApplyTo(AppSettings s)
        {
            s.OffHour = _picker.Value.Hour;
            s.OffMinute = _picker.Value.Minute;
            s.WorkdaysOnly = _cbWorkday.Checked;
            s.Notify = _cbNotify.Checked;
            s.Compact = _cbCompact.Checked;
        }
    }
}
