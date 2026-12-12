import '../../domain/enums.dart';
import 'api_client.dart';

/// The coffee the Coffee DB has for a barcode.
class BarcodeMatch {
  const BarcodeMatch({required this.coffeeId, required this.status});

  final String coffeeId;

  /// Verified once the admin approved it.
  final CatalogStatus status;
}

/// `GET /v1/barcodes/{ean}`: whether the Coffee DB has a barcode, for coffees
/// that the copy on the phone does not have yet.
class BarcodeApi {
  const BarcodeApi(this._client);

  /// An id goes into routes and into the library: nothing else gets in.
  static final _id = RegExp(r'^[0-9A-Za-z_-]{1,64}$');

  final ApiClient _client;

  /// Null when no coffee has [ean], which must be a catalog barcode (see
  /// `isCatalogBarcode`). Throws an [ApiException].
  Future<BarcodeMatch?> find(String ean) async {
    final body = (await _client.send('GET', '/v1/barcodes/${Uri.encodeComponent(ean)}')).body;
    final exists = body?['exists'];
    if (exists == false) return null;
    final id = body?['coffeeId'];
    final status = body?['status'];
    if (exists != true || id is! String || !_id.hasMatch(id) || status is! String) {
      throw const BadResponse();
    }
    return BarcodeMatch(
      coffeeId: id,
      status: status == 'approved' ? CatalogStatus.verified : CatalogStatus.unverified,
    );
  }
}
