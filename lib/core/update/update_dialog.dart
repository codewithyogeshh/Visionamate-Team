import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme/app_colors.dart';
import '../widgets/accessible_confirmation_dialog.dart';
import 'in_app_update_service.dart';

/// Shows the update popup with release notes. When the user accepts, the
/// correct APK for this phone is downloaded and the install screen opens.
Future<void> showUpdatePrompt({
  required BuildContext context,
  required WidgetRef ref,
  required UpdateInfo update,
}) async {
  final lang = ref.read(preferencesServiceProvider).language;
  final isMr = lang.startsWith('mr');
  final isHi = lang.startsWith('hi');
  final voice = ref.read(unifiedVoiceControllerProvider);
  final updateService = ref.read(inAppUpdateServiceProvider);

  final title = isMr
      ? 'नवीन अपडेट उपलब्ध'
      : (isHi ? 'नया अपडेट उपलब्ध है' : 'Update Available');
  final message = isMr
      ? 'VisionMate ची नवीन आवृत्ती ${update.version} उपलब्ध आहे. अपडेट करण्यासाठी अपडेट दाबा.'
      : (isHi
          ? 'VisionMate का नया वर्शन ${update.version} उपलब्ध है। अपडेट करने के लिए अपडेट दबाइए।'
          : 'A new version ${update.version} of VisionMate is available. Tap Update to download and install it.');
  final confirmLabel = isMr
      ? 'अपडेट करा'
      : (isHi ? 'अपडेट करें' : 'Update');
  final cancelLabel = isMr ? 'नंतर' : (isHi ? 'बाद में' : 'Later');

  final notes = update.releaseNotes.trim();
  final notesHeading = isMr
      ? 'नवीन काय आहे:'
      : (isHi ? 'नया क्या है:' : "What's new:");
  final dialogMessage = notes.isEmpty ? message : '$message\n\n$notesHeading\n$notes';

  voice.speak('$title. $message');

  final shouldUpdate = await AccessibleConfirmationDialog.show(
    context,
    title: title,
    message: dialogMessage,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
  );

  if (shouldUpdate != true) {
    await updateService.dismissVersion(update.version);
    return;
  }

  if (!context.mounted) return;
  await _downloadAndInstall(
    context: context,
    ref: ref,
    update: update,
    isMr: isMr,
    isHi: isHi,
  );
}

Future<void> _downloadAndInstall({
  required BuildContext context,
  required WidgetRef ref,
  required UpdateInfo update,
  required bool isMr,
  required bool isHi,
}) async {
  final voice = ref.read(unifiedVoiceControllerProvider);
  final updateService = ref.read(inAppUpdateServiceProvider);

  final okLabel = isMr ? 'ठीक आहे' : (isHi ? 'ठीक है' : 'OK');
  final noInternetTitle = isMr
      ? 'इंटरनेट नाही'
      : (isHi ? 'इंटरनेट नहीं है' : 'No internet');
  final noInternetMessage = isMr
      ? 'इंटरनेट कनेक्शन नाही. इंटरनेट चालू करा आणि पुन्हा प्रयत्न करा.'
      : (isHi
          ? 'इंटरनेट कनेक्शन नहीं है। इंटरनेट चालू करें और फिर कोशिश करें।'
          : 'No internet connection. Turn on internet and try again.');
  final noSpaceTitle = isMr
      ? 'जागा कमी आहे'
      : (isHi ? 'जगह कम है' : 'Not enough space');
  final noSpaceMessage = isMr
      ? 'फोनमध्ये पुरेशी जागा नाही. थोडी जागा मोकळी करा आणि पुन्हा प्रयत्न करा.'
      : (isHi
          ? 'फोन में पर्याप्त जगह नहीं है। थोड़ी जगह खाली करें और फिर कोशिश करें।'
          : 'Not enough free space on the phone. Free some space and try again.');
  final checksumTitle = isMr
      ? 'फाइल तपासणी पूर्ण झाली नाही'
      : (isHi ? 'फ़ाइल जाँच पूरी नहीं हुई' : 'File check failed');
  final checksumMessage = isMr
      ? 'डाउनलोड केलेली फाइल तपासता आली नाही. ब्राउझरमध्ये डाउनलोड उघडत आहे.'
      : (isHi
          ? 'डाउनलोड की गई फ़ाइल की जाँच नहीं हो सकी। ब्राउज़र में डाउनलोड खुल रहा है।'
          : 'The downloaded file could not be verified. Opening the download in the browser.');

  // Check internet before starting the download.
  final online = await updateService.hasInternet();
  if (!context.mounted) return;
  if (!online) {
    voice.speak(noInternetMessage);
    await _showInfoDialog(
      context,
      title: noInternetTitle,
      message: noInternetMessage,
      okLabel: okLabel,
    );
    return;
  }

  // Check free space before starting the download.
  final enoughSpace = await updateService.hasEnoughSpace(update);
  if (!context.mounted) return;
  if (!enoughSpace) {
    voice.speak(noSpaceMessage);
    await _showInfoDialog(
      context,
      title: noSpaceTitle,
      message: noSpaceMessage,
      okLabel: okLabel,
    );
    return;
  }

  voice.speak(
    isMr
        ? 'डाउनलोड सुरू होत आहे. कृपया थोडी वाट पाहा.'
        : (isHi
            ? 'डाउनलोड शुरू हो रहा है। कृपया थोड़ी प्रतीक्षा करें।'
            : 'Download starting. Please wait.'),
  );

  final notifier = ValueNotifier<double?>(null);
  final cancelling = ValueNotifier<bool>(false);
  final cancelToken = UpdateCancelToken();
  final stopLabel = isMr ? 'थांबवा' : (isHi ? 'रोकें' : 'Cancel');
  final stoppingLabel = isMr
      ? 'थांबवत आहे...'
      : (isHi ? 'रोक रहे हैं...' : 'Stopping...');

  if (context.mounted) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isMr
              ? 'अपडेट डाउनलोड होत आहे'
              : (isHi ? 'अपडेट डाउनलोड हो रहा है' : 'Downloading update'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: ValueListenableBuilder<double?>(
          valueListenable: notifier,
          builder: (ctx, value, _) {
            final pct = value == null ? null : (value.clamp(0.0, 1.0) * 100).round();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(
                  value: pct == null ? null : value,
                  backgroundColor: Colors.white12,
                  color: AppColors.primaryCyan,
                ),
                const SizedBox(height: 12),
                Text(
                  pct == null
                      ? (isMr
                          ? 'कृपया थोडी वाट पाहा...'
                          : (isHi ? 'कृपया प्रतीक्षा करें...' : 'Please wait...'))
                      : '$pct%',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textPrimaryDark, fontSize: 16),
                ),
              ],
            );
          },
        ),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: cancelling,
            builder: (ctx, isCancelling, _) => TextButton(
              onPressed: isCancelling
                  ? null
                  : () {
                      cancelling.value = true;
                      cancelToken.cancel();
                    },
              child: Text(
                isCancelling ? stoppingLabel : stopLabel,
                style: const TextStyle(color: AppColors.primaryCyan),
              ),
            ),
          ),
        ],
      ),
    );
  }

  final result = await updateService.downloadAndInstall(
    update,
    onProgress: (value) => notifier.value = value,
    cancelToken: cancelToken,
  );

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }

  if (result == 'started') {
    voice.speak(
      isMr
          ? 'डाउनलोड पूर्ण झाला. इंस्टॉल स्क्रीन उघडली आहे. इंस्टॉल दाबा.'
          : (isHi
              ? 'डाउनलोड पूर्ण हुआ। इंस्टॉल स्क्रीन खुली है। इंस्टॉल दबाइए।'
              : 'Download complete. Install screen is open. Tap Install.'),
    );
    return;
  }

  if (result == 'cancelled') {
    voice.speak(
      isMr
          ? 'डाउनलोड थांबवले.'
          : (isHi ? 'डाउनलोड रोक दिया गया।' : 'Download stopped.'),
    );
    return;
  }

  if (result == 'no_internet') {
    voice.speak(noInternetMessage);
    if (context.mounted) {
      await _showInfoDialog(
        context,
        title: noInternetTitle,
        message: noInternetMessage,
        okLabel: okLabel,
      );
    }
    return;
  }

  if (result == 'no_space') {
    voice.speak(noSpaceMessage);
    if (context.mounted) {
      await _showInfoDialog(
        context,
        title: noSpaceTitle,
        message: noSpaceMessage,
        okLabel: okLabel,
      );
    }
    return;
  }

  if (result == 'checksum_failed' || result == 'checksum_missing') {
    voice.speak(
      isMr
          ? 'फाइल तपासणी पूर्ण झाली नाही. ब्राउझरमध्ये डाउनलोड उघडत आहे.'
          : (isHi
              ? 'फ़ाइल जांच पूरी नहीं हुई। ब्राउज़र में डाउनलोड खोल रहे हैं।'
              : 'File check did not pass. Opening download in browser.'),
    );
    if (context.mounted) {
      await _showInfoDialog(
        context,
        title: checksumTitle,
        message: checksumMessage,
        okLabel: okLabel,
      );
    }
    await updateService.openUrl(update.downloadUrl);
    return;
  }

  if (result == 'permission_required') {
    voice.speak(
      isMr
          ? 'इंस्टॉल परवानगी द्या. सेटिंग्ज उघडली आहे. परवानगी दिल्यावर पुन्हा अपडेट तपासा.'
          : (isHi
              ? 'इंस्टॉल अनुमति दें। सेटिंग्स खुल गई है। अनुमति देने के बाद फिर से अपडेट जांचें।'
              : 'Allow install permission in the settings screen that opened, then check for update again.'),
    );
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            isMr
                ? 'इंस्टॉल परवानगी द्या'
                : (isHi ? 'इंस्टॉल अनुमति दें' : 'Allow install permission'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: Text(
            isMr
                ? 'सेटिंग्जमध्ये VisionMate साठी "अज्ञात ॲप्स इंस्टॉल करा" परवानगी चालू करा. नंतर पुन्हा "आवृत्ती तपासा" दाबा.'
                : (isHi
                    ? 'सेटिंग्स में VisionMate के लिए "अज्ञात ऐप्स इंस्टॉल करें" अनुमति चालू करें। फिर "अपडेट जांचें" दबाइए।'
                    : 'Turn on "Install unknown apps" for VisionMate in settings. Then check for update again.'),
            style: const TextStyle(color: AppColors.textPrimaryDark),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                okLabel,
                style: const TextStyle(color: AppColors.primaryCyan),
              ),
            ),
          ],
        ),
      );
    }
    return;
  }

  // Fallback: open the download link in the browser.
  voice.speak(
    isMr
        ? 'सरळ इंस्टॉल झाले नाही. ब्राउझरमध्ये डाउनलोड उघडत आहे.'
        : (isHi
            ? 'सीधा इंस्टॉल नहीं हुआ। ब्राउज़र में डाउनलोड खोल रहे हैं।'
            : 'Direct install did not work. Opening download in browser.'),
  );
  await updateService.openUrl(update.downloadUrl);
}

Future<void> _showInfoDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String okLabel,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surfaceDark,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        title,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
      ),
      content: Text(
        message,
        style: const TextStyle(color: AppColors.textPrimaryDark),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(
            okLabel,
            style: const TextStyle(color: AppColors.primaryCyan),
          ),
        ),
      ],
    ),
  );
}
