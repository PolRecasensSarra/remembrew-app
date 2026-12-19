import 'dart:typed_data';

import '../api/api_client.dart';

/// The user's own coffee photos in the cloud (`/v1/library/photos/<coffee uuid>`).
class LibraryPhotoApi {
  const LibraryPhotoApi(this.client);

  final ApiClient client;
  static final _id = RegExp(r'^[0-9a-f]{64}$');

  /// Stores [webp] as the photo of [coffee]; returns its photo id.
  Future<String> upload(String coffee, Uint8List webp) async {
    final response = await client.sendBytes(
      'PUT',
      '/v1/library/photos/$coffee',
      webp,
      contentType: 'image/webp',
    );
    final id = response.body?['photoId'];
    if (id is! String || !_id.hasMatch(id)) throw const BadResponse();
    return id;
  }

  /// The photo of [coffee] and its id, or null when the cloud has none.
  Future<(String, Uint8List)?> download(String coffee) async {
    final ApiResponse response;
    try {
      response = await client.getBytes('/v1/library/photos/$coffee');
    } on ApiNotFound {
      return null;
    }
    final id = response.headers['x-photo-id'];
    final bytes = response.bytes;
    if (id == null || !_id.hasMatch(id) || bytes == null || bytes.isEmpty) {
      throw const BadResponse();
    }
    return (id, bytes);
  }

  /// Removes the photo of [coffee]; one that is not there is fine.
  Future<void> delete(String coffee) async {
    try {
      await client.send('DELETE', '/v1/library/photos/$coffee');
    } on ApiNotFound {
      return;
    }
  }
}
