FROM mcr.microsoft.com/dotnet/sdk:8.0 AS build
WORKDIR /src

COPY ObservabilityDemo.csproj ./
RUN dotnet restore

COPY . ./
RUN dotnet publish -c Release -o /app/publish --no-restore

FROM pyroscope/pyroscope-dotnet:0.14.2-glibc AS pyroscope-dotnet

FROM mcr.microsoft.com/dotnet/aspnet:8.0
WORKDIR /app

ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080

RUN mkdir -p /dotnet /var/log/pyroscope
COPY --from=pyroscope-dotnet /Pyroscope.Profiler.Native.so /dotnet/Pyroscope.Profiler.Native.so
COPY --from=pyroscope-dotnet /Pyroscope.Linux.ApiWrapper.x64.so /dotnet/Pyroscope.Linux.ApiWrapper.x64.so
COPY --from=build /app/publish ./
ENTRYPOINT ["dotnet", "ObservabilityDemo.dll"]
