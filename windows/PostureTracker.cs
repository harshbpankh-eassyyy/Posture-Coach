namespace PostureCoach;

internal enum Sensitivity { Low, Balanced, High }
internal enum PostureState { Framing, Ready, Calibrating, Upright, Slouching }

internal readonly record struct PoseFeatures(double FaceHeight, double FaceWidth, double Pitch, double Yaw)
{
    public double DeviationFrom(PoseFeatures baseline)
    {
        double lowered = Math.Max(0, (baseline.FaceHeight - FaceHeight) / baseline.FaceWidth) / 0.26;
        if (Math.Abs(Yaw - baseline.Yaw) > 0.52)
            return lowered * 0.55;

        double leanedIn = Math.Max(0, FaceWidth / baseline.FaceWidth - 1) / 0.14;
        double tilt = Math.Clamp((Pitch - baseline.Pitch) / 0.30, 0, 1);
        double mainCue = Math.Max(lowered, leanedIn);
        return mainCue + Math.Min(0.35, 0.5 * Math.Min(lowered, leanedIn))
            + 0.20 * tilt * Math.Min(1, mainCue);
    }

    public static PoseFeatures Median(IReadOnlyList<PoseFeatures> samples)
    {
        double MedianOf(Func<PoseFeatures, double> select) =>
            samples.Select(select).Order().ElementAt(samples.Count / 2);
        return new(MedianOf(p => p.FaceHeight), MedianOf(p => p.FaceWidth),
                   MedianOf(p => p.Pitch), MedianOf(p => p.Yaw));
    }
}

internal sealed class PostureTracker
{
    private PoseFeatures? baseline;
    private List<PoseFeatures>? calibration;
    private double? calibrationStart;
    private double? lastPose;
    private bool previousFrameHadPose;
    private double? deviation;
    private double slouchDuration;
    private double recoveryDuration;
    private double? lastReminder;

    public PostureState State { get; private set; } = PostureState.Framing;
    public bool HasCalibration => baseline.HasValue;
    public double CalibrationProgress { get; private set; }

    public void Calibrate()
    {
        baseline = null;
        calibration = [];
        calibrationStart = null;
        CalibrationProgress = 0;
        ClearDetection();
        State = PostureState.Calibrating;
    }

    public void ResetTracking()
    {
        calibration = null;
        calibrationStart = null;
        lastPose = null;
        previousFrameHadPose = false;
        ClearDetection();
        State = PostureState.Framing;
    }

    public bool Update(PoseFeatures? features, double now, Sensitivity sensitivity)
    {
        if (lastPose is double previous && now - previous > 1.15)
        {
            lastPose = null;
            previousFrameHadPose = false;
            calibration?.Clear();
            calibrationStart = null;
            ClearDetection();
            State = PostureState.Framing;
        }

        double interval = lastPose is double prior ? Math.Clamp(now - prior, 0, 0.30) : 0;
        double observedTime = previousFrameHadPose ? interval : 0;
        previousFrameHadPose = features.HasValue;
        if (features is not PoseFeatures pose)
            return false;
        lastPose = now;

        if (calibration is { } samples)
        {
            calibrationStart ??= now;
            samples.Add(pose);
            double elapsed = now - calibrationStart.Value;
            if (elapsed >= 3 && samples.Count >= 8)
            {
                baseline = PoseFeatures.Median(samples);
                calibration = null;
                calibrationStart = null;
                State = PostureState.Upright;
            }
            else
            {
                CalibrationProgress = Math.Min(elapsed / 3, 0.99);
                State = PostureState.Calibrating;
            }
            return false;
        }

        if (baseline is not PoseFeatures upright)
        {
            State = PostureState.Ready;
            return false;
        }

        double reading = Math.Min(2.5, pose.DeviationFrom(upright));
        double weight = 1 - Math.Exp(-interval / 0.28);
        double filtered = deviation is double score ? score + weight * (reading - score) : reading;
        deviation = filtered;
        double threshold = sensitivity switch { Sensitivity.Low => 1.30, Sensitivity.High => 0.75, _ => 1 };

        if (State == PostureState.Slouching)
        {
            if (filtered < threshold * 0.68)
            {
                recoveryDuration += observedTime;
                if (recoveryDuration >= 0.85)
                {
                    ClearDetection();
                    State = PostureState.Upright;
                }
            }
            else
            {
                recoveryDuration = 0;
                if (lastReminder is double reminder && now - reminder >= 45)
                {
                    lastReminder = now;
                    return true;
                }
            }
            return false;
        }

        State = PostureState.Upright;
        if (filtered < threshold)
        {
            double decay = filtered < threshold * 0.72 ? 2 : 0.5;
            slouchDuration = Math.Max(0, slouchDuration - observedTime * decay);
            return false;
        }

        slouchDuration += observedTime;
        if (slouchDuration < 2.2)
            return false;

        State = PostureState.Slouching;
        lastReminder = now;
        return true;
    }

    private void ClearDetection()
    {
        deviation = null;
        slouchDuration = 0;
        recoveryDuration = 0;
        lastReminder = null;
    }
}
