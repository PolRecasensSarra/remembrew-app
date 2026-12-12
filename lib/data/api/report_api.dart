import '../../domain/report_reason.dart';
import 'api_client.dart';

/// `/v1/reports`: reports of coffees of the Coffee DB.
class ReportApi {
  const ReportApi(this._client);

  final ApiClient _client;

  /// Reports the coffee [coffeeId]. A blank [text] is not sent. Throws an
  /// [ApiException]: [ApiDuplicate] when already reported, [ApiForbidden] for
  /// an unverified email or a banned account, [ApiNotFound] when the coffee is
  /// no longer there.
  Future<void> send({
    required String coffeeId,
    required ReportReason reason,
    String? text,
  }) async {
    final details = text?.trim() ?? '';
    await _client.send(
      'POST',
      '/v1/reports',
      body: {
        'coffeeId': coffeeId,
        'reason': reason.name,
        if (details.isNotEmpty) 'text': details,
      },
    );
  }
}
