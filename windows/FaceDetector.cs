using OpenCvSharp;
using Size = OpenCvSharp.Size;

namespace PostureCoach;

internal sealed class FaceDetector : IDisposable
{
    private const int InputExtent = 320;
    private readonly FaceDetectorYN detector;
    private readonly Mat scaled = new();
    private readonly Mat padded = new();
    private readonly Mat faces = new();

    public FaceDetector()
    {
        using Stream model = typeof(FaceDetector).Assembly.GetManifestResourceStream(
            "PostureCoach.Resources.face_detection_yunet_2023mar.onnx")
            ?? throw new InvalidOperationException("The embedded face model is missing.");
        DirectoryInfo temporary = Directory.CreateTempSubdirectory("PostureCoach-");
        try
        {
            string modelPath = Path.Combine(temporary.FullName, "face.onnx");
            using (var file = File.Create(modelPath))
                model.CopyTo(file);
            detector = FaceDetectorYN.Create(modelPath, "", new Size(InputExtent, InputExtent), 0.72f, 0.3f, 128);
        }
        finally
        {
            temporary.Delete(recursive: true);
        }
    }

    public PoseFeatures? Measure(Mat frame)
    {
        double resize = InputExtent / (double)Math.Max(frame.Width, frame.Height);
        var size = new Size((int)Math.Round(frame.Width * resize), (int)Math.Round(frame.Height * resize));
        Cv2.Resize(frame, scaled, size, interpolation: resize <= 1 ? InterpolationFlags.Area : InterpolationFlags.Linear);
        Cv2.CopyMakeBorder(scaled, padded, 0, InputExtent - size.Height, 0, InputExtent - size.Width,
                           BorderTypes.Constant, Scalar.Black);
        detector.Detect(padded, faces);
        if (faces.Empty())
            return null;

        int mainFace = -1;
        float widest = 0, secondWidest = 0;
        int count = faces.Rows;
        for (int row = 0; row < count; row++)
        {
            float width = faces.At<float>(row, 2);
            if (width < size.Height * 0.065)
                continue;
            if (width > widest)
            {
                secondWidest = widest;
                widest = width;
                mainFace = row;
            }
            else if (width > secondWidest)
            {
                secondWidest = width;
            }
        }

        if (mainFace < 0 || secondWidest > widest * 0.72)
            return null;

        double Read(int column) => faces.At<float>(mainFace, column);
        double height = Read(3);
        double centerY = Read(1) + height / 2;
        if (height <= 0 || centerY < 0 || centerY > size.Height)
            return null;

        // Estimate the direction of the head relative to its calibrated angle.
        double eyeCenterX = (Read(4) + Read(6)) / 2;
        double eyeCenterY = (Read(5) + Read(7)) / 2;
        double eyeX = Read(6) - Read(4);
        double eyeY = Read(7) - Read(5);
        double noseX = Read(8) - eyeCenterX;
        double noseY = Read(9) - eyeCenterY;
        double mouthX = (Read(10) + Read(12)) / 2 - eyeCenterX;
        double mouthY = (Read(11) + Read(13)) / 2 - eyeCenterY;
        double yaw = 1.6 * (noseX * eyeX + noseY * eyeY) / Math.Max(1, eyeX * eyeX + eyeY * eyeY);
        double pitch = 2 * (noseX * mouthX + noseY * mouthY) / Math.Max(1, mouthX * mouthX + mouthY * mouthY);
        return new PoseFeatures(1 - centerY / size.Height, widest / size.Height, pitch, yaw);
    }

    public void Dispose()
    {
        detector.Dispose();
        faces.Dispose();
        padded.Dispose();
        scaled.Dispose();
    }
}
