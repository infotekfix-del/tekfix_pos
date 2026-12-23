import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/reminders/whatsapp_auto_paste.dart';

void main() {
  test('only the WhatsApp app gets the paste', () {
    expect(
        isWhatsAppExe(
            r'C:\Program Files\WindowsApps\x.WhatsAppDesktop_2\WhatsApp.Root.exe'),
        isTrue);
    expect(isWhatsAppExe(r'C:\Apps\WhatsApp.exe'), isTrue);
    expect(isWhatsAppExe(r'C:\WhatsApp\chrome.exe'), isFalse);
    expect(isWhatsAppExe(''), isFalse);
  });
}
