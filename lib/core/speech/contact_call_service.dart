import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

/// A contact whose name matches the spoken name exactly.
class ContactMatch {
  final String name;
  final String phone;

  const ContactMatch({required this.name, required this.phone});
}

String _normalizeName(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// True only when the contact name equals the spoken name.
/// Case and extra spaces are ignored. Partial names do not match.
bool contactNameMatches(String contactName, String query) {
  final wanted = _normalizeName(query);
  if (wanted.isEmpty) return false;
  return _normalizeName(contactName) == wanted;
}

/// Finds contacts on the device and starts calls or SMS.
class ContactCallService {
  static const MethodChannel _channel =
      MethodChannel('com.visionmate.visionmate/contacts');

  /// Looks up contacts whose name matches [name] exactly.
  /// Returns an empty list when not found, denied, or on error.
  Future<List<ContactMatch>> findContactsByName(String name) async {
    try {
      if (_normalizeName(name).isEmpty) return const [];

      final status = await Permission.contacts.request();
      if (!status.isGranted) return const [];

      final raw = await _channel.invokeListMethod<dynamic>(
        'findContacts',
        {'name': name},
      );
      if (raw == null) return const [];

      final results = <ContactMatch>[];
      for (final item in raw) {
        if (item is Map) {
          final contactName = item['name']?.toString().trim() ?? '';
          final phone = item['number']?.toString().trim() ?? '';
          if (contactName.isNotEmpty &&
              phone.isNotEmpty &&
              contactNameMatches(contactName, name)) {
            results.add(ContactMatch(name: contactName, phone: phone));
          }
        }
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  /// Starts a phone call to [phone] directly (not only the dialer).
  /// Returns false when the permission is denied or the call fails.
  Future<bool> placeCall(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleanPhone.isEmpty) return false;

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final status = await Permission.phone.request();
        if (!status.isGranted) return false;
        final result = await _channel.invokeMethod<bool>(
          'placeCall',
          {'phone': cleanPhone},
        );
        return result ?? false;
      } catch (_) {
        return false;
      }
    }

    // Other platforms open the dialer.
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Sends an SMS with [message] to [phone] directly.
  /// Returns false when the permission is denied or sending fails.
  Future<bool> sendMessage(String phone, String message) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final body = message.trim();
    if (cleanPhone.isEmpty || body.isEmpty) return false;

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final status = await Permission.sms.request();
        if (!status.isGranted) return false;
        final result = await _channel.invokeMethod<bool>(
          'sendSms',
          {'phone': cleanPhone, 'message': body},
        );
        return result ?? false;
      } catch (_) {
        return false;
      }
    }

    return false;
  }

  /// Opens the SMS app with [phone] and [message] already filled in.
  /// The user only needs to tap send.
  Future<bool> openSmsApp(String phone, String message) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final body = message.trim();
    if (cleanPhone.isEmpty) return false;

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final result = await _channel.invokeMethod<bool>(
          'openSmsApp',
          {'phone': cleanPhone, 'message': body},
        );
        return result ?? false;
      } catch (_) {
        return false;
      }
    }

    final uri = Uri(
      scheme: 'sms',
      path: cleanPhone,
      queryParameters: body.isEmpty ? null : {'body': body},
    );
    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
