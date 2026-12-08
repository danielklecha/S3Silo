using System;
using System.IO;
using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using OpenTelemetry.Metrics;
using OpenTelemetry.Trace;
using SharpS3;
using SharpS3.Dispatch;
using SharpS3.Storage;
using SharpS3.Extensions;
using SharpS3.Storage.MemoryStorage;
using SharpS3.Storage.FileStorage;

var builder = WebApplication.CreateBuilder(args);

var credentialsFile = builder.Configuration["S3Silo:CredentialsFile"];
if (!string.IsNullOrWhiteSpace(credentialsFile))
{
    builder.Configuration.AddJsonFile(credentialsFile, optional: false, reloadOnChange: true);
    builder.Configuration.AddEnvironmentVariables();
    builder.Configuration.AddCommandLine(args);
}

// Read SharpS3 configuration
var settings = new SharpS3Settings();
builder.Configuration.GetSection("SharpS3").Bind(settings);

if (settings.Credentials.Count == 0)
{
    throw new InvalidOperationException("Configure at least one credential in SharpS3:Credentials before starting S3Silo.");
}

builder.Services.AddSingleton(settings);
builder.Services.AddOpenTelemetry()
    .WithTracing(tracing => tracing
        .AddSource(settings.Telemetry.ActivitySourceName)
        .SetSampler(new AlwaysOnSampler())
        .AddConsoleExporter())
    .WithMetrics(metrics => metrics
        .AddMeter(settings.Telemetry.MeterName)
        .AddConsoleExporter());

// Configure Storage Backend: FileSystem (default) or InMemory
string backendType = builder.Configuration.GetValue<string>("SharpS3:StorageBackend") ?? "FileSystem";
if (string.Equals(backendType, "InMemory", StringComparison.OrdinalIgnoreCase))
{
    builder.Services.AddSingleton<IS3StorageBackend, InMemoryStorageBackend>();
}
else
{
    string rootDir = builder.Configuration.GetValue<string>("SharpS3:FileSystem:RootDirectory") 
        ?? Path.Combine(AppContext.BaseDirectory, ".s3data");
    string uploadDir = builder.Configuration.GetValue<string>("SharpS3:FileSystem:UploadDirectory")
        ?? Path.Combine(AppContext.BaseDirectory, ".s3upload");
    builder.Services.AddSingleton<IS3StorageBackend>(_ => new FileSystemStorageBackend(rootDir, uploadDir));
}

builder.Services.AddSingleton<ISharpS3Server, SharpS3.SharpS3Server>();
builder.Services.AddSingleton<S3RequestDispatcher>();

// Enable Windows Service / systemd daemon hosting
builder.Host.UseWindowsService();

var app = builder.Build();

var logger = app.Services.GetRequiredService<ILoggerFactory>().CreateLogger("SharpS3");
settings.Logger = message => logger.LogInformation("{Message}", message);

// Map Amazon S3 REST API catch-all endpoint directly in Kestrel
app.MapSharpS3("{**path}");

app.Run();
