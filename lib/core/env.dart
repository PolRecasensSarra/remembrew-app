/// Which backend this build talks to, taken from the Android flavor
/// (`--flavor dev|prod`). Builds without a flavor (tests, the Windows
/// preview) have no backend: no Firebase, no account.
enum AppEnv {
  dev(
    apiBase: 'https://coffee-db-api-dev.remembrew.workers.dev',
    contentBase: 'https://coffee-db-content-dev.remembrew.workers.dev',
  ),
  prod(
    apiBase: 'https://coffee-db-api-prod.remembrew.workers.dev',
    contentBase: 'https://coffee-db-content-prod.remembrew.workers.dev',
  ),
  none(apiBase: '', contentBase: '');

  const AppEnv({required this.apiBase, required this.contentBase});

  /// The environment of [flavor] (`appFlavor`); [none] for anything else.
  factory AppEnv.fromFlavor(String? flavor) => switch (flavor) {
        'dev' => AppEnv.dev,
        'prod' => AppEnv.prod,
        _ => AppEnv.none,
      };

  /// Base URL of the API (`/v1/*`).
  final String apiBase;

  /// Base URL of the public catalog files (`/data/*`).
  final String contentBase;

  bool get hasBackend => this != AppEnv.none;
}
