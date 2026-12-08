using System.Diagnostics;
using System.Media;
using Timer = System.Windows.Forms.Timer;

namespace PostureCoach;

internal static class Palette
{
    public static readonly Color Canvas = Color.FromArgb(15, 21, 18);
    public static readonly Color Surface = Color.FromArgb(21, 29, 25);
    public static readonly Color Recessed = Color.FromArgb(12, 18, 15);
    public static readonly Color Border = Color.FromArgb(43, 59, 51);
    public static readonly Color Foreground = Color.FromArgb(237, 247, 240);
    public static readonly Color Muted = Color.FromArgb(169, 186, 176);
    public static readonly Color Mint = Color.FromArgb(176, 239, 196);
    public static readonly Color Amber = Color.FromArgb(255, 207, 135);
}

internal sealed class MainWindow : Form
{
    private readonly PostureTracker tracker = new();
    private readonly ReminderWindow reminder = new();
    private readonly NotifyIcon tray;
    private readonly Icon? appIcon;
    private readonly ToolStripMenuItem trayCamera;
    private readonly Timer refresh = new() { Interval = 45 };
    private readonly PictureBox preview;
    private readonly Label previewHint;
    private readonly Label cameraBadge;
    private readonly Label status;
    private readonly Label detail;
    private readonly Button cameraButton;
    private readonly Button calibrateButton;
    private readonly Button privacyButton;
    private readonly ProgressBar calibrationProgress;
    private CameraSession? camera;
    private Preferences preferences = Preferences.Load();
    private bool stopping;
    private bool quitting;
    private string? cameraError;

    public MainWindow()
    {
        Text = "Posture Coach";
        AccessibleName = Text;
        Font = new Font("Segoe UI", 10);
        BackColor = Palette.Canvas;
        ForeColor = Palette.Foreground;
        ClientSize = new Size(864, 548);
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoScaleDimensions = new SizeF(96, 96);
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        appIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Icon = appIcon;

        var mark = new PictureBox
        {
            Image = appIcon?.ToBitmap(),
            SizeMode = PictureBoxSizeMode.Zoom,
            Bounds = new Rectangle(25, 24, 57, 57),
            TabStop = false
        };
        Controls.Add(mark);
        Controls.Add(TextAt("Posture Coach", 89, 25, 700, 34, 22, FontStyle.Bold));
        Controls.Add(TextAt("Camera-based reminders while you work", 91, 64, 676, 20, 10, color: Palette.Muted));

        var cameraCard = Card(28, 104, 475, 390);
        cameraCard.Controls.Add(TextAt("Camera preview", 16, 15, 260, 23, 11, FontStyle.Bold));
        cameraBadge = TextAt("Camera off", 341, 15, 114, 23, 9, color: Palette.Muted);
        cameraBadge.TextAlign = ContentAlignment.MiddleRight;
        cameraCard.Controls.Add(cameraBadge);
        preview = new PictureBox
        {
            Bounds = new Rectangle(16, 50, 441, 267),
            BackColor = Palette.Recessed,
            BorderStyle = BorderStyle.FixedSingle,
            SizeMode = PictureBoxSizeMode.Zoom,
            TabStop = false,
            AccessibleName = "Camera preview"
        };
        previewHint = TextAt("Preview is off", 0, 0, 438, 264, 11, color: Palette.Muted);
        previewHint.TextAlign = ContentAlignment.MiddleCenter;
        preview.Controls.Add(previewHint);
        cameraCard.Controls.Add(preview);
        status = TextAt("", 16, 327, 441, 21, 11, FontStyle.Bold, Palette.Mint);
        detail = TextAt("", 16, 350, 442, 32, 9, color: Palette.Muted);
        calibrationProgress = new ProgressBar
        {
            Bounds = new Rectangle(16, 373, 440, 6),
            Visible = false,
            AccessibleName = "Calibration progress"
        };
        cameraCard.Controls.AddRange([status, detail, calibrationProgress]);

        var controlsCard = Card(519, 104, 317, 390);
        controlsCard.Controls.Add(TextAt("Controls", 16, 15, 285, 23, 11, FontStyle.Bold));
        cameraButton = ActionButton("Start camera", 16, 50, primary: true);
        cameraButton.Click += async (_, _) => await ToggleCameraAsync();
        calibrateButton = ActionButton("Calibrate upright", 16, 95);
        calibrateButton.Click += (_, _) =>
        {
            if (camera?.Live != true || tracker.State is PostureState.Framing or PostureState.Calibrating)
                return;
            tracker.Calibrate();
            reminder.Dismiss();
            RenderState();
        };
        controlsCard.Controls.AddRange([cameraButton, calibrateButton]);
        controlsCard.Controls.Add(new Panel { Bounds = new Rectangle(16, 147, 283, 1), BackColor = Palette.Border });
        controlsCard.Controls.Add(TextAt("Slouch sensitivity", 16, 159, 283, 22, 10, FontStyle.Bold));

        var sensitivity = new ComboBox
        {
            Bounds = new Rectangle(16, 188, 283, 30),
            DropDownStyle = ComboBoxStyle.DropDownList,
            AccessibleName = "Slouch sensitivity",
            BackColor = Palette.Recessed,
            ForeColor = Palette.Foreground
        };
        sensitivity.Items.AddRange(Enum.GetNames<Sensitivity>());
        sensitivity.SelectedIndex = (int)preferences.Sensitivity;
        sensitivity.SelectedIndexChanged += (_, _) =>
        {
            preferences = preferences with { Sensitivity = (Sensitivity)sensitivity.SelectedIndex };
            preferences.Save();
        };
        controlsCard.Controls.Add(sensitivity);
        controlsCard.Controls.Add(TextAt("Higher sensitivity catches smaller changes in posture.", 16, 222, 283, 31, 9, color: Palette.Muted));

        var sound = new CheckBox
        {
            Text = "Play a chime",
            Bounds = new Rectangle(16, 259, 280, 27),
            Checked = preferences.Sound
        };
        sound.CheckedChanged += (_, _) =>
        {
            preferences = preferences with { Sound = sound.Checked };
            preferences.Save();
        };
        controlsCard.Controls.Add(sound);
        privacyButton = ActionButton("Open camera settings", 16, 299);
        privacyButton.Click += (_, _) =>
        {
            Process.Start(new ProcessStartInfo("ms-settings:privacy-webcam") { UseShellExecute = true });
        };
        var test = ActionButton("Test reminder", 16, 344);
        test.Click += (_, _) => reminder.ShowReminder(preferences.Sound);
        controlsCard.Controls.AddRange([privacyButton, test]);
        Controls.Add(TextAt("Camera frames stay on your PC and are never recorded.", 29, 510, 807, 23, 9, color: Palette.Muted));

        var menu = new ContextMenuStrip();
        menu.Items.Add("Open Posture Coach", null, (_, _) => RestoreWindow());
        trayCamera = new ToolStripMenuItem("Start camera");
        trayCamera.Click += async (_, _) => await ToggleCameraAsync();
        menu.Items.Add(trayCamera);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Third-party notices", null, (_, _) => ShowNotices());
        menu.Items.Add("Quit Posture Coach", null, (_, _) =>
        {
            quitting = true;
            Close();
        });
        tray = new NotifyIcon { Icon = appIcon ?? SystemIcons.Application, Text = "Posture Coach", ContextMenuStrip = menu, Visible = true };
        tray.DoubleClick += (_, _) => RestoreWindow();

        refresh.Tick += async (_, _) => await PollCameraAsync();
        refresh.Start();
        VisibleChanged += (_, _) => UpdatePreviewVisibility();
        Resize += (_, _) => UpdatePreviewVisibility();
        FormClosing += OnFormClosing;
        RenderState();
    }

    private static Label TextAt(string text, int x, int y, int width, int height, float size,
                                FontStyle style = FontStyle.Regular, Color? color = null) =>
        new()
        {
            Text = text, Bounds = new Rectangle(x, y, width, height), UseMnemonic = false,
            Font = new Font("Segoe UI", size, style), ForeColor = color ?? Palette.Foreground
        };

    private Panel Card(int x, int y, int width, int height)
    {
        var panel = new Panel
        {
            Bounds = new Rectangle(x, y, width, height),
            BackColor = Palette.Surface, BorderStyle = BorderStyle.FixedSingle
        };
        Controls.Add(panel);
        return panel;
    }

    private static Button ActionButton(string title, int x, int y, bool primary = false)
    {
        var button = new Button
        {
            Text = title, Bounds = new Rectangle(x, y, 283, 36), UseVisualStyleBackColor = false,
            FlatStyle = FlatStyle.Flat, BackColor = primary ? Palette.Mint : Palette.Recessed,
            ForeColor = primary ? Palette.Canvas : Palette.Foreground,
            Font = new Font("Segoe UI Semibold", 10)
        };
        button.FlatAppearance.BorderColor = primary ? Palette.Mint : Palette.Border;
        return button;
    }

    private void RestoreWindow()
    {
        Show();
        WindowState = FormWindowState.Normal;
        Activate();
    }

    private void UpdatePreviewVisibility()
    {
        bool show = Visible && WindowState != FormWindowState.Minimized;
        if (camera is { } running)
            running.PreviewEnabled = show;
        if (!show)
            SetPreview(null);
    }

    private async Task ToggleCameraAsync()
    {
        if (stopping || quitting)
            return;
        if (camera is not null)
        {
            await StopCameraAsync();
            return;
        }

        cameraError = null;
        camera = new CameraSession();
        UpdatePreviewVisibility();
        RenderState();
    }

    private async Task StopCameraAsync()
    {
        if (camera is not { } running)
            return;
        camera = null;
        stopping = true;
        tracker.ResetTracking();
        SetPreview(null);
        reminder.Dismiss();
        RenderState();
        try
        {
            await running.StopAsync();
        }
        finally
        {
            stopping = false;
            if (!quitting)
                RenderState();
        }
    }

    private async Task PollCameraAsync()
    {
        if (camera is not { } running)
            return;
        if (running.Error is { } error)
        {
            cameraError = error;
            await StopCameraAsync();
            return;
        }

        if (running.TakePreview() is { } frame)
        {
            if (Visible && WindowState != FormWindowState.Minimized)
                SetPreview(frame);
            else
                frame.Dispose();
        }

        if (running.TakeSample() is { } current)
        {
            PostureState previous = tracker.State;
            bool remind = tracker.Update(current.Pose, current.Time, preferences.Sensitivity);
            if (previous == PostureState.Slouching && tracker.State != PostureState.Slouching)
                reminder.Dismiss();
            if (remind)
                reminder.ShowReminder(preferences.Sound);
        }
        RenderState();
    }

    private void SetPreview(Bitmap? image)
    {
        var previous = preview.Image;
        preview.Image = image;
        previous?.Dispose();
        if (image is not null)
            previewHint.Visible = false;
    }

    private void RenderState()
    {
        bool live = camera?.Live == true;
        string action = stopping ? "Stopping camera…" : camera is not null ? "Pause camera"
            : cameraError is not null ? "Retry camera" : tracker.HasCalibration ? "Resume camera" : "Start camera";

        cameraButton.Text = action;
        cameraButton.Enabled = !stopping;
        trayCamera.Text = action;
        trayCamera.Enabled = !stopping;
        calibrateButton.Text = tracker.HasCalibration ? "Recalibrate upright" : "Calibrate upright";
        calibrateButton.Enabled = live && tracker.State is not (PostureState.Framing or PostureState.Calibrating);
        privacyButton.Visible = cameraError is not null && !stopping;
        cameraBadge.Text = live ? "Live" : camera is null ? "Camera off" : "Starting";
        cameraBadge.ForeColor = live ? Palette.Mint : Palette.Muted;
        previewHint.Visible = preview.Image is null;
        previewHint.Text = camera is null ? "Preview is off" : "Waiting for video…";
        calibrationProgress.Visible = live && tracker.State == PostureState.Calibrating;
        if (calibrationProgress.Visible)
            calibrationProgress.Value = (int)(tracker.CalibrationProgress * 100);

        (string title, string description) = (cameraError, camera, live, tracker.State) switch
        {
            ({ } message, _, _, _) => ("Camera unavailable", message),
            (_, null, _, _) when stopping => ("Pausing monitoring", "The camera will be released shortly."),
            (_, null, _, _) when tracker.HasCalibration => ("Monitoring paused", "Resume when you're back at your desk."),
            (_, null, _, _) => ("Set your upright baseline", "Start the camera, then sit upright to calibrate."),
            (_, _, false, _) => ("Starting the camera", "The preview will appear once your camera is ready."),
            (_, _, _, PostureState.Framing) => ("Find your position", "Look toward the camera and keep your face in frame."),
            (_, _, _, PostureState.Ready) => ("Ready to calibrate", "Sit comfortably upright and select Calibrate upright."),
            (_, _, _, PostureState.Calibrating) => ("Hold that posture", "Stay comfortably upright for three seconds."),
            (_, _, _, PostureState.Slouching) => ("Time to straighten up", "Sit tall and relax your shoulders."),
            _ => ("Monitoring posture", "You'll get a reminder if you drift from your baseline for a few seconds.")
        };
        status.Text = title;
        status.ForeColor = tracker.State == PostureState.Slouching || cameraError is not null ? Palette.Amber : Palette.Mint;
        detail.Text = description;
        string trayText = "Posture Coach — " + title;
        if (tray.Text != trayText)
            tray.Text = trayText;
    }

    private void OnFormClosing(object? sender, FormClosingEventArgs args)
    {
        if (!quitting && args.CloseReason == CloseReason.UserClosing)
        {
            args.Cancel = true;
            Hide();
            return;
        }
        quitting = true;
        camera?.Cancel();
    }

    private void ShowNotices()
    {
        using var viewer = new Form { Text = "Third-party notices", ClientSize = new Size(620, 438), Icon = Icon, StartPosition = FormStartPosition.CenterScreen };
        var content = new RichTextBox { Dock = DockStyle.Fill, ReadOnly = true, BackColor = Palette.Canvas, ForeColor = Palette.Foreground };
        var assembly = typeof(MainWindow).Assembly;
        foreach (string name in assembly.GetManifestResourceNames().Where(name => name.EndsWith(".txt")).Order())
        {
            using var reader = new StreamReader(assembly.GetManifestResourceStream(name)!);
            content.AppendText(reader.ReadToEnd() + Environment.NewLine + Environment.NewLine);
        }
        content.SelectionStart = 0;
        viewer.Controls.Add(content);
        viewer.ShowDialog();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            refresh.Dispose();
            tray.Visible = false;
            tray.ContextMenuStrip?.Dispose();
            tray.Dispose();
            reminder.Dispose();
            preview.Image?.Dispose();
            appIcon?.Dispose();
        }
        base.Dispose(disposing);
    }
}

internal sealed class ReminderWindow : Form
{
    private readonly Timer expiration = new() { Interval = 7000 };

    public ReminderWindow()
    {
        Text = "Posture reminder";
        AccessibleRole = AccessibleRole.Alert;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        TopMost = true;
        ClientSize = new Size(338, 92);
        BackColor = Palette.Surface;
        ForeColor = Palette.Foreground;
        Controls.Add(new Label
        {
            Text = "↑", Bounds = new Rectangle(15, 21, 43, 48),
            TextAlign = ContentAlignment.MiddleCenter, ForeColor = Palette.Amber,
            Font = new Font("Segoe UI", 20, FontStyle.Bold)
        });
        Controls.Add(new Label
        {
            Text = "Time to straighten up", Bounds = new Rectangle(65, 21, 255, 24),
            Font = new Font("Segoe UI Semibold", 12)
        });
        Controls.Add(new Label
        {
            Text = "Sit tall and relax your shoulders.", Bounds = new Rectangle(65, 48, 255, 21),
            ForeColor = Palette.Muted, Font = new Font("Segoe UI", 9)
        });
        expiration.Tick += (_, _) => Dismiss();
    }

    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            const int NoActivate = 0x08000000;
            const int ToolWindow = 0x00000080;
            const int Transparent = 0x00000020;
            CreateParams parameters = base.CreateParams;
            parameters.ExStyle |= NoActivate | ToolWindow | Transparent;
            return parameters;
        }
    }

    public void ShowReminder(bool playSound)
    {
        Rectangle area = Screen.FromPoint(Cursor.Position).WorkingArea;
        Location = new Point(area.Right - Width - 18, area.Top + 14);
        Show();
        if (playSound)
            SystemSounds.Asterisk.Play();
        expiration.Stop();
        expiration.Start();
    }

    public void Dismiss()
    {
        expiration.Stop();
        Hide();
    }

    protected override void OnPaint(PaintEventArgs args)
    {
        base.OnPaint(args);
        using var border = new Pen(Palette.Amber);
        args.Graphics.DrawRectangle(border, 0, 0, Width - 1, Height - 1);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
            expiration.Dispose();
        base.Dispose(disposing);
    }
}
