import 'package:mongo_dart/mongo_dart.dart';

class MongoCodec {
  const MongoCodec._();

  static Object toMongoId(String id) {
    final parsed = ObjectId.tryParse(id);
    return parsed ?? id;
  }

  static String fromMongoId(Object? value) {
    if (value is ObjectId) {
      return value.oid;
    }
    if (value is String) {
      return value;
    }
    return value.toString();
  }

  static DateTime toDateTime(Object? value) {
    if (value is DateTime) {
      return value.toUtc();
    }
    if (value is String) {
      return DateTime.parse(value).toUtc();
    }
    throw FormatException('Unsupported DateTime value: $value');
  }

  static DateTime? toNullableDateTime(Object? value) {
    if (value == null) {
      return null;
    }
    return toDateTime(value);
  }

  static Map<String, dynamic>? toNullableStringMap(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map((key, entryValue) => MapEntry(key.toString(), entryValue));
    }
    return null;
  }

  static Map<String, dynamic> toStringMap(Object? value) {
    return toNullableStringMap(value) ?? <String, dynamic>{};
  }
}
