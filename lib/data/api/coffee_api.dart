import 'dart:convert';

import 'api_client.dart';

/// What `POST /v1/coffees` answered.
class SubmitResult {
  const SubmitResult({required this.created, required this.status, this.mergedInto});

  /// 201: taken now. Else it is a retry of one already taken.
  final bool created;

  /// `pending`, `approved`, `rejected`, `merged` or `deleted`.
  final String status;
  final String? mergedInto;
}

/// Sends coffees to the Coffee DB.
class CoffeeApi {
  const CoffeeApi(this.client);

  final ApiClient client;

  static const _statuses = {'pending', 'approved', 'rejected', 'merged', 'deleted'};

  /// [coffee] is the body of `catalog_submission.dart`; [front] a WebP photo.
  /// Throws an [ApiException].
  Future<SubmitResult> submit(
    Map<String, Object?> coffee, {
    List<int>? front,
    bool freshIdToken = false,
    bool Function()? cancelled,
  }) async {
    final response = await client.sendMultipart(
      'POST',
      '/v1/coffees',
      fields: {'coffee': jsonEncode(coffee)},
      files: {'front': ?front},
      freshIdToken: freshIdToken,
      cancelled: cancelled,
    );
    final status = response.body?['status'];
    final mergedInto = response.body?['mergedInto'];
    if (status is! String ||
        !_statuses.contains(status) ||
        (status == 'merged' && mergedInto is! String)) {
      throw const BadResponse();
    }
    return SubmitResult(
      created: response.status == 201,
      status: status,
      mergedInto: mergedInto is String ? mergedInto : null,
    );
  }
}
