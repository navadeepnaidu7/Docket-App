import 'package:docket/features/notifications/data/notification_gateway.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('zones load on the first lookup, legacy names included', () async {
    const channel = MethodChannel('flutter_timezone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'Asia/Calcutta');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final gateway = PluginNotificationGateway();
    addTearDown(gateway.dispose);
    await gateway.initialize();
    expect(tz.timeZoneDatabase.isInitialized, isFalse);

    final ids = await Future.wait([gateway.timezone(), gateway.timezone()]);
    expect(ids, ['Asia/Calcutta', 'Asia/Calcutta']);
    final zone = tz.getLocation(ids.first);

    // A second initialization would replace every Location instance.
    await gateway.timezone();
    expect(tz.getLocation(ids.first), same(zone));
  });
}
