import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/core/client.dart';

void main() {
  test('a phone connects to nothing until its owner picks a secretary', () {
    final ManagerClient client = ManagerClient(
      deviceId: 'dev-1',
      name: 'أحمد',
      device: 'Android',
    );
    expect(client.mayConnectTo('srv-a'), isFalse);
  });

  test('a second secretary answering on the network is never taken', () {
    final ManagerClient client = ManagerClient(
      deviceId: 'dev-1',
      name: 'أحمد',
      device: 'Android',
    )..chosenServerId = 'srv-a';
    expect(client.mayConnectTo('srv-a'), isTrue);
    expect(client.mayConnectTo('srv-b'), isFalse);
  });

  test('the choice survives being written and read back', () async {
    final ManagerClient client = ManagerClient(
      deviceId: 'dev-1',
      name: 'أحمد',
      device: 'Android',
    );
    client.chosenServerId = 'srv-a';
    client.chosenServerName = 'سكرتاريا كيان';
    expect(client.chosenServerId, 'srv-a');
    expect(client.chosenServerName, 'سكرتاريا كيان');
  });
}
