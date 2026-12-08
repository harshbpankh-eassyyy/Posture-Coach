using System.Diagnostics;
using System.Drawing.Imaging;
using OpenCvSharp;

namespace PostureCoach;

internal sealed class CameraSession
{
    internal sealed record Sample(PoseFeatures? Pose, double Time);

    private readonly CancellationTokenSource cancellation = new();
    private readonly Task worker;
    private Bitmap? preview;
    private Sample? sample;
    private volatile bool previewEnabled = true;
    private volatile string? error;
    private volatile bool live;

    public CameraSession()
    {
        worker = Task.Factory.StartNew(Capture, CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
    }

    public bool Live => live;
    public string? Error => error;
    public bool PreviewEnabled { set => previewEnabled = value; }

    public Bitmap? TakePreview() => Interlocked.Exchange(ref preview, null);
    public Sample? TakeSample() => Interlocked.Exchange(ref sample, null);

    public void Cancel() => cancellation.Cancel();

    public async Task StopAsync()
    {
        Cancel();
        await worker;
        TakePreview()?.Dispose();
        cancellation.Dispose();
    }

    private void Capture()
    {
        var clock = Stopwatch.StartNew();
        var token = cancellation.Token;
        try
        {
            using var frame = new Mat();
            using var mirrored = new Mat();
            using var converted = new Mat();
            using var capture = OpenCamera(frame, token);
            if (capture is null)
            {
                if (!token.IsCancellationRequested)
                    error = "The camera couldn't open. Check Windows camera permissions or close other apps using it.";
                return;
            }

            using var faceDetector = new FaceDetector();
            double lastRead = clock.Elapsed.TotalSeconds;
            double nextPreview = 0, nextPose = 0;
            live = true;
            while (!token.IsCancellationRequested)
            {
                double time = clock.Elapsed.TotalSeconds;
                Mat bgr = frame;
                if (frame.Type() != MatType.CV_8UC3)
                {
                    var conversion = frame.Type() switch
                    {
                        var gray when gray == MatType.CV_8UC1 => ColorConversionCodes.GRAY2BGR,
                        var bgra when bgra == MatType.CV_8UC4 => ColorConversionCodes.BGRA2BGR,
                        _ => throw new InvalidOperationException("Unsupported webcam pixel format.")
                    };
                    Cv2.CvtColor(frame, converted, conversion);
                    bgr = converted;
                }
                if (time >= nextPose)
                {
                    Interlocked.Exchange(ref sample, new Sample(faceDetector.Measure(bgr), time));
                    nextPose = time + 0.15;
                }
                if (time >= nextPreview && previewEnabled)
                {
                    Cv2.Flip(bgr, mirrored, FlipMode.Y);
                    Interlocked.Exchange(ref preview, MakeBitmap(mirrored))?.Dispose();
                    nextPreview = time + 0.06;
                }

                while (!capture.Read(frame) || frame.Empty())
                {
                    if (token.WaitHandle.WaitOne(35))
                        return;
                    if (clock.Elapsed.TotalSeconds - lastRead > 4)
                    {
                        error = "The camera stopped sending video. Try restarting it.";
                        return;
                    }
                }
                lastRead = clock.Elapsed.TotalSeconds;
            }
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            if (!token.IsCancellationRequested)
            {
                Exception cause = exception.GetBaseException();
                error = cause is DllNotFoundException or BadImageFormatException
                    ? "The camera components couldn't load. Use a supported 64-bit Windows installation."
                    : "Live posture detection couldn't start. Check camera access and try again.";
            }
        }
        finally
        {
            live = false;
        }
    }

    private static VideoCapture? OpenCamera(Mat initialFrame, CancellationToken token)
    {
        foreach (var api in new[] { VideoCaptureAPIs.DSHOW, VideoCaptureAPIs.MSMF })
        {
            if (token.IsCancellationRequested)
                break;

            var camera = new VideoCapture();
            try
            {
                if (camera.Open(0, api))
                {
                    camera.Set(VideoCaptureProperties.FrameWidth, 640);
                    camera.Set(VideoCaptureProperties.FrameHeight, 480);
                    for (int attempt = 0; attempt < 8 && !token.IsCancellationRequested; attempt++)
                    {
                        if (camera.Read(initialFrame) && !initialFrame.Empty())
                            return camera;
                        if (token.WaitHandle.WaitOne(60))
                            break;
                    }
                }
            }
            catch (OpenCVException)
            {
                // Another Windows capture backend may support this device.
            }
            catch
            {
                camera.Dispose();
                throw;
            }
            camera.Dispose();
        }
        return null;
    }

    private static unsafe Bitmap MakeBitmap(Mat image)
    {
        var bitmap = new Bitmap(image.Width, image.Height, PixelFormat.Format24bppRgb);
        var rectangle = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        BitmapData data = bitmap.LockBits(rectangle, ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
        try
        {
            int rowBytes = image.Width * 3;
            for (int row = 0; row < bitmap.Height; row++)
            {
                var destination = (byte*)data.Scan0 + row * data.Stride;
                Buffer.MemoryCopy((void*)image.Ptr(row), destination, Math.Abs(data.Stride), rowBytes);
            }
        }
        finally
        {
            bitmap.UnlockBits(data);
        }
        return bitmap;
    }
}
