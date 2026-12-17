using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

internal static class ConcordLauncher
{
    private const string WindowTitle = "Harness Bridge";
    private const int Restore = 9;
    private const uint NoZOrder = 0x0004;
    private const uint ShowWindow = 0x0040;

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindow(string className, string title);

    [DllImport("user32.dll")]
    private static extern bool ShowWindowAsync(IntPtr window, int command);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);

    [DllImport("user32.dll")]
    private static extern IntPtr GetLastActivePopup(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool IsZoomed(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr window, out WindowRect bounds);

    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr window, IntPtr insertAfter,
        int x, int y, int width, int height, uint flags);

    [StructLayout(LayoutKind.Sequential)]
    private struct WindowRect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [STAThread]
    private static void Main()
    {
        try
        {
            using (var launchLock = new Mutex(false, @"Local\ConcordLocal.Launch"))
            {
                if (!WaitForLaunchLock(launchLock))
                    return;

                try
                {
                    var window = FindWindow(null, WindowTitle);
                    if (window == IntPtr.Zero)
                        window = LaunchConcord();

                    MoveToPrimaryScreen(window);
                    var active = GetLastActivePopup(window);
                    if (active != IntPtr.Zero && active != window && IsWindowVisible(active))
                    {
                        MoveToPrimaryScreen(active);
                        window = active;
                    }
                    SetForegroundWindow(window);
                }
                finally
                {
                    launchLock.ReleaseMutex();
                }
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, WindowTitle, MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private static bool WaitForLaunchLock(Mutex launchLock)
    {
        try { return launchLock.WaitOne(TimeSpan.FromSeconds(20)); }
        catch (AbandonedMutexException) { return true; }
    }

    private static IntPtr LaunchConcord()
    {
        var folder = AppDomain.CurrentDomain.BaseDirectory;
        var script = Path.Combine(folder, "Sala Concord.ps1");
        if (!File.Exists(script))
            throw new FileNotFoundException("Mantenha o executável na pasta que contém o arquivo Sala Concord.ps1.");

        var start = new ProcessStartInfo
        {
            FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            Arguments = "-NoProfile -STA -ExecutionPolicy RemoteSigned -WindowStyle Hidden -File \"" + script + "\"",
            WorkingDirectory = folder,
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };
        var bundledNode = Path.GetFullPath(Path.Combine(folder, "..", "runtime"));
        if (File.Exists(Path.Combine(bundledNode, "node.exe")))
            start.EnvironmentVariables["PATH"] = bundledNode + Path.PathSeparator + start.EnvironmentVariables["PATH"];

        using (var app = Process.Start(start))
        {
            var elapsed = Stopwatch.StartNew();
            while (elapsed.Elapsed < TimeSpan.FromSeconds(18))
            {
                app.Refresh();
                if (app.HasExited)
                    throw new InvalidOperationException("O Harness Bridge fechou antes de abrir a janela (código " + app.ExitCode + ").");

                var window = FindWindow(null, WindowTitle);
                if (window != IntPtr.Zero && IsWindowVisible(window))
                    return window;

                Thread.Sleep(100);
            }
        }
        throw new TimeoutException("O Harness Bridge demorou para abrir. Aguarde alguns segundos ou tente novamente.");
    }

    private static void MoveToPrimaryScreen(IntPtr window)
    {
        if (IsIconic(window))
            ShowWindowAsync(window, Restore);
        if (Screen.FromHandle(window).Primary)
            return;

        if (IsZoomed(window))
            ShowWindowAsync(window, Restore);
        WindowRect bounds;
        if (!GetWindowRect(window, out bounds))
            return;

        var target = Screen.PrimaryScreen.WorkingArea;
        int width = Math.Min(bounds.Right - bounds.Left, target.Width);
        int height = Math.Min(bounds.Bottom - bounds.Top, target.Height);
        int x = target.Left + (target.Width - width) / 2;
        int y = target.Top + (target.Height - height) / 2;
        SetWindowPos(window, IntPtr.Zero, x, y, width, height, NoZOrder | ShowWindow);
    }
}
