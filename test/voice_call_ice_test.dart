import 'package:flutter_test/flutter_test.dart';
import 'package:project_rescue/data/voice_call_service.dart';

void main() {
  group('VoiceCallService.buildIceConfiguration', () {
    test('uses only STUN servers when no TURN URL is configured', () {
      final config = VoiceCallService.buildIceConfiguration(
        stunUrls: const ['stun:example.org:3478'],
        turnUrl: '',
      );

      expect(config['iceServers'], [
        {'urls': 'stun:example.org:3478'},
      ]);
    });

    test('adds a TURN server with credentials when configured', () {
      final config = VoiceCallService.buildIceConfiguration(
        stunUrls: const ['stun:example.org:3478'],
        turnUrl: 'turn:turn.example.org:3478',
        turnUsername: 'user',
        turnCredential: 'secret',
      );

      expect(config['iceServers'], [
        {'urls': 'stun:example.org:3478'},
        {
          'urls': 'turn:turn.example.org:3478',
          'username': 'user',
          'credential': 'secret',
        },
      ]);
    });

    test('trims a blank TURN URL instead of adding an invalid server', () {
      final config = VoiceCallService.buildIceConfiguration(
        stunUrls: const ['stun:example.org:3478'],
        turnUrl: '   ',
      );

      expect(config['iceServers'], hasLength(1));
    });
  });
}
