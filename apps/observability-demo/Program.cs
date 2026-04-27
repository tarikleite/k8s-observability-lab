using System.Diagnostics;
using System.Diagnostics.Metrics;
using OpenTelemetry.Metrics;
using OpenTelemetry.Resources;
using OpenTelemetry.Trace;

var builder = WebApplication.CreateBuilder(args);

const string serviceName = "demo-dotnet";
var serviceVersion = typeof(Program).Assembly.GetName().Version?.ToString() ?? "0.1.0";
var otlpEndpoint = builder.Configuration["OTEL_EXPORTER_OTLP_ENDPOINT"]
    ?? "http://tempo.observability.svc.cluster.local:4317";

builder.Logging.Configure(options =>
{
    options.ActivityTrackingOptions =
        ActivityTrackingOptions.TraceId |
        ActivityTrackingOptions.SpanId |
        ActivityTrackingOptions.ParentId;
});

builder.Services.AddHttpClient("demo");
builder.Services.AddHostedService<FakeTelemetryWorker>();

builder.Services.AddOpenTelemetry()
    .ConfigureResource(resource => resource
        .AddService(serviceName: serviceName, serviceVersion: serviceVersion)
        .AddAttributes(new Dictionary<string, object>
        {
            ["deployment.environment"] = builder.Environment.EnvironmentName
        }))
    .WithTracing(tracing => tracing
        .AddSource(DemoTelemetry.ActivitySourceName)
        .AddAspNetCoreInstrumentation()
        .AddHttpClientInstrumentation()
        .AddOtlpExporter(options =>
        {
            options.Endpoint = new Uri(otlpEndpoint);
        }))
    .WithMetrics(metrics => metrics
        .AddMeter(DemoTelemetry.MeterName)
        .AddAspNetCoreInstrumentation()
        .AddHttpClientInstrumentation()
        .AddRuntimeInstrumentation()
        .AddPrometheusExporter());

var app = builder.Build();

app.UseOpenTelemetryPrometheusScrapingEndpoint("/metrics");

app.MapGet("/", () => Results.Ok(new
{
    service = serviceName,
    message = "Observability demo is running",
    endpoints = new[] { "/work", "/error", "/healthz", "/metrics" }
}));

app.MapGet("/healthz", () => Results.Ok(new { status = "ok" }));

app.MapGet("/work", async (ILogger<Program> logger, IHttpClientFactory httpClientFactory) =>
{
    using var activity = DemoTelemetry.ActivitySource.StartActivity("manual.work.request");
    var duration = Random.Shared.Next(20, 500);
    var outcome = Random.Shared.NextDouble() < 0.9 ? "success" : "slow";

    activity?.SetTag("demo.outcome", outcome);
    activity?.SetTag("demo.duration_ms", duration);

    await Task.Delay(duration);

    DemoTelemetry.Requests.Add(1, new KeyValuePair<string, object?>("route", "/work"));
    DemoTelemetry.WorkDuration.Record(duration, new KeyValuePair<string, object?>("outcome", outcome));

    logger.LogInformation("Processed fake work with outcome {Outcome} in {DurationMs} ms", outcome, duration);

    return Results.Ok(new
    {
        outcome,
        durationMs = duration,
        traceId = Activity.Current?.TraceId.ToString()
    });
});

app.MapGet("/error", (ILogger<Program> logger) =>
{
    using var activity = DemoTelemetry.ActivitySource.StartActivity("manual.error.request");
    activity?.SetStatus(ActivityStatusCode.Error, "Synthetic error");

    DemoTelemetry.Errors.Add(1, new KeyValuePair<string, object?>("route", "/error"));
    logger.LogError("Synthetic error generated for observability validation");

    return Results.Problem("Synthetic error generated for observability validation", statusCode: 500);
});

app.MapGet("/cpu", (ILogger<Program> logger) =>
{
    using var activity = DemoTelemetry.ActivitySource.StartActivity("manual.cpu.request");
    var duration = Random.Shared.Next(300, 1200);
    var result = DemoTelemetry.CpuBurn(duration);

    activity?.SetTag("demo.cpu_duration_ms", duration);
    activity?.SetTag("demo.cpu_result", result);

    DemoTelemetry.Requests.Add(1, new KeyValuePair<string, object?>("route", "/cpu"));
    DemoTelemetry.WorkDuration.Record(duration, new KeyValuePair<string, object?>("outcome", "cpu"));

    logger.LogInformation("Synthetic CPU work completed in {DurationMs} ms with result {Result}", duration, result);

    return Results.Ok(new
    {
        outcome = "cpu",
        durationMs = duration,
        result,
        traceId = Activity.Current?.TraceId.ToString()
    });
});

app.Run();

internal static class DemoTelemetry
{
    public const string ActivitySourceName = "ObservabilityDemo.ActivitySource";
    public const string MeterName = "ObservabilityDemo.Meter";

    public static readonly ActivitySource ActivitySource = new(ActivitySourceName);
    public static readonly Meter Meter = new(MeterName);
    public static readonly Counter<long> Requests = Meter.CreateCounter<long>("demo_requests_total");
    public static readonly Counter<long> Errors = Meter.CreateCounter<long>("demo_errors_total");
    public static readonly Histogram<double> WorkDuration = Meter.CreateHistogram<double>("demo_work_duration_ms");
    public static readonly ObservableGauge<int> QueueDepth = Meter.CreateObservableGauge(
        "demo_queue_depth",
        () => Random.Shared.Next(0, 100));

    public static double CpuBurn(int durationMs)
    {
        var sw = Stopwatch.StartNew();
        double value = 0;
        var i = 1;

        while (sw.ElapsedMilliseconds < durationMs)
        {
            value += Math.Sqrt(i) * Math.Sin(i);
            i = i == 100_000 ? 1 : i + 1;
        }

        return Math.Round(value, 4);
    }
}

internal sealed class FakeTelemetryWorker : BackgroundService
{
    private readonly ILogger<FakeTelemetryWorker> _logger;
    private readonly IHttpClientFactory _httpClientFactory;

    public FakeTelemetryWorker(ILogger<FakeTelemetryWorker> logger, IHttpClientFactory httpClientFactory)
    {
        _logger = logger;
        _httpClientFactory = httpClientFactory;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            using var activity = DemoTelemetry.ActivitySource.StartActivity("background.fake-load");
            var duration = Random.Shared.Next(50, 900);
            var isError = Random.Shared.NextDouble() < 0.08;

            activity?.SetTag("demo.synthetic", true);
            activity?.SetTag("demo.duration_ms", duration);

            await Task.Delay(duration, stoppingToken);

            DemoTelemetry.Requests.Add(1, new KeyValuePair<string, object?>("route", "background"));
            DemoTelemetry.WorkDuration.Record(duration, new KeyValuePair<string, object?>("outcome", isError ? "error" : "success"));

            if (isError)
            {
                DemoTelemetry.Errors.Add(1, new KeyValuePair<string, object?>("route", "background"));
                activity?.SetStatus(ActivityStatusCode.Error, "Synthetic background failure");
                _logger.LogWarning("Synthetic background failure after {DurationMs} ms", duration);
            }
            else
            {
                _logger.LogInformation("Synthetic background work completed in {DurationMs} ms", duration);
            }

            if (Random.Shared.NextDouble() < 0.2)
            {
                try
                {
                    var client = _httpClientFactory.CreateClient("demo");
                    using var response = await client.GetAsync("https://example.com", stoppingToken);
                    _logger.LogInformation("Synthetic outbound call returned {StatusCode}", (int)response.StatusCode);
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "Synthetic outbound call failed");
                }
            }

            if (Random.Shared.NextDouble() < 0.35)
            {
                var cpuDuration = Random.Shared.Next(250, 900);
                using var cpuActivity = DemoTelemetry.ActivitySource.StartActivity("background.cpu-load");
                var result = DemoTelemetry.CpuBurn(cpuDuration);

                cpuActivity?.SetTag("demo.cpu_duration_ms", cpuDuration);
                DemoTelemetry.Requests.Add(1, new KeyValuePair<string, object?>("route", "background-cpu"));
                DemoTelemetry.WorkDuration.Record(cpuDuration, new KeyValuePair<string, object?>("outcome", "cpu"));
                _logger.LogInformation("Synthetic CPU background work completed in {DurationMs} ms with result {Result}", cpuDuration, result);
            }

            await Task.Delay(TimeSpan.FromSeconds(2), stoppingToken);
        }
    }
}
