class ApiConfig {
  static const String defaultLiveApiUrl =
      'https://dnp82746i3.execute-api.ap-south-1.amazonaws.com/Prod';
  static const String buildApiUrl =
      String.fromEnvironment('API_URL', defaultValue: defaultLiveApiUrl);

  bool useDemoMode;
  String apiBaseUrl;

  ApiConfig({
    String? initialApiUrl,
    bool? forceDemoMode,
  })  : apiBaseUrl = (initialApiUrl ?? buildApiUrl).trim(),
        useDemoMode = forceDemoMode ?? (initialApiUrl ?? buildApiUrl).trim().isEmpty;

  String get normalizedBaseUrl {
    final trimmed = apiBaseUrl.trim();
    if (trimmed.endsWith('/')) return trimmed.substring(0, trimmed.length - 1);
    return trimmed;
  }

  String get modeLabel => useDemoMode ? 'DEMO MODE (Local)' : 'LIVE AWS API';
}
